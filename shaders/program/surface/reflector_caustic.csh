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
//@include "/lib/surface/reflector_caustic.glsl"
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
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/light/hand_light.glsl"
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
#include "/lib/surface/reflector_light.glsl"
#include "/lib/surface/reflector_caustic.glsl"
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

// 足跡 (テクセル) がこれより大きい光子は粗い段へ。粗い段の足跡の上限 (粗いテクセル)
const float REFLECTOR_CAUSTIC_FINE_MAX = 3.0;
const float REFLECTOR_CAUSTIC_COARSE_MAX = 6.0;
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

// 線 (o, d) と軸 a の面 (座標 plane) の交点。平行か後ろなら遠くの点 (足跡が粗い段の上限になる)
vec3 causticOnPlane(vec3 o, vec3 d, int a, float plane) {
    float t = abs(d[a]) > 1e-4 ? (plane - o[a]) / d[a] : -1.0;
    return o + d * (t > 0.0 ? t : 1e3);
}

// 隣のセルで補間するときにだけビンをまたぐので、面に沿った端のセルでは隣のビンにも印を付ける
void markCausticTile(ivec3 cell, int axis) {
    ivec3 pad = ivec3(notEqual(ivec3(0, 1, 2), ivec3(axis)));
    ivec3 first = max(cell - pad, ivec3(0)) / REFLECTOR_NEAR_BIN;
    ivec3 last = min((cell + pad) / REFLECTOR_NEAR_BIN, REFLECTOR_NEAR_GRID - 1);
    for (int z = first.z; z <= last.z; z++) {
        for (int y = first.y; y <= last.y; y++) {
            for (int x = first.x; x <= last.x; x++) {
                int word = REFLECTOR_NEAR_SET + reflectorNearWord(ivec3(x, y, z));
                atomicOr(lightBins.reflectorNearBits[word], 1u << uint(x & 31));
            }
        }
    }
}

// 受ける面の枠を探し、無ければ空きを取る。取れなければ -1
int causticClaim(ivec3 cell, int axis, bool positive) {
    if (!isInVoxelVolume(cell)) return -1;
    uint key = reflectorCausticKey(cell, axis, positive);
    uint h = reflectorCausticHash(key);
    for (int i = 0; i < REFLECTOR_CAUSTIC_SLOTS; i++) {
        int base = int((h + uint(i)) & uint(REFLECTOR_CAUSTIC_SLOTS - 1)) * REFLECTOR_CAUSTIC_STRIDE;
        uint prev = atomicCompSwap(lightBins.causticTiles[base], 0u, key);
        if (prev == 0u) markCausticTile(cell, axis);
        if (prev == 0u || prev == key) return base;
    }
    atomicOr(lightBins.causticList[REFLECTOR_CAUSTIC_OVERFLOW], 1u);
    return -1;
}

/*
 * 受ける面の点 hv (法線 hn) に光子 e (天体光に対する面照度 x 面積の比) を積む。xu / xv: 隣の光子の同じ面の上の位置
 * 足跡の箱がタイルの外へ出た分は、同じ平面の露出したとなりのセルへ。鏡面用の方向は光が届く各タイルに残す
 */
