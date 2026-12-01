#ifndef SKY_UNDERWATER_FOG_GLSL
#define SKY_UNDERWATER_FOG_GLSL

//@include "/lib/common/constants.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/sky/sh.glsl"
//@include "/lib/sky/celestial.glsl"

/*
 * 水中の内散乱の倍率。単散乱そのままだと水面近くの水が空の光で明るく光り、水面越しの空・地形との差が無い
 * 白っぽい一面の青になった。露出を下げるだけでは水面の明るさも一緒に沈むので、
 * 内散乱を弱めて深い所を暗く、水面 (スネルの窓) を相対的に明るく残す
 */
const float WATER_FOG_INSCATTER = 0.5;
const float WATER_FOG_AMBIENT_DEPTH = 3.0;

vec3 underwaterFogSegment(float distance, bool integrated, vec3 scatter, out vec3 transmittance) {
    vec3 extinction = waterExtinction();
    transmittance = exp(-extinction * distance);
    if (!integrated) {
        vec3 ambient = shEvalIrradiance(vec3(0.0, 1.0, 0.0)) * 0.5 * RCP_PI * (1.0 - getCaveFactor() * 0.8) + getCelestialLight().irradiance * 0.05;
        scatter = ambient * waterScattering() / extinction * (1.0 - transmittance) * exp(-waterLightExtinction() * WATER_FOG_AMBIENT_DEPTH);
    }
    return scatter * WATER_FOG_INSCATTER;
}

#endif
