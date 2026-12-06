/*
 * 半透明の合成 (composite2) の鏡面: 反射の引き直し・不透明面の環境光の鏡面・太陽の可視率・誘電体の鏡面・手持ち光源の照度
 * surface モジュール
 */
#ifndef SURFACE_COMPOSITE_SPECULAR_GLSL
#define SURFACE_COMPOSITE_SPECULAR_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/polarizer.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/gi.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/surface/material.glsl"
//@include "/lib/surface/reflection.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/fog.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/surface_lights.glsl"

vec3 blendReflectionAt(ivec2 texel, float dist, vec3 normal, vec3 fallback) {
#if RAY_BLOCK_REFLECTIONS > 0
    vec4 r = sampleReflection(texel, dist, normal);
    return mix(fallback, r.rgb, saturate(r.a * 4.0));
#else
    return fallback;
#endif
}

vec3 reflectionAt(ivec2 texel, float dist, vec3 R, float skyLm, float roughness, vec3 normal) {
    vec3 fallback = skyReflectionFallback(R, skyLm, roughness);
    return blendReflectionAt(texel, dist, normal, fallback);
}

#ifdef GI_RAY_SKY
const float GI_ROUGH_SKY_FULL = 0.8;
#endif

// 不透明面の環境光の鏡面
vec3 opaqueEnvSpecular(ivec2 texel, vec2 uv, float depth) {
    GBufferData g = readGBuffer(texel);
    Material m = decodeMaterial(g);
    bool hand = isHandDepth(depth);
    vec3 playerPos = screenToPlayer(vec3(uv, fixHandDepth(depth)));
    float dist = length(playerPos);
    vec3 V = -playerPos / max(dist, 1e-4);
    float NoV = max(dot(g.normal, V), 1e-3);
    vec3 R = reflect(-V, g.normal);
#if RAY_BLOCK_REFLECTIONS >= 3 && SHADOW_FILTER == 2
    // ボクセル反射と PCSS の併用時は、空の反射を 1 回にまとめて NVIDIA の最適化の打ち切りを避ける
    vec3 refl = skyReflectionFallback(R, g.lightmap.y, m.perceptualRoughness);
    if (!hand) refl = blendReflectionAt(texel, dist, g.normal, refl);
#else
    vec3 refl = hand ? skyReflectionFallback(R, g.lightmap.y, m.perceptualRoughness)
        : reflectionAt(texel, dist, R, g.lightmap.y, m.perceptualRoughness, g.normal);
#endif
#if RAY_BLOCK_REFLECTIONS > 0
    if (!hand && m.perceptualRoughness < MIRROR_ROUGHNESS) {
        // 発光の判定を含むフル解像度の SSR は composite1.csh に分ける。合成に展開すると花火の遮りのレイと重なり最適化が打ち切られる
        vec4 mirror = hdrFromStore(texelFetch(TEX_SURFACE_MIRROR, texel, 0));
        refl = refl * (1.0 - mirror.a) + mirror.rgb;
    }
#endif
    // 環境光の鏡面の共通の遮蔽には AO を使う
    vec4 indirect = getIndirectLight(texel);
    float ao = g.ao * indirect.a;
#ifdef GI_RAY_SKY
    // レイを張らない粗い誘電体は、空に面していなくてもライトマップの空を映して白く浮く
    // 広がった反射の上限を同じ面に届いた GI の放射輝度で近似する。体積の外と辿った反射は保つ
    float roughSky = smoothstep(SSR_MAX_ROUGHNESS, GI_ROUGH_SKY_FULL, m.perceptualRoughness) * (1.0 - m.metalness);
    if (!hand && roughSky > 0.0) {
        vec3 p = playerPos + g.geoNormal * GI_VOLUME_TEST_OFFSET;
    #ifdef GI_SKY_RAYS
        float rayWeight = giSkyVoxelWeight(p);
    #else
        float rayWeight = giVoxelWeight(p);
    #endif
        // 粗くても GGX の山は一様ではないため、実際に照らされた面の反射まで落とさないよう余裕を持たせる
        vec3 traced = hdrFromStore(indirect.rgb) * (RCP_PI * SH_LOOK_UNDO / sqr(m.roughness));
        refl = mix(refl, min(refl * (1.0 - rayWeight) + traced, refl), roughSky);
    }
#endif
#ifdef CAMERA_PL
    // PL フィルター: 誘電体の映り込みだけ (反射率の高い金属の反射はほとんど偏光しない)
    refl *= mix(polarizerReflection(V, g.normal, polarizerF0ToEta(m.f0.g)), 1.0, m.metalness);
#endif
    return refl * envSpecularWeight(m, NoV) * specularOcclusion(NoV, ao, m.roughness);
}

// 面での太陽の可視率 (影 + 雲影)。PCSS は重いので 1 ピクセル 1 回にして鏡面・内散乱・泡で使い回す
// 集める項は太陽の影だけ (空・ブロックライト・手持ち光源は泡・内散乱・鏡面が別に集める。GI・AO・接触影は水・ガラスに掛けない)
// skyLm: 面のスカイライト (洞窟の奥の面に太陽を当てない上限に使う)
vec3 surfaceSunVisibility(vec3 playerPos, vec3 geoNormal, float skyLm, float dither) {
    SurfacePoint p = surfacePoint(playerPos, geoNormal);
    p.lightmap.y = skyLm;
    p.dither = dither;
    return gatherSurfaceLights(p, SL_SUN_SHADOW_MAP, SL_BLOCK_NONE, 0u).sunVis;
}

