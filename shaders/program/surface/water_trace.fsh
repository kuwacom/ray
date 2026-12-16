/*
 * composite1: 水面の光線を辿る部分。屈折先の色と水の中の経路長 (TEX_WATER_REFR / TEX_WATER_REFR_SPLIT)、上向きの水面の太陽の可視率と屈折先の白飛び分
 * (STORE_WATER_SUNVIS)、水面のフル解像度の鏡面 SSR (STORE_SURFACE_MIRROR) を書き、半透明の合成 (composite2) が読む
 * 後の 2 つは deferred だけで使う image を鏡面と合成の間だけ借りる (lib/buffers/slots.glsl)。colortex の枚数を 16 に収めるため
 * surface モジュール (lib/surface)
 *
 * 屈折 (WATER_REFRACTION 1 = 屈折方向に水深分進めて投影 + 深度検証, 2 = 屈折方向のレイマーチ)
 * 上から見た水面の屈折の方式 (WATER_REFRACTION_MODE): A = 波で曲がった分だけ / B = 屈折のまま画面の端で弱める /
 * D = 屈折のまま、画面に無い屈折先はボクセルで辿る (水底が浅く見える)
 * 側面 (滝・水槽): 水の厚みはボクセルで水を出る所まで / 出る面で空気へもう一度屈折
 *
 * 合成と別のパスにするのは、光線を辿る処理と影は深度の読みを待つ時間が長く、同時に動くワープの数で速さが決まるため。
 * 合成のシェーダーに入ると、レジスタの数が合成の重い経路 (影・きらめき・光源のトレース) で決まってワープが減り、
 * 水の画素の全部の処理が何倍も遅くなっていた
 * 水の奥の半透明の層 (水より先に描かれたガラスなど) も屈折した位置から読み直し、colortex4 を書き直す (refractBehindLayer)
 * 方式 D で画面の端か外を指した画素は composite2_c に渡す
 * 水でない画素は colortex4 をそのまま写し、屈折の枠はガラスのフル解像度の鏡面 SSR に使う
 */
// このプログラムで書く image (lib/buffers/images.glsl。宣言は 8 個まで)
#define IMG_GI_RAW
#define IMG_BLOCKLIGHT_RAW
#define WATER_CAUSTICS_SECONDARY
#define SECONDARY_HAND_SHADOWS
#define SSBO_SPARK_SCREEN
#define SSBO_WATER_BEHIND_GLASS
#define WATER_VOXEL_FACE_READ
//@include "/lib/common/common.glsl"
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    //@include "/lib/buffers/water_behind_glass.glsl"
#endif
//@include "/lib/surface/surface.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/surface/screen_trace.glsl"
//@include "/lib/surface/reflection.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    //@include "/lib/surface/glass_optics.glsl"
    //@include "/lib/common/glass_depth.glsl"
    //@include "/lib/sky/sky_color.glsl"
#endif
//@include "/lib/common/front_depth.glsl"
//@include "/lib/surface/composite_specular.glsl"
//@include "/lib/surface/water_shading.glsl"
//@include "/lib/surface/water_refraction_trace.glsl"
//@include "/lib/surface/water_underside.glsl"
//@include "/lib/light/entity_tri.glsl"
//@include "/lib/light/hand_light.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/surface/lighting.glsl"
#ifdef RAY_GLASS_COAT_ACTIVE
    //@include "/lib/light/glass_coat.glsl"
#endif
//@include "/lib/sky/beacon_beam_shape.glsl"
#if REFLECTIONS > 0 && defined FIREWORK_LIGHT && defined FIREWORK_GLOW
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
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    #include "/lib/buffers/surface_layers.glsl"
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/transforms.glsl"
    #include "/lib/ids/material_ids.glsl"
    #include "/lib/buffers/water_behind_glass.glsl"
#endif
#include "/lib/common/color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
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
#include "/lib/common/front_depth.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/surface/reflection.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    #include "/lib/surface/glass_optics.glsl"
    #include "/lib/common/glass_depth.glsl"
