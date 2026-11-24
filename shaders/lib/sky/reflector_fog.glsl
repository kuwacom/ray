/*
 * 反射光の光芒 (REFLECTOR_FOG / REFLECTOR_WATER_FOG、sky モジュール。fog_march.csh が VL の内散乱に足す)
 * 太陽の光芒が霧の粒に影マップの光を当てるのと同じく、反射光も霧・水の粒を照らす。粒が受ける反射光は面と同じ関数
 * (lib/surface/reflector_light.glsl reflectorLightAt) で、面の cos の代わりに位相関数を掛ける
 * 視線の上の 1 点 (REFLECTOR_FOG_DISTANCE まで一様な乱数) だけで求め、VL の時間の蓄積が平均する (1 点の推定 = 点の値 x 区間の長さ)
 * 点までの透過率はその点の消散で近似する (反射光の届く近くだけなので、霧の濃淡の差は小さい)
 */
#ifndef SKY_REFLECTOR_FOG_GLSL
#define SKY_REFLECTOR_FOG_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/sky/fog.glsl"
//@include "/lib/sky/volumetrics.glsl"
//@include "/lib/surface/reflector_light.glsl"

#if defined REFLECTOR_FOG || defined REFLECTOR_WATER_FOG
// 反射光の光芒を求める視線の長さ (ブロック)。反射光は反射体の近くにしか無い
const float REFLECTOR_FOG_DISTANCE = 32.0;
// 霧の粒の位相 (霧粒の前方に尖った山を Henyey-Greenstein で近似、等方の割合)。水は volumetrics.glsl の水の粒と同じ
const vec2 REFLECTOR_FOG_PHASE = vec2(0.7, 0.3);

/*
 * 視線 dir (カメラから、単位) の、地形までの距離 endDist の手前の反射光の内散乱。water: カメラが水の中
 * noise: 点を選ぶ乱数 (0-1)
 */
vec3 reflectorFogScatter(vec3 dir, float endDist, float noise, bool water) {
    float len = min(endDist, REFLECTOR_FOG_DISTANCE);
    if (len <= 0.0) return vec3(0.0);
    float t = len * noise;
    vec3 p = dir * t;
    if (water) {
#ifdef REFLECTOR_WATER_FOG
        vec3 e = reflectorLightAt(reflectorVolume(playerToVoxel(p), dir, vec2(WATER_PHASE_G, WATER_PHASE_ISO)), 1);
        return exp(-waterExtinction() * t) * waterScattering() * e * (len * optVlStrength);
#else
        return vec3(0.0);
#endif
    }
#if defined REFLECTOR_FOG && defined HAS_SKY
    vec2 density = fogDensityAt(p, fogMedium());
    float extinction = density.x + density.y;
    if (extinction < 1e-7) return vec3(0.0);
    vec3 e = reflectorLightAt(reflectorVolume(playerToVoxel(p), dir, REFLECTOR_FOG_PHASE), 1);
    return exp(-extinction * t) * (density.x * FOG_HAZE_TINT + density.y) * e * (FOG_ALBEDO * FOG_VL_STRENGTH * len);
#else
    return vec3(0.0);
#endif
}
#endif

#endif
