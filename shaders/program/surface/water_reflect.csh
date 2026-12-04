/* deferred9_a / deferred9_b: 水面で反射・屈折した光を受け面のタイルへ積む */
#define SSBO_LIGHT_BINS_WRITE
#define SSBO_LIGHT_BINS_TILES
#define TRACE_VOXEL_RAY_VISIBILITY
#define CAUSTIC_WATER_WRITER
#define WATER_REFLECT_SELECT_LAMPS
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/water_columns.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/caustic_deposit.glsl"
//@include "/lib/surface/caustic_footprint.glsl"
//@include "/lib/surface/caustic_photons.glsl"
//@include "/lib/surface/reflector_light.glsl"
//@include "/lib/surface/water_reflect_source.glsl"
//@include "/lib/surface/puddle_reflect_source.glsl"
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
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/transforms.glsl"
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
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/common/shadow_space.glsl"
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
#include "/lib/surface/reflector_shape.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/surface/caustic_deposit.glsl"
#include "/lib/surface/caustic_source.glsl"
#include "/lib/surface/glass_caustic.glsl"
#include "/lib/surface/caustic_photons.glsl"
#include "/lib/surface/water_reflect_source.glsl"
#include "/lib/surface/puddle.glsl"
#include "/lib/surface/puddle_reflect_source.glsl"
// END GENERATED includes

#if defined WATER_TRANSMIT_PASS && WATER_REFLECT_PHOTONS == 16
layout(local_size_x = 8, local_size_y = 8) in;
#else
layout(local_size_x = 16, local_size_y = 16) in;
#endif
#if WATER_REFLECT_PHOTONS == 32 && !defined WATER_TRANSMIT_PASS
const ivec3 workGroups = ivec3(4, 1, 64);
#else
const ivec3 workGroups = ivec3(1, 1, 64);
#endif

#if (defined WATER_TRANSMIT_PASS && defined WATER_TRANSMIT_LAMPS) || (!defined WATER_TRANSMIT_PASS && (defined WATER_REFLECT_LAMPS || defined WATER_REFLECT_SUN))
#define WATER_CAUSTIC_EMIT
const vec3 WATER_REFLECT_UP = vec3(0.0, 1.0, 0.0);
const float WATER_REFLECT_FADE = 4.0;
#if defined WATER_REFLECT_LAMPS || defined WATER_TRANSMIT_LAMPS
const float WATER_REFLECT_LAMP_NEAR = 0.05;
#endif
#ifndef WATER_TRANSMIT_PASS
const int WATER_REFLECT_PROBES = 5;
const int WATER_REFLECT_ROOF = 16;
const float WATER_REFLECT_CELESTIAL_BLUR = 0.65;
#ifdef WATER_REFLECT_LAMPS
shared LightInstance waterReflectPointLights[WATER_REFLECT_LAMP_SLOTS];
shared int waterReflectLampCount;
shared uint waterReflectHands;
#endif
shared uint waterReflectSeen;
shared uint waterReflectShelter;
shared float waterReflectCloud;
#else
shared LightInstance waterTransmitLights[WATER_REFLECT_LAMP_SLOTS];
shared int waterTransmitCount;
shared uint waterTransmitHands;
shared uint waterTransmitPacked;
shared float waterTransmitAirGap[WATER_REFLECT_LAMP_SLOTS];
shared WaterColumn waterTransmitColumn;
shared vec2 waterTransmitGradient;
const uint WATER_TRANSMIT_SIDE = uint(WATER_REFLECT_PHOTONS) / CAUSTIC_POINT_GRID_DIVISOR;
const uint WATER_TRANSMIT_LANES = WATER_TRANSMIT_SIDE * WATER_TRANSMIT_SIDE;
shared vec3 waterFlatRays[WATER_TRANSMIT_LANES];
#endif
shared uint waterSourceCode;
shared uint waterNearCount;
shared uint waterSourceCount;
shared int waterNearEnd;
#ifndef WATER_TRANSMIT_PASS
shared uint waterPrimaryCount;
shared int waterExtraEnd;
#ifdef PUDDLE_REFLECT
shared uint waterPuddleStart;
shared int waterPuddleEnd;
#endif
#endif
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0 && !defined WATER_TRANSMIT_PASS
shared int waterFarEnd;
#endif
shared WaterSea waterReflectSea;
#ifdef WATER_TRANSMIT_PASS
shared vec4 waterReflectRays[WATER_TRANSMIT_LANES];
#else
shared vec4 waterReflectRays[256];
#endif

