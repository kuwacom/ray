/*
 * 雨と雪の共通の入力 (風) と、風下へ流れる雨の濃淡 (sky モジュール)。粒の形は precipitation_particles.glsl
 * 濃淡はワールド座標・時間・風向だけで決まる式で、近くの粒と奥の霞が同じ場を読む (履歴を持たない)
 * 考え方と数値の出典は docs/ideas/rain-snow-realism.md
 */
#ifndef SKY_PRECIPITATION_GLSL
#define SKY_PRECIPITATION_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"

// 片方がバニラの粒なら、従来の距離・層数のまま描く
#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && SNOW_PARTICLES_MODE == 1
    #define PRECIP_QUALITY RAIN_PARTICLES_QUALITY
#else
    #define PRECIP_QUALITY 2
#endif

#if defined RAIN_BANDS || RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
// 風向は低層の雲と同じ (0 度が +X、角度が増えると +Z)。地表の風の強さは雷雨で強める
const vec2 PRECIP_WIND_DIR = vec2(cos(radians(float(CLOUD_LOW_WIND_ANGLE))), sin(radians(float(CLOUD_LOW_WIND_ANGLE))));
const float PRECIP_THUNDER_WIND_GAIN = 1.5;

vec2 precipitationWind() {
    return PRECIP_WIND_DIR * (WEATHER_WIND_SPEED * (1.0 + PRECIP_THUNDER_WIND_GAIN * thunderStrength));
}

#if RAIN_PARTICLES_MODE == 1
// 手前の密度を保ち、遠灯の雨への受け渡しと一緒に奥の板を減らす
#if PRECIP_QUALITY == 0
const vec2 RAIN_STREAK_RANGE = vec2(4.0, 6.0);
#elif PRECIP_QUALITY == 1
const vec2 RAIN_STREAK_RANGE = vec2(6.0, 8.0);
#else
const vec2 RAIN_STREAK_RANGE = vec2(8.0, 11.0);
#endif
#define RAIN_SLOTS_PER_METRE 30.0
#ifdef RAIN_WIND_OCCLUSION
#define RAIN_WIND_TRACE_HEIGHT 12.0
#endif

const float RAIN_CELL_HEIGHT = max(0.38, 2.0 * RAIN_STREAK_LENGTH);
const float RAIN_CELL_CHANCE = 0.40;
// 1 m³ 当たりの候補数。長い露光でも上空で確保していた 1.62 m 当たり40粒は残す
const float RAIN_VOLUME = max(RAIN_SLOTS_PER_METRE * RAIN_CELL_CHANCE / RAIN_CELL_HEIGHT, 40.0 / 1.62) * RAIN_STREAK_DENSITY;
const float RAIN_LAYER_TRAIL = 0.085;
const vec2 PRECIP_HANDOFF = vec2(0.61, 0.95);
const vec2 PRECIP_WIND_HANDOFF = vec2(0.82, 0.97);
const float PRECIP_TILE_MARGIN = 0.04;

float rainNight() {
    return smoothstep(0.50, 0.59, sunAngle) * (1.0 - smoothstep(0.91, 1.0, sunAngle));
}

// カメラを傾けても同じ視線上の粒の形と分担を変えない。落下軸に近い所は板の投影が先に潰れる
float rainLayerShare(float absY, float axial) {
    #ifdef RAIN_ZENITH_DROPS
    float endOn = smoothstep(PRECIP_WIND_HANDOFF.x, PRECIP_WIND_HANDOFF.y, axial);
    return max(smoothstep(PRECIP_HANDOFF.x, PRECIP_HANDOFF.y, absY), endOn * smoothstep(0.20, 0.60, absY));
    #else
    return 0.0;
    #endif
}

float rainApparentWidth(float diameter, float sky, float share) {
    // 露光跡が点に近づくと空を映す部分が広がる。両方の面で同じ粒径分布を使う
    return RAIN_STREAK_WIDTH * mix(diameter + sky, (diameter + 0.55) * (1.0 + 1.05 * sky), share);
}
#if SNOW_PARTICLES_MODE == 1
const vec2 SNOW_LAYER_SPEED = vec2(0.63, 1.07);
const float SNOW_TILE = 0.276;
const float SNOW_CLUMP_RATE = 0.16;
const float SNOW_PRESENCE = 0.76;
const float SNOW_VOLUME = SNOW_PRESENCE * mix(9.0, 1.0, SNOW_CLUMP_RATE) / (SNOW_TILE * SNOW_TILE);
#endif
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
