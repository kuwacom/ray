// composite2_d: 水底の経路長が決まった後、画面外のエンティティを 2×2 画素に 1 本のレイで補う
#define IMG_COLORIMG7
#define IMG_BLOCKLIGHT_RAW
#define SSBO_ENTITY_TRIS_REFRACT_READ
//@include "/lib/common/samplers.glsl"
//@include "/lib/settings.glsl"
// 連番のためだけの空のパスでは、使わない lib の宣言をリンクに載せない
#ifdef RAY_WATER_ENTITY_REFRACTION
    //@include "/lib/buffers/slots.glsl"
    //@include "/lib/common/gbuffer.glsl"
    //@include "/lib/common/pre_exposure.glsl"
    //@include "/lib/common/transforms.glsl"
    //@include "/lib/common/uniforms.glsl"
    //@include "/lib/common/voxel_space.glsl"
    //@include "/lib/common/water.glsl"
    //@include "/lib/ids/material_ids.glsl"
    //@include "/lib/light/entity_tri.glsl"
    //@include "/lib/surface/composite_specular.glsl"
    //@include "/lib/surface/lighting.glsl"
    //@include "/lib/surface/water_entity_grid.glsl"
    //@include "/lib/surface/water_shading.glsl"
#endif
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
#ifdef RAY_WATER_ENTITY_REFRACTION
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
    #include "/lib/common/transforms.glsl"
    #include "/lib/common/voxel_space.glsl"
    #include "/lib/common/dimension.glsl"
    #include "/lib/common/noise.glsl"
    #include "/lib/common/water_waves.glsl"
    #include "/lib/common/water_glitter.glsl"
    #include "/lib/common/water_lod.glsl"
    #include "/lib/common/water_normal.glsl"
    #include "/lib/common/water.glsl"
    #include "/lib/ids/material_ids.glsl"
    #include "/lib/buffers/entity_tris.glsl"
    #include "/lib/buffers/block_data.glsl"
    #include "/lib/ids/block_ids.glsl"
    #include "/lib/ids/entity_ids.glsl"
    #include "/lib/ids/light_ids.glsl"
    #include "/lib/ids/reflector_ids.glsl"
    #include "/lib/ids/id_decode.glsl"
    #include "/lib/light/block_data.glsl"
    #include "/lib/light/voxel_read.glsl"
    #include "/lib/light/voxel_color.glsl"
    #include "/lib/light/voxel.glsl"
    #include "/lib/light/floodfill.glsl"
    #include "/lib/light/entity_tri.glsl"
    #include "/lib/common/polarizer.glsl"
    #include "/lib/common/shading_types.glsl"
    #include "/lib/surface/material.glsl"
    #include "/lib/surface/brdf.glsl"
    #include "/lib/common/frame_offset.glsl"
    #include "/lib/common/look_presets.glsl"
    #include "/lib/surface/gi.glsl"
    #include "/lib/common/exposure.glsl"
    #include "/lib/buffers/global_lights.glsl"
    #include "/lib/light/light_def.glsl"
    #include "/lib/light/emissive_reflection_shape.glsl"
    #include "/lib/settings/capabilities.glsl"
    #include "/lib/light/hand_pose.glsl"
    #include "/lib/buffers/light_bins.glsl"
    #include "/lib/light/light_bins.glsl"
    #include "/lib/light/far_lights.glsl"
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
    #include "/lib/common/front_depth.glsl"
    #include "/lib/common/joint_bilateral.glsl"
    #include "/lib/surface/screen_trace.glsl"
    #include "/lib/surface/reflection.glsl"
    #include "/lib/sky/fog_template.glsl"
    #include "/lib/sky/climate.glsl"
    #include "/lib/sky/fog_styles.glsl"
    #include "/lib/sky/fog.glsl"
    #include "/lib/surface/composite_specular.glsl"
    #include "/lib/surface/water_entity_grid.glsl"
    #include "/lib/common/specular_sparkle.glsl"
    #include "/lib/surface/material_emission.glsl"
    #include "/lib/surface/offscreen_gi.glsl"
    #include "/lib/surface/water_shading.glsl"
#endif
// END GENERATED includes

#ifdef RAY_WATER_ENTITY_REFRACTION
layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

