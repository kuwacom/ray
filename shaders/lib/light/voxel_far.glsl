/*
 * 細かい窓の外のボクセル (light モジュール, VOXEL_FAR_RANGE)
 * 細かい窓 (voxelBlockImg) の外を、カメラ中心の立方体 (上下も同じ、半径 VOXEL_FAR_RANGE) の 1 ブロック 1 bit で持つ
 * bit = 光を遮るブロック (isVoxelLodOccluder: 不透明・葉・階段・閉じた扉)。ハーフブロック・色ガラス・水は素通り
 * 2・4 ブロックの粗いセル (中に 1 つでも遮るブロックがあれば遮る) は、床をかすめて光源へ向かうレイが床の入ったセルを通り続けて暗くなり、
 * 光源の影に使えなかった。1 bit なら 1 ブロックでも細かい窓 (18 バイト/セル) の 1/144 で済む
 * 置き場所: debugImg の枠を R32UI の 3D に替える (shaders.properties)。1 texel = 4x2x4 セル
 * 書き込み: 影パスの地形の頂点 (四角形に 1 回、細かい窓の外のブロックだけ)。窓の中は細かい窓をそのまま読む。毎フレームクリアして全部書き直す
 * 影パスが範囲を全周描くよう、voxelDistance を lib/settings/internal.glsl で半径に合わせる (影の距離と描画距離が上限)
 * 座標: セル c = 細かい窓のセル - VOXEL_HALF + VOXEL_FAR_RANGE (カメラのブロックからの相対。ワールドの格子にそろう)
 */
#ifndef LIGHT_VOXEL_FAR_GLSL
#define LIGHT_VOXEL_FAR_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/light/voxel_lod.glsl"

#if VOXEL_FAR_RANGE > 0
const int VOXEL_FAR_SIZE = 2 * VOXEL_FAR_RANGE;
// 窓の外でバニラのライトマップへ戻す幅の最低 (ブロック)。届く半径が広いほど広げる (voxelFarDataWeight)
const float VOXEL_FAR_FADE = 16.0;

ivec3 voxelFarCell(ivec3 cell) { return cell - VOXEL_HALF + VOXEL_FAR_RANGE; }

bool isInVoxelFarGrid(ivec3 c) { return all(greaterThanEqual(c, ivec3(0))) && all(lessThan(c, ivec3(VOXEL_FAR_SIZE))); }

ivec3 voxelFarTexel(ivec3 c) { return ivec3(c.x >> 2, c.y >> 1, c.z >> 2); }

uint voxelFarBit(ivec3 c) { return 1u << uint((c.x & 3) | ((c.y & 1) << 2) | ((c.z & 3) << 3)); }

/*
 * 地形の頂点から書く (shadow_terrain.vsh、四角形の 1 頂点だけ、細かい窓の外のブロック)。cell は細かい窓の座標のセル
 * 呼ぶプログラムは IMG_VOXEL_FAR を定義する
 */
#ifdef IMG_VOXEL_FAR
void voxelizeTerrainFar(ivec3 cell, int voxelId) {
    if (!isVoxelLodOccluder(voxelId)) return;
    ivec3 c = voxelFarCell(cell);
    if (isInVoxelFarGrid(c)) imageAtomicOr(voxelFarImg, voxelFarTexel(c), voxelFarBit(c));
}
#endif

// 細かい窓の座標の点が窓の外のボクセルの範囲 (外周を除く) に入るか
bool isInVoxelFarRange(vec3 voxelPos) {
    return all(lessThan(abs(voxelPos - vec3(VOXEL_HALF)), vec3(float(VOXEL_FAR_RANGE) - VOXEL_FAR_MARGIN)));
}

// 窓の外のボクセルに中身がある所の端で 0 に落ちる重み (外はバニラのライトマップ)
float voxelFarCoverage(vec3 voxelPos) {
    return voxelFarDataWeight(voxelToPlayer(voxelPos), VOXEL_FAR_FADE);
}

// セル (細かい窓の座標) が光を遮るか。窓の中は細かい窓の ID、外は 1 bit
bool fetchVoxelFarOccluder(ivec3 cell) {
    if (isInVoxelVolume(cell)) return isVoxelLodOccluder(fetchVoxelBlockId(cell));
    ivec3 c = voxelFarCell(cell);
    return (texelFetch(voxelFarSampler, voxelFarTexel(c), 0).r & voxelFarBit(c)) != 0u;
}

/*
 * 1 ブロックの DDA (Amanatides & Woo)。区間 [tStart, tEnd] で最初に入る遮るセルの t を返す (-1 = 当たらない、範囲の外へ出た、歩数の上限)
 * o は細かい窓の座標。skipA・skipB のセル (着色点と光源のセル) は判定しない
 */
