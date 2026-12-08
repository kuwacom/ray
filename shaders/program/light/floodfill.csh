/*
 * deferred (compute): floodfill の 1 ステップ伝搬 + ブロック光源・エンティティ光源のグローバルリスト登録
 * gbuffers_entities / shadow_entities が今フレームに登録したエンティティ光源 (voxelEmitImg + 蓄積表) もここで取り込む
 * 細かい窓の外の光源 (VOXEL_FAR_RANGE、影パスが入れた表、lib/light/far_lights.glsl) もここで登録する
 * light モジュール (lib/light)
 */
// このプログラムで書く SSBO (lib/buffers。ほかのプログラムでは readonly)
#define SSBO_GLOBAL_LIGHTS_WRITE
#define SSBO_FRAME_DATA_WRITE
// 近くに反射体があるビンの印 (lib/light/reflector_near.glsl)
#define SSBO_LIGHT_BINS_WRITE
#define SSBO_LIGHT_BINS_TILES
// このプログラムで書く image (lib/buffers/images.glsl。宣言は 8 個まで)
#define IMG_VOXEL_BLOCK
#define IMG_VOXEL_EMIT
#define IMG_FLOOD
// ボクセルの LOD の印 (VOXEL_RAY_LOD_MODE 2) を細かい窓から作る
#define IMG_VOXEL_ENTITY
//@include "/lib/common/common.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/light/voxel_lod.glsl"
//@include "/lib/light/far_lights.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/surface/reflector_caustic.glsl"
//@include "/lib/surface/water_reflect_source.glsl"
//@include "/lib/light/glass_sprite.glsl"
//@include "/lib/light/glass_coat.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/light/light_def.glsl"
//@include "/lib/surface/visible_emission.glsl"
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
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/images.glsl"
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
#include "/lib/settings/capabilities.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/entity_light.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/surface/water_reflect_source.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;
// Iris はリテラルしか読めないので VOXEL_VOLUME ごとに書く (VOXEL_SIZE / 8)
// 粗いセルの印を作る時は各軸 1 グループ多い (ワールドにそろえた格子が窓からはみ出す分、buildVoxelCoarse)
#if VOXEL_RAY_LOD_MODE == 2 || defined GI_SKY_RAY_COARSE
    #if VOXEL_VOLUME == 0
    const ivec3 workGroups = ivec3(17, 9, 17);
    #elif VOXEL_VOLUME == 1
    const ivec3 workGroups = ivec3(25, 13, 25);
    #elif VOXEL_VOLUME == 2
    const ivec3 workGroups = ivec3(33, 17, 33);
    #elif VOXEL_VOLUME == 4
    const ivec3 workGroups = ivec3(33, 33, 33);
    #else
    const ivec3 workGroups = ivec3(49, 17, 49);
    #endif
#elif VOXEL_VOLUME == 0
    const ivec3 workGroups = ivec3(16, 8, 16);
#elif VOXEL_VOLUME == 1
    const ivec3 workGroups = ivec3(24, 12, 24);
#elif VOXEL_VOLUME == 2
    const ivec3 workGroups = ivec3(32, 16, 32);
#elif VOXEL_VOLUME == 4
    const ivec3 workGroups = ivec3(32, 32, 32);
#else
    const ivec3 workGroups = ivec3(48, 16, 48);
#endif

// 1 ステップあたりの減衰。6 近傍平均と組み合わせて見た目の到達距離を決める
const float FLOOD_DECAY = 0.995;

/*
 * 液体 (溶岩) の直接光: 表面のセルを水平 FLUID_LIGHT_SPACING 間隔で間引いて登録する
 * 全セルを登録するとネザーの溶岩の海でライトビン (64 個) が溢れて光源がちらつくため。
 * 間引いた分は放射を増やして平均の明るさを保ち、到達半径を縮めてビンの混雑を抑える
 */
const int FLUID_LIGHT_SPACING = 4;
const float FLUID_LIGHT_EMISSION_MUL = 8.0;
const float FLUID_LIGHT_RANGE_MUL = 0.7;
const float FLUID_LIGHT_SIZE = 1.5;

/*
 * 溶岩の光 (設定 LAVA_LIGHT = 1 のときの倍率)。表示上の溶岩本体は頭打ちで、近くの壁は直接光だけで白く飛んで本体より明るくなる
 * 直接光は 0.4 倍に抑えて近い壁を本体より暗くし、洞窟の遠い壁と床は floodfill の種を 10 倍にして持ち上げる
 * LAVA_LIGHT の既定は 2.0 なので、既定での実効は直接光 0.8 倍、floodfill の種 20 倍
 */
