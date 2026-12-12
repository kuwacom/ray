/*
 * deferred_c (compute): 金属・鉱物の反射光のコースティクスの光子 (lib/surface/reflector_caustic.glsl、REFLECTOR_CAUSTIC)
 * floodfill (deferred) が作った金属・鉱物のセルの一覧の、光の当たる面ごとに光子 (テクセルあたり既定 4x4、決まった位置) を、
 * テクセルの傾き (reflectorFacet) の局所の法線で反射させ、ボクセルのレイで当たった受ける面のタイルに積む
 * 光源は天体 (太陽・月・End の平行光、REFLECTOR_CAUSTIC_SUN) と、セルの近くの点光源 (設置光源と手持ち光源、REFLECTOR_CAUSTIC_LAMPS)
 * ガラスも模様モードを選ぶと同じ光子の経路で反射する
 * 隣の光子が同じ受ける面に落ちる位置との差から、傾きのある足跡を積む。足跡が大きい (傾きが急に変わる所で光子の間が空く) 光子は粗い段へ。
 * 光子の間が空くと破線や点になった
 * surface モジュール (lib/surface)
 */
// このプログラムで書く SSBO (lib/buffers。ほかのプログラムでは readonly)
#define SSBO_LIGHT_BINS_WRITE
#define SSBO_LIGHT_BINS_TILES
#define TRACE_VOXEL_RAY_VISIBILITY
#define TRACE_RAY_FIRST_CELL
#define TRACE_REFLECTOR_GLASS_EDGE
#define TRACE_REFLECTOR_SOURCE_PLANE
#define CAUSTIC_REFLECTOR_WRITER
//@include "/lib/common/common.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/surface/glass_tilt.glsl"
//@include "/lib/surface/reflector_light.glsl"
//@include "/lib/surface/reflector_shape.glsl"
//@include "/lib/surface/caustic_deposit.glsl"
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
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/surface/glass_optics.glsl"
#include "/lib/surface/glass_tilt.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/surface/reflector_shape.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/surface/caustic_footprint.glsl"
#include "/lib/surface/caustic_lod.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/surface/caustic_deposit.glsl"
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
// x: 面の光子の 16x16 の区画、y: 光の当たる面の何番目か (6 面のうち最大 3)、z: 一覧の開始番号
#if REFLECTOR_CAUSTIC_PHOTONS == 256
const ivec3 workGroups = ivec3(256, 3, 64);
#elif REFLECTOR_CAUSTIC_PHOTONS == 128
const ivec3 workGroups = ivec3(64, 3, 64);
#else
const ivec3 workGroups = ivec3(16, 3, 64);
#endif

#ifdef REFLECTOR_CAUSTIC
#if defined REFLECTOR_CAUSTIC_SUN && defined HAS_SUN_SHADOWS
#define CAUSTIC_EMIT_SUN
#endif
const uint CAUSTIC_GROUPS_PER_SIDE = uint(REFLECTOR_CAUSTIC_PHOTONS / 16);
// 点光源から面の点までの距離の下限 (ブロック)。減衰を合わせる比 (D + d) / D を光源のすぐ前で発散させない
const float CAUSTIC_LAMP_NEAR = 0.05;
shared uint causticSourceCode;
shared float causticSourceCutoff;
#ifdef REFLECTOR_GLASS_CAUSTIC
shared bool causticPane;
shared uint causticPaneConnections;
shared uint causticGlassSide;
#else
const bool causticPane = false;
#endif
#ifdef REFLECTOR_CAUSTIC_LAMPS
/*
 * 点光源の光子は 1 辺の区画を半分 (面あたり 1/4) にする。光源の数だけ重さが増えるので天体より粗くし、光子の間は足跡が埋める
 * 遠い反射体の区画をさらに減らした版は、夜の多灯の場面で約 1 ms 重かった。足跡の箱が広がって受ける面のタイルの枠が増え、
 * ハッシュの探索 (積む所と deferred30 の読み) が伸びる見立て (切り分けは未確認)
 */
#if REFLECTOR_GLASS_CAUSTIC_MODE != 0
const uint CAUSTIC_LAMP_GROUPS_PER_SIDE = max(CAUSTIC_GROUPS_PER_SIDE / CAUSTIC_POINT_GRID_DIVISOR, 1u);
#else
const uint CAUSTIC_LAMP_GROUPS_PER_SIDE = CAUSTIC_GROUPS_PER_SIDE > 1u ? CAUSTIC_GROUPS_PER_SIDE / 2u : 1u;
#endif
/*
 * 面から光源への遮り: 面の中央と 4 隅 (CAUSTIC_LAMP_VIS_INSET) の 5 本を先に辿り、全部が通れば光子ごとのトレースを省き、全部が遮られれば面ごと捨てる。
 * 割れた面 (影の縁が面にかかる) だけ光子ごとに辿る
 */