uint waterSourceRingCount(int ring, bool extra) {
#ifdef WATER_TRANSMIT_PASS
    return lightBins.waterTransmitList[WATER_TRANSMIT_RING_START + ring];
#else
    uint primary = lightBins.waterReflectList[WATER_REFLECT_RING_START + ring];
    if (!extra) return primary;
    // 共有枠で従来の候補と重なって消えた追加候補は選ばない
    uint available = uint(WATER_REFLECT_CELLS) - min(primary, uint(WATER_REFLECT_CELLS));
    return min(lightBins.waterReflectList[WATER_REFLECT_EXTRA_RING_START + ring], available);
#endif
}

uint boundWaterSources(int first, int end, uint budget, bool extra, out int cutoff) {
    uint used = 0u;
    for (cutoff = first; cutoff < end; cutoff++) {
        uint count = waterSourceRingCount(cutoff, extra);
        // 容量の境目に入った帯を丸ごと外し、実行順で隣の水面と入れ替わらないようにする
        if (used + count > budget) break;
        used += count;
    }
    return used;
}

void selectWaterSource(uint index) {
    int ring = 0;
#ifdef WATER_TRANSMIT_PASS
    const bool extra = false;
#else
#ifdef PUDDLE_REFLECT
    if (index >= waterPuddleStart) {
        index -= waterPuddleStart;
        uint count = PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_RING_START);
        while (index >= count) {
            index -= count;
            count = PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_RING_START + ++ring);
        }
        waterSourceCode = PUDDLE_REFLECT_ENTRY(uint(PUDDLE_REFLECT_LIST_START + ring * PUDDLE_REFLECT_CELLS) + index);
        waterReflectSeen = 0u;
        waterReflectShelter = 0u;
        return;
    }
#endif
    bool extra = index >= waterPrimaryCount;
    if (extra) index -= waterPrimaryCount;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    else if (index >= waterNearCount) {
        index -= waterNearCount;
        ring = WATER_REFLECT_RANGE;
    }
#endif
#endif
    uint count = waterSourceRingCount(ring, extra);
    while (index >= count) {
        index -= count;
        count = waterSourceRingCount(++ring, extra);
    }
#ifdef WATER_TRANSMIT_PASS
    uint start = uint(WATER_TRANSMIT_LIST_START + ring * WATER_REFLECT_CELLS * 2) + index * 2u;
    waterSourceCode = lightBins.waterTransmitList[start];
    waterTransmitPacked = lightBins.waterTransmitList[start + 1u];
#else
    uint start = uint(WATER_REFLECT_LIST_START + ring * WATER_REFLECT_CELLS);
    if (extra) index = uint(WATER_REFLECT_CELLS - 1) - index;
    waterSourceCode = lightBins.waterReflectList[start + index];
    waterReflectSeen = 0u;
    waterReflectShelter = 0u;
#endif
}

