/*
 * composite22 (compute): 被写界深度の前景と背景の層と、前ボケの届く半径をタイルの周りへ広げた値
 * 同じパスの composite22 (fragment) より先に走り、Iris がその間にバリアを入れる
 * - 画素ごとに前景の層に入れる割合 (lib/post/dof.glsl dofNearShare) と層ごとのボケ半径、MB の後の色に割合を掛けた前景の色を書く。
 *   fragment がミップで読み、色の範囲と深度の範囲を揃える (1 画素の深度で粗いミップの色の半径を決めると、
 *   前景と背景の混ざった色が前景の半径で配られてモザイクに見えた)
 * - 1 つのワークグループが 1 タイル。周りのタイル (composite18) の前ボケの半径が、このタイルとの最短の距離に届くものの最大を書く。
 *   画素ごとに決まった数の点で探すと細い柵や葉を取りこぼし、前ボケが元の輪郭の形に切れた
 * post モジュール (lib/post)
 */
#define IMG_COLORIMG4
#define IMG_COLORIMG14
#define IMG_GI_RAW
//@include "/lib/buffers/slots.glsl"
//@include "/lib/post/dof.glsl"
//@include "/lib/common/glass_depth.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/ids/material_ids.glsl"
#ifdef DOF_TRACE_ACTIVE
    //@include "/lib/post/dof_background.glsl"
#endif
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
#ifdef DOF_TRACE_ACTIVE
    #include "/lib/post/dof_background.glsl"
#endif
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

// 手の印。前ボケ (負) にも背景 (正の上限まで) にもならない値
const float DOF_HAND_COC = 1e9;
const int APRON = DOF_TILE_SIZE + 2;

shared uint tileReach;
// タイルと周り 1 画素の符号付きのボケ半径
shared float apronCoc[APRON * APRON];

