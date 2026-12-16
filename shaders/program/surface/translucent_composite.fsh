/*
 * composite2: 半透明の合成 (屈折・水中の吸収・反射を適用して colortex4 を colortex0 に重ねる)
 * surface モジュール (lib/surface)
 *
 * 不透明面: 環境光の鏡面 (反射バッファ or 空) x 方向アルベド x 鏡面遮蔽 を足す
 * 水面: 屈折先の色と水の中の経路長、上向きの水面の太陽の可視率、鏡面の映り込みのフル解像度の SSR は composite1 (water_trace.fsh) が
 *       TEX_WATER_REFR / TEX_WATER_SUNVIS / TEX_SURFACE_MIRROR (lib/buffers/slots.glsl) に書いたもの
 *       屈折した経路長で Jerlov の吸収と内散乱 / 厳密フレネル (水中からは全反射とスネルの窓) / 反射 / 太陽の鏡面 / 岸の泡
 *       側面 (滝・水槽): 水の厚みと出る面での屈折は composite1 / 滝の気泡の白さと着水点の泡
 *       水中から見上げた水面より上は空気なので吸収しない (カメラと水面の間の水中フォグは sky の composite19)
 * ガラス等: 透過分 (1 - a) に透過色 (block_data の tints) と (1 - F) を掛け、前方で照らした拡散 (colortex4) と反射を足す
 *       屈折を使うとガラスの厚みから出る面を求める。平行な板では透過先が平行にずれ、水に出るときは水の内散乱も足す
 * それ以外 (パーティクル・手持ちの半透明・雨): 乗算済みアルファでそのまま重ねる
 */
// 反射のフォグは空中遠近ともやだけ (lib/sky/fog.glsl の reflectionFogTermsSky)
#define REFLECTION_FOG_SKY_ONLY
// 媒質の量は水面の反射を描く画素だけで 1 回求める (lib/sky/fog.glsl の FOG_MEDIUM_ONCE)
#define FOG_MEDIUM_ONCE
// 透過先の照明は前のパスで屈折済み。最終合成の界面の鏡面・泡で点光源の光路まで解くと NVIDIA の最適化が打ち切られる
#define WATER_LAMP_COMPOSITE_REUSE
#define IMG_GLASS_PATH_DEBUG
#define SSBO_WATER_BEHIND_GLASS
// 灯りの鏡面のレイには鏡の遮りだけを残し、各呼び出しへ反射コートの透過率を展開しない
#define TRACE_GLASS_COAT_MIRRORS_ONLY
//@include "/lib/common/common.glsl"
#ifndef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    //@include "/lib/buffers/water_behind_glass.glsl"
#endif
//@include "/lib/common/joint_bilateral.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/surface/surface.glsl"
//@include "/lib/surface/material.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0 || TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    //@include "/lib/surface/glass_optics.glsl"
#endif
//@include "/lib/common/glass_depth.glsl"
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    //@include "/lib/surface/glass_refraction.glsl"
    //@include "/lib/sky/underwater_fog.glsl"
#endif
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    //@include "/lib/surface/glass_trace.glsl"
    #ifndef RAY_GLASS_FRAME_REFRACTION
        //@include "/lib/surface/translucent_layer.glsl"
    #endif
#endif
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/surface/screen_trace.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/surface/reflection.glsl"
//@include "/lib/common/front_depth.glsl"
//@include "/lib/surface/surface_lights.glsl"
//@include "/lib/surface/composite_specular.glsl"
//@include "/lib/surface/water_shading.glsl"
//@include "/lib/common/specular_sparkle.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/polarizer.glsl"
//@include "/lib/light/glass_coat.glsl"
//@include "/lib/common/pre_exposure.glsl"
#ifdef FIREWORK_LIGHT
    //@include "/lib/light/firework_shadow.glsl"
#endif
//@include "/lib/sky/rain_layer.glsl"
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
#ifndef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    #include "/lib/buffers/surface_layers.glsl"
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/transforms.glsl"
    #include "/lib/ids/material_ids.glsl"
    #include "/lib/buffers/water_behind_glass.glsl"
#endif
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/surface/waving.glsl"
#include "/lib/surface/surface.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0 || TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    #include "/lib/ids/entity_ids.glsl"
    #include "/lib/ids/reflector_ids.glsl"
    #include "/lib/ids/id_decode.glsl"
    #include "/lib/buffers/block_data.glsl"
    #include "/lib/light/block_data.glsl"
    #include "/lib/light/voxel_read.glsl"
    #include "/lib/light/voxel_color.glsl"
    #include "/lib/light/voxel.glsl"
    #include "/lib/light/glass_coat.glsl"
    #include "/lib/surface/glass_optics.glsl"
#endif
#include "/lib/common/glass_depth.glsl"
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    #include "/lib/ids/entity_ids.glsl"
    #include "/lib/ids/reflector_ids.glsl"
    #include "/lib/ids/id_decode.glsl"
    #include "/lib/light/voxel_read.glsl"
    #include "/lib/buffers/block_data.glsl"
    #include "/lib/light/block_data.glsl"
    #include "/lib/light/voxel_color.glsl"
    #include "/lib/light/voxel.glsl"
    #include "/lib/light/glass_coat.glsl"
    #include "/lib/surface/glass_optics.glsl"
    #include "/lib/surface/glass_refraction.glsl"
    #include "/lib/common/celestial_shape.glsl"
    #include "/lib/common/polarizer.glsl"
    #include "/lib/common/phase.glsl"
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
    #include "/lib/sky/cloud_styles.glsl"
    #include "/lib/common/pre_exposure.glsl"
    #include "/lib/sky/clouds.glsl"
    #include "/lib/sky/sh.glsl"
    #include "/lib/sky/sky_color.glsl"
    #include "/lib/sky/underwater_fog.glsl"
#endif
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    #include "/lib/common/pre_exposure.glsl"
    #include "/lib/ids/entity_ids.glsl"
    #include "/lib/ids/reflector_ids.glsl"
    #include "/lib/ids/id_decode.glsl"
    #include "/lib/light/voxel_read.glsl"
    #include "/lib/buffers/block_data.glsl"
    #include "/lib/light/block_data.glsl"
    #include "/lib/light/voxel_color.glsl"
    #include "/lib/light/voxel.glsl"
    #include "/lib/light/glass_coat.glsl"
    #include "/lib/surface/glass_optics.glsl"
    #include "/lib/surface/glass_refraction.glsl"
    #include "/lib/common/exposure.glsl"
    #include "/lib/buffers/global_lights.glsl"
    #include "/lib/light/light_def.glsl"
    #include "/lib/light/emissive_reflection_shape.glsl"
    #include "/lib/light/floodfill.glsl"
    #include "/lib/settings/capabilities.glsl"
    #include "/lib/light/hand_pose.glsl"
    #include "/lib/light/light_bins.glsl"
    #include "/lib/light/far_lights.glsl"
    #include "/lib/buffers/entity_tris.glsl"
    #include "/lib/light/entity_tri.glsl"
    #include "/lib/light/glass_pane.glsl"
    #include "/lib/light/voxel_lod.glsl"
    #include "/lib/light/voxel_far.glsl"
    #include "/lib/light/trace.glsl"
    #include "/lib/light/light_select.glsl"
    #include "/lib/light/water_lamp.glsl"
    #include "/lib/surface/visible_emission.glsl"
    #include "/lib/light/hand_light.glsl"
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
    #ifndef RAY_GLASS_FRAME_REFRACTION
        #include "/lib/surface/translucent_layer.glsl"
    #endif
#endif
#include "/lib/sky/sh.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/sky/sky.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/entity_light.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
#include "/lib/surface/screen_trace.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/common/front_depth.glsl"
#include "/lib/surface/reflection.glsl"
#include "/lib/surface/composite_specular.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/surface/material_emission.glsl"
#include "/lib/surface/offscreen_gi.glsl"
#include "/lib/surface/water_shading.glsl"
#include "/lib/common/jitter.glsl"
#ifdef FIREWORK_LIGHT
    #include "/lib/buffers/firework_light.glsl"
    #include "/lib/light/firework_light.glsl"
    #include "/lib/light/firework_shadow.glsl"
