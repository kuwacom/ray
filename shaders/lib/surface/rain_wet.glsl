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
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/rain_roof.glsl"
//@include "/lib/surface/puddle.glsl"
//@include "/lib/sky/precipitation_roof.glsl"

#if defined RAIN_PUDDLES && defined HAS_SKY && RAIN_WET_MODE == 1
/*
 * 屋根の縁の天空光。スムーズライティングの頂点の天空光は、露天 (15) と屋根の下 (14) の間の頂点で 14.5 になる。
 * その値で切ると、境目が屋根の縁の真下の線にそろう (旧の 13〜15 の勾配は屋根の下へ 1〜2 ブロックにじんだ)
 */
const float RAIN_SKY_EDGE = 14.5 / 15.0;
const float RAIN_SKY_PER_BLOCK = 1.0 / 15.0;  // 屋根の縁で天空光が 1 ブロックに変わる量
/*
 * 雨が直接届く所で濡れきり、そこから屋根の下へ境の幅 (RAIN_WET_EDGE_WIDTH) で乾く。
 * 帯の上に雨の跳ねが届く斑を重ねる (土の跳ねの 7-9 割は 20 cm 以内、50 cm まで届く)。帯を途中で切らず連続させる
 */
const float RAIN_SPLASH_REACH = 0.5;
const float RAIN_SPLASH_SCALE = 0.19;
const mat2 RAIN_SPLASH_ROT = mat2(0.8, 0.6, -0.6, 0.8);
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
    float remaining = 1.0 - frameData.screenState.w;
    return 1.0 - remaining * sqrt(remaining);
#else
    return frameData.screenState.w;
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
// 屋根の列の外周では、帯の幅と斑の分だけ隣を見られないので天空光に戻す
const int RAIN_EAVE_RADIUS = 2;
bool rainEaveInRange(ivec2 cell) {
    return all(lessThan(uvec2(cell + RAIN_ROOF_SIDE / 2 - RAIN_EAVE_RADIUS), uvec2(RAIN_ROOF_SIDE - 2 * RAIN_EAVE_RADIUS)));
}

#ifdef RAIN_ROOF_WIND
// 屋根のある所だけ風上へたどる。ブロックの中心を絶対高度で投影すると、風が少し変わるだけで境が 1 列飛ぶ
bool rainWindReaches(vec3 p, uint top, vec3 dir, out bool wall) {
    wall = false;
    ivec3 cell = ivec3(floor(p)) + VOXEL_HALF;
    int endY = int(top) - RAIN_ROOF_Y_BIAS + VOXEL_HALF.y;
    ivec3 advance = ivec3(sign(dir));
    vec3 stepTime = 1.0 / max(abs(dir), vec3(1e-6));
    vec3 edge = mix(fract(p), 1.0 - fract(p), greaterThan(dir, vec3(0.0)));
    vec3 next = mix(edge * stepTime, vec3(1e6), equal(advance, ivec3(0)));
    // 上面だけでなく途中の壁にも当たる。遠い屋根や記録範囲外は真上の判定を残す
    const int WIND_MAX_CELLS = 32;
    for (int i = 0; i < WIND_MAX_CELLS; ++i) {
        if (!isInVoxelVolume(cell)) return false;
        if (!rainPassesBlock(fetchVoxelBlockId(cell))) {
            wall = cell.y < endY;
            return false;
        }
        int a = next.x < next.y ? (next.x < next.z ? 0 : 2) : (next.y < next.z ? 1 : 2);
        cell[a] += advance[a];
        if (cell.y > endY) return true;
        next[a] += stepTime[a];
    }
    return false;
}
#endif

#ifndef PUDDLE_REFLECT_PASS
const float RAIN_GUST_WIDTH = 2.0; // 風で届く縁は真上の縁の倍の幅で乾く
const float RAIN_GUST_RADIUS = 4.0;

