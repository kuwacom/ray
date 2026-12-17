#define PRECIP_FLAKES
//@include "/lib/common/common.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/light/firework_light.glsl"
#if RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
    //@include "/lib/sky/precipitation_particles.glsl"
#endif
//@include "/lib/sky/precipitation_light.glsl"
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
    //@include "/lib/common/pre_exposure.glsl"
    //@include "/lib/sky/rain_layer.glsl"
    //@include "/lib/common/transforms.glsl"
    //@include "/lib/common/noise.glsl"
#endif
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD && defined DOF
    //@include "/lib/sky/rain_focus.glsl"
    //@include "/lib/common/encoding.glsl"
    //@include "/lib/ids/material_ids.glsl"
#endif
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD && defined RAIN_WIND_OCCLUSION
    //@include "/lib/sky/precipitation_roof.glsl"
    //@include "/lib/sky/precipitation.glsl"
#endif
#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF_TRACE_ACTIVE
    //@include "/lib/post/dof_rain.glsl"
    //@include "/lib/post/dof.glsl"
    //@include "/lib/post/lens_optics.glsl"
    //@include "/lib/common/transforms.glsl"
#endif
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
#if RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
    #include "/lib/sky/precipitation.glsl"
    #include "/lib/post/post_constants.glsl"
    #include "/lib/post/camera_exposure.glsl"
    #include "/lib/sky/rain_trail.glsl"
    #include "/lib/sky/precipitation_particles.glsl"
#endif
#include "/lib/sky/precipitation.glsl"
#include "/lib/sky/precipitation_light.glsl"
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
    #include "/lib/sky/rain_layer.glsl"
#endif
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD && defined DOF
    #include "/lib/post/lens_presets.glsl"
    #include "/lib/post/post_constants.glsl"
    #include "/lib/post/camera_exposure.glsl"
    #include "/lib/post/camera.glsl"
    #include "/lib/sky/rain_focus.glsl"
    #include "/lib/common/encoding.glsl"
#endif
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD && defined RAIN_WIND_OCCLUSION
    #include "/lib/sky/precipitation_roof.glsl"
#endif
#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF_TRACE_ACTIVE
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/gbuffer.glsl"
    #include "/lib/common/glass_depth.glsl"
    #include "/lib/post/post_constants.glsl"
    #include "/lib/post/lens_presets.glsl"
    #include "/lib/post/camera_exposure.glsl"
    #include "/lib/post/camera.glsl"
    #include "/lib/common/jitter.glsl"
    #include "/lib/post/sampling.glsl"
    #include "/lib/post/bloom.glsl"
    #include "/lib/post/velocity.glsl"
    #include "/lib/post/lens_optics.glsl"
    #include "/lib/post/dof.glsl"
    #include "/lib/post/dof_rain.glsl"
#endif
// END GENERATED includes

in vec2 texcoord;
in vec4 glcolor;
in vec2 lmcoord;
in vec3 playerPos;
#if defined RAIN_BANDS && !(RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD)
in float bandDensity;
#endif

#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
#define DETAILED_RAIN
#ifdef DOF
// 雨は深度を書かない。前ボケの元の輪郭だけを通すため、テストに使う深度を粒ごとに選ぶ
layout(depth_less) out float gl_FragDepth;
#else
// rain.depth=false なので、透明部分が深度を汚さず、地形の奥の板だけを先に落とせる
layout(early_fragment_tests) in;
#endif
flat in vec2 rainPixelOffset;
flat in vec3 rainTrail;
flat in vec4 rainTrailClip;
in vec3 rainFlow;
flat in vec4 rainPlane;
flat in uint rainColumnSeed;
flat in vec4 rainPattern;
#if defined RAIN_WIND_OCCLUSION && defined RAIN_ROOF_COLUMNS
flat in vec3 rainRoofBound;
#endif
#endif

