#ifndef BUFFERS_WATER_BEHIND_GLASS_GLSL
#define BUFFERS_WATER_BEHIND_GLASS_GLSL

//@include "/lib/buffers/surface_layers.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/ids/material_ids.glsl"

#if defined SSBO_WATER_BEHIND_GLASS && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
int waterBehindGlassIndex(ivec2 texel) {
    int layer = 0;
    #if RAY_BLOCK_REFLECTIONS >= 2
        layer++;
    #endif
    #ifdef FIREWORK_GLOW
        layer++;
    #endif
    return surfaceLayerIndex(texel, layer);
}

#ifdef SSBO_SURFACE_LAYERS_WRITE
void recordWaterBehindGlass(ivec2 texel, float viewDepth, vec2 octNormal, float skylight) {
    // 同じ画素を描く水面の順に依存せず、深度と法線を一度に残す。遠景でも画面深度より精度を保てるようカメラ空間で詰める
    uint depth = packHalf2x16(vec2(viewDepth, 0.0));
    uvec2 oct = uvec2(round(octNormal * 63.0));
    uint sky = uint(round(skylight * 15.0));
    uint data = ((65535u - depth) << 16u) | (sky << 12u) | (oct.y << 6u) | oct.x;
    atomicMax(surfaceLayers.pixels[waterBehindGlassIndex(texel)], data);
}
#endif

bool readWaterBehindGlass(ivec2 texel, float opaqueDepth, inout float depth, inout vec3 normal, inout vec2 lm, inout int material) {
    if (isEyeInWater != 0 || (material != MAT_GLASS && material != MAT_STAINED_GLASS && material != MAT_ICE && material != MAT_SLIME_HONEY)) return false;
    uint data = surfaceLayers.pixels[waterBehindGlassIndex(texel)];
    if (data == 0u) return false;
    float viewDepth = unpackHalf2x16(65535u - (data >> 16u)).x;
    float waterDepth = viewToScreen(vec3(0.0, 0.0, -viewDepth)).z;
    if (waterDepth < depth || waterDepth >= opaqueDepth) return false;
    depth = waterDepth;
    normal = octDecode(vec2(uvec2(data, data >> 6u) & 63u) / 63.0);
    lm.y = float((data >> 12u) & 15u) / 15.0;
    material = MAT_WATER;
    return true;
}
#endif

#endif
