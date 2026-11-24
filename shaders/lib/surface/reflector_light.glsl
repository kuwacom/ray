/*
 * 反射体の反射光 (REFLECTOR_LIGHT、surface モジュール。gi_raw.csh が GI の照度に足す)
 * ガラス・氷・金属・鉱物のブロックの面を平面鏡とみなし、太陽・月とブロックライトの鏡像 (虚像の光源) が周りの面を照らす光を求める
 * 平面鏡は光を集めないので、受ける面の照度は 反射率 x 光源の照度 のまま距離で落ちず、反射体の形の帯になる
 *
 * 軸に沿った面は整数の位置 (パネルは中央) にしか無いので、受信点から鏡像へ向かう線が面と交わる点のセルを 1 枚ずつ引くだけで済む。
 * セルを辿るレイと違い、読むのは面ごとに 1 回で、反射体が無い画素は読みだけで終わる。見つけた 1 点だけ、受信点から面と、面から光源の
 * 遮蔽をトレースする。粗い面 (金属・氷) は、面の縁をレイの広がり (距離 x 粗さ) の分だけぼかす (セルの 4 近傍で縁までの距離を見る)
 *
 * - 太陽・月: 向きだけなので鏡像は 1 本。面の向き (±x ±z と上) ごとに、光の向きを面で鏡映した向きを辿る
 * - ブロックライト: ビンの明るい光源 REFLECTOR_BLOCKLIGHT_COUNT 個を、面の向き (±x ±z) ごとに面の位置で鏡映して辿る
 *   (光源の位置を面の位置で鏡映した点が、その面の鏡像の光源)
 * - 空の光の跳ね返しは持たない。金属・鉱物は GI (RSM・SSGI・ボクセル RT) が色の付いた拡散の照り返しとして既に出している
 */
#ifndef SURFACE_REFLECTOR_LIGHT_GLSL
#define SURFACE_REFLECTOR_LIGHT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_color.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/material.glsl"
//@include "/lib/surface/sun_shadow.glsl"

#ifdef REFLECTOR_LIGHT

// 垂直入射の反射率。ガラスは板 1 枚 (表面 + 裏面の往復) の合計で見る
const float REFLECTOR_GLASS_F0 = 0.04;
const float REFLECTOR_ICE_F0 = 0.018;
const float REFLECTOR_GEM_F0 = 0.17;
// 宝石の反射に乗せるブロックの色の割合 (誘電体の反射は無色だが、鉱物の模様と色を残すと反射光で何のブロックか分かる)
const float REFLECTOR_GEM_TINT = 0.6;
// 反射のローブの半幅 (ラジアン)。面の縁をぼかす広がりの元 (Ray の粗さの値から、表の FWHM の半分)
const float REFLECTOR_SPREAD_GLASS = 0.002;
const float REFLECTOR_SPREAD_GEM = 0.008;
const float REFLECTOR_SPREAD_ICE = 0.02;
const float REFLECTOR_SPREAD_METAL = 0.13;
// ぼかしの半径 (ブロック) がこれ未満なら縁を見ない。上限は隣のセルまで
const float REFLECTOR_EDGE_MIN = 0.04;
const float REFLECTOR_EDGE_MAX = 0.5;
// 面から光を受ける側へ浮かせる量 (ブロック)。トレースの終点を面の手前のセルに置く
const float REFLECTOR_FACE_OFFSET = 0.03;
// 面の向きに対する光の cos の下限 (かすめ角で面を見つけても受信側の寄与がほぼ 0)
const float REFLECTOR_MIN_COS = 0.02;
// ブロックライトの鏡像を探す面の枚数の上限 (受信点・光源から面まで)。光の届く距離の半分より先は鏡像が届かない
const int REFLECTOR_BLOCKLIGHT_PLANES = 12;
// 反射を求める光源の候補として見るビンの枠の数。ビンは重要度の降順なので先頭だけで明るい光源は揃い、
// 全枠 (極限は 96) の重みを画素ごとに計算して並べるより軽い
const int REFLECTOR_BLOCKLIGHT_CANDIDATES = 16;
// 遮蔽のトレース。ガラスの色付けと部分形状は見る
const uint REFLECTOR_TRACE_FLAGS = TRACE_TINT | TRACE_SHAPES;

// REFLECTOR_ENTITY_SHADOWS ではボクセルのレイの光と同じく、エンティティと自分 (LIGHT_ENTITY_OCCLUSION / LIGHT_PLAYER_OCCLUSION) でも遮る。
// 面から太陽までは影マップなので、エンティティの影は影マップが持っている
uint reflectorTraceFlags() {
#ifdef REFLECTOR_ENTITY_SHADOWS
    return REFLECTOR_TRACE_FLAGS | (blockLightTraceFlags() & (TRACE_ENTITIES | TRACE_PLAYER));
#else
    return REFLECTOR_TRACE_FLAGS;
#endif
}
// ボクセル体積の端で反射光を弱める幅 (ブロック)。端の外は面を引けない
const float REFLECTOR_VOLUME_FADE = 16.0;
// 影マップの遮蔽の自己交差を避ける面からの浮かせ量 (影マップのテクセルの何倍か)
const float REFLECTOR_SHADOW_BIAS_TEXELS = 1.5;
const float REFLECTOR_SHADOW_OFFSET_MIN = 0.1;

float reflectorSpread(int kind) {
    if (kind == REFLECTOR_KIND_METAL) return REFLECTOR_SPREAD_METAL;
    if (kind == REFLECTOR_KIND_ICE) return REFLECTOR_SPREAD_ICE;
    if (kind == REFLECTOR_KIND_GEM) return REFLECTOR_SPREAD_GEM;
    return REFLECTOR_SPREAD_GLASS;
}

// 面の受ける光の cosI での反射の色。材質ごとの強さを掛け済み
vec3 reflectorReflectance(int kind, int id, ivec3 cell, float cosI) {
    if (kind == REFLECTOR_KIND_METAL) {
        return fresnelSchlick(metalReflectance(readVoxelAlbedo(readVoxelBlock(cell), id)), cosI) * REFLECTOR_METAL_STRENGTH;
    }
    if (kind == REFLECTOR_KIND_GEM) {
        vec3 a = readVoxelAlbedo(readVoxelBlock(cell), id);
        vec3 tint = mix(vec3(1.0), a / max(maxOf(a), 1e-3), REFLECTOR_GEM_TINT);
        return fresnelSchlick(vec3(REFLECTOR_GEM_F0), cosI) * tint * REFLECTOR_GEM_STRENGTH;
    }
    float f = fresnelSchlick(vec3(kind == REFLECTOR_KIND_ICE ? REFLECTOR_ICE_F0 : REFLECTOR_GLASS_F0), cosI).x;
    // 裏の面の反射は板を往復して色が付く
    vec4 t = getTint(getTintIndex(id));
    vec3 tr = t.rgb * (1.0 - t.a);
    return f * (vec3(1.0) + tr * tr) * REFLECTOR_GLASS_STRENGTH;
}

