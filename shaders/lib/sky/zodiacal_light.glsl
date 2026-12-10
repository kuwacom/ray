/*
 * 黄道光 (sky モジュール)。惑星間の塵が散乱する太陽の光で、黄道に沿って太陽に近いほど明るく、反太陽点で少し明るい (対日照)
 * 明るさは Leinert et al., "The 1997 reference of diffuse night sky brightness", A&AS 127 (1998) の黄道光の表
 * (STScI TIR-CRDS-2015-01 表 1 の V 等/平方秒角に写したもの) を、離角 40 度以上で log10 S10 の多項式に当てはめた値
 * (誤差 平均 0.03、最大 0.16 dex。離角 40 度より太陽に近い所は 40 度の値で止める。夜はほとんど地平の下)
 */
#ifndef SKY_ZODIACAL_LIGHT_GLSL
#define SKY_ZODIACAL_LIGHT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"

// 実在の星の表を使う夜空 (celestial.glsl の SKY_USE_STAR_CATALOG と同じ条件) だけ。表のない夜空は夜の下限が空の明るさを受け持つ
#if !defined SKY_SKIP_BACKGROUND && defined SKY_DRAW_BACKGROUND && defined STAR_CATALOG && defined WORLD_OVERWORLD && defined STARS
// J2000 の黄道の北極 (黄道傾斜 23.439 度)
const vec3 ZODIACAL_ECLIPTIC_POLE = vec3(0.0, -0.397777, 0.917482);
// 当てはめの離角の下限 (度)
const float ZODIACAL_MIN_ELONGATION = 40.0;
// 太陽の色 (5,778 K の黒体の線形 Rec.709、輝度 1)。Leinert の表の黄道光の色は太陽よりわずかに赤いが、その量は入れていない
const vec3 ZODIACAL_COLOR = vec3(1.1098, 0.9762, 0.9130);
/*
 * log10 S10 = Σ c_ij x^i cos^j β (x = 1 - 離角 / 180 度)。係数は x の次数ごとに cos β の 0〜3 次
 * (x の 1 次の項は置かない。反太陽点で離角について滑らかにするため)
 */
const vec4 ZODIACAL_X0 = vec4(1.81770, -0.01105, -0.24096, 0.66047);
const vec4 ZODIACAL_X2 = vec4(-0.19854, 1.44744, -7.73430, 4.47408);
const vec3 ZODIACAL_X3 = vec3(0.60004, 2.43815, 2.72113);
const vec2 ZODIACAL_X4 = vec2(-0.49523, -1.87869);

// 向き q の黄道光 (S10、大気の外)。q と sun は J2000 の赤道座標の単位ベクトル
float zodiacalLight(vec3 q, vec3 sun) {
    float sinBeta = dot(q, ZODIACAL_ECLIPTIC_POLE);
    float cosBeta = sqrt(max(1.0 - sinBeta * sinBeta, 0.0));
    vec3 qe = q - ZODIACAL_ECLIPTIC_POLE * sinBeta;
    vec3 se = sun - ZODIACAL_ECLIPTIC_POLE * dot(sun, ZODIACAL_ECLIPTIC_POLE);
    // 黄極ちょうどでは黄道面への射影が 0 になるので、小さな下限で割る (黄極の近くの値は当てはめの範囲の中で連続)
    float cosLongitude = dot(qe, se) * inversesqrt(max(dot(qe, qe) * dot(se, se), 1e-12));
    float elongation = max(degrees(acos(clamp(cosLongitude, -1.0, 1.0))), ZODIACAL_MIN_ELONGATION);
    float x = 1.0 - elongation / 180.0;
    vec4 c = vec4(1.0, cosBeta, cosBeta * cosBeta, cosBeta * cosBeta * cosBeta);
    float log10S10 = dot(ZODIACAL_X0, c) + x * x * (dot(ZODIACAL_X2, c) + x * (dot(ZODIACAL_X3, c.xyz) + x * dot(ZODIACAL_X4, c.xy)));
    return exp2(3.32192809 * log10S10);
}
#endif

#endif
