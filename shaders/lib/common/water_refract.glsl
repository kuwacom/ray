#ifndef COMMON_WATER_REFRACT_GLSL
#define COMMON_WATER_REFRACT_GLSL

//@include "/lib/common/dimension.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/water_columns.glsl"
//@include "/lib/common/water_waves.glsl"

vec3 waterRefractLightDir(vec3 L) {
    vec2 horizontal = L.xz / WATER_IOR;
    return vec3(horizontal.x, sqrt(1.0 - dot(horizontal, horizontal)), horizontal.y);
}

// 水平面を通る光束を保ったまま、水中の面から見える光の向きに変える
void waterRefractSun(inout vec3 direction, inout vec3 irradiance, float waterDepth) {
    if (waterDepth <= 0.0 || direction.y <= 0.0) return;
    vec3 underwater = waterRefractLightDir(direction);
    irradiance *= direction.y / underwater.y;
    direction = underwater;
}

#ifdef WATER_SHADOW_WARP
const float WATER_WARP_MAX_SLOPE = 2.7;
const float WATER_WARP_MAX_DEPTH = 32.0;
const float WATER_WARP_MIN_LY = 0.05;
const float WATER_WARP_COLUMN_PUSH = 0.75;

// 影の深度の軸を使い、影の描画中と後のパスで同じ空気中の向きを使う
vec3 waterShadowLightDir() { return normalize(shadowModelViewInverse[2].xyz); }

vec2 waterWarpSlope(vec3 L) {
    float airSlope = 1.0 / max(L.y, WATER_WARP_MIN_LY);
    float waterSlope = inversesqrt(WATER_IOR * WATER_IOR - dot(L.xz, L.xz));
    vec2 delta = L.xz * (airSlope - waterSlope);
    return delta * min(1.0, WATER_WARP_MAX_SLOPE / max(length(delta), WATER_WARP_MAX_SLOPE));
}

vec3 waterShadowWarp(vec3 p, vec2 slope, float h) {
    p.xz -= slope * min(h, WATER_WARP_MAX_DEPTH);
    return p;
}

vec3 waterShadowWarpNormal(vec3 n, vec2 slope, float h) {
    if (h <= 0.0 || h >= WATER_WARP_MAX_DEPTH) return n;
    return normalize(vec3(n.x, n.y - dot(slope, n.xz), n.z));
}

vec3 waterShadowEntityVertex(vec3 p, WaterColumn c, vec2 slope) {
    return waterShadowWarp(p, slope, waterColumnDepth(c, p.y) * c.weight);
}
#endif

// 物体と影を読む側 (面・光芒・光子の出射) は同じ空間で比較する
vec3 waterShadowPoint(vec3 p, vec3 normal) {
#ifdef WATER_SHADOW_WARP
    WaterColumn c = readWaterColumn(p, p.xz + normal.xz * WATER_WARP_COLUMN_PUSH);
    float h = waterColumnDepth(c, p.y);
    if (h > 0.0) return waterShadowWarp(p, waterWarpSlope(waterShadowLightDir()), h * c.weight);
#endif
    return p;
}

#endif
