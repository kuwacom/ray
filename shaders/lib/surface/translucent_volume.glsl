#ifndef SURFACE_TRANSLUCENT_VOLUME_GLSL
#define SURFACE_TRANSLUCENT_VOLUME_GLSL

//@include "/lib/common/phase.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/glass_sprite.glsl"
//@include "/lib/light/floodfill.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/sh.glsl"
//@include "/lib/surface/glass_optics.glsl"
//@include "/lib/surface/surface_lights.glsl"

#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL > 0
const float GLASS_VOLUME_MAX_PATH = 3.0;
const int GLASS_VOLUME_NEIGHBORS = 3;
const float GLASS_VOLUME_SUN_G = 0.7;
#if TRANSLUCENT_BLOCK_DETAIL_QUALITY == 1
const int GLASS_VOLUME_LAYERS = 3;
#else
const int GLASS_VOLUME_LAYERS = 2;
#endif

// ゲルのモデルは外殻と内側の立方体を持つ。芯に外殻と同じ厚みを重ねると中央が濁る
bool isGlassVolumeShell(vec3 voxel, vec3 face) {
    vec3 local = fract(voxel - face * GLASS_FACE_INSET);
    return dot(local - 0.5, face) > 0.5 - 2.0 * GLASS_FACE_INSET;
}

float glassVolumePath(int id, vec3 local, ivec3 cell, vec3 ray) {
    ivec3 dir = mix(ivec3(-1), ivec3(1), greaterThanEqual(ray, vec3(0.0)));
    vec3 stepT = 1.0 / max(abs(ray), vec3(EPS));
    vec3 exitT = mix(local, 1.0 - local, greaterThanEqual(ray, vec3(0.0))) * stepT;
    // 視線が横のセルへ抜ける場合も追う。面の直裏だけ数えると平らな氷面でもセルの境に濃さの段が出る
    for (int i = 0; i < GLASS_VOLUME_NEIGHBORS; ++i) {
        float t = minOf(exitT);
        if (t >= GLASS_VOLUME_MAX_PATH) break;
        bvec3 crossed = equal(exitT, vec3(t));
        cell += mix(ivec3(0), dir, crossed);
        if (!isInVoxelVolume(cell) || fetchVoxelBlockId(cell) != id) return t;
        exitT += mix(vec3(0.0), stepT, crossed);
    }
    return min(GLASS_VOLUME_MAX_PATH, minOf(exitT));
}

#if TRANSLUCENT_BLOCK_MATERIAL == 2
// 2x2 テクセルの区画の平均。区画を固定すると、画素が 1 テクセルより粗い所でも同じ位置は毎フレーム同じ値になる
float glassVolumeCoarseBubble(int i, ivec2 t) {
    ivec2 a = t & ~1;
    return 0.25 * (glassSpriteBubble(glassSpriteWord(i, a)) + glassSpriteBubble(glassSpriteWord(i, a + ivec2(1, 0)))
        + glassSpriteBubble(glassSpriteWord(i, a + ivec2(0, 1))) + glassSpriteBubble(glassSpriteWord(i, a + 1)));
}
#endif

float glassVolumeSunVisibility(vec3 center, vec3 sunDir) {
#ifdef HAS_SUN_SHADOWS
    // 自分の透過は吸収の式で求めるので、影マップは不透明物だけを 1 回読む
    vec3 uvz = playerToShadowScreen(center + sunDir * GLASS_FACE_INSET);
    if (all(greaterThan(uvz, vec3(0.0))) && all(lessThan(uvz, vec3(1.0)))) {
        return shadowCompareBilinear(shadowtex1, uvz.xy, uvz.z);
    }
#endif
    return 1.0;
}

