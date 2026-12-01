#ifndef SURFACE_GLASS_OPTICS_GLSL
#define SURFACE_GLASS_OPTICS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/shadow_volume.glsl"
//@include "/lib/light/voxel.glsl"

#if GLASS_MATERIAL > 0
// ガラスは GLASS_IOR (1.5)、水は WATER_IOR (1.333) と同じ値を使う
const float GLASS_OPTICAL_ICE_IOR = 1.309;
const float GLASS_OPTICAL_HONEY_IOR = 1.50;
const float GLASS_OPTICAL_SLIME_IOR = 1.35; // ゲルの近似
const float GLASS_FACE_INSET = 1.0 / 64.0;

float glassOpticalF0(float ior) { return sqr((ior - 1.0) / (ior + 1.0)); }

// 凹凸の法線で表裏やボクセルを決めると、浅い角度で同じ面の上でも判定が反転する
vec3 glassFaceAxis(vec3 n) {
    vec3 a = abs(n);
    if (a.x >= max(a.y, a.z)) return vec3(sign(n.x), 0.0, 0.0);
    if (a.y >= a.z) return vec3(0.0, sign(n.y), 0.0);
    return vec3(0.0, 0.0, sign(n.z));
}

vec3 glassCellTransmittance(int id) {
    return COLORED_SHADOW_TRANSMITTANCE(floodCellTransmittance(id));
}

// 空気に挟まれた平行な面では、内側の往復ごとに F² Ti² が掛かるので幾何級数にできる
void glassSlabFresnel(float f, vec3 ti, out vec3 reflection, out vec3 transmission) {
    vec3 ft = f * ti;
    // F = 1 では最初の面で全て反射する。透過が 0 になる分子をそのまま使う
    transmission = sqr(1.0 - f) * ti / max((1.0 - ft) * (1.0 + ft), EPS);
    reflection = f + transmission * ft;
}
#endif

#endif
