#ifndef SURFACE_GLASS_TILT_GLSL
#define SURFACE_GLASS_TILT_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/glass_sprite.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/glass_optics.glsl"

#if TRANSLUCENT_BLOCK_MATERIAL == 2 || defined GLASS_CAUSTIC || defined REFLECTOR_GLASS_CAUSTIC
const float GLASS_IOR_DELTA = 0.5;

// 高さの勾配。正のふくらみの中心へ光を寄せるため、法線の接線成分とは符号が逆
vec2 glassSurfaceTilt(ivec3 worldCell, int face, vec2 uv, int sprite, const int mode) {
#ifdef GLASS_CAUSTIC_SPRITE
    if (mode == 1) return glassSpriteTilt(sprite, uv);
#endif
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 2 || TRANSLUCENT_BLOCK_CAUSTIC_MODE == 3 || REFLECTOR_GLASS_CAUSTIC_MODE == 2 || REFLECTOR_GLASS_CAUSTIC_MODE == 3
    if (mode == 2 || mode == 3) {
        const float height = 1.0 / (16.0 * TRANSLUCENT_BLOCK_CAUSTIC_LENS_FOCUS * GLASS_IOR_DELTA);
        float direction = mode == 2 ? -1.0 : 1.0;
        return direction * 8.0 * height * (uv - 0.5);
    }
#endif
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 4 || REFLECTOR_GLASS_CAUSTIC_MODE == 4
    if (mode == 4) {
        vec2 tilt = vec2(0.0);
        uvec3 seed = uvec3(worldCell) + uvec3(401, 733, 1531) * uint(face);
        for (int i = 0; i < 5; i++) {
            vec3 r = hash3(seed + uvec3(137, 331, 197) * uint(i));
            vec2 d = uv - mix(vec2(0.1), vec2(0.9), r.xy);
            float radius = i < 3 ? mix(0.15, 0.35, r.z) : 0.03;
            float height = i < 3 ? mix(0.005, 0.011, r.z) * (r.x < 0.5 ? -1.0 : 1.0) : 0.0018;
            float invR2 = 1.0 / (radius * radius);
            tilt -= 2.0 * height * invR2 * exp(-dot(d, d) * invR2) * d;
        }
        vec3 wave = hash3(seed + uvec3(179, 271, 487));
        const vec2 waveDir = vec2(0.8, 0.6);
        float frequency = (2.0 * PI) / mix(0.6, 0.9, wave.x);
        return tilt + (0.004 * frequency * cos(frequency * dot(uv, waveDir) + 2.0 * PI * wave.y)) * waveDir;
    }
#endif
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 5 || REFLECTOR_GLASS_CAUSTIC_MODE == 5
    if (mode == 5) {
        const float frequency = 8.0 * PI;
        return vec2(-0.006 * frequency * sin(frequency * uv.x), 0.0);
    }
#endif
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 6 || REFLECTOR_GLASS_CAUSTIC_MODE == 6
    if (mode == 6) {
        const float frequency = 8.0 * PI;
        vec2 p = frequency * uv;
        return -0.005 * frequency * sin(p) * cos(p.yx);
    }
#endif
    return vec2(0.0);
}

bool glassPaneSpriteFlipped(vec3 U) {
    // バニラの腕と柱は同じ絵を共有し、横の UV は +X または -Z に増える
    // 柱を腕として座標をずらすと、範囲外からスプライトの白い外枠を読んでしまう
    return U.x - U.z < 0.0;
}

#if TRANSLUCENT_BLOCK_MATERIAL == 2
const float GLASS_SURFACE_EDGE = 1.0 / float(GLASS_SPRITE_SIDE);

bool glassContinues(ivec3 other, int id, vec3 N, bool pane, vec2 uv, vec3 U) {
    if (!isInVoxelVolume(other) || fetchVoxelBlockId(other) != id) return false;
    if (pane) {
        // 上下の隣では腕の長さが異なる場合がある。水平方向の同じ板同士は必ず接続する
        if (min(uv.x, 1.0 - uv.x) < 2.0 * GLASS_SURFACE_EDGE) return true;
        float u = U.x + U.z < 0.0 ? 1.0 - uv.x : uv.x;
        // 腕ならその向きだけ、中央の柱なら面の正面に別の腕がないかだけ調べればよい
        if (u < GLASS_PANE_CENTER.x || u > GLASS_PANE_CENTER.y) {
            return glassPaneConnects(other + ivec3(abs(U)) * (u < 0.5 ? -1 : 1));
        }
        return !glassPaneConnects(other + ivec3(N));
    }
    ivec3 front = other + ivec3(N);
    if (!isInVoxelVolume(front)) return false;
    int frontId = fetchVoxelBlockId(front);
    return frontId == BLOCK_AIR || frontId == BLOCK_WATER;
}

