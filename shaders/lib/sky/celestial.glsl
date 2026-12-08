/*
 * 天体: 太陽円盤・月 (位相)・星・天の川・大気光・エンドの空 (sky モジュール)
 * 月の写真以外は解析的に描く。星と天の川は太陽と一緒に回る天球座標に固定する
 */
#ifndef SKY_CELESTIAL_GLSL
#define SKY_CELESTIAL_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/common/celestial_shape.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/sky/atmosphere.glsl"

const vec3 END_SKY_COLOR = vec3(0.045, 0.030, 0.070) * PHYSICAL_DIMENSION;

// 画面 1 ピクセルの見込み角 (rad)。星と円盤の縁のアンチエイリアス幅
float skyPixelAngle() { return 2.0 / (viewHeight * gbufferProjection[1][1]); }

// 月の位相角 (0 = 満月, PI = 新月)。moonPhase: 0 満月 -> 4 新月 -> 7
float moonPhaseAngle() { return float(moonPhase) * (PI / 4.0); }

#ifndef SKY_SKIP_BACKGROUND
#if defined SKY_DRAW_BACKGROUND && defined STAR_CATALOG && defined WORLD_OVERWORLD && defined STARS
    #define SKY_USE_STAR_CATALOG
#endif
// 太陽と月の円盤の放射を照度から決める時の周縁減光 (I(mu) = 1 - u (1 - mu)) の係数
const float SUN_LIMB_DARKENING = 0.6;
const float SUN_DISK_HDR_MAX = 60000.0;
// 月面の地球照 (新月側がうっすら見える明るさ, 満月の照り返しに対する比)
const float MOON_EARTHSHINE = 0.004;
#if SUN_MOON_STYLE == 2
// 月の写真 (shaders/textures/moon_phases.png)。タイル 256 px が 4 列 x 2 行で moonPhase 0..3 / 4..7、円盤の半径は 124 px。
// 日の当たる部分の反射率 (満月の円盤の平均が 1 / MOON_PHOTO_SCALE) で、欠けた側は 0
uniform sampler2D moonPhotoTex;
const float MOON_PHOTO_SCALE = 3.0;
const float MOON_PHOTO_TILE_RADIUS = 124.0 / 256.0;
// 縁の 1 画素は円盤の外との補間で暗くなるので、半径のこの割合より外は縁の値で止める
const float MOON_PHOTO_LIMB = 0.985;
// 満地球から月へ届く照度は、地球の立体角 (約 0.00086 sr) と反射率から直射日光の数万分の数
const float MOON_PHOTO_EARTHSHINE = 0.0003;
#endif
const float STAR_GRID = 110.0;          // 天球を刻む格子の細かさ (セル 1 つに星は最大 1 個)
const float STAR_DENSITY = 0.055;       // 星があるセルの割合
const float STAR_RADIANCE = 0.03 * PHYSICAL_NIGHT_SKY;       // 最も明るい星の中心の放射
const float MILKY_WAY_RADIANCE = 4e-4 * PHYSICAL_NIGHT_SKY;
const float AIRGLOW_RADIANCE = 6e-5 * PHYSICAL_NIGHT_SKY;
#ifdef SKY_USE_STAR_CATALOG
// 実在の星では天の川も J2000 の赤道座標に置く。銀河の北極 (192.85948, +27.12825) と中心 (266.40500, -28.93617) (ERFA icrs2g)
const vec3 MILKY_WAY_EQUATORIAL_POLE = vec3(-0.86767, -0.19806, 0.45598);
const vec3 MILKY_WAY_EQUATORIAL_CORE = vec3(-0.05487, -0.87344, -0.48389);
#endif
const vec3 MILKY_WAY_POLE = vec3(0.3302, 0.5503, 0.7670); // 天球座標での銀河面の法線 (正規化済み)
const vec3 MILKY_WAY_CORE = vec3(0.9184, -0.0, -0.3954);   // 銀河中心の方向 (銀河面上)

