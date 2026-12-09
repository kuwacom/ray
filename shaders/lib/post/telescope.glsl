/*
 * 望遠鏡のレンズ (LENS_PRESET 19、post モジュール)
 * 口径 D を固定した瞳 (副鏡による中央遮蔽の直径比 ε と、副鏡を支える支柱) の回折像・露出の F 値・目で覗いた時の明るさを与える。
 * 倍率はゲームの視野 (スパイグラス・Zoom MOD の投影) のままで、焦点距離 = センサーの高さ / 2 x gbufferProjection[1][1]
 * 関数は設定と投影 (gbufferProjection) だけを読み、画素の位置と角度は引数で受けるので、星や深天体を描くパスがどこでも (fragment・compute) 呼べる。
 * 星の回折像を呼ぶのは夜空の背景を描く所 (今は deferred30 の lib/sky/celestial.glsl) だけにし、反射や水の空には展開しない
 */
#ifndef POST_TELESCOPE_GLSL
#define POST_TELESCOPE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"

#ifdef LENS_TELESCOPE
const float TELESCOPE_DIAMETER = float(TELESCOPE_APERTURE);
const float TELESCOPE_EPSILON = float(TELESCOPE_OBSTRUCTION) * 0.01;
// 支柱の幅 (mm)。光条の長さは波長 / 幅、明るさは支柱の面積の割合で決まる
const float TELESCOPE_SPIDER_WIDTH = 1.0;
// 支柱は副鏡の縁から鏡筒の縁まで
const float TELESCOPE_SPIDER_LENGTH = 0.5 * TELESCOPE_DIAMETER * (1.0 - TELESCOPE_EPSILON);
const float TELESCOPE_PUPIL_AREA = 0.25 * PI * TELESCOPE_DIAMETER * TELESCOPE_DIAMETER;
// 屈折望遠鏡 (中央遮蔽 0) には副鏡も支柱も無い。値付きにして Iris のブール設定として拾われないようにする
#if TELESCOPE_OBSTRUCTION > 0 && TELESCOPE_SPIDER > 0
    #define TELESCOPE_SPIKES 1
const float TELESCOPE_SPIDER_AREA = float(TELESCOPE_SPIDER) * TELESCOPE_SPIDER_WIDTH * TELESCOPE_SPIDER_LENGTH;
#else
const float TELESCOPE_SPIDER_AREA = 0.0;
#endif
const float TELESCOPE_OPEN_AREA = TELESCOPE_PUPIL_AREA * (1.0 - TELESCOPE_EPSILON * TELESCOPE_EPSILON) - TELESCOPE_SPIDER_AREA;
// 光を通す面積の、遮るもののない同じ口径の円に対する割合
const float TELESCOPE_OPEN_FRACTION = TELESCOPE_OPEN_AREA / TELESCOPE_PUPIL_AREA;
/*
 * 支柱の光条に行く光の割合。瞳 = 環 - 支柱の |FT|^2 は、環の回折像 (面積 A_環) + 支柱の回折像 (A_支柱) + 打ち消し合う項 (-2 A_支柱、芯の近く) なので、
 * 芯と環に 1 - この割合、光条にこの割合を配る
 */
const float TELESCOPE_SPIKE_SHARE = TELESCOPE_SPIDER_AREA / TELESCOPE_OPEN_AREA;
// 光条の直線の本数。向かい合う 2 本の支柱 (4 本の十字) の光条は同じ直線に重なる
#if TELESCOPE_SPIDER == 4
const int TELESCOPE_SPIKE_LINES = 2;
#else
const int TELESCOPE_SPIKE_LINES = TELESCOPE_SPIDER;
#endif
// 色ごとの代表の波長 (mm)。回折像の大きさは波長に比例するので、環と光条の先は色づく
const vec3 TELESCOPE_WAVELENGTH = vec3(610e-6, 550e-6, 465e-6);
// 暗順応した目の瞳 (mm)
const float TELESCOPE_EYE_PUPIL = 7.0;
// 倍率 1 の画角 (縦 70 度、肉眼風の現像の基準の画素と同じ) の tan(35 度)
const float TELESCOPE_REFERENCE_TAN = 0.70020754;
// 画素への配り方 (星と同じ 2 次の B スプライン) の分散 (画素^2)
const float TELESCOPE_PIXEL_VARIANCE = 0.25;
// Airy の芯を近似するガウスの標準偏差 (x = π D θ / λ の単位。0.42 λ / D)
const float TELESCOPE_CORE_SIGMA = 1.32;
/*
 * 1 画素の幅 (x の単位) がこの範囲で、画素の中心の値から芯のガウスへ移る。粗い側は環が見える (1 画素 0.75 未満)、
 * 細かい側は環が画素に埋もれるので光を芯にまとめる (画素の中心の値だけでは星が画素をまたぐ時に明滅する)
 */