#endif
#include "/lib/sky/rain_layer.glsl"
// END GENERATED includes

/* RENDERTARGETS: 0,14 */
in vec2 texcoord;
layout(location = 0) out vec4 outColor;
// rgb = 奥に掛けた透過率、a = 通常の透過率。ガラスは a < 0 で光芒とビーコンに知らせる
layout(location = 1) out vec4 outTranslucentTransmission;

vec4 readWaterRefraction(ivec2 texel) {
#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
#ifdef RAY_WATER_ENTITY_REFRACTION
    vec4 refr = hdrFromStore(texelFetch(TEX_WATER_REFR_SPLIT, texel, 0));
    return vec4(refr.rgb, abs(refr.a));
#else
    return hdrFromStore(texelFetch(TEX_WATER_REFR_SPLIT, texel, 0));
#endif
#else
    return hdrFromStore(texelFetch(TEX_WATER_REFR, texel, 0));
#endif
}

const float GLASS_F0 = 0.04;
const float THICK_TRANSLUCENT_REFRACTION = 0.02; // 氷・スライムの屈折の UV オフセット
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0 && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
const float GLASS_REFLECT_MATCH = 0.08;
const float GLASS_REFLECT_MATCH_REL = 0.02;
#endif

#if (DEBUG_VIEW == 16 || DEBUG_VIEW == 17) && (!defined VOXEL_LOD || VOXEL_FAR_RANGE == 0)
#define GLASS_PATH_DEBUG
const int GLASS_PATH_WATER = 1;
const int GLASS_PATH_WATER_AFTER_CLEAR = 2;
const int GLASS_PATH_FLAT = 10;
const int GLASS_PATH_OFFSET = 11;
const int GLASS_PATH_NO_PROJECTION = 20;
const int GLASS_PATH_NEAR_PLANE = 21;
const int GLASS_PATH_OFFSCREEN = 22;
const int GLASS_PATH_FOREGROUND = 23;
const int GLASS_PATH_SKY_REJECT = 24;
const int GLASS_PATH_HAND = 25;
const int GLASS_PATH_INTERNAL_MISS = 26;
const int GLASS_PATH_FINITE = 27;
const int GLASS_PATH_SKY = 28;

bool debugGlassWaterAhead(vec3 player, vec3 direction) {
    vec3 origin = playerToVoxel(player) + direction * VOXEL_HIT_INSET;
    ivec3 cell = ivec3(floor(origin));
    vec3 stepDir = mix(vec3(-1.0), vec3(1.0), greaterThanEqual(direction, vec3(0.0)));
    vec3 delta = 1.0 / max(abs(direction), vec3(EPS));
    vec3 edge = (vec3(cell) + max(stepDir, 0.0) - origin) * stepDir * delta;
    for (int i = 0; i < 8; ++i) {
        if (!isInVoxelVolume(cell)) break;
        uint data = fetchVoxelBlockData(cell);
        int block = unpackVoxelBlockId(data);
        if (voxelIsWaterMedium(data, block)) return true;
        if (isVoxelOpaque(block)) break;
        vec3 crossed = vec3(lessThanEqual(edge, vec3(minOf(edge))));
        cell += ivec3(crossed * stepDir);
        edge += crossed * delta;
    }
    return false;
}
#endif

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
#ifndef RAY_GLASS_ANY_MIRROR
    vec4 sceneIn = hdrFromStore(texelFetch(colortex0, texel, 0));
    vec3 scene = sceneIn.rgb;
#endif
    vec4 translucent = texelFetch(TEX_TRANSLUCENT, texel, 0);
    outTranslucentTransmission = vec4(1.0 - translucent.a);
    float d0 = texelFetch(depthtex0, texel, 0).r;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    vec4 data;
    vec3 nT;
    vec2 lmT;
    int matT;
    bool hasSurface = false;
    bool armor = false;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    bool behindGlass = false;
    float glassDepth = d0;
    int glassMaterial;
#endif
    if (d0 < d1) {
        data = texelFetch(colortex5, texel, 0);
        decodeTranslucentData(data, nT, lmT, matT);
        hasSurface = !isFrontHandDepth(d0, matT) && isReflectiveTranslucent(matT);
        armor = matT == MAT_METAL_ARMOR && !isHandDepth(d0);
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
        glassMaterial = matT;
#ifdef RAY_GLASS_ANY_MIRROR
        int tint = translucentTintIndex(decodeId8(unpack2x8(data.a).y));
        int id = tint > 0 ? BLOCK_WATER + tint - 1 : BLOCK_GLASS;
        behindGlass = hasSurface && !(isGlassMaterial(matT) && isMirrorGlass(id)) && readWaterBehindGlass(texel, d1, d0, nT, lmT, matT);
#else
        behindGlass = hasSurface && readWaterBehindGlass(texel, d1, d0, nT, lmT, matT);
#endif
#endif
    }
    bool water = hasSurface && matT == MAT_WATER;
    vec3 surfView;
    vec3 surfPlayer;
    float dist;
    vec3 V;
    float roughness;
    int surfaceFlags;
    if (hasSurface || armor) {
        surfView = screenToView(vec3(texcoord, d0));
        surfPlayer = viewToPlayer(surfView);
        // 歩行時のビューの平行移動は面の位置だけに含め、入射方向には含めない
        dist = length(surfView);
        V = -viewToPlayerDir(surfView) / max(dist, 1e-4);
        surfaceFlags = decodeId8(unpack2x8(data.a).y);
        roughness = armor ? 1.0 - unpack2x8(data.a).y : translucentRoughness(matT, surfaceFlags);
    }
    int tintIndex;
    vec3 N, faceRef;
    bool backFace;
#ifdef RAY_GLASS_COAT_ACTIVE
    float coat = 0.0;
#endif
#ifdef RAY_GLASS_ANY_MIRROR
    bool mirrorGlass = false;
#endif
#if TRANSLUCENT_BLOCK_MATERIAL > 0 || TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    bool glass = false;
    int surfaceId;
#endif
    if (hasSurface) {
        tintIndex = translucentTintIndex(surfaceFlags);
        // 波の法線で表裏を決めると、かすめる角度で画素ごとに反射が水の上下へ入れ替わる
        faceRef = !water ? nT : abs(nT.y) >= 0.5 ? vec3(0.0, sign(nT.y), 0.0) : waterSideFaceNormal(nT);
#if TRANSLUCENT_BLOCK_MATERIAL > 0 || TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        glass = isGlassMaterial(matT);
        surfaceId = tintIndex > 0 ? BLOCK_WATER + tintIndex - 1 : glass ? BLOCK_GLASS : BLOCK_AIR;
        glass = glass || isOpticalGlassBlock(surfaceId);
        if (glass) faceRef = glassFaceAxis(nT);
#ifdef RAY_GLASS_COAT_ACTIVE
        if (glass && !water) coat = texelFetch(TEX_WATER_SUNVIS, texel, 0).a;
    #ifdef RAY_GLASS_ANY_MIRROR
        mirrorGlass = coat == 1.0;
    #endif
#endif
#endif
        backFace = dot(faceRef, V) < 0.0;
        N = backFace ? -nT : nT;
    }
#ifdef RAY_GLASS_ANY_MIRROR
    vec4 sceneIn = mirrorGlass ? vec4(0.0) : hdrFromStore(texelFetch(colortex0, texel, 0));
    vec3 scene = sceneIn.rgb;
#endif
    vec2 refrUv = texcoord;
    ivec2 backgroundTexel = texel;
    float backgroundDepth = d1;
