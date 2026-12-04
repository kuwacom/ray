#ifndef LIGHT_EMISSIVE_REFLECTION_SHAPE_GLSL
#define LIGHT_EMISSIVE_REFLECTION_SHAPE_GLSL

//@include "/lib/common/math.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/settings.glsl"

const uint REFLECT_LIGHT_NONE = 0u;
const uint REFLECT_LIGHT_BODY = 1u;
const uint REFLECT_LIGHT_FRAME = 2u;
const uint REFLECT_LIGHT_BOX = 3u;

const float REFLECT_LIGHT_NEAR = 10.0;
const float REFLECT_LIGHT_RANGE = 12.0;
const float REFLECT_LIGHT_RECEIVER_RANGE = 24.0;
const float REFLECT_LIGHT_SSR_TOLERANCE = 0.08;
const float REFLECT_LIGHT_MIN_FRESNEL = 0.01;

bool emissiveReflectionReceiver(float dist, float blockLm) {
    return blockLm > 0.0 && dist < REFLECT_LIGHT_RECEIVER_RANGE;
}

float emissiveReflectionOwnership(float lightDist) {
    return 1.0 - smoothstep(REFLECT_LIGHT_NEAR, REFLECT_LIGHT_RANGE, lightDist);
}

/*
 * ローブを渡した光源の像に掛ける倍率 (合成でフレネル F を掛けると、見えている発光体と同じ明るさになる)
 * 見えている発光は露出の -0.45 乗で抑えてあり (getVisibleEmissionLuminance)、それに F (氷 0.018、水 0.02) だけ掛けた像は
 * 夜に露出後 0.1 前後で、氷や波の背景に埋もれた。照度から求めた放射輝度に F を掛けた物理の像はこの倍率でもまだ数十倍上なので、
 * 見えている発光体の明るさで頭を抑える
 */
float emissiveImageGain(float fresnel) { return EMISSIVE_REFLECTION_STRENGTH / max(fresnel, REFLECT_LIGHT_MIN_FRESNEL); }

bool hasEmissiveReflectionShape(int light, uint flags) {
    return (flags & LIGHT_FLAG_OCCLUDES) != 0u || light == LIGHT_END_ROD
        || (light >= LIGHT_TORCH && light <= LIGHT_COPPER_LANTERN);
}

bool hasEntityReflectionShape(int light, uint flags) {
    return hasEmissiveReflectionShape(light, flags) || (light >= LIGHT_ENTITY_BLAZE && light <= LIGHT_ENTITY_TNT_MINECART
        && light != LIGHT_ENTITY_LIGHTNING);
}

#if defined TRACE_EMISSIVE_REFLECTION || (RAY_WATER_SHAPE_FACES && defined WATER_REFRACTION_RESOLVE)
// 全身を照らす球の半径とは異なる。寸法はバニラの end_rod / template_lantern / template_torch のモデル座標
const float REFLECT_MODEL_UNIT = 1.0 / 16.0;
const vec3 ROD_CORE_MIN = vec3(7, 1, 7);
const vec3 ROD_CORE_MAX = vec3(9, 16, 9);
const vec3 ROD_BASE_MIN = vec3(6, 0, 6);
const vec3 ROD_BASE_MAX = vec3(10, 1, 10);
const vec3 LANTERN_BODY_MIN = vec3(5, 0, 5);
const vec3 LANTERN_BODY_MAX = vec3(11, 7, 11);
const vec3 LANTERN_CAP_MIN = vec3(6, 7, 6);
const vec3 LANTERN_CAP_MAX = vec3(10, 9, 10);
const vec3 TORCH_MIN = vec3(7, 0, 7);
const vec3 TORCH_MAX = vec3(9, 10, 9);
const float WALL_TORCH_COS = 0.92387953;
const float WALL_TORCH_SIN = 0.38268343;

vec3 emissiveRodAxis(int id) {
    if (id == BLOCK_LIGHT_BASE + LIGHT_END_ROD) return vec3(0.0, 1.0, 0.0);
    if (id == BLOCK_LIGHT_MODEL_END_ROD_DOWN) return vec3(0.0, -1.0, 0.0);
    return facingDirection(id - BLOCK_LIGHT_MODEL_END_ROD_NORTH);
}

// モデルの座標へレイを移すと、縦横の向きと壁たいまつの傾きを同じ 1 組の箱で辿れる
mat3 emissiveRodBasis(int id) {
    vec3 axis = emissiveRodAxis(id);
    vec3 x = abs(axis.x) > 0.5 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    return mat3(x, axis, cross(x, axis));
}

mat3 emissiveWallTorchBasis(int id) {
    vec3 x = facingDirection(id - BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH);
    vec3 y = vec3(0.0, 1.0, 0.0);
    return mat3(x * WALL_TORCH_COS - y * WALL_TORCH_SIN, x * WALL_TORCH_SIN + y * WALL_TORCH_COS, cross(x, y));
}

vec3 emissiveWallTorchPivot(int id) {
    return vec3(0.5, 3.5 * REFLECT_MODEL_UNIT, 0.5) - facingDirection(id - BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH) * 0.5;
}

#if defined TRACE_EMISSIVE_REFLECTION || (RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE)
bool emissiveBoxHit(vec3 ro, vec3 invDir, vec3 lo, vec3 hi, float tEnter, inout float tHit, out vec3 n) {
    vec3 a = (lo * REFLECT_MODEL_UNIT - ro) * invDir;
    vec3 b = (hi * REFLECT_MODEL_UNIT - ro) * invDir;
    vec3 entry = min(a, b);
    float t = maxOf(entry);
    n = -sign(invDir) * vec3(equal(entry, vec3(t)));
    if (t < tEnter - 1e-5 || t >= min(tHit, minOf(max(a, b)))) return false;
    tHit = max(t, tEnter);
    return true;
}

