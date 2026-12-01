#ifndef SURFACE_GLASS_FRAME_GLSL
#define SURFACE_GLASS_FRAME_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/voxel_read.glsl"

#if GLASS_MATERIAL > 0
const float GLASS_FRAME_WIDTH = 1.0 / 16.0;
const float GLASS_FRAME_PROBE = 1.0 / 128.0;

int clearGlassFrameId(ivec3 cell) {
    return isInVoxelVolume(cell) ? fetchVoxelBlockId(cell) : BLOCK_AIR;
}

bool clearGlassFrameContains(vec3 p, ivec3 faceCell, int faceId) {
    ivec3 cell = ivec3(floor(p));
    int id = cell == faceCell ? faceId : clearGlassFrameId(cell);
    return id == BLOCK_GLASS || (id == BLOCK_GLASS_PANE && glassContactAt(id, cell, 1, p));
}

bool hasOuterGlassFrame(vec3 p, vec3 normal, int id) {
    ivec3 cell = ivec3(floor(p - normal * GLASS_FRAME_PROBE));
    int axis = abs(normal.x) > 0.5 ? 0 : abs(normal.y) > 0.5 ? 1 : 2;
    bool panePlanes = id == BLOCK_GLASS_PANE;
    vec2 fromCenter = abs(fract(p.xz) - 0.5);
    float paneDistance = axis == 1 ? minOf(fromCenter) : fromCenter[1 - axis / 2];
    if (!panePlanes && paneDistance < 2.0 * GLASS_FRAME_WIDTH) {
        panePlanes = clearGlassFrameId(cell + ivec3(normal)) == BLOCK_GLASS_PANE;
    }
    vec3 boundary = round(p);
    if (panePlanes) {
        // 板の腕や柱はセルの縁だけでなく、内側の 7/16 と 9/16 でも折れる
        vec2 pane = floor(p.xz) + mix(vec2(GLASS_PANE_CENTER.y), vec2(GLASS_PANE_CENTER.x), lessThan(fract(p.xz), vec2(0.5)));
        boundary.xz = mix(boundary.xz, pane, lessThan(abs(p.xz - pane), abs(p.xz - boundary.xz)));
    }
    bvec3 nearEdge = lessThan(abs(p - boundary), vec3(GLASS_FRAME_WIDTH));
    nearEdge[axis] = false;
    uint probes = 3u * (uint(nearEdge.x) | (uint(nearEdge.y) << 2u) | (uint(nearEdge.z) << 4u));
    if (probes == 0u) return false;
    // L 字の同一平面では 2 辺が続いていても、斜めだけ欠けた所に凹角の継ぎが要る
    if (int(nearEdge.x) + int(nearEdge.y) + int(nearEdge.z) == 2) probes |= 1u << 6u;
    vec3 beyond = boundary + mix(vec3(-GLASS_FRAME_PROBE), vec3(GLASS_FRAME_PROBE), lessThanEqual(p, boundary));
    vec3 normalProbe = normal * GLASS_FRAME_PROBE;
    // 辺あたり内外の 2 点と、必要なら斜めの 1 点を同じ判定で読む
    while (probes != 0u) {
        int index = findLSB(probes);
        bool inside = (index & 1) == 0;
        vec3 point = p;
        if (index == 6) {
            point = mix(p, beyond, nearEdge);
        } else {
            int tangent = index >> 1;
            point[tangent] = beyond[tangent];
        }
        // 描いている面の側は内がガラス、外が空き。辺の向こうも同じなら平面が続き、異なれば内角か外角になる
        if (clearGlassFrameContains(point + (inside ? -normalProbe : normalProbe), cell, id) != inside) return true;
        probes &= probes - 1u;
    }
    return false;
}

#if GLASS_SMOOTH_FRAME == 3
bool hasFarGlassFrame(vec3 p, vec3 ray, float maxDistance) {
    // 奥向きの面をローダーに描かせず、手前の面から同じ塊を出る点を求める
    const int maxFrameCells = 64;
    vec3 ro = p + ray * GLASS_FRAME_PROBE;
    ivec3 cell = ivec3(floor(ro));
    ivec3 stepDir = ivec3(greaterThanEqual(ray, vec3(0.0))) * 2 - 1;
    vec3 delta = 1.0 / max(abs(ray), vec3(1e-7));
    vec3 rdInv = vec3(stepDir) * delta;
    vec3 next = (vec3(cell + max(stepDir, ivec3(0))) - ro) * rdInv;
    float entry = 0.0;
    for (int i = 0; i < maxFrameCells; i++) {
        int id = clearGlassFrameId(cell);
        float exitT = minOf(next);
        int axis = next.x == exitT ? 0 : next.y == exitT ? 1 : 2;
        bool insidePaneExit = false;
        if (id == BLOCK_GLASS_PANE) {
            GlassPaneRaySpan a, b;
            glassPaneRaySpans(cell, ro, rdInv, a, b);
            bool inA = a.nearT <= entry + GLASS_FRAME_PROBE && a.farT > entry;
            bool inB = b.nearT <= entry + GLASS_FRAME_PROBE && b.farT > entry;
            if (!inA && !inB) return false;
            bool joins = max(a.nearT, b.nearT) < min(a.farT, b.farT);
            bool reachesA = inA || (inB && joins);
            bool reachesB = inB || (inA && joins);
            GlassPaneRaySpan span = reachesA && (!reachesB || a.farT >= b.farT) ? a : b;
            if (span.farT < exitT) {
                axis = span.exitAxis;
                exitT = span.farT;
                insidePaneExit = true;
            }
        } else if (id != BLOCK_GLASS) {
            return false;
        }
        if (exitT + GLASS_FRAME_PROBE > maxDistance) return false;
        vec3 hit = ro + ray * exitT;
        ivec3 normal = ivec3(0);
        normal[axis] = stepDir[axis];
        if (insidePaneExit || !clearGlassFrameContains(hit + vec3(normal) * GLASS_FRAME_PROBE, cell, id)) {
            return hasOuterGlassFrame(hit, vec3(normal), id);
        }
        entry = exitT;
        cell += normal;
        next[axis] += delta[axis];
    }
    return false;
}
#endif
#endif

#endif