const int CAUSTIC_LAMP_VIS_SAMPLES = 5;
const uint CAUSTIC_LAMP_VIS_ALL = (1u << uint(CAUSTIC_LAMP_VIS_SAMPLES)) - 1u;
const float CAUSTIC_LAMP_VIS_INSET = 0.4;
const uint CAUSTIC_LAMP_BLOCKED_SHIFT = 8u;
// 反射体ごとの点光源の枠: セルのビンの先頭 REFLECTOR_CAUSTIC_LIGHTS 個と両手
const int CAUSTIC_LAMP_SLOTS = REFLECTOR_CAUSTIC_LIGHTS + REFLECTOR_HANDS;
shared vec4 causticLampPos[CAUSTIC_LAMP_SLOTS];
shared vec4 causticLampColor[CAUSTIC_LAMP_SLOTS];
shared int causticLampCount;
shared uint causticLampHands;
// このグループの面 (gl_WorkGroupID.y) と、遮りの 5 本の結果 (通った bit と、CAUSTIC_LAMP_BLOCKED_SHIFT から遮られた bit)
shared int causticLampFace[CAUSTIC_LAMP_SLOTS];
shared uint causticLampVis[CAUSTIC_LAMP_SLOTS];
#endif

// 光の当たる面のうち gl_WorkGroupID.y 番目 (面の並びは reflectorFaceNormal)。点光源は面の平面より前にあれば当たる。無ければ -1
int causticLitFace(bool directional, vec3 lightDir, vec3 lampPos, vec3 center, ReflectorRect rect, int shape, int id) {
    float faceOffset = 0.5;
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (causticPane) faceOffset = GLASS_PANE_HALF_THICKNESS;
#endif
    int lit = 0;
    for (int f = 0; f < 6; f++) {
        vec3 fn = reflectorFaceNormal(f);
        int axis = reflectorFaceAxis(f);
        float offset = faceOffset;
        if (shape >= REFLECTOR_SHAPE_PANEL) {
            offset = (reflectorRectPlane(rect, axis, fn[axis]) - 0.5) * fn[axis];
            if (shape == REFLECTOR_SHAPE_BARS && axis != 1) {
                if (!reflectorBarHasFace(id, axis)) continue;
                offset = (reflectorBarPlane(id, axis) - 0.5) * fn[axis];
            }
        }
        float facing = directional ? dot(fn, lightDir) : dot(fn, lampPos - center) - offset;
        if (facing <= REFLECTOR_MIN_COS) continue;
#ifdef REFLECTOR_GLASS_CAUSTIC
        if (causticPane) {
            if (axis == 1 || glassPaneFaceWidth(glassPaneFace(causticPaneConnections, axis, fn[axis])) <= 0.0) continue;
        }
#endif
        if (lit == int(gl_WorkGroupID.y)) return f;
        lit++;
    }
    return -1;
}

#ifdef REFLECTOR_CAUSTIC_LAMPS
// 面全体の光源への線が手前の固体を通るときだけ、光子を出す前に除外する
bool causticPanelLampBlocked(ivec3 cell, ReflectorRect rect, int face, vec3 lampPos) {
    int axis = reflectorFaceAxis(face);
    float outward = reflectorFaceNormal(face)[axis];
    float plane = reflectorRectPlane(rect, axis, outward);
    if (plane == 0.0 || plane == 1.0) return false;
    float boundary = float(cell[axis]) + float(outward > 0.0);
    // 終点のセル自体は遮りに含めないので、手前の層の中に灯りがあれば棄却しない
    if ((lampPos[axis] - boundary) * outward <= 1.0) return false;
    ivec3 front = cell;
    front[axis] += int(outward);
    if (!reflectorCausticFullBlock(reflectorBlockId(front))) return false;
    float start = float(cell[axis]) + plane + outward * REFLECTOR_FACE_OFFSET;
    float t = (boundary - start) / (lampPos[axis] - start);
    // 角の丸めで隣に入る線も含め、投影した矩形と接する手前のセルが全部固体なら完全に遮られる
    const float margin = 1.0 / 1024.0;
    ivec3 lo = ivec3(floor(mix(vec3(cell) + rect.lo, lampPos, t) - margin));
    ivec3 hi = ivec3(floor(mix(vec3(cell) + rect.hi, lampPos, t) + margin));
    int u = (axis + 1) % 3, v = (axis + 2) % 3;
    if (hi[u] - lo[u] > 1 || hi[v] - lo[v] > 1) return false;
    ivec3 c = front;
    for (int j = lo[v]; j <= hi[v]; j++) {
        for (int i = lo[u]; i <= hi[u]; i++) {
            c[u] = i;
            c[v] = j;
            if (!reflectorCausticFullBlock(reflectorBlockId(c))) return false;
        }
    }
    return true;
}
#endif

ivec3 causticSourceCell(uint code) { return ivec3(code & 1023u, (code >> 10u) & 1023u, code >> 20u); }

