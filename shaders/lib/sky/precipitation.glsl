/*
 * 雨と雪の共通の入力 (風) と、風下へ流れる雨の濃淡 (sky モジュール)。粒の形は precipitation_particles.glsl
 * 濃淡はワールド座標・時間・風向だけで決まる式で、近くの粒と奥の霞が同じ場を読む (履歴を持たない)
 * 考え方と数値の出典は docs/ideas/rain-snow-realism.md
 */
#ifndef SKY_PRECIPITATION_GLSL
#define SKY_PRECIPITATION_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"

#if defined RAIN_BANDS || RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
// 風向は低層の雲と同じ (0 度が +X、角度が増えると +Z)。地表の風の強さは雷雨で強める
const vec2 PRECIP_WIND_DIR = vec2(cos(radians(float(CLOUD_LOW_WIND_ANGLE))), sin(radians(float(CLOUD_LOW_WIND_ANGLE))));
const float PRECIP_THUNDER_WIND_GAIN = 1.5;

vec2 precipitationWind() {
    return PRECIP_WIND_DIR * (WEATHER_WIND_SPEED * (1.0 + PRECIP_THUNDER_WIND_GAIN * thunderStrength));
}

#if RAIN_PARTICLES_MODE == 1
const vec2 RAIN_STREAK_RANGE = vec2(8.0, 11.0);
#define RAIN_SLOTS_PER_METRE 30.0
#ifdef RAIN_WIND_OCCLUSION
#define RAIN_WIND_TRACE_HEIGHT 12.0
#endif

// x は尾の長さ、y は被覆。別の層は、この両方で減った分を補う
vec2 rainBoardWeight(float pole, float axial) {
    float endOn = smoothstep(0.8, 0.97, axial);
    float zenith = smoothstep(0.75, 0.99, pole);
    return vec2(mix(1.0, 0.15, max(endOn, zenith)), mix(1.0, 0.25, endOn) * mix(1.0, 0.30, zenith));
}
#endif

#if RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
uint precipColumnSeed(ivec2 cell) {
    return (uint(cell.x + 32768) * 73856093u) ^ (uint(cell.y + 32768) * 19349663u);
}
#endif

#ifdef RAIN_BANDS
/*
 * 濃淡の場 m (平均 1)。風と直角に少し長い斑を風下へ運ぶ
 * 上の方ほど風下へ先行させ、幕を斜めにする (固定の傾き。高さの基準はワールドに固定)
 * footprint: 評価する点の広がり (m)。格子より粗く読む所は濃淡を弱めて平均に戻す
 */
const float RAIN_BANDS_SLANT = 0.3;
const float RAIN_BANDS_SLANT_BASE = 64.0;
const float RAIN_BANDS_SIGMA = 0.15;   // 値ノイズの標準偏差 (平均 0.5)。単位の振れ幅に直す
const float RAIN_BAND_MIN_DENSITY = 0.60;
const float RAIN_BAND_MAX_DENSITY = 1.40;
// frameTimeCounter は 3600 秒で 0 に戻るので、最後の数秒は 0 に戻った後の位相へ寄せておく
const float RAIN_BANDS_WRAP = 3600.0;
const float RAIN_BANDS_WRAP_BLEND = 6.0;

float rainBandNoise(vec3 worldPos, float t) {
    vec2 q = worldPos.xz - PRECIP_WIND_DIR * (RAIN_BANDS_SPEED * t + RAIN_BANDS_SLANT * (RAIN_BANDS_SLANT_BASE - worldPos.y));
    vec2 along = vec2(dot(q, PRECIP_WIND_DIR), dot(q, vec2(-PRECIP_WIND_DIR.y, PRECIP_WIND_DIR.x)));
    return valueNoise3d(vec3(along.x, along.y / 1.5, worldPos.y) / float(RAIN_BANDS_SCALE));
}

float rainBandDensity(vec3 worldPos, float footprint) {
    float amp = RAIN_BANDS_STRENGTH * saturate(1.0 - footprint / (2.0 * float(RAIN_BANDS_SCALE)));
    // 遠くの霧を読む大きな区間では濃淡が平均に戻るので、格子を引かない
    if (amp <= 0.0) return 1.0;
    float t = frameTimeCounter;
    float wrap = smoothstep(RAIN_BANDS_WRAP - RAIN_BANDS_WRAP_BLEND, RAIN_BANDS_WRAP, t);
    // 回数の決まらないループにして、ノイズの本文を 1 つだけ展開する (霧のマーチの中でも呼ぶので、2 つ並べるとリンクが重くなる)
    int count = wrap > 0.0 ? 2 : 1;
    float n = 0.0;
    for (int i = 0; i < count; i++) n += rainBandNoise(worldPos, t - RAIN_BANDS_WRAP * float(i)) * (i == 0 ? 1.0 - wrap : wrap);
    return clamp(1.0 + amp * (n - 0.5) / RAIN_BANDS_SIGMA, 0.0, 2.0);
}
#endif
#endif

#endif
