#ifndef SURFACE_WATER_PLANT_FACE_GLSL
#define SURFACE_WATER_PLANT_FACE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/surface/water_voxel_face.glsl"

#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
// 大きなクアッドを使うバニラのモデルを、セル内でだけ当たりにする
const float WATER_PLANT_TEXELS = 16.0;
const float WATER_PLANT_ALPHA = 0.1;
const float WATER_PLANT_CROSS_HALF = 0.45;
const float DRY_PLANT_CROSS_HALF = 0.4;
const float WATER_FAN_COS = 0.92387953;
const float WATER_FAN_SIN = 0.38268343;
const float WATER_WALL_FAN_PIVOT = 14.0 / WATER_PLANT_TEXELS;
const float WATER_PICKLE_HALF = 2.0;
const uint WATER_PLANT_HIT = 1u << 31u;

struct WaterPlantQuad {
    vec3 corner;
    vec3 edgeU;
    vec3 edgeV;
};

WaterPlantQuad waterPlantCross(vec3 topCenter, float halfWidth, float height, bool second) {
    vec3 halfEdge = halfWidth * vec3(1.0, 0.0, second ? 1.0 : -1.0);
    return WaterPlantQuad(topCenter - halfEdge, 2.0 * halfEdge, vec3(0.0, -height, 0.0));
}

WaterPlantQuad waterSeagrassQuad(int face) {
    float line = (face & 1) == 0 ? 0.25 : 0.75;
    float alongX = float(face < 2);
    return WaterPlantQuad(vec3(line * (1.0 - alongX), 1.0, line * alongX),
        vec3(alongX, 0.0, 1.0 - alongX), vec3(0.0, -1.0, 0.0));
}

vec3 waterPlantBack(int facing) {
    float side = facing < 2 ? 1.0 : -1.0;
    return vec3(-float(facing & 1), 0.0, float(1 - (facing & 1))) * side;
}

WaterPlantQuad waterCoralFanQuad(int facing, bool wall, bool second) {
    vec3 back = waterPlantBack(facing);
    vec3 right = vec3(back.z, 0.0, -back.x);
    float height = wall ? (second ? -WATER_FAN_SIN : WATER_FAN_SIN) / WATER_FAN_COS : -WATER_FAN_SIN;
    float baseY = wall ? 0.5 - WATER_WALL_FAN_PIVOT * height : WATER_FAN_SIN;
    vec3 corner = vec3(0.5, baseY, 0.5) - 0.5 * right - (wall ? 0.5 : WATER_FAN_COS) * back;
    return WaterPlantQuad(corner, right, back * (wall ? 1.0 : WATER_FAN_COS) + vec3(0.0, height, 0.0));
}

// シーピクルスの本数別の胴の中心 X/Z と高さ (いずれも 1/16 ブロック)
const uvec2 WATER_PICKLE_MODELS[4] = uvec2[4](uvec2(0x688u, 0u), uvec2(0x4aa655u, 0u),
    uvec2(0x4446b8u, 0x66au), uvec2(0x4cb644u, 0x7a466bu));

vec3 waterPickleModel(int count, int stem) {
    uint model = WATER_PICKLE_MODELS[count - 1][stem >> 1];
    uint part = model >> uint(12 * (stem & 1));
    return vec3(uvec3(part, part >> 8u, part >> 4u) & 15u);
}

bool hitWaterPlantQuad(WaterPlantQuad quad, vec3 ro, vec3 dir, float t0, float t1,
                      out float t, out vec3 normal, out vec2 uv, int flipAxis) {
    vec3 n = cross(quad.edgeV, quad.edgeU);
    float nd = dot(n, dir);
    if (abs(nd) < 1e-7) return false;
    t = dot(n, quad.corner - ro) / nd;
    if (t < t0 || t >= t1) return false;
    vec3 pos = ro + t * dir - quad.corner;
    // U の長さが 1 でないのは十字だけ。V は傾きやピクルスの高さで変わる
    uv = vec2(dot(pos, quad.edgeU) / dot(quad.edgeU, quad.edgeU), dot(pos, quad.edgeV) / dot(quad.edgeV, quad.edgeV));
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return false;
    if (nd > 0.0 && flipAxis >= 0) uv = flipAxis != 0 ? vec2(uv.x, 1.0 - uv.y) : vec2(1.0 - uv.x, uv.y);
    normal = normalize(n) * -sign(nd);
    return true;
}

