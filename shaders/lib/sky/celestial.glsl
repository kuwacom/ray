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
//@include "/lib/post/telescope.glsl"
//@include "/lib/sky/atmosphere.glsl"
//@include "/lib/sky/milky_way.glsl"
//@include "/lib/sky/planets.glsl"
//@include "/lib/sky/zodiacal_light.glsl"
//@include "/lib/sky/deep_sky_detail.glsl"
//@include "/lib/sky/star_frame.glsl"
//@include "/lib/sky/faint_star_zoom.glsl"

const vec3 END_SKY_COLOR = vec3(0.045, 0.030, 0.070) * PHYSICAL_DIMENSION;

// 画面 1 ピクセルの見込み角 (rad)。星と円盤の縁のアンチエイリアス幅
float skyPixelAngle() { return 2.0 / (viewHeight * gbufferProjection[1][1]); }

// 月の位相角 (0 = 満月, PI = 新月)。moonPhase: 0 満月 -> 4 新月 -> 7
float moonPhaseAngle() { return float(moonPhase) * (PI / 4.0); }

#ifndef SKY_SKIP_BACKGROUND
#if defined SKY_DRAW_BACKGROUND && defined STAR_CATALOG && defined WORLD_OVERWORLD && defined STARS
    #define SKY_USE_STAR_CATALOG
    // 天の川と暗い星の光の面は STAR_FAINT が OFF でも同じ模型で描き、OFF は点だけを外す (光の和を ON と同じにする)
    #define SKY_FAINT_STARS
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

// 実在の星の表のない設定の天の川。表のある設定は deferred28 の starFaintRadiance が lib/sky/milky_way.glsl の表で描く
#ifndef SKY_USE_STAR_CATALOG
vec3 skyMilkyWay(vec3 c) {
    float latitude = dot(c, MILKY_WAY_POLE);
    float band = exp(-latitude * latitude / 0.03);
    if (band < 0.01) return vec3(0.0);
    float core = exp((dot(c, MILKY_WAY_CORE) - 1.0) * 2.5);
    float cloud = skyFbm3(c * 6.0, 4);
    // 中心線に沿った暗黒帯 (星間塵)
    float dust = smoothstep(0.42, 0.68, skyFbm3(c * 13.0 + 5.0, 3)) * exp(-latitude * latitude / 0.004);
    vec3 color = mix(vec3(0.72, 0.80, 1.0), vec3(1.0, 0.86, 0.66), core);
    return color * band * (0.25 + cloud) * (1.0 + 2.5 * core) * (1.0 - 0.8 * dust) * MILKY_WAY_RADIANCE;
}
#endif

#ifdef SKY_USE_STAR_CATALOG
/*
 * 大気光 (上空の酸素・ナトリウムなどの化学発光、大気の外の天頂の値に高さの形を掛ける)。実在の星の表のある夜空は現実の明るさ:
 * 天頂 (大気の減光の後) 約 150 S10 (Masana et al. 2021 表 4 の 165 nW m^-2 sr^-1)。高さの形は厚さのない発光層 (87 km) を斜めに見る
 * van Rhijn の式 (Leinert et al. 1998、Masana et al. 2021 式 19)。色は Leinert et al. (1998) 表 13 の天頂の強さ ([OI] 557.7 nm 250 R、
 * NaD 30〜100 R の中ほど 65 R、[OI] 630.0 / 636.4 nm 60 / 20 R、400〜700 nm の擬連続光 0.3 R/Å) を CIE 1931 で線形 Rec.709 にした値
 * (OH の可視の帯は表に可視の分の値がないので入れていない)
 */
const vec3 AIRGLOW_COLOR = vec3(1.034, 1.040, 0.501);
const float AIRGLOW_ZENITH_S10 = 170.0;
// (地球の半径 / (地球の半径 + 発光層の高さ))^2
const float AIRGLOW_LAYER_RATIO2 = 0.97326;

vec3 skyAirglow(vec3 dir) {
    float elevation = max(dir.y, 0.0);
    float glow = inversesqrt(1.0 - AIRGLOW_LAYER_RATIO2 * (1.0 - elevation * elevation));
    return AIRGLOW_COLOR * (glow * AIRGLOW_ZENITH_S10 * MW_ZERO_MAG_SR * MW_S10_PER_ZERO_MAG_SR * PHYSICAL_NIGHT_SKY);
}
#else
// 大気光 (上空の酸素の化学発光)。地平線から少し上の緑の帯で、夜空が真っ黒にならない下地を作る
vec3 skyAirglow(vec3 dir) {
    float elevation = max(dir.y, 0.0);
    float glow = exp(-abs(elevation - 0.1) * 12.0) + 0.15;
    return vec3(0.40, 1.0, 0.55) * glow * AIRGLOW_RADIANCE;
}
#endif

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
// 2 次 B スプラインの支持域の片幅 (画素)
const float STAR_CORE_RADIUS = 1.5;
#if STAR_DEVELOPMENT == 1 && !defined LENS_TELESCOPE
/*
 * 写真の点像 (カメラのレンズ・追尾・画素の大きさ・現像の補間を合わせたガウス、画素の単位)。σ 1.0 は FWHM 2.35 画素で、ピントを合わせた
 * カメラのレンズの星の FWHM (約 2 画素、AAVSO の測光の手引きと議論) と、星像を 2 画素以上で写す目安に合わせた。
 * 1 画素の鋭い点では、暗い星が写真にない塩と胡椒の粒になった。σ 0.8 では 10 倍で峰の隣が峰の 3 割未満の鋭い点が 15 % 残り、
 * ESO/S. Brunier の全天のパノラマで測った 1.6 (縮めた画像のぼけを含む) では等倍でピントが外れたように見えた。表の星と統計の星で同じ点像にする。
 * 点像の届く範囲は STAR_CAMERA_PSF_REACH 標準偏差で切り、切った分は重みを割って戻す (光の和を変えない)。
 * 届く範囲 (4 画素) は、表の星をセルへ入れる余白 (生成側の MARGIN 1 度) より、ふつうの画面の画素の角度でずっと狭い
 */
const float STAR_CAMERA_PSF_SIGMA = 1.0;
const float STAR_CAMERA_PSF_REACH = 2.5;
// 裾が画素をまたぐたびに光量が跳ねないよう、境界の高さを引いた山の積分で割る
const float STAR_CAMERA_PSF_EDGE = exp(-0.5 * STAR_CAMERA_PSF_REACH * STAR_CAMERA_PSF_REACH);
const float STAR_CAMERA_PSF_NORM = 1.0 / (TAU * STAR_CAMERA_PSF_SIGMA * STAR_CAMERA_PSF_SIGMA * (1.0 - STAR_CAMERA_PSF_EDGE * (1.0 + 0.5 * STAR_CAMERA_PSF_REACH * STAR_CAMERA_PSF_REACH)));

// 写真の点像の重み (d は点の中心からの画素の距離。画面の全画素での和が 1)
float starCameraWeight(vec2 d) {
    float r2 = dot(d, d) / sqr(STAR_CAMERA_PSF_SIGMA);
    return max(exp(-0.5 * r2) - STAR_CAMERA_PSF_EDGE, 0.0) * STAR_CAMERA_PSF_NORM;
}
#endif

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

/*
 * 画素に配る重み (2 次の B スプライン、3x3 画素)。整数ずらしの和が厳密に 1 で、星が画素の中心から角へ動いても
 * 最も明るい画素の変化が 2x2 の tent (4 倍) より小さい (2.25 倍)。空が回って星が画素をまたぐ時の明滅を抑える
 */
