/*
 * 反射体の種類と「近くに反射体がある」の印 (REFLECTOR_LIGHT、light モジュール)
 * 印はボクセルの窓の 8 ブロック格子 (floodfill の作業グループ) のビンごとの 1 bit (lightBins.reflectorNearBits)。毎フレーム作り直すのでワールドにそろえない。floodfill (program/light/floodfill.csh) が、反射体のあるビンから
 * REFLECTOR_NEAR_RADIUS ビンの範囲に付け、反射光を受ける点 (lib/surface/reflector_light.glsl) は自分のビンの bit だけを見て、0 なら面を探さない
 * 反射体の無い所 (平地・洞窟) で、受ける点ごとに太陽の 5 面・ブロックライトの鏡像の面を最大 REFLECTOR_DISTANCE 枚引いていた分を外す
 * 2 組目 (REFLECTOR_NEAR_SET 語の後ろ) は光子のタイルを補間できるビンの印。タイルを書いた所だけ印を付け、光路が長くても空の面を探さない
 * 3 組目 (2 x REFLECTOR_NEAR_SET 語の後ろ) は反射体のあるビンそのもの。floodfill が 1 組目を付けるのをビンごとに 1 回にするだけ
 * 4 組目はガラスの光子タイルの補間範囲 (GLASS_CAUSTIC、無効時は予約枠)
 * frame_begin.csh が毎フレーム 0 に戻す
 */
#ifndef LIGHT_REFLECTOR_NEAR_GLSL
#define LIGHT_REFLECTOR_NEAR_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/glass_sprite.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/reflector_ids.glsl"

#if defined REFLECTOR_LIGHT || defined GLASS_CAUSTIC
// 形の印の bit 0 はガラス板。立っていないときは従来の板の面探しも省く
const uint REFLECTOR_FRAME_HAS_PANE = 1u;
const uint REFLECTOR_FRAME_HAS_BARS = 1u << 1u;
const uint REFLECTOR_FRAME_PLATE_UP = 1u << 2u;
const uint REFLECTOR_FRAME_PLATE_DOWN = 1u << 3u;
const int REFLECTOR_FRAME_PANEL_SHIFT = 4;

uint reflectorFrameShape(int kind, int id) {
    if (kind == REFLECTOR_KIND_PANE) return REFLECTOR_FRAME_HAS_PANE;
    int shape = reflectorShape(id);
    if (shape == REFLECTOR_SHAPE_BARS) return REFLECTOR_FRAME_HAS_BARS;
    if (shape == REFLECTOR_SHAPE_PLATE) return reflectorPlatePressed(id) ? REFLECTOR_FRAME_PLATE_DOWN : REFLECTOR_FRAME_PLATE_UP;
    if (shape == REFLECTOR_SHAPE_PANEL) {
        // 反射の探索は板の厚みに沿う軸にだけ中間面が要る。復号はレイではなく floodfill のセルで行う
        int base = reflectorPanelBaseId(id);
        int side = base >= BLOCK_PANEL_CLOSED_FIRST ? base - BLOCK_PANEL_CLOSED_FIRST : base - BLOCK_PANEL_OPEN_FIRST;
        int axis = side >= 4 ? 1 : ((side & 1) == 0 ? 2 : 0);
        return 1u << uint(REFLECTOR_FRAME_PANEL_SHIFT + axis);
    }
    return 0u;
}

// ビンの 1 辺 (ブロック)。floodfill の作業グループ (8^3) と同じ
const int REFLECTOR_NEAR_BIN = 8;
// ビンの格子。x の行は 2 語 (64 ビン) まで
const ivec3 REFLECTOR_NEAR_GRID = VOXEL_SIZE / REFLECTOR_NEAR_BIN;
const int REFLECTOR_NEAR_ROW_WORDS = 2;
// ブロックライトの鏡像が届く距離 (受ける点から鏡の面まで。光の届く距離の上限 LIGHT_RANGE_*_MAX の最大と同じ)
const int REFLECTOR_NEAR_LIGHT_REACH = 32;
/*
 * 印を広げる範囲 (ビン)。反射体と受ける点が別のビンでも、軸ごとの差が届く距離以下なら、ビンの差は ceil(距離 / 8) 以下。
 * 照り返しの先 (gi_raw は着色点の印で照り返しごと外す) と光芒の粒の分で 1 ビン足す
 */
const int REFLECTOR_NEAR_REACH = REFLECTOR_DISTANCE > REFLECTOR_NEAR_LIGHT_REACH ? REFLECTOR_DISTANCE : REFLECTOR_NEAR_LIGHT_REACH;
const int REFLECTOR_NEAR_RADIUS = (REFLECTOR_NEAR_REACH + REFLECTOR_NEAR_BIN - 1) / REFLECTOR_NEAR_BIN + 1;
#if defined REFLECTOR_LIGHT && ((REFLECTOR_PATTERN_MODE == 1 && (defined REFLECTOR_GEM_PATTERN || defined REFLECTOR_METAL_PATTERN)) || defined REFLECTOR_GLASS_CAUSTIC)
    // 天体 (太陽・月・End の平行光) と点光源 (設置光源・手持ち光源) の光子。どちらかがあればパスとタイルを使う
    #if defined HAS_SUN_SHADOWS && defined REFLECTOR_SUN
        #define REFLECTOR_CAUSTIC_SUN
    #endif
    #if defined REFLECTOR_BLOCKLIGHT && REFLECTOR_CAUSTIC_LIGHTS > 0
        #define REFLECTOR_CAUSTIC_LAMPS
    #endif
