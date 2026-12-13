/*
 * begin (shadow パスの前): 今フレームの光源リストとライトビンを空にする
 * エンティティ光源の蓄積表 (lib/light/entity_light.glsl) もここでクリアする
 * エンティティの三角形 (lib/light/entity_tri.glsl) のカウンタと AABB もここで空にする
 * ビーコンの光線の区間 (FrameData、lib/sky/beacon_beam.glsl) もここで空にする
 * 画面の大きさの変化を FrameData.screenState に記録する (screenHistoryValid)
 * 花火の光 (lib/light/firework_light.glsl) を前フレームの光る粒から決め、蓄積を空にする
 * light モジュール (lib/light)
 */
// このプログラムで書く SSBO (lib/buffers。ほかのプログラムでは readonly)
#define SSBO_FRAME_DATA_WRITE
#define SSBO_BLOCK_DATA_GLASS_WRITE
#define SSBO_GLOBAL_LIGHTS_WRITE
#define SSBO_LIGHT_BINS_WRITE
#define SSBO_LIGHT_BINS_TILES
#define PUDDLE_REFLECT_CLEAR
#define SSBO_ENTITY_TRIS_WRITE
#define SSBO_ENTITY_TRIS_REFRACT_CLEAR
#define SSBO_FIREWORK_LIGHT_WRITE
#define WATER_VOXEL_FACE_WRITE
#define SSBO_RAIN_ROOF_WRITE
//@include "/lib/settings/capabilities.glsl"
//@include "/lib/sky/rain_layer.glsl"
//@include "/lib/common/common.glsl"
//@include "/lib/buffers/rain_roof.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/glass_atlas.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/light/light_table.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/surface/puddle_reflect_source.glsl"
#ifdef FIREWORK_LIGHT
    //@include "/lib/light/firework_light.glsl"
#endif
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/buffers/surface_scratch.glsl"
#ifdef FIREWORK_GLOW
    //@include "/lib/buffers/firework_light.glsl"
#endif
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/settings/look.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/sky/rain_layer.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/common.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/sky/precipitation.glsl"
#include "/lib/buffers/rain_roof.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/buffers/glass_atlas.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/entity_light.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/surface/puddle.glsl"
#include "/lib/surface/puddle_reflect_source.glsl"
#ifdef FIREWORK_LIGHT
    #include "/lib/common/phase.glsl"
    #include "/lib/buffers/firework_light.glsl"
    #include "/lib/light/firework_light.glsl"
#endif
#include "/lib/common/pre_exposure.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#ifdef FIREWORK_GLOW
    #include "/lib/buffers/firework_light.glsl"
#endif
// END GENERATED includes

layout(local_size_x = 256) in;
#if VOXEL_FAR_RANGE > 0
    const ivec3 workGroups = ivec3(281, 1, 1); // 窓の外のビン (LIGHT_FAR_BINS_ALLOC = 71874) / 256 の切り上げ
#else
    const ivec3 workGroups = ivec3(160, 1, 1); // LIGHT_BINS_ALLOC / 256
#endif

#if defined CAUSTIC_TILE_BUFFER && defined REFLECTOR_CAUSTIC_PAGES
// 160 グループのときが 1 グループの担当ページ数の上限
const uint CAUSTIC_CLEAR_PAGES_MAX = (uint(REFLECTOR_CAUSTIC_PAGE_COUNT) + 159u) / 160u;
shared uint causticPreviousKeys[CAUSTIC_CLEAR_PAGES_MAX];