#if defined DETAILED_RAIN && SNOW_PARTICLES_MODE == 1
#ifdef DOF
/* RENDERTARGETS: 4,15,13,10 */
layout(location = 3) out vec4 outRainFocus;
#else
/* RENDERTARGETS: 4,15,13 */
#endif
layout(location = 2) out vec4 outRain;
#elif defined DETAILED_RAIN
#ifdef DOF
/* RENDERTARGETS: 4,13,10,15 */
layout(location = 2) out vec4 outRainFocus;
layout(location = 3) out vec4 outParticleLum;
#else
/* RENDERTARGETS: 4,13 */
#endif
layout(location = 1) out vec4 outRain;
#elif SNOW_PARTICLES_MODE == 1
/* RENDERTARGETS: 4,15 */
#else
/* RENDERTARGETS: 4 */
#endif
layout(location = 0) out vec4 outColor;
#if SNOW_PARTICLES_MODE == 1
/*
 * 雪片の乗算済みの輝度を colortex15 の b へ加算する (shaders.properties の blend.gbuffers_weather.colortex15)
 * composite2 がその分を白飛び分と同じ経路に回し、TAA の外で運ぶ。毎フレーム位置の変わる細い粒は、TAA の履歴に混ぜると平均されて消える
 */
layout(location = 1) out vec4 outParticleLum;
#endif

// 雨粒は細く透明なので不透明度を下げ、空の光を映す明るさで描く。雪は白く拡散する
const float RAIN_OPACITY = 0.35;
const float SNOW_OPACITY = 0.85;
// 雨粒が逆光で光る前方散乱の強さ (水滴の屈折で光源側が明るく見える)
const float RAIN_FORWARD_SCATTER = 0.25;
const float RAIN_SCATTER_G = 0.7;

float rainForwardScatter(float cosTheta) {
    return phaseHG(cosTheta, RAIN_SCATTER_G) * RAIN_FORWARD_SCATTER;
}

#ifdef DETAILED_RAIN
/*
 * 作り直した粒の色 (sRGB) と不透明度。水滴は後ろの景色を屈折して映すので、雨筋は背景をほとんど暗くしない
 * 向きのある光 (天体・光源の散乱) は背景を透かす割合とは別に足して、逆光の筋を浮かせる
 * 空の向きの無い光は控えめ。水滴は景色を映すだけなので、雨筋は暗い背景の前でだけ淡く見える
 */
const vec3 RAIN_STREAK_SRGB = vec3(0.85, 0.9, 1.0);
// 稲妻の閃光の間は雨粒を透けさせる (閃光の明るさで背景ごと照らされ、筋の対比が下がる)
const float RAIN_LIGHTNING_CLEAR = 0.5;
#endif
#if defined DETAILED_RAIN || SNOW_PARTICLES_MODE == 1
const float WEATHER_MIN_OPACITY = 1.0 / 255.0;
// 目の近くの粒を消す距離と、薄くし始める距離 (m)
const float PRECIP_NEAR_CLIP = 0.5;
const float PRECIP_NEAR_FADE = 0.8;
#endif
#if SNOW_PARTICLES_MODE == 1
const vec3 SNOW_FLAKE_SRGB = vec3(0.95);
#endif

// 点光源・天体の散乱の位相。写実の雨は水滴の屈折の山だけ (真横・順光はほぼ暗い)、標準の雨は向きのない光に前方散乱を足す
float weatherPointScatter(bool snow, float cosTheta) {
#ifdef DETAILED_RAIN
    if (!snow) return rainDropPhase(cosTheta);
#endif
    return RCP_PI + (snow ? 0.0 : rainForwardScatter(cosTheta));
}

