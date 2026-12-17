#ifndef SKY_RAIN_FOCUS_GLSL
#define SKY_RAIN_FOCUS_GLSL

//@include "/lib/post/camera.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/post/post_constants.glsl"

// 半透明の粒は背景の深度を書き換えない。重ねる前に筋の中心までの距離で錯乱円を決める
float rainBlurRadius(float dist) {
    return abs(circleOfConfusion(dist, cameraFocusDistance()));
}

// 前ボケ層に完全に移る面だけ、元の輪郭ではなくぼけた被覆率で奥の雨を隠す
bool rainDofForeground(float depth) {
    float fullRadius = DOF_SAMPLE_SPACING * viewHeight / REFERENCE_HEIGHT;
    return circleOfConfusion(linearizeDepth(depth), cameraFocusDistance()) < -fullRadius;
}

// 雨の板は何枚も重なるので、同じ面の錯乱円を繰り返し求めず、前景に入る境界を頂点で深度に戻す
float rainForegroundDepth() {
    float f = cameraFocalLength();
    float closest = f * CAMERA_MIN_DIST_RATIO;
    #ifdef LENS_TELESCOPE
    float focus = far * 4.0;
    #else
    float focus = cameraFocusDistance();
    #endif
    float s = max(focus * CAMERA_BLOCK_TO_MM, closest);
    #ifdef DOF_TRACE_ACTIVE
    #define RAIN_FULL_RADIUS DOF_FOCUS_FOOTPRINT.y
    #else
    #define RAIN_FULL_RADIUS DOF_SAMPLE_SPACING
    #endif
    float diameter = 2.0 * DOF_SENSOR_HEIGHT * RAIN_FULL_RADIUS / REFERENCE_HEIGHT;
    float d = s / (1.0 + diameter * (s - f) / (cameraApertureDiameter() * f));
    if (d <= closest || dofMaxRadius() <= RAIN_FULL_RADIUS * viewHeight / REFERENCE_HEIGHT) return 0.0;
    #undef RAIN_FULL_RADIUS
    vec4 clip = gbufferProjection * vec4(0.0, 0.0, -d / CAMERA_BLOCK_TO_MM, 1.0);
    return 0.5 * (clip.z / clip.w + 1.0);
}

#endif