// 範囲の外は空気 (面の隣のセルを引く所は、体積の端で範囲の外へ出うる)
int reflectorBlockId(ivec3 cell) { return isInVoxelVolume(cell) ? fetchVoxelBlockId(cell) : BLOCK_AIR; }

/*
 * 粗い面の縁のぼかし: 面の点 q から radius (ブロック) の範囲のうち、反射体のセルに収まる割合。
 * 面の 2 軸それぞれで、縁までの距離が radius より近く、その先の隣のセルが反射体でない分を引く
 */
float reflectorCoverage(ivec3 cell, int axis, vec3 q, float radius) {
    if (radius < REFLECTOR_EDGE_MIN) return 1.0;
    radius = min(radius, REFLECTOR_EDGE_MAX);
    int u = (axis + 1) % 3;
    int v = (axis + 2) % 3;
    vec2 f = vec2(fract(q[u]), fract(q[v]));
    vec2 loss = vec2(0.0);
    ivec3 n = cell;
    n[u] -= 1;
    if (reflectorKind(reflectorBlockId(n)) == REFLECTOR_KIND_NONE) loss.x += max(radius - f.x, 0.0);
    n[u] += 2;
    if (reflectorKind(reflectorBlockId(n)) == REFLECTOR_KIND_NONE) loss.x += max(radius - (1.0 - f.x), 0.0);
    n = cell;
    n[v] -= 1;
    if (reflectorKind(reflectorBlockId(n)) == REFLECTOR_KIND_NONE) loss.y += max(radius - f.y, 0.0);
    n[v] += 2;
    if (reflectorKind(reflectorBlockId(n)) == REFLECTOR_KIND_NONE) loss.y += max(radius - (1.0 - f.y), 0.0);
    vec2 keep = 1.0 - loss / (2.0 * radius);
    return keep.x * keep.y;
}

#if defined REFLECTOR_GEM_PATTERN || defined REFLECTOR_METAL_PATTERN
// 模様の元の強さ (設定の濃さ 1 の時)。テクスチャの明るさを高さとみなした凹凸のラプラシアンに掛ける。金属は凹凸が小さいので穏やかにする
const float REFLECTOR_PATTERN_GEM_AMP = 0.18;
const float REFLECTOR_PATTERN_METAL_AMP = 0.28;
// 集光が育つ距離 (ブロック)。面から受ける点までの実効の距離がこれの数倍で模様の強さが飽和する
const float REFLECTOR_PATTERN_FOCUS = 4.0;
// 金属の模様のぼけに使うローブの半幅 (ラジアン)。縁のぼかし用の REFLECTOR_SPREAD_METAL は粗さ全体の広がりで、
// 凹凸の細かい模様は粗い面の中の鏡に近い成分が決めるので、それより狭く取る (広いままだと 2 ブロック先で模様が平均に消える)
const float REFLECTOR_PATTERN_SPREAD_METAL = 0.035;
// 受ける点の光の密度の倍率の対数の上限 (exp(1.35) = 3.9 倍、1 / 3.9 倍)
const float REFLECTOR_PATTERN_LOG_LIMIT = 1.35;
// 凹凸の表のミップの段数 (16x16 から 2x2) と、最も細かい段の 1 テクセルの大きさ (ブロック)
const int REFLECTOR_MAP_LEVELS = 4;
const float REFLECTOR_MAP_TEXEL = 1.0 / 16.0;

// 凹凸の表の番号 (鉄・ラピスラズリ・エメラルド・ダイヤモンド・金。tools/gen_block_properties.py の順)。無ければ -1
int reflectorMapIndex(int id) {
    if (id == BLOCK_METAL) return 0;
    if (id >= BLOCK_DECOR_LAPIS && id <= BLOCK_DECOR_GOLD) return 1 + id - BLOCK_DECOR_LAPIS;
    return -1;
}

uint reflectorMapWord(int base, int w) {
    return blockData.lightMasks[base + (w >> 2)][w & 3];
}

// 面の点 q のテクスチャの座標 (セルの中の 0-1)。バニラのテクスチャの向き (上面は u = x、v = z。側面は外から見て右が u、上が v = 0)
vec2 reflectorFaceUv(int axis, float outward, vec3 q) {
    if (axis == 1) return vec2(fract(q.x), fract(q.z));
    if (axis == 0) return vec2(outward > 0.0 ? 1.0 - fract(q.z) : fract(q.z), 1.0 - fract(q.y));
    return vec2(outward > 0.0 ? fract(q.x) : 1.0 - fract(q.x), 1.0 - fract(q.y));
}

// 段 level の格子 (周期的) の 1 テクセル。8bit の符号付きを [-1, 1] に戻す
float reflectorMapTexel(int base, int level, ivec2 t) {
    int size = 16 >> level;
    int start = level == 0 ? 0 : (level == 1 ? 64 : (level == 2 ? 80 : 84));
    int i = (t.y & (size - 1)) * size + (t.x & (size - 1));
    int b = int((reflectorMapWord(base, start + (i >> 2)) >> (8u * uint(i & 3))) & 255u);
    return float(b >= 128 ? b - 256 : b) * (1.0 / 127.0);
}

// 段 level の双線形補間。テクスチャの明るさのラプラシアン (範囲外の段は 0)
float reflectorMapLevel(int base, int level, vec2 uv) {
    if (level >= REFLECTOR_MAP_LEVELS) return 0.0;
    vec2 p = uv * float(16 >> level) - 0.5;
    ivec2 i = ivec2(floor(p));
    vec2 f = p - vec2(i);
    float a = mix(reflectorMapTexel(base, level, i), reflectorMapTexel(base, level, i + ivec2(1, 0)), f.x);
    float b = mix(reflectorMapTexel(base, level, i + ivec2(0, 1)), reflectorMapTexel(base, level, i + ivec2(1, 1)), f.x);
    vec2 s = unpackHalf2x16(reflectorMapWord(base, 85 + (level >> 1)));
    return mix(a, b, f.y) * ((level & 1) == 0 ? s.x : s.y);
}

