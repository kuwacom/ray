/*
 * composite1_a (compute): ボリューメトリックライト / 高さフォグのレイマーチ (VL_RES 分の 1 解像度)
 * 出力: 偶数フレームは colorimg12、奇数フレームは fogHistoryImg の左上領域 (もう一方が前フレームの履歴)
 *   空気中: rgb = 内散乱, a = 透過率 / 水中: rgb = 内散乱 (透過率はフォグの適用 (composite19) が距離から解析的に掛ける)
 * 時間蓄積: 前フレームを再投影し、ワークグループ内の 3x3 近傍 (共有メモリ) でクランプしてから混ぜる
 * sky モジュール (lib/sky)
 */
// このプログラムで書く image (lib/buffers/images.glsl。宣言は 8 個まで)
#define IMG_COLORIMG12
#define IMG_FOG_HISTORY
//@include "/lib/common/common.glsl"
//@include "/lib/common/front_depth.glsl"
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    //@include "/lib/common/glass_depth.glsl"
#endif
//@include "/lib/common/temporal.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/surface/surface.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/sky/volumetrics.glsl"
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
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    #include "/lib/common/color.glsl"
    #include "/lib/common/gbuffer.glsl"
    #include "/lib/common/glass_depth.glsl"
#endif
#include "/lib/common/temporal.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/sky/atmosphere.glsl"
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
#include "/lib/common/gbuffer.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/surface/waving.glsl"
#include "/lib/surface/surface.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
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
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
#include "/lib/sky/precipitation.glsl"
#include "/lib/sky/volumetrics.glsl"
// END GENERATED includes

#ifdef VL
layout(local_size_x = 8, local_size_y = 8) in;
#if VL_RES == 1
    const vec2 workGroupsRender = vec2(1.0, 1.0);
#elif VL_RES == 2
    const vec2 workGroupsRender = vec2(0.5, 0.5);
#else
    const vec2 workGroupsRender = vec2(0.25, 0.25);
#endif

// 新しいフレームの混合率 (約 5 フレームの蓄積)
const float VL_HISTORY_BLEND = 0.2;
const float VL_CLAMP_EXPAND = 0.35;
const vec4 VL_CLAMP_PAD = vec4(vec3(1e-6), 0.005);

shared vec4 sharedFog[8][8];
#if VL_RES > 1
/*
 * 低解像度は今フレームの値を 3x3 のテント (奥行きの近いテクセルだけ) で均してから履歴に入れる。フル解像度は後段の TAA が
 * 画素単位の粒を均すが、VL_RES 画素の塊の粒は TAA の 3x3 の箱に収まらず残った。ディザは低解像度の格子のブルーノイズなので隣と逆に振れる
 */
shared float sharedDist[8][8];
const float VL_DENOISE_DEPTH_SHARPNESS = 20.0;
#endif

/*
 * 前フレームの低解像度バッファを、領域の外を読まないように引く。双線形は動くたびに低解像度のテクセル単位のぼけを足し、
 * 歩くと光芒の影の縁がにじんだので Catmull-Rom で読む (タップが領域の外へ出る端の 1 テクセルは双線形)
 */
vec4 sampleFogHistory(vec2 prevLowPos) {
    vec2 maxPos = vec2(vlLowResSize()) - 1.0;
    bool inner = all(greaterThanEqual(prevLowPos, vec2(1.0))) && all(lessThan(prevLowPos, maxPos - 1.0));
    vec2 uv = (clamp(prevLowPos, vec2(0.0), maxPos) + 0.5) / viewSize();
    if (vlWritesColortex12()) return hdrFromStorePrev(inner ? sampleCatmullRom4Signed(fogHistorySampler, uv, viewSize()) : texture(fogHistorySampler, uv));
    return hdrFromStorePrev(inner ? sampleCatmullRom4Signed(colortex12, uv, viewSize()) : texture(colortex12, uv));
}