const vec2 TELESCOPE_RESOLVED_STEP = vec2(0.75, 1.5);
// 描く環の外側 (x)。強さは中心の約 1e-4
const float TELESCOPE_RING_REACH = 40.0;
// 光条を描く長さ (光条の向きの sinc^2 の 3 つめの谷、x = 3π)
const float TELESCOPE_SPIKE_ZEROS = 3.0;
// 光条の横の広がり (支柱の長さの向きの sinc^2、幅 λ / L) を近似するガウスの標準偏差 (λ / L の単位)
const float TELESCOPE_SPIKE_SIGMA = 0.38;
// 芯のガウスを探す範囲 (画素。標準偏差は最大で約 1 画素)
const float TELESCOPE_CORE_REACH = 4.0;

// 倍率 (縦 70 度の画角に対する)。これより広い画角では 1
float telescopeMagnification() {
    return max(gbufferProjection[1][1] * TELESCOPE_REFERENCE_TAN, 1.0);
}

// 露出の F 値。焦点距離 / 口径を、副鏡と支柱が遮る面積の分だけ暗くする (透過率 1 の模型)
float telescopeExposureFNumber(float focalLength) {
    return focalLength / TELESCOPE_DIAMETER / sqrt(TELESCOPE_OPEN_FRACTION);
}

/*
 * 目で覗いた時の、肉眼に対する明るさの倍率 (x: 点の光、y: 面の明るさ)。肉眼風の現像で使う
 * 点は口径で集めた光の分だけ明るいが、射出瞳 (口径 / 倍率) が目の瞳より大きい低い倍率では目に入る分 (倍率^2) まで。
 * 面の明るさは点の倍率を倍率^2 で割ったもので、射出瞳が目の瞳より小さい高い倍率で暗くなり、星が背景の星雲より際立つ
 */
vec2 telescopeVisualGain() {
    float m2 = sqr(telescopeMagnification());
    float point = min(TELESCOPE_OPEN_FRACTION * sqr(TELESCOPE_DIAMETER / TELESCOPE_EYE_PUPIL), m2);
    return vec2(point, point / m2);
}

// 星の光が届く角度 (rad)。星の表の候補をこの範囲で探す
float telescopeStarReach(float pixelAngle) {
    float reach = max(TELESCOPE_CORE_REACH * pixelAngle, TELESCOPE_RING_REACH * TELESCOPE_WAVELENGTH.r / (PI * TELESCOPE_DIAMETER));
#ifdef TELESCOPE_SPIKES
    reach = max(reach, TELESCOPE_SPIKE_ZEROS * TELESCOPE_WAVELENGTH.r / TELESCOPE_SPIDER_WIDTH);
#endif
    return reach;
}

// 2 J1(x) / x (x >= 0。Abramowitz & Stegun 9.4.4 と 9.4.6、誤差は 1e-7 程度)
float telescopeAiry(float x) {
    if (x < 3.0) {
        float y = sqr(x / 3.0);
        return 1.0 + y * (-1.1249997 + y * (0.42187146 + y * (-0.07908578 + y * (0.00886638 + y * (-0.00063522 + y * 0.00002218)))));
    }
    float y = 3.0 / x;
    float f = 0.79788456 + y * (0.00000156 + y * (0.01659667 + y * (0.00017105 + y * (-0.00249511 + y * (0.00113653 + y * -0.00020033)))));
    float t = x - 2.35619449 + y * (0.12499612 + y * (0.00005650 + y * (-0.00637879 + y * (0.00074348 + y * (0.00079824 + y * -0.00029166)))));
    return 2.0 * f * cos(t) / (x * sqrt(x));
}

