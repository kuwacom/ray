/*
 * 半透明ジオメトリ共通のフラグメントシェーダー (前方シェーディングして colortex4/5 へ)
 * 屈折・反射・水中フォグは composite2 で合成する
 * surface モジュール (lib/surface)
 *
 * 水: 色は書かず (a = 0)、法線とライトマップだけを colortex5 に残す。水の見た目 (屈折・吸収・反射・泡・太陽の鏡面) は
 *     composite2 でまとめて計算する (屈折先の深度と経路長が要るため)
 * ガラス等: 拡散や体積の散乱を前方で照らす。鏡面 (太陽・手持ち光源・ブロックライト・反射) と透過は composite2 が掛ける
 *     透過色は block_data の tints 表 (光源シャドウ・色付き影と同じ色) を使うので、その index を colortex5 に残す
 * 半透明パーティクル: 普通のアルファ合成。colortex5 は書かない (水面の情報を上書きして穴が開くのを防ぐ)。自己発光する粒は専用の層に取る
 * 半透明エンティティ / ブロックエンティティ: Iris 26.1 はプレイヤー (スキンが entityTranslucent)・文字・旗の模様などを
 *     deferred の後 (renderTranslucentFeatures) に描くので G バッファに書いても照明されない。ここで前方シェーディングする
 */
#ifdef GBUF_ENTITIES_TRANSLUCENT
    #define TRACE_SHAPE_ANY_HIT 1
#endif
#if defined GBUF_ENTITIES_TRANSLUCENT || defined GBUF_BLOCK_TRANSLUCENT
    // 手持ち光源と設置光源のトレースを 1 か所にしてリンクを短くする (lib/surface/surface_lights.glsl の gatherBlockTracedLights)
    #define SL_HAND_IN_BLOCK_TRACE
#endif
#ifdef GBUF_WATER
    #define SSBO_CLEAR_GLASS
    #define SSBO_WATER_BEHIND_GLASS
    #define SSBO_SURFACE_LAYERS_WRITE
#endif
#ifdef GBUF_HAND_WATER
    // 受け手は一人称の手だけ (forwardDiffuse の p.hand が常に真)
    #define SL_HAND_ONLY
#endif
#ifdef GBUF_PARTICLES_TRANSLUCENT
    // 頂点が花火の粒を蓄積する同じ SSBO を読むので、段間のアクセス修飾子をそろえる
    #define SSBO_FIREWORK_LIGHT_WRITE
    #define SSBO_SPARK_SCREEN
    #define SSBO_SURFACE_LAYERS_WRITE
#endif
//@include "/lib/buffers/clear_glass.glsl"
#if defined GBUF_WATER && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    //@include "/lib/buffers/water_behind_glass.glsl"
#endif
//@include "/lib/common/common.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/surface/surface.glsl"
#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL > 0
    //@include "/lib/common/glass_transfer.glsl"
    //@include "/lib/surface/glass_frame.glsl"
    //@include "/lib/surface/glass_optics.glsl"
    //@include "/lib/surface/glass_tilt.glsl"
#endif
#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL == 2 && TRANSLUCENT_BLOCK_DETAIL_QUALITY == 1
    //@include "/lib/sky/sh.glsl"
#endif
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/light/firework_light.glsl"
//@include "/lib/light/firework_shadow.glsl"
//@include "/lib/surface/surface_lights.glsl"
//@include "/lib/surface/entity_sss.glsl"
//@include "/lib/surface/water_self.glsl"
#ifdef GBUF_WATER
    //@include "/lib/surface/water_rain.glsl"
#endif
//@include "/lib/surface/generated_normal.glsl"
//@include "/lib/light/hand_pose.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/glass_coat.glsl"
#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL > 0
    //@include "/lib/surface/translucent_volume.glsl"
#endif
#if defined GBUF_PARTICLES_TRANSLUCENT && defined FIREWORK_GLOW
    //@include "/lib/surface/particle_glow.glsl"
    //@include "/lib/surface/spark_screen.glsl"
#endif
#if defined GBUF_WATER && defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF_TRACE_ACTIVE
    //@include "/lib/post/dof_rain.glsl"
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
#if defined GBUF_WATER && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    #include "/lib/common/encoding.glsl"
    #include "/lib/buffers/water_behind_glass.glsl"
#endif
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/surface/gi.glsl"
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
#include "/lib/surface/waving.glsl"
#include "/lib/surface/surface.glsl"
#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL > 0
    #include "/lib/light/voxel_read.glsl"
    #include "/lib/light/glass_pane.glsl"
    #include "/lib/surface/glass_frame.glsl"
    #include "/lib/light/block_data.glsl"
    #include "/lib/light/voxel_color.glsl"
    #include "/lib/light/voxel.glsl"
    #include "/lib/surface/glass_optics.glsl"
    #include "/lib/light/glass_sprite.glsl"
    #include "/lib/surface/glass_tilt.glsl"
#endif
#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL == 2 && TRANSLUCENT_BLOCK_DETAIL_QUALITY == 1
    #include "/lib/sky/sh.glsl"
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
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/glass_pane.glsl"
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
#include "/lib/buffers/firework_light.glsl"
#include "/lib/light/firework_light.glsl"
#include "/lib/light/firework_shadow.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/surface/entity_sss.glsl"
#include "/lib/surface/water_self.glsl"
#ifdef GBUF_WATER
    #include "/lib/sky/precipitation.glsl"
    #include "/lib/common/rain_impact.glsl"
    #include "/lib/buffers/rain_roof.glsl"
    #include "/lib/surface/water_rain.glsl"
#endif
#include "/lib/surface/generated_normal.glsl"
#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL > 0
    #include "/lib/light/glass_sprite.glsl"
    #include "/lib/surface/glass_optics.glsl"
    #include "/lib/surface/translucent_volume.glsl"
