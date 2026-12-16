#ifndef SKY_RAIN_FOCUS_GLSL
#define SKY_RAIN_FOCUS_GLSL

//@include "/lib/post/camera.glsl"

// 半透明の粒は背景の深度を書き換えない。重ねる前に筋の中心までの距離で錯乱円を決める
float rainBlurRadius(float dist) {
    return abs(circleOfConfusion(dist, cameraFocusDistance()));
}

#endif