const vec3 END_NEBULA_COLOR = vec3(0.30, 0.18, 0.55);
const vec3 END_NEBULA_COLOR_COOL = vec3(0.10, 0.20, 0.50); // 星雲の寒色側 (紫一色だと平板なので色相に幅を持たせる)
const float END_ZENITH_DARKEN = 0.3;    // 天頂の暗さ (END_SKY_COLOR に対する倍率)。地平線ほど星雲の光が積もって明るい
const float END_NEBULA_RADIANCE = 0.16 * PHYSICAL_DIMENSION; // 星雲の最も明るい所の放射 (END_NEBULA_COLOR に対する倍率)

// 視線を天球座標へ (x = 太陽方向, z = 極)。夜空が太陽と一緒に回る
vec3 toCelestial(vec3 dir) {
    vec3 pole = celestialPole();
    vec3 sunDir = getSunDir();
    vec3 e1 = sunDir - pole * dot(sunDir, pole);
    e1 /= max(length(e1), 1e-4);
    vec3 e2 = cross(pole, e1);
    return vec3(dot(dir, e1), dot(dir, e2), dot(dir, pole));
}

float skyFbm3(vec3 p, int octaves) {
    float sum = 0.0, amp = 0.5;
    for (int i = 0; i < octaves; i++) {
        sum += valueNoise3d(p) * amp;
        p = p * 2.03 + 17.1;
        amp *= 0.5;
    }
    return sum;
}

// 夜の度合い (星・天の川・大気光を出す強さ)
float skyNightFactor() { return smoothstep(0.05, -0.12, atmoSkySunMu(getSunDir().y)); }

/*
 * 太陽円盤。照度 E を円盤の立体角で割った放射に周縁減光を掛ける (円盤の積分 = E)
 * viewT: 視線方向の大気透過率 (地平線の下は 0)
 */
vec3 skySunDisk(vec3 dir, vec3 sunDir, vec3 illuminance, vec3 viewT) {
    float angle = length(dir - sunDir); // 小角では弦長 = 角度。acos より精度が高い
    float pixel = skyPixelAngle();
    float coverage = saturate((SUN_DISK_RADIUS - angle) / pixel + 0.5);
    if (coverage <= 0.0) return vec3(0.0);
    float mu = sqrt(max(1.0 - sqr(angle / SUN_DISK_RADIUS), 0.0));
    float limb = 1.0 - SUN_LIMB_DARKENING * (1.0 - mu);
    vec3 peak = illuminance * SPECULAR_DISC_PEAK / (PI * SUN_DISK_RADIUS * SUN_DISK_RADIUS) * viewT;
#if SUN_MOON_STYLE == 2
    // 実寸では正午の放射が fp16 の上限を超える。色と周縁減光を保つため円盤全体を同じ比で抑える
    peak /= max(1.0, maxOf(peak) / SUN_DISK_HDR_MAX);
#endif
    return peak * limb * coverage;
}

/*
 * 月面。Lommel-Seeliger 反射 (月の表土で満月が縁まで平らに明るい) で位相を付ける。SUN_MOON_STYLE 2 は海とクレーターを含む写真の明暗を掛ける
 * 丸い月は画面で満ち欠けが読めるように拡大し、写真の月は約 0.53 度を基準に拡大できる
 * 照度は変えず放射を面積で割るので、大きくしても月明かりの明るさは同じで、円盤はそのぶん白飛びしにくい
 * illuminanceFull: 満月時の照度 (位相の減光前)
 */