const float LAVA_DIRECT_GAIN = 0.4;
const float LAVA_FLOOD_GAIN = 10.0;

// エンティティ光源の塊: 代表セルの判定半径 (局所最大) と重心を集める半径
const int ENTITY_REP_RADIUS = 1;
const int ENTITY_GATHER_RADIUS = 2;

// 雷: 到達半径の倍率と、着弾点から光源を持ち上げる高さ (細長い光を 1 点で近似するため)
const float LIGHTNING_RANGE_MUL = 2.0;
const float LIGHTNING_HEIGHT = 3.0;

vec3 loadPreviousFlood(ivec3 cell) {
    ivec3 prev = cell + getVoxelFrameOffset();
    if (!isInVoxelVolume(prev)) return vec3(0.0);
    return floodFromStore(floodWritesA() ? imageLoad(floodImgB, prev).rgb : imageLoad(floodImgA, prev).rgb);
}

/*
 * 照り返し (BLOCKLIGHT_BOUNCE): 隣の不透明なセルを、0 (光を吸う壁) の代わりに「自分の照度 x 壁の平均の色 x 係数」として数える
 * 壁の色が伝搬に混ざり、色の付いた部屋では光がその色に寄る。1 面あたりの反射率を 1 未満に抑えるので、
 * 1 ステップの増幅は 6 近傍平均 x FLOOD_DECAY (< 1) を超えず、どの係数でも発散しない (値は光源の放射以下に収まる)
 * 壁の向こうへは何も渡さない (自分の照度を返すだけ) ので、薄い壁越しの漏れも増えない
 * 1 面の反射率は BOUNCE_MAX_REFLECTANCE (lib/light/floodfill.glsl の wallBounceReflectance) で抑える
 */

// これより暗いセルは照り返しを計算しない (体積の大半は光の届かない暗いセルで、隣の壁を読む分だけ重くなるため)
const float FLOOD_BOUNCE_MIN_ILLUMINANCE = 1e-4 * PHYSICAL_BLOCKLIGHT;

vec3 floodBounce(ivec3 cell) {
    vec3 self = loadPreviousFlood(cell);
    if (maxOf(self) < FLOOD_BOUNCE_MIN_ILLUMINANCE) return vec3(0.0);
    vec3 reflectance = vec3(0.0);
    for (int i = 0; i < 6; i++) {
        ivec3 n = cell;
        n[i >> 1] += (i & 1) == 0 ? 1 : -1;
        if (!isInVoxelVolume(n)) continue;
        uint data = imageLoad(voxelBlockImg, n).r;
        // 光を受けるのは隣のセルの自分を向く面 (下の隣なら上面)
        vec3 faceNormal = vec3(0.0);
        faceNormal[i >> 1] = (i & 1) == 0 ? -1.0 : 1.0;
        if (isVoxelOpaque(unpackVoxelBlockId(data))) reflectance += wallBounceReflectance(data, faceNormal);
    }
    return reflectance * self;
}

/*
 * 光源の総数が GLOBAL_LIGHTS_MAX を超える時の間引き (LIGHT_CULL_MODE 1/2)
 * 到着順で溢れた分を捨てると、毎フレーム違う光源が消えてちらつく。代わりにカメラからの距離で遠い光源から外す
 * 距離は 1 = 光源まで, 2 = 光源の届く球の縁まで (明るく遠くまで届く光源ほど残る)
 * 間引く距離 (deferred_a が前フレームの分布から決め、ゆっくり動かす) の手前で滑らかに弱める。幅は間引く距離の LIGHT_CULL_FADE_FRACTION
 * (最低 LIGHT_CULL_FADE ブロック)。窓の外まで光源を持つと間引く距離は 100 ブロックを超え、8 ブロックの固定の幅では遠くの街の中に急な境目ができる
 */
float lightCullDistance(vec3 voxelPos, float range) {
    float d = distance(voxelPos, playerToVoxel(vec3(0.0)));
#if LIGHT_CULL_MODE == 1
    return d;
#else
    return max(d - range, 0.0);
#endif
}

