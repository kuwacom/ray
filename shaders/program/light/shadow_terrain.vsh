/*
 * shadow_solid / shadow_cutout / shadow_water (地形): 太陽影マップ + 地形のボクセル化
 * light モジュール (影マップの出力内容は surface モジュールと調整)
 * PROGRAM_SHADOW_FALLBACK が定義されていれば shadow (専用のプログラムが無いジオメトリの受け皿)。
 * Iris 1.8 未満は地形もエンティティも shadow に来て、新しい Iris でもリードなどが来るので、地形用の処理を isTerrain で閉じる
 * 地形が shadow に来ないローダー (FX_SHADOW_FALLBACK_TERRAIN なし) では、shadow の地形用の処理を丸ごと外す
 */
// このプログラムで書く image (lib/buffers/images.glsl。宣言は 8 個まで)
#define IMG_VOXEL_BLOCK
// 細かい窓の外のボクセル (VOXEL_FAR_RANGE が 0 なら宣言もしない)
#define IMG_VOXEL_FAR
// 窓の外の光源の表 (lib/light/far_lights.glsl)。古い Iris の shadow.gsh (shadow_fallback.gsh) も書くので、readonly を食い違わせない
#define SSBO_LIGHT_BINS_WRITE
#define GLASS_SPRITE_WRITE
#define SSBO_GLASS_ATLAS_WRITE
// 反射のテクスチャでは切り抜きの段も記録する。shadow_cutout と shadow_water は同じ本文のまま (本文が分かれるとリンクが 1 本増える)
#define WATER_VOXEL_FACE_WRITE
#define WATER_VOXEL_FACE_VERTEX
#define PUDDLE_REFLECT_MARK
#define SSBO_RAIN_ROOF_WRITE
//@include "/lib/common/common.glsl"
//@include "/lib/buffers/rain_roof.glsl"
//@include "/lib/buffers/glass_atlas.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/floodfill.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_far.glsl"
//@include "/lib/light/far_lights.glsl"
//@include "/lib/light/glass_sprite.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/common/water_refract.glsl"
//@include "/lib/surface/waving.glsl"
//@include "/lib/surface/water_voxel_face.glsl"
//@include "/lib/surface/puddle_reflect_source.glsl"
//@include "/lib/settings/capabilities.glsl"
#if defined DOF_TRACE_ACTIVE
    //@include "/lib/buffers/surface_scratch.glsl"
    //@include "/lib/ids/light_ids.glsl"
    //@include "/lib/light/light_def.glsl"
#endif
#if TRANSLUCENT_BLOCK_MATERIAL > 0 && defined SHADOW_COLORED
    //@include "/lib/common/glass_transfer.glsl"
    //@include "/lib/surface/brdf.glsl"
    //@include "/lib/surface/glass_optics.glsl"
    //@include "/lib/surface/material.glsl"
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
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/sky/precipitation.glsl"
#include "/lib/buffers/rain_roof.glsl"
#include "/lib/buffers/glass_atlas.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/surface/waving.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/puddle.glsl"
#include "/lib/surface/puddle_reflect_source.glsl"
#include "/lib/settings/capabilities.glsl"
#if defined DOF_TRACE_ACTIVE
    #include "/lib/light/light_def.glsl"
#endif
#if TRANSLUCENT_BLOCK_MATERIAL > 0 && defined SHADOW_COLORED
    #include "/lib/common/glass_transfer.glsl"
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/gbuffer.glsl"
    #include "/lib/surface/material.glsl"
    #include "/lib/surface/brdf.glsl"
    #include "/lib/surface/glass_optics.glsl"
#endif
// END GENERATED includes

// 草・花・作物 (葉・つる・サトウキビ・水中の植物は大きいので残す)
bool isShadowSmallProp(int blockId) {
    return blockId == BLOCK_PLANT_SHORT || blockId == BLOCK_PLANT_TALL_LOWER || blockId == BLOCK_PLANT_TALL_UPPER || blockId == BLOCK_CROPS;
}
const vec3 SHADOW_DROPPED_CLIP = vec3(2.0, 2.0, 2.0);

