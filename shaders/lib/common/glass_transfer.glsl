#ifndef COMMON_GLASS_TRANSFER_GLSL
#define COMMON_GLASS_TRANSFER_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"

// 影マップとガラス越しの色で、透過率の彩度と上限を揃える
#define COLORED_SHADOW_TRANSMITTANCE(transmittance) min(applySaturation(transmittance, SHADOW_COLORED_SATURATION), 1.0)

#if TRANSLUCENT_BLOCK_MATERIAL > 0
// すでに彩度・吸収・界面の透過を掛けて書いたガラス。従来の半透明 (0.5) と水 (1.0) の間を使う
const float GLASS_SHADOW_KIND = 0.625;
// 散乱は薄く留め、ガラスの色の大半は合成時に影と同じ透過率で付ける
const float COLORED_GLASS_SCATTER = 0.05;
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && TRANSLUCENT_BLOCK_DETAIL_QUALITY == 1
const float CLEAR_GLASS_SCATTER = 0.02;
#endif

float glassCoreScatter(bool clearGlass) {
#if TRANSLUCENT_BLOCK_MATERIAL == 2 && TRANSLUCENT_BLOCK_DETAIL_QUALITY == 1
    return clearGlass ? CLEAR_GLASS_SCATTER : COLORED_GLASS_SCATTER;
#else
    return clearGlass ? 0.0 : COLORED_GLASS_SCATTER;
#endif
}
#endif

#endif