void registerLight(vec3 voxelPos, float range, vec3 emission, float power, float size, bool isBlock, int reflectionLight, vec4 reflectionColor) {
#if LIGHT_CULL_MODE != 0
    float cullDist = lightCullDistance(voxelPos, range);
    int bucket = min(int(cullDist / LIGHT_CULL_WIDTH), LIGHT_CULL_BUCKETS - 1);
    atomicAdd(globalLights.cullHist[bucket], 1u);
    float cutoff = globalLights.cullDistance;
    // 0 (起動直後) と LIGHT_CULL_NONE は間引かない
    if (cutoff > 0.0 && cutoff < LIGHT_CULL_NONE) {
        if (cullDist >= cutoff) {
            atomicAdd(globalLights.culled, 1u);
            return;
        }
        float fade = 1.0 - smoothstep(cutoff - lightCullFadeWidth(cutoff), cutoff, cullDist);
        emission *= fade;
        power *= fade;
    }
#endif
    uint slot = atomicAdd(globalLights.count, 1u);
    if (slot >= uint(GLOBAL_LIGHTS_MAX)) {
        atomicAdd(globalLights.overflow, 1u);
        return;
    }
    if (isBlock) atomicAdd(globalLights.blockCount, 1u);
    else atomicAdd(globalLights.entityCount, 1u);
    globalLights.lights[slot].posRadius = vec4(voxelPos, range);
    globalLights.lights[slot].colorSize = vec4(emission, size);
    globalLights.lightPower[slot] = power;
#if (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2) && defined ENTITY_LIGHTS
    if (reflectionLight != LIGHT_NONE && distance(voxelPos, playerToVoxel(vec3(0.0))) < REFLECT_LIGHT_RECEIVER_RANGE + REFLECT_LIGHT_RANGE) {
        uint imageSlot = atomicAdd(frameData.entityReflectionCount, 1u);
        // 形を登録できた光源だけ旧ローブを外す
        if (imageSlot < uint(ENTITY_REFLECTION_MAX)) {
            frameData.entityReflection[imageSlot] = vec4(voxelPos, float(reflectionLight));
            frameData.entityReflectionColor[imageSlot] = reflectionColor;
            atomicOr(frameData.entityReflectionBits[slot >> 5u], 1u << (slot & 31u));
        }
    }
#endif
}

int cellRank(ivec3 c) { return c.x + c.y * VOXEL_SIZE.x + c.z * VOXEL_SIZE.x * VOXEL_SIZE.y; }

// 同じ光源インデックスの近傍セルにより上位のものがあれば、このセルは代表ではない
bool isEntityLightRepresentative(ivec3 cell, uint key) {
    uint index = key & 255u;
    int rank = cellRank(cell);
    for (int z = -ENTITY_REP_RADIUS; z <= ENTITY_REP_RADIUS; z++)
    for (int y = -ENTITY_REP_RADIUS; y <= ENTITY_REP_RADIUS; y++)
    for (int x = -ENTITY_REP_RADIUS; x <= ENTITY_REP_RADIUS; x++) {
        ivec3 n = cell + ivec3(x, y, z);
        if ((x == 0 && y == 0 && z == 0) || !isInVoxelVolume(n)) continue;
        uint k = imageLoad(voxelEmitImg, n).r;
        if ((k & 255u) != index) continue;
        if (k > key || (k == key && cellRank(n) > rank)) return false;
    }
    return true;
}

/*
 * 向きのある光源 (点灯したかまど・ジャック・オ・ランタン) は、火の光が出る前面 (炉の口・顔) 以外の面をふさぐ
 * 光源のセルから 6 方向へ一様に広げると、光源自身の横・上・裏の面と裏の床まで口の前と同じに照らされ、ブロック全体が光って見えた
 * 面の番号は floodfill の隣の順 (0 +x 1 -x 2 +y 3 -y 4 +z 5 -z)。前面は水平なので x か z
 * ふさぐのは隣から見た光源の面だけでよい。光源のセル自身は LT_OCC で不透明なので受け取らない。LT_OCC でない向きのある光源を足すと、
 * 自分のセルが前面から受け取った光を横へ渡して漏れる。確かめ方: 1 つだけ置いた光源の横・上の面を FLOODFILL_STRENGTH=0 の時と比べる (ほぼ同じなら漏れていない)
 * 前面のセルが不透明 (壁に向けて置いた) なら floodfill はまったく出ない。口以外から光を出さないので、それが正しい
 */
const uint LIGHT_COVERED_VERTICAL_FACES = (1u << 2u) | (1u << 3u);

uint lightCoveredFaces(int voxelId, bool vertical) {
    int light = getBlockLightIndex(voxelId);
    // ランタンの蓋・台座の方向の隣へは発光を直接渡さない。側面に出た光は通常の伝搬で上下に回り込む
    if (vertical && uint(light - LIGHT_LANTERN) <= uint(LIGHT_COPPER_LANTERN - LIGHT_LANTERN)) return LIGHT_COVERED_VERTICAL_FACES;
    if (!isFacingLight(light)) return 0u;
    vec3 front = facingDirection(blockLightFacing(voxelId));
    uint face = (front.x != 0.0 ? 0u : 4u) + (front.x + front.z > 0.0 ? 0u : 1u);
    return 63u & ~(1u << face);
}

