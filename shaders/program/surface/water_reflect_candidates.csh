/* deferred9 (compute): 光源のビンが完成してから、受け面へ光を返せる水面を距離帯に登録する */
#define SSBO_LIGHT_BINS_WRITE
#define SSBO_LIGHT_BINS_TILES
#define WATER_REFLECT_SELECT_LAMPS
//@include "/lib/common/frame_offset.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/surface/reflector_light.glsl"
//@include "/lib/surface/water_reflect_source.glsl"
//@include "/lib/surface/puddle_reflect_source.glsl"
//@include "/lib/surface/water_self.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/common/frame_offset.glsl"
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/common/noise.glsl"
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
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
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
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/surface/reflector_shape.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/surface/water_reflect_source.glsl"
#include "/lib/surface/puddle.glsl"
#include "/lib/surface/puddle_reflect_source.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
#ifdef PUDDLE_REFLECT
// 水面の 1152 語と水たまりの 432 語。Iris の dispatch は式で書けない
const ivec3 workGroups = ivec3(1584, 1, 1);
#else
const ivec3 workGroups = ivec3(1152, 1, 1);
#endif

#ifdef WATER_REFLECT
const int WATER_REFLECT_NO_RECEIVER = 0;
const int WATER_REFLECT_PARTIAL_RECEIVER = 1;
const int WATER_REFLECT_PRIMARY_RECEIVER = 2;
// 平らな鏡の近くを広げて調べ、光を受ける地形の無い沖の水面でセル予算を埋めない
#ifdef PUDDLE_REFLECT
int waterReflectReceiver(ivec3 cell, float height, bool directional, bool transmission, vec3 lightDir, vec4 pointRange, bool puddle) {
#else
int waterReflectReceiver(ivec3 cell, float height, bool directional, bool transmission, vec3 lightDir, vec4 pointRange) {
#endif
    const float PROBE_SPREAD = 0.3;
    int receiver = WATER_REFLECT_NO_RECEIVER;
#ifdef PUDDLE_REFLECT
    const float PUDDLE_PROBE_SPREAD = 0.04;
    float reach = float(WATER_REFLECT_DISTANCE);
    float threshold = 0.0;
    if (puddle) {
        reach = PUDDLE_REFLECT_DISTANCE;
        float growth = smoothstep(PUDDLE_GROWTH.x, PUDDLE_GROWTH.y, rainWetness);
        threshold = puddleThreshold(PUDDLE_AMOUNT * growth) - 0.5 * PUDDLE_EDGE;
    }
#endif
    for (int i = 0; i < 5; i++) {
        vec2 corner = i == 0 ? vec2(0.0) : vec2((i & 1) == 0 ? -1.0 : 1.0, i < 3 ? -1.0 : 1.0);
        vec3 q = vec3(float(cell.x) + 0.5 + 0.45 * corner.x, height, float(cell.z) + 0.5 + 0.45 * corner.y);
        vec3 L = lightDir;
    #ifdef PUDDLE_REFLECT
        float maxPath = reach;
    #else
        float maxPath = float(WATER_REFLECT_DISTANCE);
    #endif
        if (!directional) {
            vec3 delta = pointRange.xyz - q;
            float d = length(delta);
            maxPath = min(maxPath, pointRange.w - d);
            if (maxPath <= 0.0) continue;
            L = delta / d;
        }
        vec3 ray = vec3(-L.x, L.y, -L.z);
#ifdef WATER_TRANSMIT_LAMPS
        if (transmission) {
            ray = waterTransmitDirection(-L, vec3(0.0, 1.0, 0.0));
            if (ray.y <= REFLECTOR_MIN_COS) continue;
        }
#endif
    #ifdef PUDDLE_REFLECT
        ray.xz += corner * (puddle ? PUDDLE_PROBE_SPREAD : PROBE_SPREAD);
    #else
        ray.xz += corner * PROBE_SPREAD;
    #endif
        vec3 hit, normal;
        int id;
        if (!traceVoxelRay(q, ray, maxPath, hit, normal, id)) continue;
#ifdef PUDDLE_REFLECT
        if (puddle && puddleNoise(voxelToPlayer(q).xz + cameraPosition.xz) <= threshold) continue;
#endif
        if (reflectorCausticFullBlock(id)) return WATER_REFLECT_PRIMARY_RECEIVER;
#if defined WATER_REFLECT_SUN || defined WATER_REFLECT_LAMPS
        if (!transmission && waterCausticPartial(id)) receiver = WATER_REFLECT_PARTIAL_RECEIVER;
#endif
    }
    return receiver;
}

#ifdef WATER_TRANSMIT_LAMPS
int waterTransmitSlots(ivec3 cell, float height, out LightInstance lamps[WATER_REFLECT_LAMP_SLOTS], out uint binSlots, out uint hands) {
    int bin = lightBinIndex(cell);
    vec3 center = vec3(float(cell.x) + 0.5, height, float(cell.z) + 0.5);
    int slots[REFLECTOR_CAUSTIC_LIGHTS];
    float weights[REFLECTOR_CAUSTIC_LIGHTS];
    for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS; j++) {
        slots[j] = -1;
        weights[j] = 0.0;
    }
    // ビンの上位に陸の光が並んでも、水中の光が残っていれば候補にする
    uint n = lightBinCount(bin);
    for (uint k = 0u; k < n; k++) {
        float w = waterTransmitLampWeight(lightBinLight(bin, k), center);
        int slot = int(k);
        for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS && w > 0.0; j++) {
            if (w <= weights[j]) continue;
            int oldSlot = slots[j];
            float oldWeight = weights[j];
            slots[j] = slot;
            weights[j] = w;
            slot = oldSlot;
            w = oldWeight;
        }
    }
    binSlots = 0u;
    hands = 0u;
    int count = 0;
    for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS && slots[j] >= 0; j++) {
        binSlots |= uint(slots[j] + 1) << (WATER_TRANSMIT_BIN_SHIFT * j);
        lamps[count++] = lightBinLight(bin, uint(slots[j]));
    }
    for (int j = 0; j < REFLECTOR_HANDS; j++) {
        LightInstance lamp = reflectorHandLight(j == 0);
        if (waterTransmitLampWeight(lamp, center) <= 0.0) continue;
        hands |= 1u << uint(j);
        lamps[count++] = lamp;
    }
    return count;
}
#endif