bool hitWaterPickleBody(vec3 stem, vec3 ro, vec3 rdInv, float t0, float t1, out float t, out vec3 normal) {
    vec3 lo = vec3(stem.x - WATER_PICKLE_HALF, 0.0, stem.z - WATER_PICKLE_HALF);
    vec3 hi = stem + vec3(WATER_PICKLE_HALF, 0.0, WATER_PICKLE_HALF);
    vec3 tn = min((lo - ro) * rdInv, (hi - ro) * rdInv);
    vec3 tf = max((lo - ro) * rdInv, (hi - ro) * rdInv);
    t = maxOf(tn);
    if (t < t0 || t >= min(t1, minOf(tf))) return false;
    vec3 axis = tn.y == t ? vec3(0.0, 1.0, 0.0) : tn.x == t ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0);
    normal = -sign(rdInv) * axis;
    return true;
}

vec2 waterPickleBodyUv(vec3 stem, vec3 pos, vec3 normal) {
    vec3 p = pos - vec3(stem.x - WATER_PICKLE_HALF, 0.0, stem.z - WATER_PICKLE_HALF);
    // 上面の切り抜きは直下にも同じ大きさの面がある。胴はその下の不透明な模様で代表させる
    if (abs(normal.y) > 0.5) return p.xz + vec2(8.0, 1.0);
    float u = abs(normal.x) > 0.5 ? (normal.x > 0.0 ? 16.0 - p.z : 8.0 + p.z) : (normal.z > 0.0 ? p.x : 8.0 - p.x);
    return vec2(u, 5.0 + stem.y - p.y);
}

