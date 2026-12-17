#ifndef POST_DOF_RAIN_GLSL
#define POST_DOF_RAIN_GLSL

//@include "/lib/common/encoding.glsl"
//@include "/lib/common/glass_depth.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/post/dof.glsl"
//@include "/lib/post/lens_optics.glsl"
//@include "/lib/common/transforms.glsl"

bool dofRainOccluder(ivec2 texel, float distanceZ) {
    if (LENS_WARP_TAA) {
        vec2 uv = lensForwardUv((vec2(texel) + 0.5) * texelSize());
        texel = clamp(ivec2(uv * viewSize()), ivec2(0), ivec2(viewSize()) - 1);
    }
    float coc = dofSignedCoc(dofField(texel), distanceZ, dofNearLimit());
    return dofNearShare(-coc) == 1.0;
}

// 雨の描画中は現在の深度を読めないので、枠と透明部に共通の前景判定を法線の下位 1 bit で伝える
void markRainGlass(inout vec4 data, int materialId, ivec2 texel, float distanceZ) {
    if (!isGlassMaterial(materialId)) return;
    uint normalX = uint(round(data.r * UNORM16_MAX));
    data.r = float((normalX & ~1u) | uint(dofRainOccluder(texel, distanceZ))) / UNORM16_MAX;
}

bool rainBehindGlass(vec4 data) {
    uint bits = uint(round(data.a * UNORM16_MAX));
    return isGlassMaterial(int(bits & 255u))
        && (uint(round(data.r * UNORM16_MAX)) & 1u) != 0u;
}

#endif
