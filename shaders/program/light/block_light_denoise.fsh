/*
 * deferred2: ブロックライト直接光のアップサンプル + 時空間デノイズ
 * 入力: blockLightRawImg / blockLightAuxImg (deferred1), colortex7 (履歴)  出力: colortex6 (今フレーム), colortex7 (履歴)
 *
 * 比の推定 (lib/light/light_select.glsl の説明参照):
 *   可視率 R = Σw S / Σw U を低解像度の近傍から深度・法線のエッジ停止付きで集め (空間)、
 *   再投影した前フレームの R と分散クリップ付きで混ぜる (時間)。
 *   最後にフル解像度・テクスチャ法線で求めた影なし照度に R を掛けて colortex6 に書く
 * colortex7: rgb = 可視率 R, a = 視線方向の距離 (再投影時の遮蔽判定用)
 * LIGHT_DENOISE: 0 = 最寄りの 1 サンプルのみ, 1 = 2x2 + 時間, 2 = 4x4 + 時間
 * light モジュール (lib/light)
 */
//@include "/lib/common/common.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/joint_bilateral.glsl"
//@include "/lib/common/temporal.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/post/post.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/light/water_lamp.glsl"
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
#include "/lib/common/color.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/temporal.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/common/frame_offset.glsl"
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
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/post/velocity.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/post/tonemap.glsl"
#include "/lib/post/post.glsl"
#include "/lib/buffers/slots.glsl"
// END GENERATED includes

in vec2 texcoord;

/* RENDERTARGETS: 6,7 */
layout(location = 0) out vec4 outBlockLight;
layout(location = 1) out vec4 outHistory;

#if LIGHT_DENOISE >= 2
    const int TAP_MIN = -1;
    const int TAP_MAX = 2;
    const float SPATIAL_SIGMA = 1.0;
    const float TEMPORAL_ALPHA = 0.1;
#else
    const int TAP_MIN = 0;
    const int TAP_MAX = 1;
    const float SPATIAL_SIGMA = 0.7;
    const float TEMPORAL_ALPHA = 0.15;
#endif
// 深度の許容 (視線距離に対する比 + 固定分)、法線の鋭さ
const float DEPTH_TOLERANCE_REL = 0.03;
const float DEPTH_TOLERANCE_ABS = 0.05;
const float NORMAL_POWER = 16.0;
// 履歴の分散クリップの幅 (標準偏差の倍数) と最低限の幅
const float CLIP_GAMMA = 1.5;
const float CLIP_MIN_WIDTH = 0.05;
// エンティティは自分の速度を持たず、再投影した履歴が体の別の場所の値になる。履歴を弱く、狭く混ぜる
const float ENTITY_TEMPORAL_ALPHA = 0.35;
const float ENTITY_CLIP_GAMMA = 1.0;
// 履歴の深度の許容 (再投影の遮蔽判定)
const float HISTORY_DEPTH_REL = 0.05;
const float HISTORY_DEPTH_ABS = 0.1;
const float SAFE_RATIO_BIAS = 0.02;      // safeRatio の下地の強さ (輝度に対する比)
const float WEIGHT_MIN = 1e-4;
const float HISTORY_MIN_WEIGHT = 0.05;
#ifdef WATER_LAMP_REFRACTION
// 受け面へ向きを立てる光は比が 1 を超える。影の比と同じ履歴で扱うが増幅は上限を決める
const float BLOCK_LIGHT_MAX_RATIO = WATER_LAMP_MAX_GAIN;
#elif defined WATER_RECEIVE_LAMPS
// 直進光を残す場合も、影の可視率 1 で切ると波の集光が減光だけになってしまう
const float BLOCK_LIGHT_MAX_RATIO = 1.0 + WATER_LAMP_FOCUS_STRENGTH;
#else
const float BLOCK_LIGHT_MAX_RATIO = 1.0;
#endif
#ifdef GI_HIT_DIRECT_REUSE
// colortex6.a の比を求める下限の明るさと、比の上限 (fp16 で溢れないように。暗い所でテクスチャ法線が光源の裏を向いた画素だけが大きくなる)
const float GI_REUSE_LUM_MIN = 1e-5 * PHYSICAL_BLOCKLIGHT;
const float GI_REUSE_RATIO_MAX = 64.0;
#endif

