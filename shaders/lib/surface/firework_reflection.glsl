#ifndef SURFACE_FIREWORK_REFLECTION_GLSL
#define SURFACE_FIREWORK_REFLECTION_GLSL

//@include "/lib/common/transforms.glsl"
//@include "/lib/light/firework_light.glsl"
//@include "/lib/surface/spark_screen.glsl"

/*
 * 火花は colortex0 にいないので、反射の向きの先を花火の奥行きに置いて画面に投げる
 * 粒専用の色と深度を使い、火花の背後が水やガラスでも、それらの色を重ねたり粒を除外したりしない
 */
const float FIREWORK_SPARK_DEPTH_RANGE = 24.0;
const float FIREWORK_IMAGE_MIN_FRESNEL = 0.08;

// 反射率が小さな水やガラスでも、広いローブに粒の色が埋もれないようにする
float fireworkImageGain(float fresnel) { return 1.0 / max(fresnel, FIREWORK_IMAGE_MIN_FRESNEL); }

vec3 fireworkSparksBefore(vec3 surfPlayer, vec3 R, float rayLen) {
    vec3 rel = fireworkLight.posRadius.xyz - surfPlayer;
    const float FIREWORK_SPARK_RADIUS_SCALE = 2.0;
    float center = dot(rel, R);
    float r = FIREWORK_SPARK_RADIUS_SCALE * fireworkLight.posRadius.w;
    if (center <= 0.0 || center - r > rayLen || dot(rel, rel) - center * center > r * r) return vec3(0.0);
    vec3 qView = playerToView(surfPlayer + R * center);
    if (qView.z >= 0.0) return vec3(0.0);
    vec2 uv = viewToScreen(qView).xy;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) return vec3(0.0);
    uint data = readSparkScreen(ivec2(uv * viewSize()));
    if (data == 0u) return vec3(0.0);
    vec3 sparkPlayer = viewToPlayer(qView * (sparkViewDepth(data) / -qView.z));
    if (distance(sparkPlayer, fireworkLight.posRadius.xyz) > FIREWORK_SPARK_DEPTH_RANGE) return vec3(0.0);
    float t = dot(sparkPlayer - surfPlayer, R);
    // 壁より奥の火花は奥の背景にあっても鏡に重ねない
    return t > 0.0 && t < rayLen ? sparkRadiance(data) : vec3(0.0);
}

#endif