#ifndef WATER_TRANSMIT_PASS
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
#ifdef PUDDLE_REFLECT
    bool puddle = (waterSourceCode & PUDDLE_REFLECT_SOURCE) != 0u;
    if (puddle) side = directional ? 16u : 8u;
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
    #ifdef PUDDLE_REFLECT
        vec2 g;
        float surfaceOffset = WATER_SELF_SURFACE;
        if (puddle) {
            g = puddleWaveGradient(pos, stepUv) + rainRipples(pos, rainStrength * PUDDLE_RIPPLES);
            h = 0.0;
            surfaceOffset = 1.0;
        } else {
            vec3 wave = waterChoppy(waterWaveSum(waterReflectSea, pos, 0, WATER_LAYERS, footprint));
            g = wave.yz;
            if (biome_precipitation == 1) g += rainRipples(pos, rainStrength * openSky);
            h = wave.x;
        }
        n = normalize(vec3(-g.x, 1.0, -g.y));
    #else
        vec3 wave = waterChoppy(waterWaveSum(waterReflectSea, pos, 0, WATER_LAYERS, footprint));
        vec2 g = wave.yz;
        if (biome_precipitation == 1) g += rainRipples(pos, rainStrength * openSky);
        n = normalize(vec3(-g.x, 1.0, -g.y));
        h = wave.x;
    #endif
#if WATER_CAUSTICS_STRENGTH != 100
        h *= WATER_CAUSTICS_STRENGTH / 100.0;
#endif
    #ifdef PUDDLE_REFLECT
        o = vec3(cell) + vec3(uv.x, surfaceOffset + h + REFLECTOR_FACE_OFFSET, uv.y);
    #else
        o = vec3(cell) + vec3(uv.x, WATER_SELF_SURFACE + h + REFLECTOR_FACE_OFFSET, uv.y);
    #endif
#ifdef WATER_REFLECT_LAMPS
        if (!directional) {
            vec3 delta = lamp.posRadius.xyz - o;
            lampDist = length(delta);
            L = delta / max(lampDist, 1e-4);
        }
#endif
#if WATER_CAUSTICS_STRENGTH == 100
        r = reflect(-L, n);
#else
        // フレネル反射には元の傾きを使い、光子の着地点だけを動かす
    #ifdef PUDDLE_REFLECT
        if (!puddle)
    #endif
        g *= WATER_CAUSTICS_STRENGTH / 100.0;
        r = reflect(-L, normalize(vec3(-g.x, 1.0, -g.y)));
#endif
        waterReflectRays[lane] = vec4(r, h);
    }
    barrier();
    if (!activeRay) return;
    float cosI = dot(n, L);
    if (r.y <= REFLECTOR_MIN_COS || cosI <= 0.0 || L.y <= 0.0) return;
#ifdef PUDDLE_REFLECT
    float reach = float(WATER_REFLECT_DISTANCE);
    float gain = WATER_REFLECT_LIGHT_STRENGTH;
    float fresnel = fresnelDielectric(cosI, WATER_IOR);
    if (puddle) {
        float growth = smoothstep(PUDDLE_GROWTH.x, PUDDLE_GROWTH.y, rainWetness);
        float threshold = puddleThreshold(PUDDLE_AMOUNT * growth);
        float noise = puddleNoise(vec2(worldCell.xz) + uv);
        gain = smoothstep(threshold - 0.5 * PUDDLE_EDGE, threshold + 0.5 * PUDDLE_EDGE, noise) * growth;
        if (gain <= 0.0) return;
        fresnel = mix(PUDDLE_F0, 1.0, pow5(1.0 - cosI));
        reach = PUDDLE_REFLECT_DISTANCE;
    }
    float maxPath = reach;
#else
    float maxPath = float(WATER_REFLECT_DISTANCE);
#endif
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
        incident = lamp.colorSize.rgb * (lightEmissionGate(lamp, o) * REFLECTOR_BLOCKLIGHT_STRENGTH);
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
    bool primary = (waterSourceCode & WATER_REFLECT_SOURCE_PRIMARY) != 0u;
    bool full = reflectorCausticFullBlock(id);
    // 試しレイと実際の波の向きは違うので、追加分が既存の受光へ混ざらないようにする
    if (full && !primary) return;
    int axis = reflectorCausticAxis(hn);
    if (axis < 0) return;
    int plane = full ? 0 : waterCausticPlane(hv[axis], id);
    if (plane < 0) return;
    float path = length(hv - o);
#ifdef PUDDLE_REFLECT
    float fade = 1.0 - smoothstep(reach - WATER_REFLECT_FADE, reach, path);