// 比の安定化: 輝度の比を下地にして、ある色成分の U がほぼ 0 でも発散しない
vec3 safeRatio(vec3 s, vec3 u) {
    float lu = luminance(u);
    float lr = luminance(s) / max(lu, 1e-8);
    float k = SAFE_RATIO_BIAS * lu + 1e-7;
    return clamp((s + k * lr) / (u + k), 0.0, BLOCK_LIGHT_MAX_RATIO);
}

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
    float depth = texelFetch(depthtex0, texel, 0).r;
    if (depth >= 1.0) {
        outBlockLight = vec4(0.0);
        outHistory = vec4(1.0, 1.0, 1.0, 0.0);
        return;
    }
    float hd = fixHandDepth(depth);
    vec3 viewPos = screenToView(vec3(texcoord, hd));
    vec3 playerPos = viewToPlayer(viewPos);
    float viewDist = -viewPos.z;
    vec4 c2 = texelFetch(colortex2, texel, 0);
    vec3 normal = octDecode(c2.rg);
    vec3 geoNormal = octDecode(unpack2x8(c2.b));

    vec3 voxelPos = playerToVoxel(playerPos + geoNormal * TRACE_NORMAL_OFFSET);
#if DEBUG_VIEW == 14
    // 着色点のビンの埋まり方 (登録しようとした数 / 容量)。緑 -> 黄 = 空き -> いっぱい、赤 = 溢れ (明るいほど多く溢れた)。窓の外のビンは青を足す
    vec3 heat = vec3(0.0);
    if (isInLightVolume(voxelPos)) {
        int bin = lightBinIndex(ivec3(voxelPos));
        float fill = float(lightBinRawCount(bin)) / float(LIGHT_BIN_CAPACITY);
        heat = fill <= 1.0 ? mix(vec3(0.0, 0.5, 0.0), vec3(0.8, 0.8, 0.0), fill) : vec3(min(0.4 + 0.3 * log2(fill), 1.0), 0.0, 0.0);
        if (!isInVoxelVolume(voxelPos)) heat.b += 0.35;
    }
    outBlockLight = vec4(heat, 1.0);
    outHistory = vec4(1.0, 1.0, 1.0, viewDist);
    return;
#endif
    // ブロック全体が光る光源の面からの近距離の照度は、根元の分を影を掛けずに足し (lightBoxTerms)、
    // 離れた所の広がりの分は光源の影を掛ける full に入れる (同じ形態係数なので 1 回で求める)
    vec3 boxSpread;
#ifdef GI_HIT_DIRECT_REUSE
    vec3 box, giFar;
    int material = readMaterialId(texel);
    vec3 full = sumBinLightsDeferred(voxelPos, normal, geoNormal, isUpNormalPlant(material, geoNormal), box, boxSpread, giFar) + boxSpread;
#else
    vec3 box = sumBinBoxIrradiance(voxelPos, geoNormal, true, boxSpread);
    int material = readMaterialId(texel);
    vec3 full = sumBinLightsUnshadowed(voxelPos, normal, geoNormal, true, false, isUpNormalPlant(material, geoNormal)) + boxSpread;
#endif
    if (maxOf(full) <= 0.0) {
#ifdef GI_HIT_DIRECT_REUSE
        outBlockLight = vec4(box, 0.0);
#else
        outBlockLight = vec4(box, 1.0);
#endif
        outHistory = vec4(1.0, 1.0, 1.0, viewDist);
        return;
    }

    // 空間: 低解像度サンプルの深度・法線付き重み付き和
    ivec2 offset = lightTraceFrameOffset(frameCounter);
    ivec2 lowSize = lightTraceLowResSize();
    vec2 lp = vec2(texel - offset) / float(LIGHT_TRACE_RES);
    vec3 ratio;
    vec3 mean = vec3(1.0);
    vec3 sigma = vec3(0.0);

#if LIGHT_DENOISE == 0
    {
        ivec2 l = lightTraceNearestLow(texel, frameCounter);
        ratio = safeRatio(texelFetch(TEX_BLOCKLIGHT_RAW, l, 0).rgb, texelFetch(TEX_BLOCKLIGHT_AUX, l, 0).rgb);
    }
