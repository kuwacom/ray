/*
 * 反射体の反射光 (REFLECTOR_LIGHT、surface モジュール。gi_raw.csh が GI の照度に足す)
 * ガラス・氷・金属・鉱物のブロックの面を平面鏡とみなし、太陽・月とブロックライトの鏡像 (虚像の光源) が周りの面を照らす光を求める
 * 平面鏡は光を集めないので、受ける面の照度は 反射率 x 光源の照度 のまま距離で落ちず、反射体の形の帯になる
 *
 * 軸に沿った面は整数の位置と部分形状の面の位置に限られるので、受信点から鏡像へ向かう線が面と交わる点のセルを 1 枚ずつ引くだけで済む。
 * セルを辿るレイと違い、読むのは面ごとに 1 回で、反射体が無い画素は読みだけで終わる。見つけた 1 点だけ、受信点から面と、面から光源の
 * 遮蔽をトレースする。粗い面 (金属・氷) は、面の縁をレイの広がり (距離 x 粗さ) の分だけぼかす (セルの 4 近傍で縁までの距離を見る)
 *
 * - 太陽・月: 向きだけなので鏡像は 1 本。面の向き (±x ±z と上) ごとに、光の向きを面で鏡映した向きを辿る
 * - ブロックライト: ビンの明るい光源 REFLECTOR_BLOCKLIGHT_COUNT 個を、面の向き (±x ±y ±z) ごとに面の位置で鏡映して辿る
 *   (光源の位置を面の位置で鏡映した点が、その面の鏡像の光源)。手持ち光源もビンの候補と並べて同じく辿る
 * - 空の光の跳ね返しは持たない。金属・鉱物は GI (RSM・SSGI・ボクセル RT) が色の付いた拡散の照り返しとして既に出している
 */
#ifndef SURFACE_REFLECTOR_LIGHT_GLSL
#define SURFACE_REFLECTOR_LIGHT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_columns.glsl"
//@include "/lib/common/water_refract.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/reflector_ids.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/hand_light.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/light/water_lamp.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_color.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/material.glsl"
//@include "/lib/surface/reflector_shape.glsl"
//@include "/lib/surface/sun_shadow.glsl"
//@include "/lib/common/shadow_volume.glsl"
//@include "/lib/surface/water_self.glsl"

#ifdef REFLECTOR_LIGHT

// 垂直入射の反射率。ガラスは板 1 枚 (表面 + 裏面の往復) の合計で見る
const float REFLECTOR_GLASS_F0 = 0.04;
const float REFLECTOR_ICE_F0 = 0.018;
const float REFLECTOR_GEM_F0 = 0.17;
const float REFLECTOR_GLOSSY_F0 = 0.04;
// 宝石の反射に乗せるブロックの色の割合 (誘電体の反射は無色だが、鉱物の模様と色を残すと反射光で何のブロックか分かる)
const float REFLECTOR_GEM_TINT = 0.6;
// 反射のローブの半幅 (ラジアン)。面の縁をぼかす広がりの元 (Ray の粗さの値から、表の FWHM の半分)
const float REFLECTOR_SPREAD_GLASS = 0.002;
const float REFLECTOR_SPREAD_GEM = 0.008;
const float REFLECTOR_SPREAD_ICE = 0.02;
const float REFLECTOR_SPREAD_METAL = 0.13;
const float REFLECTOR_SPREAD_GLOSSY = 0.04;
// ぼかしの半径 (ブロック) がこれ未満なら縁を見ない。上限は隣のセルまで
const float REFLECTOR_EDGE_MIN = 0.04;
const float REFLECTOR_EDGE_MAX = 0.5;
// 面から光を受ける側へ浮かせる量 (ブロック)。トレースの終点を面の手前のセルに置く
const float REFLECTOR_FACE_OFFSET = 0.03;
// 鉄格子の遮蔽は中央に箱を持つため、実際の薄面からその箱の外まで浮かせて自分を遮らないようにする
float reflectorFaceTraceOffset(int shape, int axis) {
    return REFLECTOR_FACE_OFFSET + (shape == REFLECTOR_SHAPE_BARS && axis != 1 ? REFLECTOR_BAR_HALF : 0.0);
}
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
    if (kind == REFLECTOR_KIND_GLOSSY) return REFLECTOR_SPREAD_GLOSSY;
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
    if (kind == REFLECTOR_KIND_GLOSSY) return fresnelSchlick(vec3(REFLECTOR_GLOSSY_F0), cosI) * REFLECTOR_GEM_STRENGTH;
    float f = fresnelSchlick(vec3(kind == REFLECTOR_KIND_ICE ? REFLECTOR_ICE_F0 : REFLECTOR_GLASS_F0), cosI).x;
    // 裏の面の反射は板を往復して色が付く
    vec4 t = getTint(getTintIndex(id));
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    vec3 tr = t.rgb;
#else
    vec3 tr = t.rgb * (1.0 - t.a);
#endif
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

