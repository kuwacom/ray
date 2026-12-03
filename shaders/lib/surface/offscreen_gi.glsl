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

#if defined RAY_WATER_OFFSCREEN_GI && (defined OFFSCREEN_GI_READ || defined OFFSCREEN_GI_UPDATE || defined OFFSCREEN_GI_RESOLVE)
// 各バケツに表示用の照度 16 B、要求 4 B、更新中の照度 4 B。UV の表と CCD はこの領域に触らない
const uint OFFSCREEN_GI_SLOTS = 4096u;
const uint OFFSCREEN_GI_VALUES = uint(SURFACE_SCRATCH_VEC4_COUNT);
const uint OFFSCREEN_GI_REQUESTS = OFFSCREEN_GI_VALUES + OFFSCREEN_GI_SLOTS;
const uint OFFSCREEN_GI_PENDING = OFFSCREEN_GI_REQUESTS + OFFSCREEN_GI_SLOTS / 4u;
#ifdef RAY_WATER_OFFSCREEN_GI_RESOLVE
const uint OFFSCREEN_GI_ROWS = OFFSCREEN_GI_PENDING + OFFSCREEN_GI_SLOTS / 4u;
#endif
const uint OFFSCREEN_GI_STAMP_SHIFT = 10u;
const uint OFFSCREEN_GI_FRAME_MASK = (1u << (32u - OFFSCREEN_GI_STAMP_SHIFT)) - 1u;
const uint OFFSCREEN_GI_SURFACE_MASK = 0x307u;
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
    return (uint(frameCounter) - (entry.z >> OFFSCREEN_GI_STAMP_SHIFT)) & OFFSCREEN_GI_FRAME_MASK;
}

// 屋根を置いたあと空の強い時の履歴を混ぜず、空が届かない所のブロックライトも蓄積する
uint offscreenGiSurface(uint face, uint skyLm) {
    return face | ((skyLm >> 5u) << 8u);
}

uint offscreenGiState(uvec4 entry, uvec2 key, uint surface, uint age) {
    if (entry.xy != key || (entry.z & OFFSCREEN_GI_SURFACE_MASK) != surface || age >= OFFSCREEN_GI_EXPIRE) return 0u;
    return (entry.z >> 3u) & OFFSCREEN_GI_STATE_MASK;
}

// 共通指数で夜の照度も相対精度を保つ。露出は記録しないのでフレームごとに変わってもそのまま混ぜられる
vec3 offscreenGiUnpack(uint rgb) {
    return unpackSnorm4x8(rgb).rgb * uintBitsToFloat((rgb >> 24u) << 23u);
}

#ifdef OFFSCREEN_GI_READ
void requestOffscreenGi(uint slot, ivec3 cell, uint face, uint skyLm) {
    uvec3 c = uvec3(cell - VOXEL_HALF + OFFSCREEN_GI_REQUEST_RADIUS);
    if (any(greaterThanEqual(c, uvec3(2 * OFFSCREEN_GI_REQUEST_RADIUS)))) return;
    uint request = c.x | (c.y << 7u) | (c.z << 14u) | (face << 21u)
        | (skyLm << 24u) | 0x80000000u;
    // 同じバケツを 1 スレッドだけが取得し、次のフレームの compute はレイと履歴の更新を重複させない
    atomicCompSwap(waterVoxelFace.faces[OFFSCREEN_GI_REQUESTS + (slot >> 2u)][slot & 3u], 0u, request);
}

