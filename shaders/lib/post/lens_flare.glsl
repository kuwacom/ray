/*
 * レンズフレア: ゴースト・スターバースト・ハロー・汚れ・ストリーク
 * lib/post/lens.glsl が読む
 */
#ifndef POST_LENS_FLARE_GLSL
#define POST_LENS_FLARE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/celestial_shape.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/post/camera.glsl"
//@include "/lib/post/lens_ghosts.glsl"
//@include "/lib/post/lens_optics.glsl"
//@include "/lib/post/lens_presets.glsl"
//@include "/lib/post/post_constants.glsl"

uniform sampler2D lensStarburstTex;
uniform sampler2D lensDirtTex;

// ゴースト表の補間
const float GHOST_TABLE_SPACING = 100.0; // nm: 表の波長の間隔
// 3 点 (450 / 550 / 650 nm) の 2 次補間
float ghostLagrange(vec3 v, float l) {
    float t = (l - LENS_REF_WAVELENGTH) / GHOST_TABLE_SPACING;
    return v.y + 0.5 * (v.z - v.x) * t + 0.5 * (v.z - 2.0 * v.y + v.x) * t * t;
}

// 反射率の積 (420 .. 680nm を 65nm 間隔で折れ線補間)
float ghostReflectance(int g, float l) {
    float x = clamp((l - 420.0) / 65.0, 0.0, 3.999);
    int i = int(x);
    float f = x - float(i);
    vec4 r = GHOST_R0[g];
    float a = i == 0 ? r.x : (i == 1 ? r.y : (i == 2 ? r.z : r.w));
    float b = i == 0 ? r.y : (i == 1 ? r.z : (i == 2 ? r.w : GHOST_R1[g]));
    return max(mix(a, b, f), 0.0);
}

float ghostScaleClamp(float a, float minScale) {
    return a < 0.0 ? min(a, -minScale) : max(a, minScale);
}

/*
 * フレアの光源 (昼は太陽、夜は月) の形を tan 座標に写したもの。光源の向きでの tan 座標の微分で写す (光源の近くの 1 次近似)
 * u, v: バニラの四角の 2 軸 (長さが半幅)。ex と halfSize は u を x にした直交座標と、その座標での半幅 (画面の端の透視の斜交は無視する)
 * radius: 丸い円盤の半径
 * offset: 四角の中心から、見えている部分の中心へのずれ (tan)
 * visible: バニラの四角のうち見えている部分 (四角の半幅に対する中心 xy と半幅 zw)。遮られた部分には光源が無いので、
 *   光源の位置と大きさをこの部分に合わせる (全体の強さだけ下げると、遮る物の上に四角全体の形のフレアが残る)
 */
struct LensSource {
    vec2 u;
    vec2 v;
    vec2 ex;
    vec2 halfSize;
    vec2 offset;
    float radius;
};

LensSource lensSource(vec4 visible) {
    CelestialShape shape = shadowLightShape();
    LensSource s;
    s.radius = shape.size;
    vec3 c = normalize(shadowLightPosition);
    vec3 r = mat3(gbufferModelView) * shape.right;
    vec3 t = mat3(gbufferModelView) * shape.up;
    // tan = xy / -z の微分
    float rz2 = shape.size / max(c.z * c.z, 1e-6);
    s.u = (r.xy * -c.z + c.xy * r.z) * rz2;
    s.v = (t.xy * -c.z + c.xy * t.z) * rz2;
#if SUN_MOON_STYLE == 0
    s.offset = s.u * visible.x + s.v * visible.y;
    s.u *= visible.z;
    s.v *= visible.w;
#else
    s.offset = vec2(0.0);
#endif
    s.ex = normalize(s.u);
    s.halfSize = vec2(length(s.u), abs(dot(s.v, vec2(-s.ex.y, s.ex.x))));
    return s;
}

// 光源を向き n (単位ベクトル) へ射影した半幅 (支持関数)。縁の法線が n の像を光源の形で畳み込んだ時のぼけの幅
float lensSourceSupport(LensSource s, vec2 n) {
#if SUN_MOON_STYLE == 0
    return abs(dot(n, s.u)) + abs(dot(n, s.v));
#else
    return s.radius;
#endif
}

// 光源の中心からのずれ d を四角の直交座標へ
vec2 lensSourceLocal(LensSource s, vec2 d) { return vec2(dot(d, s.ex), dot(d, vec2(-s.ex.y, s.ex.x))); }

