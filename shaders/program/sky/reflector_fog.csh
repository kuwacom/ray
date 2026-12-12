/*
 * composite_b (compute): 反射光の光芒 (lib/sky/reflector_fog.glsl、REFLECTOR_FOG / REFLECTOR_WATER_FOG) を VL の低解像度の画素ごとに求める
 * sky モジュール (lib/sky)
 *
 * 結果はこのフレームに composite1_a (fog_march.csh) が書く VL の枠 (偶数フレームは colorimg12、奇数フレームは fogHistoryImg の左上) に置き、
 * composite1_a が同じ画素を読んで内散乱に足してから時間蓄積する。その枠は前々フレームの値で、composite1_a が上書きするまで誰も読まない
 * fog_march と 1 本にすると反射光の本体の分だけリンクが伸びた (GTX 1070、重い設定で composite1_a が 1.4 -> 11.8 s)
 * VL の画素はすべて毎フレーム書く (反射光の無い画素は 0)。composite1_a は読む条件をこのプログラムが動く条件 (gen_wrappers.py) とそろえる
 */
// このプログラムで書く image (lib/buffers/images.glsl。宣言は 8 個まで)
#define IMG_COLORIMG12
#define IMG_FOG_HISTORY
// 反射光の光芒は面の模様と再反射を持たない軽い版 (lib/surface/reflector_light.glsl の reflectorFootprint)
#define REFLECTOR_LIGHT_LITE
#define TRACE_REFLECTOR_GLASS_EDGE
//@include "/lib/common/common.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    //@include "/lib/common/glass_depth.glsl"
#endif
//@include "/lib/common/noise.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/sky/fog.glsl"
//@include "/lib/sky/reflector_fog.glsl"
//@include "/lib/common/pre_exposure.glsl"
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
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/color.glsl"
    #include "/lib/common/gbuffer.glsl"
    #include "/lib/ids/material_ids.glsl"
    #include "/lib/common/glass_depth.glsl"
#endif
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/polarizer.glsl"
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
#include "/lib/sky/sky_color.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/sky/precipitation.glsl"
#include "/lib/sky/volumetrics.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/surface/reflector_shape.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/sky/reflector_fog.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
#if VL_RES == 1
    const vec2 workGroupsRender = vec2(1.0, 1.0);
#elif VL_RES == 2
    const vec2 workGroupsRender = vec2(0.5, 0.5);
#else
    const vec2 workGroupsRender = vec2(0.25, 0.25);
#endif

void main() {
    ivec2 lowTexel = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(lowTexel, vlLowResSize()))) return;
    vec3 scatter = vec3(0.0);
#if defined REFLECTOR_FOG || defined REFLECTOR_WATER_FOG
    // 空気中と水中 (fog_march と同じ視線と距離)
    if (isEyeInWater <= 1) {
        ivec2 texel = vlSampleTexel(lowTexel);
        float depth = texelFetch(depthtex0, texel, 0).r;
#if TRANSLUCENT_BLOCK_MATERIAL > 0
        if (isEyeInWater == 0) depth = glassBackgroundDepth(texel, depth);
#endif
        vec2 uv = (vec2(texel) + 0.5) / viewSize();
        bool isSky = depth >= 1.0;
        vec3 playerPos = screenToPlayer(vec3(uv, isSky ? 1.0 : fixHandDepth(depth)));
        float dist = isSky ? fogRenderDistance() : length(playerPos);
        scatter = reflectorFogScatter(normalize(playerPos), dist, blueNoise(lowTexel).ab, isEyeInWater == 1);
    }
#endif
    vec4 v = vec4(hdrToStore(scatter), 0.0);
    if (vlWritesColortex12()) imageStore(colorimg12, lowTexel, v);
    else imageStore(fogHistoryImg, lowTexel, v);
}
