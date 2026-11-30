#ifndef SURFACE_WATER_VOXEL_FACE_GLSL
#define SURFACE_WATER_VOXEL_FACE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/surface_scratch.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/block_data.glsl"

/*
 * 近くの単位面のアトラスの UV (影パスの地形の頂点が記録し、compute とフラグメントが customTexture のアトラスで読む)
 * 水の屈折の方式 D の水底と、ボクセルで辿った反射の当たり (REFLECTION_VOXEL_TEXTURE) が使う
 */
#if RAY_VOXEL_FACE_TABLE && (defined WATER_VOXEL_FACE_WRITE || defined WATER_VOXEL_FACE_READ || defined REFLECTION_VOXEL_FACE_READ)
#if RAY_REFLECTION_VOXEL_TEXTURE > 0
// 反射の当たりはカメラの周りのどの向きにもあるので、水平に ±R、縦に ±R/2 のセルの 6 面 (天井の下の面も映る)
const ivec3 WATER_FACE_SIZE = ivec3(2, 1, 2) * RAY_REFLECTION_VOXEL_TEXTURE;
const ivec3 WATER_FACE_ORIGIN = -WATER_FACE_SIZE / 2;
const int WATER_FACE_SLOTS = 6;
#else
// 近景の水底と段差だけ
const ivec3 WATER_FACE_SIZE = ivec3(32, 8, 32);
const ivec3 WATER_FACE_ORIGIN = ivec3(-16, -8, -16);
const int WATER_FACE_SLOTS = 5;
#endif
// 語の最上位 bit は頂点色の無い四角形の印。1 つの面に地と色を掛ける重ね (草ブロックの側面) があると、atomicMax で地の UV と色を選ぶ
const uint WATER_FACE_PLAIN = 0x80000000u;
// UV は u 16 bit、v 15 bit (最上位は印)
const vec2 WATER_FACE_UV_LEVELS = vec2(65535.0, 32767.0);
const float WATER_FACE_SKY_LEVELS = 127.0;

int waterVoxelFaceCellBase(ivec3 cell) {
    ivec3 c = cell - VOXEL_HALF - WATER_FACE_ORIGIN;
#if RAY_REFLECTION_VOXEL_TEXTURE > 0
    // 水中では水面の裏が下を映す。上の空きの一部を水底へ回し、表のサイズを増やさない
    c.y += isEyeInWater == 1 ? RAY_REFLECTION_VOXEL_TEXTURE / 4 : 0;
#endif
    if (any(greaterThanEqual(uvec3(c), uvec3(WATER_FACE_SIZE)))) return -1;
    return (c.x + WATER_FACE_SIZE.x * (c.z + WATER_FACE_SIZE.z * c.y)) * WATER_FACE_SLOTS;
}

int waterVoxelFaceOffset(int axis, bool positive) {
    return axis == 1 ? (positive ? 0 : 5) : 1 + (axis == 2 ? 2 : 0) + int(positive);
}

ivec2 waterVoxelFaceAxes(int axis) {
    return axis == 0 ? ivec2(2, 1) : axis == 1 ? ivec2(0, 2) : ivec2(0, 1);
}

#ifdef WATER_VOXEL_FACE_VERTEX
const float WATER_FACE_CORNER_EPS = 0.01;
// 頂点色がこれ以上なら色を掛けない四角形
const float WATER_FACE_PLAIN_TINT = 0.999;

void storeWaterVoxelFace(ivec3 cell, vec3 midOffset, vec3 normal, vec2 uv, vec3 tint, float sky) {
    int i = waterVoxelFaceCellBase(cell);
    if (i < 0) return;
    // セルの境にある軸平行な単位面だけ。段・葉・板などに別の面の UV を当てはめない
    if (any(greaterThan(abs(abs(midOffset) - 0.5), vec3(WATER_FACE_CORNER_EPS)))) return;
    int axis = abs(normal.x) > 0.99 ? 0 : abs(normal.y) > 0.99 ? 1 : 2;
    if (abs(normal[axis]) <= 0.99 || (WATER_FACE_SLOTS == 5 && axis == 1 && normal.y < 0.0) || normal[axis] * midOffset[axis] >= 0.0) return;
    ivec2 axes = waterVoxelFaceAxes(axis);
    int corner = int(midOffset[axes.x] < 0.0) + 2 * int(midOffset[axes.y] < 0.0);
    if (corner == 3) return;
    i += waterVoxelFaceOffset(axis, normal[axis] > 0.0);
    uint plain = all(greaterThanEqual(tint, vec3(WATER_FACE_PLAIN_TINT))) ? WATER_FACE_PLAIN : 0u;
    uvec2 q = uvec2(round(saturate(uv) * WATER_FACE_UV_LEVELS));
    atomicMax(waterVoxelFace.faces[i][corner], max(q.x | (q.y << 16u) | plain, 1u));
    if (corner == 0) {
        uint w = (packUnorm4x8(vec4(tint, 0.0)) & 0x00FFFFFFu) | (uint(round(saturate(sky) * WATER_FACE_SKY_LEVELS)) << 24u) | plain;
        atomicMax(waterVoxelFace.faces[i].w, w);
    }
}
#endif

#if defined WATER_VOXEL_FACE_READ || defined REFLECTION_VOXEL_FACE_READ
uniform sampler2D waterTerrainAtlas;

