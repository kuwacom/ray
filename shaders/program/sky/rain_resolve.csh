/*
 * composite4: 重いフォグのパスを経由せず、雨の色を TAA が読める枠に移す
 * 板が細い側を向く真上・真下では、高さの異なる水平な層の滴を雨層へ足す
 * 滴は世界の格子を風と落下の方向へ流して選び、板の継ぎ目を作らない
 */
#define IMG_COLORIMG13
#define IMG_COLORIMG10
#define IMG_BLOCKLIGHT_RAW
#define PRECIP_FLAKES
//@include "/lib/buffers/images.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/color.glsl"
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
    //@include "/lib/common/exposure.glsl"
#endif
//@include "/lib/common/jitter.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/sky/celestial.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/sky/precipitation_light.glsl"
//@include "/lib/sky/precipitation_roof.glsl"
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD && defined DOF
    //@include "/lib/sky/rain_focus.glsl"
#endif
#if defined DOF_TRACE_ACTIVE && defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1
    //@include "/lib/post/dof_rain.glsl"
    //@include "/lib/post/dof.glsl"
#endif
//@include "/lib/sky/rain_far.glsl"
//@include "/lib/sky/rain_layer.glsl"
//@include "/lib/sky/rain_trail.glsl"
//@include "/lib/sky/sky_color.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
    #include "/lib/common/exposure.glsl"
#endif
#include "/lib/common/uniforms.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/precipitation.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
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
#include "/lib/common/water_waves.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/sky/precipitation_light.glsl"
#include "/lib/sky/precipitation_roof.glsl"
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD && defined DOF
    #include "/lib/post/lens_presets.glsl"
    #include "/lib/post/post_constants.glsl"
    #include "/lib/post/camera_exposure.glsl"
    #include "/lib/post/camera.glsl"
    #include "/lib/sky/rain_focus.glsl"
#endif
#if defined DOF_TRACE_ACTIVE && defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1
    #include "/lib/common/encoding.glsl"
    #include "/lib/common/gbuffer.glsl"
    #include "/lib/common/glass_depth.glsl"
    #include "/lib/post/post_constants.glsl"
    #include "/lib/post/lens_presets.glsl"
    #include "/lib/post/camera_exposure.glsl"
    #include "/lib/post/camera.glsl"
    #include "/lib/post/sampling.glsl"
    #include "/lib/post/bloom.glsl"
    #include "/lib/post/velocity.glsl"
    #include "/lib/post/lens_optics.glsl"
    #include "/lib/post/dof.glsl"
    #include "/lib/post/dof_rain.glsl"
#endif
#include "/lib/buffers/rain_far.glsl"
#include "/lib/sky/rain_far_range.glsl"
#include "/lib/sky/rain_layer.glsl"
#include "/lib/post/post_constants.glsl"
#include "/lib/post/camera_exposure.glsl"
#include "/lib/sky/rain_trail.glsl"
#include "/lib/sky/rain_far.glsl"
// END GENERATED includes

#if defined DOF_TRACE_ACTIVE && defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1
// 板の雨と同じ面だけを透かす。ガラスの奥に不透明な地形があれば、その面で雨を止める
float dofRainDepth(ivec2 texel, float depth) {
    if (depth >= 1.0) return depth;
    float opaque = texelFetch(depthtex1, texel, 0).r;
    if (depth < opaque && !rainBehindGlass(texelFetch(colortex5, texel, 0))) return depth;
    return opaque < 1.0 && dofRainOccluder(texel, linearizeDepth(opaque)) ? 1.0 : opaque;
}
#endif

layout(local_size_x = RAIN_LAYER_TILE, local_size_y = RAIN_LAYER_TILE) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined RAIN_ZENITH_DROPS
#if PRECIP_QUALITY == 0
const int ZENITH_LAYERS = 2;
#else
const int ZENITH_LAYERS = 3;
#endif
const float ZENITH_GAP = 1.62;
const float ZENITH_DOWN_GAP = 0.30;
const float ZENITH_NEAR = 0.65;
const float ZENITH_WIND_SKY_GAIN = 4.0;
#if SNOW_PARTICLES_MODE == 1
const float SNOW_LAYER_SWAY = 0.009;
const int SNOW_DOWN_LAYERS = 6;
const float SNOW_DOWN_GAP = 0.50;
#if PRECIP_QUALITY < 2
// 交代時刻の異なる二組を残し、セル当たりの採用率を保ったまま格子を粗くする
const int SNOW_DOWN_GRID = 5 + PRECIP_QUALITY;
const float SNOW_DOWN_DENSITY = 254.0 * float(SNOW_DOWN_GRID * SNOW_DOWN_GRID) / (7.0 * 7.0);
#else
const float SNOW_DOWN_DENSITY = 254.0;
const int SNOW_DOWN_GRID = 7;
#endif
const float SNOW_DOWN_CROSSFADE = 0.24;
const float SNOW_DOWN_DIAMETER = 0.018;
const float SNOW_DOWN_BLUR = 0.002;

