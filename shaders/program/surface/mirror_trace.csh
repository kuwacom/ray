/*
 * composite1.csh: 不透明・ガラスのフル解像度の鏡面 SSR とビーコンの像
 * 屈折や PCSS と同じ fragment で展開すると、極限で NVIDIA の最適化が打ち切られる
 */
#define IMG_GI_RAW
#define IMG_BLOCKLIGHT_AUX
#define SSBO_SPARK_SCREEN
#define SSBO_WATER_BEHIND_GLASS
//@include "/lib/buffers/slots.glsl"
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    //@include "/lib/buffers/water_behind_glass.glsl"
#endif
//@include "/lib/common/noise.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/sky/beacon_beam.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/material.glsl"
//@include "/lib/surface/reflection.glsl"
//@include "/lib/common/front_depth.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/glass_coat.glsl"
#ifdef RAY_GLASS_COAT_ACTIVE
    //@include "/lib/common/glass_depth.glsl"
#endif
//@include "/lib/surface/lighting.glsl"
#if defined FIREWORK_LIGHT && defined FIREWORK_GLOW
    //@include "/lib/surface/firework_reflection.glsl"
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
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    #include "/lib/common/uniforms.glsl"
    #include "/lib/buffers/surface_layers.glsl"
    #include "/lib/common/constants.glsl"
    #include "/lib/common/math.glsl"
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/transforms.glsl"
    #include "/lib/ids/material_ids.glsl"
    #include "/lib/buffers/water_behind_glass.glsl"
#endif
#include "/lib/common/uniforms.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/common.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/color.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/sky/atmosphere.glsl"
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
#include "/lib/common/look_presets.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/sky/beacon_beam_shape.glsl"
#include "/lib/sky/beacon_beam.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/front_depth.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/surface/gi.glsl"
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
#include "/lib/surface/surface_lights.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/surface/screen_trace.glsl"
#include "/lib/surface/reflection.glsl"
#ifdef RAY_GLASS_COAT_ACTIVE
    #include "/lib/common/glass_depth.glsl"
#endif
#if defined FIREWORK_LIGHT && defined FIREWORK_GLOW
    #include "/lib/buffers/firework_light.glsl"
    #include "/lib/light/firework_light.glsl"
    #include "/lib/buffers/surface_layers.glsl"
    #include "/lib/surface/spark_screen.glsl"
    #include "/lib/surface/firework_reflection.glsl"
#endif
// END GENERATED includes

#if REFLECTIONS > 0 || RAY_BLOCK_REFLECTIONS > 0
layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

/*
 * 鏡面の物の映り込みはフル解像度で辿り直す。composite.csh の半分の解像度を 2x2 で伸ばすと輪郭がぼけて角張る
 * 氷は粗さが MIRROR_ROUGHNESS 以上なので対象外。空・画面外・ボクセルの当たりは合成が半分の解像度から引く
 */
