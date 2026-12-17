/*
 * composite22_a: 大きな前ボケで見えなくなった背景のうち、近くの模様を記録できた面だけを補う
 * 合焦面では口径のどこを通る光も同じ点から来る。中心の光線でその点を求め、通る口径の割合は fragment で掛ける
 */
#define IMG_BLOCKLIGHT_AUX
#define WATER_VOXEL_FACE_READ
#define TRACE_EMISSIVE_REFLECTION
#define DOF_TRACE_LANTERN
#define TRACE_DOF_BACKGROUND
//@include "/lib/buffers/surface_scratch.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/post/dof.glsl"
//@include "/lib/post/dof_background.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/sky/fog.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/surface/material_emission.glsl"
//@include "/lib/surface/visible_emission.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/light/light_def.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/surface/water_voxel_face.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_pane.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/common/glass_depth.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/post/post_constants.glsl"
#include "/lib/post/lens_presets.glsl"
#include "/lib/post/camera_exposure.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/post/camera.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/post/sampling.glsl"
#include "/lib/post/bloom.glsl"
#include "/lib/post/velocity.glsl"
#include "/lib/post/lens_optics.glsl"
#include "/lib/post/dof.glsl"
#include "/lib/post/dof_background.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/sky/atmosphere.glsl"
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
#include "/lib/sky/fog_template.glsl"
#include "/lib/sky/climate.glsl"
#include "/lib/sky/fog_styles.glsl"
#include "/lib/sky/fog.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/common/water_columns.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/light/water_lamp.glsl"
#include "/lib/surface/visible_emission.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/glass_transfer.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/water_refract.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/surface/material_emission.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

#if defined DOF && defined DOF_BACKGROUND_TRACE && RAY_VOXEL_FACE_TABLE
const float DOF_BACKGROUND_INSET = 0.01;
const vec2 DOF_BACKGROUND_GAP = vec2(0.25, 1.0);
const vec2 DOF_BACKGROUND_BLUR = vec2(2.0, 8.0);
const float DOF_BACKGROUND_MARGIN = 2.0;

// 同じ画面上の 16 点を全レイで使う。深度復元と色変換はワークグループにつき 1 回でよい
const int DOF_GRID = 4;
const int DOF_POINTS = DOF_GRID * DOF_GRID;
shared vec4 dofPositions[DOF_POINTS];
shared vec3 dofAlbedos[DOF_POINTS];
shared vec3 dofColors[DOF_POINTS];

void dofGatherPoint(int i) {
    dofPositions[i] = vec4(0.0);
    vec2 uv = (vec2(i % DOF_GRID, i / DOF_GRID) + 0.5) / float(DOF_GRID);
    ivec2 q = ivec2(uv * viewSize());
    if (texelFetch(TEX_DOF_LAYER, q, 0).a > 0.0) return;
    ivec2 p = LENS_WARP_TAA ? postSourceTexel(uv) : q;
    float depth = texelFetch(depthtex0, p, 0).r;
    if (depth >= 1.0 || depth < texelFetch(depthtex1, p, 0).r) return;
    dofPositions[i] = vec4(screenToPlayer(vec3((vec2(p) + 0.5) * texelSize(), depth)), 1.0);
    dofAlbedos[i] = srgbToLinear(texelFetch(colortex1, p, 0).rgb);
    dofColors[i] = hdrFromStore(texelFetch(colortex0, q, 0).rgb);
}