#endif
#include "/lib/surface/composite_specular.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/surface/material_emission.glsl"
#include "/lib/surface/offscreen_gi.glsl"
#include "/lib/surface/water_shading.glsl"
#include "/lib/surface/translucent_layer.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/water_refraction_trace.glsl"
#include "/lib/surface/water_underside.glsl"
#ifdef RAY_GLASS_COAT_ACTIVE
#endif
#include "/lib/sky/beacon_beam_shape.glsl"
#if REFLECTIONS > 0 && defined FIREWORK_LIGHT && defined FIREWORK_GLOW
    #include "/lib/buffers/firework_light.glsl"
    #include "/lib/light/firework_light.glsl"
    #include "/lib/buffers/surface_layers.glsl"
    #include "/lib/surface/spark_screen.glsl"
    #include "/lib/surface/firework_reflection.glsl"
#endif
// END GENERATED includes

#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
/* RENDERTARGETS: 7,4 */
#else
/* RENDERTARGETS: 14,4 */
#endif
// 全画面クアッド (program/common/fullscreen.vsh) の UV
in vec2 texcoord;
layout(location = 0) out vec4 outRefraction;
// 半透明の色 (TEX_TRANSLUCENT) を書き直す。水の画素だけ奥の層を屈折した位置から読み直し、他はそのまま写す
// (書く colortex は読む側と入れ替わるので、捨てた画素は古い中身になる。合成は全画素で読むため discard しない)
layout(location = 1) out vec4 outTranslucent;

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
    float d0 = texelFetch(depthtex0, texel, 0).r;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    vec3 nT;
    vec2 lmT;
    int matT;
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    vec4 surface = texelFetch(colortex5, texel, 0);
    decodeTranslucentData(surface, nT, lmT, matT);
    int surfaceFlags = decodeId8(unpack2x8(surface.a).y);
#else
    decodeTranslucentData(texelFetch(colortex5, texel, 0), nT, lmT, matT);
    const int surfaceFlags = 0;
#endif
    vec4 translucent = texelFetch(TEX_TRANSLUCENT, texel, 0);
    outTranslucent = translucent;
    bool hasSurface = d0 < d1 && !isFrontHandDepth(d0, matT) && isReflectiveTranslucent(matT);
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
#ifdef RAY_GLASS_ANY_MIRROR
    int tint = translucentTintIndex(surfaceFlags);
    int id = tint > 0 ? BLOCK_WATER + tint - 1 : BLOCK_GLASS;
    bool behindGlass = hasSurface && !(isGlassMaterial(matT) && isMirrorGlass(id)) && readWaterBehindGlass(texel, d1, d0, nT, lmT, matT);
#else
    bool behindGlass = hasSurface && readWaterBehindGlass(texel, d1, d0, nT, lmT, matT);
