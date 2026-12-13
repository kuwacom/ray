/*
 * 天の川の表 (sky モジュール)
 * 銀河の 3D の模型と塵の地図を太陽から視線積分した表 (tools/gen_milky_way.py、並びと符号化は tools/lib/milky_way_table.py) を読む。
 * 面の光は手前の層 + 奥の層 (分け目の手前の塵 τ_mid の後) + 輝線。統計の星は帯ごとの見かけの件数と光量を表から読む
 * 表の明るさの単位は S10 (V 10 等星 1 個を 1 平方度に広げた明るさ)
 */
#ifndef SKY_MILKY_WAY_GLSL
#define SKY_MILKY_WAY_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/post/telescope.glsl"

// 実在の星の表を使う夜空 (celestial.glsl の SKY_USE_STAR_CATALOG と同じ条件) だけで使う。
// 使わない組の本文を変えない (使われない宣言でもドライバのバイナリが変わる)
#if !defined SKY_SKIP_BACKGROUND && defined SKY_DRAW_BACKGROUND && defined STAR_CATALOG && defined WORLD_OVERWORLD && defined STARS
uniform sampler2D milkyWayTex;
uniform sampler2D milkyWayStarTex;
#if defined SKY_FAINT_STARS_PASS && SKY_ZOOM_DETAIL > 0
uniform sampler2D milkyWayDetailTex;

const float MW_DETAIL_ARCSEC = PI / (180.0 * 3600.0);
const float MW_FIELD_HEIGHT = 128.0 * float(1 << (SKY_ZOOM_DETAIL - 1));
const vec2 MW_FIELD_SCALE = vec2(0.25, 1.0);

// 塵と電離面の独立の残差。密度の平均は 0、標準偏差は約 1。星の光は平均 1
float skyCondensations(vec2 phase) {
    return (textureLod(milkyWayDetailTex, phase * MW_FIELD_SCALE, 0.0).b * 255.0 - 128.0) / 30.0;
}

float skyStarCloud(vec4 phase, float arcsec) {
    // 星表より暗い点の集まり。画素が小さくなるにつれ次の暗い集団に移し、点像を引き延ばさない
    float level = max(log2(1296000.0 / (1.28 * MW_FIELD_HEIGHT * arcsec)), 2.0);
    vec2 scale = exp2(floor(level)) * MW_FIELD_SCALE;
    vec2 p = fract(phase.xy * scale) + phase.zw * scale;
    float a = textureLod(milkyWayDetailTex, p, 0.0).a;
    float b = textureLod(milkyWayDetailTex, 2.0 * p, 0.0).a;
    return mix(a, b, smoothstep(0.0, 1.0, fract(level))) * 79.0;
}

float milkyWayZoomDetail(vec4 phase, float arcsec) {
    // 天の川の経度の境で位相を接続し、緯度によってフィラメントの向きを緩やかに変える
    // 圧縮した銀緯の写像をそのまま拡大すると、銀河面で塵が平行な細い筋に潰れる
    vec4 p = phase * 128.0;
    float detail = 0.0;
    float weight = 1.0;
    float pitch = 1296000.0 / (128.0 * MW_FIELD_HEIGHT);
    for (int i = 0; i < 6; i++) {
        if (arcsec >= pitch * 4.0) break;
        detail += weight * (1.0 - smoothstep(pitch, pitch * 4.0, arcsec)) * skyCondensations(p.xy + p.zw);
        const mat2 turn = mat2(5.0, 2.0, -4.0, 5.0);
        p = vec4(mod(turn * p.xy, vec2(4.0, 1.0)), turn * p.zw);
        pitch *= 0.18;
        weight *= 0.73;
    }
    return detail;
}
#endif

