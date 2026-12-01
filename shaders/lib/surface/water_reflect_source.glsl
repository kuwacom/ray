#ifndef SURFACE_WATER_REFLECT_SOURCE_GLSL
#define SURFACE_WATER_REFLECT_SOURCE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_columns.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/light/water_lamp.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/reflector_caustic.glsl"

#ifdef WATER_REFLECT
const int WATER_REFLECT_GROUP_SIDE = 8;
const ivec3 WATER_REFLECT_GROUP_GRID = VOXEL_SIZE / WATER_REFLECT_GROUP_SIDE;
const uint WATER_REFLECT_SOURCE_SUN = 1u << 28u;
const uint WATER_REFLECT_SOURCE_LAMPS = 1u << 29u;
// 同じ距離帯の両端から入れ、重なったら上位ビットを持つ従来の候補を残す
const uint WATER_REFLECT_SOURCE_PRIMARY = 1u << 30u;

// 最大のボクセル窓では、座標に各 9 bit あれば上位に光源の印を持てる
ivec3 waterReflectSourceCell(uint code) { return ivec3(code & 511u, (code >> 9u) & 511u, (code >> 18u) & 511u); }

#ifdef WATER_TRANSMIT_LAMPS
const int WATER_TRANSMIT_HAND_SHIFT = 27;
const int WATER_TRANSMIT_BIN_SHIFT = 8;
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

float waterTransmitLampWeight(LightInstance lamp, vec3 center) {
    float depth = center.y - lamp.posRadius.y;
    if (depth <= WATER_LAMP_SURFACE_EPS) return 0.0;
    // セルで光源に最も近い点も全反射なら、このセルから平面屈折で届く光は無い
    vec2 radial = max(abs(center.xz - lamp.posRadius.xz) - 0.5, vec2(0.0));
    float d2 = dot(radial, radial);
    if (d2 * (sqr(WATER_IOR) - 1.0) >= sqr(depth)) return 0.0;
    float dist = sqrt(d2 + sqr(depth));
    if (dist >= lamp.posRadius.w) return 0.0;
    vec3 p = voxelToPlayer(lamp.posRadius.xyz);
    WaterColumn column = waterLampSourceColumn(p);
    if (waterColumnDepth(column, p.y) <= WATER_LAMP_SURFACE_EPS || abs(column.surface - voxelToPlayer(center).y) > WATER_LAMP_SURFACE_MATCH) return 0.0;
    return luminance(lamp.colorSize.rgb * exp(-waterExtinction() * dist)) * lightFalloff(dist, lamp.posRadius.w) * (depth / dist);
}
#endif

bool waterReflectSurface(ivec3 cell, int id) {
#if RAY_WATER_SHAPE_FACES
    if (id != BLOCK_WATER && !fetchVoxelHasWaterSurface(cell)) return false;
#else
    if (id != BLOCK_WATER) return false;
#endif
    uint above = cell.y + 1 < VOXEL_SIZE.y ? fetchVoxelBlockData(cell + ivec3(0, 1, 0)) : 0u;
    int aboveId = unpackVoxelBlockId(above);
    return !voxelHasWaterSurface(above, aboveId) && !reflectorCausticFullBlock(aboveId);
}

#endif

#endif
