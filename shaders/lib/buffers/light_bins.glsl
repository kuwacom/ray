/*
 * SSBO binding 3: ワールド空間のライトビン (light, deferred_a.csh が書く) とエンティティ光源の蓄積表
 * ビン = LIGHT_BIN_SIZE^3 ブロック。index = x + y*GRID.x + z*GRID.x*GRID.y
 * 確保: 最大設定のコースティクスを含めた大きさは shaders.properties の bufferObject.3
 * 既定は readonly。書くプログラム (setup・begin・deferred (反射体の印)・deferred_a、蓄積表に足す shadow_entities / shadow_block) は
 * include の前に SSBO_LIGHT_BINS_WRITE を定義する。gbuffers_entities / gbuffers_entities_translucent はここで定義する
 * 設定で変わる大きさ (LIGHT_BIN_CAPACITY, LIGHT_BIN_GRID, LIGHT_BIN_KEYS_ALLOC) は lib/light/light_bins.glsl
 */
#ifndef BUFFERS_LIGHT_BINS_GLSL
#define BUFFERS_LIGHT_BINS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"

// 同じプログラムの頂点とフラグメントで readonly が食い違うと AMD はリンクで落とす (NVIDIA は通す) ので、
// 頂点側が書くプログラムはフラグメント側も同じ宣言にする。段ごとに定義せずここで 1 か所にそろえる
#if (defined GBUF_ENTITIES || defined GBUF_ENTITIES_TRANSLUCENT) && !defined SSBO_LIGHT_BINS_WRITE
    #define SSBO_LIGHT_BINS_WRITE
#endif

#ifdef SSBO_LIGHT_BINS_WRITE
    #define SSBO_LIGHT_BINS_ACCESS
#else
    #define SSBO_LIGHT_BINS_ACCESS readonly
#endif

const int LIGHT_BIN_SIZE = 8;       // ライトビン 1 辺のブロック数
const int LIGHT_BINS_ALLOC = 40960;    // 最大体積 (384x128x384) のワールド格子のビン数 49x17x49 を 256 の倍数に。確保量はこれで固定

// エンティティ光源の蓄積表 (lib/light/entity_light.glsl)
const int ENTITY_ACC_SIZE = 4096;      // エントリ数 (2 のべき乗)
const int ENTITY_ACC_STRIDE = 8;       // 1 エントリの uint 数: key, count, sumX, sumY, sumZ, 予備 x3
const int ENTITY_ACC_UINTS = ENTITY_ACC_SIZE * ENTITY_ACC_STRIDE;
// 近くに反射体があるビンの印の語数 (lib/light/reflector_near.glsl。最大の格子 32x32 の行 x 2 語 = 2048 語の 4 組)
const int REFLECTOR_NEAR_SET = 2048;
const int REFLECTOR_NEAR_ALLOC = 4 * REFLECTOR_NEAR_SET;
/*
 * 金属・鉱物の反射光のコースティクス (lib/surface/reflector_caustic.glsl)。近い順に範囲を選べるよう、距離帯ごとに反射体の一覧を持つ
 * タイルは受ける面 (セルと面) ごとのハッシュの枠で、見出し 8 語 + 細かい段 16x16 x RGB + 粗い段 4x4 x RGB
 * 16 より細かい段は別の固定容量のページに積むので、全タイルを解像度の二乗で確保しない
 */
