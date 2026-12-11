//@include "/lib/common/common.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/light/firework_light.glsl"
//@include "/lib/sky/precipitation_particles.glsl"
//@include "/lib/sky/precipitation_light.glsl"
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
#include "/lib/sky/precipitation.glsl"
#include "/lib/sky/precipitation_particles.glsl"
#include "/lib/sky/precipitation_light.glsl"
// END GENERATED includes

in vec2 texcoord;
in vec4 glcolor;
in vec2 lmcoord;
in vec3 playerPos;
#ifdef RAIN_BANDS
in float bandDensity;
#endif

#if RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
/*
 * 作り直した粒の乗算済みの輝度を colortex15 の b へ加算する (shaders.properties の blend.gbuffers_weather.colortex15)
 * composite2 がその分を白飛び分と同じ経路に回し、TAA の外で運ぶ。毎フレーム位置の変わる細い粒は、TAA の履歴に混ぜると平均されて消える
 */
/* RENDERTARGETS: 4,15 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outParticleLum;
#else
/* RENDERTARGETS: 4 */
layout(location = 0) out vec4 outColor;
#endif

// 雨粒は細く透明なので不透明度を下げ、空の光を映す明るさで描く。雪は白く拡散する
const float RAIN_OPACITY = 0.35;
const float SNOW_OPACITY = 0.85;
#if RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
/*
 * 作り直した粒の色 (sRGB) と不透明度。水滴は後ろの景色を屈折して映すので、雨筋は背景をほとんど暗くしない
 * 向きのある光 (天体・光源の散乱) は不透明度を下げた分だけ明るくして乗算済みの明るさ (RAIN_STREAK_STRENGTH) を保ち、逆光の筋を浮かせる
 * 空の向きの無い光は控えめ (RAIN_STREAK_SKY)。水滴は景色を映すだけなので、雨筋は暗い背景の前でだけ淡く見える
 */
const vec3 RAIN_STREAK_SRGB = vec3(0.85, 0.9, 1.0);
const float RAIN_STREAK_OPACITY = 0.25;
const float RAIN_STREAK_STRENGTH = 0.8;
const float RAIN_STREAK_SKY = 0.5;
const vec3 SNOW_FLAKE_SRGB = vec3(0.95);
const float WEATHER_MIN_OPACITY = 1.0 / 255.0;
// 目の近くの粒を消す距離と、薄くし始める距離 (m)
const float PRECIP_NEAR_CLIP = 0.5;
const float PRECIP_NEAR_FADE = 0.8;
// 稲妻の閃光の間は雨粒を透けさせる (閃光の明るさで背景ごと照らされ、筋の対比が下がる)
const float RAIN_LIGHTNING_CLEAR = 0.5;
#endif

// 点光源・天体の散乱の位相。写実の雨は水滴の屈折の山だけ (真横・順光はほぼ暗い)、標準の雨は向きのない光に前方散乱を足す
float weatherPointScatter(bool snow, float cosTheta) {
#if RAIN_PARTICLES_MODE == 1
    if (!snow) return rainDropPhase(cosTheta);
#endif
    return RCP_PI + (snow ? 0.0 : rainForwardScatter(cosTheta));
}

float weatherCelestialScatter(bool snow, float cosTheta) {
#if RAIN_PARTICLES_MODE == 1
    if (!snow) return rainDropPhase(cosTheta);
#endif
    return snow ? 0.5 * RCP_PI : rainForwardScatter(cosTheta);
}

void main() {
    bool snow = biome_precipitation == 2;
    float density = 1.0;
#ifdef RAIN_BANDS
    if (!snow) density = bandDensity;
#endif
    bool detailed = snow ? SNOW_PARTICLES_MODE == 1 : RAIN_PARTICLES_MODE == 1;
    vec4 c;
    float opacity;
#if RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
    if (detailed) {
        // 目のすぐ前の粒はぼけて見えず、隣の列の四角形は画面の大半を覆うので、粒を作る前に捨てる
        float near2 = dot(playerPos, playerPos);
        if (near2 < sqr(PRECIP_NEAR_CLIP)) discard;
        PrecipColumn col = precipitationColumn(playerPos);
    #if RAIN_PARTICLES_MODE == 1 && SNOW_PARTICLES_MODE == 1
        float cover = snow ? snowFlakeCoverage(playerPos, col) : rainStreakCoverage(playerPos, col, density);
    #elif RAIN_PARTICLES_MODE == 1
        float cover = rainStreakCoverage(playerPos, col, density);
    #else
        float cover = snowFlakeCoverage(playerPos, col);
    #endif
        // 頂点の α はバニラの雨量と列の距離のフェード
        opacity = cover * glcolor.a * (snow ? SNOW_OPACITY : RAIN_STREAK_OPACITY) * smoothstep(sqr(PRECIP_NEAR_CLIP), sqr(PRECIP_NEAR_FADE), near2);
        if (opacity < WEATHER_MIN_OPACITY) discard;
        c = vec4((snow ? SNOW_FLAKE_SRGB : RAIN_STREAK_SRGB) * glcolor.rgb, 1.0);
    } else
#endif
    {
        c = texture(gtexture, texcoord) * glcolor;
        if (c.a < alphaTestRef) discard;
        opacity = c.a * (snow ? SNOW_OPACITY : RAIN_OPACITY);
#ifdef RAIN_BANDS
        // 元の絵の 1 画素の不透明度を、粒の数が m 倍の重なりに直す (平均の濃さを保つ)
        if (!snow) opacity = 1.0 - pow(1.0 - opacity, density);
#endif
    }

    vec3 V = normalize(playerPos);
    LightSample celestial = getCelestialLight();
    float skyLight = sqr(lmcoord.y);
    float sunVisibility = getCloudShadow(playerPos) * skyLight;

    vec3 block = getBlockLightForward(playerPos, -V, lmcoord.x);
    vec3 ambient = getSkyIrradiance(vec3(0.0, 1.0, 0.0)) * skyLight + MIN_AMBIENT;
    vec3 irradiance = ambient * RCP_PI + celestial.irradiance * (weatherCelestialScatter(snow, dot(V, celestial.direction)) * sunVisibility);
#if RAIN_PARTICLES_MODE == 1
    if (!snow) {
        irradiance += rainLampRadiance(playerPos, V, block);
        if (lightningBoltPosition.w > 0.5) opacity *= 1.0 - RAIN_LIGHTNING_CLEAR;
    } else
#endif
    {
        irradiance += block * RCP_PI;
    }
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
#if RAIN_PARTICLES_MODE == 1
    if (detailed && !snow) {
        vec3 sky = ambient * RCP_PI;
        color = srgbToLinear(c.rgb) * (sky * (RAIN_STREAK_SKY / RAIN_STREAK_OPACITY) + (irradiance - sky) * (RAIN_STREAK_STRENGTH / RAIN_STREAK_OPACITY));
    }
#endif
    // 雨雲の層より上は雲の上で降っていないので、層の上端へ向けて薄くして消す
    opacity *= cloudRainBelowDeck();
    // colortex4 は既定のアルファブレンドで乗算済みになるので、ここでは掛けない
    outColor = vec4(color, opacity);
#if RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
    outParticleLum = vec4(0.0, 0.0, detailed ? luminance(color) * opacity : 0.0, 0.0);
#endif
}
