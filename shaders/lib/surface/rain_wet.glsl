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
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/rain_roof.glsl"
//@include "/lib/surface/puddle.glsl"

#if defined RAIN_PUDDLES && defined HAS_SKY && RAIN_WET_MODE == 1
/*
 * 屋根の縁の天空光。スムーズライティングの頂点の天空光は、露天 (15) と屋根の下 (14) の間の頂点で 14.5 になる。
 * その値で切ると、境目が屋根の縁の真下の線にそろう (旧の 13〜15 の勾配は屋根の下へ 1〜2 ブロックにじんだ)
 */
const float RAIN_SKY_EDGE = 14.5 / 15.0;
const float RAIN_SKY_PER_BLOCK = 1.0 / 15.0;  // 屋根の縁で天空光が 1 ブロックに変わる量
/*
 * 境目の作り方: 列の 0/1 を半幅 RAIN_EDGE_BLUR の滑らかな山でぼかし (どの向きにも同じ広がりのぼかしなので、屋根の角は半径 0.47 ブロックほどに丸まる)、
 * 屋根の端の真下 (ぼかした値 0.5) で濡れきり、そこから屋根の下へ境の幅 (RAIN_WET_EDGE_WIDTH) で乾く。
 * 屋根の下の帯は外に落ちた雨の跳ねが届く幅 (土の跳ねの 7-9 割は 20 cm 以内、50 cm まで届く)。帯を途中で切らず連続させる
 */
const float RAIN_EDGE_BLUR = 0.49;             // ぼかしの半幅 (ブロック、2x2 列で足りる大きさ)
const float RAIN_EDGE_SLOPE = 0.75;            // ぼかした値の境での傾き (1 / ブロック) x RAIN_EDGE_BLUR。smoothstep の中央の傾き 1.5 / 全幅
// 側面の模様にも高さを使い、水平座標をそのまま使った縦筋を防ぐ
int rainSurfaceAxis(vec3 normal) {
    vec3 axis = abs(normal);
    if (axis.y >= max(axis.x, axis.z)) return 1;
    return axis.x >= axis.z ? 0 : 2;
}

vec2 rainSurfacePos(vec3 pos, int axis) {
    if (axis == 1) return pos.xz;
    return axis == 0 ? pos.zy : pos.xy;
}

float rainCoverageProgress() {
#if RAIN_WET_FULL_TIME > 0
    // 降り始めに跡が付き、残った隙間が埋まるにつれて濡れる面積の増加は遅くなる
    float remaining = 1.0 - frameData.screenState.z;
    return 1.0 - remaining * sqrt(remaining);
#else
    return 0.7 * rainWetness;
#endif
}

#if RAIN_WET_EDGE_MODE == 0
float rainPixelCoverage(vec2 texel, ivec3 blockPos, int face, float progress) {
    // 同じ絵を敷いた隣のブロックや反対側の面に同じ滴が並ばないよう、ブロックと面も種にする
    uvec3 seed = uvec3(uvec2(texel), uint(face)) ^ (uvec3(blockPos) * uvec3(15331u, 74017u, 34729u));
    float arrival = mix(0.04, 0.96, hash3(seed).x);
    return smoothstep(arrival - 0.04, arrival + 0.04, progress);
}
#else
const float RAIN_DROP_SPACING = 0.0625;

float rainRoundCoverage(vec2 surface, int layer, float progress, float footprint) {
    float resolved = 1.0 - smoothstep(0.25, 1.0, footprint / RAIN_DROP_SPACING);
    float average = progress * progress;
    if (resolved == 0.0) return average;

    vec2 grid = surface / RAIN_DROP_SPACING;
    ivec2 cell = ivec2(floor(grid));
    vec2 p = fract(grid);
    float coverage = 0.0;
    // 落ちる位置をセル全体に散らし、隣のセルから広がった点とも重ねる。隣の 1 セルより遠くからは届かない
    for (int i = 0; i < 9; ++i) {
        ivec2 offset = ivec2(i % 3, i / 3) - 1;
        vec3 drop = hash3(uvec3(uvec2(cell + offset), uint(layer)));
        float age = max(progress - 0.72 * drop.z, 0.0);
        float spread = age / (1.0 - 0.72 * drop.z);
        float radius = mix(0.20, 0.88, spread * spread);
        vec2 delta = p - vec2(offset) - (0.92 * drop.xy + 0.04);
        float edge = 1.0 - smoothstep(sqr(radius - 0.03), sqr(radius + 0.03), dot(delta, delta));
        coverage = max(coverage, smoothstep(0.0, 0.04, age) * edge);
    }
    // 跡が重なった後に残る小さな隙間にも水が広がる
    return mix(average, mix(coverage, 1.0, smoothstep(0.78, 1.0, progress)), resolved);
}
#endif

/*
 * 天空光で決める雨の当たり方 (0-1)。lm: 頂点の天空光 (lmcoord.y)、lmWidth: その画面の微分 (分岐の外で求める)
 */