const int REFLECTOR_CAUSTIC_COUNT = 0;
const int REFLECTOR_CAUSTIC_OVERFLOW = 1;
const int REFLECTOR_CAUSTIC_CUTOFF = 2;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
const int REFLECTOR_CAUSTIC_FAR_COUNT = 3;
const int REFLECTOR_CAUSTIC_FAR_CUTOFF = 4;
const int REFLECTOR_CAUSTIC_RING_START = 5;
const int REFLECTOR_CAUSTIC_RANGE_END = REFLECTOR_CAUSTIC_LOD_DISTANCE;
#else
const int REFLECTOR_CAUSTIC_RING_START = 3;
const int REFLECTOR_CAUSTIC_RANGE_END = REFLECTOR_CAUSTIC_RANGE;
#endif
const int REFLECTOR_CAUSTIC_LIST_START = REFLECTOR_CAUSTIC_RING_START + REFLECTOR_CAUSTIC_RANGE_END;
const int REFLECTOR_CAUSTIC_LIST_ALLOC = REFLECTOR_CAUSTIC_LIST_START + REFLECTOR_CAUSTIC_RANGE_END * REFLECTOR_CAUSTIC_CELLS;
const int REFLECTOR_CAUSTIC_SLOTS = REFLECTOR_CAUSTIC_TILES;
const int REFLECTOR_CAUSTIC_STRIDE = 8 + 256 * 3 + 16 * 3;
const int REFLECTOR_CAUSTIC_DENSE_UINTS = REFLECTOR_CAUSTIC_SLOTS * REFLECTOR_CAUSTIC_STRIDE;
#if defined REFLECTOR_LIGHT && REFLECTOR_GLASS_CAUSTIC_MODE != 0
#define REFLECTOR_GLASS_CAUSTIC
#endif
#if defined PUDDLE_CAUSTICS && defined RAIN_PUDDLES && defined HAS_SKY && defined WATER_WAVES && defined REFLECTOR_LIGHT
#if defined REFLECTOR_SUN && defined HAS_SUN_SHADOWS
#define PUDDLE_REFLECT_SUN
#endif
#if defined REFLECTOR_BLOCKLIGHT && REFLECTOR_CAUSTIC_LIGHTS > 0
#define PUDDLE_REFLECT_LAMPS
#endif
#if defined PUDDLE_REFLECT_SUN || defined PUDDLE_REFLECT_LAMPS
#define PUDDLE_REFLECT
#endif
#endif
#ifdef WATER_REFLECT_LIGHT
#if defined REFLECTOR_SUN && defined HAS_SUN_SHADOWS
#define WATER_REFLECT_SUN
#endif
#if defined REFLECTOR_BLOCKLIGHT && REFLECTOR_CAUSTIC_LIGHTS > 0
#define WATER_REFLECT_LAMPS
#endif
#endif
#if defined WATER_REFLECT_SUN || defined WATER_REFLECT_LAMPS || defined WATER_TRANSMIT_LAMPS
#define WATER_REFLECT
#endif
#if defined WATER_REFLECT || defined PUDDLE_REFLECT
#define WATER_REFLECT_BUFFER
const int WATER_REFLECT_COUNT = 0;
const int WATER_REFLECT_CLAIMS = 1;
const int WATER_REFLECT_OVERFLOW = 2;
const int WATER_REFLECT_EXTRA_COUNT = 3;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
const int WATER_REFLECT_FAR_COUNT = 4;
const int WATER_REFLECT_RING_START = 5;
const int WATER_REFLECT_RANGE_END = REFLECTOR_CAUSTIC_LOD_DISTANCE;
#else
const int WATER_REFLECT_RING_START = 4;
const int WATER_REFLECT_RANGE_END = WATER_REFLECT_RANGE;
#endif
const int WATER_REFLECT_EXTRA_RING_START = WATER_REFLECT_RING_START + WATER_REFLECT_RANGE_END;
const int WATER_REFLECT_LIST_START = WATER_REFLECT_EXTRA_RING_START + WATER_REFLECT_RANGE_END;
const int WATER_REFLECT_MASK_START = WATER_REFLECT_LIST_START + WATER_REFLECT_RANGE_END * WATER_REFLECT_CELLS;
// 8³ ブロックを 1 ビットで記録する。最大の 384×128×384 の窓で 1152 語
const int WATER_REFLECT_MASK_WORDS = 1152;
const int WATER_REFLECT_LIST_ALLOC = WATER_REFLECT_MASK_START + WATER_REFLECT_MASK_WORDS;
#ifdef WATER_TRANSMIT_LAMPS
const int WATER_TRANSMIT_COUNT = 0;
const int WATER_TRANSMIT_RING_START = 1;
const int WATER_TRANSMIT_LIST_START = WATER_TRANSMIT_RING_START + WATER_REFLECT_RANGE;
const int WATER_TRANSMIT_LIST_ALLOC = WATER_TRANSMIT_LIST_START + WATER_REFLECT_RANGE * WATER_REFLECT_CELLS * 2;
#endif
#endif
#if defined REFLECTOR_LIGHT && (REFLECTOR_PATTERN_MODE == 1 || defined REFLECTOR_GLASS_CAUSTIC || defined WATER_REFLECT_BUFFER)
#define REFLECTOR_CAUSTIC_PAGES
const int REFLECTOR_CAUSTIC_PAGE_SIDE = 16;
const int REFLECTOR_CAUSTIC_PAGE_WORDS = REFLECTOR_CAUSTIC_PAGE_SIDE * REFLECTOR_CAUSTIC_PAGE_SIDE * 3;
const int REFLECTOR_CAUSTIC_PAGE_COUNT = 4096;
const int REFLECTOR_CAUSTIC_PAGE_KEYS = REFLECTOR_CAUSTIC_DENSE_UINTS;
const int REFLECTOR_CAUSTIC_PAGE_DATA = REFLECTOR_CAUSTIC_PAGE_KEYS + REFLECTOR_CAUSTIC_PAGE_COUNT;
const int REFLECTOR_CAUSTIC_UINTS = REFLECTOR_CAUSTIC_PAGE_DATA + REFLECTOR_CAUSTIC_PAGE_COUNT * REFLECTOR_CAUSTIC_PAGE_WORDS;
#else
const int REFLECTOR_CAUSTIC_UINTS = REFLECTOR_CAUSTIC_DENSE_UINTS;
#endif

