/* deferred9_a (compute): 水面で反射した光を、金属などと共有する受け面のタイルへ積む */
#define SSBO_LIGHT_BINS_WRITE
#define TRACE_VOXEL_RAY_VISIBILITY
#define CAUSTIC_WATER_WRITER
#define WATER_REFLECT_SELECT_LAMPS
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/caustic_deposit.glsl"
//@include "/lib/surface/caustic_footprint.glsl"
//@include "/lib/surface/reflector_light.glsl"
//@include "/lib/surface/water_reflect_source.glsl"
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
#include "/lib/light/emissive_reflection_shape.glsl"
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
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/surface/caustic_deposit.glsl"
#include "/lib/surface/water_reflect_source.glsl"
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
#ifdef WATER_REFLECT_LAMPS
const float WATER_REFLECT_LAMP_NEAR = 0.05;
shared LightInstance waterReflectPointLights[WATER_REFLECT_LAMP_SLOTS];
shared int waterReflectLampCount;
shared uint waterReflectHands;
#endif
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

void probeWaterSource(ivec3 cell, vec3 center, uint lane, bool sunActive) {
    vec2 corner = lane == 0u ? vec2(0.0) : vec2((lane & 1u) == 0u ? -1.0 : 1.0, lane < 3u ? -1.0 : 1.0);
#ifdef WATER_REFLECT_SUN
    vec3 q = center + vec3(corner.x, 0.0, corner.y) * 0.45;
    if (sunActive && reflectorSunVisibility(voxelToPlayer(q), WATER_REFLECT_UP) > 0.0) atomicOr(waterReflectSeen, 1u);
#endif
    ivec3 roofCell = cell + ivec3(int(corner.x), 0, int(corner.y));
    for (int dy = 1; dy <= WATER_REFLECT_ROOF && roofCell.y + dy < VOXEL_SIZE.y; dy++) {
        if (!reflectorCausticFullBlock(reflectorBlockId(roofCell + ivec3(0, dy, 0)))) continue;
        atomicAdd(waterReflectShelter, 1u);
        break;
    }
}

void emitWaterGrid(ivec3 cell, LightSample sun, int s, float openSky, float sourceWeight
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    , int lodLevel
#endif
) {
    uint lane = gl_LocalInvocationIndex;
    uint side = uint(WATER_REFLECT_PHOTONS);
    bool directional = s < 0;
#ifdef WATER_REFLECT_LAMPS
    if (!directional) side /= CAUSTIC_POINT_GRID_DIVISOR;
#endif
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
    vec3 o;
    vec3 L = sun.direction;
    float lampDist = 0.0;
#ifdef WATER_REFLECT_LAMPS
    LightInstance lamp = LightInstance(vec4(0.0), vec4(0.0));
    if (!directional) lamp = waterReflectPointLights[s];
#endif
    if (activeRay) {
        vec2 pos = vec2(worldCell.xz) + uv;
        vec3 wave = waterChoppy(waterWaveSum(waterReflectSea, pos, 0, WATER_LAYERS, footprint));
        vec2 g = wave.yz;
        if (biome_precipitation == 1) g += rainRipples(pos, rainStrength * openSky);
        n = normalize(vec3(-g.x, 1.0, -g.y));
        h = wave.x;
        o = vec3(cell) + vec3(uv.x, WATER_SELF_SURFACE + h + REFLECTOR_FACE_OFFSET, uv.y);
#ifdef WATER_REFLECT_LAMPS
        if (!directional) {
            vec3 delta = lamp.posRadius.xyz - o;
            lampDist = length(delta);
            L = delta / max(lampDist, 1e-4);
        }
#endif
        r = reflect(-L, n);
        waterReflectRays[lane] = vec4(r, h);
    }
    barrier();
    if (!activeRay) return;
    float cosI = dot(n, L);
    if (r.y <= REFLECTOR_MIN_COS || cosI <= 0.0 || L.y <= 0.0) return;
    float maxPath = float(WATER_REFLECT_DISTANCE);
    float discRadius = sun.angularSize * WATER_REFLECT_CELESTIAL_BLUR;
    vec3 incident = vec3(0.0);
#ifdef WATER_REFLECT_SUN
    if (directional) {
        float visibility = reflectorSunVisibility(voxelToPlayer(o), WATER_REFLECT_UP);
        incident = sun.irradiance * (REFLECTOR_SUN_STRENGTH * visibility * waterReflectCloud);
    }
#endif
#ifdef WATER_REFLECT_LAMPS
    if (!directional) {
        maxPath = min(maxPath, lamp.posRadius.w - lampDist);
        if (maxPath <= 0.0) return;
        incident = lamp.colorSize.rgb * (lightOneSidedGate(lamp, o) * REFLECTOR_BLOCKLIGHT_STRENGTH);
        if (maxOf(incident) <= 0.0) return;
        float skipEnd;
        bool hand = ((waterReflectHands >> uint(s)) & 1u) != 0u;
        uint flags = reflectorLampTraceFlags(lamp, hand, skipEnd);
        incident *= traceVisibilityNear(o, lamp.posRadius.xyz, flags, 0.5, 0.0, skipEnd);
        discRadius = lightSourceSize(lamp) / max(lampDist, WATER_REFLECT_LAMP_NEAR);
    }
#endif
    if (maxOf(incident) <= 0.0) return;
    vec3 hv, hn, transmit;
    int id;
    if (!traceVoxelRayWithVisibility(o, r, maxPath, reflectorTraceFlags(), transmit, hv, hn, id)) return;
    if (!reflectorCausticFullBlock(id)) return;
    int axis = reflectorCausticAxis(hn);
    if (axis < 0) return;
    float path = length(hv - o);
    float fade = 1.0 - smoothstep(float(WATER_REFLECT_DISTANCE) - WATER_REFLECT_FADE, float(WATER_REFLECT_DISTANCE), path);
    fade *= voxelEdgeFade(hv, REFLECTOR_VOLUME_FADE) * sourceWeight;
#ifdef WATER_REFLECT_LAMPS
    if (!directional) {
        // 光子の広がりと減衰を二重に掛けず、光源から着地までの距離で評価する
        float nearDist = max(lampDist, WATER_REFLECT_LAMP_NEAR);
        fade *= lightFalloff(lampDist + path, lamp.posRadius.w) * sqr((nearDist + path) / nearDist);
    }
#endif
    float fresnel = fresnelDielectric(cosI, WATER_IOR);
    vec3 e = incident * transmit * (cosI * fresnel * sqr(stepUv) * reflectorCausticUnit() * fade * WATER_REFLECT_LIGHT_STRENGTH);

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
    uint seed = pcgHash(world.x ^ pcgHash(world.y ^ pcgHash(world.z)) ^ (uint(s + 1) << 16u) ^ (pi.x << 8u) ^ pi.y);
    causticDeposit(hv, hn, axis, xu, xv, e, -r, 2.0 * discRadius * path, seed CAUSTIC_LOD_ARG);
}

