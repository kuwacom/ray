#ifndef SURFACE_GLASS_FRAME_GLSL
#define SURFACE_GLASS_FRAME_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/voxel_read.glsl"

#if TRANSLUCENT_BLOCK_MATERIAL > 0
const float GLASS_FRAME_WIDTH = 1.0 / 16.0;
const float GLASS_FRAME_PROBE = 1.0 / 128.0;
#if GLASS_SMOOTH_FRAME >= 2
const vec4 GLASS_FRAME_COAT = vec4(0.8, 0.8, 0.8, 0.55);
#endif

int clearGlassFrameId(ivec3 cell) {
    return isInVoxelVolume(cell) ? fetchVoxelBlockId(cell) : BLOCK_AIR;
}

bool clearGlassFrameContains(vec3 p, ivec3 faceCell, int faceId) {
    ivec3 cell = ivec3(floor(p));
    int id = cell == faceCell ? faceId : clearGlassFrameId(cell);
    return id == BLOCK_GLASS || (id == BLOCK_GLASS_PANE && glassContactAt(id, cell, 1, p));
}

float clearGlassFrameDistance(float p, bool panePlanes, out float boundary) {
    float local = fract(p);
    boundary = round(p);
    if (panePlanes) {
        // 板の腕や柱はセルの縁だけでなく、内側の 7/16 と 9/16 でも折れる
        float pane = floor(p) + (local < 0.5 ? GLASS_PANE_CENTER.x : GLASS_PANE_CENTER.y);
        if (abs(p - pane) < abs(p - boundary)) boundary = pane;
    }
    return abs(p - boundary);
}

#ifdef RAY_GLASS_FRAME_SHARED
#define GLASS_FRAME_EDGE_WIDTH width
bool hasOuterGlassFrameWithin(vec3 p, vec3 normal, int id, float width) {
#else
#define GLASS_FRAME_EDGE_WIDTH GLASS_FRAME_WIDTH
bool hasOuterGlassFrame(vec3 p, vec3 normal, int id) {
#endif
    ivec3 cell = ivec3(floor(p - normal * GLASS_FRAME_PROBE));
    int axis = abs(normal.x) > 0.5 ? 0 : abs(normal.y) > 0.5 ? 1 : 2;
    bool panePlanes = id == BLOCK_GLASS_PANE;
    if (!panePlanes && abs(normal.y) < 0.5 && abs(fract(p[2 - axis]) - 0.5) < 2.0 * GLASS_FRAME_EDGE_WIDTH) {
        panePlanes = clearGlassFrameId(cell + ivec3(normal)) == BLOCK_GLASS_PANE;
    }
    if (!panePlanes && axis == 1 && any(lessThan(abs(fract(p.xz) - 0.5), vec2(2.0 * GLASS_FRAME_EDGE_WIDTH)))) {
        panePlanes = clearGlassFrameId(cell + ivec3(normal)) == BLOCK_GLASS_PANE;
    }
    vec3 corner = p;
    vec3 outward = vec3(0.0);
    for (int offset = 1; offset <= 2; offset++) {
        int tangent = (axis + offset) % 3;
        float boundary;
        if (clearGlassFrameDistance(p[tangent], panePlanes && tangent != 1, boundary) >= GLASS_FRAME_EDGE_WIDTH) continue;
        outward[tangent] = p[tangent] <= boundary ? GLASS_FRAME_PROBE : -GLASS_FRAME_PROBE;
        vec3 otherSide = p;
        otherSide[tangent] = boundary + outward[tangent];
        // 描いている面の側は内がガラス、外が空き。辺の向こうも同じなら平面が続き、異なれば内角か外角になる
        vec3 probe = normal * GLASS_FRAME_PROBE;
        if (!clearGlassFrameContains(otherSide - probe, cell, id) || clearGlassFrameContains(otherSide + probe, cell, id)) return true;
        corner[tangent] = boundary;
    }
    // L 字の同一平面では 2 辺が続いていても、斜めだけ欠けた所に凹角の継ぎが要る
    return dot(outward, outward) > GLASS_FRAME_PROBE * GLASS_FRAME_PROBE
        && !clearGlassFrameContains(corner + outward - normal * GLASS_FRAME_PROBE, cell, id);
}
#undef GLASS_FRAME_EDGE_WIDTH

#ifdef RAY_GLASS_FRAME_SHARED
bool hasOuterGlassFrame(vec3 p, vec3 normal, int id) {
    return hasOuterGlassFrameWithin(p, normal, id, GLASS_FRAME_WIDTH);
}
#endif

#ifdef RAY_GLASS_FRAME_REFRACTION
int glassFrameInterface(vec3 outward, int medium, int nextMedium, bool blocked, out vec3 frameNormal) {
    bool enters = (nextMedium == BLOCK_GLASS || nextMedium == BLOCK_GLASS_PANE)
        && !isGlassOrIceCube(medium) && !isGlassPaneBlock(medium);
#if GLASS_SMOOTH_FRAME == 3
    bool exits = (medium == BLOCK_GLASS || medium == BLOCK_GLASS_PANE)
        && !isGlassOrIceCube(nextMedium) && !isGlassPaneBlock(nextMedium) && !blocked;
#else
    const bool exits = false;
#endif
    frameNormal = enters ? -outward : outward;
    return enters ? nextMedium : exits ? medium : BLOCK_AIR;
}
#endif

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