// 表の並びと符号化 (tools/lib/milky_way_table.py と同じ値。生成ツールが一致を検査する)
const vec2 MW_HIGH_SIZE = vec2(2048.0, 512.0);
const vec2 MW_STAR_SIZE = vec2(512.0, 256.0);
const float MW_STAR_SEGMENTS = 5.0;
const float MW_LATITUDE_STRETCH = 8.0;
const vec2 MW_SURFACE_LOG2 = vec2(-4.0, 12.0);
const vec2 MW_LINE_LOG2 = vec2(-10.0, 9.0);
const float MW_TAU_MAX = 6.0;
const vec2 MW_CHROMA_LOG2 = vec2(-2.0, 2.0);
const float MW_A_PTS_MAX = 10.0;
const vec2 MW_STARS_LOG2 = vec2(-4.0, 12.0);
// 帯ごとの log10 N (1 平方度あたり) の上限 (帯 0〜2 と 3〜5) と、符号の範囲の桁数
const vec3 MW_BAND_LOG10_N_MAX_LOW = vec3(1.0, 1.7, 2.4);
const vec3 MW_BAND_LOG10_N_MAX_HIGH = vec3(3.1, 3.7, 4.3);
const float MW_BAND_LOG10_N_SPAN = 6.0;
const float MW_FIRST_MAG = 6.5;
const float MW_BAND_WIDTH = 1.5;

// 生成ツールの出力 (tools/milky_way/table.json) から写す値
// 塵の R・G・B の A/A_V (R_V 3.1 の 4500 K の黒体の重み)
const vec3 MW_DUST_K = vec3(0.85047, 1.01347, 1.33879);
// 表より細かい塵の細部の最初の段と全部の段の ln g の標準偏差
const float MW_DETAIL_SIGMA0 = 0.0456;
const float MW_DETAIL_SIGMA_TOTAL = 0.0715;
// 暗所視の比 S/P の色度の 1 次式。連続光は (1, log2(R/G), log2(B/G))、輝線は (1, R の割合, B の割合)
const vec3 MW_SCOTOPIC_STAR = vec3(2.40138, -0.24123, 0.55536);
const vec3 MW_SCOTOPIC_LINE = vec3(8.87029, -8.50464, 8.15707);

/*
 * 表より細かい塵 (面の奥の層だけ)。τ = τ_mid g、ln g は値ノイズの段の和で、段の標準偏差の比は 2^-(β-2)/2 (β 2.7、
 * Miville-Deschênes et al. 2010)。画素で解像した段の g_r と、解像していない段の分散を分け、画素の透過を T(τ_mid g_r, σ_u²) にする。
 * g_r と g_u が独立な平均 1 の対数正規なら、どの倍率でも画素の平均の透過は T(τ_mid, σ_total²) で同じになる
 */
const float MW_DETAIL_WAVELENGTH = 14.0 / 60.0 * PI / 180.0; // 一番粗い段 = 塵の地図の標本の間隔
const int MW_DETAIL_OCTAVES = 5;
const float MW_DETAIL_PIXELS = 1.5;
const float MW_DETAIL_LACUNARITY = 2.0;
const float MW_DETAIL_OFFSET = 17.1;
const float MW_DETAIL_RATIO = 0.7846;
// 1 / 値ノイズ (milkyWayNoise) の標準偏差 (40 万点で測った値)
const float MW_DETAIL_NOISE_SCALE = 5.41;

// 肉眼風: 暗所視の量を同じ暗所視の量の白 (5,800 K の黒体の S/P) の輝度に直し、色はこの割合だけ残す
const float MW_EYE_WHITE_SP = 2.32;
// 天頂 21.95 等 / 平方秒角に相当する約 215 S10 の面を現像後の線形輝度 0.055 付近に置く
const float MW_EYE_ADAPTATION = 12.0;
// 銀河面を外れた淡い前景まで同じ強さで持ち上げると、星団の反射光や銀河の淡い腕が埋もれる
const vec2 MW_EYE_BAND_S10 = vec2(48.0, 154.0);
// 肉眼風の現像 (celestial.glsl の DEEP_SKY_DEVELOPED_SOLID_ANGLE・STAR_DEVELOPED_ZERO_MAG・STAR_DEVELOPED_FLUX_EXPONENT と同じ値。
// celestial.glsl より先に読むのでここに持つ)
const float MW_DEVELOPED_SOLID_ANGLE = 1.68e-6;
const float MW_DEVELOPED_ZERO_MAG = 4.2;
const float MW_DEVELOPED_FLUX_EXPONENT = 0.75;
// V 10 等星 1 個を 1 平方度に広げた明るさの、V 0 等の星 1 個を 1 sr に広げた明るさに対する比 (10^-4 x 平方度 / sr)
const float MW_S10_PER_ZERO_MAG_SR = 1e-4 * 3282.806;
// V 0 等の星 1 個を 1 sr に広げた放射を PHYSICAL_NIGHT_SKY で割った値 (celestial.glsl の STAR_ZERO_MAG_ILLUMINANCE / STAR_NIGHT_SKY_REFERENCE。
// celestial.glsl より先に読むのでここに持つ)
const float MW_ZERO_MAG_SR = 2.54e-6 / 8192.0 * 256.0;
// 帯の中の星 1 個の光を、V 10 等 = 1 から V 0 等 = 1 の単位へ
const float MW_S10_TO_ZERO_MAG = 1e-4;

