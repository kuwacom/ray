#ifndef SURFACE_GLASS_CAUSTIC_GEOMETRY_GLSL
#define SURFACE_GLASS_CAUSTIC_GEOMETRY_GLSL

//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/reflector_caustic.glsl"

const float GLASS_PANE_HALF_THICKNESS = 1.0 / 16.0;

#if defined GLASS_CAUSTIC || defined REFLECTOR_GLASS_CAUSTIC
bool glassPaneConnects(ivec3 cell) {
    if (!isInVoxelVolume(cell)) return false;
    int id = fetchVoxelBlockId(cell);
    int kind = reflectorKind(id);
    return reflectorCausticFullBlock(id) || kind == REFLECTOR_KIND_GLASS || kind == REFLECTOR_KIND_PANE;
}

// 軸が一つに決まる板だけを使う。十字・曲がり角・単独の柱は元の影・反射を保つ
int glassPaneAxis(ivec3 cell, out vec2 ends) {
    bvec2 x = bvec2(glassPaneConnects(cell - ivec3(1, 0, 0)), glassPaneConnects(cell + ivec3(1, 0, 0)));
    bvec2 z = bvec2(glassPaneConnects(cell - ivec3(0, 0, 1)), glassPaneConnects(cell + ivec3(0, 0, 1)));
    if (any(x) == any(z)) return -1;
    bvec2 links = any(x) ? x : z;
    ends = vec2(links.x ? 0.0 : 0.5 - GLASS_PANE_HALF_THICKNESS, links.y ? 1.0 : 0.5 + GLASS_PANE_HALF_THICKNESS);
    return any(x) ? 2 : 0;
}
#endif
#endif
