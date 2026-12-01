/*
 * deferred_b (compute): 空のレイの先を受ける列の高さ場 (lib/light/sky_height.glsl) を毎フレーム作る
 * 1 作業グループ = 16x16 列 (窓の外のボクセルの texel の 4x4 列)
 *   窓の外: texel の列を全スレッドで分けて 1 回ずつ読み、立っている bit の一番上を列ごとに共有メモリへ atomicMax
 *   細かい窓の中の列: 自分の列を上から辿る (窓の外の分が窓の上の端より高ければ辿らない)。窓の外のボクセルは窓の中を持たないため
 *   段 1〜4: 共有メモリの中で 2x2 の最大を取って書く
 * light モジュール (lib/light)
 */
// このプログラムで書く SSBO (lib/buffers。ほかのプログラムでは readonly)
#define SSBO_LIGHT_BINS_WRITE
//@include "/lib/common/common.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/light/voxel_lod.glsl"
//@include "/lib/light/voxel_far.glsl"
//@include "/lib/light/sky_height.glsl"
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
#include "/lib/buffers/light_bins.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/sky_height.glsl"
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
// Iris はリテラルしか読めないので VOXEL_FAR_RANGE ごとに書く (2 x VOXEL_FAR_RANGE / 16)
#if !defined GI_SKY_HEIGHT
    const ivec3 workGroups = ivec3(1, 1, 1);
#elif VOXEL_FAR_RANGE == 128
    const ivec3 workGroups = ivec3(16, 16, 1);
#elif VOXEL_FAR_RANGE == 192
    const ivec3 workGroups = ivec3(24, 24, 1);
#elif VOXEL_FAR_RANGE == 256
    const ivec3 workGroups = ivec3(32, 32, 1);
#elif VOXEL_FAR_RANGE == 384
    const ivec3 workGroups = ivec3(48, 48, 1);
#else
    const ivec3 workGroups = ivec3(64, 64, 1);
#endif

#ifdef GI_SKY_HEIGHT
// 段 0 の 16x16 列。段 1 からは同じ配列を詰めて上書きする (段 l は 1 辺 16 >> l)
shared uint tileHeight[SKY_HEIGHT_TILE * SKY_HEIGHT_TILE];

void writeSkyHeight(int l, ivec2 c, uint v, uint next) {
    int idx = skyHeightIndex(l, c);
    if (l == SKY_HEIGHT_TOP) lightBins.binLights[skyHeightLevelBase(l) + idx] = v;
    else lightBins.binLights[skyHeightLevelBase(l) + (idx >> 1)] = v | (next << 16u);
}

void main() {
    ivec2 j = ivec2(gl_GlobalInvocationID.xy);
    ivec2 local = ivec2(gl_LocalInvocationID.xy);
    int lid = int(gl_LocalInvocationIndex);
    ivec2 group = ivec2(gl_WorkGroupID.xy);
    tileHeight[lid] = 0u;
    barrier();

    // 窓の外。texel の bit は (x & 3) | ((y & 1) << 2) | ((z & 3) << 3) (lib/light/voxel_far.glsl voxelFarBit)
    int texRows = (voxelFarHeight() + 1) >> 1;
    for (int k = lid; k < 16 * texRows; k += SKY_HEIGHT_TILE * SKY_HEIGHT_TILE) {
        ivec2 txz = ivec2(k & 3, (k >> 2) & 3);
        int ty = k >> 4;
        uint m = texelFetch(voxelFarSampler, ivec3(group.x * 4 + txz.x, ty, group.y * 4 + txz.y), 0).r;
        if (m == 0u) continue;
        for (int b = 0; b < 16; b++) {
            uint lo = 1u << uint((b & 3) | ((b >> 2) << 3));
            uint h = (m & (lo << 4u)) != 0u ? uint(2 * ty + 2) : ((m & lo) != 0u ? uint(2 * ty + 1) : 0u);
            if (h != 0u) atomicMax(tileHeight[(txz.x * 4 + (b & 3)) + (txz.y * 4 + (b >> 2)) * SKY_HEIGHT_TILE], h);
        }
    }
    barrier();

    // 細かい窓の中の列。巻き戻す前の窓の外のセルから細かい窓の座標へ (y は高さ 0 の所の窓の y)
    ivec3 align = voxelFarAlign();
    ivec2 farXz = j + SKY_HEIGHT_SIZE * ivec2(lessThan(j, align.xz));
    ivec3 cell0 = voxelFarCellToVoxel(ivec3(farXz.x, 0, farXz.y));
    if (cell0.x >= 0 && cell0.x < VOXEL_SIZE.x && cell0.z >= 0 && cell0.z < VOXEL_SIZE.z) {
        int have = int(tileHeight[lid]);
        int iyTop = min(VOXEL_SIZE.y - 1, voxelFarHeight() - 1 + cell0.y);
        for (int iy = iyTop; iy >= 0; iy--) {
            // そのセルの上面の高さ。これ以下は窓の外の分を超えないので辿らない
            int top = iy - cell0.y + 1;
            if (top <= have) break;
            if (isVoxelLodOccluder(fetchVoxelBlockId(ivec3(cell0.x, iy, cell0.z)))) {
                atomicMax(tileHeight[lid], uint(top));
                break;
            }
        }
    }
    barrier();

    if ((local.x & 1) == 0) writeSkyHeight(0, j, tileHeight[lid], tileHeight[lid + 1]);
    for (int l = 1; l <= SKY_HEIGHT_TOP; l++) {
        int n = SKY_HEIGHT_TILE >> l;
        bool inLevel = all(lessThan(local, ivec2(n)));
        uint v = 0u;
        if (inLevel) {
            ivec2 q = local * 2;
            int pn = 2 * n;
            v = max(max(tileHeight[q.x + q.y * pn], tileHeight[q.x + 1 + q.y * pn]),
                    max(tileHeight[q.x + (q.y + 1) * pn], tileHeight[q.x + 1 + (q.y + 1) * pn]));
        }
        barrier();
        if (inLevel) tileHeight[local.x + local.y * n] = v;
        barrier();
        if (inLevel && (l == SKY_HEIGHT_TOP || (local.x & 1) == 0)) {
            uint next = l == SKY_HEIGHT_TOP ? 0u : tileHeight[local.x + 1 + local.y * n];
            writeSkyHeight(l, group * n + local, v, next);
        }
    }
}
#else
void main() {}
#endif
