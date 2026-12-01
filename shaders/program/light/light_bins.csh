/*
 * deferred_a (compute): グローバル光源リストをワールド空間のライトビンへ振り分ける
 * 1 スレッド = 1 光源。光源の到達球が重なるビン全部に登録する
 * ここでエンティティ光源の蓄積表の受け付けを締め切る
 *
 * 容量 (LIGHT_BIN_CAPACITY) を超えたビンで残す光源 (LIGHT_CULL_MODE)
 *   0: 到着順。atomicAdd の順 (スレッドの実行順で毎フレーム変わる) で先着の分だけ残すので、溢れたビンの光源が毎フレーム入れ替わってちらつく
 *   1/2: 重要度の降順。各ビンの枠を「atomicMax で大きい方を残し、小さい方を次の枠へ運ぶ」鎖にすると、
 *        到着順に関係なく枠 j に j+1 番目に大きいキーが残る (atomic の挿入ソート)。最後の 1 枠には外れたうち最大のキーが残る
 *        重要度は光源とビンの位置関係だけで決まり、カメラの向きや揺らぎに依らないので、止まった光源の組は毎フレーム同じ
 * スレッド 0 は次フレームの光源の間引き距離 (globalLights.cullDistance) も決める (LIGHT_CULL_MODE 1/2)
 * スレッド 0 は手持ち光源の画素によらない値 (frameData.handLights) も書く (今フレームのボクセルが要り、読むパスはすべてこの後)
 * light モジュール (lib/light)
 */
// このプログラムで書く SSBO (lib/buffers。ほかのプログラムでは readonly)
#define SSBO_FRAME_DATA_WRITE
#define SSBO_GLOBAL_LIGHTS_WRITE
#define SSBO_LIGHT_BINS_WRITE
//@include "/lib/common/common.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/light/far_lights.glsl"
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
#include "/lib/buffers/frame_data.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/common/noise.glsl"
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
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/entity_light.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
// END GENERATED includes

layout(local_size_x = 64) in;
// Iris はリテラルしか読めないので LIGHT_MAX_COUNT ごとに書く (LIGHT_MAX_COUNT / 64)
#if LIGHT_MAX_COUNT == 1024
    const ivec3 workGroups = ivec3(16, 1, 1);
#elif LIGHT_MAX_COUNT == 2048
    const ivec3 workGroups = ivec3(32, 1, 1);
#elif LIGHT_MAX_COUNT == 4096
    const ivec3 workGroups = ivec3(64, 1, 1);
#else
    const ivec3 workGroups = ivec3(128, 1, 1);
#endif

// ビンの登録数を 1 つ足し、足す前の数を返す。窓の外のビン (VOXEL_FAR_RANGE) の数は binLights の中にある
uint binCountAdd(int bin) {
#if VOXEL_FAR_RANGE > 0
    if (bin >= LIGHT_BINS_ALLOC) return atomicAdd(lightBins.binLights[LIGHT_FAR_COUNT_BASE + bin - LIGHT_BINS_ALLOC], 1u);
#endif
    return atomicAdd(lightBins.binCount[bin], 1u);
}

#if LIGHT_CULL_MODE != 0
/*
 * ビンの中の順位でビンの中心からの距離を少しだけ効かせる係数 (1 / (1 + 係数 x 中心までの距離))
 * ビンの中にある光源はビンの箱までの距離が全部 0 で同順位になるので、中心に近い方を残す
 */
const float BIN_CENTER_WEIGHT = 0.1;

// 光源 i がビン (箱 lo..lo+size) の着色点に与えうる寄与の目安
float binImportance(vec3 p, float r, float power, vec3 lo, float size, float boxDist) {
    float centerDist = distance(p, lo + 0.5 * size);
    float centerTerm = 1.0 / (1.0 + BIN_CENTER_WEIGHT * centerDist);
    #if LIGHT_CULL_MODE == 1
    return centerTerm / (1.0 + boxDist);
    #else
    return power * lightFalloff(boxDist, r) * centerTerm;
    #endif
}

void insertBinKey(int bin, uint key) {
    uint base = lightBinBase(bin);
    const uint last = uint(LIGHT_BIN_CAPACITY);
    binCountAdd(bin);
    /*
     * 枠の値は増えるだけで、枠 j の値は枠 j-1 を通ったものなので常に枠 j-1 以下 (降順)
     * 読んだ値がキーより大きい枠は atomicMax しても素通りするだけなので、二分探索で飛ばす (古い値を読んでも飛ばし過ぎない)
     */
    uint lo = 0u;
    uint hi = last;
    while (lo < hi) {
        uint mid = (lo + hi) >> 1u;
        if (lightBins.binLights[base + mid] > key) lo = mid + 1u;
        else hi = mid;
    }
    for (uint j = lo; j <= last && key != 0u; j++) {
        uint old = atomicMax(lightBins.binLights[base + j], key);
        key = min(old, key);
    }
}

/*
 * 次フレームの間引き距離。登録しようとした光源の距離の分布から、総数が上限の LIGHT_CULL_BUDGET 倍に収まる距離を求め、
 * 今の値をそこへ 1 フレームあたり一定の速さで寄せる (急に変えると境界の光源がまとめて消える・現れる)
 * ただし上限を超える距離 (溢れて到着順で捨てられる) には一度も置かない
 */
const float LIGHT_CULL_BUDGET = 0.85;
const float LIGHT_CULL_GROW = 0.5;   // 1 フレームに広げる距離 (ブロック)
const float LIGHT_CULL_SHRINK = 2.0; // 1 フレームに縮める距離 (ブロック)

