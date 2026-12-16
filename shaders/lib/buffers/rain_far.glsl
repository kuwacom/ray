#ifndef BUFFERS_RAIN_FAR_GLSL
#define BUFFERS_RAIN_FAR_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"

#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS
// 手前の街灯だけで枠を使い切らないよう、距離帯ごとに候補を残す
const int RAIN_FAR_BANDS = 3;
const int RAIN_FAR_PER_BAND = 10;
const int RAIN_FAR_LIGHT_COUNT = RAIN_FAR_BANDS * RAIN_FAR_PER_BAND;

struct RainFarLight {
    vec4 sphere;
    uint lightIndex;
    float power;
    float dropRange;
};

#ifdef SSBO_RAIN_FAR_WRITE
    #define RAIN_FAR_BUFFER_ACCESS
#else
    #define RAIN_FAR_BUFFER_ACCESS readonly
#endif

// SSBO 6 の面テーブルの先頭を、半透明の合成が終わってから使う (16 + 30 × 32 B)
layout(std430, binding = 6) RAIN_FAR_BUFFER_ACCESS buffer RainFarBuffer {
    uint count;
    RainFarLight lights[RAIN_FAR_LIGHT_COUNT];
} rainFar;
#endif

#endif