#endif
#if defined GBUF_PARTICLES_TRANSLUCENT && defined FIREWORK_GLOW
    #include "/lib/surface/particle_glow.glsl"
    #include "/lib/surface/spark_screen.glsl"
#endif
#if defined GBUF_WATER && defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF_TRACE_ACTIVE
    #include "/lib/common/glass_depth.glsl"
    #include "/lib/post/post_constants.glsl"
    #include "/lib/post/lens_presets.glsl"
    #include "/lib/post/camera_exposure.glsl"
    #include "/lib/post/camera.glsl"
    #include "/lib/common/jitter.glsl"
    #include "/lib/post/sampling.glsl"
    #include "/lib/post/bloom.glsl"
    #include "/lib/post/velocity.glsl"
    #include "/lib/post/lens_optics.glsl"
    #include "/lib/post/dof.glsl"
    #include "/lib/post/dof_rain.glsl"
#endif
// END GENERATED includes

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 viewPos;
in vec3 normalPlayer;
in vec4 tangentPlayer;
in vec2 tileMid;
in vec2 tileHalf;
flat in int blockId;
#if defined GBUF_PARTICLES_TRANSLUCENT && defined FIREWORK_GLOW
in vec2 glowCorner;
in float glowGain;
#endif

#if defined GBUF_ENTITIES_TRANSLUCENT || defined GBUF_BLOCK_TRANSLUCENT
    #define GBUF_FORWARD_OPAQUE
#endif
// 半透明のエンティティ・ブロックエンティティにも不透明の経路 (gbuffers_solid.fsh) と同じ条件で自動法線を付ける
// 金属の防具は模様の凹凸が映り込みと照り返しに、非金属 (スキンの半透明部分・旗の模様など) は拡散の陰影に出る
#if defined GENERATED_NORMALS && PBR_FORMAT == 0 && (defined GBUF_BLOCK_TRANSLUCENT || (defined GBUF_ENTITIES_TRANSLUCENT && defined GENERATED_NORMAL_ENTITIES))
    #define FORWARD_GENERATED_NORMALS
#endif
// テクスチャ法線と視線の内積の下限 (gbuffers_solid.fsh と同じ)
const float ARMOR_FRONT_FACING_MIN_NOV = 0.05;
// 防具の自動法線の強さ (ブロックに対する割合)。防具のテクスチャは明暗の差が大きく、ブロックと同じ強さではテクセルごとに照り返しが散って槌目のように荒れた
const float ARMOR_GENERATED_NORMAL_SCALE = 0.5;

#ifdef GBUF_PARTICLES_TRANSLUCENT
    /* RENDERTARGETS: 4 */
    layout(location = 0) out vec4 outColor;
#elif defined GBUF_ENTITIES_TRANSLUCENT
    /* RENDERTARGETS: 4,5,15 */
    layout(location = 0) out vec4 outColor;
    layout(location = 1) out vec4 outData;
    layout(location = 2) out vec4 outVelocity;
#elif defined GBUF_WATER
    /*
     * 14 = TEX_WATER_BEHIND: 半透明の地形 (ガラスなど) の色を colortex4 と同じ既定のブレンドでもう一度重ね、水の面は何も足さない。
     * 水面の画素では水より先に描かれた奥の層だけが残り、composite1 が colortex4 からそれを外して屈折した向きで読み直す
     * (colortex4 だけでは水の奥の層と手前の層 (雨・パーティクル) を分けられず、奥のガラスが屈折せずに水の上へまっすぐ重なっていた)
     */
    #ifdef RAY_GLASS_FRAME_REFRACTION
        /* RENDERTARGETS: 4,5,14,8 */
        layout(location = 3) out vec4 outFrameFreeTerrain;
    #else
        /* RENDERTARGETS: 4,5,14 */
    #endif
    layout(location = 0) out vec4 outColor;
    layout(location = 1) out vec4 outData;
    layout(location = 2) out vec4 outWaterBehind;
    // Iris の reversed-Z では書き込みとラスタライズの深度がともに反転するので、depth_less は指定しない
    #ifdef FX_WATER_CONSERVATIVE_DEPTH
        layout(depth_less) out float gl_FragDepth;
    #endif
#else
    /* RENDERTARGETS: 4,5 */
    layout(location = 0) out vec4 outColor;
    layout(location = 1) out vec4 outData;
#endif

// 手持ち光源の照り返し (deferred30 と同じ getHandLightFill) に掛ける倍率。この経路には GI が無いのでその分を上乗せする
const float HAND_LIGHT_BOUNCE = 2.5;
// WATER_TEXTURE でバニラの水テクスチャを重ねる不透明度
const float WATER_TEXTURE_OPACITY = 0.3;
// バニラの色付きガラスは透過部分が 102/255、模様と枠は 155/255 以上
const float STAINED_GLASS_DOF_ALPHA = 0.5;

#ifdef GBUF_WATER
bool isBuriedGlassFace(int id, vec3 playerPos, vec3 normal) {
    if (!isGlassOrIceCube(id) && !isGlassPaneBlock(id)) return false;
    const float faceInset = 1.0 / 64.0;
    vec3 q = playerToVoxel(playerPos);
    ivec3 inside = ivec3(floor(q - normal * faceInset));
    ivec3 front = ivec3(floor(q + normal * faceInset));
    if (front == inside || !isInVoxelVolume(front)) return false;
    int frontId = fetchVoxelBlockId(front);
    vec3 a = abs(normal);
    int axis = a.x > 0.5 ? 0 : a.y > 0.5 ? 1 : 2;
    return isVoxelOpaque(frontId) || glassContactAt(frontId, front, axis, q);
}

#if TRANSLUCENT_BLOCK_MATERIAL > 0
const float GLASS_BACKGROUND_ALPHA = 0.3;
#if TRANSLUCENT_BLOCK_MATERIAL == 2
const float FROSTED_GLASS_SCATTER = 0.12;
#endif
#endif
#endif

