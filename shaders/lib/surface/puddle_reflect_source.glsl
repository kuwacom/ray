#ifndef SURFACE_PUDDLE_REFLECT_SOURCE_GLSL
#define SURFACE_PUDDLE_REFLECT_SOURCE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/light_bins.glsl"
//@include "/lib/surface/puddle.glsl"

#ifdef PUDDLE_REFLECT
const float PUDDLE_REFLECT_DISTANCE = 10.0;
const float PUDDLE_REFLECT_FADE = 4.0;
const int PUDDLE_REFLECT_RANGE = 12;
const int PUDDLE_REFLECT_SIDE = 2 * PUDDLE_REFLECT_RANGE;
const int PUDDLE_REFLECT_CELLS = 24;
const int PUDDLE_REFLECT_COUNT = 0;
const int PUDDLE_REFLECT_RING_START = 1;
const int PUDDLE_REFLECT_LIST_START = PUDDLE_REFLECT_RING_START + PUDDLE_REFLECT_RANGE;
const int PUDDLE_REFLECT_MASK_START = PUDDLE_REFLECT_LIST_START + PUDDLE_REFLECT_RANGE * PUDDLE_REFLECT_CELLS;
// 1 セル 4 bit。0 は印なし、上面は blockColorKind + 1。光子ごとに材質表を引くとローカルメモリを使う
const int PUDDLE_REFLECT_MASK_WORDS = PUDDLE_REFLECT_SIDE * PUDDLE_REFLECT_SIDE * PUDDLE_REFLECT_SIDE / 8;
const int PUDDLE_REFLECT_ALLOC = PUDDLE_REFLECT_MASK_START + PUDDLE_REFLECT_MASK_WORDS;
// 最大でも使うビンは 49×17×49。細かいビンの末尾の 143 ビンは確保だけなので、後続の光源表や水の番地を動かさずに使える
#ifdef PUDDLE_REFLECT_CLEAR
// 初期化は光源キーも水たまりも書くだけなので、別のブロックをリンクに持ち込まない
#define PUDDLE_REFLECT_ENTRY(index) lightBins.binLights[uint(LIGHT_BIN_KEYS_ALLOC - PUDDLE_REFLECT_ALLOC) + uint(index)]
#else
const int PUDDLE_REFLECT_OFFSET = LIGHT_BINS_LIGHTS_OFFSET + 4 * (LIGHT_BIN_KEYS_ALLOC - PUDDLE_REFLECT_ALLOC);
// 光源キーを読むパスで同じ可変長配列へ書くと、NVIDIA のリンクが長くなる。番地を保って出射面だけを別のブロックにする
layout(std430, binding = 3) SSBO_LIGHT_BINS_ACCESS buffer PuddleBinsBuffer {
    layout(offset = PUDDLE_REFLECT_OFFSET - 4) uint dataPad[1];
    uint data[];
} puddleBins;
#define PUDDLE_REFLECT_ENTRY(index) puddleBins.data[uint(index)]
#endif

// 雪のバイオームでも低い所は雨になる (gbuffers_solid.fsh が画素の高さで決める) ので、降水があれば調べる
bool puddleReflectWet() { return biome_precipitation != 0 && rainWetness > PUDDLE_GROWTH.x && PUDDLE_AMOUNT > 0.0; }

#ifdef PUDDLE_REFLECT_MARK
void markPuddleReflectCell(ivec3 cell, int kind) {
    ivec3 offset = cell - VOXEL_HALF + PUDDLE_REFLECT_RANGE;
    if (any(lessThan(offset, ivec3(0))) || any(greaterThanEqual(offset, ivec3(PUDDLE_REFLECT_SIDE)))) return;
    int index = offset.x + PUDDLE_REFLECT_SIDE * (offset.y + PUDDLE_REFLECT_SIDE * offset.z);
    atomicOr(PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_MASK_START + (index >> 3)), uint(kind + 1) << uint(4 * (index & 7)));
}
#else
// 24³ の格子は 14 bit で表せる。上半分に光源ビンの枠または手、最上位に天体光の印を持つ
const uint PUDDLE_REFLECT_CELL_MASK = 0x3fffu;
const uint PUDDLE_REFLECT_LAMP_SHIFT = 16u;
const uint PUDDLE_REFLECT_LAMP_MASK = 0x1fu;
const uint PUDDLE_REFLECT_KIND_SHIFT = 21u;
const uint PUDDLE_REFLECT_SUN_BIT = 1u << 31u;
const int PUDDLE_REFLECT_HAND_START = 16;

ivec3 puddleReflectCell(uint bit) {
    const uint side = uint(PUDDLE_REFLECT_SIDE);
    return ivec3(bit % side, bit / side % side, bit / (side * side)) + VOXEL_HALF - PUDDLE_REFLECT_RANGE;
}

float puddleReflectGrowth() { return smoothstep(PUDDLE_GROWTH.x, PUDDLE_GROWTH.y, rainWetness); }
#endif
#endif

#endif
