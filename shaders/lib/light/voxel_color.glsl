/*
 * ボクセルの面の色 (light モジュール, GI_BOUNCE_TEXTURE)
 * 影パスが面のテクスチャ (今のリソースパックのアトラス) の平均の色を voxelBlockImg の上位 16 bit に書き、
 * 照り返しの色 (GI のボクセルの当たり・floodfill の壁・発光ブロックの面・反射体の色) はそれを読む
 * 色の無いセル (設定 OFF、テクスチャが透明、範囲の外、ID の食い違い) は ID ごとの表 (バニラのテクスチャの平均、getBlockAlbedo) に戻す
 * 1 つのセルには 1 面の色しか持てないので、上向きの面の色を優先し (地面の照り返し)、bit 15 にどちらの面かを残す。
 * 違う向きの面を読む時は表の上面と側面の比で移す (草ブロックの側面は上面の緑から土の色へ)
 */
#ifndef LIGHT_VOXEL_COLOR_GLSL
#define LIGHT_VOXEL_COLOR_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/voxel_read.glsl"

// 色の欄: bit 16-31。bit 15 (欄の中) = 上向きの面の色、14-10 / 9-5 / 4-0 = sRGB の r g b
const uint VOXEL_COLOR_SHIFT = 16u;
const uint VOXEL_COLOR_UP = 0x8000u;
const float VOXEL_COLOR_LEVELS = 31.0;
// 向きを移す時の比の分母の下限 (表の真っ黒な面で割らない)
const float VOXEL_COLOR_RATIO_FLOOR = 0.02;
// 上向きの面とみなす法線の y
const float VOXEL_COLOR_UP_NORMAL_Y = 0.5;

// 線形のアルベドを色の欄 (16 bit) へ。0 は「色なし」なので、真っ黒な側面も 1 にする
uint packVoxelColor(vec3 albedo, bool up) {
    uvec3 q = uvec3(round(saturate(linearToSrgb(albedo)) * VOXEL_COLOR_LEVELS));
    uint c = (q.r << 10u) | (q.g << 5u) | q.b | (up ? VOXEL_COLOR_UP : 0u);
    return max(c, 1u);
}

/*
 * 面の照り返しの色 (線形)。voxelData はそのセルの voxelBlockImg の値、voxelId は当たったブロック
 * faceNormal が上向きなら上面の色。向きの分からない所 (壁の平均) は vec3(0.0) で側面
 */
vec3 readVoxelAlbedo(uint voxelData, int voxelId, vec3 faceNormal) {
    vec3 table = getBlockAlbedo(voxelId, faceNormal);
#ifdef GI_BOUNCE_TEXTURE
    uint c = voxelData >> VOXEL_COLOR_SHIFT;
    if (c == 0u || unpackVoxelBlockId(voxelData) != voxelId) return table;
    vec3 a = srgbToLinear(vec3(uvec3(c >> 10u, c >> 5u, c) & 31u) / VOXEL_COLOR_LEVELS);
    bool up = faceNormal.y > VOXEL_COLOR_UP_NORMAL_Y;
    if (((c & VOXEL_COLOR_UP) != 0u) != up) {
        vec3 recorded = getBlockAlbedo(voxelId, up ? vec3(0.0) : vec3(0.0, 1.0, 0.0));
        a = min(a * table / max(recorded, VOXEL_COLOR_RATIO_FLOOR), vec3(1.0));
    }
    return a;
#else
    return table;
#endif
}

vec3 readVoxelAlbedo(uint voxelData, int voxelId) { return readVoxelAlbedo(voxelData, voxelId, vec3(0.0)); }

#endif