float rainSkyExposure(float lm, float lmWidth) {
    float w = max(0.5 * lmWidth, 0.5 * optRainWetEdge * RAIN_SKY_PER_BLOCK) + 1e-4;
    return smoothstep(RAIN_SKY_EDGE - w, RAIN_SKY_EDGE + w, lm);
}

#ifdef RAIN_ROOF_COLUMNS
// 列の露出 (記録の無い列は天空光)
float rainRoofColumn(int index, uint ground, float skyExposure) {
    uint top = rainRoof.columns[index];
    return top == 0u ? skyExposure : float(top <= ground);
}

/*
 * 上のブロックの列で決める雨の当たり方 (0-1)。面のブロックのセルより高い所に雨を遮る面があれば乾く
 * 側面は面の前の列、上向きの面は自分の列を見る。記録の無い列 (影パスの範囲の外) は天空光 (skyExposure) を使う
 * 風を使う時は、雨粒と平行な列のうち自分より高い所に遮りがあるかを調べる
 */
float rainRoofExposure(vec3 playerPos, vec3 geoN, float footprint, float skyExposure) {
    if (geoN.y < -0.5) return 0.0;
    vec3 p = playerPos + getCameraFract();
    int cellY = int(floor(p.y - geoN.y * 0.01));
    vec2 q = p.xz + geoN.xz * 0.5;
    ivec2 cell = ivec2(floor(q));
    // 外周の 1 列を近似に戻すと、4 タップとも同じ範囲チェックで安全に読める
    if (any(greaterThanEqual(uvec2(cell + RAIN_ROOF_SIDE / 2 - 1), uvec2(RAIN_ROOF_SIDE - 2)))) return skyExposure;
    int index = (cell.y + RAIN_ROOF_SIDE / 2) * RAIN_ROOF_SIDE + cell.x + RAIN_ROOF_SIDE / 2;
    // 側面の前の列では、同じ高さの遮蔽物も雨をさえぎる
    uint ground = uint(cellY + RAIN_ROOF_Y_BIAS - int(geoN.y < 0.5));
    float unrecordedExposure = skyExposure;
#ifdef RAIN_ROOF_PROJECTED
    if (WEATHER_WIND_SPEED > 0.0) {
        vec2 projected = q + rainRoofProjection(p.y);
        ivec2 projectedCell = ivec2(floor(projected));
        if (all(lessThan(uvec2(projectedCell + RAIN_ROOF_SIDE / 2 - 1), uvec2(RAIN_ROOF_SIDE - 2)))) {
            // 真上に屋根の記録があれば、斜めの列が空なのは風で雨が当たるため。地下や記録の外では天空光へ戻す
            if (rainRoof.columns[index] > ground) unrecordedExposure = 1.0;
            q = projected;
            index = RAIN_ROOF_COUNT + rainRoofIndex(projectedCell);
        }
    }
#endif

    // 近い方の隣の列と斜めの列を混ぜる。自分の列の重みは列の境で 0.5、境から RAIN_EDGE_BLUR 離れると 1
    vec2 local = fract(q);
    ivec2 stepColumn = ivec2(step(vec2(0.5), local)) * 2 - 1;
    vec2 own = smoothstep(-RAIN_EDGE_BLUR, RAIN_EDGE_BLUR, min(local, 1.0 - local));
    int next = index + stepColumn.y * RAIN_ROOF_SIDE;
    float row = mix(rainRoofColumn(index + stepColumn.x, ground, unrecordedExposure), rainRoofColumn(index, ground, unrecordedExposure), own.x);
    float nextRow = mix(rainRoofColumn(next + stepColumn.x, ground, unrecordedExposure), rainRoofColumn(next, ground, unrecordedExposure), own.x);
    float blurred = mix(nextRow, row, own.y);

    // 屋根の端の真下で濡れきり、境の幅 (画素より細くしない) だけ屋根の下へ減っていく
    float width = max(optRainWetEdge, 2.0 * footprint);
    float band = clamp(RAIN_EDGE_SLOPE * width / RAIN_EDGE_BLUR, 1e-3, 0.5);
    return smoothstep(0.5 - band, 0.5, blurred);
}
#endif

/*
 * 吸水と水膜の係数
 * 暗さは線形の反射率の比 (測定は砂・土 0.55-0.75、石 0.65-0.88)
 * 膜は多孔度が高いほど吸われて張り始めが遅い。吸水と艶の濃淡は滴の小さな跡より大きな模様で残す
 */
const float RAIN_FILM_VARIATION_SCALE = 2.4;
const vec2 RAIN_SOAK_VARIATION = vec2(0.70, 1.18);
/*
 * 満ちた時の暗さ = RAIN_SOAK_DARKEN x sqrt(多孔度 x RAIN_SOAK_POROSITY_REF)
 * Ray の推定の多孔度は明るい面ほど小さく (明るい砂 0.24、石 0.38、土 0.55)、比例させると明るい砂や石が濡れても乾いた所と
 * ほとんど見分けられなかった。平方根で小さい多孔度を持ち上げ、砂 0.70・石 0.62・土 0.54 (線形の比) にする。多孔度 0 は暗くしない
 */
