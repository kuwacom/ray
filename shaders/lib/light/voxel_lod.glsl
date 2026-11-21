/*
 * ボクセルのレイの距離 LOD (light モジュール, VOXEL_RAY_LOD_MODE)
 * 印は voxelEntityImg の予備の bit 16-23 に置く (メモリと image を増やさない)。下位 16 bit のエンティティの占有とは texel を共有する
 *   フル (1): 4 揃えのセル + (1,0,0) の texel に、その 4³ の中の 2³ ごとに「空気でないブロックがある」の 8 bit。遠い着色点のボクセル GI の空きの飛ばしだけに使う
 *   LOD (2): 段 l (セル 2^l ブロック) の子 8 個 (2^(l-1) ブロック) ごとに「光を遮るブロックがある」の 8 bit。段 1 は 2 揃えのセル、段 2 は 4 揃え + (0,1,0)、段 3 は 8 揃え + (0,0,1) の texel
 *   (同じ texel を 2 つの印が使わないよう、揃えたセルからずらしてある)
 * 粗いセルは「子が 1 つでも遮れば遮る」(保守的)。平均の被覆で遮ると 1 ブロックの壁から光が漏れる
 * 印は shadow パスの地形の頂点が imageAtomicOr で書く (毎フレームクリアされる voxelEntityImg と一緒に消える)
 */
#ifndef LIGHT_VOXEL_LOD_GLSL
#define LIGHT_VOXEL_LOD_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/light/voxel.glsl"

const uint VOXEL_LOD_SHIFT = 16u;
const ivec3 VOXEL_LOD_SKIP_TEXEL = ivec3(1, 0, 0);
// 両端をこのセル数 (最も粗いセルの大きさの倍数) だけ段 1 で辿る。粗いセルだと着色点の床や光源の付いた壁で自分を遮る
const float VOXEL_LOD_END_CELLS = 1.5;
// 段を切り替える時にセルを決める点を、境目からレイの先へずらす量 (ブロック)
const float VOXEL_LOD_EPS = 1e-3;

#ifdef VOXEL_RAY_STEP_DEBUG
// 光源の影のレイが辿ったセルの数 (DEBUG_VIEW 12 で deferred1 が書く)
int voxelRayStepCount = 0;
#endif

// 2x2x2 の子 c (各成分 0 か 1) の bit (下位 8 bit の並び)
uint voxelLodChildBit(ivec3 c) { return 1u << uint(c.x + c.y * 2 + c.z * 4); }

// LOD の粗いセルで遮るブロック。形のあるブロックのうち階段・閉じた扉は箱として遮り、ハーフブロックなどは素通り。葉は遮る (細かいレイは 0.5 ずつ通す)
bool isVoxelLodOccluder(int voxelId) {
    return isVoxelOpaque(voxelId) || voxelId == BLOCK_LEAVES || isShapeOccluderWithoutTrace(voxelId);
}

// 段 l の粗いセル (細かいセルの座標で base) の印の texel
ivec3 voxelLodTexel(ivec3 base, int lvl) {
    return base + (lvl == 2 ? ivec3(0, 1, 0) : (lvl == 3 ? ivec3(0, 0, 1) : ivec3(0)));
}

/*
 * 地形の頂点から印を書く (shadow_terrain.vsh)。呼ぶ側は四角形の 1 頂点だけで呼ぶ (同じ値の atomic を 4 回出さない)
 * 呼ぶプログラムは IMG_VOXEL_ENTITY を定義する
 */
#ifdef IMG_VOXEL_ENTITY
void voxelizeTerrainLod(vec3 playerPos, vec3 midOffset, int blockId) {
#if VOXEL_RAY_LOD_MODE > 0
    ivec3 cell = ivec3(floor(playerToVoxel(playerPos + midOffset)));
    if (!isInVoxelVolume(cell)) return;
    int voxelId = blockIdToVoxelId(blockId);
    #if VOXEL_RAY_LOD_MODE == 1
    if (voxelId == BLOCK_AIR) return;
    imageAtomicOr(voxelEntityImg, ((cell >> 2) << 2) + VOXEL_LOD_SKIP_TEXEL, voxelLodChildBit((cell >> 1) & 1) << VOXEL_LOD_SHIFT);
    #else
    if (!isVoxelLodOccluder(voxelId)) return;
    for (int l = 1; l <= VOXEL_RAY_LOD_LEVELS; l++) {
        imageAtomicOr(voxelEntityImg, voxelLodTexel((cell >> l) << l, l), voxelLodChildBit((cell >> (l - 1)) & 1) << VOXEL_LOD_SHIFT);
    }
    #endif
#endif
}
#endif

// 着色点のカメラからの距離 (ブロック)
float voxelRayLodDistance(vec3 voxelPos) { return length(voxelToPlayer(voxelPos)); }

// 段の境目のずらし。dither は [0, 1) の画素ごとの乱数
float voxelRayLodOffset(float dither) { return (dither - 0.5) * float(VOXEL_RAY_LOD_BAND); }

