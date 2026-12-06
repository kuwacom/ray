#ifndef LIGHT_GLASS_PANE_GLSL
#define LIGHT_GLASS_PANE_GLSL

//@include "/lib/settings.glsl"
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
#if (defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && defined GLASS_TRACE_RESOLVE) || defined GLASS_FRAME_RESOLVE || (RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE)
    int entryAxis;
#endif
};

GlassPaneRaySpan glassPaneRaySpan(vec3 ro, vec3 rdInv, vec2 x, vec2 z) {
    vec3 a = (vec3(x.x, 0.0, z.x) - ro) * rdInv;
    vec3 b = (vec3(x.y, 1.0, z.y) - ro) * rdInv;
    vec3 farT = max(a, b);
    int axis = farT.x <= min(farT.y, farT.z) ? 0 : (farT.y <= farT.z ? 1 : 2);
#if (defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && defined GLASS_TRACE_RESOLVE) || defined GLASS_FRAME_RESOLVE || (RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE)
    vec3 nearT = min(a, b);
    int entryAxis = nearT.x >= max(nearT.y, nearT.z) ? 0 : (nearT.y >= nearT.z ? 1 : 2);
    return GlassPaneRaySpan(maxOf(nearT), farT[axis], axis, entryAxis);
#else
    return GlassPaneRaySpan(maxOf(min(a, b)), farT[axis], axis);
#endif
}

#if TRANSLUCENT_BLOCK_MATERIAL > 0 || (RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE)
void glassPaneRaySpans(ivec3 cell, vec3 ro, vec3 rdInv, out GlassPaneRaySpan alongX, out GlassPaneRaySpan alongZ) {
    uint links = glassPaneLinks(cell);
    vec3 local = ro - vec3(cell);
    alongX = glassPaneRaySpan(local, rdInv, glassPaneBounds(links, 0), GLASS_PANE_CENTER);
    alongZ = glassPaneRaySpan(local, rdInv, GLASS_PANE_CENTER, glassPaneBounds(links, 2));
}
#endif

#if TRANSLUCENT_BLOCK_MATERIAL > 0
float glassPaneRayLength(ivec3 cell, vec3 ro, vec3 rdInv, float t0, float t1) {
    GlassPaneRaySpan a, b;
    glassPaneRaySpans(cell, ro, rdInv, a, b);
    vec2 starts = max(vec2(a.nearT, b.nearT), t0);
    vec2 ends = min(vec2(a.farT, b.farT), t1);
    vec2 lengths = max(ends - starts, 0.0);
    // 2 本の腕が柱で重なる区間を二重に数えない
    return lengths.x + lengths.y - max(minOf(ends) - maxOf(starts), 0.0);
}
#endif

bool glassPaneRayEntry(ivec3 cell, vec3 origin, vec3 rdInv, float t0, float t1, float lightT) {
    // セルの外枠は DDA の区間で切ってあるので、板の幅だけでクリップする
    vec2 ro = origin.xz - vec2(cell.xz);
    vec2 a = (GLASS_PANE_CENTER.x - ro) * rdInv.xz;
    vec2 b = (GLASS_PANE_CENTER.y - ro) * rdInv.xz;
    vec2 nearT = min(a, b);
    vec2 farT = max(a, b);
    vec2 enter = max(nearT, vec2(t0));
    vec2 leave = min(farT, vec2(t1));
    bool lightInCell = lightT == t0 || lightT == t1;
    bvec2 lightInStrip = bvec2(lightInCell && lightT > nearT.x && lightT < farT.x,
                             lightInCell && lightT > nearT.y && lightT < farT.y);
    // 柱を含む直交 2 本の箱。両方を通っても 1 セルの透過率は 1 回だけ掛ける
    bool pillar = maxOf(enter) < minOf(leave);
    if (pillar && lightInStrip.x == lightInStrip.y) return !lightInStrip.x;
    // 柱を通る場合、光源がつながった腕の中なら入射しない。柱を外れた場合は実際の腕へ入った時だけ色付けする
    if (pillar ? lightInStrip.x : enter.x < leave.x && !lightInStrip.x) {
        bool high = pillar ? lightT >= farT.y : enter.x >= leave.y;
        int z = high == (rdInv.z > 0.0) ? 1 : -1;
        if (glassPaneConnects(cell + ivec3(0, 0, z))) return !pillar;
    }
    if (pillar ? lightInStrip.y : enter.y < leave.y && !lightInStrip.y) {
        bool high = pillar ? lightT >= farT.x : enter.y >= leave.x;
        int x = high == (rdInv.x > 0.0) ? 1 : -1;
        if (glassPaneConnects(cell + ivec3(x, 0, 0))) return !pillar;
    }
    return pillar;
}

#endif
