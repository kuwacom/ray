#ifndef BUFFERS_SURFACE_SCRATCH_GLSL
#define BUFFERS_SURFACE_SCRATCH_GLSL

//@include "/lib/settings.glsl"

// binding 6 は前半の屈折と、composite26 以降の CCD の縦スミアで共用する
#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
const int WATER_FACE_COUNT = 32 * 8 * 32 * 5;
const int SURFACE_SCRATCH_VEC4_COUNT = WATER_FACE_COUNT;

#if defined WATER_VOXEL_FACE_WRITE || defined WATER_VOXEL_FACE_READ
    #ifdef WATER_VOXEL_FACE_WRITE
        #define WATER_VOXEL_FACE_ACCESS
    #else
        #define WATER_VOXEL_FACE_ACCESS readonly
    #endif
layout(std430, binding = 6) WATER_VOXEL_FACE_ACCESS buffer WaterVoxelFaceBuffer {
    uvec4 faces[]; // UV (左下・右下・左上)、頂点の色とスカイライト。要素数: SURFACE_SCRATCH_VEC4_COUNT
} waterVoxelFace;
#endif
#else
const int SURFACE_SCRATCH_VEC4_COUNT = 8192;
#endif

#endif