const int LENS_GHOST_COUNT = GHOST_S.length() < LENS_GHOST_LIMIT ? GHOST_S.length() : LENS_GHOST_LIMIT;
const int LENS_SCREEN_GHOST_COUNT = GHOST_S.length() < LENS_SCREEN_GHOST_LIMIT ? GHOST_S.length() : LENS_SCREEN_GHOST_LIMIT;
// 画面の光条の線の数 (偶数枚なら枚数の半分、奇数枚なら枚数)
const int LENS_SCREEN_STAR_LINES = LENS_BLADES % 2 == 0 ? LENS_BLADES / 2 : LENS_BLADES;
// 内向き・外向きとも辺が曲がるほど、同じ向きに回折する直線部分が短い。芯の強度はその長さの二乗に比例する近似
const float LENS_STAR_EDGE = LENS_BLADES > 0 ? 1.0 - abs(LP_BLADE_ROUNDNESS) : 1.0;

float lensStarEdge(float fNumber) {
#ifndef LENS_INWARD_BLADES
    // 外向きの丸い羽根は絞ると開口を切る辺が直線に近づく。内向きの羽根と完全な円形絞りは除く
    if (LP_BLADE_ROUNDNESS > 0.0 && LP_BLADE_ROUNDNESS < 1.0) {
        const vec2 straightenRange = vec2(4.0, 16.0);
        return mix(LENS_STAR_EDGE, 1.0, smoothstep(straightenRange.x, straightenRange.y, fNumber));
    }
#endif
    return LENS_STAR_EDGE;
}

/*
 * ゴースト (光源 1 個, 解析的)
 * Lee & Eisemann 2013 の近軸行列近似。表のゴーストごとに、画素 y (tan 座標) に届く光線の前玉の高さ h を逆算し、
 * 前玉の縁 (円) と絞り (多角形) の両方を通るかで形を決める。光源の位置 lightTan で 2 つの円がずれるので、
 * 光源が端へ行くほどゴーストは欠けた形 (レモン形・三日月形) になる
 * 明るさ: 照度 E の平行光が入射瞳に入り、倍率 A で広がる -> センサー照度 R E / A^2。
 * シーンの輝度と同じ単位にするためカメラの式 (E_sensor = pi L / 4N^2) で割り戻す
 * 縁にはフレネル回折のリンギング (長波長ほど縞の間隔が広い)。波長ごとに位置と大きさが少しずつ違い、縁が虹色になる
 * 光源の大きさは、縁の向きごとの光源の幅 (lensSourceSupport) で縁をぼかす。バニラの大きな四角では角の丸い四角に近いぼけになる
 * 戻り値は照度 1 あたりの輝度 (光源の照度を掛けて使う)
 */