vec4 shadeGlassVolume(int id, vec3 position, vec3 voxel, vec3 face, vec3 normal, vec3 viewDir, vec2 lightmap, float footprint2, bool fromWater) {
    float ior = glassOpticalIor(id);
    // 水と氷の屈折率は近い。水中は幾何の面に合わせ、法線の細部が臨界角をまたいで厚みが跳ぶのを防ぐ
    if (fromWater) normal = face;
    vec3 ray = refract(-viewDir, normal, (fromWater ? WATER_IOR : 1.0) / ior);
    if (dot(ray, ray) == 0.0) return vec4(0.0);
    ivec3 cell = ivec3(floor(voxel - face * GLASS_FACE_INSET));
    vec3 local = saturate(voxel - vec3(cell));
    float path = glassVolumePath(id, local, cell, ray);
    float layerSize = path / float(GLASS_VOLUME_LAYERS);

    vec3 center = position + ray * (path * 0.5);
    vec3 ambient = vec3(minAmbientIrradiance());
#ifdef HAS_SKY
    ambient += frameData.skySH[0].rgb * (SH_Y0 * SH_COS_A0 * skylightCurve(lightmap.y));
#endif
    // floodfill は内部の 1 点だけをハードウェア補間し、体積内の灯りを等方に散らす
    ambient += mix(blockLightmapFallback(lightmap.x), sampleFloodfillVolume(center), floodCoverage(center)) + getHandLightFill(center);
    ambient *= RCP_PI;

    LightSample sun = getCelestialLight();
    float sunCos = dot(sun.direction, face);
    float sunVis = glassVolumeSunVisibility(center, sun.direction);
    vec3 direct = sun.irradiance * (mix(1.0, sunVis, celestialShadowStrength()) * getCloudShadow(center) * sunSkylightGate(lightmap.y));
    direct *= phaseHG(clamp(dot(ray, sun.direction), -1.0, 1.0), GLASS_VOLUME_SUN_G);
    // 入射側までの距離は面に平行な層で近似し、かすめる光は横からも入るので上限を置く
    float sunPathScale = abs(dot(ray, face)) / max(abs(sunCos), EPS);

    vec3 sigmaA = glassVolumeAbsorption(id);
    float baseScatter = id == BLOCK_ICE ? 0.045 : 0.075;
    float viewT = 1.0;
    vec3 viewAbsorption = exp(-sigmaA * (0.5 * layerSize));
    vec3 absorptionStep = viewAbsorption * viewAbsorption;
    vec3 radiance = vec3(0.0);
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    const float bubbleTexel = 1.0 / float(GLASS_SPRITE_SIDE);
    const float bubbleScatter = 0.55;
    float bubbleDetail = id == BLOCK_ICE ? 1.0 - smoothstep(sqr(0.4 * bubbleTexel), sqr(bubbleTexel), footprint2) : 0.0;
    // 1 テクセルの模様が画素に潰れた後も、2x2 テクセルの平均の模様を残してから平均の濁りへ移す
    // 平均へ寄せないと遠くの氷だけ素通しになる
    float bubbleCoarse = id == BLOCK_ICE ? 1.0 - smoothstep(sqr(1.5 * bubbleTexel), sqr(3.0 * bubbleTexel), footprint2) : 0.0;
    float bubbleMean = id == BLOCK_ICE ? glassSpriteMeanBubble(GLASS_ICE_SPRITE) : 0.0;
    vec3 U = face.y != 0.0 ? vec3(1.0, 0.0, 0.0) : vec3(face.z, 0.0, -face.x);
    vec3 W = cross(U, face);
    // 周期は 1 ブロック、層をずらす位相はワールドに固定し、セル単位の乱数で切り替えない
    vec2 uv = vec2(dot(voxel, U), dot(voxel, W));
    vec2 uvRay = vec2(dot(ray, U), dot(ray, W));
#endif
    for (int layer = 0; layer < GLASS_VOLUME_LAYERS; ++layer) {
        float distance = (float(layer) + 0.5) * layerSize;
        float sigmaS = baseScatter;
#if TRANSLUCENT_BLOCK_MATERIAL == 2
        float bubble = bubbleMean;
        if (bubbleCoarse > 0.0) {
            vec2 p = uv + uvRay * distance;
            if (layer == 0) p += vec2(0.14, 0.29);
            else if (layer == 1) p = vec2(-p.y, p.x) + vec2(0.37, 0.61);
            else p = -p + vec2(0.71, 0.24);
            ivec2 texel = glassSpriteTexel(fract(p));
            float pattern = bubbleDetail < 1.0 ? glassVolumeCoarseBubble(GLASS_ICE_SPRITE, texel) : 0.0;
            if (bubbleDetail > 0.0) pattern = mix(pattern, glassSpriteBubble(glassSpriteWord(GLASS_ICE_SPRITE, texel)), bubbleDetail);
            bubble = mix(bubbleMean, pattern, bubbleCoarse);
        }
        sigmaS += bubbleScatter * bubble;
#endif
        float stepT = exp(-sigmaS * layerSize);
        float weight = viewT * (1.0 - stepT);
        float sunPath = min((sunCos >= 0.0 ? distance : path - distance) * sunPathScale, GLASS_VOLUME_MAX_PATH);
        vec3 sunExtinction = exp(-(sigmaA + sigmaS) * sunPath);
        // 等方光は、散乱アルベドに応じて中で回り込む分を少し残す
        vec3 ambientTint = mix(viewAbsorption, sigmaS / (sigmaS + sigmaA), 1.0 - viewT * stepT);
        radiance += weight * (ambient * ambientTint + direct * viewAbsorption * sunExtinction);
        viewT *= stepT;
        viewAbsorption *= absorptionStep;
    }
    // colortex4 と 14 は既定のブレンドで乗算される。背景の吸収は合成パスが 1 度だけ掛ける
    float opacity = 1.0 - viewT;
    return vec4(radiance / max(opacity, EPS), opacity);
}
#endif

#endif
