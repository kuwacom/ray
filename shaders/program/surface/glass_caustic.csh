// deferred_d: 曲げた光と真っすぐの光の差だけを受け面へ積む。元の色付き影や枠の影は影マップに残す
#define SSBO_LIGHT_BINS_WRITE
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/glass_sprite.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/caustic_photons.glsl"
//@include "/lib/surface/glass_tilt.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/caustic_source.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/surface/caustic_photons.glsl"
#include "/lib/surface/glass_tilt.glsl"
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
// x: 面の 16x16 の区画、y: 日の当たる面、z: 対象セル
const ivec3 workGroups = ivec3(4, 3, 64);

#ifdef GLASS_CAUSTIC
const float GLASS_CAUSTIC_PATH = 16.0;
const float GLASS_CAUSTIC_FADE = 4.0;
const float GLASS_CAUSTIC_RAY_INSET = 0.001;
const float GLASS_CAUSTIC_FINE_RANGE = 8.0;
shared uint glassSourceCode;
shared int glassSourceCutoff;

void selectGlassSource(uint index) {
    uint used = 0u;
    glassSourceCode = 0u;
    glassSourceCutoff = GLASS_CAUSTIC_RANGE;
    for (int ring = 0; ring < GLASS_CAUSTIC_RANGE; ring++) {
        uint count = lightBins.causticList[GLASS_CAUSTIC_RING_START + ring];
        // 金属と同じく、容量の境目の距離帯はまとめて外して atomics の到着順に依存させない
        if (used + count > uint(GLASS_CAUSTIC_CELLS)) {
            glassSourceCutoff = ring;
            break;
        }
        if (index >= used && index < used + count) {
            int start = GLASS_CAUSTIC_LIST_START + ring * GLASS_CAUSTIC_CELLS;
            glassSourceCode = 1u + lightBins.causticList[uint(start) + index - used];
        }
        used += count;
    }
}

