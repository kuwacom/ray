/*
 * composite19: フォグ / VL の適用 (colortex12 をバイラテラルにアップサンプルして colortex0 に合成)
 * 順番 (遠い方から): 地形 -> 空中遠近 -> 描画距離端のフォグ -> カメラ側の媒質 (高さフォグ / 水 / 溶岩 / 粉雪)
 * -> 画面空間の光芒 (composite12-14 の結果) -> 手前の雲 (雲より上にいる時。光芒は雲の下の空気の光なので雲に隠れる)
 * -> 雲の中の霧 (カメラが雲の層の中の時) -> ビーコンの光線 (光線の点までの媒質を自分で掛ける) -> 手持ち光源と花火が霧を照らす光 (点光源の内散乱を解析積分) -> 盲目・暗闇
 * 光芒をここで足すのは、フォグ・手前の雲・雲の中の霧・盲目の順番に自然に乗せ、全画面の読み書きを増やさないため
 * sky モジュール (lib/sky)
 */
#define SSBO_CLEAR_GLASS
//@include "/lib/buffers/clear_glass.glsl"
#if defined RAY_GLASS_COAT_ACTIVE && RAY_BLOCK_REFLECTIONS >= 2
    //@include "/lib/surface/glass_optics.glsl"
#endif
//@include "/lib/common/common.glsl"
//@include "/lib/common/front_depth.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/specular_sparkle.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/common/gbuffer.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    //@include "/lib/common/glass_depth.glsl"
#endif
//@include "/lib/common/phase.glsl"
//@include "/lib/common/water.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/sky/godrays.glsl"
#ifndef TAA
    //@include "/lib/sky/rain_layer.glsl"
#endif
//@include "/lib/sky/beacon_beam.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/sky/underwater_fog.glsl"
#ifdef FIREWORK_LIGHT
    //@include "/lib/light/firework_light.glsl"
#endif
#ifdef DOF_TRACE_ACTIVE
    //@include "/lib/post/dof_background.glsl"
#endif
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/common.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/surface_layers.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/buffers/clear_glass.glsl"
#if defined RAY_GLASS_COAT_ACTIVE && RAY_BLOCK_REFLECTIONS >= 2
    #include "/lib/common/noise.glsl"
    #include "/lib/light/block_data.glsl"
    #include "/lib/common/voxel_space.glsl"
    #include "/lib/buffers/images.glsl"
    #include "/lib/light/voxel_read.glsl"
    #include "/lib/light/voxel_color.glsl"
    #include "/lib/light/voxel.glsl"
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/gbuffer.glsl"
    #include "/lib/surface/material.glsl"
    #include "/lib/surface/brdf.glsl"
    #include "/lib/surface/glass_optics.glsl"
#endif
#include "/lib/common/encoding.glsl"
#include "/lib/common/front_depth.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/common/gbuffer.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    #include "/lib/common/glass_depth.glsl"
#endif
#include "/lib/common/phase.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/sky/sky.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/sky/godrays.glsl"
#ifndef TAA
    #include "/lib/sky/rain_layer.glsl"
#endif
#include "/lib/sky/beacon_beam_shape.glsl"
#include "/lib/sky/beacon_beam.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/entity_light.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
#include "/lib/sky/underwater_fog.glsl"
#ifdef FIREWORK_LIGHT
    #include "/lib/buffers/firework_light.glsl"
    #include "/lib/light/firework_light.glsl"
#endif
#ifdef DOF_TRACE_ACTIVE
    #include "/lib/post/dof_background.glsl"
#endif
// END GENERATED includes

in vec2 texcoord;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

// アップサンプルの深度の重み (相対深度差に対する鋭さ)
const float VL_UPSAMPLE_DEPTH_SHARPNESS = 20.0;
// 4 点の重みがこれより小さいと、距離で縮めた最も近い点へ連続に寄せる (相対の奥行きの差が 35% ほどで半々)
const float VL_UPSAMPLE_FALLBACK_WEIGHT = 1e-3;
const float WATER_BORDER_FOG = 0.25; // 水面に掛ける描画距離端のフォグの割合
vec4 fetchVolumetrics(ivec2 lowTexel) {
    lowTexel = clamp(lowTexel, ivec2(0), vlLowResSize() - 1);
    return hdrFromStore(vlWritesColortex12() ? texelFetch(colortex12, lowTexel, 0) : texelFetch(fogHistorySampler, lowTexel, 0));
}

