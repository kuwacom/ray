#ifndef SKY_RAIN_LAYER_GLSL
#define SKY_RAIN_LAYER_GLSL

//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/uniforms.glsl"

const uint RAIN_LAYER_TILE = 8u;

#ifdef WORLD_OVERWORLD
bool snowParticlesActive() { return rainStrength > 0.0 && biome_precipitation == 2; }

#ifdef RAIN_PARTICLE_LAYER
// 雨の無いフレームは転送を省くので、同じ条件で読む側も止める
bool rainLayerActive() { return rainStrength > 0.0 && biome_precipitation != 2 && isEyeInWater == 0; }
#endif
#endif

#endif