// 塊に属するセルの頂点位置の平均 (蓄積表に無いセルはセル中心で代用)
vec3 entityLightCentroid(ivec3 cell, uint key) {
    uint index = key & 255u;
    vec3 sum = vec3(0.0);
    float total = 0.0;
    for (int z = -ENTITY_GATHER_RADIUS; z <= ENTITY_GATHER_RADIUS; z++)
    for (int y = -ENTITY_GATHER_RADIUS; y <= ENTITY_GATHER_RADIUS; y++)
    for (int x = -ENTITY_GATHER_RADIUS; x <= ENTITY_GATHER_RADIUS; x++) {
        ivec3 n = cell + ivec3(x, y, z);
        if (!isInVoxelVolume(n)) continue;
        if ((imageLoad(voxelEmitImg, n).r & 255u) != index) continue;
        float count;
        vec3 localSum;
        if (entityAccFind(n, count, localSum)) {
            sum += vec3(n) * count + localSum;
            total += count;
        } else {
            sum += vec3(n) + 0.5;
            total += 1.0;
        }
    }
    return total > 0.0 ? sum / total : vec3(cell) + 0.5;
}

#if VOXEL_RAY_LOD_MODE == 2 || defined GI_SKY_RAY_COARSE
/*
 * 8³ の作業グループで、細かい窓のセルから粗いセルの「遮るブロックがある」を作る (lib/light/voxel_lod.glsl)
 * 共有メモリで束ねてから粗いセルごとに 1 回だけ書く。影パスの頂点ごとに atomic で書くと極限で 2〜5 ms 重かった
 * 作業グループはワールドの 8 の倍数にそろえた格子 (細かい窓の座標 + voxelLodAlign) で、LOD の段 1〜3 はその中にそろう
 * そろえた格子は窓から最大 7 ブロックはみ出すので、dispatch は各軸 1 グループ多い。窓の外のセルは遮らないとして束ね、印の texel が窓の外なら書かない
 * GI_SKY_RAY_COARSE だけの時は、空のレイが読む段 2 だけを作る
 */
#if VOXEL_RAY_LOD_MODE == 2
shared uint lodMask1[64];
shared uint lodMask3;
#endif
shared uint lodMask2[8];

void buildVoxelCoarse(ivec3 aligned) {
    uint lid = gl_LocalInvocationIndex;
    ivec3 local = ivec3(gl_LocalInvocationID);
    ivec3 cell = aligned - voxelLodAlign();
    bool inside = isInVoxelVolume(cell);
    #if VOXEL_RAY_LOD_MODE == 2
    if (lid < 64u) lodMask1[lid] = 0u;
    if (lid == 0u) lodMask3 = 0u;
    #endif
    if (lid < 8u) lodMask2[lid] = 0u;
    barrier();
    if (inside && isVoxelLodOccluder(unpackVoxelBlockId(imageLoad(voxelBlockImg, cell).r))) {
        #if VOXEL_RAY_LOD_MODE == 2
        ivec3 l1 = local >> 1;
        atomicOr(lodMask1[l1.x + l1.y * 4 + l1.z * 16], voxelLodChildBit(local & 1));
        atomicOr(lodMask3, voxelLodChildBit((local >> 2) & 1));
        #endif
        ivec3 l2 = local >> 2;
        atomicOr(lodMask2[l2.x + l2.y * 2 + l2.z * 4], voxelLodChildBit((local >> 1) & 1));
    }
    barrier();
    // 印は揃えたセルの texel の上位 16 bit (下位はエンティティの占有。影パスの後なので書く者はほかにいない)
    if (!inside) return;
    #if VOXEL_RAY_LOD_MODE == 2
    if (all(equal(local & 1, ivec3(0)))) {
        uint m = lodMask1[(local.x >> 1) + (local.y >> 1) * 4 + (local.z >> 1) * 16];
        if (m != 0u) imageAtomicOr(voxelEntityImg, cell, m << VOXEL_LOD_SHIFT);
    }
    #endif
    #if (VOXEL_RAY_LOD_MODE == 2 && VOXEL_RAY_LOD_LEVELS >= 2) || defined GI_SKY_RAY_COARSE
    if (all(equal(local & 3, ivec3(0, 1, 0)))) {
        uint m = lodMask2[(local.x >> 2) + (local.y >> 2) * 2 + (local.z >> 2) * 4];
        if (m != 0u) imageAtomicOr(voxelEntityImg, cell, m << VOXEL_LOD_SHIFT);
    }
    #endif
    #if VOXEL_RAY_LOD_MODE == 2 && VOXEL_RAY_LOD_LEVELS >= 3
    if (local == ivec3(0, 0, 1) && lodMask3 != 0u) imageAtomicOr(voxelEntityImg, cell, lodMask3 << VOXEL_LOD_SHIFT);
    #endif
}
#endif