vec3 skyMoonDisk(vec3 dir, vec3 moonDir, vec3 illuminanceFull, vec3 viewT) {
    float radius = MOON_DISK_RADIUS;
    float angle = length(dir - moonDir);
    float pixel = skyPixelAngle();
    float coverage = saturate((radius - angle) / pixel + 0.5);
    if (coverage <= 0.0) return vec3(0.0);

    vec3 right = normalize(cross(moonDir, celestialPole()));
    vec3 up = cross(right, moonDir);
    vec2 p = vec2(dot(dir, right), dot(dir, up)) / radius;
    vec3 radiance = illuminanceFull / (PI * radius * radius);
    float sunY = getSunDir().y;
#if SUN_MOON_STYLE == 2
    // 写真は満ち欠けの陰影を含む。向きは画面の右 = 写真の右、極 = 写真の上
    vec2 q = p * min(1.0, MOON_PHOTO_LIMB * inversesqrt(max(dot(p, p), 1e-8)));
    vec2 tile = vec2(float(moonPhase % 4), float(moonPhase / 4));
    vec2 uv = (tile + 0.5 + vec2(q.x, -q.y) * MOON_PHOTO_TILE_RADIUS) / vec2(4.0, 2.0);
    float lit = srgbToLinear(textureLod(moonPhotoTex, uv, 0.0).rgb).r * MOON_PHOTO_SCALE;
    // 地球の位相は月と逆。満月では地球の夜側が月を向くので地球照は消える
    float earthLit = 0.5 * (1.0 - cos(moonPhaseAngle()));
    return radiance * moonPhotoDiscScale(sunY) * (lit + MOON_PHOTO_EARTHSHINE * earthLit) * viewT * coverage;
#else
    float rr = min(dot(p, p), 1.0);
    vec3 n = vec3(p, sqrt(1.0 - rr));

    float alpha = moonPhaseAngle();
    // 満ちる側と欠ける側で照らされる縁が逆になる
    vec3 l = vec3(sin(alpha), 0.0, cos(alpha));
    float mu0 = max(dot(n, l), 0.0);
    // 月面の模様 (海・クレーター) は描かず、一様な白い円盤にする。満ち欠けの陰影だけ残す
    float lit = 2.0 * mu0 / (mu0 + n.z + 1e-3);
    radiance *= mix(MOON_NIGHT_BRIGHTNESS, 1.0, moonDayMix(sunY));
    // 夜は円盤だけ明るくして白飛びさせる。地球照は暗い側の淡い円盤なので倍率を掛けない
    return radiance * (lit * moonDiscBoost(sunY, MOON_DISK_NIGHT_GAIN) + MOON_EARTHSHINE) * viewT * coverage;
#endif
}

// 星 1 セル分。明るさはべき乗分布 (暗い星ほど多い)、色は黒体放射、瞬きは地平線ほど強い
vec3 skyStarField(vec3 c, vec3 dir) {
    float band = exp(-sqr(dot(c, MILKY_WAY_POLE)) * 25.0);
    float density = STAR_DENSITY * (1.0 + 1.5 * band);
    vec3 p = c * STAR_GRID;
    ivec3 cell = ivec3(floor(p));
    vec3 h = hash3(uvec3(cell + 32768));
    if (h.x > density) return vec3(0.0);
    float rnd = h.x / density;

    // 星の中心はセルの内側半分に置き、隣のセルで切れないようにする
    vec3 starDir = normalize((vec3(cell) + 0.25 + 0.5 * vec3(h.y, h.z, fract(h.y * 7.31 + h.z * 3.17))) / STAR_GRID);
    float size = max(skyPixelAngle(), 3e-4) * 0.75;
    float profile = exp(-sqr(length(c - starDir) / size));

    float brightness = 0.015 + 0.985 * pow(1.0 - rnd, 7.0);
    float temperature = mix(3200.0, 11000.0, fract(h.y * 13.7 + h.z * 5.1));
    vec3 color = mix(vec3(1.0), blackbody(temperature), 0.6);
    float twinklePhase = fract(h.z * 31.7) * TAU;
    float twinkle = 1.0 + (0.35 + 0.4 * (1.0 - saturate(dir.y * 2.0))) * sin(frameTimeCounter * (6.0 + 5.0 * h.y) + twinklePhase) * (1.0 - brightness * 0.5);
    return color * brightness * twinkle * profile * STAR_RADIANCE;
}

