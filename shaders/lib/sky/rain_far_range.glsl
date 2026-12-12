#ifndef SKY_RAIN_FAR_RANGE_GLSL
#define SKY_RAIN_FAR_RANGE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"

#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS
const float RAIN_FAR_DISTANCE = float(RAIN_FAR_LAMP_DISTANCE);
const float RAIN_FAR_LIGHT_RADIUS = 3.8;
const float RAIN_FAR_PLANE_GAP = 1.45;
const int RAIN_FAR_TILE_LIGHTS = 2;
#endif

#endif
