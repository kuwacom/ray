// deferred8: 曲げた光と真っすぐの光の差だけを受け面へ積む。元の色付き影や枠の影は影マップ・直接光のレイに残す
#define SSBO_LIGHT_BINS_WRITE
#define SSBO_LIGHT_BINS_TILES
#define TRACE_VOXEL_RAY_VISIBILITY
#define TRACE_GLASS_PATH_LENGTH
#define GLASS_CAUSTIC_LAMP_WRITER
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_refract.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/glass_sprite.glsl"
//@include "/lib/light/glass_coat.glsl"
//@include "/lib/light/hand_light.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/caustic_footprint.glsl"
//@include "/lib/surface/caustic_photons.glsl"
//@include "/lib/surface/glass_caustic_geometry.glsl"
//@include "/lib/surface/glass_optics.glsl"
//@include "/lib/surface/glass_tilt.glsl"
//@include "/lib/surface/reflector_light.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    //@include "/lib/common/glass_transfer.glsl"
#endif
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
#include "/lib/common/color.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/phase.glsl"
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
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/surface/caustic_footprint.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/caustic_source.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/surface/glass_caustic.glsl"
#include "/lib/surface/caustic_photons.glsl"
#include "/lib/surface/glass_caustic_geometry.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/surface/glass_optics.glsl"
#include "/lib/surface/glass_tilt.glsl"
#include "/lib/surface/reflector_shape.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/reflector_light.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0
#endif
// END GENERATED includes

// x: 面の 16x16 の区画、y: 光の当たる面、z: 対象セル
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 0
// 既定の天体光は、全ての窓に使える密度に抑える
#if TRANSLUCENT_BLOCK_CAUSTIC_RESOLUTION >= 64
layout(local_size_x = 16, local_size_y = 16) in;
#else
layout(local_size_x = 8, local_size_y = 8) in;
#endif
const ivec3 workGroups = ivec3(1, 3, 64);
#else
layout(local_size_x = 16, local_size_y = 16) in;
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 1
const ivec3 workGroups = ivec3(16, 3, 64);
#else
const ivec3 workGroups = ivec3(4, 3, 64);
#endif
#endif

#ifdef GLASS_CAUSTIC
const float GLASS_CAUSTIC_PATH = 16.0;
const float GLASS_CAUSTIC_FADE = 4.0;
const float GLASS_CAUSTIC_RAY_INSET = 0.001;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
// 水の集光と同じ実寸の視直径。空に描く円盤の倍率で集光の強さを変えない
const float GLASS_CAUSTIC_CELESTIAL_DIAMETER = radians(0.53);
#endif
const uint GLASS_PHOTON_GROUP_SIDE = gl_WorkGroupSize.x;
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 0
// 広く連続する氷の水底では、同じ面模様の細かい積み込みを全セルで繰り返さない
const uint ICE_CAUSTIC_PHOTON_SIDE_BITS = 2u;
#endif
shared uint glassSourceCode;
shared int glassSourceCutoff;
#ifdef GLASS_CAUSTIC_LAMPS
const float GLASS_CAUSTIC_LAMP_NEAR = 0.05;
const int GLASS_CAUSTIC_LAMP_SLOTS = REFLECTOR_CAUSTIC_LIGHTS + REFLECTOR_HANDS;
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 1
const uint GLASS_LAMP_MAX_GROUPS = 4u;
#else
const uint GLASS_LAMP_MAX_GROUPS = 1u;
#endif
shared LightInstance glassLamps[GLASS_CAUSTIC_LAMP_SLOTS];
shared int glassLampCount;
shared uint glassLampHands;
#endif

ivec3 glassSourceCell(uint code) { return ivec3(code & 1023u, (code >> 10u) & 1023u, code >> 20u); }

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
#ifdef GLASS_CAUSTIC_LAMPS
    int count = 0;
    uint hands = 0u;
    if (glassSourceCode != 0u && gl_WorkGroupID.x < GLASS_LAMP_MAX_GROUPS) {
        int bin;
        int slots[REFLECTOR_CAUSTIC_LIGHTS];
        reflectorCausticLampSlots(glassSourceCell(glassSourceCode - 1u), bin, slots);
        for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS; j++) {
            if (slots[j] >= 0) glassLamps[count++] = lightBinLight(bin, uint(slots[j]));
        }
        // 手持ち光源はビンに入らないので別枠にする
        for (int j = 0; j < REFLECTOR_HANDS; j++) {
            LightInstance lamp = reflectorHandLight(j == 0);
            if (maxOf(lamp.colorSize.rgb) <= 0.0) continue;
            hands |= 1u << uint(count);
            glassLamps[count++] = lamp;
        }
    }
    glassLampCount = count;
    glassLampHands = hands;
