/* deferred7_a: 水たまりの光子を受け面のタイルへ積む */
#define SSBO_LIGHT_BINS_WRITE
#define SSBO_LIGHT_BINS_TILES
#define CAUSTIC_WATER_WRITER
#define PUDDLE_REFLECT_PASS
#define CAUSTIC_PUDDLE_WRITER
//@include "/lib/common/water_normal.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/caustic_deposit.glsl"
//@include "/lib/common/rain_impact.glsl"
//@include "/lib/surface/puddle_reflect_ground.glsl"
//@include "/lib/surface/puddle_reflect_source.glsl"
//@include "/lib/surface/puddle_reflect_trace.glsl"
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
#include "/lib/common/dimension.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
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
#include "/lib/common/encoding.glsl"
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
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/surface/reflector_shape.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/surface/caustic_deposit.glsl"
#include "/lib/sky/precipitation.glsl"
#include "/lib/common/rain_impact.glsl"
#include "/lib/surface/puddle.glsl"
#include "/lib/buffers/rain_roof.glsl"
#include "/lib/sky/precipitation_roof.glsl"
#include "/lib/surface/rain_wet.glsl"
#include "/lib/surface/puddle_reflect_ground.glsl"
#include "/lib/surface/puddle_reflect_source.glsl"
#include "/lib/surface/puddle_reflect_trace.glsl"
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
const ivec3 workGroups = ivec3(1, 1, 24);

#ifdef PUDDLE_REFLECT
const vec3 PUDDLE_UP = vec3(0.0, 1.0, 0.0);
const float PUDDLE_LAMP_NEAR = 0.05;
const float PUDDLE_CELESTIAL_BLUR = 0.65;
shared uint puddleCode;
shared int puddleCutoff;
shared LightInstance puddleLamp;
shared float puddleCloud;
shared vec3 puddleRays[256];

void depositPuddleGrid(ivec3 cell, bool directional, int lampSlot, LightSample sun, float sourceWeight, float threshold) {
    uint lane = gl_LocalInvocationIndex;
    uvec2 pi = gl_LocalInvocationID.xy;
    uint side = directional ? 16u : 8u;
    bool activeRay = all(lessThan(pi, uvec2(side)));
    float stepUv = 1.0 / float(side);
    vec2 uv = (vec2(pi) + 0.5) * stepUv;
    ivec3 worldCell = getCameraBlock() - VOXEL_HALF + cell;
    vec3 floorPos = voxelToPlayer(vec3(cell) + vec3(uv.x, 1.0, uv.y));
    vec2 pos = rainPatternPos(floorPos.xz);
    vec3 o = vec3(cell) + vec3(uv.x, PUDDLE_REFLECT_HEIGHT, uv.y);
    vec3 n, r;
    vec3 L = sun.direction;
    float lampDist = 0.0;
    LightInstance lamp = puddleLamp;
    if (activeRay) {
        vec2 g = puddleWaveGradient(pos, stepUv);
    #if PUDDLE_RIPPLE_MODE == 0
        g += rainRipples(pos, rainStrength * PUDDLE_RIPPLES);
    #endif
        n = normalize(vec3(-g.x, 1.0, -g.y));
    #ifdef PUDDLE_REFLECT_LAMPS
        if (!directional) {
            vec3 delta = lamp.posRadius.xyz - o;
            lampDist = length(delta);
            L = delta / max(lampDist, 1e-4);
        }
    #endif
        r = reflect(-L, n);
        puddleRays[lane] = r;
    }
    barrier();
    if (!activeRay) return;
    float cosI = dot(n, L);
    if (r.y <= REFLECTOR_MIN_COS || cosI <= 0.0 || L.y <= 0.0) return;
    float gain = puddleReflectExposure(floorPos) * smoothstep(threshold - 0.5 * PUDDLE_SHORE, threshold + 0.5 * PUDDLE_SHORE, puddleNoise(pos));
    if (gain <= 0.0) return;

    float maxPath = PUDDLE_REFLECT_DISTANCE;
    float discRadius = sun.angularSize * PUDDLE_CELESTIAL_BLUR;
    vec3 incident = vec3(0.0);
    uint lampFlags = 0u;
    float lampSkipEnd = 0.0;
#ifdef PUDDLE_REFLECT_SUN
    if (directional) {
        float visibility = reflectorSunVisibility(voxelToPlayer(o), PUDDLE_UP);
        incident = sun.irradiance * (REFLECTOR_SUN_STRENGTH * visibility * puddleCloud);
    }
#endif
#ifdef PUDDLE_REFLECT_LAMPS
    if (!directional) {
        maxPath = min(maxPath, lamp.posRadius.w - lampDist);
        if (maxPath <= 0.0) return;
        incident = lamp.colorSize.rgb * (lightEmissionGate(lamp, o) * REFLECTOR_BLOCKLIGHT_STRENGTH);
        if (maxOf(incident) <= 0.0) return;
        lampFlags = reflectorLampTraceFlags(lamp, lampSlot >= PUDDLE_REFLECT_HAND_START, lampSkipEnd);
        discRadius = lightSourceSize(lamp) / max(lampDist, PUDDLE_LAMP_NEAR);
    }
#endif
    if (maxOf(incident) <= 0.0) return;
    // 往路と受け面までを同じトレースに通し、遮蔽処理のインライン展開を一度にする
    vec3 hn, transmit;
    float path;
    for (int leg = directional ? 1 : 0; leg < 2; leg++) {
        bool toLamp = leg == 0;
        path = tracePuddleSegment(o, toLamp ? L : r, toLamp ? lampDist : maxPath, toLamp,
                                 toLamp ? lampFlags : reflectorTraceFlags(), toLamp ? lampDist - lampSkipEnd : maxPath,
                                 transmit, hn);
        if (toLamp) {
            if (path >= 0.0) return;
            incident *= transmit;
        }
    }
    if (path < 0.0) return;
    int axis = reflectorCausticAxis(hn);
    if (axis < 0) return;
    vec3 hv = o + r * path;
    float fade = 1.0 - smoothstep(PUDDLE_REFLECT_DISTANCE - PUDDLE_REFLECT_FADE, PUDDLE_REFLECT_DISTANCE, path);
    fade *= voxelEdgeFade(hv, REFLECTOR_VOLUME_FADE) * sourceWeight;
#ifdef PUDDLE_REFLECT_LAMPS
    if (!directional) {
        float nearDist = max(lampDist, PUDDLE_LAMP_NEAR);
        fade *= lightFalloff(lampDist + path, lamp.posRadius.w) * sqr((nearDist + path) / nearDist);
    }
#endif
#if PUDDLE_RIPPLE_MODE == 1 && PUDDLE_RIPPLE_COUNT > 0
    // 8〜16 点の格子で 3〜5 cm の輪は解像できない。法線の分散を反射角の広がりに移す
    discRadius = sqrt(sqr(discRadius) + 4.0 * puddleSlopeVar());
#endif
    float fresnel = mix(PUDDLE_WATER_F0, 1.0, pow5(1.0 - cosI));
    vec3 e = incident * transmit * (cosI * fresnel * sqr(stepUv) * reflectorCausticUnit() * fade * gain);

    // グループ端では逆向きの隣を使い、波をもう一度評価しない
    int su = pi.x == side - 1u ? -1 : 1;
    int sv = pi.y == side - 1u ? -1 : 1;
    vec3 xu = causticOnPlane(o + vec3(float(su) * stepUv, 0.0, 0.0), puddleRays[int(lane) + su], axis, hv[axis]);
    vec3 xv = causticOnPlane(o + vec3(0.0, 0.0, float(sv) * stepUv), puddleRays[int(lane) + sv * 16], axis, hv[axis]);
    xu = hv + float(su) * (xu - hv);
    xv = hv + float(sv) * (xv - hv);
    uvec3 world = uvec3(worldCell);
    uint seed = pcgHash(world.x ^ pcgHash(world.y ^ pcgHash(world.z)) ^ (uint(!directional) << 16u) ^ (pi.x << 8u) ^ pi.y);
    const int lodLevel = 0;
    causticDeposit(hv, hn, axis, 0, xu, xv, e, -r, 2.0 * discRadius * path, seed CAUSTIC_LOD_ARG);
}
#endif

