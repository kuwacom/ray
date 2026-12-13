/*
 * 写実の雨粒と雨の跳ねを照らす光 (sky モジュール。gbuffers_weather と雨の跳ねの composite3 が読む)
 * 水滴は屈折で前へ強く散らす: 光源を背にした粒 (逆光) は真横の約 500 倍、順光の約 160 倍明るい。位相は HG g=0.7 が 0〜50 度でよく合う
 * 設置した光源は floodfill に向きが無いので、粒から各光源への遮りを調べ、その向きで位相を掛け直す
 * 数値の出典は docs/reference/techniques/rain-snow-weather.md
 */
#ifndef SKY_PRECIPITATION_LIGHT_GLSL
#define SKY_PRECIPITATION_LIGHT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/floodfill.glsl"
//@include "/lib/light/hand_light.glsl"
//@include "/lib/light/light_bins.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/sky/fog.glsl"

#if RAIN_PARTICLES_MODE == 1 || defined RAIN_SPLASH
const float RAIN_DROP_PHASE_G = 0.7;
/*
 * 逆光の側だけ物理の位相 (1) より白く寄せる。物理どおりでは光の中の雨が暗すぎる (ゲームの雨の経験則)
 * 順光・横は寄せない。光源を背にした雨は現実でもほとんど見えない
 */
const float RAIN_SCATTER_GAIN = 1.6;
// 雨粒を照らす光源の数 (ビンの先頭 = 重要度の高い順から)
const uint RAIN_LAMP_LIGHTS = 2u;

// 雨粒の散乱の位相 (1/sr)。光源と視線が一直線 (cosTheta = 1) で最大
float rainDropPhase(float cosTheta) {
    return phaseHG(cosTheta, RAIN_DROP_PHASE_G) * (1.0 + (RAIN_SCATTER_GAIN - 1.0) * saturate(cosTheta));
}

#if RAIN_PARTICLES_MODE == 1
vec3 rainSkyRadiance(vec3 skyIrradiance, float rayY) {
    const float RAIN_SKY_DAY = 0.12;
    const float RAIN_SKY_DOWN_GAIN = 2.6;
    // 暗い空は粒の屈折で拾いやすくする。固定照度は足さないので、空の色と露出に従う
    float night = smoothstep(0.50, 0.59, sunAngle) * (1.0 - smoothstep(0.91, 1.0, sunAngle));
    // 見下ろす先の面も空の光を受けるので、それに埋もれやすい短い滴を少し持ち上げる
    float gain = mix(1.0, RAIN_SKY_DOWN_GAIN, smoothstep(0.70, 0.95, -rayY));
    return skyIrradiance * (RCP_PI * (RAIN_SKY_DAY + night * RAIN_NIGHT_VISIBILITY * gain));
}

#ifdef HAND_LIGHT
bool rainLampBlocked(vec3 fromVoxel, vec3 lightVoxel);

