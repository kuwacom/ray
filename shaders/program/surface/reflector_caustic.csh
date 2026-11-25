/*
 * deferred_c (compute): 金属・鉱物の反射光のコースティクスの光子 (lib/surface/reflector_caustic.glsl、REFLECTOR_CAUSTIC)
 * floodfill (deferred) が作った金属・鉱物のセルの一覧の、日の当たる面ごとに光子 (テクセルあたり最大 4x4、決まった位置) を、
 * テクセルの傾き (reflectorFacet) の局所の法線で反射させ、ボクセルのレイで当たった受ける面のタイルに積む
 * 光子ごとに隣の光子が同じ受ける面に落ちる位置との差を足跡にして箱で積む。足跡が大きい (傾きが急に変わる所で光子の間が空く) 光子は粗い段へ。
 * 光子の間が空くと破線や点になった (.work/reflcaustic526/offline.png)
 * surface モジュール (lib/surface)
 */
// このプログラムで書く SSBO (lib/buffers。ほかのプログラムでは readonly)
#define SSBO_LIGHT_BINS_WRITE
#define TRACE_VOXEL_RAY_VISIBILITY
//@include "/lib/common/common.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/surface/reflector_light.glsl"
//@include "/lib/surface/caustic_photons.glsl"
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
#include "/lib/common/constants.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/common.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/images.glsl"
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
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/caustic_source.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/surface/caustic_photons.glsl"
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
// x: 面の光子の 16x16 の区画、y: 日の当たる面の何番目か (±x ±z +y のうち最大 3)、z: 一覧の開始番号
const ivec3 workGroups = ivec3(16, 3, 64);

#if defined REFLECTOR_CAUSTIC && defined HAS_SUN_SHADOWS && defined REFLECTOR_FACET_PATTERN
const uint CAUSTIC_GROUPS_PER_SIDE = uint(REFLECTOR_CAUSTIC_PHOTONS / 16);
shared uint causticSourceCode;
shared float causticSourceCutoff;

void selectCausticSource(uint index) {
    uint used = 0u;
    uint code = 0u;
    int cutoff = REFLECTOR_CAUSTIC_RANGE;
    for (int ring = 0; ring < REFLECTOR_CAUSTIC_RANGE; ring++) {
        uint count = lightBins.causticList[REFLECTOR_CAUSTIC_RING_START + ring];
        // 容量の境目の帯を丸ごと外せば、同じ距離の反射体が実行順で入れ替わらない
        if (used + count > uint(REFLECTOR_CAUSTIC_CELLS)) {
            cutoff = ring;
            break;
        }
        if (index >= used && index < used + count) {
            int start = REFLECTOR_CAUSTIC_LIST_START + ring * REFLECTOR_CAUSTIC_CELLS;
            code = 1u + lightBins.causticList[uint(start) + index - used];
        }
        used += count;
    }
    causticSourceCode = code;
    causticSourceCutoff = float(cutoff);
    if (index == 0u && all(equal(gl_WorkGroupID.xy, uvec2(0u)))) lightBins.causticList[REFLECTOR_CAUSTIC_CUTOFF] = uint(cutoff);
}

// 着地が金属・鉱物なら 2 枚目で平面として返す。ガラスなどは既存の平面の経路 (reflectorLightAt) が受け持つ
#if defined REFLECTOR_REREFLECT && REFLECTOR_BOUNCES > 0
const int REFLECTOR_CAUSTIC_HOPS = 2;
#else
const int REFLECTOR_CAUSTIC_HOPS = 1;
#endif

// テクセルの傾きで決まる局所の法線
vec3 causticNormal(int kind, int id, vec2 uv, vec3 n, vec3 u, vec3 v) {
    vec2 t = reflectorFacet(kind, id, uv, 0.0).tilt;
    return normalize(n + u * t.x + v * t.y);
}

