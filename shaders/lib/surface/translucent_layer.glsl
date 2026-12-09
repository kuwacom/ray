#ifndef SURFACE_TRANSLUCENT_LAYER_GLSL
#define SURFACE_TRANSLUCENT_LAYER_GLSL

//@include "/lib/common/math.glsl"

// 奥の層の不透明度がこれより 1 に近いと、手前の層を割り出す割り算が fp16 の刻みで崩れる (その時は奥がほぼ見えないので手前の a を 0 とみなす)
const float BEHIND_LAYER_MAX_ALPHA = 0.99;

/*
 * colortex4 = 手前の層 over 奥の層 (TEX_WATER_BEHIND) から手前の層を割り出し、奥の層を屈折した位置の値 (behindRefr) に差し替える
 * 手前の層は水より後に描かれた物 (雨・パーティクル・WATER_TEXTURE)。屈折させずに残す
 * 奥の層を屈折先の色 (outRefraction) に入れると合成の吸収が水底までの長さで掛かり、浅いガラスまで暗く沈むので、colortex4 の側で入れ替える
 */
vec4 refractBehindLayer(vec4 translucent, vec4 behindHere, vec4 behindRefr) {
    vec4 front = vec4(0.0);
    if (behindHere.a < BEHIND_LAYER_MAX_ALPHA) {
        front.a = saturate(1.0 - (1.0 - translucent.a) / (1.0 - behindHere.a));
    }
    front.rgb = max(translucent.rgb - behindHere.rgb * (1.0 - front.a), 0.0);
    return front + behindRefr * (1.0 - front.a);
}

#endif