// 足元ではどちらの流れも同じ密度・粒径分布。手前のぼけだけ距離で連続的に変える
vec2 snowFootShape(float dist) {
    // 格子を細かくした分、投影面積を抑えて手前の塊同士が重なりすぎないようにする
    // 遠近による拡大は投影に任せ、最も近い 55 cm でもぼけを含む径を 22 mm に収める
    float nearest = SNOW_NEAR + 0.5 * SNOW_DOWN_GAP;
    float nearFlake = 1.0 - smoothstep(nearest, nearest + 2.0 * SNOW_DOWN_GAP, dist);
    return vec2(0.5 * SNOW_DOWN_DIAMETER / SNOW_FLAKE_RADIUS, SNOW_DOWN_BLUR * nearFlake);
}
// 手前の大粒は短い区間で入れ替え、もう一方は奥まで広げて細かな雪を残す
float snowLayerGap(int stream, float side) {
    return side < 0.0 ? SNOW_DOWN_GAP : (stream == 0 ? 0.96 : 3.30);
}
#else
const float ZENITH_SNOW_RADIUS = 0.014;
#endif
const float ZENITH_DROPS_PER_AREA = RAIN_VOLUME * ZENITH_GAP;
// 足元では小粒の投影が短い。被覆を太さで戻さず、狭い床までの体積に多くの滴を置く
const float ZENITH_DOWN_DENSITY = 1.8;
const float ZENITH_HEIGHT_JITTER = 0.025;
const vec3 ZENITH_SRGB = vec3(0.85, 0.9, 1.0);

// 長さ 5 の整数の軸なら、回転させたワールドのセルも遠い座標で丸めずに求められる
const ivec2 ZENITH_AXES[4] = ivec2[4](ivec2(5, 0), ivec2(4, 3), ivec2(3, 4), ivec2(4, -3));

struct ZenithGrid {
    mat2 axes;
    ivec2 base;
    vec2 phase;
    float cellSize;
    float height;
    uint salt;
};

#if SNOW_PARTICLES_MODE == 1
// 雪は入れ替わりの時刻が揃わないように、速度の異なる二組をそれぞれ前後で交差させる
const int SNOW_LAYERS = 4;
shared ZenithGrid zenithGrids[SNOW_DOWN_LAYERS];
const int SNOW_TILE_CAPACITY = 16;
shared uint snowCellCount[SNOW_DOWN_LAYERS];
shared ivec2 snowCells[SNOW_DOWN_LAYERS * SNOW_TILE_CAPACITY];
#else
shared ZenithGrid zenithGrids[ZENITH_LAYERS];
#endif
shared vec3 zenithAxis;
shared vec3 zenithTrail;
shared vec2 zenithJitterUv;
shared float zenithGap;