void emitCausticSource(uint index) {
    if (gl_LocalInvocationIndex == 0u) selectCausticSource(index);
    barrier();
    if (causticSourceCode == 0u) return;
    LightSample sun = getCelestialLight();
    if (maxOf(sun.irradiance) <= 0.0) return;
    vec3 L = sun.direction;
    int face = causticLitFace(L, int(gl_WorkGroupID.y));
    if (face < 0) return;
    uint code = causticSourceCode - 1u;
    ivec3 cell = ivec3(code & 1023u, (code >> 10u) & 1023u, code >> 20u);
    int id = fetchVoxelBlockId(cell);
    int kind = reflectorKind(id);
    float sourceWeight = reflectorCausticSourceWeight(cell, causticSourceCutoff);
    vec3 N = reflectorFaceNormal(face);
    int axis = reflectorFaceAxis(face);
    // 面の前が固体・反射体なら面は隠れている (reflectorProbe の手前のセルと同じ判定)
    int fid = reflectorBlockId(cell + ivec3(N));
    if (reflectorCausticFullBlock(fid)) return;

    vec3 U, V;
    reflectorFaceBasis(axis, N[axis], U, V);
    float du = 1.0 / float(REFLECTOR_CAUSTIC_PHOTONS);
    vec2 uv = causticPhotonUv(CAUSTIC_GROUPS_PER_SIDE, du);
    vec3 q = vec3(cell) + 0.5 + 0.5 * N + (uv.x - 0.5) * U + (uv.y - 0.5) * V;
    ReflectorFacet f = reflectorFacet(kind, id, uv, 0.0);
    vec3 n = normalize(N + U * f.tilt.x + V * f.tilt.y);
    float cosI = dot(n, L);
    if (cosI <= 0.0) return;
    vec3 r = reflect(-L, n);
    if (dot(r, N) <= REFLECTOR_MIN_COS) return;
    float vis = causticIncidentVisibility(q, N);
    if (vis <= 0.0 || f.bright <= 0.0) return;
    // 隣の光子の線 (足跡)。同じ面の上の u, v に 1 つ先
    vec3 ou = q + U * du;
    vec3 ov = q + V * du;
    vec3 ru = reflect(-L, causticNormal(kind, id, uv + vec2(du, 0.0), N, U, V));
    vec3 rv = reflect(-L, causticNormal(kind, id, uv + vec2(0.0, du), N, U, V));
    // 天体の色・全体の強さを受光時に掛け、暗い月でも蓄積の刻みを保つ
    vec3 e = reflectorReflectance(kind, id, cell, cosI) * (dot(N, L) * du * du * f.bright * vis);
    vec3 o = q + N * REFLECTOR_FACE_OFFSET;
    float path = 0.0;
    for (int hop = 0; hop < REFLECTOR_CAUSTIC_HOPS; hop++) {
        vec3 hv, hn, transmit;
        int hb;
        if (!traceVoxelRayWithVisibility(o, r, REFLECTOR_CAUSTIC_DISTANCE - path, reflectorTraceFlags(), transmit, hv, hn, hb)) return;
        int a = reflectorCausticAxis(hn);
        if (a < 0 || !reflectorCausticFullBlock(hb)) return;
        path += length(hv - q);
        float pathWeight = reflectorCausticPathWeight(path);
        if (pathWeight <= 0.0) return;
        vec3 xu = causticOnPlane(ou, ru, a, hv[a]);
        vec3 xv = causticOnPlane(ov, rv, a, hv[a]);
        float weight = sourceWeight * pathWeight * voxelEdgeFade(hv, REFLECTOR_VOLUME_FADE);
        e *= transmit;
        if (maxOf(e) <= 0.0) return;
        causticDeposit(hv, hn, a, xu, xv, e * weight, -r, 2.0 * sun.angularSize * path, REFLECTOR_CAUSTIC_STORAGE, false);
        if (hop + 1 == REFLECTOR_CAUSTIC_HOPS) break;

        int hitKind = reflectorKind(hb);
        if (hitKind != REFLECTOR_KIND_METAL && hitKind != REFLECTOR_KIND_GEM) break;
        ivec3 hitCell = ivec3(floor(hv - hn * REFLECTOR_CAUSTIC_INSET));
        e *= reflectorReflectance(hitKind, hb, hitCell, dot(-r, hn));
        r = reflect(r, hn);
        ru = reflect(ru, hn);
        rv = reflect(rv, hn);
        q = hv;
        o = hv + hn * REFLECTOR_FACE_OFFSET;
        ou = xu;
        ov = xv;
    }
}
#endif

void main() {
#if defined REFLECTOR_CAUSTIC && defined HAS_SUN_SHADOWS && defined REFLECTOR_FACET_PATTERN
    if (REFLECTOR_SUN_STRENGTH <= 0.0 || gl_WorkGroupID.x >= CAUSTIC_GROUPS_PER_SIDE * CAUSTIC_GROUPS_PER_SIDE) return;
    uint count = min(lightBins.causticList[REFLECTOR_CAUSTIC_COUNT], uint(REFLECTOR_CAUSTIC_CELLS));
    uint index = gl_WorkGroupID.z;
    #if REFLECTOR_CAUSTIC_CELLS <= 64
    if (index < count) emitCausticSource(index);
    #else
    // 上限を上げた時だけ同じグループを再利用し、既定で空のグループを増やさない
    for (; index < count; index += gl_NumWorkGroups.z) {
        emitCausticSource(index);
        barrier();
    }
    #endif
#endif
}
