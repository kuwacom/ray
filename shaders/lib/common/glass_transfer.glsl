#ifndef COMMON_GLASS_TRANSFER_GLSL
#define COMMON_GLASS_TRANSFER_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/surface/brdf.glsl"

// 影マップとガラス越しの色で、透過率の彩度と上限を揃える
#define COLORED_SHADOW_TRANSMITTANCE(transmittance) min(applySaturation(transmittance, SHADOW_COLORED_SATURATION), 1.0)

#if GLASS_MATERIAL > 0
vec3 opticalGlassCellTint(vec4 tint, float density) {
    vec3 base = min(applySaturation(tint.rgb * (1.0 - tint.a), LIGHT_TRANSLUCENT_TINT_SATURATION), 1.0);
    base = COLORED_SHADOW_TRANSMITTANCE(base);
    // 密度は透過率を混ぜず、Beer-Lambert の吸収係数だけに掛ける
    return pow(max(base, vec3(EPS)), vec3(density));
}

// ガラスは GLASS_IOR (1.5)、水は WATER_IOR (1.333) と同じ値を使う
const float GLASS_OPTICAL_ICE_IOR = 1.309;
const float GLASS_OPTICAL_HONEY_IOR = 1.50;
const float GLASS_OPTICAL_SLIME_IOR = 1.35; // ゲルの近似

float glassOpticalIor(int id) {
    if (id == BLOCK_ICE) return GLASS_OPTICAL_ICE_IOR;
    if (id == BLOCK_SLIME) return GLASS_OPTICAL_SLIME_IOR;
    if (id == BLOCK_HONEY) return GLASS_OPTICAL_HONEY_IOR;
    return GLASS_IOR;
}

float glassThickness(int id, float normalY) {
    return isGlassPaneBlock(id) && abs(normalY) < 0.5 ? 2.0 / 16.0 : 1.0;
}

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

// すでに彩度・吸収・界面の透過を掛けて書いたガラス。従来の半透明 (0.5) と水 (1.0) の間を使う
const float GLASS_SHADOW_KIND = 0.625;
// 散乱は薄く留め、ガラスの色の大半は合成時に影と同じ透過率で付ける
const float COLORED_GLASS_SCATTER = 0.05;

float glassCoreScatter(int id) {
    return id == BLOCK_GLASS || id == BLOCK_GLASS_PANE ? 0.0 : COLORED_GLASS_SCATTER;
}

vec3 glassDirectTransmission(int id, vec3 cellTint, float cosine, float thickness) {
    float ior = glassOpticalIor(id);
    vec3 absorption = glassAbsorption(cellTint, cosine, ior, thickness);
    vec3 reflection, transmission;
    glassSlabFresnel(fresnelDielectric(cosine, ior), absorption, reflection, transmission);
    return transmission;
}
#endif

#endif
