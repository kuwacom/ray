#ifndef SURFACE_WATER_REFLECT_SOURCE_GLSL
#define SURFACE_WATER_REFLECT_SOURCE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/reflector_caustic.glsl"

#ifdef WATER_REFLECT
const int WATER_REFLECT_GROUP_SIDE = 8;
const ivec3 WATER_REFLECT_GROUP_GRID = VOXEL_SIZE / WATER_REFLECT_GROUP_SIDE;
const uint WATER_REFLECT_SOURCE_SUN = 1u << 30u;
const uint WATER_REFLECT_SOURCE_LAMPS = 1u << 31u;

ivec3 waterReflectSourceCell(uint code) { return ivec3(code & 1023u, (code >> 10u) & 1023u, (code >> 20u) & 1023u); }

bool waterReflectSurface(ivec3 cell, int id) {
    if (id != BLOCK_WATER) return false;
    int above = cell.y + 1 < VOXEL_SIZE.y ? fetchVoxelBlockId(cell + ivec3(0, 1, 0)) : BLOCK_AIR;
    return above != BLOCK_WATER && !reflectorCausticFullBlock(above);
}

#endif

#endif