#else
    float fade = 1.0 - smoothstep(float(WATER_REFLECT_DISTANCE) - WATER_REFLECT_FADE, float(WATER_REFLECT_DISTANCE), path);
#endif
    fade *= voxelEdgeFade(hv, REFLECTOR_VOLUME_FADE) * sourceWeight;
#ifdef WATER_REFLECT_LAMPS
    if (!directional) {
        // 光子の広がりと減衰を二重に掛けず、光源から着地までの距離で評価する
        float nearDist = max(lampDist, WATER_REFLECT_LAMP_NEAR);
        fade *= lightFalloff(lampDist + path, lamp.posRadius.w) * sqr((nearDist + path) / nearDist);
    }
#endif
#ifdef PUDDLE_REFLECT
    vec3 e = incident * transmit * (cosI * fresnel * sqr(stepUv) * reflectorCausticUnit() * fade * gain);
#else
    float fresnel = fresnelDielectric(cosI, WATER_IOR);
    vec3 e = incident * transmit * (cosI * fresnel * sqr(stepUv) * reflectorCausticUnit() * fade * WATER_REFLECT_LIGHT_STRENGTH);
#endif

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
    causticDeposit(hv, hn, axis, plane, xu, xv, e, -r, 2.0 * discRadius * path, seed CAUSTIC_LOD_ARG);
}

#else
// 平面屈折と同じ立体角から見かけの距離を得て、逆二乗とは異なる直接光の減衰にそろえる
float waterTransmitFalloff(float airHeight, float depth, float cosA, float cosW, float range) {
    float invQ = cosA / (WATER_IOR * cosW);
    float span = airHeight + depth * invQ;
    float deriv = airHeight + depth * sqr(WATER_IOR) * invQ * invQ * invQ;
    float distance2 = (span * deriv * WATER_IOR) / (cosA * cosA * invQ);
    return lightFalloff(sqrt(distance2), range) * distance2;
}

