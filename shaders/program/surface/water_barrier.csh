/*
 * composite2_a (compute): 何もしない。Iris は compute を走らせたパスの後に glMemoryBarrier (image・テクスチャの読み・SSBO) を出すので、
 * composite1 の fragment が imageStore で書いた水の値 (STORE_SURFACE_MIRROR / STORE_WATER_SUNVIS、lib/buffers/slots.glsl) を
 * composite2 が sampler で読む前の同期に使う。バリアはそれより前の全ての書きに効く
 * ガラスの反射コートが有効な時だけ、リンクの時間を抑えるため水のきらめきもここで計算する (ネザーを除く)
 * surface モジュール (lib/surface)
 */
#define IMG_WATER_GLINT
#define SSBO_WATER_BEHIND_GLASS
//@include "/lib/settings.glsl"
#ifdef RAY_WATER_GLINT_SPLIT
    //@include "/lib/buffers/images.glsl"
    //@include "/lib/buffers/slots.glsl"
    //@include "/lib/common/front_depth.glsl"
    //@include "/lib/common/gbuffer.glsl"
    //@include "/lib/common/jitter.glsl"
    //@include "/lib/common/water.glsl"
    //@include "/lib/common/water_glitter.glsl"
    //@include "/lib/common/water_lod.glsl"
    //@include "/lib/surface/composite_specular.glsl"
    //@include "/lib/surface/water_shading.glsl"
    #if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
        //@include "/lib/buffers/water_behind_glass.glsl"
    #endif
#endif
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#ifdef RAY_WATER_GLINT_SPLIT
    #include "/lib/buffers/images.glsl"
    #include "/lib/common/samplers.glsl"
    #include "/lib/buffers/slots.glsl"
    #include "/lib/common/constants.glsl"
    #include "/lib/common/math.glsl"
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/uniforms.glsl"
    #include "/lib/common/transforms.glsl"
    #include "/lib/ids/material_ids.glsl"
    #include "/lib/common/front_depth.glsl"
    #include "/lib/common/color.glsl"
    #include "/lib/common/gbuffer.glsl"
    #include "/lib/common/jitter.glsl"
    #include "/lib/common/dimension.glsl"
    #include "/lib/common/noise.glsl"
    #include "/lib/buffers/frame_data.glsl"
    #include "/lib/common/water_waves.glsl"
    #include "/lib/common/water_glitter.glsl"
    #include "/lib/common/water_lod.glsl"
    #include "/lib/common/water_normal.glsl"
    #include "/lib/common/water.glsl"
    #include "/lib/common/polarizer.glsl"
    #include "/lib/common/pre_exposure.glsl"
    #include "/lib/common/shading_types.glsl"
    #include "/lib/ids/block_ids.glsl"
    #include "/lib/surface/material.glsl"
    #include "/lib/surface/brdf.glsl"
    #include "/lib/common/frame_offset.glsl"
    #include "/lib/common/look_presets.glsl"
    #include "/lib/common/voxel_space.glsl"
    #include "/lib/surface/gi.glsl"
    #include "/lib/common/exposure.glsl"
    #include "/lib/buffers/block_data.glsl"
    #include "/lib/buffers/global_lights.glsl"
    #include "/lib/ids/entity_ids.glsl"
    #include "/lib/ids/light_ids.glsl"
    #include "/lib/ids/reflector_ids.glsl"
    #include "/lib/ids/id_decode.glsl"
    #include "/lib/light/block_data.glsl"
    #include "/lib/light/light_def.glsl"
    #include "/lib/light/emissive_reflection_shape.glsl"
    #include "/lib/light/voxel_read.glsl"
    #include "/lib/light/voxel_color.glsl"
    #include "/lib/light/voxel.glsl"
    #include "/lib/light/floodfill.glsl"
    #include "/lib/settings/capabilities.glsl"
    #include "/lib/light/hand_pose.glsl"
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
    #include "/lib/common/joint_bilateral.glsl"
    #include "/lib/surface/screen_trace.glsl"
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
    #if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
        #include "/lib/buffers/surface_layers.glsl"
        #include "/lib/buffers/water_behind_glass.glsl"
    #endif