#ifdef GLASS_PATH_DEBUG
    bool debugGlass = hasSurface && (isGlassMaterial(matT) || matT == MAT_ICE || matT == MAT_SLIME_HONEY);
    int debugPath = debugGlass ? GLASS_PATH_FLAT : water ? GLASS_PATH_WATER : 0;
    int debugFlags = d1 >= 1.0 ? 1 : 0;
    vec3 debugWaterStart, debugWaterDir;
    if (debugGlass) {
        debugWaterStart = surfPlayer;
        debugWaterDir = -V;
        #if TRANSLUCENT_BLOCK_MATERIAL > 0 || TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        // 反射用の裏の ID はガラスしか保持しないので、水は診断で直接確かめる
        vec3 face = backFace ? -faceRef : faceRef;
        ivec3 back = ivec3(floor(playerToVoxel(surfPlayer) - face * GLASS_FACE_INSET)) - ivec3(face);
        if (isInVoxelVolume(back) && fetchVoxelHasWaterSurface(back)) debugFlags |= 16;
        #endif
        if (matT == MAT_STAINED_GLASS) debugFlags |= 32;
        if (matT == MAT_ICE) debugFlags |= 64;
    }
    #if TRANSLUCENT_BLOCK_MATERIAL > 0
    if (water) {
        vec3 outward = dot(faceRef, V) < 0.0 ? -faceRef : faceRef;
        ivec3 frontCell = ivec3(floor(playerToVoxel(surfPlayer) - outward * GLASS_FACE_INSET)) + ivec3(outward);
        if (isInVoxelVolume(frontCell) && fetchVoxelBlockId(frontCell) == BLOCK_GLASS) debugPath = GLASS_PATH_WATER_AFTER_CLEAR;
    }
    #endif
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
#ifdef RAY_GLASS_ANY_MIRROR
    bool traceGlass = hasSurface && glass && !mirrorGlass;
#else
    bool traceGlass = hasSurface && glass;
#endif
    float glassEta, glassFresnel;
    vec3 glassTransmission, glassReflection, glassScreenReflection;
    float glassWaterPath = 0.0;
    float glassWaterMu = 0.0;
    float farWaterFresnel = 0.0;
    vec3 farWaterReflection;
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    bool tracedGlass = false;
    bool tracedColor = false;
    vec3 glassColor;
    float glassScreenWeight = 1.0;
    #ifdef GLASS_PATH_DEBUG
    int debugTracePath = 0;
        #if DEBUG_VIEW == 16
        bool debugAverageFace = false;
        #endif
    #endif
    if (traceGlass) {
        GlassTraceSample path;
        int kind = readGlassTrace(texel, d0, surfPlayer, faceRef, data, dist, path);
        tracedColor = kind == GLASS_TRACE_SKY || kind == GLASS_TRACE_WORLD || kind == GLASS_TRACE_BLEND;
        tracedGlass = kind == GLASS_TRACE_SCREEN || kind == GLASS_TRACE_FAR || tracedColor;
        if (tracedGlass) {
            refrUv = path.uv;
            backgroundTexel = path.texel;
            backgroundDepth = path.depth;
            glassWaterPath = path.waterLength;
            glassWaterMu = path.waterMu;
            farWaterFresnel = path.waterFresnel;
            farWaterReflection = path.waterReflection;
            glassEta = glassOpticalIor(surfaceId) / (isEyeInWater == 1 ? WATER_IOR : 1.0);
            glassFresnel = fresnelDielectric(dot(N, V), glassEta);
#ifdef RAY_GLASS_COAT_ACTIVE
            glassFresnel = glassCoatFresnel(glassFresnel, coat);
#endif
            glassReflection = vec3(path.reflection);
            glassTransmission = path.internal ? vec3(0.0) : path.transmission;
#ifndef RAY_GLASS_FRAME_REFRACTION
            // 標準の枠はラスタで重ねるので、屈折先のモブの深度で手前に残った地形を使い、奥の枠が像に被るのを防ぐ
            if (path.entity && !path.internal && backgroundTexel != texel) {
                vec4 terrain = texelFetch(TEX_WATER_BEHIND, texel, 0);
                vec4 refractedTerrain = texelFetch(TEX_WATER_BEHIND, backgroundTexel, 0);
                translucent = refractBehindLayer(translucent, terrain, refractedTerrain);
            }
#endif
            glassScreenReflection = path.internal ? path.transmission * (1.0 - translucent.a) : vec3(0.0);
            if (tracedColor) glassColor = path.color;
            glassScreenWeight = kind == GLASS_TRACE_BLEND ? waterRefractScreenWeight(path.uv) : path.screenWeight;
        }
        #ifdef GLASS_PATH_DEBUG
        if (tracedGlass) {
            debugTracePath = kind == GLASS_TRACE_WORLD ? 43 : kind == GLASS_TRACE_BLEND ? 42
                           : path.depth >= 1.0 ? 44 : kind == GLASS_TRACE_SCREEN ? 40 : 41;
            if (path.waterLength > 0.0) debugFlags |= 6;
            if (path.internal) debugFlags |= 8;
            #if DEBUG_VIEW == 16
            debugAverageFace = path.averageFace;
            if (path.lightModel) debugTracePath = 49;
            if (path.farWater) debugTracePath = 50;
            #endif
        } else {
            debugTracePath = kind == GLASS_TRACE_UNSHADED ? 45 : kind == GLASS_TRACE_UNSHARED ? 46 : kind == GLASS_TRACE_DEPTH_MISS ? 47 : 48;
        }
        #endif
    }
