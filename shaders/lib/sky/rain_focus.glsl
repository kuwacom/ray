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

#endif
