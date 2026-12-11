#ifndef SKY_RAIN_LAYER_GLSL
#define SKY_RAIN_LAYER_GLSL

//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/uniforms.glsl"

#if defined RAIN_PARTICLE_LAYER && defined WORLD_OVERWORLD
// 雨の無いフレームは転送を省くので、同じ条件で読む側も止める
bool rainLayerActive() { return rainStrength > 0.0 && biome_precipitation != 2 && isEyeInWater == 0; }
#endif

#endif