vec2 starSplineWeight(vec2 d) {
    vec2 outer = 0.5 * sqr(max(1.5 - d, 0.0));
    return mix(outer, 0.75 - d * d, lessThan(d, vec2(0.5)));
}

/*
 * 点像の重み (画面の全画素での和が 1)。d は点の中心からの画素の距離、flux は V 等級 0 に対する照度の比
 * 肉眼風の現像では、明るい星は芯を残したまま周囲にも光を配る。ずらした点像の重みの和も 1
 */
float starPointWeight(vec2 d, float flux) {
    vec2 w = starSplineWeight(d);
#if STAR_DEVELOPMENT == 0
    if (flux > STAR_DEVELOPED_HALO_MIN_FLUX) {
        vec2 wings = starSplineWeight(abs(d - STAR_DEVELOPED_HALO_OFFSET)) + starSplineWeight(d + STAR_DEVELOPED_HALO_OFFSET);
        vec2 halo = 0.5 * w + 0.25 * wings;
        w = mix(w, halo, smoothstep(0.2, 0.7, sqrt(flux)));
    }
#endif
    return w.x * w.y;
}

// 画素から player 空間の向き dir の点までの画素の距離
vec2 starPixelDistance(vec3 dir) {
    vec2 viewSize = vec2(viewWidth, viewHeight);
    return abs((projectAndDivide(gbufferProjection, mat3(gbufferModelView) * dir).xy * 0.5 + 0.5) * viewSize - gl_FragCoord.xy);
}

#ifdef LENS_TELESCOPE
// 点 dir から画素への画素のずれ (符号付き。望遠鏡の光条の向きに使う)
vec2 starPixelOffset(vec3 dir) {
    vec2 viewSize = vec2(viewWidth, viewHeight);
    return gl_FragCoord.xy - (projectAndDivide(gbufferProjection, mat3(gbufferModelView) * dir).xy * 0.5 + 0.5) * viewSize;
}
#endif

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

#if defined SKY_FAINT_STARS && STAR_DEVELOPMENT == 0 && !defined LENS_TELESCOPE
/*
 * 肉眼風の現像で、通常のレンズの拡大をスパイグラス (小口径の屈折望遠鏡) として見た時の点の光の倍率。
 * 口径は帆船の時代の真鍮の望遠鏡や今の 25x30 の単眼鏡の 30 mm。望遠鏡のレンズと同じく、射出瞳が目の瞳より大きい低い倍率では倍率^2 まで
 */
const float STAR_SPYGLASS_APERTURE = 30.0;
const float STAR_SPYGLASS_EYE_PUPIL = 7.0;
// 倍率 1 の画角 (縦 70 度) の tan(35 度)
const float STAR_SPYGLASS_REFERENCE_TAN = 0.70020754;

float starSpyglassGain() {
    float magnification = max(gbufferProjection[1][1] * STAR_SPYGLASS_REFERENCE_TAN, 1.0);
    return min(sqr(STAR_SPYGLASS_APERTURE / STAR_SPYGLASS_EYE_PUPIL), sqr(magnification));
}
#endif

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
#if STAR_DEVELOPMENT == 1 && !defined LENS_TELESCOPE
    search = STAR_CAMERA_PSF_REACH * STAR_CAMERA_PSF_SIGMA * max(planeStep.x, planeStep.y);
#endif
#ifdef LENS_TELESCOPE
    search = telescopeStarReach(planeStep.y);
    #if STAR_DEVELOPMENT == 0
        // 肉眼風の現像の明るい星の裾は目のにじみなので、望遠鏡では使わず瞳の回折像にする。点の光は目で覗いた時の倍率
        float visualGain = telescopeVisualGain().x;
    #endif
#elif defined SKY_FAINT_STARS && STAR_DEVELOPMENT == 0
    float spyglassGain = starSpyglassGain();
#endif
    #ifdef STAR_TURBULENCE
        search += STAR_SEEING_MAX_SHIFT;
    #endif
    float searchSq = sqr(search);
#if STAR_DEVELOPMENT == 0 && !defined LENS_TELESCOPE
    float haloSearchSq = sqr(search + STAR_DEVELOPED_HALO_OFFSET * diagonalStep);
