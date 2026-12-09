// composite2_c: 水上から見た方式 D で、画面だけでは決まらなかった屈折先を求める
#define IMG_COLORIMG4
#define IMG_COLORIMG7
#define IMG_BLOCKLIGHT_RAW
#define GLASS_TRACE_SHADE
#define WATER_VOXEL_FACE_READ
#define WATER_REFRACTION_RESOLVE
#define TRACE_WATER_PLANT_FACE
#define TRACE_SHAPE_ANY_HIT
#define OFFSCREEN_GI_READ
#define WATER_CAUSTICS_SECONDARY
#define SECONDARY_HAND_SHADOWS
#define SSBO_WATER_BEHIND_GLASS
//@include "/lib/common/samplers.glsl"
//@include "/lib/settings.glsl"
// 中などで近景のきらめきのために空のパスを残す時は、使わない lib の宣言をリンクに載せない
#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
    //@include "/lib/buffers/slots.glsl"
    #if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
        //@include "/lib/buffers/water_behind_glass.glsl"
    #endif
    //@include "/lib/common/color.glsl"
    //@include "/lib/common/gbuffer.glsl"
    //@include "/lib/common/glass_transfer.glsl"
    //@include "/lib/common/math.glsl"
    //@include "/lib/common/noise.glsl"
    //@include "/lib/common/pre_exposure.glsl"
    //@include "/lib/common/transforms.glsl"
    //@include "/lib/common/uniforms.glsl"
    //@include "/lib/common/water.glsl"
    //@include "/lib/common/voxel_space.glsl"
    //@include "/lib/ids/block_ids.glsl"
    //@include "/lib/ids/material_ids.glsl"
    //@include "/lib/light/trace.glsl"
    //@include "/lib/light/glass_coat.glsl"
    //@include "/lib/light/voxel.glsl"
    //@include "/lib/surface/composite_specular.glsl"
    //@include "/lib/surface/glass_optics.glsl"
    //@include "/lib/surface/lighting.glsl"
    //@include "/lib/surface/surface_lights.glsl"
    //@include "/lib/surface/water_plant_face.glsl"
    //@include "/lib/surface/translucent_layer.glsl"
    //@include "/lib/surface/water_refraction_trace.glsl"
    //@include "/lib/surface/water_shading.glsl"
    //@include "/lib/surface/water_voxel_face.glsl"
    #if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        //@include "/lib/surface/glass_trace.glsl"
    #endif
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
#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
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
    #include "/lib/common/constants.glsl"
    #include "/lib/common/math.glsl"
    #include "/lib/common/color.glsl"
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/uniforms.glsl"
    #include "/lib/common/gbuffer.glsl"
    #include "/lib/common/glass_transfer.glsl"
    #include "/lib/common/noise.glsl"
    #include "/lib/buffers/frame_data.glsl"
    #include "/lib/common/pre_exposure.glsl"
    #include "/lib/common/transforms.glsl"
    #include "/lib/common/dimension.glsl"
    #include "/lib/common/water_waves.glsl"
    #include "/lib/common/water_glitter.glsl"
    #include "/lib/common/water_lod.glsl"
    #include "/lib/common/water_normal.glsl"
    #include "/lib/common/water.glsl"
    #include "/lib/common/voxel_space.glsl"
    #include "/lib/ids/block_ids.glsl"
    #include "/lib/ids/material_ids.glsl"
    #include "/lib/buffers/block_data.glsl"
    #include "/lib/ids/entity_ids.glsl"
    #include "/lib/ids/light_ids.glsl"
    #include "/lib/ids/reflector_ids.glsl"
    #include "/lib/ids/id_decode.glsl"
    #include "/lib/light/block_data.glsl"
    #include "/lib/buffers/entity_tris.glsl"
    #include "/lib/light/voxel_read.glsl"
    #include "/lib/light/voxel_color.glsl"
    #include "/lib/light/voxel.glsl"
    #include "/lib/light/floodfill.glsl"
    #include "/lib/light/entity_tri.glsl"
    #include "/lib/light/light_def.glsl"
    #include "/lib/light/emissive_reflection_shape.glsl"
    #include "/lib/light/glass_pane.glsl"
    #include "/lib/light/glass_coat.glsl"
    #include "/lib/light/voxel_lod.glsl"
    #include "/lib/light/voxel_far.glsl"
    #include "/lib/light/trace.glsl"
    #include "/lib/common/polarizer.glsl"
    #include "/lib/common/shading_types.glsl"
    #include "/lib/surface/material.glsl"
    #include "/lib/surface/brdf.glsl"
    #include "/lib/common/frame_offset.glsl"
    #include "/lib/common/look_presets.glsl"
    #include "/lib/surface/gi.glsl"
    #include "/lib/common/exposure.glsl"
    #include "/lib/buffers/global_lights.glsl"
    #include "/lib/settings/capabilities.glsl"
    #include "/lib/light/hand_pose.glsl"
    #include "/lib/buffers/light_bins.glsl"
    #include "/lib/light/light_bins.glsl"
    #include "/lib/light/far_lights.glsl"
    #include "/lib/light/light_select.glsl"
    #include "/lib/common/water_columns.glsl"
    #include "/lib/light/water_lamp.glsl"
    #include "/lib/surface/visible_emission.glsl"
    #include "/lib/light/hand_light.glsl"
    #include "/lib/common/shadow_space.glsl"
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
    #include "/lib/common/front_depth.glsl"
    #include "/lib/common/joint_bilateral.glsl"
    #include "/lib/surface/screen_trace.glsl"
    #include "/lib/surface/reflection.glsl"
    #include "/lib/sky/fog_template.glsl"
    #include "/lib/sky/climate.glsl"
    #include "/lib/sky/fog_styles.glsl"
    #include "/lib/sky/fog.glsl"
    #include "/lib/surface/composite_specular.glsl"
    #include "/lib/surface/glass_optics.glsl"
    #include "/lib/surface/water_plant_face.glsl"
    #include "/lib/surface/translucent_layer.glsl"
    #include "/lib/surface/water_self.glsl"
    #include "/lib/common/specular_sparkle.glsl"
    #include "/lib/surface/material_emission.glsl"
    #include "/lib/surface/offscreen_gi.glsl"
    #include "/lib/surface/water_shading.glsl"
    #include "/lib/surface/water_refraction_trace.glsl"
    #if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        #include "/lib/common/glass_depth.glsl"
        #include "/lib/surface/glass_refraction.glsl"
        #include "/lib/surface/glass_trace.glsl"
    #endif
