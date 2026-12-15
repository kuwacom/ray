/*
 * composite2.csh: 滝などの水の側面を出た光線が、奥の海面を通る所を解決する
 * 交点・奥の波・照明を composite1 の画面レイと同じプログラムに展開するとリンクが重くなる
 * composite1 の書き込みとは allowConcurrentCompute=false で Iris が dispatch 前に入れるバリアで同期する
 */
#define IMG_BLOCKLIGHT_RAW
#define IMG_COLORIMG7
#define IMG_COLORIMG14
//@include "/lib/common/common.glsl"
//@include "/lib/common/front_depth.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/surface/water_rain.glsl"
//@include "/lib/surface/water_shading.glsl"
//@include "/lib/surface/composite_specular.glsl"
//@include "/lib/common/specular_sparkle.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/sky/atmosphere.glsl"
//@include "/lib/sky/fog.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/common/pre_exposure.glsl"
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
#include "/lib/common/encoding.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/common/front_depth.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/sky/precipitation.glsl"
#include "/lib/common/rain_impact.glsl"
#include "/lib/buffers/rain_roof.glsl"
#include "/lib/surface/water_rain.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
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
#include "/lib/common/phase.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/sky/clouds.glsl"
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
#include "/lib/surface/screen_trace.glsl"
#include "/lib/surface/reflection.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/surface/composite_specular.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/surface/material_emission.glsl"
#include "/lib/surface/offscreen_gi.glsl"
#include "/lib/surface/water_shading.glsl"
// END GENERATED includes

#ifdef WORLD_OVERWORLD
layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
#define CURTAIN_REFRACTION STORE_WATER_REFR
#else
#define CURTAIN_REFRACTION STORE_WATER_REFR_UNSPLIT
#endif

const float WATER_CURTAIN_SEA_Y = SKY_SEA_LEVEL - 1.0 + WATER_SELF_SURFACE;
const float WATER_CURTAIN_EXIT_INSET = 0.01;
const float WATER_CURTAIN_VOXEL_GUARD = 1.0;
const int WATER_CURTAIN_EXIT_ATTEMPTS = 2;

bool curtainSeaCell(vec3 surface) {
    ivec3 cell = playerToVoxelCell(surface);
    if (!isInVoxelVolume(cell) || !isInVoxelVolume(cell + ivec3(0, 1, 0))) return false;
    uint water = fetchVoxelBlockData(cell);
    return unpackVoxelBlockId(water) == BLOCK_WATER && unpackVoxelEmission(water) == 0u
        && fetchVoxelBlockId(cell + ivec3(0, 1, 0)) == BLOCK_AIR;
}

bool waterBehindCurtain(vec3 exitPoint, vec3 dir, float seaY, out vec3 surface) {
    // 滝の落下セルにも水源と同じ ID が付くため、海は海面の高さで確かめる
    float t = (seaY - exitPoint.y) / dir.y;
    if (t <= 0.0) return false;
    // ボクセルの窓の端で実際に海が続いていれば、その先は不透明の画面深度に隠れる所まで同じ海面として扱う
    vec2 base = playerToVoxel(vec3(exitPoint.x, seaY, exitPoint.z)).xz;
    vec2 edge = mix(base, vec2(VOXEL_SIZE.xz) - base, step(0.0, dir.xz));
    float limit = minOf(edge / max(abs(dir.xz), vec2(1e-7)));
    float checked = min(t, limit - WATER_CURTAIN_VOXEL_GUARD);
    if (checked <= 0.0) return false;
    vec2 column = exitPoint.xz + dir.xz * checked;
    if (!curtainSeaCell(vec3(column.x, seaY, column.y))) return false;
    surface = exitPoint + dir * min(t, fogRenderDistance());
    surface.y = seaY;
    vec3 projected = viewToScreen(playerToView(surface));
    if (any(lessThan(projected.xy, vec2(0.0))) || any(greaterThanEqual(projected.xy, vec2(1.0)))) return true;
    return texelFetch(depthtex1, ivec2(projected.xy * viewSize()), 0).r > projected.z;
}