// フル: 0 = 近 (main と同じ), 1 = 中 (エンティティを省く), 2 = 遠 (形と色付けも省く)
int voxelRayLodTier(vec3 voxelPos, float dither) {
    float d = voxelRayLodDistance(voxelPos) + voxelRayLodOffset(dither);
    return d >= float(VOXEL_RAY_LOD_FAR) ? 2 : (d >= float(VOXEL_RAY_LOD_NEAR) ? 1 : 0);
}

#if VOXEL_RAY_LOD_MODE == 1
// cell を含む 2³ に空気でないブロックが無いか。block4 / mask4 は直前に読んだ 4³ (同じ 4³ の中では読み直さない)
bool isVoxelLodEmpty(ivec3 cell, inout ivec3 block4, inout uint mask4) {
    ivec3 b = cell >> 2;
    if (b != block4) {
        block4 = b;
        mask4 = texelFetch(voxelEntitySampler, (b << 2) + VOXEL_LOD_SKIP_TEXEL, 0).r >> VOXEL_LOD_SHIFT;
    }
    return (mask4 & voxelLodChildBit((cell >> 1) & 1)) == 0u;
}

/*
 * 空の 2³ を飛ばす: DDA を 2³ の出口の面に接するセル (2³ の中) に置き直す。次の 1 歩で出口の面から 2³ の外へ出る
 * tMax は o からの距離 (traceVisibility / traceVoxelRay と同じ)
 * 出口の手前の点からセルを決めると、角の近くで 2³ の中の別のセルに入り、次の 1 歩が 2³ の中に戻って同じ飛ばしを繰り返した
 * (歩数の上限まで回って「見通せる」になり光が漏れる)。出口の軸はセルを面に接する側に決め、ほかの軸の境目は出口より後ろにする
 */
void voxelLodSkipBlock(vec3 o, vec3 dir, vec3 rdInv, ivec3 stepDir, inout ivec3 cell, inout vec3 tMax) {
    vec3 stepPos = vec3(greaterThan(stepDir, ivec3(0)));
    ivec3 lo = (cell >> 1) << 1;
    vec3 tFace = (vec3(lo) + 2.0 * stepPos - o) * rdInv;
    float tExit = minOf(tFace);
    ivec3 c = clamp(ivec3(floor(o + dir * tExit)), lo, lo + 1);
    int axis = tFace.x == tExit ? 0 : (tFace.y == tExit ? 1 : 2);
    c[axis] = stepDir[axis] > 0 ? lo[axis] + 1 : lo[axis];
    tMax = max((vec3(c) + stepPos - o) * rdInv, vec3(tExit + VOXEL_LOD_EPS * 1e-2));
    tMax[axis] = tExit;
    cell = c;
}
#endif

#if VOXEL_RAY_LOD_MODE == 2
// 点のカメラからの距離で選ぶセルの段 (1〜VOXEL_RAY_LOD_LEVELS)。FAR から 2 倍ごとに 1 段
int voxelLodLevelAt(float dist) {
    int l = 1;
    float d = float(VOXEL_RAY_LOD_FAR);
    for (int k = 2; k <= VOXEL_RAY_LOD_LEVELS; k++) {
        if (dist >= d) l = k;
        d *= 2.0;
    }
    return l;
}

/*
 * 粗いセルの中の 2x2x2 の子をレイ区間 [t0, t1] で辿り、遮る子に入る t を返す (-1 = 当たらない)
 * ro はセルを単位立方体にした原点、t もセルの大きさで割った値。entryN はセルに入った面の法線
 */
float traceVoxelLodChildren(uint mask, vec3 ro, vec3 dir, vec3 rdInv, ivec3 stepDir, float t0, float t1, vec3 entryN, out vec3 hitN) {
    hitN = entryN;
    vec3 p = ro + dir * (t0 + 1e-4);
    ivec3 c = clamp(ivec3(floor(p * 2.0)), ivec3(0), ivec3(1));
    vec3 tiny = vec3(lessThan(abs(dir), vec3(1e-6)));
    float t = t0;
    // 1 セル内の子の境界は各軸 1 枚なので最大 4 個を通る
    for (int k = 0; k < 4; k++) {
        if ((mask & voxelLodChildBit(c)) != 0u) return t;
        vec3 tb = mix(((vec3(c) + vec3(greaterThan(stepDir, ivec3(0)))) * 0.5 - ro) * rdInv, vec3(1e9), tiny);
        float tn = minOf(tb);
        if (tn >= t1) return -1.0;
        if (tb.x == tn) { c.x += stepDir.x; hitN = vec3(-float(stepDir.x), 0.0, 0.0); }
        else if (tb.y == tn) { c.y += stepDir.y; hitN = vec3(0.0, -float(stepDir.y), 0.0); }
        else { c.z += stepDir.z; hitN = vec3(0.0, 0.0, -float(stepDir.z)); }
        if (any(lessThan(c, ivec3(0))) || any(greaterThan(c, ivec3(1)))) return -1.0;
        t = tn;
    }
    return -1.0;
}

