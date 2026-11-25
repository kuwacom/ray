#ifndef SURFACE_CAUSTIC_PHOTONS_GLSL
#define SURFACE_CAUSTIC_PHOTONS_GLSL

//@include "/lib/common/color.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/surface/caustic_source.glsl"
//@include "/lib/surface/reflector_caustic.glsl"

#if (defined REFLECTOR_CAUSTIC && defined HAS_SUN_SHADOWS) || defined GLASS_CAUSTIC
int causticLitFace(vec3 L, int litIndex) {
    // 日の当たる面のうち指定した番号 (面の並びは reflectorFaceNormal)
    int face = -1;
    int lit = 0;
    for (int f = 0; f < 5; f++) {
        if (dot(reflectorFaceNormal(f), L) <= REFLECTOR_MIN_COS) continue;
        if (lit == litIndex) {
            face = f;
            break;
        }
        lit++;
    }
    return face;
}

vec2 causticPhotonUv(uint groupsPerSide, float stepUv) {
    ivec2 pi = ivec2(gl_WorkGroupID.x % groupsPerSide, gl_WorkGroupID.x / groupsPerSide) * 16 + ivec2(gl_LocalInvocationID.xy);
    return (vec2(pi) + 0.5) * stepUv;
}

float causticIncidentVisibility(vec3 q, vec3 N) {
    vec3 qPlayer = voxelToPlayer(q);
    return reflectorSunVisibility(qPlayer, N) * getCloudShadow(qPlayer);
}

// 足跡 (テクセル) がこれより大きい光子は粗い段へ。粗い段の足跡の上限 (粗いテクセル)
const float REFLECTOR_CAUSTIC_FINE_MAX = 3.0;
const float REFLECTOR_CAUSTIC_COARSE_MAX = 6.0;

// 線 (o, d) と軸 a の面 (座標 plane) の交点。平行か後ろなら遠くの点 (足跡が粗い段の上限になる)
vec3 causticOnPlane(vec3 o, vec3 d, int a, float plane) {
    float t = abs(d[a]) > 1e-4 ? (plane - o[a]) / d[a] : -1.0;
    return o + d * (t > 0.0 ? t : 1e3);
}

// 隣のセルで補間するときにだけビンをまたぐので、面に沿った端のセルでは隣のビンにも印を付ける
void markCausticTile(ivec3 cell, int axis, int nearSet) {
    ivec3 pad = ivec3(notEqual(ivec3(0, 1, 2), ivec3(axis)));
    ivec3 first = max(cell - pad, ivec3(0)) / REFLECTOR_NEAR_BIN;
    ivec3 last = min((cell + pad) / REFLECTOR_NEAR_BIN, REFLECTOR_NEAR_GRID - 1);
    for (int z = first.z; z <= last.z; z++) {
        for (int y = first.y; y <= last.y; y++) {
            for (int x = first.x; x <= last.x; x++) {
                int word = nearSet * REFLECTOR_NEAR_SET + reflectorNearWord(ivec3(x, y, z));
                atomicOr(lightBins.reflectorNearBits[word], 1u << uint(x & 31));
            }
        }
    }
}

// 受ける面の枠を探し、無ければ空きを取る。取れなければ -1
int causticClaim(ivec3 cell, int axis, bool positive, CausticStorage storage) {
    if (!isInVoxelVolume(cell)) return -1;
    uint key = reflectorCausticKey(cell, axis, positive);
    uint h = reflectorCausticHash(key, storage.hashShift);
    for (int i = 0; i < storage.slots; i++) {
        int base = storage.tileStart + int((h + uint(i)) & uint(storage.slots - 1)) * REFLECTOR_CAUSTIC_STRIDE;
        uint prev = atomicCompSwap(lightBins.causticTiles[base], 0u, key);
        if (prev == 0u) markCausticTile(cell, axis, storage.nearSet);
        if (prev == 0u || prev == key) return base;
    }
    atomicOr(lightBins.causticList[storage.overflow], 1u);
    return -1;
}

int causticBlockId(ivec3 cell) { return isInVoxelVolume(cell) ? fetchVoxelBlockId(cell) : BLOCK_AIR; }

/*
 * 受ける面の点 hv (法線 hn) に光子 e (天体光に対する面照度 x 面積の比) を積む。xu / xv: 隣の光子の同じ面の上の位置
 * 足跡の箱がタイルの外へ出た分は、同じ平面の露出したとなりのセルへ。鏡面用の方向は光が届く各タイルに残す
 */
