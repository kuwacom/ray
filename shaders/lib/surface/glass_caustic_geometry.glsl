#ifndef SURFACE_GLASS_CAUSTIC_GEOMETRY_GLSL
#define SURFACE_GLASS_CAUSTIC_GEOMETRY_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/glass_coat.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/light/voxel.glsl"

#if defined GLASS_CAUSTIC && defined GLASS_CAUSTIC_PANES
// 直交する二つの腕が重なる区間では、途中の面は屈折させず板から完全に出る境界を使う
bool glassPaneExit(vec3 p, vec3 d, float maxPath, bool tint, inout vec3 segmentTint, inout ivec3 cell, out vec3 q, out vec3 N, out int axis) {
    const float EPS = 1e-4;
    ivec3 stepDir = ivec3(greaterThanEqual(d, vec3(0.0))) * 2 - 1;
    vec3 rdInv = vec3(stepDir) / max(abs(d), vec3(1e-7));
    ivec3 nextCell = cell;
    float t = 0.0;
    for (int i = 0; i < 3 * GLASS_CAUSTIC_RANGE; i++) {
        uint links = glassPaneLinks(nextCell);
        vec3 ro = p - vec3(nextCell);
        GlassPaneRaySpan a = glassPaneRaySpan(ro, rdInv, glassPaneBounds(links, 0), GLASS_PANE_CENTER);
        GlassPaneRaySpan b = glassPaneRaySpan(ro, rdInv, GLASS_PANE_CENTER, glassPaneBounds(links, 2));
        if (a.nearT > b.nearT) {
            GlassPaneRaySpan swapSpan = a;
            a = b;
            b = swapSpan;
        }
        bool inA = a.nearT <= t + EPS && a.farT > t + EPS;
        bool inB = b.nearT <= t + EPS && b.farT > t + EPS;
        if (!inA && !inB) return i > 0;
#if defined GLASS_CAUSTIC_LAMPS && TRANSLUCENT_BLOCK_MATERIAL == 0
        if (tint && i > 0) segmentTint *= floodCellTransmittance(fetchVoxelBlockId(nextCell));
#endif
        // 境界を越えた先で腕がつながっていなければ、前のセルの出口をそのまま使う
        GlassPaneRaySpan exitSpan = a;
        if (!inA || (b.nearT <= a.farT + EPS && b.farT > a.farT)) exitSpan = b;
#if TRANSLUCENT_BLOCK_MATERIAL > 0 && defined GLASS_CAUSTIC_LAMPS
#ifdef RAY_GLASS_COAT_ACTIVE
        if (tint) {
            int id = fetchVoxelBlockId(nextCell);
            if (i > 0) segmentTint *= glassCoatTransmittance(id);
            segmentTint *= pow(floodCellTransmittance(id), vec3(exitSpan.farT - t));
        }
#else
        if (tint) segmentTint *= pow(floodCellTransmittance(fetchVoxelBlockId(nextCell)), vec3(exitSpan.farT - t));
#endif
#endif
        t = exitSpan.farT;
        if (t > maxPath) return false;
        cell = nextCell;
        axis = exitSpan.exitAxis;
        N = vec3(0.0);
        N[axis] = float(stepDir[axis]);
        q = p + d * t;
        float border = float(cell[axis] + max(stepDir[axis], 0));
        if (abs(q[axis] - border) > EPS) return true;
        nextCell[axis] += stepDir[axis];
        if (!isInVoxelVolume(nextCell) || !isGlassPaneBlock(fetchVoxelBlockId(nextCell))) return true;
    }
    return false;
}
#endif
#endif