#endif
#if defined REFLECTOR_CAUSTIC_SUN || defined REFLECTOR_CAUSTIC_LAMPS
/*
 * リアルな模様: 金属・鉱物・ガラスの反射光を、面の局所の傾きで光の側から積むコースティクス (lib/surface/reflector_caustic.glsl)。
 * floodfill がカメラから REFLECTOR_CAUSTIC_RANGE ブロック以内の反射体のセルを一覧 (lightBins.causticList) に足す
 */
#define REFLECTOR_CAUSTIC
// カメラと反射体の距離は登録の予算。光路長までこの範囲に縛ると、少数の反射体でも離れた受け面だけ平面になる
const float REFLECTOR_CAUSTIC_DISTANCE = float(REFLECTOR_DISTANCE);
const float REFLECTOR_CAUSTIC_FADE = 4.0;

bool reflectorCausticTarget(int kind, int id) {
#if REFLECTOR_PATTERN_MODE == 1 && defined REFLECTOR_METAL_PATTERN
    if (kind == REFLECTOR_KIND_METAL) return true;
#endif
#if REFLECTOR_PATTERN_MODE == 1 && defined REFLECTOR_GEM_PATTERN
    if (kind == REFLECTOR_KIND_GEM || kind == REFLECTOR_KIND_GLOSSY) return true;
#endif
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (kind == REFLECTOR_KIND_GLASS || kind == REFLECTOR_KIND_PANE) {
        int sprite = glassCausticSpriteIndex(id);
#if TRANSLUCENT_BLOCK_MATERIAL == 2
        if (id == BLOCK_TINTED_GLASS) sprite = glassSpriteIndex(id);
#endif
        if (sprite < 0 || TRANSLUCENT_BLOCK_CAUSTIC_STRENGTH <= 0.0 || REFLECTOR_GLASS_STRENGTH <= 0.0) return false;
#if REFLECTOR_GLASS_CAUSTIC_MODE == 1
        return lightBinsGlass.glassSpriteScale[sprite] != 0u;
#else
        return true;
#endif
    }
#endif
    return false;
}

#endif

float reflectorCausticSourceDistance(ivec3 cell) {
    return maxOf(abs(vec3(cell - VOXEL_HALF) + 0.5 - getCameraFract()));
}

#ifdef REFLECTOR_CAUSTIC
float reflectorCausticSourceWeight(float distance, float cutoff) {
    if (cutoff <= 0.0) return 0.0;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    if (cutoff == float(REFLECTOR_CAUSTIC_RANGE)) return float(distance < cutoff);
#endif
    return 1.0 - smoothstep(max(cutoff - REFLECTOR_CAUSTIC_FADE, 0.0), cutoff, distance);
}

float reflectorCausticActiveWeight(ivec3 cell) {
    float distance = reflectorCausticSourceDistance(cell);
    int slot = REFLECTOR_CAUSTIC_CUTOFF;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    if (distance >= float(REFLECTOR_CAUSTIC_RANGE)) slot = REFLECTOR_CAUSTIC_FAR_CUTOFF;
#endif
    return reflectorCausticSourceWeight(distance, float(lightBins.causticList[slot]));
}

float reflectorCausticPathWeight(float distance) {
    return 1.0 - smoothstep(REFLECTOR_CAUSTIC_DISTANCE - REFLECTOR_CAUSTIC_FADE, REFLECTOR_CAUSTIC_DISTANCE, distance);
}

bool reflectorCausticAvailable() {
    // タイルが足りない場合は同じ面の中で欠けた箇所だけ平面を足さない (REFLECTOR_CAUSTIC_TILES)
    return (lightBins.causticList[REFLECTOR_CAUSTIC_CUTOFF] > 0u
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
        || lightBins.causticList[REFLECTOR_CAUSTIC_FAR_CUTOFF] > uint(REFLECTOR_CAUSTIC_RANGE)
#endif
    ) && lightBins.causticList[REFLECTOR_CAUSTIC_OVERFLOW] == 0u;
}
#endif

#if defined REFLECTOR_CAUSTIC || defined WATER_REFLECT_BUFFER
#define CAUSTIC_TILE_BUFFER
bool causticTilesReadable() {
    // 枠を取らなかったフレームは補間範囲の印が空なので、ここでは平面へ戻す条件だけを見る
#ifdef REFLECTOR_CAUSTIC
    return lightBins.causticList[REFLECTOR_CAUSTIC_OVERFLOW] == 0u;
#else
    return true;
#endif
}
#endif

int reflectorNearWord(ivec3 b) { return (b.z * REFLECTOR_NEAR_GRID.y + b.y) * REFLECTOR_NEAR_ROW_WORDS + (b.x >> 5); }

// 印の組 set (0 = 近くに反射体、1 = 補間できる光子タイル) のセルのビンの bit。体積の外のセルは端のビン
bool reflectorNearBit(ivec3 cell, int set) {
    ivec3 b = clamp(cell / REFLECTOR_NEAR_BIN, ivec3(0), REFLECTOR_NEAR_GRID - 1);
    return ((lightBins.reflectorNearBits[set * REFLECTOR_NEAR_SET + reflectorNearWord(b)] >> uint(b.x & 31)) & 1u) != 0u;
}

// 受ける点 (ボクセル空間) のビンの近くに反射体があるか
bool reflectorNear(vec3 xVox) { return reflectorNearBit(ivec3(floor(xVox)), 0); }

// セルのビンに光子タイルの補間範囲がかかるか
bool reflectorCausticTileNear(ivec3 cell) { return reflectorNearBit(cell, 1); }
#endif

#endif
