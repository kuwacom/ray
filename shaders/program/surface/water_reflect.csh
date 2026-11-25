/* deferred9 (compute): 水面で反射した天体光を、金属などと共有する受け面のタイルへ積む */
#define SSBO_LIGHT_BINS_WRITE
#define TRACE_VOXEL_RAY_VISIBILITY
#define CAUSTIC_WATER_WRITER
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/caustic_deposit.glsl"
//@include "/lib/surface/water_self.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/surface/caustic_footprint.glsl"
#include "/lib/surface/caustic_lod.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/surface/caustic_deposit.glsl"
#include "/lib/surface/water_self.glsl"
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
#if WATER_REFLECT_PHOTONS == 32
const ivec3 workGroups = ivec3(4, 1, 64);
#else
const ivec3 workGroups = ivec3(1, 1, 64);
#endif

#ifdef WATER_REFLECT
const vec3 WATER_REFLECT_UP = vec3(0.0, 1.0, 0.0);
const int WATER_REFLECT_PROBES = 5;
const int WATER_REFLECT_ROOF = 16;
const float WATER_REFLECT_FADE = 4.0;
const float WATER_REFLECT_CELESTIAL_BLUR = 0.65;
shared uint waterSourceCode;
shared uint waterNearCount;
shared uint waterSourceCount;
shared int waterNearEnd;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
shared int waterFarEnd;
#endif
shared uint waterReflectSeen;
shared uint waterReflectShelter;
shared float waterReflectCloud;
shared WaterSea waterReflectSea;
shared vec4 waterReflectRays[256];

uint boundWaterSources(int first, int end, uint budget, out int cutoff) {
    uint used = 0u;
    for (cutoff = first; cutoff < end; cutoff++) {
        uint count = lightBins.waterReflectList[WATER_REFLECT_RING_START + cutoff];
        // 容量の境目に入った帯を丸ごと外し、実行順で隣の水面と入れ替わらないようにする
        if (used + count > budget) break;
        used += count;
    }
    return used;
}

void selectWaterSource(uint index) {
    int ring = 0;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    if (index >= waterNearCount) {
        index -= waterNearCount;
        ring = WATER_REFLECT_RANGE;
    }
#endif
    uint count = lightBins.waterReflectList[WATER_REFLECT_RING_START + ring];
    while (index >= count) {
        index -= count;
        count = lightBins.waterReflectList[WATER_REFLECT_RING_START + ++ring];
    }
    uint start = uint(WATER_REFLECT_LIST_START + ring * WATER_REFLECT_CELLS);
    waterSourceCode = lightBins.waterReflectList[start + index];
    waterReflectSeen = 0u;
    waterReflectShelter = 0u;
}

void probeWaterSource(ivec3 cell, vec3 center, uint lane) {
    vec2 corner = lane == 0u ? vec2(0.0) : vec2((lane & 1u) == 0u ? -1.0 : 1.0, lane < 3u ? -1.0 : 1.0);
    vec3 q = center + vec3(corner.x, 0.0, corner.y) * 0.45;
    if (reflectorSunVisibility(voxelToPlayer(q), WATER_REFLECT_UP) > 0.0) atomicOr(waterReflectSeen, 1u);
    ivec3 roofCell = cell + ivec3(int(corner.x), 0, int(corner.y));
    for (int dy = 1; dy <= WATER_REFLECT_ROOF && roofCell.y + dy < VOXEL_SIZE.y; dy++) {
        if (!reflectorCausticFullBlock(reflectorBlockId(roofCell + ivec3(0, dy, 0)))) continue;
        atomicAdd(waterReflectShelter, 1u);
        break;
    }
}

