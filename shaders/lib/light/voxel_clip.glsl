/*
 * ボクセルの粗い段 (クリップマップ, light モジュール, VOXEL_CLIPMAP_LEVELS)
 * 細かい窓 (voxelBlockImg) の外まで、2・4・8・16 ブロックのセルの段をカメラ中心の立方体で重ねる。各段 256³ セル、1 セル 1 bit
 * セルの bit = その立方体の中に光を遮るブロック (isVoxelLodOccluder) が 1 つでもある (保守的。平均で遮ると薄い壁から漏れる)
 * 置き場所: debugImg の枠を R32UI の 3D (64 x 128L x 64) に替える (shaders.properties)。1 texel = 4x2x4 セル、段 l は y を (l-1)*128 から
 * 書き込み: 細かい窓の外は shadow パスの地形の頂点 (四角形に 1 回)、窓の中は deferred の floodfill が細かい窓から作る。毎フレームクリアして全部書き直す
 * 影パスが段の範囲を全周描くよう、voxelDistance を lib/settings/internal.glsl で段の半径に合わせる (影の距離と描画距離が上限)
 * 座標: 「カメラのブロックからの相対のブロック」 rel = 細かい窓のセル - VOXEL_HALF。段 l のセル = ((cameraBlock & (2^l - 1)) + rel) >> l + 128
 * (cameraBlock >> l を引いた形。カメラが動くと段ごとに 2^l ブロック単位でずれる)
 */
#ifndef LIGHT_VOXEL_CLIP_GLSL
#define LIGHT_VOXEL_CLIP_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/light/voxel_lod.glsl"

#if VOXEL_CLIPMAP_LEVELS > 0
const int VOXEL_CLIP_SIZE = 256;
const int VOXEL_CLIP_HALF = VOXEL_CLIP_SIZE / 2;
// 段の外周の何セルを使わないか (外周のセルは影パスの描く範囲の縁で欠けやすい)
const int VOXEL_CLIP_MARGIN = 1;
// 最も粗い段の半径 (ブロック)
const float VOXEL_CLIP_RADIUS = float(VOXEL_CLIP_HALF << VOXEL_CLIPMAP_LEVELS);

ivec3 voxelClipCell(ivec3 rel, int lvl) {
    return (((getCameraBlock() & ((1 << lvl) - 1)) + rel) >> lvl) + VOXEL_CLIP_HALF;
}

bool isInVoxelClip(ivec3 c) {
    return all(greaterThanEqual(c, ivec3(VOXEL_CLIP_MARGIN))) && all(lessThan(c, ivec3(VOXEL_CLIP_SIZE - VOXEL_CLIP_MARGIN)));
}

ivec3 voxelClipTexel(ivec3 c, int lvl) {
    return ivec3(c.x >> 2, (c.y >> 1) + (lvl - 1) * (VOXEL_CLIP_SIZE / 2), c.z >> 2);
}

uint voxelClipBit(ivec3 c) {
    return 1u << uint((c.x & 3) | ((c.y & 1) << 2) | ((c.z & 3) << 3));
}

bool fetchVoxelClip(ivec3 c, int lvl) {
    return (texelFetch(voxelClipSampler, voxelClipTexel(c, lvl), 0).r & voxelClipBit(c)) != 0u;
}

/*
 * 地形の頂点から粗い段へ書く (shadow_terrain.vsh、四角形の 1 頂点だけ、細かい窓の外のブロック)。cell は細かい窓の座標のセル
 * 呼ぶプログラムは IMG_VOXEL_CLIP を定義する
 */
#ifdef IMG_VOXEL_CLIP
void voxelizeTerrainClip(ivec3 cell, int voxelId) {
    if (!isVoxelLodOccluder(voxelId)) return;
    ivec3 rel = cell - VOXEL_HALF;
    for (int l = 1; l <= VOXEL_CLIPMAP_LEVELS; l++) {
        ivec3 c = voxelClipCell(rel, l);
        if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, ivec3(VOXEL_CLIP_SIZE)))) continue;
        imageAtomicOr(voxelClipImg, voxelClipTexel(c, l), voxelClipBit(c));
    }
}
#endif