/*
 * 鉱物・金属のブロックの模様: 面の凹凸の集光・散光 (caustics)。凹凸のある面は場所ごとに反射の向きがずれ、受ける点では光が集まる所と散る所ができる
 * 面から距離 d の点の光の密度は、反射の向きのずれが作る写像のヤコビアンの逆数 (1 次では 1 + d x 凹凸のラプラシアン)。
 * 凹凸はテクスチャの明るさを高さとみなして tools/gen_reflector_maps.py が測った表を引く (バニラには法線も高さも無い)
 * 反射のローブが広い (距離 x 広がり) ほど面の広い範囲の平均になるので粗い段のミップを引き、遠いほど模様は大きくぼける
 * 段の強さは二乗平均平方根をそろえてあり、ぼけた段でも模様が平均に消えない (遠くの大きなまだらとして残す)
 * uv: 面の点のテクスチャの座標、focus: 光が面から受ける点まで進む実効の距離、path: 面から受ける点までの距離、lightSpread: 光源の見かけの広がり (ラジアン)
 */
float reflectorPatternUv(int kind, int id, vec2 uv, float focus, float path, float lightSpread) {
    float amp = 0.0;
#ifdef REFLECTOR_GEM_PATTERN
    if (kind == REFLECTOR_KIND_GEM) amp = REFLECTOR_PATTERN_GEM_AMP * REFLECTOR_GEM_PATTERN_STRENGTH;
#endif
#ifdef REFLECTOR_METAL_PATTERN
    if (kind == REFLECTOR_KIND_METAL) amp = REFLECTOR_PATTERN_METAL_AMP * REFLECTOR_METAL_PATTERN_STRENGTH;
#endif
    int index = reflectorMapIndex(id);
    if (amp <= 0.0 || index < 0) return 1.0;
    int base = REFLECTOR_MAP_BASE + index * REFLECTOR_MAP_VEC4S;
    float blur = path * length(vec2(kind == REFLECTOR_KIND_METAL ? REFLECTOR_PATTERN_SPREAD_METAL : REFLECTOR_SPREAD_GEM, lightSpread));
    float lod = log2(max(blur / REFLECTOR_MAP_TEXEL, 1.0));
    int level = int(floor(lod));
    float lap = mix(reflectorMapLevel(base, level, uv), reflectorMapLevel(base, level + 1, uv), lod - float(level));
    // 密度の変化は 1 + y が 1 次近似。面のすぐそばでは集光が育っておらず、距離とともに飽和へ近づく。
    // 大きい所 (光が集まりすぎる縁) は指数で滑らかに頭打ちにして、0 や発散にしない
    float y = 2.0 * (1.0 - exp(-focus / REFLECTOR_PATTERN_FOCUS)) * amp * lap;
    return exp(REFLECTOR_PATTERN_LOG_LIMIT * tanh(y / REFLECTOR_PATTERN_LOG_LIMIT));
}

// q: 反射の点 (ボクセル空間)、outward: 面の外向きの法線の軸の符号
float reflectorPattern(int kind, int id, int axis, float outward, vec3 q, float focus, float path, float lightSpread) {
    return reflectorPatternUv(kind, id, reflectorFaceUv(axis, outward, q), focus, path, lightSpread);
}
#else
float reflectorPattern(int kind, int id, int axis, float outward, vec3 q, float focus, float path, float lightSpread) { return 1.0; }
#endif

#if REFLECTOR_PATTERN_MODE == 1 && (defined REFLECTOR_GEM_PATTERN || defined REFLECTOR_METAL_PATTERN) && !defined REFLECTOR_LIGHT_LITE
#define REFLECTOR_SPREAD_PATTERN
// 凹凸の小さな面の傾きの強さ (ラジアン。表の傾き 1 は最も細かい明るさの勾配の二乗平均平方根が 1 / ブロックの凹凸、設定の濃さ 1 の時)
const float REFLECTOR_SCATTER_GEM_TILT = 0.03;
const float REFLECTOR_SCATTER_METAL_TILT = 0.025;
// 凸面の広がりの半角 (ラジアン)。ブロックの縁の点の反射の向きのずれ
const float REFLECTOR_SPREAD_RAD = float(REFLECTOR_PATTERN_SPREAD) * PI / 180.0;
// 広がりの倍率の上限。受ける点に届くのは周り 3x3 のブロックの光だけなので、1 ブロックの光が 3 ブロックより広がる遠い所は広がりを抑える
const float REFLECTOR_SPREAD_MAX_MAG = 3.0;
// ブロックの縁のぼかしの下限 (ブロック)
const float REFLECTOR_SPREAD_EDGE_MIN = 0.01;
// 表の中の傾きの位置 (語)。ラプラシアンの 88 語の後ろに 84 バイト、その後ろに段の倍率
const int REFLECTOR_TILT_WORD = 88;
const int REFLECTOR_TILT_SCALE_WORD = REFLECTOR_TILT_WORD + 21;
// 使う傾きの段 (8x8 の小さな面)
const int REFLECTOR_TILT_LEVEL = 1;

// 段 level (1 = 8x8、2 = 4x4、3 = 2x2) の小さな面 t の傾き (u, v。段の倍率を掛ける前の -1..1、周期的)
vec2 reflectorTilt(int base, int level, ivec2 t) {
    int size = 16 >> level;
    int start = level == 1 ? 0 : (level == 2 ? 64 : 80);
    int i = start + (t.y & (size - 1)) * size + (t.x & (size - 1));
    uint b = (reflectorMapWord(base, REFLECTOR_TILT_WORD + (i >> 2)) >> (8u * uint(i & 3))) & 255u;
    ivec2 nib = ivec2(int(b & 15u), int(b >> 4u));
    nib -= ivec2(greaterThanEqual(nib, ivec2(8))) * 16;
    return vec2(nib) * (1.0 / 7.0);
}

float reflectorTiltScale(int base, int level) {
    vec2 s = unpackHalf2x16(reflectorMapWord(base, REFLECTOR_TILT_SCALE_WORD + ((level - 1) >> 1)));
    return ((level - 1) & 1) == 0 ? s.x : s.y;
}

// テクスチャの座標で隣のセルへ d ずれた時のセルのずれ (reflectorFaceUv の逆)
ivec3 reflectorUvCellOffset(int axis, float outward, ivec2 d) {
    if (axis == 1) return ivec3(d.x, 0, d.y);
    if (axis == 0) return ivec3(0, -d.y, outward > 0.0 ? -d.x : d.x);
    return ivec3(outward > 0.0 ? d.x : -d.x, -d.y, 0);
}

