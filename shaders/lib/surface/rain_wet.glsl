/*
 * 雨に濡れた地面の水膜 (RAIN_WET_MODE 1、gbuffers_solid.fsh)
 * 暗さと艶を別の量で決める (Lagarde 2013、Lekner & Dorf 1988): 暗くなるのは粒の隙間が水で満ちる吸水で、素材の多孔度に従ってほぼ一様に進む。
 * 艶は表面に張る薄い水膜で、膜は凹凸と水の集まり方でむらになり、張った所だけ鏡に近づく。
 * 1 つの値で暗さと艶を同時に上げると、地面全体が同じ艶のビニールのようにのっぺり見えた
 * 雨が当たるか (境目) は、上のブロックの列 (lib/buffers/rain_roof.glsl) か、屋根の縁で切った天空光で決める
 */
#ifndef SURFACE_RAIN_WET_GLSL
#define SURFACE_RAIN_WET_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/rain_roof.glsl"
//@include "/lib/surface/puddle.glsl"

#if defined RAIN_PUDDLES && defined HAS_SKY && RAIN_WET_MODE == 1
/*
 * 屋根の縁の天空光。スムーズライティングの頂点の天空光は、露天 (15) と屋根の下 (14) の間の頂点で 14.5 になる。
 * その値で切ると、境目が屋根の縁の真下の線にそろう (旧の 13〜15 の勾配は屋根の下へ 1〜2 ブロックにじんだ)
 */
const float RAIN_SKY_EDGE = 14.5 / 15.0;
const float RAIN_SKY_PER_BLOCK = 1.0 / 15.0;  // 屋根の縁で天空光が 1 ブロックに変わる量
const float RAIN_EDGE_MAX = 0.49;              // 列の箱の半幅の上限 (2x2 列で足りる大きさ)

/*
 * 天空光で決める雨の当たり方 (0-1)。lm: 頂点の天空光 (lmcoord.y)、lmWidth: その画面の微分 (分岐の外で求める)
 */
float rainSkyExposure(float lm, float lmWidth) {
    float w = max(0.5 * lmWidth, 0.5 * optRainWetEdge * RAIN_SKY_PER_BLOCK) + 1e-4;
    return smoothstep(RAIN_SKY_EDGE - w, RAIN_SKY_EDGE + w, lm);
}

#ifdef RAIN_ROOF_COLUMNS
/*
 * 上のブロックの列で決める雨の当たり方 (0-1)。面のブロックのセルより高い所に雨を遮る面があれば乾く
 * 側面は面の前の列、上向きの面は自分の列を見る。境の幅 (と画素の大きさ) の箱で列の 0/1 を面積で混ぜ、
 * 屋根の縁の真下で幅を持たせて切り替える。記録の無い列 (影パスの範囲の外) は天空光 (skyExposure) を使う
 */
float rainRoofExposure(vec3 playerPos, vec3 geoN, float footprint, float skyExposure) {
    if (geoN.y < -0.5) return 0.0;
    vec3 p = playerPos + getCameraFract();
    int cellY = int(floor(p.y - geoN.y * 0.01));
    vec2 q = p.xz + geoN.xz * 0.5;
    float hw = clamp(max(0.5 * optRainWetEdge, footprint), 1e-3, RAIN_EDGE_MAX);
    ivec2 cell = ivec2(floor(q));
    // 外周の 1 列を近似に戻すと、4 タップとも同じ範囲チェックで安全に読める
    if (any(greaterThanEqual(uvec2(cell + RAIN_ROOF_SIDE / 2 - 1), uvec2(RAIN_ROOF_SIDE - 2)))) return skyExposure;
    int index = (cell.y + RAIN_ROOF_SIDE / 2) * RAIN_ROOF_SIDE + cell.x + RAIN_ROOF_SIDE / 2;
    uint ground = uint(cellY + RAIN_ROOF_Y_BIAS);
    uint center = rainRoof.columns[index];
    float exposure = center == 0u ? skyExposure : float(center <= ground);

    // 箱は 1 ブロックより小さいので、列をまたぐ向きだけ隣の露出を混ぜる
    vec2 local = fract(q);
    vec2 outside = hw - min(local, 1.0 - local);
    if (max(outside.x, outside.y) <= 0.0) return exposure;
    ivec2 stepColumn = ivec2(step(vec2(0.5), local)) * 2 - 1;
    vec2 weight = max(outside, vec2(0.0)) / (2.0 * hw);
    float upper = exposure;
    if (outside.x > 0.0) {
        uint x = rainRoof.columns[index + stepColumn.x];
        upper = mix(exposure, x == 0u ? skyExposure : float(x <= ground), weight.x);
    }
    if (outside.y <= 0.0) return upper;
    int next = index + stepColumn.y * RAIN_ROOF_SIDE;
    uint z = rainRoof.columns[next];
    float lower = z == 0u ? skyExposure : float(z <= ground);
    if (outside.x > 0.0) {
        uint diagonal = rainRoof.columns[next + stepColumn.x];
        lower = mix(lower, diagonal == 0u ? skyExposure : float(diagonal <= ground), weight.x);
    }
    return mix(upper, lower, weight.y);
}
#endif