#endif

    vec3 sum = vec3(0.0);
    int base = int(head.x);
    for (int i = 0; i < count; i++) {
        vec4 star = starCatalogTexel(base + 2 * i);
        // cos と内積は望遠でどちらも 1 に丸められるため、弦長の二乗で比べる
        vec3 delta = star.xyz - q;
        float cutoffSq = searchSq;
    #if STAR_DEVELOPMENT == 0 && !defined LENS_TELESCOPE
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
    #ifdef LENS_TELESCOPE
        vec3 weight = telescopeStarWeight(starPixelOffset(starDir), planeStep.y);
        float flux = star.w;
        #if STAR_DEVELOPMENT == 0
        flux = pow(flux * visualGain, STAR_DEVELOPED_FLUX_EXPONENT);
        float bright = sqrt(star.w * visualGain);
        #endif
    #else
        #if STAR_DEVELOPMENT == 1
        float weight = starCameraWeight(starPixelDistance(starDir));
        #else
        float weight = starPointWeight(starPixelDistance(starDir), star.w);
        #endif
        float flux = star.w;
        #if STAR_DEVELOPMENT == 0
            #if defined SKY_FAINT_STARS
        // 統計の星と同じスパイグラスの集光で、等級の順を保つ
        flux = pow(flux * spyglassGain, STAR_DEVELOPED_FLUX_EXPONENT);
        float bright = sqrt(star.w * spyglassGain);
            #else
        flux = pow(flux, STAR_DEVELOPED_FLUX_EXPONENT);
        float bright = sqrt(star.w);
            #endif
        #endif
        if (weight <= 0.0) continue;
    #endif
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

/*
 * 惑星と木星の 4 衛星。位置・明るさ・色は prepare1 が FrameData に書く (lib/sky/planet_ephemeris.glsl)
 * 実寸の視直径で描く。円盤が画素より小さい間は星と同じ点像で配り、直径 PLANET_DISK_BLEND (画素) で位相の陰影・模様・環の円盤へ移る。
 * 円盤の重みも和が 1 (観測の等級の照度を陰影の積分で割る) なので、移る途中で総光量が変わらない。またたきは掛けない (面の平均で弱い)
 */
const vec2 PLANET_DISK_BLEND = vec2(1.5, 4.0);
/*
 * 肉眼風の現像では、1 画素がこの角度 (rad、約 4.5 秒角) より細かくなるズームで円盤の 1 画素の明るさを止める (望遠鏡で見ても面の明るさは変わらない)。
 * そこから先は面の明るさが等級を縮めた照度 / 視直径の 2 乗に比例するので、暗いが小さい土星も木星と同じくらいに見える
 */
const float PLANET_DEVELOPED_PIXEL_ANGLE = 2.2e-5;
// 衛星の影を作る太陽の視半径 (木星の平均の距離 5.2 au)
const float JUPITER_SUN_RADIUS = SUN_ANGULAR_RADIUS_AU / 5.2;
/*
 * 惑星は黄道の近くにしかないので、帯の外の画素は何も調べない。地心の黄緯の最大は金星の 8.9 度
 * (暦をワールドの 0〜120000 日で 1 日ごとに回して確かめた)。J2000 の黄道の北極 (黄道傾斜 23.439 度)
 */
const vec3 ECLIPTIC_POLE = vec3(0.0, -0.397777, 0.917482);
const float PLANET_ECLIPTIC_BAND = 0.173648; // sin(10 度)
// 衛星の木星からの離れの最大 (木星の赤道半径。カリストの軌道 26.3)
const float JUPITER_MOON_ORBIT_MAX = 27.0;

vec3 planetPlayerDir(StarFrame f, vec3 v) { return f.x * v.x + f.y * v.y + f.z * v.z; }

/*
 * 解像した円盤と環の、画素の重み (総和が 1 になる配り方) の色。cover は後ろの星を隠す割合
 * o: 視線が惑星の中心を通る面を切る点 (赤道半径の単位)、pixel: 1 画素の幅 (同じ単位)
 * 夜空を描いていた deferred30 は最適化の打ち切りの限度に近かったので、同じ関数を呼ぶ所を増やさない (土星の環とノイズは 1 か所から呼ぶ)
 */
vec3 planetDisk(int p, vec3 o, vec3 n, float pixel, out float cover) {
    vec4 sun = frameData.planetSun[p];
    vec4 look = frameData.planetColor[p];
    vec3 pole = p == PLANET_JUPITER ? JUPITER_POLE : (p == PLANET_SATURN ? SATURN_POLE : vec3(0.0, 0.0, 1.0));
    float flattening = p == PLANET_JUPITER ? JUPITER_FLATTENING : (p == PLANET_SATURN ? SATURN_FLATTENING : 0.0);
    vec2 hit = planetSpheroidHit(o, n, pole, flattening);
    float globeCover = saturate(0.5 - hit.y / pixel);
    vec3 surface = o + hit.x * n;
    vec3 normal = planetSpheroidNormal(surface, pole, flattening);
    float mu0 = max(dot(normal, sun.xyz), 0.0);
    float mu = max(dot(normal, -n), 1e-3);
    float shade = mix(mu0, 2.0 * mu0 / (mu0 + mu), look.a);
    // 扁平な円盤は見える面積がおよそ (1 - f cos^2 B) 倍
    float area = planetPhaseIntegral(acos(clamp(dot(sun.xyz, -n), -1.0, 1.0)), look.a) * (1.0 - flattening * (1.0 - sqr(dot(n, pole))));
    vec3 globe = look.rgb * (shade * globeCover / area * sun.w);
    cover = globeCover;
    if (p != PLANET_JUPITER && p != PLANET_SATURN) return globe;

    // 体に固定した座標 (x = 本初子午線, z = 北極)。土星は帯が経度によらないので自転させない
    vec3 node = normalize(cross(vec3(0.0, 0.0, 1.0), pole));
    float w = p == PLANET_JUPITER ? frameData.jupiterSaturn.x : 0.0;
    vec3 meridian = cos(w) * node + sin(w) * cross(pole, node);
    vec3 s = normalize(surface);
    vec3 body = vec3(dot(s, meridian), dot(s, cross(pole, meridian)), dot(s, pole));
    vec2 turbulence = planetNoise(body);
    if (p == PLANET_JUPITER) {
        globe *= jupiterBands(body, turbulence);
        // 衛星の影。太陽の光の向きに衛星の円盤が掛かる所
        for (int m = 0; m < JUPITER_MOON_COUNT; m++) {
            vec3 v = frameData.jupiterMoons[m].xyz - surface;
            float along = dot(v, sun.xyz);
            if (along <= 0.0) continue;
            float blur = JUPITER_SUN_RADIUS * along + 0.5 * pixel;
            globe *= smoothstep(JUPITER_MOON_RADII[m] - blur, JUPITER_MOON_RADII[m] + blur, length(v - sun.xyz * along));
        }
        return globe;
    }

    globe *= saturnBands(body.z, turbulence);
    // 環が本体に落とす影 (i = 0) と、視線と環の面の交点 (i = 1)。環は本体より手前なら本体を透かし、奥なら本体に隠れる
    float sunTilt = dot(sun.xyz, pole);
    float toRing = -dot(surface, pole) / sunTilt;
    float tilt = dot(n, pole);
    vec3 ringPoint = o - dot(o, pole) / tilt * n;
    vec2 ringShadow = vec2(0.0), ring = vec2(0.0);
    for (int i = 0; i < 2; i++) {
        float radius = i == 0 ? (toRing > 0.0 ? length(surface + sun.xyz * toRing) : 0.0) : length(ringPoint);
        // 環の面に斜めに写る分だけ、半径の向きの 1 画素は広い
        float footprint = i == 0 ? pixel : pixel / max(abs(tilt), 0.05);
        vec2 sampled = saturnRing(radius * SATURN_RADIUS_KM, i == 0 ? sunTilt : tilt, footprint * SATURN_RADIUS_KM);
        if (i == 0) ringShadow = sampled;
        else ring = sampled;
    }
    globe *= 1.0 - ringShadow.y;
    bool inFront = dot(ringPoint, n) < hit.x;
    float front = inFront ? 1.0 : 1.0 - globeCover;
    float lit = planetBehindVisibility(ringPoint, -sun.xyz, pole, flattening, pixel);
    if (inFront) globe *= 1.0 - ring.y;
    cover = max(cover, ring.y * front);
    return globe + look.rgb * (ring.x * front * lit * frameData.jupiterSaturn.z);
}

// 画素 dir に届く惑星と木星の衛星の放射 (rgb、大気の外) と、円盤・環が後ろの星を隠す割合 (a)
vec4 planetRadiance(StarFrame f, vec3 dir, vec3 q) {
    vec2 viewSize = vec2(viewWidth, viewHeight);
    vec2 planeStep = 2.0 / (viewSize * vec2(gbufferProjection[0][0], gbufferProjection[1][1]));
    // 帯の外の画素は画素の立体角も求めずに返す。点像の届く角度は画面の中心の画素 (最も広い) で見積もる
    if (abs(dot(q, ECLIPTIC_POLE)) > PLANET_ECLIPTIC_BAND + (STAR_CORE_RADIUS + STAR_DEVELOPED_HALO_OFFSET) * sqrt(2.0 * planeStep.x * planeStep.y)) {
        return vec4(0.0);
    }
    vec3 view = mat3(gbufferModelView) * dir;
    vec2 tangent = view.xy / -view.z;
    float planeLengthSq = 1.0 + dot(tangent, tangent);
    float solidAngle = planeStep.x * planeStep.y / (planeLengthSq * sqrt(planeLengthSq));
    float pixelAngle = sqrt(solidAngle);
#if STAR_DEVELOPMENT == 1
    float scale = STAR_ZERO_MAG_ILLUMINANCE * (PHYSICAL_NIGHT_SKY / STAR_NIGHT_SKY_REFERENCE) / solidAngle;
#else
    float scale = STAR_DEVELOPED_ZERO_MAG / max(frameData.exposure, 1.0);
#endif
    // 点像の裾 (肉眼風の明るい星の広がりを含む) が届く角度
    float reach = (STAR_CORE_RADIUS + STAR_DEVELOPED_HALO_OFFSET) * sqrt(2.0) * pixelAngle;
#ifdef LENS_TELESCOPE
    /*
     * 惑星と衛星の点は、望遠鏡でも星の回折像でなく画素の配り方だけで描く (芯は画素より小さい)。回折像を星と惑星の 2 か所から呼ぶと、
     * deferred30 が極限++ で最適化の打ち切りを越えた。光条は星だけ
     */
    /*
     * 目で覗いた時の点の光の倍率。肉眼風の現像の縮め方 (0.75 乗) の前に掛けたのと同じ。
     * 解像した円盤では倍率を 1 に近づける: 肉眼風の現像は円盤の 1 画素の明るさを止めて明るい面への目の順応を表すので、射出瞳による面の暗さもその順応に含める
     * (面の暗さを掛けると、高い倍率の 80 mm で木星が実視より大幅に暗い茶色になった)
     */
    #if STAR_DEVELOPMENT == 0
    float visual = pow(telescopeVisualGain().x, STAR_DEVELOPED_FLUX_EXPONENT);
    #endif
#endif

    /*
     * 7 惑星に続けて木星の 4 衛星。衛星は常に点像。後ろと影の中の衛星は prepare1 が照度を 0 にした
     * 先に届く天体の印だけを集め、印の天体だけ描く。全部の天体を 1 本のループで描くと、届かない画素でも
     * 点像の重みまで計算する形に展開され、ほとんどの画素で何も描かないのに重かった
     */
    vec4 jupiter = frameData.planetDir[PLANET_JUPITER];
    vec4 result = vec4(0.0);
    int near = 0;
    for (int i = 0; i < PLANET_COUNT; i++) {
        vec4 body = frameData.planetDir[i];
        vec3 delta = body.xyz - q;
        if (dot(delta, delta) <= sqr(body.w * (i == PLANET_SATURN ? SATURN_RING_OUTER : 1.0) + reach)) near |= 1 << i;
    }
    vec3 toJupiter = jupiter.xyz - q;
    if (dot(toJupiter, toJupiter) <= sqr(jupiter.w * JUPITER_MOON_ORBIT_MAX + reach)) near |= ((1 << JUPITER_MOON_COUNT) - 1) << PLANET_COUNT;
    while (near != 0) {
        int i = findLSB(near);
        near &= near - 1;
        vec4 body;
        float flux;
        vec3 color = vec3(1.0);
        if (i >= PLANET_COUNT) {
            vec4 moon = frameData.jupiterMoons[i - PLANET_COUNT];
            body = vec4(normalize(jupiter.xyz + jupiter.w * (moon.xyz - jupiter.xyz * dot(moon.xyz, jupiter.xyz))), 0.0);
            flux = moon.w;
        } else {
            body = frameData.planetDir[i];
            flux = frameData.planetSun[i].w + (i == PLANET_SATURN ? frameData.jupiterSaturn.y : 0.0);
            color = frameData.planetColor[i].rgb;
        }
        vec3 delta = body.xyz - q;
        if (flux <= 0.0 || dot(delta, delta) > sqr(body.w * (i == PLANET_SATURN ? SATURN_RING_OUTER : 1.0) + reach)) continue;
        // 肉眼風の現像は星と同じく等級差を縮める。円盤と環にも同じ比を掛ける
        float develop = 1.0;
    #if STAR_DEVELOPMENT == 0
        develop = pow(flux, STAR_DEVELOPED_FLUX_EXPONENT - 1.0);
        #ifdef LENS_TELESCOPE
        // 視野に占める面積に沿って点像と円盤を同時に順応させる。衛星も木星の近くでは同じ目で見る
        float radius = (i >= PLANET_COUNT ? jupiter.w : body.w) / pixelAngle;
        develop *= 1.0 + (visual - 1.0) / (1.0 + visual * sqr(radius));
        #endif
    #endif
        float disk = smoothstep(PLANET_DISK_BLEND.x, PLANET_DISK_BLEND.y, 2.0 * body.w / pixelAngle);
        vec3 light = vec3(0.0);
    #ifdef LENS_TELESCOPE
        // 肉眼風の明るい点の裾 (目のにじみ) は使わない (flux 0 で芯だけ)
        if (disk < 1.0) light += color * (flux * starPointWeight(starPixelDistance(planetPlayerDir(f, body.xyz)), 0.0) * (1.0 - disk));
    #else
        if (disk < 1.0) light += color * (flux * starPointWeight(starPixelDistance(planetPlayerDir(f, body.xyz)), flux) * (1.0 - disk));
    #endif
        if (disk > 0.0) {
            // 接平面の座標 (rad) を赤道半径の単位へ。投影の向きは惑星の中心を通る視線
            vec3 east = normalize(cross(vec3(0.0, 0.0, 1.0), body.xyz));
            vec3 north = cross(body.xyz, east);
            vec2 u = vec2(dot(east, q), dot(north, q)) / (dot(body.xyz, q) * body.w);
            float cover;
            vec3 surface = planetDisk(i, east * u.x + north * u.y, body.xyz, pixelAngle / body.w, cover);
            float pixelArea = solidAngle / sqr(body.w);
        #if STAR_DEVELOPMENT == 0
            pixelArea = max(pixelArea, sqr(PLANET_DEVELOPED_PIXEL_ANGLE / body.w));
        #endif
            light += surface * (pixelArea * disk);
            result.a = max(result.a, cover * disk);
        }
        result.rgb += light * develop;
    }
    result.rgb *= scale;
    return result;
}

/*
 * 代表の深天体 (星雲・銀河・星団の未分解の光)。表は星と同じ star_catalog.dat の末尾 (tools/gen_star_catalog.py の DEEP_SKY_MODEL)
 * 天体ごとに楕円の成分 (一般化した Sérsic の輪郭と輪) を J2000 の接平面に重ねる。成分の値は立体角あたりの照度なので、
 * 拡大しても面の輝度は変わらず、天体の総光量も変わらない。トラペジウムなど天体に属する星は星の表の点で、面の光からは除いてある
 * 塵の成分は同じ天体の光だけを減らす (手前の星と天の川は暗くしない)
 */
const int DEEP_SKY_FIRST_TEXEL = 64512;
/*
 * 肉眼風の現像の基準の 1 画素の立体角 (縦 70 度・1080 画素の中心の画素)。面の光はこの立体角 1 つ分の照度を星と同じ式で縮める。
 * この画角では未分解の天体が同じ等級の星と同じ総量になり、明るい芯ほど強く縮むので淡い外側も見える。拡大しても 1 画素の明るさ (面の輝度) は変わらない
 */
const float DEEP_SKY_DEVELOPED_SOLID_ANGLE = 1.68e-6;
// 模様の細かさの段の数。最も粗い波長は天体ごとの表の値
const int DEEP_SKY_DETAIL_OCTAVES = 4;

/*
 * 天体の模様 (固定した天球の fBm、平均 0.5)。p は模様の最も粗い波長を 1 とする接平面の座標、footprint は同じ単位の画素の幅
 * 画素より細かい段は平均に寄せるので、広角では粗い段だけになり、拡大しても平均の明るさは変わらない
 * valueNoise3d は 1 か所から呼ぶ (夜空を描いていた deferred30 は最適化の打ち切りの限度に近かった)
 */
float deepSkyDetail(vec2 p, float footprint, float seed) {
    float sum = 0.5;
    float amplitude = 0.5;
    for (int i = 0; i < DEEP_SKY_DETAIL_OCTAVES; i++) {
        sum += amplitude * saturate(1.5 - 2.0 * footprint) * (valueNoise3d(vec3(p, seed + 3.1 * float(i))) - 0.5);
        // 2 倍に細かくしながら回し、値ノイズの格子の縦横の筋を段ごとにずらす
        p = mat2(1.6, 1.2, -1.2, 1.6) * p + 17.1;
        footprint *= 2.0;
        amplitude *= 0.5;
    }
    return sum;
}

#if defined SKY_FAINT_STARS_PASS && SKY_ZOOM_DETAIL > 0
// 0.001 度では 1 画素の角度が向きベクトルの丸めより小さい。軸からの微小な差は接平面に落としてから足す
vec3 skyTangentOffset(StarFrame f, out vec3 axis) {
    axis = starToEquatorial(f, viewToPlayerDir(vec3(0.0, 0.0, -1.0)));
    vec2 ndc = gl_FragCoord.xy * 2.0 / vec2(viewWidth, viewHeight) - 1.0;
    vec2 offset = ndc / vec2(gbufferProjection[0][0], gbufferProjection[1][1]);
    return starToEquatorial(f, viewToPlayerDir(vec3(offset, 0.0)));
}
#endif

// 画素 q (J2000 の赤道座標の向き) に届く深天体の放射 (大気の外)。pixelAngle は画素の角度 (rad)
vec3 deepSkyRadiance(StarFrame frame, vec3 q, float pixelAngle) {
    vec3 sum = vec3(0.0);
    // 画素の向きのセルに範囲が掛かる天体の印 (生成側がセルの見出しに入れた)。ほとんどの画素は 0 で何も調べない
    int near = int(starCatalogTexel(starCatalogCell(q)).z);
    while (near != 0) {
        int i = findLSB(near);
        near &= near - 1;
        vec4 center = starCatalogTexel(DEEP_SKY_FIRST_TEXEL + 1 + 2 * i);
        // 星と同じく、望遠でも潰れない弦長で比べる
        vec3 delta = center.xyz - q;
        if (dot(delta, delta) > sqr(center.w)) continue;
        vec4 info = starCatalogTexel(DEEP_SKY_FIRST_TEXEL + 2 + 2 * i);
        vec3 east = normalize(cross(vec3(0.0, 0.0, 1.0), center.xyz));
        vec3 north = cross(center.xyz, east);
        vec2 u = vec2(dot(east, q), dot(north, q)) / dot(center.xyz, q);
#if defined SKY_FAINT_STARS_PASS && SKY_ZOOM_DETAIL > 0
        vec4 zoom = vec4(0.0);
        if (pixelAngle < 0.3 * MW_DETAIL_ARCSEC) {
            vec3 axis;
            vec3 offset = skyTangentOffset(frame, axis);
            vec3 local = (axis - center.xyz) + offset;
            u = vec2(dot(east, local), dot(north, local)) / (1.0 + dot(center.xyz, local));
        }
        // M42 と M31 のタイルの索引は tools/deep_sky.csv の 0, 3 行と揃える。すばるは 2 行
        if (pixelAngle < DEEP_SKY_DETAIL_BLEND_ANGLE.y && (i == 0 || i == 2 || i == 3)) {
            zoom = deepSkyDetailLookup(u, pixelAngle, i);
        }
        // 細部の表がある時は、広角側の粗いむらも同じ塊の表から取る
        float detail = 0.18 * skyCondensations(u * (info.z * 0.035) + float(i)) * saturate(1.5 - pixelAngle * info.z);
        int components = zoom.a >= 1.0 ? 0 : int(info.y);
#else
        float detail = 2.0 * deepSkyDetail(u * info.z, pixelAngle * info.z, float(i) * 7.3) - 1.0;
        int components = int(info.y);
#endif
        vec3 light = vec3(0.0);
        vec3 depth = vec3(0.0);
        int first = int(info.x);
        for (int k = 0; k < components; k++) {
            vec4 shape = starCatalogTexel(first + 3 * k);
            vec4 profile = starCatalogTexel(first + 3 * k + 1);
            vec4 value = starCatalogTexel(first + 3 * k + 2);
            vec2 d = u - shape.xy;
            vec2 major = vec2(sin(shape.z), cos(shape.z));
            vec2 e = vec2(dot(d, major), (d.x * major.y - d.y * major.x) / profile.x) / shape.w;
            float f = exp(-pow(abs(length(e) - profile.z), profile.y)) * max(1.0 + profile.w * detail, 0.0);
            light += max(value.rgb, 0.0) * f;
            depth += max(-value.rgb, 0.0) * f;
        }
        light *= exp(-depth);
#if defined SKY_FAINT_STARS_PASS && SKY_ZOOM_DETAIL > 0
        light = mix(light, zoom.rgb, zoom.a);
        // M43 と M57・M27・M1 は主成分の長軸に合わせ、輪では半径に沿って発光を途切れさせる
        if ((zoom.a > 0.0 || i == 1 || i >= 9) && pixelAngle < (1800.0 / MW_FIELD_HEIGHT) * MW_DETAIL_ARCSEC) {
            float angle = starCatalogTexel(first).z;
            vec2 axis = i == 3 ? DEEP_SKY_DETAIL_M31_AXIS : vec2(sin(angle), cos(angle));
            vec2 p = (i == 0 || i == 2 ? u : vec2(dot(axis, u), dot(vec2(-axis.y, axis.x), u))) / DEEP_SKY_DETAIL_ARCMIN;
            // 半径だけを使うと内側まで同心円になるため、殻の付近でだけ塊を弧に沿わせる
            if (i == 9) {
                float radius = length(p * vec2(1.0, 1.38));
                p.y += 0.45 * radius * smoothstep(0.20, 0.45, radius);
            }
            light = mix(light, deepSkyThreads(light, p, pixelAngle / MW_DETAIL_ARCSEC, i), zoom.a > 0.0 ? zoom.a : 1.0);
        }
#endif
        sum += light;
    }
#if STAR_DEVELOPMENT == 1
    return sum * (STAR_ZERO_MAG_ILLUMINANCE * (PHYSICAL_NIGHT_SKY / STAR_NIGHT_SKY_REFERENCE));
#else
    #ifdef LENS_TELESCOPE
    // 目で覗いた時の面の明るさ。射出瞳が目の瞳より小さい高い倍率で暗くなる
    sum *= telescopeVisualGain().y;
    #endif
    // 天体の外では sum が 0 なので、下限は 0 の累乗を避けるだけ
    float pixelFlux = max(luminance(sum) * DEEP_SKY_DEVELOPED_SOLID_ANGLE, 1e-20);
    // 星景写真と同じく淡い外縁を持ち上げ、明るい核と星雲の中心は圧縮する
    float develop = 12.0 / (1.0 + 20.0 * sqrt(pixelFlux));
    return sum * (develop * DEEP_SKY_DEVELOPED_SOLID_ANGLE * pow(pixelFlux, STAR_DEVELOPED_FLUX_EXPONENT - 1.0) * STAR_DEVELOPED_ZERO_MAG / max(frameData.exposure, 1.0));
#endif
}

#ifdef SKY_FAINT_STARS
/*
 * 表の星を除く夜空の天体 (深天体・統計の星と天の川・惑星) の放射 (大気の外、P 倍を戻した値)。deferred30 の空の分岐が deferred28 (program/sky/faint_stars.fsh) の出力から入れる。
 * 星の候補の探索と天の川の模様は、最適化の打ち切りの限度に近い deferred30 から外して前のパスで描く
 * (deferred30 に入れると極限++ と望遠鏡で打ち切り側になった)。
 * 深天体・惑星も、コードが deferred30 にあるだけでレジスタが増えて夜の広角が重かったので、同じパスで描く
 */
vec3 skyFaintStored = vec3(0.0);
// 惑星の円盤と環が後ろの表の星を透かす割合
float skyCelestialKeep = 1.0;
/*
 * 明るい星と惑星は、拡大や長い露出で P 倍の値が hdrToStore の上限を越える。越える画素は 2 の冪で縮めて段の数の 2 倍を a に足し
 * (a の 0〜1 は skyCelestialKeep)、deferred30 が戻す。最後の hdrToStore で切るので、切る所は天体を deferred30 で描いていた時と同じ
 * (2 の冪なので fp16 の丸めも変わらない)
 */
const float SKY_CELESTIAL_STORE_MAX = 32768.0;
#endif

#ifdef SKY_FAINT_STARS_PASS
/*
 * 統計で置く暗い星 (STAR_FAINT。位置は実在の星ではない)
 * 表の星 (背景星を含めて 6.5 等まで) より暗い 6.5〜15.5 等を 1.5 等ごとの帯に分け、帯ごとの天球の格子 (等角の立方体の面) の各セルに、
 * 天球に固定したハッシュで置く (銀緯 20 度で平均 0.9 個、最大 4 個の枠)。1 画素が読むのは帯ごとに点像が届くセルだけなので、
 * 費用は星の総数に依らない
 * 星の数と平均の明るさはセルの中心の天の川の表 (塵の後の見かけの値) から読む。格子の細かさと帯の中の等級の分布は、
 * Allen, Astrophysical Quantities (3 版 1973) §117 の V の星数の当てはめ (star_catalog.dat の STAR_FAINT_FIRST_TEXEL からの帯の表、
 * tools/gen_star_catalog.py の faint_star_bands。定数の配列は呼ぶたびに局所メモリへ置かれて重かったので表にした)
 * 光は実在の星と同じ式で画素に配る。セルが点像の届く範囲の 2 倍より細かい帯 (広角の暗い帯) は点にできないので、同じ光の期待値を面で持つ。
 * 点と面の割合はセルの画素の幅で決めるので、和の期待値は倍率で変わらず、点は天球に固定したまま
 */
const int STAR_FAINT_FIRST_TEXEL = DEEP_SKY_FIRST_TEXEL - 16;
const float STAR_FAINT_FIRST_MAG = 6.5;
const float STAR_FAINT_BAND_WIDTH = 1.5;
const int STAR_FAINT_BANDS = 6;
const float STAR_FAINT_DEG2_PER_SR = 3282.806;
const float STAR_FAINT_LOG2_10 = 3.32192809;
const uint STAR_FAINT_SEED = 0x51A7u;
// 1 セルの星の枠の数。格子は銀緯 20 度で 1 セルに 0.9 個の細かさなので、銀河面 (Allen の平均で最大 3.3 個) まで入る。
// 星の雲の暗い帯で入りきらない星の光は面に残す
const int STAR_FAINT_SLOTS = 4;
// 点像の届く範囲 (画素、斜めを含む)。2 次の B スプラインは各軸 1.5 画素。望遠鏡は芯のガウスの 3 標準偏差
const float STAR_FAINT_SPLINE_REACH = 1.5 * 1.41421356;
const float STAR_FAINT_GAUSS_REACH = 3.0;
// B-V 0.15 / 0.775 / 1.4 の線形 sRGB (輝度 1、tools/gen_star_catalog.py の star_color)。視野の暗い星は G・K 型が多い
const vec3 STAR_FAINT_COLOR_BLUE = vec3(0.9220, 0.9930, 1.2993);
const vec3 STAR_FAINT_COLOR_YELLOW = vec3(1.1594, 0.9694, 0.8339);
const vec3 STAR_FAINT_COLOR_RED = vec3(1.4188, 0.9239, 0.5202);
#if STAR_DEVELOPMENT == 1
// 露出の後の明るさの峰が AgX の黒の下限 (tonemap.glsl の AGX_MIN_EV) のこの割合に届かない帯は点を読まない (面の光は残る)
const float STAR_FAINT_BLACK = 8.6234e-4; // 2^-10.18
const float STAR_FAINT_CULL = 0.01;
    #ifndef LENS_TELESCOPE
// 点像の峰の重み
const float STAR_FAINT_PEAK_WEIGHT = (1.0 - STAR_CAMERA_PSF_EDGE) * STAR_CAMERA_PSF_NORM;
/*
 * 点にする帯の、点像の届く範囲のセルの単位の上限と、そこから点を淡くして面へ移す幅 (帯の点の有無が天球の線で切り替わらないように)。
 * 範囲がセルより広い帯は近くのセルを多く読む。それより細かい帯は点像の中に星が多く入り、写真でもほぼなめらかな面になる
 */
const float STAR_CAMERA_SPAN = 1.5;
const float STAR_CAMERA_SPAN_FADE = 0.25;
    #else
const float STAR_FAINT_PEAK_WEIGHT = 0.64;
    #endif
#else
// 肉眼の限界等級。肉眼風の現像の点は、目で覗いた時の集光で限界の等級より明るくなった星だけ見せる (1 等で消える)
const float STAR_FAINT_EYE_LIMIT = 6.5;
#endif

/*
 * 画素 dir (q は J2000 の赤道座標の向き) の天の川と統計の星の放射 (大気の外)。transmit は夜の度合いと雨の透過 (点を読むかの判定だけに使う)
 * 帯ごとの星の数と平均の明るさは天の川の表 (lib/sky/milky_way.glsl) の見かけの値 (塵の後)。面の光は統計の星の光を含むので、
 * 実露光では点にした光の期待値をそこから引き、暗い所の光の和を倍率で変えない
 */
vec3 starFaintRadiance(StarFrame f, vec3 dir, vec3 q, float transmit) {
    vec3 g = milkyWayGalactic(q, MILKY_WAY_EQUATORIAL_POLE, MILKY_WAY_EQUATORIAL_CORE);
    vec4 phase = vec4(0.0);
    #if SKY_ZOOM_DETAIL > 0
    vec3 center = g;
    if (skyPixelAngle() < 0.3 * MW_DETAIL_ARCSEC && abs(g.z) < 0.5) {
        vec3 axis;
        vec3 offset = skyTangentOffset(f, axis);
        center = milkyWayGalactic(axis, MILKY_WAY_EQUATORIAL_POLE, MILKY_WAY_EQUATORIAL_CORE);
        vec3 d = milkyWayGalactic(offset, MILKY_WAY_EQUATORIAL_POLE, MILKY_WAY_EQUATORIAL_CORE);
        float c = inversesqrt(dot(center.xy, center.xy));
        phase.zw = vec2(dot(vec2(-center.y, center.x), d.xy) * c, d.z) * (c / TAU);
    }
    phase.xy = vec2(atan(center.y, center.x == 0.0 ? 1e-20 : center.x), asin(clamp(center.z, -1.0, 1.0))) / TAU;
    #endif
    MilkyWaySurface surface = milkyWaySurface(g, q, skyPixelAngle(), phase);
    // 黄道光は現実の明るさの面の光 (肉眼風でも現像しない。大気光と同じく夜の自動露出のまま)
    vec3 zodiacal = ZODIACAL_COLOR * (zodiacalLight(q, starToEquatorial(f, getSunDir())) * MW_ZERO_MAG_SR * MW_S10_PER_ZERO_MAG_SR * PHYSICAL_NIGHT_SKY);
#ifndef STAR_FAINT
    return milkyWayRadiance(surface, 0.0) + zodiacal;
#endif

    vec2 viewSize = vec2(viewWidth, viewHeight);
    vec2 planeStep = 2.0 / (viewSize * vec2(gbufferProjection[0][0], gbufferProjection[1][1]));
    vec3 view = mat3(gbufferModelView) * dir;
    vec2 tangent = view.xy / -view.z;
    float planeLengthSq = 1.0 + dot(tangent, tangent);
    float solidAngle = planeStep.x * planeStep.y / (planeLengthSq * sqrt(planeLengthSq));
    // V 0 等の星 1 個の光を 1 sr に配った時の放射
    float zeroMag = STAR_ZERO_MAG_ILLUMINANCE * (PHYSICAL_NIGHT_SKY / STAR_NIGHT_SKY_REFERENCE);
    // 点像の届く角度。画素の角度は画面の円周の向きが最も広い
    float reach = STAR_FAINT_SPLINE_REACH;
#ifdef LENS_TELESCOPE
    float xStep = PI * TELESCOPE_DIAMETER * sqrt(solidAngle) / TELESCOPE_WAVELENGTH.g;
    float variance = sqr(TELESCOPE_CORE_SIGMA / xStep) + TELESCOPE_PIXEL_VARIANCE;
    reach = STAR_FAINT_GAUSS_REACH * sqrt(variance);
#elif STAR_DEVELOPMENT == 1
    reach = STAR_CAMERA_PSF_REACH * STAR_CAMERA_PSF_SIGMA;
#endif
    float pixelStep = max(planeStep.x, planeStep.y) * inversesqrt(planeLengthSq);
    reach *= pixelStep;
#if STAR_DEVELOPMENT == 1
    float scale = zeroMag / solidAngle;
    // 帯の一番明るい星の峰が黒の下限の割合に届く等級まで読む (露出の後の値なので、地平の下の 0 を避ける下限は絶対値でよい)
    float peak = scale * frameData.exposure * STAR_FAINT_PEAK_WEIGHT * transmit;
    float faintest = 2.5 * log2(max(peak, 1e-30) / (STAR_FAINT_CULL * STAR_FAINT_BLACK)) / STAR_FAINT_LOG2_10;
#else
    float scale = STAR_DEVELOPED_ZERO_MAG / max(frameData.exposure, 1.0);
    float gain = 1.0;
    #ifdef LENS_TELESCOPE
    gain = telescopeVisualGain().x;
    #else
    gain = starSpyglassGain();
    #endif
    // 集光で明るくなった分だけ限界が暗い等級へ動く
    float eyeLimit = STAR_FAINT_EYE_LIMIT + 2.5 * log2(gain) / STAR_FAINT_LOG2_10;
    float faintest = eyeLimit;
    #if defined SSBO_SKY_ZOOM_STAR_TILES && defined STAR_FAINT && SKY_ZOOM_DETAIL > 0
    float resolveStars = 1.0 - smoothstep(ZOOM_STAR_ANGLE, 60.0 * ZOOM_STAR_ARCSEC, pixelStep);
    faintest = mix(eyeLimit, max(eyeLimit, ZOOM_STAR_FIRST_MAG), resolveStars);
    if (pixelStep < ZOOM_STAR_ANGLE) faintest = zoomStarVisualLimit(pixelStep, faintest);
    // 深い拡大では等級の限界を広げるだけで十分。補助の集光を重ねると星表の星まで暗い点に埋もれる
    scale *= 1.0 + 5.0 * resolveStars * smoothstep(ZOOM_STAR_ANGLE, 28.0 * ZOOM_STAR_ARCSEC, pixelStep);
    #endif
#endif
    int bands = int(clamp(ceil((faintest - STAR_FAINT_FIRST_MAG) / STAR_FAINT_BAND_WIDTH), 0.0, float(STAR_FAINT_BANDS)));
    vec3 points = vec3(0.0);
    // 点に移した光の期待値 (S10)。面の光の星の分からこの割合を引く
    float pointLight = 0.0;

    if (bands > 0) {
        // 点に分ける割合とセルの立体角は、画素の面の値を使う。隣り合う面の境界では両面で値が一致する
        vec3 a = abs(q);
        int major = a.x >= max(a.y, a.z) ? 0 : (a.y >= a.z ? 1 : 2);
        vec3 majorRay = starFaintFaceAxes(a, major);
        vec2 uv = majorRay.xy / majorRay.z;
        // 等角の格子の 1 セルの、面の中央に対する各軸の角度の比と立体角の比
        vec2 uv2 = 1.0 + uv * uv;
        float radius2 = uv2.x + uv2.y - 1.0;
        vec2 axisScale = uv2 * sqrt(uv2.yx) / radius2;
        float cellArea = uv2.x * uv2.y / (radius2 * sqrt(radius2));
        // 画素の面から隣の面へ移るには、点像が abs(q[i]) = max(abs(q)) の平面に届く必要がある
        uvec3 faces = uvec3(lessThanEqual(majorRay.zzz - a, vec3(sqrt(2.0) * reach)));
        uint faceMask = faces.x | (faces.y << 1u) | (faces.z << 2u);
        // 点の色の赤化 (帯の光で重みをつけた A_V。統計の星は塵の奥にある)
        vec3 redden = exp(-surface.reddening / 1.0857 * (MW_DUST_K - MW_DUST_K.g));

        for (int band = 0; band < bands; band++) {
            // (a, c, 1 等あたりの星の数の比の log2, 面あたりの分割数)。星の数は天の川の表から読み、ここでは格子と帯の中の分布だけを使う
            vec4 table = starCatalogTexel(STAR_FAINT_FIRST_TEXEL + band);
            float resolution = table.w;
            float cellAngle = HALF_PI / resolution;
            // 点像の届く範囲 (セルの単位)。肉眼風と望遠鏡では半セルから 1/3 セルまでで面から点へ移る
            vec2 span = reach / (cellAngle * axisScale);
        #if STAR_DEVELOPMENT == 1 && !defined LENS_TELESCOPE
            // 写真の点像はセルより広くてよい (読めるセルの範囲を広げる)
            float resolved = saturate((STAR_CAMERA_SPAN - maxOf(span)) / STAR_CAMERA_SPAN_FADE);
        #else
            float resolved = saturate(1.0 / maxOf(span) - 2.0);
        #endif
            // 帯が細かくなるほどセルは狭いので、ここで止まれば暗い帯も点にできない
            if (resolved <= 0.0) break;
            float cellSolidDeg2 = sqr(cellAngle) * STAR_FAINT_DEG2_PER_SR;
            float slope = table.z;
            // 帯の中の等級は、星の数が 1 等ごとに 2^slope 倍になる分布で引き、その分布の星 1 個の光の平均を表の平均に合わせる
            float growth = exp2(slope * STAR_FAINT_BAND_WIDTH) - 1.0;
            float fluxSlope = slope - 0.4 * STAR_FAINT_LOG2_10;
            // 帯の明るい端を 1 として正規化する。候補ごとに等級へ戻すのは肉眼風だけでよい
            float inverseMeanFlux = growth * fluxSlope / (slope * (exp2(fluxSlope * STAR_FAINT_BAND_WIDTH) - 1.0));
            float fluxPower = -0.4 * STAR_FAINT_LOG2_10 / slope;
            // 画素の向きの帯の光。セルの星の枠に入りきらない分 (星の雲の暗い帯) は面に残す
            vec2 here = milkyWayBand(milkyWayBandCode(surface.coord, band), band);
            float hereOccupancy = here.x * cellSolidDeg2 * cellArea;
            pointLight += here.x * here.y / MW_S10_TO_ZERO_MAG * resolved * min(float(STAR_FAINT_SLOTS) / max(hereOccupancy, 1e-6), 1.0);

            uint cells = uint(resolution);
            // 面の縁でもセル全体に星を置き、点像がそこをまたぐ画素からも同じセルを読む
            for (uint candidates = faceMask; candidates != 0u; candidates &= candidates - 1u) {
                int axis = findLSB(candidates);
                vec3 ray = starFaintFaceAxes(q, axis);
                float normal = abs(ray.z);
                float side = sign(ray.z);
                int face = 2 * axis + int(ray.z < 0.0);
                vec2 x = atan(ray.xy / normal) / cellAngle + 0.5 * resolution;
                // 法線と接線の平面で点像の角を囲う。asin(t) <= t / sqrt(1 - t*t) の上限を使う
                vec2 bounds = (reach / cellAngle) * inversesqrt(ray.xy * ray.xy + sqr(normal) - sqr(reach));
                ivec2 first = max(ivec2(floor(x - bounds)), ivec2(0));
                ivec2 last = min(ivec2(floor(x + bounds)), ivec2(cells - 1u));
                for (int cy = first.y; cy <= last.y; cy++) {
                    for (int cx = first.x; cx <= last.x; cx++) {
                        ivec2 cell = ivec2(cx, cy);
                        // セルの星の数と明るさはセルの中心の表の値で決める。どの画素から読んでも同じ星になり、点像が画素ごとに欠けない
                        vec2 centerUv = tan((vec2(cell) + 0.5) * (0.5 * PI / resolution) - 0.25 * PI);
                        vec3 center = starFaintFaceDir(centerUv, side, axis);
                        vec2 cellBand = milkyWayBand(milkyWayBandCode(milkyWayCoord(milkyWayGalactic(center, MILKY_WAY_EQUATORIAL_POLE, MILKY_WAY_EQUATORIAL_CORE)), band), band);
                        vec2 centerUv2 = 1.0 + centerUv * centerUv;
                        float centerRadius2 = centerUv2.x + centerUv2.y - 1.0;
                        float occupancy = cellBand.x * cellSolidDeg2 * centerUv2.x * centerUv2.y / (centerRadius2 * sqrt(centerRadius2));
                        // 銀河面の近くではセルに星が 1 個より多く入るので、星の枠を最大 STAR_FAINT_SLOTS 個にする
                        int slots = min(int(ceil(occupancy)), STAR_FAINT_SLOTS);
                        float brightFlux = max(cellBand.y, 1e-30) * inverseMeanFlux;
                        for (int slot = 0; slot < slots; slot++) {
                            // 32 bit の整数の積は遅い GPU がある (Pascal) ので、星の有無は 1 回のハッシュで決め、星のある枠だけ続きを引く
                            uint h = pcgHash((((uint(face + 6 * band) * cells + uint(cell.y)) * cells + uint(cell.x)) << 2u) + uint(slot) + STAR_FAINT_SEED);
                            if (float(h) / UINT32_MAX_F + float(slot) >= occupancy) continue;
                            h = pcgHash(h);
                            vec2 jitter = vec2(h >> 16u, h & 0xFFFFu) / 65536.0;
                            vec2 position = vec2(cell) + jitter;
                            if (any(greaterThan(abs(position - x), bounds))) continue;
                            vec2 starUv = tan(position * (0.5 * PI / resolution) - 0.25 * PI);
                            vec3 star = starFaintFaceDir(starUv, side, axis);
                            h = pcgHash(h);
                            float flux = brightFlux * pow(1.0 + float(h >> 16u) / 65536.0 * growth, fluxPower);
                            float bv = float(h & 0xFFFFu) / 32768.0;
                            vec3 color = (bv < 1.0 ? mix(STAR_FAINT_COLOR_BLUE, STAR_FAINT_COLOR_YELLOW, bv) : mix(STAR_FAINT_COLOR_YELLOW, STAR_FAINT_COLOR_RED, bv - 1.0)) * redden;
                            color /= luminance(color);
                            vec2 d = starPixelDistance(f.x * star.x + f.y * star.y + f.z * star.z);
                        #ifdef LENS_TELESCOPE
                            // 暗い星の環と光条は見えないので、回折像は芯のガウスだけ (光条の割合は芯から除いたまま)
                            float distance2 = dot(d, d);
                            if (distance2 >= sqr(STAR_FAINT_GAUSS_REACH) * variance) continue;
                            float weight = exp(-0.5 * distance2 / variance) / (TAU * variance) * (1.0 - TELESCOPE_SPIKE_SHARE);
                        #elif STAR_DEVELOPMENT == 1
                            float weight = starCameraWeight(d);
                        #else
                            vec2 w = starSplineWeight(d);
                            float weight = w.x * w.y;
                        #endif
                        #if STAR_DEVELOPMENT == 0
                            // 肉眼風の現像と同じ等級差の縮め方と、暗い星ほど色が淡く見えること
                            float starMag = -log2(flux) / (0.4 * STAR_FAINT_LOG2_10);
                            flux *= gain * (1.0 - smoothstep(eyeLimit - 1.0, eyeLimit, starMag));
                            #if defined SSBO_SKY_ZOOM_STAR_TILES && defined STAR_FAINT && SKY_ZOOM_DETAIL > 0
                            if (faintest > eyeLimit) {
                                float fade = smoothstep(0.0, 1.0, faintest - eyeLimit);
                                // 両方とも等級に対して単調な曲線にし、補助の立ち上がりで明暗が逆転するのを避ける
                                flux = max(flux, fade * zoomStarVisualFlux(starMag, faintest));
                            }
                            #endif
                            color = max(mix(vec3(1.0), color, mix(0.30, 1.45, smoothstep(0.18, 0.63, sqrt(flux)))), vec3(0.0));
                            flux = pow(flux, STAR_DEVELOPED_FLUX_EXPONENT);
                        #endif
                            points += color * (flux * weight * resolved);
                        }
                    }
                }
            }
        }
    }
    #if defined SSBO_SKY_ZOOM_STAR_TILES && defined STAR_FAINT && SKY_ZOOM_DETAIL > 0
    if (skyPixelAngle() < ZOOM_STAR_ANGLE) {
        float variance = zoomStarVariance(skyPixelAngle());
        #if STAR_DEVELOPMENT == 1
        float limit = zoomStarPhotoLimit(skyPixelAngle(), variance, transmit);
        #else
        float limit = faintest;
        #endif
        if (limit > ZOOM_STAR_FIRST_MAG) {
            points += zoomStarPoints(gl_FragCoord.xy, variance);
            #if STAR_DEVELOPMENT == 1
            pointLight += zoomStarLight(surface.coord, limit, zoomStarArea(skyPixelAngle(), variance));
            #endif
        }
    }
    #endif
    // 肉眼風の点は現像した明るさなので、天の川の面の光からは引かない (milkyWayRadiance が肉眼風では割合を使わない)
    return milkyWayRadiance(surface, saturate(pointLight / max(surface.starsTotal, 1e-30))) + points * scale + zodiacal;
}

/*
 * 画素 dir の表の星を除く夜空の天体 (深天体・統計の星と天の川・惑星) の放射 (rgb、大気の外) と、惑星が後ろの表の星を透かす割合 (a)。
 * 月の被覆・大気・夜の度合いと表の星は deferred30 の skyNightSky が足す
 * 惑星の円盤と環の後ろの星・深天体・天の川は透かさない
 * faint は starFaintRadiance (統計の星と天の川)
 */
vec4 skyCelestialRadiance(StarFrame f, vec3 dir, vec3 q, vec3 faint) {
    vec4 planets = planetRadiance(f, dir, q);
    float keep = 1.0 - planets.a;
    return vec4((deepSkyRadiance(f, q, skyPixelAngle()) + faint) * keep + planets.rgb, keep);
}
#endif
#endif

// 夜空 (星 + 天の川 + 大気光)。viewT で地平線の減光
vec3 skyNightSky(vec3 dir, vec3 viewT) {
    float night = skyNightFactor();
    if (night <= 0.0) return vec3(0.0);
#ifndef SKY_USE_STAR_CATALOG
    vec3 c = toCelestial(dir);
#endif
    vec3 result = vec3(0.0);
#ifdef SKY_USE_STAR_CATALOG
    /*
     * 表の星のほかは deferred28 (skyCelestialRadiance) が描いた。表の星は、deferred28 で描くとゲームで一部の星の芯の画素の明るさが
     * 変わった (原因は未確認) ので、ここで描く
     */
    StarFrame frame = starFrame();
    result += starCatalogRadiance(frame, dir, starToEquatorial(frame, dir)) * skyCelestialKeep + skyFaintStored;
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