/*
 * リアルな模様 (REFLECTOR_PATTERN_MODE 1): 金属・鉱物のブロック 1 つを、凹凸の付いたゆるい凸面の鏡とみなす
 * 凸面: ブロックの中心から o (ブロック) 離れた点の法線は o x 広がりの半角 だけ外へ傾き、反射の向きは 2 倍ずれる。距離 f 先では
 * ブロックの像が m = 1 + 2 f x 半角 倍に広がり (光は集まらずに四方へ広がる)、明るさは 1 / m^2 になる
 * 凹凸: テクスチャの明るさの勾配で 8x8 の小さな面を傾け、ずれ 2 f x 傾き を足す。小さな面ごとに別の向きへずれるので、広がった像が筋に分かれ、
 * 明るさの濃淡 (ラプラシアンの集光・散光、距離は f / m) も付く
 * 受ける点 x の平面の鏡の点 q から、周り 3x3 のブロックごとに、どの点の光が x に届くかを逆に解く (凸面は式で、凹凸は 1 回の置き直し)。
 * 届く点がブロックの中にあれば、そのブロックの反射率 x 濃淡 / m^2 を足す。隣のブロックの光も届くので、反射体の縁の外 (q が石の壁の上) でも光る
 * 重さのため、反射率は同じ ID のブロックで使い回し、濃淡 (表を 8 回引く) は届く割合の最も大きいブロック 1 つだけで求める
 * (ほかのブロックは濃淡の平均 1。重なるのは像が広がった遠い所だけで、そこは模様もぼけている)
 * cell: q のセル (反射体でなくてもよい)、focus: ずれの距離 (点光源は d1 D / (d1 + D))、path: 面から受ける点までの距離、cosI: 面が光を受ける cos
 * 戻り値: 受ける点に届く割合 x 反射率 (色)
 */
vec3 reflectorConvexSpread(ivec3 cell, int axis, float outward, vec3 q, float focus, float path, float lightSpread, float cosI) {
    float m = min(1.0 + 2.0 * focus * REFLECTOR_SPREAD_RAD, REFLECTOR_SPREAD_MAX_MAG);
    vec2 uv = reflectorFaceUv(axis, outward, q);
    vec3 sum = vec3(0.0);
    int lastId = -1;
    vec3 lastRefl = vec3(0.0);
    // 濃淡を求めるブロック (届く割合 x 反射率の明るさが最大)
    float bestW = 0.0;
    vec3 bestRefl = vec3(0.0);
    int bestKind = REFLECTOR_KIND_NONE;
    int bestId = 0;
    vec2 bestLocal = vec2(0.0);
    for (int dv = -1; dv <= 1; dv++) {
        for (int du = -1; du <= 1; du++) {
            vec2 center = vec2(du, dv) + 0.5;
            vec2 src = center + (uv - center) / m;
            // 凹凸のずれは凸面の広がりより小さいので、凸面だけで縁から大きく外れるブロックは読まない
            if (any(greaterThan(abs(src - center), vec2(0.75)))) continue;
            ivec3 c = cell + reflectorUvCellOffset(axis, outward, ivec2(du, dv));
            int id = reflectorBlockId(c);
            int kind = reflectorKind(id);
            float amp = 0.0;
#ifdef REFLECTOR_GEM_PATTERN
            if (kind == REFLECTOR_KIND_GEM) amp = REFLECTOR_SCATTER_GEM_TILT * REFLECTOR_GEM_PATTERN_STRENGTH;
#endif
#ifdef REFLECTOR_METAL_PATTERN
            if (kind == REFLECTOR_KIND_METAL) amp = REFLECTOR_SCATTER_METAL_TILT * REFLECTOR_METAL_PATTERN_STRENGTH;
#endif
            int index = reflectorMapIndex(id);
            if (amp <= 0.0 || index < 0) continue;
            // 面の手前が固体なら、そのブロックの面は隠れている
            ivec3 front = c;
            front[axis] += int(outward);
            int fid = reflectorBlockId(front);
            if (isPlainSolidBlock(fid) || (fid >= 10 && fid < 100)) continue;
            int base = REFLECTOR_MAP_BASE + index * REFLECTOR_MAP_VEC4S;
            vec2 local = src - vec2(du, dv);
            vec2 tilt = reflectorTilt(base, REFLECTOR_TILT_LEVEL, ivec2(floor(local * float(16 >> REFLECTOR_TILT_LEVEL))))
                      * (amp * reflectorTiltScale(base, REFLECTOR_TILT_LEVEL));
            local = center + (uv - center - 2.0 * focus * tilt) / m - vec2(du, dv);
            float residual = kind == REFLECTOR_KIND_METAL ? REFLECTOR_PATTERN_SPREAD_METAL : REFLECTOR_SPREAD_GEM;
            float edge = max(path * length(vec2(residual, lightSpread)) / m, REFLECTOR_SPREAD_EDGE_MIN);
            vec2 inside = clamp((0.5 - abs(local - 0.5)) / edge + 0.5, 0.0, 1.0);
            float w = inside.x * inside.y;
            if (w <= 0.0) continue;
            if (id != lastId) {
                lastId = id;
                lastRefl = reflectorReflectance(kind, id, c, cosI);
            }
            vec3 refl = lastRefl * (w / (m * m));
            sum += refl;
            float lum = maxOf(refl);
            if (lum > bestW) {
                bestW = lum;
                bestRefl = refl;
                bestKind = kind;
                bestId = id;
                bestLocal = local;
            }
        }
    }
    if (bestW > 0.0) sum += bestRefl * (reflectorPatternUv(bestKind, bestId, fract(bestLocal), focus / m, path / m, lightSpread) - 1.0);
    return sum;
}
#endif

struct ReflectorHit {
    vec3 q;       // 反射の点 (ボクセル空間)
    ivec3 cell;   // 反射体のセル (REFLECTOR_SPREAD_PATTERN で反射体の無い壁に当たった時は、その壁のセル)
    int id;
    int kind;
    ivec3 entryCell; // 整数の面で最後に引いたセルと ID (ガラス板の中央の面が同じセルなら引き直さない)
    int entryId;
};