void clearCausticPages() {
    uint perGroup = (uint(REFLECTOR_CAUSTIC_PAGE_COUNT) + gl_NumWorkGroups.x - 1u) / gl_NumWorkGroups.x;
    uint first = gl_WorkGroupID.x * perGroup;
    uint count = min(first + perGroup, uint(REFLECTOR_CAUSTIC_PAGE_COUNT)) - min(first, uint(REFLECTOR_CAUSTIC_PAGE_COUNT));
    uint lane = gl_LocalInvocationIndex;
    if (lane < count) causticPreviousKeys[lane] = lightBinsTiles.causticTiles[uint(REFLECTOR_CAUSTIC_PAGE_KEYS) + first + lane];
    barrier();
    // ページが前のフレームで埋まった時だけ、32 スレッドで連続した領域を消す
    if (lane < count) lightBinsTiles.causticTiles[uint(REFLECTOR_CAUSTIC_PAGE_KEYS) + first + lane] = 0u;
    for (uint j = lane / 32u; j < count; j += gl_WorkGroupSize.x / 32u) {
        if (causticPreviousKeys[j] == 0u) continue;
        uint base = uint(REFLECTOR_CAUSTIC_PAGE_DATA) + (first + j) * uint(REFLECTOR_CAUSTIC_PAGE_WORDS);
        for (uint k = lane % 32u; k < uint(REFLECTOR_CAUSTIC_PAGE_WORDS); k += 32u) lightBinsTiles.causticTiles[base + k] = 0u;
    }
}
#endif

#ifdef CAUSTIC_TRANSMISSION
// 1 タイルを 32 レーンで受け持つ。前フレームのキーを共有して、空きタイルには触らない
const uint GLASS_CLEAR_LANES = 32u;
const uint GLASS_CLEAR_TILES = 256u / GLASS_CLEAR_LANES;
shared uint glassPreviousKeys[GLASS_CLEAR_TILES];

void clearGlassTiles() {
    uint first = gl_WorkGroupID.x * GLASS_CLEAR_TILES;
    if (first >= uint(GLASS_CAUSTIC_SLOTS)) return;
    uint lane = gl_LocalInvocationIndex;
    if (lane < GLASS_CLEAR_TILES) glassPreviousKeys[lane] = lightBinsTiles.causticTiles[uint(GLASS_CAUSTIC_KEYS) + first + lane];
    barrier();
    if (lane < GLASS_CLEAR_TILES) lightBinsTiles.causticTiles[uint(GLASS_CAUSTIC_KEYS) + first + lane] = 0u;
    uint tile = lane / GLASS_CLEAR_LANES;
    if (glassPreviousKeys[tile] == 0u) return;
    uint base = uint(GLASS_CAUSTIC_DATA) + (first + tile) * uint(GLASS_CAUSTIC_STRIDE);
    for (uint k = lane % GLASS_CLEAR_LANES; k < uint(GLASS_CAUSTIC_STRIDE); k += GLASS_CLEAR_LANES) lightBinsTiles.causticTiles[base + k] = 0u;
}

#ifdef GLASS_CAUSTIC_PAGES
const uint GLASS_CLEAR_PAGES_MAX = (uint(GLASS_CAUSTIC_PAGE_COUNT) + 159u) / 160u;
shared uint glassPreviousPages[GLASS_CLEAR_PAGES_MAX];

void clearGlassPages(uint index) {
    if (index < uint(GLASS_CAUSTIC_SLOTS)) lightBinsTiles.causticTiles[glassCausticPageMask(int(index))] = 0u;
    uint perGroup = (uint(GLASS_CAUSTIC_PAGE_COUNT) + gl_NumWorkGroups.x - 1u) / gl_NumWorkGroups.x;
    uint first = gl_WorkGroupID.x * perGroup;
    if (first >= uint(GLASS_CAUSTIC_PAGE_COUNT)) return;
    uint count = min(perGroup, uint(GLASS_CAUSTIC_PAGE_COUNT) - first);
    uint lane = gl_LocalInvocationIndex;
    uint keys = uint(glassCausticPageKeys()) + first;
    if (lane < count) glassPreviousPages[lane] = lightBinsTiles.causticTiles[keys + lane];
    barrier();
    if (lane < count) lightBinsTiles.causticTiles[keys + lane] = 0u;
    for (uint page = lane / GLASS_CLEAR_LANES; page < count; page += GLASS_CLEAR_TILES) {
        if (glassPreviousPages[page] == 0u) continue;
        uint base = uint(glassCausticPageData(int(first + page)));
        for (uint k = lane % GLASS_CLEAR_LANES; k < uint(GLASS_CAUSTIC_PAGE_STRIDE); k += GLASS_CLEAR_LANES) lightBinsTiles.causticTiles[base + k] = 0u;
    }
}
#endif
#endif