#if !defined RAY_GLASS_CAUSTIC_ALL_MIRROR && (defined TRANSLUCENT_BLOCK_CAUSTIC_CLEAR || defined GLASS_CAUSTIC_STAINED) && ((defined HAS_SUN_SHADOWS && (TRANSLUCENT_BLOCK_REFRACTION_MODE > 0 || TRANSLUCENT_BLOCK_CAUSTIC_MODE != 0)) || (REFLECTOR_CAUSTIC_LIGHTS > 0 && TRANSLUCENT_BLOCK_CAUSTIC_MODE != 0))
#define GLASS_CAUSTIC
#ifdef HAS_SUN_SHADOWS
#define GLASS_CAUSTIC_SUN
#endif
#if REFLECTOR_CAUSTIC_LIGHTS > 0 && TRANSLUCENT_BLOCK_CAUSTIC_MODE != 0
#define GLASS_CAUSTIC_LAMPS
#endif
#endif
#if defined GLASS_CAUSTIC || defined WATER_TRANSMIT_LAMPS
#define CAUSTIC_TRANSMISSION
const int GLASS_CAUSTIC_LIST_BASE = REFLECTOR_CAUSTIC_LIST_ALLOC;
const int GLASS_CAUSTIC_COUNT = GLASS_CAUSTIC_LIST_BASE;
const int GLASS_CAUSTIC_OVERFLOW = GLASS_CAUSTIC_LIST_BASE + 1;
const int GLASS_CAUSTIC_RING_START = GLASS_CAUSTIC_LIST_BASE + 2;
#ifdef GLASS_CAUSTIC
const int GLASS_CAUSTIC_CELLS = 64;
const int GLASS_CAUSTIC_RANGE = 16;
const int GLASS_CAUSTIC_LIST_START = GLASS_CAUSTIC_RING_START + GLASS_CAUSTIC_RANGE;
const int GLASS_CAUSTIC_LIST_ALLOC = GLASS_CAUSTIC_LIST_START + GLASS_CAUSTIC_RANGE * GLASS_CAUSTIC_CELLS;
#else
const int GLASS_CAUSTIC_LIST_START = GLASS_CAUSTIC_RING_START;
const int GLASS_CAUSTIC_LIST_ALLOC = GLASS_CAUSTIC_LIST_START;
#endif
const int GLASS_CAUSTIC_COARSE = 16 * 16 * 3;
const int GLASS_CAUSTIC_RGB_WORDS = GLASS_CAUSTIC_COARSE + 4 * 4 * 3;
#if defined GLASS_CAUSTIC_LAMPS || defined WATER_TRANSMIT_LAMPS
#define CAUSTIC_TRANSMISSION_LAMPS
// 向きの違う点光源は別の受け面にも着地するため、天体光だけの場合より枠を広く取る
const int GLASS_CAUSTIC_SLOTS = 1024;
// 同じ受け面のキーを共有し、天体の可視率と点光源の面照度は別の RGB に積む
#ifdef GLASS_CAUSTIC
const int GLASS_CAUSTIC_STRIDE = 2 * GLASS_CAUSTIC_RGB_WORDS;
#else
const int GLASS_CAUSTIC_STRIDE = GLASS_CAUSTIC_RGB_WORDS;
#endif
#else
const int GLASS_CAUSTIC_SLOTS = 256;
const int GLASS_CAUSTIC_STRIDE = GLASS_CAUSTIC_RGB_WORDS;
#endif
// 大きな RGB タイルをまたいで探索せず、キーだけを連続して読む
const int GLASS_CAUSTIC_KEYS = REFLECTOR_CAUSTIC_UINTS;
const int GLASS_CAUSTIC_DATA = GLASS_CAUSTIC_KEYS + GLASS_CAUSTIC_SLOTS;
const int GLASS_CAUSTIC_UINTS = GLASS_CAUSTIC_SLOTS * (1 + GLASS_CAUSTIC_STRIDE);
const int GLASS_CAUSTIC_NEAR_SET = 3;
#endif
#if TRANSLUCENT_BLOCK_MATERIAL == 2 || (defined GLASS_CAUSTIC && TRANSLUCENT_BLOCK_CAUSTIC_MODE == 1) || (defined REFLECTOR_GLASS_CAUSTIC && REFLECTOR_GLASS_CAUSTIC_MODE == 1)
#define GLASS_CAUSTIC_SPRITE
const int GLASS_SPRITE_SIDE = 16;
const int GLASS_SPRITE_AREA = GLASS_SPRITE_SIDE * GLASS_SPRITE_SIDE;
const int GLASS_CAUSTIC_SPRITE_TYPES = 17;
#if TRANSLUCENT_BLOCK_MATERIAL == 2
const int GLASS_SPRITE_TYPES = GLASS_CAUSTIC_SPRITE_TYPES + 4;
const uint GLASS_SPRITE_PENDING = 1u;
const uint GLASS_SPRITE_READY = 2u;
#else
const int GLASS_SPRITE_TYPES = GLASS_CAUSTIC_SPRITE_TYPES;
#endif
#endif

