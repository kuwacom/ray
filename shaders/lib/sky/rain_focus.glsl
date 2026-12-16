#ifndef SKY_RAIN_FOCUS_GLSL
#define SKY_RAIN_FOCUS_GLSL

//@include "/lib/post/camera.glsl"

// 半透明の粒は背景の深度を書き換えない。混ざる前に薄レンズの半径でピント内外の二層へ振り分ける
float rainFocusShare(float viewDepth) {
    float radius = abs(circleOfConfusion(viewDepth, cameraFocusDistance()));
    return 1.0 - smoothstep(0.5, 2.0, radius);
}

#endif