vec3 lensGhosts(vec2 yTan, vec2 lightTan, float fNumber, float pxTan, LensSource src) {
    float rStop = 0.5 / fNumber * GHOST_KA_MAIN;
    float rFront = max(GHOST_FRONT_RADIUS, 0.55 / LP_F_OPEN);
#ifdef LENS_GHOST_TUNED
    rFront *= LP_GHOST_FRONT_SCALE;
#endif

    vec3 wSum = vec3(0.0);
    for (int k = 0; k < LENS_SPECTRAL_SAMPLES; k++) wSum += wavelengthToRgb(lensWavelength(k, LENS_SPECTRAL_SAMPLES));
    // 縁のぼけが外へはみ出す幅 (光源の幅の最大の半分。ゴーストの外接円をこの分だけ広げる)
#if SUN_MOON_STYLE == 0
    float sourceExtent = 0.5 * max(length(src.u + src.v), length(src.u - src.v));
#else
    float sourceExtent = 0.5 * src.radius;
#endif

    // ループの回数は composite25 が書いた値 (SSBO) で決め、コンパイラに全展開させない。AMD のコンパイラは定数の回数だと
    // 全展開して final の機械語が設定によって 2〜4 倍になる。設定で決まる分岐を #if / const にする規則は、使わない側のリンクとレジスタの話で、
    // ここは同じ処理の回数を実行時にするだけで分岐ではない (値は定数と同じで出力は変わらない)
    int ghostCount = min(int(frameData.postParams[4].x), LENS_GHOST_COUNT);
    int spectralCount = min(int(frameData.postParams[4].y), LENS_SPECTRAL_SAMPLES);

    vec3 sum = vec3(0.0);
    for (int g = 0; g < ghostCount; g++) {
#ifdef LENS_GHOST_TUNED
        if (((LP_GHOST_MASK >> g) & 1) == 0) continue;
#endif
        // 550nm で外接円を求め、画素が入らないゴーストは飛ばす (大半の画素は 0-2 個しか当たらない)
        float s = GHOST_S[g].y;
        float a = GHOST_A[g].y;
        float ka = GHOST_KA[g].y;
        float kb = GHOST_KB[g].y;
        if (abs(ka) < 1e-4) continue;
        vec2 hStop = -kb * lightTan / ka;
        float rStopH = rStop / abs(ka);
        if (length(hStop) > rFront + rStopH) continue;
        // 画素より小さい像は面積を広げ、同じ倍率の二乗で光量を割る。中心の位置には生の倍率を使う
        const float minRadiusPx = 1.25;
        float pupil = min(rFront, rStopH);
        float minScale = max(LENS_GHOST_MIN_SCALE, minRadiusPx * pxTan / pupil);
        vec2 squeeze = vec2(LP_SQUEEZE, 1.0);
        vec2 center = s * lightTan;
        float radius = max(abs(a), minScale) * pupil;
        if (rStopH < rFront) {
            center += a * hStop / squeeze;
        }
        vec2 rel = yTan - center;
        rel.x *= LP_SQUEEZE;
        // 波長ごとの位置のずれ (分散) の分だけ広げる
        float spread = (abs(GHOST_S[g].z - GHOST_S[g].x) + abs(GHOST_A[g].z - GHOST_A[g].x) * rFront) * length(lightTan);
        // 縁のぼけのはみ出し: 前玉は s、絞りはそこから a kb / ka だけずれた中心の光源位置に対する微分
        vec2 sourceScale = s * squeeze - (rStopH < rFront ? a * kb / ka : 0.0);
        float sourceSpread = maxOf(abs(sourceScale)) * sourceExtent;
        if (length(rel) > radius * 1.15 + spread + sourceSpread + 0.02) continue;
        // 縁の向きの光源の幅は 550nm の位置で求める (波長ごとの差は小さく、波長ごとに求めると重い)
        vec2 h0 = (yTan - s * lightTan) * squeeze;
        vec2 st0 = ka * h0 + a * kb * lightTan;
        float rimSource = lensSourceSupport(src, h0 / max(length(h0), 1e-6));
        float stopSource = lensSourceSupport(src, st0 / max(length(st0), 1e-6));

        for (int k = 0; k < spectralCount; k++) {
            float l = lensWavelength(k, LENS_SPECTRAL_SAMPLES);
            float sl = ghostLagrange(GHOST_S[g], l);
            float raw = ghostLagrange(GHOST_A[g], l);
            float al = ghostScaleClamp(raw, minScale);
            float kal = ghostLagrange(GHOST_KA[g], l);
            float kbl = ghostLagrange(GHOST_KB[g], l);
            vec2 c = sl * lightTan;
            vec2 delta = (yTan - c) * squeeze;
            vec2 h = delta / al;
            vec2 st = (kal * delta + raw * kbl * lightTan) / al;
            float rimN = length(h) / rFront;
            float stopN = length(st) / (rStop * apertureShape(atan(st.y, st.x)));
            // 縁の幅 (正規化座標): 画素の大きさと、縁の法線の向きの光源の幅による広がり
            float edgeRim = (pxTan + abs(sl) * rimSource) / (abs(al) * rFront) + 0.01;
            float pxStop = pxTan * abs(kal / al) / rStop;
            float edgeStop = pxStop + abs(kal * sl - raw * kbl) * stopSource / (abs(al) * rStop) + 0.01;
            float inside = saturate((1.0 - rimN) / edgeRim + 0.5) * saturate((1.0 - stopN) / edgeStop + 0.5);
            if (inside <= 0.0) continue;
            // 縞は縁のくっきりしたゴーストの、縁から数画素の範囲にだけ出す (ぼけたゴーストの内側に同心円が並ばないように)
            float ePx = max(1.0 - stopN, 0.0) / pxStop;
            float sharp = saturate(2.0 * pxStop / edgeStop);
            float ring = 1.0 + LP_RINGING * sharp * exp(-ePx * 0.15) * cos(ePx * 0.8 * (LENS_REF_WAVELENGTH / l));
            float energy = ghostReflectance(g, l) / (al * al);
            sum += wavelengthToRgb(l) * (inside * ring * energy);
        }
    }
    vec3 c = sum / max(wSum, 1e-6) * (4.0 * fNumber * fNumber / PI);
#ifdef LENS_GHOST_TUNED
    c = mix(vec3(luminance(c)), c, LP_GHOST_SATURATION);
#endif
    return c;
}

