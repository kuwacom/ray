#ifndef POST_DOF_RAIN_GLSL
#define POST_DOF_RAIN_GLSL

//@include "/lib/common/encoding.glsl"
//@include "/lib/common/glass_depth.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/post/camera.glsl"
//@include "/lib/post/post_constants.glsl"

bool dofRainOccluder(float distanceZ) {
    float fullRadius = DOF_SAMPLE_SPACING * viewHeight / REFERENCE_HEIGHT;
    return circleOfConfusion(distanceZ, cameraFocusDistance()) < -fullRadius;
}

// 雨の描画中は現在の深度を読めないので、ガラスが前景に入るかを枠と透明部で法線の下位 1 bit で伝える
void markRainGlass(inout vec4 data, int materialId, float distanceZ) {
    if (!isGlassMaterial(materialId)) return;
    uint normalX = uint(round(data.r * UNORM16_MAX));
    data.r = float((normalX & ~1u) | uint(dofRainOccluder(distanceZ))) / UNORM16_MAX;
}

bool rainBehindGlass(vec4 data) {
    uint bits = uint(round(data.a * UNORM16_MAX));
    return isGlassMaterial(int(bits & 255u))
        && (uint(round(data.r * UNORM16_MAX)) & 1u) != 0u;
}

#endif