// colortex5.a の予備 8bit に透過色の index (+1, 0 = なし) を入れる
vec4 encodeTranslucentDataTint(vec3 normal, vec2 lightmap, int materialId, int tintIndex) {
    vec4 d = encodeTranslucentData(normal, lightmap, materialId);
    d.a = pack2x8(vec2(float(materialId), float(tintIndex)) / 255.0);
#if defined GBUF_WATER && defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF_TRACE_ACTIVE
    markRainGlass(d, materialId, ivec2(gl_FragCoord.xy), -viewPos.z);
#endif
    return d;
}

/*
 * 金属にした装備の前方シェーディングで残す拡散の割合。環境の映り込み (SSR・ボクセル・空) は composite2 が足すので小さくてよい
 * 金属ブロックは拡散を持たないが、この経路には GI の照り返しが無く、映り込みの外れ (空のフォールバック) だけでは暗い所が黒く沈む
 */
const float METAL_FORWARD_DIFFUSE = 0.04;
const float METAL_FORWARD_DIRECT_DIFFUSE = 0.02;
// 宝石 (ダイヤ) は金属ではなく拡散が主体なので、アルベドを少し落として淡く飛ばない色にする
const float GEM_FORWARD_DIFFUSE = 0.7;

/*
 * 前方シェーディングの拡散 (太陽 + 手持ち光源 + 空 + ブロックライト + 花火)
 * shiny: 金属・宝石にした装備。G バッファ経路が無いので、太陽・手持ち光源の直接光の鏡面とブロックライトの照り返しをここで足す
 * (空と周りの映り込みは composite.csh の反射を composite2 が足す)
 */
vec3 forwardDiffuse(Material m, vec3 playerPos, vec3 normal, vec3 geoNormal, vec3 V, float dither, bool shiny, float directScale) {
    // 集める項: 太陽の影 (影マップの外は 1)・手持ち光源・空・ブロックライト
    // 省く項: 接触影と POM (深度に半透明が無い・POM なし)、鏡面 (composite2 が掛ける)、GI と AO (この経路にバッファが無い。手持ち光源の照り返しが GI の代わり)
    // 太陽 -> 手持ち -> 空とブロックライト -> 手持ちの照り返し に分けて集め、拡散を掛ける順番を保つ
    // (まとめて 1 回で集めると、手持ち光源のトレースが太陽の拡散より前に並んでドライバの出す命令の並びが変わる)
#ifdef GBUF_FORWARD_OPAQUE
    // ビンの光源 (SL_BLOCK_FORWARD_ENTITY) と装備の光源ごとの鏡面は、トレースを 1 か所にするため手持ち光源と同じ呼び出しで集める
    const int tracedBlockMode = SL_BLOCK_FORWARD_ENTITY;
    #ifdef FIREWORK_LIGHT
    const uint tracedTerms = SL_HAND | SL_BLOCK_SPECULAR_TRACED | SL_EXTRA_TRACE;
    #else
    const uint tracedTerms = SL_HAND | SL_BLOCK_SPECULAR_TRACED;
    #endif
#else
    const int tracedBlockMode = SL_BLOCK_NONE;
    const uint tracedTerms = SL_HAND;
#endif
    SurfacePoint p = surfacePoint(playerPos, normal);
    p.geoNormal = geoNormal;
    p.lightmap = lmcoord;
    p.dither = dither;
    Material direct = m;
    direct.albedo *= directScale;
#ifdef GBUF_HAND_WATER
    // 一人称の手は影マップ上で自分の体の影の中にあるので、不透明の手 (opaque_shading.fsh) と同じくスカイライトから日向を推定する
    p.hand = true;
    SurfaceLights L = gatherSurfaceLights(p, SL_SUN_SHADOW_MAP_FALLBACK, SL_BLOCK_NONE, 0u);
#else
    SurfaceLights L = gatherSurfaceLights(p, SL_SUN_SHADOW_MAP, SL_BLOCK_NONE, 0u);
#endif
    vec3 color = evalDirectDiffuse(direct, normal, V, L.sun);
#if defined GBUF_ENTITIES_TRANSLUCENT && defined ENTITY_SSS
    if (m.sss * ENTITY_SSS_STRENGTH > 0.0) color += entitySunScattering(m, playerPos, geoNormal, L, p.lightmap.y, 1.0);
#endif
    // 金属ブロック (opaque_shading.fsh の directLight) と同じ円盤の上限と強さ。夜の月で上限を外すと鉄ブロックより白く飛ぶ
    if (shiny) color += evalDirectSpecular(m, normal, V, L.sun, celestialDiscScale()) * celestialSpecularStrength();
    // 設置光源の照り返し。金属ブロックは光源ごとの鏡面を持つので、装備にも同じ光源を 1 つずつ映す
    p.blockSpecular = shiny;
#ifdef FIREWORK_LIGHT
    bool fireworkLit = hasFireworkLight();
    LightSample firework = noLight();
    if (fireworkLit) {
        firework = evalFireworkLight(playerPos, lmcoord.y);
    #ifdef GBUF_FORWARD_OPAQUE
        // 半影を揺らさず、設置光源と同じループで遮る。ガラスや粒では個別の影を辿らない
        int shadow = fireworkShadowSetup(firework, playerPos, geoNormal, 0.0, p.extraTraceTarget);
        p.extraTrace = shadow == FIREWORK_SHADOW_TRACE;
        if (shadow == FIREWORK_SHADOW_BACK) fireworkLit = false;
    #endif
    }
#endif
    L = gatherSurfaceLights(p, SL_SUN_NONE, tracedBlockMode, tracedTerms);
    color += evalDirectDiffuse(direct, normal, V, L.handMain);
    color += evalDirectDiffuse(direct, normal, V, L.handOff);
#if defined GBUF_ENTITIES_TRANSLUCENT && defined ENTITY_SSS
    if (m.sss * ENTITY_SSS_STRENGTH > 0.0) color += entityLocalScattering(m, playerPos, geoNormal, L.handMain, L.handOff);
#endif
    if (shiny) color += (evalDirectSpecular(m, normal, V, L.handMain) + evalDirectSpecular(m, normal, V, L.handOff)) * SPECULAR_BLOCK_STRENGTH;
    if (shiny) {
        for (int j = 0; j < L.blockSpecCount; j++) color += evalDirectSpecular(m, normal, V, L.blockSpec[j]) * SPECULAR_BLOCK_STRENGTH;
    }
#ifdef FIREWORK_LIGHT
    if (fireworkLit) {
    #ifdef GBUF_PARTICLES_TRANSLUCENT
        // 板の法線はカメラに追従するので、煙の粒は向きによらない散乱として扱う
        color += evalDiffuseIrradiance(m, firework.irradiance);
    #else
        firework.irradiance *= L.extraVis;
        color += evalDirectDiffuse(direct, normal, V, firework);
        if (shiny) color += evalDirectSpecular(m, normal, V, firework) * SPECULAR_BLOCK_STRENGTH;
    #endif
    }
#endif
    // 前方の環境光には GI がなく、手持ち・設置光源のトレースを再び展開する必要はない
#ifdef GBUF_FORWARD_OPAQUE
    vec3 block = L.block;
#else
    vec3 block = getBlockLightForward(p.playerPos, p.normal, p.lightmap.x);
#endif
    vec3 ambient = getSkyIrradiance(p.normal) * skylightCurve(p.lightmap.y) + block + minAmbientIrradiance();
    if (shiny) {
        // 環境光の鏡面のうち最低限の環境光 (映り込みの外れた洞窟でも真っ黒にしない)。ブロックライトは足さない:
        // 灯りは設置光源ごとの鏡面 (上) と周りの映り込み (composite2) が受け持ち、照度をそのまま映すと夜の装備が拡散の白い面のようになる
        vec3 env = vec3(minAmbientIrradiance() * RCP_PI);
        color += env * envSpecularWeight(m, max(dot(normal, V), 1e-3));
    }
    /*
     * 手持ち光源は floodfill に入らず、この経路には GI も無いので、三人称の自分の背中 (光源の反対側) やガラスの陰が真っ黒になる
     * 周りの壁・床で跳ね返った光を、影なし・向きなしの照度の一定割合の環境光として足す
     * (影付きの照度に掛けると、体で遮られた側に何も残らない)
     */
    ambient += getHandLightFill(p.playerPos) * HAND_LIGHT_BOUNCE;
    return color + evalDiffuseIrradiance(m, ambient);
}

