/* deferred7: 露天の上面のうち、光を返せる水たまりだけを距離帯に登録する */
#define SSBO_LIGHT_BINS_WRITE
#define PUDDLE_REFLECT_PASS
//@include "/lib/common/frame_offset.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/common/rain_impact.glsl"
//@include "/lib/surface/puddle_reflect_ground.glsl"
//@include "/lib/surface/puddle_reflect_source.glsl"
//@include "/lib/surface/puddle_reflect_trace.glsl"
//@include "/lib/surface/reflector_light.glsl"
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
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/sky/precipitation.glsl"
#include "/lib/common/rain_impact.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/surface/puddle.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/buffers/rain_roof.glsl"
#include "/lib/sky/precipitation_roof.glsl"
#include "/lib/surface/rain_wet.glsl"
#include "/lib/surface/puddle_reflect_ground.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/surface/puddle_reflect_source.glsl"
#include "/lib/surface/puddle_reflect_trace.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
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
#include "/lib/post/telescope.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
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
// END GENERATED includes

layout(local_size_x = 32) in;
const ivec3 workGroups = ivec3(432, 1, 1);

#ifdef PUDDLE_REFLECT
#ifdef PUDDLE_REFLECT_LAMPS
int puddleCandidateLamp(ivec3 cell, vec3 center, out vec4 bounds) {
    if (REFLECTOR_BLOCKLIGHT_STRENGTH <= 0.0) return 0;
    int bin;
    int slots[REFLECTOR_CAUSTIC_LIGHTS];
    reflectorCausticLampSlots(cell, bin, slots);
    if (slots[0] >= 0) {
        bounds = lightBinLight(bin, uint(slots[0])).posRadius;
        return slots[0] + 1;
    }
    for (int j = 0; j < REFLECTOR_HANDS; j++) {
        LightInstance lamp = reflectorHandLight(j == 0);
        if (maxOf(lamp.colorSize.rgb) <= 0.0 || lamp.posRadius.y <= center.y || distance(lamp.posRadius.xyz, center) >= lamp.posRadius.w) continue;
        bounds = lamp.posRadius;
        return PUDDLE_REFLECT_HAND_START + j;
    }
    return 0;
}
#endif
#endif

void main() {
#ifdef PUDDLE_REFLECT
    if (!puddleReflectWet()) return;
    uint word = gl_WorkGroupID.x;
    uint lane = gl_LocalInvocationIndex;
    uint bit = (word << 5u) + lane;
    uint mask = PUDDLE_REFLECT_ENTRY(uint(PUDDLE_REFLECT_MASK_START) + (bit >> 3u));
    uint tag = (mask >> (4u * (lane & 7u))) & 15u;
    if (tag == 0u) return;
    uint kind = tag - 1u;
    ivec3 cell = puddleReflectCell(bit);
    int ring = int(reflectorCausticSourceDistance(cell));
    if (ring >= PUDDLE_REFLECT_RANGE || fetchVoxelHasWaterSurface(cell) || fetchVoxelHasWaterSurface(cell + ivec3(0, 1, 0))) return;

    vec3 center = vec3(cell) + vec3(0.5, PUDDLE_REFLECT_HEIGHT, 0.5);
    vec3 sunDir = vec3(0.0);
    uint sources = 0u;
    const uint SUN = 1u;
    const uint LAMP = 2u;
#ifdef PUDDLE_REFLECT_SUN
    sunDir = getShadowLightDir();
    if (sunDir.y > REFLECTOR_MIN_COS && REFLECTOR_SUN_STRENGTH > 0.0 && maxOf(frameData.shadowLightIrradiance.rgb) > 0.0) sources |= SUN;
#endif
    vec4 bounds = vec4(0.0);
    int lamp = 0;
#ifdef PUDDLE_REFLECT_LAMPS
    lamp = puddleCandidateLamp(cell, center, bounds);
    if (lamp != 0) sources |= LAMP;
#endif
    if (sources == 0u) return;

    float threshold = puddleReflectThreshold(int(kind), puddleReflectGrowth()) - 0.5 * PUDDLE_SHORE;
    uint selected = 0u;
    for (int i = 0; i < 5 && sources != 0u; i++) {
        vec2 corner = i == 0 ? vec2(0.0) : vec2((i & 1) == 0 ? -1.0 : 1.0, i < 3 ? -1.0 : 1.0);
        vec3 q = center + 0.45 * vec3(corner.x, 0.0, corner.y);
        vec3 floorPos = voxelToPlayer(q) - vec3(0.0, REFLECTOR_FACE_OFFSET, 0.0);
        if (puddleReflectExposure(floorPos) <= 0.0 || puddleNoise(rainPatternPos(floorPos.xz)) <= threshold) continue;
        for (uint source = SUN; source <= LAMP; source <<= 1u) {
            if ((sources & source) == 0u) continue;
            vec3 L = sunDir;
            float maxPath = PUDDLE_REFLECT_DISTANCE;
            if (source == LAMP) {
                vec3 delta = bounds.xyz - q;
                float d = length(delta);
                maxPath = min(maxPath, bounds.w - d);
                if (maxPath <= 0.0) continue;
                L = delta / d;
            }
            const float PROBE_SPREAD = 0.04;
            vec3 ray = vec3(-L.x, L.y, -L.z) + PROBE_SPREAD * vec3(corner.x, 0.0, corner.y);
            vec3 through, normal;
            float hit = tracePuddleSegment(q, normalize(ray), maxPath, false, 0u, maxPath, through, normal);
            if (hit < 0.0 || normal == vec3(0.0)) continue;
            selected |= source;
            sources &= ~source;
        }
    }
    if (selected == 0u) return;
    atomicAdd(PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_COUNT), 1u);
    uint slot = atomicAdd(PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_RING_START + ring), 1u);
    if (slot < uint(PUDDLE_REFLECT_CELLS)) {
        uint code = bit | (kind << PUDDLE_REFLECT_KIND_SHIFT);
        if ((selected & SUN) != 0u) code |= PUDDLE_REFLECT_SUN_BIT;
        if ((selected & LAMP) != 0u) code |= uint(lamp) << PUDDLE_REFLECT_LAMP_SHIFT;
        PUDDLE_REFLECT_ENTRY(uint(PUDDLE_REFLECT_LIST_START + ring * PUDDLE_REFLECT_CELLS) + slot) = code;
    }
#endif
}
