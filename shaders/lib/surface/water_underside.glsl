/*
 * 水中から見上げた水面の裏の映り込み (全反射) の水の減衰と内散乱 (surface モジュール)
 * 半分の解像度の反射 (composite) と水面のフル解像度の SSR (composite1) で同じ光路を使う
 */
#ifndef SURFACE_WATER_UNDERSIDE_GLSL
#define SURFACE_WATER_UNDERSIDE_GLSL

//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/lighting.glsl"

// 水面の日向はスカイライトのこの範囲で 0 -> 1 (合成の側面の水と同じ近似。水中から見た水面の影マップは引いていない)
const vec2 WATER_UNDERSIDE_SUN_SKYLM = vec2(0.6, 0.95);

/*
 * 映る景色 (colortex0) は水中フォグの前の色で、水中フォグはカメラから水面までしか掛けない。そのままでは水面から当たりまでの
 * 水を通さず、海底や奥の景色がくっきり映っていた。光路は水面から下へ進むので、水の上から見た水中と同じ形で閉じる
 * (内散乱の式は water_shading.glsl の waterInscatter と同じ。合成 (composite2) の本文を変えないため、ここに同じ式を持つ。
 * 係数を変える時は両方そろえる)
 * composite は NVIDIA の最適化の打ち切りの限度に近い。雲影と floodfill (8 セルのループ) まで入れると打ち切り側へ越えたので、
 * 日向はスカイライトだけで決め、ブロックライトは足さない
 * 確かめ方: 海の中から斜めに水面を見上げ、全反射に映る海底が遠いほど水の色に溶けるか
 * radiance: 映る景色 x coverage, R: 反射した向き (下向き), len: 水面から当たりまで (外れは描画距離)
 */
vec3 waterUndersideReflection(vec3 radiance, vec3 R, float len, float skyLm, float coverage) {
    LightSample sun = getCelestialLight();
    vec3 ext = waterExtinction();
    vec3 extL = waterLightExtinction();
    float sunY = saturate(sun.direction.y);
    float muSun = sqrt(max(1.0 - (1.0 - sunY * sunY) / sqr(WATER_IOR), 0.0));
    vec3 sunE = sun.irradiance * (sunY * smoothstep(WATER_UNDERSIDE_SUN_SKYLM.x, WATER_UNDERSIDE_SUN_SKYLM.y, skyLm));
    vec3 skyE = secondaryHitSky(vec3(0.0, 1.0, 0.0), skyLm);
    float muView = saturate(-R.y);
    vec3 kSun = ext + extL * (muView / max(muSun, EPS));
    vec3 kSky = ext + extL * muView;
    vec3 E = sunE * (1.0 - exp(-kSun * len)) / kSun + skyE * (1.0 - exp(-kSky * len)) / kSky;
    vec3 inscatter = E * waterScattering() * ((0.25 * RCP_PI) * WATER_MULTI_SCATTER * WATER_BACKSCATTER);
    return radiance * exp(-ext * len) + inscatter * coverage;
}

#endif
