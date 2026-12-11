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
/*
 * 境目の作り方: 列の 0/1 を半幅 RAIN_EDGE_BLUR の滑らかな山でぼかし (どの向きにも同じ広がりのぼかしなので、屋根の角は半径 0.47 ブロックほどに丸まる)、
 * 屋根の端の真下 (ぼかした値 0.5) で濡れきり、そこから屋根の下へ境の幅 (RAIN_WET_EDGE_WIDTH) で乾く。
 * 屋根の下の帯は一様なぼかしでなく、外に落ちた雨の跳ねの点々にする (土の跳ねの 7-9 割は 20 cm 以内、50 cm まで届く)
 * 帯は細かい模様で少しずらし、ブロックの直線の縁を崩す (降り込む雨のむら)
 */
const float RAIN_EDGE_BLUR = 0.49;             // ぼかしの半幅 (ブロック、2x2 列で足りる大きさ)
const float RAIN_EDGE_SLOPE = 0.75;            // ぼかした値の境での傾き (1 / ブロック) x RAIN_EDGE_BLUR。smoothstep の中央の傾き 1.5 / 全幅
const float RAIN_EDGE_JITTER = 0.6;            // 境の帯をずらす量 (細かい模様の値に掛ける、ぼかした値の単位)
/*
 * cm の細かい模様 (rainDetail)。降り始めの滴の跡・屋根の下の跳ねの点・水たまりの縁のきめ・雪のザラメが 1 つを共有する
 * (別々の大きさで引くと勾配ノイズの展開が増え、地形のリンクが 1 割以上重くなった)
 */
const float RAIN_DETAIL_SCALE = 0.025;         // 模様の大きさ (ブロック、滴の跡の径 6-12 mm の 2-4 倍)
const float RAIN_SPECKLE_SOFT = 0.12;          // 点の縁のぼかし (模様の値)

float rainDetail(vec2 xz) {
    return puddleGradientNoise(xz / RAIN_DETAIL_SCALE, 9u);
}

// 模様が画素より細かい遠くで模様を消す割合 (1 = そのまま)
float rainDetailResolved(float footprint) {
    return 1.0 - smoothstep(0.5, 2.0, footprint / RAIN_DETAIL_SCALE);
}

/*
 * 点々 (0-1)。level (0-1) の割合の面積が点で覆われる。遠くで点が画素より細かいと、画素の中の平均 (level) に寄せる
 */
float rainSpeckle(float detail, float level, float footprint) {
    // 勾配ノイズはおよそ +-0.7。level 0 / 1 で必ず 0 / 1 になるよう、模様の幅の外まで広げてから比べる
    float soft = max(RAIN_SPECKLE_SOFT, footprint / RAIN_DETAIL_SCALE);
    return smoothstep(detail - soft, detail + soft, mix(-0.75 - soft, 0.75 + soft, level));
}

/*
 * 天空光で決める雨の当たり方 (0-1)。lm: 頂点の天空光 (lmcoord.y)、lmWidth: その画面の微分 (分岐の外で求める)、jitter: 境をずらす模様
 */
