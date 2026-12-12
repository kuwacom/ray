#ifndef SKY_RAIN_TRAIL_GLSL
#define SKY_RAIN_TRAIL_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/post/camera_exposure.glsl"

#if RAIN_PARTICLES_MODE == 1
// 設定の長さは大粒の上限。長時間露光で複数フレームを重ねる分はカメラ側で扱う
float rainTrailLength() {
#ifdef SHUTTER
    return min(RAIN_STREAK_LENGTH, RAIN_FALL_SPEED * cameraShutterSpeed());
#else
    return RAIN_STREAK_LENGTH;
#endif
}

// 小粒ほど終端速度が低い。径と速度の比で露光中に同じ画素を占める時間も変わる
vec2 rainDropShape(float seed) {
    float diameter = mix(0.36, 1.0, seed * seed);
    return vec2(diameter, sqrt(diameter));
}

float rainDropGlint(vec2 shape, float phase, float trail) {
    const float REFERENCE_TRAIL = 0.12;
    float dwell = shape.x / shape.y * REFERENCE_TRAIL / trail;
    return min(dwell, 2.5) * mix(0.52, 1.70, phase * phase);
}
#endif

#endif
