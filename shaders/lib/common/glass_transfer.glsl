#ifndef COMMON_GLASS_TRANSFER_GLSL
#define COMMON_GLASS_TRANSFER_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"

// 影マップとガラス越しの色で、透過率の彩度と上限を揃える
#define COLORED_SHADOW_TRANSMITTANCE(transmittance) min(applySaturation(transmittance, SHADOW_COLORED_SATURATION), 1.0)

#if GLASS_MATERIAL > 0
// すでに彩度・吸収・界面の透過を掛けて書いたガラス。従来の半透明 (0.5) と水 (1.0) の間を使う
const float GLASS_SHADOW_KIND = 0.625;
// 散乱は薄く留め、ガラスの色の大半は合成時に影と同じ透過率で付ける
const float COLORED_GLASS_SCATTER = 0.05;

float glassCoreScatter(bool clearGlass, float textureAlpha) {
    return !clearGlass && textureAlpha >= 0.01 ? COLORED_GLASS_SCATTER : 0.0;
}
#endif

#endif