const float RAIN_SOAK_DARKEN = 0.8;
const float RAIN_SOAK_POROSITY_REF = 0.6;
const vec2 RAIN_FILM_ONSET = vec2(0.18, 0.62); // 多孔度 0 / 1 での膜の張り始めの濡れ
const float RAIN_FILM_RISE = 0.3;            // 張り始めから上限までの濡れの幅
// 全面が濡れても光が一様に写らないよう膜の厚さに差を残す
const vec2 RAIN_FILM_CAP = vec2(min(RAIN_WET_GLOSS_MIN, RAIN_WET_GLOSS_MAX), RAIN_WET_GLOSS_MAX) * 0.01;
const float RAIN_FILM_NEAR_PUDDLE = 0.30;    // 水たまりの周りから先に膜が張る
// 膜が張りきった所の滑らかさ。下の凹凸が透けて平らな水面より粗い。0.88 では膜の斑が水たまりと同じ鋭さで空を映し、水たまりが目立たなかった
// 降り続いて一面に膜が張ると、0.82 でも遠くの地面全体が鏡に近づき、空を映す水たまりと見分けられなかった
const float RAIN_FILM_SMOOTHNESS = 0.72;
const float RAIN_FILM_F0 = 0.02;             // 水の F0
// 膜が凹凸を埋めて法線を面に寄せる割合。0.5 ではテクセルごとに傾いた自動法線が残り、灯りの照り返しがテクセルの四角に並んだ
// 以前は 1.6 cm のきらめきのセルが残りを受け持ったが、テクスチャより細かい点が艶に出た
const float RAIN_FILM_FLATTEN = 0.8;
const float RAIN_FILM_TEXEL_GLOSS = 0.06;    // テクセルごとの艶の差 (きらめき 100%)
// 濡れた地面は微小面の点を使わず、旧来のセルの大きさを水膜の近景の範囲にだけ使う
// 以前の濡れた地面のセルは 1.6 cm。近景の変更は、このセルが従来の絵に出ていた距離でだけ見せる
const int RAIN_FILM_CELLS_PER_BLOCK = 64;

/*
 * 水たまりの深さと濁り。水そのものはほぼ透明で、暗く見えるのは水に満ちた地面と、深い所で光を返す濁り (泥・ちり)
 * 水面は水平で、深さは主な模様 (窪地) と水位の差で決める
 * 浅い縁は地面が透け、深い所ほど地面の模様が濁りの一様な色 (テクスチャの平均の色を暗くしたもの) に隠れる
 * 凹凸は水面の下の深さにだけ使い、縁の帯の途中で水面を細かい島に分けない
 */
const float PUDDLE_DEPTH_PER_SIGMA = 0.02;   // 主な模様の 1 標準偏差の深さ (m)。深い所で 3-5 cm
const float PUDDLE_TURBIDITY = 15.0;         // 濁りの消散係数 (1/m、PUDDLE_DEPTH_SHADE = 1)。往復で深さ 3 cm の透過が 0.4
const float PUDDLE_SILT_LOD = 4.0;           // 濁りの色に使うミップ (16 px のテクスチャで 1 テクセル = 平均の色)
const float PUDDLE_SILT_DARKEN = 0.7;        // 濁りの色の暗さ (濡れた泥)
// 水の下の地面は、水面の全反射で返る光をもう一度吸うので、満ちた地面よりさらに少し暗い (Lekner & Dorf 1988)
const float PUDDLE_BED_DARKEN = 0.85;
const float PUDDLE_WATER_F0 = 0.02;          // 水面の F0 (水膜と同じ。斜めから見るとフレネルで強く映る)

/*
 * 雨に打たれた雪 (MAT_SNOW)。乾いた新雪の可視の反射率 0.9-0.97 に対し、水を含んで粒が丸く大きくなった雪は 0.65-0.8、
 * 汚れて水を含んだ雪は 0.4 ほどまで下がる (Warren 1982、Malinka ほか 2022 の融けた雪の 0.95 -> 0.65)。雨の 1 回で 0.07-0.12 下がる観測もある
 * 隙間に水が入ると氷と水の屈折率が近いので粒の境の散乱が減り、光が深く入って半透明に、水の赤の吸収で少し青灰色に見える
 */
const vec3 SLUSH_TINT = vec3(0.72, 0.76, 0.8);  // 水を含みきった雪の色の倍率 (線形)
const float SLUSH_PATCH_MIN = 0.55;          // 水の染みの薄い所の割合 (染みの濃い所が 1)
const float SLUSH_GRAIN_SCALE = 0.025;      // ザラメの粒のかたまりの大きさ (ブロック)
const float SLUSH_GRAIN_CONTRAST = 0.12;     // ザラメの粒のかたまりの明暗
const float SLUSH_SSS = 0.8;                 // 半透明 (表面下の散乱)
const float SLUSH_SMOOTHNESS = 0.55;         // 粒の表面の水の艶 (鏡にはしない)
const float SLUSH_GLINT = 0.6;               // 粒の表面の水のきらめき (水膜の量として渡す)
#endif

#endif
