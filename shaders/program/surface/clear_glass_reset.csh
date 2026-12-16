#define SSBO_CLEAR_GLASS
#define SSBO_WATER_BEHIND_GLASS
#define SSBO_SURFACE_LAYERS_WRITE
//@include "/lib/buffers/clear_glass.glsl"
#ifndef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    //@include "/lib/buffers/water_behind_glass.glsl"
#endif
//@include "/lib/common/transforms.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/common.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/surface_layers.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/buffers/clear_glass.glsl"
#ifndef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    #include "/lib/common/encoding.glsl"
    #include "/lib/buffers/water_behind_glass.glsl"
#endif
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

void main() {
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
#if RAY_BLOCK_REFLECTIONS >= 2
    if (all(lessThan(texel, ivec2(viewSize())))) surfaceLayers.pixels[clearGlassIndex(texel)] = 0u;
#endif
#ifndef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    if (all(lessThan(texel, ivec2(viewSize())))) surfaceLayers.pixels[waterBehindGlassIndex(texel)] = 0u;
#endif
}