void selectCausticSource(uint index, uint nearCount) {
    uint used = 0u;
    uint code = 0u;
    int first = 0;
    int end = REFLECTOR_CAUSTIC_RANGE;
    int cutoffSlot = REFLECTOR_CAUSTIC_CUTOFF;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    if (index >= nearCount) {
        index -= nearCount;
        first = REFLECTOR_CAUSTIC_RANGE;
        end = REFLECTOR_CAUSTIC_RANGE_END;
        cutoffSlot = REFLECTOR_CAUSTIC_FAR_CUTOFF;
    }
#endif
    int cutoff = end;
    for (int ring = first; ring < end; ring++) {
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
#ifdef REFLECTOR_GLASS_CAUSTIC
    causticPane = false;
    causticGlassSide = 0u;
    if (code != 0u) {
        ivec3 cell = causticSourceCell(code - 1u);
        int id = fetchVoxelBlockId(cell);
        if (glassCausticPane(id)) {
            causticPane = true;
            causticPaneConnections = glassPaneLinks(cell);
        }
        if (glassSpriteIndex(id) >= 0) causticGlassSide = glassCausticPhotonSide(reflectorCausticSourceDistance(cell), REFLECTOR_GLASS_CAUSTIC_MODE);
    }
#endif
    if (index == 0u && all(equal(gl_WorkGroupID.xy, uvec2(0u)))) lightBins.causticList[cutoffSlot] = uint(cutoff);
#ifdef REFLECTOR_CAUSTIC_LAMPS
    /*
     * 点光源: セルの近くの明るい設置光源 (reflectorCausticLampSlots。平面の経路 reflectorCausticLamp と同じ選び方なので二重に足さない)。
     * 手持ち光源はビンに入らないので後ろに足す
     */
    int lamps = 0;
    uint hands = 0u;
    if (code != 0u && REFLECTOR_BLOCKLIGHT_STRENGTH > 0.0) {
        int bin;
        int slots[REFLECTOR_CAUSTIC_LIGHTS];
        reflectorCausticLampSlots(causticSourceCell(code - 1u), bin, slots);
        for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS; j++) {
            if (slots[j] < 0) continue;
            LightInstance L = lightBinLight(bin, uint(slots[j]));
            causticLampPos[lamps] = L.posRadius;
            causticLampColor[lamps] = L.colorSize;
            lamps++;
        }
        for (int i = 0; i < REFLECTOR_HANDS; i++) {
            LightInstance L = reflectorHandLight(i == 0);
            if (maxOf(L.colorSize.rgb) <= 0.0) continue;
            hands |= 1u << uint(lamps);
            causticLampPos[lamps] = L.posRadius;
            causticLampColor[lamps] = L.colorSize;
            lamps++;
        }
    }
    causticLampCount = lamps;
    causticLampHands = hands;
#endif
}

// 着地が金属・鉱物なら 2 枚目で平面として返す。ガラスなどは既存の平面の経路 (reflectorLightAt) が受け持つ
#if defined REFLECTOR_REREFLECT && REFLECTOR_BOUNCES > 0
const int REFLECTOR_CAUSTIC_HOPS = 2;
#else
const int REFLECTOR_CAUSTIC_HOPS = 1;
#endif

ReflectorFacet causticFacet(int kind, int id, ivec3 cell, int face, vec2 uv, vec3 u, vec3 v, float seam) {
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (kind == REFLECTOR_KIND_GLASS || kind == REFLECTOR_KIND_PANE) {
        // 傾きは高さの勾配。反射の法線の接線成分は逆向き
        ivec3 worldCell = getCameraBlock() - VOXEL_HALF + cell;
        vec2 tilt = glassPhotonTilt(worldCell, face, uv, glassSpriteIndex(id), kind == REFLECTOR_KIND_PANE, u, v, seam, REFLECTOR_GLASS_CAUSTIC_MODE);
        return ReflectorFacet(-TRANSLUCENT_BLOCK_CAUSTIC_STRENGTH * tilt, 1.0);
    }
#endif
#ifdef REFLECTOR_FACET_PATTERN
    return reflectorFacet(kind, id, uv, 0.0);
#else
    return ReflectorFacet(vec2(0.0), 1.0);
#endif
}

// テクセルの傾きで決まる局所の法線
vec3 causticNormal(vec2 t, vec3 n, vec3 u, vec3 v) {
    return normalize(n + u * t.x + v * t.y);
}

struct CausticPhoton {
    vec3 q, o, r;
    vec3 N, U, V, ou, ov, Lu, Lv;
    vec2 uv, stepUv;
    vec3 incident;
    float cosI, cosN, bright;
    float lampDist, lampRadius, lampNear, discRadius;
    uint startShape;
    ivec2 pi;
    int face, facetFace;
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && defined REFLECTOR_GLASS_CAUSTIC && REFLECTOR_GLASS_CAUSTIC_MODE >= 2
    GlassSeam seam;
#endif
};

#ifdef REFLECTOR_CAUSTIC_LAMPS
struct CausticLampRay {
    vec3 from, to;
    uint flags;
    float skipEnd;
    bool trace;
};
#endif

/*
 * 光源 s (0 = 天体、1 から点光源の枠) の、このグループの面の光子を積む準備。天体と点光源で本文を 1 つにする (呼ぶ所ごとにトレースと積み込みが展開される)
 * 点光源: 光子ごとに光の来る向きが違い、隣の光子もそれぞれの向きで反射させるので、光源からの広がりも足跡に入る。
 * 面の点の照度は光源の減衰と片面の門、面から光源へのトレースの遮り
 */