/*
 * 反射の点 h から受ける点に届く割合 x 反射率 (色)。面の縁のぼかし x 模様、REFLECTOR_PATTERN_MODE 1 の金属・鉱物は凸面の広がりと凹凸の筋
 * REFLECTOR_LIGHT_LITE (霧の光芒。プログラムが include の前に定義する): 縁のぼかしだけ。霧の光の通り道は模様が見えないうえ、模様の本文が大きく、
 * 光芒のパス (composite1_a) が NVIDIA の最適化の打ち切りを越えた (docs/shader-guidelines.md の「最適化の打ち切り」)
 * edgeRadius: 縁のぼかしの半径 (ブロック)、focus / path / lightSpread は reflectorPattern と同じ、cosI: 面が光を受ける cos
 */
vec3 reflectorFootprint(ReflectorHit h, int axis, float outward, float edgeRadius, float focus, float path, float lightSpread, float cosI) {
#ifdef REFLECTOR_SPREAD_PATTERN
    if (h.kind == REFLECTOR_KIND_NONE || h.kind == REFLECTOR_KIND_METAL || h.kind == REFLECTOR_KIND_GEM) {
        vec3 spread = reflectorConvexSpread(h.cell, axis, outward, h.q, focus, path, lightSpread, cosI);
        // 反射体の無い壁の上は、隣の金属・鉱物のブロックから広がった光だけ
        if (h.kind == REFLECTOR_KIND_NONE) return spread;
        // 表の無い金属・鉱物 (銅の種類など) は平面の鏡のまま
        if (reflectorMapIndex(h.id) >= 0) return spread;
    }
#endif
    if (h.kind == REFLECTOR_KIND_NONE) return vec3(0.0);
    float cover = reflectorCoverage(h.cell, axis, h.q, edgeRadius);
    if (cover <= 0.0) return vec3(0.0);
#ifndef REFLECTOR_LIGHT_LITE
    cover *= reflectorPattern(h.kind, h.id, axis, outward, h.q, focus, path, lightSpread);
#endif
    return reflectorReflectance(h.kind, h.id, h.cell, cosI) * cover;
}

/*
 * 軸 a の面 plane (反射体は s の側) のセルを引く。鏡像へ向かう線 x -> end と面の交点のセルが反射体なら 1 (h に入れる)、
 * 光を遮る固体なら 2 (これより先は見えない)、どちらでもなければ 0。REFLECTOR_SPREAD_PATTERN では、反射体の無い壁の面なら 3 (h に壁の点、これより先は見えない)
 * lightPos: 光源の位置 (directional = false)、または光の向き (directional = true、x + 向き が線の終点)
 * ブロックライトは面の位置で光源を鏡映した点が終点。パネルは面がセルの中央にあるので、面を中央にして交点を引き直す
 */
vec3 reflectorLineEnd(vec3 x, vec3 lightPos, bool directional, int a, float plane) {
    if (directional) return x + lightPos;
    vec3 e = lightPos;
    e[a] = 2.0 * plane - lightPos[a];
    return e;
}

int reflectorProbe(vec3 x, vec3 lightPos, bool directional, int a, float s, float plane, out ReflectorHit h) {
    h.q = x;
    h.cell = ivec3(0);
    h.id = 0;
    h.kind = REFLECTOR_KIND_NONE;
    h.entryCell = ivec3(0x7FFFFFFF);
    h.entryId = BLOCK_AIR;
    vec3 end = reflectorLineEnd(x, lightPos, directional, a, plane);
    float den = end[a] - x[a];
    if (abs(den) < 1e-4) return 2;
    vec3 q = x + (end - x) * ((plane - x[a]) / den);
    ivec3 cell = ivec3(floor(q));
    cell[a] = int(floor(plane + 0.001 * s));
    if (!isInVoxelVolume(cell)) return 2;
    int id = fetchVoxelBlockId(cell);
    h.entryCell = cell;
    h.entryId = id;
    if (id == BLOCK_AIR) return 0;
    int kind = reflectorKind(id);
    if (kind == REFLECTOR_KIND_NONE) {
        if (!isPlainSolidBlock(id) && !(id >= 10 && id < 100)) return 0;
#ifdef REFLECTOR_SPREAD_PATTERN
        // 反射体の無い壁でも、隣の金属・鉱物のブロックから凸面で広がった光が届くので、壁の面の点を返す (3)。これより先は見えない
        // 周りに金属・鉱物が無いビンの壁は広がりも 0 なので、ほかの固体と同じく止める (広がりの 3x3 を読まない)
        if (!reflectorSpreadNear(cell)) return 2;
        h.q = q;
        h.cell = cell;
        h.id = id;
        return 3;
#else
        return 2;
#endif
    }
    // パネルは面がセルの中央にあるので reflectorProbePane が引く
    if (kind == REFLECTOR_KIND_PANE) return 0;
    // 面の手前のセルが固体なら面は隠れている (線が手前のセルの横から入ると、面の位置の 1 枚前では見つからない)。
    // 光を通すガラス・氷は色付けのトレースが見る
    ivec3 front = cell;
    front[a] -= int(s);
    int fid = reflectorBlockId(front);
    if (isPlainSolidBlock(fid) || (fid >= 10 && fid < 100)) return 2;
    h.q = q;
    h.cell = cell;
    h.id = id;
    h.kind = kind;
    return 1;
}

/*
 * ガラス板: 面がセルの中央 (セルの a 軸の座標 + 0.5) にあるので、中央の面と線の交点のセルを引く。
 * 整数の面で引いたセルと中央の面で引いたセルは、線が傾いているとセルの 1 つ隣になるので別に引く
 * 見つかれば 1 (h に入れる)、なければ 0。光を遮る固体の判定は reflectorProbe がする
 */
int reflectorProbePane(vec3 x, vec3 lightPos, bool directional, int a, float mid, inout ReflectorHit h) {
    h.q = x;
    h.cell = ivec3(0);
    h.id = 0;
    h.kind = REFLECTOR_KIND_NONE;
    vec3 end = reflectorLineEnd(x, lightPos, directional, a, mid);
    float den = end[a] - x[a];
    if (abs(den) < 1e-4) return 0;
    vec3 q = x + (end - x) * ((mid - x[a]) / den);
    ivec3 cell = ivec3(floor(q));
    cell[a] = int(floor(mid));
    if (!isInVoxelVolume(cell)) return 0;
    // 線が傾いていなければ中央の面のセルは整数の面で引いたセルと同じ (読みは 3D テクスチャの帯域が重い)
    int id = cell == h.entryCell ? h.entryId : fetchVoxelBlockId(cell);
    if (reflectorKind(id) != REFLECTOR_KIND_PANE) return 0;
    h.q = q;
    h.cell = cell;
    h.id = id;
    h.kind = REFLECTOR_KIND_PANE;
    return 1;
}