// 二次ヒットの拡散照明だけでは、主画像にある間接光や空の映り込みが欠ける。
// 同じ平面の見えている点から「色 = 照明 × 反射率 + 散乱光」を求める。模様や色そのものは借りない
vec3 dofSurfaceRadiance(vec3 player, vec3 normal, vec3 albedo, vec3 light, vec3 scatter) {
    const float tolerance = 0.15;
    const float regularizer = 0.0025;
    const float maxScatter = 0.06;
    vec3 sumA = vec3(0.0), sumAA = vec3(0.0), sumC = vec3(0.0), sumAC = vec3(0.0);
    float weight = 0.0;
    for (int i = 0; i < DOF_POINTS; i++) {
        // 座標を画面内で共有し、遮蔽の縁からの距離で照明の推定が飛ばないようにする
        vec4 pos = dofPositions[i];
        float delta = abs(dot(pos.xyz - player, normal));
        if (pos.w == 0.0 || delta >= tolerance) continue;
        float w = 1.0 - smoothstep(0.0, tolerance, delta);
        vec3 a = dofAlbedos[i];
        vec3 c = dofColors[i];
        sumA += w * a;
        sumAA += w * a * a;
        sumC += w * c;
        sumAC += w * a * c;
        weight += w;
    }
    vec3 predicted = albedo * light + scatter;
    if (weight == 0.0) return predicted;
    // 一色しか見えない時は傾きを二次ヒットの照明へ寄せる。別の光源の強い光を面全体に広げない
    vec3 variance = max(sumAA - sumA * sumA / weight, 0.0);
    vec3 slope = (sumAC - sumA * sumC / weight + regularizer * light) / (variance + regularizer);
    slope = clamp(slope, 0.5 * light, 2.0 * light);
    vec3 offset = clamp((sumC - sumA * slope) / weight, vec3(0.0), scatter + maxScatter * light);
    return mix(predicted, albedo * slope + offset, smoothstep(0.0, 3.0, weight));
}

#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
// バニラの側面 (6×7) を基準に、同じスプライトの蓋と取っ手に写す。実際の色は使用中のアトラスから読む
vec3 dofLanternRadiance(ivec3 cell, vec3 hit, vec3 normal, int block, uint part, float gain, vec3 fallback) {
    int slot = waterVoxelFaceCellBase(cell);
    if (slot < 0) return fallback;
    uvec2 data = waterVoxelFace.faces[slot].yz;
    vec2 lo = unpackUnorm2x16(data.x);
    vec2 extent = unpackUnorm2x16(data.y) - lo;
    if (any(lessThanEqual(extent, vec2(0.0))) || abs(normal.y) > 0.5) return fallback;
    vec3 local = hit - vec3(cell);
    if (isHangingLantern(block)) local.y -= LANTERN_HANGING_OFFSET;
    vec3 model = local / REFLECT_MODEL_UNIT;
    vec3 size = LANTERN_BODY_MAX - LANTERN_BODY_MIN;
    vec2 centered = model.xz - LANTERN_LIGHT_CENTER.xz / REFLECT_MODEL_UNIT;
    float u = normal.z * centered.x - normal.x * centered.y;
    vec2 texel = vec2(u + 0.5 * size.x, LANTERN_BODY_MAX.y - model.y);
    const vec2 handleOrigin = vec2(12.5, 10.0);
    if (part == DOF_LANTERN_HANDLE) texel = handleOrigin + vec2(u * (1.5 / DOF_HANDLE_HALF), -model.y);
    vec4 sprite = textureLod(waterTerrainAtlas, lo + extent * texel / size.xy, 0.0);
    vec3 albedo = srgbToLinear(sprite.rgb);
    // 反射と同じく、モデル面の平均でなく窓に光量を集める。取っ手は金具の反射色を使う
    const float windowGain = 2.1;
    const float handleGain = 14.0;
    const float capGain = 0.5;
    float emission = part == DOF_LANTERN_HANDLE ? handleGain * sprite.a
        : part == REFLECT_LIGHT_FRAME ? capGain : windowGain * estimateEmission(sprite.rgb, MAT_EMISSIVE_BLOCK);
#ifndef PHYSICAL_LIGHT_ACTIVE
    // 明るい前景で測光が変わると、暗所の窓の補正と発光の露出補正が重なる。通常の面発光の倍率まで戻す
    const float windowLimit = 0.37;
    emission *= clamp(windowLimit / (windowGain * getVisibleEmissionLuminance()), 1.0 / windowGain, 1.0);
#endif
    return visibleEmissionRadiance(albedo, emission, gain);
}
#endif

// 見えている不透明な立方体は深度から同じ面へ直接進める。角や部分形状はレイで確認する
bool dofVisibleFace(vec3 dir, vec3 point, out vec3 hit, out vec3 normal, out int block) {
    const float planeTolerance = 0.04;
    const float minSlope = 0.25;
    vec3 delta = round(point) - point;
    vec3 axes = vec3(lessThan(abs(delta), vec3(planeTolerance)));
    if (axes.x + axes.y + axes.z != 1.0) return false;
    float slope = dot(axes, dir);
    // すれすれの床は 2×2 の隅から中心に寄せただけで交差位置がずれ、面の継ぎ目が横線になる
    if (abs(slope) < minSlope) return false;
    normal = -sign(slope) * axes;
    hit = point + dir * (dot(axes, delta) / slope);
    ivec3 cell = ivec3(floor(hit - normal * VOXEL_HIT_INSET));
    if (!isInVoxelVolume(cell)) return false;
    block = fetchVoxelBlockId(cell);
    return isVoxelOpaque(block);
}

