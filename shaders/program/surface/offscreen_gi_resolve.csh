#define OFFSCREEN_GI_RESOLVE
//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/surface/offscreen_gi.glsl"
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
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/frame_data.glsl"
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
#include "/lib/surface/offscreen_gi.glsl"
// END GENERATED includes

layout(local_size_x = 64) in;
const ivec3 workGroups = ivec3(64, 1, 1);

void main() {
#ifdef RAY_WATER_OFFSCREEN_GI_RESOLVE
    uint slot = gl_GlobalInvocationID.x;
    uvec4 entry = waterVoxelFace.faces[OFFSCREEN_GI_VALUES + slot];
    uint face = entry.z & 7u;
    uint surface = entry.z & OFFSCREEN_GI_SURFACE_MASK;
    if (offscreenGiState(entry, entry.xy, surface, offscreenGiAge(entry)) == 0u) return;

    // キーの Y は 12 bit の剰余で、ここではボクセルを読まず隣のキーを作るだけなので符号を戻さない
    uint y = (entry.x >> 26u) | ((entry.y >> 26u) << 6u);
    ivec3 worldCell = ivec3(int(entry.x << 6u) >> 6, int(y), int(entry.y << 6u) >> 6);
    ivec2 axes = offscreenGiAxes(int(face >> 1u));
    vec4 values[9];
    float peak = 0.0;
    for (int row = 0; row < 3; ++row) {
        for (int column = 0; column < 3; ++column) {
            ivec3 cell = worldCell;
            cell[axes.x] += column - 1;
            cell[axes.y] += row - 1;
            uvec2 key = offscreenGiKey(cell);
            uvec4 neighbor = waterVoxelFace.faces[OFFSCREEN_GI_VALUES + offscreenGiSlot(key, face)];
            uint state = offscreenGiState(neighbor, key, surface, offscreenGiAge(neighbor));
            float confidence = saturate(float(state) / OFFSCREEN_GI_WARMUP);
            vec3 delta = offscreenGiUnpack(neighbor.w) * confidence;
            values[row * 3 + column] = vec4(delta, confidence);
            peak = max(peak, maxOf(abs(delta)));
        }
    }
    // 3x3 に共通の指数を使い、屈折側は補間の後に一度だけ線形照度へ戻す
    uint exponent = (floatBitsToUint(peak) >> 23u) + 1u;
    float scale = uintBitsToFloat(exponent << 23u);
    for (int row = 0; row < 3; ++row) {
        uvec4 resolved = uvec4(0u, 0u, 0u, exponent);
        for (int column = 0; column < 3; ++column) {
            vec4 value = values[row * 3 + column];
            resolved[column] = packSnorm4x8(vec4(value.rgb / scale, value.a));
        }
        waterVoxelFace.faces[OFFSCREEN_GI_ROWS + 3u * slot + uint(row)] = resolved;
    }
#endif
}