// 真っすぐな線で続くガラスの外側まで進む。隣と接する内側には傾きを付けない
bool glassBlockExit(vec3 p, vec3 d, inout ivec3 cell, out vec3 q, out vec3 N, out int axis) {
    ivec3 stepDir = ivec3(greaterThanEqual(d, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(d), vec3(1e-7));
    vec3 edge = vec3(cell + max(stepDir, ivec3(0)));
    vec3 tMax = (edge - p) * vec3(stepDir) * tDelta;
    for (int i = 0; i < 3 * GLASS_CAUSTIC_RANGE; i++) {
        float t = minOf(tMax);
        if (t > GLASS_CAUSTIC_PATH) return false;
        axis = t == tMax.x ? 0 : (t == tMax.y ? 1 : 2);
        ivec3 nextCell = cell;
        nextCell[axis] += stepDir[axis];
        if (causticBlockId(nextCell) != BLOCK_GLASS) {
            q = p + d * t;
            N = vec3(0.0);
            N[axis] = float(stepDir[axis]);
            return true;
        }
        tMax[axis] += tDelta[axis];
        cell = nextCell;
    }
    return false;
}

vec2 glassFaceUv(vec3 p, ivec3 cell, vec3 U, vec3 V) {
    vec3 rel = p - vec3(cell) - 0.5;
    return vec2(dot(rel, U), dot(rel, V)) + 0.5;
}

vec3 glassBentDirection(vec3 d, ivec3 worldCell, int face, vec2 uv, vec3 U, vec3 V,
                       ivec3 exitWorld, int exitFace, vec2 exitUv, vec3 exitU, vec3 exitV) {
    vec2 a = glassSurfaceTilt(worldCell, face, uv);
    vec2 b = glassSurfaceTilt(exitWorld, exitFace, exitUv);
    vec3 dev = GLASS_CAUSTIC_STRENGTH * GLASS_IOR_DELTA * (a.x * U + a.y * V + b.x * exitU + b.y * exitV);
    return normalize(d + (dev - dot(dev, d) * d));
}

void main() {
    uint index = gl_WorkGroupID.z;
    if (index >= lightBins.causticList[GLASS_CAUSTIC_COUNT]) return;
    if (gl_LocalInvocationIndex == 0u) selectGlassSource(index);
    barrier();
    if (glassSourceCode == 0u || lightBins.glassSpriteReady == 0u) return;
    LightSample sun = getCelestialLight();
    if (maxOf(sun.irradiance) <= 0.0) return;
    int face = causticLitFace(sun.direction, int(gl_WorkGroupID.y));
    if (face < 0) return;

    uint code = glassSourceCode - 1u;
    ivec3 cell = ivec3(code & 1023u, (code >> 10u) & 1023u, code >> 20u);
    float distance = reflectorCausticSourceDistance(cell);
    uint groups = distance < GLASS_CAUSTIC_FINE_RANGE ? 2u : 1u;
    if (gl_WorkGroupID.x >= groups * groups) return;
    float cutoff = float(glassSourceCutoff);
    float weight = 1.0 - smoothstep(max(cutoff - GLASS_CAUSTIC_FADE, 0.0), cutoff, distance);
    vec3 N = reflectorFaceNormal(face);
    int front = causticBlockId(cell + ivec3(N));
    if (front == BLOCK_GLASS || reflectorCausticFullBlock(front)) return;

    int axis = reflectorFaceAxis(face);
    vec3 U, V;
    reflectorFaceBasis(axis, N[axis], U, V);
    float du = 1.0 / (16.0 * float(groups));
    vec2 uv = causticPhotonUv(groups, du);
    if (glassSpriteOpaque(uv)) return;
    vec3 p = vec3(cell) + 0.5 + 0.5 * N + (uv.x - 0.5) * U + (uv.y - 0.5) * V;
    vec3 d = -sun.direction;
    vec3 q, exitN;
    int exitAxis;
    ivec3 exitCell = cell;
    if (!glassBlockExit(p, d, exitCell, q, exitN, exitAxis)) return;
    vec3 exitU, exitV;
    reflectorFaceBasis(exitAxis, exitN[exitAxis], exitU, exitV);
    if (exitAxis == 1 && exitN.y < 0.0) exitV = -exitV;
    vec2 exitUv = glassFaceUv(q, exitCell, exitU, exitV);
    if (glassSpriteOpaque(exitUv)) return;
    float vis = causticIncidentVisibility(p, N);
    if (vis <= 0.0) return;

    ivec3 voxelOrigin = getCameraBlock() - VOXEL_HALF;
    ivec3 worldCell = voxelOrigin + cell;
    ivec3 exitWorld = voxelOrigin + exitCell;
    int exitFace = exitAxis * 2 + (exitN[exitAxis] < 0.0 ? 1 : 0);
    // 隣の光子も同じ出口の面で微分し、面の切り替わりを足跡の幅に混ぜない
    vec3 qu = causticOnPlane(p + U * du, d, exitAxis, q[exitAxis]);
    vec3 qv = causticOnPlane(p + V * du, d, exitAxis, q[exitAxis]);
    int entryFace = axis * 2 + (N[axis] < 0.0 ? 1 : 0);
    vec3 r = glassBentDirection(d, worldCell, entryFace, uv, U, V, exitWorld, exitFace, exitUv, exitU, exitV);
    if (all(equal(r, d))) return;
    vec3 ru = glassBentDirection(d, worldCell, entryFace, uv + vec2(du, 0.0), U, V, exitWorld, exitFace, glassFaceUv(qu, exitCell, exitU, exitV), exitU, exitV);
    vec3 rv = glassBentDirection(d, worldCell, entryFace, uv + vec2(0.0, du), U, V, exitWorld, exitFace, glassFaceUv(qv, exitCell, exitU, exitV), exitU, exitV);
    vec3 energy = vec3(dot(N, sun.direction) * du * du * vis * weight);

    // トレースも箱への積み込みも呼び出しを 1 か所にして、コンパイラで両経路に展開させない
    for (int k = 0; k < 2; k++) {
        bool straight = k == 0;
        vec3 ray = straight ? d : r;
        if (dot(ray, exitN) <= 0.0) continue;
        vec3 hv, hn;
        int hb;
        if (!traceVoxelRay(q - exitN * GLASS_CAUSTIC_RAY_INSET, ray, GLASS_CAUSTIC_PATH, hv, hn, hb)) continue;
        int a = reflectorCausticAxis(hn);
        if (a < 0 || !reflectorCausticFullBlock(hb)) continue;
        vec3 xu = causticOnPlane(qu, straight ? d : ru, a, hv[a]);
        vec3 xv = causticOnPlane(qv, straight ? d : rv, a, hv[a]);
        float path = length(hv - p);
        float fade = 1.0 - smoothstep(GLASS_CAUSTIC_PATH - GLASS_CAUSTIC_FADE, GLASS_CAUSTIC_PATH, path);
        causticDeposit(hv, hn, a, xu, xv, energy * fade, -ray, 2.0 * sun.angularSize * path, GLASS_CAUSTIC_STORAGE, straight);
    }
}
#else
void main() {}
#endif