void emitWaterTransmitGrid(ivec3 cell, int s, float weight) {
    const uint side = WATER_TRANSMIT_SIDE;
    const float stepUv = 1.0 / float(side);
    uint lane = gl_LocalInvocationIndex;
    uvec2 pi = gl_LocalInvocationID.xy;
    LightInstance lamp = waterTransmitLights[s];
    vec2 uv = (vec2(pi) + 0.5) * stepUv;
    float surface = playerToVoxel(vec3(0.0, waterTransmitColumn.surface, 0.0)).y;
    vec3 o = vec3(float(cell.x) + uv.x, surface, float(cell.z) + uv.y);
    vec3 delta = o - lamp.posRadius.xyz;
    float inFlat = length(delta);
    vec3 incidentFlat = delta / inFlat;
    vec3 flatRay = waterTransmitDirection(incidentFlat, WATER_REFLECT_UP);
    waterFlatRays[lane] = flatRay;
    vec3 ray = flatRay;
    vec3 n = WATER_REFLECT_UP;
    vec3 incidence = incidentFlat;
    float height = 0.0;
    float dist = inFlat;
    if (flatRay.y > REFLECTOR_MIN_COS && inFlat < lamp.posRadius.w) {
        vec2 pos = vec2((getCameraBlock() - VOXEL_HALF + cell).xz) + uv;
        vec3 wave = waterChoppy(waterWaveSum(waterReflectSea, pos, 0, WATER_LAYERS, 0.0));
        vec2 g = wave.yz;
        if (biome_precipitation == 1) g += rainRipples(pos, rainStrength * waterTransmitColumn.sky);
        g += waterTransmitGradient;
#if WATER_CAUSTICS_STRENGTH != 100
        g *= WATER_CAUSTICS_STRENGTH / 100.0;
#endif
        n = normalize(vec3(-g.x, 1.0, -g.y));
        height = wave.x + dot(waterTransmitGradient, uv - step(vec2(0.0), waterTransmitGradient));
#if WATER_CAUSTICS_STRENGTH != 100
        height *= WATER_CAUSTICS_STRENGTH / 100.0;
#endif
        delta.y += height;
        dist = length(delta);
        incidence = delta / max(dist, 1e-4);
        ray = waterTransmitDirection(incidence, n);
    }
    waterReflectRays[lane] = vec4(ray, height);
    barrier();
    if (flatRay.y <= REFLECTOR_MIN_COS || inFlat >= lamp.posRadius.w || (n == WATER_REFLECT_UP && height == 0.0)) return;
    float maxPath = min(float(WATER_REFLECT_DISTANCE), lamp.posRadius.w - dist);
    if (maxPath <= 0.0) return;
    float skipEnd;
    bool hand = ((waterTransmitHands >> uint(s)) & 1u) != 0u;
    uint flags = reflectorLampTraceFlags(lamp, hand, skipEnd);
    // 水の吸収は実距離で評価するので、ボクセルの水のセルでは重ねない
    vec3 incident = lamp.colorSize.rgb * lightEmissionGate(lamp, o) * traceVisibilityNear(o, lamp.posRadius.xyz, flags, 0.5, 0.0, skipEnd, true);
    if (maxOf(incident) <= 0.0) return;
    int su = pi.x == side - 1u ? -1 : 1;
    int sv = pi.y == side - 1u ? -1 : 1;
    int iu = int(lane) + su;
    int iv = int(lane) + sv * int(side);
    float depth = o.y - lamp.posRadius.y;
    for (int k = 0; k < 2; k++) {
        bool straight = k == 0;
        vec3 r = straight ? flatRay : ray;
        float cosI = straight ? incidentFlat.y : dot(incidence, n);
        if (r.y <= REFLECTOR_MIN_COS || cosI <= 0.0) continue;
        float h = straight ? 0.0 : height;
        vec3 origin = o + vec3(0.0, h, 0.0);
        vec3 hv, hn, transmit;
        int id;
        if (!traceVoxelRayWithVisibility(origin + REFLECTOR_FACE_OFFSET * r, r, maxPath, flags, transmit, hv, hn, id)) continue;
        int axis = reflectorCausticAxis(hn);
        if (axis < 0 || !reflectorCausticFullBlock(id)) continue;
        float path = length(hv - origin);
        float inPath = straight ? inFlat : dist;
        float wetPath = waterLampAbsorptionLength(inPath, waterTransmitAirGap[s], fract(lamp.posRadius.xz), straight ? incidentFlat : incidence);
        float fade = (1.0 - smoothstep(float(WATER_REFLECT_DISTANCE) - WATER_REFLECT_FADE, float(WATER_REFLECT_DISTANCE), path))
                   * voxelEdgeFade(hv, REFLECTOR_VOLUME_FADE) * weight;
        float rangeGain = waterTransmitFalloff(max(hv.y - o.y, WATER_LAMP_SURFACE_EPS), depth, flatRay.y, incidentFlat.y, lamp.posRadius.w);
        float fresnel = 1.0 - fresnelDielectric(cosI, 1.0 / WATER_IOR);
        float area = sqr(stepUv / max(inPath, WATER_REFLECT_LAMP_NEAR)) / (straight ? 1.0 : n.y);
        vec3 e = incident * transmit * exp(-waterExtinction() * wetPath) * (cosI * fresnel * area * rangeGain * fade * getExposure());
        vec4 ru = straight ? vec4(waterFlatRays[iu], 0.0) : waterReflectRays[iu];
        vec4 rv = straight ? vec4(waterFlatRays[iv], 0.0) : waterReflectRays[iv];
        vec3 xu = causticOnPlane(o + vec3(float(su) * stepUv, ru.w, 0.0), ru.y > 0.0 ? ru.xyz : r, axis, hv[axis]);
        vec3 xv = causticOnPlane(o + vec3(0.0, rv.w, float(sv) * stepUv), rv.y > 0.0 ? rv.xyz : r, axis, hv[axis]);
        float discWidth = 2.0 * path * lightSourceSize(lamp) / max(dist, WATER_REFLECT_LAMP_NEAR);
        causticDeposit(hv, hn, axis, hv + float(su) * (xu - hv), hv + float(sv) * (xv - hv), e, -r, discWidth, straight, false);
    }
}
#endif

