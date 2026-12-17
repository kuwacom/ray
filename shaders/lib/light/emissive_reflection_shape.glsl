#ifndef LIGHT_EMISSIVE_REFLECTION_SHAPE_GLSL
#define LIGHT_EMISSIVE_REFLECTION_SHAPE_GLSL

//@include "/lib/common/math.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/light/light_def.glsl"
//@include "/lib/settings.glsl"

const uint REFLECT_LIGHT_NONE = 0u;
const uint REFLECT_LIGHT_BODY = 1u;
const uint REFLECT_LIGHT_FRAME = 2u;
const uint REFLECT_LIGHT_BOX = 3u;
#ifdef DOF_TRACE_LANTERN
const uint DOF_LANTERN_HANDLE = 4u;
// 置いたランタンの取っ手は幅 3 の交差面を 45 度回したもの。投影幅に合わせて包む
const float DOF_HANDLE_HALF = 1.5 * 0.70710678;
const vec3 DOF_HANDLE_MIN = vec3(8.0 - DOF_HANDLE_HALF, 9.0, 8.0 - DOF_HANDLE_HALF);
const vec3 DOF_HANDLE_MAX = vec3(8.0 + DOF_HANDLE_HALF, 11.0, 8.0 + DOF_HANDLE_HALF);
#endif

#ifdef EMISSIVE_REFLECTION_IMAGE_ONLY
// 形を記録する体積の対角線なら、どの受け面から辿っても体積の中で像を打ち切らない
const float REFLECT_LIGHT_RANGE = length(vec3(VOXEL_SIZE_X, VOXEL_SIZE_Y, VOXEL_SIZE_Z));
const float REFLECT_LIGHT_RECEIVER_RANGE = REFLECT_LIGHT_RANGE;
const float REFLECT_LIGHT_WATER_RANGE = REFLECT_LIGHT_RANGE;
#else
// 画面の外の光源は、映す点から光源までの距離のこの間で像からローブへ渡す (ボクセルの形のトレースもここまで)。2 ブロックの間で渡すと、歩くと像が急に白い円盤に変わった
const float REFLECT_LIGHT_NEAR = 16.0;
const float REFLECT_LIGHT_RANGE = 24.0;
const float REFLECT_LIGHT_RECEIVER_RANGE = 24.0;
// 水面はカメラから映す点までの距離のこの間で像からローブへ渡す (ガラス・水たまりは REFLECT_LIGHT_RECEIVER_RANGE で切る)
const float REFLECT_LIGHT_WATER_NEAR = 32.0;
const float REFLECT_LIGHT_WATER_RANGE = 48.0;
#endif
const float REFLECT_LIGHT_SSR_TOLERANCE = 0.08;
const float REFLECT_LIGHT_MIN_FRESNEL = 0.01;

#ifdef EMISSIVE_REFLECTION_IMAGE_ONLY
// 遠い光源の像は、光源の光が直接は届かない面にも映る
bool emissiveReflectionReceiver(float dist, float blockLm) { return true; }
float emissiveReflectionOwnership(float lightDist) { return 1.0; }
float emissiveReceiverOwnership(float receiverDist) { return 1.0; }
#else
bool emissiveReflectionReceiver(float dist, float blockLm) {
    return blockLm > 0.0 && dist < REFLECT_LIGHT_RECEIVER_RANGE;
}

float emissiveReflectionOwnership(float lightDist) {
    return 1.0 - smoothstep(REFLECT_LIGHT_NEAR, REFLECT_LIGHT_RANGE, lightDist);
}

// ガラス・水たまりの受け面は REFLECT_LIGHT_RECEIVER_RANGE より手前だけなので、水面の帯で弱めても変わらない
float emissiveReceiverOwnership(float receiverDist) {
    return 1.0 - smoothstep(REFLECT_LIGHT_WATER_NEAR, REFLECT_LIGHT_WATER_RANGE, receiverDist);
}

/*
 * ボクセルの形のトレースで映す光源のローブを像へ渡す割合。受け面の平面でカメラが光源を映す点 (光源の鏡像とカメラを結ぶ線と平面の交点) の距離で決める
 * 像は映す点の画素にしか出ないが、粗さのローブは映す点の周りに広がる。画素ごとの光源までの距離で渡すと、ローブの裾
 * (かすめ角ではカメラ側へ長く伸びる) が渡す距離の外に残り、像の手前に白い照り返しが二重に光った
 */
float emissiveMirrorOwnership(vec3 source, vec3 receiver, vec3 normal, vec3 camera) {
    float sourceHeight = max(dot(source - receiver, normal), 0.0);
    float cameraHeight = max(dot(camera - receiver, normal), 0.0);
    vec3 image = source - 2.0 * sourceHeight * normal;
    vec3 mirrorPoint = camera + (image - camera) * (cameraHeight / max(cameraHeight + sourceHeight, 1e-4));
    return emissiveReflectionOwnership(distance(source, mirrorPoint)) * emissiveReceiverOwnership(distance(camera, mirrorPoint));
}
#endif