#endif
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    if (traceGlass && !tracedGlass) {
#else
    if (traceGlass) {
#endif
        vec3 face = backFace ? -faceRef : faceRef;
        float behindDist = d1 < 1.0 ? length(screenToView(vec3(texcoord, d1))) - dist : WATER_SKY_PATH;
#ifdef RAY_GLASS_COAT_ACTIVE
        GlassRefraction glassRay = glassRefraction(surfPlayer, -V, N, face, surfaceId, behindDist, coat);
#else
        GlassRefraction glassRay = glassRefraction(surfPlayer, -V, N, face, surfaceId, behindDist);
#endif
        float projectedInternal = 0.0;
        bool tir = maxOf(glassRay.internalReflection) > 0.0;
#ifdef GLASS_PATH_DEBUG
        debugPath = GLASS_PATH_NO_PROJECTION;
        debugWaterStart = surfPlayer + glassRay.offset;
        if (dot(glassRay.direction, glassRay.direction) > 0.5) debugWaterDir = glassRay.direction;
        if (tir) debugFlags |= 8;
#endif
        if ((tir || maxOf(glassRay.transmission) > 0.0) && (d1 < 1.0 || tir || glassRay.direction != -V)) {
            vec3 direction = playerToViewDir(glassRay.direction);
            vec3 exitView = surfView + playerToViewDir(glassRay.offset);
            float remaining = max(behindDist - glassRay.thickness, 0.0);
            // 全反射の光線はカメラ側へ戻れる。投影面を越えない範囲で折り返した景色を引く
            if (tir && direction.z > 0.0) remaining = min(remaining, max((-near - exitView.z) / direction.z, 0.0) * 0.5);
            vec3 travel = direction * remaining;
            vec3 skyDirection = direction;
            vec3 skyStart = exitView;
            if (glassRay.waterOutward != vec3(0.0)) {
                // 水槽の対岸と隣の壁では出る向きが違う。水面の側面と同じく、実際の境の軸で水から出す
                vec3 dryDirection = refract(glassRay.direction, -glassRay.waterOutward, WATER_IOR);
                if (dot(dryDirection, dryDirection) > 0.5) skyDirection = playerToViewDir(dryDirection);
                vec3 wetTravel = direction * glassRay.waterLength;
                skyStart += wetTravel;
                travel = wetTravel + skyDirection * (remaining - glassRay.waterLength);
            }
            vec3 target = d1 >= 1.0 && !tir ? skyDirection : exitView + travel;
#ifdef GLASS_PATH_DEBUG
            debugPath = GLASS_PATH_NEAR_PLANE;
#endif
            if (target.z < -near) {
                vec2 uv = viewToScreen(target).xy;
#ifdef GLASS_PATH_DEBUG
                debugPath = GLASS_PATH_OFFSCREEN;
#endif
                if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) {
                    ivec2 refrTexel = ivec2(uv * viewSize());
                    float refrDepth = texelFetch(depthtex1, refrTexel, 0).r;
                    bool valid = refrDepth > d0;
                    float match = 0.0;
                    if (tir || (d1 >= 1.0 && refrDepth < 1.0)) {
                        vec3 rayDir = tir ? direction : skyDirection;
                        vec3 rayStart = tir ? exitView : skyStart;
                        if (!tir) {
                            // 無限遠の向きから得た深度に、有限な出射点を持つ光路を 1 回だけ投影し直す
                            float t = (-linearizeDepth(refrDepth) - rayStart.z) / rayDir.z;
                            vec2 alignedUv = viewToScreen(rayStart + rayDir * max(t, 0.0)).xy;
                            if (t > 0.0 && all(greaterThanEqual(alignedUv, vec2(0.0))) && all(lessThan(alignedUv, vec2(1.0)))) {
                                ivec2 alignedTexel = ivec2(alignedUv * viewSize());
                                float alignedDepth = texelFetch(depthtex1, alignedTexel, 0).r;
                                if (alignedDepth < 1.0) {
                                    uv = alignedUv;
                                    refrTexel = alignedTexel;
                                    refrDepth = alignedDepth;
                                }
                            }
                        }
                        vec3 relative = screenToView(vec3(uv, refrDepth));
                        vec3 hit = relative - rayStart;
                        float alongRay = dot(hit, rayDir);
                        vec3 miss = hit - alongRay * rayDir;
                        // 空から有限面へ移る時も、方向の投影だけでは出射点からの光路が面に届いたとは限らない
                        float tolerance = GLASS_REFLECT_MATCH + max(alongRay, 0.0) * GLASS_REFLECT_MATCH_REL;
                        match = 1.0 - smoothstep(0.0, sqr(tolerance), dot(miss, miss));
                        valid = (refrDepth > d0 || tir) && refrDepth < 1.0 && alongRay > 0.0 && match > 0.0;
                        if (tir && dot(glassRay.direction, face) > 0.0) valid = valid && dot(viewToPlayerDir(relative - surfView), face) >= 0.0;
                    }
                    if (valid && !isHandDepth(refrDepth)) {
                        refrUv = uv;
                        backgroundTexel = refrTexel;
                        backgroundDepth = refrDepth;
                        projectedInternal = tir ? match : 0.0;
                    }
#ifdef GLASS_PATH_DEBUG
                    debugPath = valid ? (isHandDepth(refrDepth) ? GLASS_PATH_HAND : refrDepth < 1.0 ? GLASS_PATH_FINITE : GLASS_PATH_SKY)
                                      : tir ? GLASS_PATH_INTERNAL_MISS : refrDepth <= d0 ? GLASS_PATH_FOREGROUND : GLASS_PATH_SKY_REJECT;
#endif
                }
            }
        }
        // 光源の処理まで出射位置や方向を保持しないよう、奥の深度で水の区間をここで確定する
        glassWaterPath = glassRay.waterLength;
        if (glassWaterPath > 0.0) {
            if (backgroundDepth < 1.0) {
                vec3 point = screenToPlayer(vec3(refrUv, backgroundDepth)) - surfPlayer - glassRay.offset;
                glassWaterPath = min(glassWaterPath, max(dot(point, glassRay.direction), 0.0));
            }
            glassWaterMu = saturate(-glassRay.direction.y);
        }
#ifndef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        // 厚みだけを解く経路では出口に接しない水を辿らない。屈折先の水面から背景までを水中として扱う
        else if (!tir && isGlassMaterial(matT)) {
            float waterDepth = d0;
            vec3 waterNormal;
            vec2 waterLm = lmT;
            int material = matT;
            if (readWaterBehindGlass(backgroundTexel, backgroundDepth, waterDepth, waterNormal, waterLm, material)) {
                vec3 surface = screenToPlayer(vec3(refrUv, waterDepth));
                glassWaterPath = backgroundDepth < 1.0 ? length(screenToPlayer(vec3(refrUv, backgroundDepth)) - surface) : WATER_SKY_PATH;
                vec3 dir = normalize(surface - gbufferModelViewInverse[3].xyz);
                glassWaterMu = saturate(-refract(dir, waterNormal, 1.0 / WATER_IOR).y);
                farWaterFresnel = fresnelDielectric(abs(dot(dir, waterNormal)), WATER_IOR);
                vec3 reflected = reflect(dir, waterReflectNormal(waterNormal, -dir));
                if (waterNormal.y > 0.5) reflected.y = abs(reflected.y);
                farWaterReflection = skyReflectionFallback(reflected, waterLm.y, 0.0);
            }
        }
#endif
#ifdef GLASS_PATH_DEBUG
        if (glassWaterPath > 0.0) debugFlags |= 2;
#endif
        glassEta = glassRay.eta;
        glassFresnel = glassRay.fresnel;
        glassTransmission = glassRay.transmission;
        glassReflection = glassRay.reflection + glassRay.internalReflection * (1.0 - projectedInternal);
        glassScreenReflection = glassRay.internalReflection * (projectedInternal * (1.0 - translucent.a));
    }
#endif
#ifdef GLASS_PATH_DEBUG
    #if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    if (debugGlass && !tracedGlass && debugGlassWaterAhead(debugWaterStart, debugWaterDir)) debugFlags |= 4;
    #else
    if (debugGlass && debugGlassWaterAhead(debugWaterStart, debugWaterDir)) debugFlags |= 4;
    #endif
#endif
    // 不透明面とガラスの奥は同じ関数で鏡面を引く。呼び出しごとに展開されるため分岐の前で 1 回だけ呼ぶ (水は使わない)
#ifdef RAY_GLASS_ANY_MIRROR
    vec3 env = backgroundDepth < 1.0 && !water && !mirrorGlass ? opaqueEnvSpecular(backgroundTexel, refrUv, backgroundDepth) : vec3(0.0);
#else
    vec3 env = backgroundDepth < 1.0 && !water ? opaqueEnvSpecular(backgroundTexel, refrUv, backgroundDepth) : vec3(0.0);
#endif
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    env *= glassScreenWeight;
#endif
    // 装備とガラスは同じ反射バッファを読む。背景と分ける前にまとめ、空の反射やバッファの補間を重複して展開しない
    vec3 surfaceEnv = vec3(0.0);
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    if (armor || (hasSurface && (!water || behindGlass))) {
        vec3 glassNormal = behindGlass ? octDecode(data.rg) : nT;
        vec3 normal = dot(glassNormal, V) < 0.0 ? -glassNormal : glassNormal;
        float glassDist = behindGlass ? length(screenToPlayer(vec3(texcoord, glassDepth))) : dist;
        float glassSky = behindGlass ? unpack2x8(data.b).y : lmT.y;
        float glassRoughness = behindGlass ? translucentRoughness(glassMaterial, surfaceFlags) : roughness;
        surfaceEnv = reflectionAt(texel, glassDist, reflect(-V, normal), glassSky, glassRoughness, vec3(0.0));
    }
#else
    if (armor || (hasSurface && matT != MAT_WATER)) {
        vec3 normal = dot(nT, V) < 0.0 ? -nT : nT;
        surfaceEnv = reflectionAt(texel, dist, reflect(-V, normal), lmT.y, roughness, vec3(0.0));
    }
#endif
    if (!hasSurface) {
#ifdef GLASS_PATH_DEBUG
        imageStore(debugImg, texel, vec4(0.0));
#endif
        vec3 color = scene;
        color += env;
        vec3 result = color * (1.0 - translucent.a) + translucent.rgb;
        // deferred30 が a = 1 + 割合で渡した直接光の鏡面の白飛び分と、ここで足す映り込みの白飛び分を、重なった半透明の分だけ直して渡す
        // (しきい値は別々に掛けるので、両方が白の手前の時は少なめに出る)
        float sparkle = (saturate(sceneIn.a - 1.0) * luminance(scene) + luminance(sparkleExcess(env, getExposure()))) * (1.0 - translucent.a);
#ifdef FIREWORK_GLOW
        // 光る粒 (lib/surface/particle_glow.glsl) の白を超えた分も渡す。遠くの数画素の火花が TAA の箱で潰れない (照らされる半透明はほとんど白を超えない)
        sparkle += luminance(sparkleExcess(translucent.rgb, getExposure()));
#endif
#if SNOW_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
        // 作り直した雪片の輝度 (weather.fsh が速度の b へ加算) も TAA の外で運ぶ。装備の画素の b は鏡面の重み
        bool snow = snowParticlesActive();
        if (snow && !armor) sparkle += min(texelFetch(TEX_VELOCITY, texel, 0).b, luminance(translucent.rgb));
#endif
        if (armor) {
            // 金属・宝石の装備: 前方で照らした色に、不透明の金属と同じ 反射 x 重み を足す (重みは colortex15 の rgb、gbuffers_translucent.fsh)
            vec3 armorWeight = texelFetch(TEX_VELOCITY, texel, 0).rgb;
#if SNOW_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
            // 手前の雪片が b に輝度を足している。装備の F0 の b は r・g の大きい方をほぼ超えないので、その上は粒の分として切る
            if (snow) armorWeight.b = min(armorWeight.b, max(armorWeight.r, armorWeight.g));
#endif
            vec3 armorEnv = surfaceEnv * (armorWeight / ARMOR_ENV_WEIGHT_SCALE);
            result += armorEnv;
            sparkle += luminance(sparkleExcess(armorEnv, getExposure()));
        }
        outColor = vec4(hdrToStore(result), 1.0 + saturate(sparkle / max(luminance(result), 1e-6)));
        return;
    }

    float dither = interleavedGradientNoise(gl_FragCoord.xy, frameCounter);
    float NoV = saturate(dot(N, V));
    vec3 floorPlayer = screenToPlayer(vec3(texcoord, d1));
    bool below = isEyeInWater == 1;
    bool side = water && abs(N.y) < 0.5;
    bool waterLighting = water && !below;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    bool waterThroughGlass = glassWaterPath > 0.0;
    waterLighting = waterLighting || (waterThroughGlass && !below);