#ifdef REFLECTOR_LIGHT
// 周り radius ビンの印を組 set に付ける。行 (y, z) ごとに x の範囲の bit をまとめて立てる
void markReflectorRows(ivec3 bin, int radius, int set) {
    int x0 = max(bin.x - radius, 0);
    int x1 = min(bin.x + radius, REFLECTOR_NEAR_GRID.x - 1);
    for (int dz = -radius; dz <= radius; dz++) {
        for (int dy = -radius; dy <= radius; dy++) {
            ivec3 b = ivec3(0, bin.y + dy, bin.z + dz);
            if (b.y < 0 || b.z < 0 || b.y >= REFLECTOR_NEAR_GRID.y || b.z >= REFLECTOR_NEAR_GRID.z) continue;
            int word = set * REFLECTOR_NEAR_SET + reflectorNearWord(b);
            for (int w = 0; w < REFLECTOR_NEAR_ROW_WORDS; w++) {
                int lo = max(x0 - 32 * w, 0);
                int hi = min(x1 - 32 * w, 31);
                if (lo > hi) continue;
                uint bits = (hi - lo == 31 ? 0xFFFFFFFFu : ((1u << uint(hi - lo + 1)) - 1u)) << uint(lo);
                atomicOr(lightBins.reflectorNearBits[word + w], bits);
            }
        }
    }
}

/*
 * 反射体のセルのスレッドが、自分のビンの印 (3 組目) を立てる。立てる前が 0 だった 1 スレッドだけが、
 * 周り REFLECTOR_NEAR_RADIUS ビンに「近くに反射体がある」(1 組目) の印を付ける (lib/light/reflector_near.glsl)
 * 作業グループで反射体の有無をまとめる共有メモリと barrier を使わない (反射体の無いセルは比べるだけ)。ビンは作業グループと同じ窓の格子なので、
 * ワールドにそろえた格子のための各軸 1 グループ多い dispatch も要らない
 */
void markReflectorCell(ivec3 cell, int kind, int id) {
    uint shapeFlag = reflectorFrameShape(kind, id);
    if (shapeFlag != 0u) {
        atomicOr(frameData.reflectorShapeFlags, shapeFlag);
        uint axes = shapeFlag >> REFLECTOR_FRAME_PANEL_SHIFT;
        if ((shapeFlag & (REFLECTOR_FRAME_PLATE_UP | REFLECTOR_FRAME_PLATE_DOWN)) != 0u) axes = 7u;
        if ((shapeFlag & REFLECTOR_FRAME_HAS_BARS) != 0u) axes = 5u;
        for (int axis = 0; axis < 3; axis++) {
            if ((axes & (1u << uint(axis))) != 0u) atomicOr(frameData.reflectorInnerSlices[axis], 1u << uint(cell[axis] & 31));
        }
    }
    ivec3 bin = cell / REFLECTOR_NEAR_BIN;
    int word = reflectorNearWord(bin);
    uint bit = 1u << uint(bin.x & 31);
    if ((atomicOr(lightBins.reflectorNearBits[2 * REFLECTOR_NEAR_SET + word], bit) & bit) == 0u) markReflectorRows(bin, REFLECTOR_NEAR_RADIUS, 0);
#ifdef REFLECTOR_CAUSTIC
    if (reflectorCausticTarget(kind, id)) {
        int ring = int(reflectorCausticSourceDistance(cell));
        if (ring < REFLECTOR_CAUSTIC_RANGE_END) {
            int countSlot = REFLECTOR_CAUSTIC_COUNT;
    #if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
            if (ring >= REFLECTOR_CAUSTIC_RANGE) countSlot = REFLECTOR_CAUSTIC_FAR_COUNT;
    #endif
            atomicAdd(lightBins.causticList[countSlot], 1u);
            uint slot = atomicAdd(lightBins.causticList[REFLECTOR_CAUSTIC_RING_START + ring], 1u);
            if (slot < uint(REFLECTOR_CAUSTIC_CELLS)) {
                uint start = uint(REFLECTOR_CAUSTIC_LIST_START + ring * REFLECTOR_CAUSTIC_CELLS);
                lightBins.causticList[start + slot] = uint(cell.x) | (uint(cell.y) << 10u) | (uint(cell.z) << 20u);
            }
        }
    }
#endif
}
#endif

