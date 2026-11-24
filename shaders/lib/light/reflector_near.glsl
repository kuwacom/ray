/*
 * 反射体の種類と「近くに反射体がある」の印 (REFLECTOR_LIGHT、light モジュール)
 * 印はワールドの 8 ブロック格子のビンごとの 1 bit (lightBins.reflectorNear)。floodfill (program/light/floodfill.csh) が、反射体のあるビンから
 * REFLECTOR_NEAR_RADIUS ビンの範囲に付け、反射光を受ける点 (lib/surface/reflector_light.glsl) は自分のビンの bit だけを見て、0 なら面を探さない
 * 反射体の無い所 (平地・洞窟) で、受ける点ごとに太陽の 5 面・ブロックライトの鏡像の面を最大 REFLECTOR_DISTANCE 枚引いていた分を外す
 * 2 組目 (REFLECTOR_NEAR_SET 語の後ろ) は金属・鉱物のブロックのあるビンの周り 1 ビンの印。リアルな模様で反射体の無い壁の面に当たった時、
 * 隣の金属・鉱物から広がる光 (周り 3x3 のブロック) が無いと分かる所は、面探しを壁で止める (広がりの 3x3 を読まない)
 * frame_begin.csh が毎フレーム 0 に戻す
 */
#ifndef LIGHT_REFLECTOR_NEAR_GLSL
#define LIGHT_REFLECTOR_NEAR_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/ids/block_ids.glsl"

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

#ifdef REFLECTOR_LIGHT
// ビンの 1 辺 (ブロック)。floodfill の作業グループ (8^3、ワールドの 8 の倍数にそろえた格子) と同じ
const int REFLECTOR_NEAR_BIN = 8;
// ビンの格子 (ワールドにそろえると窓から 1 つはみ出す)。x の行は 2 語 (64 ビン) まで
const ivec3 REFLECTOR_NEAR_GRID = VOXEL_SIZE / REFLECTOR_NEAR_BIN + 1;
const int REFLECTOR_NEAR_ROW_WORDS = 2;
// ブロックライトの鏡像が届く距離 (受ける点から鏡の面まで。光の届く距離の上限 LIGHT_RANGE_*_MAX の最大と同じ)
const int REFLECTOR_NEAR_LIGHT_REACH = 32;
/*
 * 印を広げる範囲 (ビン)。反射体と受ける点が別のビンでも、軸ごとの差が届く距離以下なら、ビンの差は ceil(距離 / 8) 以下。
 * 照り返しの先 (gi_raw は着色点の印で照り返しごと外す) と光芒の粒の分で 1 ビン足す
 */
const int REFLECTOR_NEAR_REACH = REFLECTOR_DISTANCE > REFLECTOR_NEAR_LIGHT_REACH ? REFLECTOR_DISTANCE : REFLECTOR_NEAR_LIGHT_REACH;
const int REFLECTOR_NEAR_RADIUS = (REFLECTOR_NEAR_REACH + REFLECTOR_NEAR_BIN - 1) / REFLECTOR_NEAR_BIN + 1;

// 細かい窓のセルに足すとワールドの 8 の倍数にそろう量 (VOXEL_HALF は 8 の倍数。voxelLodAlign と同じ)
ivec3 reflectorNearAlign() { return getCameraBlock() & (REFLECTOR_NEAR_BIN - 1); }

int reflectorNearWord(ivec3 b) { return (b.z * REFLECTOR_NEAR_GRID.y + b.y) * REFLECTOR_NEAR_ROW_WORDS + (b.x >> 5); }

// 印の組 set (0 = 反射体、1 = 金属・鉱物) のセルのビンの bit
bool reflectorNearBit(ivec3 cell, int set) {
    ivec3 b = clamp((cell + reflectorNearAlign()) / REFLECTOR_NEAR_BIN, ivec3(0), REFLECTOR_NEAR_GRID - 1);
    return ((lightBins.reflectorNearBits[set * REFLECTOR_NEAR_SET + reflectorNearWord(b)] >> uint(b.x & 31)) & 1u) != 0u;
}

// 受ける点 (ボクセル空間) のビンの近くに反射体があるか
bool reflectorNear(vec3 xVox) { return reflectorNearBit(ivec3(floor(xVox)), 0); }

// セルの周り 1 ブロックに金属・鉱物のブロックがありうるか
bool reflectorSpreadNear(ivec3 cell) { return reflectorNearBit(cell, 1); }
#endif

#endif