void emitWaterSource(uint index, LightSample sun) {
    uint lane = gl_LocalInvocationIndex;
    if (lane == 0u) selectWaterSource(index);
    barrier();
    uint code = waterSourceCode;
    ivec3 cell = waterReflectSourceCell(code);
    vec3 center = vec3(cell) + vec3(0.5, WATER_SELF_SURFACE, 0.5);
    bool sunActive = (code & WATER_REFLECT_SOURCE_SUN) != 0u && maxOf(sun.irradiance) > 0.0;
    if (lane < uint(WATER_REFLECT_PROBES)) probeWaterSource(cell, center, lane, sunActive);
#ifdef WATER_REFLECT_LAMPS
    if (lane == 0u) {
        waterReflectLampCount = 0;
        // 点光源の格子は最大 16² なので、区画 0 だけで選ぶ
        if (gl_WorkGroupID.x == 0u && (code & WATER_REFLECT_SOURCE_LAMPS) != 0u) {
            waterReflectLampCount = waterReflectLamps(cell, waterReflectPointLights, waterReflectHands);
        }
    }
#endif
    barrier();
    sunActive = sunActive && waterReflectSeen != 0u;
    int lamps = 0;
#ifdef WATER_REFLECT_LAMPS
    lamps = waterReflectLampCount;
#endif
    if (!sunActive && lamps == 0) return;
    float openSky = 1.0 - float(waterReflectShelter) / float(WATER_REFLECT_PROBES);
    if (lane == 0u) {
        // 水面のライトマップをボクセルに持たないので、屋根の無い割合を同じ凪の範囲へ写す
        waterReflectSea = waterSeaState(mix(WATER_SHELTER_SKYLM.x, WATER_SHELTER_SKYLM.y, openSky));
#ifdef WATER_REFLECT_SUN
        if (sunActive) waterReflectCloud = getCloudShadow(voxelToPlayer(center));
#endif
    }
    barrier();
    sunActive = sunActive && waterReflectCloud > 0.0;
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
        for (int s = sunActive ? -1 : 0; s < lamps; s++) {
            emitWaterGrid(cell, sun, s, openSky, sourceWeight * w, lod.level + k);
            barrier();
        }
    }
#else
    for (int s = sunActive ? -1 : 0; s < lamps; s++) {
        emitWaterGrid(cell, sun, s, openSky, sourceWeight);
        barrier();
    }
#endif
}
#endif

void main() {
#ifdef WATER_REFLECT
    uint candidates = lightBins.waterReflectList[WATER_REFLECT_COUNT];
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    candidates += lightBins.waterReflectList[WATER_REFLECT_FAR_COUNT];
#endif
    if (gl_WorkGroupID.z >= candidates) return;
    LightSample sun = noLight();
#ifdef WATER_REFLECT_SUN
    sun = getCelestialLight();
#endif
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