void main() {
    ivec2 lowTexel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 local = ivec2(gl_LocalInvocationID.xy);
    bool inRange = all(lessThan(lowTexel, vlLowResSize()));

    ivec2 texel = vlSampleTexel(lowTexel);
    float depth = texelFetch(depthtex0, texel, 0).r;
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    if (isEyeInWater == 0 && inRange) depth = glassBackgroundDepth(texel, depth);
#endif
    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    bool isSky = depth >= 1.0;
    bool hand = isFrontHandDepth(depth, texel);
    vec3 playerPos = screenToPlayer(vec3(uv, hand ? fixHandDepth(depth) : depth));
    vec3 dir = normalize(playerPos);
    // 空は描画距離までフォグを積む (描画距離端で地形が溶ける先と同じ量)
    float dist = isSky ? fogRenderDistance() : length(playerPos);
    // ブルーノイズは低解像度の格子で引く。フル解像度の画素 (VL_RES 置き) で引くと間引いた値は青くなく、近い粒がそろって塊のノイズになる
    vec4 noise = blueNoise(lowTexel);
    float dither = noise.g;

    vec4 raw = vec4(0.0, 0.0, 0.0, 1.0);
    if (inRange) {
        if (isEyeInWater == 1) raw = vec4(marchWaterFog(dir, dist, dither), 1.0);
        else if (isEyeInWater == 0) {
#ifdef VL_FAR
    #ifdef HAS_SUN_SHADOWS
            float farStart = min(dist, min(SHADOW_VL_RANGE, fogRenderDistance()));
    #else
            float farStart = min(dist, fogRenderDistance());
    #endif
            vec2 farVisibility = vlFarScreenVisibility(dir, farStart, dist, noise.b);
#else
            vec2 farVisibility = vec2(farSunHiddenShade(dir));
#endif
            // 空の画素の G バッファは 0 なので、空は 1 (開けている) として扱う
            // ガラスや水の向こうが空の画素も不透明の面が無く 0 のままなので、半透明を含まない深度でも空を見る
            bool opaqueSky = isSky || texelFetch(depthtex1, texel, 0).r >= 1.0;
            float surfaceSkyLm = opaqueSky ? 1.0 : unpack2x8(texelFetch(colortex2, texel, 0).a).y;
            raw = marchAirFog(dir, dist, dither, farVisibility, surfaceSkyLm, !isSky);
        }
#if defined REFLECTOR_FOG || defined REFLECTOR_WATER_FOG
        // 反射光の光芒: composite_b (reflector_fog.csh) がこのフレームの書き先の枠に置いた値を、時間蓄積の前に足す
        if (isEyeInWater <= 1) raw.rgb += hdrFromStore(vlWritesColortex12() ? imageLoad(colorimg12, lowTexel) : imageLoad(fogHistoryImg, lowTexel)).rgb;
#endif
    }

    sharedFog[local.y][local.x] = raw;
#if VL_RES > 1
    sharedDist[local.y][local.x] = inRange ? dist : -1.0;
#endif
    barrier();
    if (!inRange) return;

    vec4 lo = raw, hi = raw;
    vec4 current = raw;
#if VL_RES > 1
    current *= 4.0;
    float currentWeight = 4.0;
#endif
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            ivec2 n = clamp(local + ivec2(x, y), ivec2(0), ivec2(7));
            vec4 s = sharedFog[n.y][n.x];
            lo = min(lo, s);
            hi = max(hi, s);
#if VL_RES > 1
            // ワークグループの外は共有メモリに無いので使わない (端で中央の値を重ねて数えない)
            float nDist = sharedDist[n.y][n.x];
            if ((x != 0 || y != 0) && n == local + ivec2(x, y) && nDist >= 0.0) {
                float w = float((2 - abs(x)) * (2 - abs(y))) * exp(-abs(nDist - dist) / max(dist, 0.1) * VL_DENOISE_DEPTH_SHARPNESS);
                current += s * w;
                currentWeight += w;
            }
#endif
        }
    }
#if VL_RES > 1
    current /= currentWeight;
#endif

    vec2 prevUv;
    if (hand) {
        prevUv = uv;
    } else if (isSky) {
        vec3 prevView = mat3(gbufferPreviousModelView) * dir;
        prevUv = prevView.z < 0.0 ? projectAndDivide(gbufferPreviousProjection, prevView).xy * 0.5 + 0.5 : vec2(-1.0);
    } else {
        prevUv = playerToPreviousScreen(playerPos).xy;
    }
    bool valid = reprojectionInside(prevUv) && screenHistoryValid() && frameData.skyParams[1].y > 1.5;

    vec4 result = current;
    if (valid) {
        // 低解像度テクセル q はフル解像度の画素 q * VL_RES + VL_RES / 2 の値なので、その逆で戻す (静止で q -> q)。
        // 画素の大きさで割るだけだと VL_RES 2 で斜めに 1/4 テクセルずれ、混ぜるたびに霧の模様が斜めへ流れてぼけた
        vec2 prevLowPos = (prevUv * viewSize() - 0.5 - float(VL_RES / 2)) / float(VL_RES);
        vec4 history = sampleFogHistory(prevLowPos);
        vec4 pad = neighborBoxMargin(lo, hi, VL_CLAMP_EXPAND, VL_CLAMP_PAD);
        history = clamp(history, lo - pad, hi + pad);
        result = mix(history, current, VL_HISTORY_BLEND);
    }

    // 水中には空中遠近の引き算がないので、履歴の補間で負になった散乱を残さない
    if (isEyeInWater == 1) result.rgb = max(result.rgb, 0.0);
    result.a = saturate(result.a);
    result = hdrToStore(result);
    if (vlWritesColortex12()) imageStore(colorimg12, lowTexel, result);
    else imageStore(fogHistoryImg, lowTexel, result);
}
#else
// VL を使わない場合も composite1_b の手前の接尾辞を欠かさない
layout(local_size_x = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);
void main() {}
#endif