// 同じ位置の頂点は隣の面でも同じ距離を使う。列ごとに近傍を切り替えると、L 字の角では斜めの列が突然消えて四角い境が残る
vec2 rainEaveDistances(vec3 playerPos, vec3 geoN, float sky) {
    vec2 distances = vec2(float(RAIN_EAVE_RADIUS), RAIN_GUST_RADIUS);
    vec3 p = playerPos + getCameraFract();
    // ブロック境界の浮動小数点の誤差で、同じ頂点が違う列を選ばないようにする
    const float GRID = 256.0;
    p = round(p * GRID) / GRID;
    vec2 q = round((p.xz + geoN.xz * 0.5) * GRID) / GRID;
    ivec2 cell = ivec2(floor(q));
    if (!rainEaveInRange(cell)) return distances;
    int groundY = int(floor(p.y - 0.01 * geoN.y)) - int(geoN.y < 0.5);
    uint ground = uint(groundY + RAIN_ROOF_Y_BIAS);
    int index = rainRoofIndex(cell);
    uint top = rainRoof.columns[index];
    vec2 local = fract(q);
    if (top == 0u) return sky > RAIN_SKY_EDGE ? vec2(0.0, RAIN_GUST_RADIUS) : distances;
    if (top <= ground) distances.x = 0.0;
    else {
        float nearest = sqr(float(RAIN_EAVE_RADIUS));
        ivec2 first = ivec2(step(0.5, local)) - RAIN_EAVE_RADIUS;
        for (int i = 0; i < 16; ++i) {
            ivec2 offset = ivec2(i % 4, i / 4) + first;
            uint neighbor = rainRoof.columns[index + offset.x + offset.y * RAIN_ROOF_SIDE];
            vec2 d = max(abs(local - vec2(offset) - 0.5) - 0.5, 0.0);
            if (neighbor == 0u ? sky > RAIN_SKY_EDGE : neighbor <= ground) nearest = min(nearest, dot(d, d));
        }
        distances.x = sqrt(nearest);
    }
#ifdef RAIN_ROOF_WIND
    if (WEATHER_WIND_SPEED > 0.0 && top > ground && geoN.y > 0.5) {
        // 屋根の下面で風上の縁までの距離を測る。風速が変わっても投影先の端数を残す
        vec3 start = p + vec3(0.0, 0.01, 0.0);
        float height = max(float(int(top) - RAIN_ROOF_Y_BIAS) - start.y, 1.0);
        vec3 dir = rainUpwindDirection();
        vec2 along = dir.xz / maxOf(abs(dir.xz));
        vec2 across = vec2(-along.y, along.x);
        vec2 projected = start.xz + dir.xz * height;
        float edge = abs(along.x) > abs(along.y) ? fract(-projected.x * sign(along.x)) : fract(-projected.y * sign(along.y));
        float depth = 0.0;
        for (int i = 0; i < int(RAIN_GUST_RADIUS); ++i) {
            int column = rainRoofIndex(ivec2(floor(projected + along * depth)));
            if (column < 0) return distances;
            if (rainRoof.columns[column] != top) break;
            depth = edge + float(i) + 0.01;
        }
        if (depth >= RAIN_GUST_RADIUS) return distances;
        dir.xz += along * (depth / height);
        // 壁の端で一気に乾かさないよう、遮られた所は左右の床に雨が届く距離も調べる。壁をまたいだ水は拾わない
        int blocked = 0;
        for (int i = 0; i <= 2 * int(RAIN_GUST_RADIUS); ++i) {
            vec3 origin = start;
            float side = 0.0;
            if (i != 0) {
                int bit = 1 << (i & 1);
                if ((blocked & bit) != 0) continue;
                side = float((i - 1) / 2);
                origin.xz += across * ((i & 1) == 0 ? side + 0.5 : -side - 0.5);
                ivec3 probe = ivec3(floor(origin)) + VOXEL_HALF;
                if (!isInVoxelVolume(probe) || !rainPassesBlock(fetchVoxelBlockId(probe))) {
                    blocked |= bit;
                    continue;
                }
            }
            bool wall;
            if (rainWindReaches(origin, top, dir, wall)) {
                distances.y = length(vec2(depth, side));
                break;
            }
            if (i == 0 && !wall) break;
        }
    }
#endif
    return distances;
}
#endif

/*
 * 上のブロックの列で決める雨の当たり方 (0-1)。面のブロックのセルより高い所に雨を遮る面があれば乾く
 * 側面は面の前の列、上向きの面は自分の列を見る。記録の無い列 (影パスの範囲の外) は天空光 (skyExposure) を使う
 * x は直接届く雨、y は屋根の下の跳ねも含めた水膜。風を使う時も真上が開いた所は濡らす
 */
vec2 rainRoofExposure(vec3 playerPos, vec3 geoN, float footprint, float skyExposure, vec2 surface, vec2 distances) {
    if (geoN.y < -0.5) return vec2(0.0);
    vec3 p = playerPos + getCameraFract();
    int cellY = int(floor(p.y - geoN.y * 0.01));
    vec2 q = p.xz + geoN.xz * 0.5;
    ivec2 cell = ivec2(floor(q));
    if (!rainEaveInRange(cell)) return vec2(skyExposure);
    int index = (cell.y + RAIN_ROOF_SIDE / 2) * RAIN_ROOF_SIDE + cell.x + RAIN_ROOF_SIDE / 2;
    // 側面の前の列では、同じ高さの遮蔽物も雨をさえぎる
    uint ground = uint(cellY + RAIN_ROOF_Y_BIAS - int(geoN.y < 0.5));
    uint top = rainRoof.columns[index];
    if (top == 0u) return vec2(skyExposure);
    if (top <= ground) return vec2(1.0);
    float direct = 0.0;
#ifdef RAIN_ROOF_WIND
    bool wall;
    if (WEATHER_WIND_SPEED > 0.0 && rainWindReaches(p + geoN * 0.01, top, rainUpwindDirection(), wall)) direct = 1.0;
#endif
#ifdef PUDDLE_REFLECT_PASS
    // 光子の発射面を決める所では、跳ねだけで濡れた場所には水面がない
    return vec2(direct);
#else
    float width = clamp(max(optRainWetEdge, 2.0 * footprint), 1e-4, float(RAIN_EAVE_RADIUS) - RAIN_SPLASH_REACH);
    // 面に固定した異なる向き・大きさの塊を重ね、ブロックやテクセルの格子を斑に出さない
    vec2 uv = RAIN_SPLASH_ROT * surface / (RAIN_SPLASH_SCALE * float(noiseTextureResolution));
    float patches = mix(textureLod(noisetex, uv, 0.0).r, textureLod(noisetex, RAIN_SPLASH_ROT * uv * 2.3, 0.0).g, 0.35);
    float reach = min(optRainWetEdge, RAIN_SPLASH_REACH) * smoothstep(0.40, 0.72, patches);
    float distance = distances.x - reach;
#ifdef RAIN_ROOF_WIND
    if (WEATHER_WIND_SPEED > 0.0) {
        if (geoN.y < 0.5 || optRainWetEdge == 0.0) return vec2(direct, max(direct, 1.0 - smoothstep(0.0, width, distance)));
        distance = min(distance, (distances.y - reach) / RAIN_GUST_WIDTH);
    }
#endif
    return vec2(direct, 1.0 - smoothstep(0.0, width, distance));
#endif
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
