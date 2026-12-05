/*
 * 影マップの 1 点の読み取り (sun_shadow の面の影と、sky の体積マーチが共有する)
 * 半透明の透過色か、水の吸収 + コースティクス
 */
#ifndef COMMON_SHADOW_VOLUME_GLSL
#define COMMON_SHADOW_VOLUME_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/glass_transfer.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/water.glsl"
//@include "/lib/common/water_refract.glsl"

float shadowDepthPerBlock() { return abs(shadowProjection[2][2]) * SHADOW_DEPTH_SCALE * 0.5; }

#ifdef SHADOW_COLORED
#if TRANSLUCENT_BLOCK_MATERIAL > 0
vec3 shadowTransmittanceColor(vec2 uv, float kind) {
    vec4 c = texture(shadowcolor0, uv);
    vec3 linear = srgbToLinear(c.rgb);
    if (kind > 0.5625 && kind <= 0.75) return linear;
    return COLORED_SHADOW_TRANSMITTANCE(mix(vec3(1.0), linear, c.a));
}
#else
vec3 shadowTransmittanceColor(vec2 uv) {
    vec4 c = texture(shadowcolor0, uv);
    // 色の濃さ (SHADOW_COLORED_SATURATION) は透過率に輝度を保って掛ける。0 で灰色 (白い光が暗くなって通る)
    return COLORED_SHADOW_TRANSMITTANCE(mix(vec3(1.0), srgbToLinear(c.rgb), c.a));
}
#endif
#endif

/*
 * 影マップの 1 点の透過色。半透明の透過色 (ガラス) か水の吸収 + コースティクス
 * receiverPlayer: 受け点, z: 受け点の影深度, caustics: 水の下ならコースティクスを掛ける
 * WATER_CAUSTICS_DETAILED を書いたプログラム (画面の不透明面の deferred30) は、コースティクスの網目を詳しく描く
 * waveFootprint: 地形などの二次ヒットの画素の大きさ。光芒と面自身の影には最小の層を使わないので 0
 */
vec3 shadowTranslucentTint(vec2 uv, float z, vec3 receiverPlayer, bool caustics, bool attenuateWater, float columnDepth, float waveFootprint, out float waterDepth) {
    waterDepth = 0.0;
#ifdef SHADOW_COLORED
    vec4 kind = texture(shadowcolor1, uv);
    if (kind.a > 0.75) {
        float surfaceDepth = texture(shadowtex0, uv).r;
        float depthBelow = max(z - surfaceDepth, 0.0) / shadowDepthPerBlock();
        vec3 L = getShadowLightDir();
#ifdef WATER_LIGHT_REFRACTION_SUN
        vec3 Lw = waterRefractLightDir(L);
        waterDepth = columnDepth > 0.0 ? columnDepth : depthBelow * max(L.y, 0.0);
        float path = waterDepth / Lw.y;
#else
        vec3 Lw = L;
        float path = depthBelow;
#endif
        vec3 t = attenuateWater ? exp(-waterLightExtinction() * path) : vec3(1.0);
#ifdef WATER_CAUSTICS_DETAILED
        // 画素の大きさは画面の点の距離から
        float footprint = length(receiverPlayer) * 2.0 / (gbufferProjection[1][1] * viewHeight);
        return caustics ? t * waterCausticsDetailed(receiverPlayer + cameraPosition, depthBelow, L, Lw, waterDepth, footprint) : t;
#else
        return caustics ? t * waterCaustics(receiverPlayer + cameraPosition, depthBelow, L, Lw, waterDepth, waveFootprint) : t;
#endif
    }
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    return shadowTransmittanceColor(uv, kind.a);
#else
    return shadowTransmittanceColor(uv);
#endif
#else
    return vec3(1.0);
#endif
}

/*
 * VL 等の体積マーチ用の 1 タップ影 (sky モジュールが使う)。rgb = 色付き透過率
 * caustics: 水の下の点にコースティクスを掛ける (1 点に波テクスチャを 9 回読む)
 */
vec3 sampleShadowVolumeScreen(vec3 playerPos, vec3 s, bool caustics, bool attenuateWater, float columnDepth, float waveFootprint, out float waterDepth) {
    waterDepth = columnDepth;
#ifdef HAS_SUN_SHADOWS
    if (any(lessThan(s, vec3(0.0))) || any(greaterThan(s, vec3(1.0)))) return vec3(1.0);
    #ifdef WATER_CAUSTICS_SECONDARY
    // PCSS の探索を足さずに、屈折先の影が影マップの 1 テクセルで切り替わる段をならす
    float opaqueVis = shadowCompareBilinear(shadowtex1, s.xy, s.z);
    #else
    float opaqueVis = step(s.z, texture(shadowtex1, s.xy).r);
    #endif
    #ifdef SHADOW_COLORED
        #ifdef WATER_CAUSTICS_SECONDARY
        float allVis = shadowCompareBilinear(shadowtex0, s.xy, s.z);
        bool tinted = opaqueVis > allVis;
        #else
        float allVis = step(s.z, texture(shadowtex0, s.xy).r);
        bool tinted = opaqueVis > 0.0 && allVis < 1.0;
        #endif
        if (tinted) {
            float tintDepth;
            vec3 t = shadowTranslucentTint(s.xy, s.z, playerPos, caustics, attenuateWater, columnDepth, waveFootprint, tintDepth);
            waterDepth = max(columnDepth, tintDepth);
            #ifdef WATER_CAUSTICS_SECONDARY
            return vec3(allVis) + (opaqueVis - allVis) * t;
            #else
            return t;
            #endif
        }
    #endif
    return vec3(opaqueVis);
#else
    return vec3(1.0);
#endif
}

vec3 sampleShadowVolume(vec3 playerPos, bool caustics, out float waterDepth) {
    vec3 p = playerPos;
    float h = 0.0;
#ifdef WATER_SHADOW_WARP
    WaterColumn c = readWaterColumn(p, p.xz);
    h = waterColumnDepth(c, p.y);
    if (h > 0.0) {
        vec3 L = waterShadowLightDir();
        p = waterShadowColumnPoint(p, c, waterWarpSlope(L), h, L);
    }
#endif
#ifdef WATER_CAUSTICS_SECONDARY
    float footprint = length(playerPos) * 2.0 / (gbufferProjection[1][1] * viewHeight);
#else
    const float footprint = 0.0;
#endif
    return sampleShadowVolumeScreen(playerPos, playerToShadowScreen(p), caustics, true, h, footprint, waterDepth);
}

vec3 sampleShadowVolume(vec3 playerPos, bool caustics) {
    float waterDepth;
    return sampleShadowVolume(playerPos, caustics, waterDepth);
}

vec3 sampleShadowVolume(vec3 playerPos) { return sampleShadowVolume(playerPos, true); }

#endif
