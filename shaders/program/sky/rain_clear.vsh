//@include "/lib/sky/rain_layer.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/common/samplers.glsl"
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/sky/rain_layer.glsl"
// END GENERATED includes

void main() {
#if defined RAIN_PARTICLE_LAYER && defined WORLD_OVERWORLD
    // 晴れにはフラグメントを起動せず、後の雨のブレンドとは描画同士の順序でそろえる
    if (rainLayerActive()) {
        gl_Position = ftransform();
        return;
    }
#endif
    gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
}