/*
 * 水面 index を選んで準備し、積む光源の組の数を返す (0 なら積まない)。光子の本文は main の 1 本のループの 1 か所だけから呼ぶ
 * (水面のループの中に光源のループを入れると、光子の重い本文のリンクが倍以上になる)
 */
#ifdef WATER_TRANSMIT_PASS
struct WaterSource {
    ivec3 cell;
    float weight;
};

int prepareWaterSource(uint index, out WaterSource src) {
    uint lane = gl_LocalInvocationIndex;
    if (lane == 0u) selectWaterSource(index);
    barrier();
    uint code = waterSourceCode;
    ivec3 cell = waterReflectSourceCell(code);
    if (lane == 0u) {
        waterTransmitColumn = waterTransmitSurface(cell, ivec2(0));
        int bin = lightBinIndex(cell);
        waterTransmitCount = 0;
        waterTransmitHands = 0u;
        uint binSlots = waterTransmitPacked;
        for (; binSlots != 0u; binSlots >>= WATER_TRANSMIT_BIN_SHIFT) {
            waterTransmitLights[waterTransmitCount++] = lightBinLight(bin, (binSlots & 255u) - 1u);
        }
        for (int j = 0; j < REFLECTOR_HANDS; j++) {
            if ((code & (1u << (WATER_TRANSMIT_HAND_SHIFT + j))) == 0u) continue;
            waterTransmitHands |= 1u << uint(waterTransmitCount);
            waterTransmitLights[waterTransmitCount++] = reflectorHandLight(j == 0);
        }
        for (int j = 0; j < waterTransmitCount; j++) {
            waterLampSourceColumn(voxelToPlayer(waterTransmitLights[j].posRadius.xyz), waterTransmitAirGap[j]);
        }
        waterReflectSea = waterSeaState(waterTransmitColumn.sky);
        waterTransmitGradient = vec2(0.0);
        if (((readVoxelBlock(cell) >> 12u) & 15u) == VOXEL_WATER_FLOWING) {
            waterTransmitGradient = vec2(waterTransmitSlope(cell, ivec2(1, 0), waterTransmitColumn.surface),
                                         waterTransmitSlope(cell, ivec2(0, 1), waterTransmitColumn.surface));
        }
    }
    barrier();
    float distance = reflectorCausticSourceDistance(cell);
    float weight = (1.0 - smoothstep(max(float(waterNearEnd) - WATER_REFLECT_FADE, 0.0), float(waterNearEnd), distance)) * waterTransmitColumn.weight;
    src = WaterSource(cell, weight);
    return waterTransmitCount;
}
#else
struct WaterSource {
    ivec3 cell;
    float openSky;
    float sourceWeight;
    int firstSource;
    int perGrid;
    int level;
    float blend;
};