/*
 * 細部の値ノイズ。角ごとに 1 回の pcgHash (座標は素数を掛けて混ぜる) で、汎用の valueNoise3d (角ごとに pcg3d) より軽くする。
 * 段を重ねて読むのでハッシュの費用が効く。tools/milky_way_preview.py の milky_way_noise と同じ値
 */
float milkyWayNoise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    uvec3 c = uvec3(ivec3(i) + 32768) * uvec3(73856093u, 19349663u, 83492791u);
    uvec2 x = uvec2(c.x, c.x + 73856093u);
    uvec2 y = uvec2(c.y, c.y + 19349663u);
    uvec2 z = uvec2(c.z, c.z + 83492791u);
    vec4 n0 = vec4(pcgHash(x.x ^ y.x ^ z.x), pcgHash(x.y ^ y.x ^ z.x), pcgHash(x.x ^ y.y ^ z.x), pcgHash(x.y ^ y.y ^ z.x));
    vec4 n1 = vec4(pcgHash(x.x ^ y.x ^ z.y), pcgHash(x.y ^ y.x ^ z.y), pcgHash(x.x ^ y.y ^ z.y), pcgHash(x.y ^ y.y ^ z.y));
    vec4 n = mix(n0, n1, f.z) * (1.0 / UINT32_MAX_F);
    vec2 e = mix(n.xz, n.yw, f.x);
    return mix(e.x, e.y, f.y);
}

/*
 * 解像した段の g_r (平均 1) と、解像していない段の分散。q は天球に固定した向き、pixelAngle は画素の角度 (rad)。
 * 広角で一番粗い段も画素より細かい時は g_r = 1、分散は全部の段の分
 */
float milkyWayDetail(vec3 q, float pixelAngle, out float unresolvedVar) {
    float lnG = 0.0;
    float resolvedVar = 0.0;
    float sigma = MW_DETAIL_SIGMA0;
    float wavelength = MW_DETAIL_WAVELENGTH;
    for (int i = 0; i < MW_DETAIL_OCTAVES; i++) {
        float w = saturate(log2(wavelength / (MW_DETAIL_PIXELS * pixelAngle)));
        if (w <= 0.0) break;
        float n = (milkyWayNoise(q / wavelength + MW_DETAIL_OFFSET * float(i)) - 0.5) * MW_DETAIL_NOISE_SCALE;
        lnG += w * sigma * n;
        resolvedVar += sqr(w * sigma);
        sigma *= MW_DETAIL_RATIO;
        wavelength /= MW_DETAIL_LACUNARITY;
    }
    unresolvedVar = max(sqr(MW_DETAIL_SIGMA_TOTAL) - resolvedVar, 0.0);
    return exp(lnG - 0.5 * resolvedVar);
}

/*
 * 平均 1 の対数正規 g (ln g の分散 v) を掛けた透過の平均 E[exp(-t g)]。3 点のガウス・エルミート
 * (v ≤ 0.2、t ≤ 5 で 24 点の値との差 0.5 % 以内。2 次のキュムラントの式は v 0.05・t 5 で 13 % ずれた)
 */
vec3 milkyWayTransmit(vec3 t, float v) {
    float r = sqrt(v) * 1.7320508;
    float h = -0.5 * v;
    return (exp(-t * exp(h - r)) + 4.0 * exp(-t * exp(h)) + exp(-t * exp(h + r))) * (1.0 / 6.0);
}