#ifdef WATER_LIGHT_COLUMNS
const int WATER_COLUMN_SIDE = 2 * WATER_LIGHT_REFRACTION_RANGE;
const int WATER_COLUMN_COUNT = WATER_COLUMN_SIDE * WATER_COLUMN_SIDE;
#endif

#if defined SSBO_LIGHT_BINS_BOUNCE_TILES && defined REFLECTOR_LIGHT && defined REFLECTOR_BOUNCE && REFLECTOR_BOUNCES > 0
#define SSBO_LIGHT_BINS_TILES
#endif

/*
 * causticTiles (TILES 1024 で約 400 万要素) は、タイルを読み書きするプログラム (SSBO_LIGHT_BINS_TILES を定義) だけが、同じ binding の別のブロックの大きさなしの配列として宣言する
 * NVIDIA のリンクは使わない固定長の配列も要素数に比例して時間がかかり、読むプログラムでは固定長の配列の読みがさらに重いため。後ろのメンバーは layout(offset) で同じ番地に置く
 */
#ifdef CAUSTIC_TRANSMISSION
const int LIGHT_BINS_SPRITE_OFFSET = 4 * (LIGHT_BINS_ALLOC + ENTITY_ACC_UINTS + REFLECTOR_NEAR_ALLOC + GLASS_CAUSTIC_LIST_ALLOC + REFLECTOR_CAUSTIC_UINTS + GLASS_CAUSTIC_UINTS);
#else
const int LIGHT_BINS_SPRITE_OFFSET = 4 * (LIGHT_BINS_ALLOC + ENTITY_ACC_UINTS + REFLECTOR_NEAR_ALLOC + REFLECTOR_CAUSTIC_LIST_ALLOC + REFLECTOR_CAUSTIC_UINTS);
#endif
#ifdef GLASS_CAUSTIC_SPRITE
const int LIGHT_BINS_WATER_REFLECT_OFFSET = LIGHT_BINS_SPRITE_OFFSET + 4 * (GLASS_SPRITE_TYPES + GLASS_SPRITE_AREA * GLASS_SPRITE_TYPES);
#else
const int LIGHT_BINS_WATER_REFLECT_OFFSET = LIGHT_BINS_SPRITE_OFFSET;
#endif
#ifdef WATER_REFLECT_BUFFER
const int LIGHT_BINS_WATER_TRANSMIT_OFFSET = LIGHT_BINS_WATER_REFLECT_OFFSET + 4 * WATER_REFLECT_LIST_ALLOC;
#else
const int LIGHT_BINS_WATER_TRANSMIT_OFFSET = LIGHT_BINS_WATER_REFLECT_OFFSET;
#endif
#ifdef WATER_TRANSMIT_LAMPS
const int LIGHT_BINS_COLUMNS_OFFSET = LIGHT_BINS_WATER_TRANSMIT_OFFSET + 4 * WATER_TRANSMIT_LIST_ALLOC;
#else
const int LIGHT_BINS_COLUMNS_OFFSET = LIGHT_BINS_WATER_TRANSMIT_OFFSET;
#endif
#ifdef WATER_LIGHT_COLUMNS
const int LIGHT_BINS_LIGHTS_OFFSET = LIGHT_BINS_COLUMNS_OFFSET + 4 * (2 + 4 * WATER_COLUMN_COUNT);
#else
const int LIGHT_BINS_LIGHTS_OFFSET = LIGHT_BINS_COLUMNS_OFFSET;
#endif