void causticDeposit(vec3 hv, vec3 hn, int axis, vec3 xu, vec3 xv, vec3 e, vec3 toLight, float discWidth) {
    bool positive = hn[axis] > 0.0;
    ivec3 cell = ivec3(floor(hv - hn * REFLECTOR_CAUSTIC_INSET));
    int ua = (axis + 1) % 3;
    int va = (axis + 2) % 3;
    vec2 c = vec2(hv[ua] - float(cell[ua]), hv[va] - float(cell[va])) * 16.0;
    vec2 w = vec2(abs(xu[ua] - hv[ua]) + abs(xv[ua] - hv[ua]), abs(xu[va] - hv[va]) + abs(xv[va] - hv[va]));
    vec2 slope = vec2(toLight[ua], toLight[va]) / max(abs(toLight[axis]), REFLECTOR_MIN_COS);
    w = max(w, discWidth * sqrt(1.0 + slope * slope)) * 16.0;
    bool coarse = max(w.x, w.y) > REFLECTOR_CAUSTIC_FINE_MAX;
    int size = coarse ? 4 : 16;
    int offset = coarse ? REFLECTOR_CAUSTIC_COARSE : REFLECTOR_CAUSTIC_HEAD;
    if (coarse) {
        c *= 0.25;
        w = clamp(w * 0.25, vec2(1.0), vec2(REFLECTOR_CAUSTIC_COARSE_MAX));
    } else {
        w = max(w, vec2(1.0));
    }
    // テクセルの面積 (細かい段 1/256、粗い段 1/16 ブロック^2) で割って照度に
    vec3 add = e * (float(size * size) * REFLECTOR_CAUSTIC_FIXED);
    float directionWeight = luminance(e) * (256.0 * REFLECTOR_CAUSTIC_FIXED);
    vec2 lo = c - 0.5 * w;
    vec2 hi = c + 0.5 * w;
    ivec2 i0 = ivec2(floor(lo));
    ivec2 i1 = ivec2(ceil(hi)) - 1;
    ivec2 t0 = ivec2(floor(vec2(i0) / float(size)));
    ivec2 t1 = ivec2(floor(vec2(i1) / float(size)));
    uvec2 oct = uvec2(octEncode(toLight) * 255.0 + 0.5);
    for (int ty = t0.y; ty <= t1.y; ty++) {
        for (int tx = t0.x; tx <= t1.x; tx++) {
            ivec2 tile = ivec2(tx, ty);
            ivec3 tc = cell;
            tc[ua] += tx;
            tc[va] += ty;
            bool samePlane = tile == ivec2(0) || (reflectorCausticFullBlock(reflectorBlockId(tc)) &&
                                                  !reflectorCausticFullBlock(reflectorBlockId(tc + ivec3(hn))));
            if (!samePlane) continue;
            ivec2 start = tile * size;
            vec2 a = max(lo, vec2(start));
            vec2 b = min(hi, vec2(start + size));
            // どのテクセルも固定小数点で 0 に丸まる足跡に、タイルの枠を使わない
            vec2 maxShare = min(b - a, vec2(1.0)) / w;
            if (maxOf(add) * maxShare.x * maxShare.y < 0.5) continue;
            int base = causticClaim(tc, axis, positive);
            if (base < 0) continue;
            vec2 share = (b - a) / w;
            uint lum = uint(clamp(directionWeight * share.x * share.y, 1.0, 65535.0));
            atomicMax(lightBins.causticTiles[base + 1], (lum << 16u) | (oct.y << 8u) | oct.x);
            ivec2 first = max(i0, start);
            ivec2 last = min(i1, start + size - 1);
            for (int j = first.y; j <= last.y; j++) {
                float ob = (min(hi.y, float(j + 1)) - max(lo.y, float(j))) / w.y;
                for (int i = first.x; i <= last.x; i++) {
                    float oa = (min(hi.x, float(i + 1)) - max(lo.x, float(i))) / w.x;
                    uvec3 v = uvec3(add * (oa * ob) + 0.5);
                    ivec2 t = ivec2(i, j) - start;
                    int idx = base + offset + (t.y * size + t.x) * 3;
                    if (v.r > 0u) atomicAdd(lightBins.causticTiles[idx], v.r);
                    if (v.g > 0u) atomicAdd(lightBins.causticTiles[idx + 1], v.g);
                    if (v.b > 0u) atomicAdd(lightBins.causticTiles[idx + 2], v.b);
                }
            }
        }
    }
}

void emitCausticSource(uint index) {
    if (gl_LocalInvocationIndex == 0u) selectCausticSource(index);
    barrier();
    if (causticSourceCode == 0u) return;
    LightSample sun = getCelestialLight();
    if (maxOf(sun.irradiance) <= 0.0) return;
    vec3 L = sun.direction;
    // 日の当たる面のうち gl_WorkGroupID.y 番目 (面の並びは reflectorFaceNormal)
    int face = -1;
    int lit = 0;
    for (int f = 0; f < 5; f++) {
        if (dot(reflectorFaceNormal(f), L) <= REFLECTOR_MIN_COS) continue;
        if (lit == int(gl_WorkGroupID.y)) {
            face = f;
            break;
        }
        lit++;
    }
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
    ivec2 pi = ivec2(gl_WorkGroupID.x % CAUSTIC_GROUPS_PER_SIDE, gl_WorkGroupID.x / CAUSTIC_GROUPS_PER_SIDE) * 16 + ivec2(gl_LocalInvocationID.xy);
    float du = 1.0 / float(REFLECTOR_CAUSTIC_PHOTONS);
    vec2 uv = (vec2(pi) + 0.5) * du;
    vec3 q = vec3(cell) + 0.5 + 0.5 * N + (uv.x - 0.5) * U + (uv.y - 0.5) * V;
    ReflectorFacet f = reflectorFacet(kind, id, uv, 0.0);
    vec3 n = normalize(N + U * f.tilt.x + V * f.tilt.y);
    float cosI = dot(n, L);
    if (cosI <= 0.0) return;
    vec3 r = reflect(-L, n);
    if (dot(r, N) <= REFLECTOR_MIN_COS) return;
    vec3 qPlayer = voxelToPlayer(q);
    float vis = reflectorSunVisibility(qPlayer, N) * getCloudShadow(qPlayer);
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
        causticDeposit(hv, hn, a, xu, xv, e * weight, -r, 2.0 * sun.angularSize * path);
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
