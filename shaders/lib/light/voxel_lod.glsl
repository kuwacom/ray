/*
 * ボクセルのレイの距離 LOD (light モジュール, VOXEL_RAY_LOD_MODE)
 * LOD (2) の印は voxelEntityImg の予備の bit 16-23 に置く (メモリと image を増やさない)。下位 16 bit のエンティティの占有とは texel を共有する
 *   段 l (セル 2^l ブロック) の子 8 個 (2^(l-1) ブロック) ごとに「光を遮るブロックがある」の 8 bit。段 1 は 2 揃えのセル、段 2 は 4 揃え + (0,1,0)、
 *   段 3 は 8 揃え + (0,0,1) の texel (同じ texel を 2 つの印が使わないよう、揃えたセルからずらしてある)
 * 粗いセルは「子が 1 つでも遮れば遮る」(保守的)。平均の被覆で遮ると 1 ブロックの壁から光が漏れる
 * 印は deferred の floodfill (program/light/floodfill.csh) が細かい窓から作る。影パスの頂点で書くと、印の atomic だけで極限が 2〜5 ms 重くなった
 * GI_MODE 3 の空のレイの粗い区間 (GI_SKY_RAY_COARSE、lib/light/trace.glsl traceVoxelSkyCoarse) も段 2 の印を読む。その時は LOD でなくても段 2 だけ作る
 * フル (1) は印を使わない (同じ DDA をフラグを外して呼ぶ)。LOD (2) も光源の影はフルと同じで、粗いセルで辿るのはボクセル GI だけ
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

/*
 * 粗いセルの区切りをワールドの格子にそろえるずらし。細かい窓の座標 + これが 8 の倍数の所が、ワールドの 8 の倍数の所 (VOXEL_HALF は 8 の倍数)
 * 窓の座標のまま区切ると、同じワールドの点がカメラが 1 ブロック動くたびに別の粗いセルに入り、粗いセル丸ごとで遮る所が歩くとちらつく
 * 窓の縁で欠けた粗いセルのうち、印の texel が窓の外に出るものは空として扱う (floodfill.csh が書けない)
 */
ivec3 voxelLodAlign() { return getCameraBlock() & 7; }

// 段 l の粗いセル (細かいセルの座標で base) の印の texel
ivec3 voxelLodTexel(ivec3 base, int lvl) {
    return base + (lvl == 2 ? ivec3(0, 1, 0) : (lvl == 3 ? ivec3(0, 0, 1) : ivec3(0)));
}

// 着色点のカメラからの距離 (ブロック)
float voxelRayLodDistance(vec3 voxelPos) { return length(voxelToPlayer(voxelPos)); }

// 段の境目のずらし。dither は [0, 1) の画素ごとの乱数
float voxelRayLodOffset(float dither) { return (dither - 0.5) * float(VOXEL_RAY_LOD_BAND); }

/*
 * 段の境目 (VOXEL_RAY_LOD_NEAR 32 / FAR 64) の理由: 1080p・縦の視野 70 度で 1 ブロックは 32 ブロック先で約 28 画素、64 ブロック先で約 14 画素
 * NEAR はボクセル GI の照り返しが届く距離 (VOXEL_RAY_LOD_GI_DISTANCE) と同じで、エンティティ (幅 0.6 ブロック前後) の影は 32 より先で 10 数画素になり、
 * 光源の届く距離 (最大 20 ブロック) を考えると着色点が 32 より遠い時は光源もカメラから離れている。FAR は形 (フェンスの柱 0.25 ブロック) が約 3.5 画素になる所
 */
// 0 = 近 (main と同じ), 1 = 中, 2 = 遠。光源の影と GI のレイの本数を段ごとに減らし、光源の影は中でエンティティ、遠で形・色付けも省く。LOD の GI は粗いセルで辿る
int voxelRayLodTier(vec3 voxelPos, float dither) {
    float d = voxelRayLodDistance(voxelPos) + voxelRayLodOffset(dither);
    return d >= float(VOXEL_RAY_LOD_FAR) ? 2 : (d >= float(VOXEL_RAY_LOD_NEAR) ? 1 : 0);
}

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
#endif

#if VOXEL_RAY_LOD_MODE == 2 || defined GI_SKY_RAY_COARSE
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
#endif

#if VOXEL_RAY_LOD_MODE == 2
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
    // q はワールドにそろえた座標 (細かい窓の座標 + align) の粗いセル
    ivec3 align = voxelLodAlign();
    vec3 oa = o + vec3(align);
    ignoreA += align;
    ignoreB += align;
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
            q = ivec3(floor((p + vec3(align)) / s));
            tMax = ((vec3(q) + stepPos) * s - oa) * rdInv;
        }
        // 細かい窓の座標のセルの角。窓を出たら -1、縁で欠けたセルは印の texel が窓の中にある時だけ読む
        ivec3 base = (q << lvl) - align;
        if (any(lessThanEqual(base + (1 << lvl), ivec3(0))) || any(greaterThanEqual(base, VOXEL_SIZE))) return -1.0;
        float tNext = min(minOf(tMax), tEnd);
        ivec3 lodTexel = voxelLodTexel(base, lvl);
        uint mask = isInVoxelVolume(lodTexel) ? (texelFetch(voxelEntitySampler, lodTexel, 0).r >> VOXEL_LOD_SHIFT) & 0xFFu : 0u;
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
