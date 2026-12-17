#ifndef SKY_RAIN_LAYER_GLSL
#define SKY_RAIN_LAYER_GLSL

//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/settings.glsl"

const uint RAIN_LAYER_TILE = 8u;

#ifdef WORLD_OVERWORLD
// 背景を復元すると TAA 済みの空と一緒に雨も消える。粒別のボケ層がある時はそちらで重ねる
#if defined DOF && defined DOF_BACKGROUND_TRACE && RAY_VOXEL_FACE_TABLE && RAIN_PARTICLES_MODE == 1 && !defined TEX_RAIN_FOCUS
    #define DOF_RAIN_LAYER
#endif
#if RAIN_PARTICLES_MODE == 1 && SNOW_PARTICLES_MODE == 1
uniform float precipitationHeat;
uniform float precipitationChance;

// 濡れの rainClimate と同じ逓減率。列ごとの気温は得られないので、バイオームを跨ぐ間だけ気温をならす
float rainFraction(float playerY) {
    const float LAPSE = 0.05 / 40.0;
    const float FREEZING = 0.15;
    float heat = precipitationHeat - max(cameraPosition.y + playerY - 80.0, 0.0) * LAPSE;
    return smoothstep(FREEZING - 8.0 * LAPSE, FREEZING + 8.0 * LAPSE, heat);
}

float rainAt(float playerY) { return precipitationChance * rainFraction(playerY); }
bool snowParticlesActive() { return rainStrength > 0.0 && rainFraction(11.0) < 1.0; }
#else
#ifdef RAIN_PARTICLE_LAYER
float rainAt(float playerY) { return float(biome_precipitation == 1); }
#endif
bool snowParticlesActive() { return rainStrength > 0.0 && biome_precipitation == 2; }
#endif

#ifdef RAIN_PARTICLE_LAYER
// 雨の無いフレームは転送を省くので、同じ条件で読む側も止める
bool rainLayerActive() {
#if RAIN_PARTICLES_MODE == 1 && SNOW_PARTICLES_MODE == 1
    return rainStrength > 0.0 && isEyeInWater == 0;
#else
    return rainStrength > 0.0 && biome_precipitation != 2 && isEyeInWater == 0;
#endif
}
#endif
#endif

#endif