vec4 sampleOffscreenGi(ivec3 cell, vec3 hitVoxel, vec3 normal, float skyLm, ivec2 texel) {
    vec3 local = hitVoxel - vec3(cell) - 0.5;
    if (abs(dot(local, normal) - 0.5) > OFFSCREEN_GI_FACE_EPS) return vec4(0.0);
    bool xFace = abs(normal.x) > 0.5;
    bool yFace = abs(normal.y) > 0.5;
    uint face = xFace ? uint(normal.x > 0.0) : yFace ? 2u + uint(normal.y > 0.0) : 4u + uint(normal.z > 0.0);
    uint skyPacked = uint(round(saturate(skyLm) * 127.0));
    uint surface = offscreenGiSurface(face, skyPacked);
    vec2 onFace = vec2(xFace ? local.z : local.x, yFace ? local.z : local.y);
#ifdef RAY_WATER_OFFSCREEN_GI_RESOLVE
    uvec2 key = offscreenGiKey(getCameraBlock() - VOXEL_HALF + cell);
    uint slot = offscreenGiSlot(key, face);
    uvec4 entry = waterVoxelFace.faces[OFFSCREEN_GI_VALUES + slot];
    uint age = offscreenGiAge(entry);
    uint state = offscreenGiState(entry, key, surface, age);
    ivec2 phase = ivec2(frameCounter & 3, (frameCounter >> 2) & 3);
    if ((state < OFFSCREEN_GI_BATCH || age >= OFFSCREEN_GI_REFRESH) && all(equal((texel + phase) & 3, ivec2(0)))) {
        requestOffscreenGi(slot, cell, face, skyPacked);
    }
    if (state == 0u) return vec4(0.0);

    // フレーム内にまとめた 3x3 から 2 行を取れば、画素ごとに隣のキーを探さずに済む
    ivec2 lo = ivec2(greaterThanEqual(onFace, vec2(0.0)));
    uint rowIndex = OFFSCREEN_GI_ROWS + 3u * slot + uint(lo.y);
    uvec4 bottom = waterVoxelFace.faces[rowIndex];
    uvec4 top = waterVoxelFace.faces[rowIndex + 1u];
    vec2 f = fract(onFace);
    vec4 low = mix(unpackSnorm4x8(bottom[lo.x]), unpackSnorm4x8(bottom[lo.x + 1]), f.x);
    vec4 high = mix(unpackSnorm4x8(top[lo.x]), unpackSnorm4x8(top[lo.x + 1]), f.x);
    vec4 blended = mix(low, high, f.y);
    float scale = uintBitsToFloat(bottom.w << 23u);
    float center = saturate(float(state) / OFFSCREEN_GI_WARMUP);
    float edge = giVoxelWeight(voxelToPlayer(hitVoxel + normal * 0.1));
    return vec4(blended.rgb * (scale / blended.a), max(blended.a, center) * edge);
#else
    ivec3 axisU = xFace ? ivec3(0, 0, 1) : ivec3(1, 0, 0);
    ivec3 axisV = yFace ? ivec3(0, 0, 1) : ivec3(0, 1, 0);
    ivec3 origin = getCameraBlock() - VOXEL_HALF;
    ivec2 centerOffset = ivec2(lessThan(onFace, vec2(0.0)));
    ivec3 base = cell - axisU * centerOffset.x - axisV * centerOffset.y;
    vec2 f = fract(onFace);
    vec3 sum = vec3(0.0);
    float weight = 0.0;
    float center = 0.0;
    uint requestSlot = OFFSCREEN_GI_SLOTS;
    for (int i = 0; i < 4; ++i) {
        ivec2 offset = ivec2(i & 1, i >> 1);
        ivec3 p = base + axisU * offset.x + axisV * offset.y;
        uvec2 key = offscreenGiKey(origin + p);
        uint slot = offscreenGiSlot(key, face);
        uvec4 entry = waterVoxelFace.faces[OFFSCREEN_GI_VALUES + slot];
        uint age = offscreenGiAge(entry);
        uint state = offscreenGiState(entry, key, surface, age);
        float confidence = saturate(float(state) / OFFSCREEN_GI_WARMUP);
        vec2 w = mix(1.0 - f, f, vec2(offset));
        float tapWeight = w.x * w.y * confidence;
        sum += offscreenGiUnpack(entry.w) * tapWeight;
        weight += tapWeight;
        if (offset == centerOffset) {
            center = confidence;
            if (state < OFFSCREEN_GI_BATCH || age >= OFFSCREEN_GI_REFRESH) requestSlot = slot;
        }
    }
    // 隣の面は当たりになった画素から要求する。補間のたびに同じ候補を 4 回追加しない
    ivec2 phase = ivec2(frameCounter & 3, (frameCounter >> 2) & 3);
    if (requestSlot < OFFSCREEN_GI_SLOTS && all(equal((texel + phase) & 3, ivec2(0)))) {
        requestOffscreenGi(requestSlot, cell, face, skyPacked);
    }
    if (weight <= 0.0) return vec4(0.0);
    // 隣の面が壁に隠れて値がない時は、当たり自身の面だけで最後まで置き換える
    float edge = giVoxelWeight(voxelToPlayer(hitVoxel + normal * 0.1));
    return vec4(sum / weight, max(weight, center) * edge);
#endif
}
#endif

#if defined OFFSCREEN_GI_UPDATE || defined OFFSCREEN_GI_RESOLVE
ivec2 offscreenGiAxes(int axis) {
    return axis == 0 ? ivec2(2, 1) : axis == 1 ? ivec2(0, 2) : ivec2(0, 1);
}
#endif

#ifdef OFFSCREEN_GI_UPDATE
vec3 offscreenGiSkyDelta(vec3 normal, float skyLm, vec3 skyIrr) {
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
    // 空の近似だけを絞り、暗い場所で光源から照り返す光まで引かない
    float skyWeight = smoothstep(OFFSCREEN_GI_DARK_SKY, GI_SKY_GATE_LIGHTMAP, skyLm);
    return (skyIrr + remaining - sky * lmWeight) * skyWeight;
}
#endif
#endif
#endif