#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
// 水底を辿るループには複数の部位を持つ光源の交差を展開しない
bool emissiveTorchHit(int id, vec3 ro, vec3 dir, vec3 invDir, float tEnter, inout float tHit, out vec3 n) {
    if (id < BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH) return emissiveBoxHit(ro, invDir, TORCH_MIN, TORCH_MAX, tEnter, tHit, n);
    mat3 basis = emissiveWallTorchBasis(id);
    ro = (ro - emissiveWallTorchPivot(id)) * basis + vec3(0.5, 0.0, 0.5);
    dir *= basis;
    invDir = mix(vec3(-1.0), vec3(1.0), greaterThanEqual(dir, vec3(0.0))) / max(abs(dir), vec3(1e-7));
    bool hit = emissiveBoxHit(ro, invDir, TORCH_MIN, TORCH_MAX, tEnter, tHit, n);
    n = basis * n;
    return hit;
}
#endif

#ifdef TRACE_EMISSIVE_REFLECTION
uint emissiveShapeHit(int id, int light, vec3 ro, vec3 dir, float tEnter, float tLeave, out float tHit, out vec3 n) {
    bool rod = light == LIGHT_END_ROD;
    bool torch = light >= LIGHT_TORCH && light <= LIGHT_COPPER_TORCH;
    bool lantern = light >= LIGHT_LANTERN && light <= LIGHT_COPPER_LANTERN;
    tHit = tLeave;
    n = vec3(0.0);
    if (!rod && !torch && !lantern) return REFLECT_LIGHT_NONE;

    mat3 basis = mat3(1.0);
    vec3 shift = vec3(0.0);
    if (rod) {
        basis = emissiveRodBasis(id);
        shift = vec3(0.5) - basis * vec3(0.5);
    } else if (id >= BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH && id <= BLOCK_LIGHT_MODEL_TORCH_WALL_WEST) {
        basis = emissiveWallTorchBasis(id);
        shift = emissiveWallTorchPivot(id) - basis * vec3(0.5, 0.0, 0.5);
    } else if (id == BLOCK_LIGHT_MODEL_LANTERN_HANGING) {
        shift.y = REFLECT_MODEL_UNIT;
    }
    ro = (ro - shift) * basis;
    dir *= basis;
    vec3 invDir = mix(vec3(-1.0), vec3(1.0), greaterThanEqual(dir, vec3(0.0))) / max(abs(dir), vec3(1e-7));
    uint part = REFLECT_LIGHT_NONE;
    // 本体と台座の交差を 1 か所で展開し、極限の composite の最適化の余裕を確保する
    uint end = torch ? REFLECT_LIGHT_BODY : REFLECT_LIGHT_FRAME;
    for (uint i = REFLECT_LIGHT_BODY; i <= end; ++i) {
        bool body = i == REFLECT_LIGHT_BODY;
        vec3 lo = body ? (rod ? ROD_CORE_MIN : torch ? TORCH_MIN : LANTERN_BODY_MIN) : (rod ? ROD_BASE_MIN : LANTERN_CAP_MIN);
        vec3 hi = body ? (rod ? ROD_CORE_MAX : torch ? TORCH_MAX : LANTERN_BODY_MAX) : (rod ? ROD_BASE_MAX : LANTERN_CAP_MAX);
        vec3 sn;
        if (emissiveBoxHit(ro, invDir, lo, hi, tEnter, tHit, sn)) {
            part = i;
            n = sn;
        }
    }
    n = basis * n;
    return part;
}
#if defined RAY_GLASS_REFRACTION_TRACE && defined GLASS_TRACE_RESOLVE
// バニラの各 candle モデルの蝋の箱を、本数ごとに x・高さ・z で並べる
const ivec3 GLASS_CANDLE_BOXES[10] = ivec3[10](ivec3(7, 6, 7), ivec3(5, 5, 7), ivec3(9, 6, 6),
    ivec3(7, 3, 9), ivec3(5, 5, 7), ivec3(8, 6, 6), ivec3(6, 3, 8), ivec3(9, 5, 8), ivec3(5, 5, 5), ivec3(8, 6, 5));

uint emissiveCandleHit(int count, vec3 ro, vec3 invDir, float tEnter, float tLeave, out float tHit, out vec3 n) {
    tHit = tLeave;
    uint part = REFLECT_LIGHT_NONE;
    int first = count * (count - 1) / 2;
    for (int i = 0; i < count * 2; ++i) {
        vec3 box = vec3(GLASS_CANDLE_BOXES[first + i / 2]);
        bool wick = (i & 1) != 0;
        vec3 lo = wick ? box + vec3(0.75, 0.0, 0.75) : vec3(box.x, 0.0, box.z);
        vec3 hi = wick ? box + vec3(1.25, 1.0, 1.25) : box + vec3(2.0, 0.0, 2.0);
        vec3 face;
        if (emissiveBoxHit(ro, invDir, lo, hi, tEnter, tHit, face)) {
            part = wick ? REFLECT_LIGHT_BODY : REFLECT_LIGHT_FRAME;
            n = face;
        }
    }
    return part;
}
#endif
#endif
#endif
#endif

#if defined RAY_GLASS_REFRACTION_TRACE && (defined GLASS_TRACE_SHADE || defined GLASS_TRACE_RESOLVE)
bool isCandleLight(int light) { return uint(light - LIGHT_CANDLE) <= uint(LIGHT_CANDLE_COLORED + 15 - LIGHT_CANDLE); }
#endif

#endif