// 深度を見たバイリニア (低解像度の 4 点のうち、深度の近い点だけを使う)
vec4 upsampleVolumetrics(ivec2 texel, float linearDepth) {
#if VL_RES == 1
    return fetchVolumetrics(texel);
#else
    vec2 lowPos = (vec2(texel) - float(VL_RES / 2)) / float(VL_RES);
    ivec2 base = ivec2(floor(lowPos));
    vec2 f = lowPos - vec2(base);
    vec4 sum = vec4(0.0);
    float weightSum = 0.0;
    vec4 nearest = vec4(0.0, 0.0, 0.0, 1.0);
    float nearestDiff = 1e9, nearestDepth = linearDepth;
    for (int i = 0; i < 4; i++) {
        ivec2 o = ivec2(i & 1, i >> 1);
        ivec2 q = clamp(base + o, ivec2(0), vlLowResSize() - 1);
        ivec2 sampleTexel = vlSampleTexel(q);
#if TRANSLUCENT_BLOCK_MATERIAL > 0
        float surfaceDepth = texelFetch(depthtex0, sampleTexel, 0).r;
        if (isEyeInWater == 0) surfaceDepth = glassBackgroundDepth(sampleTexel, surfaceDepth);
        float sampleDepth = linearizeDepth(fixFrontHandDepth(surfaceDepth, sampleTexel));
#else
        float sampleDepth = linearizeDepth(fixFrontHandDepth(texelFetch(depthtex0, sampleTexel, 0).r, sampleTexel));
#endif
        float diff = abs(sampleDepth - linearDepth) / max(linearDepth, 0.1);
        vec2 bw = mix(1.0 - f, f, vec2(o));
        float w = bw.x * bw.y * exp(-diff * VL_UPSAMPLE_DEPTH_SHARPNESS);
        vec4 s = fetchVolumetrics(q);
        sum += s * w;
        weightSum += w;
        if (diff < nearestDiff) { nearestDiff = diff; nearest = s; nearestDepth = sampleDepth; }
    }
    // 水中の散乱は吸収のため距離に比例しない。保存している a = 1 は水の透過率ではないので、空気と同じ距離補正は暗点を作る
    if (isEyeInWater == 1) return weightSum > 1e-4 ? sum / weightSum : nearest;
    /*
     * 4 点とも奥行きが違う画素 (低解像度の点の間の 1〜2 画素の葉・柵) は、最も近い点の霧をその画素の距離まで一様な媒質として縮める。
     * 奥の点の霧をそのまま付けると手前の葉に奥の濃い霧が乗って白く浮き、重みが閾値をまたぐ所で切り替わりが見えた。
     * 手前の点しか無い奥の画素は、媒質の長さが分からないので伸ばさない
     */
    if (nearestDepth > linearDepth) {
        float shrink = linearDepth / max(nearestDepth, 0.1);
        if (nearest.a < 0.9999) {
            float keep = pow(max(nearest.a, 1e-4), shrink);
            nearest.rgb *= (1.0 - keep) / (1.0 - nearest.a);
            nearest.a = keep;
        } else {
            nearest.rgb *= shrink;
        }
    }
    return (sum + nearest * VL_UPSAMPLE_FALLBACK_WEIGHT) / (weightSum + VL_UPSAMPLE_FALLBACK_WEIGHT);
#endif
}

/*
 * 水中の手持ち光源の内散乱。光源 -> 散乱点 -> カメラの経路で水に弱まるので atan の閉じた形が使えない
 * t - t0 = a tan(theta) と置くと 1 / ((t - t0)^2 + a^2) dt = dtheta / a になるので、角度を等分した中点で数値積分する
 * (equiangular sampling, Kulla & Fajardo 2012 の考え方。光源の近くほど細かく区切られる)
 */
const int HAND_GLOW_WATER_STEPS = 6;

// t0: 視線上で光源に最も近い点までの距離, a = sqrt(h^2 + 1), h2: 光源と視線の距離の 2 乗, ext: 消散係数
vec3 handLightGlowWater(float t0, float a, float h2, float dist, vec3 ext) {
    float thA = atan(-t0 / a);
    float thB = atan((dist - t0) / a);
    float dTh = (thB - thA) / float(HAND_GLOW_WATER_STEPS);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < HAND_GLOW_WATER_STEPS; i++) {
        float s = a * tan(thA + (float(i) + 0.5) * dTh);
        sum += exp(-ext * (t0 + s + sqrt(s * s + h2)));
    }
    return sum * (dTh / a);
}