/*
 * 反射光を受けるもの (面の点)。ほかの光が受け手ごとに同じ関数で照らすのと同じく、gi_raw の着色点と照り返しの当たりが同じ形で受ける
 * xVox: 受ける点 (ボクセル空間、面から浮かせた点)、N: 面の幾何法線
 * skipStart: 受ける点の側でエンティティの遮りを見ない区間 (受ける点がエンティティの表面なら自分の体を除く)
 * pick: 0-1 なら、経路 (太陽の面の組・光源と面の組) を 1 つだけこの乱数で選び、数の比で戻す (照り返しの先は時間の蓄積で平均する)。負なら全部
 * 霧・水の粒 (volume、fog_march の光芒): 面の cos の代わりに、視線 view (カメラ -> 点) と光の来る向きの位相関数 (Henyey-Greenstein の g と等方の割合 phase) を掛ける
 */
struct ReflectorReceiver {
    vec3 xVox;
    vec3 N;
    float skipStart;
    float pick;
    float chainPick; // 鏡 2 枚の経路の組を選ぶ乱数 (0-1)
    bool volume;
    vec3 view;
    vec2 phase;
};

ReflectorReceiver reflectorSurface(vec3 xVox, vec3 N, float skipStart, float pick) {
    ReflectorReceiver r;
    r.xVox = xVox;
    r.N = N;
    r.skipStart = skipStart;
    r.pick = pick;
    r.chainPick = 0.5;
    r.volume = false;
    r.view = vec3(0.0);
    r.phase = vec2(0.0);
    return r;
}

ReflectorReceiver reflectorVolume(vec3 xVox, vec3 view, vec2 phase, float pick) {
    ReflectorReceiver r = reflectorSurface(xVox, vec3(0.0), 0.0, pick);
    r.volume = true;
    r.view = view;
    r.phase = phase;
    return r;
}

// 粒の位相関数。dir は粒から光の来る向き (光は -dir へ進み、カメラへ -view へ曲がる。その角の cos は dot(dir, view))
float reflectorPhase(ReflectorReceiver r, vec3 dir) {
    return mix(phaseHG(dot(r.view, dir), r.phase.x), PHASE_ISOTROPIC, r.phase.y);
}

// 経路の数 count から、pick で選ぶ範囲 [first, last) と戻す倍率
void reflectorPickRange(float pick, int count, out int first, out int last, out float weight) {
    first = 0;
    last = count;
    weight = 1.0;
    if (pick < 0.0 || count <= 0) return;
    first = min(int(pick * float(count)), count - 1);
    last = first + 1;
    weight = float(count);
}

// 面の向き 0-3: ±x ±z、4: 上向きの面 (上から受けた光は上へ返り、下向きの面を照らす)
vec3 reflectorFaceNormal(int k) {
    vec3 n = vec3(0.0);
    if (k == 4) n.y = 1.0;
    else n[k < 2 ? 0 : 2] = (k & 1) == 0 ? 1.0 : -1.0;
    return n;
}

int reflectorFaceAxis(int k) { return k < 2 ? 0 : (k < 4 ? 2 : 1); }

#if defined REFLECTOR_SUN && defined HAS_SUN_SHADOWS
// 面の点の太陽の可視率 (影マップを 1 回引く。面から離して自分の影を避ける)。範囲外は 1
float reflectorSunVisibility(vec3 qPlayer, vec3 n) {
    vec3 clip0 = playerToShadowClip(qPlayer);
    float texel = shadowTexelWorldSize(clip0.xy);
    vec3 clip = playerToShadowClip(qPlayer + n * (REFLECTOR_SHADOW_OFFSET_MIN + REFLECTOR_SHADOW_BIAS_TEXELS * texel));
    vec2 uv = shadowClipToUv(clip.xy);
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return 1.0;
    float z = shadowClipToDepth(clip.z) - SHADOW_CONSTANT_BIAS * texel * shadowDepthPerBlock();
    return shadowCompareBilinear(shadowtex1, uv, z);
}
#endif

/*
 * 点 from から鏡像へ向かう線 (target、directional は向き) の軸 a の面 (反射体は side の側) を start から count 枚辿り、最初の反射体の面を h に入れる。
 * 光を遮る固体に当たるか見つからなければ false。太陽とブロックライトの面探しを 1 か所にする (呼ぶ所ごとに本文が展開される)
 */
bool reflectorWalk(vec3 from, vec3 target, bool directional, int a, float side, float start, int count, out ReflectorHit h) {
    h.q = from;
    h.cell = ivec3(0);
    h.id = 0;
    h.kind = REFLECTOR_KIND_NONE;
    for (int i = 0; i < count; i++) {
        float plane = start + side * float(i);
        int st = reflectorProbe(from, target, directional, a, side, plane, h);
        if (st == 2) return false;
        if (st == 0) st = reflectorProbePane(from, target, directional, a, plane + 0.5 * side, h);
        if (st != 0) return true;
    }
    return false;
}

#if defined REFLECTOR_REREFLECT && !defined REFLECTOR_LIGHT_LITE
#define REFLECTOR_SUN_CHAIN_PATHS
// 鏡 2 枚の経路 (鏡 2 -> 鏡 1 -> 受ける点) の組の数。縦の面どうし 4 x 3 (同じ面は続けて当たらない)
const int REFLECTOR_SUN_CHAINS = 12;

// 組 c の鏡 1 の面 f1 と鏡 2 の面 f2
void reflectorChainFaces(int c, out int f1, out int f2) {
    f2 = c / 3;
    int o = c - f2 * 3;
    f1 = o >= f2 ? o + 1 : o;
}

// 組 c の光が向きの上で受ける点に届くか (面の向きと光の cos だけ。面探しはしない)
bool reflectorChainOpen(ReflectorReceiver r, vec3 L, int c) {
    int f1, f2;
    reflectorChainFaces(c, f1, f2);
    vec3 n2 = reflectorFaceNormal(f2);
    float cos2 = dot(n2, L);
    if (cos2 <= REFLECTOR_MIN_COS) return false;
    vec3 L1 = L - 2.0 * cos2 * n2;
    vec3 n1 = reflectorFaceNormal(f1);
    float cosI = dot(n1, L1);
    if (cosI <= REFLECTOR_MIN_COS) return false;
    return r.volume || dot(r.N, L1 - 2.0 * cosI * n1) > REFLECTOR_MIN_COS;
}
#endif