// 面の点 q のテクスチャの座標 (セルの中の 0-1)。バニラのテクスチャの向き (上面は u = x、v = z。側面は外から見て右が u、上が v = 0)
vec2 reflectorFaceUv(int axis, float outward, vec3 q) {
    return reflectorLocalUv(axis, outward, fract(q));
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
    if (kind == REFLECTOR_KIND_GEM || kind == REFLECTOR_KIND_GLOSSY) amp = REFLECTOR_PATTERN_GEM_AMP * REFLECTOR_GEM_PATTERN_STRENGTH;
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

struct ReflectorFacet {
    vec2 tilt;    // 法線の傾き (ラジアン、テクスチャの u, v の向き)
    float bright; // 明るさの模様の倍率
};

#if REFLECTOR_PATTERN_MODE == 1 && (defined REFLECTOR_GEM_PATTERN || defined REFLECTOR_METAL_PATTERN) && !defined REFLECTOR_LIGHT_LITE
#define REFLECTOR_FACET_PATTERN
// 傾きの単位 (額縁の縁、鉱物の傾きの二乗平均平方根) のラジアン。設定の広がりの角度
const float REFLECTOR_SPREAD_RAD = float(REFLECTOR_PATTERN_SPREAD) * PI / 180.0;
// 表の中の小さな面の位置 (語)。ラプラシアンの 88 語の後ろに 16x16 の 128 語、その後ろに倍率
const int REFLECTOR_FACET_WORD = 88;
const int REFLECTOR_FACET_SCALE_WORD = REFLECTOR_FACET_WORD + 128;
// 明るさの模様の強さ (設定の濃さ 1 の時、テクスチャの明るさの平均からの比に掛ける)。鉄の横縞は明るさの差が数 % しかない
const float REFLECTOR_FACET_BRIGHT_GAIN = 3.0;
// 明るさの模様がぼけて消える、反射のぼけの半径 (ブロック)。鉄の横縞の周期 (3/16) と同じくらい
const float REFLECTOR_FACET_BRIGHT_BLUR = 0.2;
// 金属の芯の縁のぼかしに使うローブの半幅 (ラジアン)。粗さ全体の REFLECTOR_SPREAD_METAL より狭く、近くで縞が残る
const float REFLECTOR_CORE_SPREAD_METAL = 0.1;

#if REFLECTOR_CAUSTIC_STRENGTH != 100
float reflectorFacetMean(vec4 fit, float gain) {
    return 1.0 + fit.x * gain + fit.w * sqr(max(gain - fit.y, 0.0)) / (gain + fit.z);
}
#endif

// テクセル t の傾き (傾きの単位の段) と明るさ (段)
ivec3 reflectorFacetTexel(int base, ivec2 t) {
    int i = t.y * 16 + t.x;
    uint w = reflectorMapWord(base, REFLECTOR_FACET_WORD + (i >> 1)) >> (16u * uint(i & 1));
    ivec3 q = ivec3(int(w & 63u), int((w >> 6u) & 63u), int((w >> 12u) & 15u));
    return q - ivec3(greaterThanEqual(q, ivec3(32, 32, 8))) * ivec3(64, 64, 16);
}

/*
 * 面の点の小さな面 (tools/gen_reflector_maps.py)。表の無いブロックと模様の OFF は平らな鏡
 * テクセルの中心の間を双線形で補う (ブロックの縁で折り返さない)。テクセルごとに一定の傾きでは、受ける面に四角い像がずれて並ぶだけで、
 * 傾きがなめらかに変わる面の光が集まる筋・網目 (コップの水やガラスのコースティクスと同じ模様) にならない
 * ブロックの縁の半テクセルは隣のテクセルとの差で延ばす。縁で一定の傾きのままだと、鉄の額縁の外側が平らな細い鏡になり、
 * 離れた所に明るい棒の像ができた (延ばすと丸い縁として扇に薄く広がる)
 * blur: 反射のぼけの半径 (ブロック)。ぼけるほど明るさの模様を弱める
 */
ReflectorFacet reflectorFacet(int kind, int id, vec2 uv, float blur) {
    ReflectorFacet f;
    f.tilt = vec2(0.0);
    f.bright = 1.0;
    float amp = 0.0;
#ifdef REFLECTOR_GEM_PATTERN
    if (kind == REFLECTOR_KIND_GEM || kind == REFLECTOR_KIND_GLOSSY) amp = REFLECTOR_GEM_PATTERN_STRENGTH;
#endif
#ifdef REFLECTOR_METAL_PATTERN
    if (kind == REFLECTOR_KIND_METAL) amp = REFLECTOR_METAL_PATTERN_STRENGTH;
#endif
    int index = reflectorMapIndex(id);
    if (amp <= 0.0 || index < 0) return f;
    int base = REFLECTOR_MAP_BASE + index * REFLECTOR_MAP_VEC4S;
    vec2 p = clamp(uv * 16.0 - 0.5, vec2(-0.5), vec2(15.5));
    ivec2 t0 = clamp(ivec2(floor(p)), ivec2(0), ivec2(14));
    ivec2 t1 = t0 + 1;
    vec2 a = p - vec2(t0);
    vec3 q = mix(mix(vec3(reflectorFacetTexel(base, t0)), vec3(reflectorFacetTexel(base, ivec2(t1.x, t0.y))), a.x),
                 mix(vec3(reflectorFacetTexel(base, ivec2(t0.x, t1.y))), vec3(reflectorFacetTexel(base, t1)), a.x), a.y);
    vec2 s = unpackHalf2x16(reflectorMapWord(base, REFLECTOR_FACET_SCALE_WORD));
    vec2 unit = q.xy * s.x;
    f.tilt = unit * REFLECTOR_SPREAD_RAD;
#if REFLECTOR_CAUSTIC_STRENGTH == 100
    f.bright = max(1.0 + q.z * s.y * amp * REFLECTOR_FACET_BRIGHT_GAIN * saturate(1.0 - blur / REFLECTOR_FACET_BRIGHT_BLUR), 0.0);
#else
    float gain = amp * REFLECTOR_FACET_BRIGHT_GAIN * saturate(1.0 - blur / REFLECTOR_FACET_BRIGHT_BLUR);
    float contrasted = gain * (REFLECTOR_CAUSTIC_STRENGTH / 100.0);
    // 暗い側を 0 で切ると強さに応じて面全体が明るくなるので、元の面平均へ戻す
    vec4 fit = vec4(unpackHalf2x16(reflectorMapWord(base, REFLECTOR_FACET_SCALE_WORD + 2)),
                    unpackHalf2x16(reflectorMapWord(base, REFLECTOR_FACET_SCALE_WORD + 3)));
    f.bright = max(1.0 + q.z * s.y * contrasted, 0.0) * reflectorFacetMean(fit, gain) / reflectorFacetMean(fit, contrasted);
#endif
    return f;
}
#endif

#if defined REFLECTOR_FACET_PATTERN || defined REFLECTOR_GLASS_CAUSTIC
// テクスチャの u, v が増える向き (ボクセル空間)。reflectorFaceUv と同じ向き
void reflectorFaceBasis(int axis, float outward, out vec3 U, out vec3 V) {
    U = vec3(0.0);
    V = vec3(0.0);
    if (axis == 1) {
        U.x = 1.0;
        V.z = 1.0;
        return;
    }
    V.y = -1.0;
    if (axis == 0) U.z = outward > 0.0 ? -1.0 : 1.0;
    else U.x = outward > 0.0 ? 1.0 : -1.0;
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
 * 反射の点 h から受ける点に届く割合 x 反射率 (色)。面の縁のぼかし x 模様
 * REFLECTOR_PATTERN_MODE 1 の金属・鉱物 (光子の受け持たない鏡像): 平らな鏡として縁を狭いローブでぼかし、テクスチャの明るさの模様 (鉄の横縞) を掛ける。
 * 太陽の光と近くの点光源は、傾いたテクセルごとに光の側から積むコースティクス (lib/surface/reflector_caustic.glsl) が近距離を受け持つ
 * REFLECTOR_LIGHT_LITE (霧の光芒。プログラムが include の前に定義する): 縁のぼかしだけ。霧の光の通り道は模様が見えないうえ、模様の本文が大きく、
 * 光芒のパス (composite1_a) が NVIDIA の最適化の打ち切りを越えた (docs/shader-guidelines.md の「最適化の打ち切り」)
 * edgeRadius: 縁のぼかしの半径 (ブロック)、focus / path / lightSpread は reflectorPattern と同じ、cosI: 面が光を受ける cos
 */
vec3 reflectorFootprint(ReflectorHit h, int axis, float outward, float edgeRadius, float focus, float path, float lightSpread, float cosI) {
    if (h.kind == REFLECTOR_KIND_NONE) return vec3(0.0);
#ifdef REFLECTOR_FACET_PATTERN
    bool facet = (h.kind == REFLECTOR_KIND_METAL || h.kind == REFLECTOR_KIND_GEM || h.kind == REFLECTOR_KIND_GLOSSY) && reflectorMapIndex(h.id) >= 0;
    float bright = 1.0;
    if (facet) {
        // 芯の縁は粗さ全体の広がりより狭いローブでぼかす (金属は REFLECTOR_SPREAD_METAL の代わりに REFLECTOR_CORE_SPREAD_METAL)
        if (h.kind == REFLECTOR_KIND_METAL) edgeRadius *= REFLECTOR_CORE_SPREAD_METAL / REFLECTOR_SPREAD_METAL;
        bright = reflectorFacet(h.kind, h.id, reflectorFaceUv(axis, outward, h.q), edgeRadius).bright;
        if (bright <= 0.0) return vec3(0.0);
    }
#endif
    // 模様の種類によらず、隣のセルを調べる縁のぼかしと材質の反射率は 1 か所で評価する
    float cover = reflectorCoverage(h.cell, axis, h.q, edgeRadius);
    if (cover <= 0.0) return vec3(0.0);
#if defined REFLECTOR_FACET_PATTERN
    // 小さな面を使わない材質・表の無い ID では平面の模様も 1 なので、旧方式の本文を展開しない
    cover *= bright;
#elif !defined REFLECTOR_LIGHT_LITE
    cover *= reflectorPattern(h.kind, h.id, axis, outward, h.q, focus, path, lightSpread);
#endif
    return reflectorReflectance(h.kind, h.id, h.cell, cosI) * cover;
}

/*
 * 軸 a の面 plane (反射体は s の側) のセルを引く。鏡像へ向かう線 x -> end と面の交点のセルが反射体なら 1 (h に入れる)、
 * 光を遮る固体なら 2 (これより先は見えない)、どちらでもなければ 0
 * lightPos: 光源の位置 (directional = false)、または光の向き (directional = true、x + 向き が線の終点)
 * ブロックライトは面の位置で光源を鏡映した点が終点。パネルは面がセルの中央にあるので、面を中央にして交点を引き直す
 * hn: 鏡の法線 (単位)。軸の向きなら平らな鏡。散らす標本は傾けた法線の鏡で、光源の真下の面の点を通る傾いた面で鏡映する
 */
vec3 reflectorLineEnd(vec3 x, vec3 lightPos, bool directional, int a, float plane, vec3 hn) {
    if (directional) return x + lightPos;
    return lightPos - (2.0 * (lightPos[a] - plane) * hn[a]) * hn;
}

int reflectorProbe(vec3 x, vec3 lightPos, bool directional, int a, float s, float plane, bool interior, vec3 hn, inout ReflectorHit h) {
    h.q = x;
    h.cell = ivec3(0);
    h.id = 0;
    h.kind = REFLECTOR_KIND_NONE;
    if (interior && ((plane - x[a]) * s <= 0.0 || (!directional && (plane - lightPos[a]) * s <= 0.0))) return 0;
    vec3 end = reflectorLineEnd(x, lightPos, directional, a, plane, hn);
    float den = end[a] - x[a];
    if (abs(den) < 1e-4) return interior ? 0 : 2;
    vec3 q = x + (end - x) * ((plane - x[a]) / den);
    ivec3 cell = ivec3(floor(q));
    cell[a] = int(floor(plane + 0.001 * s));
    if (!isInVoxelVolume(cell)) return interior ? 0 : 2;
    int id = cell == h.entryCell ? h.entryId : fetchVoxelBlockId(cell);
    h.entryCell = cell;
    h.entryId = id;
    if (id == BLOCK_AIR) return 0;
    if (interior && !reflectorInteriorShape(id)) return 0;
    if (isPlainSolidBlock(id)) return interior ? 0 : 2;
    int kind = reflectorKind(id);
    if (kind == REFLECTOR_KIND_NONE) {
        if (interior || !(id >= 10 && id < 100)) return 0;
        return 2;
    }
    // パネルは面がセルの中央にあるので reflectorProbePane が引く
    if (kind == REFLECTOR_KIND_PANE) return 0;
    int shape = reflectorShape(id);
    if (shape != REFLECTOR_SHAPE_CUBE) {
        if (interior && shape == REFLECTOR_SHAPE_CUTOUT) return 0;
        ReflectorRect rect = reflectorRect(id, shape, a);
        vec3 localPos = q - vec3(cell);
        localPos[a] = plane - float(cell[a]);
        float face = reflectorRectPlane(rect, a, -s);
        if (localPos[a] != face) return 0;
        if (any(lessThan(localPos, rect.lo)) || any(greaterThan(localPos, rect.hi))) return 0;
        if (shape != REFLECTOR_SHAPE_PLATE && !reflectorFaceMask(id, shape, a, -s, localPos, rect)) return 0;
    } else if (interior) return 0;
    // 面の手前のセルが固体なら面は隠れている (線が手前のセルの横から入ると、面の位置の 1 枚前では見つからない)。
    // 光を通すガラス・氷は色付けのトレースが見る
    if (!interior) {
        ivec3 front = cell;
        front[a] -= int(s);
        int fid = reflectorBlockId(front);
        if (isPlainSolidBlock(fid) || (fid >= 10 && fid < 100)) return 2;
        if ((kind == REFLECTOR_KIND_GLASS || kind == REFLECTOR_KIND_ICE) && glassContactAt(fid, front, a, q)) return 0;
    }
    q[a] = plane;
    h.q = q;
    h.cell = cell;
    h.id = id;
    h.kind = kind;
    return 1;
}

/*
 * ガラス板: 中央から厚さの半分だけ外へ出た縦面と線の交点を引く。整数の面で引いたセルと板の面で引くセルは、
 * 線が傾いているとセルの 1 つ隣になるので別に引く
 * 見つかれば 1 (h に入れる)、なければ 0。光を遮る固体の判定は reflectorProbe がする
 */
int reflectorProbePane(vec3 x, vec3 lightPos, bool directional, int a, float side, float plane, vec3 hn, inout ReflectorHit h) {
    h.q = x;
    h.cell = ivec3(0);
    h.id = 0;
    h.kind = REFLECTOR_KIND_NONE;
    if ((plane - x[a]) * side <= 0.0 || (!directional && (plane - lightPos[a]) * side <= 0.0)) return 0;
    vec3 end = reflectorLineEnd(x, lightPos, directional, a, plane, hn);
    float den = end[a] - x[a];
    if (abs(den) < 1e-4) return 0;
    vec3 q = x + (end - x) * ((plane - x[a]) / den);
    q[a] = plane;
    ivec3 cell = ivec3(floor(q));
    cell[a] = int(floor(plane));
    if (!isInVoxelVolume(cell)) return 0;
    // 線が傾いていなければ板の面のセルは整数の面で引いたセルと同じ (読みは 3D テクスチャの帯域が重い)
    int id = cell == h.entryCell ? h.entryId : fetchVoxelBlockId(cell);
    if (reflectorKind(id) != REFLECTOR_KIND_PANE) return 0;
    GlassPaneFace pane = glassPaneFace(glassPaneLinks(cell), a, -side);
    if (!glassPaneFaceContains(pane, q[2 - a] - float(cell[2 - a]))) return 0;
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
 * pick: 0-1 なら、経路 (太陽の面の組・光源と面の組) を 1 つだけこの乱数で選び、選ぶ確率で割って戻す (照り返しの先は時間の蓄積で平均する)。
 *   経路は向きの上で届くものだけを、光の強さと cos の重みで選ぶ (一様に選ぶと届かない経路に当たった標本が 0 になり、当たった標本だけが
 *   経路の数の倍になって点のノイズになった)。負なら全部
 * split: 平らな鏡の経路 (芯) を戻り値に足さず、reflectorCore に光の向きと受ける面の照度で返す (着色点。deferred30 が光源と同じく拡散と鏡面で受ける)
 * 霧・水の粒 (volume、fog_march の光芒): 面の cos の代わりに、視線 view (カメラ -> 点) と光の来る向きの位相関数 (Henyey-Greenstein の g と等方の割合 phase) を掛ける
 */
struct ReflectorReceiver {
    vec3 xVox;
    vec3 N;
    float skipStart;
    float pick;
    bool split;
#if defined REFLECTOR_CAUSTIC && !defined REFLECTOR_LIGHT_LITE
    bool causticReceiver;
#endif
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
    r.split = false;
#if defined REFLECTOR_CAUSTIC && !defined REFLECTOR_LIGHT_LITE
    r.causticReceiver = false;
#endif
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

// 面の向き 0-3: ±x ±z、4: 上向きの面 (上から受けた光は上へ返り、下向きの面を照らす)、5: 下向きの面 (鏡 2 枚の経路の鏡 1 だけ)
vec3 reflectorFaceNormal(int k) {
    vec3 n = vec3(0.0);
    if (k >= 4) n.y = k == 4 ? 1.0 : -1.0;
    else n[k < 2 ? 0 : 2] = (k & 1) == 0 ? 1.0 : -1.0;
    return n;
}

int reflectorFaceAxis(int k) { return k < 2 ? 0 : (k < 4 ? 2 : 1); }

// ブロックライトの経路 c (光源 c / 6 と面の向き c % 6) の面の軸と、反射体の側 (受ける点・光源から見て軸の + か -)
const int REFLECTOR_LIGHT_FACES = 6;
int reflectorLightPathAxis(int c) {
    int k = c % REFLECTOR_LIGHT_FACES;
    return k < 2 ? 0 : (k < 4 ? 2 : 1);
}
float reflectorLightPathSide(int c) { return (c & 1) == 0 ? 1.0 : -1.0; }

#if defined REFLECTOR_SUN && defined HAS_SUN_SHADOWS
// 面の点の太陽の可視率。面から離して自分の影を避ける。範囲外は 1
vec3 reflectorSunVisibility(vec3 qPlayer, vec3 n, bool colorTint) {
    vec3 warped = waterShadowPoint(qPlayer, n);
    vec3 clip0 = playerToShadowClip(warped);
    float texel = shadowTexelWorldSize(clip0.xy);
    vec3 clip = playerToShadowClip(warped + n * (REFLECTOR_SHADOW_OFFSET_MIN + REFLECTOR_SHADOW_BIAS_TEXELS * texel));
    vec2 uv = shadowClipToUv(clip.xy);
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return vec3(1.0);
    float z = shadowClipToDepth(clip.z) - SHADOW_CONSTANT_BIAS * texel * shadowDepthPerBlock();
    float opaque = shadowCompareBilinear(shadowtex1, uv, z);
#ifdef SHADOW_COLORED
    if (colorTint && opaque > 0.0) {
        float allVis = shadowCompareBilinear(shadowtex0, uv, z);
#if TRANSLUCENT_BLOCK_MATERIAL > 0
        if (allVis < opaque) {
            float kind = texture(shadowcolor1, uv).a;
            if (abs(kind - 0.5) < 0.25) return vec3(allVis) + (opaque - allVis) * shadowTransmittanceColor(uv, kind);
        }
#else
        if (allVis < opaque && abs(texture(shadowcolor1, uv).a - 0.5) < 0.25) {
            return vec3(allVis) + (opaque - allVis) * shadowTransmittanceColor(uv);
        }
#endif
    }
#endif
    return vec3(opaque);
}

float reflectorSunVisibility(vec3 qPlayer, vec3 n) { return reflectorSunVisibility(qPlayer, n, false).r; }
#endif

/*
 * 点 from から鏡像へ向かう線 (target、directional は向き) の軸 a の面 (反射体は side の側) を start から count 枚辿り、最初の反射体の面を h に入れる。
 * 光を遮る固体に当たるか見つからなければ false。太陽とブロックライトの面探しを 1 か所にする (呼ぶ所ごとに本文が展開される)
 * hn: 鏡の法線 (reflectorLineEnd)
 */
bool reflectorWalk(vec3 from, vec3 target, bool directional, int a, float side, float start, int count, vec3 hn, out ReflectorHit h) {
    h.q = from;
    h.cell = ivec3(0);
    h.id = 0;
    h.kind = REFLECTOR_KIND_NONE;
    h.entryCell = ivec3(0x7FFFFFFF);
    h.entryId = BLOCK_AIR;
    uint shapes = frameData.reflectorShapeFlags;
    uint extra = 0u;
    if ((shapes & (1u << uint(REFLECTOR_FRAME_PANEL_SHIFT + a))) != 0u) extra |= 1u << uint((1.0 - PANEL_THICKNESS) * REFLECTOR_SUBDIV);
    if (a != 1) {
        if ((shapes & (REFLECTOR_FRAME_PLATE_UP | REFLECTOR_FRAME_PLATE_DOWN)) != 0u) extra |= 1u << uint(REFLECTOR_PLATE_INSET * REFLECTOR_SUBDIV);
    } else if (side < 0.0) {
        if ((shapes & REFLECTOR_FRAME_PLATE_UP) != 0u) extra |= 1u << uint(REFLECTOR_SUBDIV - 2);
        if ((shapes & REFLECTOR_FRAME_PLATE_DOWN) != 0u) extra |= 1u << uint(REFLECTOR_SUBDIV - 1);
    }
    if (a != 1 && (shapes & REFLECTOR_FRAME_HAS_BARS) != 0u) {
        extra |= (1u << uint((0.5 - REFLECTOR_BAR_HALF) * REFLECTOR_SUBDIV)) | (1u << uint(REFLECTOR_SUBDIV / 2))
            | (1u << uint((0.5 + REFLECTOR_BAR_HALF) * REFLECTOR_SUBDIV));
    }
    // 上下の細い縁を鏡にすると、板が水平な鏡になる
    uint pane = a != 1 && (shapes & REFLECTOR_FRAME_HAS_PANE) != 0u ? 1u << uint((0.5 - GLASS_PANE_HALF_THICKNESS) * REFLECTOR_SUBDIV) : 0u;
    uint internalPlanes = extra | pane;
    uint slices = extra != 0u ? frameData.reflectorInnerSlices[a] : 0u;
    // 板が受け手や光源と同じセルの奥にあれば、最初の整数面より手前で反射できる
    int i = internalPlanes != 0u ? -1 : 0;
    float plane = start;
    uint localExtra = 0u;
    uint planes = 0u;
    // 面探しをセルとセル内の二重ループに入れるとリンクが重くなる
    while (true) {
        if (planes == 0u) {
            if (i >= count) break;
            plane = start + side * float(i);
            // セル内の面の候補がない軸位置では鏡像の交点を引かない。折り返しの衝突は候補が増えるだけ
            int cellPlane = int(plane) - int(side < 0.0);
            localExtra = (slices & (1u << uint(cellPlane & 31))) != 0u ? extra : 0u;
            planes = localExtra | pane | uint(i >= 0);
            i++;
            if (planes == 0u) continue;
        }
        int step = findLSB(planes);
        uint bit = 1u << uint(step);
        planes ^= bit;
        float pos = plane + side * (float(step) / float(REFLECTOR_SUBDIV));
        if (bit == pane && reflectorProbePane(from, target, directional, a, side, pos, hn, h) != 0) return true;
        if (step != 0 && (bit & localExtra) == 0u) continue;
        int st = reflectorProbe(from, target, directional, a, side, pos, step != 0, hn, h);
        if (st != 0) return st == 1;
    }
    return false;
}

#if defined REFLECTOR_REREFLECT && !defined REFLECTOR_LIGHT_LITE
#define REFLECTOR_SUN_CHAIN_PATHS
/*
 * 鏡 2 枚の経路で最も重い面の組 (f1 = 受ける点の側の鏡 1、f2 = 天体の側の鏡 2)。swapped: 直交する組なら順を入れ替えた組も届く
 * (重みは同じでも鏡の位置が違う別の経路。ガラスの床 -> 金属の壁 と 金属の壁 -> ガラスの床 は別の所を照らす)
 * 平行な組は天体を向く面 -> 向かいの面 (縦の 2 軸と、上面 -> 天井の下面)
 */
float reflectorBestChain(ReflectorReceiver r, vec3 L, out int f1, out int f2, out bool swapped) {
    f1 = -1;
    f2 = -1;
    swapped = false;
    float best = 0.0;
    // 各軸で天体を向く面は 1 枚だけ (上面の向かいの 4 ^ 1 = 5 は下面)
    ivec3 faces = ivec3(L.x >= 0.0 ? 0 : 1, L.z >= 0.0 ? 2 : 3, 4);
    vec3 incidence = vec3(abs(L.x), abs(L.z), L.y);
    vec3 dir = L.xzy;
    float cosR = r.volume ? 1.0 : dot(r.N, L);
    for (int i = 0; i < 3; i++) {
        float cos2 = incidence[i];
        if (cos2 <= REFLECTOR_MIN_COS) continue;
        float w = cos2 * cos2 * cosR;
        if (cosR > REFLECTOR_MIN_COS && w > best) {
            best = w;
            f1 = faces[i] ^ 1;
            f2 = faces[i];
            swapped = false;
        }
        for (int j = i + 1; j < 3; j++) {
            float cos1 = incidence[j];
            if (cos1 <= REFLECTOR_MIN_COS) continue;
            vec3 reflected = dir;
            reflected[i] = -reflected[i];
            reflected[j] = -reflected[j];
            float cosRecv = r.volume ? 1.0 : dot(r.N, reflected.xzy);
            w = cos2 * cos1 * cosRecv;
            if (cosRecv > REFLECTOR_MIN_COS && w > best) {
                best = w;
                f1 = faces[j];
                f2 = faces[i];
                swapped = true;
            }
        }
    }
    return best;
}
#endif

/*
 * 経路 p を選ぶ重み (向きの上で届くかと、光の強さ x cos。面探しはしない)。sunLum: 太陽の照度の明るさ、chainW: 鏡 2 枚の経路の重み、
 * lightW: ブロックライトの経路の光源の重み (明るさ x 距離の減衰)
 */
float reflectorPathWeight(ReflectorReceiver r, int p, int sunPaths, vec3 sunDir, float sunLum, float chainW, float lightW) {
    if (p < sunPaths) {
        if (p >= 5) return sunLum * chainW;
        vec3 n1 = reflectorFaceNormal(p);
        float cosIn = dot(n1, sunDir);
        if (cosIn <= REFLECTOR_MIN_COS) return 0.0;
        float cosR = r.volume ? 1.0 : dot(r.N, sunDir - 2.0 * cosIn * n1);
        return cosR > REFLECTOR_MIN_COS ? sunLum * cosIn * cosR : 0.0;
    }
    int c = p - sunPaths;
    return !r.volume && r.N[reflectorLightPathAxis(c)] * reflectorLightPathSide(c) < -0.99 ? 0.0 : lightW;
}

#endif

#if defined REFLECTOR_LIGHT || (defined GLASS_CAUSTIC_LAMPS && defined GLASS_CAUSTIC_LAMP_WRITER)
/*
 * 反射を求める点光源の候補: ビンの k 番目 (0 から) か、手持ち光源 (REFLECTOR_HAND_SLOT + 0 = 利き手, + 1 = オフハンド)
 * 手持ちはビンに登録しない光 (lib/light/hand_light.glsl) なので、deferred30 の evalHandLight と同じ位置・届く距離・明るさで光源の形にする
 */
const int REFLECTOR_HAND_SLOT = 0x10000;
const int REFLECTOR_HANDS = 2;

bool reflectorHandsLit() {
#ifdef HAND_LIGHT
    return heldBlockLightValue > 0 || heldBlockLightValue2 > 0;
#else
    return false;
#endif
}

LightInstance reflectorHandLight(bool mainHand) {
    LightInstance L;
    L.posRadius = vec4(0.0);
    L.colorSize = vec4(0.0);
#ifdef HAND_LIGHT
    if ((mainHand ? heldBlockLightValue : heldBlockLightValue2) <= 0) return L;
    HandLight h = handLightAt(mainHand);
    L.posRadius = vec4(playerToVoxel(h.pos), h.range);
    L.colorSize = vec4(h.emission * (HAND_LIGHT_BRIGHTNESS * h.flicker), h.radius);
#endif
    return L;
}
#endif

#ifdef REFLECTOR_LIGHT
/*
 * 鏡の点から点光源への区間の遮りのフラグと、光源の側でエンティティを見ない長さ skipEnd
 * 手持ち光源は evalHandLight と同じく、一人称では自分を外し、三人称では手と腕の先だけを外す
 */
uint reflectorLampTraceFlags(LightInstance L, bool hand, out float skipEnd) {
    uint flags = reflectorTraceFlags();
    skipEnd = lightEntitySkip(L);
#ifdef HAND_LIGHT
    if (hand) {
        if (firstPersonCamera) flags &= ~TRACE_PLAYER;
    #ifdef ENTITY_TRI_OCCLUSION
        else skipEnd = HAND_TRI_SELF_SKIP;
    #else
        else skipEnd = HAND_THIRD_PERSON_SELF_SKIP;
    #endif
    }
#endif
    return flags;
}

LightInstance reflectorCandidate(int bin, int slot) {
    if (slot >= REFLECTOR_HAND_SLOT) return reflectorHandLight(slot == REFLECTOR_HAND_SLOT);
    return lightBinLight(bin, uint(slot));
}
#endif

#if (defined REFLECTOR_CAUSTIC_LAMPS && !defined REFLECTOR_LIGHT_LITE) || (defined GLASS_CAUSTIC_LAMPS && defined GLASS_CAUSTIC_LAMP_WRITER) || (defined WATER_REFLECT_LAMPS && defined WATER_REFLECT_SELECT_LAMPS)
// 光子を出す設置光源を選ぶ時に見るビンの先頭の枠の数
const int REFLECTOR_CAUSTIC_LAMP_CANDIDATES = 8;

/*
 * 反射体のセル cell の光子を出す設置光源: セルのビン (bin) の先頭 REFLECTOR_CAUSTIC_LAMP_CANDIDATES 個のうち、
 * セルの中心での明るさ x 減衰の上位 REFLECTOR_CAUSTIC_LIGHTS 個の枠の番号 (無ければ -1)。
 * ビンの順はビン全体 (8 ブロック) から見た重要度なので、先頭をそのまま使うと、数が 1 の時に隣の反射体のそばの光源を取りうる。
 * 反射は光子 (deferred_c) と平面 (reflectorCausticLamp) が同じ関数で選ぶので、二重にも抜けにもならない。透過・水面の光子にも使う
 */
#if defined PUDDLE_REFLECT && defined WATER_REFLECT_LAMPS && defined WATER_REFLECT_SELECT_LAMPS
void reflectorCausticLampSlots(ivec3 cell, float height, out int bin, out int slots[REFLECTOR_CAUSTIC_LIGHTS]) {
#else
void reflectorCausticLampSlots(ivec3 cell, out int bin, out int slots[REFLECTOR_CAUSTIC_LIGHTS]) {
#endif
    bin = lightBinIndex(cell);
    float weights[REFLECTOR_CAUSTIC_LIGHTS];
    for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS; j++) {
        slots[j] = -1;
        weights[j] = 0.0;
    }
    vec3 center = vec3(cell) + 0.5;
#if defined WATER_REFLECT_LAMPS && defined WATER_REFLECT_SELECT_LAMPS
    // 水平方向の受光面より下にある光源に上位枠を使わない
    #ifdef PUDDLE_REFLECT
    center.y = float(cell.y) + height;
    #else
    center.y = float(cell.y) + WATER_SELF_SURFACE;
    #endif
#endif
    uint n = min(lightBinCount(bin), uint(REFLECTOR_CAUSTIC_LAMP_CANDIDATES));
    for (uint k = 0u; k < n; k++) {
        LightInstance L = lightBinLight(bin, k);
#if defined WATER_REFLECT_LAMPS && defined WATER_REFLECT_SELECT_LAMPS
        if (L.posRadius.y <= center.y) continue;
#endif
        float w = luminance(L.colorSize.rgb) * lightFalloff(distance(L.posRadius.xyz, center), L.posRadius.w);
        int ci = int(k);
        for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS; j++) {
            if (w > weights[j]) {
                int ts = slots[j];
                float tw = weights[j];
                slots[j] = ci;
                weights[j] = w;
                ci = ts;
                w = tw;
            }
        }
    }
}

#if defined PUDDLE_REFLECT && defined WATER_REFLECT_LAMPS && defined WATER_REFLECT_SELECT_LAMPS
void reflectorCausticLampSlots(ivec3 cell, out int bin, out int slots[REFLECTOR_CAUSTIC_LIGHTS]) {
    reflectorCausticLampSlots(cell, WATER_SELF_SURFACE, bin, slots);
}
#endif
#endif

#if (defined WATER_REFLECT_LAMPS || defined WATER_TRANSMIT_LAMPS) && defined WATER_REFLECT_SELECT_LAMPS
const int WATER_REFLECT_LAMP_SLOTS = REFLECTOR_CAUSTIC_LIGHTS + REFLECTOR_HANDS;
#endif

#if defined WATER_REFLECT_LAMPS && defined WATER_REFLECT_SELECT_LAMPS
#ifdef PUDDLE_REFLECT
int waterReflectLamps(ivec3 cell, float height, out LightInstance lamps[WATER_REFLECT_LAMP_SLOTS], out uint hands) {
#else
int waterReflectLamps(ivec3 cell, out LightInstance lamps[WATER_REFLECT_LAMP_SLOTS], out uint hands) {
#endif
    hands = 0u;
    if (REFLECTOR_BLOCKLIGHT_STRENGTH <= 0.0) return 0;
    int bin;
    int slots[REFLECTOR_CAUSTIC_LIGHTS];
#ifdef PUDDLE_REFLECT
    reflectorCausticLampSlots(cell, height, bin, slots);
#else
    reflectorCausticLampSlots(cell, bin, slots);
#endif
    int count = 0;
    for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS; j++) {
        if (slots[j] >= 0) lamps[count++] = lightBinLight(bin, uint(slots[j]));
    }
#ifdef PUDDLE_REFLECT
    vec3 center = vec3(cell) + vec3(0.5, height, 0.5);
#else
    vec3 center = vec3(cell) + vec3(0.5, WATER_SELF_SURFACE, 0.5);
#endif
    for (int j = 0; j < REFLECTOR_HANDS; j++) {
        LightInstance lamp = reflectorHandLight(j == 0);
        if (maxOf(lamp.colorSize.rgb) <= 0.0 || distance(lamp.posRadius.xyz, center) >= lamp.posRadius.w) continue;
        if (lamp.posRadius.y <= center.y) continue;
        hands |= 1u << uint(count);
        lamps[count++] = lamp;
    }
    return count;
}
#endif

#if defined REFLECTOR_LIGHT && defined REFLECTOR_CAUSTIC_LAMPS && !defined REFLECTOR_LIGHT_LITE
// 受ける点のビンの slot 番目の光源 (か手持ち) の、鏡のセル mirrorCell の反射を光子 (deferred_c) が積んでいるか
bool reflectorCausticLamp(ivec3 mirrorCell, int bin, int slot) {
    if (slot >= REFLECTOR_HAND_SLOT) return true;
    int index = lightBinEntry(bin, uint(slot));
    int mirrorBin;
    int slots[REFLECTOR_CAUSTIC_LIGHTS];
    reflectorCausticLampSlots(mirrorCell, mirrorBin, slots);
    for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS; j++) {
        if (slots[j] >= 0 && lightBinEntry(mirrorBin, uint(slots[j])) == index) return true;
    }
    return false;
}
#endif

#ifdef REFLECTOR_LIGHT
// 平らな鏡の経路 (芯) の照度。r.split の受け手で reflectorLightAt が書く (受ける面の照度と、明るさで重みを付けた光の来る向きの和)
vec3 reflectorCoreIrradiance = vec3(0.0);
vec3 reflectorCoreDirection = vec3(0.0);

/*
 * 受ける点 r の反射光の照度。REFLECTOR_STRENGTH 込み。chain: 太陽の鏡の枚数の上限 (2 で REFLECTOR_REREFLECT の鏡 2 枚の経路も)
 * 体積の端は面を引けないので弱める
 *
 * 経路 (1 つのループで面探し・縁と模様・遮蔽のトレースを 1 か所ずつにする。太陽とブロックライトで別に書くと本文が倍になり、
 * 極限で deferred10 が NVIDIA の最適化の打ち切りを越えた):
 * - 0-4 太陽・月の鏡 1 枚。面の外向きの法線 n ごとに、光の向き L を面で鏡映した向き dir (受ける点から面へ向かう向き) へ軸方向の面を辿る
 * - 5 (chain が 2 の時、REFLECTOR_REREFLECT) 鏡 2 枚。光は鏡 2 で L1 = L を鏡 2 で鏡映した向きになり、鏡 1 で dir になる。
 *   太陽は向きだけの光なので、鏡 2 の位置を知らなくても向きが決まり、受ける点 -> 鏡 1 (向き dir)、鏡 1 -> 鏡 2 (向き L1) と同じ面探しを区間ごとに回す。
 *   縦の面・上面・下面のうち、向きの上で届く重みの最も大きい組だけを求める。直交する組は 6 で順を入れ替えた組も求める
 *   (乱数で選んで組の数を掛けると、2 枚目の鏡がある組を選んだ画素だけが明るい点になる。弱い組は捨てる)
 * - その後 ブロックライト。ビンの明るい REFLECTOR_BLOCKLIGHT_COUNT 個の光源 j と面の向き ±x ±z ±y の組 (j x 6 + k)。面の位置で光源を鏡映した点が鏡像。
 *   上面・下面も鏡になる (設置光源の上下の面を外していたので、反射体の上や下に置いた光源の反射が出なかった)。
 *   光源が受信点と同じ側にある面だけが鏡になるので、面は受信点と光源の両方より先 (反射体の側) に置く。
 *   片面の光源 (点灯したかまど) は、光が当たる鏡の面の点 (反射点) が口の前にある時だけ光る (lightEmissionGate)。
 *   鏡 2 枚の経路は持たない (鏡像の点が 2 枚の面の位置で決まり、面の組ごとに探すと光源 x 面 x 面の探しになる)
 * - REFLECTOR_CAUSTIC (リアルな模様) の金属・鉱物の太陽の光と、鏡のセルの近くの点光源 (reflectorCausticLamp) は、
 *   光の側から積むコースティクス (lib/surface/reflector_caustic.glsl) が受け持つので、
 *   受ける面・反射体・距離を共有する反射は、コースティクスの重みに応じて平面の割合を下げる。受ける点の側から傾いた面を選ぶと到達する経路を偶然でしか引けず、
 *   網目にならないか点のノイズになった
 */
vec3 reflectorLightAt(ReflectorReceiver r, int chain) {
    reflectorCoreIrradiance = vec3(0.0);
    reflectorCoreDirection = vec3(0.0);
    float fade = voxelEdgeFade(r.xVox, REFLECTOR_VOLUME_FADE);
    if (fade <= 0.0) return vec3(0.0);
    // 近くに反射体が無い点 (floodfill が作るビンごとの印) は面を探さない
    if (!reflectorNear(r.xVox)) return vec3(0.0);
    int sunPaths = 0;
    vec3 sunDir = vec3(0.0, 1.0, 0.0);
    vec3 sunIrr = vec3(0.0);
    int chainFace1 = -1;
    int chainFace2 = -1;
    float chainW = 0.0;
#if defined REFLECTOR_SUN && defined HAS_SUN_SHADOWS && !defined OFFSCREEN_GI_UPDATE
    LightSample sun = getCelestialLight();
    sunDir = sun.direction;
    sunIrr = sun.irradiance * REFLECTOR_SUN_STRENGTH;
    if (maxOf(sunIrr) > 0.0) {
        sunPaths = 5;
    #ifdef REFLECTOR_SUN_CHAIN_PATHS
        if (chain > 1) {
            bool swapped;
            chainW = reflectorBestChain(r, sunDir, chainFace1, chainFace2, swapped);
            if (chainW > 0.0) sunPaths = swapped ? 7 : 6;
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
    uint count = REFLECTOR_BLOCKLIGHT_STRENGTH > 0.0
        ? min(lightBinCount(bin), uint(r.pick < 0.0 ? REFLECTOR_BLOCKLIGHT_CANDIDATES : REFLECTOR_BLOCKLIGHT_COUNT)) : 0u;
    int topIdx[REFLECTOR_BLOCKLIGHT_COUNT];
    float topW[REFLECTOR_BLOCKLIGHT_COUNT];
    for (int j = 0; j < REFLECTOR_BLOCKLIGHT_COUNT; j++) { topIdx[j] = -1; topW[j] = 0.0; }
    // 手持ち光源はビンに入らないので、両手をビンの候補の後ろに同じ重みで並べる (1 つのループで本文を 1 つにする)
#ifdef OFFSCREEN_GI_UPDATE
    const uint hands = 0u;
#else
    uint hands = REFLECTOR_BLOCKLIGHT_STRENGTH > 0.0 && reflectorHandsLit() ? uint(REFLECTOR_HANDS) : 0u;
#endif
    for (uint k = 0u; k < count + hands; k++) {
        int ci = k < count ? int(k) : REFLECTOR_HAND_SLOT + int(k - count);
        LightInstance L = reflectorCandidate(bin, ci);
        // 経路を標本化するときも、太陽・月との比に倍率を反映する
        float w = luminance(L.colorSize.rgb) * REFLECTOR_BLOCKLIGHT_STRENGTH * lightFalloff(distance(L.posRadius.xyz, r.xVox), L.posRadius.w);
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
    int paths = sunPaths + found * REFLECTOR_LIGHT_FACES;
    int first = 0;
    int last = paths;
    float pickWeight = 1.0;
    if (r.pick >= 0.0) {
        // 経路を重みで選ぶ (1 回目で合計、2 回目で選ぶ)
        float sunLum = luminance(sunIrr);
        float total = 0.0;
        for (int p = 0; p < paths; p++) {
            float lw = 0.0;
#ifdef REFLECTOR_BLOCKLIGHT
            if (p >= sunPaths) lw = topW[(p - sunPaths) / REFLECTOR_LIGHT_FACES];
#endif
            total += reflectorPathWeight(r, p, sunPaths, sunDir, sunLum, chainW, lw);
        }
        if (total <= 0.0) return vec3(0.0);
        float pickAt = r.pick * total;
        int pickSel = -1;
        float acc = 0.0;
        for (int p = 0; p < paths; p++) {
            float lw = 0.0;
#ifdef REFLECTOR_BLOCKLIGHT
            if (p >= sunPaths) lw = topW[(p - sunPaths) / REFLECTOR_LIGHT_FACES];
#endif
            float w = reflectorPathWeight(r, p, sunPaths, sunDir, sunLum, chainW, lw);
            if (w <= 0.0) continue;
            if (pickSel < 0 && acc + w >= pickAt) {
                pickSel = p;
                pickWeight = total / w;
            }
            acc += w;
        }
        first = max(pickSel, 0);
        last = pickSel >= 0 ? pickSel + 1 : 0;
    }
    vec3 sum = vec3(0.0);
    for (int p = first; p < last; p++) {
        bool directional = p < sunPaths;
        // 区間ごとの線: 太陽は向き (target) と面の軸 (axis)・反射体の側 (side)、ブロックライトは光源の位置
        vec3 target = sunDir;
        int axis = 0;
        float side = 1.0;
        float cosIn = 1.0;
        vec3 e = vec3(pickWeight);
        // 受ける点の cos (粒は位相関数)。反射・透過で減った光と、受ける面の向きによる減り方を分けて持つ
        float recv = 1.0;
        // 鏡 2 枚の経路の 2 区間目
        vec3 L1 = sunDir;
        int axis2 = 0;
        float side2 = 1.0;
        float cos2 = 1.0;
        int segments = 1;
        // 鏡の法線 (reflectorLineEnd)
        vec3 hn = vec3(0.0);
        LightInstance L;
        L.posRadius = vec4(0.0);
        L.colorSize = vec4(0.0);
        bool handPath = false;
        int lampSlot = -1;
        // 鏡 1 の面の外向きの法線
        vec3 n1 = vec3(0.0);
        if (directional) {
            int f1 = p;
            int f2 = -1;
            if (p >= 5) {
#ifdef REFLECTOR_SUN_CHAIN_PATHS
                // 6 は 5 の組の順を入れ替えた経路
                f1 = p == 5 ? chainFace1 : chainFace2;
                f2 = p == 5 ? chainFace2 : chainFace1;
#endif
            }
            if (f2 >= 0) {
                vec3 n2 = reflectorFaceNormal(f2);
                cos2 = dot(n2, sunDir);
                L1 = sunDir - 2.0 * cos2 * n2;
                axis2 = reflectorFaceAxis(f2);
                side2 = -n2[axis2];
                segments = 2;
            }
            axis = reflectorFaceAxis(f1);
            n1 = reflectorFaceNormal(f1);
            side = -n1[axis];
        } else {
#ifdef REFLECTOR_BLOCKLIGHT
            int c = p - sunPaths;
            lampSlot = topIdx[c / REFLECTOR_LIGHT_FACES];
            L = reflectorCandidate(bin, lampSlot);
            handPath = lampSlot >= REFLECTOR_HAND_SLOT;
            target = L.posRadius.xyz;
            axis = reflectorLightPathAxis(c);
            side = reflectorLightPathSide(c);
            n1[axis] = -side;
            // 2 区間目は鏡の点から光源までの遮蔽 (面探しなし)
            segments = 2;
#endif
        }
        hn = n1;
        if (directional) {
            cosIn = dot(hn, L1);
            if (cosIn <= REFLECTOR_MIN_COS) continue;
            target = L1 - 2.0 * cosIn * hn;
            // 受ける点から面へ向かう線が反射体の側へ進まなければ届かない
            if (target[axis] * side <= 1e-3) continue;
            recv = r.volume ? reflectorPhase(r, target) : dot(r.N, target);
            if (!r.volume && recv <= REFLECTOR_MIN_COS) continue;
        } else {
            // 受ける面が鏡の側へ真後ろを向く (壁の裏の鏡) と、鏡像は面の裏にあって照らさない
            if (r.N[axis] * side < -0.99) continue;
        }
        vec3 from = r.xVox;
        float pathLen = 0.0;
        ReflectorHit h;
        vec3 toLightDir = vec3(0.0, 1.0, 0.0);
        // 受ける点から見た光の来る向き (鏡 1 の点の向き)
        vec3 recvDir = vec3(0.0, 1.0, 0.0);
        bool ok = true;
#if defined REFLECTOR_CAUSTIC && !defined REFLECTOR_LIGHT_LITE
        bool forwardReceiver = r.causticReceiver;
#endif
        for (int s = 0; s < segments; s++) {
            bool find = directional || s == 0;
            vec3 to = target;
            vec3 n = vec3(0.0);
            float traceOffset = REFLECTOR_FACE_OFFSET;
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
                    /*
                     * 鏡像は面の軸だけが折り返るので、受ける点から鏡像までの距離は 横の差 と 軸の差 (gap + 面までの 2 倍) で決まる。
                     * 届く距離の内に鏡像が入る面だけを辿る (面の向きを 6 つにした分、届かない面の読みを減らす)
                     */
                    vec3 d = target - from;
                    float gap = abs(d[axis]);
                    float reach = sqrt(max(sqr(L.posRadius.w) - (dot(d, d) - gap * gap), 0.0));
                    float room = (reach - gap) * 0.5 - (start - near) * side;
                    steps = min(int(floor(room)) + 1, REFLECTOR_BLOCKLIGHT_PLANES);
                }
                // 2 区間目 (鏡 2 枚の経路の鏡 2) は平らな鏡
                if (!reflectorWalk(from, target, directional, axis, side, start, steps, s == 0 ? hn : vec3(0.0), h)) { ok = false; break; }
                n[axis] = -side;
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
                    toLightDir = L1;
                } else {
                    vec3 lp = L.posRadius.xyz;
                    float plane = h.q[axis];
                    vec3 toImage = reflectorLineEnd(from, lp, false, axis, plane, hn) - from;
                    float dist = length(toImage);
                    if (dist >= L.posRadius.w) { ok = false; break; }
                    toFace = toImage / dist;
                    toLightDir = normalize(lp - h.q);
                    recv = r.volume ? reflectorPhase(r, toFace) : sphereLightNdotL(r.N, toFace, dist, lightSourceSize(L));
                    cosI = dot(n, toLightDir);
                    if (recv <= 0.0 || cosI <= REFLECTOR_MIN_COS) { ok = false; break; }
                    // 点光源から面までの距離 D と面から受ける点までの距離 d1 では、光源の広がりの分だけ集光の効きが d1 D / (d1 + D) になる
                    float d1 = length(h.q - from);
                    edge = dist * reflectorSpread(h.kind);
                    focus = d1 * (dist - d1) / dist;
                    path = d1;
                    lightSpread = 0.0;
                     e *= L.colorSize.rgb * (lightFalloff(dist, L.posRadius.w) * lightEmissionGate(L, h.q) * REFLECTOR_BLOCKLIGHT_STRENGTH);
                }
#if defined REFLECTOR_CAUSTIC && !defined REFLECTOR_LIGHT_LITE
                bool forwardOwned = false;
    #ifdef REFLECTOR_CAUSTIC_SUN
                if (directional && segments == 2 && s == 0) {
                    // forward の再反射は、着地レイが当たる金属・鉱物の面を受け持つ
                    // 部分形状と発光ブロックは着地タイルを持たないので、鏡像側で辿る
                    forwardReceiver = forwardReceiver && (h.kind == REFLECTOR_KIND_METAL || h.kind == REFLECTOR_KIND_GEM || h.kind == REFLECTOR_KIND_GLOSSY)
                        && reflectorShape(h.id) <= REFLECTOR_SHAPE_CUTOUT && h.id < BLOCK_LIGHT_BASE;
                }
                forwardOwned = directional && s == segments - 1;
    #endif
                if (forwardReceiver && reflectorCausticTarget(h.kind, h.id)) {
    #ifdef REFLECTOR_CAUSTIC_LAMPS
                    // 点光源は光子の側が選んだ光源 (鏡のセルのビンの先頭と手持ち) だけ。ほかの光源の鏡像は平面のまま
                    if (!directional) forwardOwned = reflectorCausticLamp(h.cell, bin, lampSlot);
    #endif
                    if (forwardOwned) {
                        float forward = reflectorCausticActiveWeight(h.cell) * reflectorCausticPathWeight(path);
                        if (forward >= 1.0) { ok = false; break; }
                        e *= 1.0 - forward;
                    }
                }
#endif
                vec3 refl = reflectorFootprint(h, axis, n[axis], edge, focus, path, lightSpread, cosI);
                if (maxOf(refl) <= 0.0) { ok = false; break; }
                e *= refl;
#if defined REFLECTOR_SUN && defined HAS_SUN_SHADOWS
                if (directional && s == segments - 1) {
                    // 最後の鏡の面の太陽の可視率。影の中の鏡は遮りのトレースの前に捨てる (夜の屋内・洞窟では月の経路を辿り切ってから 0 になっていた)
                    vec3 qPlayer = voxelToPlayer(h.q);
                    e *= sunIrr * (reflectorSunVisibility(qPlayer, n, true) * getCloudShadow(qPlayer));
                    if (maxOf(e) <= 0.0) { ok = false; break; }
                }
#endif
                int shape = reflectorShape(h.id);
                traceOffset = reflectorFaceTraceOffset(shape, axis);
                to = h.q + (h.kind == REFLECTOR_KIND_PANE || shape >= REFLECTOR_SHAPE_PANEL ? n : -toFace) * traceOffset;
#ifdef TRACE_REFLECTOR_GLASS_EDGE
                // 面の縁で終点が隣のガラスに入ると、遮蔽から除く終点セルとして厚み全体を飛ばしてしまう
                ivec3 endCell = ivec3(floor(to));
                if (h.kind != REFLECTOR_KIND_PANE && endCell != h.cell + ivec3(n)
                    && isGlassOrIceCube(reflectorBlockId(endCell))) { ok = false; break; }
#endif
                if (s == 0) recvDir = toFace;
            }
            /*
             * 細かい窓の中だけで辿る (受ける点と鏡の点は窓の中。窓の外の光源への区間は、窓を出た先を遮りなしとみなす)。
             * 窓の外の分岐を持つ traceVisibility はリンクが伸びる (GTX 1070、重い設定で deferred10 の反射光の分の約 2 割)
             */
            float skipEnd = 0.0;
            uint flags = find ? reflectorTraceFlags() : reflectorLampTraceFlags(L, handPath, skipEnd);
#ifdef TRACE_REFLECTOR_GLASS_EDGE
            flags |= TRACE_GLASS_EDGE;
#endif
            vec3 vis = traceVisibilityNear(from, to, flags, 0.5, s == 0 ? r.skipStart : 0.0, skipEnd);
            if (maxOf(vis) <= 0.0) { ok = false; break; }
            e *= vis;
            // 次の区間: 鏡の面から浮かせた点から、太陽は鏡 2 へ (向き L1)、ブロックライトは光源へ
            from = h.q + n * traceOffset;
            target = directional ? L1 : target;
            axis = axis2;
            side = side2;
            cosIn = cos2;
        }
        if (!ok) continue;
        if (r.split) {
            // 両側からかすめる光の代表方向に cos を掛けると、横の成分が打ち消されて真上からの強い光になり、方向の量子化で筋が出る
            vec3 received = e * recv;
            reflectorCoreIrradiance += received;
            reflectorCoreDirection += recvDir * luminance(received);
        } else {
            sum += e * recv;
        }
    }
    float gain = fade * REFLECTOR_STRENGTH;
    reflectorCoreIrradiance *= gain;
    return sum * gain;
}
#endif

#endif