float rainSkyExposure(float lm, float lmWidth, float jitter) {
    float w = max(0.5 * lmWidth, 0.5 * optRainWetEdge * RAIN_SKY_PER_BLOCK) + 1e-4;
    return smoothstep(RAIN_SKY_EDGE - w, RAIN_SKY_EDGE + w, lm + RAIN_EDGE_JITTER * jitter * w);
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
 */
float rainRoofExposure(vec3 playerPos, vec3 geoN, float footprint, float skyExposure, float jitter) {
    if (geoN.y < -0.5) return 0.0;
    vec3 p = playerPos + getCameraFract();
    int cellY = int(floor(p.y - geoN.y * 0.01));
    vec2 q = p.xz + geoN.xz * 0.5;
    ivec2 cell = ivec2(floor(q));
    // 外周の 1 列を近似に戻すと、4 タップとも同じ範囲チェックで安全に読める
    if (any(greaterThanEqual(uvec2(cell + RAIN_ROOF_SIDE / 2 - 1), uvec2(RAIN_ROOF_SIDE - 2)))) return skyExposure;
    int index = (cell.y + RAIN_ROOF_SIDE / 2) * RAIN_ROOF_SIDE + cell.x + RAIN_ROOF_SIDE / 2;
    uint ground = uint(cellY + RAIN_ROOF_Y_BIAS);

    // 近い方の隣の列と斜めの列を混ぜる。自分の列の重みは列の境で 0.5、境から RAIN_EDGE_BLUR 離れると 1
    vec2 local = fract(q);
    ivec2 stepColumn = ivec2(step(vec2(0.5), local)) * 2 - 1;
    vec2 own = smoothstep(-RAIN_EDGE_BLUR, RAIN_EDGE_BLUR, min(local, 1.0 - local));
    int next = index + stepColumn.y * RAIN_ROOF_SIDE;
    float row = mix(rainRoofColumn(index + stepColumn.x, ground, skyExposure), rainRoofColumn(index, ground, skyExposure), own.x);
    float nextRow = mix(rainRoofColumn(next + stepColumn.x, ground, skyExposure), rainRoofColumn(next, ground, skyExposure), own.x);
    float blurred = mix(nextRow, row, own.y);
    blurred += RAIN_EDGE_JITTER * jitter * 4.0 * blurred * (1.0 - blurred);

    // 屋根の端の真下で濡れきり、境の幅 (画素より細くしない) だけ屋根の下へ減っていく (呼ぶ側が跳ねの点々にする)
    float width = max(optRainWetEdge, 2.0 * footprint);
    float band = clamp(RAIN_EDGE_SLOPE * width / RAIN_EDGE_BLUR, 1e-3, 0.5);
    return smoothstep(0.5 - band, 0.5, blurred);
}
#endif

/*
 * 吸水と水膜の係数
 * 暗さは線形の反射率の比 (測定は砂・土 0.55-0.75、石 0.65-0.88)
 * 膜は多孔度が高いほど吸われて張り始めが遅く (RAIN_FILM_ONSET)、張れる上限はむらのノイズと水たまりへの近さで決める
 */
/*
 * 濡れ (rainWetness x RAIN_WETNESS) がこの値で隙間が満ちきる。現実は滴の跡の点々 -> 一様に暗い -> 窪みの水たまり -> 全面の膜の順なので、
 * 水たまりが出始める濡れ (PUDDLE_GROWTH.x) で一様に暗くなりきる (0.6 では水たまりが出てから 25 秒ほど点々が残った)
 */
const float RAIN_SOAK_FULL = 0.3;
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
// 降り続いて一面に膜が張ると、0.82 でも遠くの地面全体が鏡に近づき、空を映す水たまりと見分けられなかった
const float RAIN_FILM_SMOOTHNESS = 0.72;
const float RAIN_FILM_F0 = 0.02;             // 水の F0
// 膜が凹凸を埋めて法線を面に寄せる割合。0.5 ではテクセルごとに傾いた自動法線が残り、灯りの照り返しがテクセルの四角に並んだ
// 以前は 1.6 cm のきらめきのセルが残りを受け持ったが、テクスチャより細かい点が艶に出た
const float RAIN_FILM_FLATTEN = 0.8;
const float RAIN_FILM_TEXEL_GLOSS = 0.06;    // テクセルごとの艶の差 (きらめき 100%)
// 膜のむら = 細かい模様 (puddleFineNoise、0.45 ブロック) x FINE + 主な水たまりの模様の偏差 (0.85-3.5 ブロック) x LOW。
// 標準偏差は合わせて 0.4 ほど。ブロックの格子にそろわない、大小の斑にする
const float RAIN_FILM_FINE = 1.2;
const float RAIN_FILM_LOW = 0.25;
/*
 * 降り続いた後の膜 (RAIN_WET_FULL_TIME、rainSaturation)。斑の切れ目を埋めて一面に張らせ、厚さのむらで濃淡を残す
 * 膜の薄い所 (むらの模様が -RANGE 以下) も FULL_MIN までは張り、むらの濃い所は上限まで張る
 */
const float RAIN_FILM_FULL_MIN = 0.45;
const float RAIN_FILM_FULL_RANGE = 0.6;

/*
 * 水たまりの深さと濁り。水そのものはほぼ透明で、暗く見えるのは水に満ちた地面と、深い所で光を返す濁り (泥・ちり)
 * 水面は水平で、底は主な模様 (窪地) に細かい起伏が乗る。深さ = 主な模様 - しきい値 + 起伏 (模様の値の単位)
 * 浅い縁は地面が透け、深い所ほど地面の模様が濁りの一様な色 (テクスチャの平均の色を暗くしたもの) に隠れる
 */
const float PUDDLE_BOTTOM_RELIEF = 0.16;     // 底の起伏 (細かい模様に掛ける)。浅い縁では起伏の頭が水面から出る
/*
 * 縁は地面のきめの等高線で、水位がきめの山と谷の間にある帯 (舗装 2.5-15 cm、土 10-25 cm) では骨材の先が水から出て、
 * 鏡と粗い艶がまだらに混ざる。縁の近くだけ、きめ (cm の模様) を深さに足してギザギザと小さな島にする
 */
const float PUDDLE_GRIT = 0.03;              // きめの深さ (主な模様の値。縁の帯の幅がおよそ 10 cm。きめの模様は rainDetail)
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
const float SLUSH_PATCH_RANGE = 0.6;         // 染みの斑の模様の範囲 (水膜のむらの模様)
const float SLUSH_GRAIN_CONTRAST = 0.12;     // ザラメの粒のかたまりの明暗 (模様は rainDetail)
const float SLUSH_SSS = 0.8;                 // 半透明 (表面下の散乱)
const float SLUSH_SMOOTHNESS = 0.55;         // 粒の表面の水の艶 (鏡にはしない)
const float SLUSH_GLINT = 0.6;               // 粒の表面の水のきらめき (水膜の量として渡す)
#endif

#endif