void main() {
#if defined DETAILED_RAIN && defined DOF
    gl_FragDepth = gl_FragCoord.z;
    #ifdef POST_DOF_RAIN_GLSL
    vec4 rainSurface;
    #endif
    outParticleLum = vec4(0.0);
#endif
#if defined DETAILED_RAIN || SNOW_PARTICLES_MODE == 1
    vec4 c;
    #if defined DETAILED_RAIN && SNOW_PARTICLES_MODE == 1
    // 雨雪の変わり目では列ごとに切り替える。視点が境を一歩跨いでも全列は入れ替わらない
    bool snow = hash1(rainColumnSeed ^ 0x71c39a45u) < 1.0 - rainFraction(playerPos.y);
    #else
    bool snow = biome_precipitation == 2;
    #endif
    #if defined DETAILED_RAIN && defined DOF_TRACE_ACTIVE
    // 雨が深度を選ぶパスでは早期深度テストが効かないため、地形の裏の雪を粒の計算前に落とす
    if (snow && gl_FragCoord.z > texelFetch(depthtex1, ivec2(gl_FragCoord.xy), 0).r) discard;
    #endif
    float cover;
    #ifdef DETAILED_RAIN
    bool detailed = !snow || SNOW_PARTICLES_MODE == 1;
    vec3 dropPos = playerPos;
    vec3 headPos;
    float glint;
    #define WEATHER_LIGHT_POS dropPos
    #else
    bool detailed = snow;
    #endif
    if (detailed) {
        // 目のすぐ前の粒はぼけて見えず、隣の列の四角形は画面の大半を覆うので、粒を作る前に捨てる
        float near2 = dot(playerPos, playerPos);
        #if SNOW_PARTICLES_MODE == 1
        float nearClip = snow ? SNOW_NEAR : PRECIP_NEAR_CLIP;
        if (near2 < sqr(nearClip)) discard;
        #else
        if (near2 < sqr(PRECIP_NEAR_CLIP)) discard;
        #endif
        #ifdef DETAILED_RAIN
        if (!snow) {
            if (isEyeInWater != 0 || near2 >= sqr(RAIN_STREAK_RANGE.y)) discard;
            #ifdef DOF
            float surface = texelFetch(depthtex1, ivec2(gl_FragCoord.xy), 0).r;
            if (gl_FragCoord.z > surface) {
                #ifdef POST_DOF_RAIN_GLSL
                // 像面湾曲・歪曲と至近の倍率補正がない時だけ、頂点で求めた境界をそのまま使える
                #ifndef LENS_SWIRL
                if (!LENS_WARP_TAA && linearizeDepth(surface) >= DOF_CLOSE_DISTANCE.y) {
                    if (surface >= rainBlurLayout.z) discard;
                } else
                #endif
                if (surface <= 0.0 || !dofRainOccluder(ivec2(gl_FragCoord.xy), linearizeDepth(surface))) discard;
                #else
                if (surface <= 0.0 || surface >= rainBlurLayout.z) discard;
                #endif
                // 手前に半透明面があれば従来どおり深度テストで止める
                gl_FragDepth = uintBitsToFloat(floatBitsToUint(surface) - 1u);
            }
            #ifdef POST_DOF_RAIN_GLSL
            rainSurface = texelFetch(colortex5, ivec2(gl_FragCoord.xy), 0);
            if (rainBehindGlass(rainSurface)) gl_FragDepth = 0.0;
            #endif
            #endif
            cover = rainStreakCoverage(playerPos, gl_FragCoord.xy + rainPixelOffset, rainTrail, rainTrailClip,
                                        rainFlow, rainPlane, rainColumnSeed, rainPattern.xyz, dropPos, headPos, glint);
            // 遠い筋は幅が画素より細く、雨の濃淡は霧の内散乱に残る
            float rangeFade = 1.0 - smoothstep(sqr(RAIN_STREAK_RANGE.x), sqr(RAIN_STREAK_RANGE.y), near2);
            c = vec4(RAIN_STREAK_SRGB * glcolor.rgb, glcolor.a * rangeFade);
        } else
        #endif
        {
            #if SNOW_PARTICLES_MODE == 1
            #if PRECIP_QUALITY == 0
            const vec2 SNOW_RANGE = vec2(3.5, 5.0);
            #elif PRECIP_QUALITY == 1
            const vec2 SNOW_RANGE = vec2(4.5, 6.5);
            #else
            const vec2 SNOW_RANGE = vec2(6.0, 8.5);
            #endif
            if (near2 >= sqr(SNOW_RANGE.y)) discard;
            vec3 center;
            #ifdef DETAILED_RAIN
            // 幅を広げた端は隣の列に入るので、元の板の中心から列を引く
            vec2 offset = rainPlane.xy * rainFlow.x;
            PrecipColumn col = precipitationColumn(playerPos - vec3(offset.x, 0.0, offset.y));
            col.lateral = rainFlow.x;
            cover = snowFlakeCoverage(playerPos, col, lmcoord.x, center);
            #else
            cover = snowFlakeCoverage(playerPos, precipitationColumn(playerPos), lmcoord.x, center);
            #endif
            cover *= 1.0 - smoothstep(sqr(SNOW_RANGE.x), sqr(SNOW_RANGE.y), near2);
            #ifdef DETAILED_RAIN
            headPos = center;
            dropPos = center;
            cover *= precipitationChance;
            #endif
            c = vec4(SNOW_FLAKE_SRGB * glcolor.rgb, min(1.0, 1.8 * glcolor.a));
            #endif
        }
        // 頂点の α はバニラの雨量と列の距離のフェード
        #if SNOW_PARTICLES_MODE == 1
        c.a *= cover * smoothstep(sqr(nearClip), sqr(snow ? 0.60 : PRECIP_NEAR_FADE), near2);
        #else
        c.a *= cover * smoothstep(sqr(PRECIP_NEAR_CLIP), sqr(PRECIP_NEAR_FADE), near2);
        #endif
        if (c.a < WEATHER_MIN_OPACITY) discard;
        #if defined DETAILED_RAIN && defined RAIN_WIND_OCCLUSION
        #if SNOW_PARTICLES_MODE == 1
        {
        #else
        if (!snow) {
        #endif
            float height = RAIN_WIND_TRACE_HEIGHT;
        #ifdef RAIN_ROOF_COLUMNS
            // 街灯や低い塀がある列でも、最も高い遮蔽物を越えた所で探索を止める
            if (all(lessThan(abs(headPos.xz - rainRoofBound.xy), vec2(1.5)))) height = min(height, rainRoofBound.z - headPos.y);
        #endif
            float rise;
            if (height > 0.0 && rainUpwindBlocked(headPos, rainTrail, height, rise)) {
                // 壁際には雨陰を残し、壁から離れた所は回り込んだ細かい飛沫を弱く残す
                float drift = 0.35 * smoothstep(0.6, 3.0, rise);
                if (drift <= 0.0 || rainUnderRoof(headPos)) discard;
                c.a *= drift;
            }
        }
        #endif
    } else {
        c = texture(gtexture, texcoord) * glcolor;
        if (c.a < alphaTestRef) discard;
    }
#else
    vec4 c = texture(gtexture, texcoord) * glcolor;
    if (c.a < alphaTestRef) discard;

    bool snow = biome_precipitation == 2;
#endif
#ifndef WEATHER_LIGHT_POS
#define WEATHER_LIGHT_POS playerPos
#endif
    vec3 V = normalize(WEATHER_LIGHT_POS);
    LightSample celestial = getCelestialLight();
    float skyLight = sqr(lmcoord.y);
    float sunVisibility = getCloudShadow(WEATHER_LIGHT_POS) * skyLight;

#ifdef DETAILED_RAIN
    vec3 ambient = getSkyIrradiance(vec3(0.0, 1.0, 0.0)) * skyLight;
    vec3 irradiance;
    #if SNOW_PARTICLES_MODE == 1
    // 雨と雪で同じ遮りを一度だけ辿り、光の散らし方だけを変える
    irradiance = rainLampRadiance(dropPos, V, snow);
    if (snow) irradiance += (ambient + MIN_AMBIENT) * (snowSkyWeight(V.y) * RCP_PI) + celestial.irradiance * (0.5 * RCP_PI * sunVisibility);
    else irradiance += celestial.irradiance * (rainDropPhase(dot(V, celestial.direction)) * sunVisibility);
    #ifdef HAND_LIGHT
    irradiance += rainHandRadiance(dropPos, V, snow);
    #endif
    #else
    if (!snow) {
        irradiance = rainLampRadiance(dropPos, V) + celestial.irradiance * (rainDropPhase(dot(V, celestial.direction)) * sunVisibility);
        #ifdef HAND_LIGHT
        irradiance += rainHandRadiance(dropPos, V);
        #endif
    } else {
        ambient += getBlockLightForward(playerPos, -V, lmcoord.x) + MIN_AMBIENT;
        irradiance = ambient * (1.6 * RCP_PI) + celestial.irradiance * (0.5 * RCP_PI * sunVisibility);
    }
    #endif
#else
    vec3 ambient = getSkyIrradiance(vec3(0.0, 1.0, 0.0)) * skyLight + getBlockLightForward(playerPos, -V, lmcoord.x) + MIN_AMBIENT;
    float celestialScatter = snow ? 0.5 * RCP_PI : rainForwardScatter(dot(V, celestial.direction));
    vec3 irradiance = ambient * RCP_PI + celestial.irradiance * (celestialScatter * sunVisibility);
#endif
    // 粒ごとの遮りは辿らず、近くの灯りで照らされる分と雨の逆光を足す
#if defined HAND_LIGHT && !(defined DETAILED_RAIN && SNOW_PARTICLES_MODE == 1)
    #ifdef DETAILED_RAIN
    if (snow) {
    #endif
    int handCount = heldBlockLightValue2 > 0 ? 2 : 1;
    for (int i = 0; i < handCount; i++) {
        bool mainHand = i == 0;
        if ((mainHand ? heldBlockLightValue : heldBlockLightValue2) <= 0) continue;
        HandLight h = handLightAt(mainHand);
        vec3 toLight = h.pos - WEATHER_LIGHT_POS;
        float dist = length(toLight);
        if (dist >= h.range) continue;
        irradiance += handLightIrradiance(h, dist) * weatherPointScatter(snow, dot(V, toLight) / max(dist, EPS));
    }
    #ifdef DETAILED_RAIN
    }
    #endif
#endif
#ifdef FIREWORK_LIGHT
    if (hasFireworkLight()) {
        LightSample firework = evalFireworkLight(WEATHER_LIGHT_POS, lmcoord.y);
        irradiance += firework.irradiance * weatherPointScatter(snow, dot(V, firework.direction));
    }
#endif
#ifdef DETAILED_RAIN
    outRain = vec4(0.0);
    #ifdef DOF
    outRainFocus = vec4(0.0);
    #endif
    if (!snow) {
        // 板の重なりを均した分、灯りの細粒は本数や太さを変えず、薄い部分ほど被覆を補う
        #ifdef DOF
        c.a = saturate(c.a);
        #endif
        float coverage = mix(c.a, 1.0, c.a * rainPattern.w) * cloudRainBelowDeck();
        if (lightningBoltPosition.w > 0.5) coverage *= 1.0 - RAIN_LIGHTNING_CLEAR;
        vec3 transmission = rainParticleTransmission(dropPos, length(dropPos));
        float skyGain = mix(1.0, 2.4, smoothstep(0.10, 0.60, V.y));
        vec3 color = srgbToLinear(c.rgb) * (rainSkyRadiance(ambient) * skyGain + irradiance * (glint * RAIN_LIGHT_STRENGTH));
        // 別の層に乗算済みの RGB を書くので、フォグと TAA は背景の色だけを処理できる
        outRain = vec4(hdrToStore(color * coverage * transmission), coverage * (1.0 - RAIN_TRANSPARENCY));
        #ifdef DOF
        outRainFocus = outRain;
        outRain = vec4(0.0);
        #endif
        outColor = vec4(0.0);
        #if SNOW_PARTICLES_MODE == 1
        outParticleLum = vec4(0.0);
        #endif
        #ifdef DOF
        // 雪と装備が使わない画素の b に、重なった雨の被覆で重み付けした逆深度を負で加算する
        #ifdef POST_DOF_RAIN_GLSL
        if (!snowParticlesActive() && decodeId8(unpack2x8(rainSurface.a).x) != MAT_METAL_ARMOR)
        #else
        if (!snowParticlesActive() && decodeId8(unpack2x8(texelFetch(colortex5, ivec2(gl_FragCoord.xy), 0).a).x) != MAT_METAL_ARMOR)
        #endif
            outParticleLum.b = -outRainFocus.a * gl_FragCoord.w;
        #endif
        return;
    }
#endif
    vec3 color = srgbToLinear(c.rgb) * irradiance;
    float opacity = c.a * (snow ? SNOW_OPACITY : RAIN_OPACITY);
#if defined RAIN_BANDS && !defined DETAILED_RAIN
    // 元の絵の 1 画素の不透明度を、粒の数が m 倍の重なりに直す (平均の濃さを保つ)
    if (!snow) opacity = 1.0 - pow(1.0 - opacity, bandDensity);
#endif
    // 雨雲の層より上は雲の上で降っていないので、層の上端へ向けて薄くして消す
    opacity *= cloudRainBelowDeck();
#if defined DETAILED_RAIN && SNOW_PARTICLES_MODE == 1
    // 空の前の暗い雪も地面の前の白い雪も、背景の時間平均で消えないよう雨と同じ層に載せる
    outRain = vec4(hdrToStore(color * opacity), opacity);
    outColor = vec4(0.0);
    outParticleLum = vec4(0.0);
#else
    // colortex4 は既定のアルファブレンドで乗算済みになるので、ここでは掛けない
    outColor = vec4(color, opacity);
#if SNOW_PARTICLES_MODE == 1
    outParticleLum = vec4(0.0, 0.0, snow ? luminance(color) * opacity : 0.0, 0.0);
#endif
#endif
}