/*
 * スターバースト (絞りの Fraunhofer 回折)
 * 事前ベイクの極座標テクスチャ (tools/gen_lens_textures.py) を引く。光条の向きは絞り羽根に垂直で、
 * 偶数枚なら枚数本、奇数枚なら 2 倍の本数。赤の光条が青より長い
 * 中心 (Airy 円盤) は太陽の円盤と重なるので消す
 * 戻り値は照度 1 あたりの輝度。光条は Airy 円盤のピーク輝度 (1.17 / 半径^2) に対する比で焼いてある
 * d: 光源からのずれ (tan)
 */
const float LENS_STAR_DISPLAY_SCALE = 0.4;
vec3 lensStarburst(vec2 d, float airyTan, float sourceRadius, float pxTan, float straight) {
    float r = length(d) / airyTan;
    if (r >= LENS_STAR_R_MAX) return vec3(0.0);
#if LENS_BLADES > 0
    const float spikes = float(LENS_BLADES % 2 == 0 ? LENS_BLADES : LENS_BLADES * 2);
    const float period = TAU / spikes;
    float phi = mod(atan(d.y, d.x) - DOF_BLADE_ROTATION, period);
    float local = min(phi, period - phi) / (period * 0.5);
    /*
     * 太さ: 光条の中心からの角度を縮めて引く。中心の線の上の値はそのままなので、根元の明るさと長さは変わらない
     * 先端の細り: 半径に比例して太さを絞り、先端を尖らせる (WIDTH 1.0・TAPER 0.0 で以前と同じ)
     * 光条の間の中点より外は端の値 (中点の値) が続くので、細くしても光条の間に段差は出ない
     */
    // 絞ると筋が伸びても横幅まで同じ比では増えない。直線の羽根ほど先が細い
    float referenceAiry = LENS_STAR_AIRY * (LENS_STAR_DISPLAY_SCALE * straight) * LP_STAR_SIZE * sqrt(8.0 / LENS_F_REFERENCE);
    float width = mix(min(referenceAiry / airyTan, 1.0), 1.0, 1.0 - straight);
    local /= width * LENS_STARBURST_WIDTH * (1.0 - LENS_STARBURST_TAPER * (r / LENS_STAR_R_MAX));
#else
    float local = 0.0;
#endif
    // 中心の強い回折縞は拡大せず、滑らかにした筋を光源の縁まで延ばす
    const float rootAiry = 3.5;
    float v = log(max(r, rootAiry) / LENS_STAR_R_MIN) / log(LENS_STAR_R_MAX / LENS_STAR_R_MIN);
    const float tileW = 1.0 / 8.0;
    float u = clamp(local, 0.5 / 128.0, 1.0 - 0.5 / 128.0);
    vec3 e = textureLod(lensStarburstTex, vec2((float(LENS_STAR_TILE) + u) * tileW, v), 0.0).rgb;
    e *= e;
    e *= e;
    float edge = smoothstep(sourceRadius - pxTan, sourceRadius + pxTan, length(d));
    float window = edge * (1.0 - smoothstep(0.8, 1.0, v));
    return e * window * (1.17 / (airyTan * airyTan));
}

// 広い滲みの点像分布 (平面で積分 1)。中心が鋭く裾の長い形 (1 + (d/σ)^2)^-1.5
float lensWidePsf(float d, float sigma) {
    float t = 1.0 + sqr(d / sigma);
    return 1.0 / (TAU * sigma * sigma * t * sqrt(t));
}

/*
 * 一様に光る長方形 (中心からのずれ q, 半幅 h) で畳み込んだ lensWidePsf。点像は sigma / (2 pi (r^2 + sigma^2)^1.5) なので、
 * 長方形の上の積分は長方形の立体角の式 atan(x y / (sigma sqrt(x^2 + y^2 + sigma^2))) の 4 隅の和で閉じる
 */