float traceVoxelFar(vec3 o, vec3 dir, float tStart, float tEnd, ivec3 skipA, ivec3 skipB, int maxSteps, out vec3 hitNormal) {
    hitNormal = vec3(0.0);
    vec3 p = o + dir * tStart;
    ivec3 cell = ivec3(floor(p));
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 rdInv = vec3(stepDir) * tDelta;
    bvec3 stepPos = greaterThan(stepDir, ivec3(0));
    vec3 tMax = (vec3(cell) + vec3(stepPos) - o) * rdInv;
    vec3 n = vec3(0.0);
    float t = tStart;
    for (int i = 0; i < maxSteps && t < tEnd; i++) {
#ifdef VOXEL_RAY_STEP_DEBUG
        voxelRayStepCount++;
#endif
        ivec3 c = voxelFarCell(cell);
        if (!isInVoxelFarGrid(c)) return -1.0;
        bool occluder;
        if (isInVoxelVolume(cell)) {
            occluder = isVoxelLodOccluder(fetchVoxelBlockId(cell));
        } else {
            ivec3 texel = voxelFarTexel(c);
            uint bits = texelFetch(voxelFarSampler, texel, 0).r;
            if (bits == 0u) {
                /*
                 * 塊 (1 texel = 4x2x4 ブロック) が空なら、塊の出口まで 1 歩で進む (開けた所の歩数が 1/2〜1/4 になる)
                 * 窓の境目は塊の境目にそろう (VOXEL_FAR_RANGE と VOXEL_HALF が 4 の倍数) ので、窓の外の塊はまるごと窓の外
                 */
                vec3 lo = vec3((texel << ivec3(2, 1, 2)) - VOXEL_FAR_RANGE + VOXEL_HALF);
                vec3 hi = lo + vec3(4.0, 2.0, 4.0);
                vec3 tb = (mix(lo, hi, stepPos) - o) * rdInv;
                float tExit = minOf(tb);
                if (tExit >= tEnd) return -1.0;
                int axis = tb.x == tExit ? 0 : (tb.y == tExit ? 1 : 2);
                // 出口の軸は塊の面の先のセル、残りの軸は出口の点のセル (丸めで塊の外へ出ないよう箱の中に留める)
                cell = clamp(ivec3(floor(o + dir * tExit)), ivec3(lo), ivec3(hi) - 1);
                cell[axis] = stepDir[axis] > 0 ? int(hi[axis]) : int(lo[axis]) - 1;
                tMax = (vec3(cell) + vec3(stepPos) - o) * rdInv;
                n = vec3(0.0);
                n[axis] = -float(stepDir[axis]);
                t = tExit;
                continue;
            }
            occluder = (bits & voxelFarBit(c)) != 0u;
        }
        if (occluder && cell != skipA && cell != skipB) {
            hitNormal = n;
            return t;
        }
        if (tMax.x <= tMax.y && tMax.x <= tMax.z) { t = tMax.x; cell.x += stepDir.x; tMax.x += tDelta.x; n = vec3(-float(stepDir.x), 0.0, 0.0); }
        else if (tMax.y <= tMax.z) { t = tMax.y; cell.y += stepDir.y; tMax.y += tDelta.y; n = vec3(0.0, -float(stepDir.y), 0.0); }
        else { t = tMax.z; cell.z += stepDir.z; tMax.z += tDelta.z; n = vec3(0.0, 0.0, -float(stepDir.z)); }
    }
    return -1.0;
}

// 光源の影 (端のどちらかが細かい窓の外)。両端のセルは判定しない (細かい窓のトレースと同じ)。1 = 見える
float traceVisibilityVoxelFar(vec3 fromVoxel, vec3 toVoxel) {
    vec3 d = toVoxel - fromVoxel;
    float len = length(d);
    if (len < 1e-4) return 1.0;
    vec3 n;
    float t = traceVoxelFar(fromVoxel, d / len, 0.0, len, ivec3(floor(fromVoxel)), ivec3(floor(toVoxel)), int(len * 1.75) + 3, n);
    return t < 0.0 ? 1.0 : 0.0;
}

// 細かい窓 [0, VOXEL_SIZE] を出る t (o は窓の中)
float voxelVolumeExitT(vec3 o, vec3 dir) {
    vec3 face = mix(vec3(0.0), vec3(VOXEL_SIZE), greaterThanEqual(dir, vec3(0.0)));
    vec3 tb = mix((face - o) / dir, vec3(1e9), lessThan(abs(dir), vec3(1e-7)));
    return minOf(tb);
}
#endif

// 設置光源を扱う範囲 (細かい窓と、窓の外のボクセル)。光源の一覧・ビン・影のレイが届く所
bool isInLightVolume(vec3 voxelPos) {
#if VOXEL_FAR_RANGE > 0
    return isInVoxelVolume(voxelPos) || isInVoxelFarRange(voxelPos);
#else
    return isInVoxelVolume(voxelPos);
#endif
}

#endif