vec3 forwardDiffuse(Material m, vec3 playerPos, vec3 normal, vec3 geoNormal, vec3 V, float dither) {
    return forwardDiffuse(m, playerPos, normal, geoNormal, V, dither, false, 1.0);
}

#if defined GBUF_ENTITIES_TRANSLUCENT || defined GBUF_HAND_WATER
// 立方体の形の半透明のブロックのアイテム (ガラス・色付きガラス・氷・スライム・ハチミツ)。板ガラスは平らな絵なので裏の面も要る
bool isTranslucentCubeItem(int itemId) {
    int id = stripMetalGate(itemId);
    return id == BLOCK_ICE || id == BLOCK_GLASS || id == BLOCK_SLIME || id == BLOCK_HONEY || id == BLOCK_TINTED_GLASS
        || (id >= BLOCK_STAINED_GLASS && id < BLOCK_STAINED_GLASS + 16);
}
#endif

#ifdef GBUF_ENTITIES_TRANSLUCENT
// 描いているのが自分か (current_player の ID が無い Iris では、目からの距離で見分ける。p は画素の player 空間の位置)
bool isSelfDraw(vec3 p) {
#ifdef FX_SELF_BY_DISTANCE
    return isSelfEntity(entityId, p);
#else
    return entityId == ENTITY_CURRENT_PLAYER;
#endif
}
#endif

