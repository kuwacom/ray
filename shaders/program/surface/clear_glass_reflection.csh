#define SSBO_CLEAR_GLASS
#define SSBO_SPARK_SCREEN
#define IMG_BLOCKLIGHT_AUX
#define GLASS_TRACE_RESOLVE
#define GLASS_FRAME_CLASSIFY
#define TRACE_EMISSIVE_REFLECTION
// SSR のある方式では画面外の非発光面を描かないので、水中を含む二次ヒットの照明をコンパイルにも入れない
#define TRACE_EMISSIVE_REFLECTION_ONLY
// ボクセルのみの反射の当たりの模様 (lib/surface/water_voxel_face.glsl、REFLECTION_VOXEL_TEXTURE)
#define REFLECTION_VOXEL_FACE_READ
//@include "/lib/buffers/clear_glass.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/polarizer.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/reflection.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/sky/fog.glsl"
//@include "/lib/sky/beacon_beam.glsl"
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    //@include "/lib/sky/atmosphere.glsl"
    //@include "/lib/light/emissive_reflection_shape.glsl"
    #ifdef RAY_GLASS_FRAME_SHARED
        //@include "/lib/surface/glass_frame.glsl"
    #endif
    //@include "/lib/surface/glass_trace.glsl"
#endif
#if defined RAY_GLASS_COAT_ACTIVE && RAY_BLOCK_REFLECTIONS >= 2
    //@include "/lib/light/glass_coat.glsl"
    //@include "/lib/surface/glass_optics.glsl"
#endif
#if defined FIREWORK_LIGHT && defined FIREWORK_GLOW
    //@include "/lib/surface/firework_reflection.glsl"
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
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/front_depth.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/buffers/global_lights.glsl"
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
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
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
#include "/lib/surface/screen_trace.glsl"
#include "/lib/surface/reflection.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/sky/beacon_beam_shape.glsl"
#include "/lib/sky/beacon_beam.glsl"
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    #ifdef RAY_GLASS_FRAME_SHARED
        #include "/lib/surface/glass_frame.glsl"
    #endif
    #include "/lib/common/glass_depth.glsl"
    #include "/lib/surface/glass_optics.glsl"
    #include "/lib/surface/glass_refraction.glsl"
    #include "/lib/surface/glass_trace.glsl"
#endif
#if defined RAY_GLASS_COAT_ACTIVE && RAY_BLOCK_REFLECTIONS >= 2
    #include "/lib/surface/glass_optics.glsl"
#endif
#if defined FIREWORK_LIGHT && defined FIREWORK_GLOW
    #include "/lib/buffers/firework_light.glsl"
    #include "/lib/light/firework_light.glsl"
    #include "/lib/surface/spark_screen.glsl"
    #include "/lib/surface/firework_reflection.glsl"
#endif
// END GENERATED includes

#ifdef RAY_GLASS_FRAME_SHARED
bool glassTraceFrameCandidate(vec3 point, vec3 direction, vec3 outward, int medium, int nextMedium, int nextBlock) {
    vec3 face;
    int block = glassFrameInterface(outward, medium, nextMedium, isVoxelOpaque(nextBlock), face);
    if (block == BLOCK_AIR) return false;

    // 代表光線で細い枠を外しても、同じ 2×2 に届き得る幅を拾う。面をかすめる時は幅を広げる
    float footprint = length(voxelToPlayer(point)) * 4.0
        * max(abs(gbufferProjectionInverse[0].x) / viewWidth, abs(gbufferProjectionInverse[1].y) / viewHeight);
    float width = GLASS_FRAME_WIDTH + footprint / max(abs(dot(direction, face)), 0.1);
    return width >= 0.25 || hasOuterGlassFrameWithin(point, face, block, width);
}
#endif

layout(local_size_x = 8, local_size_y = 8) in;
#if RAY_BLOCK_REFLECTIONS >= 2 || defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
const vec2 workGroupsRender = vec2(0.5, 0.5);
#else
// composite2_c を読ませるために残す空パスは 1 グループで足りる
const ivec3 workGroups = ivec3(1, 1, 1);
#endif