void main() {
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (isEyeInWater != 0 || any(greaterThanEqual(texel, ivec2(viewSize())))) return;
    vec4 data = texelFetch(colortex5, texel, 0);
    if (decodeId8(unpack2x8(data.a).x) != MAT_WATER) return;
    vec3 normal = octDecode(data.rg);
    if (abs(normal.y) >= 0.5) return;
    float d0 = texelFetch(depthtex0, texel, 0).r;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    if (d0 >= d1 || isFrontHandDepth(d0, MAT_WATER)) return;

    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    vec3 front = screenToPlayer(vec3(uv, d0));
    vec3 eyeRay = front - gbufferModelViewInverse[3].xyz;
    float distanceToFront = length(eyeRay);
    vec3 viewRay = eyeRay / max(distanceToFront, 1e-4);
    vec3 face = waterSideFaceNormal(normal);
    if (dot(face, viewRay) > 0.0) normal = -normal;
#if WATER_REFRACTION == 0
    vec3 sheetDir = viewRay;
#else
    vec3 sheetDir = refract(viewRay, normal, 1.0 / WATER_IOR);
#endif
    // composite1 と同じ位置から辿り、先に不透明面や自分の体に当たった光線は上書きしない
    float inset = WATER_CURTAIN_EXIT_INSET + distanceToFront * 0.002;
    vec3 inside = front + sheetDir * inset;
    float floorDistance = d1 >= 1.0 ? WATER_SKY_PATH : distance(screenToPlayer(vec3(uv, d1)), front);
    vec4 seed = hdrFromStore(imageLoad(CURTAIN_REFRACTION, texel));
    float seaY = WATER_CURTAIN_SEA_Y - cameraPosition.y;
    vec3 rearDir, exitPoint;
    for (int attempt = 0; attempt < WATER_CURTAIN_EXIT_ATTEMPTS; ++attempt) {
        vec3 outward;
        float hit = waterBoundaryDistance(inside, sheetDir, true, 0.0, outward);
        if (hit <= 0.0) return;
#if WATER_REFRACTION == 0
        // 屈折なしでは手前の厚みも曲げない光線に合わせる
        if (floorDistance < hit + inset) return;
        seed.a = hit + inset;
#else
        if (attempt == 0 && seed.a < hit + inset - WATER_CURTAIN_EXIT_INSET) return;
#endif
        exitPoint = inside + sheetDir * hit;
        if (exitPoint.y < seaY && curtainSeaCell(vec3(exitPoint.x, seaY, exitPoint.z))) {
            // 海中の面の無いセルは幕の出口ではない。水底まで水が続く
            seed.a = floorDistance;
            imageStore(CURTAIN_REFRACTION, texel, hdrToStore(seed));
            return;
        }
#if WATER_REFRACTION == 0
        rearDir = sheetDir;
#else
        rearDir = refract(sheetDir, -outward, WATER_IOR);
        if (dot(rearDir, rearDir) < 0.5) {
            inside = exitPoint - outward * WATER_CURTAIN_EXIT_INSET;
            sheetDir = reflect(sheetDir, outward);
            continue;
        }
#endif
        break;
    }
    vec3 rearPoint;
    if (rearDir.y >= 0.0 || !waterBehindCurtain(exitPoint, rearDir, seaY, rearPoint)) return;

    float sky = unpack2x8(data.b).y;
    vec3 up = vec3(0.0, 1.0, 0.0);
    vec3 sunVis = surfaceSunVisibility(rearPoint, up, sky, interleavedGradientNoise(vec2(texel) + 0.5, frameCounter));
    WaterLod lod = waterLod(waterSeaState(sky), length(rearPoint), -rearDir.y);
    vec3 rearN = getWaterNormal(lod, rearPoint + cameraPosition, up, vec2(0.0), rearPoint, sky);
    float slopeVar = lod.unresolved.x;
    float f = fresnelDielectric(waterRoughNoV(saturate(dot(rearN, -rearDir)), slopeVar, lod.roughFar), WATER_IOR);
    vec3 skyDir = reflect(rearDir, waterReflectNormal(rearN, -rearDir));
    skyDir.y = abs(skyDir.y);
    vec3 reflection = skyReflectionFallback(waterRoughReflectDir(skyDir, slopeVar), sky, 0.0) * f;
    float alpha = sqrt(sqr(WATER_SUN_ROUGHNESS) + slopeVar + lod.pixelSlopeVar);
    reflection += sunSpecular(rearN, -rearDir, WATER_F0, alpha, sunVis * getCloudSunDiscVisibility(), 1.0, true);

    // composite1 が近い別の水面に当てた色には既に水の減衰がある。海面を描く画素では不透明の水底から組み直す
    vec2 bottomUv = uv;
#if WATER_REFRACTION >= 1
    float reach = min(max(floorDistance - seed.a, 0.0), WATER_REFRACT_MAX_DISTANCE);
    vec2 projectedUv = viewToScreen(playerToView(exitPoint + rearDir * reach)).xy;
    #if WATER_REFRACTION_MODE == 1
    vec2 shiftedUv = softClampRefractUv(uv, projectedUv);
    #else
    vec2 shiftedUv = clampRefractUv(uv, projectedUv);
    #endif
    if (validRefraction(shiftedUv, d0)) bottomUv = shiftedUv;
#endif
    float bottomDepth = textureLod(depthtex1, bottomUv, 0.0).r;
    vec4 bottomColor = hdrFromStore(textureLod(colortex0, bottomUv, 0.0));
    float rearMu = -refract(rearDir, up, 1.0 / WATER_IOR).y;
    vec3 bottom = screenToPlayer(vec3(bottomUv, bottomDepth));
    bool hasBottom = bottomDepth < 1.0 && bottom.y < rearPoint.y;
    float rearLength = hasBottom ? (rearPoint.y - bottom.y) / rearMu : WATER_SKY_PATH;
    vec3 transmit = hasBottom ? exp(-waterExtinction() * rearLength) * (1.0 - f) : vec3(0.0);
    seed.rgb = bottomColor.rgb * transmit + waterInscatter(sky, sunVis, vec3(0.0), rearMu, rearLength) * (1.0 - f) + reflection;
    vec4 sunAndExcess = imageLoad(STORE_WATER_SUNVIS, texel);
    sunAndExcess.a = behindSparkle(bottomColor) * luminance(transmit) + luminance(sparkleExcess(reflection, getExposure()));
    imageStore(STORE_WATER_SUNVIS, texel, sunAndExcess);
    imageStore(CURTAIN_REFRACTION, texel, hdrToStore(seed));
}
#else
layout(local_size_x = 1, local_size_y = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);
void main() {}
#endif
