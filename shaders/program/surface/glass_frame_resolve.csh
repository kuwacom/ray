#define IMG_COLORIMG4
#define GLASS_TRACE_RESOLVE
#define GLASS_FRAME_RESOLVE
#define REFLECTION_VOXEL_FACE_READ
#define TRACE_EMISSIVE_REFLECTION
#define TRACE_EMISSIVE_REFLECTION_ONLY
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/front_depth.glsl"
//@include "/lib/common/glass_depth.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/light/glass_coat.glsl"
//@include "/lib/surface/glass_frame.glsl"
#ifdef RAY_GLASS_FRAME_REFRACTION
    //@include "/lib/surface/glass_trace.glsl"
    #ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        //@include "/lib/light/emissive_reflection_shape.glsl"
    #endif
#endif
//@include "/lib/surface/water_refraction_trace.glsl"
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
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/common/front_depth.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/common/glass_depth.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/surface/glass_frame.glsl"
#ifdef RAY_GLASS_FRAME_REFRACTION
    #include "/lib/buffers/frame_data.glsl"
    #include "/lib/common/pre_exposure.glsl"
    #include "/lib/common/dimension.glsl"
    #include "/lib/common/noise.glsl"
    #include "/lib/common/water_waves.glsl"
    #include "/lib/common/water_glitter.glsl"
    #include "/lib/common/water_lod.glsl"
    #include "/lib/common/water_normal.glsl"
    #include "/lib/common/water.glsl"
    #include "/lib/buffers/light_bins.glsl"
    #include "/lib/common/water_columns.glsl"
    #include "/lib/common/shading_types.glsl"
    #include "/lib/surface/material.glsl"
    #include "/lib/surface/brdf.glsl"
    #include "/lib/light/block_data.glsl"
    #include "/lib/light/voxel_color.glsl"
    #include "/lib/light/voxel.glsl"
    #include "/lib/surface/glass_optics.glsl"
    #include "/lib/surface/glass_refraction.glsl"
    #include "/lib/common/exposure.glsl"
    #include "/lib/common/look_presets.glsl"
    #include "/lib/buffers/global_lights.glsl"
    #include "/lib/light/light_def.glsl"
    #include "/lib/light/emissive_reflection_shape.glsl"
    #include "/lib/light/floodfill.glsl"
    #include "/lib/settings/capabilities.glsl"
    #include "/lib/light/hand_pose.glsl"
    #include "/lib/common/frame_offset.glsl"
    #include "/lib/light/light_bins.glsl"
    #include "/lib/light/far_lights.glsl"
    #include "/lib/buffers/entity_tris.glsl"
    #include "/lib/light/entity_tri.glsl"
    #include "/lib/light/voxel_lod.glsl"
    #include "/lib/light/voxel_far.glsl"
    #include "/lib/light/trace.glsl"
    #include "/lib/light/light_select.glsl"
    #include "/lib/light/water_lamp.glsl"
    #include "/lib/surface/visible_emission.glsl"
    #include "/lib/light/hand_light.glsl"
    #include "/lib/surface/gi.glsl"
    #include "/lib/common/shadow_space.glsl"
    #include "/lib/common/glass_transfer.glsl"
    #include "/lib/common/water_refract.glsl"
    #include "/lib/common/shadow_volume.glsl"
    #include "/lib/surface/sun_shadow.glsl"
    #include "/lib/light/light_table_data.glsl"
    #include "/lib/light/light_table.glsl"
    #include "/lib/light/blocklight.glsl"
    #include "/lib/common/phase.glsl"
    #include "/lib/sky/cloud_styles.glsl"
    #include "/lib/sky/clouds.glsl"
    #include "/lib/common/celestial_shape.glsl"
    #include "/lib/common/polarizer.glsl"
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
    #include "/lib/sky/sh.glsl"
    #include "/lib/sky/sky_color.glsl"
    #include "/lib/surface/surface_lights.glsl"
    #include "/lib/buffers/surface_scratch.glsl"
    #include "/lib/surface/water_voxel_face.glsl"
    #include "/lib/surface/lighting.glsl"
    #include "/lib/surface/screen_trace.glsl"
    #include "/lib/surface/glass_trace.glsl"
    #ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    #endif
#endif
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/surface/screen_trace.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/common/celestial_shape.glsl"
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
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/surface/reflection.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/surface/composite_specular.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/surface/material_emission.glsl"
#include "/lib/surface/offscreen_gi.glsl"
#include "/lib/surface/water_shading.glsl"
#include "/lib/surface/water_refraction_trace.glsl"
// END GENERATED includes

#if defined RAY_GLASS_FRAME_REFRACTION && (defined GLASS_FRAME_SHARED_PASS == defined RAY_GLASS_FRAME_SHARED)
layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