bool prepareCausticPhoton(ivec3 cell, int id, int kind, int shape, ReflectorRect rect, uint lampGroups, int s, out CausticPhoton photon
#ifdef REFLECTOR_CAUSTIC_LAMPS
    , inout CausticLampRay ray
#endif
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    , int lodLevel
#endif
) {
    bool directional = s == 0;
    vec3 lightDir = vec3(0.0, 1.0, 0.0);
    vec3 sunIrr = vec3(0.0);
    float sunSize = 0.0;
    LightInstance lamp;
    lamp.posRadius = vec4(0.0);
    lamp.colorSize = vec4(0.0);
    uint groups = CAUSTIC_GROUPS_PER_SIDE;
#ifdef REFLECTOR_CAUSTIC_LAMPS
    bool hand = false;
    // 点光源の遮りを光子ごとに辿るか (面の 5 本が割れた時だけ)
    bool traceLamp = false;
#endif
    int face = -1;
    if (directional) {
#ifdef CAUSTIC_EMIT_SUN
        LightSample sun = getCelestialLight();
        lightDir = sun.direction;
        sunIrr = sun.irradiance * REFLECTOR_SUN_STRENGTH;
        sunSize = sun.angularSize * REFLECTOR_CAUSTIC_SUN_BLUR;
#endif
        if (maxOf(sunIrr) <= 0.0) return false;
    } else {
#ifdef REFLECTOR_CAUSTIC_LAMPS
        lamp.posRadius = causticLampPos[s - 1];
        lamp.colorSize = causticLampColor[s - 1];
        hand = ((causticLampHands >> uint(s - 1)) & 1u) != 0u;
        groups = lampGroups;
        face = causticLampFace[s - 1];
        uint vis = causticLampVis[s - 1];
        if ((vis >> CAUSTIC_LAMP_BLOCKED_SHIFT) == CAUSTIC_LAMP_VIS_ALL) return false;
        traceLamp = (vis & CAUSTIC_LAMP_VIS_ALL) != CAUSTIC_LAMP_VIS_ALL;
#endif
    }
    uint side = groups * 16u;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    side = causticLodSide(side, lodLevel);
    groups = (side + 15u) / 16u;
#endif
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (causticGlassSide != 0u) {
        uint sunSide = CAUSTIC_GROUPS_PER_SIDE * 16u;
    #if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
        sunSide = causticLodSide(sunSide, lodLevel);
    #endif
        sunSide = min(sunSide, causticGlassSide);
        side = directional ? sunSide : sunSide / CAUSTIC_POINT_GRID_DIVISOR;
        groups = (side + 15u) / 16u;
    }
#endif
    if (gl_WorkGroupID.x >= groups * groups) return false;
    vec3 center = vec3(cell) + 0.5;
    if (directional) face = causticLitFace(true, lightDir, vec3(0.0), center, rect, shape, id);
    if (face < 0) return false;
    vec3 N = reflectorFaceNormal(face);
    int axis = reflectorFaceAxis(face);
    if (shape == REFLECTOR_SHAPE_BARS) rect = reflectorRect(id, shape, axis);
    float facePos = reflectorRectPlane(rect, axis, N[axis]);
    // 面の前が固体・反射体なら面は隠れている (reflectorProbe の手前のセルと同じ判定)
    ivec3 front = cell + ivec3(N);
    int frontId = BLOCK_AIR;
    if (!causticPane && (facePos == 0.0 || facePos == 1.0)) {
        frontId = reflectorBlockId(front);
        if (reflectorCausticFullBlock(frontId)) return false;
#ifdef REFLECTOR_GLASS_CAUSTIC
        if (kind == REFLECTOR_KIND_GLASS && isGlassOrIceCube(frontId)) return false;
#endif
    }

    vec3 U, V;
    reflectorFaceBasis(axis, N[axis], U, V);
    // 歪みを決める面番号と底面の向きは、ガラスの透過側とそろえる
    int facetFace = axis * 2 + (N[axis] < 0.0 ? 1 : 0);
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (kind == REFLECTOR_KIND_GLASS && N.y < 0.0) V = -V;
#endif
    ivec2 pi = ivec2(gl_WorkGroupID.x % groups, gl_WorkGroupID.x / groups) * 16 + ivec2(gl_LocalInvocationID.xy);
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0 || defined REFLECTOR_GLASS_CAUSTIC
    if (any(greaterThanEqual(uvec2(pi), uvec2(side)))) return false;
#endif
    float du = 1.0 / float(side);
    vec2 uv = (vec2(pi) + 0.5) * du;
    vec2 stepUv = vec2(du);
    float faceOffset = 0.5;
    if (shape >= REFLECTOR_SHAPE_PANEL) {
        vec3 hi = rect.hi - 0.5;
        vec3 lo = rect.lo - 0.5;
        vec2 size = vec2(dot(abs(U), hi - lo), dot(abs(V), hi - lo));
        uv = 0.5 + vec2(dot(U, lo + hi), dot(V, lo + hi)) * 0.5 + (uv - 0.5) * size;
        stepUv *= size;
        faceOffset = (facePos - 0.5) * N[axis];
    }
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (causticPane) {
        GlassPaneFace pane = glassPaneFace(causticPaneConnections, axis, N[axis]);
        if (U.x + U.z < 0.0) pane.bounds = 1.0 - pane.bounds.yx;
        float width = glassPaneFaceWidth(pane);
        uv.x = glassPaneFaceSample(pane, uv.x, width);
        stepUv.x *= width;
        faceOffset = GLASS_PANE_HALF_THICKNESS;
    }
#endif
    vec3 q = center + faceOffset * N + (uv.x - 0.5) * U + (uv.y - 0.5) * V;
    if (shape != REFLECTOR_SHAPE_CUBE && shape != REFLECTOR_SHAPE_PLATE && !reflectorFaceMask(id, shape, axis, N[axis], q - vec3(cell), rect)) return false;
#ifdef REFLECTOR_GLASS_CAUSTIC
    // 板と接する幅だけ出射しない。残りの面積で光束を再正規化しない
    if (kind == REFLECTOR_KIND_GLASS && glassContactAt(frontId, front, axis, q)) return false;
#endif
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && defined REFLECTOR_GLASS_CAUSTIC && REFLECTOR_GLASS_CAUSTIC_MODE >= 2
    GlassSeam connections = GlassSeam(uv, bvec3(false));
    if (kind == REFLECTOR_KIND_GLASS || causticPane) connections = glassSeamConnections(cell, id, uv, causticPane, U, V, stepUv);
    float seam = glassSeamDistance(connections, uv);
#else
    const float seam = 0.0;
#endif
    ReflectorFacet f = causticFacet(kind, id, cell, facetFace, uv, U, V, seam);
    if (f.bright <= 0.0) return false;
    vec3 n = causticNormal(f.tilt, N, U, V);
    // 隣の光子の線 (足跡)。同じ面の上の u, v に 1 つ先
    vec3 ou = q + U * stepUv.x;
    vec3 ov = q + V * stepUv.y;
    vec3 L = lightDir;
    vec3 Lu = lightDir;
    vec3 Lv = lightDir;
    float lampDist = 0.0;
    if (!directional) {
        lampDist = length(lamp.posRadius.xyz - q);
        if (lampDist >= lamp.posRadius.w) return false;
        L = normalize(lamp.posRadius.xyz - q);
        Lu = normalize(lamp.posRadius.xyz - ou);
        Lv = normalize(lamp.posRadius.xyz - ov);
    }
    float cosI = dot(n, L);
    float cosN = dot(N, L);
    if (cosI <= 0.0 || cosN <= 0.0) return false;
#if REFLECTOR_CAUSTIC_STRENGTH == 100
    vec3 r = reflect(-L, n);
#else
    // 元の入射角で反射率を評価し、光子の着地点を動かす量だけを変える
    const float contrast = REFLECTOR_CAUSTIC_STRENGTH / 100.0;
    vec3 r = reflect(-L, causticNormal(f.tilt * contrast, N, U, V));
#endif
    if (dot(r, N) <= REFLECTOR_MIN_COS) return false;
    vec3 o = q + N * reflectorFaceTraceOffset(shape, axis);
    // 入射と出射の両方が板の表側へ進むと分かっている。セル内に残るときにも、その板の箱を引き直さない
    uint startShape = shape == REFLECTOR_SHAPE_PANEL && all(equal(ivec3(floor(o)), cell)) ? TRACE_SKIP_START_SHAPE : 0u;
    // 面の点の照度 (光源の色・強さ込み)。タイルは照度 x 露出で持つ (reflectorCausticUnit)
    vec3 incident = vec3(0.0);
    // 光源の見かけの半径 (ラジアン)。足跡の最小の幅
    float discRadius = sunSize;
    float lampNear = max(lampDist, CAUSTIC_LAMP_NEAR);
    if (directional) {
#ifdef CAUSTIC_EMIT_SUN
        vec3 qPlayer = voxelToPlayer(q);
        incident = sunIrr * (reflectorSunVisibility(qPlayer, N, true) * getCloudShadow(qPlayer));
#endif
    } else {
        incident = lamp.colorSize.rgb * (lightFalloff(lampDist, lamp.posRadius.w) * lightEmissionGate(lamp, q) * REFLECTOR_BLOCKLIGHT_STRENGTH);
        if (maxOf(incident) <= 0.0) return false;
#ifdef REFLECTOR_CAUSTIC_LAMPS
        if (traceLamp) {
            float skipEnd;
            uint flags = reflectorLampTraceFlags(lamp, hand, skipEnd) | TRACE_GLASS_EDGE | startShape;
            ray = CausticLampRay(o, lamp.posRadius.xyz, flags, skipEnd, true);
        }
#endif
        discRadius = lightSourceSize(lamp) / lampNear;
    }
    photon = CausticPhoton(q, o, r, N, U, V, ou, ov, Lu, Lv, uv, stepUv, incident, cosI, cosN, f.bright,
                            lampDist, lamp.posRadius.w, lampNear, discRadius, startShape, pi, face, facetFace
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && defined REFLECTOR_GLASS_CAUSTIC && REFLECTOR_GLASS_CAUSTIC_MODE >= 2
                            , connections
#endif
    );
    return true;
}

