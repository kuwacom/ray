#ifndef SURFACE_PUDDLE_REFLECT_SOURCE_GLSL
#define SURFACE_PUDDLE_REFLECT_SOURCE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/light_bins.glsl"
//@include "/lib/surface/puddle.glsl"

#ifdef PUDDLE_REFLECT
const uint PUDDLE_REFLECT_SOURCE = 1u << 27u;
const float PUDDLE_REFLECT_DISTANCE = 10.0;
const int PUDDLE_REFLECT_RANGE = 12;
const int PUDDLE_REFLECT_SIDE = 2 * PUDDLE_REFLECT_RANGE;
const int PUDDLE_REFLECT_CELLS = 24;
const int PUDDLE_REFLECT_COUNT = 0;
const int PUDDLE_REFLECT_RING_START = 1;
const int PUDDLE_REFLECT_LIST_START = PUDDLE_REFLECT_RING_START + PUDDLE_REFLECT_RANGE;
const int PUDDLE_REFLECT_MASK_START = PUDDLE_REFLECT_LIST_START + PUDDLE_REFLECT_RANGE * PUDDLE_REFLECT_CELLS;
const int PUDDLE_REFLECT_MASK_WORDS = PUDDLE_REFLECT_SIDE * PUDDLE_REFLECT_SIDE * PUDDLE_REFLECT_SIDE / 32;
const int PUDDLE_REFLECT_ALLOC = PUDDLE_REFLECT_MASK_START + PUDDLE_REFLECT_MASK_WORDS;
// 最大でも使うビンは 49×17×49。細かいビンの末尾の 143 ビンは確保だけなので、後続の光源表や水の番地を動かさずに使える
const uint PUDDLE_REFLECT_OFFSET = uint(LIGHT_BIN_KEYS_ALLOC - PUDDLE_REFLECT_ALLOC);
#define PUDDLE_REFLECT_ENTRY(index) lightBins.binLights[PUDDLE_REFLECT_OFFSET + uint(index)]

bool puddleReflectWet() { return biome_precipitation == 1 && rainWetness > PUDDLE_GROWTH.x && PUDDLE_AMOUNT > 0.0; }

#ifdef PUDDLE_REFLECT_MARK
void markPuddleReflectCell(ivec3 cell) {
    ivec3 offset = cell - VOXEL_HALF + PUDDLE_REFLECT_RANGE;
    if (any(lessThan(offset, ivec3(0))) || any(greaterThanEqual(offset, ivec3(PUDDLE_REFLECT_SIDE)))) return;
    int bit = offset.x + PUDDLE_REFLECT_SIDE * (offset.y + PUDDLE_REFLECT_SIDE * offset.z);
    atomicOr(PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_MASK_START + (bit >> 5)), 1u << uint(bit & 31));
}
#else
ivec3 puddleReflectCell(uint bit) {
    const uint side = uint(PUDDLE_REFLECT_SIDE);
    return ivec3(bit % side, bit / side % side, bit / (side * side)) + VOXEL_HALF - PUDDLE_REFLECT_RANGE;
}
#endif
#endif

#endif
