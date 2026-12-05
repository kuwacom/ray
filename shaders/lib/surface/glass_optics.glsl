#ifndef SURFACE_GLASS_OPTICS_GLSL
#define SURFACE_GLASS_OPTICS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/material.glsl"
//@include "/lib/light/glass_coat.glsl"

#if TRANSLUCENT_BLOCK_MATERIAL > 0 || TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
// ガラスは GLASS_IOR (1.5)、水は WATER_IOR (1.333) と同じ値を使う
const float GLASS_OPTICAL_ICE_IOR = 1.309;
const float GLASS_OPTICAL_HONEY_IOR = 1.50;
const float GLASS_OPTICAL_SLIME_IOR = 1.35; // ゲルの近似
const float GLASS_FACE_INSET = 1.0 / 64.0;

float glassOpticalIor(int id) {
    if (id == BLOCK_ICE) return GLASS_OPTICAL_ICE_IOR;
    if (id == BLOCK_SLIME) return GLASS_OPTICAL_SLIME_IOR;
    if (id == BLOCK_HONEY) return GLASS_OPTICAL_HONEY_IOR;
    return GLASS_IOR;
}

bool isGlassVolume(int id) { return id == BLOCK_ICE || id == BLOCK_SLIME || id == BLOCK_HONEY; }

float glassThickness(int id, float normalY) {
    return isGlassPaneBlock(id) && abs(normalY) < 0.5 ? 2.0 / 16.0 : 1.0;
}

float glassOpticalF0(float ior) { return sqr((ior - 1.0) / (ior + 1.0)); }

// 凹凸の法線で表裏やボクセルを決めると、浅い角度で同じ面の上でも判定が反転する
vec3 glassFaceAxis(vec3 n) {
    vec3 a = abs(n);
    if (a.x >= max(a.y, a.z)) return vec3(sign(n.x), 0.0, 0.0);
    if (a.y >= a.z) return vec3(0.0, sign(n.y), 0.0);
    return vec3(0.0, 0.0, sign(n.z));
}

vec3 glassCellTransmittance(int id) { return getTint(getTintIndex(id)).rgb; }

#if TRANSLUCENT_BLOCK_MATERIAL > 0
// 経路追跡を入れるまでは、立方体の面の直裏に接する 1 セルまでを数える
int glassBackCell(vec3 playerPos, vec3 face, int surfaceId) {
    if (!isGlassBlock(surfaceId)) return BLOCK_AIR;
    ivec3 cell = ivec3(floor(playerToVoxel(playerPos) - face * GLASS_FACE_INSET));
    if (!isInVoxelVolume(cell) || fetchVoxelBlockId(cell) != surfaceId) return BLOCK_AIR;
    ivec3 back = cell - ivec3(face);
    if (!isInVoxelVolume(back)) return BLOCK_AIR;
    int backId = fetchVoxelBlockId(back);
    return isGlassBlock(backId) ? backId : BLOCK_AIR;
}
#endif

vec3 glassAbsorption(vec3 cellTint, float cosine, float ior, float thickness) {
    float cosInside = sqrt(1.0 - (1.0 - sqr(cosine)) / sqr(ior));
    return pow(cellTint, vec3(thickness / cosInside));
}

// 空気に挟まれた平行な面では、内側の往復ごとに F² Ti² が掛かるので幾何級数にできる
void glassSlabFresnel(float f, vec3 ti, out vec3 reflection, out vec3 transmission) {
    vec3 ft = f * ti;
    // F = 1 では最初の面で全て反射する。透過が 0 になる分子をそのまま使う
    transmission = sqr(1.0 - f) * ti / max((1.0 - ft) * (1.0 + ft), EPS);
    reflection = f + transmission * ft;
}

#ifdef RAY_GLASS_COAT_ACTIVE
float clearGlassCoatStrength(vec3 playerPos, vec3 face) {
#if VOXEL_VOLUME > 0
    ivec3 cell = ivec3(floor(playerToVoxel(playerPos) - face * GLASS_FACE_INSET));
    if (isInVoxelVolume(cell)) {
        int id = fetchVoxelBlockId(cell);
        int index = glassCoatIndex(id);
        if (index >= 0) return fetchGlassCoat(index);
    }
#endif
    // 深度しか持たない透明な画素は、範囲外やボクセル化されなかった面を普通のガラスとみなす
    return fetchGlassCoat(0);
}

// 反射コートは入射面だけに掛け、内部の往復には両面それぞれの反射率を使う
void glassSlabFresnel2(float fIn, float fOut, vec3 ti, out vec3 reflection, out vec3 transmission) {
    vec3 ftOut = fOut * ti;
    vec3 passThrough = (1.0 - fIn) * ti / max(1.0 - fIn * ti * ftOut, EPS);
    transmission = (1.0 - fOut) * passThrough;
    reflection = fIn + (1.0 - fIn) * passThrough * ftOut;
}
#endif

vec3 glassDirectTransmission(int id, vec3 cellTint, float cosine, float thickness) {
    float ior = glassOpticalIor(id);
    vec3 absorption = glassAbsorption(cellTint, cosine, ior, thickness);
    vec3 reflection, transmission;
#ifdef RAY_GLASS_COAT_ACTIVE
    float fd = fresnelDielectric(cosine, ior);
    glassSlabFresnel2(glassCoatFresnel(fd, glassCoatStrength(id)), fd, absorption, reflection, transmission);
#else
    glassSlabFresnel(fresnelDielectric(cosine, ior), absorption, reflection, transmission);
#endif
    return transmission;
}
#endif

#if TRANSLUCENT_BLOCK_MATERIAL > 0 || TRANSLUCENT_BLOCK_REFRACTION_MODE > 0 || (RAY_WATER_SHAPE_FACES && defined WATER_REFRACTION_RESOLVE)
// 1 ブロックを 1 m とみなす。氷の緑とスライムの値は近似、ハチミツは 1 ブロックの透過色から換算
const float ICE_ABSORPTION_SCALE = 1.0;
vec3 glassVolumeAbsorption(int id) {
    if (id == BLOCK_ICE) return vec3(0.50, 0.05, 0.005) * ICE_ABSORPTION_SCALE;
    if (id == BLOCK_HONEY) return -log(vec3(0.831, 0.571, 0.037));
    return vec3(0.60, 0.11, 0.78);
}
#endif

#endif
