#ifndef BUFFERS_SURFACE_LAYERS_GLSL
#define BUFFERS_SURFACE_LAYERS_GLSL

//@include "/lib/common/uniforms.glsl"
//@include "/lib/settings.glsl"

#if (defined SSBO_CLEAR_GLASS && RAY_BLOCK_REFLECTIONS >= 2) || (defined SSBO_SPARK_SCREEN && defined FIREWORK_GLOW) || (defined SSBO_WATER_BEHIND_GLASS && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE)
// 1 枚ずつ露光するときの完成画像は、この領域の前でフレームをまたいで残す
#ifdef SSBO_SURFACE_LAYERS_WRITE
layout(std430, binding = 8) coherent buffer SurfaceLayersBuffer {
#else
layout(std430, binding = 8) readonly buffer SurfaceLayersBuffer {
#endif
    uint pixels[];
} surfaceLayers;

int surfaceLayerIndex(ivec2 texel, int layer) {
#if defined SHUTTER && SHUTTER_MODE == 1
    layer += 2;
#endif
    int width = int(viewWidth);
    return (layer * int(viewHeight) + texel.y) * width + texel.x;
}
#endif

#endif
