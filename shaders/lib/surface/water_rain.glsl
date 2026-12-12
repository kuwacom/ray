#ifndef SURFACE_WATER_RAIN_GLSL
#define SURFACE_WATER_RAIN_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_lod.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/common/rain_impact.glsl"
//@include "/lib/buffers/rain_roof.glsl"

#if defined HAS_SKY && WATER_RAIN_RIPPLE_COUNT > 0
// セル全体に落とす。半径と 1 波長の和をセル幅に収め、隣の 8 セルから届く輪も拾う
const float WATER_DROP_CELL = 0.18;
const float WATER_DROP_RATE = 26.5 * float(WATER_RAIN_RIPPLE_COUNT);
const float WATER_DROP_LENGTH = 0.0628;
const float WATER_DROP_REACH = 0.11;
const float WATER_DROP_SLOPE = 0.65;
const int WATER_DROP_STREAMS = (WATER_RAIN_RIPPLE_COUNT + 1) / 2;
const vec2 WATER_DROP_RESOLVE = vec2(2.0, 4.0);

vec2 waterRainRipples(vec2 p, vec3 worldPos, float footprint) {
    if (footprint * WATER_DROP_RESOLVE.x >= WATER_DROP_LENGTH || WATER_RIPPLES == 0.0) return vec2(0.0);
    vec2 q = p / WATER_DROP_CELL;
    ivec2 base = ivec2(floor(q));
    vec2 local = fract(q);
    vec2 g = vec2(0.0);
    const float cycles = WATER_DROP_RATE * WATER_DROP_CELL * WATER_DROP_CELL * RAIN_CLOCK_SECONDS / float(WATER_DROP_STREAMS);
    for (int i = 0; i < 9 * WATER_DROP_STREAMS; i++) {
        ivec2 offset = ivec2(i % 3, i / 3 % 3) - 1;
        uvec2 key = uvec2(base + offset);
        key.y ^= uint(i / 9) << 20;
        uint bits = (key.x * 0x9e3779b1u) ^ (key.y * 0x85ebca77u);
        // セルごとに周期もずらし、時計が戻る 1 時間でちょうど整数回にそろえる
        float count = round(cycles * mix(0.8, 1.2, float(bits & 255u) / 255.0));
        float t = frameTimeCounter * (count / RAIN_CLOCK_SECONDS) + float(bits >> 8) * (1.0 / 16777216.0);
        float age = fract(t) * (RAIN_CLOCK_SECONDS / count);
        if (age >= 0.47) continue;
        uint cycle = uint(floor(t)) % uint(count);
        vec3 drop = hash3(uvec3(key, cycle));
        vec2 delta = (local - vec2(offset) - drop.xy) * WATER_DROP_CELL;
        float r = length(delta);
        float progress = age / mix(0.35, 0.47, fract(drop.z * 61.0));
        float phase = (r - progress * WATER_DROP_REACH) / WATER_DROP_LENGTH;
        if (progress >= 1.0 || abs(phase) >= 1.0) continue;
        float envelope = sqr(1.0 - progress) * (1.0 - abs(phase));
        float weight = rainImpactWeight(worldPos, delta, age, drop.z);
        g += cos(phase * TAU) * (envelope * weight / max(r, 1e-4)) * delta;
    }
    float resolve = smoothstep(WATER_DROP_RESOLVE.x, WATER_DROP_RESOLVE.y, WATER_DROP_LENGTH / max(footprint, 1e-5));
    return g * (WATER_DROP_SLOPE * resolve * WATER_RIPPLES);
}
#endif

// 水の上下、反射光、透過光に同じ屋根と雪線を使う。視差で位置をずらす前の水面で判定する
#if defined HAS_SKY && defined WATER_WAVES && WATER_RAIN_RIPPLE_COUNT >= 0
float waterRainExposure(vec3 playerPos, float sky) {
    if (biome_precipitation == 0 || max(rainStrength, rainImpactMean) <= RAIN_WET_MIN) return 0.0;
    float exposure = smoothstep(0.88, 0.97, sky);
#ifdef RAIN_ROOF_COLUMNS
    ivec3 cell = ivec3(floor(playerPos + getCameraFract() - vec3(0.0, 0.01, 0.0)));
    int index = rainRoofIndex(cell.xz);
    if (index >= 0) {
        uint top = rainRoof.columns[index];
        if (top != 0u) exposure = float(top <= uint(cell.y + RAIN_ROOF_Y_BIAS));
    }
#endif
    return exposure * rainClimate(playerPos.y + cameraPosition.y);
}
#endif

vec2 waterRainAt(vec3 playerPos, float sky, float footprint) {
#if defined HAS_SKY && defined WATER_WAVES && WATER_RAIN_RIPPLE_COUNT >= 0
    float exposure = waterRainExposure(playerPos, sky);
    if (exposure <= 0.0) return vec2(0.0);
    vec2 p = rainPatternPos(playerPos.xz);
    #if WATER_RAIN_RIPPLE_COUNT > 0
        return waterRainRipples(p, playerPos + cameraPosition, footprint) * exposure;
    #else
        return rainRipples(p, rainStrength * exposure);
    #endif
#else
    return vec2(0.0);
#endif
}

/*
 * 水面の法線 (player 空間)。worldPos は cameraPosition を足したワールド座標, lod は waterLod, flow は waterFlowVelocity
 */
vec3 getWaterNormal(WaterLod lod, vec3 worldPos, vec3 geoNormal, vec2 flow, vec3 playerPos, float sky) {
#ifdef WATER_WAVES
    if (abs(geoNormal.y) <= 0.5) return waterFallNormal(worldPos, geoNormal, lod.footprint);
    mat3 basis = waterBasis(geoNormal);
    vec2 p = vec2(dot(worldPos, basis[0]), dot(worldPos, basis[1]));
    vec2 g = waterChoppy(waterWaveSumFlow(lod, p, flow)).yz;
    #ifdef HAS_SKY
        /*
         * 水中から見上げた水面 (下向きの面) にも上と同じ所に同じ波紋を出す。下向きの面の基底は z が逆 (p = (x, -z)) で、
         * 高さも下向きに測るので、p.y を戻して求めた勾配の x を反転する
         * (ワールドの xz を直に渡して上下を三項演算子で選ぶ書き方は、同じアセンブリのまま composite2.csh のリンクが 7 割延びた)
         */
        float s = geoNormal.y > 0.0 ? 1.0 : -1.0;
        g += waterRainAt(playerPos, sky, lod.footprint) * vec2(s, 1.0);
    #endif
    return normalize(basis * vec3(-g, 1.0));
#else
    return geoNormal;
#endif
}

#endif