#if defined PRECIP_FLAKES && SNOW_PARTICLES_MODE == 1
vec3 rainHandRadiance(vec3 dropPos, vec3 dir, bool snow) {
#else
vec3 rainHandRadiance(vec3 dropPos, vec3 dir) {
#endif
    const float RAIN_HAND_BACKSCATTER = 0.058;
    const vec2 RAIN_HAND_FADE = vec2(1.5, 4.0);
    vec3 radiance = vec3(0.0);
    int handCount = heldBlockLightValue2 > 0 ? 2 : 1;
    for (int i = 0; i < handCount; i++) {
        bool mainHand = i == 0;
        if ((mainHand ? heldBlockLightValue : heldBlockLightValue2) <= 0) continue;
        HandLight h = handLightAt(mainHand);
        vec3 toLight = h.pos - dropPos;
        float dist = length(toLight);
        if (dist >= min(h.range, RAIN_HAND_FADE.y)) continue;
        if (rainLampBlocked(playerToVoxel(dropPos), playerToVoxel(h.pos))) continue;
        float phase = rainDropPhase(dot(dir, toLight) / max(dist, EPS));
        // 手の光はカメラとほぼ同じ向きにあるので、数ブロックの範囲だけ順光の戻りを補う
        phase += RAIN_HAND_BACKSCATTER * (1.0 - smoothstep(RAIN_HAND_FADE.x, RAIN_HAND_FADE.y, dist));
#if defined PRECIP_FLAKES && SNOW_PARTICLES_MODE == 1
        if (snow) phase = RCP_PI * (1.0 - smoothstep(RAIN_HAND_FADE.x, RAIN_HAND_FADE.y, dist));
#endif
        radiance += handLightIrradiance(h, dist) * phase;
    }
    return radiance;
}
#endif
#endif

// 回り込んだ光や別の灯りも floodfill には入るので、色を足す前に光源ごとに遮りを調べる
bool rainLampBlocked(vec3 fromVoxel, vec3 lightVoxel) {
    ivec3 cell = ivec3(floor(fromVoxel));
    ivec3 target = ivec3(floor(lightVoxel));
    vec3 delta = lightVoxel - fromVoxel;
    ivec3 stepCell = ivec3(sign(delta));
    vec3 stride = 1.0 / max(abs(delta), vec3(1e-6));
    vec3 edge = mix(fract(fromVoxel), 1.0 - fract(fromVoxel), greaterThan(delta, vec3(0.0)));
    vec3 next = mix(edge * stride, vec3(2.0), equal(stepCell, ivec3(0)));
    // 光源自身のセルと、辺に触れただけで通過しないセルは遮りに数えない
    while (cell != target && isInVoxelVolume(cell)) {
        int id = fetchVoxelBlockId(cell);
        if (id != BLOCK_AIR && (isVoxelOpaque(id) || isShapeOccluderWithoutTrace(id))) return true;
        float t = min(next.x, min(next.y, next.z));
        if (t >= 1.0) break;
        bvec3 crossed = lessThanEqual(next, vec3(t));
        cell += ivec3(crossed) * stepCell;
        next += vec3(crossed) * stride;
    }
    return false;
}

// 開けた所でも floodfill は解析の照度の数十分の 1 (撮影で確かめた)。可視光源の明るさを以前と同じ比で補う
const float RAIN_LAMP_FLOOD_GAIN = 64.0;
const float RAIN_EMITTER_FILTER_RANGE = 1.5;

// 粒の中心で floodfill を読む (面の押し出しや背景のライトマップは使わない)
#if defined PRECIP_FLAKES && SNOW_PARTICLES_MODE == 1
vec3 rainLampRadiance(vec3 playerPos, vec3 V, bool snow) {
#else
vec3 rainLampRadiance(vec3 playerPos, vec3 V) {
#endif
    vec3 fromVoxel = playerToVoxel(playerPos);
    if (!isInVoxelVolume(fromVoxel)) return vec3(0.0);
    // 細かい窓の中のビンだけを読む (lightBinIndex などは窓の外のビンの分岐も展開する)。溢れたビンの境界の重みも掛けない
    ivec3 b = lightBinCoord(ivec3(fromVoxel));
    int bin = b.x + b.y * LIGHT_BIN_GRID.x + b.z * LIGHT_BIN_GRID.x * LIGHT_BIN_GRID.y;
    uint n = min(lightBins.binCount[bin], RAIN_LAMP_LIGHTS);
    if (n == 0u) return vec3(0.0);
#ifdef FLOODFILL
    vec3 direct = vec3(0.0);
    float nearestLight = RAIN_EMITTER_FILTER_RANGE;
#endif
    vec3 scattered = vec3(0.0);
    for (uint k = 0u; k < n; k++) {
        LightInstance L = globalLights.lights[int(lightBins.binLights[uint(bin * LIGHT_BIN_STRIDE) + k] & LIGHT_KEY_INDEX_MASK)];
        vec3 toLight = L.posRadius.xyz - fromVoxel;
        float dist = length(toLight);
#if defined PRECIP_FLAKES && SNOW_PARTICLES_MODE == 1
        // 雪片は逆光でも水滴ほど遠くの灯りを拾わないので、影を辿るのは灯りの周囲だけ
        const vec2 SNOW_LIGHT_RANGE = vec2(3.0, 4.5);
        if (snow && dist >= SNOW_LIGHT_RANGE.y) continue;
#endif
        if (dist >= L.posRadius.w || rainLampBlocked(fromVoxel, L.posRadius.xyz)) continue;
        // ランタンの窓・たいまつの棒の陰は掛けない (雨粒の照り方への効きが小さく、展開が増える)
        vec3 E = L.colorSize.rgb * lightFalloff(dist, L.posRadius.w);
#if defined PRECIP_FLAKES && SNOW_PARTICLES_MODE == 1
        if (snow) E *= 1.0 - smoothstep(SNOW_LIGHT_RANGE.x, SNOW_LIGHT_RANGE.y, dist);
#endif
#ifdef FLOODFILL
        direct += E;
        nearestLight = min(nearestLight, dist);
#endif
#if defined PRECIP_FLAKES && SNOW_PARTICLES_MODE == 1
        // 雪片は横からでも白く見える。逆光の山は水滴より弱い
        float phase = rainDropPhase(dot(V, toLight) / max(dist, EPS));
        scattered += E * (snow ? mix(RCP_PI, phase, 0.16) : phase);
#else
        scattered += E * rainDropPhase(dot(V, toLight) / max(dist, EPS));
#endif
    }
#ifdef FLOODFILL
    float directLum = luminance(direct);
    if (directLum <= 0.0) return scattered;
    float requiredFlood = max(directLum, 1e-8 * PHYSICAL_DARKEST) / RAIN_LAMP_FLOOD_GAIN;
    float flood = luminance(sampleFloodRaw(fromVoxel));
    // 飽和した所では補間をやり直しても可視率 1。固体の発光セルが混ざる光源のすぐ横と、影の縁だけ手動で補間する
    if (flood < requiredFlood || nearestLight < RAIN_EMITTER_FILTER_RANGE) flood = luminance(sampleFloodFiltered(fromVoxel));
    scattered *= saturate(flood / requiredFlood);
#endif
    return scattered;
}

#ifdef WORLD_OVERWORLD
// 近くの粒に届くまでの減衰だけを入れる。背景までマーチした透過率を使うと、同じ灯りの雨が空と地形の境で変わる
vec3 rainParticleTransmission(vec3 playerPos, float dist) {
    const float RAIN_LOCAL_EXTINCTION = 0.012;
    float outdoor = fogCameraOutdoor();
    vec3 aerial = fogAerialExtinction(cameraPosition.y, cameraPosition.y + playerPos.y) * outdoor;
    float local = RAIN_LOCAL_EXTINCTION * rainStrength * LOOK_FOG_DENSITY * outdoor + fogCaveExtinction(outdoor);
    float blind = max(blindness, darknessFactor * (0.6 + 0.4 * darknessLightFactor));
    float blindT = mix(1.0, exp(-BLINDNESS_FOG_EXTINCTION * max(dist - BLINDNESS_CLEAR_DIST, 0.0)), blind);
    return exp(-(aerial + local) * dist) * blindT;
}
#endif
#endif

#endif
