/*
 * SSBO binding 1 の末尾: 雨を遮るブロックの列 (RAIN_WET_EXPOSURE_MODE 2、lib/surface/rain_wet.glsl が読む)
 * カメラのブロックを中心に 256x256 列。値 = 列でいちばん高い雨を遮るブロックの y (カメラのブロックからの相対) + RAIN_ROOF_Y_BIAS。0 は記録なし
 * begin が空にし、影パスの地形 (shadow_terrain.vsh) が atomicMax で書き、不透明の gbuffers が読む
 * 影パスの頂点は真上の屋根を画面の外でも描くので、天空光 (ライトマップ) では分からないガラスの屋根も乾かせる
 * 書くプログラムは include の前に SSBO_RAIN_ROOF_WRITE を定義する
 */
#ifndef BUFFERS_RAIN_ROOF_GLSL
#define BUFFERS_RAIN_ROOF_GLSL

//@include "/lib/common/dimension.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/sky/precipitation.glsl"

// 雨の濡れを描く下限。begin・影・gbuffers が同じ値で消す・書く・読むを揃える (晴れのフレームは何もしない)
const float RAIN_WET_MIN = 0.001;

#ifdef RAIN_ROOF_COLUMNS
#ifdef SSBO_RAIN_ROOF_WRITE
    #define SSBO_RAIN_ROOF_ACCESS
#else
    #define SSBO_RAIN_ROOF_ACCESS readonly
#endif

const int RAIN_ROOF_SIDE = 256;
const int RAIN_ROOF_COUNT = RAIN_ROOF_SIDE * RAIN_ROOF_SIDE;
#ifdef RAIN_ROOF_PROJECTED
const int RAIN_ROOF_CLEAR_COUNT = WEATHER_WIND_SPEED > 0.0 ? 2 * RAIN_ROOF_COUNT : RAIN_ROOF_COUNT;
#else
const int RAIN_ROOF_CLEAR_COUNT = RAIN_ROOF_COUNT;
#endif
const int RAIN_ROOF_Y_BIAS = 32768;
// 列のいちばん上になりうる面の頂点の天空光の下限 (13.5 / 15)。スムーズライティングで角が隣の陰の 14 と混ざっても残す
const float RAIN_ROOF_MIN_SKY = 0.9;

// ガラスのテクスチャ色の表 (glass_atlas.glsl、98304 から 64 バイト) の後ろ。ガラスの設定で番地が動かないよう固定する
layout(std430, binding = 1) SSBO_RAIN_ROOF_ACCESS buffer RainRoofBuffer {
    layout(offset = 98368) uint columns[]; // 通常の高さと、風を使う時だけ同じ大きさの投影した高さを続けて持つ
} rainRoof;

#ifdef RAIN_ROOF_PROJECTED
// 雨粒が通る斜めの直線を 1 列にまとめる。原点の整数部分だけを引き、カメラの上下で列の境が動かないようにする
vec2 rainRoofProjection(float relY) {
    vec2 slope = precipitationWind() / RAIN_FALL_SPEED;
    float cameraY = float(getCameraBlock().y);
    return slope * (relY + cameraY) - floor(slope * cameraY);
}
#endif

// rel: カメラのブロックからの相対の列。範囲の外は -1
int rainRoofIndex(ivec2 rel) {
    ivec2 c = rel + RAIN_ROOF_SIDE / 2;
    if (any(lessThan(c, ivec2(0))) || any(greaterThanEqual(c, ivec2(RAIN_ROOF_SIDE)))) return -1;
    return c.x + c.y * RAIN_ROOF_SIDE;
}

#ifdef SSBO_RAIN_ROOF_WRITE
void recordRainRoof(ivec3 rel) {
    int index = rainRoofIndex(rel.xz);
    if (index < 0) return;
    uint height = uint(rel.y + RAIN_ROOF_Y_BIAS);
    atomicMax(rainRoof.columns[index], height);
#ifdef RAIN_ROOF_PROJECTED
    if (WEATHER_WIND_SPEED > 0.0) {
        // ブロックの中心を投影する。雨の傾きと高さの差が、その屋根の濡れの境をずらす
        ivec2 projected = rel.xz + ivec2(floor(vec2(0.5) + rainRoofProjection(float(rel.y) + 0.5)));
        int projectedIndex = rainRoofIndex(projected);
        if (projectedIndex >= 0) atomicMax(rainRoof.columns[RAIN_ROOF_COUNT + projectedIndex], height);
    }
#endif
}
#endif
#endif

#endif