const float GLASS_SEAM_BAND = 2.0 * GLASS_SURFACE_EDGE;

struct GlassSeam {
    vec2 center;
    bvec3 connected;
};

GlassSeam glassSeamConnections(ivec3 cell, int id, vec2 uv, bool pane, vec3 U, vec3 V, vec2 reach) {
    vec2 edges = min(uv, 1.0 - uv);
    bvec2 nearEdge = lessThan(edges - reach, vec2(GLASS_SEAM_BAND));
    if (!any(nearEdge)) return GlassSeam(uv, bvec3(false));
    ivec3 du = ivec3(U) * (uv.x < 0.5 ? -1 : 1);
    ivec3 dv = ivec3(V) * (uv.y < 0.5 ? -1 : 1);
    vec3 N = cross(V, U);
    bool u = nearEdge.x && glassContinues(cell + du, id, N, pane, uv, U);
    bool v = nearEdge.y && glassContinues(cell + dv, id, N, pane, uv, U);
    bool corner = u && v && glassContinues(cell + du + dv, id, N, pane, uv, U);
    return GlassSeam(uv, bvec3(u, v, corner));
}

float glassSeamDistance(GlassSeam seam, vec2 uv) {
    vec2 edges = min(uv, 1.0 - uv);
    // 足跡を測る近傍点では同じ辺の接続を使う。反対側まで飛んだ点に接続を持ち越さない
    bvec2 sameSide = equal(lessThan(uv, vec2(0.5)), lessThan(seam.center, vec2(0.5)));
    bool u = sameSide.x && seam.connected.x && edges.x < GLASS_SEAM_BAND;
    bool v = sameSide.y && seam.connected.y && edges.y < GLASS_SEAM_BAND;
    // 斜めにだけ接するセルは同じ面の一部にしない
    if (u && v && !seam.connected.z) return GLASS_SEAM_BAND;
    return min(u ? edges.x : GLASS_SEAM_BAND, v ? edges.y : GLASS_SEAM_BAND);
}

float glassTextureFade(float edge) {
    // スプライトの傾きは枠から離れた面に使う。枠の艶はすりガラスが受け持つので、光子の足跡ごとに枠の有無を調べない
    const float trimWidth = 3.0 * GLASS_SURFACE_EDGE;
    return smoothstep(GLASS_SEAM_BAND, trimWidth, edge);
}

vec2 glassRealTilt(ivec3 worldCell, int face, vec2 uv, int sprite, vec3 U, vec3 V, vec2 detail, float seam, const int mode) {
    if (mode >= 2) detail += glassSurfaceTilt(worldCell, face, uv, sprite, mode) * smoothstep(GLASS_SURFACE_EDGE, GLASS_SEAM_BAND, seam);
    // 位相をワールド座標に固定すると、テクスチャの縁を消した所でも面の揺れがセルをまたぐ
    const float period = 64.0;
    const vec3 wave = (2.0 * PI / period) * vec3(8.0, 5.0, 7.0);
    vec3 position = vec3(worldCell & 63) + 0.5 + (uv.x - 0.5) * U + (uv.y - 0.5) * V;
    const float wobbleHeight = 0.0075;
    vec2 wobble = wobbleHeight * cos(dot(position, wave)) * vec2(dot(wave, U), dot(wave, V));
    return wobble + detail;
}
#endif

