/*
 * composite (compute): 反射 (SSR・ボクセル補完・ボクセルのみ) を reflectionImg に書く
 * 対象は不透明の鏡面 (G バッファ) と水・ガラスの表面 (colortex5)
 * surface モジュール (lib/surface)
 *
 * 1. 反射方向: 鏡面に近い面は完全反射、それ以外は GGX の可視法線サンプリング (REFLECTIONS>=2)
 * 2. スクリーンスペースのレイマーチ (lib/surface/screen_trace.glsl) で deferred30 の結果 (colortex0) を拾う
 * 3. SSR の外れを補う方式かボクセルのみならボクセルのレイ (light モジュールの traceVoxelRay)、最後は空 (horizon 減衰 + スカイライト)
 * 4. ラフ反射は前フレームの面へ再投影して時間蓄積 (反射面の距離で無効な履歴を捨てる)
 * レイアウトは lib/surface/reflection.glsl
 */
// このプログラムで書く image (lib/buffers/images.glsl。宣言は 8 個まで)
#define IMG_REFLECTION
#define TRACE_EMISSIVE_REFLECTION
// 背景は描かず空の LUT と画面色を読む。円盤などの未使用の関数が Iris の印字後にも残ると、最適化の余裕を削る
#define SKY_SKIP_BACKGROUND
// 画面外のボクセルの当たりの模様 (lib/surface/water_voxel_face.glsl、REFLECTION_VOXEL_TEXTURE)
#define REFLECTION_VOXEL_FACE_READ
// ボクセル補完では空気の小区画まで探さない。反射の本文に水中の光源形状の探索を展開すると NVIDIA の打ち切りを越える
#define WATER_LAMP_REFLECTION_HIT_LITE
//@include "/lib/common/common.glsl"
//@include "/lib/common/temporal.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/surface/surface.glsl"
//@include "/lib/surface/material.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/post/post.glsl"
//@include "/lib/surface/screen_trace.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/surface/reflection.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/surface/water_underside.glsl"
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
#include "/lib/common/temporal.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/common/transforms.glsl"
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
#include "/lib/sky/sh.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/sky/sky.glsl"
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
#include "/lib/common/jitter.glsl"
#include "/lib/post/velocity.glsl"
#include "/lib/post/tonemap.glsl"
#include "/lib/post/post.glsl"
#include "/lib/surface/screen_trace.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/common/front_depth.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/surface/reflection.glsl"
#include "/lib/surface/water_underside.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

// SSR の当たりの判定と定数 (SSR_MAX_DISTANCE など) は composite2 の鏡面のフル解像度の SSR と共有するため lib/surface/reflection.glsl に置く
const float VOXEL_REFLECTION_DISTANCE = 64.0;
/*
 * 体積の端まで辿る鏡面の反射の向きの上向きの sin の上限。64 ブロック先で反射面より 32 ブロック以上高い物だけを映す急な向きは、
 * 湖の向こうの山の映り込みにほとんど出ないので 64 で止める (下を向くと画面の大半の水面がこの向き)
 */
const float VOXEL_FAR_MAX_SLOPE = 0.5;

// 反射の向きの消失点が画面の内側 (SSR を端で薄める幅より内) にあるか
bool reflectDirOnScreen(vec3 R) {
    vec4 c = gbufferProjection * vec4(playerToViewDir(R), 0.0);
    // 端の重みが 1 になる範囲だけを調べるので、透視除算の前の座標で比較できる
    const float FULL_SCREEN_WEIGHT = 1.0 - 2.0 / SSR_EDGE_FADE_SCALE;
    return c.w > 0.0 && all(lessThanEqual(abs(c.xy), vec2(c.w * FULL_SCREEN_WEIGHT)));
}
const float REFLECTION_ALPHA_MIN = 0.12;     // 最も粗い面の時間蓄積の新しい値の割合
/*
 * 映り込みを散らした水面の時間蓄積の新しい値の割合。散らしは粗さが小さくても空と物の境で明暗の差が大きく、粗さに応じた割合
 * (0.3-0.4) では半分の解像度の砂目が残った
 */
