#ifndef BUFFERS_CLEAR_GLASS_GLSL
#define BUFFERS_CLEAR_GLASS_GLSL

//@include "/lib/common/common.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"

#if defined SSBO_CLEAR_GLASS && RAY_BLOCK_REFLECTIONS >= 2
// シャッターの完成画像がある時は、その永続領域の後ろに毎フレームの窓の深度を置く
#ifdef SSBO_CLEAR_GLASS_WRITE
layout(std430, binding = 8) coherent buffer ClearGlassBuffer {
#else
layout(std430, binding = 8) readonly buffer ClearGlassBuffer {
#endif
    uint surfaces[];
} clearGlass;

int clearGlassIndex(ivec2 texel) {
    int index = texel.y * int(viewWidth) + texel.x;
#if defined SHUTTER && SHUTTER_MODE == 1
    index += 2 * int(viewWidth) * int(viewHeight);
#endif
    return index;
}

// atomicMax で描画順によらず一番手前を取るため、上位 24 bit を逆順の深度にする
const float CLEAR_GLASS_DEPTH_MAX = 16777215.0;

uint encodeClearGlass(float depth, vec3 normal, vec2 lightmap) {
    vec3 a = abs(normal);
    int axis = a.x > max(a.y, a.z) ? 0 : a.y > a.z ? 1 : 2;
    uint face = uint(2 * axis + int(normal[axis] > 0.0));
    uint sky = uint(round(lightmap.y * 15.0));
    uint lit = uint(lightmap.x > 0.0);
    return (uint((1.0 - depth) * CLEAR_GLASS_DEPTH_MAX) << 8u) | (sky << 4u) | (face << 1u) | lit;
}

#ifdef SSBO_CLEAR_GLASS_WRITE
void recordClearGlass(ivec2 texel, float depth, int id, vec3 viewPos, vec3 normal, vec2 lightmap) {
    if ((isGlassBlock(id) || isGlassPaneBlock(id)) && length(viewPos) < REFLECT_LIGHT_RECEIVER_RANGE
            && dot(normal, viewToPlayerDir(viewPos)) < 0.0) {
        atomicMax(clearGlass.surfaces[clearGlassIndex(texel)], encodeClearGlass(depth, normal, lightmap));
    }
}
#endif

float clearGlassDepth(uint data) { return 1.0 - float(data >> 8u) / CLEAR_GLASS_DEPTH_MAX; }

vec3 clearGlassNormal(uint data) {
    vec3 n = vec3(0.0);
    n[int((data >> 2u) & 3u)] = (data & 2u) != 0u ? 1.0 : -1.0;
    return n;
}
#endif
#endif
