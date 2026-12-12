#define IMG_COLORIMG13
//@include "/lib/buffers/images.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/sky/rain_layer.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/sky/rain_layer.glsl"
// END GENERATED includes

layout(local_size_x = RAIN_LAYER_TILE, local_size_y = RAIN_LAYER_TILE) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

void main() {
#if defined RAIN_PARTICLE_LAYER && defined WORLD_OVERWORLD
    if (!rainLayerActive()) return;
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(texel, ivec2(viewSize())))) return;
    // 粒がない画素に前フレームの雨や TAA 履歴を残さないよう、雨が降るフレームだけ透明に戻す
    imageStore(STORE_RAIN_LIT, texel, vec4(0.0));
#endif
}
