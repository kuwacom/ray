// 灯りを画面全体で一度だけ選び、光の届く範囲の投影を composite4 へ渡す
#define SSBO_RAIN_FAR_WRITE
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/buffers/rain_far.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/sky/rain_far_range.glsl"
//@include "/lib/sky/rain_layer.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/buffers/global_lights.glsl"
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/buffers/rain_far.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/sky/precipitation.glsl"
#include "/lib/sky/rain_far_range.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/sky/rain_layer.glsl"
// END GENERATED includes

layout(local_size_x = 64) in;
const ivec3 workGroups = ivec3(1, 1, 1);

#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS
shared float rainFarScore[64];
shared RainFarLight rainFarCandidate[64];

vec4 rainFarBounds(vec3 viewPos, float radius) {
    float z = -viewPos.z;
    vec2 projection = vec2(gbufferProjection[0][0], gbufferProjection[1][1]) * 0.5;
    vec2 center = projection * (viewPos.xy / z) + 0.5;
    // 奥行きの変化も含めて外接矩形を取る。球に入るタイルを斜めの画面端で捨てない
    vec2 extent = projection * (radius * (abs(viewPos.xy) + z) / (z * (z - radius)));
    return vec4(center - extent, center + extent);
}
#endif

void main() {
#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS
    uint lane = gl_LocalInvocationIndex;
    if (!rainLayerActive() || biome_precipitation != 1) {
        if (lane == 0u) rainFar.count = 0u;
        return;
    }

    float score = 0.0;
    uint count = globalLightCount();
    for (uint i = lane; i < count; i += gl_WorkGroupSize.x) {
        // 揺らぎの前の設置光で選ぶ。火花や落とした品で候補が入れ替わらないようにする
        float power = abs(globalLights.lightPower[i]);
        if (power <= 0.0) continue;
        LightInstance light = globalLights.lights[i];
        vec3 player = voxelToPlayer(light.posRadius.xyz);
        vec3 view = playerToView(player);
        float radius = min(RAIN_FAR_LIGHT_RADIUS, light.posRadius.w);
        float dist = length(view);
        if (dist < RAIN_STREAK_RANGE.x || dist > RAIN_FAR_DISTANCE + radius || -view.z <= radius) continue;
        vec4 bounds = rainFarBounds(view, radius);
        if (any(greaterThan(bounds.xy, vec2(1.0))) || any(lessThan(bounds.zw, vec2(0.0)))) continue;
        ivec3 cell = ivec3(floor(light.posRadius.xyz));
        if (!isInVoxelVolume(cell) || getBlockLightIndex(fetchVoxelBlockId(cell)) == LIGHT_NONE) continue;
        float candidate = power / (dist * dist);
        if (candidate <= score) continue;
        score = candidate;
        rainFarCandidate[lane] = RainFarLight(bounds, vec4(player, radius), i);
    }
    rainFarScore[lane] = score;
    barrier();

    if (lane != 0u) return;
    uint written = 0u;
    for (; written < uint(RAIN_FAR_LIGHT_COUNT); written++) {
        uint best = 0u;
        for (uint i = 1u; i < gl_WorkGroupSize.x; i++) {
            if (rainFarScore[i] > rainFarScore[best]) best = i;
        }
        if (rainFarScore[best] <= 0.0) break;
        rainFar.lights[written] = rainFarCandidate[best];
        rainFarScore[best] = 0.0;
    }
    rainFar.count = written;
#endif
}