/*
 * 受ける点 r の反射光の照度。REFLECTOR_STRENGTH 込み。chain: 太陽の鏡の枚数の上限 (2 で REFLECTOR_REREFLECT の鏡 2 枚の経路も)
 * 体積の端は面を引けないので弱める
 *
 * 経路 (1 つのループで面探し・縁と模様・遮蔽のトレースを 1 か所ずつにする。太陽とブロックライトで別に書くと本文が倍になり、
 * 極限で deferred10 が NVIDIA の最適化の打ち切りを越えた):
 * - 0-4 太陽・月の鏡 1 枚。面の外向きの法線 n ごとに、光の向き L を面で鏡映した向き dir (受ける点から面へ向かう向き) へ軸方向の面を辿る
 * - 5 (chain が 2 の時、REFLECTOR_REREFLECT) 鏡 2 枚。光は鏡 2 で L1 = L を鏡 2 で鏡映した向きになり、鏡 1 で dir になる。
 *   太陽は向きだけの光なので、鏡 2 の位置を知らなくても向きが決まり、受ける点 -> 鏡 1 (向き dir)、鏡 1 -> 鏡 2 (向き L1) と同じ面探しを区間ごとに回す。
 *   鏡 2 は縦の面だけ (角の 2 面と、向かい合う 2 面)。12 組のうち向きの上で届く組から 1 つを乱数 (chainPick) で選び、届く組の数を掛ける
 *   (組ごとに受ける点から面探しをすると鏡 1 枚の経路の 3 倍の重さになる。GI の時間の蓄積が平均する)
 * - その後 ブロックライト。ビンの明るい REFLECTOR_BLOCKLIGHT_COUNT 個の光源 j と面の向き ±x ±z の組 (j x 4 + k)。面の位置で光源を鏡映した点が鏡像。
 *   光源が受信点と同じ側にある面だけが鏡になるので、面は受信点と光源の両方より先 (反射体の側) に置く。
 *   片面の光源 (点灯したかまど) は、光が当たる鏡の面の点 (反射点) が口の前にある時だけ光る (lightOneSidedGate)。
 *   鏡 2 枚の経路は持たない (鏡像の点が 2 枚の面の位置で決まり、面の組ごとに探すと光源 x 面 x 面の探しになる)
 */
