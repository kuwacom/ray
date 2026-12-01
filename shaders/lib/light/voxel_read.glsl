/*
 * ボクセルのブロック ID の読み取り (light モジュール)
 * voxel.glsl の軽い部分。block_data の SSBO を宣言したくないプログラムはこちらだけを読む
 */
#ifndef LIGHT_VOXEL_READ_GLSL
#define LIGHT_VOXEL_READ_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/ids/block_ids.glsl"

// 水のセルの発光の欄 (上位 4bit) の印: 上面が水源より低い流れる水
const uint VOXEL_WATER_FLOWING = 1u;
// 発光を参照しない地形 ID だけで、発光欄の上位 bit を水の同居に使う
const uint VOXEL_WATERLOGGED = 1u << 15u;

int unpackVoxelBlockId(uint v) { return int(v & 0xFFFu); }

bool voxelCanMarkWaterlogged(int id) { return id >= 100 && id < BLOCK_LIGHT_BASE && id != BLOCK_WATER; }

// 流体面を描いたセルだけ。水面の候補や色の減衰は、囲まれて面のないセルまで広げない
bool voxelHasWaterSurface(uint data, int id) {
#if RAY_WATER_SHAPE_FACES
    return id == BLOCK_WATER || ((data & VOXEL_WATERLOGGED) != 0u && voxelCanMarkWaterlogged(id));
#else
    return id == BLOCK_WATER;
#endif
}

bool voxelIsWaterMedium(uint data, int id) {
    return voxelHasWaterSurface(data, id) || isSeagrassOrKelp(id);
}

// 範囲の判定をしない読み取り。呼ぶ側が isInVoxelVolume を済ませている所で使う
uint fetchVoxelBlockData(ivec3 cell) {
    return texelFetch(voxelBlockSampler, cell, 0).r;
}

int fetchVoxelBlockId(ivec3 cell) {
    return unpackVoxelBlockId(fetchVoxelBlockData(cell));
}

bool fetchVoxelHasWaterSurface(ivec3 cell) {
    uint data = fetchVoxelBlockData(cell);
    return voxelHasWaterSurface(data, unpackVoxelBlockId(data));
}

#endif