void updateCullDistance() {
    const float maxDist = float(LIGHT_CULL_BUCKETS) * LIGHT_CULL_WIDTH;
    float soft = LIGHT_CULL_NONE;
    float hard = LIGHT_CULL_NONE;
    float budgetSoft = float(GLOBAL_LIGHTS_MAX) * LIGHT_CULL_BUDGET;
    float budgetHard = float(GLOBAL_LIGHTS_MAX);
    float cum = 0.0;
    for (int b = 0; b < LIGHT_CULL_BUCKETS; b++) {
        float h = float(globalLights.cullHist[b]);
        globalLights.cullHist[b] = 0u;
        if (soft >= LIGHT_CULL_NONE && cum + h > budgetSoft) soft = (float(b) + (budgetSoft - cum) / h) * LIGHT_CULL_WIDTH;
        if (hard >= LIGHT_CULL_NONE && cum + h > budgetHard) hard = (float(b) + (budgetHard - cum) / h) * LIGHT_CULL_WIDTH;
        cum += h;
    }
    float cur = min(globalLights.cullDistance, maxDist);
    // 初回 (0 や NaN) は間引かない状態から始める
    if (!(cur > 0.0)) cur = maxDist;
    cur = cur > soft ? max(soft, cur - LIGHT_CULL_SHRINK) : min(soft, cur + LIGHT_CULL_GROW);
    cur = min(cur, hard);
    globalLights.cullDistance = (soft >= LIGHT_CULL_NONE && cur >= maxDist) ? LIGHT_CULL_NONE : cur;
}
#endif

// 光源 i の届く球がビン (箱 lo..lo+size) に掛かれば登録する
void binInsert(int bin, vec3 lo, float size, vec3 p, float r, float r2, float power, uint i, uint tie) {
    vec3 q = clamp(p, lo, lo + size);
    float d2 = lengthSqr(q - p);
    if (d2 > r2) return;
#if LIGHT_CULL_MODE == 0
    uint slot = binCountAdd(bin);
    if (slot < uint(LIGHT_BIN_CAPACITY)) lightBins.binLights[lightBinBase(bin) + slot] = i;
#else
    insertBinKey(bin, packLightBinKey(binImportance(p, r, power, lo, size, sqrt(d2)), i, tie));
#endif
}

void main() {
    uint i = gl_GlobalInvocationID.x;
    if (i == 0u) {
        frameData.lightStats.z = 1u;
#ifdef HAND_LIGHT
        handLightsStore();
#endif
#if LIGHT_CULL_MODE != 0
        updateCullDistance();
#endif
    }
    if (i >= globalLightCount()) return;

    vec4 posRadius = globalLights.lights[i].posRadius;
    vec3 p = posRadius.xyz;
    float r = posRadius.w;
    if (r <= 0.0) return;

    ivec3 offset = lightBinOffset();
    ivec3 bmin = clamp(ivec3(floor((p + vec3(offset) - r) / float(LIGHT_BIN_SIZE))), ivec3(0), LIGHT_BIN_GRID - 1);
    ivec3 bmax = clamp(ivec3(floor((p + vec3(offset) + r) / float(LIGHT_BIN_SIZE))), ivec3(0), LIGHT_BIN_GRID - 1);
    float r2 = r * r;
#if LIGHT_CULL_MODE != 0
    float power = abs(globalLights.lightPower[i]);
    uint tie = pcg3d(uvec3(ivec3(floor(p)) + getCameraBlock() - VOXEL_HALF + 0x4000)).x;
#else
    float power = 0.0;
    uint tie = 0u;
#endif
    for (int z = bmin.z; z <= bmax.z; z++)
    for (int y = bmin.y; y <= bmax.y; y++)
    for (int x = bmin.x; x <= bmax.x; x++) {
        vec3 lo = vec3(ivec3(x, y, z) * LIGHT_BIN_SIZE - offset);
        binInsert(x + y * LIGHT_BIN_GRID.x + z * LIGHT_BIN_GRID.x * LIGHT_BIN_GRID.y, lo, float(LIGHT_BIN_SIZE), p, r, r2, power, i, tie);
    }
#if VOXEL_FAR_RANGE > 0
    /*
     * 窓の外のビン (段ごと)。着色点が読まないビンには入れない: 段 0 は窓の中にすっぽり入るビン、段 1 以上は 1 つ細かい段が覆う立方体に
     * すっぽり入るビン (lightFarBinLevel がその段を選ばない)
     */
    for (int lvl = 0; lvl < LIGHT_FAR_BIN_LEVELS; lvl++) {
        float size = float(lightFarBinSize(lvl));
        vec3 innerLo = lvl == 0 ? vec3(0.0) : vec3(VOXEL_HALF - lightFarLevelReach(lvl - 1));
        vec3 innerHi = lvl == 0 ? vec3(VOXEL_SIZE) : vec3(VOXEL_HALF + lightFarLevelReach(lvl - 1));
        ivec3 fmin = lightFarBinCoord(ivec3(floor(p - r)) - VOXEL_HALF, lvl);
        ivec3 fmax = lightFarBinCoord(ivec3(floor(p + r)) - VOXEL_HALF, lvl);
        for (int z = fmin.z; z <= fmax.z; z++)
        for (int y = fmin.y; y <= fmax.y; y++)
        for (int x = fmin.x; x <= fmax.x; x++) {
            ivec3 b = ivec3(x, y, z);
            vec3 lo = lightFarBinLow(b, lvl);
            if (all(greaterThanEqual(lo, innerLo)) && all(lessThanEqual(lo + size, innerHi))) continue;
            binInsert(lightFarBinIndex(b, lvl), lo, size, p, r, r2, power, i, tie);
        }
    }
#endif
}
