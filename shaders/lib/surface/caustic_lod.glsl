#ifndef SURFACE_CAUSTIC_LOD_GLSL
#define SURFACE_CAUSTIC_LOD_GLSL

//@include "/lib/settings.glsl"

#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
const float CAUSTIC_LOD_BLEND = 2.0;
const uint CAUSTIC_LOD_MIN_SIDE = 4u;
const int CAUSTIC_LOD_DENSITY_SHIFT = REFLECTOR_CAUSTIC_LOD_REDUCTION == 4 ? 2 : 1;
const int CAUSTIC_LOD_PAGE_SHIFT = 2;

struct CausticLod {
    int level;
    float blend;
};

// 両側の格子を面積で正規化して混ぜれば、カメラが境を越えても光束を保てる
CausticLod causticLod(float distance, float nearRange) {
    float edge = nearRange;
    for (int level = 0; level < REFLECTOR_CAUSTIC_LOD_LEVELS; level++) {
        if (distance < edge + CAUSTIC_LOD_BLEND) {
            return CausticLod(level, smoothstep(edge - CAUSTIC_LOD_BLEND, edge + CAUSTIC_LOD_BLEND, distance));
        }
        edge *= 2.0;
    }
    return CausticLod(REFLECTOR_CAUSTIC_LOD_LEVELS, 0.0);
}

uint causticLodSide(uint side, int level) {
    return max(side >> (CAUSTIC_LOD_DENSITY_SHIFT * level), CAUSTIC_LOD_MIN_SIDE);
}

int causticLodResolution(int resolution, int level) {
    return max(resolution >> (CAUSTIC_LOD_PAGE_SHIFT * level), 4);
}
#endif

#endif