void main() {
    if (gl_LocalInvocationIndex == 0u) tileReach = 0u;
    ivec2 tile = ivec2(gl_WorkGroupID.xy);
    ivec2 tiles = dofTileCount();
    float maxRadius = dofNearLimit();
    ivec2 screen = ivec2(viewSize());
    for (int i = int(gl_LocalInvocationIndex); i < APRON * APRON; i += DOF_TILE_SIZE * DOF_TILE_SIZE) {
        ivec2 p = clamp(tile * DOF_TILE_SIZE + ivec2(i % APRON, i / APRON) - 1, ivec2(0), screen - 1);
        DofField field = dofField(p);
        float depth = texelFetch(depthtex0, field.sourceTexel, 0).r;
        apronCoc[i] = dofIsHand(field.sourceTexel, depth) ? DOF_HAND_COC : dofSignedCoc(field, dofDistance(dofDepth(field.sourceTexel, depth)), maxRadius);
    }
    barrier();

    // タイルの中心間で補間しても、前ボケの柔らかい縁と輪郭の外へ広げた 1 画素を取りこぼさない
    vec3 lca = dofAxialCa();
    float spacingLimit = DOF_SAMPLE_SPACING * viewHeight / REFERENCE_HEIGHT;
    float maxSpacing = max(spacingLimit, maxRadius * sqrt(PI / float(DOF_WIDE_SAMPLES)));
    float tilePad = 0.5 * float(DOF_TILE_SIZE);
    float edgePad = 0.5 * maxSpacing + 1.0;
    int reachTiles = 1 + int((maxRadius - min(lca.r, lca.b) + tilePad + edgePad) / float(DOF_TILE_SIZE));
    int side = 2 * reachTiles + 1;
    for (int i = int(gl_LocalInvocationIndex); i < side * side; i += DOF_TILE_SIZE * DOF_TILE_SIZE) {
        ivec2 source = tile + ivec2(i % side, i / side) - reachTiles;
        if (any(lessThan(source, ivec2(0))) || any(greaterThanEqual(source, tiles))) continue;
        float reach = imageLoad(STORE_DOF_TILES, source).r;
        vec2 gap = max(vec2((abs(source - tile) - 1) * DOF_TILE_SIZE) - tilePad, 0.0);
        if (reach > 0.0 && length(gap) <= reach + edgePad) atomicMax(tileReach, floatBitsToUint(reach));
    }

#ifdef DOF_TRACE_ACTIVE
    // タイル内の全スレッドが届く半径を決めてから、必要な所だけ材質を調べる
    barrier();
#endif
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (all(lessThan(texel, screen))) {
        ivec2 local = ivec2(gl_LocalInvocationID.xy) + 1;
        float coc = apronCoc[local.y * APRON + local.x];
        // 手はぼかさず、周りへも滲ませないので、どちらの層にも入れない (b = 手)
        vec4 layer = vec4(0.0, 0.0, 1.0, 0.0);
        if (coc != DOF_HAND_COC) {
            float nearCoc = max(-coc, 0.0);
            float share = dofNearShare(nearCoc);
            /*
             * 前景の層を周り 1 画素へ広げる。TAA の後の色は深度とずれていて、前景の輪郭の外側 1 画素に前景の色が残る。
             * そのまま背景の層に入れると、ぼけた前景の下に元の輪郭が細い線で残った
             */
            for (int y = -1; y <= 1; y++) {
                for (int x = -1; x <= 1; x++) {
                    float neighbor = apronCoc[(local.y + y) * APRON + local.x + x];
                    float neighborNear = neighbor == DOF_HAND_COC ? 0.0 : max(-neighbor, 0.0);
                    float neighborShare = dofNearShare(neighborNear);
                    if (neighborShare > share) {
                        share = neighborShare;
                        nearCoc = neighborNear;
                    }
                }
            }
            layer = vec4(share * nearCoc, (1.0 - share) * coc, 0.0, share);
        }
#ifdef DOF_TRACE_ACTIVE
        // 前景の被覆は層の a にもあるため、色の a はガラスの枠を正、奥のエンティティを負で記録する
        float marker = 0.0;
        if (uintBitsToFloat(tileReach) > DOF_TRACE_REACH.x * viewHeight && layer.b == 0.0) {
            ivec2 p = dofField(texel).sourceTexel;
            int mat = int(round(texelFetch(colortex5, p, 0).a * UNORM16_MAX)) & 255;
            if (layer.a == 0.0) {
                // 三人称のスキンは半透明パスが速度を消すため、表面の材質からも拾う
                bool entity = isMovingEntityMaterial(mat) && mat != MAT_LIGHTNING;
                marker = entity || texelFetch(TEX_VELOCITY, p, 0).a > 0.5 ? -1.0 : 0.0;
            } else if (decodeId8(texelFetch(colortex1, p, 0).a) == MAT_PLANT) {
                // 細い茎や花の裏は、追跡した面より隙間から見える画面の背景のほうが主画像に近い。手 (正) と分けて b の負値で印す
                layer.b = -layer.a;
            }
            #if TRANSLUCENT_BLOCK_MATERIAL > 0
            else if (isGlassMaterial(mat)) marker = layer.a;
            #endif
        }
        imageStore(STORE_DOF_LAYER, texel, layer);
        imageStore(STORE_DOF_NEAR, texel, vec4(texelFetch(colortex0, texel, 0).rgb * layer.a, marker));
#else
        imageStore(STORE_DOF_LAYER, texel, layer);
        imageStore(STORE_DOF_NEAR, texel, vec4(texelFetch(colortex0, texel, 0).rgb * layer.a, layer.a));
#endif
    }
#ifndef DOF_TRACE_ACTIVE
    barrier();
#endif
    if (gl_LocalInvocationIndex == 0u) imageStore(STORE_DOF_TILES, tile + ivec2(0, tiles.y), vec4(uintBitsToFloat(tileReach)));
}