/*
 * 1 個の星の光のうち、星から offset (画素、符号付き) の画素に入る割合 (色ごと)。pixelAngle は 1 画素の角度 (rad)
 * 環の瞳の回折像は、環が画素より粗い時は画素の中心の値 x 画素の面積、細かい時は芯をガウスで近似して画素の配り方と畳み込む (どちらも和が約 1)。
 * 支柱の光条は、光条の向きに sinc^2 (長さ λ / 幅)、横に幅 λ / L の線。光条の向きは画面に固定 (鏡筒は画面と回らない)
 */
vec3 telescopeStarWeight(vec2 offset, float pixelAngle) {
    float r = length(offset);
    // 1 画素の幅を x = π D θ / λ の単位で
    vec3 xStep = (PI * TELESCOPE_DIAMETER * pixelAngle) / TELESCOPE_WAVELENGTH;
    vec3 variance = sqr(TELESCOPE_CORE_SIGMA / xStep) + TELESCOPE_PIXEL_VARIANCE;
    vec3 weight = exp(-0.5 * r * r / variance) / (TAU * variance);
    /*
     * 環は緑の波長の 1 つだけを解く (色ごとに 3 回解くと、deferred30 が極限++ で最適化の打ち切りを越えた)。
     * 環が見えるのは 1 画素が約 0.1 秒角より細かい倍率 (1080p で約 2000 倍) からで、検証の倍率の上限 (100、試験 300) では芯のガウスになる
     */
    float resolved = 1.0 - smoothstep(TELESCOPE_RESOLVED_STEP.x, TELESCOPE_RESOLVED_STEP.y, xStep.g);
    if (resolved > 0.0) {
        float x = xStep.g * r;
        // 中央遮蔽: 振幅は外の円から内の円 (直径 ε D) を引いたもの。|振幅|^2 の積分は 4π (1 - ε^2)
        float ring = sqr(telescopeAiry(x) - TELESCOPE_EPSILON * TELESCOPE_EPSILON * telescopeAiry(TELESCOPE_EPSILON * x));
        // 打ち切りの縁が明るい星の周りに円く見えないように、外側の環を薄めて消す
        ring *= 1.0 - smoothstep(0.75 * TELESCOPE_RING_REACH, TELESCOPE_RING_REACH, x);
        weight = mix(weight, vec3(ring * xStep.g * xStep.g / (2.0 * TAU * (1.0 - TELESCOPE_EPSILON * TELESCOPE_EPSILON))), resolved);
    }
    weight *= 1.0 - TELESCOPE_SPIKE_SHARE;
#ifdef TELESCOPE_SPIKES
    // 光条の向きの 1 画素の幅を sinc の引数 π w θ / λ の単位で
    vec3 along = (PI * TELESCOPE_SPIDER_WIDTH * pixelAngle) / TELESCOPE_WAVELENGTH;
    vec3 acrossVariance = sqr(TELESCOPE_SPIKE_SIGMA * TELESCOPE_WAVELENGTH / (TELESCOPE_SPIDER_LENGTH * pixelAngle)) + TELESCOPE_PIXEL_VARIANCE;
    for (int i = 0; i < TELESCOPE_SPIKE_LINES; i++) {
        float angle = PI * float(i) / float(TELESCOPE_SPIKE_LINES);
        vec2 u = vec2(cos(angle), sin(angle));
        vec3 z = max(abs(dot(offset, u)) * along, vec3(1e-4));
        float across = dot(offset, vec2(-u.y, u.x));
        // 光条の向きは sinc^2 の積分 (λ / w) で割った密度 x 1 画素の角度、横はガウス
        vec3 line = sqr(sin(z) / z) * (along / PI) * exp(-0.5 * across * across / acrossVariance) / sqrt(TAU * acrossVariance);
        weight += line * step(z, vec3(TELESCOPE_SPIKE_ZEROS * PI)) * (TELESCOPE_SPIKE_SHARE / float(TELESCOPE_SPIKE_LINES));
    }
#endif
    return weight;
}
#endif

#endif
