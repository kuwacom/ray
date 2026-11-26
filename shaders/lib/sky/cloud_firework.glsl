#ifndef SKY_CLOUD_FIREWORK_GLSL
#define SKY_CLOUD_FIREWORK_GLSL

//@include "/lib/common/math.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/light/firework_light.glsl"
//@include "/lib/sky/cloud_constants.glsl"

// 瞬間光のためにもう一度マーチせず、光が雲の芯へ届きにくい分を層の高さで近似する
vec3 evalCloudFirework(vec3 playerPos, float height, float transmittance) {
    vec4 source = fireworkLight.posRadius;
    vec3 toLight = source.xyz - playerPos;
    float fromAbove = smoothstep(-source.w, source.w, toLight.y);
    float penetration = sqr(mix(1.0 - height, height, fromAbove));
    float transfer = penetration / (dot(toLight, toLight) + sqr(source.w));
    return fireworkLight.intensity.rgb * (PHASE_ISOTROPIC * transfer * CLOUD_ALBEDO * (1.0 - transmittance));
}

#endif
