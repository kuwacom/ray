/*
 * composite18 (compute): 被写界深度の前ボケが届く半径の、タイル (DOF_TILE_SIZE 四方) ごとの最大
 * 1 つのワークグループが 1 タイル。composite22 の compute が周りのタイルへ広げる (別のパスにして Iris にバリアを入れさせる)
 * 深度とピントの距離 (前フレームの値) だけを使うので、色の決まる前に走れる
 * post モジュール (lib/post)
 */
#define IMG_GI_RAW
//@include "/lib/buffers/slots.glsl"
//@include "/lib/post/dof.glsl"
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
#include "/lib/common/constants.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/common/glass_depth.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/post/post_constants.glsl"
#include "/lib/post/lens_presets.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/post/camera_exposure.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/post/camera.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/post/sampling.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/post/bloom.glsl"
#include "/lib/post/velocity.glsl"
#include "/lib/post/lens_optics.glsl"
#include "/lib/post/dof.glsl"
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

shared uint tileReach;

void main() {
    if (gl_LocalInvocationIndex == 0u) tileReach = 0u;
    barrier();
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (all(lessThan(texel, ivec2(viewSize())))) {
        DofField field = dofField(texel);
        float depth0 = texelFetch(depthtex0, field.sourceTexel, 0).r;
        // 手はぼかさず、周りへも広げない
        if (!dofIsHand(field.sourceTexel, depth0)) {
            float coc = dofSignedCoc(field, dofDistance(dofDepth(field.sourceTexel, depth0)), dofMaxRadius());
            // 軸上色収差で赤と青は緑より前ボケの側に広がる。正の浮動小数のビットは値と同じ順に並ぶ
            vec3 lca = dofAxialCa();
            atomicMax(tileReach, floatBitsToUint(max(-(coc + min(lca.r, lca.b)), 0.0)));
        }
    }
    barrier();
    if (gl_LocalInvocationIndex == 0u) imageStore(STORE_DOF_TILES, ivec2(gl_WorkGroupID.xy), vec4(uintBitsToFloat(tileReach)));
}