#ifdef PUDDLE_REFLECT
void registerWaterReflectCandidate(ivec3 cell, vec3 sunDir, bool sunActive, bool puddle) {
#else
void registerWaterReflectCandidate(ivec3 cell, vec3 sunDir, bool sunActive) {
#endif
    int ring = int(reflectorCausticSourceDistance(cell));
#ifdef PUDDLE_REFLECT
    float surfaceOffset = WATER_SELF_SURFACE;
    if (puddle) {
        if (ring >= PUDDLE_REFLECT_RANGE || fetchVoxelHasWaterSurface(cell) || fetchVoxelHasWaterSurface(cell + ivec3(0, 1, 0))) return;
        surfaceOffset = 1.0 + REFLECTOR_FACE_OFFSET;
    } else
#endif
    if (ring >= WATER_REFLECT_RANGE_END || !waterReflectSurface(cell, fetchVoxelBlockId(cell))) return;
#if defined PUDDLE_REFLECT && !defined WATER_REFLECT_LIGHT
    sunActive = sunActive && puddle;
#endif

    uint sources = 0u;
    uint extraSources = 0u;
    uint cellCode = uint(cell.x) | (uint(cell.y) << 9u) | (uint(cell.z) << 18u);
    int modes = 1;
#ifdef WATER_TRANSMIT_LAMPS
    #ifdef PUDDLE_REFLECT
    if (!puddle && ring < WATER_REFLECT_RANGE) modes++;
    #else
    if (ring < WATER_REFLECT_RANGE) modes++;
    #endif
#endif
    for (int mode = 0; mode < modes; mode++) {
        bool transmission = mode != 0;
    #ifdef PUDDLE_REFLECT
        float height = float(cell.y) + surfaceOffset;
    #else
        float height = float(cell.y) + WATER_SELF_SURFACE;
    #endif
        int count = 0;
#if defined WATER_REFLECT_LAMPS || defined WATER_TRANSMIT_LAMPS
        LightInstance lamps[WATER_REFLECT_LAMP_SLOTS];
        uint hands;
#endif
#ifdef WATER_TRANSMIT_LAMPS
        uint binSlots = 0u;
        if (transmission) {
            WaterColumn column = waterTransmitSurface(cell, ivec2(0));
            if (column.weight <= 0.0) continue;
            height = playerToVoxel(vec3(0.0, column.surface, 0.0)).y;
            count = waterTransmitSlots(cell, height, lamps, binSlots, hands);
        }
#endif
#ifdef WATER_REFLECT_LAMPS
    #ifdef PUDDLE_REFLECT
        #ifdef WATER_REFLECT_LIGHT
        if (!transmission) count = waterReflectLamps(cell, surfaceOffset, lamps, hands);
        #else
        if (puddle) count = waterReflectLamps(cell, surfaceOffset, lamps, hands);
        #endif
        if (puddle) count = min(count, 1);
    #else
        if (!transmission) count = waterReflectLamps(cell, lamps, hands);
    #endif
#endif
        for (int s = sunActive && !transmission ? -1 : 0; s < count; s++) {
            bool directional = s < 0;
            vec4 pointRange = vec4(0.0);
#if defined WATER_REFLECT_LAMPS || defined WATER_TRANSMIT_LAMPS
            if (!directional) pointRange = lamps[s].posRadius;
#endif
        #ifdef PUDDLE_REFLECT
            int receiver = waterReflectReceiver(cell, height, directional, transmission, sunDir, pointRange, puddle);
        #else
            int receiver = waterReflectReceiver(cell, height, directional, transmission, sunDir, pointRange);
        #endif
            if (receiver == WATER_REFLECT_NO_RECEIVER) continue;
#ifdef WATER_TRANSMIT_LAMPS
            if (transmission) {
                atomicAdd(lightBins.waterTransmitList[WATER_TRANSMIT_COUNT], 1u);
                uint slot = atomicAdd(lightBins.waterTransmitList[WATER_TRANSMIT_RING_START + ring], 1u);
                if (slot < uint(WATER_REFLECT_CELLS)) {
                    uint index = uint(WATER_TRANSMIT_LIST_START + ring * WATER_REFLECT_CELLS * 2) + slot * 2u;
                    lightBins.waterTransmitList[index] = cellCode | (hands << WATER_TRANSMIT_HAND_SHIFT);
                    lightBins.waterTransmitList[index + 1u] = binSlots;
                }
                break;
            }
#endif
            uint source = directional ? WATER_REFLECT_SOURCE_SUN : WATER_REFLECT_SOURCE_LAMPS;
        #ifdef PUDDLE_REFLECT
            if (puddle) {
                sources |= source;
                continue;
            }
        #endif
            if (receiver == WATER_REFLECT_PARTIAL_RECEIVER) {
                extraSources |= source;
                continue;
            }
            sources |= source;
            if (!directional) break;
        }
    }
    if ((sources | extraSources) == 0u) return;
#ifdef PUDDLE_REFLECT
    if (puddle) {
        atomicAdd(PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_COUNT), 1u);
        uint slot = atomicAdd(PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_RING_START + ring), 1u);
        if (slot < uint(PUDDLE_REFLECT_CELLS)) {
            int start = PUDDLE_REFLECT_LIST_START + ring * PUDDLE_REFLECT_CELLS;
            PUDDLE_REFLECT_ENTRY(uint(start) + slot) = cellCode | sources | PUDDLE_REFLECT_SOURCE | WATER_REFLECT_SOURCE_PRIMARY;
        }
        return;
    }