/*
 * ローブを渡した光源の像に掛ける倍率 (合成でフレネル F を掛けると、見えている発光体と同じ明るさになる)
 * 見えている発光は露出の -0.45 乗で抑えてあり (getVisibleEmissionLuminance)、それに F (氷 0.018、水 0.02) だけ掛けた像は
 * 夜に露出後 0.1 前後で、氷や波の背景に埋もれた。照度から求めた放射輝度に F を掛けた物理の像はこの倍率でもまだ数十倍上なので、
 * 見えている発光体の明るさで頭を抑える
 */
float emissiveImageGain(float fresnel) { return EMISSIVE_REFLECTION_STRENGTH / max(fresnel, REFLECT_LIGHT_MIN_FRESNEL); }

bool isCandleLight(int light) { return uint(light - LIGHT_CANDLE) <= uint(LIGHT_CANDLE_COLORED + 15 - LIGHT_CANDLE); }

// 手に持った物の像の形 (lib/surface/lighting.glsl reflectedItemHit) がある光源
bool hasEmissiveItemShape(int light, uint flags) {
    return (flags & LIGHT_FLAG_OCCLUDES) != 0u || light == LIGHT_END_ROD
        || (light >= LIGHT_TORCH && light <= LIGHT_COPPER_LANTERN);
}

// 置いた光源の像の形 (emissiveShapeHit) がある光源。近くでは鏡面のローブの代わりに形を映す
bool hasEmissiveReflectionShape(int light, uint flags) {
    return hasEmissiveItemShape(light, flags) || light == LIGHT_NETHER_PORTAL
        || (light >= LIGHT_FIRE && light <= LIGHT_SOUL_CAMPFIRE) || isCandleLight(light);
}

bool hasEntityReflectionShape(int light, uint flags) {
    return hasEmissiveItemShape(light, flags) || (light >= LIGHT_ENTITY_BLAZE && light <= LIGHT_ENTITY_TNT_MINECART
        && light != LIGHT_ENTITY_LIGHTNING);
}

mat3 emissiveWallTorchBasis(int id) {
    vec3 x = facingDirection(id - BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH);
    vec3 y = vec3(0.0, 1.0, 0.0);
    return mat3(x * TORCH_WALL_COS - y * TORCH_WALL_SIN, x * TORCH_WALL_SIN + y * TORCH_WALL_COS, cross(x, y));
}

vec3 emissiveWallTorchPivot(int id) {
    return vec3(0.5, TORCH_WALL_PIVOT_HEIGHT, 0.5) - facingDirection(id - BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH) * 0.5;
}

// LIGHT_TORCH_FLAME の炎の中心 (セルの中の位置)。棒の先端から棒の向きに TORCH_FLAME_LIFT 先
vec3 torchFlamePosition(int id) {
    const float reach = TORCH_STICK_LENGTH + TORCH_FLAME_LIFT;
    if (!isWallTorch(id)) return vec3(0.5, reach, 0.5);
    return emissiveWallTorchPivot(id) + emissiveWallTorchBasis(id)[1] * reach;
}

#if defined TRACE_EMISSIVE_REFLECTION || (defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && defined GLASS_TRACE_SHADE)
// 全身を照らす球の半径とは異なる。寸法はバニラの end_rod / template_torch のモデル座標
const float REFLECT_MODEL_UNIT = 1.0 / 16.0;
const vec3 ROD_CORE_MIN = vec3(7, 1, 7);
const vec3 ROD_CORE_MAX = vec3(9, 16, 9);
const vec3 ROD_BASE_MIN = vec3(6, 0, 6);
const vec3 ROD_BASE_MAX = vec3(10, 1, 10);
const vec3 TORCH_MIN = vec3(7, 0, 7);
const vec3 TORCH_MAX = vec3(9, 10, 9);
// x 軸のネザーポータルの板 (z 軸は x と z を入れ替えて同じ箱)
const vec3 NETHER_PORTAL_MIN = vec3(0, 0, 6);
const vec3 NETHER_PORTAL_MAX = vec3(16, 16, 10);
// 炎は交差した板 (fire_floor・campfire_fire) をまとめた箱。キャンプファイアの台座は丸太の高さ (template_campfire)
const vec3 FIRE_MIN = vec3(2, 0, 2);
const vec3 FIRE_MAX = vec3(14, 15, 14);
const vec3 CAMPFIRE_FLAME_MIN = vec3(4, 7, 4);
const vec3 CAMPFIRE_FLAME_MAX = vec3(12, 15, 12);
const vec3 CAMPFIRE_LOGS_MIN = vec3(0, 0, 0);
const vec3 CAMPFIRE_LOGS_MAX = vec3(16, 7, 16);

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

#ifdef TRACE_EMISSIVE_REFLECTION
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

