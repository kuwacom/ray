#ifndef SURFACE_FIREWORK_REFLECTION_GLSL
#define SURFACE_FIREWORK_REFLECTION_GLSL

//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/light/firework_light.glsl"

/*
 * 火花は colortex4 にだけ描かれ、composite / composite1 の時点の colortex0 には居ないため SSR では映らない
 * 反射の向きの先を花火までの距離に置いて画面へ投げる (空と同じ無限遠に置くとカメラの高さの分だけ像がずれる)
 * 水・ガラスの画素を読むと鏡面が二重に映る。雨・バニラの雲も colortex4 にデータ無しで描かれるため、花火に近い深度に限る
 */
const float FIREWORK_SPARK_DEPTH_RANGE = 24.0;

vec4 fireworkSparkReflection(vec3 surfPlayer, vec3 R, out vec3 sparkPlayer) {
    sparkPlayer = vec3(0.0);
    vec3 q = surfPlayer + R * distance(fireworkLight.posRadius.xyz, surfPlayer);
    vec3 qView = playerToView(q);
    if (qView.z >= 0.0) return vec4(0.0);
    vec2 uv = viewToScreen(qView).xy;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) return vec4(0.0);
    ivec2 t = ivec2(uv * viewSize());
    vec3 n;
    vec2 lm;
    int mat;
    decodeTranslucentData(texelFetch(colortex5, t, 0), n, lm, mat);
    if (mat != MAT_NONE) return vec4(0.0);
    float d = texelFetch(depthtex0, t, 0).r;
    if (d >= 1.0) return vec4(0.0);
    vec3 sparkView = screenToView(vec3(uv, d));
    if (abs(length(sparkView) - length(fireworkLight.posRadius.xyz)) > FIREWORK_SPARK_DEPTH_RANGE) return vec4(0.0);
    sparkPlayer = viewToPlayer(sparkView);
    return max(texelFetch(TEX_TRANSLUCENT, t, 0), 0.0);
}

vec4 fireworkSparkReflection(vec3 surfPlayer, vec3 R) {
    vec3 unused;
    return fireworkSparkReflection(surfPlayer, R, unused);
}

vec4 fireworkSparksBefore(vec3 surfPlayer, vec3 R, float rayLen) {
    vec3 rel = fireworkLight.posRadius.xyz - surfPlayer;
    const float FIREWORK_SPARK_RADIUS_SCALE = 2.0;
    float center = dot(rel, R);
    if (center <= 0.0 || length(rel - R * center) > FIREWORK_SPARK_RADIUS_SCALE * fireworkLight.posRadius.w) return vec4(0.0);
    vec3 sparkPlayer;
    vec4 sparks = fireworkSparkReflection(surfPlayer, R, sparkPlayer);
    float t = dot(sparkPlayer - surfPlayer, R);
    // 壁より奥の火花は奥の背景にあっても鏡に重ねない
    return t > 0.0 && t < rayLen ? sparks : vec4(0.0);
}

#endif