vec2 unpackWaterFaceUv(uint w) {
    return vec2(uvec2(w, w >> 16u) & uvec2(0xFFFFu, 0x7FFFu)) / WATER_FACE_UV_LEVELS;
}

float waterFaceSky(uint w) {
    return float((w >> 24u) & 0x7Fu) / WATER_FACE_SKY_LEVELS;
}

#ifdef WATER_VOXEL_FACE_READ
bool readWaterVoxelFace(ivec3 cell, vec3 hitVoxel, vec3 N, float footprint, int block, out vec3 albedo, out float sky) {
    int i = waterVoxelFaceCellBase(cell);
    if (i < 0) return false;
    int axis = abs(N.x) > 0.5 ? 0 : abs(N.y) > 0.5 ? 1 : 2;
    if (WATER_FACE_SLOTS == 5 && axis == 1 && N.y < 0.0) return false;
    i += waterVoxelFaceOffset(axis, N[axis] > 0.0);
    uvec4 data = waterVoxelFace.faces[i];
    if (any(equal(data.xyz, uvec3(0u)))) return false;
    // 地と重ねの隅が混ざった面 (印の違う隅がある) は読まない
    if (any(notEqual(data.xyz & WATER_FACE_PLAIN, uvec3(data.w & WATER_FACE_PLAIN)))) return false;
    vec2 uv0 = unpackWaterFaceUv(data.x);
    vec2 du = unpackWaterFaceUv(data.y) - uv0;
    vec2 dv = unpackWaterFaceUv(data.z) - uv0;
    vec2 atlas = vec2(textureSize(waterTerrainAtlas, 0));
    // 同じ軸の UV が動くなら、別々の四角形の頂点を拾っている
    if (maxOf(abs(du * atlas)) < 1.0 || maxOf(abs(dv * atlas)) < 1.0 || maxOf(min(abs(du * atlas), abs(dv * atlas))) > 0.5) return false;
    ivec2 axes = waterVoxelFaceAxes(axis);
    vec3 p = hitVoxel - vec3(cell);
    vec2 f = saturate(vec2(p[axes.x], p[axes.y]));
    float lod = log2(max(footprint * max(maxOf(abs(du * atlas)), maxOf(abs(dv * atlas))), 1.0));
    vec4 tint = unpackUnorm4x8(data.w);
    vec3 rgb = textureLod(waterTerrainAtlas, uv0 + du * f.x + dv * f.y, lod).rgb;
    albedo = applyColorBlockAlbedo(block, srgbToLinear(rgb * tint.rgb), isPatternAlbedoBlock(block) ? colorBlockMeanMax(block) : 0.0);
    sky = waterFaceSky(data.w);
    return true;
}
#endif

#ifdef REFLECTION_VOXEL_FACE_READ
// 模様の比の分母の下限 (真っ黒なスプライトで割らない)
const float VOXEL_FACE_MEAN_FLOOR = 0.02;

/*
 * 反射の当たりの面の模様。rgb = スプライト全体のミップに対する線形の比 (sRGB の 2 乗で近似。頂点色は比で消える)、a = アルファ
 * ボクセルの面の平均の色 (反射率の設定込み) に掛けて使う。反射の compute は NVIDIA の最適化の打ち切りの際にあるので、
 * 水の屈折 (readWaterVoxelFace) と違い、反射率の表・頂点色・UV の小さすぎる面の検査を展開しない
 * 窓の外、単位面でない、四角形が混ざった面は false。footprint: 当たりの点での画素の大きさ (ブロック)
 */
bool readVoxelFacePattern(ivec3 cell, vec3 hitVoxel, vec3 N, float footprint, out vec4 pattern, out float sky) {
    int i = waterVoxelFaceCellBase(cell);
    if (i < 0) return false;
    int axis = abs(N.x) > 0.5 ? 0 : abs(N.y) > 0.5 ? 1 : 2;
    uvec4 data = waterVoxelFace.faces[i + waterVoxelFaceOffset(axis, N[axis] > 0.0)];
    if (any(equal(data.xyz, uvec3(0u))) || any(notEqual(data.xyz & WATER_FACE_PLAIN, uvec3(data.w & WATER_FACE_PLAIN)))) return false;
    vec2 uv0 = unpackWaterFaceUv(data.x);
    vec2 atlas = vec2(textureSize(waterTerrainAtlas, 0));
    vec2 du = (unpackWaterFaceUv(data.y) - uv0) * atlas;
    vec2 dv = (unpackWaterFaceUv(data.z) - uv0) * atlas;
    // 同じ軸の UV が動くなら、別々の四角形の頂点を拾っている
    if (maxOf(min(abs(du), abs(dv))) > 0.5) return false;
    vec3 p = hitVoxel - vec3(cell);
    vec2 f = saturate(axis == 0 ? p.zy : axis == 1 ? p.xz : p.xy);
    float side = maxOf(abs(du) + abs(dv));
    vec4 t = textureLod(waterTerrainAtlas, uv0 + (du * f.x + dv * f.y) / atlas, log2(max(footprint * side, 1.0)));
    vec3 mean = textureLod(waterTerrainAtlas, uv0 + 0.5 * (du + dv) / atlas, log2(side)).rgb;
    pattern = vec4(sqr(t.rgb / max(mean, VOXEL_FACE_MEAN_FLOOR)), t.a);
    sky = waterFaceSky(data.w);
    return true;
}
#endif
#endif
#endif

#endif
