// composite25_a: ガラスの探索を測光の本体に展開するとリンクが長くなるため分ける
#define SSBO_FRAME_DATA_WRITE
//@include "/lib/common/uniforms.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/post/autofocus.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/common/uniforms.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/post/autofocus.glsl"
// END GENERATED includes

layout(local_size_x = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

void main() {
    frameData.focusDistance = updateFocus(clamp(frameTime, 0.0, 0.5));
}