void emitWaterGrid(ivec3 cell, LightSample sun, float openSky, float sourceWeight
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    , int lodLevel
#endif
) {
    uint lane = gl_LocalInvocationIndex;
    uint side = uint(WATER_REFLECT_PHOTONS);
    float footprint = 0.0;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    side = causticLodSide(side, lodLevel);
    // 粗い格子から見て短い波を薄め、近景の格子では可視の水面と同じ層を使う
    footprint = lodLevel > 0 ? 0.5 / float(side) : 0.0;
#endif
    uint groups = max(side / 16u, 1u);
    if (gl_WorkGroupID.x >= groups * groups) return;
    uvec2 group = uvec2(gl_WorkGroupID.x % groups, gl_WorkGroupID.x / groups);
    uvec2 pi = group * 16u + gl_LocalInvocationID.xy;
    float stepUv = 1.0 / float(side);
    vec2 uv = (vec2(pi) + 0.5) * stepUv;
    ivec3 worldCell = getCameraBlock() - VOXEL_HALF + cell;
    bool activeRay = all(lessThan(pi, uvec2(side)));
    vec3 n, r;
    float h;
    if (activeRay) {
        vec2 pos = vec2(worldCell.xz) + uv;
        vec3 wave = waterChoppy(waterWaveSum(waterReflectSea, pos, 0, WATER_LAYERS, footprint));
        vec2 g = wave.yz;
        if (biome_precipitation == 1) g += rainRipples(pos, rainStrength * openSky);
        n = normalize(vec3(-g.x, 1.0, -g.y));
        r = reflect(-sun.direction, n);
        h = wave.x;
        waterReflectRays[lane] = vec4(r, h);
    }
    barrier();
    if (!activeRay) return;
    float cosI = dot(n, sun.direction);
    if (r.y <= REFLECTOR_MIN_COS || cosI <= 0.0) return;
    vec3 o = vec3(cell) + vec3(uv.x, WATER_SELF_SURFACE + h + REFLECTOR_FACE_OFFSET, uv.y);
    float visibility = reflectorSunVisibility(voxelToPlayer(o), WATER_REFLECT_UP);
    if (visibility <= 0.0) return;
    vec3 hv, hn, transmit;
    int id;
    if (!traceVoxelRayWithVisibility(o, r, float(WATER_REFLECT_DISTANCE), reflectorTraceFlags(), transmit, hv, hn, id)) return;
    if (!reflectorCausticFullBlock(id)) return;
    int axis = reflectorCausticAxis(hn);
    if (axis < 0) return;
    float path = length(hv - o);
    float fade = 1.0 - smoothstep(float(WATER_REFLECT_DISTANCE) - WATER_REFLECT_FADE, float(WATER_REFLECT_DISTANCE), path);
    fade *= voxelEdgeFade(hv, REFLECTOR_VOLUME_FADE) * sourceWeight;
    float fresnel = fresnelDielectric(cosI, WATER_IOR);
    vec3 e = sun.irradiance * transmit * (cosI * fresnel * sqr(stepUv) * reflectorCausticUnit() * fade
        * REFLECTOR_SUN_STRENGTH * WATER_REFLECT_LIGHT_STRENGTH * visibility * waterReflectCloud);

    // 近くの光子をもう一度波から引かず、グループ端では逆向きの隣を使う
    uint last = min(side, 16u) - 1u;
    int su = gl_LocalInvocationID.x == last ? -1 : 1;
    int sv = gl_LocalInvocationID.y == last ? -1 : 1;
    vec4 ru = waterReflectRays[int(lane) + su];
    vec4 rv = waterReflectRays[int(lane) + sv * 16];
    vec3 xu = causticOnPlane(o + vec3(float(su) * stepUv, ru.w - h, 0.0), ru.xyz, axis, hv[axis]);
    vec3 xv = causticOnPlane(o + vec3(0.0, rv.w - h, float(sv) * stepUv), rv.xyz, axis, hv[axis]);
    xu = hv + float(su) * (xu - hv);
    xv = hv + float(sv) * (xv - hv);
    uvec3 world = uvec3(worldCell);
    uint seed = pcgHash(world.x ^ pcgHash(world.y ^ pcgHash(world.z)) ^ (pi.x << 8u) ^ pi.y);
    causticDeposit(hv, hn, axis, xu, xv, e, -r, 2.0 * sun.angularSize * WATER_REFLECT_CELESTIAL_BLUR * path, seed CAUSTIC_LOD_ARG);
}