void main() {
#if RAY_BLOCK_REFLECTIONS >= 2 || defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    ivec2 low = ivec2(gl_GlobalInvocationID.xy);
    ivec2 screen = ivec2(viewSize());
    ivec2 base = low * 2;
    if (any(greaterThanEqual(base, screen))) return;
#endif
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    ivec2 atlas;
    if (glassTraceTile(low, screen, atlas)) storeGlassTrace(low, atlas, screen);
#endif
#if RAY_BLOCK_REFLECTIONS >= 2
    ivec2 texel = base;
    uint data = 0u;
    // 枠に落ちた代表点を避ける。水や別の半透明面の後ろ側は合成しない
    for (int i = 0; i < 4; i++) {
        ivec2 coord = min(base + ivec2(i & 1, i >> 1), screen - 1);
        uint candidate = surfaceLayers.pixels[clearGlassIndex(coord)];
        if (candidate == 0u) continue;
        if (clearGlassDepth(candidate) >= texelFetch(depthtex0, coord, 0).r) continue;
        data = candidate;
        texel = coord;
        break;
    }
    if (data == 0u) {
        imageStore(STORE_CLEAR_GLASS_SPECULAR, low, vec4(0.0));
        return;
    }
    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    vec3 viewPos = screenToView(vec3(uv, clearGlassDepth(data)));
    vec3 p = viewToPlayer(viewPos);
    float dist = length(p);
    vec3 V = -p / dist;
    vec3 N = clearGlassNormal(data);
    vec3 R = reflect(-V, N);
    float sky = float((data >> 4u) & 15u) / 15.0;
#ifdef RAY_GLASS_COAT_ACTIVE
    float coat = clearGlassCoatStrength(p, N);
#endif
#ifdef RAY_GLASS_ANY_MIRROR
    bool mirror = coat == 1.0;
    if (mirror && dist >= REFLECT_LIGHT_RECEIVER_RANGE) {
        // 透明な画素経路でも、鏡を遠景で消さない。レイの範囲外は空だけを映す
        imageStore(STORE_CLEAR_GLASS_SPECULAR, low, vec4(hdrToStore(skyReflectionFallback(R, sky, 0.0)), -viewPos.z));
        return;
    }
#endif
#if RAY_BLOCK_REFLECTIONS != 4
    float noise = interleavedGradientNoise(vec2(texel) + 0.5, frameCounter);

    float screenLen;
    vec4 hit = traceReflectionHit(viewPos, p, N, R, dist, mirrorTraceDistance(), false, false, noise, screenLen);
    bool found = hit.w > 0.5;
    if (!found) screenLen = fogRenderDistance();
#endif
#ifdef EMISSIVE_REFLECTION_IMAGE_ONLY
    const bool lit = true;
#else
    bool lit = (data & 1u) != 0u;
#endif
    bool dynamicLit = dist < REFLECT_LIGHT_RECEIVER_RANGE && dynamicReflectionAvailable();
    float F = fresnelDielectric(dot(N, V), GLASS_IOR);
#ifdef RAY_GLASS_COAT_ACTIVE
    #ifdef CAMERA_PL
    float fd = F;
    #endif
    F = glassCoatFresnel(F, coat);
#endif
    float imageGain = emissiveImageGain(F);
#if RAY_BLOCK_REFLECTIONS == 4
    float rayLen;
    bool hitEmissive;
    vec4 voxel = traceVoxelRadiance(voxelRayOrigin(p, N), R, mirrorTraceDistance(), sky, true, true, false, lit, dynamicLit, true, imageGain, rayLen, hitEmissive);
    vec3 refl = voxel.rgb * voxel.a;
#ifdef RAY_GLASS_ANY_MIRROR
    float coverage = voxel.a;
#endif
#else
    vec3 refl = hit.z > 0.0 ? reflectionHitRadiance(hit) * hit.z : vec3(0.0);
#ifdef RAY_GLASS_ANY_MIRROR
    float coverage = hit.z;
#endif
    if ((lit || dynamicLit) && hit.z > 0.0) refl *= reflectionHitImageGain(hit, imageGain, lit, dynamicLit);
    float rayLen = screenLen;
    if (lit || dynamicLit) {
        vec3 origin = voxelRayOrigin(p, N);
        float voxelLen;
        bool hitEmissive;
        vec4 v = traceVoxelRadiance(origin, R, min(REFLECT_LIGHT_RANGE, screenLen + REFLECT_LIGHT_SSR_TOLERANCE), sky,
#if RAY_HAS_VOXEL_ONLY_REFLECTIONS
            true, false, false, lit, dynamicLit, false, imageGain, voxelLen, hitEmissive);
#else
            true, lit, dynamicLit, false, imageGain, voxelLen, hitEmissive);
#endif
        if (v.a > 0.0) {
            voxelLen = distance(origin + R * voxelLen, p);
            if (voxelLen <= screenLen + REFLECT_LIGHT_SSR_TOLERANCE) {
                if (!found || voxelLen + REFLECT_LIGHT_SSR_TOLERANCE < screenLen) {
                    refl = mix(refl, v.rgb, v.a);
#ifdef RAY_GLASS_ANY_MIRROR
                    coverage = mix(coverage, 1.0, v.a);
#endif
                    rayLen = voxelLen;
                } else {
                    // 同じ面を画面とボクセルの両方で拾った時は、画面端で欠けた分だけ埋める
                    refl += v.rgb * (v.a * (1.0 - hit.z));
#ifdef RAY_GLASS_ANY_MIRROR
                    coverage += v.a * (1.0 - hit.z);
#endif
                }
            }
        }
    }
#endif
    if (any(greaterThan(refl, vec3(0.0)))) {
        if (isEyeInWater == 0) refl = applyReflectionFog(refl, p, R, dist, rayLen);
        const float CLEAR_GLASS_FADE_START = 20.0;
#ifdef RAY_GLASS_ANY_MIRROR
        if (!mirror) refl *= 1.0 - smoothstep(CLEAR_GLASS_FADE_START, REFLECT_LIGHT_RECEIVER_RANGE, dist);
#else
        refl *= 1.0 - smoothstep(CLEAR_GLASS_FADE_START, REFLECT_LIGHT_RECEIVER_RANGE, dist);
#endif
    }
#ifdef RAY_GLASS_ANY_MIRROR
    if (mirror) refl += skyReflectionFallback(R, sky, 0.0) * (1.0 - coverage);
#endif
    if (hasBeaconBeams()) refl += evalBeaconReflection(p, R, rayLen, dist);
#if defined FIREWORK_LIGHT && defined FIREWORK_GLOW
    if (hasFireworkLight() && fireworkLight.sparkDraw.x != 0u) refl += fireworkSparksBefore(p, R, rayLen) * fireworkImageGain(F);
#endif
    if (!any(greaterThan(refl, vec3(0.0)))) {
        imageStore(STORE_CLEAR_GLASS_SPECULAR, low, vec4(0.0));
        return;
    }
#ifdef CAMERA_PL
#ifdef RAY_GLASS_COAT_ACTIVE
    refl *= glassCoatPolarization(polarizerReflection(V, N, GLASS_IOR), fd, F);
#else
    refl *= polarizerReflection(V, N, GLASS_IOR);
#endif
#endif
    refl *= F;
    imageStore(STORE_CLEAR_GLASS_SPECULAR, low, vec4(hdrToStore(refl), -viewPos.z));
#endif
}
