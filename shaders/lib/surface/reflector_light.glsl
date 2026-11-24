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
//@include "/lib/common/shading_types.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/light_select.glsl"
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

// 反射体の種類。パネルは面が中央にあるので別にする
const int REFLECTOR_KIND_NONE = 0;
const int REFLECTOR_KIND_GLASS = 1;
const int REFLECTOR_KIND_PANE = 2;
const int REFLECTOR_KIND_ICE = 3;
const int REFLECTOR_KIND_METAL = 4;
const int REFLECTOR_KIND_GEM = 5;

int reflectorKind(int id) {
    if (id < 10) return REFLECTOR_KIND_NONE;
    if (id < 100) {
        if (id == BLOCK_METAL || id == BLOCK_DECOR_GOLD) return REFLECTOR_KIND_METAL;
        if (id >= BLOCK_DECOR_LAPIS && id <= BLOCK_DECOR_DIAMOND) return REFLECTOR_KIND_GEM;
        return REFLECTOR_KIND_NONE;
    }
    if (id < 200 || id >= 300) return REFLECTOR_KIND_NONE;
    if (id == BLOCK_ICE) return REFLECTOR_KIND_ICE;
    if (id == BLOCK_GLASS || id == BLOCK_TINTED_GLASS || (id >= BLOCK_STAINED_GLASS && id < BLOCK_STAINED_GLASS + 16)) return REFLECTOR_KIND_GLASS;
    if (id == BLOCK_GLASS_PANE || (id >= BLOCK_STAINED_GLASS_PANE && id < BLOCK_STAINED_GLASS_PANE + 16)) return REFLECTOR_KIND_PANE;
    return REFLECTOR_KIND_NONE;
}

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
 * q: 反射の点 (ボクセル空間)、outward: 面の外向きの法線の軸の符号、focus: 光が面から受ける点まで進む実効の距離、path: 面から受ける点までの距離、lightSpread: 光源の見かけの広がり (ラジアン)
 */
