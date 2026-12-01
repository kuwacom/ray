#ifndef COMMON_GLASS_DEPTH_GLSL
#define COMMON_GLASS_DEPTH_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/ids/material_ids.glsl"

#if GLASS_MATERIAL > 0 || GLASS_REFRACTION > 0
bool isGlassMaterial(int mat) { return mat == MAT_GLASS || mat == MAT_STAINED_GLASS; }
#endif

#if GLASS_MATERIAL > 0
bool glassUsesBackgroundDepth(float encoded) {
    uint data = uint(round(encoded * UNORM16_MAX));
    return translucentHasBackgroundDepth(data) && isGlassMaterial(int(data & 255u));
}

float glassBackgroundDepth(ivec2 texel, float surfaceDepth) {
    if (surfaceDepth >= 1.0) return surfaceDepth;
    float encoded = texelFetch(colortex5, texel, 0).a;
    return glassUsesBackgroundDepth(encoded) ? texelFetch(depthtex1, texel, 0).r : surfaceDepth;
}
#endif

#endif
