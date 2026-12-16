//@include "/lib/settings/sky.glsl"
//@include "/lib/settings/post.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
// END GENERATED includes
#if RAIN_PARTICLES_MODE == 1 && defined DOF
/* RENDERTARGETS: 13,10 */
layout(location = 1) out vec4 outRainFocus;
#else
/* RENDERTARGETS: 13 */
#endif
layout(location = 0) out vec4 outRain;

void main() {
    // 粒のない画素に前フレームの雨や TAA 履歴を残さない
    outRain = vec4(0.0);
#if RAIN_PARTICLES_MODE == 1 && defined DOF
    outRainFocus = vec4(0.0);
#endif
}