layout(std430, binding = 3) SSBO_LIGHT_BINS_ACCESS buffer LightBinsBuffer {
    uint binCount[LIGHT_BINS_ALLOC]; // 登録しようとした数 (容量超過を含む)
    // エンティティ光源の蓄積表。begin でクリア -> shadow / gbuffers で蓄積 -> deferred で読む
    uint entityAcc[ENTITY_ACC_UINTS];
    // 近くに反射体があるビンの印 (REFLECTOR_LIGHT)。begin で 0 -> deferred (floodfill) が付ける -> 反射光を受ける点が読む
    uint reflectorNearBits[REFLECTOR_NEAR_ALLOC];
    // 反射体のコースティクスの一覧とタイル (REFLECTOR_LIGHT)。begin で見出しとタイルをクリア -> deferred が一覧 -> deferred_c / deferred9_a が積む -> deferred30 などが読む
#if defined CAUSTIC_TRANSMISSION && (defined SSBO_LIGHT_BINS_TILES || DEBUG_VIEW == 15)
    // 透過の一覧を使わないパスでは長い固定長配列をリンクせず、後続のメンバーの番地だけをそろえる
    uint causticList[GLASS_CAUSTIC_LIST_ALLOC];
#else
    uint causticList[REFLECTOR_CAUSTIC_LIST_ALLOC];
#endif
#ifdef WATER_REFLECT_BUFFER
    layout(offset = LIGHT_BINS_WATER_REFLECT_OFFSET) uint waterReflectList[WATER_REFLECT_LIST_ALLOC];
#endif
#ifdef WATER_TRANSMIT_LAMPS
    layout(offset = LIGHT_BINS_WATER_TRANSMIT_OFFSET) uint waterTransmitList[WATER_TRANSMIT_LIST_ALLOC];
#endif
#ifdef WATER_LIGHT_COLUMNS
    layout(offset = LIGHT_BINS_COLUMNS_OFFSET) uint waterColumnTop[2];
    uint waterColumnSurface[2 * WATER_COLUMN_COUNT];
    uint waterColumnBottom[2 * WATER_COLUMN_COUNT];
#elif !defined WATER_REFLECT_BUFFER && !defined WATER_TRANSMIT_LAMPS
    // 水の表がないときだけタイルなどの領域を飛ばす。Mesa では大きさなしの配列に offset を付けられない
    layout(offset = LIGHT_BINS_LIGHTS_OFFSET - 4) uint binLightsPad[1];
#endif
    // ビンの中身 (キー, lib/light/light_select.glsl)。下位 13 bit が globalLights.lights のインデックス
    // 細かい窓の外の光源 (VOXEL_FAR_RANGE) の表とビンも後ろに置く (lib/light/light_bins.glsl)
    uint binLights[]; // 要素数: LIGHT_BIN_ARRAY_ALLOC
} lightBins;

