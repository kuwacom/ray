#define OFFSCREEN_GI_UPDATE
#define TRACE_VOXEL_RAY_VISIBILITY
#define TRACE_GI_GLASS
#define TRACE_REFLECTOR_GLASS_EDGE
#define REFLECTOR_LIGHT_LITE
//@include "/lib/settings.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/gi_voxel.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/surface/offscreen_gi.glsl"
//@include "/lib/surface/reflector_light.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/sky_height.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/surface/gi_voxel.glsl"
#include "/lib/surface/offscreen_gi.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/surface/reflector_shape.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/reflector_light.glsl"
// END GENERATED includes

layout(local_size_x = 64) in;
const ivec3 workGroups = ivec3(64, 1, 1);

#ifdef RAY_WATER_OFFSCREEN_GI
const float OFFSCREEN_GI_PUBLISH_STEP = 2.0 / 127.0;

uint offscreenGiPack(vec3 delta) {
    uint exponent = (floatBitsToUint(maxOf(abs(delta))) >> 23u) + 1u;
    float scale = uintBitsToFloat(exponent << 23u);
    return packSnorm4x8(vec4(delta / scale, 0.0)) | (exponent << 24u);
}
#endif

void main() {
#ifdef RAY_WATER_OFFSCREEN_GI
    uint slot = gl_GlobalInvocationID.x;
    uint index = OFFSCREEN_GI_REQUESTS + (slot >> 2u);
    uint lane = slot & 3u;
    uint valueIndex = OFFSCREEN_GI_VALUES + slot;
    // 時刻が飛んだら全バケツをここで捨て、屈折で面を読むたびに確かめずに済むようにする
    if (frameData.skyParams[1].y == 0.0) waterVoxelFace.faces[valueIndex] = uvec4(0u);
    uint request = waterVoxelFace.faces[index][lane];
    if (request == 0u) return;
    waterVoxelFace.faces[index][lane] = 0u;

    ivec3 local = ivec3((uvec3(request) >> uvec3(0u, 7u, 14u)) & 127u) - OFFSCREEN_GI_REQUEST_RADIUS;
    ivec3 worldCell = getPreviousCameraBlock() + local;
    ivec3 cell = worldCell - getCameraBlock() + VOXEL_HALF;
    uint face = (request >> 21u) & 7u;
    int axis = int(face >> 1u);
    ivec3 normal = ivec3(0);
    normal[axis] = int(face & 1u) * 2 - 1;
    ivec3 front = cell + normal;
    if (!isInVoxelVolume(cell) || !isInVoxelVolume(front) || !isVoxelOpaque(fetchVoxelBlockId(cell))) return;
    int frontId = fetchVoxelBlockId(front);
    if (isVoxelOpaque(frontId) || isShapeOccluderWithoutTrace(frontId)) return;

    uvec2 key = offscreenGiKey(worldCell);
    uvec4 prev = waterVoxelFace.faces[valueIndex];
    uint skyPacked = (request >> 24u) & 127u;
    uint surface = offscreenGiSurface(face, skyPacked);
    uint state = offscreenGiState(prev, key, surface, offscreenGiAge(prev));
    uint phase = state & (OFFSCREEN_GI_BATCH - 1u);
    bool settled = state >= OFFSCREEN_GI_BATCH;
    // 同じ面には同じ方向の列を繰り返し、光が変わらない時に更新だけで明るさが揺れないようにする
    vec3 seed = hash3(uvec3(key, face));
    vec2 jitter = fract(seed.yz + r2Sequence(int(phase) * 7)) - 0.5;
    // 面の境だけでレイが隣のセルから始まらないよう、面内でわずかに縮める
    vec3 samplePos = vec3(cell) + 0.5 + 0.5 * vec3(normal);
    ivec2 axes = offscreenGiAxes(axis);
    samplePos[axes.x] += jitter.x * (1.0 - OFFSCREEN_GI_FACE_EPS);
    samplePos[axes.y] += jitter.y * (1.0 - OFFSCREEN_GI_FACE_EPS);
    vec2 xi = fract(seed.xy + r2Sequence(int(phase) * GI_OFFSCREEN_RAYS));
    vec4 noise = vec4(xi, fract(seed.z + r1Sequence(int(phase))), 0.0);
    float skyLm = float(skyPacked) / 127.0;
    vec3 skyIrr;
    vec3 gi = voxelIndirect(voxelToPlayer(samplePos), vec3(normal), vec3(normal), skyLm, noise, 1, skyIrr);
    // ピクセルごとに空の近似を引き直すと屈折のリンクが伸びるので、補正の差分まで面で求める
    vec3 delta = gi * GI_EFFECTIVE_STRENGTH + offscreenGiSkyDelta(vec3(normal), skyLm, skyIrr * GI_RAY_SKY_GAIN);
#if defined REFLECTOR_LIGHT && defined REFLECTOR_BLOCKLIGHT
    // deferred30 が受けるガラスなどからの反射光も、画面外では面側で蓄積する
    ReflectorReceiver receiver = reflectorSurface(playerToVoxel(voxelRayOrigin(voxelToPlayer(samplePos), vec3(normal))),
        vec3(normal), TRACE_ENTITY_SKIP_START, noise.z);
    delta += reflectorLightAt(receiver, 1);
#endif
    uint pendingIndex = OFFSCREEN_GI_PENDING + (slot >> 2u);
    uint count = phase + 1u;
    if (phase > 0u) delta = mix(offscreenGiUnpack(waterVoxelFace.faces[pendingIndex][lane]), delta, 1.0 / float(count));
    uint rgb = offscreenGiPack(delta);
    bool complete = count == OFFSCREEN_GI_BATCH;
    if (!complete) waterVoxelFace.faces[pendingIndex][lane] = rgb;
    // 初回は見え始めるまで待たせず、以降は揃った組だけを出す。古い照明が後の組に混ざり続けることも防ぐ
    // 最初の組の後は、値が詰めた形の 2 刻みを超えて動いた時だけ更新する。量子化の境で同じ日陰を点滅させないため
    float publishedScale = uintBitsToFloat((prev.w >> 24u) << 23u);
    bool publish = !settled || (complete && maxOf(abs(delta - offscreenGiUnpack(prev.w))) > publishedScale * OFFSCREEN_GI_PUBLISH_STEP);
    uint nextState = (settled ? OFFSCREEN_GI_BATCH : 0u) | count;
    uint stamp = ((uint(frameCounter) & OFFSCREEN_GI_FRAME_MASK) << OFFSCREEN_GI_STAMP_SHIFT) | (nextState << 3u) | surface;
    waterVoxelFace.faces[valueIndex] = uvec4(key, stamp, publish ? rgb : prev.w);
#endif
}
