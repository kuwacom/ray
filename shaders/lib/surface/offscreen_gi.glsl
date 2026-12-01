#ifndef SURFACE_OFFSCREEN_GI_GLSL
#define SURFACE_OFFSCREEN_GI_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/surface_scratch.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/gi.glsl"

#if defined RAY_WATER_OFFSCREEN_GI && (defined OFFSCREEN_GI_READ || defined OFFSCREEN_GI_UPDATE)
// 各バケツに表示用の照度 16 B、要求 4 B、更新中の照度 4 B。UV の表と CCD はこの領域に触らない
const uint OFFSCREEN_GI_SLOTS = 4096u;
const uint OFFSCREEN_GI_VALUES = uint(SURFACE_SCRATCH_VEC4_COUNT);
const uint OFFSCREEN_GI_REQUESTS = OFFSCREEN_GI_VALUES + OFFSCREEN_GI_SLOTS;
const uint OFFSCREEN_GI_PENDING = OFFSCREEN_GI_REQUESTS + OFFSCREEN_GI_SLOTS / 4u;
const uint OFFSCREEN_GI_FRAME_MASK = 0xFFFFFFu;
const uint OFFSCREEN_GI_COORD_MASK = 0x3FFFFFFu;
// 下位 4 bit は今の組の回数、次の 1 bit は表示側に最初の組が揃った印
const uint OFFSCREEN_GI_BATCH = 16u;
const uint OFFSCREEN_GI_STATE_MASK = OFFSCREEN_GI_BATCH * 2u - 1u;
const uint OFFSCREEN_GI_REFRESH = 4u;
const uint OFFSCREEN_GI_EXPIRE = 32u;
const float OFFSCREEN_GI_WARMUP = 4.0;
const float OFFSCREEN_GI_FACE_EPS = 0.02;
const float OFFSCREEN_GI_DARK_SKY = 2.0 / 15.0;
const ivec3 OFFSCREEN_GI_REQUEST_RADIUS = ivec3(64);

// X/Z は各 26 bit、Y は 12 bit。カメラが動いても同じ面は同じキーを使う
uvec2 offscreenGiKey(ivec3 worldCell) {
    uvec3 c = uvec3(worldCell);
    return (c.xz & OFFSCREEN_GI_COORD_MASK) | (uvec2(c.y, c.y >> 6u) << 26u);
}

uint offscreenGiSlot(uvec2 key, uint face) {
    uint zAndY = (key.y << 16u) | (key.y >> 16u);
    return pcgHash(key.x ^ zAndY ^ (face * 0x9E3779B9u)) & (OFFSCREEN_GI_SLOTS - 1u);
}

uint offscreenGiAge(uvec4 entry) {
    return (uint(frameCounter) - (entry.z >> 8u)) & OFFSCREEN_GI_FRAME_MASK;
}

uint offscreenGiState(uvec4 entry, uvec2 key, uint face, uint age) {
    if (entry.xy != key || (entry.z & 7u) != face || age >= OFFSCREEN_GI_EXPIRE) return 0u;
    return (entry.z >> 3u) & OFFSCREEN_GI_STATE_MASK;
}

// 共通指数で夜の照度も相対精度を保つ。露出は記録しないのでフレームごとに変わってもそのまま混ぜられる
vec3 offscreenGiUnpack(uint rgb) {
    return unpackSnorm4x8(rgb).rgb * uintBitsToFloat((rgb >> 24u) << 23u);
}

#ifdef OFFSCREEN_GI_READ
void requestOffscreenGi(uint slot, ivec3 cell, uint face, float skyLm) {
    uvec3 c = uvec3(cell - VOXEL_HALF + OFFSCREEN_GI_REQUEST_RADIUS);
    if (any(greaterThanEqual(c, uvec3(2 * OFFSCREEN_GI_REQUEST_RADIUS)))) return;
    uint request = c.x | (c.y << 7u) | (c.z << 14u) | (face << 21u)
        | (uint(round(saturate(skyLm) * 127.0)) << 24u) | 0x80000000u;
    // 同じバケツを 1 スレッドだけが取得し、次のフレームの compute はレイと履歴の更新を重複させない
    atomicCompSwap(waterVoxelFace.faces[OFFSCREEN_GI_REQUESTS + (slot >> 2u)][slot & 3u], 0u, request);
}