uint traceWaterEntityTriangles(vec3 surfPlayer, vec3 dir, inout float hitT) {
    vec3 origin = playerToVoxel(surfPlayer);
    vec3 invDir = sign(dir + 1e-20) / max(abs(dir), vec3(1e-7));
    uint best = ENTITY_TRI_NONE;
    for (int region = 1; region < 3; region++) {
        vec2 interval = vec2(0.0, hitT);
        if (!waterEntityGridRay(region, surfPlayer, origin, dir, invDir, interval)) continue;
        float t;
        uint tri = traceEntityTrianglesClosest(origin, dir, interval.x, interval.y, region, t);
        if (tri != ENTITY_TRI_NONE) {
            best = tri;
            hitT = t;
        }
    }
    return best;
}

vec3 waterEntityColor(uint tri, vec3 hit, vec3 dir, float skyLm, out float excess) {
    vec3 n = entityTriNormal(tri);
    vec3 normal = dot(n, dir) > 0.0 ? -n : n;
    vec3 color = shadeSecondaryHit(hit, normal, entityTriAlbedo(tri), skyLm);
    excess = 0.0;
    // 画面端では同じ交点の画面色だけを混ぜ、別の個体や水底から色を借りない
    vec3 hitView = playerToView(hit);
    if (hitView.z >= -near) return color;
    vec2 uv = viewToScreen(hitView).xy;
    if (any(lessThanEqual(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) return color;
    ivec2 texel = ivec2(uv * viewSize());
    float depth = texelFetch(depthtex1, texel, 0).r;
    if (depth >= 1.0 || !isEntityMaterial(readMaterialId(texel))) return color;
    vec3 scenePlayer = screenToPlayer(vec3((vec2(texel) + 0.5) / viewSize(), depth));
    float tolerance = VOXEL_SCREEN_PLANE_REL * length(hit) + ENTITY_TRI_T_MIN;
    if (distance(scenePlayer, hit) >= tolerance) return color;
    vec4 screenColor = hdrFromStore(texelFetch(colortex0, texel, 0));
    float weight = waterRefractScreenWeight(uv);
    excess = behindSparkle(screenColor) * weight;
    return mix(color, screenColor.rgb, weight);
}
void main() {
    ivec2 size = ivec2(viewSize());
    ivec2 first = 2 * ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(first, size))) return;

    // タイルの中で奥まで見える画素を選び、描く時は画素ごとの水底ともう一度比較する
    ivec2 source = first;
    float reach = 0.0;
    for (int i = 0; i < 4; i++) {
        ivec2 p = min(first + ivec2(i & 1, i >> 1), size - 1);
        float distance = -imageLoad(STORE_WATER_REFR, p).a;
        if (distance > reach) {
            reach = distance;
            source = p;
        }
    }
    if (reach <= 0.0) return;

    vec2 uv = (vec2(source) + 0.5) / viewSize();
    float depth = texelFetch(depthtex0, source, 0).r;
    vec3 surfPlayer = screenToPlayer(vec3(uv, depth));
    vec3 eyeRay = surfPlayer - gbufferModelViewInverse[3].xyz;
    vec3 V = -eyeRay / max(length(eyeRay), 1e-4);
    vec3 N;
    vec2 lm;
    int mat;
    decodeTranslucentData(texelFetch(colortex5, source, 0), N, lm, mat);
    if (V.y * sign(N.y) < 0.0) N = -N;
    vec3 refrDir = refract(-V, N, 1.0 / WATER_IOR);
    float hitT = min(reach, WATER_REFRACT_D_DISTANCE);
    uint tri = traceWaterEntityTriangles(surfPlayer, refrDir, hitT);
    if (tri == ENTITY_TRI_NONE) return;

    float excess;
    vec3 color = hdrToStore(waterEntityColor(tri, surfPlayer + refrDir * hitT, refrDir, lm.y, excess));
    for (int i = 0; i < 4; i++) {
        ivec2 p = min(first + ivec2(i & 1, i >> 1), size - 1);
        if (-imageLoad(STORE_WATER_REFR, p).a > hitT) {
            imageStore(STORE_WATER_REFR, p, vec4(color, hitT));
            vec3 sunVis = imageLoad(STORE_WATER_SUNVIS, p).rgb;
            imageStore(STORE_WATER_SUNVIS, p, vec4(sunVis, excess));
        }
    }
}
#else
// 枠の合成を後ろに置く時は、エンティティが無効でも接尾辞の連番を保つ
layout(local_size_x = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);
void main() {}
#endif