/*
 * 粗いセルの DDA。区間 [tStart, tEnd] で最初に遮る子の t を返す (-1 = 当たらない、体積の外へ出た、歩数の上限)
 * セルの段は点のカメラからの距離 (+ lodOffset) で選び、t < fineStart と t > fineEnd は段 1 にする
 * 段 1 では ignoreA / ignoreB の細かいセルを判定しない (光源と着色点のセル。細かいトレースと同じ)
 * 段の切り替えはセルの境目でだけ起きる (t は常にセルの出口) ので、辿った区間を重ねも抜かしもしない
 */
float traceVoxelLod(vec3 o, vec3 dir, float tStart, float tEnd, float lodOffset, float fineStart, float fineEnd,
                    ivec3 ignoreA, ivec3 ignoreB, int maxSteps, out vec3 hitNormal) {
    hitNormal = vec3(0.0);
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 rdInv = vec3(stepDir) * tDelta;
    vec3 stepPos = vec3(greaterThan(stepDir, ivec3(0)));
    vec3 cam = playerToVoxel(vec3(0.0));
    int lvl = 0;
    float s = 1.0;
    ivec3 q = ivec3(0);
    vec3 tMax = vec3(0.0);
    vec3 n = vec3(0.0);
    float t = tStart;
    for (int i = 0; i < maxSteps && t < tEnd; i++) {
#ifdef VOXEL_RAY_STEP_DEBUG
        voxelRayStepCount++;
#endif
        vec3 p = o + dir * (t + VOXEL_LOD_EPS);
        int want = (t < fineStart || t > fineEnd) ? 1 : voxelLodLevelAt(length(p - cam) + lodOffset);
        if (want != lvl) {
            lvl = want;
            s = float(1 << lvl);
            q = ivec3(floor(p / s));
            tMax = ((vec3(q) + stepPos) * s - o) * rdInv;
        }
        ivec3 base = q << lvl;
        if (any(lessThan(base, ivec3(0))) || any(greaterThanEqual(base, VOXEL_SIZE))) return -1.0;
        float tNext = min(minOf(tMax), tEnd);
        uint mask = (texelFetch(voxelEntitySampler, voxelLodTexel(base, lvl), 0).r >> VOXEL_LOD_SHIFT) & 0xFFu;
        if (lvl == 1) {
            if ((ignoreA >> 1) == q) mask &= ~voxelLodChildBit(ignoreA & 1);
            if ((ignoreB >> 1) == q) mask &= ~voxelLodChildBit(ignoreB & 1);
        }
        if (mask != 0u) {
            vec3 hn;
            float th = traceVoxelLodChildren(mask, (o - vec3(base)) / s, dir, rdInv, stepDir, t / s, tNext / s, n, hn);
            if (th >= 0.0) {
                hitNormal = hn;
                return th * s;
            }
        }
        if (tMax.x <= tMax.y && tMax.x <= tMax.z) { q.x += stepDir.x; tMax.x += tDelta.x * s; n = vec3(-float(stepDir.x), 0.0, 0.0); }
        else if (tMax.y <= tMax.z) { q.y += stepDir.y; tMax.y += tDelta.y * s; n = vec3(0.0, -float(stepDir.y), 0.0); }
        else { q.z += stepDir.z; tMax.z += tDelta.z * s; n = vec3(0.0, 0.0, -float(stepDir.z)); }
        t = tNext;
    }
    return -1.0;
}

// 光源の影の粗いトレース (1 = 見える, 0 = 遮られた)。形・色付け・エンティティは見ない
vec3 traceVisibilityLod(vec3 fromVoxel, vec3 toVoxel, float lodOffset, int maxSteps) {
    vec3 delta = toVoxel - fromVoxel;
    float len = length(delta);
    if (len < 1e-4) return vec3(1.0);
    float ends = VOXEL_LOD_END_CELLS * float(1 << VOXEL_RAY_LOD_LEVELS);
    vec3 n;
    float t = traceVoxelLod(fromVoxel, delta / len, 0.0, len, lodOffset, ends, len - ends,
                            ivec3(floor(fromVoxel)), ivec3(floor(toVoxel)), maxSteps, n);
    return t < 0.0 ? vec3(1.0) : vec3(0.0);
}

// 粗いセルの当たりのブロック ID。面の裏の細かいセルを最も粗いセルの幅まで辿る (粗いセルの面の直後は空気のことがある)
int fetchVoxelLodHitBlock(vec3 hitVoxel, vec3 hitNormal) {
    ivec3 cell = ivec3(floor(hitVoxel - hitNormal * 0.5));
    ivec3 back = -ivec3(hitNormal);
    for (int k = 0; k < (1 << VOXEL_RAY_LOD_LEVELS); k++) {
        if (!isInVoxelVolume(cell)) break;
        int id = fetchVoxelBlockId(cell);
        if (isVoxelLodOccluder(id)) return id;
        cell += back;
    }
    // 見つからなければ未登録の固体として照らす
    return 1;
}
#endif

#endif