/*
 * ブロックの光源を光源の一覧に登録し、floodfill の種 (揺らぎなし) を返す
 * cell は細かい窓の座標のセル。窓の外の光源 (inWindow = false、lib/light/far_lights.glsl の表) も同じ式で登録する。溶岩は窓の中だけ
 */
vec3 registerVoxelLight(ivec3 cell, ivec3 worldCell, uint voxelData, bool inWindow) {
    int voxelId = unpackVoxelBlockId(voxelData);
    vec3 emission = vec3(0.0);
    int lightIndex = getBlockLightIndex(voxelId);
    if (lightIndex != LIGHT_NONE) {
        LightDef d = getLightDef(lightIndex);
        float level = resolveLightLevel(d, float(unpackVoxelEmission(voxelData)));
        /*
         * 揺らぎは直接光 (光源リスト) だけに掛け、floodfill の種には掛けない
         * floodfill は 1 フレームに 1 セルずつ広がるので、揺れる種は遅れて波のように伝わり、
         * 直接光の当たらない影の側が光源と位相のずれた明滅になっていた
         */
        emission = lightEmission(d, level);
        vec3 flickered = emission * lightFlicker(d.params.y, uvec3(worldCell + 0x4000));
        float range = lightRange(d, level);
        if ((d.info.x & LIGHT_FLAG_FLUID) != 0u) {
            bool surface = inWindow && unpackVoxelBlockId(imageLoad(voxelBlockImg, cell + ivec3(0, 1, 0)).r) != voxelId;
            bool anchor = ((worldCell.x | worldCell.z) & (FLUID_LIGHT_SPACING - 1)) == 0;
            if (surface && anchor && level > 0.5) {
                registerLight(vec3(cell) + d.shape.xyz, range * FLUID_LIGHT_RANGE_MUL,
                    flickered * (FLUID_LIGHT_EMISSION_MUL * LAVA_DIRECT_GAIN * LAVA_LIGHT), luminance(emission) * (FLUID_LIGHT_EMISSION_MUL * LAVA_DIRECT_GAIN * LAVA_LIGHT), FLUID_LIGHT_SIZE, true, LIGHT_NONE, vec4(0.0));
            }
            emission *= LAVA_FLOOD_GAIN * LAVA_LIGHT;
        } else if (level > 0.5 && (d.info.x & LIGHT_FLAG_FLOOD_ONLY) == 0u) {
            vec3 pos = vec3(cell) + d.shape.xyz;
            float size = d.shape.w;
            // 点灯したかまどは片面の光源 (lib/light/light_select.glsl lightEmissionGate)。ジャック・オ・ランタンは皮から淡く出るので中心のまま
            if (lightIndex == LIGHT_FURNACE) {
                pos += facingDirection(blockLightFacing(voxelId)) * LIGHT_ONE_SIDED_INSET;
                size = -size;
            } else if ((d.info.x & LIGHT_FLAG_KIND_LANTERN) != 0u) {
                if (isHangingLantern(voxelId)) pos.y += LANTERN_HANGING_OFFSET;
                size = -size;
            }
#ifdef LIGHT_TORCH_FLAME
            // 炎から照らし、棒が炎の下を遮る (lightEmissionGate)。壁掛けは傾いた棒の先端の炎
            else if ((d.info.x & LIGHT_FLAG_KIND_TORCH) != 0u) {
                pos = vec3(cell) + torchFlamePosition(voxelId);
                size = -size;
            }
#endif
            float power = luminance(emission);
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
            if (inWindow && hasEmissiveReflectionShape(lightIndex, d.info.x)) power = -power;
#endif
            registerLight(pos, range, flickered, power, size, true, LIGHT_NONE, vec4(0.0));
        }
    }
#ifdef GENERIC_LIGHT
    else if (GENERIC_LIGHT_BRIGHTNESS > 0.0 && isGenericLightVoxel(voxelData)) {
        // ID の無い発光ブロック。発光レベルだけが分かるので、設定の色の点光源として登録する
        float level = float(unpackVoxelEmission(voxelData));
        LightDef d = genericLightDef(level);
        emission = lightEmission(d, level);
        registerLight(vec3(cell) + d.shape.xyz, lightRange(d, level), emission, luminance(emission), d.shape.w, true, LIGHT_NONE, vec4(0.0));
    }
#endif
    return emission;
}