#else
    ivec2 l0 = ivec2(floor(lp));
    vec3 sumS = vec3(0.0), sumU = vec3(0.0);
    vec3 m1 = vec3(0.0), m2 = vec3(0.0);
    float wStat = 0.0;
    vec3 nearestRatio = vec3(1.0);
    float nearestD = 1e9;
    float depthTol = viewDist * DEPTH_TOLERANCE_REL + DEPTH_TOLERANCE_ABS;
    for (int y = TAP_MIN; y <= TAP_MAX; y++)
    for (int x = TAP_MIN; x <= TAP_MAX; x++) {
        ivec2 l = l0 + ivec2(x, y);
        if (any(lessThan(l, ivec2(0))) || any(greaterThanEqual(l, lowSize))) continue;
        vec4 raw = texelFetch(TEX_BLOCKLIGHT_RAW, l, 0);
        if (raw.a < 0.0) continue;
        vec3 u = texelFetch(TEX_BLOCKLIGHT_AUX, l, 0).rgb;
        ivec2 src = lightTraceSourceTexel(l, frameCounter);
        vec3 n = octDecode(unpack2x8(texelFetch(colortex2, src, 0).b));
        vec2 d = vec2(l) - lp;
        float d2 = dot(d, d);
        float w = exp(-d2 / (2.0 * SPATIAL_SIGMA * SPATIAL_SIGMA));
        w *= bilateralDepthWeight(raw.a, viewDist, depthTol);
        w *= bilateralNormalWeight(n, geoNormal, NORMAL_POWER);
        vec3 r = safeRatio(raw.rgb, u);
        if (d2 < nearestD) { nearestD = d2; nearestRatio = r; }
        if (w < WEIGHT_MIN) continue;
        sumS += raw.rgb * w;
        sumU += u * w;
        if (luminance(u) > 0.0) {
            m1 += r * w;
            m2 += r * r * w;
            wStat += w;
        }
    }
    ratio = luminance(sumU) > 0.0 ? safeRatio(sumS, sumU) : nearestRatio;
    if (wStat > WEIGHT_MIN) {
        mean = m1 / wStat;
        sigma = momentSigma(m2, mean, wStat);
    } else {
        mean = ratio;
    }

    // 時間: 再投影 + 遮蔽判定 + 分散クリップ
    vec2 prevUv = getPreviousUv(texcoord, hd);
    if (reprojectionInside(prevUv) && screenHistoryValid()) {
        // 動くもの (速度ベクトルあり) は距離がほぼ変わらないとみなし、静止物は前フレームのカメラで距離を求める
        float expected = viewDist;
        if (texture(colortex15, texcoord).a < 0.5) {
            vec3 prevPlayer = playerPos + (cameraPosition - previousCameraPosition);
            expected = -(gbufferPreviousModelView * vec4(prevPlayer, 1.0)).z;
        }
        float tol = expected * HISTORY_DEPTH_REL + HISTORY_DEPTH_ABS;
        vec2 pp = prevUv * viewSize() - 0.5;
        ivec2 p0 = ivec2(floor(pp));
        vec2 f = pp - vec2(p0);
        vec3 hist = vec3(0.0);
        float hw = 0.0;
        for (int i = 0; i < 4; i++) {
            ivec2 o = ivec2(i & 1, i >> 1);
            ivec2 p = clamp(p0 + o, ivec2(0), ivec2(viewSize()) - 1);
            vec4 h = texelFetch(colortex7, p, 0);
            vec2 bw = mix(1.0 - f, f, vec2(o));
            float w = bw.x * bw.y * (abs(h.a - expected) < tol ? 1.0 : 0.0);
            hist += h.rgb * w;
            hw += w;
        }
        if (hw > HISTORY_MIN_WEIGHT) {
            hist /= hw;
            bool entity = isMovingEntityMaterial(material);
            vec3 width = max(sigma * (entity ? ENTITY_CLIP_GAMMA : CLIP_GAMMA), vec3(CLIP_MIN_WIDTH));
            hist = clamp(hist, mean - width, mean + width);
            ratio = mix(hist, ratio, entity ? ENTITY_TEMPORAL_ALPHA : TEMPORAL_ALPHA);
        }
    }
#endif

    ratio = clamp(ratio, 0.0, BLOCK_LIGHT_MAX_RATIO);
#ifdef GI_HIT_DIRECT_REUSE
    // a: 画面に映る GI の当たりが rgb に掛ける比 (lib/surface/lighting.glsl の secondaryHitBlockLight)。色は rgb のまま、明るさだけを合わせる
    vec3 direct = full * ratio + box;
    float lum = luminance(direct);
    outBlockLight = vec4(direct, lum > GI_REUSE_LUM_MIN ? min(luminance(giFar * ratio) / lum, GI_REUSE_RATIO_MAX) : 0.0);
#else
    outBlockLight = vec4(full * ratio + box, 1.0);
#endif
    outHistory = vec4(ditherHalfStore(vec4(ratio, 0.0), blueNoise(texel).w).rgb, viewDist);
}