vec3 skyMilkyWay(vec3 c) {
#ifdef SKY_USE_STAR_CATALOG
    float latitude = dot(c, MILKY_WAY_EQUATORIAL_POLE);
#else
    float latitude = dot(c, MILKY_WAY_POLE);
#endif
    float band = exp(-latitude * latitude / 0.03);
    if (band < 0.01) return vec3(0.0);
#ifdef SKY_USE_STAR_CATALOG
    float core = exp((dot(c, MILKY_WAY_EQUATORIAL_CORE) - 1.0) * 2.5);
#else
    float core = exp((dot(c, MILKY_WAY_CORE) - 1.0) * 2.5);
#endif
    float cloud = skyFbm3(c * 6.0, 4);
    // 中心線に沿った暗黒帯 (星間塵)
    float dust = smoothstep(0.42, 0.68, skyFbm3(c * 13.0 + 5.0, 3)) * exp(-latitude * latitude / 0.004);
    vec3 color = mix(vec3(0.72, 0.80, 1.0), vec3(1.0, 0.86, 0.66), core);
    return color * band * (0.25 + cloud) * (1.0 + 2.5 * core) * (1.0 - 0.8 * dust) * MILKY_WAY_RADIANCE;
}

// 大気光 (上空の酸素の化学発光)。地平線から少し上の緑の帯で、夜空が真っ黒にならない下地を作る
vec3 skyAirglow(vec3 dir) {
    float elevation = max(dir.y, 0.0);
    float glow = exp(-abs(elevation - 0.1) * 12.0) + 0.15;
    return vec3(0.40, 1.0, 0.55) * glow * AIRGLOW_RADIANCE;
}

/*
 * 実在の星 (STAR_CATALOG、実験的。sky モジュール)
 * 表 (shaders/textures/star_catalog.dat、tools/gen_star_catalog.py) の星を J2000 の赤道座標に置き、恒星時で回す
 * 星は点光源: 大気の外の照度 J_V = 2.54e-6 lx * 10^(-0.4 V) (Crumey 2014) を、星の画面上の位置の B スプラインで画素に配り、
 * 画素の立体角で割って放射にする。重みの和は 1 なので、サブピクセルの位置・ズームで総光量が変わらない
 * 空は TAA のジッターを掛けずに描くので、星は毎フレーム同じ画素に同じ重みで載り、履歴の平均でも消えない
 */
#ifdef SKY_USE_STAR_CATALOG
uniform sampler2D starCatalogTex;
// 表の並び (tools/gen_star_catalog.py の WIDTH・FACE_CELLS と揃える)
const int STAR_CATALOG_WIDTH = 256;
const int STAR_CATALOG_FACE_CELLS = 32;

/*
 * V 等級 0 の星の照度をシーンの照度にする倍率。Ray の照度 1 は約 8192 lx (constants.glsl)。
 * 現実の光の比の既定 (夜空 -8 段) で絶対の明るさになる。ゲーム向けの露出では夜空と同じ 2^8 倍になる
 * 肉眼風の現像は別に、点像だけの露出後の目安を与える。等級差を圧縮して暗い星を表示の黒側から持ち上げる
 */
const float STAR_ZERO_MAG_ILLUMINANCE = 2.54e-6 / 8192.0;
const float STAR_NIGHT_SKY_REFERENCE = 1.0 / 256.0;
const float STAR_DEVELOPED_ZERO_MAG = 4.2;
const float STAR_DEVELOPED_FLUX_EXPONENT = 0.75;
// これより明るい星だけ広い裾を持つ (生成側の BRIGHT_MARGIN_MIN_FLUX と揃える)
const float STAR_DEVELOPED_HALO_MIN_FLUX = 0.04;
const float STAR_DEVELOPED_HALO_OFFSET = 1.5;
// ワールドの 0 日目の 0 時 (worldTime 0 = 6 時) を 2026-01-01 にする。J2000.0 (2000-01-01 12 時) からの日数
const float STAR_EPOCH_DAYS = 9496.5;
// 2 次 B スプラインの支持域の片幅 (画素)
const float STAR_CORE_RADIUS = 1.5;

/*
 * またたき (シンチレーション)。強さの分散は小口径で (cos z)^(-11/6) に比例する (Osborn et al. 2015 Eq. 6)。
 * 天頂の標準偏差と、地平近くで飽和する上限。目が積分した後の数 Hz の揺れとして時間の値ノイズで作る
 */