float lensWidePsfRect(vec2 q, vec2 h, float sigma) {
    vec4 x = vec4(h.x, -h.x, h.x, -h.x) - q.x;
    vec4 y = vec4(h.y, h.y, -h.y, -h.y) - q.y;
    vec4 f = atan(x * y / (sigma * sqrt(x * x + y * y + sigma * sigma)));
    return (f.x - f.y - f.z + f.w) / (TAU * 4.0 * h.x * h.y);
}

// 光源の形で畳み込んだ広い滲み (d は光源の中心からのずれ)。丸い円盤は点像のまま (円盤は滲みの広がりより十分小さい)
float lensSourceWidePsf(LensSource s, vec2 d, float sigma) {
#if SUN_MOON_STYLE == 0
    return lensWidePsfRect(lensSourceLocal(s, d), s.halfSize, sigma);
#else
    return lensWidePsf(length(d), sigma);
#endif
}

float lensDirt(vec2 uv) {
    float dirt = textureLod(lensDirtTex, uv, 0.0).r;
    // コントラスト: 低いとフレアの形が、高いと汚れの模様が支配的になる (Chapman 2017)
    return mix(0.5, dirt, 0.25 + 1.5 * LP_DIRT_CONTRAST) * 2.0;
}

/*
 * 光源 1 個 (太陽・月) のフレア全体。uv は画素の位置、lightUv は光源の画面位置
 * (既存のプリセットは歪曲後の元画像の座標、LENS_FLARE_OUTPUT_SPACE では両方とも出力の座標)
 * 戻り値は照度 1 あたりの輝度 (光源の照度と見え具合を掛けて使う)。lightTint は光源の色 (輝度 1 に正規化)
 * starGain は光条だけに掛ける倍率 (夜の月で弱める)
 * visible はバニラの四角のうち見えている部分 (lensSource)。光源の位置はその中心に置く
 */