bool glassTraceFrameHit(vec3 point, vec3 outward, int medium, int nextMedium, int nextBlock, out vec3 frameNormal) {
    int block = glassFrameInterface(outward, medium, nextMedium, isVoxelOpaque(nextBlock), frameNormal);
    return block != BLOCK_AIR && hasOuterGlassFrame(point, frameNormal, block);
}

#ifdef GLASS_FRAME_SHARED_PASS
bool glassTraceRulesOutFrame(ivec2 texel, ivec2 screen, vec4 surface, vec3 player, vec3 face) {
    ivec2 tile = texel / 2;
    ivec2 atlas;
    if (!glassTraceTile(tile, screen, atlas)) return false;
    int code = int(texelFetch(TEX_GLASS_TRACE, tile + ivec2(atlas.x, 0), 0).a);
    if ((code & GLASS_TRACE_NO_FRAME) == 0) return false;
    int lane = (code >> 3) & 3;
    ivec2 anchor = 2 * tile + ivec2(lane & 1, lane >> 1);
    if (anchor == texel) return true;

    vec4 anchorSurface = texelFetch(colortex5, anchor, 0);
    if (anchorSurface.a != surface.a || glassFaceAxis(octDecode(anchorSurface.rg)) != face) return false;
    float anchorDepth = texelFetch(depthtex0, anchor, 0).r;
    vec3 anchorPlayer = screenToPlayer(vec3((vec2(anchor) + 0.5) / viewSize(), anchorDepth));
    return abs(dot(anchorPlayer - player, face)) < GLASS_FACE_INSET + length(player) * 0.0002;
}
#endif

void main() {
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 screen = ivec2(viewSize());
    if (any(greaterThanEqual(texel, screen))) return;

    vec4 surface = texelFetch(colortex5, texel, 0);
    vec2 ids = unpack2x8(surface.a);
    int material = decodeId8(ids.x);
    if (!isGlassMaterial(material) && material != MAT_ICE && material != MAT_SLIME_HONEY) return;
    float depth = texelFetch(depthtex0, texel, 0).r;
    float opaqueDepth = texelFetch(depthtex1, texel, 0).r;
    if (depth >= opaqueDepth || isHandDepth(depth)) return;
    int flags = decodeId8(ids.y);
    int tint = translucentTintIndex(flags);
    int block = material == MAT_ICE ? BLOCK_ICE : tint > 0 ? BLOCK_WATER + tint - 1 : BLOCK_GLASS;
#ifdef RAY_GLASS_ANY_MIRROR
    if (isMirrorGlass(block)) return;
#endif
    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    vec3 player = screenToPlayer(vec3(uv, depth));
    vec3 normal = octDecode(surface.rg);
    vec3 face = glassFaceAxis(normal);
    vec3 point = playerToVoxel(player);
    // 枠の画素に残した霜と深度の印は既存のまま使い、手前の輪郭だけは元の色を残す
    if ((block == BLOCK_GLASS || block == BLOCK_GLASS_PANE) && (flags & STAINED_GLASS_DOF_BEHIND) == 0
        && hasOuterGlassFrame(point, face, block)) return;

#ifdef GLASS_FRAME_SHARED_PASS
    // 曲げる前の線もない画素では代表光線の判定を共有し、輪郭の近くだけ画素ごとの交点を見る
    if (glassTraceRulesOutFrame(texel, screen, surface, player, face)
        && texelFetch(TEX_WATER_BEHIND, texel, 0).a == texelFetch(TEX_FRAME_FREE_TERRAIN, texel, 0).a) return;
#endif
    if (!isInVoxelVolume(ivec3(floor(point - face * GLASS_FACE_INSET)))) return;
#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    GlassTrace hit = glassTracePath(player, normal, block);
#else
    float behindDistance = opaqueDepth < 1.0 ? length(screenToPlayer(vec3(uv, opaqueDepth))) - length(player) : WATER_SKY_PATH;
    GlassTrace hit = glassTracePath(player, normal, block, behindDistance);
#endif
    vec4 terrain = texelFetch(TEX_WATER_BEHIND, texel, 0);
    vec4 corrected = texelFetch(TEX_FRAME_FREE_TERRAIN, texel, 0);
    if (hit.stop == GLASS_TRACE_FRAME) {
        float alpha = GLASS_FRAME_COAT.a;
        float skyLm = unpack2x8(surface.b).y;
        vec3 light = shadeSecondaryHit(hit.player, hit.normal, srgbToLinear(GLASS_FRAME_COAT.rgb), skyLm, false);
        corrected = vec4(light * alpha, alpha) + corrected * (1.0 - alpha);
    } else if (terrain.a == corrected.a) return;

    // 同じ画素のラスタ像から枠のない地形に差し替える。雨やパーティクルは再投影しない
    vec4 translucent = imageLoad(STORE_TRANSLUCENT, texel);
    imageStore(STORE_TRANSLUCENT, texel, refractBehindLayer(translucent, terrain, corrected));
}
#else
layout(local_size_x = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);
void main() {}
#endif