#endif
#endif
    bool water = hasSurface && matT == MAT_WATER;
    outRefraction = vec4(0.0);
    if (!hasSurface) return;
    float dither = interleavedGradientNoise(gl_FragCoord.xy, frameCounter);
    vec3 surfView = screenToView(vec3(texcoord, d0));
    vec3 surfPlayer = viewToPlayer(surfView);
    float dist = length(surfView);
    vec3 V = -viewToPlayerDir(surfView) / max(dist, 1e-4);
    // 表裏は合成 (composite2) と同じく面の向きで決める
    vec3 faceRef = !water ? nT : abs(nT.y) >= 0.5 ? vec3(0.0, sign(nT.y), 0.0) : waterSideFaceNormal(nT);
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    if (isGlassMaterial(matT)) faceRef = glassFaceAxis(nT);
#endif
    vec3 N = dot(faceRef, V) < 0.0 ? -nT : nT;
    bool below = isEyeInWater == 1;
    bool side = abs(N.y) < 0.5;
    // ガラスの PCSS もここで求め、composite2 に影マップのトレースを展開させない
    vec3 sunVis = vec3(0.0);
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    // ガラスは鏡面にだけ可視率を使うので、光が裏から来て鏡面が 0 の画素は影を読まない
    bool receivesSun = water ? !below && !side : !isGlassMaterial(matT) || dot(N, getCelestialLight().direction) > 0.0;
    if (receivesSun) {
#else
    if (!water || (!below && !side)) {
#endif
        sunVis = surfaceSunVisibility(surfPlayer, water ? vec3(0.0, 1.0, 0.0) : N, lmT.y, dither);
    }
    if (!water) {
#ifdef RAY_GLASS_COAT_ACTIVE
        // 屈折の合成で ID から表を引き直さないよう、光の可視率と一緒に渡す
        int tintIndex = translucentTintIndex(surfaceFlags);
        int id = tintIndex > 0 ? BLOCK_WATER + tintIndex - 1 : isGlassMaterial(matT) ? BLOCK_GLASS : BLOCK_AIR;
    #ifdef RAY_GLASS_ANY_MIRROR
        float coat = isMirrorGlass(id) ? 1.0 : glassCoatStrength(id);
    #else
        float coat = glassCoatStrength(id);
    #endif
        imageStore(STORE_WATER_SUNVIS, texel, vec4(sunVis, coat));
#elif TRANSLUCENT_BLOCK_MATERIAL > 0
        int backId = BLOCK_AIR;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        if (isGlassMaterial(matT)) {
            int tintIndex = translucentTintIndex(surfaceFlags);
            int surfaceId = tintIndex > 0 ? BLOCK_WATER + tintIndex - 1 : BLOCK_GLASS;
            backId = glassBackCell(surfPlayer, faceRef, surfaceId);
        }
#endif
        // 水でない画素の a は空いているので、合成側にボクセルの読みを展開せずに済む
        imageStore(STORE_WATER_SUNVIS, texel, vec4(sunVis, float(backId)));
#else
        imageStore(STORE_WATER_SUNVIS, texel, vec4(sunVis, 0.0));
#endif
#if RAY_BLOCK_REFLECTIONS > 0
        if (translucentRoughness(matT, surfaceFlags) < MIRROR_ROUGHNESS) outRefraction = texelFetch(TEX_EARLY_MIRROR, texel, 0);
#endif
        return;
    }
    vec3 floorPlayer = screenToPlayer(vec3(texcoord, d1));
    float eta = below ? 1.0 / WATER_IOR : WATER_IOR;
    vec3 faceN = side ? waterSideFaceNormal(N) : vec3(0.0, 1.0, 0.0);
    vec3 refrDir = refract(-V, N, 1.0 / eta);
    bool refracts = dot(refrDir, refrDir) > 0.5;
    float undersideF = below ? (refracts ? fresnelDielectric(dot(N, V), eta) : 1.0) : 0.0;

    // 側面から入った光が水を出る所 (水の厚み)
    vec3 exitOutward = vec3(0.0);
    float exitDist = -1.0;
    // 面のすぐ内側 (水のセル)。深度の精度の分だけ遠いほど深く入れる
    float surfaceInset = 0.01 + dist * 0.002;
    if (!below && side && refracts) {
        vec3 insidePlayer = surfPlayer + refrDir * surfaceInset;
        exitDist = waterBoundaryDistance(insidePlayer, refrDir, true, 0.0, exitOutward);
        if (exitDist > 0.0) exitDist += surfaceInset;
    }

    vec2 refrUv = texcoord;
    float floorDist = d1 >= 1.0 ? WATER_SKY_PATH : distance(floorPlayer, surfPlayer);
    float pathLen = floorDist;
    if (exitDist > 0.0) pathLen = min(pathLen, exitDist);
    vec3 behind = vec3(0.0);
    float behindExcess = 0.0;  // 屈折の先の白飛び分の輝度 (ボクセルで辿った水底は持たない)
    bool refrDone = false;  // 方式 D で屈折先の色と経路長が決まった
    bool pending = false;
    bool skyDirect = false;  // 水中から見上げた窓で、屈折先を画面の写しでなく屈折した向きの空で描く
    // 画面側の奥の半透明の層 (TEX_WATER_BEHIND) を読む位置と重み
    vec2 behindUv = texcoord;
    float behindW = 1.0;
    // 水底の屈折先と同じ向き (方式 D は屈折した向き、A / B は曲げた向き)。0 なら屈折させない
    vec3 behindDir = vec3(0.0);
    vec2 screenUv = vec2(-1.0);  // 屈折先の色を画面の写しから読んだ所 (色収差で赤と青を読み直す。負なら写しでない)
#if WATER_REFRACTION >= 1
    /*
     * 全反射 (屈折の向きが無い) の画素は合成でフレネルが 1 になり屈折先を使わない。合成はフレネルが 1 の画素の屈折先を
     * 読まないので、ここでは屈折の向きがあれば求める
     */
    if (refracts) {
        bool checkHeight = !below && N.y > 0.5;
        vec3 flatRefr = refract(-V, vec3(0.0, 1.0, 0.0), 1.0 / eta);
    #if WATER_REFRACTION_MODE == 2
        /*
         * 方式 D: 上から見た水面は屈折した向きそのもので水底を探す。平らな水面でも視線は水へ入ると下へ折れるので、
         * 水底は手前 (画面の下側) にずれて浅く見える。画面の像で見つかればその色、画面の外・手前の物の陰・岸の水面より上を
         * 指した時はボクセルで辿った水底 (waterRefractVoxel)。画面の端に近い屈折先はボクセルの色へ溶かす
         * 経路長は屈折した光線に沿った水底までの実際の長さ
         */
        if (checkHeight) {
            vec2 sUv;
            float sPath;
            bool voxelShape;
            bool sValid = traceWaterScreenD(texcoord, surfPlayer, surfView, floorPlayer, refrDir, d0, d1, dist, dither, sUv, sPath, voxelShape);
            pending = !sValid || voxelShape || waterRefractScreenWeight(sUv) < 1.0;
            if (pending) {
                outRefraction = pendingWaterRefraction(sUv, sValid);
            } else {
                vec4 sColor = hdrFromStore(texture(colortex0, sUv));
                behind = sColor.rgb;
                behindExcess = behindSparkle(sColor);
                pathLen = sPath;
                behindUv = sUv;
                screenUv = sUv;
                behindDir = refrDir;
                refrDone = true;
            }
            // 画面の端・外では、方式 A へ戻る判断も compute で行う
        }
    #endif
        if (!refrDone && !pending) {
            traceWaterFallback(texcoord, surfPlayer, surfView, V, refrDir, flatRefr, below && !side, checkHeight, d0, d1,
                floorDist, exitDist, exitOutward, dither, refrUv, behindDir, pathLen, skyDirect);
        }
    }
#endif
    if (!skyDirect && !refrDone && !pending) {
        vec4 sColor = hdrFromStore(texture(colortex0, refrUv));
        behind = sColor.rgb;
        behindExcess = behindSparkle(sColor);
        behindUv = refrUv;
        screenUv = refrUv;
    }
    vec3 skyDir = refrDir;
    vec3 reentryDir;
    float reentryLen = 0.0;
    float reentryF = 0.0;
    if (refracts && (exitDist > 0.0 || (below && side))) {
        // 手前の水を出た光線だけ、空気を挟んだ次の水面に当てる。depthtex1 は奥の水面を持たない
        vec3 airStart = exitDist > 0.0 ? surfPlayer + refrDir * exitDist : surfPlayer;
        vec3 airDir = exitDist > 0.0 ? refract(refrDir, -exitOutward, WATER_IOR) : refrDir;
#if WATER_REFRACTION == 0
        airDir = -V;
#endif
        if (dot(airDir, airDir) > 0.5) {
            vec3 origin = airStart + airDir * surfaceInset;
            float terrainDepth = textureLod(depthtex1, refrUv, 0.0).r;
            vec3 terrain = screenToPlayer(vec3(refrUv, terrainDepth));
            float reach = terrainDepth >= 1.0 ? WATER_SKY_PATH : dot(terrain - origin, airDir);
            vec3 farNormal;
            float entrance = waterBoundaryDistance(origin, airDir, false, reach, farNormal);
            if (entrance >= 0.0) {
                vec3 farSurface = origin + airDir * entrance;
                reentryDir = refract(airDir, farNormal, 1.0 / WATER_IOR);
                reentryF = fresnelDielectric(dot(-airDir, farNormal), WATER_IOR);
                reentryLen = terrainDepth >= 1.0 ? WATER_SKY_PATH : max(dot(terrain - farSurface, airDir), 0.0);
                if (farNormal.y > 0.5 && terrainDepth < 1.0) {
                    reentryLen = max(farSurface.y - terrain.y, 0.0) / max(-reentryDir.y, 0.05);
                }
                skyDir = reflect(airDir, farNormal);
            }
        }
    }
    if (skyDirect || reentryF > 0.0) {
        // 太陽の円盤は足さない (画面の空の写しの太陽と重なって大きすぎた)
        vec3 sky = skyReflectionFallback(skyDir, lmT.y, 0.0);
        if (reentryF > 0.0) {
            behind = mix(waterUndersideReflection(behind, reentryDir, reentryLen, lmT.y, 1.0), sky, reentryF);
            behindExcess *= exp(-luminance(waterExtinction()) * reentryLen) * (1.0 - reentryF);
        } else {
            behind = sky;
        }
    }
#ifdef WATER_SELF_REFRACTION
    #if REFLECTIONS > 0 && REFLECTIONS != 4
    bool selfMirror = below && !refracts;
    #else
    const bool selfMirror = false;
    #endif
    vec3 selfColor = vec3(0.0);
    float selfT = -1.0;
    if (!pending && (refracts || selfMirror)) {
        WaterRefractHit selfHit;
        vec3 selfAlbedo;
        vec3 selfDir = selfMirror ? reflect(-V, N) : refrDir;
        selfT = traceWaterSelf(surfPlayer, selfDir, pathLen, below, selfMirror, selfHit, selfAlbedo);
        if (selfT >= 0.0) {
        #if WATER_REFRACTION_MODE == 2
            selfColor = shadeSecondaryHit(selfHit.player, selfHit.normal, vec3(1.0), lmT.y) * selfAlbedo;
        #else
            selfColor = shadeSecondaryHit(selfHit.player, selfHit.normal, selfAlbedo, lmT.y);
        #endif
        }
    }
#endif
#if defined WATER_CHROMATIC_ABERRATION && WATER_REFRACTION >= 1
    if (refracts && reentryF == 0.0) {
        vec3 flatN = side ? faceN : vec3(0.0, sign(N.y), 0.0);
        applyWaterChromaticAberration(texcoord, screenUv, surfView, V, refrDir, flatN, eta, d0, pathLen, below, behind);
    }
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    // 手前のガラスの色は水の奥へずらさず、元の画素に残して最後に重ねる
    if (!pending && !behindGlass) {
#else
    if (!pending) {
#endif
        outTranslucent = resolveWaterBehindLayer(texel, texcoord, translucent, surfPlayer, surfView, behindDir,
            behindUv, behindW, d1, pathLen, floorDist, dither, undersideF);
    }
#ifdef WATER_SELF_REFRACTION
    if (selfT >= 0.0 && !selfMirror) {
        behind = selfColor;
        behindExcess = 0.0;
        // 水の中から見上げた時の経路長は合成で使わない (水の中の霧は sky のフォグが水面まで掛ける)
        pathLen = selfT;
    }
#endif
#if WATER_DISPERSION > 0
    /*
     * スネルの窓の縁: 臨界角の手前でフレネルが 1 へ急に上がる角度が波長で違う (赤 48.7 度、青 48.2 度)。
     * 縁の内側の空が赤みを帯び、外の全反射の映り込みとの境が青く縁取られる。波で割れた窓の斑の縁ごとに出る
     * 合成 (composite2) は水中から見た水面を 屈折先 x (1 - a) + 映り込み x F で混ぜる (a は奥の層に足した緑の F を含む)。
     * 色ごとの F はここで掛けておく: 屈折先は (1 - 色ごとの F) / (1 - F) 倍、フル解像度の SSR の映り込みは 色ごとの F / F 倍
     * (composite2 で掛けると、窓の縁の数式を足すだけで composite2 のリンクが 2 倍に延びた。半分の解像度の反射は緑の F のまま)
     */
    vec3 dispersionRefl = vec3(1.0);
    if (below && refracts) {
        float NoV = saturate(dot(N, V));
        float F = undersideF;
        vec3 ior = WATER_IOR + WATER_IOR_DISPERSION;
        vec3 Fc = vec3(fresnelDielectric(NoV, 1.0 / ior.r), F, fresnelDielectric(NoV, 1.0 / ior.b));
        behind *= (1.0 - Fc) / max(1.0 - F, 1e-4);
        dispersionRefl = Fc / F;
    }
#endif
    if (!pending) outRefraction = vec4(hdrToStore(behind), pathLen);

    /*
     * 上から見た上向きの水面の太陽の可視率 (影の PCSS + 雲影)。PCSS も影マップの読みを待つ処理なので、合成ではなくここで求める
     * rgb = 内散乱・泡・波頭の透過光と太陽の照り返しに使う可視率, a = 屈折先の白飛び分の輝度
     * 側面と水中から見た面は合成が近似で決める
     */
    imageStore(STORE_WATER_SUNVIS, texel, vec4(sunVis, behindExcess));

#if REFLECTIONS > 0
    /*
     * 鏡面の物の映り込みのフル解像度の SSR (composite.csh の半分の解像度の結果を合成が引き伸ばすと、映り込みの輪郭が
     * ぼけて角張る)。反射方向は合成と同じ (下向きの反射は上向きの水面で平均水面にもう一度反射させる)
     * 当たりの色に画面端の重みを掛けた rgb と重み a を書き、合成が半分の解像度の反射に a で重ねる
     */
    // 画素より細かい波で映り込みを散らす水面は、半分の解像度の粗い反射 (reflection_trace.csh) だけを使う (鏡との境は重みで混ぜる)
    vec4 outMirror = vec4(0.0);
#if REFLECTIONS != 4
    float mirrorW = !below && !side && N.y > 0.5 ? waterLod(waterSeaState(lmT.y), dist, abs(V.y)).mirror : 1.0;
    if (mirrorW > 0.0) {
        vec3 R0 = reflect(-V, below ? N : waterReflectNormal(N, V));
        if (!below && !side) R0.y = abs(R0.y);
        float reach = mirrorTraceDistance();
        float hitLen;
        vec4 hit = traceReflectionHit(surfView, surfPlayer, N, R0, dist, reach, false, !below && !side, dither, hitLen);
        if (hit.w > 0.5) {
            vec3 hitRadiance = reflectionHitRadiance(hit);
#if REFLECTIONS >= 2
            // reflection_trace.csh と同じ倍率。水面の裏では合成が掛けるフレネルを保つ
            if (!side && (!below || dist < REFLECT_LIGHT_RECEIVER_RANGE)) {
                // 上から見た水面は距離とライトマップで絞らない (composite2 は画面に見えている光源のローブを全部像へ渡す)
                bool placed = !below || lmT.x > 0.0;
                bool entities = false;
            #ifdef ENTITY_LIGHTS
                entities = !below && frameData.entityReflectionCount != 0u;
            #endif
                if (placed || entities) {
                    float gain = below ? EMISSIVE_REFLECTION_STRENGTH : emissiveImageGain(fresnelDielectric(saturate(dot(N, V)), WATER_IOR));
                    hitRadiance *= reflectionHitImageGain(hit, gain, placed, entities);
                }
            }
#endif
            // 映り込みにも水面から当たりまでのフォグを掛ける (composite19 はカメラから水面までしか掛けない)
            if (!below && isEyeInWater == 0) hitRadiance = applyReflectionFog(hitRadiance, surfPlayer, R0, dist, hitLen);
            outMirror = vec4(hitRadiance, 1.0) * (hit.z * mirrorW);
        }
    #ifdef WATER_SELF_REFRACTION
        // 水面の裏に映る自分。SSR の当たりが体より手前ならそちら (体と水面の間の壁)
        if (selfT >= 0.0 && selfMirror && selfT < hitLen) {
            outMirror = vec4(selfColor, 1.0);
            hitLen = selfT;
        }
    #endif
        /*
         * 半分の解像度の映り込みへ溶かす重みは、反射先が見つかった画素の被覆率。水の減衰とは別で、光路の式は共有する
         * 減衰と内散乱の式は SSR と自分の体で別々に展開しない (極限の最適化の打ち切りを避ける)
         */
        if (below && outMirror.a > 0.0) outMirror.rgb = waterUndersideReflection(outMirror.rgb, R0, hitLen, lmT.y, outMirror.a);
    #if defined FIREWORK_LIGHT && defined FIREWORK_GLOW
        if (!below && !side && hasFireworkLight() && fireworkLight.sparkDraw.x != 0u) {
            // 背景の当たりより近い火花は背景に消されず、水面の鏡面の像に残る
            float gain = fireworkImageGain(fresnelDielectric(saturate(dot(N, V)), WATER_IOR));
            outMirror.rgb += fireworkSparksBefore(surfPlayer, R0, hitLen) * (mirrorW * gain);
        }
    #endif
    }
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
    if (!behindGlass && hasBeaconBeams()) outMirror.rgb += hdrFromStore(texelFetch(TEX_EARLY_MIRROR, texel, 0).rgb);
#else
    if (hasBeaconBeams()) outMirror.rgb += hdrFromStore(texelFetch(TEX_EARLY_MIRROR, texel, 0).rgb);
#endif
#if WATER_DISPERSION > 0
    outMirror.rgb *= dispersionRefl;
#endif
    imageStore(STORE_SURFACE_MIRROR, texel, hdrToStore(outMirror));
#endif
}
