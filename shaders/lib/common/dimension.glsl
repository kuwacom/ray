/*
 * ディメンション別の機能フラグ
 * world0 / world-1 / world1 のラッパーが WORLD_OVERWORLD / WORLD_NETHER / WORLD_END を定義する
 * (dimension.properties で未知のディメンションは world0 に割り当てる)
 */
#ifndef COMMON_DIMENSION_GLSL
#define COMMON_DIMENSION_GLSL

//@include "/lib/settings.glsl"

#if !defined WORLD_OVERWORLD && !defined WORLD_NETHER && !defined WORLD_END
    #define WORLD_OVERWORLD
#endif

#ifdef WORLD_OVERWORLD
    #define HAS_SKY          // 大気・雲・天候
    #define HAS_SUN_SHADOWS  // 太陽/月の影マップ
    #define HAS_SKYLIGHT     // スカイライトのライトマップが意味を持つ
#endif

#ifdef WORLD_END
    #define HAS_SUN_SHADOWS  // End フラッシュ (1.21.9+) / 固定方向の影
#endif

#if WATER_LIGHT_REFRACTION_MODE > 0 && defined WORLD_OVERWORLD
    #define WATER_LIGHT_REFRACTION_SUN
#endif
#if WATER_LIGHT_REFRACTION_MODE == 2 && defined WATER_LIGHT_REFRACTION_SUN
    #define WATER_SHADOW_WARP
#endif
#if WATER_LIGHT_REFRACTION_MODE == 2 && defined WATER_LIGHT_REFRACTION_LAMPS && defined LIGHT_SHADOWS && !defined WORLD_NETHER
    #ifndef WATER_LAMP_COMPOSITE_REUSE
        #define WATER_LAMP_REFRACTION
    #endif
#endif
#if defined WATER_LAMP_CAUSTICS && defined WATER_WAVES && WATER_CAUSTICS_STRENGTH != 0 && defined REFLECTOR_BLOCKLIGHT && REFLECTOR_CAUSTIC_LIGHTS > 0 && !defined WORLD_NETHER
    #define WATER_TRANSMIT_LAMPS
#endif
#if defined WATER_LAMP_IN_CAUSTICS && defined WATER_WAVES && WATER_CAUSTICS_STRENGTH != 0 && !defined WORLD_NETHER
    #define WATER_RECEIVE_LAMPS
#endif
// composite2 で屈折を解き直さなくても、全パスで LightBins の配置をそろえる
#if (WATER_LIGHT_REFRACTION_MODE == 2 && defined WATER_LIGHT_REFRACTION_LAMPS && defined LIGHT_SHADOWS && !defined WORLD_NETHER) || defined WATER_TRANSMIT_LAMPS || defined WATER_RECEIVE_LAMPS
    #define WATER_LAMP_COLUMNS
#endif
#if defined WATER_SHADOW_WARP || defined WATER_LAMP_COLUMNS
    #define WATER_LIGHT_COLUMNS
#endif

#endif