vec3 reflectorLightAt(ReflectorReceiver r, int chain) {
    float fade = voxelEdgeFade(r.xVox, REFLECTOR_VOLUME_FADE);
    if (fade <= 0.0) return vec3(0.0);
    // 近くに反射体が無い点 (floodfill が作るビンごとの印) は面を探さない
    if (!reflectorNear(r.xVox)) return vec3(0.0);
    int sunPaths = 0;
    vec3 sunDir = vec3(0.0, 1.0, 0.0);
    vec3 sunIrr = vec3(0.0);
    int chainIndex = -1;
    float chainCount = 0.0;
#if defined REFLECTOR_SUN && defined HAS_SUN_SHADOWS
    LightSample sun = getCelestialLight();
    sunDir = sun.direction;
    sunIrr = sun.irradiance;
    if (maxOf(sunIrr) > 0.0) {
        sunPaths = 5;
    #ifdef REFLECTOR_SUN_CHAIN_PATHS
        if (chain > 1) {
            int open = 0;
            for (int c = 0; c < REFLECTOR_SUN_CHAINS; c++) open += reflectorChainOpen(r, sunDir, c) ? 1 : 0;
            if (open > 0) {
                int want = min(int(r.chainPick * float(open)), open - 1);
                for (int c = 0; c < REFLECTOR_SUN_CHAINS; c++) {
                    if (!reflectorChainOpen(r, sunDir, c)) continue;
                    if (want == 0) { chainIndex = c; break; }
                    want--;
                }
                chainCount = float(open);
                sunPaths = 6;
            }
        }
    #endif
    }
#endif
    int found = 0;
#ifdef REFLECTOR_BLOCKLIGHT
    int bin = lightBinIndex(ivec3(floor(r.xVox)));
    /*
     * 経路を 1 つだけ選ぶ受け手 (照り返しの先・霧の粒) は、ビンの先頭 (重要度の降順) の REFLECTOR_BLOCKLIGHT_COUNT 個だけを候補にする。
     * 候補を 16 個読んで受ける点からの重みで並べるのは、全部の経路を求める着色点だけ (照り返しの 2 回で読みが 3 倍になっていた)
     */
    uint count = min(lightBinCount(bin), uint(r.pick < 0.0 ? REFLECTOR_BLOCKLIGHT_CANDIDATES : REFLECTOR_BLOCKLIGHT_COUNT));
    int topIdx[REFLECTOR_BLOCKLIGHT_COUNT];
    float topW[REFLECTOR_BLOCKLIGHT_COUNT];
    for (int j = 0; j < REFLECTOR_BLOCKLIGHT_COUNT; j++) { topIdx[j] = -1; topW[j] = 0.0; }
    for (uint k = 0u; k < count; k++) {
        LightInstance L = lightBinLight(bin, k);
        float w = luminance(L.colorSize.rgb) * lightFalloff(distance(L.posRadius.xyz, r.xVox), L.posRadius.w);
        int ci = int(k);
        for (int j = 0; j < REFLECTOR_BLOCKLIGHT_COUNT; j++) {
            if (w > topW[j]) {
                int ti = topIdx[j];
                float tw = topW[j];
                topIdx[j] = ci;
                topW[j] = w;
                ci = ti;
                w = tw;
            }
        }
    }
    for (int j = 0; j < REFLECTOR_BLOCKLIGHT_COUNT; j++) found += topIdx[j] >= 0 ? 1 : 0;
#endif
    int first, last;
    float weight;
    reflectorPickRange(r.pick, sunPaths + found * 4, first, last, weight);
    vec3 sum = vec3(0.0);
    for (int p = first; p < last; p++) {
        bool directional = p < sunPaths;
        // 区間ごとの線: 太陽は向き (target) と面の軸 (axis)・反射体の側 (side)、ブロックライトは光源の位置
        vec3 target = sunDir;
        int axis = 0;
        float side = 1.0;
        float cosIn = 1.0;
        vec3 e = vec3(weight);
        // 鏡 2 枚の経路の 2 区間目
        vec3 L1 = sunDir;
        int axis2 = 0;
        float side2 = 1.0;
        float cos2 = 1.0;
        int segments = 1;
        LightInstance L;
        L.posRadius = vec4(0.0);
        L.colorSize = vec4(0.0);
        if (directional) {
            int f1 = p;
            int f2 = -1;
            if (p == 5) {
#ifdef REFLECTOR_SUN_CHAIN_PATHS
                reflectorChainFaces(chainIndex, f1, f2);
#endif
                e *= chainCount;
            }
            if (f2 >= 0) {
                vec3 n2 = reflectorFaceNormal(f2);
                cos2 = dot(n2, sunDir);
                L1 = sunDir - 2.0 * cos2 * n2;
                axis2 = reflectorFaceAxis(f2);
                side2 = -n2[axis2];
                segments = 2;
            }
            vec3 n1 = reflectorFaceNormal(f1);
            cosIn = dot(n1, L1);
            if (cosIn <= REFLECTOR_MIN_COS) continue;
            target = L1 - 2.0 * cosIn * n1;
            float cosR = r.volume ? reflectorPhase(r, target) : dot(r.N, target);
            if (!r.volume && cosR <= REFLECTOR_MIN_COS) continue;
            e *= cosR;
            axis = reflectorFaceAxis(f1);
            side = -n1[axis];
        } else {
#ifdef REFLECTOR_BLOCKLIGHT
            int c = p - sunPaths;
            int k = c & 3;
            L = lightBinLight(bin, uint(topIdx[c >> 2]));
            target = L.posRadius.xyz;
            axis = k < 2 ? 0 : 2;
            side = (k & 1) == 0 ? 1.0 : -1.0;
            // 受ける面が鏡の側へ真後ろを向く (壁の裏の鏡) と、鏡像は面の裏にあって照らさない
            if (r.N[axis] * side < -0.99) continue;
            // 2 区間目は鏡の点から光源までの遮蔽 (面探しなし)
            segments = 2;
#endif
        }
        vec3 from = r.xVox;
        float pathLen = 0.0;
        ReflectorHit h;
        vec3 faceN = vec3(0.0);
        bool ok = true;
        for (int s = 0; s < segments; s++) {
            bool find = directional || s == 0;
            vec3 to = target;
            vec3 n = vec3(0.0);
            if (find) {
                float start;
                int steps;
                if (directional) {
                    if (abs(target[axis]) < 1e-3) { ok = false; break; }
                    start = side > 0.0 ? floor(from[axis]) + 1.0 : floor(from[axis]);
                    steps = min(int(float(REFLECTOR_DISTANCE) * abs(target[axis])) + 1, REFLECTOR_DISTANCE);
                } else {
                    float near = side > 0.0 ? max(from[axis], target[axis]) : min(from[axis], target[axis]);
                    start = side > 0.0 ? floor(near) + 1.0 : ceil(near) - 1.0;
                    steps = min(int(L.posRadius.w * 0.5) + 1, REFLECTOR_BLOCKLIGHT_PLANES);
                }
                if (!reflectorWalk(from, target, directional, axis, side, start, steps, h)) { ok = false; break; }
                n[axis] = -side;
                faceN = n;
                // 縁のぼかしの半径・模様の距離・光源の広がり・面の cos と、受ける点から面へ向かう向き
                float edge, focus, path, lightSpread, cosI;
                vec3 toFace;
                if (directional) {
                    pathLen += length(h.q - from);
                    edge = pathLen * sqrt(sqr(reflectorSpread(h.kind)) + sqr(SUN_ANGULAR_RADIUS));
                    focus = pathLen;
                    path = pathLen;
                    lightSpread = SUN_ANGULAR_RADIUS;
                    cosI = cosIn;
                    toFace = target;
                } else {
                    vec3 lp = L.posRadius.xyz;
                    float plane = side > 0.0 ? float(h.cell[axis]) : float(h.cell[axis] + 1);
                    if (h.kind == REFLECTOR_KIND_PANE) plane = float(h.cell[axis]) + 0.5;
                    vec3 image = lp;
                    image[axis] = 2.0 * plane - lp[axis];
                    vec3 toImage = image - from;
                    float dist = length(toImage);
                    if (dist >= L.posRadius.w) { ok = false; break; }
                    toFace = toImage / dist;
                    float cosR = r.volume ? reflectorPhase(r, toFace) : sphereLightNdotL(r.N, toFace, dist, lightSourceSize(L));
                    cosI = dot(n, normalize(lp - h.q));
                    if (cosR <= 0.0 || cosI <= REFLECTOR_MIN_COS) { ok = false; break; }
                    // 点光源から面までの距離 D と面から受ける点までの距離 d1 では、光源の広がりの分だけ集光の効きが d1 D / (d1 + D) になる
                    float d1 = length(h.q - from);
                    edge = dist * reflectorSpread(h.kind);
                    focus = d1 * (dist - d1) / dist;
                    path = d1;
                    lightSpread = 0.0;
                    e *= L.colorSize.rgb * (lightFalloff(dist, L.posRadius.w) * lightOneSidedGate(L, h.q) * cosR);
                }
                vec3 refl = reflectorFootprint(h, axis, n[axis], edge, focus, path, lightSpread, cosI);
                if (maxOf(refl) <= 0.0) { ok = false; break; }
                e *= refl;
                to = h.q - toFace * REFLECTOR_FACE_OFFSET;
            }
            /*
             * 細かい窓の中だけで辿る (受ける点と鏡の点は窓の中。窓の外の光源への区間は、窓を出た先を遮りなしとみなす)。
             * 窓の外の分岐を持つ traceVisibility はリンクが伸びる (GTX 1070、ユーザーの設定で deferred10 の反射光の分の約 2 割)
             */
            vec3 vis = traceVisibilityNear(from, to, reflectorTraceFlags(), 0.5, s == 0 ? r.skipStart : 0.0, find ? 0.0 : lightEntitySkip(L));
            if (maxOf(vis) <= 0.0) { ok = false; break; }
            e *= vis;
            // 次の区間: 鏡の面から浮かせた点から、太陽は鏡 2 へ (向き L1)、ブロックライトは光源へ
            from = h.q + n * REFLECTOR_FACE_OFFSET;
            target = directional ? L1 : target;
            axis = axis2;
            side = side2;
            cosIn = cos2;
        }
        if (!ok) continue;
#if defined REFLECTOR_SUN && defined HAS_SUN_SHADOWS
        if (directional) {
            // 最後の鏡の面の太陽の可視率
            vec3 qPlayer = voxelToPlayer(h.q);
            e *= sunIrr * (reflectorSunVisibility(qPlayer, faceN) * getCloudShadow(qPlayer));
        }
#endif
        sum += e;
    }
    return sum * (fade * REFLECTOR_STRENGTH);
}
#endif

#endif
