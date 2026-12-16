/*
 * deferred30: 不透明面のシェーディング (全モジュールの光をここで合成) と空の描画
 *   光は surface の gatherSurfaceLights (lib/surface/surface_lights.glsl) で集め、BRDF・AO・溶岩・水たまり・SSS の減衰をここで掛ける
 *   太陽/月: 影 x 雲影、空の環境光: SH x スカイライト x AO
 *     (SSGI / ボクセル RT では GI のレイが向きと遮蔽込みで空の光を運び、これを置き換える。GI_TRACES_SKY)
 *   ブロックライト: 拡散 (+ 鏡面)、手持ち光源、GI
 * surface モジュール (lib/surface)
 *
 * 環境光の鏡面 (反射バッファ・空) はここでは足さず composite2 で足す (反射パスが colortex0 のこの結果を映すため)
 * 合成の考え方
 *   太陽: PCSS の影 (色付き・水底のコースティクス込み) x POM の自己影 x 接触影 x 雲影。影マップの外はスカイライトで近似
 *   SSS: 影のブロッカー探索で得た厚みで太陽光の裏面透過を減衰させる。地形の SSS とエンティティの SSS は別々に設定する
 *   AO: 空の照度には多重バウンス AO を全部、ブロックライトには半分 (光源シャドウで既に遮蔽されているため)、GI はバニラ AO だけ
 */
// 手持ちは全画素で評価するため、曲率の小さい長い波の帯は省く
#define WATER_LAMP_FOCUS_FIRST_LAYER 2
// 反射体と透過のコースティクスのタイルを読む (lib/buffers/light_bins.glsl)
#define SSBO_LIGHT_BINS_TILES
// 水底のコースティクスの網目を詳しく描く (lib/surface/sun_shadow.glsl)。画面の不透明面だけ
#define WATER_CAUSTICS_DETAILED
#define BLOCK_SPECULAR_CROSSFADE
#define SKY_DRAW_BACKGROUND
//@include "/lib/common/common.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/surface/visible_emission.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/common/specular_sparkle.glsl"
//@include "/lib/surface/surface.glsl"
//@include "/lib/surface/material.glsl"
//@include "/lib/surface/material_emission.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/surface/surface_lights.glsl"
//@include "/lib/surface/entity_sss.glsl"
//@include "/lib/common/polarizer.glsl"
//@include "/lib/surface/reflector_glint.glsl"
//@include "/lib/surface/reflector_store.glsl"
//@include "/lib/surface/reflector_caustic.glsl"
//@include "/lib/surface/glass_caustic.glsl"
//@include "/lib/buffers/slots.glsl"
#ifdef FIREWORK_LIGHT
    //@include "/lib/light/firework_light.glsl"
    //@include "/lib/light/firework_shadow.glsl"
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
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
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
#include "/lib/surface/waving.glsl"
#include "/lib/surface/surface.glsl"
#include "/lib/surface/material_emission.glsl"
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
#include "/lib/sky/clouds.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/sky/sky.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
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
#include "/lib/light/hand_light.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/surface/entity_sss.glsl"
#include "/lib/surface/reflector_glint.glsl"
#include "/lib/surface/reflector_store.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/surface/glass_caustic.glsl"
#ifdef FIREWORK_LIGHT
    #include "/lib/buffers/firework_light.glsl"
    #include "/lib/light/firework_light.glsl"
    #include "/lib/light/firework_shadow.glsl"
#endif
// END GENERATED includes

in vec2 texcoord;

/* RENDERTARGETS: 0,14 */
layout(location = 0) out vec4 outColor;
// TEX_WATER_BEHIND (lib/buffers/slots.glsl) を 0 にする。gbuffers_water が重ねる前に、同じ枠の雲 (deferred20 -> 21) を消す
layout(location = 1) out vec4 outWaterBehind;

const float AO_BLOCKLIGHT_WEIGHT = 0.5;
// GI が空の光を運ぶ時 (GI_TRACES_SKY): テクスチャ法線の凹凸の戻し方の範囲、GTAO を掛ける割合
const float GI_NORMAL_DETAIL_MIN = 0.5;
const float GI_NORMAL_DETAIL_MAX = 1.5;
const float GI_SKY_GTAO_WEIGHT = 0.5;
// SSS の減衰 (1/ブロック, sss = 1 の時)。葉 1 枚 (~0.1 ブロック) は通し、葉ブロック 1 個分でかなり暗くなる
const float SSS_DENSITY = 2.5;
// 溶岩の面が受けるブロックライト・GI の割合
const float LAVA_RECEIVED_LIGHT = 0.15;
/*
 * 溶岩の見た目の輝度。他の発光と同じ g.emission (0.12-0.3) x 露出の -0.45 乗では、暗い洞窟で
 * 溶岩に照らされた壁と同じ明るさになり、光って見えない。周りへの光 (光源・floodfill・GI の g.emission) は変えず、見た目の輝度だけ別に持つ
 *   橙の地 (テクスチャの線形輝度 LAVA_BODY_ALBEDO) を LAVA_LUMINANCE にし、黄色い筋は輝度の比の LAVA_PATTERN_CONTRAST 乗で明るくする
 *   画面に溶岩が多いと露出が下がって橙の地が露出後 0.3-0.5 に収まる。溶岩が小さく露出が高い時は、露出後の地の明るさを
 *   LAVA_EXPOSED_MAX で頭打ちにする (白く飛ばさない)。色は final の溶岩専用のトーンマップで橙のまま残す
 * 頭打ちのままではブルームの滲みが出ず光って見えないので、滲みはブルームの元でだけ溶岩を明るくして出す
 * (composite23 の LAVA_BLOOM_GAIN)。上限 0.8 (溶岩のトーンマップは白へ抜け始めが高いので、橙の地は淡くならない)
 * 上限は露出の高い暗い場面で、画面のフレアのゴースト (露出後 0.3 から)・ハレーション・ブルームへ入る溶岩の量も決める
 * ここ (シーンの HDR) を上げると露出の測光が下がって周りの壁が暗くなり、ブルームも一緒に変わるので、
 * 見た目の明るさは final で表示の段だけ上げる (設定 LAVA_BRIGHTNESS)
 */