#endif
}

bool glassPhotonCube(int id) {
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    // 遮光ガラスは同じ塊に連結せず、出口の後の遮蔽物として扱う
    return id == BLOCK_ICE || (isGlassBlock(id) && id != BLOCK_TINTED_GLASS);
#else
    return glassCausticSpriteIndex(id) >= 0 && !glassCausticPane(id);
#endif
}

// 真っすぐな線で続くガラスの外側まで進む。隣と接する内側には傾きを付けない
bool glassBlockExit(vec3 p, vec3 d, float maxPath, bool tint, inout vec3 segmentTint, inout ivec3 cell, out vec3 q, out vec3 N, out int axis) {
    ivec3 stepDir = ivec3(greaterThanEqual(d, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(d), vec3(1e-7));
    vec3 edge = vec3(cell + max(stepDir, ivec3(0)));
    vec3 tMax = (edge - p) * vec3(stepDir) * tDelta;
#if TRANSLUCENT_BLOCK_MATERIAL > 0 && defined GLASS_CAUSTIC_LAMPS
    int currentId = tint ? fetchVoxelBlockId(cell) : BLOCK_AIR;
    float entryT = 0.0;
#endif
    for (int i = 0; i < 3 * GLASS_CAUSTIC_RANGE; i++) {
        float t = minOf(tMax);
        if (t > maxPath) return false;
#if TRANSLUCENT_BLOCK_MATERIAL > 0 && defined GLASS_CAUSTIC_LAMPS
#ifdef RAY_GLASS_COAT_ACTIVE
        if (tint && t > entryT) {
            if (i > 0) segmentTint *= glassCoatTransmittance(currentId);
            segmentTint *= pow(floodCellTransmittance(currentId), vec3(t - entryT));
        }
#else
        if (tint && t > entryT) segmentTint *= pow(floodCellTransmittance(currentId), vec3(t - entryT));
#endif
#endif
        axis = t == tMax.x ? 0 : (t == tMax.y ? 1 : 2);
        ivec3 nextCell = cell;
        nextCell[axis] += stepDir[axis];
        int id = causticBlockId(nextCell);
        if (!glassPhotonCube(id)) {
            q = p + d * t;
            N = vec3(0.0);
            N[axis] = float(stepDir[axis]);
            return true;
        }
        tMax[axis] += tDelta[axis];
        cell = nextCell;
#ifdef GLASS_CAUSTIC_LAMPS
    #if TRANSLUCENT_BLOCK_MATERIAL > 0
        currentId = id;
        entryT = t;
    #else
        if (tint) segmentTint *= floodCellTransmittance(id);
    #endif
#endif
    }
    return false;
}

vec2 glassFaceUv(vec3 p, ivec3 cell, vec3 U, vec3 V) {
    vec3 rel = p - vec3(cell) - 0.5;
    return vec2(dot(rel, U), dot(rel, V)) + 0.5;
}

struct GlassPhotonFace {
    ivec3 worldCell;
    int sprite;
    int face;
    vec3 U;
    vec3 V;
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && TRANSLUCENT_BLOCK_CAUSTIC_MODE >= 2
    GlassSeam seam;
#endif
};

vec3 glassFaceSlope(GlassPhotonFace f, vec2 uv, bool pane) {
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0 && TRANSLUCENT_BLOCK_MATERIAL != 2 && TRANSLUCENT_BLOCK_CAUSTIC_MODE == 1
    if (f.sprite < 0) return vec3(0.0);
#endif
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && TRANSLUCENT_BLOCK_CAUSTIC_MODE >= 2
    float seam = glassSeamDistance(f.seam, uv);
#else
    const float seam = 0.0;
#endif
    vec2 tilt = glassPhotonTilt(f.worldCell, f.face, uv, f.sprite, pane, f.U, f.V, seam, TRANSLUCENT_BLOCK_CAUSTIC_MODE);
    return tilt.x * f.U + tilt.y * f.V;
}

#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0 && TRANSLUCENT_BLOCK_CAUSTIC_MODE == 2
float glassConvexPower(GlassPhotonFace f, vec2 uv) {
    // 凸レンズの公称焦点は厚さ 1 のガラスの出口から測る。厚い塊では同じ曲率のまま焦点が動く
    const float halfOpticalThickness = 0.5 / GLASS_IOR;
    const float focus = TRANSLUCENT_BLOCK_CAUSTIC_LENS_FOCUS;
    const float lensScale = 2.0 * focus / (focus + halfOpticalThickness
        + sqrt(focus * focus + halfOpticalThickness * halfOpticalThickness));
    float strength = lensScale / (2.0 * focus * GLASS_IOR_DELTA);
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    strength *= smoothstep(GLASS_SURFACE_EDGE, GLASS_SEAM_BAND, glassSeamDistance(f.seam, uv));
#endif
    return strength;
}
#endif

#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 2
mat3 glassPhotonSlopes(GlassPhotonFace face, vec2 uv, vec2 uvU, vec2 uvV, bool pane) {
    // 見た目の細かな凹凸で光束全体を曲げ、足跡の変形は凸レンズの曲率で求める
    vec2 detail = glassPhotonTilt(face.worldCell, face.face, uv, face.sprite, pane, face.U, face.V, 0.0, 0);
    float power = glassConvexPower(face, uv);
    mat2x3 basis = mat2x3(face.U, face.V);
    vec3 slope = basis * (detail - power * (uv - 0.5));
    return mat3(slope, slope - power * (basis * (uvU - uv)), slope - power * (basis * (uvV - uv)));
}

vec3 glassPhotonRefract(vec3 d, vec3 N, float eta, vec3 slope, const bool leaving) {
    vec3 bumped = normalize(N - TRANSLUCENT_BLOCK_CAUSTIC_STRENGTH * slope);
#else
vec3 glassPhotonRefract(vec3 d, vec3 N, float eta, GlassPhotonFace face, vec2 uv, bool pane, const bool leaving) {
    vec3 bumped = normalize(N - TRANSLUCENT_BLOCK_CAUSTIC_STRENGTH * glassFaceSlope(face, uv, pane));
#endif
    // refract は入射側を向く法線を取る。かすめた側が凹凸で反転したら幾何の面を使う
    if (leaving) {
        bumped = -bumped;
        N = -N;
    }
    return refract(d, dot(d, bumped) < 0.0 ? bumped : N, eta);
}
#else
vec3 glassBentDirection(vec3 d, bool pane, GlassPhotonFace entry, vec2 uv, GlassPhotonFace exit, vec2 exitUv) {
    vec3 dev = TRANSLUCENT_BLOCK_CAUSTIC_STRENGTH * GLASS_IOR_DELTA * (glassFaceSlope(entry, uv, pane) + glassFaceSlope(exit, exitUv, pane));
    // レイのトレースで正規化するので、ここでは平らな場合は d と厳密に同じままにする
    return d + (dev - dot(dev, d) * d);
}
#endif

void emitGlassPhoton(ivec3 cell, int id, int sprite, uint sunGroups, float weight, LightSample sun, int s) {
    bool directional = s == 0;
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 0
#if TRANSLUCENT_BLOCK_CAUSTIC_RESOLUTION > 16
    uint sideBits = id == BLOCK_ICE ? ICE_CAUSTIC_PHOTON_SIDE_BITS : 3u;
    // 近くの平面は光子の足跡自体も細くし、細かい受光マスに模様が残るようにする
    if (reflectorCausticSourceDistance(cell) < 8.0) {
#if TRANSLUCENT_BLOCK_CAUSTIC_RESOLUTION >= 64
        sideBits++;
#else
        if (id == BLOCK_ICE) sideBits++;
#endif
    }
#else
    uint sideBits = id == BLOCK_ICE ? ICE_CAUSTIC_PHOTON_SIDE_BITS : uint(findMSB(GLASS_PHOTON_GROUP_SIDE));
#endif
    uint side = 1u << sideBits;
    uint lane = gl_LocalInvocationIndex;
    if (lane >= side * side) return;
#else
    uint side = GLASS_PHOTON_GROUP_SIDE * sunGroups;
#ifdef GLASS_CAUSTIC_LAMPS
    if (!directional) side /= CAUSTIC_POINT_GRID_DIVISOR;
#endif
    uint groups = max(side / GLASS_PHOTON_GROUP_SIDE, 1u);
    if (gl_WorkGroupID.x >= groups * groups || any(greaterThanEqual(gl_LocalInvocationID.xy, uvec2(side)))) return;
#endif
    vec3 center = vec3(cell) + 0.5;
    vec3 L = sun.direction;
    // 入射の影は影マップが持つが、出射もエンティティで遮らないと影の中に模様を積んでしまう
    uint traceFlags = TRACE_TINT | (blockLightTraceFlags() & (TRACE_ENTITIES | TRACE_PLAYER));
    bool tint = false;
    LightInstance lamp = LightInstance(vec4(0.0), vec4(0.0));
    float skipEnd = 0.0;
    if (directional) {
        if (maxOf(sun.irradiance) <= 0.0) return;
    }
#ifdef GLASS_CAUSTIC_LAMPS
    else {
        lamp = glassLamps[s - 1];
        L = lamp.posRadius.xyz - center;
        traceFlags = blockLightTraceFlags();
        tint = (traceFlags & TRACE_TINT) != 0u;
        skipEnd = lightEntitySkip(lamp);
#ifdef HAND_LIGHT
        if (((glassLampHands >> uint(s - 1)) & 1u) != 0u) {
            if (firstPersonCamera) traceFlags &= ~TRACE_PLAYER;
#ifdef ENTITY_TRI_OCCLUSION
            skipEnd = HAND_TRI_SELF_SKIP;
#else
            if (!firstPersonCamera) skipEnd = HAND_THIRD_PERSON_SELF_SKIP;
#endif
        }
#endif
    }
#endif
#ifdef GLASS_CAUSTIC_PANES
    bool pane = glassCausticPane(id);
#else
    const bool pane = false;
#endif
    GlassPaneFace paneFace = GlassPaneFace(vec2(0.0, 1.0), false);
    int front = BLOCK_AIR;
    int axis;
    vec3 N;
#ifdef GLASS_CAUSTIC_PANES
    if (pane) {
        if (gl_WorkGroupID.y >= 2u) return;
        axis = int(gl_WorkGroupID.y) * 2;
        if (abs(L[axis]) <= (directional ? CAUSTIC_TRANSMISSION_MIN_COS : GLASS_PANE_HALF_THICKNESS)) return;
        N = vec3(0.0);
        N[axis] = sign(L[axis]);
        paneFace = glassPaneFace(glassPaneLinks(cell), axis, N[axis]);
        if (glassPaneFaceWidth(paneFace) <= 0.0) return;
    } else
#endif
    {
        int face = causticLitFace(L, int(gl_WorkGroupID.y), directional);
        if (face < 0) return;
        axis = glassCausticFaceAxis(face);
        N = glassCausticFaceNormal(face);
        front = causticBlockId(cell + ivec3(N));
        if (front == BLOCK_TINTED_GLASS || glassPhotonCube(front) || reflectorCausticFullBlock(front)) return;
    }
    vec3 U, V;
    glassCausticFaceBasis(axis, N[axis], U, V);
    if (N.y < 0.0) V = -V;
    float du = 1.0 / float(side);
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 0
    vec2 uv = (vec2(lane & (side - 1u), lane >> sideBits) + 0.5) * du;
#else
    vec2 uv = causticPhotonUv(groups, du);
#endif
    float span = glassPaneFaceWidth(paneFace);
    if (pane && U.x + U.z < 0.0) paneFace.bounds = 1.0 - paneFace.bounds.yx;
    uv.x = glassPaneFaceSample(paneFace, uv.x, span);
    vec3 p = center + (pane ? GLASS_PANE_HALF_THICKNESS : 0.5) * N + (uv.x - 0.5) * U + (uv.y - 0.5) * V;
    vec3 pu = p + U * (du * span);
    vec3 pv = p + V * du;
    vec3 d = -sun.direction;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    if (directional && front == BLOCK_WATER && d.y < 0.0) d = -waterRefractLightDir(sun.direction);
#endif
    vec3 dU = d;
    vec3 dV = d;
    float lampDist = 0.0;
    float lampNear = 0.0;
    float maxPath = GLASS_CAUSTIC_PATH;
    float discRadius = sun.angularSize;
    vec3 incident = vec3(1.0);
    vec3 segmentTint = vec3(1.0);
#ifdef GLASS_CAUSTIC_LAMPS
    if (!directional) {
        lampDist = length(p - lamp.posRadius.xyz);
        if (lampDist >= lamp.posRadius.w) return;
        d = (p - lamp.posRadius.xyz) / lampDist;
        dU = normalize(pu - lamp.posRadius.xyz);
        dV = normalize(pv - lamp.posRadius.xyz);
        lampNear = max(lampDist, GLASS_CAUSTIC_LAMP_NEAR);
        maxPath = min(maxPath, lamp.posRadius.w - lampDist);
        discRadius = lightSourceSize(lamp) / lampNear;
        incident = lamp.colorSize.rgb * (lightEmissionGate(lamp, p) * getExposure());
#ifdef RAY_GLASS_COAT_ACTIVE
        incident *= glassCoatTransmittance(id);
#endif
        if (maxOf(incident) <= 0.0) return;
#if TRANSLUCENT_BLOCK_MATERIAL == 0
        if (tint) segmentTint = floodCellTransmittance(id);
#endif
    }
#endif
    if (directional) {
        float vis = causticIncidentVisibility(p);
        if (vis <= 0.0) return;
        incident *= vis;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        if (front == BLOCK_WATER && sun.direction.y > 0.0) incident *= sun.direction.y / -d.y;
#endif
#ifdef SHADOW_COLORED
        // 影マップは入射面 1 層の透過率を持つので、同じ色を差し引いて曲げた先へ移す
    #if TRANSLUCENT_BLOCK_MATERIAL > 0
        bool clearGlass = id == BLOCK_GLASS || id == BLOCK_GLASS_PANE;
        incident *= (1.0 - glassCoreScatter(clearGlass)) * glassDirectTransmission(id, floodCellTransmittance(id), saturate(dot(N, -d)), glassThickness(id, N.y));
    #else
        if (id != BLOCK_GLASS && id != BLOCK_GLASS_PANE) incident *= min(applySaturation(floodCellTransmittance(id), SHADOW_COLORED_SATURATION), 1.0);
    #endif
#endif
    }
#ifdef GLASS_CAUSTIC_LAMPS
    else {
        vec3 vis = traceVisibilityNear(p + N * GLASS_CAUSTIC_RAY_INSET, lamp.posRadius.xyz, traceFlags, 0.5, 0.0, skipEnd);
        incident *= vis;
        if (maxOf(incident) <= 0.0) return;
    }
#endif

    ivec3 voxelOrigin = getCameraBlock() - VOXEL_HALF;
    ivec3 worldCell = voxelOrigin + cell;
    int entryFace = axis * 2 + (N[axis] < 0.0 ? 1 : 0);
    vec2 entryStep = vec2(du * span, du);
    vec2 uvU = uv + vec2(entryStep.x, 0.0);
    vec2 uvV = uv + vec2(0.0, entryStep.y);
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && TRANSLUCENT_BLOCK_CAUSTIC_MODE >= 2
    GlassSeam entrySeam = glassSeamConnections(cell, id, uv, pane, U, V, entryStep);
    GlassPhotonFace entry = GlassPhotonFace(worldCell, sprite, entryFace, U, V, entrySeam);
#else
    GlassPhotonFace entry = GlassPhotonFace(worldCell, sprite, entryFace, U, V);
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
    float ior = glassOpticalIor(id);
    float etaIn = (front == BLOCK_WATER ? WATER_IOR : 1.0) / ior;
#endif

    // トレースも足跡の積み込みも呼び出しを 1 か所にして、コンパイラで両経路に展開させない
    for (int k = 0; k < 2; k++) {
        bool straight = k == 0;
        vec3 ray = d, rayU = dU, rayV = dV;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        float outsideIor = 1.0;
        if (!straight) {
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 2
            mat3 slopes = glassPhotonSlopes(entry, uv, uvU, uvV, pane);
            ray = glassPhotonRefract(d, N, etaIn, slopes[0], false);
            if (dot(ray, N) >= 0.0) continue;
            rayU = glassPhotonRefract(dU, N, etaIn, slopes[1], false);
            rayV = glassPhotonRefract(dV, N, etaIn, slopes[2], false);
#else
            ray = glassPhotonRefract(d, N, etaIn, entry, uv, pane, false);
            if (dot(ray, N) >= 0.0) continue;
            rayU = glassPhotonRefract(dU, N, etaIn, entry, uvU, pane, false);
            rayV = glassPhotonRefract(dV, N, etaIn, entry, uvV, pane, false);
#endif
        }
#endif
        vec3 q, exitN;
        int exitAxis;
        ivec3 exitCell = cell;
        vec3 pathTint = segmentTint;
#ifdef GLASS_CAUSTIC_PANES
        if (pane) {
            // 上下の細い縁から出る経路はラスタライズした影のままにし、模様の補正は縦面同士だけにする
            if (!glassPaneExit(p, ray, maxPath, tint, pathTint, exitCell, q, exitN, exitAxis) || exitAxis == 1) continue;
        } else
#endif
        if (!glassBlockExit(p, ray, maxPath, tint, pathTint, exitCell, q, exitN, exitAxis)) continue;
        // 隣の光子も同じ出口の面で微分し、面の切り替わりを足跡の幅に混ぜない
        vec3 qu = causticOnPlane(pu, rayU, exitAxis, q[exitAxis]);
        vec3 qv = causticOnPlane(pv, rayV, exitAxis, q[exitAxis]);
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        if (!straight)
#endif
        {
            vec3 exitU, exitV;
            glassCausticFaceBasis(exitAxis, exitN[exitAxis], exitU, exitV);
            if (exitAxis == 1 && exitN.y < 0.0) exitV = -exitV;
            vec2 exitUv = glassFaceUv(q, exitCell, exitU, exitV);
            vec2 exitUvU = glassFaceUv(qu, exitCell, exitU, exitV);
            vec2 exitUvV = glassFaceUv(qv, exitCell, exitU, exitV);
            int exitId = exitCell == cell ? id : fetchVoxelBlockId(exitCell);
            int exitSprite = exitCell == cell ? sprite : glassSpriteIndex(exitId);
            ivec3 exitWorld = voxelOrigin + exitCell;
            int exitFace = exitAxis * 2 + (exitN[exitAxis] < 0.0 ? 1 : 0);
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && TRANSLUCENT_BLOCK_CAUSTIC_MODE >= 2
            // 着地の足跡は同じ面で測るので、隣の光子ごとにボクセルの接続を引き直さない
            vec2 exitReach = max(abs(exitUvU - exitUv), abs(exitUvV - exitUv));
            GlassSeam exitSeam = glassSeamConnections(exitCell, exitId, exitUv, pane, exitU, exitV, exitReach);
            GlassPhotonFace exit = GlassPhotonFace(exitWorld, exitSprite, exitFace, exitU, exitV, exitSeam);
#else
            GlassPhotonFace exit = GlassPhotonFace(exitWorld, exitSprite, exitFace, exitU, exitV);
#endif
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
            int outside = pane ? BLOCK_AIR : causticBlockId(exitCell + ivec3(exitN));
            outsideIor = outside == BLOCK_WATER ? WATER_IOR : 1.0;
            float etaOut = ior / outsideIor;
            // 出口では法線の向きだけ逆にし、凹凸は同じ面から求める
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 2
            mat3 slopes = glassPhotonSlopes(exit, exitUv, exitUvU, exitUvV, pane);
            ray = glassPhotonRefract(ray, exitN, etaOut, slopes[0], true);
            rayU = glassPhotonRefract(rayU, exitN, etaOut, slopes[1], true);
            rayV = glassPhotonRefract(rayV, exitN, etaOut, slopes[2], true);
#else
            ray = glassPhotonRefract(ray, exitN, etaOut, exit, exitUv, pane, true);
            rayU = glassPhotonRefract(rayU, exitN, etaOut, exit, exitUvU, pane, true);
            rayV = glassPhotonRefract(rayV, exitN, etaOut, exit, exitUvV, pane, true);
#endif
#else
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 1
            if (lightBinsGlass.glassSpriteScale[exitSprite] == 0u) return;
#endif
            vec3 r = glassBentDirection(d, pane, entry, uv, exit, exitUv);
            vec3 ru = glassBentDirection(dU, pane, entry, uvU, exit, exitUvU);
            vec3 rv = glassBentDirection(dV, pane, entry, uvV, exit, exitUvV);
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 1
            if (r == d && ru == dU && rv == dV) return;
#endif
            if (!straight) {
                ray = r;
                rayU = ru;
                rayV = rv;
            }
#endif
        }
        if (dot(ray, exitN) <= 0.0) continue;
        vec3 energy = incident * pathTint * (dot(N, -d) * du * du * span * weight);
        float throughGlass = length(q - p);
        float remaining = directional ? maxPath : maxPath - throughGlass;
        if (remaining <= 0.0) continue;
        vec3 hv, hn, transmit;
        int hb;
        // 出口のすぐ先が別の色の板・立方体だと、外側へ押した始点は既にそのガラスの中にある
        // 元のガラスの内側から出口を横切り、次のガラスの入射面を DDA が落とさないようにする
        if (!traceVoxelRayWithVisibility(q - ray * GLASS_CAUSTIC_RAY_INSET, ray, remaining + GLASS_CAUSTIC_RAY_INSET, traceFlags,
                                        transmit, hv, hn, hb)) continue;
        int a = reflectorCausticAxis(hn);
        if (a < 0 || (!reflectorCausticFullBlock(hb) && !isShapeBlock(hb))) continue;
        vec3 xu = causticOnPlane(qu, rayU, a, hv[a]);
        vec3 xv = causticOnPlane(qv, rayV, a, hv[a]);
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        float path = throughGlass + length(hv - q);
#else
        float path = length(hv - p);
#endif
        float fade = 1.0 - smoothstep(GLASS_CAUSTIC_PATH - GLASS_CAUSTIC_FADE, GLASS_CAUSTIC_PATH, path);
#ifdef GLASS_CAUSTIC_LAMPS
        if (!directional) {
            path = throughGlass + length(hv - q);
            // 格子の投影に入る逆二乗の広がりを戻し、元の直接光と同じ距離減衰にする
            fade *= lightFalloff(lampDist + path, lamp.posRadius.w) * sqr((lampNear + path) / lampNear);
        }
#endif
        float discWidth = 2.0 * discRadius * path;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
        // 媒体内の円盤の角度は屈折率で狭まる。ガラスの内側と出た先の広がりを足す
        if (directional) discWidth = GLASS_CAUSTIC_CELESTIAL_DIAMETER * (throughGlass / ior + (path - throughGlass) / outsideIor);
#endif
        causticDeposit(hv, hn, a, xu, xv, energy * transmit * fade, -ray, discWidth, straight, directional);
    }
}

void main() {
    uint index = gl_WorkGroupID.z;
    if (index >= lightBins.causticList[GLASS_CAUSTIC_COUNT]) return;
#ifdef GLASS_CAUSTIC_LAMPS
    const uint lanes = gl_WorkGroupSize.x * gl_WorkGroupSize.y;
    if (gl_WorkGroupID.x < GLASS_LAMP_MAX_GROUPS) glassCausticClearSplats(lanes);
#endif
    if (gl_LocalInvocationIndex == 0u) selectGlassSource(index);
    barrier();
    if (glassSourceCode == 0u) return;
    ivec3 cell = glassSourceCell(glassSourceCode - 1u);
    int id = fetchVoxelBlockId(cell);
    int sprite = glassSpriteIndex(id);
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 1
    if (sprite >= 0 && lightBinsGlass.glassSpriteScale[sprite] == 0u) return;
#endif
    float distance = reflectorCausticSourceDistance(cell);
#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 0
    const uint groups = 1u;
#else
    uint groups = glassCausticPhotonSide(distance, TRANSLUCENT_BLOCK_CAUSTIC_MODE) / GLASS_PHOTON_GROUP_SIDE;
#endif
    if (gl_WorkGroupID.x >= groups * groups) return;
    float cutoff = float(glassSourceCutoff);
    float weight = 1.0 - smoothstep(max(cutoff - GLASS_CAUSTIC_FADE, 0.0), cutoff, distance);
#ifdef GLASS_CAUSTIC_SUN
    LightSample sun = getCelestialLight();
    const int first = 0;
#else
    LightSample sun = noLight();
    const int first = 1;
#endif
#ifdef GLASS_CAUSTIC_LAMPS
    for (int s = first; s <= glassLampCount; s++) {
        emitGlassPhoton(cell, id, sprite, groups, weight, sun, s);
    }
    if (glassLampCount > 0) glassCausticFlushSplats(lanes);
#else
    emitGlassPhoton(cell, id, sprite, groups, weight, sun, 0);
#endif
}
#else
void main() {}
#endif