const float STAR_SCINT_ZENITH = 0.08;
const float STAR_SCINT_MAX = 0.9;
const float STAR_SCINT_RATE = 7.0;
// 地平近くでは大気の分散で色ごとに揺れがずれる (秒、エアマス 1 あたり)
const float STAR_SCINT_COLOR_LAG = 0.004;
// シーイングによる像の揺れ (天頂の標準偏差 rad、約 0.5 秒角)。エアマスの 0.6 乗で大きくなる
const float STAR_SEEING_JITTER = 2.4e-6;
const float STAR_SEEING_RATE = 3.0;
const float STAR_SEEING_MIN_ALTITUDE_SIN = 0.05;
// 時間ノイズは各軸で最大 3。画角が狭くてもこの分だけ候補範囲を広げる
const float STAR_SEEING_MAX_SHIFT = STAR_SEEING_JITTER * pow(1.0 / STAR_SEEING_MIN_ALTITUDE_SIN, 0.6) * sqrt(18.0);

// 赤道座標 (J2000) の軸を player 空間で表したもの
struct StarFrame {
    vec3 x;
    vec3 y;
    vec3 z;
};

/*
 * 太陽の赤経 (rad)。USNO の低精度の式 (0.01 度) で、ワールドの日数を暦の日に読む
 * 1 日で約 0.986 度進むので、同じ時刻の星が日ごとに西へずれ、365 日で季節が一巡する
 */
float starSunRightAscension() {
    float n = STAR_EPOCH_DAYS + float(worldDay) + float(worldTime) / 24000.0 + 0.25;
    float meanLongitude = radians(mod(280.460 + 0.9856474 * n, 360.0));
    float anomaly = radians(mod(357.528 + 0.9856003 * n, 360.0));
    float lambda = meanLongitude + radians(1.915) * sin(anomaly) + radians(0.020) * sin(2.0 * anomaly);
    const float obliquity = radians(23.439);
    return atan(cos(obliquity) * sin(lambda), cos(lambda));
}

/*
 * 局所恒星時 = 太陽の赤経 + 太陽の時角。時角は画面の太陽 (Iris の補間された向き) から取るので、星は太陽と滑らかに回る
 * 緯度は太陽の通り道の傾き (sunPathRotation) と同じにする (-30 は北緯 30 度)。天の北極は celestialPole の逆向き
 */
StarFrame starFrame() {
    vec3 pole = -celestialPole();
    float a = radians(sunPathRotation);
    vec3 meridian = vec3(0.0, cos(a), -sin(a)); // 天の赤道が子午線を横切る上側の点 (時角 0)
    const vec3 west = vec3(-1.0, 0.0, 0.0);     // 時角 90 度
    vec3 sunDir = getSunDir();
    float sunHourAngle = atan(dot(sunDir, west), dot(sunDir, meridian));
    float sidereal = starSunRightAscension() + sunHourAngle;
    StarFrame f;
    f.x = cos(sidereal) * meridian + sin(sidereal) * west;
    f.y = sin(sidereal) * meridian - cos(sidereal) * west;
    f.z = pole;
    return f;
}

vec3 starToEquatorial(StarFrame f, vec3 dir) { return vec3(dot(dir, f.x), dot(dir, f.y), dot(dir, f.z)); }

/*
 * 画素に配る重み (2 次の B スプライン、3x3 画素)。整数ずらしの和が厳密に 1 で、星が画素の中心から角へ動いても
 * 最も明るい画素の変化が 2x2 の tent (4 倍) より小さい (2.25 倍)。空が回って星が画素をまたぐ時の明滅を抑える
 */
vec2 starSplineWeight(vec2 d) {
    vec2 outer = 0.5 * sqr(max(1.5 - d, 0.0));
    return mix(outer, 0.75 - d * d, lessThan(d, vec2(0.5)));
}

