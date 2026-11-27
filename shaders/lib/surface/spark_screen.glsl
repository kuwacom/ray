#ifndef SURFACE_SPARK_SCREEN_GLSL
#define SURFACE_SPARK_SCREEN_GLSL

//@include "/lib/buffers/firework_light.glsl"
//@include "/lib/buffers/surface_layers.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/transforms.glsl"

#ifdef FIREWORK_GLOW
// 深度テストではガラスの裏の粒が落ちるため、粒だけを別の層に取る。順序に関係なく手前を残せるよう、上位 12 bit は反転した対数深度
const float SPARK_DEPTH_LOG_MIN = -5.0;
const float SPARK_DEPTH_LOG_SPAN = 18.0;
const float SPARK_DEPTH_MAX = 4094.0;
// 加算する発光を共有指数で持ち、明るい芯より暗い縁でも色を落とさない
const float SPARK_EXP_MIN = -11.0;
const vec3 SPARK_RGB_MAX = vec3(31.0, 63.0, 31.0);

int sparkScreenIndex(ivec2 texel) { return surfaceLayerIndex(texel, int(RAY_BLOCK_REFLECTIONS >= 2)); }

#ifdef SSBO_SURFACE_LAYERS_WRITE
void recordSparkScreen(ivec2 texel, float viewDepth, vec3 radiance) {
    vec3 c = radiance / getVisibleEmissionLuminance();
    float e = clamp(ceil(log2(max(maxOf(c), exp2(SPARK_EXP_MIN)))), SPARK_EXP_MIN, SPARK_EXP_MIN + 15.0);
    uvec3 rgb = uvec3(round(SPARK_RGB_MAX * saturate(c * exp2(-e))));
    uint z = 1u + uint(round((1.0 - saturate((log2(viewDepth) - SPARK_DEPTH_LOG_MIN) / SPARK_DEPTH_LOG_SPAN)) * SPARK_DEPTH_MAX));
    uint data = (z << 20u) | (uint(e - SPARK_EXP_MIN) << 16u) | (rgb.r << 11u) | (rgb.g << 5u) | rgb.b;
    atomicMax(surfaceLayers.pixels[sparkScreenIndex(texel)], data);
}
#endif

uint readSparkScreen(ivec2 texel) { return surfaceLayers.pixels[sparkScreenIndex(texel)]; }

float sparkViewDepth(uint data) {
    float z = float((data >> 20u) - 1u) / SPARK_DEPTH_MAX;
    return exp2(SPARK_DEPTH_LOG_MIN + SPARK_DEPTH_LOG_SPAN * (1.0 - z));
}

vec3 sparkRadiance(uint data) {
    vec3 rgb = vec3((data >> 11u) & 31u, (data >> 5u) & 63u, data & 31u);
    return rgb / SPARK_RGB_MAX * (exp2(float((data >> 16u) & 15u) + SPARK_EXP_MIN) * getVisibleEmissionLuminance());
}
#endif

#endif