// 銀河座標の向き (x = 銀河中心、y = 銀経 90 度、z = 銀河の北極) から表の座標 (u = 銀経 / 360 度、v = 行)
vec2 milkyWayCoord(vec3 g) {
    // 銀極ちょうどの atan(0, 0) を避ける
    float l = atan(g.y, g.x == 0.0 ? 1e-20 : g.x);
    float k = MW_LATITUDE_STRETCH * g.z;
    float t = log(k + sqrt(k * k + 1.0)) / log(MW_LATITUDE_STRETCH + sqrt(sqr(MW_LATITUDE_STRETCH) + 1.0));
    return vec2(l / TAU, t * 0.5 + 0.5);
}

// .mcmeta の繰り返しは両方の軸に効くので、緯度は先頭と末尾の texel の中心までに止める
vec4 milkyWayHigh(vec2 uv) {
    uv.y = clamp(uv.y, 0.5 / MW_HIGH_SIZE.y, 1.0 - 0.5 / MW_HIGH_SIZE.y);
    return textureLod(milkyWayTex, uv, 0.0) * 255.0;
}

vec4 milkyWayStar(vec2 uv, float segment) {
    uv.y = (segment + clamp(uv.y, 0.5 / MW_STAR_SIZE.y, 1.0 - 0.5 / MW_STAR_SIZE.y)) / MW_STAR_SEGMENTS;
    return textureLod(milkyWayStarTex, uv, 0.0) * 255.0;
}

/*
 * 符号 (0〜255) を log の範囲から値に。符号 1〜255 が範囲で 0 は値 0。双一次で 0 と混ざった所は 1 の値へ線形に寄せる
 * (符号のまま log で補間すると、0 の隣が範囲の下端まで持ち上がる)
 */
float milkyWayDecodeLog2(float code, vec2 range) {
    return exp2((max(code, 1.0) - 1.0) / 254.0 * (range.y - range.x) + range.x) * min(code, 1.0);
}

float milkyWayDecodeLinear(float code, vec2 range) { return code / 255.0 * (range.y - range.x) + range.x; }

// 色度の符号 log2(R/G), log2(B/G) を輝度 1 の線形 Rec.709 に
vec3 milkyWayChroma(vec2 code) {
    vec3 rgb = vec3(exp2(milkyWayDecodeLinear(code.x, MW_CHROMA_LOG2)), 1.0, exp2(milkyWayDecodeLinear(code.y, MW_CHROMA_LOG2)));
    return rgb / luminance(rgb);
}

// 統計の星の帯 band の符号 (log10 N, 平均の明るさの位置 u)。帯 2 つが 1 texel に入る
vec2 milkyWayBandCode(vec2 coord, int band) {
    vec4 pair = milkyWayStar(coord, float(band >> 1));
    return (band & 1) == 0 ? pair.xy : pair.zw;
}

// 帯 band の符号を (件数 / 平方度, 星 1 個の平均の光 (V 0 等 = 1))
vec2 milkyWayBand(vec2 code, int band) {
    float top = band < 3 ? MW_BAND_LOG10_N_MAX_LOW[band] : MW_BAND_LOG10_N_MAX_HIGH[band - 3];
    float count = exp2(3.32192809 * ((max(code.x, 1.0) - 1.0) / 254.0 * MW_BAND_LOG10_N_SPAN + top - MW_BAND_LOG10_N_SPAN)) * min(code.x, 1.0);
    // 帯の明るい端と暗い端の星 1 個の光 (V 10 等 = 1)
    float bright = exp2(-0.4 * 3.32192809 * (MW_FIRST_MAG + MW_BAND_WIDTH * float(band) - 10.0));
    float dim = bright * exp2(-0.4 * 3.32192809 * MW_BAND_WIDTH);
    return vec2(count, (dim + code.y / 255.0 * (bright - dim)) * MW_S10_TO_ZERO_MAG);
}

/*
 * 画素の向き g (銀河座標) の面の光 (S10、線形 Rec.709)。stars は星の連続光 (塵の後)、lines は輝線、
 * starsTotal は星と色の表の解像度の星の光の合計 (統計の星に移す割合の分母)、reddening は統計の星の赤化の A_V
 * q は細部のノイズを置く天球に固定した向き、pixelAngle は画素の角度 (rad)
 */