void main() {
#ifdef PUDDLE_REFLECT
    uint index = gl_WorkGroupID.z;
    if (index >= PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_COUNT)) return;

    uint lane = gl_LocalInvocationIndex;
    if (lane == 0u) {
        uint total = 0u;
        uint offset = 0u;
        int ring;
        for (ring = 0; ring < PUDDLE_REFLECT_RANGE; ring++) {
            uint count = PUDDLE_REFLECT_ENTRY(PUDDLE_REFLECT_RING_START + ring);
            if (total + count > uint(PUDDLE_REFLECT_CELLS)) break;
            if (index >= total && index < total + count) offset = uint(PUDDLE_REFLECT_LIST_START + ring * PUDDLE_REFLECT_CELLS) + index - total;
            total += count;
        }
        puddleCode = offset == 0u ? 0u : PUDDLE_REFLECT_ENTRY(offset);
        puddleCutoff = ring;
    }
    barrier();
    uint code = puddleCode;
    if (code == 0u) return;
    ivec3 cell = puddleReflectCell(code & PUDDLE_REFLECT_CELL_MASK);
    int lampSlot = int((code >> PUDDLE_REFLECT_LAMP_SHIFT) & PUDDLE_REFLECT_LAMP_MASK);
    LightSample sun = noLight();
    bool sunActive = (code & PUDDLE_REFLECT_SUN_BIT) != 0u;
#ifdef PUDDLE_REFLECT_SUN
    if (sunActive) sun = getCelestialLight();
#endif
    if (lane == 0u) {
        puddleLamp = LightInstance(vec4(0.0), vec4(0.0));
        puddleCloud = 0.0;
    #ifdef PUDDLE_REFLECT_LAMPS
        if (lampSlot != 0) {
            puddleLamp = lampSlot >= PUDDLE_REFLECT_HAND_START ? reflectorHandLight(lampSlot == PUDDLE_REFLECT_HAND_START)
                         : lightBinLight(lightBinIndex(cell), uint(lampSlot - 1));
        }
    #endif
    #ifdef PUDDLE_REFLECT_SUN
        if (sunActive) puddleCloud = getCloudShadow(voxelToPlayer(vec3(cell) + vec3(0.5, PUDDLE_REFLECT_HEIGHT, 0.5)));
    #endif
    }
    barrier();
    sunActive = sunActive && maxOf(sun.irradiance) > 0.0 && puddleCloud > 0.0;
    float cutoff = float(puddleCutoff);
    float weight = 1.0 - smoothstep(max(cutoff - PUDDLE_REFLECT_FADE, 0.0), cutoff, reflectorCausticSourceDistance(cell));
    // 上面の水位は光源と光子の刻みによらないため、光源ごとのループの外で決める
    float growth = puddleReflectGrowth();
    float threshold = puddleReflectThreshold(int((code >> PUDDLE_REFLECT_KIND_SHIFT) & 7u), growth);
    for (int source = sunActive ? -1 : 0; source < int(lampSlot != 0); source++) {
        depositPuddleGrid(cell, source < 0, lampSlot, sun, weight * growth, threshold);
        barrier();
    }
#endif
}