#endif
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
const vec2 workGroupsRender = vec2(1.0, 1.0);
#else
const ivec3 workGroups = ivec3(1, 1, 1);
#endif

#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
bool resolveOffscreenGlass(TranslucentSpan span, vec3 surfPlayer, vec3 dir, float skyLm,
                           inout vec3 behind, inout float pathLen, inout float excess, out vec4 layer) {
    if (span.id == BLOCK_AIR || span.enter >= pathLen) return false;
    vec3 point = surfPlayer + dir * span.enter;
    vec3 view = playerToView(point);
    if (view.z < -near) {
        vec3 screen = viewToScreen(view);
        if (all(greaterThanEqual(screen.xy, vec2(0.0))) && all(lessThan(screen.xy, vec2(1.0)))) {
            ivec2 texel = ivec2(screen.xy * viewSize());
            // 同じ水の奥の層が画面にあるときは、その前方照明と模様を優先する
            vec3 n;
            vec2 lm;
            int mat;
            decodeTranslucentData(texelFetch(colortex5, texel, 0), n, lm, mat);
            if (mat == MAT_WATER && texelFetch(depthtex1, texel, 0).r > screen.z
                    && texelFetch(TEX_WATER_BEHIND, texel, 0).a > 0.0) return false;
        }
    }

    float thickness = min(span.leave, pathLen) - span.enter;
    vec3 tint = floodCellTransmittance(span.id);
    tint = span.id == BLOCK_ICE ? exp(-glassVolumeAbsorption(span.id) * thickness) : pow(tint, vec3(thickness));
#ifdef RAY_GLASS_COAT_ACTIVE
    float coat = glassCoatTransmittance(span.id);
    behind *= tint * coat;
    excess *= luminance(tint) * coat;
#else
    behind *= tint;
    excess *= luminance(tint);
#endif
    pathLen -= thickness;

    vec3 voxel = playerToVoxel(point);
    ivec3 cell = ivec3(floor(voxel + dir * (0.5 * (span.leave - span.enter))));
    vec4 face;
    float faceSky;
    if (isGlassPaneBlock(span.id) || !readWaterGlassFace(cell, voxel, span.normal, face, faceSky)) {
        // 板の面は影パスで記録しない。面表の窓を出た所と同じく厚みに応じた減衰と色は残る
        bool clearGlass = span.id == BLOCK_GLASS || span.id == BLOCK_GLASS_PANE;
        face = vec4(clearGlass ? vec3(1.0) : tint, clearGlass ? 0.0 : 0.05);
        faceSky = skyLm;
    }
    // 奥の床と違って、面の散乱は水面とガラスの間だけで吸収される
    vec3 irradiance = secondaryHitSky(span.normal, faceSky) + minAmbientIrradiance();
    layer = vec4(hdrToStore(face.rgb * face.a * (irradiance * RCP_PI) * exp(-waterExtinction() * span.enter)), face.a);
    return true;
}
#endif

