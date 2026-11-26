#ifndef LIGHT_GLASS_PANE_GLSL
#define LIGHT_GLASS_PANE_GLSL

//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/voxel_read.glsl"

const float GLASS_PANE_HALF_THICKNESS = 1.0 / 16.0;
const vec2 GLASS_PANE_CENTER = vec2(0.5 - GLASS_PANE_HALF_THICKNESS, 0.5 + GLASS_PANE_HALF_THICKNESS);

bool glassPaneConnects(ivec3 cell) {
    if (!isInVoxelVolume(cell)) return false;
    int id = fetchVoxelBlockId(cell);
    return isPlainSolidBlock(id) || (id >= 10 && id < 100) || isGlassOrIceCube(id) || isGlassPaneBlock(id);
}

// 接面は空気との境目ではない。板のセルに接するだけでは、腕のない所まで鏡を消してはいけない
bool glassContactAt(int frontId, ivec3 front, int axis, vec3 q) {
    if (isGlassOrIceCube(frontId)) return true;
    if (!isGlassPaneBlock(frontId)) return false;
    vec2 p = q.xz - vec2(front.xz);
    if (axis != 1) {
        float u = axis == 0 ? p.y : p.x;
        return u >= GLASS_PANE_CENTER.x && u < GLASS_PANE_CENTER.y;
    }
    bvec2 middle = bvec2(p.x >= GLASS_PANE_CENTER.x && p.x < GLASS_PANE_CENTER.y,
                         p.y >= GLASS_PANE_CENTER.x && p.y < GLASS_PANE_CENTER.y);
    if (middle.x == middle.y) return middle.x;
    if (middle.x) return glassPaneConnects(front + ivec3(0, 0, p.y < 0.5 ? -1 : 1));
    return glassPaneConnects(front + ivec3(p.x < 0.5 ? -1 : 1, 0, 0));
}

// 接続 bit は -X, +X, -Z, +Z。上下の縁は鏡にしないため含めない
uint glassPaneLinks(ivec3 cell) {
    return uint(glassPaneConnects(cell - ivec3(1, 0, 0)))
         | (uint(glassPaneConnects(cell + ivec3(1, 0, 0))) << 1u)
         | (uint(glassPaneConnects(cell - ivec3(0, 0, 1))) << 2u)
         | (uint(glassPaneConnects(cell + ivec3(0, 0, 1))) << 3u);
}

vec2 glassPaneBounds(uint links, int axis) {
    return vec2((links & (1u << uint(axis))) != 0u ? 0.0 : GLASS_PANE_CENTER.x,
                (links & (2u << uint(axis))) != 0u ? 1.0 : GLASS_PANE_CENTER.y);
}

struct GlassPaneFace {
    vec2 bounds;
    bool gap;
};

GlassPaneFace glassPaneFace(uint links, int axis, float outward) {
    uint bit = 1u << uint(axis + int(outward > 0.0));
    // 外向きの腕がある中央部分は板の内部。直交する腕の側面だけを残す
    return GlassPaneFace(glassPaneBounds(links, 2 - axis), (links & bit) != 0u);
}

bool glassPaneFaceContains(GlassPaneFace pane, float u) {
    return u >= pane.bounds.x && u <= pane.bounds.y && (!pane.gap || u < GLASS_PANE_CENTER.x || u > GLASS_PANE_CENTER.y);
}

float glassPaneFaceWidth(GlassPaneFace pane) {
    return pane.bounds.y - pane.bounds.x - (pane.gap ? 2.0 * GLASS_PANE_HALF_THICKNESS : 0.0);
}

float glassPaneFaceSample(GlassPaneFace pane, float u, float width) {
    float x = pane.bounds.x + u * width;
    return pane.gap && x >= GLASS_PANE_CENTER.x ? x + 2.0 * GLASS_PANE_HALF_THICKNESS : x;
}

struct GlassPaneRaySpan {
    float nearT;
    float farT;
    int exitAxis;
};

GlassPaneRaySpan glassPaneRaySpan(vec3 ro, vec3 rdInv, vec2 x, vec2 z) {
    vec3 a = (vec3(x.x, 0.0, z.x) - ro) * rdInv;
    vec3 b = (vec3(x.y, 1.0, z.y) - ro) * rdInv;
    vec3 farT = max(a, b);
    int axis = farT.x <= min(farT.y, farT.z) ? 0 : (farT.y <= farT.z ? 1 : 2);
    return GlassPaneRaySpan(maxOf(min(a, b)), farT[axis], axis);
}

bool glassPaneRayHit(ivec3 cell, vec3 origin, vec3 rdInv, float t0, float t1) {
    vec3 ro = origin - vec3(cell);
    vec3 lo = -ro * rdInv;
    vec3 hi = (1.0 - ro) * rdInv;
    t0 = max(t0, maxOf(min(lo, hi)));
    t1 = min(t1, minOf(max(lo, hi)));
    vec2 a = (GLASS_PANE_CENTER.x - ro.xz) * rdInv.xz;
    vec2 b = (GLASS_PANE_CENTER.y - ro.xz) * rdInv.xz;
    vec2 enter = max(min(a, b), vec2(t0));
    vec2 leave = min(max(a, b), vec2(t1));
    // 柱を含む直交 2 本の箱。両方を通っても 1 セルの透過率は 1 回だけ掛ける
    if (maxOf(enter) < minOf(leave)) return true;
    // 柱に当たらない区間は腕の片側にしかないので、実際に通る腕の隣だけを読む
    if (enter.x < leave.x) {
        int z = (enter.x >= leave.y) == (rdInv.z > 0.0) ? 1 : -1;
        if (glassPaneConnects(cell + ivec3(0, 0, z))) return true;
    }
    if (enter.y < leave.y) {
        int x = (enter.y >= leave.x) == (rdInv.x > 0.0) ? 1 : -1;
        if (glassPaneConnects(cell + ivec3(x, 0, 0))) return true;
    }
    return false;
}

#endif
