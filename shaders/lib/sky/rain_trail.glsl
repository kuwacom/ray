#ifndef SKY_RAIN_TRAIL_GLSL
#define SKY_RAIN_TRAIL_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/post/camera_exposure.glsl"

#if SNOW_PARTICLES_MODE == 1
const float PRECIP_TRAIL_TIME = 0.015;
const float SNOW_FLAKE_RADIUS = 0.019;
const float SNOW_BLUR = 0.026;
const float SNOW_NEAR = 0.30;
const float SNOW_FLUTTER_RATE = 3.5;    // 揺れの角速度 (rad/s)

float snowExposure() {
#ifdef SHUTTER
    return min(PRECIP_TRAIL_TIME, cameraShutterSpeed());
#else
    return PRECIP_TRAIL_TIME;
#endif
}

// 1〜10 mm の小粒寄りの分布。細かな結晶が集まった輪郭は実径より広く、遠くでも数画素に残す
float snowRadius(float size) {
    float diameter = mix(0.001, 0.010, size * size);
    return SNOW_FLAKE_RADIUS * sqrt(diameter / 0.010);
}

// 近くの雪片ほど焦点が外れる。面積の増加分は被覆で戻す
float snowBlur(float dist) {
    return SNOW_BLUR * (1.0 - smoothstep(SNOW_NEAR, 2.1, dist));
}

// 見下ろすと空を向いた面、見上げると光の届きにくい裏側を主に見る
float snowSkyWeight(float rayY) {
    return mix(3.8, 0.23, smoothstep(-0.18, 0.48, rayY));
}
#endif

#if RAIN_PARTICLES_MODE == 1
#if defined DOF && defined PRECIP_FLAKES
// 両端の半円も含めた被覆の積分で補正する。短い粒を線の幅だけで割ると大きな前ぼけが光りすぎる
// 半径に対する分布 k(t) ごとに、半円と直線部の重みの比は π ∫t k(t)dt / ∫k(t)dt
const float RAIN_PARABOLIC_CAP = PI * (3.0 / 8.0);
const float RAIN_SMOOTH_CAP = PI * (35.0 / 96.0);
float rainAreaRatio(float radius, float wide, float span, float cap) {
    return radius * (span + cap * radius) / (wide * (span + cap * wide));
}

// smoothstep の遷移帯の中心が線の実効半径。端の半円には遷移帯の二次モーメントも含める
float rainTrailAreaRatio(float radius, float blur, float span, float pixelWidth) {
    const float SMOOTH_VARIANCE = 1.0 / 20.0;
    float meanRadius = radius + 0.5 * blur;
    float baseArea = span * radius + HALF_PI * (sqr(radius) + SMOOTH_VARIANCE * sqr(pixelWidth));
    float softArea = span * meanRadius + HALF_PI * (sqr(meanRadius) + SMOOTH_VARIANCE * sqr(blur + pixelWidth));
    return baseArea / softArea;
}
#endif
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

// 粒の大きさのばらつきを濃さに (採否に使った乱数を [0,1) に引き伸ばして使い回す)
float rainTrailOpacity(float along, float variation) {
    const float RAIN_TAIL_FADE = 0.65;      // 尾の端で弱める割合
    return (1.0 - RAIN_TAIL_FADE * along) * (0.55 + 0.45 * variation);
}

float rainDropGlint(vec2 shape, float phase, float trail) {
    const float REFERENCE_TRAIL = 0.12;
    float dwell = shape.x / shape.y * REFERENCE_TRAIL / trail;
    return min(dwell, 2.5) * mix(0.52, 1.70, phase * phase);
}
#endif

#endif