#endif
// END GENERATED includes

#ifdef RAY_WATER_GLINT_SPLIT
layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);
#else
layout(local_size_x = 1, local_size_y = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);
#endif

void main() {
#ifdef RAY_WATER_GLINT_SPLIT
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (isEyeInWater == 1 || any(greaterThanEqual(texel, ivec2(viewSize())))) return;
    float depth = texelFetch(depthtex0, texel, 0).r;
    float opaqueDepth = texelFetch(depthtex1, texel, 0).r;
    if (depth >= opaqueDepth) return;
    vec3 N;
    vec2 lm;
    int material;
    decodeTranslucentData(texelFetch(colortex5, texel, 0), N, lm, material);
    if (isFrontHandDepth(depth, material) || !isReflectiveTranslucent(material)) return;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    readWaterBehindGlass(texel, opaqueDepth, depth, N, lm, material);
#endif
    if (material != MAT_WATER) return;

    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    vec3 p = screenToPlayer(vec3(uv, depth));
    vec3 eyeRay = p - gbufferModelViewInverse[3].xyz;
    float dist = length(eyeRay);
    vec3 V = -eyeRay / max(dist, 1e-4);
    vec3 face = abs(N.y) >= 0.5 ? vec3(0.0, sign(N.y), 0.0) : waterSideFaceNormal(N);
    if (dot(face, V) < 0.0) N = -N;
    if (N.y <= 0.5) return;

    // 合成と同じ面・足跡で計算しないと、鏡面の粗さときらめく位置がずれる
    WaterSea sea = waterSeaState(lm.y);
    float noVGeo = abs(V.y);
    WaterLod lod = waterLod(sea, dist, noVGeo);
    if (lod.heights <= 0.0) return;
    vec2 worldXZ = p.xz + cameraPosition.xz;
    vec4 waves = waterWaveSum(sea, worldXZ, 0, 3, lod.footprint);
    vec2 crestGrad;
    float ripple = waterGlintPatch(vec3(sea.amp[0], sea.amp[1], sea.amp[2]), vec2(sea.amp[GLINT_SHORT_FIRST], sea.amp[GLINT_SHORT_FIRST + 1]),
        worldXZ, lod.footprint, waves.xyz, crestGrad);
    float lightAlpha = sqrt(sqr(WATER_SUN_ROUGHNESS) + lod.unresolved.x + lod.pixelSlopeVar);
    float sunAlpha = sqrt(sqr(lightAlpha) + (ripple - 1.0) * lod.unresolved.x);
    vec2 glintPos = screenToPlayer(vec3(removeTaaJitter(uv), depth)).xz + cameraPosition.xz;
    float glitter = waterGlitter(glintPos, N, V, unshadowedSun().direction, sqr(sunAlpha), lod.unresolved * ripple,
        dist * 2.0 / (gbufferProjection[1][1] * viewSize().y), noVGeo, crestGrad);
    if (!waterGlintFinite(glitter)) glitter = 1.0;

    vec4 sparkle = imageLoad(STORE_WATER_GLINT_ALPHA, texel);
    vec4 velocity = imageLoad(STORE_WATER_GLINT_GAIN, texel);
    sparkle.a = sunAlpha;
    const float fp16Max = 65504.0;
#if defined DOF_TRACE_ACTIVE && defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1
    // きらめきの保存先と重なる雨の逆深度は、速度が無効な水面に限り負のまま a へ退避する
    if (velocity.a == 0.0 && velocity.b < 0.0) velocity.a = velocity.b;
#endif
    velocity.b = min(glitter, fp16Max);
    imageStore(STORE_WATER_GLINT_ALPHA, texel, sparkle);
    imageStore(STORE_WATER_GLINT_GAIN, texel, velocity);
#endif
}