#ifdef GLASS_CAUSTIC_SPRITE
// 影で捨てるテクセルも含めて光と面で共有する。固定長の表を全パスのリンクに持ち込まない
layout(std430, binding = 3) SSBO_LIGHT_BINS_ACCESS buffer LightBinsGlassBuffer {
    layout(offset = LIGHT_BINS_SPRITE_OFFSET) uint glassSpriteScale[GLASS_SPRITE_TYPES]; // リアルはベイク状態、従来は傾きの倍率
    uint glassSprite[]; // GLASS_SPRITE_AREA * GLASS_SPRITE_TYPES
} lightBinsGlass;
#endif

#ifdef SSBO_LIGHT_BINS_TILES
#ifdef CAUSTIC_TRANSMISSION
const int LIGHT_BINS_TILES_OFFSET = 4 * (LIGHT_BINS_ALLOC + ENTITY_ACC_UINTS + REFLECTOR_NEAR_ALLOC + GLASS_CAUSTIC_LIST_ALLOC);
#else
const int LIGHT_BINS_TILES_OFFSET = 4 * (LIGHT_BINS_ALLOC + ENTITY_ACC_UINTS + REFLECTOR_NEAR_ALLOC + REFLECTOR_CAUSTIC_LIST_ALLOC);
#endif
// causticList の直後から LIGHT_BINS_SPRITE_OFFSET の手前まで (REFLECTOR_CAUSTIC_UINTS、CAUSTIC_TRANSMISSION では + GLASS_CAUSTIC_UINTS)
layout(std430, binding = 3) SSBO_LIGHT_BINS_ACCESS buffer LightBinsTilesBuffer {
    layout(offset = LIGHT_BINS_TILES_OFFSET - 4) uint causticTilesPad[1];
    uint causticTiles[];
} lightBinsTiles;

#if defined GLASS_CAUSTIC && TRANSLUCENT_BLOCK_CAUSTIC_RESOLUTION > 16
#define GLASS_CAUSTIC_PAGES
const int GLASS_CAUSTIC_PAGE_SIDE = 16;
const int GLASS_CAUSTIC_PAGE_COUNT = 2048;
const int GLASS_CAUSTIC_PAGE_RGB = GLASS_CAUSTIC_PAGE_SIDE * GLASS_CAUSTIC_PAGE_SIDE * 3;
const int GLASS_CAUSTIC_PAGE_STRIDE = 2 * GLASS_CAUSTIC_PAGE_RGB;
const int GLASS_CAUSTIC_PAGE_WORDS = GLASS_CAUSTIC_PAGE_COUNT * (1 + GLASS_CAUSTIC_PAGE_STRIDE) + 1024;

// 確保した末尾を使い、解像度を変えても既存のライトビンや反射の番地を変えない
int glassCausticPageKeys() { return lightBinsTiles.causticTiles.length() - GLASS_CAUSTIC_PAGE_WORDS; }
int glassCausticPageMask(int slot) { return glassCausticPageKeys() + GLASS_CAUSTIC_PAGE_COUNT + slot; }
int glassCausticPageData(int slot) {
    return glassCausticPageKeys() + GLASS_CAUSTIC_PAGE_COUNT + 1024 + slot * GLASS_CAUSTIC_PAGE_STRIDE;
}
#endif
#endif

#endif
