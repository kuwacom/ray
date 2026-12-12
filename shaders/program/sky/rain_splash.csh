/*
 * composite3: 雨の跳ね (RAIN_SPLASH)
 * 雨の層に、近くの雨の当たる上向きの面 (地面と水面) の短い飛沫を描き足す
 * 濡れ・水たまり・波紋 (gbuffers と水面) とは別の経路で、面の判定に使うのは G バッファと半透明のデータだけ
 * 面の上の世界のセル (1/3 ブロック) と時間の区切りから種を決め、数粒の放物線の滴を視線との距離で描く
 */
#define IMG_COLORIMG13
//@include "/lib/sky/rain_layer.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/sky/celestial.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/sky/precipitation_light.glsl"
//@include "/lib/sky/precipitation_roof.glsl"
//@include "/lib/sky/sh.glsl"
//@include "/lib/sky/sky_color.glsl"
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
#include "/lib/common/dimension.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/sky/rain_layer.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/post/telescope.glsl"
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
// END GENERATED includes

layout(local_size_x = RAIN_LAYER_TILE, local_size_y = RAIN_LAYER_TILE) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

#if defined RAIN_SPLASH && defined WORLD_OVERWORLD
const float SPLASH_RANGE = 12.0;          // 描く距離 (m)。この先の滴は画素より小さい
const float SPLASH_CELLS = 3.0;           // 1 ブロックあたりの種のセル
const float SPLASH_PERIOD = 0.3;          // セルごとの発生の区切り (秒)。寿命より長くして重ならないようにする
const float SPLASH_LIFE = 0.2;            // 跳ねの寿命 (秒)
const float SPLASH_RATE = 0.8;            // 雨量 1・強さ 1 で区切りに跳ねる確率
const int SPLASH_DROPS = 6;
const float SPLASH_GRAVITY = 9.8;
const float SPLASH_DROP_RADIUS = 0.007 * RAIN_SPLASH_SIZE; // 跳ねた滴の半径 (m)。細かい飛沫の霧を含めた見かけの大きさ
const float SPLASH_TRAIL_TIME = 0.08;    // 滴の跡を描く時間 (秒)
const float SPLASH_MID_HEIGHT = 0.03;     // 視線を面の上のこの高さで切って近くのセルを選ぶ
// 滴の横と上向きの初速 (m/s) の下限と幅
const vec2 SPLASH_OUT_SPEED = vec2(0.4, 0.5);
const vec2 SPLASH_UP_SPEED = vec2(0.7, 0.6);
// 滴が中心から届く横の距離と高さ (m)。初速の上限で寿命まで飛んだ距離と放物線の頂点に、滴の大きさの余裕を足す
const float SPLASH_REACH = (SPLASH_OUT_SPEED.x + SPLASH_OUT_SPEED.y) * SPLASH_LIFE + 0.02;
const float SPLASH_TOP = (SPLASH_UP_SPEED.x + SPLASH_UP_SPEED.y) * (SPLASH_UP_SPEED.x + SPLASH_UP_SPEED.y) / (2.0 * SPLASH_GRAVITY) + 0.02;
/*
 * 滴は後ろの面を屈折して映すので面をほとんど暗くしない。天体・光源の散乱は不透明度とは別に足す
 * 空の向きの無い光は控えめ (SPLASH_SKY、雨筋と同じ考え)
 */
// 散乱に、細かい滴の縁が光源と空を映す照り返しの分を足した倍率
const float SPLASH_STRENGTH = 1.5;
const float SPLASH_SKY = 0.12;
const vec3 SPLASH_SRGB = vec3(0.9, 0.93, 1.0);

vec3 splashDropAt(vec3 center, vec3 velocity, float age) {
    return center + velocity * age - vec3(0.0, 0.5 * SPLASH_GRAVITY * age * age, 0.0);
}