#if defined GBUF_WATER && (TRANSLUCENT_BLOCK_MATERIAL == 2 || (TRANSLUCENT_BLOCK_MATERIAL == 1 && ((defined GLASS_CAUSTIC && TRANSLUCENT_BLOCK_CAUSTIC_MODE >= 2) || (defined REFLECTOR_GLASS_CAUSTIC && REFLECTOR_GLASS_CAUSTIC_MODE >= 2))))
#define GLASS_SURFACE_DETAIL
vec3 glassShadingNormal(int id, vec3 player, vec3 normal, float detail, out bool frosted) {
    frosted = false;
    vec3 N = glassFaceAxis(normal);
    vec3 p = playerToVoxel(player);
    ivec3 cell = ivec3(floor(p - GLASS_FACE_INSET * N));
    vec3 rel = p - vec3(cell) - 0.5;
    bool pane = glassCausticPane(id);
    // 板の細い端には、本体の絵を引き伸ばさない
    if (pane && (N.y != 0.0 || abs(abs(dot(rel, N)) - GLASS_PANE_HALF_THICKNESS) > GLASS_FACE_INSET)) return normal;
    vec3 U = N.y != 0.0 ? vec3(1.0, 0.0, 0.0) : vec3(N.z, 0.0, -N.x);
    vec3 V = cross(U, N);
    vec2 uv = vec2(dot(rel, U), dot(rel, V)) + 0.5;
    int axis = N.x != 0.0 ? 0 : N.y != 0.0 ? 1 : 2;
    int face = axis * 2 + int(N[axis] < 0.0);
    ivec3 worldCell = getCameraBlock() - VOXEL_HALF + cell;
    // 透過と反射に異なる手続き模様を選んだ時は、面の大きな形を透過側に合わせる
#if defined GLASS_CAUSTIC && TRANSLUCENT_BLOCK_CAUSTIC_MODE >= 2
    int mode = glassCausticTarget(id) ? TRANSLUCENT_BLOCK_CAUSTIC_MODE : 0;
#else
    int mode = 0;
#endif
#if defined REFLECTOR_GLASS_CAUSTIC && REFLECTOR_GLASS_CAUSTIC_MODE >= 2
    if (mode == 0 && (isGlassBlock(id) || pane)) mode = REFLECTOR_GLASS_CAUSTIC_MODE;
#endif
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    int sprite = glassSpriteIndex(id);
    bool flip = pane && glassPaneSpriteFlipped(U);
    vec2 spriteUv = vec2(pane ? 0.5 + (N.x == 0.0 ? rel.x : -rel.z) : uv.x, uv.y);
    float edge = minOf(min(uv, 1.0 - uv));
    // 枠帯の内側は同じ素材が続いても霜の判定にボクセルの読みが要らない。透明の外周枠は既存の面判定で付ける
    uint word = edge >= GLASS_SEAM_BAND ? glassSpriteWord(sprite, glassSpriteTexel(spriteUv)) : 0u;
    frosted = detail >= 0.5 && (word & GLASS_SPRITE_FROST) != 0u;
    vec2 slope = glassSurfaceTilt(word) * glassTextureFade(edge);
    if (flip) slope.x = -slope.x;
    float seam = GLASS_SEAM_BAND;
    if (mode >= 2) seam = glassSeamDistance(glassSeamConnections(cell, id, uv, pane, U, V, vec2(0.0)), uv);
    vec2 tilt = glassRealTilt(worldCell, face, uv, sprite, U, V, slope, seam, mode);
#else
    vec2 tilt = glassSurfaceTilt(worldCell, face, uv, 0, mode);
#endif
    return normalize(N - detail * (U * tilt.x + V * tilt.y));
}
#endif

vec2 glassPhotonTilt(ivec3 worldCell, int face, vec2 uv, int sprite, bool pane, vec3 U, vec3 V, float seam, const int mode) {
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    bool flip = pane && glassPaneSpriteFlipped(U);
    vec2 spriteUv = vec2(flip ? 1.0 - uv.x : uv.x, uv.y);
    float trim = glassTextureFade(minOf(min(uv, 1.0 - uv)));
    vec2 slope = trim > 0.0 ? glassSurfaceTilt(worldCell, face, spriteUv, sprite, 1) * trim : vec2(0.0);
    if (flip) slope.x = -slope.x;
    return glassRealTilt(worldCell, face, uv, sprite, U, V, slope, seam, mode);
#else
#ifdef GLASS_CAUSTIC_SPRITE
    if (pane && mode == 1) {
#if TRANSLUCENT_BLOCK_MATERIAL == 1
        return vec2(0.0);
#else
        bool flip = glassPaneSpriteFlipped(U);
        vec2 spriteUv = vec2(flip ? 1.0 - uv.x : uv.x, uv.y);
        vec2 tilt = glassSurfaceTilt(worldCell, face, spriteUv, sprite, mode);
        if (flip) tilt.x = -tilt.x;
        return tilt;
#endif
    }
#endif
#if TRANSLUCENT_BLOCK_MATERIAL == 1
    if (mode == 1) return vec2(0.0);
#endif
    return glassSurfaceTilt(worldCell, face, uv, sprite, mode);
#endif
}
#endif

#endif
