#ifndef SURFACE_GLASS_CAUSTIC_GLSL
#define SURFACE_GLASS_CAUSTIC_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/reflector_caustic.glsl"

#ifdef CAUSTIC_TRANSMISSION
// 負の差も持つガラスの枠は、金属の符号なしの照度・鏡面方向の経路とは分ける
const float GLASS_CAUSTIC_FIXED = 8192.0;
// 面のキーは 30 bit。使わない解像度の RGB を画素ごとに読まないよう、上位 2 bit に積んだ段を持つ
const uint GLASS_CAUSTIC_FINE_BIT = 1u << 30u;
const uint GLASS_CAUSTIC_COARSE_BIT = 1u << 31u;
const uint GLASS_CAUSTIC_KEY_MASK = GLASS_CAUSTIC_FINE_BIT - 1u;

int glassCausticProbe(uint key, int stepIndex) {
    const uint shift = GLASS_CAUSTIC_SLOTS == 1024 ? 22u : 24u;
    uint h = ((key ^ (key >> 16u)) * 2654435761u) >> shift;
    return int((h + uint(stepIndex)) & uint(GLASS_CAUSTIC_SLOTS - 1));
}

int glassCausticBase(int slot) { return GLASS_CAUSTIC_DATA + slot * GLASS_CAUSTIC_STRIDE; }

uint glassCausticFind(ivec3 cell, int axis, bool positive) {
    if (!isInVoxelVolume(cell)) return 0u;
    uint key = reflectorCausticKey(cell, axis, positive);
    for (int i = 0; i < GLASS_CAUSTIC_SLOTS; i++) {
        int slot = glassCausticProbe(key, i);
        uint k = lightBins.causticTiles[GLASS_CAUSTIC_KEYS + slot];
        if ((k & GLASS_CAUSTIC_KEY_MASK) == key) return (k & ~GLASS_CAUSTIC_KEY_MASK) | uint(slot + 1);
        if (k == 0u) break;
    }
    return 0u;
}

vec3 glassCausticLevel(uint tiles[4], ivec2 o0, int offset, vec2 uv, int size, uint level, inout vec3 lampDelta) {
    vec2 p = uv * float(size) - 0.5;
    ivec2 t0 = ivec2(floor(p));
    vec2 f = fract(p);
    vec3 e = vec3(0.0);
    for (int k = 0; k < 4; k++) {
        ivec2 corner = ivec2(k & 1, k >> 1);
        ivec2 t = t0 + corner;
        ivec2 o = ivec2(floor(vec2(t) / float(size)));
        uint tile = tiles[(o.x == o0.x ? 0 : 1) + (o.y == o0.y ? 0 : 2)];
        if ((tile & level) == 0u) continue;
        t -= o * size;
        int i = glassCausticBase(int(tile & GLASS_CAUSTIC_KEY_MASK) - 1) + offset + (t.y * size + t.x) * 3;
        vec2 w = mix(1.0 - f, f, bvec2(corner));
#ifdef GLASS_CAUSTIC
        ivec3 words = ivec3(lightBins.causticTiles[i], lightBins.causticTiles[i + 1], lightBins.causticTiles[i + 2]);
        e += vec3(words) * (w.x * w.y);
#endif
#ifdef CAUSTIC_TRANSMISSION_LAMPS
#ifdef GLASS_CAUSTIC
        i += GLASS_CAUSTIC_RGB_WORDS;
#endif
        ivec3 lampWords = ivec3(lightBins.causticTiles[i], lightBins.causticTiles[i + 1], lightBins.causticTiles[i + 2]);
        lampDelta += vec3(lampWords) * (w.x * w.y);
#endif
    }
    return e;
}

vec3 glassCausticAt(vec3 xs, vec3 n, out vec3 lampDelta) {
    lampDelta = vec3(0.0);
    // 枠が溢れたら差全体を読まない。曲げた光だけ失って黒い穴が開くのを避ける
    if (lightBins.causticList[GLASS_CAUSTIC_OVERFLOW] != 0u) return vec3(0.0);
    ivec3 cell = reflectorCausticCell(xs, n);
    if (!reflectorNearBit(cell, GLASS_CAUSTIC_NEAR_SET)) return vec3(0.0);
    int axis = reflectorCausticAxis(n);
    if (axis < 0 || !isInVoxelVolume(cell) || abs(xs[axis] - round(xs[axis])) > REFLECTOR_CAUSTIC_INSET) return vec3(0.0);
    bool positive = n[axis] > 0.0;
    int ua = (axis + 1) % 3;
    int va = (axis + 2) % 3;
    vec2 uv = vec2(xs[ua] - float(cell[ua]), xs[va] - float(cell[va]));
    // 細かい段が境界をまたぐときは、粗い段も同じ方向へまたぐ
    ivec2 o0 = -ivec2(lessThan(uv, vec2(0.125)));
    ivec2 o1 = ivec2(greaterThanEqual(uv, vec2(0.875)));
    uint tile = glassCausticFind(cell, axis, positive);
    if (tile == 0u) {
        if (o0 == ivec2(0) && o1 == ivec2(0)) return vec3(0.0);
        // 自分のキーが無いセルでは、隣から補間する前に受け面の形を確認する
        if (!reflectorCausticFullBlock(fetchVoxelBlockId(cell))) return vec3(0.0);
    }
    uint tiles[4];
    uint levels = 0u;
    for (int k = 0; k < 4; k++) {
        ivec2 o = ivec2((k & 1) == 0 ? o0.x : o1.x, (k & 2) == 0 ? o0.y : o1.y);
        ivec3 c = cell;
        c[ua] += o.x;
        c[va] += o.y;
        tiles[k] = o == ivec2(0) ? tile : glassCausticFind(c, axis, positive);
        levels |= tiles[k];
    }
    vec3 sunDelta = vec3(0.0);
    if ((levels & GLASS_CAUSTIC_FINE_BIT) != 0u) sunDelta = glassCausticLevel(tiles, o0, 0, uv, 16, GLASS_CAUSTIC_FINE_BIT, lampDelta);
    if ((levels & GLASS_CAUSTIC_COARSE_BIT) != 0u) sunDelta += glassCausticLevel(tiles, o0, GLASS_CAUSTIC_COARSE, uv, 4, GLASS_CAUSTIC_COARSE_BIT, lampDelta);
#ifdef CAUSTIC_TRANSMISSION_LAMPS
    lampDelta *= 1.0 / (GLASS_CAUSTIC_FIXED * getExposure());
#endif
    return sunDelta * (1.0 / GLASS_CAUSTIC_FIXED);
}
#endif

#endif
