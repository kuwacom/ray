/*
 * 太陽影マップの空間と歪み
 * shadow パス (書き込み) と参照側 (sky / surface モジュール) で必ず同じ関数を使うこと
 */
#ifndef COMMON_SHADOW_SPACE_GLSL
#define COMMON_SHADOW_SPACE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/uniforms.glsl"

// 中心付近ほど解像度を割く歪み。1 に近いほど中心に集中する
const float SHADOW_DISTORT_FACTOR = 0.85;
/*
 * 深度方向を圧縮して遠方のジオメトリが far で切れないようにする
 * 投影の深さ 256 ブロックを 1 / scale 倍に広げる。低い太陽では影の距離の両端が光の向きに 2D 離れるので、
 * 2D + 地形の高さの分 (SHADOW_DEPTH_MARGIN) が入るまで縮める (384 までは 0.2 のまま)
 */
const float SHADOW_DEPTH_RANGE = 256.0;
const float SHADOW_DEPTH_MARGIN = 512.0;
const float SHADOW_DEPTH_SCALE = min(0.2, SHADOW_DEPTH_RANGE / (2.0 * shadowDistance + SHADOW_DEPTH_MARGIN));

#if SHADOW_DISTORT_MODE == 1
/*
 * 対数の歪み: uv の半径 = ln(1 + k r) / ln(1 + k)。テクセルの大きさが (1 + k r) に比例し、画面の画素と同じく距離に比例して伸びる
 * (0.85 の歪みは端で 2 乗に伸びるので、影の距離を延ばすと近くも D / 解像度に比例して粗くなる)
 * 中心のテクセルは同じ影の距離と解像度の 0.85 の歪み (MODE 0) と同じにする (解像度の設定 = 足元の細かさ。それより細かくすると近くの地形が影マップの面積を使い、影パスが重くなる)
 * LOD の時は uv の半径を SHADOW_LOG_MAP_SCALE 倍にして影マップの真ん中だけを使い、影パスのフラグメントを減らす。
 * 影の正方形の角 (clip の半径 1〜√2) の地形はその外の細い輪 (f 0.7 で uv の半径 0.70〜0.77) に描かれ、そこより外はどの三角形も描かない。
 * 輪は捨てない: 読み手は xz の距離で切るので、高い所や低い所の画素は clip の半径が 1 を越えても読む
 * 中心を保ったまま使う面積を減らすので、中間から遠くが粗くなる
 */
#ifdef SHADOW_LOD
    const float SHADOW_LOG_MAP_SCALE = SHADOW_LOD_MAP_SCALE;
#else
    const float SHADOW_LOG_MAP_SCALE = 1.0;
#endif
// 中心の伸び ln(1 + k) / k (uv を SHADOW_LOG_MAP_SCALE 倍にした後の中心の伸びが MODE 0 の 1 - F になる値)
const float SHADOW_LOG_CENTER = (1.0 - SHADOW_DISTORT_FACTOR) * SHADOW_LOG_MAP_SCALE;
// ln(1 + k) / k = c を k = ln(1 + k) / c の反復で解く (この範囲では縮小写像で、5 回で 0.1% 以内に収まる)
const float SHADOW_LOG_K0 = log(1.0 / SHADOW_LOG_CENTER) / SHADOW_LOG_CENTER;
const float SHADOW_LOG_K1 = log(1.0 + SHADOW_LOG_K0) / SHADOW_LOG_CENTER;
const float SHADOW_LOG_K2 = log(1.0 + SHADOW_LOG_K1) / SHADOW_LOG_CENTER;
const float SHADOW_LOG_K3 = log(1.0 + SHADOW_LOG_K2) / SHADOW_LOG_CENTER;
const float SHADOW_LOG_K4 = log(1.0 + SHADOW_LOG_K3) / SHADOW_LOG_CENTER;
const float SHADOW_LOG_K = log(1.0 + SHADOW_LOG_K4) / SHADOW_LOG_CENTER;
// 書き手と読み手で同じ値を使うため、反復の残差を含めた実際の ln(1 + k) / k を使う面積の幅で割った中心の伸び
const float SHADOW_LOG_SCALE0 = log(1.0 + SHADOW_LOG_K) / SHADOW_LOG_K / SHADOW_LOG_MAP_SCALE;
// これより小さい k r は log(1 + x) の丸めが効くので級数で求める
const float SHADOW_LOG_SERIES_MAX = 1e-3;

