#define IMG_COLORIMG0
#define SSBO_SPARK_SCREEN
#define SSBO_SURFACE_LAYERS_WRITE
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/specular_sparkle.glsl"
//@include "/lib/common/water.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/reflection.glsl"
//@include "/lib/surface/spark_screen.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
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
#include "/lib/common/encoding.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/sky/sky.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/front_depth.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/buffers/global_lights.glsl"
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
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/surface/screen_trace.glsl"
#include "/lib/surface/reflection.glsl"
#include "/lib/buffers/firework_light.glsl"
#include "/lib/buffers/surface_layers.glsl"
#include "/lib/surface/spark_screen.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;

#ifdef FIREWORK_GLOW
vec3 sparkSurfaceTransmission(ivec2 texel, vec3 dir, float dist, float surfaceDist, int mat, vec3 normal, int tintIndex) {
    if (mat == MAT_WATER) {
        float eta = isEyeInWater == 1 ? 1.0 / WATER_IOR : WATER_IOR;
        float F = fresnelDielectric(abs(dot(dir, normal)), eta);
        // 屈折の奥の粒の位置は再探索しない。折り曲げない経路の水中区間だけ吸収させる
        return (1.0 - F) * (isEyeInWater == 1 ? vec3(1.0) : exp(-waterExtinction() * (dist - surfaceDist)));
    }
#if GLASS_MATERIAL > 0
    vec4 layer = texelFetch(TEX_TRANSLUCENT_ALPHA, texel, 0);
    vec3 T = vec3(1.0 - layer.r);
#else
    vec3 T = vec3(1.0 - texelFetch(TEX_TRANSLUCENT_ALPHA, texel, 0).r);
#endif
    if (!isReflectiveTranslucent(mat)) return T;
#if GLASS_MATERIAL > 0
    if (tintIndex > 0 && isOpticalGlassBlock(BLOCK_WATER + tintIndex - 1)) {
        // 合成側の透過率には、吸収・界面反射・枠の遮蔽がすでに含まれている
        return layer.gba;
    }
#endif
    float ior = mat == MAT_ICE ? ICE_IOR : GLASS_IOR;
    if (tintIndex > 0) {
        vec4 tint = getTint(tintIndex - 1);
        T *= mix(vec3(1.0), tint.rgb, tint.a * GLASS_TINT_STRENGTH);
    }
    return T * (1.0 - fresnelDielectric(abs(dot(dir, normal)), ior));
}

vec3 sparkFogTransmission(ivec2 texel, vec3 dir, float dist, float opaqueDist, float waterDist) {
    if (isEyeInWater == 1) return exp(-waterExtinction() * waterDist);
    if (isEyeInWater == 2) return exp(-FOG_LAVA_EXTINCTION * dist);
    if (isEyeInWater == 3) return exp(-FOG_POWDER_SNOW_EXTINCTION * dist);
    // VL は下地の深度まで積分済みなので、粒までの透過率だけを解析式で求める
    float outdoor = fogCameraOutdoor();
    vec3 T = vec3(fogAnalyticSegment(dir, 0.0, dist, fogLightingSetup(dir), outdoor, outdoor, outdoor).a);
#if defined HAS_SKY
    T *= fogAerialTransmittance(cameraPosition.y + dir.y * dist, fogScenicDistance(dist, fogScenicInvD()), outdoor);
    #if CLOUDS >= 2
    if (cameraPosition.y > cloudLowestBase()) T *= cloudFrontPart(getCloudLayer(texel), dir, dist, opaqueDist).a;
    #endif
#endif
#ifdef CLOUD_INTERIOR_FOG
    T *= cloudInteriorFog(dir, 0.0, dist).a;
#endif
    return T;
}
#endif

void main() {
#ifdef FIREWORK_GLOW
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(texel, ivec2(viewSize())))) return;
    int index = sparkScreenIndex(texel);
    uint spark = surfaceLayers.pixels[index];
    if (spark == 0u) return;
    // 鏡面が読み終えた層は合成と一緒に消し、次のフレームにはクリアも全画面読みも残さない
    surfaceLayers.pixels[index] = 0u;

    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    float z = sparkViewDepth(spark);
    vec3 viewRay = screenToView(vec3(uv, 1.0));
    vec3 p = viewToPlayer(viewRay * (z / -viewRay.z));
    float dist = length(p);
    vec3 dir = p / dist;
    float d0 = texelFetch(depthtex0, texel, 0).r;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    vec3 T = vec3(1.0);
    float waterDist = dist;
    if (d0 < d1 && z > linearizeDepth(d0)) {
        vec4 surfaceData = texelFetch(colortex5, texel, 0);
        vec3 normal;
        vec2 lm;
        int mat;
        decodeTranslucentData(surfaceData, normal, lm, mat);
        int tintIndex = int(round(unpack2x8(surfaceData.a).y * UNORM8_MAX));
#if defined DOF || GLASS_MATERIAL > 0
        tintIndex &= ~STAINED_GLASS_DOF_BEHIND;
    #endif
        float surfaceDist = length(screenToPlayer(vec3(uv, d0)));
        T = sparkSurfaceTransmission(texel, dir, dist, surfaceDist, mat, normal, tintIndex);
        if (mat == MAT_WATER && isEyeInWater == 1) waterDist = surfaceDist;
    }
    float opaqueDist = d1 >= 1.0 ? CLOUD_RAY_FAR : length(screenToPlayer(vec3(uv, fixHandDepth(d1))));
    T *= sparkFogTransmission(texel, dir, dist, opaqueDist, waterDist);
    float blindFog = max(blindness, darknessFactor * (0.6 + 0.4 * darknessLightFactor));
    T *= mix(1.0, exp(-BLINDNESS_FOG_EXTINCTION * max(dist - BLINDNESS_CLEAR_DIST, 0.0)), blindFog);
    vec3 color = sparkRadiance(spark) * T;

    // composite19 の完了済みの面を 1 画素ずつ更新し、奥の地形に粒の深度やフォグを掛け直さない
    vec4 scene = hdrFromStore(imageLoad(colorimg0, texel));
    float sceneLum = luminance(scene.rgb);
    float sparkle = max(scene.a - 1.0, 0.0) * sceneLum + luminance(sparkleExcess(color, getExposure()));
    scene.rgb += color;
    float invLum = 1.0 / max(luminance(scene.rgb), 1e-6);
    if (sparkle > 0.0) scene.a = 1.0 + saturate(sparkle * invLum);
    else if (scene.a < 0.0) scene.a *= sceneLum * invLum;
    imageStore(colorimg0, texel, hdrToStore(scene));
#endif
}