bool traceWaterPlantFace(ivec3 cell, int id, vec3 ro, vec3 dir, vec3 rdInv, float t0, float t1,
                         out float hitT, out vec3 hitNormal, inout uint faceColorSky) {
    int base = waterVoxelFaceCellBase(cell);
    if (base < 0) return false;
    uvec4 data = waterVoxelFace.faces[base];
    if (data.x != 0u || data.y == 0u) return false;
    bool pickle = id == BLOCK_LIGHT_BASE + LIGHT_SEA_PICKLE;
    vec2 uvLo = unpackWaterFaceUv(data.y);
    vec2 uvHi = unpackWaterFaceUv(data.z);
    vec2 atlas = vec2(textureSize(waterTerrainAtlas, 0));
    bool swapAxes;
    vec2 axisSign;
    if (pickle) {
        uvec2 q = WATER_PICKLE_UV_MASK - (uvec2(data.y >> 17u, data.y >> 2u) & WATER_PICKLE_UV_MASK);
        uvLo = round(vec2(q) / float(WATER_PICKLE_UV_MASK) * atlas) / atlas;
        uvHi = uvLo + unpackWaterFaceUv(data.z);
        // 90 度刻みの回転なので、一般の行列でなく x/z の入れ替えと符号だけで胴と突起を同じ向きで辿る
        swapAxes = (data.y & 1u) != 0u;
        float side = (data.y & 2u) == 0u ? 1.0 : -1.0;
        axisSign = vec2(side, swapAxes ? -side : side);
        ro.xz = ((swapAxes ? ro.zx : ro.xz) - 0.5) * axisSign + 0.5;
        dir.xz = (swapAxes ? dir.zx : dir.xz) * axisSign;
        rdInv.xz = (swapAxes ? rdInv.zx : rdInv.xz) * axisSign;
    }
    // スプライトの境界では隣を読まないよう、テクセル中心までの UV に写す
    vec2 pad = 0.5 / atlas;
    uvLo += pad;
    uvHi -= pad;
    bool grass = id == BLOCK_SEAGRASS;
    float crossHalf = id <= BLOCK_PLANT_TALL_UPPER ? DRY_PLANT_CROSS_HALF : WATER_PLANT_CROSS_HALF;
    bool floorFan = id == BLOCK_CORAL_FAN;
    bool wallFan = !pickle && id >= BLOCK_CORAL_WALL_FAN_FIRST;
    int pickles = int(data.w >> 30u) + 1;
    int faceCount = pickle ? pickles * 2 : (grass || floorFan ? 4 : 2);
    hitT = t1;
    vec3 body;
    if (pickle) {
        // 不透明な胴は先に最近点を求め、切り抜きのループに箱の交差と着色を展開しない
        vec3 boxRo = ro * WATER_PLANT_TEXELS;
        vec3 boxInv = rdInv / WATER_PLANT_TEXELS;
        for (int i = 0; i < pickles; i++) {
            vec3 stem = waterPickleModel(pickles, i);
            float t;
            vec3 normal;
            if (!hitWaterPickleBody(stem, boxRo, boxInv, t0, hitT, t, normal)) continue;
            hitT = t;
            hitNormal = normal;
            body = stem;
        }
    }
    float bodyT = hitT;
    vec3 rgb;
    for (int face = 0; face < faceCount; face++) {
        float t;
        vec3 normal;
        vec2 uv;
        bool second = (face & 1) != 0;
        WaterPlantQuad quad;
        if (grass) quad = waterSeagrassQuad(face);
        else if (floorFan || wallFan) quad = waterCoralFanQuad(wallFan ? id - BLOCK_CORAL_WALL_FAN_FIRST : face, wallFan, second);
        else if (pickle) {
            vec3 stem = waterPickleModel(pickles, face >> 1);
            quad = waterPlantCross((stem + vec3(0.0, 2.7, 0.0)) / WATER_PLANT_TEXELS,
                0.5 / WATER_PLANT_TEXELS, 3.5 / WATER_PLANT_TEXELS, second);
        } else quad = waterPlantCross(vec3(0.5, 1.0, 0.5), crossHalf, 1.0, second);
        if (!hitWaterPlantQuad(quad, ro, dir, t0, hitT, t, normal, uv, pickle ? -1 : int(floorFan))) continue;
        if (pickle) {
            float u = second ? 13.0 + 2.0 * uv.x : 3.0 - 2.0 * uv.x;
            uv = vec2(u, 5.0 * uv.y) / WATER_PLANT_TEXELS;
        }
        vec4 pixel = textureLod(waterTerrainAtlas, mix(uvLo, uvHi, uv), 0.0);
        if (pixel.a < WATER_PLANT_ALPHA) continue;
        hitT = t;
        hitNormal = normal;
        rgb = pixel.rgb;
    }
    if (hitT >= t1) return false;
    if (pickle) {
        if (hitT == bodyT) {
            vec2 uv = waterPickleBodyUv(body, (ro + hitT * dir) * WATER_PLANT_TEXELS, hitNormal) / WATER_PLANT_TEXELS;
            rgb = textureLod(waterTerrainAtlas, mix(uvLo, uvHi, uv), 0.0).rgb;
        }
        vec2 local = hitNormal.xz * axisSign;
        hitNormal.xz = swapAxes ? local.yx : local;
    }
    vec3 tint = unpackUnorm4x8(data.w).rgb;
    // 線形化は照明の直前にし、追跡から着色へ色と sky を 1 語で渡す
    faceColorSky = packUnorm4x8(vec4(rgb * tint, 0.0)) | (data.w & 0x3F000000u) | WATER_PLANT_HIT;
    return true;
}
#endif

#endif