// バニラの各 candle モデルの蝋の箱を、本数ごとに x・高さ・z で並べる
const ivec3 CANDLE_BOXES[10] = ivec3[10](ivec3(7, 6, 7), ivec3(5, 5, 7), ivec3(9, 6, 6),
    ivec3(7, 3, 9), ivec3(5, 5, 7), ivec3(8, 6, 6), ivec3(6, 3, 8), ivec3(9, 5, 8), ivec3(5, 5, 5), ivec3(8, 6, 5));

// candles: 点灯したロウソクの本数 (ロウソク以外は使わない)
uint emissiveShapeHit(int id, int light, int candles, vec3 ro, vec3 dir, float tEnter, float tLeave, out float tHit, out vec3 n) {
    bool rod = light == LIGHT_END_ROD;
    bool torch = light >= LIGHT_TORCH && light <= LIGHT_COPPER_TORCH;
    bool lantern = light >= LIGHT_LANTERN && light <= LIGHT_COPPER_LANTERN;
    bool portal = light == LIGHT_NETHER_PORTAL;
    bool fire = light == LIGHT_FIRE || light == LIGHT_SOUL_FIRE;
    bool campfire = light == LIGHT_CAMPFIRE || light == LIGHT_SOUL_CAMPFIRE;
    bool candle = isCandleLight(light);
    tHit = tLeave;
    n = vec3(0.0);
    if (!rod && !torch && !lantern && !portal && !fire && !campfire && !candle) return REFLECT_LIGHT_NONE;

    mat3 basis = mat3(1.0);
    vec3 shift = vec3(0.0);
    if (rod) {
        basis = emissiveRodBasis(id);
        shift = vec3(0.5) - basis * vec3(0.5);
    } else if (isWallTorch(id)) {
        basis = emissiveWallTorchBasis(id);
        shift = emissiveWallTorchPivot(id) - basis * vec3(0.5, 0.0, 0.5);
    } else if (isHangingLantern(id)) {
        shift.y = LANTERN_HANGING_OFFSET;
    } else if (id == BLOCK_LIGHT_MODEL_NETHER_PORTAL_Z) {
        // x と z を入れ替えると、z 軸の板も x 軸の板と同じ箱で辿れる
        basis = mat3(vec3(0.0, 0.0, 1.0), vec3(0.0, 1.0, 0.0), vec3(1.0, 0.0, 0.0));
    }
    ro = (ro - shift) * basis;
    dir *= basis;
    vec3 invDir = mix(vec3(-1.0), vec3(1.0), greaterThanEqual(dir, vec3(0.0))) / max(abs(dir), vec3(1e-7));
    uint part = REFLECT_LIGHT_NONE;
    /*
     * 本体 (光る所) と台座の交差を 1 か所で展開し、極限の composite の最適化の余裕を確保する
     * 偶数番が本体、奇数番が台座。ロウソクは本数ごとに芯と蝋の組
     */
    int parts = torch || portal || fire ? 1 : candle ? 2 * candles : 2;
    int firstCandle = candles * (candles - 1) / 2;
    for (int i = 0; i < parts; ++i) {
        bool body = (i & 1) == 0;
        vec3 lo, hi;
        if (candle) {
            vec3 box = vec3(CANDLE_BOXES[firstCandle + i / 2]);
            lo = body ? box + vec3(0.75, 0.0, 0.75) : vec3(box.x, 0.0, box.z);
            hi = body ? box + vec3(1.25, 1.0, 1.25) : box + vec3(2.0, 0.0, 2.0);
        } else if (body) {
            lo = rod ? ROD_CORE_MIN : torch ? TORCH_MIN : portal ? NETHER_PORTAL_MIN : fire ? FIRE_MIN
                : campfire ? CAMPFIRE_FLAME_MIN : LANTERN_BODY_MIN;
            hi = rod ? ROD_CORE_MAX : torch ? TORCH_MAX : portal ? NETHER_PORTAL_MAX : fire ? FIRE_MAX
                : campfire ? CAMPFIRE_FLAME_MAX : LANTERN_BODY_MAX;
        } else {
            lo = rod ? ROD_BASE_MIN : campfire ? CAMPFIRE_LOGS_MIN : LANTERN_CAP_MIN;
            hi = rod ? ROD_BASE_MAX : campfire ? CAMPFIRE_LOGS_MAX : LANTERN_CAP_MAX;
        }
        vec3 sn;
        if (emissiveBoxHit(ro, invDir, lo, hi, tEnter, tHit, sn)) {
            part = body ? REFLECT_LIGHT_BODY : REFLECT_LIGHT_FRAME;
            n = sn;
        }
    }
#ifdef DOF_TRACE_LANTERN
    // 前景が灯体を覆っても上の取っ手には光が残る。通常の反射では小さく、この交差は不要
    if (lantern && !isHangingLantern(id)) {
        vec3 sn;
        if (emissiveBoxHit(ro, invDir, DOF_HANDLE_MIN, DOF_HANDLE_MAX, tEnter, tHit, sn)) {
            part = DOF_LANTERN_HANDLE;
            n = sn;
        }
    }
#endif
    n = basis * n;
    return part;
}
#endif
#endif

#endif