void main() {
    float belowDeck = cloudRainBelowDeck();
    if (rainStrength < 0.01 || rainAt(-SPLASH_RANGE) <= 0.0 || isEyeInWater != 0 || belowDeck <= 0.0) return;
    ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(texel, ivec2(viewSize())))) return;
    float d0 = texelFetch(depthtex0, texel, 0).r;
    if (d0 >= 1.0 || isHandDepth(d0)) return;
    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    vec3 surface = screenToPlayer(vec3(uv, d0));
    float dist = length(surface);
    if (dist > SPLASH_RANGE) return;
    vec3 dir = surface / dist;
    // 面とほぼ平行な視線は面の上の区間が長くなり、近くのセルだけでは拾えないので薄くして消す
    float grazing = smoothstep(0.12, 0.3, -dir.y);
    if (grazing <= 0.0) return;

    vec3 normal;
    vec2 lm;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    if (d0 < d1) {
        int material;
        decodeTranslucentData(texelFetch(colortex5, texel, 0), normal, lm, material);
        if (material != MAT_WATER) return;
    } else {
        vec4 c2 = texelFetch(colortex2, texel, 0);
        normal = octDecode(unpack2x8(c2.b));
        lm = unpack2x8(c2.a);
    }
    if (normal.y < 0.9 || lm.y < 0.75) return;

    float t = frameTimeCounter;
    // 多い設定では確率を飽和させず、次の着水までの間隔も短くする
    const float period = max(SPLASH_LIFE, SPLASH_PERIOD / max(RAIN_SPLASH_STRENGTH, 1.0));
    float rate = SPLASH_RATE * RAIN_SPLASH_STRENGTH * rainStrength * (period / SPLASH_PERIOD);
    vec3 camFract = getCameraFract();
    ivec2 camCell = getCameraBlock().xz * int(SPLASH_CELLS);
    vec3 mid = dir * (dist - SPLASH_MID_HEIGHT / -dir.y);
    vec2 g = (mid.xz + camFract.xz) * SPLASH_CELLS;
    ivec2 base = ivec2(floor(g - 0.5));
    float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
    // 滴の届く高さまでの視線の区間 (水平の線分)。これから SPLASH_REACH より離れたセルの滴は視線に掛からない
    vec2 rayLow = surface.xz;
    vec2 rayHigh = surface.xz - dir.xz * (SPLASH_TOP / -dir.y);
    vec2 ray = rayHigh - rayLow;
    float invRay2 = 1.0 / max(dot(ray, ray), 1e-8);
    float pixelReach = max(SPLASH_DROP_RADIUS, 0.6 * (dist + 0.01) * pixelAngle) / -dir.y;
    float cover = 0.0;
    vec3 dropSum = vec3(0.0);
    for (int n = 0; n < 4; n++) {
        ivec2 cell = base + ivec2(n & 1, n >> 1);
        uvec2 key = uvec2(cell + camCell + 32768);
        uint seed = pcgHash(key.x * 73856093u ^ key.y * 19349663u);
        float cycle = t / period + float(seed) / UINT32_MAX_F;
        float age = fract(cycle) * period;
        if (age >= SPLASH_LIFE) continue;
        uint h = pcgHash(seed ^ (uint(int(floor(cycle))) * 2654435761u));
        float pick = float(h & 0xffffu) / 65535.0;
        if (pick >= 2.0 * rate) continue;
        vec2 jitter = vec2(float((h >> 16u) & 0xffu), float(h >> 24u)) / 255.0;
        vec3 center = vec3((vec2(cell) + 0.2 + 0.6 * jitter) / SPLASH_CELLS - camFract.xz, surface.y).xzy;
        vec2 toCenter = center.xz - rayLow;
        vec2 miss = toCenter - ray * saturate(dot(toCenter, ray) * invRay2);
        // 生まれたばかりの飛沫は外周まで届かないので、その時点の到達距離で軌道の評価を省く
        float reach = min(SPLASH_REACH, (SPLASH_OUT_SPEED.x + SPLASH_OUT_SPEED.y) * age + pixelReach);
        if (dot(miss, miss) > sqr(reach)) continue;
        float chance = rate;
        #ifdef RAIN_BANDS
        // 帯を age 秒分だけ戻し、飛沫全体で着水した瞬間の同じ種を採否に使う
        vec3 impact = center + cameraPosition;
        impact.xz += PRECIP_WIND_DIR * (RAIN_BANDS_SPEED * age);
        chance *= clamp(rainBandDensity(impact, 0.0), RAIN_BAND_MIN_DENSITY, RAIN_BAND_MAX_DENSITY);
        #endif
        if (pick >= chance) continue;
        float fade = 1.0 - age / SPLASH_LIFE;
        float splashCover = 0.0;
        vec3 splashSum = vec3(0.0);
        for (int i = 0; i < SPLASH_DROPS; i++) {
            uint hr = pcgHash(h + uint(i) * 0x9e3779b9u);
            vec3 r = vec3(uvec3(hr, hr >> 10u, hr >> 20u) & 0x3ffu) / 1023.0;
            float angle = TAU * (float(i) + r.x) / float(SPLASH_DROPS);
            float vr = SPLASH_OUT_SPEED.x + SPLASH_OUT_SPEED.y * r.y;
            float vy = SPLASH_UP_SPEED.x + SPLASH_UP_SPEED.y * r.z;
            vec3 velocity = vec3(cos(angle) * vr, vy, sin(angle) * vr);
            vec3 q0 = splashDropAt(center, velocity, age);
            if (q0.y < center.y) continue;
            // 跡の始めの位置 (雨粒と同じく、目の時間の積分で滴は短い線に見える)
            vec3 q1 = splashDropAt(center, velocity, max(age - SPLASH_TRAIL_TIME, 0.0));
            float along = dot(q0, dir);
            // 面より奥の滴 (段差や壁の向こう) は描かない
            if (along > dist + 0.01) continue;
            // 視線と直角な面に写した跡の線分と視線の距離
            vec3 a = q0 - dir * along;
            vec3 b = q1 - dir * dot(q1, dir);
            vec3 ab = b - a;
            float off = length(a + ab * saturate(-dot(a, ab) / max(dot(ab, ab), 1e-8)));
            float re = max(SPLASH_DROP_RADIUS, 0.6 * along * pixelAngle);
            float weight = sqr(SPLASH_DROP_RADIUS / re) * saturate(1.0 - sqr(off / re)) * fade;
            splashCover += weight;
            splashSum += q0 * weight;
        }
        // 画素に掛かった飛沫だけ、着水点から風上へたどる
        if (splashCover > 0.0 && !rainPathBlocked(center + vec3(0.0, 0.01, 0.0))) {
            cover += splashCover;
            dropSum += splashSum;
        }
    }
    float coverage = saturate(cover) * grazing * belowDeck * rainAt(surface.y);
    if (coverage < 1.0 / 255.0) return;
    float alpha = coverage * (1.0 - RAIN_TRANSPARENCY);
    vec3 dropPos = dropSum / cover;

    vec3 V = dir;
    LightSample celestial = getCelestialLight();
    float skyLight = sqr(lm.y);
    // 滴は雨粒と同じ水の球なので、光源を背にした跳ねが明るく光る
    vec3 ambient = getSkyIrradiance(vec3(0.0, 1.0, 0.0)) * skyLight;
    vec3 directional = rainLampRadiance(dropPos, V)
                     + celestial.irradiance * (rainDropPhase(dot(V, celestial.direction)) * getCloudShadow(dropPos) * skyLight);
    #if defined HAND_LIGHT && RAIN_PARTICLES_MODE == 1
    directional += 0.5 * rainHandRadiance(dropPos, V);
    #endif
    vec3 color = srgbToLinear(SPLASH_SRGB) * (ambient * (RCP_PI * SPLASH_SKY) + directional * (SPLASH_STRENGTH * RAIN_LIGHT_STRENGTH)) * coverage;

    // 跳ねは数フレームで消えるので、雨粒と同じ層で TAA の履歴から外す
    color *= rainParticleTransmission(dropPos, length(dropPos));
    vec4 layer = imageLoad(STORE_RAIN_LIT, texel);
    imageStore(STORE_RAIN_LIT, texel, layer * (1.0 - alpha) + vec4(hdrToStore(color), alpha));
}
#else
void main() {}
#endif