vec4 starCatalogTexel(int i) { return texelFetch(starCatalogTex, ivec2(i % STAR_CATALOG_WIDTH, i / STAR_CATALOG_WIDTH), 0); }

// 立方体の面のセル (tools/gen_star_catalog.py の cell_of と同じ式)
int starCatalogCell(vec3 q) {
    vec3 a = abs(q);
    int face;
    vec2 uv;
    if (a.x >= a.y && a.x >= a.z) {
        face = q.x > 0.0 ? 0 : 1;
        uv = q.yz / a.x;
    } else if (a.y >= a.z) {
        face = q.y > 0.0 ? 2 : 3;
        uv = q.xz / a.y;
    } else {
        face = q.z > 0.0 ? 4 : 5;
        uv = q.xy / a.z;
    }
    ivec2 c = clamp(ivec2((uv * 0.5 + 0.5) * float(STAR_CATALOG_FACE_CELLS)), ivec2(0), ivec2(STAR_CATALOG_FACE_CELLS - 1));
    return (face * STAR_CATALOG_FACE_CELLS + c.y) * STAR_CATALOG_FACE_CELLS + c.x;
}

// 平均 0・分散約 1 の滑らかな時間のノイズ。var は今の時刻での分散 (線形補間で谷が浅くなる分)
float starTimeNoise(float t, uint seed, out float var) {
    float i = floor(t);
    float w = smoothstep(0.0, 1.0, t - i);
    uint k = uint(int(i)) * 747796405u + seed;
    // 一様乱数 3 つの和で正規分布に近づける (Irwin-Hall、分散 1/4 を 2 倍して 1)
    float a = (hash1(k) + hash1(k + 1u * 2891336453u) + hash1(k + 2u * 2891336453u) - 1.5) * 2.0;
    k += 747796405u;
    float b = (hash1(k) + hash1(k + 1u * 2891336453u) + hash1(k + 2u * 2891336453u) - 1.5) * 2.0;
    var = sqr(1.0 - w) + sqr(w);
    return mix(a, b, w);
}

/*
 * 1 星のまたたきの倍率 (RGB)。対数正規 I = exp(s g - s^2 var / 2) で、時間の平均は 1 (平均の光と消散は OFF と同じ)
 * airmass: Kasten & Young (1989)
 */
vec3 starScintillation(float seed, float altitudeSin) {
    float z = acos(clamp(altitudeSin, 0.0, 1.0));
    float airmass = 1.0 / (cos(z) + 0.50572 * pow(max(96.07995 - degrees(z), 1e-3), -1.6364));
    float sigma = min(STAR_SCINT_ZENITH * pow(airmass, 11.0 / 12.0), STAR_SCINT_MAX);
    float s2 = log(1.0 + sigma * sigma);
    float s = sqrt(s2);
    uint id = uint(seed * 16777216.0);
    float t = frameTimeCounter * STAR_SCINT_RATE + seed * 997.0;
    float lag = STAR_SCINT_COLOR_LAG * STAR_SCINT_RATE * (airmass - 1.0);
    vec3 result;
    float var;
    result.r = exp(s * starTimeNoise(t - lag, id, var) - 0.5 * s2 * var);
    result.g = exp(s * starTimeNoise(t, id, var) - 0.5 * s2 * var);
    result.b = exp(s * starTimeNoise(t + lag, id, var) - 0.5 * s2 * var);
    return result;
}

/*
 * 画素 dir に届く実在の星の放射 (大気の外。消散・夜の度合いは呼ぶ側が掛ける)
 * 星を探すのは画素の向きのセルだけ。生成側が星を MARGIN の範囲のセルすべてに入れてある
 */
