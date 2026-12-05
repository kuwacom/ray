#ifndef BUFFERS_SURFACE_SCRATCH_GLSL
#define BUFFERS_SURFACE_SCRATCH_GLSL

//@include "/lib/settings.glsl"

#if defined REFLECTION_VOXEL_FACE_READ && (RAY_REFLECTION_VOXEL_TEXTURE > 0 || (defined GLASS_TRACE_RESOLVE && defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE))
    #define RAY_REFLECTION_VOXEL_FACE_READ
#endif

// binding 6 は前半の近くの面の UV の表 (水の屈折・反射の当たり) と、composite26 以降の CCD の縦スミアで共用する
// スミアだけを読むパスには、水の方式で変わる面の配列長を残さない
#if RAY_VOXEL_FACE_TABLE && (defined WATER_VOXEL_FACE_WRITE || defined WATER_VOXEL_FACE_READ || defined RAY_REFLECTION_VOXEL_FACE_READ || defined OFFSCREEN_GI_UPDATE || defined OFFSCREEN_GI_RESOLVE)
#if RAY_REFLECTION_VOXEL_TEXTURE > 0
const int WATER_FACE_COUNT = 4 * RAY_REFLECTION_VOXEL_TEXTURE * RAY_REFLECTION_VOXEL_TEXTURE * RAY_REFLECTION_VOXEL_TEXTURE * 6;
#elif defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
const int GLASS_FACE_WIDTH = 32;
const int GLASS_FACE_HEIGHT = 16;
const ivec3 GLASS_FACE_TABLE_SIZE = ivec3(GLASS_FACE_WIDTH, GLASS_FACE_HEIGHT, GLASS_FACE_WIDTH);
const int WATER_FACE_COUNT = GLASS_FACE_WIDTH * GLASS_FACE_HEIGHT * GLASS_FACE_WIDTH * 6;
#else
const int WATER_FACE_COUNT = 32 * 8 * 32 * 5;
#endif
const int SURFACE_SCRATCH_VEC4_COUNT = WATER_FACE_COUNT;

#if defined WATER_VOXEL_FACE_WRITE || (defined RAY_WATER_OFFSCREEN_GI && (defined OFFSCREEN_GI_READ || defined OFFSCREEN_GI_UPDATE || defined OFFSCREEN_GI_RESOLVE))
    #define WATER_VOXEL_FACE_ACCESS
#else
    #define WATER_VOXEL_FACE_ACCESS readonly
#endif
layout(std430, binding = 6) WATER_VOXEL_FACE_ACCESS buffer WaterVoxelFaceBuffer {
    uvec4 faces[]; // UV (左下・右下・左上)、頂点の色とスカイライト。要素数: SURFACE_SCRATCH_VEC4_COUNT
                   // RAY_WATER_OFFSCREEN_GI の照度と要求はこの直後 (lib/surface/offscreen_gi.glsl)
} waterVoxelFace;
#endif

#endif