void main() {
    ivec3 cell = ivec3(gl_GlobalInvocationID);
#if VOXEL_RAY_LOD_MODE == 2 || defined GI_SKY_RAY_COARSE
    // barrier があるので、体積の外で戻る前に全スレッドで呼ぶ。印の格子はワールドにそろえるので、スレッドの受け持つセルは floodfill のセルと違う
    buildVoxelCoarse(cell);
#endif
    if (!isInVoxelVolume(cell)) return;
    ivec3 worldCell = getCameraBlock() - VOXEL_HALF + cell;

#if VOXEL_FAR_RANGE > 0
    // 窓の外の光源の表の枠ごとに 1 スレッド (影パスが入れた光源のブロック)
    int tableSlot = cellRank(cell);
    if (tableSlot < FAR_LIGHT_TABLE_SIZE) {
        uint key = lightBins.binLights[FAR_LIGHT_TABLE_BASE + 2 * tableSlot];
        if (key != 0u) {
            ivec3 rel = farLightKeyRel(key);
            registerVoxelLight(rel + VOXEL_HALF, getCameraBlock() + rel, lightBins.binLights[FAR_LIGHT_TABLE_BASE + 2 * tableSlot + 1], false);
    #if DEBUG_VIEW == 14
            atomicAdd(globalLights.farTableFill, 1u);
    #endif
        }
    }
#endif

    // packed は NVIDIA の GLSL で予約語なので変数名に使わない
    uint voxelData = imageLoad(voxelBlockImg, cell).r;
    int voxelId = unpackVoxelBlockId(voxelData);
#ifdef REFLECTOR_LIGHT
    int reflector = reflectorKind(voxelId);
    if (reflector != REFLECTOR_KIND_NONE) markReflectorCell(cell, reflector, voxelId);
#endif
#ifdef WATER_REFLECT
    // 光源のビンはここでは未完成なので、水面がある 8³ グループだけを後の選別へ渡す
    if (voxelHasWaterSurface(voxelData, voxelId)) {
        float distance = reflectorCausticSourceDistance(cell);
    #if defined WATER_REFLECT_SUN || defined WATER_REFLECT_LAMPS
        bool candidate = WATER_REFLECT_LIGHT_STRENGTH > 0.0 && distance < float(WATER_REFLECT_RANGE_END);
    #else
        bool candidate = false;
    #endif
    #ifdef WATER_TRANSMIT_LAMPS
        candidate = candidate || distance < float(WATER_REFLECT_RANGE);
    #endif
        if (candidate && waterReflectSurface(cell, voxelData)) {
            ivec3 group = cell / WATER_REFLECT_GROUP_SIDE;
            int rank = group.x + WATER_REFLECT_GROUP_GRID.x * (group.y + WATER_REFLECT_GROUP_GRID.y * group.z);
            atomicOr(lightBins.waterReflectList[WATER_REFLECT_MASK_START + (rank >> 5)], 1u << uint(rank & 31));
        }
    }
#endif
#ifdef GLASS_CAUSTIC
    if (glassCausticTarget(voxelId)) {
        int ring = int(reflectorCausticSourceDistance(cell));
        if (ring < GLASS_CAUSTIC_RANGE) {
            atomicAdd(lightBins.causticList[GLASS_CAUSTIC_COUNT], 1u);
            uint slot = atomicAdd(lightBins.causticList[GLASS_CAUSTIC_RING_START + ring], 1u);
            if (slot < uint(GLASS_CAUSTIC_CELLS)) {
                lightBins.causticList[uint(GLASS_CAUSTIC_LIST_START + ring * GLASS_CAUSTIC_CELLS) + slot] =
                    uint(cell.x) | (uint(cell.y) << 10u) | (uint(cell.z) << 20u);
            }
        }
    }
#endif
    int lightIndex = getBlockLightIndex(voxelId);
    vec3 emission = registerVoxelLight(cell, worldCell, voxelData, true);

    // エンティティ光源 (地形に同じ光源がある時は二重に数えない)
    uint emitKey = imageLoad(voxelEmitImg, cell).r;
    if (emitKey != 0u && lightIndex == LIGHT_NONE && isEntityLightRepresentative(cell, emitKey)) {
        int entityLight = int(emitKey & 255u);
        LightDef d = getLightDef(entityLight);
        float level = float((emitKey >> 8u) & 15u);
        vec3 e = lightEmission(d, level);
        // floodfill だけの光源 (電気の渦) は直接光の影のレイを足さない
        if ((d.info.x & LIGHT_FLAG_FLOOD_ONLY) == 0u) {
            int reflectionLight = LIGHT_NONE;
            vec4 reflectionColor = vec4(0.0);
        #if (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2) && defined ENTITY_LIGHTS
            if (hasEntityReflectionShape(entityLight, d.info.x)) {
                reflectionLight = entityLight;
                float gain = entityLight < LIGHT_ENTITY_BLAZE ? emissionKindGain(d.info.x) : level / d.params.z;
                reflectionColor = vec4(d.color.rgb, gain);
            }
        #endif
            registerLight(entityLightCentroid(cell, emitKey), lightRange(d, level),
                e * lightFlicker(d.params.y, uvec3(worldCell + 0x8000)), luminance(e), d.shape.w, false, reflectionLight, reflectionColor);
        }
        emission = max(emission, e);
    }

#ifdef GLOWING_ENTITY_LIGHTS
    // 雷は 1 スレッドだけが登録する
    if (cell == ivec3(0) && lightningBoltPosition.w > 0.5) {
        vec3 p = playerToVoxel(lightningBoltPosition.xyz + vec3(0.0, LIGHTNING_HEIGHT, 0.0));
        if (isInVoxelVolume(p)) {
            LightDef d = getLightDef(LIGHT_ENTITY_LIGHTNING);
            registerLight(p, lightRange(d, LIGHT_LEVEL_MAX) * LIGHTNING_RANGE_MUL, lightEmission(d, LIGHT_LEVEL_MAX), luminance(lightEmission(d, LIGHT_LEVEL_MAX)), d.shape.w, false, LIGHT_NONE, vec4(0.0));
        }
    }
#endif

#ifdef FLOODFILL
    vec3 light = vec3(0.0);
#ifdef RAY_GLASS_ANY_MIRROR
    if (!isVoxelOpaque(voxelId) && !isMirrorGlass(voxelId)) {
#else
    if (!isVoxelOpaque(voxelId)) {
#endif
        vec3 nb[6];
        for (int i = 0; i < 6; i++) {
            ivec3 n = cell;
            n[i >> 1] += (i & 1) == 0 ? 1 : -1;
            nb[i] = loadPreviousFlood(n);
            light += nb[i];
        }
        /*
         * 形のあるブロックの面がふさいでいる向きからは受け取らない (自分の面か、隣の向かい合う面のどちらか)
         * 部分形状をセルごと通すと、ハーフブロックの床・階段の壁・閉じたドアの板の向こうへ間接光が回り込んでいた
         * 隣の ID を読むのは光が届いているセルだけ (体積の大半は暗い)
         */
        if (maxOf(light) > 0.0) {
            uint selfFaces = getShapeCoveredFaces(voxelId);
            for (int i = 0; i < 6; i++) {
                ivec3 n = cell;
                n[i >> 1] += (i & 1) == 0 ? 1 : -1;
                int nId = isInVoxelVolume(n) ? unpackVoxelBlockId(imageLoad(voxelBlockImg, n).r) : BLOCK_AIR;
                uint nFaces = getShapeCoveredFaces(nId) | lightCoveredFaces(nId, (i >> 1) == 1);
                if ((((selfFaces >> uint(i)) | (nFaces >> uint(i ^ 1))) & 1u) != 0u) light -= nb[i];
            }
        }
        if (FLOOD_BOUNCE_STRENGTH > 0.0) light += floodBounce(cell);
#ifdef RAY_GLASS_COAT_ACTIVE
        bool wet = voxelHasWaterSurface(voxelData, voxelId);
        vec3 through;
        if (isTintBlock(voxelId)) {
            // コートと透過色を一度に読み、広い空気セルではガラスの種類を判定しない
            vec4 tint = getTint(getTintIndex(voxelId));
            through = (wet && voxelId != BLOCK_WATER ? floodCellTransmittance(BLOCK_WATER) : tint.rgb) * glassTintCoatThrough(tint.a);
        } else {
            through = floodCellTransmittance(wet ? BLOCK_WATER : voxelId);
        }
        light *= (FLOOD_DECAY / 6.0) * through;
#else
        light *= (FLOOD_DECAY / 6.0) * floodCellTransmittance(voxelHasWaterSurface(voxelData, voxelId) ? BLOCK_WATER : voxelId);
#endif
    }
    light = max(light, emission);

    vec3 stored = floodToStore(light);
    if (floodWritesA()) imageStore(floodImgA, cell, vec4(stored, 1.0));
    else imageStore(floodImgB, cell, vec4(stored, 1.0));
#endif
}