int prepareWaterSource(uint index, LightSample sun, out WaterSource src) {
    src = WaterSource(ivec3(0), 0.0, 0.0, 0, 0, 0, 0.0);
    uint lane = gl_LocalInvocationIndex;
    if (lane == 0u) selectWaterSource(index);
    barrier();
    uint code = waterSourceCode;
    ivec3 cell = waterReflectSourceCell(code);
#ifdef PUDDLE_REFLECT
    bool puddle = (code & PUDDLE_REFLECT_SOURCE) != 0u;
    float height = puddle ? 1.0 + REFLECTOR_FACE_OFFSET : WATER_SELF_SURFACE;
    vec3 center = vec3(cell) + vec3(0.5, height, 0.5);
#else
    vec3 center = vec3(cell) + vec3(0.5, WATER_SELF_SURFACE, 0.5);
#endif
    bool sunActive = (code & WATER_REFLECT_SOURCE_SUN) != 0u && maxOf(sun.irradiance) > 0.0;
#ifdef PUDDLE_REFLECT
    if (lane < uint(WATER_REFLECT_PROBES) && (!puddle || sunActive)) probeWaterSource(cell, center, lane, sunActive);
#else
    if (lane < uint(WATER_REFLECT_PROBES)) probeWaterSource(cell, center, lane, sunActive);
#endif
#ifdef WATER_REFLECT_LAMPS
    if (lane == 0u) {
        waterReflectLampCount = 0;
        // 点光源の格子は最大 16² なので、区画 0 だけで選ぶ
        if (gl_WorkGroupID.x == 0u && (code & WATER_REFLECT_SOURCE_LAMPS) != 0u) {
        #ifdef PUDDLE_REFLECT
            waterReflectLampCount = waterReflectLamps(cell, height, waterReflectPointLights, waterReflectHands);
            if (puddle) waterReflectLampCount = min(waterReflectLampCount, 1);
        #else
            waterReflectLampCount = waterReflectLamps(cell, waterReflectPointLights, waterReflectHands);
        #endif
        }
    }
#endif
    barrier();
    sunActive = sunActive && waterReflectSeen != 0u;
    int lamps = 0;
#ifdef WATER_REFLECT_LAMPS
    lamps = waterReflectLampCount;
#endif
    if (!sunActive && lamps == 0) return 0;
    float openSky = 1.0 - float(waterReflectShelter) / float(WATER_REFLECT_PROBES);
    if (lane == 0u) {
        // 水面のライトマップをボクセルに持たないので、屋根の無い割合を同じ凪の範囲へ写す
    #ifdef PUDDLE_REFLECT
        if (!puddle)
    #endif
        waterReflectSea = waterSeaState(mix(WATER_SHELTER_SKYLM.x, WATER_SHELTER_SKYLM.y, openSky));
#ifdef WATER_REFLECT_SUN
        if (sunActive) waterReflectCloud = getCloudShadow(voxelToPlayer(center));
#endif
    }
    barrier();
    sunActive = sunActive && waterReflectCloud > 0.0;
    float distance = reflectorCausticSourceDistance(cell);
#ifdef PUDDLE_REFLECT
    if (puddle) {
        float cutoff = float(waterPuddleEnd);
        float weight = 1.0 - smoothstep(max(cutoff - WATER_REFLECT_FADE, 0.0), cutoff, distance);
        int first = sunActive ? -1 : 0;
        src = WaterSource(cell, 1.0, weight, first, lamps - first, 0, 0.0);
        return src.perGrid;
    }
#endif
    float waterSourceCutoff = float(waterNearEnd);
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    if (index >= waterNearCount) waterSourceCutoff = float(waterFarEnd);
#endif
    if (index >= waterPrimaryCount) waterSourceCutoff = float(waterExtraEnd);
    float sourceWeight = 1.0 - smoothstep(max(waterSourceCutoff - WATER_REFLECT_FADE, 0.0), waterSourceCutoff, distance);
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    if (index < waterPrimaryCount && waterSourceCutoff == float(WATER_REFLECT_RANGE)) sourceWeight = 1.0;
    CausticLod lod = causticLod(distance, float(WATER_REFLECT_RANGE));
#endif
    // 段と光源は同じループに入れる。順は段が外、光源が内
    int firstSource = sunActive ? -1 : 0;
    int perGrid = lamps - firstSource;
    src = WaterSource(cell, openSky, sourceWeight, firstSource, perGrid, 0, 0.0);
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    src.level = lod.level;
    src.blend = lod.blend;
    return lod.blend > 0.0 ? 2 * perGrid : perGrid;
#else
    return perGrid;
#endif
}
#endif
#endif

void main() {
#ifdef WATER_CAUSTIC_EMIT
#ifdef WATER_TRANSMIT_PASS
    uint candidates = lightBins.waterTransmitList[WATER_TRANSMIT_COUNT];
#else
    uint candidates = lightBins.waterReflectList[WATER_REFLECT_COUNT] + lightBins.waterReflectList[WATER_REFLECT_EXTRA_COUNT];
    #ifdef PUDDLE_REFLECT
    uint puddles = PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_COUNT);
    candidates += puddles;
    #endif
    #if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    candidates += lightBins.waterReflectList[WATER_REFLECT_FAR_COUNT];
    #endif
