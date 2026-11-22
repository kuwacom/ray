/*
 * 動的エンティティ光源 (ドロップ・投擲・燃焼・発光・ブロックエンティティ) の判定と登録 (light モジュール)
 * 呼び出し元: gbuffers_entities.vsh (画面内) と shadow_entities.gsh / shadow_block.gsh (画面外を含む)
 *
 * 登録の流れ
 *   1. injectEntityLight: voxelEmitImg に光源キーを atomicMax、セルごとの頂点位置の和を蓄積表に足す
 *   2. deferred.csh: 発光セルの塊ごとに代表セルを 1 つ選び (局所最大)、蓄積表から重心を求めて
 *      グローバル光源リストへ 1 個だけ登録する (大きいエンティティが複数セルにまたがっても 1 光源になる)
 *
 * 蓄積表は SSBO3 lightBins.entityAcc (begin でクリア -> shadow / gbuffers で蓄積 -> deferred で読む)。大きさは lib/buffers/light_bins.glsl
 * binLights とは分ける (ビンを重要度順に詰める方式 (LIGHT_CULL_MODE 1/2) は枠が 0 で始まる必要があり、先頭を借りられない)
 */
#ifndef LIGHT_ENTITY_LIGHT_GLSL
#define LIGHT_ENTITY_LIGHT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/settings/capabilities.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/ids/entity_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/hand_pose.glsl"

const int ENTITY_ACC_PROBES = 8;       // 線形探索の上限
const float ENTITY_ACC_SCALE = 256.0;  // セル内位置の固定小数点倍率

// 登録の締め切りフラグ (frameData.lightStats.z)。deferred_a 以降 (半透明エンティティ等) の登録は deferred が読み終えた後なので受け付けない
bool entityLightsClosed() { return frameData.lightStats.z != 0u; }

uint entityCellKey(ivec3 cell) {
    // x, z は最大 384 (9bit), y は最大 256 (8bit、立方体の窓)。0 を空きの印にするため +1
    return (uint(cell.x) | (uint(cell.y) << 9u) | (uint(cell.z) << 17u)) + 1u;
}

uint entityAccSlot(uint h, int i) {
    return ((h + uint(i)) & uint(ENTITY_ACC_SIZE - 1)) * uint(ENTITY_ACC_STRIDE);
}

// 蓄積表に書くのは登録するプログラムだけ (ほかのプログラムでは lightBins が readonly なので関数ごと外す)
#ifdef SSBO_LIGHT_BINS_WRITE
void entityAccAdd(ivec3 cell, vec3 local) {
    uint key = entityCellKey(cell);
    uint h = pcgHash(key);
    for (int i = 0; i < ENTITY_ACC_PROBES; i++) {
        uint base = entityAccSlot(h, i);
        uint prev = atomicCompSwap(lightBins.entityAcc[base], 0u, key);
        if (prev == 0u || prev == key) {
            uvec3 q = uvec3(saturate(local) * ENTITY_ACC_SCALE + 0.5);
            atomicAdd(lightBins.entityAcc[base + 1u], 1u);
            atomicAdd(lightBins.entityAcc[base + 2u], q.x);
            atomicAdd(lightBins.entityAcc[base + 3u], q.y);
            atomicAdd(lightBins.entityAcc[base + 4u], q.z);
            return;
        }
    }
}
#endif

// セルの頂点数と位置の和 (セルローカル, [0,1]) を探す。見つからなければ false
bool entityAccFind(ivec3 cell, out float count, out vec3 localSum) {
    uint key = entityCellKey(cell);
    uint h = pcgHash(key);
    count = 0.0;
    localSum = vec3(0.0);
    for (int i = 0; i < ENTITY_ACC_PROBES; i++) {
        uint base = entityAccSlot(h, i);
        uint k = lightBins.entityAcc[base];
        if (k == 0u) return false;
        if (k == key) {
            count = float(lightBins.entityAcc[base + 1u]);
            localSum = vec3(lightBins.entityAcc[base + 2u], lightBins.entityAcc[base + 3u], lightBins.entityAcc[base + 4u]) / ENTITY_ACC_SCALE;
            return count > 0.0;
        }
    }
    return false;
}

/*
 * エンティティ / 描画中アイテムの光源インデックス (0 = 光らない)。個別スイッチをここで反映する
 * level: 光源レベル (0-15)
 */
