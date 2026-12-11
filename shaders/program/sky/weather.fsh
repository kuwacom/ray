//@include "/lib/common/common.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/light/firework_light.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/common.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/common/color.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/sky/sky.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/entity_light.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
#include "/lib/buffers/firework_light.glsl"
#include "/lib/light/firework_light.glsl"
// END GENERATED includes

in vec2 texcoord;
in vec4 glcolor;
in vec2 lmcoord;
in vec3 playerPos;

/* RENDERTARGETS: 4 */
layout(location = 0) out vec4 outColor;

// 雨粒は細く透明なので不透明度を下げ、空の光を映す明るさで描く。雪は白く拡散する
const float RAIN_OPACITY = 0.35;
const float SNOW_OPACITY = 0.85;
// 雨粒が逆光で光る前方散乱の強さ (水滴の屈折で光源側が明るく見える)
const float RAIN_FORWARD_SCATTER = 0.25;
const float RAIN_SCATTER_G = 0.7;

float rainForwardScatter(float cosTheta) {
    return phaseHG(cosTheta, RAIN_SCATTER_G) * RAIN_FORWARD_SCATTER;
}

float weatherPointScatter(bool snow, float cosTheta) {
    return RCP_PI + (snow ? 0.0 : rainForwardScatter(cosTheta));
}

void main() {
    vec4 c = texture(gtexture, texcoord) * glcolor;
    if (c.a < alphaTestRef) discard;

    bool snow = biome_precipitation == 2;
    vec3 V = normalize(playerPos);
    LightSample celestial = getCelestialLight();
    float skyLight = sqr(lmcoord.y);
    float sunVisibility = getCloudShadow(playerPos) * skyLight;

    vec3 ambient = getSkyIrradiance(vec3(0.0, 1.0, 0.0)) * skyLight + getBlockLightForward(playerPos, -V, lmcoord.x) + MIN_AMBIENT;
    float celestialScatter = snow ? 0.5 * RCP_PI : rainForwardScatter(dot(V, celestial.direction));
    vec3 irradiance = ambient * RCP_PI + celestial.irradiance * (celestialScatter * sunVisibility);
    // 粒ごとの遮りは辿らず、近くの灯りで照らされる分と雨の逆光を足す
#ifdef HAND_LIGHT
    int handCount = heldBlockLightValue2 > 0 ? 2 : 1;
    for (int i = 0; i < handCount; i++) {
        bool mainHand = i == 0;
        if ((mainHand ? heldBlockLightValue : heldBlockLightValue2) <= 0) continue;
        HandLight h = handLightAt(mainHand);
        vec3 toLight = h.pos - playerPos;
        float dist = length(toLight);
        if (dist >= h.range) continue;
        irradiance += handLightIrradiance(h, dist) * weatherPointScatter(snow, dot(V, toLight) / max(dist, EPS));
    }
#endif
#ifdef FIREWORK_LIGHT
    if (hasFireworkLight()) {
        LightSample firework = evalFireworkLight(playerPos, lmcoord.y);
        irradiance += firework.irradiance * weatherPointScatter(snow, dot(V, firework.direction));
    }
#endif
    vec3 color = srgbToLinear(c.rgb) * irradiance;
    float opacity = c.a * (snow ? SNOW_OPACITY : RAIN_OPACITY);
    // 雨雲の層より上は雲の上で降っていないので、層の上端へ向けて薄くして消す
    opacity *= cloudRainBelowDeck();
    // colortex4 は既定のアルファブレンドで乗算済みになるので、ここでは掛けない
    outColor = vec4(color, opacity);
}