vec3 lensFlare(vec2 uv, vec2 lightUv, vec3 lightTint, float starGain, vec4 visible) {
    vec2 yTan = uvToTan(uv);
    LensSource src = lensSource(visible);
    vec2 lightTan = uvToTan(lightUv) + src.offset;
    float fNumber = lensFNumber();
    float pxTan = 2.0 * lensTanHalf().y / viewHeight;
    vec2 d = yTan - lightTan;
    vec3 flare = vec3(0.0);

    // 月面を拡大すると点光源近似の像が月の暗部を覆う。直径が画面高の 3〜15% の間で退かせる
#if SUN_MOON_STYLE == 2
    float pointGain = 1.0 - smoothstep(0.03, 0.15, src.radius / lensTanHalf().y);
#else
    const float pointGain = 1.0;
#endif
#ifdef LENS_GHOSTS
    if (pointGain > 0.0) flare += lensGhosts(yTan, lightTan, fNumber, pxTan, src) * (LP_GHOSTS * LENS_GHOST_GAIN * pointGain);
#endif

#ifdef LENS_STARBURST
    if (LP_STARBURST > 0.0 && LENS_STAR_EDGE > 0.0) {
        // 絞るほど光条は長く強い (回折角は F 値に比例)。丸い羽根ほど光条は弱い
        float n = fNumber / LENS_F_REFERENCE;
        // 回折表を広角で見える寸法まで縮める。半径の二乗で割る前に面積比を掛け、芯を白飛びさせない
        float straight = lensStarEdge(fNumber);
        float scale = LENS_STAR_DISPLAY_SCALE * straight;
        float airy = LENS_STAR_AIRY * scale * LP_STAR_SIZE * sqrt(n);
        float gain = LP_STARBURST * LENS_STAR_GAIN * sqr(scale) * clamp(n, 0.5, 3.0) * sqr(straight);
        // 開放付近は羽根が開口の外へ退いて開口がほぼ円になり、光条はほとんど出ない (オールドレンズの開放でくっきりした星にしない)
        float stopDown = saturate((fNumber / LP_F_OPEN - 1.0) / LENS_STAR_STOPDOWN_RANGE);
        gain *= mix(LENS_STAR_OPEN, 1.0, stopDown);
    #if SUN_MOON_STYLE == 0
        /*
         * バニラの四角: 四角の一番近い点から引き、四角で畳み込んだ明るさへ割り戻す (近い所の滲みの比で近似)。
         * 中心の 1 点から引くと、四角より大きい丸い輪と中心からの光条が四角の上に出た
         */
        vec2 q = lensSourceLocal(src, d);
        vec2 qOut = q - clamp(q, -src.halfSize, src.halfSize);
        if (length(qOut) < LENS_STAR_R_MAX * airy) {
            vec2 dNear = qOut.x * src.ex + qOut.y * vec2(-src.ex.y, src.ex.x);
            float sigma = airy * LENS_STAR_SOURCE_SIGMA;
            gain *= lensWidePsfRect(q, src.halfSize, sigma) / lensWidePsf(length(qOut), sigma);
            flare += lensStarburst(dNear, airy, pxTan, pxTan, straight) * (gain * starGain);
        }
    #else
        flare += lensStarburst(d, airy, src.radius, pxTan, straight) * (gain * starGain * pointGain);
    #endif
    }
#endif

#ifdef LENS_HALO
    if (LP_HALO > 0.0) {
        // 画面中心を囲む虹色のリング (鏡筒・絞りの反射)。光源の側だけ明るい
        vec2 dir = yTan / max(length(yTan), 1e-5);
        vec2 ldir = lightTan / max(length(lightTan), 1e-5);
        float facing = pow(saturate(dot(dir, ldir) * 0.5 + 0.5), 6.0) * saturate(length(lightTan) * 3.0);
        vec3 ring = vec3(0.0);
        vec3 wSum = vec3(0.0);
        for (int k = 0; k < LENS_SPECTRAL_SAMPLES; k++) {
            float l = lensWavelength(k, LENS_SPECTRAL_SAMPLES);
            vec3 w = wavelengthToRgb(l);
            // 波長による半径の差は幅の半分程度 (幅と同じだと青から赤まで分かれた虹の帯になり、空で目立った)
            float radius = LENS_HALO_RADIUS * (1.0 + 0.025 * (l - LENS_REF_WAVELENGTH) / LENS_CA_WAVELENGTH_RANGE);
            ring += w * exp(-sqr((length(yTan) - radius) / LENS_HALO_WIDTH));
            wSum += w;
        }
        flare += ring / max(wSum, 1e-6) * facing * (LP_HALO * LENS_HALO_GAIN / LENS_HALO_WIDTH);
    }
#endif

#ifdef LENS_VEILING_GLARE
    flare += vec3(lensSourceWidePsf(src, d, LENS_VEIL_SUN_SIGMA) * LP_VEILING_GLARE * LENS_VEIL_SUN_GAIN);
#endif

#ifdef LENS_DIRT
    if (LP_DIRT > 0.0) flare += vec3(lensDirt(uv) * lensSourceWidePsf(src, d, LENS_DIRT_SUN_SIGMA) * LP_DIRT * LENS_DIRT_SUN_GAIN);
#endif

    if (LP_STREAK > 0.0) {
        // アナモルフィックの横ストリーク: 光源の色に関係なくコーティングの青に染まる
        vec2 ds = d;
        float streakWidth = LENS_STREAK_SUN_WIDTH;
    #if SUN_MOON_STYLE == 0
        // バニラの四角: 四角の幅と高さの分だけ伸ばし、縦は四角の高さに広がった分だけ暗くする
        vec2 extent = vec2(lensSourceSupport(src, vec2(1.0, 0.0)), lensSourceSupport(src, vec2(0.0, 1.0)));
        ds = max(abs(ds) - extent, 0.0);
        streakWidth += 2.0 * extent.y / sqrt(PI);
    #endif
        float streak = exp(-abs(ds.x) / LENS_STREAK_SUN_LENGTH) * exp(-sqr(ds.y / LENS_STREAK_SUN_WIDTH));
        streak /= 2.0 * LENS_STREAK_SUN_LENGTH * sqrt(PI) * streakWidth;
        // 後で光源の色が掛かるので、その色を打ち消しておく (夕日でも青い)
        vec3 tint = LP_STREAK_TINT / luminance(LP_STREAK_TINT) / max(lightTint, vec3(0.05));
        flare += tint * (streak * LP_STREAK * LENS_STREAK_SUN_GAIN);
    }
    return flare;
}

#endif
