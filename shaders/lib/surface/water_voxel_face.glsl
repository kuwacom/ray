#ifndef SURFACE_WATER_VOXEL_FACE_GLSL
#define SURFACE_WATER_VOXEL_FACE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/block_data.glsl"

#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2 && (defined WATER_VOXEL_FACE_WRITE || defined WATER_VOXEL_FACE_READ)
// 近景の水底と段差だけ。6 番は屈折が終わった後の composite26 から CCD の縦スミアに使う
const ivec3 WATER_FACE_SIZE = ivec3(32, 8, 32);
const ivec3 WATER_FACE_ORIGIN = ivec3(-16, -8, -16);
const uint WATER_FACE_COUNT = 32u * 8u * 32u * 5u;

#ifdef WATER_VOXEL_FACE_WRITE
    #define WATER_VOXEL_FACE_ACCESS
#else
    #define WATER_VOXEL_FACE_ACCESS readonly
#endif
layout(std430, binding = 6) WATER_VOXEL_FACE_ACCESS buffer WaterVoxelFaceBuffer {
    uvec4 faces[]; // UV (左下・右下・左上)、頂点の色とスカイライト
} waterVoxelFace;

int waterVoxelFaceCellBase(ivec3 cell) {
    ivec3 c = cell - VOXEL_HALF - WATER_FACE_ORIGIN;
    if (any(greaterThanEqual(uvec3(c), uvec3(WATER_FACE_SIZE)))) return -1;
    return (c.x + WATER_FACE_SIZE.x * (c.z + WATER_FACE_SIZE.z * c.y)) * 5;
}

int waterVoxelFaceOffset(int axis, bool positive) {
    return axis == 1 ? 0 : 1 + (axis == 2 ? 2 : 0) + int(positive);
}

ivec2 waterVoxelFaceAxes(int axis) {
    return axis == 0 ? ivec2(2, 1) : axis == 1 ? ivec2(0, 2) : ivec2(0, 1);
}

#ifdef WATER_VOXEL_FACE_VERTEX
const float WATER_FACE_CORNER_EPS = 0.01;

void storeWaterVoxelFace(ivec3 cell, vec3 midOffset, vec3 normal, vec2 uv, vec3 tint, float sky) {
    int i = waterVoxelFaceCellBase(cell);
    if (i < 0) return;
    // セルの境にある軸平行な単位面だけ。段・葉・板などに別の面の UV を当てはめない
    if (any(greaterThan(abs(abs(midOffset) - 0.5), vec3(WATER_FACE_CORNER_EPS)))) return;
    int axis = abs(normal.x) > 0.99 ? 0 : abs(normal.y) > 0.99 ? 1 : 2;
    if (abs(normal[axis]) <= 0.99 || (axis == 1 && normal.y < 0.0) || normal[axis] * midOffset[axis] >= 0.0) return;
    ivec2 axes = waterVoxelFaceAxes(axis);
    int corner = int(midOffset[axes.x] < 0.0) + 2 * int(midOffset[axes.y] < 0.0);
    if (corner == 3) return;
    i += waterVoxelFaceOffset(axis, normal[axis] > 0.0);
    atomicMax(waterVoxelFace.faces[i][corner], max(packUnorm2x16(uv), 1u));
    if (corner == 0) atomicMax(waterVoxelFace.faces[i].w, packUnorm4x8(vec4(tint, sky)));
}
#endif

#ifdef WATER_VOXEL_FACE_READ
uniform sampler2D waterTerrainAtlas;

bool readWaterVoxelFace(ivec3 cell, vec3 hitVoxel, vec3 N, float footprint, int block, out vec3 albedo, out float sky) {
    int i = waterVoxelFaceCellBase(cell);
    if (i < 0) return false;
    int axis = abs(N.x) > 0.5 ? 0 : abs(N.y) > 0.5 ? 1 : 2;
    if (axis == 1 && N.y < 0.0) return false;
    i += waterVoxelFaceOffset(axis, N[axis] > 0.0);
    uvec4 data = waterVoxelFace.faces[i];
    if (any(equal(data.xyz, uvec3(0u)))) return false;
    vec2 uv0 = unpackUnorm2x16(data.x);
    vec2 du = unpackUnorm2x16(data.y) - uv0;
    vec2 dv = unpackUnorm2x16(data.z) - uv0;
    vec2 atlas = vec2(textureSize(waterTerrainAtlas, 0));
    // 同じ軸の UV が動くなら、別々の四角形の頂点を拾っている
    if (maxOf(abs(du * atlas)) < 1.0 || maxOf(abs(dv * atlas)) < 1.0 || maxOf(min(abs(du * atlas), abs(dv * atlas))) > 0.5) return false;
    ivec2 axes = waterVoxelFaceAxes(axis);
    vec3 p = hitVoxel - vec3(cell);
    vec2 f = saturate(vec2(p[axes.x], p[axes.y]));
    float lod = log2(max(footprint * max(maxOf(abs(du * atlas)), maxOf(abs(dv * atlas))), 1.0));
    vec4 tint = unpackUnorm4x8(data.w);
    vec3 rgb = textureLod(waterTerrainAtlas, uv0 + du * f.x + dv * f.y, lod).rgb;
    albedo = applyColorBlockAlbedo(block, srgbToLinear(rgb * tint.rgb), isPatternAlbedoBlock(block) ? colorBlockMeanMax(block) : 0.0);
    sky = tint.a;
    return true;
}
#endif
#endif

#endif