const float LAVA_LUMINANCE = 0.8;
const float LAVA_BODY_ALBEDO = 0.175;
const float LAVA_PATTERN_CONTRAST = 2.6;
const float LAVA_EXPOSED_MAX = 0.8;

// 面の位置から法線の逆向き (と順向き) へ入れて光源のセルを読む距離。深度の誤差で隣のセルを読まず、セルの縁にある炎も拾う
const float EMISSION_KIND_INSET = 0.25;

float emissionGain(vec3 playerPos, vec3 geoNormal, int materialId, bool hand) {
    uint flags = 0u;
    if (materialId == MAT_BEACON_BEAM) {
        flags = LIGHT_FLAG_KIND_BEACON;
    } else if (hand) {
        // deferred では描画中のアイテム ID が無いので、G バッファに残した持ち手を使う
        if (isEmissiveHandMaterial(materialId)) flags = getHandLightDef(materialId == MAT_HAND_EMISSIVE ? heldItemId : heldItemId2).info.x;
    } else {
        for (int i = 0; i < 2; i++) {
            ivec3 cell = ivec3(floor(playerToVoxel(playerPos + geoNormal * (i == 0 ? -EMISSION_KIND_INSET : EMISSION_KIND_INSET))));
            if (!isInVoxelVolume(cell)) break;
            uint voxel = fetchVoxelBlockData(cell);
            int light = getBlockLightIndex(unpackVoxelBlockId(voxel));
            if (light != LIGHT_NONE) {
                flags = getLightDef(light).info.x;
                break;
            }
            // ID の無い発光ブロックは面全体が光る光源と同じ倍率 (点の倍率では明るい画素が白く飛ぶ)
            if (isGenericLightVoxel(voxel)) {
                flags = LIGHT_FLAG_OCCLUDES;
                break;
            }
        }
    }
    return emissionKindGain(flags);
}

vec3 lavaRadiance(vec3 albedo) {
    float lum = max(luminance(albedo), 1e-4);
    float pattern = pow(lum / LAVA_BODY_ALBEDO, LAVA_PATTERN_CONTRAST);
    float exposed = LAVA_LUMINANCE * getExposure();
    float limit = inversesqrt(1.0 + sqr(exposed / LAVA_EXPOSED_MAX));
    return albedo / lum * (pattern * LAVA_LUMINANCE * limit);
}

#ifdef CAMERA_PL
// PL フィルター: 照り返しの偏光 (葉・濡れた面・つやのある面の照り返しが減り、下の色が見える)。金属の分は掛けない
float polarizerSpecularMaterial(Material m, vec3 V, vec3 L) {
    return mix(polarizerSpecular(V, L, polarizerF0ToEta(m.f0.g)), 1.0, m.metalness);
}
#endif

/*
 * 直接光 1 つ。拡散を返し、鏡面は specSum に足す (白飛び分は集めた鏡面の合計から求める)
 * slopeVar > 0 (水たまり): 鏡面の粗さを傾きの分散の分だけ広げる (雨粒の跳ねと画素より細かい波紋)
 * specVis: 光の円盤の見え方 (太陽は雨雲の層の下で隠れる。他の光は 1)。拡散には掛けない
 */
#ifdef REFLECTOR_GLINT
// 金属・鉱物ブロックのキラキラ。鏡面だけを、セルごとの微小面の法線と狭いローブに置き換える (拡散は元の法線のまま)
GlintSurface glintSurface;
#endif

vec3 directLight(Material m, vec3 N, vec3 V, LightSample L, float slopeVar, float specVis, float discScale, float strength, inout vec3 specSum) {
    vec3 spec;
    vec3 diffuse = evalDirectLight(m, N, V, L, discScale, spec);
#ifdef REFLECTOR_GLINT
    if (glintSurface.on) spec = evalDirectSpecular(glintSurface.m, glintSurface.N, V, L, discScale);
#endif
    if (slopeVar > 0.0) {
        Material rough = m;
        rough.roughness = sqrt(sqr(m.roughness) + slopeVar);
        spec = evalDirectSpecular(rough, N, V, L, discScale);
    }
#ifdef CAMERA_PL
    spec *= polarizerSpecularMaterial(m, V, L.direction);
#endif
    specSum += spec * (specVis * strength);
    return diffuse;
}