// 点 (細かい窓の座標) が粗い段の範囲に入るか
bool isInVoxelClipRange(vec3 voxelPos) {
    return all(lessThan(abs(voxelPos - vec3(VOXEL_HALF)), vec3(VOXEL_CLIP_RADIUS - float(VOXEL_CLIP_MARGIN << VOXEL_CLIPMAP_LEVELS))));
}

// 点を含む一番細かい段 (無ければ 0)。rel はカメラのブロックからの相対の位置
int voxelClipLevelAt(vec3 rel) {
    ivec3 cb = getCameraBlock();
    for (int l = 1; l <= VOXEL_CLIPMAP_LEVELS; l++) {
        float s = float(1 << l);
        ivec3 c = ivec3(floor((rel + vec3(cb & ((1 << l) - 1))) / s)) + VOXEL_CLIP_HALF;
        if (isInVoxelClip(c)) return l;
    }
    return 0;
}

/*
 * 粗い段の DDA。区間 [tStart, tEnd] で最初に入る「遮る」セルの t を返す (-1 = 当たらない、段の外へ出た、歩数の上限)
 * o は細かい窓の座標。セルの段は点を含む一番細かい段 (カメラから離れるほど粗い) を、セルの出口ごとに選び直す
 * セルの中に遮るブロックが 1 つでもあれば入った所で当たる (保守的)
 */
float traceVoxelClip(vec3 o, vec3 dir, float tStart, float tEnd, int maxSteps, out vec3 hitNormal) {
    hitNormal = vec3(0.0);
    ivec3 cb = getCameraBlock();
    vec3 oRel = o - vec3(VOXEL_HALF);
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 rdInv = vec3(stepDir) * tDelta;
    vec3 stepPos = vec3(greaterThan(stepDir, ivec3(0)));
    int lvl = 0;
    float s = 1.0;
    vec3 low = vec3(0.0);
    ivec3 q = ivec3(0);
    vec3 tMax = vec3(0.0);
    vec3 n = vec3(0.0);
    float t = tStart;
    for (int i = 0; i < maxSteps && t < tEnd; i++) {
#ifdef VOXEL_RAY_STEP_DEBUG
        voxelRayStepCount++;
#endif
        vec3 p = oRel + dir * (t + VOXEL_LOD_EPS);
        int want = voxelClipLevelAt(p);
        if (want == 0) return -1.0;
        if (want != lvl) {
            lvl = want;
            s = float(1 << lvl);
            low = vec3(cb & ((1 << lvl) - 1));
            q = ivec3(floor((p + low) / s));
            tMax = ((vec3(q) + stepPos) * s - low - oRel) * rdInv;
        }
        if (fetchVoxelClip(q + VOXEL_CLIP_HALF, lvl)) {
            hitNormal = n;
            return t;
        }
        float tNext = minOf(tMax);
        if (tMax.x <= tMax.y && tMax.x <= tMax.z) { q.x += stepDir.x; tMax.x += tDelta.x * s; n = vec3(-float(stepDir.x), 0.0, 0.0); }
        else if (tMax.y <= tMax.z) { q.y += stepDir.y; tMax.y += tDelta.y * s; n = vec3(0.0, -float(stepDir.y), 0.0); }
        else { q.z += stepDir.z; tMax.z += tDelta.z * s; n = vec3(0.0, 0.0, -float(stepDir.z)); }
        t = tNext;
    }
    return -1.0;
}

// 細かい窓 [0, VOXEL_SIZE] を出る t (o は窓の中)
float voxelVolumeExitT(vec3 o, vec3 dir) {
    vec3 face = mix(vec3(0.0), vec3(VOXEL_SIZE), greaterThanEqual(dir, vec3(0.0)));
    vec3 tb = mix((face - o) / dir, vec3(1e9), lessThan(abs(dir), vec3(1e-7)));
    return minOf(tb);
}
#endif

#endif
