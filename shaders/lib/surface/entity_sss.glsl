#ifndef SURFACE_ENTITY_SSS_GLSL
#define SURFACE_ENTITY_SSS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/common/shadow_volume.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/light/floodfill.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/material.glsl"
//@include "/lib/surface/sun_shadow.glsl"
//@include "/lib/surface/surface_lights.glsl"

#ifdef ENTITY_SSS
const float ENTITY_SSS_WRAP = 0.45;
const float ENTITY_SSS_FLOOD_GAIN = 0.25;
const float ENTITY_SSS_FLOOD_OFFSET = 0.5;
const vec3 ENTITY_SSS_TINT = vec3(1.0, 0.9, 0.8);
const vec3 ENTITY_SSS_EXTINCTION = vec3(6.0, 8.0, 10.0); // log2 の減衰率 (1/ブロック)

vec3 entityScatteringIrradiance(vec3 geoNormal, LightSample light) {
    // 触れ際の陰影だけを浅くし、テクスチャ法線の凹凸を透過光で強調しない
    float back = saturate((ENTITY_SSS_WRAP - dot(geoNormal, light.direction)) / (1.0 + ENTITY_SSS_WRAP));
    return light.irradiance * back;
}

vec3 entitySunScattering(Material m, vec3 playerPos, vec3 geoNormal, SurfaceLights lights, float skyLm, float pomShadow) {
    LightSample through = lights.celestial;
    vec3 irradiance = entityScatteringIrradiance(geoNormal, through);
    if (maxOf(irradiance) <= 0.0) return vec3(0.0);
    float thickness = 1.0 - smoothstep(SHADOW_FALLBACK_SKYLIGHT.x, SHADOW_FALLBACK_SKYLIGHT.y, skyLm);
#ifdef HAS_SUN_SHADOWS
    // 厚みは中心の 1 点で十分なので、直接光の PCSS に裏向きの面まで探索させない
    float fade = saturate((1.0 - length(playerPos.xz) / shadowDistance) / SHADOW_EDGE_FADE);
    vec3 clip = playerToShadowClip(playerPos);
    vec2 uv = shadowClipToUv(clip.xy);
    if (fade > 0.0 && all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
        float depth = max(shadowClipToDepth(clip.z) - textureLod(shadowtex1, uv, 0.0).r, 0.0);
        thickness = mix(thickness, depth / shadowDepthPerBlock(), fade);
    }
#endif
    irradiance *= exp2(-thickness * ENTITY_SSS_EXTINCTION) * lights.cloudShadow * pomShadow * sunSkylightGate(skyLm);
    return evalDiffuseIrradiance(m, irradiance * ENTITY_SSS_TINT * (m.sss * ENTITY_SSS_STRENGTH));
}

vec3 entityLocalScattering(Material m, vec3 playerPos, vec3 geoNormal, LightSample mainHand, LightSample offHand) {
    vec3 scatter = entityScatteringIrradiance(geoNormal, mainHand) + entityScatteringIrradiance(geoNormal, offHand);
    // 設置光源は floodfill の裏と表の差で近似し、光源レイを増やさず、均一な環境光も持ち上げない
    vec3 offset = geoNormal * ENTITY_SSS_FLOOD_OFFSET;
    vec3 back = sampleFloodfillVolume(playerPos - offset);
    vec3 front = sampleFloodfillVolume(playerPos + offset);
    scatter += max(back - front, vec3(0.0)) * (ENTITY_SSS_FLOOD_GAIN * floodCoverage(playerPos));
    return evalDiffuseIrradiance(m, scatter * ENTITY_SSS_TINT * (m.sss * ENTITY_SSS_STRENGTH));
}
#endif

#endif