struct MilkyWaySurface {
    vec3 stars;
    vec3 lines;
    float starsTotal;
    float reddening;
    vec2 coord;
};

MilkyWaySurface milkyWaySurface(vec3 g, vec3 q, float pixelAngle, vec4 phase) {
    vec2 uv = milkyWayCoord(g);
    vec4 chroma = milkyWayStar(uv, 3.0);
    vec4 extra = milkyWayStar(uv, 4.0);
#if defined SKY_FAINT_STARS_PASS && SKY_ZOOM_DETAIL > 0
    // 三次元の値ノイズを各段で引く代わりに、既に積分した塵と解像した段の差だけを足す
    float arcsec = pixelAngle / MW_DETAIL_ARCSEC;
    float zoom = milkyWayZoomDetail(phase, arcsec);
    float detail = exp(0.065 * zoom);
    float unresolvedVar = sqr(MW_DETAIL_SIGMA_TOTAL);
#else
    float unresolvedVar;
    float detail = milkyWayDetail(q, pixelAngle, unresolvedVar);
#endif
    // 暗黒帯と発光域の境目が地図の双一次補間で一直線に延びないよう、解像した塵で縁だけを揺らす
    vec4 high = milkyWayHigh(uv + (detail - 1.0) * vec2(0.65, -0.43) / MW_HIGH_SIZE);
    float tau = sqr(high.b / 255.0) * MW_TAU_MAX;
    vec3 transmit = milkyWayTransmit(tau * detail * MW_DUST_K, unresolvedVar);
#if defined SKY_FAINT_STARS_PASS && SKY_ZOOM_DETAIL > 0
    // 平均の光学的厚さよりも、既存の表が表す背後の平均の透過を保つ
    vec3 opticalVariation = min(tau, 2.0) * MW_DUST_K * 0.085;
    transmit *= exp(-opticalVariation * zoom - 0.5 * sqr(opticalVariation));
#endif
    MilkyWaySurface s;
    s.coord = uv;
    s.stars = milkyWayDecodeLog2(high.r, MW_SURFACE_LOG2) * milkyWayChroma(chroma.xy)
            + milkyWayDecodeLog2(high.g, MW_SURFACE_LOG2) * milkyWayChroma(chroma.zw) * transmit;
    // 輝線は Hα の G が 0 なので、和に対する R と B の割合で持つ
    vec2 share = extra.xy / 255.0;
    vec3 line = vec3(share.x, max(1.0 - share.x - share.y, 0.0), share.y);
    s.lines = milkyWayDecodeLog2(high.a, MW_LINE_LOG2) * line / max(luminance(line), 1e-6);
    // 明るい HII 領域は薄い殻に発光が偏る。広角でも周囲の塵の縁に沿わせ、淡い背景の輝線には足さない
    float shell = smoothstep(145.0, 200.0, high.a);
    s.lines *= 1.0 + shell * clamp(6.0 * (1.0 - detail), -0.8, 1.5);
#if defined SKY_FAINT_STARS_PASS && SKY_ZOOM_DETAIL > 0
    float latitude = asin(clamp(g.z, -1.0, 1.0));
    float band = 1.0 - smoothstep(0.18, 0.37, abs(latitude));
    s.lines *= max(1.0 + shell * 0.35 * zoom, 0.0);
    #if STAR_DEVELOPMENT == 0
    vec2 field = textureLod(milkyWayDetailTex, vec2(uv.x, 0.5 + latitude * (4.0 / PI)), 0.0).rg;
    float depth = 5.0 * field.g;
    // 前景は淡い青白、窓の奥は黄白。濃い雲ほど青の消光が強い
    vec3 tint = mix(vec3(0.87, 0.95, 1.24), vec3(1.17, 1.0, 0.82), smoothstep(0.04, 0.55, field.r));
    tint *= exp(-(MW_DUST_K - 1.0) * (depth + min(depth, 1.0) * zoom * 0.18));
    float light = 2120.0 * sqr(field.r) * exp(-min(depth, 1.5) * 0.20 * zoom);
    s.stars = s.stars * 0.002 + band * tint * light;
    s.lines *= 0.07;
    #endif
    #ifdef STAR_FAINT
    if (band > 0.0) {
        float fraction = STAR_DEVELOPMENT == 0 ? 0.20 : 0.037;
        s.stars *= 1.0 + fraction * band * (skyStarCloud(phase, arcsec) - 1.0);
    }
    #endif
#endif
    s.reddening = sqr(extra.z / 255.0) * MW_A_PTS_MAX;
    s.starsTotal = milkyWayDecodeLog2(extra.w, MW_STARS_LOG2);
    return s;
}