int resolveEntityLight(int entId, int itemId, vec4 entColor, out float level) {
    level = 0.0;
#ifdef ENTITY_LIGHTS
    // 自分の手持ちは手持ち光源 (lib/light/hand_light.glsl) が受け持つので二重に光らせない
    if (entId == ENTITY_CURRENT_PLAYER || entId == ENTITY_ITEM_FRAME) return LIGHT_NONE;

    int index = getEntityLightIndex(entId);
    if (index == LIGHT_NONE) {
        // ドロップアイテム・他モブの手持ちアイテム
        int itemLight = getItemLightIndex(itemId);
    #ifdef ITEM_LIGHTS
        index = itemLight;
    #endif
        if (index == LIGHT_NONE) return LIGHT_NONE;
        level = getLightDef(index).params.z;
        return index;
    }

    LightDef d = getLightDef(index);
    uint flags = d.info.x;
    #ifndef PROJECTILE_LIGHTS
        if ((flags & LIGHT_FLAG_CAT_PROJECTILE) != 0u) return LIGHT_NONE;
    #endif
    #ifndef BURNING_ENTITY_LIGHTS
        if ((flags & LIGHT_FLAG_CAT_BURNING) != 0u) return LIGHT_NONE;
    #endif
    #ifndef GLOWING_ENTITY_LIGHTS
        if ((flags & LIGHT_FLAG_CAT_GLOWING) != 0u) return LIGHT_NONE;
    #endif
    level = d.params.z;
    // TNT・クリーパーは点滅 (entityColor.a) が強い間だけ光る
    if ((flags & LIGHT_FLAG_ENTITY_FLASH) != 0u) {
        level *= entityFlashStrength(entColor);
        if (level < 0.5) return LIGHT_NONE;
    }
    return index;
#else
    return LIGHT_NONE;
#endif
}

/*
 * 光源を登録する。playerPos はエンティティ上の代表点 (頂点 / 三角形重心)
 * 同じセルへの登録は voxelEmitImg の atomicMax で 1 つ (最も明るいもの) にまとまり、
 * 位置は蓄積表の平均 -> deferred.csh で塊の重心になる
 * 雷は形が細長く巨大なので、ここでは登録せず deferred.csh が lightningBoltPosition から登録する
 * 呼ぶプログラムは IMG_VOXEL_EMIT (lib/buffers/images.glsl) と SSBO_LIGHT_BINS_WRITE (lib/buffers/light_bins.glsl) を定義する
 */
#if defined IMG_VOXEL_EMIT && defined SSBO_LIGHT_BINS_WRITE
void injectLightAt(vec3 playerPos, int index, float level) {
    vec3 voxelPos = playerToVoxel(playerPos);
    ivec3 cell = ivec3(floor(voxelPos));
    if (!isInVoxelVolume(cell)) return;
    uint key = (uint(clamp(level, 0.0, LIGHT_LEVEL_MAX) + 0.5) << 8u) | uint(index);
    imageAtomicMax(voxelEmitImg, cell, key);
    entityAccAdd(cell, voxelPos - vec3(cell));
}

void injectEntityLight(vec3 playerPos, int entId, int itemId, vec4 entColor) {
#ifdef ENTITY_LIGHTS
    if (entityLightsClosed()) return;
    #ifdef FX_SELF_BY_DISTANCE
        // resolveEntityLight の current_player と同じく、自分の手持ちは手持ち光源に任せる (ID で見分けられないので位置で)
        if (isSelfEntity(entId, playerPos)) return;
    #endif
    float level;
    int index = resolveEntityLight(entId, itemId, entColor, level);
    if (index == LIGHT_NONE || index == LIGHT_ENTITY_LIGHTNING) return;
    injectLightAt(playerPos, index, level);
#endif
}

/*
 * 帯電したクリーパー・ウィザーの防壁の電気の渦 (shadow_entities.gsh から、渦の層の三角形ごと)
 * エンティティ ID では帯電かどうか分からないので、渦の層が描かれている間だけ光らせる
 * 画面の gbuffers_entities では渦の層が deferred の後に描かれ、登録の締め切りに間に合わないので影パスで登録する
 */
void injectSwirlLight(vec3 playerPos, int entId) {
#ifdef CHARGED_CREEPER_LIGHT
    if (entityLightsClosed()) return;
    // テクスチャ行列で見分けた層のうち、ブリーズの風 (別のエンティティ) などを外す
    if (getEntityLightIndex(entId) != LIGHT_ENTITY_CREEPER && entId != ENTITY_WITHER) return;
    injectLightAt(playerPos, LIGHT_ENTITY_SWIRL, getLightDef(LIGHT_ENTITY_SWIRL).params.z);
#endif
}

/*
 * ブロックエンティティの光源 (エンダーチェスト・コンジット等, shadow_block.gsh から)
 * 地形ボクセルにも同じ光源が乗っている場合は deferred.csh が二重登録を外す
 */
void injectBlockEntityLight(vec3 playerPos, int beId) {
    if (entityLightsClosed()) return;
    int index = getBlockLightIndex(beId);
    if (index == LIGHT_NONE) return;
    injectLightAt(playerPos, index, getLightDef(index).params.z);
}
#endif

#endif