// 影を掛ける前の太陽 (方向・角半径・照度)。水の側面の近似と水中は可視率を呼ぶ側が決める
LightSample unshadowedSun() {
    return gatherSurfaceLights(surfacePoint(vec3(0.0), vec3(0.0, 1.0, 0.0)), SL_SUN_NONE, SL_BLOCK_NONE, SL_CELESTIAL).celestial;
}

// 光 L の鏡面だけ。f0 と alpha を与えた誘電体として。gaussian: 傾きの分布をガウス (Beckmann) にする (水)
vec3 dielectricSpecular(vec3 N, vec3 V, float f0, float roughness, LightSample L, float discScale, float gain, bool gaussian) {
    GBufferData g = gbufferDefault();
    g.f0 = f0;
    g.smoothness = 1.0 - sqrt(roughness);
    g.albedo = vec3(0.0);
#ifdef CAMERA_PL
    // PL フィルター: 照り返しの偏光 (水・ガラスの太陽と灯り)
    return evalDirectSpecular(decodeMaterial(g), N, V, L, discScale, gain, gaussian) * polarizerSpecular(V, L.direction, polarizerF0ToEta(f0));
#else
    return evalDirectSpecular(decodeMaterial(g), N, V, L, discScale, gain, gaussian);
#endif
}

/*
 * gain: 画素より細かい波が光源を映す点の倍率 (WATER_GLITTER)。1 でローブのまま
 * 夜の月は空に描く円盤を暗くしてあり、滑らかな照り返しは円盤の放射で頭打ちにする。水面では月面の模様を残す減光を切り離す。点は実物の月の像なので、点に集めた分
 * (gain 倍) だけ上限を実物の円盤まで上げる (上げないと点のエネルギーが頭打ちで消え、月の道が点の無い時より暗くなる)
 * 強さを掛けた後も実物の円盤を超えないよう、上限を強さで割る (celestialDiscScale を参照)
 * 円盤の上限を超える点は、像が画素より大きい (近い・曲率の小さい点) という意味なので、上限も gain 倍 (SPECULAR_POINT_SPREAD_MAX
 * まで) 上げてエネルギーを捨てない。広がりは白飛び分の点像の芯 (final) が受け持つ (明るい点ほど大きな光の塊になる)
 * 上限で切ると 2-5 m の点のエネルギーが 3 割消えていた
 */
const float SPECULAR_POINT_SPREAD_MAX = 16.0;
// シーンのバッファ (RGBA16F、最大 65504) に入る明るさの上限。超えると無限大になり、TAA が 0 に置き換えて点が消える
const float SPECULAR_HDR_MAX = 32768.0;

vec3 sunSpecular(vec3 N, vec3 V, float f0, float roughness, vec3 sunVis, float gain, bool gaussian) {
    LightSample sun = unshadowedSun();
    sun.irradiance *= sunVis;
    float strength = celestialSpecularStrength();
    float spread = clamp(gain, 1.0, SPECULAR_POINT_SPREAD_MAX);
    #if defined HAS_SKY && SUN_MOON_STYLE == 2
        float disc = gaussian ? frameData.surfaceParams[2].w : frameData.surfaceParams[2].z;
        float discScale = min(disc * max(gain, 1.0), spread / max(strength, 1.0));
        #if MOON_SIZE != 10
            // ローブの半径で割る前に面積分を戻す。きらめきの上限も適用した後で補正しないと、大きな月だけ暗くなる
            if (gaussian && frameData.shadowLightIrradiance.a <= 0.5) discScale *= sqr(float(MOON_SIZE) / 10.0);
        #endif
    #else
        float discScale = min(celestialDiscScale() * max(gain, 1.0), spread / max(strength, 1.0));
    #endif
    return min(dielectricSpecular(N, V, f0, roughness, sun, discScale, gain, gaussian) * strength, vec3(SPECULAR_HDR_MAX));
}

vec3 sunSpecular(vec3 N, vec3 V, float f0, float roughness, vec3 sunVis) {
    return sunSpecular(N, V, f0, roughness, sunVis, 1.0, false);
}

// 手持ち光源とブロックライトの鏡面 (太陽以外の光)。L は gatherSurfaceLights の SL_HAND | SL_BLOCK_SPECULAR_TRACED
vec3 localLightSpecular(SurfaceLights L, vec3 N, vec3 V, float f0, float roughness, bool gaussian, vec2 handScale) {
    vec3 s = dielectricSpecular(N, V, f0, roughness, L.handMain, 1.0, 1.0, gaussian) * handScale.x
        + dielectricSpecular(N, V, f0, roughness, L.handOff, 1.0, 1.0, gaussian) * handScale.y;
    for (int j = 0; j < L.blockSpecCount; j++) s += dielectricSpecular(N, V, f0, roughness, L.blockSpec[j], 1.0, 1.0, gaussian);
    return s * SPECULAR_BLOCK_STRENGTH;
}

// 手持ち光源が向き n の面に与える照度
vec3 handIrradiance(SurfaceLights L, vec3 n) {
    return L.handMain.irradiance * saturate(dot(n, L.handMain.direction)) + L.handOff.irradiance * saturate(dot(n, L.handOff.direction));
}

/*
 * 屈折の先の画素の白飛び分の輝度 (deferred30 が a = 1 + 割合で書く)。半透明の画素は a を書き直すので、
 * 奥の金属・水たまりの照り返しを透過の分だけ引き継がないと、ガラス越し・水越しでは TAA で潰れる
 */
float behindSparkle(vec4 s) { return saturate(s.a - 1.0) * luminance(max(s.rgb, 0.0)); }

#endif