/*
 * 点光源 (手持ち) からの内散乱を視線に沿って解析積分 (逆二乗 1 / (d^2 + 1) の積分は atan で閉じる)
 * 影は無視する (手の周りの数ブロックの淡い光の暈なので見た目に差が出ない)。水中だけ水の吸収と散乱で弱める
 */
vec3 handLightGlow(vec3 dir, float dist, vec3 scatterCoeff, bool inWater) {
    vec3 glow = vec3(0.0);
#ifdef HAND_LIGHT
    for (int hand = 0; hand < 2; hand++) {
        bool mainHand = hand == 0;
        int level = mainHand ? heldBlockLightValue : heldBlockLightValue2;
        if (level <= 0) continue;
        HandLight h = handLightAt(mainHand);
        vec3 intensity = h.emission * HAND_LIGHT_BRIGHTNESS;
        vec3 lightPos = h.handPos;
        float t0 = dot(lightPos, dir);
        float h2 = max(dot(lightPos, lightPos) - t0 * t0, 0.0);
        float a = sqrt(h2 + 1.0);
        if (inWater) {
            glow += intensity * handLightGlowWater(t0, a, h2, dist, waterExtinction());
        } else {
            glow += intensity * ((atan((dist - t0) / a) - atan(-t0 / a)) / a);
        }
    }
#endif
    return glow * scatterCoeff * PHASE_ISOTROPIC;
}

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
    vec4 sceneIn = hdrFromStore(texelFetch(colortex0, texel, 0));
    vec3 color = sceneIn.rgb;
    /*
     * 鏡面の白飛び分 (composite2 / deferred30 が a = 1 + 輝度の割合で書く)。TAA (composite20) が近傍の箱で潰さず後から足すので、
     * フォグで減る分 (透過率) を掛けた輝度を追い、最後に割合へ戻して渡す
     */
    float sparkle = saturate(sceneIn.a - 1.0) * luminance(color);
    /*
     * 溶岩の発光も同じ仕組みで追い、a = -割合で渡す (composite23 がブルームの元でだけ明るくする)
     * 白飛び分の無い画素は a = 0 (TAA の sparkleShare はどちらも 0)
     */
    bool lavaGlow = sparkle <= 0.0 && readMaterialId(texel) == MAT_LAVA;
    if (lavaGlow) sparkle = luminance(color);
    float depth = texelFetch(depthtex0, texel, 0).r;
#if RAY_BLOCK_REFLECTIONS >= 2
    // 水・ガラスの重い合成 (composite2) に重ねる分を入れると Iris の本文でリンクが長くなる
    uint glassData = surfaceLayers.pixels[clearGlassIndex(texel)];
    if (glassData != 0u && clearGlassDepth(glassData) < depth) {
#ifdef RAY_GLASS_COAT_ACTIVE
        vec3 glassPos = screenToPlayer(vec3(texcoord, clearGlassDepth(glassData)));
        // (1 - F_c) / (1 - F_d) は 1 - k。浅い角度で 0/0 になる比を作らない
        float through = 1.0 - clearGlassCoatStrength(glassPos, clearGlassNormal(glassData));
        color *= through;
        sparkle *= through;
#endif
        vec4 clearSpec = hdrFromStore(texelFetch(TEX_CLEAR_GLASS_SPECULAR, texel / 2, 0));
        float z = linearizeDepth(clearGlassDepth(glassData));
        // 同じ面の反射だけを重ね、2x2 の中で奥行きが違う窓に像を持ち移らないようにする
        if (abs(clearSpec.a - z) < (0.05 + z * 0.02)) {
            color += clearSpec.rgb;
            if (!lavaGlow) sparkle += luminance(sparkleExcess(clearSpec.rgb, getExposure()));
        }
#ifdef RAY_GLASS_ANY_MIRROR
        if (through == 0.0) depth = clearGlassDepth(glassData);
#endif
    }
#endif
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    // 空中遠近と低解像度の霧は窓で止めない。雲の前後の振り分けや水中の長さには実際の面を使う
    float fogDepth = isEyeInWater == 0 ? glassBackgroundDepth(texel, depth) : depth;
    bool isSky = fogDepth >= 1.0;
    bool hand = isFrontHandDepth(fogDepth, texel);
    float fixedDepth = hand ? fixHandDepth(fogDepth) : fogDepth;
#else
    bool isSky = depth >= 1.0;
    bool hand = isFrontHandDepth(depth, texel);
    float fixedDepth = hand ? fixHandDepth(depth) : depth;
