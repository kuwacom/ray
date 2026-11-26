#ifndef SURFACE_WATER_REFLECT_SOURCE_GLSL
#define SURFACE_WATER_REFLECT_SOURCE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_columns.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/light/water_lamp.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/reflector_caustic.glsl"

#ifdef WATER_REFLECT
const int WATER_REFLECT_GROUP_SIDE = 8;
const ivec3 WATER_REFLECT_GROUP_GRID = VOXEL_SIZE / WATER_REFLECT_GROUP_SIDE;
const uint WATER_REFLECT_SOURCE_SUN = 1u << 30u;
const uint WATER_REFLECT_SOURCE_LAMPS = 1u << 31u;
const uint WATER_REFLECT_SOURCE_TRANSMIT = 1u << 29u;

// 最大のボクセル窓は 384³ より小さいため、座標に各 9 bit あれば 3 種の出射を同じ語に持てる
ivec3 waterReflectSourceCell(uint code) { return ivec3(code & 511u, (code >> 9u) & 511u, (code >> 18u) & 511u); }

#ifdef WATER_TRANSMIT_LAMPS
vec3 waterTransmitDirection(vec3 incoming, vec3 up) { return refract(incoming, -up, WATER_IOR); }

WaterColumn waterTransmitSurface(ivec3 cell, ivec2 offset) {
    vec3 p = voxelToPlayer(vec3(cell) + vec3(0.5, 0.0, 0.5) + vec3(offset.x, 0, offset.y));
    WaterColumn column = readWaterColumn(p, p.xz, true);
    if (column.surface <= p.y || column.surface > p.y + 1.0) column.weight = 0.0;
    return column;
}

float waterTransmitSlope(ivec3 cell, ivec2 axis, float height) {
    WaterColumn a = waterTransmitSurface(cell, -axis);
    WaterColumn b = waterTransmitSurface(cell, axis);
    // 岸 (列の外) まで水面が下がったことにはしない
    float lo = a.weight > 0.0 ? a.surface : height;
    float hi = b.weight > 0.0 ? b.surface : height;
    return (hi - lo) / max(float(a.weight > 0.0) + float(b.weight > 0.0), 1.0);
}
#endif

bool waterReflectSurface(ivec3 cell, int id) {
    if (id != BLOCK_WATER) return false;
    int above = cell.y + 1 < VOXEL_SIZE.y ? fetchVoxelBlockId(cell + ivec3(0, 1, 0)) : BLOCK_AIR;
    return above != BLOCK_WATER && !reflectorCausticFullBlock(above);
}

#endif

#endif