float shadowDistortScale(vec2 clipXY) {
    float x = SHADOW_LOG_K * length(clipXY);
    float lnRatio = x < SHADOW_LOG_SERIES_MAX ? 1.0 - 0.5 * x : log(1.0 + x) / x;
    return SHADOW_LOG_SCALE0 / lnRatio;
}
#else
float shadowDistortScale(vec2 clipXY) {
    return length(clipXY) * SHADOW_DISTORT_FACTOR + (1.0 - SHADOW_DISTORT_FACTOR);
}
#endif

vec3 distortShadowClip(vec3 clipPos) {
    return vec3(clipPos.xy / shadowDistortScale(clipPos.xy), clipPos.z * SHADOW_DEPTH_SCALE);
}

/*
 * 光芒のマーチで影マップを読む範囲 (その先は画面空間の光芒と目の位置の太陽の見え方)。霧の光を抑える「影マップより遠い地形」の境も同じ
 * マーチの点の数は変わらないので、影の距離に合わせて延ばすと近くの光芒が粗くなる。延ばすのはこの長さまで
 */
const float SHADOW_VL_RANGE = min(shadowDistance, 512.0);

/*
 * 影パスで描かない遠くの小物の境 (SHADOW_PROP_LOD、SHADOW_PROP_TEXEL ブロック)。影マップのテクセルがこれより大きい所では、草や花の影は 1 テクセルに満たず、
 * 書いてもちらつくだけで影パスのラスタが増える。葉などの大きな物は残す
 */

vec3 playerToShadowView(vec3 playerPos) {
    return (shadowModelView * vec4(playerPos, 1.0)).xyz;
}

// 歪み前の影クリップ座標 (正射影なので w 除算不要)
vec3 playerToShadowClip(vec3 playerPos) {
    return (shadowProjection * vec4(playerToShadowView(playerPos), 1.0)).xyz;
}

// 影マップ参照用の [0,1] 座標 (歪み込み)
vec3 playerToShadowScreen(vec3 playerPos) {
    return distortShadowClip(playerToShadowClip(playerPos)) * 0.5 + 0.5;
}

// 4 テクセルを比較して双線形に補間する (ハードウェア比較フィルタの代わり)
float shadowCompareBilinear(sampler2D tex, vec2 uv, float z) {
    const float res = float(shadowMapResolution);
    vec2 px = uv * res - 0.5;
    vec2 f = fract(px);
    vec4 d = textureGather(tex, (floor(px) + 1.0) / res, 0);
    vec4 v = step(vec4(z), d);
    return mix(mix(v.w, v.z, f.x), mix(v.x, v.y, f.x), f.y);
}

// 影マップ 1 テクセルがワールドで何ブロックに相当するか (バイアス計算用)
float shadowTexelWorldSize(vec2 clipXY) {
#if SHADOW_DISTORT_MODE == 1
    // 径方向の微分 d(uv)/dr = k / ((1 + k r) ln(1 + k)) の逆数
    return 2.0 * shadowDistance / float(shadowMapResolution) * (1.0 + SHADOW_LOG_K * length(clipXY)) * SHADOW_LOG_SCALE0;
#else
    float s = shadowDistortScale(clipXY);
    // 歪み q = p / s(p) の径方向微分は (1-F)/s^2 なので、その逆数倍に引き伸ばされる
    return 2.0 * shadowDistance / float(shadowMapResolution) * s * s / (1.0 - SHADOW_DISTORT_FACTOR);
#endif
}

#endif
