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
// 各レーンで上位を残してから併合する。光源リストへの登録順で同じレーンの次点を失わない
shared uvec3 rainFarCandidate[64 * RAIN_FAR_LIGHT_COUNT];
const uint RAIN_FAR_STRIDE = 64u * uint(RAIN_FAR_BANDS);
shared uint rainFarEnd[RAIN_FAR_STRIDE];

bool rainFarBetter(uvec3 a, uvec3 b) {
    return a.x > b.x || (a.x == b.x && a.y > b.y);
}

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
    if (!rainLayerActive() || rainAt(-RAIN_FAR_DISTANCE) <= 0.0) {
        if (lane == 0u) rainFar.count = 0u;
        return;
    }

    for (uint start = lane; start < RAIN_FAR_STRIDE; start += gl_WorkGroupSize.x) rainFarEnd[start] = start;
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
        // 画面の上に外れた街灯でも、光の届く足元が見えていれば候補に残す
        vec3 bottom = view - gbufferModelView[1].xyz * (light.posRadius.w - radius);
        if (-bottom.z > radius) {
            vec4 lower = rainFarBounds(bottom, radius);
            if (any(greaterThan(min(bounds.xy, lower.xy), vec2(1.0))) || any(lessThan(max(bounds.zw, lower.zw), vec2(0.0)))) continue;
        }
        ivec3 cell = ivec3(floor(light.posRadius.xyz));
        // 細かい窓の外から一覧に入るのは影パスが登録した設置光だけ
        if (isInVoxelVolume(cell) && getBlockLightIndex(fetchVoxelBlockId(cell)) == LIGHT_NONE) continue;
        // 同点を座標順に固定。窓の原点が動いてもセル同士の順は変わらない
        ivec3 rel = cell - VOXEL_HALF + 512;
        uint key = uint(rel.x + 1024 * (rel.y + 1024 * rel.z));
        uvec3 entry = uvec3(floatBitsToUint(power / (dist * dist)), key, i);
        uint band = uint(dist >= 32.0) + uint(dist >= 64.0);
        uint start = lane + band * gl_WorkGroupSize.x;
        uint end = rainFarEnd[start];
        uint slot = start;
        while (slot < end && !rainFarBetter(entry, rainFarCandidate[slot])) slot += RAIN_FAR_STRIDE;
        if (slot >= rainFarCandidate.length()) continue;
        if (end < rainFarCandidate.length()) end += RAIN_FAR_STRIDE;
        for (uint j = end - RAIN_FAR_STRIDE; j > slot; j -= RAIN_FAR_STRIDE)
            rainFarCandidate[j] = rainFarCandidate[j - RAIN_FAR_STRIDE];
        rainFarCandidate[slot] = entry;
        rainFarEnd[start] = end;
    }
    barrier();

    if (lane != 0u) return;
    uint written = 0u;
    for (uint first = 0u; first < RAIN_FAR_STRIDE; first += gl_WorkGroupSize.x) {
        for (int k = 0; k < RAIN_FAR_PER_BAND; k++) {
            uint best = first;
            uvec3 winner = uvec3(0u);
            for (uint i = first; i < first + gl_WorkGroupSize.x; i++) {
                if (i < rainFarEnd[i] && rainFarBetter(rainFarCandidate[i], winner)) {
                    best = i;
                    winner = rainFarCandidate[i];
                }
            }
            if (winner.x == 0u) break;
            vec4 light = globalLights.lights[winner.z].posRadius;
            vec4 sphere = vec4(voxelToPlayer(light.xyz), min(RAIN_FAR_LIGHT_RADIUS, light.w));
            rainFar.lights[written++] = RainFarLight(sphere, winner.z, abs(globalLights.lightPower[winner.z]), light.w);
            rainFarEnd[best] -= RAIN_FAR_STRIDE;
            for (uint j = best; j < rainFarEnd[best]; j += RAIN_FAR_STRIDE)
                rainFarCandidate[j] = rainFarCandidate[j + RAIN_FAR_STRIDE];
        }
    }
    rainFar.count = written;
#endif
}
