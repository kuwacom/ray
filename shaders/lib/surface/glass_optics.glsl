#ifndef SURFACE_GLASS_OPTICS_GLSL
#define SURFACE_GLASS_OPTICS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/glass_transfer.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/common/voxel_space.glsl"

#if GLASS_MATERIAL > 0
const float GLASS_FACE_INSET = 1.0 / 64.0;

float glassOpticalF0(float ior) { return sqr((ior - 1.0) / (ior + 1.0)); }

// 凹凸の法線で表裏やボクセルを決めると、浅い角度で同じ面の上でも判定が反転する
vec3 glassFaceAxis(vec3 n) {
    vec3 a = abs(n);
    if (a.x >= max(a.y, a.z)) return vec3(sign(n.x), 0.0, 0.0);
    if (a.y >= a.z) return vec3(0.0, sign(n.y), 0.0);
    return vec3(0.0, 0.0, sign(n.z));
}

vec3 glassCellTransmittance(int id) { return getTint(getTintIndex(id)).rgb; }

// 経路追跡を入れるまでは、立方体の面の直裏に接する 1 セルまでを数える
int glassBackCell(vec3 playerPos, vec3 face, int surfaceId) {
    if (!isGlassBlock(surfaceId)) return BLOCK_AIR;
    ivec3 cell = ivec3(floor(playerToVoxel(playerPos) - face * GLASS_FACE_INSET));
    if (!isInVoxelVolume(cell) || fetchVoxelBlockId(cell) != surfaceId) return BLOCK_AIR;
    ivec3 back = cell - ivec3(face);
    if (!isInVoxelVolume(back)) return BLOCK_AIR;
    int backId = fetchVoxelBlockId(back);
    return isGlassBlock(backId) ? backId : BLOCK_AIR;
}

#endif

#endif