vec4 sampleOffscreenGi(ivec3 cell, vec3 hitVoxel, vec3 normal, float skyLm, ivec2 texel) {
    // 屋根を置いた直後の面には外で蓄積した光が残る。空がほとんど届かない面は今のライトマップに合わせる
    float skylight = smoothstep(OFFSCREEN_GI_DARK_SKY, GI_SKY_GATE_LIGHTMAP, skyLm);
    if (skylight <= 0.0) return vec4(0.0);
    vec3 local = hitVoxel - vec3(cell) - 0.5;
    if (abs(dot(local, normal) - 0.5) > OFFSCREEN_GI_FACE_EPS) return vec4(0.0);
    bool xFace = abs(normal.x) > 0.5;
    bool yFace = abs(normal.y) > 0.5;
    uint face = xFace ? uint(normal.x > 0.0) : yFace ? 2u + uint(normal.y > 0.0) : 4u + uint(normal.z > 0.0);
    ivec3 origin = getCameraBlock() - VOXEL_HALF;
#if GI_SAMPLES > 2
    vec2 onFace = vec2(xFace ? local.z : local.x, yFace ? local.z : local.y);
    ivec3 axisU = xFace ? ivec3(0, 0, 1) : ivec3(1, 0, 0);
    ivec3 axisV = yFace ? ivec3(0, 0, 1) : ivec3(0, 1, 0);
    ivec2 centerOffset = ivec2(lessThan(onFace, vec2(0.0)));
    ivec3 base = cell - axisU * centerOffset.x - axisV * centerOffset.y;
    vec2 f = fract(onFace);
    const int probes = 4;
#else
    // 高では、屈折の画素ごとに隣の 3 面を読む分を省く
    const int probes = 1;
#endif
    vec3 sum = vec3(0.0);
    float weight = 0.0;
    float center = 0.0;
    uint requestSlot = OFFSCREEN_GI_SLOTS;
    for (int i = 0; i < probes; ++i) {
#if GI_SAMPLES > 2
        ivec2 offset = ivec2(i & 1, i >> 1);
        ivec3 p = base + axisU * offset.x + axisV * offset.y;
#else
        ivec3 p = cell;
#endif
        uvec2 key = offscreenGiKey(origin + p);
        uint slot = offscreenGiSlot(key, face);
        uvec4 entry = waterVoxelFace.faces[OFFSCREEN_GI_VALUES + slot];
        uint age = offscreenGiAge(entry);
        uint state = offscreenGiState(entry, key, face, age);
        float confidence = saturate(float(state) / OFFSCREEN_GI_WARMUP);
        float tapWeight = confidence;
#if GI_SAMPLES > 2
        vec2 w = mix(1.0 - f, f, vec2(offset));
        tapWeight *= w.x * w.y;
        sum += offscreenGiUnpack(entry.w) * tapWeight;
#else
        sum = offscreenGiUnpack(entry.w);
#endif
        weight += tapWeight;
#if GI_SAMPLES > 2
        if (offset == centerOffset)
#endif
        {
            center = confidence;
            if (state < OFFSCREEN_GI_BATCH || age >= OFFSCREEN_GI_REFRESH) requestSlot = slot;
        }
    }
    // 隣の面は当たりになった画素から要求する。補間のたびに同じ候補を 4 回追加しない
    ivec2 phase = ivec2(frameCounter & 3, (frameCounter >> 2) & 3);
    if (requestSlot < OFFSCREEN_GI_SLOTS && all(equal((texel + phase) & 3, ivec2(0)))) {
        requestOffscreenGi(requestSlot, cell, face, skyLm);
    }
    if (weight <= 0.0) return vec4(0.0);
#if GI_SAMPLES > 2
    sum /= weight;
#endif
    // 隣の面が壁に隠れて値がない時は、当たり自身の面だけで最後まで置き換える
    float edge = giVoxelWeight(voxelToPlayer(hitVoxel + normal * 0.1));
    return vec4(sum, max(weight, center) * edge * skylight);
}
#endif

#ifdef OFFSCREEN_GI_UPDATE
ivec2 offscreenGiAxes(int axis) {
    return axis == 0 ? ivec2(2, 1) : axis == 1 ? ivec2(0, 2) : ivec2(0, 1);
}

vec3 offscreenGiSkyDelta(vec3 normal, float skyLm, vec3 irradiance) {
    // shadeSecondaryHit の空を置き換え、レイが運ぶ分を SH と二重に数えない (surface_lights.glsl)
    vec3 sky = getSkyIrradiance(normal);
    vec3 ground = getSkyGroundIrradiance(normal);
#ifdef GI_TRACES_SKY
    vec3 remaining = max(sky - ground, 0.0) * (1.0 - LOOK_GI_SKY_OCCLUSION) + ground * (1.0 - GI_GROUND_REPLACE);
#else
    vec3 remaining = max(sky - ground * GI_GROUND_REPLACE, 0.0);
#endif
    float lmWeight = skylightCurve(skyLm);
#ifndef GI_RAY_SKY
    remaining *= lmWeight;
#endif
    return irradiance + remaining - sky * lmWeight;
}
#endif
#endif
#endif