vec3 starCatalogRadiance(StarFrame f, vec3 dir, vec3 q) {
    vec4 head = starCatalogTexel(starCatalogCell(q));
    int count = int(head.y);
    if (count == 0) return vec3(0.0);

    vec2 viewSize = vec2(viewWidth, viewHeight);
    vec2 planeStep = 2.0 / (viewSize * vec2(gbufferProjection[0][0], gbufferProjection[1][1]));
#if STAR_DEVELOPMENT == 1
    // 直線投影の画素の立体角: 接平面の刻み / (1 + x^2 + y^2)^(3/2)
    vec3 view = mat3(gbufferModelView) * dir;
    vec2 tangent = view.xy / -view.z;
    float planeLengthSq = 1.0 + dot(tangent, tangent);
    float inverseSolidAngle = planeLengthSq * sqrt(planeLengthSq) / (planeStep.x * planeStep.y);
    float scale = STAR_ZERO_MAG_ILLUMINANCE * (PHYSICAL_NIGHT_SKY / STAR_NIGHT_SKY_REFERENCE) * inverseSolidAngle;
#else
    float scale = STAR_DEVELOPED_ZERO_MAG / max(frameData.exposure, 1.0);
#endif
    float diagonalStep = sqrt(2.0) * max(planeStep.x, planeStep.y);
    float search = STAR_CORE_RADIUS * diagonalStep;
    #ifdef STAR_TURBULENCE
        search += STAR_SEEING_MAX_SHIFT;
    #endif
    float searchSq = sqr(search);
#if STAR_DEVELOPMENT == 0
    float haloSearchSq = sqr(search + STAR_DEVELOPED_HALO_OFFSET * diagonalStep);
#endif

    vec3 sum = vec3(0.0);
    int base = int(head.x);
    for (int i = 0; i < count; i++) {
        vec4 star = starCatalogTexel(base + 2 * i);
        // cos と内積は望遠でどちらも 1 に丸められるため、弦長の二乗で比べる
        vec3 delta = star.xyz - q;
        float cutoffSq = searchSq;
    #if STAR_DEVELOPMENT == 0
        cutoffSq = star.w > STAR_DEVELOPED_HALO_MIN_FLUX ? haloSearchSq : searchSq;
    #endif
        if (dot(delta, delta) > cutoffSq) continue;
#ifdef STAR_TURBULENCE
        vec4 tint = starCatalogTexel(base + 2 * i + 1);
#endif
        vec3 starDir = f.x * star.x + f.y * star.y + f.z * star.z;
    #ifdef STAR_TURBULENCE
        // シーイングの像の揺れ (傾きだけ。大口径の望遠でなければ画素より小さい)
        float jitterAmp = STAR_SEEING_JITTER * pow(1.0 / max(starDir.y, STAR_SEEING_MIN_ALTITUDE_SIN), 0.6);
        float tj = frameTimeCounter * STAR_SEEING_RATE + tint.w * 613.0;
        float varUnused;
        uint jid = uint(tint.w * 16777216.0) ^ 0x9e3779b9u;
        vec3 side = normalize(cross(starDir, vec3(0.0, 1.0, 0.0001)));
        starDir = normalize(starDir + jitterAmp * (side * starTimeNoise(tj, jid, varUnused) + cross(side, starDir) * starTimeNoise(tj, jid + 17u, varUnused)));
    #endif
        vec2 starUv = projectAndDivide(gbufferProjection, mat3(gbufferModelView) * starDir).xy * 0.5 + 0.5;
        vec2 d = abs(starUv * viewSize - gl_FragCoord.xy);
        vec2 w = starSplineWeight(d);
        float flux = star.w;
    #if STAR_DEVELOPMENT == 0
        flux = pow(flux, STAR_DEVELOPED_FLUX_EXPONENT);
        float bright = sqrt(star.w);
        if (star.w > STAR_DEVELOPED_HALO_MIN_FLUX) {
            // 明るい星は芯を残したまま周囲にも光を配る。ずらした点像の重みの和も 1
            vec2 wings = starSplineWeight(abs(d - STAR_DEVELOPED_HALO_OFFSET)) + starSplineWeight(d + STAR_DEVELOPED_HALO_OFFSET);
            vec2 halo = 0.5 * w + 0.25 * wings;
            w = mix(w, halo, smoothstep(0.2, 0.7, bright));
        }
    #endif
        float weight = w.x * w.y;
        if (weight <= 0.0) continue;
    #ifndef STAR_TURBULENCE
        vec4 tint = starCatalogTexel(base + 2 * i + 1);
    #endif
        vec3 color = tint.rgb;
    #if STAR_DEVELOPMENT == 0
        // 暗順応した目には暗い星ほど色が淡く見える
        color = max(mix(vec3(1.0), color, mix(0.30, 1.45, smoothstep(0.18, 0.63, bright))), vec3(0.0));
    #endif
        vec3 light = color * (flux * weight);
    #ifdef STAR_TURBULENCE
        light *= starScintillation(tint.w, starDir.y);
    #endif
        sum += light;
    }
    return sum * scale;
}
#endif