#endif
    vec3 color;
    // 鏡面の白飛び分の輝度。TAA (composite20) は明るい点を近傍の箱で潰すので、割合を a = 1 + 割合で渡して TAA の後に足させる
    float sparkleLum = 0.0;

    // 太陽以外の光: 手持ち光源 (内散乱・泡・鏡面) とブロックライトの鏡面 (光源ごとにトレース)。トレースが重いので水とガラスで分岐の前に 1 回だけ集める
    // 法線は水が面の向き、ガラスが N。水中から見た水面は集めない (面の裏は掛けない)
    // 省く項: 太陽 (別に取る)・GI・AO・接触影 (水面の下に不透明面の深度しか無い)
    vec3 lightN = matT != MAT_WATER ? N : abs(N.y) < 0.5 ? waterSideFaceNormal(N) : vec3(0.0, 1.0, 0.0);
    SurfacePoint lp = surfacePoint(surfPlayer, lightN);
    lp.lightmap = lmT;
    lp.texel = texel;
    lp.dither = dither;
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
    bool waterImage = matT == MAT_WATER && isEyeInWater != 1 && abs(N.y) >= 0.5;
    lp.dynamicReflection = dist < (waterImage ? REFLECT_LIGHT_WATER_RANGE : REFLECT_LIGHT_RECEIVER_RANGE)
        && (matT == MAT_GLASS || matT == MAT_STAINED_GLASS || matT == MAT_ICE || waterImage);
#if (REFLECTIONS >= 2) != (RAY_BLOCK_REFLECTIONS >= 2)
    waterImage = waterImage && REFLECTIONS >= 2;
    lp.dynamicReflection = lp.dynamicReflection && (matT == MAT_WATER ? REFLECTIONS >= 2 : RAY_BLOCK_REFLECTIONS >= 2);
#endif
    /*
     * 水面は光源ごとに映す点で像へ渡す (lib/light/blocklight.glsl)。この画素の距離やライトマップで絞ると、映す点から伸びたローブの裾が像と二重に残る
     * ガラス・氷もライトマップで分けない (opaque_shading.fsh と同じく、ローブだけ残るブロックが四角く出る)
     */
    lp.emissiveReflection = waterImage || lp.dynamicReflection;
    lp.waterReflection = waterImage;
#endif
    vec2 handScale = handReflectionSpecularScale(surfPlayer, lp.dynamicReflection);
#ifdef FIREWORK_LIGHT
    // 花火の爆発の光 (lib/light/firework_light.glsl): 鏡面と、水の内散乱 (照度は floodfill に足す)
    LightSample firework = noLight();
    bool fireworkLit = hasFireworkLight() && (matT != MAT_WATER || isEyeInWater != 1);
    int fireworkShadow = FIREWORK_SHADOW_PASS;
    if (fireworkLit) {
        firework = evalFireworkLight(surfPlayer, lmT.y);
        // 遮りは設置光源の鏡面と同じループで辿る (traceVisibility を別に展開すると最適化の打ち切りの限度を越える)
        fireworkShadow = fireworkShadowSetup(firework, surfPlayer, lightN, dither, lp.extraTraceTarget);
        lp.extraTrace = fireworkShadow == FIREWORK_SHADOW_TRACE;
    }
#endif
    SurfaceLights lights = gatherSurfaceLights(lp, SL_SUN_NONE, SL_BLOCK_NONE, 0u);
    if (matT != MAT_WATER || isEyeInWater != 1) lights = gatherSurfaceLights(lp, SL_SUN_NONE, SL_BLOCK_NONE, SL_HAND | SL_BLOCK_SPECULAR_TRACED | SL_EXTRA_TRACE);
    // 水の内散乱に使う floodfill は、ガラス越しに水があるときも同じ箇所で求める
#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    // 遠い海には窓の位置のブロック光を使えないので、窓の周囲の照度は調べない
    bool localWaterLighting = waterLighting && farWaterFresnel == 0.0;
    if (localWaterLighting) lights.block = gatherSurfaceLights(lp, SL_SUN_NONE, SL_BLOCK_FORWARD, 0u).block;
#else
    if (waterLighting) lights.block = gatherSurfaceLights(lp, SL_SUN_NONE, SL_BLOCK_FORWARD, 0u).block;
#endif
#ifdef FIREWORK_LIGHT
    if (fireworkLit) {
        if (fireworkShadow == FIREWORK_SHADOW_BACK) firework = noLight();
        else firework.irradiance *= lights.extraVis;
    #ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        if (localWaterLighting) lights.block += firework.irradiance * saturate(dot(lightN, firework.direction));
    #else
        if (waterLighting) lights.block += firework.irradiance * saturate(dot(lightN, firework.direction));
    #endif
    }
#endif

    vec3 behind = vec3(0.0);
    float behindExcess = 0.0;
    float pathLen = 0.0;
    float muView = 0.0;
    vec3 sunVis = vec3(0.0);
    // 側面の日向はスカイライトと雲影で近似する (影マップは滝の水柱自身の影に掛かり、PCSS のノイズが泡の白に出て砂嵐のようにざらついた)
    if (waterLighting) {
        if (!water || side) sunVis = vec3(smoothstep(0.6, 0.95, lmT.y)) * getCloudShadow(surfPlayer);
        else sunVis = texelFetch(TEX_WATER_SUNVIS, texel, 0).rgb; // 上向きの水面の影 (PCSS) は composite1 が求める
    }
    float eta = below ? 1.0 / WATER_IOR : WATER_IOR;
    float F;
#ifdef RAY_GLASS_COAT_ACTIVE
    float glassDielectricF;
