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

float shadowDistortScale(vec2 clipXY) {
    return length(clipXY) * SHADOW_DISTORT_FACTOR + (1.0 - SHADOW_DISTORT_FACTOR);
}

vec3 distortShadowClip(vec3 clipPos) {
    return vec3(clipPos.xy / shadowDistortScale(clipPos.xy), clipPos.z * SHADOW_DEPTH_SCALE);
}

/*
 * 光芒のマーチで影マップを読む範囲 (その先は画面空間の光芒と目の位置の太陽の見え方)。霧の光を抑える「影マップより遠い地形」の境も同じ
 * マーチの点の数は変わらないので、影の距離に合わせて延ばすと近くの光芒が粗くなる。延ばすのはこの長さまで
 */
const float SHADOW_VL_RANGE = min(shadowDistance, 512.0);

/*
 * 影パスで描かない遠くの小物の境 (ブロック)。影マップのテクセルがこれより大きい所では、草や花の影は 1 テクセルに満たず、
 * 書いてもちらつくだけで影パスのラスタが増える。葉などの大きな物は残す
 */
const float SHADOW_PROP_TEXEL = 0.5;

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

// 影マップ 1 テクセルがワールドで何ブロックに相当するか (バイアス計算用)
float shadowTexelWorldSize(vec2 clipXY) {
    float s = shadowDistortScale(clipXY);
    // 歪み q = p / s(p) の径方向微分は (1-F)/s^2 なので、その逆数倍に引き伸ばされる
    return 2.0 * shadowDistance / float(shadowMapResolution) * s * s / (1.0 - SHADOW_DISTORT_FACTOR);
}

#endif