vec4 traceDofBackground(ivec2 base) {
    // 前景を 1 px 広げた層には、手や既に見えている背景の隣の画素もある。実際に近い点からだけ始める
    ivec2 screen = ivec2(viewSize());
    DofField field = dofField(base);
    ivec2 p = field.sourceTexel;
    float depth = texelFetch(depthtex0, p, 0).r;
    if (dofIsHand(p, depth)) return vec4(0.0);
    // 透明なガラスの芯で表面の深度と奥の深度を混ぜると、枠との境でだけ復元が切れる
    float sceneDepth = dofDepth(p, depth);
    bool visibleSky = sceneDepth >= 1.0;
    float z = dofDistance(sceneDepth);
    // 合焦面では前景の抜きの内外に同じ面を張る。可視側を生の画素に切り替えると照明と標本位置の差が線になる
    // 交差する草の奥の板も前景層に入っている。中心の深度や CoC で復元率を落とすとその板の形が残る
    bool foreground = z < DOF_TRACE_DISTANCE.y && texelFetch(TEX_DOF_LAYER, base, 0).a > 0.0;
    bool visibleSurface = !visibleSky && !foreground;
    if (visibleSurface && sceneDepth != texelFetch(depthtex1, p, 0).r) return vec4(0.0);
    float confidence = 1.0;
    vec2 uv = min(vec2(p) + 1.0, vec2(screen) - 0.5) * texelSize();
    // 半解像度の光線は 2×2 の中心を通る。隅の深度で空と灯具を決めると、ジッターで発光が 1 px はみ出す
    vec4 depths = textureGather(depthtex1, uv);
    bool skyEdge = any(greaterThanEqual(depths, vec4(1.0))) && any(lessThan(depths, vec4(1.0)));
    bool skyOnly = visibleSky && !skyEdge;
    vec3 ray = screenToView(vec3(uv, 0.5));
    vec3 dir = normalize(viewToPlayerDir(ray));
    // 通常の DDA は最初の立方体を飛ばす。出口の先から始めると隣接する奥のブロックも飛ばしてしまう
    // 発光モデルには反射用の始点セルの判定もある。手前の光源の蓋や取っ手を自分の背後に再度拾わない
    // 手前の床まで前景層に入る場合、床の深度から始めると床の下に隠れた窓を復元してしまう
    float startDepth = DOF_TRACE_DISTANCE.x;
    vec3 front = viewToPlayer(ray * (startDepth / -ray.z));
    vec3 origin = playerToVoxel(front + dir * DOF_BACKGROUND_INSET);
    // 近くの床の中から次のセルを探すと、継ぎ目を境に空と床が切り替わる。床の向こうは合焦した背景ではない
    ivec3 startCell = ivec3(floor(origin));
    if (foreground && isInVoxelVolume(startCell) && isVoxelOpaque(fetchVoxelBlockId(startCell))) return vec4(0.0);
    vec3 hit, normal;
    int block;
    float limit = minOf((vec3(WATER_FACE_SIZE) * 0.5) / max(abs(dir), vec3(1e-5)));
    bool found = visibleSurface && !skyEdge && z < limit && dofVisibleFace(dir, playerToVoxel(viewToPlayer(ray * (z / -ray.z))), hit, normal, block);
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
    uint part = REFLECT_LIGHT_NONE;
    if (found) {
        if (getBlockLightIndex(block) != LIGHT_NONE) part = REFLECT_LIGHT_BOX;
    } else if (!skyOnly) {
        found = traceReflectionVoxelRay(origin, dir, limit, true, part, hit, normal, block);
    }
#else
    if (!found && !skyOnly) found = traceVoxelRay(origin, dir, limit, hit, normal, block);
#endif
    if (!found) {
#ifdef HAS_SKY
        // 空の見える側まで同じ雲を使う。輪郭の位置で TAA 済みの空と直接読んだ雲を切り替えない
        // 下向きは同じ高さで空が見えている時だけ。上の空から下の森へ広げない
        if (isEyeInWater == 0 && (visibleSky || skyEdge || (!visibleSurface && dofOpenSky()))) {
            // 見下ろした森では描画距離で切れた地形も深度が空になる。地平線より下を横の空で置き換えない
            const float horizonFade = 0.2;
            const float horizonStart = 0.07;
            float forwardY = viewToPlayerDir(vec3(0.0, 0.0, -1.0)).y;
            // 地平線より上でも空の寄与を落とすと、柱と空の境で原画の混合率が跳ねて前ボケに縦線が残る
            confidence *= max(smoothstep(-horizonFade, -horizonStart, forwardY), smoothstep(-horizonStart, 0.0, dir.y));
            if (confidence <= 0.0) return vec4(0.0);
            vec4 clouds = getCloudLayer(p);
            vec3 sky = renderSky(dir, vec3(0.0)) * clouds.a + clouds.rgb;
            return vec4(hdrToStore(sky * confidence), confidence);
        }
#endif
        return vec4(0.0);
    }
    if (block == BLOCK_LEAVES) return vec4(0.0);
    vec3 player = voxelToPlayer(hit);
    // 画面にだけ写る物体の背後を透かさない
    if (visibleSurface && !skyEdge && abs(-playerToView(player).z - z) > DOF_BACKGROUND_GAP.x) return vec4(0.0);
    float margin = minOf(vec3(WATER_FACE_SIZE) * 0.5 - abs(player));
    confidence *= smoothstep(0.0, DOF_BACKGROUND_MARGIN, margin)
        * smoothstep(DOF_BACKGROUND_GAP.x, DOF_BACKGROUND_GAP.y, distance(front, player));
    // 背景自身の円盤が大きいと中心の 1 本では足りない。面の模様を足跡で均し、画面の積分へ戻す
    float blur = abs(dofSignedCoc(field, -playerToView(player).z, dofNearLimit()));
    confidence *= 1.0 - smoothstep(DOF_BACKGROUND_BLUR.x, DOF_BACKGROUND_BLUR.y, blur * REFERENCE_HEIGHT / viewHeight);
    if (confidence <= 0.0) return vec4(0.0);
    ivec3 cell = ivec3(floor(hit - normal * VOXEL_HIT_INSET));
    // 反射用のレイは水を通り抜ける。水底を合焦した水面の代わりに描かない
    ivec3 neighbor = cell + ivec3(normal);
    if (isInVoxelVolume(neighbor) && fetchVoxelHasWaterSurface(neighbor)) return vec4(0.0);
    float dist = length(player);
    float footprint = 2.0 * max(blur, 1.0) * dist * texelSize().y / (gbufferProjection[1][1] * max(dot(-dir, normal), 0.05));
    vec3 albedo;
    float sky;
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
    // 灯具と壁が同一平面に並ぶ時は、2 px の足跡が隣の面を覆う分も含める
    // 発光と反射は別々に評価し、混ぜたアルベドから枠を発光させない
    float glowShare = 1.0;
    vec3 edgeGlow = vec3(0.0);
    vec3 local = hit - vec3(cell) - 0.5;
    vec3 edge = 0.5 - abs(local) + abs(normal);
    float gap = minOf(edge);
    const float maxEdgeFootprint = 0.125;
    bool hasFace = false;
    bool luminous = part == REFLECT_LIGHT_BOX;
    ivec3 faceCell = cell;
    vec3 faceHit = hit;
    int faceBlock = block;
    int lamp = LIGHT_NONE;
    // 同じアトラスの復号と補間を二重に展開しない。隣の面が必要な時だけ 2 回目を読む
    for (int face = 0; face < 2; ++face) {
        vec3 color;
        float faceSky;
        if (!readWaterVoxelFace(faceCell, faceHit, normal, footprint, faceBlock, color, faceSky)) break;
        if (face == 1) {
            float across = 0.5 - gap / footprint;
            glowShare = luminous ? 1.0 - across : across;
            vec3 source = luminous ? albedo : color;
            float emission = estimateEmission(linearToSrgb(source), MAT_EMISSIVE_BLOCK);
            edgeGlow = visibleEmissionRadiance(source, emission, emissionKindGain(getLightDef(lamp).info.x));
            if (luminous) {
                albedo = color;
                sky = faceSky;
            }
            break;
        }
        hasFace = true;
        albedo = color;
        sky = faceSky;
        if (footprint >= maxEdgeFootprint || gap >= 0.5 * footprint || !isVoxelOpaque(block)) break;
        int axis = gap == edge.x ? 0 : gap == edge.y ? 1 : 2;
        ivec3 stepCell = ivec3(0);
        stepCell[axis] = int(sign(local[axis]));
        faceCell = cell + stepCell;
        faceBlock = unpackVoxelBlockId(readVoxelBlock(faceCell));
        int otherLight = getBlockLightIndex(faceBlock);
        lamp = luminous ? getBlockLightIndex(block) : otherLight;
        if (lamp == LIGHT_NONE || (luminous && otherLight != LIGHT_NONE)
                || !isVoxelOpaque(faceBlock) || (getLightDef(lamp).info.x & LIGHT_FLAG_FACING) != 0u) break;
        faceHit = hit + vec3(stepCell) * (0.5 * gap + 0.25 * footprint);
    }
    // 点灯した小物は単位面の UV を持たない。反射と同じ発光部の形で、円盤に隠れた光を復元する
    if (part != REFLECT_LIGHT_NONE && glowShare == 1.0) {
        int lightIndex = getBlockLightIndex(block);
        LightDef def = getLightDef(lightIndex);
        vec3 glow;
        // 面がある箱は主画像と同じテクスチャで光らせる。反射用の粗い発光率の格子を合焦面に出さない
        if (hasFace && part == REFLECT_LIGHT_BOX && (def.info.x & LIGHT_FLAG_FACING) == 0u) {
            float emission = estimateEmission(linearToSrgb(albedo), MAT_EMISSIVE_BLOCK);
            glow = visibleEmissionRadiance(albedo, emission, emissionKindGain(def.info.x));
        } else {
            vec3 baseColor = readVoxelAlbedo(readVoxelBlock(cell), block, normal);
            glow = emissiveShapeRadiance(block, lightIndex, def, part, hit - vec3(cell) - 0.5, normal, baseColor);
            if (lightIndex >= LIGHT_LANTERN && lightIndex <= LIGHT_COPPER_LANTERN) {
                glow = dofLanternRadiance(cell, hit, normal, block, part, emissionKindGain(def.info.x), glow);
            }
        }
        return vec4(hdrToStore(glow * confidence), confidence);
    }
#else
    bool hasFace = readWaterVoxelFace(cell, hit, normal, footprint, block, albedo, sky);
#endif
    if (!hasFace) return vec4(0.0);
    vec3 light = shadeSecondaryHit(player, normal, vec3(1.0), sky, false);
    // 既に空中遠近を掛けた画面と混ぜるため、前景の距離でなく奥の面までの散乱を含める
    vec3 transmission, scatter;
    reflectionFogTermsSky(vec3(0.0), dir, 0.0, dist, transmission, scatter);
    vec3 color = dofSurfaceRadiance(player, normal, albedo, light * transmission, scatter);
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
    if (glowShare < 1.0) color = mix(color, edgeGlow, glowShare);
#endif
    return vec4(hdrToStore(color * confidence), confidence);
}
#endif

void main() {
#if defined DOF && defined DOF_BACKGROUND_TRACE && RAY_VOXEL_FACE_TABLE
    ivec2 low = ivec2(gl_GlobalInvocationID.xy);
    // 半解像度 8×8 は前景の到達タイル 1 個に対応。端の画面外スレッドも同期まで参加する
    ivec2 tile = ivec2(gl_WorkGroupID.xy) + ivec2(0, dofTileCount().y);
    if (texelFetch(TEX_DOF_TILES, tile, 0).r <= DOF_TRACE_REACH.x * viewHeight) {
        if (all(lessThan(low * 2, ivec2(viewSize())))) imageStore(STORE_DOF_BACKGROUND, low, vec4(0.0));
        return;
    }
    if (gl_LocalInvocationIndex < uint(DOF_POINTS)) dofGatherPoint(int(gl_LocalInvocationIndex));
    barrier();
    if (any(greaterThanEqual(low * 2, ivec2(viewSize())))) return;
    // ガラスの反射と共用なので、無効な点にも 0 を書く
    imageStore(STORE_DOF_BACKGROUND, low, traceDofBackground(low * 2));
#endif
}