const float WATER_REFLECTION_ALPHA = 0.12;
// 反射の向きの広がり (ラジアン) と GGX の α の比。反射の向きは法線の傾きの 2 倍振れる
const float REFLECT_FACE_SPREAD_PER_ALPHA = 2.0;
#if REFLECTIONS == 1 || RAY_BLOCK_REFLECTIONS == 1
    const float SSR_ROUGHNESS_LIMIT = 0.3;   // SSR のみの設定では粗い面は空のフォールバックで済ませる
#else
    const float SSR_ROUGHNESS_LIMIT = SSR_MAX_ROUGHNESS;
#endif

void main() {
    ivec2 low = ivec2(gl_GlobalInvocationID.xy);
    ivec2 lowSize = reflectionLowResSize();
    if (any(greaterThanEqual(low, lowSize))) return;
    ivec2 region = reflectionRegion(frameCounter);
    ivec2 prevRegion = ivec2(lowSize.x - region.x, 0);
    ivec2 texel = low * 2 + lowResOffset(frameCounter);

    ReflectSurface s = getReflectSurface(texel);
#if RAY_BLOCK_REFLECTIONS != REFLECTIONS
    int reflectionMode = s.translucent && s.materialId == MAT_WATER ? REFLECTIONS : RAY_BLOCK_REFLECTIONS;
    if (reflectionMode == 0) s.valid = false;
#endif
    if (!s.valid) {
        imageStore(reflectionImg, low + region, vec4(0.0));
        return;
    }
    vec3 playerPos = viewToPlayer(s.viewPos);
    float dist = length(playerPos);
    vec3 V = -playerPos / max(dist, 1e-4);
    vec3 N;
    vec3 Ng;
    if (s.translucent) {
        // 水の波の法線はかすめ角で視線の裏を向くので、表裏は面の向きで決める (composite2 と揃える。ガラスなどの法線は幾何法線)
        vec3 faceRef = s.normal;
        if (s.materialId == MAT_WATER) {
            faceRef = abs(s.normal.y) >= 0.5 ? vec3(0.0, sign(s.normal.y), 0.0)
                : abs(s.normal.x) > abs(s.normal.z) ? vec3(sign(s.normal.x), 0.0, 0.0) : vec3(0.0, 0.0, sign(s.normal.z));
        }
        N = dot(faceRef, V) < 0.0 ? -s.normal : s.normal;
        Ng = N;
    } else {
        // 不透明面で裏を向くのはテクスチャ法線だけ。反転すると反射が面の中へ向かい自分自身を映すので、視線側へ倒す
        Ng = dot(s.geoNormal, V) < 0.0 ? -s.geoNormal : s.geoNormal;
        N = frontFacingNormal(s.normal, V, REFLECT_MIN_NOV);
    }
    bool underside = s.translucent && s.materialId == MAT_WATER && isEyeInWater == 1;
    vec4 noise = blueNoise(texel);

    if (s.translucent && s.materialId == MAT_WATER && !underside) N = waterReflectNormal(N, V);
    vec3 R = reflect(-V, N);
    // 波の斜面で下向きに反射した光は隣の波に当たって上へ返る。画面の深度 (depthtex1) は水底なので、そのまま辿ると
    // 水面の下の水底を映して茶色の斑になる。平均水面でもう一度反射させて上向きにする
    // 空へ抜けた時に引く方向。水面は画素より細かい波の粗さの分だけ高い空を映す (composite2 と揃える。SSR は R のまま)
    vec3 skyDir = R;
    // 折り返すのは上向きの水面だけ (側面で折り返すと、少し上から見た滝が足元の地面ではなく空を映して白っぽく光った)
    bool waterSurface = s.translucent && s.materialId == MAT_WATER && abs(N.y) >= 0.5;
    bool waterTop = waterSurface && !underside;
    /*
     * 上から見た上向きの水面は、画素より細かい波の傾きの分だけ映り込みの向きを散らす (粗い面と同じ VNDF の 1 本と時間の蓄積)
     * 散らした水面は空へ抜けた分もここで空の画素を引いて蓄積する (合成で画素ごとに引き直すと散らした向きが平均されない)
     */
    float waterSlopeVar = 0.0;
    if (waterTop && N.y > 0.5) {
        waterSlopeVar = waterLod(waterSeaState(s.skyLm), dist, abs(V.y)).unresolved.x;
        s.perceptualRoughness = waterReflectRoughness(waterSlopeVar);
    }
    bool waterRough = waterTop && s.perceptualRoughness >= MIRROR_ROUGHNESS;
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
#if RAY_BLOCK_REFLECTIONS != REFLECTIONS
    if (reflectionMode >= 2 && s.perceptualRoughness >= MIRROR_ROUGHNESS) {
#else
    if (s.perceptualRoughness >= MIRROR_ROUGHNESS) {
#endif
        float a = max(s.perceptualRoughness * s.perceptualRoughness, MIN_ROUGHNESS);
        mat3 basis = tbnFromNormal(N);
        vec3 H = basis * sampleGgxVndf(V * basis, a, noise.xy);
        vec3 Rs = reflect(-V, H);
        if (dot(Rs, N) > 0.0) R = Rs;
    }
#endif
    if (waterTop) {
        R.y = abs(R.y);
        skyDir = waterRoughReflectDir(R, waterReflectLiftVar(waterSlopeVar, waterRough));
    }
#if RAY_REFLECTION_VOXEL_TEXTURE > 0
    /*
     * 散らした向きの広がりで、ボクセルの当たりの模様のミップを上げる。水面の画素より細かい波の傾きは、散らしの設定
     * (湖・川は既定 0 で鏡) を通した粗さの分だけ入る (傾きをそのまま足すと湖の映り込みが平均の色まで均された)
     */
    if (s.perceptualRoughness >= MIRROR_ROUGHNESS) reflectionFaceSpread = REFLECT_FACE_SPREAD_PER_ALPHA * sqr(s.perceptualRoughness);
#endif
    /*
     * テクスチャ法線 (特に自動生成法線) の反射と VNDF のサンプルは幾何面の下を向くことがある。そのまま辿ると SSR は
     * 始点のすぐ先の自分の面に、ボクセルは隣の床ブロックに当たり、少しずれた自分のテクスチャを映して
     * z-fighting のようにちらついていた。幾何面で折り返し、最低限の仰角を持たせる
     */
    if (!s.translucent) {
        float e = dot(R, Ng);
        R = normalize(R + Ng * (max(abs(e), REFLECT_MIN_ELEVATION) - e));
    }

    // 水中から見た水面の裏は全反射で水中を映すので空は使わない (外れた分は sky の水中フォグが埋める)
    if (!s.translucent || s.materialId != MAT_WATER) skyDir = R;
    // 散らした水面は VNDF で既にぼけているので、空の SH へ寄せない
    vec3 radiance = underside ? vec3(0.0) : skyReflectionFallback(skyDir, s.skyLm, waterRough ? 0.0 : s.perceptualRoughness);
    bool skyMiss = false;
    // 反射の先までの距離 (反射の経路のフォグ)。空だけは距離が分からないので描画距離で代える
    float reflLen = fogRenderDistance();
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
    bool emissive = false;
    bool dynamicEmissive = false;
    bool shapeTrace = true;
    // 像の倍率 (emissiveImageGain) と、それを掛けた当たりだけ上げる粗い反射の明るさの上限
    float imageGain = EMISSIVE_REFLECTION_STRENGTH;
    float clampGain = 1.0;
#endif

#if RAY_BLOCK_REFLECTIONS != REFLECTIONS
    bool traced = s.perceptualRoughness < (reflectionMode == 1 ? SSR_ROUGHNESS_LIMIT : SSR_MAX_ROUGHNESS) || waterRough;
#else
    bool traced = s.perceptualRoughness < SSR_ROUGHNESS_LIMIT || waterRough;
#endif
    if (traced) {
        // 鏡面 (水・ガラス) と水面は遠くの島や岸も映るよう描画距離まで辿る
        bool mirror = s.perceptualRoughness < MIRROR_ROUGHNESS || waterRough;
        float mirrorDist = mirrorTraceDistance();
        float maxDist = mirror ? mirrorDist : SSR_MAX_DISTANCE;
        float screenLen = maxDist;
#if REFLECTIONS == 4 && RAY_BLOCK_REFLECTIONS == 4
        const bool voxelOnly = true;
        vec4 hit = vec4(0.0);
#elif RAY_HAS_VOXEL_ONLY_REFLECTIONS
        bool voxelOnly = reflectionMode == 4;
        vec4 hit = voxelOnly ? vec4(0.0) : traceReflectionHit(s.viewPos, playerPos, Ng, R, dist, maxDist, !s.translucent, waterTop, noise.z, screenLen);
#else
        vec4 hit = traceReflectionHit(s.viewPos, playerPos, Ng, R, dist, maxDist, !s.translucent, waterTop, noise.z, screenLen);
#endif
        bool found = hit.w > 0.5;
        float edge = hit.z;
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
        // 上から見た水面は SSR の像にどの距離でも倍率を掛ける。形のトレースは REFLECT_LIGHT_WATER_RANGE まで
#if RAY_BLOCK_REFLECTIONS != REFLECTIONS
        if (reflectionMode >= 2 && (waterTop || dist < REFLECT_LIGHT_RECEIVER_RANGE)) {
#else
        if (waterTop || dist < REFLECT_LIGHT_RECEIVER_RANGE) {
#endif
            bool receiver = false;
#if RAY_BLOCK_REFLECTIONS == 4
            bool dielectricImage = true;
#endif
            if (s.translucent) {
                receiver = waterTop || s.materialId == MAT_GLASS || s.materialId == MAT_STAINED_GLASS || s.materialId == MAT_ICE;
                bool lit = unpack2x8(texelFetch(colortex5, texel, 0).b).x > 0.0;
#ifdef EMISSIVE_REFLECTION_IMAGE_ONLY
                // 画面外の灯りを点で補わない時は、暗い受け面でも既存のレイで形を探す
                emissive = receiver || (waterSurface && lit);
#else
                // 上から見た水面は composite2 がローブを光源ごとに像へ渡すので、SSR の倍率はこの画素のライトマップで絞らない
                emissive = (receiver || waterSurface) && (waterTop || lit);
                /*
                 * 形のトレースは画面の外を向く反射 (画面の外の光源を映しうる) と、近くの明るい所 (SSR が細い光源を取りこぼす) だけ。
                 * 画面に見えている光源は SSR が像を拾い、全部の水面で辿ると夜の湖で 0.5 ms を超えた
                 */
                if (waterTop) shapeTrace = dist < REFLECT_LIGHT_WATER_RANGE && (!reflectDirOnScreen(R) || (lit && dist < REFLECT_LIGHT_RECEIVER_RANGE));
#endif
            } else if (s.perceptualRoughness < MIRROR_ROUGHNESS) {
                float pomShadow, puddle;
                readSurfaceExtra(texel, pomShadow, puddle);
                receiver = puddle >= 0.5;
#if RAY_BLOCK_REFLECTIONS == 4
                dielectricImage = receiver;
                receiver = receiver || voxelOnly;
#endif
                emissive = receiver && unpack2x8(texelFetch(colortex2, texel, 0).a).x > 0.0;
#ifdef EMISSIVE_REFLECTION_IMAGE_ONLY
                emissive = emissive || puddle >= 0.5;
#endif
            }
            dynamicEmissive = receiver && dynamicReflectionAvailable();
            // 合成が掛ける F と同じ材質の屈折率 (水たまりは水)
            float ior = s.materialId == MAT_ICE ? ICE_IOR : s.materialId == MAT_GLASS || s.materialId == MAT_STAINED_GLASS ? GLASS_IOR : WATER_IOR;
            // 裏では直接光のローブを像へ渡していない。1/F でスネルの窓の物理的な反射率まで打ち消さない
#if RAY_BLOCK_REFLECTIONS == 4
            if ((emissive || dynamicEmissive) && dielectricImage)
#else
            if (emissive || dynamicEmissive)
#endif
                imageGain = emissiveImageGain(underside ? 1.0 : fresnelDielectric(saturate(dot(N, V)), ior));
        }
#if RAY_BLOCK_REFLECTIONS != REFLECTIONS
        bool shadeWorld = reflectionMode >= 3 && edge < 1.0;
#elif REFLECTIONS == 4
        const bool shadeWorld = true;
#elif REFLECTIONS == 3
        // 画面端で SSR を薄める先は空ではなくボクセルのレイにする。空へ溶かすと洞窟 (スカイライト 0) では
        // 画面の端ほど反射が黒く抜け、屋外でも端に映る地形が空の色に化けていた
        bool shadeWorld = edge < 1.0;
#else
        const bool shadeWorld = false;
#endif
        if (shadeWorld || ((emissive || dynamicEmissive) && shapeTrace)) {
            /*
             * 鏡面で反射の向きが画面の外を指す時は体積の端まで辿る。64 ブロックで止めると、湖の向こうの山が画面の上へ外れた所
             * (下を向いた時の手前の水面) で空に化けて映り込みが消えた。向きが画面の中なら遠くは SSR が描画距離まで拾っている
             * 遠くを粗い刻みで探すと、山の頂きを薄くかすめる光線が刻みの間を抜け、映り込みが粒になった
             */
#if RAY_HAS_VOXEL_ONLY_REFLECTIONS
            float voxelDist = shadeWorld ? (mirror && R.y < VOXEL_FAR_MAX_SLOPE && (voxelOnly || !reflectDirOnScreen(R))
                ? mirrorDist : VOXEL_REFLECTION_DISTANCE) : min(REFLECT_LIGHT_RANGE, screenLen + REFLECT_LIGHT_SSR_TOLERANCE);
#else
            float voxelDist = shadeWorld ? (mirror && R.y < VOXEL_FAR_MAX_SLOPE && !reflectDirOnScreen(R)
                ? mirrorDist : VOXEL_REFLECTION_DISTANCE) : min(REFLECT_LIGHT_RANGE, screenLen + REFLECT_LIGHT_SSR_TOLERANCE);
#endif
            // voxelRayOrigin は幾何法線の主軸で固体セルから押し出す前提 (テクスチャ法線だと横の床セルへ押し出すことがある)
            vec3 origin = voxelRayOrigin(playerPos, Ng);
            float voxelLen;
            bool hitEmissive;
#if RAY_HAS_VOXEL_ONLY_REFLECTIONS
            vec4 v = traceVoxelRadiance(origin, R, voxelDist, s.skyLm, true, voxelOnly, waterTop, emissive, dynamicEmissive, shadeWorld, imageGain, voxelLen, hitEmissive);
#else
            vec4 v = traceVoxelRadiance(origin, R, voxelDist, s.skyLm, true, emissive, dynamicEmissive, shadeWorld, imageGain, voxelLen, hitEmissive);
#endif
            if (v.a > 0.0) {
                vec3 point = origin + R * voxelLen;
                voxelLen = distance(point, playerPos);
                // SSR が見つけた別の表面が手前なら、画面端であってもその奥の発光体を混ぜない
                bool behindScreenHit = hitEmissive && found && screenLen + REFLECT_LIGHT_SSR_TOLERANCE < voxelLen;
                if (!behindScreenHit && (!hitEmissive || !waterTop || point.y >= playerPos.y - WATER_REFLECT_HIT_EPS)) {
                    // 同じ距離の当たりは SSR 優先。別の物を画面が拾った時はレイ上で手前の発光形状を残す
                    if (hitEmissive && found && voxelLen + REFLECT_LIGHT_SSR_TOLERANCE < screenLen) edge *= 1.0 - v.a;
                    radiance = mix(radiance, v.rgb, v.a);
                    // 探索距離を使うと、同じ近い面でも画面外へ出た分だけフォグが濃くなる
                    reflLen = mix(reflLen, voxelLen, v.a);
                    if (hitEmissive) clampGain = imageGain;
                    found = true;
                }
            }
        }
#endif
        if (edge > 0.0) {
            vec3 screenRadiance = reflectionHitRadiance(hit);
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
            if (emissive || dynamicEmissive) {
                float hitGain = reflectionHitImageGain(hit, imageGain, emissive, dynamicEmissive);
                screenRadiance *= hitGain;
                clampGain = max(clampGain, hitGain);
            }
#endif
            radiance = mix(radiance, screenRadiance, edge);
            reflLen = mix(reflLen, screenLen, edge);
        }
        // 何にも当たらず空へ抜けた鏡面の反射は、同じ方向の空の画素 (雲込み) を映す。空は無限遠なので面の位置によらず
        // カメラから見た R 方向の画素と同じ。LUT の空 (雲なし) のままだと、昼の水面の遠くが一様な水色の帯になり
        // 雲の映り込みが無かった
        if (!found && !underside && mirror && R.y > 0.0) {
            // 鏡の水面は composite2 が自分の画素の反射方向で空を引き直す (半分の解像度の隣の画素の空では、波の法線と
            // ずれた 2x2 のモザイクになり、中景の水面が白い砂目のつやの無い面に見えた)。粗い水も空の印を残して、鏡との境で合成できるようにする
            skyMiss = s.materialId == MAT_WATER;
            if (skyMiss && !waterRough) radiance = vec3(WATER_REFLECTION_SKY_EXACT);
#if RAY_HAS_VOXEL_ONLY_REFLECTIONS
            else if (!voxelOnly) radiance = skyPixelReflection(skyDir, s.skyLm, radiance);
#else
            else radiance = skyPixelReflection(skyDir, s.skyLm, radiance);
#endif
        }
    }

    // 反射に映る景色にも、反射面から反射の先までのフォグを掛ける (辿った反射だけ。水中の全反射と、composite2 が空を引き直す鏡の水面は除く)
    if (traced && !underside && (!skyMiss || waterRough) && isEyeInWater == 0) radiance = applyReflectionFog(radiance, playerPos, R, dist, reflLen);
    // 水面の裏の全反射は、水面から当たりまでの水を通す (外れは描画距離の水で水の色になる)
    if (underside) radiance = waterUndersideReflection(radiance, R, reflLen, s.skyLm, 1.0);

    if (s.perceptualRoughness >= MIRROR_ROUGHNESS) {
        float maxLum = REFLECTION_MAX_EXPOSED / getExposure();
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
        maxLum *= clampGain;
#endif
        float lum = luminance(radiance);
        if (lum > maxLum) radiance *= maxLum / lum;
    }

#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
#if RAY_BLOCK_REFLECTIONS != REFLECTIONS
    if (reflectionMode >= 2 && s.perceptualRoughness >= MIRROR_ROUGHNESS) {
#else
    if (s.perceptualRoughness >= MIRROR_ROUGHNESS) {
#endif
        float alpha = waterRough ? WATER_REFLECTION_ALPHA : mix(0.5, REFLECTION_ALPHA_MIN, saturate((s.perceptualRoughness - MIRROR_ROUGHNESS) / 0.4));
        vec2 uv = (vec2(texel) + 0.5) / viewSize();
        vec2 prevUv = getPreviousUv(uv, s.depth);
        if (reprojectionInside(prevUv) && screenHistoryValid()) {
            ivec2 pl = clamp(ivec2(prevUv * vec2(lowSize)), ivec2(0), lowSize - 1);
            vec4 h = imageLoad(reflectionImg, pl + prevRegion);
            float expected = length(playerPos + cameraPosition - previousCameraPosition);
            // 粗い水が空へ抜けた時は色を持つので履歴に使う。鏡の空はフル解像度で引き直す
            bool hasHistory = h.a > 0.0 || (waterRough && h.a < 0.0 && h.r != WATER_REFLECTION_SKY_EXACT);
            if (hasHistory && abs(abs(h.a) - expected) < expected * 0.04 + 0.1) {
                // 明るい側の重みを 1/(1+L) で下げて混ぜる。たまたま灯りを引いた 1 本が履歴に数フレーム居座って点に見えていた
                // 引き換えに混合は暗い側へ偏り (調和平均寄り)、暗い履歴の上に明るい反射が現れるのは遅れる。重みの下限は 1/(1+上限の明るさ) で遅れは有限
                if (emissive || dynamicEmissive) {
                    // 発光体を映す面では、まれな当たりも像の被覆。暗い外れを優先すると氷と波で光源の形が消える
                    // 像の倍率を掛けた VNDF の裾の当たりが氷で粒に残ったので、水と同じ割合で長く溜める
                    radiance = mix(h.rgb, radiance, min(alpha, WATER_REFLECTION_ALPHA));
                } else {
                    float e = getExposure();
                    float wNew = alpha / (1.0 + luminance(radiance) * e);
                    float wHist = (1.0 - alpha) / (1.0 + luminance(h.rgb) * e);
                    radiance = (h.rgb * wHist + radiance * wNew) / (wHist + wNew);
                }
            }
        }
    }
#endif

    imageStore(reflectionImg, low + region, vec4(radiance, skyMiss ? -dist : dist));
}