#endif
    bool primary = sources != 0u;
    int countSlot = WATER_REFLECT_COUNT;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    if (ring >= WATER_REFLECT_RANGE) countSlot = WATER_REFLECT_FAR_COUNT;
#endif
    atomicAdd(lightBins.waterReflectList[primary ? countSlot : WATER_REFLECT_EXTRA_COUNT], 1u);
    int ringStart = primary ? WATER_REFLECT_RING_START : WATER_REFLECT_EXTRA_RING_START;
    uint slot = atomicAdd(lightBins.waterReflectList[ringStart + ring], 1u);
    if (slot < uint(WATER_REFLECT_CELLS)) {
        int start = WATER_REFLECT_LIST_START + ring * WATER_REFLECT_CELLS;
        uint index = primary ? slot : uint(WATER_REFLECT_CELLS - 1) - slot;
        uint flags = primary ? sources | WATER_REFLECT_SOURCE_PRIMARY : extraSources;
        atomicMax(lightBins.waterReflectList[uint(start) + index], flags | cellCode);
    }
}
#endif

void main() {
#ifdef WATER_REFLECT
    uint word = gl_WorkGroupID.x;
#ifdef PUDDLE_REFLECT
    bool puddle = word >= uint(WATER_REFLECT_MASK_WORDS);
    if (puddle && !puddleReflectWet()) return;
    uint mask = puddle ? PUDDLE_REFLECT_ENTRY(uint(PUDDLE_REFLECT_MASK_START) + word - uint(WATER_REFLECT_MASK_WORDS))
                       : lightBins.waterReflectList[uint(WATER_REFLECT_MASK_START) + word];
#else
    uint mask = lightBins.waterReflectList[uint(WATER_REFLECT_MASK_START) + word];
#endif
    if (mask == 0u) return;
    vec3 sunDir = vec3(0.0);
    bool sunActive = false;
#ifdef WATER_REFLECT_SUN
    sunDir = getShadowLightDir();
    sunActive = sunDir.y > REFLECTOR_MIN_COS && REFLECTOR_SUN_STRENGTH > 0.0 && maxOf(frameData.shadowLightIrradiance.rgb) > 0.0;
#endif
    for (; mask != 0u; mask &= mask - 1u) {
    #ifdef PUDDLE_REFLECT
        ivec3 cell;
        int rows = WATER_REFLECT_GROUP_SIDE;
        if (puddle) {
            uint lane = gl_LocalInvocationIndex;
            if (lane >= 32u || (mask & (1u << lane)) == 0u) return;
            cell = puddleReflectCell(((word - uint(WATER_REFLECT_MASK_WORDS)) << 5u) + lane);
            rows = 1;
            mask = 1u;
        } else {
    #endif
        int rank = int(word << 5u) + findLSB(mask);
        int width = WATER_REFLECT_GROUP_GRID.x;
        int height = WATER_REFLECT_GROUP_GRID.y;
        ivec3 group = ivec3(rank % width, rank / width % height, rank / (width * height));
        // 水面の水平な列を同じワープに寄せ、空の列でレイを展開しない
    #ifdef PUDDLE_REFLECT
            cell = group * WATER_REFLECT_GROUP_SIDE + ivec3(gl_LocalInvocationID.x, 0, gl_LocalInvocationID.y);
        }
        for (int y = 0; y < rows; y++, cell.y++) {
            registerWaterReflectCandidate(cell, sunDir, sunActive, puddle);
    #else
        ivec3 cell = group * WATER_REFLECT_GROUP_SIDE + ivec3(gl_LocalInvocationID.x, 0, gl_LocalInvocationID.y);
        for (int y = 0; y < WATER_REFLECT_GROUP_SIDE; y++, cell.y++) {
            registerWaterReflectCandidate(cell, sunDir, sunActive);
    #endif
        }
    }
#endif
}