#endif
    vec3 waterRefrDir;
    if (water) {
        waterRefrDir = refract(-V, N, 1.0 / eta);
        // composite1 / composite2_c が求めた屈折先の色と水の経路長。全反射の画素は屈折先を使わない
        if (dot(waterRefrDir, waterRefrDir) >= 0.5) {
            vec4 refr = readWaterRefraction(texel);
            behind = refr.rgb;
            behindExcess = texelFetch(TEX_WATER_SUNVIS, texel, 0).a;
            if (!below) {
                pathLen = refr.a;
                muView = saturate(-waterRefrDir.y);
            }
        }
    } else {
        // ガラス・氷・スライム等
#if TRANSLUCENT_BLOCK_MATERIAL > 0
        eta = glass ? glassOpticalIor(surfaceId) : GLASS_IOR;
#else
        eta = matT == MAT_ICE ? ICE_IOR : GLASS_IOR;
#endif
#ifdef RAY_GLASS_ANY_MIRROR
        if (mirrorGlass) F = 1.0;
        else
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        if (traceGlass) {
            eta = glassEta;
            F = glassFresnel;
        } else
#endif
#ifdef RAY_GLASS_COAT_ACTIVE
        {
            glassDielectricF = fresnelDielectric(NoV, eta);
            F = glassCoatFresnel(glassDielectricF, coat);
        }
#else
        F = fresnelDielectric(NoV, eta);
#endif
#if WATER_REFRACTION >= 1 && TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
#ifdef RAY_GLASS_ANY_MIRROR
        if (!mirrorGlass)
#endif
        if ((matT == MAT_ICE || matT == MAT_SLIME_HONEY
    #if TRANSLUCENT_BLOCK_MATERIAL == 2 || (TRANSLUCENT_BLOCK_MATERIAL > 0 && (TRANSLUCENT_BLOCK_CAUSTIC_MODE >= 2 || REFLECTOR_GLASS_CAUSTIC_MODE >= 2))
                || glass
    #endif
        )
    #if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
                && !traceGlass
    #endif
        ) {
            vec3 bend = N;
    #if TRANSLUCENT_BLOCK_MATERIAL > 0
            // 厚みのない近似ではガラスの平行な面の光は直進し、面の傾きの分だけずれる
            if (isGlassMaterial(matT)) bend -= backFace ? -faceRef : faceRef;
    #endif
            vec2 offset = playerToViewDir(bend).xy * THICK_TRANSLUCENT_REFRACTION;
    #if TRANSLUCENT_BLOCK_MATERIAL == 2 && TRANSLUCENT_BLOCK_DETAIL_QUALITY == 0
            // ガラスのずれが画素より十分小さければ深度を引き直す価値がない。氷とゲルの元の屈折は残す
            const float minGlassBendPx = 0.25;
            vec2 pixelOffset = offset * vec2(viewWidth, viewHeight);
            bool visibleBend = !isGlassMaterial(matT) || dot(pixelOffset, pixelOffset) >= sqr(minGlassBendPx);
            if (visibleBend && validRefraction(texcoord + offset, d0)) refrUv = texcoord + offset;
    #else
            if (validRefraction(texcoord + offset, d0)) refrUv = texcoord + offset;
    #endif
        }
#endif
#ifdef RAY_GLASS_ANY_MIRROR
        if (!mirrorGlass) {
#endif
        vec4 behindRaw = refrUv == texcoord ? sceneIn : hdrFromStore(textureLod(colortex0, refrUv, 0.0));
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        if (tracedColor) behindRaw = mix(vec4(glassColor, 1.0), behindRaw, glassScreenWeight);
#endif
        behind = behindRaw.rgb;
        behindExcess = behindSparkle(behindRaw);
        if (backgroundDepth < 1.0) {
            behind += env;
            behindExcess += luminance(sparkleExcess(env, getExposure()));
        }
        vec3 behindPlayer = floorPlayer;
        vec3 backgroundDir = -V;
#if CLOUDS >= 2 && defined HAS_SKY
        bool cloudLayerBehind = backgroundDepth < 1.0 && isEyeInWater == 0 && cameraPosition.y > cloudLowestBase();
#else
        const bool cloudLayerBehind = false;
#endif
#ifdef CLOUD_INTERIOR_FOG
        bool cloudFogBehind = isEyeInWater == 0 && frameData.skyParams[4].a > 0.0;
#else
        const bool cloudFogBehind = false;
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        if (traceGlass) {
            if (refrUv != texcoord && (cloudLayerBehind || cloudFogBehind)) {
                behindPlayer = screenToPlayer(vec3(refrUv, backgroundDepth));
                backgroundDir = normalize(behindPlayer);
            }
            pathLen = glassWaterPath;
            muView = glassWaterMu;
        }
#endif
#if CLOUDS >= 2 && defined HAS_SKY
        // ガラスの向こうの地形の手前の雲: fog_apply はガラスまでの分 (cloudFrontPart) だけを掛けるので、ガラスから地形までの残りをここで掛ける
        // (掛けないと、雲の中や雲の上から窓越しに見た地形が雲に霞まない)
        if (cloudLayerBehind) {
            vec4 clouds = getCloudLayer(backgroundTexel);
            vec4 back = cloudBackPart(clouds, cloudFrontPart(clouds, backgroundDir, dist, length(behindPlayer)));
            behind = behind * back.a + back.rgb;
            behindExcess *= back.a;
        }
#endif
#ifdef CLOUD_INTERIOR_FOG
        // 雲の中の霧: ガラスの向こうの背景には、ガラスから奥の面 (空は無限遠) までの分を先に掛ける。ガラスまでの分は fog_apply が全体に掛ける
        if (cloudFogBehind) {
            vec4 backFog = cloudInteriorFog(backgroundDir, dist, backgroundDepth >= 1.0 ? CLOUD_RAY_FAR : length(behindPlayer));
            behind = behind * backFog.a + backFog.rgb;
            behindExcess *= backFog.a;
        }
#endif
#ifdef RAY_GLASS_ANY_MIRROR
        }
#endif
    }

#ifdef GLASS_PATH_DEBUG
    if (debugPath == GLASS_PATH_FLAT && refrUv != texcoord) debugPath = GLASS_PATH_OFFSET;
    #if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    vec2 traceDiag = imageLoad(debugImg, texel).ba;
    #if DEBUG_VIEW == 16
    if (debugAverageFace) traceDiag.x += 128.0;
    #endif
    if (debugTracePath != 0) debugPath = debugTracePath;
    if ((int(traceDiag.y) & GLASS_TRACE_WATER_EXIT) != 0) debugFlags |= 128;
    #else
    const vec2 traceDiag = vec2(0.0);
    #endif
    imageStore(debugImg, texel, vec4(float(debugPath), float(debugFlags), traceDiag));
#endif
    // 水面から入る場合とガラスの裏から入る場合で水の散乱の式を重複させない
    if (pathLen > 0.0) {
        vec3 T, inscatter;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        if (below) inscatter = underwaterFogSegment(pathLen, false, vec3(0.0), T);
        else
#endif
        {
            T = exp(-waterExtinction() * pathLen);
            inscatter = waterInscatter(lmT.y, sunVis, lights.block + handIrradiance(lights, vec3(0.0, 1.0, 0.0)), muView, pathLen);
        }
        behind = behind * T + inscatter;
        behindExcess *= luminance(T);
    }
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    if (farWaterFresnel > 0.0) {
        behind = mix(behind, farWaterReflection, farWaterFresnel);
        behindExcess *= 1.0 - farWaterFresnel;
    }
#endif

    vec3 spec;
    vec3 sunSpecVis;
    float specF0 = WATER_F0;
    float lightAlpha, sunAlpha;
    float glitter = 1.0;
    float foam = 0.0;
    vec3 foamColor;
#ifdef FIREWORK_LIGHT
    float fireworkGain = SPECULAR_BLOCK_STRENGTH;
