/*
 * 反射光の光芒 (REFLECTOR_FOG / REFLECTOR_WATER_FOG、sky モジュール。fog_march.csh が VL の内散乱に足す)
 * 太陽の光芒が霧の粒に影マップの光を当てるのと同じく、反射光も霧・水の粒を照らす。粒が受ける反射光は面と同じ関数
 * (lib/surface/reflector_light.glsl reflectorLightAt) で、面の cos の代わりに位相関数を掛ける
 * 視線の上の 1 点 (REFLECTOR_FOG_DISTANCE まで一様な乱数) の、経路 (太陽の面・光源と面の組) 1 つだけで求め、VL の時間の蓄積が平均する
 * (1 点の推定 = 点の値 x 区間の長さ、経路は数の比で戻す。全部の経路を求めると VL の画素ごとに着色点と同じ重さになる)
 * 点までの透過率はその点の消散で近似する (反射光の届く近くだけなので、霧の濃淡の差は小さい)
 */
#ifndef SKY_REFLECTOR_FOG_GLSL
#define SKY_REFLECTOR_FOG_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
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
 * noise: 点を選ぶ乱数と経路を選ぶ乱数 (0-1)
 */
vec3 reflectorFogScatter(vec3 dir, float endDist, vec2 noise, bool water) {
    float len = min(endDist, REFLECTOR_FOG_DISTANCE);
    if (len <= 0.0) return vec3(0.0);
    float t = len * noise.x;
    vec3 p = dir * t;
    // 粒の散乱の係数 (透過率と区間の長さ込み) と位相。反射光の評価は 1 か所で呼ぶ (呼ぶ所ごとに本文が展開される)
    vec3 coef = vec3(0.0);
    vec2 phase = REFLECTOR_FOG_PHASE;
    if (water) {
#ifdef REFLECTOR_WATER_FOG
        coef = exp(-waterExtinction() * t) * waterScattering() * (len * optVlStrength);
        phase = vec2(WATER_PHASE_G, WATER_PHASE_ISO);
#endif
    } else {
#if defined REFLECTOR_FOG && defined HAS_SKY
        vec2 density = fogDensityAt(p, fogMedium());
        float extinction = density.x + density.y;
        if (extinction > 1e-7) coef = exp(-extinction * t) * (density.x * FOG_HAZE_TINT + density.y) * (FOG_ALBEDO * FOG_VL_STRENGTH * len);
#endif
    }
    if (maxOf(coef) <= 0.0) return vec3(0.0);
    return coef * reflectorLightAt(reflectorVolume(playerToVoxel(p), dir, phase, noise.y), 1);
}
#endif

#endif
