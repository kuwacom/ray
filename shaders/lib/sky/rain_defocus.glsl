#ifndef SKY_RAIN_DEFOCUS_GLSL
#define SKY_RAIN_DEFOCUS_GLSL

//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/sky/rain_layer.glsl"

// 背後の地形にピントが合っても、焦点を外れた筋には最低限の広がりを残す
// 乗算済みの色と被覆を一緒に平均し、濃さを変えずに後段の大きいボケへ渡す
vec4 defocusedRain(vec2 uv) {
    if (rainAt(0.0) <= 0.0) return hdrFromStore(textureLod(TEX_RAIN_RESOLVE, uv, 0.0));
    const float OFFSET_PX = 0.75;
    vec2 d = texelSize() * OFFSET_PX;
    vec2 e = vec2(d.x, -d.y);
    vec4 sum = hdrFromStore(textureLod(TEX_RAIN_RESOLVE, uv - d, 0.0)) + hdrFromStore(textureLod(TEX_RAIN_RESOLVE, uv + d, 0.0));
    sum += hdrFromStore(textureLod(TEX_RAIN_RESOLVE, uv - e, 0.0)) + hdrFromStore(textureLod(TEX_RAIN_RESOLVE, uv + e, 0.0));
    return 0.25 * sum;
}

#endif