void main() {
    vec4 tex = texture(gtexture, texcoord);
    vec4 albedo = tex * glcolor;
#ifdef GBUF_WATER
    /*
     * 流れる水の面の向きの画面微分は、透明の画素の discard より前に取る。三角形の外の補助の画素は UV がスプライトの外へ出て
     * アトラスの透明な所を読み、discard で止まると微分が壊れる。1.20.1 (Iris 1.7.6 + Sodium 0.5) では水の面の境の画素で
     * 面の向きが壊れ (流れを 0 にしても判定に掛からないので NaN と見られる)、静かな湖に面の境の点線の格子が出た
     */
    vec3 faceDx = dFdx(viewPos);
    vec3 faceDy = dFdy(viewPos);
    vec3 faceCross = mat3(gbufferModelViewInverse) * cross(faceDx, faceDy);
    vec3 playerPos = viewToPlayer(viewPos);
    // バニラが異なる材質の接面を描いても、反射用の深度と法線には残さない
    if (isBuriedGlassFace(blockId, playerPos, normalPlayer)) discard;
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    bool glass = isOpticalGlassBlock(blockId);
    if (glass) albedo.a = tex.a; // バニラの頂点 AO でブロックごとの吸収に差を付けない
#endif
#endif
#if defined GBUF_PARTICLES_TRANSLUCENT && defined FIREWORK_GLOW
    // 光る粒 (花火の火花など) と花火の閃光は照らさず発光だけにする。小さな粒はテクスチャの代わりに丸い点で描くので、捨てる判定もその後
    vec2 glowCornerWidth = fwidth(glowCorner);
    // 四角の幅 (ブロック) = 画素数 x 1 画素の長さ
    float quadSize = 2.0 / max(glowCornerWidth.x, 1e-4) * length(dFdx(viewPos));
#if defined DOF_TRACE_ACTIVE
    // 屋外の焚き火に重なる煙もライトマップの両方が最大になる。火花として加算すると粒の深度が残らず奥の空に合焦する
    const float sparkMaxSize = 0.45;
    float sparkGain = quadSize < sparkMaxSize ? glowGain : 0.0;
#else
    #define sparkGain glowGain
#endif
    if (sparkGain > 0.0 || isFireworkFlash(quadSize, lmcoord.y)) {
        vec4 glow = sparkGain > 0.0 ? evalParticleGlow(tex, glcolor, glowCorner, glowCornerWidth, sparkGain, length(viewPos)) : evalFireworkFlash(glcolor, glowCorner);
        if (glow.a < 0.01) discard;
        if (sparkGain > 0.0) {
            // early_fragment_tests を付けると、色ガラスより奥の火花がここに届かない
            ivec2 texel = ivec2(gl_FragCoord.xy);
            if (gl_FragCoord.z < texelFetch(depthtex1, texel, 0).r) recordSparkScreen(texel, -viewPos.z, glow.rgb * glow.a);
            discard;
        }
        outColor = glow;
        return;
    }
    #undef sparkGain
#endif
#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL > 0
    bool keepGlassFace = glass;
    bool scatterColoredGlass = false;
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    float footprint2 = max(dot(faceDx, faceDx), dot(faceDy, faceDy));
#else
    const float footprint2 = 0.0;
#endif
#ifdef GLASS_SURFACE_DETAIL
    vec3 glassNormal = normalPlayer;
    bool frosted = false;
#endif
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    bool clearCore = false;
#endif
    if (glass) {
        bool clearGlass = blockId == BLOCK_GLASS || blockId == BLOCK_GLASS_PANE;
        bool frame = false;
#ifdef GLASS_SURFACE_DETAIL
    #if TRANSLUCENT_BLOCK_MATERIAL == 2
        // 1 画素が 1 テクセルに近いと鏡面も霜もちらつく。遠い面やかすめる面では表を読まず平らな面へ寄せる
        float detail = 1.0 - smoothstep(sqr(0.35 * GLASS_SURFACE_EDGE), sqr(0.75 * GLASS_SURFACE_EDGE), footprint2);
        #if TRANSLUCENT_BLOCK_DETAIL_QUALITY == 0
        // 広い窓や氷面では、遠くの凹凸のために画面全体の反射の向きを変えない
        const vec2 closeDetail = vec2(4.0, 7.0);
        detail *= 1.0 - smoothstep(sqr(closeDetail.x), sqr(closeDetail.y), dot(viewPos, viewPos));
        #endif
        if (detail > 0.0) glassNormal = glassShadingNormal(blockId, playerPos, normalPlayer, detail, frosted);
    #else
        glassNormal = glassShadingNormal(blockId, playerPos, normalPlayer, 1.0, frosted);
    #endif
#endif
        // true/false は旧設定の保存値。数値の選択肢だけ描画範囲を変える
#if GLASS_SMOOTH_FRAME >= 2
        if (clearGlass) {
#else
        if (clearGlass && (TRANSLUCENT_BLOCK_MATERIAL == 2 || bool(GLASS_SMOOTH_FRAME)) && albedo.a >= 0.01) {
#endif
            vec3 surface = playerToVoxel(playerPos);
            frame = hasOuterGlassFrame(surface, glassFaceAxis(normalPlayer), blockId);
    #if GLASS_SMOOTH_FRAME == 3
            if (!frame) {
                float opaqueDepth = texelFetch(depthtex1, ivec2(gl_FragCoord.xy), 0).r;
                vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
                float maxDistance = length(screenToView(vec3(uv, opaqueDepth))) - length(viewPos);
                frame = hasFarGlassFrame(surface, normalize(viewToPlayerDir(viewPos)), maxDistance);
            }
    #endif
    #if GLASS_SMOOTH_FRAME >= 2
            if (frame) albedo = GLASS_FRAME_COAT;
    #endif
        }
        if (!frame) {
            albedo.a = clearGlass ? 0.0 : glassCoreScatter(false);
            scatterColoredGlass = albedo.a > 0.0;
        }
    #if TRANSLUCENT_BLOCK_MATERIAL == 2
        if (clearGlass) {
            frosted = frosted || frame;
            if (!frame && frosted) albedo = vec4(vec3(1.0), FROSTED_GLASS_SCATTER);
        }
    #endif
        if (clearGlass && albedo.a < 0.01) {
#ifdef RAY_GLASS_ANY_MIRROR
            // 鏡は水を透かさないので、不透明の奥行きを持たない透明な画素にも回さない
            if (isMirrorGlass(blockId)) {
                keepGlassFace = true;
    #if TRANSLUCENT_BLOCK_MATERIAL == 2
                clearCore = true;
    #endif
            } else {
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 0
            // 像を曲げない透明な芯は水に深度を譲り、窓の反射だけを別に記録する
            keepGlassFace = false;
#else
            // 消した内側の枠も水側に譲らないと、元の枠の形に水槽の屈折が途切れる
            vec3 axis = glassFaceAxis(normalPlayer);
            vec3 inside = playerToVoxel(playerPos) - axis * GLASS_FACE_INSET;
            ivec3 back = ivec3(floor(inside)) - ivec3(axis);
            if (isInVoxelVolume(back)) {
                uint waterData = fetchVoxelBlockData(back);
                keepGlassFace = !voxelIsWaterMedium(waterData, unpackVoxelBlockId(waterData));
            }
    #if TRANSLUCENT_BLOCK_MATERIAL == 2
            clearCore = keepGlassFace;
    #endif
#endif
#ifdef RAY_GLASS_ANY_MIRROR
            }
#endif
        }
    }
    if (albedo.a < 0.01 && !keepGlassFace) {
#else
    if (albedo.a < 0.01) {
#endif
#if defined GBUF_WATER && RAY_BLOCK_REFLECTIONS >= 2
        // 深度にも半透明の層にも書かない。反射を受けるためだけに面を残し、水の屈折や DoF は元の深度を使う
        recordClearGlass(ivec2(gl_FragCoord.xy), gl_FragCoord.z, blockId, viewPos, normalPlayer, lmcoord);
#endif
        discard;
    }

#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL == 2
    // 白い地の薄い散乱は、前方照明用の材質を組み立てずに書ける
    if (clearCore) {
        int flags = (getTintIndex(blockId) + 1) | STAINED_GLASS_DOF_BEHIND;
        gl_FragDepth = gl_FragCoord.z;
    #if TRANSLUCENT_BLOCK_DETAIL_QUALITY == 1
        vec3 ambient = frameData.skySH[0].rgb * (SH_Y0 * SH_COS_A0 * skylightCurve(lmcoord.y)) + minAmbientIrradiance();
        outColor = vec4(ambient * RCP_PI, CLEAR_GLASS_SCATTER);
    #else
        outColor = vec4(0.0);
    #endif
        outWaterBehind = outColor;
    #ifdef RAY_GLASS_FRAME_REFRACTION
        outFrameFreeTerrain = outColor;
    #endif
        outData = encodeTranslucentDataTint(glassNormal, lmcoord, MAT_GLASS, flags);
        return;
    }
#endif

#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL > 0
    if (isGlassVolume(blockId)) {
        vec3 face = glassFaceAxis(normalPlayer);
        vec3 voxel = playerToVoxel(playerPos);
        if (blockId == BLOCK_ICE || isGlassVolumeShell(voxel, face)) {
            vec3 eye = -normalize(viewToPlayerDir(viewPos));
            vec3 normal = face;
    #ifdef GLASS_SURFACE_DETAIL
            normal = glassNormal;
    #endif
            ivec3 front = ivec3(floor(voxel + face * GLASS_FACE_INSET));
            bool fromWater = isEyeInWater == 1;
            if (isInVoxelVolume(front)) {
                uint data = fetchVoxelBlockData(front);
                fromWater = voxelIsWaterMedium(data, unpackVoxelBlockId(data));
            }
            outColor = shadeGlassVolume(blockId, playerPos, voxel, face, normal, eye, lmcoord, footprint2, fromWater);
            int flags = (getTintIndex(blockId) + 1) | STAINED_GLASS_DOF_BEHIND;
    #if TRANSLUCENT_BLOCK_MATERIAL == 2
            if (frosted) flags |= TRANSLUCENT_FROSTED;
    #endif
            gl_FragDepth = gl_FragCoord.z;
            outWaterBehind = outColor;
    #ifdef RAY_GLASS_FRAME_REFRACTION
            outFrameFreeTerrain = outColor;
    #endif
            int volumeMaterial = blockId == BLOCK_ICE ? MAT_ICE : MAT_SLIME_HONEY;
            outData = encodeTranslucentDataTint(normal, lmcoord, volumeMaterial, flags);
            return;
        }
        // 芯の模様は外殻の内側にあるので、元のテクスチャで照らす
        scatterColoredGlass = false;
    }
#endif

    vec3 texRgb = albedo.rgb;
#if defined GBUF_ENTITIES_TRANSLUCENT
    // バニラの丸影は太陽影・光源シャドウと二重になるので描かない
    if (entityId == ENTITY_SHADOW || albedo.a < alphaTestRef) discard;
    int materialId = entityIdToMaterial(entityId, currentRenderedItemId);
    albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);
#elif defined GBUF_BLOCK_TRANSLUCENT
    if (albedo.a < alphaTestRef) discard;
    int materialId = MAT_BLOCK_ENTITY;
#elif defined GBUF_WATER
    int materialId = blockIdToMaterial(blockId);
    // 水面のクリップだけを変えたので、深度比較と後段の復元には元の射影を使う (近面より手前は深度 0)
    gl_FragDepth = materialId == MAT_WATER ? max(viewToScreen(viewPos).z, 0.0) : gl_FragCoord.z;
#elif defined GBUF_HAND_WATER
    int materialId = MAT_HAND;
#else
    int materialId = MAT_PARTICLE;
#endif

#ifndef GBUF_WATER
    vec3 playerPos = viewToPlayer(viewPos);
#endif
    vec3 geoNormal = normalize(normalPlayer);
    vec3 V = -normalize(playerPos);
    float dither = interleavedGradientNoise(gl_FragCoord.xy, frameCounter);
#if defined GBUF_ENTITIES_TRANSLUCENT || defined GBUF_HAND_WATER
    /*
     * アイテムの立方体はカリングなしで奥の面も描かれ、手前と奥の 2 枚の散乱 (白いガラスでは白) が重なって不透明に見えた
     * 置いたブロックと同じく、カメラを向いた面だけにする (左手の物は鏡映しで巻き順が逆になるので gl_FrontFacing ではなく法線で決める)
     */
    if (isTranslucentCubeItem(currentRenderedItemId) && dot(geoNormal, V) < 0.0) discard;
#endif

    GBufferData g = gbufferDefault();
    g.albedo = srgbToLinear(albedo.rgb);
#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL > 0
    if (scatterColoredGlass) g.albedo = glassCellTransmittance(blockId);
#endif
    bool shiny = false;
#if defined GBUF_ENTITIES_TRANSLUCENT && defined AUTO_METAL_PARTS
    // 装備 (防具・馬鎧) はこの経路で描かれる。金属の判定は G バッファ経路 (gbuffers_solid.fsh) と同じ
    int metalGate = max(metalGateOfId(currentRenderedItemId), entityMetalGate(entityId));
    SurfaceParams metalParams = applyMetalGate(surfaceParamsDefault(), metalGate, texRgb);
    shiny = metalParams.smoothness > 0.0;
    if (shiny) {
        // 全体が金属の防具は金属ブロックと同じ滑らかさの範囲 (小さな部品向けの狭い範囲では模様の明暗が艶に出ない)
        if (metalGate == METAL_GATE_ALL && labPbrMetalId(metalParams.f0) == METAL_ALBEDO) metalParams = metalSurfaceParams(texRgb);
        g.smoothness = metalParams.smoothness;
        g.f0 = metalParams.f0;
    }
#endif
#if defined GBUF_ENTITIES_TRANSLUCENT && defined ENTITY_SSS
    if (!shiny) g.sss = entityScatteringEstimate(entityId, currentRenderedItemId);
#endif
    // 照らす法線 (画面微分を使うので分岐の外で求める)。非金属は不透明の経路と同じ強さ、金属の防具は弱める
    vec3 shadeNormal = geoNormal;
#ifdef FORWARD_GENERATED_NORMALS
    vec3 genT = normalize(tangentPlayer.xyz - geoNormal * dot(geoNormal, tangentPlayer.xyz));
    vec3 genB = cross(genT, geoNormal) * (tangentPlayer.w < 0.0 ? -1.0 : 1.0);
    vec3 genTs = generatedNormal(texcoord, playerPos, tileMid, tileHalf);
    if (shiny) genTs = mix(vec3(0.0, 0.0, 1.0), genTs, ARMOR_GENERATED_NORMAL_SCALE);
    shadeNormal = normalize(mat3(genT, genB, geoNormal) * genTs);
    if (shiny || dot(geoNormal, V) > 0.0) shadeNormal = frontFacingNormal(shadeNormal, V, ARMOR_FRONT_FACING_MIN_NOV);
#endif
    Material m = decodeMaterial(g);
    float directScale = 1.0;
    if (shiny && m.metalId == METAL_ALBEDO) {
        m.f0 = gearMetalReflectance(g.albedo);
        m.albedo = g.albedo * METAL_FORWARD_DIFFUSE;
        directScale = METAL_FORWARD_DIRECT_DIFFUSE / METAL_FORWARD_DIFFUSE;
    } else if (shiny) {
        m.albedo *= GEM_FORWARD_DIFFUSE;
    }

// MAT_WATER になるのは水のブロックだけ。materialId は実行時の値なので、他のプログラムに残すとドライバが消せず水の分岐の分だけ重くなる
#ifdef GBUF_WATER
    if (materialId == MAT_WATER) {
#ifndef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        ivec2 texel = ivec2(gl_FragCoord.xy);
        bool recordLayer = isEyeInWater == 0;
        if (recordLayer) {
            // SSBO へ書く水面は早期深度テストに頼れないので、不透明な面の奥は波を求める前に除く
            float opaqueDepth = texelFetch(depthtex1, texel, 0).r;
            if (gl_FragDepth > opaqueDepth) discard;
            recordLayer = gl_FragDepth < opaqueDepth;
        }
#endif
        vec3 worldPos = playerPos + cameraPosition;
        V = -normalize(viewToPlayerDir(viewPos));
        WaterSea sea = waterSeaState(lmcoord.y);
        WaterLod lod = waterLod(sea, length(viewPos), abs(dot(geoNormal, V)));
        // 流れる水の上面は傾いているが、頂点の法線は真上のままなので三角形の向きは画面微分から取る
        // 微分が取れなかった画素 (長さ 0) は幾何の法線にする (normalize(0) の NaN を流れに入れない)
        vec3 faceNormal = dot(faceCross, faceCross) > 0.0 ? normalize(faceCross) : geoNormal;
        if (dot(faceNormal, geoNormal) < 0.0) faceNormal = -faceNormal;
        vec2 flow = waterFlowVelocity(faceNormal, geoNormal);
        if (geoNormal.y > 0.5 && dot(flow, flow) < 1e-4) worldPos = waterParallax(sea, lod, worldPos, -V);
        vec3 normal = getWaterNormal(lod, worldPos, geoNormal, flow, playerPos, lmcoord.y);
        outData = encodeTranslucentDataTint(normal, lmcoord, MAT_WATER, 0);
#ifndef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        if (recordLayer) recordWaterBehindGlass(texel, -viewPos.z, outData.rg, lmcoord.y);
#endif
    #ifdef WATER_TEXTURE
        outColor = vec4(forwardDiffuse(m, playerPos, geoNormal, geoNormal, V, dither), albedo.a * WATER_TEXTURE_OPACITY);
    #else
        outColor = vec4(0.0);
    #endif
        /*
         * 水中から見た水面の F は、最前面を確定した後の composite1 で奥の半透明 (ガラス・エンティティなど) に掛ける
         * ここで加えると、描画順によって奥の水面の F まで colortex4 に残り、手前の水面の屈折先が消える
         */
        outWaterBehind = vec4(0.0);
#ifdef RAY_GLASS_FRAME_REFRACTION
        outFrameFreeTerrain = outWaterBehind;
#endif
        return;
    }
#endif

#if defined GBUF_ENTITIES_TRANSLUCENT && defined WATER_SELF_REFRACTION
    /*
     * 水の中の自分は composite1 (water_trace.fsh) が屈折した視線を自分の三角形に当てて描くので、ここでは描かない (二重の像になる)
     * カメラが水の中の時は逆に、水面より上の体を水面越しに描く (ここで描くと水面の手前に貼り付き、水の中の色と霧が掛かる)
     */
    if (isSelfDraw(playerPos)) {
        if (isEyeInWater == 0 ? waterSelfDepth(playerPos) > 0.0 : isEyeInWater == 1 && waterSelfHeight(playerPos) > 0.0) discard;
    }
#endif

#if defined GBUF_WATER && TRANSLUCENT_BLOCK_MATERIAL > 0
    vec3 color = vec3(0.0);
    if (!glass || albedo.a > 0.0) color = forwardDiffuse(m, playerPos, shadeNormal, geoNormal, V, dither, shiny, directScale);
#else
    vec3 color = forwardDiffuse(m, playerPos, shadeNormal, geoNormal, V, dither, shiny, directScale);
#endif
#ifdef GBUF_ENTITIES_TRANSLUCENT
    // 1.21.11 の平たいアイテムは光源ビンができる前に描かれる。金属も反射だけでは黒くなるので、額縁のライトマップと元の色を下限にする
    if (entityId == ENTITY_ITEM_FRAME) color = max(color, g.albedo * blockLightmapFallback(lmcoord.x) * RCP_PI);
#endif
    if (materialId == MAT_NETHER_PORTAL) color += m.albedo * getVisibleEmissionLuminance() * EMISSION_STRENGTH;
#ifdef GBUF_FORWARD_OPAQUE
    // G バッファ経路 (solid.fsh の estimateEmission) と同じく、発光エンティティは明るい画素だけ光らせる
    if (materialId == MAT_EMISSIVE_ENTITY) {
        color += m.albedo * smoothstep(0.55, 0.9, maxOf(albedo.rgb)) * getVisibleEmissionLuminance() * EMISSION_STRENGTH;
    }
#endif
#if defined GBUF_ENTITIES_TRANSLUCENT && !defined WATER_SELF_REFRACTION
    /*
     * 水に入った自分 (lib/surface/water_self.glsl): 自分の三角形を持たない設定で、カメラが水の上なら、水面より下の画素に水の吸収と内散乱を掛ける (屈折は付かない)
     * 視線に沿った水の中の長さは、水面からの深さを視線の上向きの cos で割った長さ。内散乱は composite2 の深い水と同じ式で、
     * 水面の照度は空と、影を掛けない太陽 (月) の上向きの面への照度 (前方シェーディングをもう 1 回呼ぶとプログラムが 1.5 倍に膨らむ)
     */
    if (isSelfDraw(playerPos) && isEyeInWater == 0) {
        float below = waterSelfDepth(playerPos);
        if (below > 0.0) {
            vec3 T = exp(-waterExtinction() * (below / max(V.y, WATER_SELF_MIN_COS)));
            SurfacePoint sp = surfacePoint(playerPos, vec3(0.0, 1.0, 0.0));
            sp.lightmap = lmcoord;
            SurfaceLights SL = gatherSurfaceLights(sp, SL_SUN_NONE, SL_BLOCK_NONE, SL_SKY | SL_CELESTIAL);
            vec3 E = SL.sky + SL.celestial.irradiance * saturate(SL.celestial.direction.y);
            vec3 inscatter = E * waterScattering() / waterExtinction() * ((0.25 * RCP_PI) * WATER_MULTI_SCATTER * WATER_BACKSCATTER);
            color = color * T + inscatter * (1.0 - T);
        }
    }
#endif
    int tintIndex = 0;
#ifdef GBUF_WATER
    // 光を散乱する割合は a (既定のブレンドで a が掛かる)。残り (1 - a) の透過分に composite2 が透過色を掛ける
    if (isTintBlock(blockId)) tintIndex = getTintIndex(blockId) + 1;
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    if (glass && albedo.a < GLASS_BACKGROUND_ALPHA) tintIndex |= STAINED_GLASS_DOF_BEHIND;
    #if TRANSLUCENT_BLOCK_MATERIAL == 2
    if (frosted) tintIndex |= TRANSLUCENT_FROSTED;
    #endif
#else
    #ifdef DOF
        // 重ねた後の不透明度では複数枚のガラスを枠と誤認するので、この面のアルファで区別する
        if (materialId == MAT_STAINED_GLASS && tex.a < STAINED_GLASS_DOF_ALPHA) tintIndex |= STAINED_GLASS_DOF_BEHIND;
    #endif
#endif
#endif

    outColor = vec4(color, albedo.a);
#ifdef GBUF_WATER
    outWaterBehind = outColor;
    #ifdef RAY_GLASS_FRAME_REFRACTION
    // この不透明度の透明ガラスは枠だけなので、照明の間も判定結果を保持する必要はない
    bool frameCoat = (blockId == BLOCK_GLASS || blockId == BLOCK_GLASS_PANE) && albedo.a == GLASS_FRAME_COAT.a;
    outFrameFreeTerrain = frameCoat ? vec4(0.0) : outColor;
    #endif
#endif
#ifndef GBUF_PARTICLES_TRANSLUCENT
    #ifdef GLASS_SURFACE_DETAIL
    outData = encodeTranslucentDataTint(glassNormal, lmcoord, materialId, tintIndex);
    #else
    outData = encodeTranslucentDataTint(geoNormal, lmcoord, materialId, tintIndex);
    #endif
#endif
#ifdef GBUF_ENTITIES_TRANSLUCENT
    // 半透明の描画は距離順に並べ替えられて頂点の対応が崩れ、at_velocity が使えない (三人称の自分が大きくぶれる)
    // (そもそも Iris 26.1 には at_velocity が無い。lib/post/velocity.glsl)
    // a = 0 にして深度からの再投影 (静止物扱い) に任せる。背後のエンティティの速度も上書きする
    outVelocity = vec4(0.0);
    /*
     * 金属・宝石の装備は deferred の後に描かれ、G バッファの反射を受けない。半透明の表面 (水・ガラス) と同じく colortex5 に印を残し、
     * composite.csh が反射を辿り、composite2 が 反射 x 重み を足す。予備 8bit は滑らかさ
     * 重み (方向アルベド x 補償。金属は F0 の色) は colortex15 の rgb に小さくして置く (ARMOR_ENV_WEIGHT_SCALE、lib/common/gbuffer.glsl)
     */
    if (shiny && albedo.a > 0.99) {
        outData = encodeTranslucentDataTint(shadeNormal, lmcoord, MAT_METAL_ARMOR, int(round(g.smoothness * UNORM8_MAX)));
        outVelocity.rgb = envSpecularWeight(m, max(dot(shadeNormal, V), 1e-3)) * ARMOR_ENV_WEIGHT_SCALE;
    }
#endif
}