in vec2 mc_Entity;
in vec4 at_midBlock;
in vec2 mc_midTexCoord;

#ifdef PROGRAM_SHADOW_FALLBACK
// shadow はジオメトリシェーダー (shadow.gsh) を通る。GS の出力と同じ名前は使えないので、入力側の名前に替える
#define texcoord vTexcoord
#define glcolor vColor
#define normalPlayer vNormal
#define skyLight vSkyLight
#define blockId vBlockId
#define tintTransmittance vTint
// エンティティのボクセル化に使う、揺れ適用前の位置
out vec3 vPlayerPos;
#ifdef CHARGED_CREEPER_LIGHT
    flat out int vSwirlLayer;
    const float SWIRL_TEXTURE_MATRIX_EPS = 1e-6;
#endif
#endif
out vec2 texcoord;
out vec4 glcolor;
out vec3 normalPlayer;
out float skyLight;
flat out int blockId;
flat out vec3 tintTransmittance;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor = gl_Color;
    vec2 lm = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    skyLight = saturate((lm.y - 1.0 / LIGHTMAP_TEXELS) * LIGHTMAP_TEXELS / LIGHTMAP_RANGE);
    vec3 normalShadowView = normalize(gl_NormalMatrix * gl_Normal);
    normalPlayer = mat3(shadowModelViewInverse) * normalShadowView;
    int rawBlockId = int(round(mc_Entity.x));
    int surfaceBlockId = stripMetalGate(rawBlockId);
    blockId = terrainBlockId(trapdoorPanelBaseId(surfaceBlockId));
    // 色付き影はブロックライト (floodfill / 光源シャドウ) と同じ透過色の表を使う
    tintTransmittance = isTintBlock(blockId) ? floodCellTransmittance(blockId) : vec3(1.0);

    vec3 playerPos = (shadowModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;

#if defined PROGRAM_SHADOW_FALLBACK && !defined FX_SHADOW_FALLBACK_TERRAIN
    // 地形が来ないので、地形用の処理をリンクしない
    const bool isTerrain = false;
#else
    bool isTerrain = renderStage == MC_RENDER_STAGE_TERRAIN_SOLID
        || renderStage == MC_RENDER_STAGE_TERRAIN_CUTOUT
        || renderStage == MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED
        || renderStage == MC_RENDER_STAGE_TERRAIN_TRANSLUCENT;
#endif
#ifdef PROGRAM_SHADOW_FALLBACK
    /*
     * エンティティの mc_Entity はブロック ID ではない (Iris は同じ場所にエンティティ ID を入れる)。at_midBlock も無い
     * 地形以外は BLOCK_AIR にして、色付き影・水・揺れの判定に当てない
     */
    if (!isTerrain) {
        blockId = BLOCK_AIR;
        tintTransmittance = vec3(1.0);
        // 染めたブロックエンティティ (旗・ベッド・シュルカーボックス) だけは ID を渡し、RSM の色に反射率の設定を掛ける (shadow_entities.fsh と同じ)
        // 渡すのは反射率の対象の ID だけなので、色付き影・水・揺れの判定には当たらない
        int beId = stripMetalGate(blockEntityId);
        if (COLOR_ALBEDO_ACTIVE && renderStage == MC_RENDER_STAGE_BLOCK_ENTITIES && isColorAlbedoBlock(beId)) blockId = beId;
    }
#endif
    if (isTerrain) {
#ifdef WATER_LIGHT_COLUMNS
        bool still = rawBlockId != BLOCK_WATER_FLOWING;
    #ifdef WATER_LAMP_COLUMNS
        // 流水は角で高さが違うため、四隅の最大を列の上端とする
        bool columnVertex = !still || (gl_VertexID & 3) == 0;
    #else
        bool columnVertex = still && (gl_VertexID & 3) == 0;
    #endif
        if (blockId == BLOCK_WATER && columnVertex && abs(normalPlayer.y) > 0.9 && any(notEqual(at_midBlock.xyz, vec3(0.0)))) {
            // 流体の上面は裏側にも描かれる。法線だけで判定すると裏面が底として記録され、水面直下以外が水中から外れる
            const float waterBottomMidOffset = 0.4375 * 64.0;
            bool upper = at_midBlock.y < waterBottomMidOffset;
            if (upper == (normalPlayer.y > 0.0)) {
                storeWaterColumn(playerPos, playerPos.xz + at_midBlock.xz / 64.0, upper, skyLight, still);
            }
        }
#endif
#ifdef GLASS_CAUSTIC_SPRITE
        if ((gl_VertexID & 3) == 0) storeGlassSprite(blockId, texcoord, mc_midTexCoord, normalPlayer, at_midBlock.xyz);
#endif
#if TRANSLUCENT_BLOCK_MATERIAL > 0 && GLASS_STAINED_COLOR_SOURCE == 1
        int glassColor = stainedGlassColorIndex(blockId);
        if (glassColor >= 0 && (gl_VertexID & 3) == 0) {
            bool pane = isGlassPaneBlock(blockId);
            int axis = abs(normalPlayer.x) > 0.9 ? 0 : 2;
            // 板の縁は別画像。広い縦面の UV を元のスプライト中央に戻す
            bool paneSide = abs(normalPlayer[axis]) > 0.9 && abs(abs(at_midBlock[axis]) - 4.0) < 0.5;
            if (!pane || paneSide) {
                vec2 center = decodeTerrainMidUv(mc_midTexCoord);
                vec2 atlas = vec2(textureSize(gtexture, 0));
                if (pane) {
                    float side = round(2.0 * abs(texcoord.y - center.y) * atlas.y);
                    center.x = (floor(center.x * atlas.x / side) + 0.5) * side / atlas.x;
                }
                vec3 srgb = texelFetch(gtexture, ivec2(center * atlas), 0).rgb;
                // ブロックと板で同じ色を使う。両方あればブロックを優先し、描画順には依存しない
                atomicMax(glassAtlas.candidate[glassColor], packUnorm4x8(vec4(srgb, 0.0)) | (pane ? 0x01000000u : 0x02000000u));
            }
        }
#endif
        // ボクセルは揺れ適用前のブロック中心で書く
        // 流れる水は水として書き、発光の欄 (水は光らないので空いている) に印を残す
        // 水に浸った光源のセルの水 (Iris は流体の頂点に本体のブロックの発光を入れる) は書かない。水は不透明の後に描かれ、光源の ID を上書きしてしまう
        // at_midBlock が来ない環境 (Sodium なし) では発光が 0 なので、従来どおり水を書く
        bool waterloggedLight = blockId == BLOCK_WATER && at_midBlock.w > 0.5;
        float emission = rawBlockId == BLOCK_WATER_FLOWING ? float(VOXEL_WATER_FLOWING) : at_midBlock.w;
        int voxelBlockId = blockId;
#ifdef GENERIC_LIGHT_TEST
        // 検証用: 登録済みの発光ブロックを ID の無いブロックとして書き、汎用の光源の経路だけで光らせる (溶岩は流体の扱いが別)
        int testLight = getBlockLightIndex(blockId);
        if (testLight != LIGHT_NONE && testLight != LIGHT_LAVA) voxelBlockId = BLOCK_SOLID;
#endif
        vec3 midOffset = at_midBlock.xyz / 64.0;
        ivec3 terrainCell = playerToVoxelCell(playerPos + midOffset);
    #ifdef PUDDLE_REFLECT
        // 影の頂点にあるライトマップで露天の上面だけを記録し、画面外の水たまりも光を返せるようにする
        // 風があるときは軒下も候補に残し、屋根と側壁は列とボクセルの記録が済んでから見る
        bool candidateSky = skyLight >= PUDDLE_SKYLIGHT.y;
        #ifdef RAIN_ROOF_WIND
        if (WEATHER_WIND_SPEED > 0.0) candidateSky = skyLight > 0.0;
        #endif
        if (puddleReflectWet() && (gl_VertexID & 3) == 0 && normalPlayer.y > 0.95 && candidateSky
            && renderStage != MC_RENDER_STAGE_TERRAIN_TRANSLUCENT && blockId != BLOCK_LEAVES && blockIdToMaterial(blockId) != MAT_SNOW
            && metalGateOfId(rawBlockId) != METAL_GATE_RAIL && !isTrapdoorBlock(surfaceBlockId)
            && midOffset.y < -0.49 && all(greaterThan(abs(midOffset.xz), vec2(0.49)))) {
            markPuddleReflectCell(terrainCell, blockColorKind(blockId));
        }
    #endif
    #ifdef RAIN_ROOF_COLUMNS
        /*
         * 雨を遮るのは 1 ブロックの xz を覆う上向きの面 (屋根・ガラス・葉・ハーフ)。たいまつ・柵・板ガラスの細い上面では遮らない
         * 列のいちばん上の面の上は空が開いて天空光 15 になるので、天空光の暗い面 (洞窟の床・屋根の下の床) は書かない。
         * 全部の上向きの面を書くと、影の範囲の洞窟の床まで同じ列へ atomic が重なり、雨の間だけ 1 ms ほど重くなった
         */
        if (max(rainWetness, rainStrength) > RAIN_WET_MIN && (gl_VertexID & 3) == 0 && normalPlayer.y > 0.9 && skyLight > RAIN_ROOF_MIN_SKY
            && all(greaterThan(abs(midOffset.xz), vec2(0.45)))) {
            recordRainRoof(terrainCell - VOXEL_HALF);
        }
    #endif
    #if RAY_WATER_SHAPE_FACES
        if (blockId == BLOCK_WATER) {
            if (!waterloggedLight && (gl_VertexID & 3) == 0) voxelizeWaterQuad(terrainCell, int(emission + 0.5));
        } else
    #endif
        if (!waterloggedLight) voxelizeTerrainVertex(terrainCell, voxelBlockId, emission, texcoord, mc_midTexCoord,
                                                      glcolor.rgb, normalPlayer.y > VOXEL_COLOR_UP_NORMAL_Y, renderStage == MC_RENDER_STAGE_TERRAIN_TRANSLUCENT);
    #if RAY_VOXEL_FACE_TABLE
        bool opaqueStage = renderStage != MC_RENDER_STAGE_TERRAIN_TRANSLUCENT;
        #if defined DOF_TRACE_ACTIVE
        // ランタンの窓は単位面でない。上面の x を空のままにして水・反射の読み手からは無効な面にする
        if (opaqueStage && abs(normalPlayer.y) < 0.01 && midOffset.y >= 0.5 - LANTERN_HANGING_OFFSET
                && all(greaterThan(midOffset.xz, vec2(0.0)))) {
            int lamp = getBlockLightIndex(blockId);
            if (lamp >= LIGHT_LANTERN && lamp <= LIGHT_COPPER_LANTERN) {
                int slot = waterVoxelFaceCellBase(terrainCell);
                if (slot >= 0) {
                    vec2 center = decodeTerrainMidUv(mc_midTexCoord);
                    vec2 extent = abs(texcoord - center);
                    atomicMax(waterVoxelFace.faces[slot].y, packUnorm2x16(center - extent));
                    atomicMax(waterVoxelFace.faces[slot].z, packUnorm2x16(center + extent));
                }
            }
        }
        #endif
        #if RAY_REFLECTION_VOXEL_TEXTURE > 0 || defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        // 反射とガラスには草ブロック・葉 (cutout の段) も映る
        bool unitFaceStage = opaqueStage;
        #elif defined PROGRAM_SHADOW_SOLID || defined PROGRAM_SHADOW_FALLBACK
        bool unitFaceStage = renderStage == MC_RENDER_STAGE_TERRAIN_SOLID;
        #else
        const bool unitFaceStage = false;
        #endif
        #if RAY_WATER_SHAPE_FACES
        bool waterGlass = isGlassOrIceCube(blockId);
        if (opaqueStage || waterGlass) {
            int faceBase = waterVoxelFaceCellBase(terrainCell);
            if (faceBase >= 0) {
                if (hasWaterPlantFace(blockId)) {
                    if ((gl_VertexID & 3) == 0) storeWaterPlantFace(faceBase, blockId, normalPlayer, texcoord,
                        decodeTerrainMidUv(mc_midTexCoord), glcolor.rgb, skyLight, emission);
                } else if ((!hasWaterShapeFace(blockId) || !storeWaterShapeFace(faceBase, blockId, midOffset, normalPlayer, texcoord,
                             decodeTerrainMidUv(mc_midTexCoord), glcolor.rgb, skyLight)) && (unitFaceStage || waterGlass)) {
                    storeWaterVoxelFace(faceBase, midOffset, normalPlayer, texcoord, glcolor.rgb, skyLight);
                }
            }
        }
        #else
        if (unitFaceStage) {
            int faceBase = waterVoxelFaceCellBase(terrainCell);
            if (faceBase >= 0) storeWaterVoxelFace(faceBase, midOffset, normalPlayer, texcoord, glcolor.rgb, skyLight);
        }
        #endif
    #endif
    #if VOXEL_FAR_RANGE > 0
        // 細かい窓の外のブロックだけ窓の外のボクセルへ書く (窓の中は細かい窓をそのまま読む)。四角形の 4 頂点は同じ値なので 1 頂点だけ
        if (!waterloggedLight && (gl_VertexID & 3) == 0) {
            ivec3 farCell = terrainCell;
            if (!isInVoxelVolume(farCell)) {
                int farId = blockIdToVoxelId(voxelBlockId);
                voxelizeTerrainFar(farCell, farId);
                // 窓の外の光源を表へ (溶岩は面ごとに数が多く表が溢れるので入れない。窓の外はバニラのライトマップのまま)
                int farLevel = int(emission + 0.5);
                int farLight = getBlockLightIndex(farId);
                bool isLight = farLight != LIGHT_NONE && farLight != LIGHT_LAVA;
            #ifdef GENERIC_LIGHT
                isLight = isLight || isGenericEmitter(farId, farLevel);
            #endif
                if (isLight && isInVoxelFarRange(vec3(farCell))) insertFarLight(farCell - VOXEL_HALF, packVoxelBlock(farId, farLevel));
            #if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS && RAIN_FAR_LAMP_DISTANCE == 128 && VOXEL_FAR_RANGE == 128
                // 正方向の128列目は細かい窓の外で、外側の窓も端の2列を使わない。手前の雨を照らす灯りは残す
                else if (isLight && rainStrength > 0.0 && length(voxelToPlayer(vec3(farCell) + 0.5)) <= float(RAIN_FAR_LAMP_DISTANCE) + 0.5)
                    insertFarLight(farCell - VOXEL_HALF, packVoxelBlock(farId, farLevel));
            #endif
            }
        }
    #endif
    }
#ifdef PROGRAM_SHADOW_FALLBACK
    vPlayerPos = playerPos;
    #ifdef CHARGED_CREEPER_LIGHT
        // 電気の渦の層だけがテクスチャ行列で UV を流す (shadow_entities.vsh と同じ見分け方)
        mat4 texMatOffset = gl_TextureMatrix[0] - mat4(1.0);
        vec4 texMatDiff = abs(texMatOffset[0]) + abs(texMatOffset[1]) + abs(texMatOffset[2]) + abs(texMatOffset[3]);
        vSwirlLayer = dot(texMatDiff, vec4(1.0)) > SWIRL_TEXTURE_MATRIX_EPS ? 1 : 0;
    #endif
#endif

    // 影マップのテクセルより小さい遠くの小物は描かない (ボクセル化は上で済んでいる)
    // 四角形の 4 頂点が同じ判定になるよう、ブロックの中心のテクセルの大きさで決める
#ifdef SHADOW_PROP_LOD
    bool dropProp = isTerrain && isShadowSmallProp(blockId)
        && shadowTexelWorldSize(playerToShadowClip(playerPos + at_midBlock.xyz / 64.0).xy) > SHADOW_PROP_TEXEL;
#else
    const bool dropProp = false;
#endif
    /*
     * 光から見て裏を向いた不透明の面 (洞窟の天井、崖の陰の面) は描かない。Iris は影パスの裏面カリングを外しているので、今は表と同じ面積がラスタされる
     * 閉じた不透明の形では光からの線は先に表の面に当たるので、深さも shadowcolor も変わらない。切り抜き (葉の上下の面の穴の重なり) と半透明は残す
     * 影ビューは -z を向くので、法線の z が負なら裏。四角形の 4 頂点は同じ法線
     */
#if defined SHADOW_BACK_FACE_LOD && defined PROGRAM_SHADOW_SOLID
    bool dropBack = normalShadowView.z < 0.0;
#elif defined SHADOW_BACK_FACE_LOD && defined PROGRAM_SHADOW_FALLBACK
    bool dropBack = renderStage == MC_RENDER_STAGE_TERRAIN_SOLID && normalShadowView.z < 0.0;
#else
    const bool dropBack = false;
#endif
#ifdef SHADOW_COLORED
    float glassNoL = normalShadowView.z;
#endif

    playerPos = applyWaving(playerPos, blockId, at_midBlock.y < 0.0, skyLight);
#ifdef WATER_SHADOW_WARP
    // 水面そのものは動かさず、角を共有する頂点は面の前の列をまとめて選ぶ
    // 屈折で光は上を向くため、既に裏を向いた水平・下向きの法線が表に戻ることはない
    if (isTerrain && blockId != BLOCK_WATER && !dropProp && (!dropBack || normalPlayer.y > 0.0)) {
        vec2 center = playerPos.xz + at_midBlock.xz / 64.0 + normalPlayer.xz * WATER_WARP_COLUMN_PUSH;
        WaterColumn c = readWaterColumn(playerPos, center);
        float h = waterColumnDepth(c, playerPos.y);
        if (h > 0.0) {
            vec3 L = waterShadowLightDir();
            playerPos = waterShadowColumnPoint(playerPos, c, waterWarpSlope(L), h, L);
        #ifdef SHADOW_COLORED
            glassNoL = dot(normalPlayer, waterRefractLightDir(L));
        #endif
        #if defined SHADOW_BACK_FACE_LOD && (defined PROGRAM_SHADOW_SOLID || defined PROGRAM_SHADOW_FALLBACK)
            dropBack = renderStage == MC_RENDER_STAGE_TERRAIN_SOLID && dot(normalPlayer, waterRefractLightDir(L)) < 0.0;
        #endif
        }
    }
#endif
#ifdef SHADOW_COLORED
    // shadowtex0 の深度も透過色も、ガラスを出る面ではなく光が入る面に置く
    #if TRANSLUCENT_BLOCK_MATERIAL > 0
    bool glass = isOpticalGlassBlock(blockId);
    bool dropGlassExit = glassNoL < 0.0 && glass;
    if (!dropGlassExit && glass) {
        // 影マップの 1 層で板の両界面を数える。別の面で再び透過率を掛けない
        float cosine = saturate(glassNoL);
        tintTransmittance = glassDirectTransmission(blockId, tintTransmittance, cosine, glassThickness(blockId, normalPlayer.y));
    }
    #else
    bool dropGlassExit = glassNoL < 0.0 && (isGlassOrIceCube(blockId) || isGlassPaneBlock(blockId));
    #endif
#else
    const bool dropGlassExit = false;
#endif
    vec3 clip = (shadowProjection * vec4(playerToShadowView(playerPos), 1.0)).xyz;
    // 影マップの外 (clip の範囲外) へ出して、ラスタライズ前に捨てさせる
    gl_Position = dropProp || dropBack || dropGlassExit ? vec4(SHADOW_DROPPED_CLIP, 1.0) : vec4(distortShadowClip(clip), 1.0);
}