#ifdef RAY_GLASS_COAT_ACTIVE
vec4 traceMirror(vec2 uv, float depth, float dither, bool glass, bool water, vec3 normal, vec3 geoNormal, float blockLm, bool puddle, float coat) {
#else
vec4 traceMirror(vec2 uv, float depth, float dither, bool glass, bool water, vec3 normal, vec3 geoNormal, float blockLm, bool puddle) {
#endif
    vec3 viewPos = screenToView(vec3(uv, depth));
    vec3 playerPos = viewToPlayer(viewPos);
    float dist = length(playerPos);
    vec3 V = -playerPos / max(dist, 1e-4);
    bool side = abs(normal.y) < 0.5;
    vec3 faceRef = !water ? geoNormal : side ? waterSideFaceNormal(normal) : vec3(0.0, sign(normal.y), 0.0);
    vec3 Ng = dot(faceRef, V) < 0.0 ? -geoNormal : geoNormal;
    bool waterTop = water && isEyeInWater != 1 && !side;
    vec3 N = glass || water ? Ng : frontFacingNormal(normal, V, REFLECT_MIN_NOV);
    vec3 R = reflect(-V, water && isEyeInWater != 1 ? waterReflectNormal(N, V) : N);
    if (waterTop) R.y = abs(R.y);
    if (!glass && !water) {
        // composite.csh と同様、幾何面の上に向けないと隣の床を映してちらつく
        float e = dot(R, Ng);
        R = normalize(R + Ng * (max(abs(e), REFLECT_MIN_ELEVATION) - e));
    }
    float reach = mirrorTraceDistance();
    bool beam = hasBeaconBeams();
    if (water && !beaconMayReflect(playerPos, R, reach, dist)) return vec4(0.0);
#if RAY_HAS_VOXEL_ONLY_REFLECTIONS
    bool voxelMirror = water ? REFLECTIONS == 4 : RAY_BLOCK_REFLECTIONS == 4;
    vec4 hit = voxelMirror ? vec4(0.0) : traceReflectionHit(viewPos, playerPos, Ng, R, dist, reach, !glass && !water, waterTop, dither);
#else
    vec4 hit = traceReflectionHit(viewPos, playerPos, Ng, R, dist, reach, !glass && !water, waterTop, dither);
#endif
#if defined FIREWORK_LIGHT && defined FIREWORK_GLOW
    bool firework = !water && hasFireworkLight() && fireworkLight.sparkDraw.x != 0u;
#else
    const bool firework = false;
#endif
    float len = reach;
    vec4 mirror = vec4(0.0);
#if RAY_HAS_VOXEL_ONLY_REFLECTIONS
    // ビーコンや花火の形は解析的に描き、手前の遮りだけボクセルで決める
    if (voxelMirror && (beam || firework)) {
        vec3 origin = playerToVoxel(voxelRayOrigin(playerPos, Ng));
        vec3 voxel, normalHit;
        int blockHit;
        if (traceVoxelRay(origin, R, reach, voxel, normalHit, blockHit)) len = distance(voxelToPlayer(voxel), playerPos);
    }
#endif
    if (hit.w > 0.5 && (glass || puddle || beam || firework)) {
        len = distance(screenToPlayer(vec3(hit.xy, textureLod(depthtex1, hit.xy, 0.0).r)), playerPos);
    }
    if (hit.z > 0.0 && !water) {
        vec3 radiance = reflectionHitRadiance(hit.xy);
#if RAY_BLOCK_REFLECTIONS >= 2
        if ((glass || puddle) && dist < REFLECT_LIGHT_RECEIVER_RANGE) {
            bool placed = emissiveReflectionReceiver(dist, blockLm);
            bool dynamicLight = false;
    #ifdef ENTITY_LIGHTS
            dynamicLight = !glass && frameData.entityReflectionCount != 0u;
    #endif
            if (placed || dynamicLight) {
                // composite.csh が光源のローブを像へ渡す面・距離とそろえないと、重ねた SSR の像だけ暗くなる
#ifdef RAY_GLASS_COAT_ACTIVE
                float fd = fresnelDielectric(saturate(dot(N, V)), glass ? GLASS_IOR : WATER_IOR);
                float gain = emissiveImageGain(glassCoatFresnel(fd, coat));
#else
                float gain = emissiveImageGain(fresnelDielectric(saturate(dot(N, V)), glass ? GLASS_IOR : WATER_IOR));
#endif
                radiance *= emissiveScreenImageGain(ivec2(hit.xy * viewSize()), gain, len, placed, dynamicLight);
            }
        }
#endif
        // composite19 が掛けるのはカメラから反射面まで。ガラスは反射先までの空中遠近も掛ける
        if (glass && isEyeInWater == 0) {
            vec3 T, S;
            reflectionFogTermsSky(playerPos, R, dist, len, T, S);
            radiance = radiance * T + S;
        }
        mirror = vec4(radiance, 1.0) * hit.z;
    }
    if (beam) mirror.rgb += evalBeaconReflection(playerPos, R, len, dist);
#if defined FIREWORK_LIGHT && defined FIREWORK_GLOW
    if (firework) {
#ifdef RAY_GLASS_COAT_ACTIVE
        float fd = fresnelDielectric(saturate(dot(N, V)), glass ? GLASS_IOR : WATER_IOR);
        float gain = glass || puddle ? fireworkImageGain(glassCoatFresnel(fd, coat)) : 1.0;
#else
        float gain = glass || puddle ? fireworkImageGain(fresnelDielectric(saturate(dot(N, V)), glass ? GLASS_IOR : WATER_IOR)) : 1.0;
#endif
        mirror.rgb += fireworkSparksBefore(playerPos, R, len) * gain;
    }
#endif
    return mirror;
}
#else
// composite1 の fragment を止めず、反射を使わない設定では全画面の dispatch を避ける
layout(local_size_x = 1, local_size_y = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);
#endif

void main() {
#if REFLECTIONS > 0 || RAY_BLOCK_REFLECTIONS > 0
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(texel, ivec2(viewSize())))) return;
    float d0 = texelFetch(depthtex0, texel, 0).r;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    vec3 normal;
    vec2 lm;
    int mat;
    vec4 data = texelFetch(colortex5, texel, 0);
    decodeTranslucentData(data, normal, lm, mat);
    bool front = d0 < d1 && !isFrontHandDepth(d0, mat) && isReflectiveTranslucent(mat);
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0 && RAY_BLOCK_REFLECTIONS > 0
    // 奥の水は composite1 のフラグメントで鏡面を求め、手前のガラスは半解像度の反射を使う
    if (front && readWaterBehindGlass(texel, d1, d0, normal, lm, mat)) return;