void emitWaterSource(uint index, LightSample sun) {
    uint lane = gl_LocalInvocationIndex;
    if (lane == 0u) selectWaterSource(index);
    barrier();
    uint code = waterSourceCode;
    ivec3 cell = ivec3(code & 1023u, (code >> 10u) & 1023u, code >> 20u);
    vec3 center = vec3(cell) + vec3(0.5, WATER_SELF_SURFACE, 0.5);
    if (lane < uint(WATER_REFLECT_PROBES)) probeWaterSource(cell, center, lane);
    barrier();
    if (waterReflectSeen == 0u) return;
    float openSky = 1.0 - float(waterReflectShelter) / float(WATER_REFLECT_PROBES);
    if (lane == 0u) {
        // 水面のライトマップをボクセルに持たないので、屋根の無い割合を同じ凪の範囲へ写す
        waterReflectSea = waterSeaState(mix(WATER_SHELTER_SKYLM.x, WATER_SHELTER_SKYLM.y, openSky));
        waterReflectCloud = getCloudShadow(voxelToPlayer(center));
    }
    barrier();
    if (waterReflectCloud <= 0.0) return;
    float distance = reflectorCausticSourceDistance(cell);
    float waterSourceCutoff = float(waterNearEnd);
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    if (index >= waterNearCount) waterSourceCutoff = float(waterFarEnd);
#endif
    float sourceWeight = 1.0 - smoothstep(max(waterSourceCutoff - WATER_REFLECT_FADE, 0.0), waterSourceCutoff, distance);
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    if (waterSourceCutoff == float(WATER_REFLECT_RANGE)) sourceWeight = 1.0;
    CausticLod lod = causticLod(distance, float(WATER_REFLECT_RANGE));
    int grids = lod.blend > 0.0 ? 2 : 1;
    for (int k = 0; k < grids; k++) {
        float w = k == 0 ? 1.0 - lod.blend : lod.blend;
        emitWaterGrid(cell, sun, openSky, sourceWeight * w, lod.level + k);
        barrier();
    }
#else
    emitWaterGrid(cell, sun, openSky, sourceWeight);
#endif
}
#endif

void main() {
#ifdef WATER_REFLECT
    LightSample sun = getCelestialLight();
    if (sun.direction.y <= REFLECTOR_MIN_COS || maxOf(sun.irradiance) <= 0.0 || WATER_REFLECT_LIGHT_STRENGTH <= 0.0 || REFLECTOR_SUN_STRENGTH <= 0.0) return;
    uint candidates = lightBins.waterReflectList[WATER_REFLECT_COUNT];
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    candidates += lightBins.waterReflectList[WATER_REFLECT_FAR_COUNT];
#endif
    if (gl_WorkGroupID.z >= candidates) return;
    if (gl_LocalInvocationIndex == 0u) {
        uint budget = uint(WATER_REFLECT_CELLS);
        waterNearCount = boundWaterSources(0, WATER_REFLECT_RANGE, budget, waterNearEnd);
        waterSourceCount = waterNearCount;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
        // 遠景は近景で使わなかったセル枠を使い、別枠で光子の上限を倍にしない
        waterSourceCount += boundWaterSources(WATER_REFLECT_RANGE, WATER_REFLECT_RANGE_END, budget - waterNearCount, waterFarEnd);
#endif
    }
    barrier();
    for (uint index = gl_WorkGroupID.z; index < waterSourceCount; index += gl_NumWorkGroups.z) {
        emitWaterSource(index, sun);
        barrier();
    }
#endif
}
