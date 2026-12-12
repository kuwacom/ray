#ifndef BUFFERS_ZOOM_STAR_TILES_GLSL
#define BUFFERS_ZOOM_STAR_TILES_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"

#if defined SSBO_SKY_ZOOM_STAR_TILES && defined STAR_CATALOG && defined STAR_FAINT && defined STARS && defined WORLD_OVERWORLD && SKY_ZOOM_DETAIL > 0
#ifdef SKY_ZOOM_STAR_CANDIDATES
    #define ZOOM_STAR_ACCESS
#else
    #define ZOOM_STAR_ACCESS readonly
#endif
layout(std430, binding = 5) ZOOM_STAR_ACCESS buffer ZoomStarTiles {
    uint fireworkHeader[20]; // FireworkLightBuffer の 80 バイトを保護する
    uint cells[]; // 件数・投影位置・対数の色付きの光。要素数: 1638400 未使用枠: 80
} zoomStarTiles;
#endif
#endif