#endif
#if REFLECTIONS > 0
    bool water = front && mat == MAT_WATER;
#else
    const bool water = false;
#endif
    if (water && !hasBeaconBeams()) return;
#ifdef RAY_GLASS_COAT_ACTIVE
    float coat = 0.0;
#endif
#if RAY_BLOCK_REFLECTIONS > 0
#if TRANSLUCENT_BLOCK_MATERIAL == 2 || defined RAY_GLASS_COAT_ACTIVE
    int surfaceFlags = decodeId8(unpack2x8(data.a).y);
#else
    const int surfaceFlags = 0;
#endif
#if REFLECTIONS > 0
    bool glass = front && !water && translucentRoughness(mat, surfaceFlags) < MIRROR_ROUGHNESS;
    bool opaque = !water && d1 < 1.0 && !isHandDepth(d1);
#else
    bool glass = front && mat != MAT_WATER && translucentRoughness(mat, surfaceFlags) < MIRROR_ROUGHNESS;
    bool opaque = !(front && mat == MAT_WATER) && d1 < 1.0 && !isHandDepth(d1);
#endif
#ifdef RAY_GLASS_COAT_ACTIVE
    if (glass) {
        int tintIndex = translucentTintIndex(surfaceFlags);
        int id = tintIndex > 0 ? BLOCK_WATER + tintIndex - 1 : isGlassMaterial(mat) ? BLOCK_GLASS : BLOCK_AIR;
        coat = glassCoatStrength(id);
    }
#endif
#else
    const bool glass = false;
    const bool opaque = false;
#endif
    vec2 pixel = vec2(texel) + 0.5;
    vec2 uv = pixel / viewSize();
    float dither = interleavedGradientNoise(pixel, frameCounter);
    // 窓越しの鏡は 2 層ある。展開は共有し、ガラスは水の屈折と排他の colortex14 へ composite1 で渡す
    for (int layer = (glass || water) ? 0 : 1; layer <= int(opaque); layer++) {
        vec3 n = normal;
        vec3 ng = normal;
        float blockLm = lm.x;
        bool puddle = false;
        if (layer == 1) {
            GBufferData g = readGBuffer(texel);
            if (1.0 - g.smoothness >= MIRROR_ROUGHNESS) break;
            n = g.normal;
            ng = g.geoNormal;
            blockLm = g.lightmap.x;
    #if RAY_BLOCK_REFLECTIONS >= 2
            float pomShadow, wetness;
            readSurfaceExtra(texel, pomShadow, wetness);
            puddle = wetness >= 0.5;
    #endif
        }
#ifdef RAY_GLASS_COAT_ACTIVE
        vec4 mirror = hdrToStore(traceMirror(uv, layer == 0 ? d0 : d1, dither, layer == 0 && glass, water, n, ng, blockLm, puddle, layer == 0 ? coat : 0.0));
#else
        vec4 mirror = hdrToStore(traceMirror(uv, layer == 0 ? d0 : d1, dither, layer == 0 && glass, water, n, ng, blockLm, puddle));
#endif
        if (layer == 0) imageStore(STORE_EARLY_MIRROR, texel, mirror);
        else imageStore(STORE_SURFACE_MIRROR, texel, mirror);
    }
#endif
}