#endif
    if (gl_WorkGroupID.z >= candidates) return;
#ifndef WATER_TRANSMIT_PASS
    LightSample sun = noLight();
#ifdef WATER_REFLECT_SUN
    sun = getCelestialLight();
#endif
#endif
    if (gl_LocalInvocationIndex == 0u) {
        uint budget = uint(WATER_REFLECT_CELLS);
        waterNearCount = boundWaterSources(0, WATER_REFLECT_RANGE, budget, false, waterNearEnd);
        waterSourceCount = waterNearCount;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0 && !defined WATER_TRANSMIT_PASS
        // 遠景は近景で使わなかったセル枠を使い、別枠で光子の上限を倍にしない
        waterSourceCount += boundWaterSources(WATER_REFLECT_RANGE, WATER_REFLECT_RANGE_END, budget - waterNearCount, false, waterFarEnd);
#endif
#ifndef WATER_TRANSMIT_PASS
        // 既存の近景と遠景を先に確定し、追加の受け面には余った出射枠だけを回す
        waterPrimaryCount = waterSourceCount;
        if (waterPrimaryCount < budget && lightBins.waterReflectList[WATER_REFLECT_EXTRA_COUNT] != 0u) {
            waterSourceCount += boundWaterSources(0, WATER_REFLECT_RANGE_END, budget - waterPrimaryCount, true, waterExtraEnd);
        }
    #ifdef PUDDLE_REFLECT
        waterPuddleStart = waterSourceCount;
        if (puddles != 0u) {
            uint used = 0u;
            int ring;
            for (ring = 0; ring < PUDDLE_REFLECT_RANGE; ring++) {
                uint count = PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_RING_START + ring);
                if (used + count > uint(PUDDLE_REFLECT_CELLS)) break;
                used += count;
            }
            waterPuddleEnd = ring;
            waterSourceCount += used;
        }
    #endif
#endif
    }
    barrier();
#ifdef WATER_TRANSMIT_PASS
    if (gl_WorkGroupID.z >= waterSourceCount) return;
    glassCausticClearSplats(WATER_TRANSMIT_LANES);
#endif
    uint index = gl_WorkGroupID.z;
    WaterSource src;
#ifndef WATER_TRANSMIT_PASS
    if (index >= waterSourceCount) return;
#endif
    int entries = 0;
    bool prepared = false;
    // 準備もループの中の 1 か所だけで呼ぶ (2 か所から呼ぶと光源選びや遮りの読みが 2 つリンクされる)
    for (int entry = 0; ; entry++) {
        if (entry >= entries) {
            if (prepared) {
                barrier();
                index += gl_NumWorkGroups.z;
                if (index >= waterSourceCount) break;
            }
            prepared = true;
#ifdef WATER_TRANSMIT_PASS
            entries = prepareWaterSource(index, src);
#else
            entries = prepareWaterSource(index, sun, src);
#endif
            entry = -1;
            continue;
        }
#ifdef WATER_TRANSMIT_PASS
        emitWaterTransmitGrid(src.cell, entry, src.weight);
#elif REFLECTOR_CAUSTIC_LOD_LEVELS > 0
        int k = entry >= src.perGrid ? 1 : 0;
        float w = k == 0 ? 1.0 - src.blend : src.blend;
        emitWaterGrid(src.cell, sun, src.firstSource + entry - k * src.perGrid, src.openSky, src.sourceWeight * w, src.level + k);
#else
        emitWaterGrid(src.cell, sun, src.firstSource + entry, src.openSky, src.sourceWeight);
#endif
        barrier();
    }
#ifdef WATER_TRANSMIT_PASS
    glassCausticFlushSplats(WATER_TRANSMIT_LANES);
#endif
#endif
}