void directSpecular(Material m, vec3 N, vec3 V, LightSample L, float slopeVar, float strength, inout vec3 specSum) {
    Material rough = m;
#ifdef CAMERA_PL
    strength *= polarizerSpecularMaterial(m, V, L.direction);
#endif
#ifdef REFLECTOR_GLINT
    // 式を各光源の通常面と微小面へ二重に展開しないよう、鏡面の入力だけを先に選ぶ
    if (glintSurface.on) {
        rough.roughness = glintSurface.m.roughness;
        rough.perceptualRoughness = glintSurface.m.perceptualRoughness;
        N = glintSurface.N;
    }
#endif
    rough.roughness = sqrt(sqr(rough.roughness) + slopeVar);
    specSum += evalDirectSpecular(rough, N, V, L) * strength;
}

/*
 * ブロックのテクスチャの 1 テクセル (1/16 ブロック) が 1 画素より小さくなる距離では、鏡面の白飛び分を TAA の外へ出さない
 * 自動法線はテクセルの中で一定で、テクセルの境目の照り返しが 1 画素未満になると、TAA を通さない分がジッターで
 * 毎フレーム当たり外れしてちらつく (gbuffers_solid.fsh の鏡面 AA を入れない理由と同じ)。水たまりは滑らかな面なので常に出す
 */
const vec2 SPARKLE_TEXEL_PX = vec2(0.3, 0.7);  // 1 テクセルの画素数がこの範囲で 0 -> 1
const float SPARKLE_TEXEL_SIZE = 1.0 / 16.0;
/*
 * 隠れた光源の照り返しを光源ごとのトレースで消す誘電体の知覚的ラフネス (x まで全部、y で 0。金属と水たまりは常に)
 * 推定の地形 (石・土など) は滑らかさ 0.08-0.32 (ラフネス 0.68-0.92) で、照り返しは F0 0.04 の広く暗いローブなので対象外にする
 * 磨いた面 (MAT_GLOSSY の滑らかさ 0.72-0.87) と宝石 (0.93) は照り返しの芯がはっきり出るので対象
 */
const vec2 BLOCK_SPECULAR_TRACE_ROUGHNESS = vec2(0.4, 0.55);
#ifdef REFLECTOR_LIGHT
// 代表方向で照度を戻すのは鏡面だけ。かすめ角で割りすぎると鏡面のピークが跳ねる
const float REFLECTOR_SPECULAR_MIN_COS = 0.2;
#endif