void main() {
#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(texel, ivec2(viewSize())))) return;
    vec4 seed = imageLoad(STORE_WATER_REFR, texel);
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    ivec2 glassTag;
    vec4 glassSeed;
    int glassHitFlags;
    bool shadeGlass = !(seed.a < 0.0) && glassTraceShadeInput(texel, glassTag, glassSeed, glassHitFlags);
    if (!(seed.a < 0.0) && !shadeGlass) return;
#else
    if (!(seed.a < 0.0)) return;
#endif

    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    float d0 = texelFetch(depthtex0, texel, 0).r;
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    // ガラスでは屈折しない水底の像で明るさを補正しない
    float d1 = shadeGlass ? 1.0 : texelFetch(depthtex1, texel, 0).r;
#else
    float d1 = texelFetch(depthtex1, texel, 0).r;
#endif
    vec3 N;
    vec2 lm;
    int mat;
    decodeTranslucentData(texelFetch(colortex5, texel, 0), N, lm, mat);
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    bool behindGlass = readWaterBehindGlass(texel, d1, d0, N, lm, mat);
#endif
    vec3 surfView = screenToView(vec3(uv, d0));
    vec3 surfPlayer = viewToPlayer(surfView);
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    vec3 floorPlayer = shadeGlass ? surfPlayer : screenToPlayer(vec3(uv, d1));
#else
    vec3 floorPlayer = screenToPlayer(vec3(uv, d1));
#endif
    float dist = length(surfView);
    vec3 V = -viewToPlayerDir(surfView) / max(dist, 1e-4);
    if (V.y * sign(N.y) < 0.0) N = -N;
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    vec3 refrDir = shadeGlass ? normalize(glassSeed.rgb) : refract(-V, N, 1.0 / WATER_IOR);
#else
    vec3 refrDir = refract(-V, N, 1.0 / WATER_IOR);
#endif
    float dither = interleavedGradientNoise(vec2(texel) + 0.5, frameCounter);
    float floorDist = d1 >= 1.0 ? WATER_SKY_PATH : distance(floorPlayer, surfPlayer);

    vec2 sUv = pendingWaterRefractionUv(seed);
    bool sValid = seed.b > 0.0;
    WaterRefractHit voxelHit;
    TranslucentSpan glassSpan;
    float pathLen, behindExcess;
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    int status;
    if (shadeGlass) {
        int face = glassHitFlags & 7;
        vec3 normal = vec3(0.0);
        normal[face >> 1] = (face & 1) != 0 ? 1.0 : -1.0;
        vec3 player = surfPlayer + glassSeed.rgb;
        ivec3 cell = ivec3(floor(playerToVoxel(player - normal * VOXEL_HIT_INSET)));
        voxelHit = WaterRefractHit(player, normal, cell, fetchVoxelBlockId(cell), vec3(0.0), 0.0, 0u);
        behindExcess = 0.0;
        status = WATER_VOXEL_HIT;
    } else status = waterRefractVoxel(surfPlayer, refrDir, voxelHit, pathLen, behindExcess, glassSpan);
#else
    int status = waterRefractVoxel(surfPlayer, refrDir, voxelHit, pathLen, behindExcess, glassSpan);
#endif

    vec3 behind = vec3(0.0);
    vec2 behindUv = sUv;
    float behindW = sValid ? waterRefractScreenWeight(sUv) : 0.0;
    vec3 behindDir = refrDir;
    vec2 screenUv = vec2(-1.0);
    // 両方不明で窓内のときの着地は変えず、有限の床だけは未知の距離で吸収しない
    if (status != WATER_VOXEL_HIT && (sValid || status == WATER_VOXEL_OUTSIDE)) {
        behindW = 1.0;
        if (sValid) {
            // ボクセルで当たらなくても、画面の像は端で引き伸ばさずそのまま使える
            float depth = texelFetch(depthtex1, ivec2(sUv * viewSize()), 0).r;
            pathLen = dot(screenToPlayer(vec3(sUv, depth)) - surfPlayer, refrDir);
        } else {
            vec3 flatRefr = refract(-V, vec3(0.0, 1.0, 0.0), 1.0 / WATER_IOR);
            bool skyDirect;
            pathLen = floorDist;
            traceWaterFallback(uv, surfPlayer, surfView, V, refrDir, flatRefr, false, true, d0, d1,
                floorDist, -1.0, vec3(0.0), dither, behindUv, behindDir, pathLen, skyDirect);
        }
        vec4 sColor = hdrFromStore(textureLod(colortex0, behindUv, 0.0));
        behind = sColor.rgb;
        behindExcess = behindSparkle(sColor);
        screenUv = behindUv;
    }

    float selfT = -1.0;
    vec3 selfAlbedo = vec3(0.0);
#ifdef WATER_SELF_REFRACTION
    #if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    if (!shadeGlass) {
    #endif
    WaterRefractHit selfHit;
    selfT = traceWaterSelf(surfPlayer, refrDir, pathLen, false, false, selfHit, selfAlbedo);
    if (selfT >= 0.0) voxelHit = selfHit;
    #if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    }
    #endif
#endif
    // ボクセルの枝で同じ交点の画面色まで決めるので、異なる深さの色と距離は混ぜない
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && DEBUG_VIEW == 16
    bool averageFace = false;
#endif
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    uint lightPart = shadeGlass ? uint(glassHitFlags >> GLASS_TRACE_LIGHT_PART_SHIFT) : REFLECT_LIGHT_NONE;
#endif
    if (status == WATER_VOXEL_HIT || selfT >= 0.0) {
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        bool throughWater = !shadeGlass || (glassHitFlags & GLASS_TRACE_HIT_IN_WATER) != 0;
        behind = shadeWaterRefractHit(voxelHit, refrDir, surfPlayer, floorPlayer, d1, lm.y, selfT >= 0.0, selfAlbedo, texel, uv, behindExcess, throughWater, lightPart != REFLECT_LIGHT_NONE
    #if DEBUG_VIEW == 16
            , averageFace
    #endif
        );
#else
        behind = shadeWaterRefractHit(voxelHit, refrDir, surfPlayer, floorPlayer, d1, lm.y, selfT >= 0.0, selfAlbedo, texel, uv, behindExcess);
#endif
    }
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    if (shadeGlass) {
        if (lightPart != REFLECT_LIGHT_NONE) {
            // 発光の枝を、屈折先を共通に照らすループと水の発光処理から分ける
            int light = getBlockLightIndex(voxelHit.block);
            vec3 local = playerToVoxel(voxelHit.player) - vec3(voxelHit.cell) - 0.5;
            vec3 albedo = readVoxelAlbedo(readVoxelBlock(voxelHit.cell), voxelHit.block, voxelHit.normal);
            behind += emissiveShapeRadiance(voxelHit.block, light, getLightDef(light), lightPart, local, voxelHit.normal, albedo);
        }
        int code = int(glassSeed.a);
    #if DEBUG_VIEW == 16
        if (averageFace) code |= GLASS_TRACE_AVERAGE_FACE;
    #endif
        int kind = (code & 7) == GLASS_TRACE_BLEND_UNSHADED ? GLASS_TRACE_BLEND : GLASS_TRACE_WORLD;
        imageStore(STORE_GLASS_TRACE, glassTag, vec4(hdrToStore(behind), float((code & ~7) | kind)));
        return;
    }
#endif
#ifdef WATER_CHROMATIC_ABERRATION
    if (selfT < 0.0) {
        applyWaterChromaticAberration(uv, screenUv, surfView, V, refrDir, vec3(0.0, 1.0, 0.0),
            WATER_IOR, d0, pathLen, false, behind);
    }
#endif

    // 元の半透明色は同じ画素だけを読み、奥の層の近傍は別のテクスチャから読む
    vec4 translucent = imageLoad(STORE_TRANSLUCENT, texel);
    float layerPath = selfT >= 0.0 ? selfT : pathLen;
    vec4 layer;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    bool glassResolved = !behindGlass && resolveOffscreenGlass(glassSpan, surfPlayer, refrDir, lm.y, behind, layerPath, behindExcess, layer);
    if (!behindGlass) {
        vec4 resolved = glassResolved
            ? refractBehindLayer(translucent, texelFetch(TEX_WATER_BEHIND, texel, 0), layer)
            : resolveWaterBehindLayer(texel, uv, translucent, surfPlayer, surfView, behindDir,
                behindUv, behindW, d1, pathLen, floorDist, dither, 0.0);
        imageStore(STORE_TRANSLUCENT, texel, resolved);
    }
#else
    bool glassResolved = resolveOffscreenGlass(glassSpan, surfPlayer, refrDir, lm.y, behind, layerPath, behindExcess, layer);
    vec4 resolved = glassResolved
        ? refractBehindLayer(translucent, texelFetch(TEX_WATER_BEHIND, texel, 0), layer)
        : resolveWaterBehindLayer(texel, uv, translucent, surfPlayer, surfView, behindDir,
            behindUv, behindW, d1, pathLen, floorDist, dither, 0.0);
    imageStore(STORE_TRANSLUCENT, texel, resolved);
#endif
    if (selfT >= 0.0) behindExcess = 0.0;
#ifdef RAY_WATER_ENTITY_REFRACTION
    // ガラスを通った経路長と色はここで確定させ、後段は水だけの経路を補う
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    if (!behindGlass && !glassResolved) layerPath = -layerPath;
#else
    if (!glassResolved) layerPath = -layerPath;
#endif
#endif
    imageStore(STORE_WATER_REFR, texel, vec4(hdrToStore(behind), layerPath));
    vec3 sunVis = imageLoad(STORE_WATER_SUNVIS, texel).rgb;
    imageStore(STORE_WATER_SUNVIS, texel, vec4(sunVis, behindExcess));
#endif
}