/*
 * 肉眼風: 面の光を暗所視の量で決め、同じ暗所視の量を持つ白の輝度に直して色を淡くする
 * (天の川の面は桿体が優勢になる明るさより暗い。Hα はほぼ効かず、HII 領域の明るさは Hβ と [OIII] が担う)
 */
vec3 milkyWayEye(vec3 stars, vec3 lines) {
    vec2 starRatio = log2(max(stars.rb, vec2(1e-30)) / max(stars.g, 1e-30));
    float total = max(lines.r + lines.g + lines.b, 1e-30);
    // 輝線の割合は表の値 (輝度 1 に直す前の和に対する割合) と同じく、和に対する割合で入れる
    float scotopic = luminance(stars) * dot(MW_SCOTOPIC_STAR, vec3(1.0, starRatio))
                   + luminance(lines) * dot(MW_SCOTOPIC_LINE, vec3(1.0, lines.r / total, lines.b / total));
    vec3 sum = stars + lines;
    float eye = max(scotopic, 0.0) / MW_EYE_WHITE_SP;
    return mix(vec3(eye), sum * (eye / max(luminance(sum), 1e-30)), MILKY_WAY_EYE_SATURATION);
}

// 天球の向き c を銀河座標へ (pole は銀河の北極、core は銀河中心の向き)
vec3 milkyWayGalactic(vec3 c, vec3 pole, vec3 core) { return vec3(dot(c, core), dot(c, cross(pole, core)), dot(c, pole)); }

/*
 * 面の光の放射 (大気の外)。pointShare は統計の星の点に移した星の光の割合 (実露光だけ。点と面の和を倍率で変えない)
 * 肉眼風の点は現像した明るさで別に描くので、面から引かない
 */
vec3 milkyWayRadiance(MilkyWaySurface s, float pointShare) {
#if STAR_DEVELOPMENT == 0
    /*
     * 肉眼風は深天体の面 (celestial.glsl の deepSkyRadiance) と同じ現像: 基準の 1 画素の立体角の光を星と同じ式で縮め、露出で割る。
     * 現実の明るさのままの面は、夜の自動露出では大気光より暗く沈んで見えなかった
     */
    #if defined SKY_FAINT_STARS_PASS && SKY_ZOOM_DETAIL > 0
    vec3 sum = s.stars + s.lines;
    vec3 eye = mix(vec3(luminance(sum)), sum, MILKY_WAY_EYE_SATURATION);
    float adaptation = MW_EYE_ADAPTATION;
    #else
    vec3 eye = milkyWayEye(s.stars, s.lines);
    float band = smoothstep(MW_EYE_BAND_S10.x, MW_EYE_BAND_S10.y, luminance(eye));
    float adaptation = mix(1.0, MW_EYE_ADAPTATION, band);
    #endif
    vec3 v = eye * MW_S10_PER_ZERO_MAG_SR;
    #ifdef LENS_TELESCOPE
    v *= telescopeVisualGain().y;
    #endif
    float pixelFlux = max(luminance(v) * MW_DEVELOPED_SOLID_ANGLE, 1e-20);
    return v * (adaptation * MILKY_WAY_EYE_BRIGHTNESS * MW_DEVELOPED_SOLID_ANGLE * pow(pixelFlux, MW_DEVELOPED_FLUX_EXPONENT - 1.0) * MW_DEVELOPED_ZERO_MAG / max(frameData.exposure, 1.0));
#else
    vec3 v = s.stars * (1.0 - pointShare) + s.lines;
    return v * (MW_ZERO_MAG_SR * MW_S10_PER_ZERO_MAG_SR * PHYSICAL_NIGHT_SKY);
#endif
}
#endif

#endif