void causticDeposit(vec3 hv, vec3 hn, int axis, vec3 xu, vec3 xv, vec3 e, vec3 toLight, float discWidth,
                    CausticStorage storage, bool subtract) {
    bool positive = hn[axis] > 0.0;
    ivec3 cell = ivec3(floor(hv - hn * REFLECTOR_CAUSTIC_INSET));
    int ua = (axis + 1) % 3;
    int va = (axis + 2) % 3;
    vec2 c = vec2(hv[ua] - float(cell[ua]), hv[va] - float(cell[va])) * 16.0;
    vec2 w = vec2(abs(xu[ua] - hv[ua]) + abs(xv[ua] - hv[ua]), abs(xu[va] - hv[va]) + abs(xv[va] - hv[va]));
    vec2 slope = vec2(toLight[ua], toLight[va]) / max(abs(toLight[axis]), REFLECTOR_MIN_COS);
    w = max(w, discWidth * sqrt(1.0 + slope * slope)) * 16.0;
    bool coarse = max(w.x, w.y) > REFLECTOR_CAUSTIC_FINE_MAX;
    int size = coarse ? 4 : 16;
    int offset = coarse ? REFLECTOR_CAUSTIC_COARSE : REFLECTOR_CAUSTIC_HEAD;
    if (coarse) {
        c *= 0.25;
        w = clamp(w * 0.25, vec2(1.0), vec2(REFLECTOR_CAUSTIC_COARSE_MAX));
    } else {
        w = max(w, vec2(1.0));
    }
    // テクセルの面積 (細かい段 1/256、粗い段 1/16 ブロック^2) で割って照度に
    vec3 add = e * (float(size * size) * storage.fixedPoint);
    float directionWeight = luminance(e) * (256.0 * storage.fixedPoint);
    vec2 lo = c - 0.5 * w;
    vec2 hi = c + 0.5 * w;
    ivec2 i0 = ivec2(floor(lo));
    ivec2 i1 = ivec2(ceil(hi)) - 1;
    ivec2 t0 = ivec2(floor(vec2(i0) / float(size)));
    ivec2 t1 = ivec2(floor(vec2(i1) / float(size)));
    uvec2 oct = uvec2(octEncode(toLight) * 255.0 + 0.5);
    for (int ty = t0.y; ty <= t1.y; ty++) {
        for (int tx = t0.x; tx <= t1.x; tx++) {
            ivec2 tile = ivec2(tx, ty);
            ivec3 tc = cell;
            tc[ua] += tx;
            tc[va] += ty;
            bool samePlane = tile == ivec2(0) || (reflectorCausticFullBlock(causticBlockId(tc)) &&
                                                  !reflectorCausticFullBlock(causticBlockId(tc + ivec3(hn))));
            if (!samePlane) continue;
            ivec2 start = tile * size;
            vec2 a = max(lo, vec2(start));
            vec2 b = min(hi, vec2(start + size));
            // どのテクセルも固定小数点で 0 に丸まる足跡に、タイルの枠を使わない
            vec2 maxShare = min(b - a, vec2(1.0)) / w;
            if (maxOf(add) * maxShare.x * maxShare.y < 0.5) continue;
            int base = causticClaim(tc, axis, positive, storage);
            if (base < 0) continue;
            if (!storage.isSigned) {
                vec2 share = (b - a) / w;
                uint lum = uint(clamp(directionWeight * share.x * share.y, 1.0, 65535.0));
                atomicMax(lightBins.causticTiles[base + 1], (lum << 16u) | (oct.y << 8u) | oct.x);
            }
            ivec2 first = max(i0, start);
            ivec2 last = min(i1, start + size - 1);
            for (int j = first.y; j <= last.y; j++) {
                float ob = (min(hi.y, float(j + 1)) - max(lo.y, float(j))) / w.y;
                for (int i = first.x; i <= last.x; i++) {
                    float oa = (min(hi.x, float(i + 1)) - max(lo.x, float(i))) / w.x;
                    uvec3 v = uvec3(add * (oa * ob) + 0.5);
                    ivec2 t = ivec2(i, j) - start;
                    int idx = base + offset + (t.y * size + t.x) * 3;
                    uvec3 delta = subtract ? uvec3(0u) - v : v;
                    if (v.r > 0u) atomicAdd(lightBins.causticTiles[idx], delta.r);
                    if (v.g > 0u) atomicAdd(lightBins.causticTiles[idx + 1], delta.g);
                    if (v.b > 0u) atomicAdd(lightBins.causticTiles[idx + 2], delta.b);
                }
            }
        }
    }
}
#endif

#endif