// 夜空 (星 + 天の川 + 大気光)。viewT で地平線の減光
vec3 skyNightSky(vec3 dir, vec3 viewT) {
    float night = skyNightFactor();
    if (night <= 0.0) return vec3(0.0);
#ifdef SKY_USE_STAR_CATALOG
    StarFrame frame = starFrame();
    vec3 c = starToEquatorial(frame, dir);
#else
    vec3 c = toCelestial(dir);
#endif
    vec3 result = vec3(0.0);
#ifdef SKY_USE_STAR_CATALOG
    result += starCatalogRadiance(frame, dir, c) + skyMilkyWay(c);
    #if SUN_MOON_STYLE >= 1
        // 明るい側と暗い側は同じ円盤なので、地球照だけの部分にも背景の星を通さない
        float moonCoverage = saturate((MOON_DISK_RADIUS - length(dir - getMoonDir())) / skyPixelAngle() + 0.5);
        result *= 1.0 - moonCoverage;
    #endif
#elif defined STARS
    result += skyStarField(c, dir) + skyMilkyWay(c);
#endif
    result += skyAirglow(dir);
    return result * viewT * night * (1.0 - 0.9 * rainStrength);
}

/*
 * エンドの空: 暗い紫の地に、渦を巻く星雲と星
 * 星はワールド軸に固定 (エンドに日周運動はない)
 * 一様な地に薄い斑を足すだけだと、露出が上がって全体が平板なラベンダー色になる。
 * 天頂を暗く、星雲を歪めた fbm の筋と暗黒帯で強弱を付け、色相も紫から青へ振る
 */
vec3 renderEndSky(vec3 dir) {
    float horizon = exp(-abs(dir.y) * 3.0);
    vec3 base = END_SKY_COLOR * mix(END_ZENITH_DARKEN, 1.0, horizon);
    vec3 p = dir * 2.2 + vec3(0.0, frameTimeCounter * 0.004, 0.0);
    // 渦: 低周波の fbm で座標を歪めてから読み、引き伸ばされた筋にする
    vec3 warp = vec3(skyFbm3(p + 3.1, 3), skyFbm3(p + 7.7, 3), skyFbm3(p + 1.3, 3)) - 0.5;
    vec3 q = p * 1.6 + warp * 2.5;
    float n = skyFbm3(q, 5);
    float cloud = smoothstep(0.38, 0.78, n);
    // 筋の稜線 (明るいフィラメント) と、星雲の中を横切る暗黒帯
    float filament = pow(1.0 - abs(2.0 * skyFbm3(q * 2.3 + 5.0, 4) - 1.0), 6.0);
    float dust = smoothstep(0.48, 0.7, skyFbm3(q * 3.1 + 9.0, 3));
    vec3 color = mix(END_NEBULA_COLOR, END_NEBULA_COLOR_COOL, smoothstep(0.35, 0.65, skyFbm3(p * 0.7 + 11.0, 2)));
    float nebula = (cloud * 0.55 + filament * cloud * 0.8 + filament * 0.12) * (1.0 - 0.75 * dust);
    vec3 result = base + color * nebula * END_NEBULA_RADIANCE * mix(0.6, 1.0, horizon);
#ifdef STARS
    // 星雲の暗黒帯は星も隠す
    result += skyStarField(dir, dir) * (1.0 - 0.6 * dust * cloud);
#endif
    return result;
}
#endif

#endif