#endif
    if (water) {
        WaterSea sea = waterSeaState(lmT.y);
        // 側面 (滝・流れの段差・水槽): 幾何の向きは面の軸。波は側面専用の落ちる水の乱れ (lib/common/water.glsl の waterFallNormal)
        float NoVGeo = abs(dot(V, lightN));
        WaterLod lod = waterLod(sea, dist, NoVGeo);
        float footprint = lod.footprint;
        // 側面で上向きの水面の NoV (|V.y|) を使うと、真横から見た側面で画素が無限に大きいとみなされ、海の波の分散が全部
        // 太陽の鏡面の粗さへ回って側面に白っぽい幅広のつやが乗っていた
        vec2 unresolved = side ? vec2(waterFallUnresolvedSlopeVar(footprint), 0.0) : lod.unresolved;
        float unresolvedVar = unresolved.x;
        // 上から見た上向きの水面だけ、画素より細かい波の粗さでフレネルと反射方向を均す (composite.csh と同じ)
        float roughVar = !below && N.y > 0.5 ? unresolvedVar : 0.0;
        F = dot(waterRefrDir, waterRefrDir) >= 0.5 ? fresnelDielectric(waterRoughNoV(NoV, roughVar, lod.roughFar), eta) : 1.0;
        sunSpecVis = sunVis * getCloudSunDiscVisibility();
        // 反射と太陽
        vec3 R = reflect(-V, below ? N : waterReflectNormal(N, V));
        /*
         * composite.csh と同じく、下向きの反射は平均水面でもう一度反射させる。上向きの水面だけ
         * (側面で折り返すと、少し上から見た滝が足元の地面ではなく空を映し、側面全体が白っぽく光っていた)
         */
        if (!below && !side) R.y = abs(R.y);
        // 空を引く方向だけ持ち上げる (物に当たった反射は composite.csh が持ち上げない方向で辿った結果)
        vec3 R0 = R;
        R = waterRoughReflectDir(R, roughVar);
        vec3 refl;
#if REFLECTIONS > 0
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
        // 半解像度の反射は最前面のガラス用。奥の水は空と通常のフル解像度の鏡面を使う
        float skyWeight = 0.0;
        vec4 rs = behindGlass ? vec4(0.0) : sampleWaterReflection(texel, dist, lod.mirror, skyWeight);
#else
        float skyWeight;
        vec4 rs = sampleWaterReflection(texel, dist, lod.mirror, skyWeight);
#endif
        vec3 fallback = below ? vec3(0.0) : skyReflectionFallback(R, lmT.y, 0.0);
        // 空の映り込みにも描画距離までのフォグを掛ける (物の映り込みは composite / composite1 が当たりまでの距離で掛けた)
        vec3 fogT = vec3(1.0), fogS = vec3(0.0);
        if (isEyeInWater == 0) {
            fogMediumInit();
            reflectionFogTermsSky(surfPlayer, R, dist, fogRenderDistance(), fogT, fogS);
        }
        fallback = fallback * fogT + fogS;
        if (rs.a > 0.0) {
#if REFLECTIONS == 4
            vec3 sky = fallback;
#else
            vec3 sky = skyWeight > 0.0 && R.y > 0.0 ? waterSkyReflection(R0, roughVar, lmT.y, lod.roughFar) * fogT + fogS : fallback;
#endif
            refl = mix(fallback, (rs.rgb + sky * skyWeight) / rs.a, saturate(rs.a * 4.0));
        } else {
            refl = fallback;
        }
        // フル解像度の SSR と手前の火花は composite1 (water_trace.fsh) が合成して渡す (a = 物の映り込みの重み)
        vec4 mirror = hdrFromStore(texelFetch(TEX_SURFACE_MIRROR, texel, 0));
        refl = refl * (1.0 - mirror.a) + mirror.rgb;
#else
        refl = below ? vec3(0.0) : skyReflectionFallback(R, lmT.y, 0.0);
#endif
#ifdef CAMERA_PL
        // PL フィルター: 映り込みはフレネルと同じ角で偏光する (ブルースター角 53° 付近で消える)
        refl *= polarizerReflection(V, N, eta);
#endif
        spec = refl * F;
        color = behind * (1.0 - F);
        sparkleLum = behindExcess * (1.0 - F);
        if (below) {
            /*
             * 水中から見た水面は composite1 が colortex4 の水面の奥の分を F だけ消して a に F を足してある
             * (水面の奥の半透明が全反射に透けないように)。屈折先は (1 - a) で、反射は a の外で足す
             */
            float transmit = F < 1.0 ? 1.0 - translucent.a : 0.0;
            color = behind * transmit;
            sparkleLum = behindExcess * transmit;
            translucent.a = 0.0;
        }
        if (!below) {
            // 太陽・灯りの照り返しの粗さ: 表した波の斜面は法線が受け持つので、光学的に滑らかな水に、画素より細かい波と画素の中・露光の間の法線の揺れを足す
            // 側面 (滝) は落ちる水の乱れに任せ、幅のある淡いつやを残す
            lightAlpha = side ? sqrt(sqr(WATER_ROUGHNESS) + unresolvedVar)
                : sqrt(sqr(WATER_SUN_ROUGHNESS) + unresolvedVar + lod.pixelSlopeVar);
            sunAlpha = lightAlpha;
            // 上向きの面だけ: 長い 3 層の高さと Jacobian (波頭の透過光・泡・さざ波の強さのむら)。視差の位置ずれは長い波では画素未満
            bool top = N.y > 0.5;
            vec3 surfWorld = surfPlayer + cameraPosition;
            vec4 waves = vec4(0.0);
            if (top && lod.heights > 0.0) waves = waterWaveSum(sea, surfWorld.xz, 0, 3, footprint);
            // 波頭は絶対の高さで測る (高さの RMS だけで割ると、ほぼ平らな湖も海と同じだけ光る)
            float crest = smoothstep(0.0, max(2.0 * sea.heightRms, WATER_CREST_HEIGHT), waves.x);
            // 粗さへ回した細かい波の分は、太陽 (月) を映す点の集まりとして描く (WATER_GLITTER)
#ifdef RAY_WATER_GLINT_SPLIT
            if (top && lod.heights > 0.0 && maxOf(sunSpecVis) > 0.0) {
                sunAlpha = texelFetch(TEX_WATER_GLINT_ALPHA, texel, 0).a;
                glitter = texelFetch(TEX_WATER_GLINT_GAIN, texel, 0).b;
            }
#elif defined WATER_GLITTER && !defined WORLD_NETHER
            // 日陰・雲の影では光源が映らないので探さない (ネザーは天体の照度が 0 なので段ごと外す)
            if (top && lod.heights > 0.0 && maxOf(sunSpecVis) > 0.0) {
                // 太陽 (月) の照り返しの粗さだけに、場所ごとのさざ波の強さのむらを掛ける (灯りの照り返しと反射の向きは一様のまま)
                vec2 crestGrad;
                float ripple = waterGlintPatch(vec3(sea.amp[0], sea.amp[1], sea.amp[2]), vec2(sea.amp[GLINT_SHORT_FIRST], sea.amp[GLINT_SHORT_FIRST + 1]),
                    surfWorld.xz, footprint, waves.xyz, crestGrad);
                sunAlpha = sqrt(sqr(lightAlpha) + (ripple - 1.0) * unresolvedVar);
                vec2 glintPos = screenToPlayer(vec3(removeTaaJitter(texcoord), d0)).xz + cameraPosition.xz;
                glitter = waterGlitter(glintPos, N, V, unshadowedSun().direction, sqr(sunAlpha), unresolved * ripple,
                    dist * 2.0 / (gbufferProjection[1][1] * viewSize().y), NoVGeo, crestGrad);
                /*
                 * 念のための保護: 倍率が有限でない画素は滑らかなローブに戻す (鏡面の上限の min が NaN を円盤の明るさに置き換えるため)
                 * isnan / isinf は最適化で消えることがあるので、指数のビットで調べる
                 */
                if (!waterGlintFinite(glitter)) glitter = 1.0;
            }
#endif
#if defined FIREWORK_LIGHT && REFLECTIONS > 0 && defined FIREWORK_GLOW
            if (!side && fireworkLit && fireworkLight.sparkDraw.x != 0u) fireworkGain *= mix(1.0, FIREWORK_MIRROR_LOBE_SCALE, lod.mirror);
#endif

            if (top) {
                LightSample sun = unshadowedSun();

                /*
                 * 波頭の透過光: 太陽の側を低く見た時だけ (視線が薄い波頭を横切る)。見下ろすと水に入った光は下へ進み、上へ返るのは
                 * 内散乱の後方散乱だけ。視線の水平の向きだけで決めると、真下を見た時にカメラの真下を頂点にして太陽の方へ開く扇になった
                 */
                float back = saturate(dot(-V, sun.direction));
                float grazing = 1.0 - smoothstep(WATER_CREST_GRAZE.x, WATER_CREST_GRAZE.y, NoVGeo);
                float sss = WATER_CREST_SSS * crest * sqr(sqr(back)) * grazing * (1.0 - F);
                color += sun.irradiance * sunVis * waterScattering() / waterExtinction() * sss;

                // 泡: 崩れかけた波頭の白波 (沖だけ。視線に沿った水の厚みが薄い水際には出さない)
                float t = frameTimeCounter;
                float pattern = valueNoise3d(vec3(surfWorld.xz * 3.0, t * 0.4)) * 0.6
                    + valueNoise3d(vec3(surfWorld.xz * 9.0, t * 0.9)) * 0.4;
                float offshore = d1 < 1.0 ? smoothstep(0.0, FOAM_SHORE_WIDTH, distance(floorPlayer, surfPlayer)) : 1.0;
                float J = waterJacobian(waves);
                float cap = smoothstep(WHITECAP_J0, WHITECAP_J1, J) * smoothstep(WHITECAP_WIND0, WHITECAP_WIND1, sea.wind)
                    * smoothstep(0.3, 0.6, pattern) * offshore;
                foam = saturate(cap * WATER_FOAM) * FOAM_OPACITY;
                if (foam > 0.0) foamColor = foamRadiance(surfPlayer, vec3(0.0, 1.0, 0.0), lmT, sunVis, lights);
            }
        }
    } else {
        vec3 transmit = vec3(1.0 - translucent.a);
        vec4 sunAndBack = texelFetch(TEX_WATER_SUNVIS, texel, 0);
        vec3 reflectionWeight = vec3(F);
        specF0 = GLASS_F0;
        bool legacyTint = true;
#ifdef RAY_GLASS_ANY_MIRROR
        if (mirrorGlass) {
            transmit = vec3(0.0);
            specF0 = 1.0;
            legacyTint = false;
        } else
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        if (traceGlass) {
            transmit *= glassTransmission;
            reflectionWeight = glassReflection;
            specF0 = glassOpticalF0(eta);
    #ifdef RAY_GLASS_COAT_ACTIVE
            specF0 = glassCoatFresnel(specF0, coat);
    #endif
    #if TRANSLUCENT_BLOCK_MATERIAL > 0
            legacyTint = false;
    #endif
        } else
#endif
#if TRANSLUCENT_BLOCK_MATERIAL > 0
        if (glass) {
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0 && !defined RAY_GLASS_COAT_ACTIVE
            int backId = int(sunAndBack.a);
#endif
            vec3 ti = glassCellTransmittance(surfaceId);
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    #ifndef RAY_GLASS_COAT_ACTIVE
            if (backId != BLOCK_AIR) ti *= glassCellTransmittance(backId);
    #endif
            // 吸収の距離は入射角ではなくガラス内の屈折角で伸びる
            vec3 slabTransmission;
#ifdef RAY_GLASS_COAT_ACTIVE
            glassSlabFresnel2(F, glassDielectricF, glassAbsorption(ti, NoV, eta, glassThickness(surfaceId, faceRef.y)), reflectionWeight, slabTransmission);
#else
            glassSlabFresnel(F, glassAbsorption(ti, NoV, eta, glassThickness(surfaceId, faceRef.y)), reflectionWeight, slabTransmission);
#endif
#else
            vec3 slabTransmission;
#ifdef RAY_GLASS_COAT_ACTIVE
            glassSlabFresnel2(F, glassDielectricF, ti, reflectionWeight, slabTransmission);
#else
            glassSlabFresnel(F, ti, reflectionWeight, slabTransmission);
#endif
#endif
            transmit *= slabTransmission;
            specF0 = glassOpticalF0(eta);
#ifdef RAY_GLASS_COAT_ACTIVE
            specF0 = glassCoatFresnel(specF0, coat);
#endif
            legacyTint = false;
        } else
#endif
        transmit *= 1.0 - F;
        if (legacyTint && tintIndex > 0) {
            vec4 tint = getTint(tintIndex - 1);
            transmit *= mix(vec3(1.0), tint.rgb, tint.a * GLASS_TINT_STRENGTH);
        }
        outTranslucentTransmission.rgb = transmit;
#ifdef RAY_GLASS_ANY_MIRROR
        if (mirrorGlass || isGlassMaterial(matT)) outTranslucentTransmission.a = -1.0;
#else
        if (isGlassMaterial(matT)) outTranslucentTransmission.a = -1.0;
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        // 内部全反射の像はレンズへ直進した光に含めない
        if (traceGlass) transmit += glassScreenReflection;
#endif
        vec3 refl = surfaceEnv;
#if RAY_BLOCK_REFLECTIONS > 0
        if (roughness < MIRROR_ROUGHNESS) {
            vec4 mirror = readWaterRefraction(texel);
            refl = refl * (1.0 - mirror.a) + mirror.rgb;
        }
#endif
#ifdef CAMERA_PL
#ifdef RAY_GLASS_COAT_ACTIVE
        refl *= glassCoatPolarization(polarizerReflection(V, N, eta), fresnelDielectric(NoV, eta), F);
#else
        refl *= polarizerReflection(V, N, eta);
#endif
#endif
        sunSpecVis = sunAndBack.rgb * getCloudSunDiscVisibility();
        lightAlpha = max(roughness * roughness, MIN_ROUGHNESS);
        sunAlpha = lightAlpha;
        // 前方で照らした拡散 (translucent.rgb) は鏡面で反射する F の分を除く (太陽の鏡面を足すので、その分だけ明るくならないように)
        spec = refl * reflectionWeight;
        color = behind * transmit + translucent.rgb * (1.0 - F);
        sparkleLum = behindExcess * luminance(transmit);
#if defined FIREWORK_LIGHT && RAY_BLOCK_REFLECTIONS > 0 && defined FIREWORK_GLOW
        if (roughness < MIRROR_ROUGHNESS && fireworkLit && fireworkLight.sparkDraw.x != 0u) fireworkGain *= FIREWORK_MIRROR_LOBE_SCALE;
#endif
    }

    if (!water || !below) {
        // 上面の照り返しは傾きの分布をガウスにする (WATER_GLITTER の点も同じ分布)。側面は落ちる水の乱れの裾を残す
        // 水とガラスで光源ごとの鏡面を重複して展開すると、コンパイラの最適化の限度に近づく
        bool gaussian = water && !side;
        spec += sunSpecular(N, V, specF0, sunAlpha, sunSpecVis, glitter, gaussian)
            + localLightSpecular(lights, N, V, specF0, lightAlpha, gaussian, handScale);
#ifdef FIREWORK_LIGHT
        // 灯りと同じ粗さ (画素より細かい波と露光の間の法線の揺れ) で、波の法線に沿って縦に伸びた光の柱になる
        if (fireworkLit) spec += dielectricSpecular(N, V, specF0, lightAlpha, firework, 1.0, 1.0, gaussian) * fireworkGain;
#endif
        sparkleLum += luminance(sparkleExcess(spec, getExposure()));
    }
    color += spec;
    if (!water) {
        outColor = vec4(hdrToStore(color), 1.0 + saturate(sparkleLum / max(luminance(color), 1e-6)));
        return;
    }
    if (foam > 0.0) color = mix(color, foamColor, foam);
    sparkleLum *= 1.0 - foam;

    // 水の上に重なった物 (WATER_TEXTURE の水テクスチャ・パーティクル・雨) を重ねる
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    if (behindGlass) {
        // 水の色は解決済みなので、ガラスの透過色と手前の反射を同じ画素に重ねるだけでよい
        float glassNoV = abs(dot(octDecode(data.rg), V));
        vec3 tint = vec3(1.0);
        float glassIor = glassMaterial == MAT_ICE ? ICE_IOR : GLASS_IOR;
#if TRANSLUCENT_BLOCK_MATERIAL > 0
        int id = tintIndex > 0 ? BLOCK_WATER + tintIndex - 1 : BLOCK_GLASS;
        glassIor = glassOpticalIor(id);
        tint = glassCellTransmittance(id);
#else
        if (tintIndex > 0) {
            vec4 legacy = getTint(tintIndex - 1);
            tint = mix(vec3(1.0), legacy.rgb, legacy.a * GLASS_TINT_STRENGTH);
        }
#endif
        float glassFresnel = fresnelDielectric(glassNoV, glassIor);
#ifdef RAY_GLASS_COAT_ACTIVE
        glassFresnel = glassCoatFresnel(glassFresnel, glassCoatStrength(id));
#endif
        vec3 through = tint * (1.0 - glassFresnel);
        color *= through;
        sparkleLum *= luminance(through);
        outTranslucentTransmission = vec4(through * (1.0 - translucent.a),
            isGlassMaterial(glassMaterial) ? -1.0 : 1.0 - translucent.a);
        translucent.rgb = translucent.rgb * (1.0 - glassFresnel) + surfaceEnv * glassFresnel;
    }
#endif
    vec3 result = color * (1.0 - translucent.a) + translucent.rgb;
    float sparkleShare = saturate(sparkleLum * (1.0 - translucent.a) / max(luminance(result), 1e-6));
    outColor = vec4(hdrToStore(result), 1.0 + sparkleShare);
}
