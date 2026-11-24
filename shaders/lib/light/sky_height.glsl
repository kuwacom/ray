/*
 * 空のレイの先を受ける列の高さ場 (light モジュール, GI_SKY_HEIGHT)
 * 空のレイ (GI_SKY_RAY_DISTANCE まで細かく・粗く辿る) より遠くの山や谷の壁の空の遮りを、窓の外のボクセルの届く範囲まで 2D で辿る
 * 列ごとに一番上の遮るブロックの上面の高さを持ち、その下は全部固体として扱う。張り出しの下と洞窟は暗い側に倒れるが、
 * 使うのは空のレイの長さより先だけで、近くの形は細かいレイが受け持つ
 * 置き場所: SSBO 3 の binLights の窓の外のビンの後ろ (SSBO の番号と image を増やさない)
 *   段 0 = 1 列、段 1〜3 = 2・4・8 列の最大 (16 bit を 2 つで 1 uint)、段 4 = 16 列の最大 (1 uint)
 *   段 1〜4 はレイの歩数を減らす飛ばしにだけ使い、遮りは段 0 で決める
 * 列の番号: 窓の外のボクセルの xz (lib/light/voxel_far.glsl voxelFarCell) を SKY_HEIGHT_SIZE で巻き戻したもの。窓の外の texel と同じく
 *   ワールドの格子にそろう。値 = 上面の y - 下端 (voxelFarBottom)、0 = 遮るものなし (データの無い所も 0)
 * 書き手: deferred_b (program/light/sky_height.csh) が細かい窓と窓の外のボクセルから毎フレーム全部書き直す。読み手: deferred10 (gi_raw.csh)
 */
#ifndef LIGHT_SKY_HEIGHT_GLSL
#define LIGHT_SKY_HEIGHT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/light_bins.glsl"
//@include "/lib/light/voxel_far.glsl"

#ifdef GI_SKY_HEIGHT
const int SKY_HEIGHT_SIZE = VOXEL_FAR_SIZE;  // 段 0 の 1 辺の列数
const int SKY_HEIGHT_TOP = 4;                // 一番粗い段 (16 列)
const int SKY_HEIGHT_TILE = 1 << SKY_HEIGHT_TOP;
const int SKY_HEIGHT_HALF_UINTS = SKY_HEIGHT_SIZE * SKY_HEIGHT_SIZE / 2;
const int SKY_HEIGHT_BASE = LIGHT_BIN_ARRAY_ALLOC;
// 確保の uint 数 (段 0〜3 は 2 列で 1 uint、段 4 は 1 列 1 uint)。shaders.properties の bufferObject.3 は VOXEL_FAR_RANGE 512 の分を足してある
const int SKY_HEIGHT_UINTS = SKY_HEIGHT_SIZE * SKY_HEIGHT_SIZE / 256 * 171;
// 1 本のレイの歩数の上限。届く範囲の端から端 (2 x 512 列) でも段 4 で 64 歩ほど
const int SKY_HEIGHT_MAX_STEPS = 96;
const float SKY_HEIGHT_EPS = 1e-3;

// 段 l の先頭 (binLights の添字)。段 k は (SIZE >> k)^2 / 2 uint なので、和は等比数列 (段 4 の先頭もこの式)
int skyHeightLevelBase(int l) {
    return SKY_HEIGHT_BASE + (4 * SKY_HEIGHT_HALF_UINTS - 4 * (SKY_HEIGHT_HALF_UINTS >> (2 * l))) / 3;
}

// 段 l の列 c (巻き戻し済み、0 <= c < SIZE >> l) の添字。段 0〜3 は 16 bit の何番目か、段 4 は uint の番号
int skyHeightIndex(int l, ivec2 c) { return c.x + c.y * (SKY_HEIGHT_SIZE >> l); }

uint skyHeightAt(int l, ivec2 c) {
    int g = SKY_HEIGHT_SIZE >> l;
    // 範囲の端の 1 列ぶんだけ SIZE を越えるので、巻き戻しは 1 回の引き算で足りる
    c -= g * ivec2(greaterThanEqual(c, ivec2(g)));
    int idx = skyHeightIndex(l, c);
    if (l == SKY_HEIGHT_TOP) return lightBins.binLights[skyHeightLevelBase(l) + idx];
    uint w = lightBins.binLights[skyHeightLevelBase(l) + (idx >> 1)];
    return (idx & 1) == 0 ? (w & 0xFFFFu) : (w >> 16u);
}

#ifndef SSBO_LIGHT_BINS_WRITE
/*
 * 細かい窓の座標の originVoxel から dir の向きの区間 [tStart, 届く範囲の端] で、レイが列の上面より下を通れば true (空が遮られた)
 * 最大値の段で、セルの中のレイの一番低い所がセルの最大より上なら丸ごと飛ばし、下なら 1 段細かくする (当たりは段 0 だけ)
 */
bool traceSkyHeight(vec3 originVoxel, vec3 dir, float tStart) {
    dir = normalize(dir);
    // 窓の外のセルの座標 (xz は巻き戻す前、y は下端から)
    vec3 o = originVoxel + vec3(voxelFarCell(ivec3(0)));
    vec2 d = dir.xz;
    // 届く範囲 (voxel_space.glsl voxelFarDataWeight と同じ半径) の正方形の外とワールドの上下の外は遮るものが無い
    float reach = min(min(float(VOXEL_FAR_RANGE), shadowDistance) - VOXEL_FAR_MARGIN, far - VOXEL_FAR_CHUNK_MARGIN);
    vec2 center = vec2(float(VOXEL_FAR_RANGE)) + vec2(voxelFarAlign().xz);
    bvec2 flat2 = lessThan(abs(d), vec2(1e-6));
    vec2 tBox = mix((center + sign(d) * reach - o.xz) / d, vec2(1e9), flat2);
    float tEnd = minOf(tBox);
    if (abs(dir.y) > 1e-6) tEnd = min(tEnd, ((dir.y > 0.0 ? float(voxelFarHeight()) : 0.0) - o.y) / dir.y);
    float t = tStart;
    if (t >= tEnd) return false;
    int lvl = SKY_HEIGHT_TOP;
    for (int i = 0; i < SKY_HEIGHT_MAX_STEPS; i++) {
        float s = float(1 << lvl);
        vec2 p = o.xz + d * (t + SKY_HEIGHT_EPS);
        // 範囲の外で始まるレイ (届く範囲の縁の着色点) でも配列の外を読まない
        ivec2 c = clamp(ivec2(floor(p / s)), ivec2(0), ivec2(((2 * SKY_HEIGHT_SIZE) >> lvl) - 1));
        vec2 tb = mix(((vec2(c) + vec2(greaterThanEqual(d, vec2(0.0)))) * s - o.xz) / d, vec2(1e9), flat2);
        float tExit = min(minOf(tb), tEnd);
        // セルの中のレイの一番低い所 (上向きは入った所、下向きは出る所)
        float yMin = o.y + dir.y * (dir.y >= 0.0 ? t : tExit);
        if (yMin < float(skyHeightAt(lvl, c))) {
            if (lvl == 0) return true;
            lvl--;
            continue;
        }
        t = tExit;
        if (t >= tEnd) return false;
        lvl = min(lvl + 1, SKY_HEIGHT_TOP);
    }
    return false;
}
#endif
#endif

#endif
