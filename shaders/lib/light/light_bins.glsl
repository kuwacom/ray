/*
 * 光源リストとライトビンの、設定で変わる大きさ (light モジュール)
 * SSBO の宣言 (lib/buffers/global_lights.glsl, light_bins.glsl) は光源を読むだけのプログラムにも入るので、設定の値はそこに置かず、
 * 光源を扱うプログラムだけが読むここに置く
 * 確保量は設定の最大で固定 (shaders.properties の bufferObject.2 / 3)
 */
#ifndef LIGHT_LIGHT_BINS_GLSL
#define LIGHT_LIGHT_BINS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/buffers/global_lights.glsl"

const int GLOBAL_LIGHTS_MAX = LIGHT_MAX_COUNT; // 1 フレームに登録できる光源インスタンス数

const int LIGHT_BIN_CAPACITY = LIGHT_BIN_LIGHTS; // ビン 1 つに入る光源数
/*
 * ビン 1 つの枠の数。LIGHT_CULL_MODE 1/2 は重要度の降順に LIGHT_BIN_CAPACITY 個を持ち、
 * 最後の 1 枠に外れた光源のうち最も重要なもののキーを持つ (境界で弱めるため, lib/light/light_select.glsl)
 */
const int LIGHT_BIN_STRIDE = LIGHT_BIN_CAPACITY + 1;
#if LIGHT_BIN_LIGHTS > 64
    const int LIGHT_BIN_STRIDE_ALLOC = 129;
#else
    const int LIGHT_BIN_STRIDE_ALLOC = 65;
#endif
const int LIGHT_BIN_KEYS_ALLOC = LIGHT_BINS_ALLOC * LIGHT_BIN_STRIDE_ALLOC; // binLights の確保数
#if LIGHT_CULL_MODE == 0
    const ivec3 LIGHT_BIN_GRID = ivec3(VOXEL_SIZE_X, VOXEL_SIZE_Y, VOXEL_SIZE_Z) / LIGHT_BIN_SIZE;
#else
    // ビンをワールドの 8 ブロック格子にそろえる (カメラの 1 ブロックの移動でビンの境界が動かないように)。端の分 1 つ多い
    const ivec3 LIGHT_BIN_GRID = ivec3(VOXEL_SIZE_X, VOXEL_SIZE_Y, VOXEL_SIZE_Z) / LIGHT_BIN_SIZE + 1;
#endif

/*
 * 細かい窓の外の光源 (VOXEL_FAR_RANGE, lib/light/far_lights.glsl)。binLights の細かいビンの後ろに置く
 *   窓の外の光源の表 (影パスの地形の頂点が光源のブロックを 1 回ずつ入れ、deferred の floodfill が光源の一覧に登録する。key, data の 2 uint)
 *   窓の外のビン (ワールドの 32 ブロック格子、カメラ中心の立方体) の登録数と枠
 */
#if VOXEL_FAR_RANGE > 0
    const int FAR_LIGHT_TABLE_SIZE = 8192; // 2 のべき乗
    const int FAR_LIGHT_TABLE_BASE = LIGHT_BIN_KEYS_ALLOC;
    const int LIGHT_FAR_BIN_SIZE = 32;
    const int LIGHT_FAR_BIN_HALF = VOXEL_FAR_RANGE / LIGHT_FAR_BIN_SIZE;
    const int LIGHT_FAR_BIN_GRID = 2 * LIGHT_FAR_BIN_HALF + 1;
    const int LIGHT_FAR_BINS_ALLOC = 35937; // 半径 512 の 33^3。確保量はこれで固定
    const int LIGHT_FAR_COUNT_BASE = FAR_LIGHT_TABLE_BASE + 2 * FAR_LIGHT_TABLE_SIZE;
    const int LIGHT_FAR_KEYS_BASE = LIGHT_FAR_COUNT_BASE + LIGHT_FAR_BINS_ALLOC;
    const int LIGHT_BIN_ARRAY_ALLOC = LIGHT_FAR_KEYS_BASE + LIGHT_FAR_BINS_ALLOC * LIGHT_BIN_STRIDE_ALLOC;
#else
    const int LIGHT_BIN_ARRAY_ALLOC = LIGHT_BIN_KEYS_ALLOC;
#endif

/*
 * 光源を間引く距離の分布の 1 段の幅 (ブロック)。窓の外の光源があれば、窓の外の立方体の角まで 64 段で覆う
 * (4 ブロックのままだと 256 ブロックより遠い光源が全部最後の段に入り、溢れた時に遠くの光源がまとめて消える)
 */
#if VOXEL_FAR_RANGE > 0
    const float LIGHT_CULL_WIDTH = float(VOXEL_FAR_RANGE) * 1.75 / float(LIGHT_CULL_BUCKETS);
#else
    const float LIGHT_CULL_WIDTH = LIGHT_CULL_BUCKET_WIDTH;
#endif

#endif