float reflectorPattern(int kind, int id, int axis, float outward, vec3 q, float focus, float path, float lightSpread) {
    float amp = 0.0;
#ifdef REFLECTOR_GEM_PATTERN
    if (kind == REFLECTOR_KIND_GEM) amp = REFLECTOR_PATTERN_GEM_AMP * REFLECTOR_GEM_PATTERN_STRENGTH;
#endif
#ifdef REFLECTOR_METAL_PATTERN
    if (kind == REFLECTOR_KIND_METAL) amp = REFLECTOR_PATTERN_METAL_AMP * REFLECTOR_METAL_PATTERN_STRENGTH;
#endif
    int index = reflectorMapIndex(id);
    if (amp <= 0.0 || index < 0) return 1.0;
    vec2 uv = reflectorFaceUv(axis, outward, q);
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
#else
float reflectorPattern(int kind, int id, int axis, float outward, vec3 q, float focus, float path, float lightSpread) { return 1.0; }
#endif

#if REFLECTOR_PATTERN_MODE == 1 && (defined REFLECTOR_GEM_PATTERN || defined REFLECTOR_METAL_PATTERN)
// 小さな面の傾きの強さ (ラジアン。表の傾き 1 は最も細かい明るさの勾配の二乗平均平方根が 1 / ブロックの凹凸、設定の濃さ 1 の時)
const float REFLECTOR_SCATTER_GEM_TILT = 0.03;
const float REFLECTOR_SCATTER_METAL_TILT = 0.025;
// 表の段より細かい凹凸の広がり (傾きの何倍か)。小さな面の像のぼけになる
const float REFLECTOR_SCATTER_RESIDUAL = 0.5;
// 窓の小さな面の数 (一辺) と、ずれを許す大きさ (小さな面の何個分)。これより大きくずれる遠い受ける点は粗い段の小さな面で拾う
const int REFLECTOR_SCATTER_WINDOW = 5;
const float REFLECTOR_SCATTER_REACH = 2.0;
// 小さな面の像のぼけの下限 (ブロック)。0 だと重なりの割合が割り切れない
const float REFLECTOR_SCATTER_BLUR_MIN = 1e-3;
// 表の中の傾きの位置 (語)。ラプラシアンの 88 語の後ろに 84 バイト、その後ろに段の倍率
const int REFLECTOR_TILT_WORD = 88;
const int REFLECTOR_TILT_SCALE_WORD = REFLECTOR_TILT_WORD + 21;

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
 * リアルな模様 (REFLECTOR_PATTERN_MODE 1): 面を小さな面に分け、テクスチャの明るさの勾配で傾ける。傾き t の小さな面は反射の向きを 2t ずらすので、
 * 受ける点に光を届けるのは、平面の鏡の点 q から 2 x 距離 x t だけ戻った所にある小さな面だけ。q の周りの窓の小さな面ごとに、
 * 戻った点の周りのぼけの四角 (光源の広がりと表より細かい凹凸) と小さな面の重なりの割合を足す
 * 光は向きの違う複数の小さな面から届き、帯の中に光の集まる点と抜けた穴ができ、帯の縁は小さな面の形でほつれる (面の外へはみ出した光は拾えない)
 * 傾きが無ければ割合の和は 1 (平面の鏡) で、平均の明るさは変わらない。面の縁は隣のセルが反射体でない小さな面を数えないことで決まる
 * 受ける点が遠いほどずれが大きいので、窓に収まる粗い段の小さな面を使う。最も粗い段でも収まらない分は傾きを縮めてぼけへ回す
 * focus: ずれの距離 (点光源は d1 D / (d1 + D))、path: 面から受ける点までの距離、edgeRadius: 平面の鏡の縁のぼかしの半径 (表の無い反射体)
 */
float reflectorScatter(int kind, int id, ivec3 cell, int axis, float outward, vec3 q, float focus, float path, float lightSpread, float edgeRadius) {
    float amp = 0.0;
#ifdef REFLECTOR_GEM_PATTERN
    if (kind == REFLECTOR_KIND_GEM) amp = REFLECTOR_SCATTER_GEM_TILT * REFLECTOR_GEM_PATTERN_STRENGTH;
#endif
#ifdef REFLECTOR_METAL_PATTERN
    if (kind == REFLECTOR_KIND_METAL) amp = REFLECTOR_SCATTER_METAL_TILT * REFLECTOR_METAL_PATTERN_STRENGTH;
#endif
    int index = reflectorMapIndex(id);
    if (amp <= 0.0 || index < 0) return reflectorCoverage(cell, axis, q, edgeRadius);
    int base = REFLECTOR_MAP_BASE + index * REFLECTOR_MAP_VEC4S;
    int level = 3;
    float size = 0.5;
    float tilt = 0.0;
    float shrink = 1.0;
    for (int l = 1; l <= 3; l++) {
        float s = float(1 << l) / 16.0;
        float t = amp * reflectorTiltScale(base, l);
        float reach = 2.0 * focus * t;
        if (reach <= REFLECTOR_SCATTER_REACH * s || l == 3) {
            level = l;
            size = s;
            tilt = t;
            shrink = min(REFLECTOR_SCATTER_REACH * s / max(reach, 1e-6), 1.0);
            break;
        }
    }
    float residual = kind == REFLECTOR_KIND_METAL ? REFLECTOR_PATTERN_SPREAD_METAL : REFLECTOR_SPREAD_GEM;
    float blur = length(vec2(path * length(vec3(residual, lightSpread, REFLECTOR_SCATTER_RESIDUAL * amp)), 2.0 * focus * tilt * (1.0 - shrink)));
    blur = max(blur, REFLECTOR_SCATTER_BLUR_MIN);
    float shift = 2.0 * focus * tilt * shrink;
    int n = 16 >> level;
    vec2 uv = reflectorFaceUv(axis, outward, q);
    ivec2 i0 = ivec2(floor(uv * float(n) - 0.5 * float(REFLECTOR_SCATTER_WINDOW)));
    ivec2 c0 = ivec2(floor(vec2(i0) / float(n)));
    ivec2 c1 = ivec2(floor(vec2(i0 + REFLECTOR_SCATTER_WINDOW - 1) / float(n)));
    // 窓が掛かるセル (最大 3x3) が反射体か
    uint mask = 0u;
    for (int dv = c0.y; dv <= c1.y; dv++) {
        for (int du = c0.x; du <= c1.x; du++) {
            bool on = (du == 0 && dv == 0) || reflectorKind(reflectorBlockId(cell + reflectorUvCellOffset(axis, outward, ivec2(du, dv)))) != REFLECTOR_KIND_NONE;
            if (on) mask |= 1u << uint((du - c0.x) + (dv - c0.y) * 3);
        }
    }
    float sum = 0.0;
    for (int j = 0; j < REFLECTOR_SCATTER_WINDOW; j++) {
        for (int i = 0; i < REFLECTOR_SCATTER_WINDOW; i++) {
            ivec2 f = i0 + ivec2(i, j);
            ivec2 c = ivec2(floor(vec2(f) / float(n))) - c0;
            if (((mask >> uint(c.x + c.y * 3)) & 1u) == 0u) continue;
            vec2 src = uv - shift * reflectorTilt(base, level, f);
            vec2 center = (vec2(f) + 0.5) * size;
            vec2 o = clamp(min(center + 0.5 * size, src + blur) - max(center - 0.5 * size, src - blur), 0.0, 2.0 * blur);
            sum += o.x * o.y;
        }
    }
    return sum / (4.0 * blur * blur);
}
#endif

struct ReflectorHit {
    vec3 q;       // 反射の点 (ボクセル空間)
    ivec3 cell;   // 反射体のセル
    int id;
    int kind;
    ivec3 entryCell; // 整数の面で最後に引いたセルと ID (ガラス板の中央の面が同じセルなら引き直さない)
    int entryId;
};

/*
 * 反射の点 h から受ける点に届く割合 (面の縁のぼかし x 模様)。REFLECTOR_PATTERN_MODE 1 の金属・鉱物は小さな面の散らばり
 * edgeRadius: 縁のぼかしの半径 (ブロック)、focus / path / lightSpread は reflectorPattern と同じ
 */
float reflectorFootprint(ReflectorHit h, int axis, float outward, float edgeRadius, float focus, float path, float lightSpread) {
#if REFLECTOR_PATTERN_MODE == 1 && (defined REFLECTOR_GEM_PATTERN || defined REFLECTOR_METAL_PATTERN)
    return reflectorScatter(h.kind, h.id, h.cell, axis, outward, h.q, focus, path, lightSpread, edgeRadius);
#else
    float cover = reflectorCoverage(h.cell, axis, h.q, edgeRadius);
    if (cover <= 0.0) return 0.0;
    return cover * reflectorPattern(h.kind, h.id, axis, outward, h.q, focus, path, lightSpread);
#endif
}

/*
 * 軸 a の面 plane (反射体は s の側) のセルを引く。鏡像へ向かう線 x -> end と面の交点のセルが反射体なら 1 (h に入れる)、
 * 光を遮る固体なら 2 (これより先は見えない)、どちらでもなければ 0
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
    if (kind == REFLECTOR_KIND_NONE) return (isPlainSolidBlock(id) || (id >= 10 && id < 100)) ? 2 : 0;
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

/*
 * 太陽・月の反射光 (受ける面の照度)。xVox: 受信点 (ボクセル空間)、N: 受信面の幾何法線
 * 面の外向きの法線 n ごとに、光の向き L を面で鏡映した向き dir (受信点から面へ向かう向き) へ軸方向の面を辿る
 */
vec3 reflectorSun(vec3 xVox, vec3 N, LightSample sun, float skipStart) {
    vec3 sum = vec3(0.0);
    for (int k = 0; k < 5; k++) {
        // 0-3: ±x ±z、4: 上向きの面 (上から受けた光は上へ返り、下向きの面を照らす)
        int a = k < 2 ? 0 : (k < 4 ? 2 : 1);
        float sgn = (k & 1) == 0 ? 1.0 : -1.0;
        vec3 n = vec3(0.0);
        n[a] = k == 4 ? 1.0 : sgn;
        float cosI = dot(n, sun.direction);
        if (cosI <= REFLECTOR_MIN_COS) continue;
        vec3 dir = sun.direction - 2.0 * cosI * n;
        float cosR = dot(N, dir);
        if (cosR <= REFLECTOR_MIN_COS || abs(dir[a]) < 1e-3) continue;
        float s = -n[a];
        float start = s > 0.0 ? floor(xVox[a]) + 1.0 : floor(xVox[a]);
        int steps = min(int(float(REFLECTOR_DISTANCE) * abs(dir[a])) + 1, REFLECTOR_DISTANCE);
        for (int i = 0; i < steps; i++) {
            ReflectorHit h;
            float plane = start + s * float(i);
            int st = reflectorProbe(xVox, dir, true, a, s, plane, h);
            if (st == 2) break;
            if (st == 0) st = reflectorProbePane(xVox, dir, true, a, plane + 0.5 * s, h);
            if (st == 0) continue;
            float path = length(h.q - xVox);
            float spread = sqrt(sqr(reflectorSpread(h.kind)) + sqr(SUN_ANGULAR_RADIUS));
            float cover = reflectorFootprint(h, a, n[a], path * spread, path, path, SUN_ANGULAR_RADIUS);
            if (cover <= 0.0) break;
            vec3 vis = traceVisibility(xVox, h.q - dir * REFLECTOR_FACE_OFFSET, reflectorTraceFlags(), 0.5, skipStart, 0.0);
            if (maxOf(vis) <= 0.0) break;
            vec3 qPlayer = voxelToPlayer(h.q);
            float sunVis = reflectorSunVisibility(qPlayer, n) * getCloudShadow(qPlayer);
            if (sunVis <= 0.0) break;
            sum += sun.irradiance * reflectorReflectance(h.kind, h.id, h.cell, cosI) * (vis * (sunVis * cover * cosR));
            break;
        }
    }
    return sum;
}
#endif

#ifdef REFLECTOR_BLOCKLIGHT
/*
 * ブロックライトの反射光。ビンの明るい REFLECTOR_BLOCKLIGHT_COUNT 個の光源を、面の向き ±x ±z ごとに面の位置で鏡映して辿る
 * 光源が受信点と同じ側にある面だけが鏡になるので、面は受信点と光源の両方より先 (反射体の側) に置く
 * 片面の光源 (点灯したかまど) は、光が当たる鏡の面の点 (反射点) が口の前にある時だけ光る (lightOneSidedGate)
 */
vec3 reflectorBlockLights(vec3 xVox, vec3 N, float skipStart) {
    int bin = lightBinIndex(ivec3(floor(xVox)));
    uint count = min(lightBinCount(bin), uint(REFLECTOR_BLOCKLIGHT_CANDIDATES));
    int topIdx[REFLECTOR_BLOCKLIGHT_COUNT];
    float topW[REFLECTOR_BLOCKLIGHT_COUNT];
    for (int j = 0; j < REFLECTOR_BLOCKLIGHT_COUNT; j++) { topIdx[j] = -1; topW[j] = 0.0; }
    for (uint k = 0u; k < count; k++) {
        LightInstance L = lightBinLight(bin, k);
        float w = luminance(L.colorSize.rgb) * lightFalloff(distance(L.posRadius.xyz, xVox), L.posRadius.w);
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
    vec3 sum = vec3(0.0);
    for (int j = 0; j < REFLECTOR_BLOCKLIGHT_COUNT; j++) {
        if (topIdx[j] < 0) break;
        LightInstance L = lightBinLight(bin, uint(topIdx[j]));
        vec3 lp = L.posRadius.xyz;
        float reach = L.posRadius.w;
        for (int k = 0; k < 4; k++) {
            int a = k < 2 ? 0 : 2;
            float s = (k & 1) == 0 ? 1.0 : -1.0;
            // 受ける面が鏡の側へ真後ろを向く (壁の裏の鏡) と、鏡像は面の裏にあって照らさない
            if (N[a] * s < -0.99) continue;
            float near = s > 0.0 ? max(xVox[a], lp[a]) : min(xVox[a], lp[a]);
            float start = s > 0.0 ? floor(near) + 1.0 : ceil(near) - 1.0;
            int planes = min(int(reach * 0.5) + 1, REFLECTOR_BLOCKLIGHT_PLANES);
            for (int i = 0; i < planes; i++) {
                ReflectorHit h;
                float probePlane = start + s * float(i);
                int st = reflectorProbe(xVox, lp, false, a, s, probePlane, h);
                if (st == 2) break;
                if (st == 0) st = reflectorProbePane(xVox, lp, false, a, probePlane + 0.5 * s, h);
                if (st == 0) continue;
                float plane = s > 0.0 ? float(h.cell[a]) : float(h.cell[a] + 1);
                if (h.kind == REFLECTOR_KIND_PANE) plane = float(h.cell[a]) + 0.5;
                vec3 image = lp;
                image[a] = 2.0 * plane - lp[a];
                vec3 toImage = image - xVox;
                float dist = length(toImage);
                if (dist >= reach) break;
                vec3 dir = toImage / dist;
                vec3 n = vec3(0.0);
                n[a] = -s;
                float cosR = sphereLightNdotL(N, dir, dist, lightSourceSize(L));
                float cosI = dot(n, normalize(lp - h.q));
                if (cosR <= 0.0 || cosI <= REFLECTOR_MIN_COS) break;
                // 点光源から面までの距離 D と面から受ける点までの距離 d1 では、光源の広がりの分だけ集光の効きが d1 D / (d1 + D) になる
                float d1 = length(h.q - xVox);
                float cover = reflectorFootprint(h, a, n[a], dist * reflectorSpread(h.kind), d1 * (dist - d1) / dist, d1, 0.0);
                if (cover <= 0.0) break;
                vec3 vis = traceVisibility(xVox, h.q - dir * REFLECTOR_FACE_OFFSET, reflectorTraceFlags(), 0.5, skipStart, 0.0);
                if (maxOf(vis) <= 0.0) break;
                vis *= traceVisibility(h.q + n * REFLECTOR_FACE_OFFSET, lp, reflectorTraceFlags(), 0.5, 0.0, lightEntitySkip(L));
                sum += L.colorSize.rgb * lightFalloff(dist, reach) * lightOneSidedGate(L, h.q) * reflectorReflectance(h.kind, h.id, h.cell, cosI) * (vis * (cosR * cover));
                break;
            }
        }
    }
    return sum;
}
#endif

/*
 * 受信点 (面から浮かせた player 空間の点) と幾何法線の反射光の照度。REFLECTOR_STRENGTH 込み
 * 体積の端は面を引けないので弱める
 * skipStart: 受信点の側でエンティティの遮りを見ない区間 (受信点がエンティティの表面なら自分の体を除く)
 */
vec3 reflectorLight(vec3 originPlayer, vec3 geoNormal, float skipStart) {
    vec3 xVox = playerToVoxel(originPlayer);
    float fade = voxelEdgeFade(xVox, REFLECTOR_VOLUME_FADE);
    if (fade <= 0.0) return vec3(0.0);
    vec3 sum = vec3(0.0);
#if defined REFLECTOR_SUN && defined HAS_SUN_SHADOWS
    LightSample sun = getCelestialLight();
    if (maxOf(sun.irradiance) > 0.0) sum += reflectorSun(xVox, geoNormal, sun, skipStart);
#endif
#ifdef REFLECTOR_BLOCKLIGHT
    sum += reflectorBlockLights(xVox, geoNormal, skipStart);
#endif
    return sum * (fade * REFLECTOR_STRENGTH);
}

#endif

#endif