/*
 * 吸水と水膜の係数
 * 暗さは線形の反射率の比 (測定は砂・土 0.55-0.75、石 0.65-0.88)
 * 膜は多孔度が高いほど吸われて張り始めが遅く (RAIN_FILM_ONSET)、張れる上限はむらのノイズと水たまりへの近さで決める
 */
const float RAIN_SOAK_FULL = 0.6;            // 濡れ (rainWetness x RAIN_WETNESS) がこの値で隙間が満ちきる
/*
 * 満ちた時の暗さ = RAIN_SOAK_DARKEN x sqrt(多孔度 x RAIN_SOAK_POROSITY_REF)
 * Ray の推定の多孔度は明るい面ほど小さく (明るい砂 0.24、石 0.38、土 0.55)、比例させると明るい砂や石が濡れても乾いた所と
 * ほとんど見分けられなかった。平方根で小さい多孔度を持ち上げ、砂 0.70・石 0.62・土 0.54 (線形の比) にする。多孔度 0 は暗くしない
 */
const float RAIN_SOAK_DARKEN = 0.8;
const float RAIN_SOAK_POROSITY_REF = 0.6;
const vec2 RAIN_FILM_ONSET = vec2(0.18, 0.62); // 多孔度 0 / 1 での膜の張り始めの濡れ
const float RAIN_FILM_ONSET_NOISE = 0.1;     // むらで張り始めをずらす幅
const float RAIN_FILM_RISE = 0.3;            // 張り始めから上限までの濡れの幅
// 膜の上限はむらのノイズをこの範囲で 0 -> 1 にする。中間の薄い膜が一面に広がると全体が一様に光ったので、
// 張った所と張らない所がおよそ半々の斑になるよう狭い範囲で切る
const vec2 RAIN_FILM_PATCH = vec2(-0.2, 0.25);
const float RAIN_FILM_CAP = 0.95;
const float RAIN_FILM_NEAR_PUDDLE = 0.35;    // 水たまりの周りでむらに足す量 (周りから先に膜が張る)
const float RAIN_FILM_WALL = 0.35;           // 側面の膜の割合 (水が流れ落ちて溜まらない)
// 膜が張りきった所の滑らかさ。下の凹凸が透けて平らな水面より粗い。0.88 では膜の斑が水たまりと同じ鋭さで空を映し、水たまりが目立たなかった
const float RAIN_FILM_SMOOTHNESS = 0.82;
const float RAIN_FILM_F0 = 0.02;             // 水の F0
const float RAIN_FILM_FLATTEN = 0.5;         // 膜が凹凸を埋めて法線を面に寄せる割合

// 水膜の厚さのむら (-1 〜 1 付近)。2 つの大きさの勾配ノイズで、ブロックの格子にそろわない斑にする
const float RAIN_FILM_SCALE = 1.1;  // 大きい斑の大きさ (ブロック)
float rainFilmNoise(vec2 xz) {
    vec2 p = xz / RAIN_FILM_SCALE;
    float n = puddleGradientNoise(p, 5u);
    n += 0.6 * puddleGradientNoise(PUDDLE_OCTAVE_ROT * p * 2.7 + 7.3, 6u);
    return n * 1.6;
}
#endif

#endif