#ifdef REFLECTOR_LIGHT
LightSample reflectorReadCore(ivec2 texel, vec3 playerPos, vec3 geoNormal) {
    LightSample light;
    light.irradiance = vec3(0.0);
    light.direction = geoNormal;
    light.angularSize = REFLECTOR_IMAGE_ANGULAR_SIZE;
    #if GI_RES == 1
    vec4 tap = texelFetch(TEX_REFLECTOR_LIGHT, texel, 0);
    light.irradiance = hdrFromStore(tap.rgb);
    if (tap.a > 0.0) light.direction = reflectorDirDecode(tap.a);
    #else
    // 半解像度の最近傍では斜めの反射帯の縁が 2x2 で段になる。実際の標本位置に合わせ、別の面を混ぜない
    const float receiverPlaneTolerance = 0.02;
    ivec2 screen = ivec2(viewSize());
    ivec2 jitter = lowResOffset(frameCounter);
    vec2 p = 0.5 * vec2(texel - jitter);
    ivec2 p0 = ivec2(floor(p));
    // このテクスチャは全解像度の左下に半解像度の結果を持つ。明かりのない画素では方向の 4 タップだけを一度に読む
    vec2 gatherUv = vec2(p0 + 1) / vec2(textureSize(TEX_REFLECTOR_LIGHT, 0));
    if (!any(greaterThan(textureGather(TEX_REFLECTOR_LIGHT, gatherUv, 3), vec4(0.0)))) return light;
    vec2 f = fract(p);
    // 受け面の平面を NDC へ移し、タップごとに位置を再構成せず同じ面かを調べる
    mat4 invProj = gbufferProjectionInverse;
    vec4 planeView = vec4(transpose(mat3(gbufferModelViewInverse)) * geoNormal,
                          dot(gbufferModelViewInverse[3].xyz - playerPos, geoNormal));
    vec4 planeNdc = planeView * invProj;
    float weight = 0.0;
    vec3 sumDir = vec3(0.0);
    for (int k = 0; k < 4; k++) {
        float w = ((k & 1) == 0 ? 1.0 - f.x : f.x) * (k < 2 ? 1.0 - f.y : f.y);
        if (w <= 0.0) continue;
        ivec2 cell = clamp(p0 + ivec2(k & 1, k >> 1), ivec2(0), (screen - 1) / 2);
        ivec2 src = min(cell * 2 + jitter, screen - 1);
        if (src != texel) {
            float depth = texelFetch(depthtex1, src, 0).r;
            if (depth >= 1.0 || isHandDepth(depth)) continue;
            vec2 uv = (vec2(src) + 0.5) / vec2(screen);
            vec4 ndc = vec4(removeTaaJitter(uv) * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
            float invW = dot(vec2(invProj[2].w, invProj[3].w), ndc.zw);
            if (abs(dot(planeNdc, ndc)) > receiverPlaneTolerance * abs(invW)) continue;
        }
        weight += w;
        vec4 tap = texelFetch(TEX_REFLECTOR_LIGHT, cell, 0);
        if (tap.a <= 0.0) continue;
        vec3 rgb = tap.rgb * w;
        light.irradiance += rgb;
        sumDir += luminance(rgb) * reflectorDirDecode(tap.a);
    }
    if (weight > 0.0) light.irradiance = hdrFromStore(light.irradiance / weight);
    if (dot(sumDir, sumDir) > 0.0) light.direction = normalize(sumDir);
    #endif
    return light;
}
#endif

#if defined CAUSTIC_TILE_BUFFER && DEBUG_VIEW == 15
vec3 reflectorDebugColor(ivec2 texel, vec3 pos, vec3 n) {
    vec3 vox = playerToVoxel(pos);
    ivec3 cell = reflectorCausticCell(vox, n);
    int id = isInVoxelVolume(cell) ? fetchVoxelBlockId(cell) : BLOCK_AIR;
    int kind = reflectorKind(id);
    #ifdef REFLECTOR_CAUSTIC
    if (kind != REFLECTOR_KIND_NONE) {
        vec3 flatOnly = vec3(1.0, 0.36, 0.02);
        bool anySource = false;
    #ifdef REFLECTOR_CAUSTIC_SUN
        anySource = REFLECTOR_SUN_STRENGTH > 0.0;
    #endif
    #ifdef REFLECTOR_CAUSTIC_LAMPS
        anySource = anySource || REFLECTOR_BLOCKLIGHT_STRENGTH > 0.0;
    #endif
        if (!anySource || !reflectorCausticTarget(kind, id)) return vec3(0.15, 0.35, 1.0);
        if (lightBins.causticList[REFLECTOR_CAUSTIC_OVERFLOW] != 0u) return vec3(1.0, 0.0, 0.85);
        float realWeight = reflectorCausticActiveWeight(cell);
        return mix(flatOnly, vec3(0.02, 0.8, 0.13), realWeight);
    }
    #endif
    vec3 dir;
    float realLight = luminance(reflectorCausticAt(vox, n, dir));
    LightSample planar = reflectorReadCore(texel, pos, n);
    float flatLight = luminance(planar.irradiance);
    float waterOverflow = 0.0;
    #ifdef WATER_REFLECT
    if (lightBins.waterReflectList[WATER_REFLECT_OVERFLOW] != 0u) waterOverflow = 0.35;
    #endif
    return vec3(0.018) + 0.8 * vec3(saturate(flatLight), saturate(realLight), waterOverflow);
}
#endif

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
    float depth = texelFetch(depthtex0, texel, 0).r;
    outWaterBehind = vec4(0.0);

    if (depth >= 1.0) {
        vec3 dir = normalize(viewToPlayerDir(screenToView(vec3(texcoord, 1.0))));
    #ifdef SKY_FAINT_STARS
        vec4 celestial = texelFetch(TEX_FAINT_STARS, texel, 0);
        float stops = floor(0.5 * celestial.a);
        skyFaintStored = hdrFromStore(celestial.rgb) * exp2(stops);
        skyCelestialKeep = celestial.a - 2.0 * stops;
    #endif
        vec3 sky = renderSky(dir, texelFetch(colortex0, texel, 0).rgb);
        vec4 clouds = getCloudLayer(texel);
        outColor = vec4(hdrToStore(sky * clouds.a + clouds.rgb), 1.0);
        return;
    }

    GBufferData g = readGBuffer(texel);
    Material m = decodeMaterial(g);
#ifdef DOF
    // 至近の被写体が手の深度域に入っても、前ボケに渡す明るさと影が手用に切り替わらないようにする
    bool hand = isHandDepth(depth) && isHandMaterial(g.materialId);
    float opaqueViewDepth = hand ? fixHandDepth(depth) : depth;
#else
    bool hand = isHandDepth(depth);
    #define opaqueViewDepth fixHandDepth(depth)
#endif
    // 画面空間の接触影は深度バッファと同じくジッター込みの位置から辿る
    vec3 viewPos = screenToView(vec3(texcoord, opaqueViewDepth));
    /*
     * 光と影はジッターを戻した面の上の点で求める。texcoord のまま戻すと面から最大で半画素ぶん浮くか沈み、
     * 影マップの解像度が高い足元では深度の余裕より大きくなって、ジッターの向きによっては足元の円の中の日向が
     * 自分の影になっていた (動いて TAA の履歴が効かない時にだけ 1 フレーム見える)
     */
    vec3 playerPos = viewToPlayer(screenToView(vec3(removeTaaJitter(texcoord), opaqueViewDepth)));
#if defined CAUSTIC_TILE_BUFFER && DEBUG_VIEW == 15
    outColor = vec4(hdrToStore(hand ? vec3(0.018) : reflectorDebugColor(texel, playerPos, g.geoNormal)), 1.0);
    return;
#endif
    vec3 V = -normalize(playerPos);
    float dither = interleavedGradientNoise(gl_FragCoord.xy, frameCounter);
    SurfacePoint sp = surfacePoint(playerPos, g.normal);
    sp.viewPos = viewPos;
    sp.geoNormal = g.geoNormal;
    sp.lightmap = g.lightmap;
    sp.texel = texel;
    sp.dither = dither;
    sp.hand = hand;
    vec4 indirect = gatherSurfaceLights(sp, SL_SUN_NONE, SL_BLOCK_NONE, SL_GI).indirect;
    float pomShadow, puddle;
    readSurfaceExtra(texel, pomShadow, puddle);
    // 水たまりの鏡面を広げる傾きの分散。縁の半分から内側を水面とみなす (solid.fsh の法線の混ぜ方と同じ)
    float puddleWeight = hand ? 0.0 : saturate(puddle * 2.0);
    float puddleVar = puddleSlopeVar() * puddleWeight;
    vec3 specSum = vec3(0.0);
#ifdef REFLECTOR_GLINT
    {
        // 水膜のきらめきは地形で艶を決める。ここでワールド座標のセルを重ねるとテクスチャより細かい点になる
        float glintWeight = (g.materialId == MAT_METAL ? 1.0 : (g.materialId == MAT_GLOSSY ? GLINT_GLOSSY_WEIGHT : 0.0)) * REFLECTOR_GLINT_STRENGTH;
        float cellPx = (1.0 / float(GLINT_CELLS_PER_BLOCK)) / max(waterFootprint(length(playerPos), abs(dot(g.geoNormal, V))), 1e-5);
        glintSurface = reflectorGlintSurface(m, g.normal, g.geoNormal, playerPos, hand ? 0.0 : glintWeight * smoothstep(GLINT_CELL_PX.x, GLINT_CELL_PX.y, cellPx), GLINT_CELLS_PER_BLOCK);
    }
#endif

    // 集める項: 太陽 (PCSS・POM・接触影。影マップの外はスカイライトで近似)・手持ち光源・ブロックライトの鏡面・
    //   空 (GI が運ぶ分を引く)・ブロックライト・手持ちの照り返し・GI
    // 省く項: なし (不透明面は全部掛かる)。環境光の鏡面 (反射) は composite2 が足す
    // 項ごとに分けて、太陽 -> 手持ち -> 鏡面 -> 空 -> ブロックライト -> 手持ちの照り返しの順に集める
    // (1 回にまとめると、トレースが太陽の BRDF より前に並んでドライバの出す命令の並びが変わる)
    sp.pomShadow = pomShadow;
#if defined SSS || defined ENTITY_SSS
    bool entitySss = isEntityScatteringMaterial(g.materialId);
#endif
#ifdef SSS
    if (!entitySss) sp.sss = m.sss;
#endif
    // SSS が無ければ透過を足さないので、裏向きの面の厚みの探索と影のにじみも要らない
    SurfaceLights L = gatherSurfaceLights(sp, SL_SUN_SHADOW_MAP_FALLBACK, SL_BLOCK_NONE, SL_SUN_CONTACT | SL_POM);
#ifdef CAUSTIC_TRANSMISSION
    vec3 glassLampDelta = vec3(0.0);
    if (!sp.hand) {
        vec3 delta = glassCausticAt(playerToVoxel(sp.playerPos), sp.geoNormal, glassLampDelta);
#ifdef GLASS_CAUSTIC_SUN
        if (L.sunShadow.fade > 0.0) {
            float NoL = max(dot(sp.geoNormal, L.celestial.direction), 0.05);
            // 雲による減衰は入射時に積んでいるので、ここでは重ねない
            L.sunVis = max(L.sunVis + delta * (L.sunShadow.fade * celestialShadowStrength() / NoL) * sunSkylightGate(sp.lightmap.y), vec3(0.0));
            L.sun.irradiance = L.celestial.irradiance * L.sunVis;
#ifdef WATER_LIGHT_REFRACTION_SUN
            // ガラスの補正後も水中の水平面を通る光束を保つ
            if (L.sunShadow.waterDepth > 0.0 && L.celestial.direction.y > 0.0)
                L.sun.irradiance *= L.celestial.direction.y / L.sun.direction.y;
#endif
        }
#endif
    }
#endif

    // 太陽 / 月
    float moonGain = moonDielectricSpecularGain(m.metalness);
    vec3 color = directLight(m, g.normal, V, L.sun, puddleVar, getCloudSunDiscVisibility(), celestialDiscScale() / moonGain, celestialSpecularStrength() * moonGain, specSum);

#ifdef SSS
    if (!entitySss && m.sss > 0.0) {
        // 厚みに応じた減衰。アルベドの色ほど通りやすい (葉は緑に透ける)
        float thickness = mix(1.0 - L.sunFallback, L.sunShadow.thickness, L.sunShadow.fade);
        vec3 transmit = exp(-thickness * SSS_DENSITY / max(m.sss, 0.05) * (1.15 - m.albedo));
        LightSample through = L.celestial;
        through.irradiance *= transmit * L.cloudShadow * pomShadow * sunSkylightGate(g.lightmap.y);
        color += evalTranslucency(m, g.normal, V, through) * SSS_STRENGTH;
    }
#endif
#ifdef ENTITY_SSS
    if (entitySss && m.sss * ENTITY_SSS_STRENGTH > 0.0) color += entitySunScattering(m, playerPos, g.geoNormal, L, g.lightmap.y, pomShadow);
#endif

    // 手持ち光源・ブロックライトの鏡面
    sp.sunFade = L.sunShadow.fade;
    /*
     * 上向きに固定した植物は、点光源から向きによらない NdotL (PLANT_LIGHT_NDOTL、lib/light/block_data.glsl) の拡散だけを受ける
     * 上向きの法線では鏡面・透過・EON のかすめ角の持ち上げが光源と目の高さの上下で切り替わるので使わない (設置光源の colortex6 も同じ扱い)
     */
    bool plant = isUpNormalPlant(g.materialId, g.geoNormal);
    sp.plant = plant;
#if RAY_BLOCK_REFLECTIONS >= 2
    sp.dynamicReflection = !hand && puddle >= 0.5 && m.perceptualRoughness < MIRROR_ROUGHNESS
        && length(playerPos) < REFLECT_LIGHT_RECEIVER_RANGE;
    /*
     * 灯りの像へ鏡面のローブを渡す所は、ライトマップの有無で分けない。像を辿る所 (reflection_trace.csh) はライトマップで絞るが、
     * ローブも同じ所だけ消すと、灯りから斜めに離れてバニラの光が 0 になったブロックだけローブが残り、水たまりに四角い明るい区画が出た
     */
    sp.emissiveReflection = sp.dynamicReflection;
#endif
    vec2 handScale = handReflectionSpecularScale(playerPos, sp.dynamicReflection) * SPECULAR_BLOCK_STRENGTH;
    SurfaceLights H = gatherSurfaceLights(sp, SL_SUN_NONE, SL_BLOCK_NONE, SL_HAND);
    if (plant) {
        color += evalDiffuseIrradiance(m, (H.handMain.irradiance + H.handOff.irradiance) * PLANT_LIGHT_NDOTL);
    } else {
        color += directLight(m, g.normal, V, H.handMain, puddleVar, 1.0, 1.0, handScale.x, specSum);
        color += directLight(m, g.normal, V, H.handOff, puddleVar, 1.0, 1.0, handScale.y, specSum);
#ifdef SSS
        if (!entitySss) {
            color += evalTranslucency(m, g.normal, V, H.handMain) * SSS_STRENGTH;
            color += evalTranslucency(m, g.normal, V, H.handOff) * SSS_STRENGTH;
        }
#endif
#ifdef ENTITY_SSS
        if (entitySss && m.sss * ENTITY_SSS_STRENGTH > 0.0) color += entityLocalScattering(m, playerPos, g.geoNormal, H.handMain, H.handOff);
#endif
    }
    /*
     * 隠れた光源の照り返しを光源ごとのトレースで消すのは、照り返しの目立つ面だけ (粗い誘電体は暗く広がるので共通の比のまま)
     * 誘電体はラフネスの範囲で重みをなめらかに下げる (2 値だと、テクスチャの中でラフネスが閾値をまたぐ模様で隠れた光源の照り返しが画素ごとに出たり消えたりする)
     * 鏡面を捨てる植物はトレースしない
     * 一人称の手も対象にする。手を外していたため、手に持った鉄・金のブロックに壁の裏の光源の鏡面が映った
     * 手は自分の体のボクセルの中だが、この遮りは自分 (TRACE_PLAYER) を使わないので辿れる。手を除く書き方にしない
     * 確かめ方: 壁の裏に光源ブロックのある部屋で、手に鉄・金のブロックを持って光源の方を向き、壁越しの四角が映らないか
     */
    float roughWeight = 1.0 - smoothstep(BLOCK_SPECULAR_TRACE_ROUGHNESS.x, BLOCK_SPECULAR_TRACE_ROUGHNESS.y, m.perceptualRoughness);
    sp.specOcclusion = plant ? 0.0 : max(max(m.metalness, roughWeight), puddleWeight);
#if defined FIREWORK_LIGHT && defined SL_BLOCK_SPECULAR_EXTRA_TRACE
    /*
     * 花火の光の遮り (lib/light/firework_shadow.glsl) は鏡面の光源の遮りと始点・フラグが同じなので、同じループで辿る
     * (別に traceVisibility を呼ぶとトレースの本体がもう 1 つ展開され、リンクが延びる)。一人称の手は体のボクセルの中から辿るので掛けない
     */
    bool fireworkLit = hasFireworkLight();
    LightSample firework = noLight();
    SurfacePoint specPoint = sp;
    if (fireworkLit) {
        firework = evalFireworkLight(playerPos, g.lightmap.y);
        if (!hand) {
            vec3 fireworkNormal = plant ? firework.direction : g.geoNormal;
            int fireworkShadow = fireworkShadowSetup(firework, playerPos, fireworkNormal, dither, specPoint.extraTraceTarget);
            if (fireworkShadow == FIREWORK_SHADOW_BACK) firework = noLight();
    #if defined FIREWORK_FAR_SHADOWS && VOXEL_FAR_RANGE > 0
            vec3 fireworkFrom = playerToVoxel(playerPos + fireworkNormal * TRACE_NORMAL_OFFSET);
            if (fireworkShadow == FIREWORK_SHADOW_TRACE && !isInVoxelVolume(fireworkFrom)) {
                firework = shadowFireworkLightFar(firework, fireworkFrom, dither);
                fireworkShadow = FIREWORK_SHADOW_PASS;
            }
    #endif
            specPoint.extraTrace = fireworkShadow == FIREWORK_SHADOW_TRACE;
            // 植物は光源ごとの鏡面を捨てるので、始点の法線を花火の向きにしてよい
            if (plant && specPoint.extraTrace) specPoint.geoNormal = fireworkNormal;
        }
    }
    SurfaceLights S = gatherSurfaceLights(specPoint, SL_SUN_NONE, SL_BLOCK_NONE, SL_BLOCK_SPECULAR);
    firework.irradiance *= S.extraVis;
#else
    SurfaceLights S = gatherSurfaceLights(sp, SL_SUN_NONE, SL_BLOCK_NONE, SL_BLOCK_SPECULAR);
#endif
    int blockSpecCount = plant ? 0 : S.blockSpecCount;
    vec3 lampSpec = vec3(0.0);
#if defined LIGHT_SPECULAR && defined LIGHT_SHADOWS
    // 実行時の添字で読むと次点を含む光源の配列がローカルメモリに落ちる。光源の選択だけを展開し、BRDF は共有する
    for (int j = 0; j < blockSpecCount; j++) {
        LightSample lamp = S.blockSpec[0];
        for (int i = 1; i < BLOCKLIGHT_SPECULAR_LIGHTS; i++) if (i == j) lamp = S.blockSpec[i];
        directSpecular(m, g.normal, V, lamp, puddleVar, SPECULAR_BLOCK_STRENGTH, lampSpec);
    }
#else
    for (int j = 0; j < blockSpecCount; j++) directSpecular(m, g.normal, V, S.blockSpec[j], puddleVar, SPECULAR_BLOCK_STRENGTH, lampSpec);
#endif
#if defined HAS_SKY && defined RAIN_PUDDLES && RAIN_WET_MODE == 1 && defined GENERATED_NORMALS && PBR_FORMAT == 0
    // 点光源は下地のテクセルの傾きが白い升目に見えやすい。地形で水膜に寄せた法線をさらに均すと目地まで消えるので、
    // 自動法線の水膜では、設置光源の照り返しのうち白を超えた分だけ抑える
    const float FILM_LAMP_EXCESS_REDUCTION = 0.7;
    float film = g.wetness * (1.0 - puddleWeight);
    lampSpec -= sparkleExcess(lampSpec, getExposure()) * (FILM_LAMP_EXCESS_REDUCTION * film);
#endif
    specSum += lampSpec;
#ifdef REFLECTOR_LIGHT
    /*
     * 反射体の反射光の芯 (deferred10_a、lib/surface/reflector_store.glsl)。拡散は受ける面の照度、鏡面だけ代表方向で受ける。
     * 金属・鉱物 (拡散がほぼ 0) も鏡面で明るくなり、キラキラ (REFLECTOR_GLINT) と白飛びの受け渡し (ブルーム) にも乗る。植物は拡散だけ
     */
    if (!hand) {
        LightSample mirrored = reflectorReadCore(texel, playerPos, g.geoNormal);
        if (maxOf(mirrored.irradiance) > 0.0) {
            color += evalDiffuseIrradiance(m, mirrored.irradiance);
            float ndl = dot(g.geoNormal, mirrored.direction);
            if (!plant && ndl > 0.0) {
                mirrored.irradiance /= max(ndl, REFLECTOR_SPECULAR_MIN_COS);
                directSpecular(m, g.normal, V, mirrored, puddleVar, 1.0, specSum);
            }
        }
#ifdef CAUSTIC_TILE_BUFFER
        if (!isEntityMaterial(g.materialId) && g.materialId != MAT_BLOCK_ENTITY) {
            // 半解像度の芯に混ぜると、細い筋がフレームごとの読み取り位置の違いで点滅する
            LightSample caustic;
            vec3 e = reflectorCausticAt(playerToVoxel(playerPos), g.geoNormal, caustic.direction);
            if (maxOf(e) > 0.0) {
                color += evalDiffuseIrradiance(m, e);
                float ndl = dot(g.geoNormal, caustic.direction);
                if (!plant && ndl > 0.0) {
                    caustic.irradiance = e / max(ndl, REFLECTOR_SPECULAR_MIN_COS);
                    caustic.angularSize = REFLECTOR_IMAGE_ANGULAR_SIZE;
                    directSpecular(m, g.normal, V, caustic, puddleVar, 1.0, specSum);
                }
            }
        }
#endif
    }
#endif

    // 環境光 (空・ブロックライト・GI)
    float ao = g.ao * indirect.a;
    SurfaceLights A = gatherSurfaceLights(sp, SL_SUN_NONE, SL_BLOCK_NONE, SL_SKY | SL_GI);
    vec3 skyAmbient = A.sky * aoMultiBounce(ao, m.albedo + m.f0 * m.metalness);
    vec3 blockLight = gatherSurfaceLights(sp, SL_SUN_NONE, SL_BLOCK_OPAQUE, 0u).block * mix(1.0, ao, AO_BLOCKLIGHT_WEIGHT);
    // 手の見える面は大抵カメラ (= 光源の反対側) を向くので直接光が当たらず真っ黒になる
    // 画面に貼り付いた小物なので、立ち位置のバニラのライトマップ相当を下限にする
    if (hand) blockLight = max(blockLight, blockLightmapFallback(g.lightmap.x));
    else blockLight += gatherSurfaceLights(sp, SL_SUN_NONE, SL_BLOCK_NONE, SL_HAND_FILL).handFill * ao;
#ifdef CAUSTIC_TRANSMISSION_LAMPS
    // 符号付きの補正で、足跡と元の照明の差があっても空や GI まで暗くしない
    if (minOf(blockLight + glassLampDelta) < 0.0) {
        vec3 handDiffuse = H.handMain.irradiance * max(dot(g.geoNormal, H.handMain.direction), 0.0)
                         + H.handOff.irradiance * max(dot(g.geoNormal, H.handOff.direction), 0.0);
        glassLampDelta = max(glassLampDelta, -(blockLight + handDiffuse));
    }
    blockLight += glassLampDelta;
#endif
    vec3 indirectLight = indirect.rgb * g.ao;
    if (A.giSky > 0.0) {
        // GI は幾何法線で張った半球なので、テクスチャ法線の凹凸は空の SH の向きによる差で戻す
        // (照度として足すのではなく、2 つの法線の SH の比を取るだけなので gatherSurfaceLights を通さない)
        float detail = luminance(getSkyIrradiance(g.normal)) / max(luminance(getSkyIrradiance(g.geoNormal)), 1e-6 * PHYSICAL_DARKEST);
        // ボクセルに入らない小物 (草・柵・エンティティ) の遮蔽は GTAO で足す。ブロックの遮蔽はレイが見ているので半分だけ
        indirectLight *= mix(1.0, clamp(detail, GI_NORMAL_DETAIL_MIN, GI_NORMAL_DETAIL_MAX) * mix(1.0, indirect.a, GI_SKY_GTAO_WEIGHT), A.giSky);
    }
    bool lava = readMaterialId(texel) == MAT_LAVA;
    if (lava) {
        /*
         * 溶岩の面は隣のセルの流体光源 (表面のアンカー) と floodfill に至近距離から照らされ、発光より何倍も明るくなって
         * AgX の肩で彩度が抜け、溶岩の滝が白っぽいサーモン色になった。見た目は発光に任せる
         */
        blockLight *= LAVA_RECEIVED_LIGHT;
        indirectLight *= LAVA_RECEIVED_LIGHT;
    }
    vec3 ambient = skyAmbient + blockLight + indirectLight + minAmbientIrradiance() * ao;
#ifdef FIREWORK_LIGHT
    // 花火の爆発の光 (lib/light/firework_light.glsl)。拡散と鏡面 (濡れた地面・金属の照り返し)
    // 遮蔽はスカイライトの近似なので、ほかの環境光と同じく AO を掛ける
    #ifdef SL_BLOCK_SPECULAR_EXTRA_TRACE
    if (fireworkLit) {
    #else
    if (hasFireworkLight()) {
        LightSample firework = evalFireworkLight(playerPos, g.lightmap.y);
        // 遮るものの裏を照らさない (lib/light/firework_shadow.glsl)。一人称の手は体のボクセルの中から辿るので掛けない
        if (!hand) firework = shadowFireworkLight(firework, playerPos, plant ? firework.direction : g.geoNormal, dither);
    #endif
        firework.irradiance *= ao;
        if (plant) color += evalDiffuseIrradiance(m, firework.irradiance * PLANT_LIGHT_NDOTL);
        else {
            float gain = SPECULAR_BLOCK_STRENGTH;
    #if RAY_BLOCK_REFLECTIONS > 0 && defined FIREWORK_GLOW
            // 今フレームの半透明の粒は deferred30 の後に来るので、光源を作ったフレームの印を読む
            if (!hand && m.perceptualRoughness < MIRROR_ROUGHNESS && fireworkLight.sparkDraw.w != 0u) gain *= FIREWORK_MIRROR_LOBE_SCALE;
    #endif
            color += directLight(m, g.normal, V, firework, puddleVar, 1.0, 1.0, gain, specSum);
        }
    }
#endif
    color += evalDiffuseIrradiance(m, ambient);

    vec3 glow = vec3(0.0);
    if (lava) color += lavaRadiance(g.albedo) * EMISSION_STRENGTH;
    else if (g.emission > 0.0) glow = visibleEmissionRadiance(g.albedo, g.emission, emissionGain(playerPos, g.geoNormal, g.materialId, hand));
    color += glow + specSum;
    float texelPx = SPARKLE_TEXEL_SIZE / max(waterFootprint(length(playerPos), abs(dot(g.geoNormal, V))), 1e-5);
    float texelGate = puddleWeight > 0.0 ? 1.0 : smoothstep(SPARKLE_TEXEL_PX.x, SPARKLE_TEXEL_PX.y, texelPx);
    float sparkle = hand ? 0.0 : luminance(sparkleExcess(specSum, getExposure())) * texelGate;
#ifdef EMISSION_GLARE
    // 発光の白飛び分も鏡面と同じく線形の短い履歴で TAA の外へ渡す。小さな炎は TAA の箱で潰れて滲みに届かない
    if (!hand) sparkle += visibleEmissionExcess(glow);
#endif
    // 鏡面の白飛び分を a = 1 + 割合で composite2 -> composite19 -> composite20 (TAA の後に足す) へ渡す
    outColor = vec4(hdrToStore(color), 1.0 + saturate(sparkle / max(luminance(color), 1e-6)));
}