void emitCausticPhoton(ivec3 cell, int id, int kind, float sourceWeight, int s, CausticPhoton p
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    , int lodLevel
#endif
) {
    vec3 incident = p.incident;
    if (maxOf(incident) <= 0.0) return;
    vec3 q = p.q, o = p.o, r = p.r, ou = p.ou, ov = p.ov;
    vec3 U = p.U, V = p.V;
    vec3 N = p.N;
    vec2 stepUv = p.stepUv;
    vec2 uvU = p.uv + vec2(stepUv.x, 0.0);
    vec2 uvV = p.uv + vec2(0.0, stepUv.y);
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && defined REFLECTOR_GLASS_CAUSTIC && REFLECTOR_GLASS_CAUSTIC_MODE >= 2
    float seamU = glassSeamDistance(p.seam, uvU);
    float seamV = glassSeamDistance(p.seam, uvV);
#else
    const float seamU = 0.0;
    const float seamV = 0.0;
#endif
    vec2 tiltU = causticFacet(kind, id, cell, p.facetFace, uvU, U, V, seamU).tilt;
    vec2 tiltV = causticFacet(kind, id, cell, p.facetFace, uvV, U, V, seamV).tilt;
#if REFLECTOR_CAUSTIC_STRENGTH != 100
    const float contrast = REFLECTOR_CAUSTIC_STRENGTH / 100.0;
    tiltU *= contrast;
    tiltV *= contrast;
#endif
    vec3 ru = reflect(-p.Lu, causticNormal(tiltU, N, U, V));
    vec3 rv = reflect(-p.Lv, causticNormal(tiltV, N, U, V));
    vec3 e = reflectorReflectance(kind, id, cell, p.cosI) * incident * (p.cosN * stepUv.x * stepUv.y * p.bright * reflectorCausticUnit());
    // 点光源は届く距離の残りまで。鏡像の距離 (光源 -> 面 -> 受ける面) が届く距離を越えると平面の経路も 0
    bool directional = s == 0;
    float maxPath = directional ? REFLECTOR_CAUSTIC_DISTANCE : min(REFLECTOR_CAUSTIC_DISTANCE, p.lampRadius - p.lampDist);
    float falloffAtFace = directional ? 1.0 : lightFalloff(p.lampDist, p.lampRadius);
    float path = 0.0;
    for (int hop = 0; hop < REFLECTOR_CAUSTIC_HOPS; hop++) {
        vec3 hv, hn, transmit;
        int hb;
        uint traceFlags = reflectorTraceFlags() | TRACE_GLASS_EDGE | (hop == 0 ? p.startShape : 0u);
        if (!traceVoxelRayWithVisibility(o, r, maxPath - path, traceFlags, transmit, hv, hn, hb)) return;
        int a = reflectorCausticAxis(hn);
        if (a < 0 || !reflectorCausticFullBlock(hb)) return;
        path += length(hv - q);
        float pathWeight = reflectorCausticPathWeight(path);
        if (pathWeight <= 0.0) return;
        /*
         * 点光源の光子の広がりは逆二乗 ((D + d) / D)^2 で、平面の経路は鏡像の距離の減衰 lightFalloff(D + d) を使う。
         * 着いた所で比を掛けて、平面の帯と同じ明るさにそろえる (lightFalloff は遠くを持ち上げた形で、逆二乗より緩い)
         */
        float spread = directional ? 1.0 : lightFalloff(p.lampDist + path, p.lampRadius) / falloffAtFace * sqr((p.lampNear + path) / p.lampNear);
        vec3 xu = causticOnPlane(ou, ru, a, hv[a]);
        vec3 xv = causticOnPlane(ov, rv, a, hv[a]);
        float weight = sourceWeight * pathWeight * voxelEdgeFade(hv, REFLECTOR_VOLUME_FADE) * spread;
        e *= transmit;
        if (maxOf(e) <= 0.0) return;
        uint photonSeed = 0u;
#if REFLECTOR_CAUSTIC_PHOTONS > 64 || REFLECTOR_CAUSTIC_LOD_LEVELS > 0
        uvec3 worldCell = uvec3(getCameraBlock() - VOXEL_HALF + cell);
        uint sourceSeed = pcgHash(worldCell.x ^ pcgHash(worldCell.y ^ pcgHash(worldCell.z)));
        photonSeed = pcgHash(sourceSeed ^ (uint(p.face + 6 * s) << 16u) ^ (uint(p.pi.y) << 8u) ^ uint(p.pi.x));
#endif
        causticDeposit(hv, hn, a, xu, xv, e * weight, -r, 2.0 * p.discRadius * path, photonSeed CAUSTIC_BLUR_ARG(kind) CAUSTIC_LOD_ARG);
        if (hop + 1 == REFLECTOR_CAUSTIC_HOPS) break;

        int hitKind = reflectorKind(hb);
        if (hitKind != REFLECTOR_KIND_METAL && hitKind != REFLECTOR_KIND_GEM && hitKind != REFLECTOR_KIND_GLOSSY) break;
        ivec3 hitCell = ivec3(floor(hv - hn * REFLECTOR_CAUSTIC_INSET));
        if (reflectorShape(hb) == REFLECTOR_SHAPE_CUTOUT && !reflectorFaceMask(hb, REFLECTOR_SHAPE_CUTOUT, a, hn[a], hv - vec3(hitCell), ReflectorRect(vec3(0.0), vec3(1.0)))) break;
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

struct CausticSource {
    ivec3 cell;
    int id;
    int kind;
    int shape;
    ReflectorRect rect;
    float sourceWeight;
    uint lampGroups;
    int sources;
    int level;
    float blend;
};

#ifdef REFLECTOR_CAUSTIC_LAMPS
CausticLampRay prepareCausticLampSample(CausticSource src, int s, int k) {
    if (s < causticLampCount) {
        LightInstance lamp;
        lamp.posRadius = causticLampPos[s];
        lamp.colorSize = causticLampColor[s];
        vec3 center = vec3(src.cell) + 0.5;
        int face = causticLitFace(false, vec3(0.0), lamp.posRadius.xyz, center, src.rect, src.shape, src.id);
        if (k == 0) {
            if (face >= 0 && src.shape == REFLECTOR_SHAPE_PANEL && causticPanelLampBlocked(src.cell, src.rect, face, lamp.posRadius.xyz)) face = -1;
            causticLampFace[s] = face;
        }
        // 5 本で抜きや薄板の遮蔽を近似すると、残った細い面の影を誤る
        if (face >= 0 && src.shape == REFLECTOR_SHAPE_CUBE) {
            vec3 N = reflectorFaceNormal(face);
            vec3 U, V;
            reflectorFaceBasis(reflectorFaceAxis(face), N[reflectorFaceAxis(face)], U, V);
            vec2 corner = k == 0 ? vec2(0.0) : vec2((k & 1) == 0 ? -1.0 : 1.0, k < 3 ? -1.0 : 1.0) * CAUSTIC_LAMP_VIS_INSET;
            float faceOffset = 0.5;
#ifdef REFLECTOR_GLASS_CAUSTIC
            if (causticPane) {
                int axis = reflectorFaceAxis(face);
                GlassPaneFace pane = glassPaneFace(causticPaneConnections, axis, N[axis]);
                if (U.x + U.z < 0.0) pane.bounds = 1.0 - pane.bounds.yx;
                corner.x = glassPaneFaceSample(pane, corner.x + 0.5, glassPaneFaceWidth(pane)) - 0.5;
                faceOffset = GLASS_PANE_HALF_THICKNESS;
            }
#endif
            vec3 p = center + (faceOffset + REFLECTOR_FACE_OFFSET) * N + corner.x * U + corner.y * V;
            float skipEnd;
            uint flags = reflectorLampTraceFlags(lamp, ((causticLampHands >> uint(s)) & 1u) != 0u, skipEnd) | TRACE_GLASS_EDGE;
            return CausticLampRay(p, lamp.posRadius.xyz, flags, skipEnd, true);
        }
    }
    return CausticLampRay(vec3(0.0), vec3(0.0), 0u, 0.0, false);
}
#endif

/*
 * 反射体 index を選び、このグループが積む光子の組の数 (段を混ぜる時は 2 倍) を返す。0 なら積まない
 * 光子の本文 (emitCausticPhoton) は main の 1 本のループの 1 か所だけから呼ぶ (反射体のループの中に光源のループを入れるとリンクが重くなる)
 */
int prepareCausticSource(uint index, uint nearCount, out CausticSource src) {
    if (gl_LocalInvocationIndex == 0u) selectCausticSource(index, nearCount);
    barrier();
    if (causticSourceCode == 0u) return 0;
    ivec3 cell = causticSourceCell(causticSourceCode - 1u);
    float distance = reflectorCausticSourceDistance(cell);
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    CausticLod lod = causticLod(distance, float(REFLECTOR_CAUSTIC_RANGE));
    uint finerGroups = (causticLodSide(CAUSTIC_GROUPS_PER_SIDE * 16u, lod.level) + 15u) / 16u;
    if (gl_WorkGroupID.x >= finerGroups * finerGroups) return 0;
#endif
    int id = fetchVoxelBlockId(cell);
    int kind = reflectorKind(id);
    int shape = reflectorShape(id);
    ReflectorRect rect = reflectorRect(id, shape, 1);
    float sourceWeight = reflectorCausticSourceWeight(distance, causticSourceCutoff);
    int sources = 1;
    uint lampGroups = 0u;
#ifdef REFLECTOR_CAUSTIC_LAMPS
    lampGroups = CAUSTIC_LAMP_GROUPS_PER_SIDE;
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (causticGlassSide != 0u) {
        uint lampSide = min(causticGlassSide, CAUSTIC_GROUPS_PER_SIDE * 16u) / CAUSTIC_POINT_GRID_DIVISOR;
        lampGroups = (lampSide + 15u) / 16u;
    }
#endif
    // 点光源の区画のグループだけが、面の 5 本の判定を集める共有のマスクを初期化する
    if (gl_WorkGroupID.x < lampGroups * lampGroups) {
        sources += causticLampCount;
        uint t = gl_LocalInvocationIndex;
        if (t < uint(CAUSTIC_LAMP_SLOTS)) causticLampVis[t] = 0u;
        barrier();
    }
#endif
    src = CausticSource(cell, id, kind, shape, rect, sourceWeight, lampGroups, sources, 0, 0.0);
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    src.level = lod.level;
    src.blend = lod.blend;
    // 段を別ループにすると展開で光子の重い本文が複製されるので、光源と同じループに入れる
    return lod.blend > 0.0 ? 2 * sources : sources;
#else
    return sources;
#endif
}
#endif

void main() {
#ifdef REFLECTOR_CAUSTIC
    if (gl_WorkGroupID.x >= CAUSTIC_GROUPS_PER_SIDE * CAUSTIC_GROUPS_PER_SIDE) return;
    uint nearCount = min(lightBins.causticList[REFLECTOR_CAUSTIC_COUNT], uint(REFLECTOR_CAUSTIC_CELLS));
    uint count = nearCount;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    count += min(lightBins.causticList[REFLECTOR_CAUSTIC_FAR_COUNT], uint(REFLECTOR_CAUSTIC_CELLS));
#endif
    uint index = gl_WorkGroupID.z;
    if (index >= count) return;
    CausticSource src;
    int entries = 0;
    bool prepared = false;
    // 反射体と光源 (段) を 1 本のループで回す。光源の数は共有メモリの値なのでループは展開されず、本文は 1 つ。
    // 準備と遮りのトレースも 1 か所だけにし、面の試射と光子で同じトレースを使う
    for (int entry = 0; ; entry++) {
        if (entry >= entries) {
            if (prepared) {
    #if REFLECTOR_CAUSTIC_CELLS <= 64 && REFLECTOR_CAUSTIC_LOD_LEVELS == 0
                break;
    #else
                // 上限を上げた時だけ同じグループを再利用し、既定で空のグループを増やさない
                barrier();
                index += gl_NumWorkGroups.z;
                if (index >= count) break;
    #endif
            }
            prepared = true;
            entries = prepareCausticSource(index, nearCount, src);
            entry = -1;
    #ifdef REFLECTOR_CAUSTIC_LAMPS
            if (entries > 0 && gl_WorkGroupID.x < src.lampGroups * src.lampGroups) entry = -2;
    #endif
            continue;
        }
        int s = entry;
        float weight = src.sourceWeight;
    #if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
        bool coarse = entry >= src.sources;
        weight *= coarse ? src.blend : 1.0 - src.blend;
        s = coarse ? entry - src.sources : entry;
        int lodLevel = src.level + int(coarse);
    #endif
        CausticPhoton photon;
        bool emit = false;
    #ifdef REFLECTOR_CAUSTIC_LAMPS
        bool testingFace = entry < 0;
        int sampleSource = int(gl_LocalInvocationIndex) / CAUSTIC_LAMP_VIS_SAMPLES;
        int samplePoint = int(gl_LocalInvocationIndex) % CAUSTIC_LAMP_VIS_SAMPLES;
        CausticLampRay ray = CausticLampRay(vec3(0.0), vec3(0.0), 0u, 0.0, false);
        if (testingFace) ray = prepareCausticLampSample(src, sampleSource, samplePoint);
        else
    #endif
        emit = prepareCausticPhoton(src.cell, src.id, src.kind, src.shape, src.rect, src.lampGroups, s, photon
    #ifdef REFLECTOR_CAUSTIC_LAMPS
            , ray
    #endif
            CAUSTIC_LOD_ARG);
    #ifdef REFLECTOR_CAUSTIC_LAMPS
        vec3 vis = vec3(1.0);
        if (ray.trace) vis = traceVisibilityNear(ray.from, ray.to, ray.flags, 0.5, 0.0, ray.skipEnd);
        if (testingFace) {
            if (ray.trace) {
                if (minOf(vis) >= 1.0) atomicOr(causticLampVis[sampleSource], 1u << uint(samplePoint));
                else if (maxOf(vis) <= 0.0) atomicOr(causticLampVis[sampleSource], 1u << (CAUSTIC_LAMP_BLOCKED_SHIFT + uint(samplePoint)));
            }
            // 光子が面の判定を読む前に、全スレッドの試射を終える
            barrier();
            continue;
        }
        if (ray.trace) photon.incident *= vis;
    #endif
        if (emit) emitCausticPhoton(src.cell, src.id, src.kind, weight, s, photon CAUSTIC_LOD_ARG);
    }
#endif
}
