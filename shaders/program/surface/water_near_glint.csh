// composite2_f: 近くの水面の照り返しをワールドの径を持つ点に置き換え、半透明の合成へ渡す
#define IMG_BLOCKLIGHT_RAW
#define IMG_COLORIMG4
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/specular_sparkle.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/water.glsl"
//@include "/lib/common/water_lod.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/surface/composite_specular.glsl"
//@include "/lib/surface/water_near_glint.glsl"
//@include "/lib/surface/water_shading.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/common/front_depth.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/surface/screen_trace.glsl"
#include "/lib/surface/reflection.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/surface/composite_specular.glsl"
#include "/lib/surface/water_near_glint.glsl"
#include "/lib/surface/material_emission.glsl"
#include "/lib/surface/offscreen_gi.glsl"
#include "/lib/surface/water_shading.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

void main() {
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (isEyeInWater == 1 || frameData.shadowLightIrradiance.a <= 0.5 || any(greaterThanEqual(texel, ivec2(viewSize())))) return;
    float d0 = texelFetch(depthtex0, texel, 0).r;
    float pixelAngle = waterPixelAngle();
    // 奥行きが波の移行距離より大きければ面の向きによらず対象外。ビューの原点とプレイヤーのずれだけ余裕を取る
    float maxDepth = GLINT_WORLD_BLEND.y / pixelAngle + length(gbufferModelViewInverse[3].xyz);
    if (d0 >= viewToScreen(vec3(0.0, 0.0, -maxDepth)).z) return;

    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    vec3 surfPlayer = screenToPlayer(vec3(uv, d0));
    vec3 eyeRay = surfPlayer - gbufferModelViewInverse[3].xyz;
    float dist = length(eyeRay);
    vec3 V = -eyeRay / max(dist, 1e-4);
    if (V.y <= 0.0) return;
    float footprint = waterFootprint(dist, V.y, pixelAngle);
    float nearWeight = 1.0 - smoothstep(GLINT_WORLD_BLEND.x, GLINT_WORLD_BLEND.y, footprint);
    if (nearWeight <= 0.0) return;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    if (d0 >= d1) return;
    vec3 N;
    vec2 lm;
    int material;
    decodeTranslucentData(texelFetch(colortex5, texel, 0), N, lm, material);
    if (material != MAT_WATER || abs(N.y) <= 0.5) return;
    N = N.y > 0.0 ? N : -N;

    vec4 sunVis = texelFetch(TEX_WATER_SUNVIS, texel, 0);
    if (maxOf(sunVis.rgb) <= 0.0) return;
    LightSample sun = unshadowedSun();
    float NoH = dot(N, normalize(sun.direction + V));
    if (NoH <= 0.0 || dot(N, sun.direction) <= 0.0) return;
    vec3 sunSpecVis = sunVis.rgb * getCloudSunDiscVisibility();
    if (maxOf(sunSpecVis) <= 0.0) return;

    WaterSea sea = waterSeaState(lm.y);
    /*
     * 移行帯の端でも全重力波の層が解像されるので、法線に描かれない表面張力波だけを点にする
     * 画素より大きい表面張力波の傾きは画素の中で平均されず、画素ごとに別の向きで太陽を返すので全部の傾きを使う。合成と同じく
     * WATER_CAPILLARY_NEAR_ROUGH まで減らすと、残りの傾きの照り返しが消えて光る範囲が遠くより狭まり、波の斜面が滑らかな白い塊になった
     */
    vec2 capTiles = vec2(waterCapillaryTile(0), waterCapillaryTile(1));
    vec2 resolved = vec2(waterTileResolved(capTiles.x, footprint), waterTileResolved(capTiles.y, footprint));
    vec2 capAmplitude2 = vec2(sqr(sea.capAmp[0]), sqr(sea.capAmp[1]));
    vec2 unresolved = vec2(capAmplitude2.x + capAmplitude2.y,
        dot(capAmplitude2, vec2(sqr(TAU * WATER_BAND_CENTER / capTiles.x), sqr(TAU * WATER_BAND_CENTER / capTiles.y))));
    float dt = min(frameTime, WATER_EXPOSURE_MAX_DT) * WATER_EXPOSURE_SHUTTER;
    float baseAlpha2 = sqr(WATER_SUN_ROUGHNESS);
    for (int i = 0; i < WATER_LAYERS; ++i) {
        baseAlpha2 += sqr(sea.amp[i] * WATER_PIXEL_SLOPE_SCALE) * waterLayerSlopeChange(waterLayerTile(i), footprint, dt);
    }
    float halfAngleSlope = 1.0 / sqr(NoH) - 1.0;
    float curvature = RCP_PI * GLINT_CURVATURE * WATER_GLITTER_DENSITY * unresolved.y
        * mix(1.0, GLINT_NEAR_DENSITY, 0.5 * (resolved.x + resolved.y));
    float maxUnresolved = GLINT_PATCH_MAX * unresolved.x;
    float maxAlpha2 = baseAlpha2 + maxUnresolved;
    // むらが最大でも点が出ない画素は高い波テクスチャを読まない。密度の ripple / alpha² と指数項はともに ripple に対して増加する
    if (maxUnresolved < GLINT_FRACTION_MIN * maxAlpha2
        || waterNearGlintDensity(halfAngleSlope, maxAlpha2, curvature * GLINT_PATCH_MAX) < GLINT_SKIP) return;

    vec2 world = surfPlayer.xz + cameraPosition.xz;
    vec4 waves;
    vec2 crestGrad;
    float ripple = waterNearGlintPatch(sea, world, footprint, waves, crestGrad);
    float alpha2 = baseAlpha2 + ripple * unresolved.x;
    float fraction = saturate(unresolved.x * ripple / alpha2);
    if (fraction < GLINT_FRACTION_MIN) return;
    float rho = waterNearGlintDensity(halfAngleSlope, alpha2, curvature * ripple);
    if (rho < GLINT_SKIP) return;
    vec2 glintPos = screenToPlayer(vec3(removeTaaJitter(uv), d0)).xz + cameraPosition.xz;
    float gain = waterNearGlintGain(glintPos, footprint, nearWeight, rho, fraction, crestGrad);
    vec3 spec = sunSpecular(N, V, WATER_F0, sqrt(alpha2), sunSpecVis, gain, true);

    // composite2 が同じ可視率を内散乱・波頭・泡に使うので、鏡面と一緒に減る日向の光を戻す
    vec3 refrDir = refract(-V, N, 1.0 / WATER_IOR);
    float pathLen = 0.0;
    float transmission = 0.0;
    if (dot(refrDir, refrDir) >= 0.5) {
#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
        pathLen = texelFetch(TEX_WATER_REFR_SPLIT, texel, 0).a;
    #ifdef RAY_WATER_ENTITY_REFRACTION
        pathLen = abs(pathLen);
    #endif
#else
        pathLen = texelFetch(TEX_WATER_REFR, texel, 0).a;
#endif
        transmission = 1.0 - fresnelDielectric(saturate(dot(N, V)), WATER_IOR);
    }
    float sunY = saturate(sun.direction.y);
    vec3 replacedSun = sun.irradiance * sunVis.rgb * nearWeight;
    vec3 ext = waterExtinction();
    vec3 scatter = vec3(0.0);
    if (pathLen > 0.0 && sunY > 0.0) {
        float muSun = sqrt(max(1.0 - (1.0 - sqr(sunY)) / sqr(WATER_IOR), 0.0));
        vec3 kSun = ext + waterLightExtinction() * (saturate(-refrDir.y) / muSun);
        scatter = sunY * (1.0 - exp(-kSun * pathLen)) / kSun * ((0.25 * RCP_PI) * WATER_MULTI_SCATTER * WATER_BACKSCATTER);
    }
    float grazing = 1.0 - smoothstep(WATER_CREST_GRAZE.x, WATER_CREST_GRAZE.y, V.y);
    float crest = smoothstep(0.0, max(2.0 * sea.heightRms, WATER_CREST_HEIGHT), waves.x);
    float sss = WATER_CREST_SSS * crest * sqr(sqr(saturate(dot(-V, sun.direction)))) * grazing;
    vec3 waterSun = replacedSun * waterScattering() * (scatter + sss / ext) * transmission;

    float foam = 0.0;
    float J = waterJacobian(waves);
    if (WATER_FOAM > 0.0 && sea.wind > WHITECAP_WIND0 && J < WHITECAP_J0) {
        float t = frameTimeCounter;
        float pattern = valueNoise3d(vec3(world * 3.0, t * 0.4)) * 0.6 + valueNoise3d(vec3(world * 9.0, t * 0.9)) * 0.4;
        float offshore = d1 < 1.0 ? smoothstep(0.0, FOAM_SHORE_WIDTH, distance(screenToPlayer(vec3(uv, d1)), surfPlayer)) : 1.0;
        float cap = smoothstep(WHITECAP_J0, WHITECAP_J1, J) * smoothstep(WHITECAP_WIND0, WHITECAP_WIND1, sea.wind)
            * smoothstep(0.3, 0.6, pattern) * offshore;
        foam = saturate(cap * WATER_FOAM) * FOAM_OPACITY;
    }
    vec3 foamSun = (FOAM_ALBEDO * RCP_PI) * replacedSun * sunY;
    vec4 translucent = imageLoad(STORE_TRANSLUCENT, texel);
    translucent.rgb += (1.0 - translucent.a) * mix(waterSun + spec * nearWeight, foamSun, foam);
    imageStore(STORE_TRANSLUCENT, texel, translucent);

    // 白飛びは屈折先の分と同じ経路を通る。合成が掛け直す水中の減衰とフレネルだけ先に割り戻す
    /*
     * 点ごとに強い光条が見えないよう、線形の履歴を通ってポストに届く白飛びの取り分を抑える。点を置く割合を GLINT_KEEP から
     * 減らした分だけ 1 つが明るくなるので、その比も割り戻し、1 つの点がポストへ渡す量を GLINT_KEEP で置いた時にそろえる
     * GLINT_WORLD_SIZE_MIN で置かない小さい点の分は割り戻さず、残る大きい点のブルームへ寄せる
     */
    const float nearGlintExcessWeight = 0.35 * GLINT_WORLD_KEEP / GLINT_KEEP;
    float excess = luminance(sparkleExcess(spec, getExposure())) * (nearWeight * nearGlintExcessWeight);
    if (excess > 0.0 && transmission > 0.0) {
        const float excessMax = 60000.0;
        float throughput = transmission * luminance(exp(-ext * max(pathLen, 0.0)));
        sunVis.a = min(sunVis.a + excess / max(throughput, excess / excessMax), excessMax);
    }
    // 0 が混ざると composite2 の従来のきらめきが画素ごとに分岐して遅くなる。置き換えた画素にも fp16 の最小正値だけ残す
    const float minSunVis = 5.960464477539063e-8;
    imageStore(STORE_WATER_SUNVIS, texel, vec4(max(sunVis.rgb * (1.0 - nearWeight), vec3(minSunVis)), sunVis.a));
}