#endif
    vec3 playerPos = screenToPlayer(vec3(texcoord, fixedDepth));
    vec3 dir = normalize(playerPos);
    float dist = isSky ? fogRenderDistance() : length(playerPos);
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    float surfaceDist = fogDepth == depth ? dist : length(screenToPlayer(vec3(texcoord, depth)));
    vec3 glassFogTint = vec3(1.0);
    if (fogDepth != depth) {
        // 窓の奥で散乱した光もガラスを通る。VL の積分は合計だけを持つので前後を距離の比で割り振る
        vec3 through = texelFetch(TEX_TRANSLUCENT_TRANSMISSION, texel, 0).rgb;
        glassFogTint = mix(through, vec3(1.0), saturate(surfaceDist / dist));
    }
    #ifdef VL
    // 空気中と水中を別々に呼ぶと、深度を読む 4 タップが 2 か所に展開される
    vec4 fogLayer;
    if (isEyeInWater <= 1) fogLayer = upsampleVolumetrics(texel, linearizeDepth(fixedDepth));
    #endif
#endif
    float outdoor = 1.0;
    // 地形の手前の雲 (空気中のみ)。フォグの後に重ねる
    vec4 frontClouds = vec4(0.0, 0.0, 0.0, 1.0);

    // 遠景 (空気中のみ。水中・溶岩の中からは遠景が見えないので媒質のフォグだけで十分)
    if (!isSky && isEyeInWater == 0) {
#if defined HAS_SKY
        outdoor = fogCameraOutdoor();
        if (outdoor < 1.0 && playerPos.y > FOG_EXIT_RISE.x && dir.y > FOG_EXIT_SLOPE.x) {
            bool opaqueSky = texelFetch(depthtex1, texel, 0).r >= 1.0;
            float surfaceSkyLm = opaqueSky ? 1.0 : unpack2x8(texelFetch(colortex2, texel, 0).a).y;
            outdoor = fogPathOutdoor(dir, dist, surfaceSkyLm, outdoor);
        }
        if (outdoor > 0.0) {
            vec3 T = fogAerialTransmittance(cameraPosition.y + playerPos.y, fogScenicDistance(dist, fogScenicInvD()), outdoor);
#if TRANSLUCENT_BLOCK_MATERIAL > 0
            color = color * T + fogAirRadiance(dir) * (1.0 - T) * outdoor * glassFogTint;
#else
            color = color * T + fogAirRadiance(dir) * (1.0 - T) * outdoor;
#endif
            // 白飛び分にも地形と同じ空中遠近の透過率だけを掛ける
            sparkle *= luminance(T);
        }
#endif
        float borderFog = getBorderFog(playerPos) * outdoor;
        // 水面は描画距離の外へ続く平面で、端の色は地平線の空の映り込みとほぼ同じ。端のフォグで地平線の色へ溶かすと
        // 遠くの水面の雲や島の映り込みが消え、水平線の手前が白い帯になっていた
        vec3 nT; vec2 lmT; int matT;
        decodeTranslucentData(texelFetch(colortex5, texel, 0), nT, lmT, matT);
        if (matT == MAT_WATER && depth < texelFetch(depthtex1, texel, 0).r) borderFog *= WATER_BORDER_FOG;
        color = mix(color, getBorderFogColor(dir), borderFog);
        sparkle *= 1.0 - borderFog;
#if CLOUDS >= 2 && defined HAS_SKY
        // 雲の下面より上にいる時だけ、地形の手前の雲を求める (deferred20 は地形までの区間だけを積分している)。
        // 重ねるのは高さフォグの後 (雲の下のもやと霧の層は雲の向こうにあり、雲の上に塗られないように)
        if (cameraPosition.y > cloudLowestBase()) {
            frontClouds = getCloudLayer(texel);
            // 半透明が手前にある画素の雲は奥の地形 (空) まで積分してあるので、半透明までの分だけに割り引く
            float depthOpaque = texelFetch(depthtex1, texel, 0).r;
#ifdef DOF_TRACE_ACTIVE
            // 前ボケの復元用に奥まで積分した雲を、手前の葉の色にも重ねない
            bool beyond = linearizeDepth(depthOpaque) < DOF_TRACE_DISTANCE.y;
            if (beyond || depth < depthOpaque) {
                float backDist = beyond || depthOpaque >= 1.0 ? CLOUD_RAY_FAR : length(screenToPlayer(vec3(texcoord, fixHandDepth(depthOpaque))));
#else
            if (depth < depthOpaque) {
                float backDist = depthOpaque >= 1.0 ? CLOUD_RAY_FAR : length(screenToPlayer(vec3(texcoord, fixHandDepth(depthOpaque))));
#endif
#if TRANSLUCENT_BLOCK_MATERIAL > 0
                frontClouds = cloudFrontPart(frontClouds, dir, surfaceDist, backDist);
#else
                frontClouds = cloudFrontPart(frontClouds, dir, dist, backDist);
#endif
            }
        }
#endif
    }

    vec3 scatterCoeff;
    float beamFogT = 1.0;
    if (isEyeInWater == 1) {
        vec3 transmittance;
#ifdef VL
    #if TRANSLUCENT_BLOCK_MATERIAL > 0
        vec3 scatter = fogLayer.rgb;
    #else
        vec3 scatter = upsampleVolumetrics(texel, linearizeDepth(fixedDepth)).rgb;
    #endif
        vec3 inscatter = underwaterFogSegment(dist, true, scatter, transmittance);
#else
        vec3 inscatter = underwaterFogSegment(dist, false, vec3(0.0), transmittance);
#endif
        color = color * transmittance + inscatter;
        // 媒質の内散乱は白飛び分に入れない (掛け忘れると割合が 1 に張り付き、画素全体が TAA を通らなくなる)
        sparkle *= luminance(transmittance);
        scatterCoeff = waterScattering();
    } else if (isEyeInWater == 2) {
        vec3 transmittance = exp(-FOG_LAVA_EXTINCTION * dist);
        color = color * transmittance + FOG_LAVA_RADIANCE * (1.0 - transmittance);
        sparkle *= luminance(transmittance);
        scatterCoeff = vec3(0.0);
    } else if (isEyeInWater == 3) {
        vec3 transmittance = exp(-FOG_POWDER_SNOW_EXTINCTION * dist);
        vec3 snowLight = (shEvalIrradiance(vec3(0.0, 1.0, 0.0)) + getCelestialLight().irradiance * 0.3) * RCP_PI * 0.8 + MIN_AMBIENT;
        color = color * transmittance + snowLight * (1.0 - transmittance);
        sparkle *= luminance(transmittance);
        scatterCoeff = vec3(0.0);
    } else {
#ifdef VL
    #if TRANSLUCENT_BLOCK_MATERIAL > 0
        vec4 fog = fogLayer;
    #else
        vec4 fog = upsampleVolumetrics(texel, linearizeDepth(fixedDepth));
    #endif
#else
        float ambientOpen = isSky ? 1.0 - getCaveFactor() : outdoor;
    #ifdef CAVE_LEAK_PREVENTION
        float sunVisibility = ambientOpen * farSunShade(dir);
    #else
        float sunVisibility = ambientOpen;
    #endif
        sunVisibility *= farSunHiddenShade(dir);
        vec4 fog = fogAnalyticSegment(dir, 0.0, dist, fogLightingSetup(dir), sunVisibility, max(ambientOpen, 0.05), outdoor);
#endif
        // VL の内散乱は空中遠近の影の分を引いてあり、深度の境で低解像度の値が隣の画素から来ると負になりうる
#if TRANSLUCENT_BLOCK_MATERIAL > 0
        fog.rgb *= glassFogTint;
#endif
        color = max(color * fog.a + fog.rgb, 0.0);
        sparkle *= fog.a;
        beamFogT = fog.a;
#if defined HAS_SKY
        // カメラの位置の霧の濃さ (光芒の量と散乱の係数)。地表の霧の手前の抜きは掛けない (掛けると霧の中で光芒が消える)
        vec2 localDensity = fogDensityAt(vec3(0.0), fogMedium(), 1.0);
    #ifdef GODRAYS
        if (!hand) color += evalGodraysRadiance(texcoord, isSky, dist, localDensity.x + localDensity.y);
    #endif
#endif
        color = color * frontClouds.a + frontClouds.rgb;
        sparkle *= frontClouds.a;
#ifdef CLOUD_INTERIOR_FOG
        // カメラが雲の中: 層を出るまで一様な霧として掛ける。手持ちの物・自分の体 (手の深度) には掛けない
        // 半透明の向こうの背景の分 (半透明から奥の不透明面まで) は translucent_composite が先に掛けてあり、ここは手前の半透明までの区間
        if (!hand) {
#if TRANSLUCENT_BLOCK_MATERIAL > 0
            vec4 interiorFog = cloudInteriorFog(dir, 0.0, surfaceDist);
#else
            vec4 interiorFog = cloudInteriorFog(dir, 0.0, dist);
#endif
            color = color * interiorFog.a + interiorFog.rgb;
            sparkle *= interiorFog.a;
        }
#endif
#if defined HAS_SKY
        scatterCoeff = vec3(((localDensity.x + localDensity.y) * outdoor + fogCaveExtinction(outdoor)) * FOG_ALBEDO);
#elif defined WORLD_END
        scatterCoeff = vec3(END_FOG_EXTINCTION * END_FOG_DENSITY);
#else
        scatterCoeff = vec3(netherFogExtinction());
#endif
    }

    // 光線は深度を書かないため、空気中・水中とも光線の点までの透過だけを掛けて足す
    if (isEyeInWater <= 1 && hasBeaconBeams()) {
        float depthOpaque = texelFetch(depthtex1, texel, 0).r;
        float opaqueDist = depthOpaque >= 1.0 ? BEACON_BEAM_FAR : length(screenToPlayer(vec3(texcoord, fixHandDepth(depthOpaque))));
        bool front = depth < depthOpaque;
        vec4 layer = front ? texelFetch(TEX_TRANSLUCENT_TRANSMISSION, texel, 0) : vec4(1.0);
        vec3 frontTransmission = layer.a < 0.0 ? layer.rgb : vec3(layer.a);
        float waterDist = opaqueDist;
        if (isEyeInWater == 1 && front) {
            vec3 normal;
            vec2 lm;
            int mat;
            decodeTranslucentData(texelFetch(colortex5, texel, 0), normal, lm, mat);
            if (mat == MAT_WATER) waterDist = dist;
        }
        // 地形と同じくジッターの分ずれた視線で求め、TAA で画素より細かく均す
        vec3 beamDir = normalize(viewToPlayerDir(screenToView(vec3(removeTaaJitter(texcoord), 1.0))));
#if TRANSLUCENT_BLOCK_MATERIAL > 0
        color += evalBeaconBeams(beamDir, opaqueDist, front ? surfaceDist : opaqueDist, frontTransmission, beamFogT, dist, waterDist, texel);
#else
        color += evalBeaconBeams(beamDir, opaqueDist, front ? dist : opaqueDist, frontTransmission, beamFogT, dist, waterDist, texel);
#endif
    }

    if (maxOf(scatterCoeff) > 0.0) color += handLightGlow(dir, min(dist, 32.0), scatterCoeff, isEyeInWater == 1);
#ifdef FIREWORK_LIGHT
    // 花火の爆発の光が霧と煙で散乱した暈 (lib/light/firework_light.glsl)。空気中だけ
    // 長さは不透明の面まで。火花や閃光の粒の深度で切ると、粒の画素だけ暈が欠けて周りより暗い輪になった
    if (isEyeInWater == 0 && hasFireworkLight()) {
        float depthOpaque = texelFetch(depthtex1, texel, 0).r;
        float glowDist = depthOpaque >= 1.0 ? fogRenderDistance() : length(screenToPlayer(vec3(texcoord, fixHandDepth(depthOpaque))));
        color += evalFireworkGlow(dir, glowDist, scatterCoeff);
    }
#endif

    // 盲目・暗闇: 近く以外を黒へ (バニラと同じく視界を奪う効果)
    float blindFog = max(blindness, darknessFactor * (0.6 + 0.4 * darknessLightFactor));
    if (blindFog > 0.0) {
        float blindT = mix(1.0, exp(-BLINDNESS_FOG_EXTINCTION * max(dist - BLINDNESS_CLEAR_DIST, 0.0)), blindFog);
        color *= blindT;
        sparkle *= blindT;
    }

#if defined RAIN_PARTICLE_LAYER && !defined TAA && defined WORLD_OVERWORLD && !defined DOF_RAIN_LAYER
    // TAA 無効時も、粒の位置まで減衰した色を背景の霧の後に重ねる
    if (rainLayerActive()) {
        vec4 rain = hdrFromStore(texelFetch(TEX_RAIN_RESOLVE, texel, 0));
        color = color * (1.0 - rain.a) + rain.rgb;
        if (!lavaGlow) sparkle = sparkle * (1.0 - rain.a) + luminance(rain.rgb);
    }
#endif

    float share = saturate(sparkle / max(luminance(color), 1e-6));
    outColor = vec4(hdrToStore(color), lavaGlow ? -share : (share > 0.0 ? 1.0 + share : 0.0));
}