void main() {
    uint i = gl_GlobalInvocationID.x;
#if TRANSLUCENT_BLOCK_MATERIAL > 0 && GLASS_STAINED_COLOR_SOURCE == 1
    if (i < 16u) {
        // 影の途中で表を更新すると、視線と影で別の色を使う。前フレームに採取した色を影より前に確定する
        uint candidate = glassAtlas.candidate[i];
        if (candidate != 0u) {
            int cube = getTintIndex(BLOCK_STAINED_GLASS) + int(i);
            int pane = getTintIndex(BLOCK_STAINED_GLASS_PANE) + int(i);
#ifdef RAY_GLASS_COAT_ACTIVE
            vec4 tint = vec4(stainedGlassTransmittance(unpackUnorm4x8(candidate).rgb), tintStatic(cube).a);
#else
            vec4 tint = vec4(stainedGlassTransmittance(unpackUnorm4x8(candidate).rgb), -blockData.tints[cube].a);
#endif
            vec3 cellTint = opticalGlassCellTint(tint, GLASS_STAINED_DENSITY);
            blockData.tints[cube].rgb = cellTint;
            blockData.tints[pane].rgb = cellTint;
        }
    }
#endif
#if RAY_REFLECTION_VOXEL_TEXTURE > 0 || defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    // 反射とガラスの窓はスレッドの数より多いので飛ばしながら消す
    for (uint k = i; k < uint(WATER_FACE_COUNT); k += gl_NumWorkGroups.x * gl_WorkGroupSize.x) waterVoxelFace.faces[k] = uvec4(0u);
#elif RAY_VOXEL_FACE_TABLE
    if (i < uint(WATER_FACE_COUNT)) waterVoxelFace.faces[i] = uvec4(0u);
#endif
    if (i < uint(LIGHT_BINS_ALLOC)) {
#if LIGHT_CULL_MODE != 0
        // 重要度順の挿入 (deferred_a) は空きの枠が 0 である必要がある。前フレームに書いた枠だけを戻す
        uint used = min(lightBins.binCount[i], uint(LIGHT_BIN_STRIDE));
        uint base = lightBinBase(int(i));
        for (uint k = 0u; k < used; k++) lightBins.binLights[base + k] = 0u;
#endif
        lightBins.binCount[i] = 0u;
    }
#if VOXEL_FAR_RANGE > 0
    // 窓の外のビン (段ごとに 35937 個) と光源の表 (lib/light/far_lights.glsl)
    if (i < uint(LIGHT_FAR_BINS_ALLOC)) {
        uint countSlot = uint(LIGHT_FAR_COUNT_BASE) + i;
    #if LIGHT_CULL_MODE != 0
        uint used = min(lightBins.binLights[countSlot], uint(LIGHT_BIN_STRIDE));
        uint base = uint(LIGHT_FAR_KEYS_BASE) + i * uint(LIGHT_BIN_STRIDE);
        for (uint k = 0u; k < used; k++) lightBins.binLights[base + k] = 0u;
    #endif
        lightBins.binLights[countSlot] = 0u;
    }
    if (i < uint(2 * FAR_LIGHT_TABLE_SIZE)) lightBins.binLights[uint(FAR_LIGHT_TABLE_BASE) + i] = 0u;
#endif
    // 40960 スレッドで蓄積表 (32768 uint) を覆える
    if (i < uint(ENTITY_ACC_UINTS)) lightBins.entityAcc[i] = 0u;
    if (i < uint(REFLECTOR_NEAR_ALLOC)) lightBins.reflectorNearBits[i] = 0u;
    if (i == 0u) frameData.reflectorShapeFlags = 0u;
    if (i < 3u) frameData.reflectorInnerSlices[i] = 0u;
#ifdef REFLECTOR_CAUSTIC
    if (i < uint(REFLECTOR_CAUSTIC_LIST_START)) lightBins.causticList[i] = 0u;
#endif
#ifdef WATER_REFLECT_BUFFER
    if (i < uint(WATER_REFLECT_LIST_START)) lightBins.waterReflectList[i] = 0u;
#endif
#ifdef WATER_REFLECT
    // 前フレームの優先ビットが今フレームの追加候補を追い出さないよう、両端で共有する枠を消す
    for (uint k = uint(WATER_REFLECT_LIST_START) + i; k < uint(WATER_REFLECT_MASK_START); k += gl_NumWorkGroups.x * gl_WorkGroupSize.x) lightBins.waterReflectList[k] = 0u;
    if (i < uint(WATER_REFLECT_MASK_WORDS)) lightBins.waterReflectList[uint(WATER_REFLECT_MASK_START) + i] = 0u;
#endif
#ifdef PUDDLE_REFLECT
    if (i < uint(PUDDLE_REFLECT_LIST_START)) PUDDLE_REFLECT_ENTRY(i) = 0u;
    if (puddleReflectWet() && i < uint(PUDDLE_REFLECT_MASK_WORDS)) PUDDLE_REFLECT_ENTRY(uint(PUDDLE_REFLECT_MASK_START) + i) = 0u;
#endif
#ifdef WATER_TRANSMIT_LAMPS
    if (i < uint(WATER_TRANSMIT_LIST_START)) lightBins.waterTransmitList[i] = 0u;
#endif
#ifdef WATER_LIGHT_COLUMNS
    int layer = frameCounter & 1;
    if (i == 0u) lightBins.waterColumnTop[layer] = 0u;
    for (uint k = i; k < uint(WATER_COLUMN_COUNT); k += gl_NumWorkGroups.x * gl_WorkGroupSize.x) {
        int index = layer * WATER_COLUMN_COUNT + int(k);
        lightBins.waterColumnSurface[index] = 0u;
        lightBins.waterColumnBottom[index] = 0u;
    }
#endif
#ifdef CAUSTIC_TILE_BUFFER
    // コースティクスのタイル (約 42 万 uint) はスレッドの数より多いので飛ばしながら消す
    for (uint k = i; k < uint(REFLECTOR_CAUSTIC_DENSE_UINTS); k += gl_NumWorkGroups.x * gl_WorkGroupSize.x) lightBinsTiles.causticTiles[k] = 0u;
#ifdef REFLECTOR_CAUSTIC_PAGES
    clearCausticPages();
#endif
#endif
#ifdef CAUSTIC_TRANSMISSION
    if (i < uint(GLASS_CAUSTIC_LIST_START - GLASS_CAUSTIC_LIST_BASE)) lightBins.causticList[uint(GLASS_CAUSTIC_LIST_BASE) + i] = 0u;
    clearGlassTiles();
#ifdef GLASS_CAUSTIC_PAGES
    clearGlassPages(i);
#endif
#endif
    clearEntityTriangles(i);
#ifdef RAIN_ROOF_COLUMNS
    // 影パスが今フレームの屋根を atomicMax で書き直す。晴れは影パスも gbuffers も使わない
    if (max(rainWetness, rainStrength) > RAIN_WET_MIN) {
        for (uint k = i; k < uint(RAIN_ROOF_COUNT); k += gl_NumWorkGroups.x * gl_WorkGroupSize.x) rainRoof.columns[k] = 0u;
    }
#endif
#if (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2) && defined ENTITY_LIGHTS
    if (i < uint(ENTITY_REFLECTION_WORDS)) frameData.entityReflectionBits[i] = 0u;
    if (i == 0u) frameData.entityReflectionCount = 0u;
#endif
    // ビーコンの光線の区間は gbuffers_beaconbeam が毎フレーム登録し直す
    if (i < uint(BEACON_BEAM_MAX)) {
        frameData.beaconBeamKey[i] = 0u;
        frameData.beaconBeamYMin[i] = 0x7fffffff;
        frameData.beaconBeamYMax[i] = -0x7fffffff;
    }

    if (i == 0u) {
        // 画面の大きさ。変わったフレームは負にして、画面の大きさの履歴をこのフレームだけ捨てさせる (screenHistoryValid)。begin はどのパスより先に毎フレーム走る
        vec2 size = viewSize();
#if defined FX_RAIN_INDIRECT_DISPATCH && defined WORLD_OVERWORLD
        bool rain = rainLayerActive();
        uvec2 rainGroups = (uvec2(size) + RAIN_LAYER_TILE - 1u) / RAIN_LAYER_TILE;
        frameData.rainDispatch = uvec4(rain ? rainGroups : uvec2(0u, 1u), 1u, 0u);
        #if RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS
        frameData.rainSelectDispatch = uvec4(uint(rain && rainAt(-float(RAIN_FAR_LAMP_DISTANCE)) > 0.0), 1u, 1u, 0u);
        #endif
#endif
        bool resized = any(notEqual(abs(frameData.screenState.xy), size));
#if defined WORLD_OVERWORLD && ((RAIN_PARTICLES_MODE == 1 && defined RAIN_ZENITH_DROPS) || SNOW_PARTICLES_MODE == 1)
        // 雷雨の入りと抜けで過去の移動まで今の風速で動かさない。風向は設定で一定
        if (rainStrength > 0.0 && frameData.screenState.x != 0.0)
            frameData.rainDrift += dot(precipitationWind(), PRECIP_WIND_DIR) * frameTime;
        else
            frameData.rainDrift = 0.0;
#endif
#if defined RAIN_PUDDLES && defined HAS_SKY && RAIN_WET_MODE == 1
        // frameCounter は長時間遊ぶと 0 に戻るので、初回はまだ画面の大きさが書かれていないことで判定する
        bool first = frameData.screenState.x == 0.0;
    #if RAIN_WET_FULL_TIME > 0
        // 本降りでは秒をそのまま足し、弱い雨の間だけ滴が隙間を埋める速さを下げる
        float wetting = first ? rainStrength : frameData.screenState.z;
        wetting = rainStrength > 0.0 ? min(1.0, wetting + frameTime * rainSaturation * smoothstep(0.0, 0.5, rainStrength))
                                    : wetting * exp2(-frameTime / float(RAIN_DRY_HALFLIFE));
    #else
        float wetting = 0.7 * rainWetness;
    #endif
        // 乾く間は跡の位置と広がりを固定し、再び降っても前回の濡れを越えるまでは同じ面を濡らす
        float peak = first || rainWetness <= RAIN_WET_MIN ? wetting : max(wetting, frameData.screenState.w);
        frameData.screenState = vec4(resized ? -size : size, wetting, peak);
#else
        frameData.screenState = vec4(resized ? -size : size, 0.0, 0.0);
#endif

        frameData.lightStats.x = globalLights.count;
        frameData.lightStats.y = globalLights.overflow;
        // エンティティ光源の登録を受け付ける (deferred_a で締め切る)
        frameData.lightStats.z = 0u;
        // w = 前フレームに距離で間引いた数
        frameData.lightStats.w = globalLights.culled;
        globalLights.count = 0u;
        globalLights.blockCount = 0u;
        globalLights.entityCount = 0u;
        globalLights.overflow = 0u;
        globalLights.culled = 0u;
        globalLights.farTableFillPrev = globalLights.farTableFill;
        globalLights.farTableFill = 0u;
#ifdef FIREWORK_LIGHT
        // 前フレームの光る粒から花火の光を決める (今フレームの粒は gbuffers_particles_translucent が溜める)
        updateFireworkLight();
#endif
#ifdef FIREWORK_GLOW
        uvec2 groups = sparkScreenGroups(uvec2(viewSize()));
        bool prevSparks = fireworkLight.sparkDraw.x != 0u;
        fireworkLight.sparkDraw = uvec4(0u, groups.y, 1u, uint(prevSparks));
#endif
#ifdef PRE_EXPOSURE_ACTIVE
        // 1 フレームの中で変えないよう、どのパスより前のここで決める。前のフレームの P は履歴を戻すのに使う
        float preNow = choosePreExposure(frameData.exposure);
        float prePrev = frameData.postParams[PRE_EXPOSURE_PARAM].x;
        frameData.postParams[PRE_EXPOSURE_PARAM].xy = vec2(preNow, prePrev > 0.0 ? prePrev : preNow);
#endif
    }
}