void prepareZenithGrids(float side, vec3 axis, bool snow) {
    vec3 origin = gbufferModelViewInverse[3].xyz;
    // 見下ろすと床までが短いので、入れ替わる 2 層以外も足元の床より手前に残す
    float gap = side < 0.0 ? ZENITH_DOWN_GAP : ZENITH_GAP;
    zenithGap = gap;
#if SNOW_PARTICLES_MODE == 1
    float speed = RAIN_FALL_SPEED;
#else
    float speed = snow ? 0.6 : RAIN_FALL_SPEED;
#endif
    float yPhase = (cameraPosition.y + origin.y + speed * frameTimeCounter) / gap;
    int firstLayer = int(side * ceil(side * yPhase + ZENITH_NEAR / gap));
    ivec2 cameraBlock = getCameraBlock().xz;
#if SNOW_PARTICLES_MODE == 1
    vec2 position = getCameraFract().xz + origin.xz - PRECIP_WIND_DIR * frameData.rainDrift;
    zenithAxis = axis;
    zenithTrail = axis * ((snow ? snowExposure() : min(rainTrailLength(), RAIN_LAYER_TRAIL)) / axis.y);
#else
    vec2 position = getCameraFract().xz + origin.xz - PRECIP_WIND_DIR * (frameData.rainDrift * (snow ? 0.12 : 1.0));
    zenithAxis = axis;
    zenithTrail = axis * ((snow ? 0.006 : min(rainTrailLength(), RAIN_LAYER_TRAIL)) / axis.y);
#endif
    zenithJitterUv = removeTaaJitter(vec2(0.0));

#if SNOW_PARTICLES_MODE == 1
    int layers = snow ? (side < 0.0 ? SNOW_DOWN_LAYERS : SNOW_LAYERS) : ZENITH_LAYERS;
    for (int i = 0; i < layers; i++) {
        int layer = firstLayer + int(side) * i;
        float height = (float(layer) - yPhase) * gap;
        if (snow) {
            if (side < 0.0) snowCellCount[i] = 0u;
            int stream = i & 1;
            float fall = SNOW_LAYER_SPEED[stream];
            float spacing = snowLayerGap(stream, side);
            float phaseY = (cameraPosition.y + origin.y + fall * frameTimeCounter) / spacing + 0.5 * float(stream);
            int index = int(side * ceil(side * phaseY + SNOW_NEAR / spacing)) + int(side) * (i / 2);
            height = (float(index) - phaseY) * spacing;
            layer = 2 * index + stream;
            position = getCameraFract().xz + origin.xz - PRECIP_WIND_DIR * (frameData.rainDrift * fall / RAIN_FALL_SPEED);
        }
#else
    for (int i = 0; i < ZENITH_LAYERS; i++) {
        int layer = firstLayer + int(side) * i;
#endif
        uint h = pcgHash(uint(layer) ^ 0x620bc3d1u);
        // 面積が違うと一セル一粒の上限で層ごとに密度が変わる。向きと位相だけをずらす
        // 下向きは一セル一粒の確率が飽和しないよう、三層とも 8 cm に細分する
        int divisor = side < 0.0 && !snow ? 2 : 3;
#if SNOW_PARTICLES_MODE == 1
        if (snow && side < 0.0) divisor = 2;
#endif
        ivec2 x = ZENITH_AXES[layer & 3];
        ivec2 z = ivec2(-x.y, x.x);
#if SNOW_PARTICLES_MODE == 1
        int scale = snow && side < 0.0 ? SNOW_DOWN_GRID : 5;
        ivec2 grid = scale * ivec2(x.x * cameraBlock.x + x.y * cameraBlock.y, z.x * cameraBlock.x + z.y * cameraBlock.y);
#else
        ivec2 grid = 5 * ivec2(x.x * cameraBlock.x + x.y * cameraBlock.y, z.x * cameraBlock.x + z.y * cameraBlock.y);
#endif
        ivec2 base = grid / divisor;
        mat2 axes = mat2(vec2(x), vec2(z)) * 0.2;
        float cellSize = float(divisor) * 0.04;
#if SNOW_PARTICLES_MODE == 1
        if (snow && side < 0.0) cellSize = float(divisor) * (0.2 / float(SNOW_DOWN_GRID));
#endif
        vec2 shift = vec2(uvec2(h, h >> 16u) & 0x7fffu) * (4.0 / 32768.0);
        vec2 phase = vec2(grid - base * divisor) / float(divisor) + (position * axes) / cellSize + shift;
#if SNOW_PARTICLES_MODE == 1
        zenithGrids[i] = ZenithGrid(axes, base, phase, cellSize, height, h);
#else
        zenithGrids[i] = ZenithGrid(axes, base, phase, cellSize, (float(layer) - yPhase) * gap, h);
#endif
    }
}

#if SNOW_PARTICLES_MODE == 1
vec2 snowLayerSway(vec4 variations) {
    float angle = SNOW_FLUTTER_RATE * (0.8 + 0.9 * variations.y) * frameTimeCounter + TAU * variations.w;
    return SNOW_LAYER_SWAY * vec2(sin(angle), cos(angle));
}

// 奥行きをずらすと斜めの視線が横切るセルが増える。8×8 画素で同じ探索を繰り返さず、
// タイルに届きうる粒だけを各層に残す。視線の広がりにはジッターの分も含める
void prepareSnowFootCells(vec3 ray) {
    vec2 focal = vec2(gbufferProjection[0][0], gbufferProjection[1][1]);
    float cone = length((vec2(gl_WorkGroupSize.xy) + 2.0) / (viewSize() * focal));
    float pixel = 1.2 / (focal.y * viewHeight);
    float reach = 0.5 * SNOW_DOWN_GAP;
    vec2 slope = ray.xz / ray.y;
    for (int i = 0; i < SNOW_DOWN_LAYERS; i++) {
        ZenithGrid g = zenithGrids[i];
        // 手前と奥の層は寿命の途中にいる粒の範囲だけ探索する
        float nearY = max(-g.height - reach, SNOW_NEAR + reach);
        float farY = min(-g.height + reach, SNOW_NEAR + reach + 2.0 * SNOW_DOWN_GAP);
        vec2 grid = g.phase - (slope * g.axes) * (0.5 * (nearY + farY) / g.cellSize);
        float farDist = farY / PRECIP_HANDOFF.x;
        vec2 bound = snowFootShape(nearY);
        float radius = max(bound.x * SNOW_FLAKE_RADIUS + bound.y, farDist * pixel);
        vec3 trail = zenithTrail * SNOW_LAYER_SPEED[i & 1];
        vec2 span = abs(slope * g.axes) * (0.5 * (farY - nearY)) + abs((trail.xz - slope * trail.y) * g.axes);
        vec2 extent = (span + SNOW_LAYER_SWAY + (radius + farDist * cone) / abs(ray.y)) / g.cellSize;
        ivec2 first = ivec2(floor(grid - extent));
        ivec2 size = ivec2(floor(grid + extent)) - first + 1;
        int stride = int(gl_WorkGroupSize.x * gl_WorkGroupSize.y);
        for (int k = int(gl_LocalInvocationIndex); k < size.x * size.y; k += stride) {
            ivec2 cell = first + ivec2(k % size.x, k / size.x);
            uvec2 key = uvec2(cell + g.base);
            uint h = pcgHash((key.x * 73856093u) ^ (key.y * 19349663u) ^ g.salt);
            float height = g.height + (float(h >> 24u) / 127.5 - 1.0) * reach;
            float t = (-height - SNOW_NEAR - reach) / SNOW_DOWN_GAP;
            if (t <= 0.0 || t >= 2.0) continue;
            uint seed = pcgHash(h ^ 0x9e3779b9u);
            vec4 variations = (vec4(uvec4(seed, seed >> 8u, seed >> 16u, seed >> 24u) & 0xffu) + 0.5) / 256.0;
            if (variations.x >= SNOW_DOWN_DENSITY * sqr(g.cellSize) * rainStrength) continue;
            vec2 jitter = (vec2(uvec2(h, h >> 12u) & 0xfffu) + 0.5) / 4096.0;
            vec2 offset = g.axes * ((vec2(cell) + jitter - g.phase) * g.cellSize) + snowLayerSway(variations);
            vec3 head = vec3(offset.x, height, offset.y);
            vec3 miss = head - ray * dot(ray, head);
            vec3 segment = trail - ray * dot(ray, trail);
            miss += segment * saturate(-dot(segment, miss) / max(dot(segment, segment), EPS * EPS));
            float minDist = abs(height) / min(abs(ray.y) + cone, 1.0);
            vec2 shape = snowFootShape(minDist);
            float margin = max(shape.x * snowRadius(variations.z) + shape.y, pixel * farDist);
            if (dot(miss, miss) > sqr(margin + (length(head) + length(trail)) * cone)) continue;
            uint index = atomicAdd(snowCellCount[i], 1u);
            if (index < uint(SNOW_TILE_CAPACITY)) snowCells[i * SNOW_TILE_CAPACITY + int(index)] = cell;
        }
    }
}
#endif

vec4 zenithRain(ivec2 texel, bool snow) {
    float depth = texelFetch(depthtex0, texel, 0).r;
    #ifdef DOF_TRACE_ACTIVE
    if (dofIsHand(texel, depth)) return vec4(0.0);
    depth = dofRainDepth(texel, depth);
    #else
    if (isHandDepth(depth)) return vec4(0.0);
    #ifdef DOF
    if (!snow && rainDofForeground(depth) && depth >= texelFetch(depthtex1, texel, 0).r) depth = 1.0;
    #endif
    #endif
    vec2 uv = (vec2(texel) + 0.5) / viewSize() + zenithJitterUv;
    vec3 view = screenToView(vec3(uv, depth));
    float limit = length(view);
    vec3 dir = viewToPlayerDir(view / limit);
    float absY = abs(dir.y);
    float overhead = smoothstep(0.76, 0.92, absY);
    // 斜め上では板の雨を保ち、薄くなる上部への視線にだけ近い滴を補う
    float axial = abs(dot(dir, zenithAxis));
    // 風下の斜め上では板を横から見る分も薄くなる。尾を短くした分だけでは層の境を埋められない
    float angleFade = rainLayerShare(absY, axial);
    float atWind = smoothstep(PRECIP_WIND_HANDOFF.x, PRECIP_WIND_HANDOFF.y, axial);
#if SNOW_PARTICLES_MODE == 1
    // 板を真横から見る視線は画面の上端から入る。カメラ全体の仰角だけで切らない
    if (snow) {
        angleFade = smoothstep(PRECIP_HANDOFF.x, PRECIP_HANDOFF.y, absY);
    }
    float nearHeight = snow ? SNOW_NEAR : ZENITH_NEAR;
#else
    float nearHeight = ZENITH_NEAR;
#endif
    if (angleFade <= 0.0 || limit * absY < nearHeight - ZENITH_HEIGHT_JITTER) return vec4(0.0);
    vec4 glass = rainWindow(texel, uv, limit);

    vec3 origin = gbufferModelViewInverse[3].xyz;
    vec3 trail = zenithTrail;
    vec3 trailInView = trail - dir * dot(trail, dir);
    float invTrail2 = 1.0 / max(dot(trailInView, trailInView), EPS * EPS);
    float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
    vec2 slope = dir.xz / dir.y;
    vec2 trailOnPlane = trail.xz - slope * trail.y;
    float cover = 0.0;
    float litCover = 0.0;
    float behindGlass = 0.0;
    vec3 positionSum = vec3(0.0);
    float gap = zenithGap;
    float skyWidth = smoothstep(0.10, 0.60, dir.y);
    float dropWidth = rainApparentWidth(1.0, skyWidth, angleFade);
    float nightDown = !snow && dir.y < 0.0 ? rainNight() : 0.0;
    float edgeAngle = nightDown > 0.0 ? 0.5 * pixelAngle * (-view.z / limit) : 0.0;
    float farHeight = ZENITH_NEAR + float(ZENITH_LAYERS) * gap;
#if SNOW_PARTICLES_MODE == 1
    bool foot = snow && dir.y < 0.0;
    float heightReach = foot ? 0.5 * SNOW_DOWN_GAP : ZENITH_HEIGHT_JITTER;
    int layers = snow ? (foot ? SNOW_DOWN_LAYERS : SNOW_LAYERS) : ZENITH_LAYERS;
    for (int i = 0; i < layers; i++) {
        if (foot && snowCellCount[i] == 0u) continue;
#else
    for (int i = 0; i < ZENITH_LAYERS; i++) {
#endif
        ZenithGrid g = zenithGrids[i];
        float dist = g.height / dir.y;
#if SNOW_PARTICLES_MODE == 1
        // 二組の手前同士・奥同士の順は時刻で変わる
        if (dist - (heightReach + RAIN_LAYER_TRAIL) / absY >= limit) {
            if (snow) continue;
            break;
        }
#else
        if (dist - (ZENITH_HEIGHT_JITTER + RAIN_LAYER_TRAIL) / absY >= limit) break;
#endif
        float edgeWidth = dist * edgeAngle;
        float pixelRadius = mix(0.6 * dist * pixelAngle, edgeWidth, nightDown);
        vec2 grid = g.phase + (dir.xz * g.axes) * (dist / g.cellSize);
#if SNOW_PARTICLES_MODE == 1
        int stream = i & 1;
        float blur = snow ? snowBlur(dist) * (stream == 0 ? 1.0 : 0.22) : 0.0;
        float flakeScale = stream == 0 ? 1.65 : 0.84;
        if (foot) {
            // 探索幅だけは層の最も手前に来る粒のぼけまで含める
            vec2 bound = snowFootShape(dist - heightReach / absY);
            flakeScale = bound.x;
            blur = bound.y;
        }
        float maxRadius = snow ? flakeScale * SNOW_FLAKE_RADIUS + blur : 0.5 * dropWidth;
#else
        float maxRadius = snow ? 1.4 * ZENITH_SNOW_RADIUS : 0.5 * dropWidth;
#endif
        maxRadius = max(maxRadius, pixelRadius);
        #ifdef DOF
        if (!snow) maxRadius += rainBlurRadius(dist) * (dist * pixelAngle);
        #endif
        float aaReach = (maxRadius + edgeWidth) / absY;
#if SNOW_PARTICLES_MODE == 1
        if (snow) aaReach += SNOW_LAYER_SWAY;
        vec2 radiusReach = (abs(slope * g.axes) * heightReach + aaReach) / g.cellSize;
#else
        vec2 radiusReach = (abs(slope * g.axes) * ZENITH_HEIGHT_JITTER + aaReach) / g.cellSize;
#endif
        vec2 tail = (trailOnPlane * g.axes) * ((snow ? 1.4 : 1.0) / g.cellSize);
        // 尾は一方向にだけ伸びるので、その向きから視線まで届くセルだけを拾う
        vec2 lo = -radiusReach - max(tail, vec2(0.0));
        vec2 hi =  radiusReach - min(tail, vec2(0.0));
        ivec2 first = ivec2(floor(grid + lo));
        ivec2 last = ivec2(floor(grid + hi));
#if SNOW_PARTICLES_MODE == 1
        // 低解像度・広角で候補が収まりきらない層だけ従来どおり全セルを調べる
        bool listed = foot && snowCellCount[i] <= uint(SNOW_TILE_CAPACITY);
        if (listed) {
            first = ivec2(0);
            last = ivec2(int(snowCellCount[i]) - 1, 0);
        }
#endif
        // 真上では筋が点に近くなり画面で占める面積が減るので、粒の数で補う
        float rate = ZENITH_DROPS_PER_AREA * sqr(g.cellSize) * mix(1.0, 1.45, overhead);
        if (dir.y < 0.0) rate *= ZENITH_DOWN_DENSITY;
#if SNOW_PARTICLES_MODE == 1
        if (snow) {
            gap = snowLayerGap(stream, dir.y);
            // 上空の各流速に体積の半分ずつを割り当て、足元は床までの短い範囲に細かい粒を集める
            rate = (foot ? SNOW_DOWN_DENSITY : 0.5 * SNOW_VOLUME * gap) * sqr(g.cellSize) * rainStrength;
            farHeight = SNOW_NEAR + 2.0 * gap;
        }
#else
        if (snow) rate = 26.0 * sqr(g.cellSize);
#endif
        // カメラの近くに入る層と一番遠い層を淡くして、層の入れ替わりを隠す
#if SNOW_PARTICLES_MODE == 1
        float fadeIn = smoothstep(nearHeight, nearHeight + gap, abs(g.height));
        float downPhase = (abs(g.height) - SNOW_NEAR) / SNOW_DOWN_GAP;
#else
        float fadeIn = smoothstep(ZENITH_NEAR, ZENITH_NEAR + gap, abs(g.height));
#endif
        float fadeOut = 1.0 - smoothstep(farHeight - gap, farHeight, abs(g.height));
        for (int z = first.y; z <= last.y; z++) {
            for (int x = first.x; x <= last.x; x++) {
                ivec2 cell = ivec2(x, z);
#if SNOW_PARTICLES_MODE == 1
                if (listed) cell = snowCells[i * SNOW_TILE_CAPACITY + x];
#endif
                uvec2 key = uvec2(cell + g.base);
                uint h = pcgHash((key.x * 73856093u) ^ (key.y * 19349663u) ^ g.salt);
                vec2 jitter = (vec2(uvec2(h, h >> 12u) & 0xfffu) + 0.5) / 4096.0;
                vec2 offsetGrid = vec2(cell) + jitter - grid;
                if (any(lessThan(offsetGrid, lo)) || any(greaterThan(offsetGrid, hi))) continue;
#if SNOW_PARTICLES_MODE == 1
                // 高さのずれはセル固有で、同じ層の頭が同時に同じ高さへ来ない
                float heightOffset = (float(h >> 24u) / 127.5 - 1.0) * heightReach;
                // 足元の各組は三層のうち二層分を粒の寿命に使う。残る一層の幅全体で交代をずらし、
                // 一枚の板全体が同時に判別限界を越えないように交代時刻を粒ごとにずらす
                if (foot) {
                    // 透け方だけをずらすと層全体が一斉に縮む。高さと寿命に同じ位相を使う
                    float t = downPhase - (heightOffset / SNOW_DOWN_GAP + 0.5);
                    if (t <= 0.0 || t >= 2.0) continue;
                    vec2 missGrid = offsetGrid - (slope * g.axes) * (heightOffset / g.cellSize);
                    if (any(greaterThan(abs(missGrid), vec2(aaReach / g.cellSize) + abs(tail)))) continue;
                    fadeIn = smoothstep(0.0, SNOW_DOWN_CROSSFADE, min(t, 2.0 - t));
                    fadeOut = 1.0;
                    vec2 atDepth = snowFootShape((g.height + heightOffset) / dir.y);
                    flakeScale = atDepth.x;
                    blur = atDepth.y;
                }
#endif
                uint shape = pcgHash(h ^ 0x9e3779b9u);
                vec4 variations = (vec4(uvec4(shape, shape >> 8u, shape >> 16u, shape >> 24u) & 0xffu) + 0.5) / 256.0;
                if (variations.x >= rate * 2.0) continue;

                vec2 offset = g.axes * (offsetGrid * g.cellSize);
#if SNOW_PARTICLES_MODE == 1
                if (snow) offset += snowLayerSway(variations);
#else
                // 高さのずれはセル固有で、同じ層の頭が同時に同じ高さへ来ない
                float heightOffset = (float(h >> 24u) / 127.5 - 1.0) * ZENITH_HEIGHT_JITTER;
#endif
                vec3 delta = vec3(offset.x, heightOffset, offset.y);
                vec3 fromRay = delta - dir * dot(delta, dir);
                vec2 shapeScale = rainDropShape(variations.z);
                float lengthScale = shapeScale.y;
#if SNOW_PARTICLES_MODE == 1
                if (snow) lengthScale = SNOW_LAYER_SPEED[i & 1];
#endif
                float s = clamp(-dot(fromRay, trailInView) * invTrail2, 0.0, lengthScale);
                float radius = 0.5 * rainApparentWidth(shapeScale.x, skyWidth, angleFade);
#if SNOW_PARTICLES_MODE == 1
                if (snow) radius = flakeScale * snowRadius(variations.z);
                float radiusPx = max(radius + blur, pixelRadius);
#else
                if (snow) radius = ZENITH_SNOW_RADIUS * (0.4 + sqr(variations.z));
                float radiusPx = max(radius, pixelRadius);
#endif
                float baseRadius = radiusPx;
                #ifdef DOF
                if (!snow) {
                    float centerDist = length(dir * dist + delta + trail * (0.5 * lengthScale));
                    radiusPx += rainBlurRadius(centerDist) * (centerDist * pixelAngle);
                }
                #endif
                vec3 miss = fromRay + trailInView * s;
                if (dot(miss, miss) >= sqr(radiusPx + edgeWidth)) continue;

                vec3 drop = dir * dist + delta + trail * s;
                if (dot(drop, dir) >= limit) continue;
                drop += origin;
                float density = rate;
                #ifdef RAIN_BANDS
                if (!snow) density *= clamp(rainBandDensity(drop + cameraPosition, 0.0), RAIN_BAND_MIN_DENSITY, RAIN_BAND_MAX_DENSITY);
                #endif
                if (variations.x >= min(0.98, density) || rainPathBlocked(drop - trail * s)) continue;
                float w = saturate(1.0 - dot(miss, miss) / sqr(radiusPx));
                #ifdef DOF
                if (!snow) w *= rainAreaRatio(baseRadius, radiusPx, length(trailInView) * lengthScale, RAIN_PARABOLIC_CAP);
                #endif
                // 板と同じく雨筋の内側は全幅を使い、輪郭の 1 画素と錯乱円の分だけをぼかす
                if (nightDown > 0.0) {
                    float edge = 1.0 - smoothstep(baseRadius - edgeWidth, radiusPx + edgeWidth, length(miss));
                    #ifdef DOF
                    edge *= rainTrailAreaRatio(baseRadius, radiusPx - baseRadius, length(trailInView) * lengthScale, 2.0 * edgeWidth);
                    #endif
                    w = mix(w, edge, nightDown);
                }
                // 一画素より長い筋は幅だけが画素未満。面積の二乗で弱めるのは点になった粒だけ
                float ratio = radius / baseRadius;
                float line = saturate(dot(trailInView, trailInView) / sqr(2.0 * baseRadius));
#if SNOW_PARTICLES_MODE == 1
                // ぼけた塊には粒が重なる分を残し、画素より小さい粉雪だけ面積で薄める
                if (snow && blur > 0.0) line = 1.0;
#endif
                w *= ratio * mix(ratio, 1.0, line) * fadeIn * fadeOut;
                // 夜の足元も板と同じ露光跡。投影で短くなっても、尾の濃さと反射光を別々に扱う
                float glint = mix(0.62, 1.48, variations.w);
                if (nightDown > 0.0) {
                    w *= mix(1.0, rainTrailOpacity(s / lengthScale, variations.x / min(0.98, density)), nightDown);
                    glint = mix(glint, rainDropGlint(shapeScale, variations.w, trail.y), nightDown);
                }
                cover += w;
                if (dot(drop - origin, dir) > glass.a) behindGlass += w;
                litCover += w * glint;
                positionSum += w * drop;
            }
        }
    }
    if (cover <= 0.0) return vec4(0.0);

    vec3 dropPos = positionSum / cover;
    LightSample light = getCelestialLight();
    vec3 sky = getSkyIrradiance(vec3(0.0, 1.0, 0.0));
    vec3 ambient = rainSkyRadiance(sky);
#if SNOW_PARTICLES_MODE == 1
    vec3 direct = rainLampRadiance(dropPos, dir, snow)
        + light.irradiance * ((snow ? 0.5 * RCP_PI : rainDropPhase(dot(dir, light.direction))) * getCloudShadow(dropPos));
    #ifdef HAND_LIGHT
    direct += rainHandRadiance(dropPos, dir, snow);
    #endif
#else
    vec3 direct = rainLampRadiance(dropPos, dir)
        + light.irradiance * (rainDropPhase(dot(dir, light.direction)) * getCloudShadow(dropPos));
    #ifdef HAND_LIGHT
    direct += rainHandRadiance(dropPos, dir);
    #endif
#endif
    float coverage = saturate(cover) * rainStrength * cloudRainBelowDeck() * angleFade;
    #if SNOW_PARTICLES_MODE == 1
    // 移行中は補完だけをいったん薄くし、別の速度の層が丸ごと入れ替わるのを隠す
    float transition = abs(2.0 * rainFraction(0.0) - 1.0);
    coverage *= precipitationChance * (snow ? smoothstep(0.0, 0.35, transition) : transition);
    #endif
    vec3 through = mix(vec3(1.0), glass.rgb, behindGlass / cover);
    if (snow) {
        float opacity = coverage * 0.85;
#if SNOW_PARTICLES_MODE == 1
        vec3 irradiance = sky * (snowSkyWeight(dir.y) * RCP_PI) + direct;
        return vec4(hdrToStore(irradiance * opacity * through), opacity * luminance(through));
#else
        return vec4(hdrToStore(sky * (1.6 * RCP_PI * opacity) * through), opacity * luminance(through));
#endif
    }
    float alpha = coverage * (1.0 - RAIN_TRANSPARENCY) * luminance(through);
    // 風上では露光中に同じ画素を長く占める。手持ち光まで増幅せず、空を映す分を補う
    float skyGain = mix(dir.y > 0.0 ? 2.8 : 1.9, ZENITH_WIND_SKY_GAIN, atWind * (1.0 - overhead));
    float glint = litCover / cover;
    skyGain = mix(skyGain * glint, 1.0, nightDown);
    vec3 color = srgbToLinear(ZENITH_SRGB) * (ambient * skyGain + direct * (glint * RAIN_LIGHT_STRENGTH))
        * rainParticleTransmission(dropPos, length(dropPos)) * coverage * through;
    return vec4(hdrToStore(color), alpha);
}
#endif

void main() {
#if defined RAIN_PARTICLE_LAYER && defined WORLD_OVERWORLD
    if (!rainLayerActive()) return;
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    #if RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS
    bool drawFar = rainAt(-RAIN_FAR_DISTANCE) > 0.0 && rainFar.count > 0u;
    if (drawFar) {
        if (gl_LocalInvocationIndex == 0u) prepareRainFarTile(gl_WorkGroupSize.xy);
        barrier();
    }
    #endif
    #if RAIN_PARTICLES_MODE == 1 && defined RAIN_ZENITH_DROPS
    // カメラが水平に近くても風上の消失点が画面に入る。水平層の用意はその周囲のタイルだけ
    vec2 tileUv = (vec2(gl_WorkGroupID.xy) + 0.5) * vec2(gl_WorkGroupSize.xy) / viewSize();
    vec3 tileRay = viewToPlayerDir(normalize(screenToView(vec3(tileUv, 0.5))));
    vec3 axis = normalize(vec3(-precipitationWind(), RAIN_FALL_SPEED).xzy);
    bool atWind = abs(dot(tileRay, axis)) > PRECIP_WIND_HANDOFF.x - PRECIP_TILE_MARGIN && abs(tileRay.y) > 0.20 - PRECIP_TILE_MARGIN;
    #if SNOW_PARTICLES_MODE == 1
    bool snow = rainFraction(0.0) < 0.5;
    bool available = precipitationChance >= 0.01;
    #else
    const bool snow = false;
    bool available = biome_precipitation == 1;
    #endif
    // 水平に近いときは画面の端にわずかに入る補完のためだけに六層を調べない
    bool drawZenith = (abs(tileRay.y) > PRECIP_HANDOFF.x - PRECIP_TILE_MARGIN || (!snow && atWind)) && rainStrength >= 0.01 && available;
    if (drawZenith) {
        if (gl_LocalInvocationIndex == 0u) prepareZenithGrids(sign(tileRay.y), axis, snow);
        barrier();
        #if SNOW_PARTICLES_MODE == 1
        if (snow && tileRay.y < 0.0) {
            prepareSnowFootCells(tileRay);
            barrier();
        }
        #endif
    }
    #endif
    if (any(greaterThanEqual(texel, ivec2(viewSize())))) return;
    vec4 layer = imageLoad(STORE_RAIN_LIT, texel);
    #if RAIN_PARTICLES_MODE == 1 && defined DOF
    vec4 rain = imageLoad(STORE_RAIN_FOCUS, texel);
    #endif
    #if RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS
    #ifdef DOF
    if (drawFar && rainFarTileCount > 0u) rain.rgb += rainFarRadiance(texel) * ((1.0 - layer.a) * (1.0 - rain.a));
    #else
    if (drawFar && rainFarTileCount > 0u) layer.rgb += rainFarRadiance(texel) * (1.0 - layer.a);
    #endif
    #endif
    #if RAIN_PARTICLES_MODE == 1 && defined RAIN_ZENITH_DROPS
    vec4 drops = drawZenith ? zenithRain(texel, snow) : vec4(0.0);
    #ifdef DOF
    if (!snow) rain = rain * (1.0 - drops.a) + drops;
    else
    #endif
        layer = layer * (1.0 - drops.a) + drops;
    #endif
    #if RAIN_PARTICLES_MODE == 1
    // 夜の暗い壁から明るい路面に背景が変わると、同じ筋でもトーンマップ後の明暗差が半分以下になる
    // 浅い俯角だけ中間調での圧縮を補い、発光面や真下の近い粒まで強めない
    float night = rainNight();
    if (night > 0.0 && rainAt(0.0) > 0.0) {
        vec2 uv = (vec2(texel) + 0.5) / viewSize();
        float down = -viewToPlayerDir(normalize(screenToView(vec3(uv, 0.5)))).y;
        float slope = smoothstep(-0.04, 0.03, down) * (1.0 - smoothstep(0.45, 0.70, down));
        if (slope > 0.0) {
            float background = luminance(hdrFromStore(texelFetch(colortex0, texel, 0).rgb)) * getExposure();
            float midtone = smoothstep(0.04, 0.12, background) * (1.0 - smoothstep(0.18, 0.65, background));
            const float RAIN_MIDTONE_GAIN = 2.5;
            float gain = mix(1.0, RAIN_MIDTONE_GAIN, night * slope * midtone);
            layer.rgb *= gain;
            #ifdef DOF
            // 輪郭の両側で一つの筋の明るさも変わらないよう、雨の層は背面の輝度に依存させない
            rain.rgb *= mix(1.0, RAIN_MIDTONE_GAIN, night * slope * smoothstep(0.0, 0.10, down));
            #endif
        }
    }
    #ifdef DOF
    imageStore(STORE_RAIN_FOCUS, texel, rain);
    #endif
    #endif
    imageStore(STORE_RAIN_RESOLVE, texel, layer);
#endif
}
