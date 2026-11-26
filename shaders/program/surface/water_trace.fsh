/*
 * composite1: 水面の光線を辿る部分。屈折先の色と水の中の経路長 (colortex14。ブルームより前の空き)、上向きの水面の太陽の可視率と屈折先の白飛び分
 * (STORE_WATER_SUNVIS)、水と不透明面のフル解像度の鏡面 SSR (STORE_SURFACE_MIRROR) を書き、半透明の合成 (composite2) が読む
 * 後の 2 つは deferred だけで使う image を composite1 -> 2 の間だけ借りる (lib/buffers/slots.glsl)。colortex の枚数を 16 に収めるため
 * surface モジュール (lib/surface)
 *
 * 屈折 (WATER_REFRACTION 1 = 屈折方向に水深分進めて投影 + 深度検証, 2 = 屈折方向のレイマーチ)
 * 上から見た水面の屈折の方式 (WATER_REFRACTION_MODE): A = 波で曲がった分だけ / B = 屈折のまま画面の端で弱める /
 * D = 屈折のまま、画面に無い屈折先はボクセルで辿る (水底が浅く見える)
 * 側面 (滝・水槽): 水の厚みはボクセルで水を出る所まで / 出る面で空気へもう一度屈折
 *
 * 合成と別のパスにするのは、光線を辿る処理と影は深度の読みを待つ時間が長く、同時に動くワープの数で速さが決まるため。
 * 合成のシェーダーに入ると、レジスタの数が合成の重い経路 (影・きらめき・光源のトレース) で決まってワープが減り、
 * 水の画素の全部の処理が何倍も遅くなっていた
 * 水の奥の半透明の層 (水より先に描かれたガラスなど) も屈折した位置から読み直し、colortex4 を書き直す (refractBehindLayer)
 * 水でない画素は colortex4 をそのまま写し、colortex14 はガラスのフル解像度の鏡面 SSR に使う
 */
// このプログラムで書く image (lib/buffers/images.glsl。宣言は 8 個まで)
#define IMG_GI_RAW
#define IMG_BLOCKLIGHT_RAW
//@include "/lib/common/common.glsl"
//@include "/lib/surface/surface.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/surface/screen_trace.glsl"
//@include "/lib/surface/reflection.glsl"
//@include "/lib/surface/composite_specular.glsl"
//@include "/lib/surface/water_shading.glsl"
//@include "/lib/surface/water_self.glsl"
//@include "/lib/light/entity_tri.glsl"
//@include "/lib/light/hand_light.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/sky/beacon_beam.glsl"
#ifdef FIREWORK_LIGHT
    //@include "/lib/surface/firework_reflection.glsl"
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
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_space.glsl"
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
#include "/lib/light/light_def.glsl"
#include "/lib/light/light_table_data.glsl"
#include "/lib/light/light_table.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_pane.glsl"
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
#include "/lib/surface/screen_trace.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/surface/reflection.glsl"
#include "/lib/surface/composite_specular.glsl"
#include "/lib/surface/water_shading.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/sky/beacon_beam_shape.glsl"
#include "/lib/sky/beacon_beam.glsl"
#ifdef FIREWORK_LIGHT
    #include "/lib/buffers/firework_light.glsl"
    #include "/lib/light/firework_light.glsl"
    #include "/lib/surface/firework_reflection.glsl"
#endif
// END GENERATED includes

/* RENDERTARGETS: 14,4 */
layout(location = 0) out vec4 outRefraction;
// 半透明の色 (TEX_TRANSLUCENT) を書き直す。水の画素だけ奥の層を屈折した位置から読み直し、他はそのまま写す
// (書く colortex は読む側と入れ替わるので、捨てた画素は古い中身になる。合成は全画素で読むため discard しない)
layout(location = 1) out vec4 outTranslucent;

// 奥の層の不透明度がこれより 1 に近いと、手前の層を割り出す割り算が fp16 の刻みで崩れる (その時は奥がほぼ見えないので手前の a を 0 とみなす)
const float WATER_BEHIND_MAX_ALPHA = 0.99;

/*
 * colortex4 = 手前の層 over 奥の層 (TEX_WATER_BEHIND) から手前の層を割り出し、奥の層を屈折した位置の値 (behindRefr) に差し替える
 * 手前の層は水より後に描かれた物 (雨・パーティクル・WATER_TEXTURE、水中から見た水面の F の覆い)。屈折させずに残す
 * 奥の層を屈折先の色 (outRefraction) に入れると合成の吸収が水底までの長さで掛かり、浅いガラスまで暗く沈むので、colortex4 の側で入れ替える
 */
vec4 refractBehindLayer(vec4 translucent, vec4 behindHere, vec4 behindRefr) {
    vec4 front = vec4(0.0);
    if (behindHere.a < WATER_BEHIND_MAX_ALPHA) {
        front.a = saturate(1.0 - (1.0 - translucent.a) / (1.0 - behindHere.a));
    }
    front.rgb = max(translucent.rgb - behindHere.rgb * (1.0 - front.a), 0.0);
    return front + behindRefr * (1.0 - front.a);
}

/*
 * 奥の層は水底より手前にあるので、水底の屈折先 (水底の深さで投影した UV) で読むと別の所を読む。水面のすぐ下の氷は、深い海では
 * 水底の屈折先がずっと先 (画面の外・ボクセルの色) になって読めず、沈んだ所が消えていた。屈折した光線をボクセルで辿り、
 * 最初に入る半透明のブロック (氷・ガラス・板ガラス・スライム・ハチミツ) の点を画面へ投影して、そこで奥の層を読む
 * 確かめ方: 深い海に半分浸かった氷と沈んだ氷を水の上から斜めに見て、水の中の部分が見え、波で揺れるか
 * 戻り値 1 = 当たり (hitPlayer), 0 = 先に形のあるブロック (水底) に入った, 2 = maxDist までに無い, -1 = ボクセルの範囲外
 */
const float WATER_BEHIND_TRACE_DISTANCE = 16.0;  // 奥の層を探す最大距離 (ブロック)。これより深いガラスは水底の屈折先で読む
const int WATER_BEHIND_TRACE_STEPS = 48;         // 斜めの光線は 1 ブロックで 3 セルまで通る
const float WATER_BEHIND_HIT_INSET = 0.02;       // 当たりの面からセルの内側へ入れる長さ (投影した画素がそのブロックの面に乗るように)

bool isWaterBehindLayerBlock(int id) {
    return isTintBlock(id) && id != BLOCK_WATER && id != BLOCK_WATER_FLOWING;
}

int traceWaterBehindLayer(vec3 surfPlayer, vec3 dir, float maxDist, out vec3 hitPlayer) {
    hitPlayer = surfPlayer;
    vec3 o = playerToVoxel(surfPlayer + dir * (0.02 + length(surfPlayer) * 0.002));
    ivec3 cell = ivec3(floor(o));
    if (!isInVoxelVolume(cell)) return -1;
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 fr = o - vec3(cell);
    vec3 tMax = mix(fr, 1.0 - fr, vec3(greaterThan(stepDir, ivec3(0)))) * tDelta;
    float tEnter = 0.0;
    for (int i = 0; i < WATER_BEHIND_TRACE_STEPS; i++) {
        if (tEnter >= maxDist) return 2;
        int id = unpackVoxelBlockId(readVoxelBlock(cell));
        float tLeave = minOf(tMax);
        if (isWaterBehindLayerBlock(id)) {
            // 板ガラスはセルの中ほどにあるので、セルを通る区間の中点
            bool pane = id == BLOCK_GLASS_PANE || (id >= BLOCK_STAINED_GLASS_PANE && id < BLOCK_STAINED_GLASS_PANE + 16);
            float t = pane ? 0.5 * (tEnter + tLeave) : min(tEnter + WATER_BEHIND_HIT_INSET, tLeave);
            hitPlayer = voxelToPlayer(o + dir * t);
            return 1;
        }
        if (isVoxelOpaque(id) || (id >= BLOCK_SLAB_BOTTOM && id < 400)) return 0;
        tEnter = tLeave;
        if (tMax.x == tLeave) { cell.x += stepDir.x; tMax.x += tDelta.x; }
        else if (tMax.y == tLeave) { cell.y += stepDir.y; tMax.y += tDelta.y; }
        else { cell.z += stepDir.z; tMax.z += tDelta.z; }
        if (!isInVoxelVolume(cell)) return -1;
    }
    return 2;
}

/*
 * 辿る前の見積もり: 奥の層 (TEX_WATER_BEHIND の a) がその画素・水底の屈折先・屈折した光線の画面上の線のどこにも無ければ、
 * 辿っても当たらない (当たる点はその線の上で、そこに奥の層が描かれている)。奥の層の無い水の画素は辿りを飛ばし、海だけの画面は辿らない
 * 線の上は間引いて読み (位置を画素ごと・フレームごとにずらす)、細い板ガラスなどを見落とす画素は TAA でならされる
 */
const int WATER_BEHIND_PROBE_TAPS = 10;
const float WATER_BEHIND_PROBE_NEAR = 0.1;  // 画面へ投影できる最も近い点 (ブロック)。カメラの後ろへ伸びる線を手前で止める

bool waterBehindLayerNearby(vec3 surfView, vec3 dir, float maxDist, vec2 floorUv, float dither) {
    if (texture(TEX_WATER_BEHIND, texcoord).a > 0.0 || texture(TEX_WATER_BEHIND, floorUv).a > 0.0) return true;
    vec3 endView = surfView + playerToViewDir(dir) * maxDist;
    if (endView.z > -WATER_BEHIND_PROBE_NEAR) {
        float s = (-WATER_BEHIND_PROBE_NEAR - surfView.z) / (endView.z - surfView.z);
        endView = mix(surfView, endView, clamp(s, 0.0, 1.0));
    }
    vec2 delta = viewToScreen(endView).xy - texcoord;
    vec2 room = mix(texcoord, 1.0 - texcoord, step(0.0, delta));
    vec2 reach = room / max(abs(delta), vec2(1e-6));
    delta *= min(1.0, min(reach.x, reach.y));
    for (int i = 0; i < WATER_BEHIND_PROBE_TAPS; i++) {
        if (texture(TEX_WATER_BEHIND, texcoord + delta * ((float(i) + dither) / float(WATER_BEHIND_PROBE_TAPS))).a > 0.0) return true;
    }
    return false;
}

#if REFLECTIONS > 0
/*
 * 鏡面の物の映り込みはフル解像度で辿り直す。composite.csh の半分の解像度を 2x2 で伸ばすと輪郭がぼけて角張る
 * 氷は粗さが MIRROR_ROUGHNESS 以上なので対象外。空・画面外・ボクセルの当たりは合成が半分の解像度から引く
 */
vec4 traceSolidMirror(float depth, float dither, bool glass, vec3 normal, vec3 geoNormal, float blockLm, bool puddle) {
    vec3 viewPos = screenToView(vec3(texcoord, depth));
    vec3 playerPos = viewToPlayer(viewPos);
    float dist = length(playerPos);
    vec3 V = -playerPos / max(dist, 1e-4);
    // composite.csh と同様、幾何面の上に向けないと隣の床を映してちらつく
    vec3 Ng = dot(geoNormal, V) < 0.0 ? -geoNormal : geoNormal;
    vec3 N = glass ? Ng : frontFacingNormal(normal, V, REFLECT_MIN_NOV);
    vec3 R = reflect(-V, N);
    if (!glass) {
        float e = dot(R, Ng);
        R = normalize(R + Ng * (max(abs(e), REFLECT_MIN_ELEVATION) - e));
    }
    float reach = mirrorTraceDistance();
    vec4 hit = traceReflectionHit(viewPos, playerPos, Ng, R, dist, reach, !glass, false, dither);
    bool beam = hasBeaconBeams();
#ifdef FIREWORK_LIGHT
    bool firework = hasFireworkLight();
#else
    const bool firework = false;
#endif
    float len = reach;
    vec4 mirror = vec4(0.0);
    if (hit.w > 0.5) {
        if (glass || puddle || beam || firework) len = distance(screenToPlayer(vec3(hit.xy, textureLod(depthtex1, hit.xy, 0.0).r)), playerPos);
        vec3 radiance = reflectionHitRadiance(hit.xy);
#if REFLECTIONS >= 2
        if ((glass || puddle) && dist < REFLECT_LIGHT_RECEIVER_RANGE) {
            bool placed = emissiveReflectionReceiver(dist, blockLm);
            bool dynamicLight = false;
    #ifdef ENTITY_LIGHTS
            dynamicLight = !glass && frameData.entityReflectionCount != 0u;
    #endif
            if (placed || dynamicLight) {
                // composite.csh が光源のローブを像へ渡す面・距離とそろえないと、重ねた SSR の像だけ暗くなる
                float gain = emissiveImageGain(fresnelDielectric(saturate(dot(N, V)), glass ? GLASS_IOR : WATER_IOR));
                radiance *= emissiveScreenImageGain(ivec2(hit.xy * viewSize()), gain, len, placed, dynamicLight);
            }
        }
#endif
        // composite19 が掛けるのはカメラから反射面まで。ガラスは反射先までの空中遠近も掛ける
        if (glass && isEyeInWater == 0) {
            vec3 T, S;
            reflectionFogTermsSky(playerPos, R, dist, len, T, S);
            radiance = radiance * T + S;
        }
        mirror = vec4(radiance, 1.0) * hit.z;
    }
    if (beam) mirror.rgb += evalBeaconReflection(playerPos, R, len, dist);
#ifdef FIREWORK_LIGHT
    if (firework) {
        vec4 sparks = fireworkSparksBefore(playerPos, R, len);
        mirror = mirror * (1.0 - sparks.a) + sparks;
    }
#endif
    return mirror;
}
#endif

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
    float d0 = texelFetch(depthtex0, texel, 0).r;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    vec3 nT;
    vec2 lmT;
    int matT;
    decodeTranslucentData(texelFetch(colortex5, texel, 0), nT, lmT, matT);
    vec4 translucent = texelFetch(TEX_TRANSLUCENT, texel, 0);
    outTranslucent = translucent;
    bool hasSurface = d0 < d1 && !isHandDepth(d0) && isReflectiveTranslucent(matT);
    bool water = hasSurface && matT == MAT_WATER;
    float dither = interleavedGradientNoise(gl_FragCoord.xy, frameCounter);
    outRefraction = vec4(0.0);
#if REFLECTIONS > 0
    // 合成は水の奥の不透明面の環境鏡面を読まないので、水と不透明面で同じ image を使える
    if (!water) {
        bool glass = hasSurface && translucentRoughness(matT) < MIRROR_ROUGHNESS;
        bool opaque = d1 < 1.0 && !isHandDepth(d1);
        // 窓越しの鏡は反射が 2 層ある。SSR の展開を共有し、ガラスの結果だけ水の屈折と排他の colortex14 に置く
        for (int layer = glass ? 0 : 1; layer <= int(opaque); layer++) {
            vec3 n = nT;
            vec3 ng = nT;
            float blockLm = lmT.x;
            bool puddle = false;
            if (layer == 1) {
                GBufferData g = readGBuffer(texel);
                if (1.0 - g.smoothness >= MIRROR_ROUGHNESS) break;
                n = g.normal;
                ng = g.geoNormal;
                blockLm = g.lightmap.x;
    #if REFLECTIONS >= 2
                float pomShadow, wetness;
                readSurfaceExtra(texel, pomShadow, wetness);
                puddle = wetness >= 0.5;
    #endif
            }
            vec4 mirror = hdrToStore(traceSolidMirror(layer == 0 ? d0 : d1, dither, layer == 0, n, ng, blockLm, puddle));
            if (layer == 0) outRefraction = mirror;
            else imageStore(STORE_SURFACE_MIRROR, texel, mirror);
        }
    }
#endif
    if (!hasSurface) return;
    vec3 surfView = screenToView(vec3(texcoord, d0));
    vec3 surfPlayer = viewToPlayer(surfView);
    float dist = length(surfPlayer);
    vec3 V = -surfPlayer / max(dist, 1e-4);
    // 表裏は合成 (composite2) と同じく面の向きで決める
    vec3 faceRef = !water ? nT : abs(nT.y) >= 0.5 ? vec3(0.0, sign(nT.y), 0.0) : waterSideFaceNormal(nT);
    vec3 N = dot(faceRef, V) < 0.0 ? -nT : nT;
    bool below = isEyeInWater == 1;
    bool side = abs(N.y) < 0.5;
    // ガラスの PCSS もここで求め、composite2 に影マップのトレースを展開させない
    vec3 sunVis = vec3(0.0);
    if (!water || (!below && !side)) {
        sunVis = surfaceSunVisibility(surfPlayer, water ? vec3(0.0, 1.0, 0.0) : N, lmT.y, dither);
    }
    if (!water) {
        imageStore(STORE_WATER_SUNVIS, texel, vec4(sunVis, 0.0));
        return;
    }
    vec3 floorPlayer = screenToPlayer(vec3(texcoord, d1));
    float eta = below ? 1.0 / WATER_IOR : WATER_IOR;
    vec3 faceN = side ? waterSideFaceNormal(N) : vec3(0.0, 1.0, 0.0);
    vec3 refrDir = refract(-V, N, 1.0 / eta);
    bool refracts = dot(refrDir, refrDir) > 0.5;

    // 側面から入った光が水を出る所 (水の厚み)
    vec3 exitOutward = vec3(0.0);
    float exitDist = -1.0;
    // 面のすぐ内側 (水のセル)。深度の精度の分だけ遠いほど深く入れる
    vec3 insidePlayer = surfPlayer - faceN * (0.01 + dist * 0.002);
    if (!below && side && refracts) exitDist = waterExitDistance(insidePlayer, refrDir, exitOutward);

    vec2 refrUv = texcoord;
    float pathLen = d1 >= 1.0 ? WATER_SKY_PATH : distance(floorPlayer, surfPlayer);
    if (exitDist > 0.0) pathLen = min(pathLen, exitDist);
    vec3 behind = vec3(0.0);
    float behindExcess = 0.0;  // 屈折の先の白飛び分の輝度 (ボクセルで辿った水底は持たない)
    bool refrDone = false;  // 方式 D で屈折先の色と経路長が決まった
    // 奥の半透明の層 (TEX_WATER_BEHIND) を読む位置と重み。ボクセルで辿った屈折先は画面の外なので、画面の像の重みの分だけ
    vec2 behindUv = texcoord;
    float behindW = 1.0;
    // 水底の屈折先と同じ向き (方式 D は屈折した向き、A / B は曲げた向き)。0 なら屈折させない
    vec3 behindDir = vec3(0.0);
#if WATER_REFRACTION >= 1
    /*
     * 全反射 (屈折の向きが無い) の画素は合成でフレネルが 1 になり屈折先を使わない。合成はフレネルが 1 の画素の屈折先を
     * 読まないので、ここでは屈折の向きがあれば求める
     */
    if (refracts) {
        bool checkHeight = !below && N.y > 0.5;
        vec3 flatRefr = refract(-V, vec3(0.0, 1.0, 0.0), 1.0 / eta);
    #if WATER_REFRACTION_MODE == 2
        /*
         * 方式 D: 上から見た水面は屈折した向きそのもので水底を探す。平らな水面でも視線は水へ入ると下へ折れるので、
         * 水底は手前 (画面の下側) にずれて浅く見える。画面の像で見つかればその色、画面の外・手前の物の陰・岸の水面より上を
         * 指した時はボクセルで辿った水底 (waterRefractVoxel)。画面の端に近い屈折先はボクセルの色へ溶かす
         * 経路長は屈折した光線に沿った水底までの実際の長さ
         */
        if (checkHeight) {
            vec3 refrViewD = playerToViewDir(refrDir);
            vec2 sUv = texcoord;
            bool sValid = false;
        #if WATER_REFRACTION == 2
            vec4 hitD = traceScreenRay(surfView, refrViewD, WATER_REFRACT_D_DISTANCE, WATER_REFRACT_STEPS, dither);
            sValid = hitD.w > 0.5;
            sUv = hitD.xy;
        #else
            // 水底が平らだとして、まっすぐ見た水底の高さまで屈折した向きに進めて投影する (外れは下の光線との距離で落とす)
            float depthBelow = d1 >= 1.0 ? WATER_REFRACT_D_DISTANCE : max(surfPlayer.y - floorPlayer.y, 0.0);
            sUv = viewToScreen(surfView + refrViewD * min(depthBelow / max(-refrDir.y, 0.05), WATER_REFRACT_D_DISTANCE)).xy;
            sValid = true;
        #endif
            float sPath = WATER_SKY_PATH;
            if (sValid) sValid = refractionInWater(sUv, d0, surfPlayer.y, true);
            if (sValid) {
                float ds = texture(depthtex1, sUv).r;
                if (ds < 1.0) {
                    // 画面の点が屈折した光線の上にあるか (投影の平らな水底の仮定が外れた所・手前の物を拾わない)
                    vec3 rel = screenToPlayer(vec3(sUv, ds)) - surfPlayer;
                    float along = dot(rel, refrDir);
                    sValid = along > 0.0 && length(rel - refrDir * along) < WATER_REFRACT_D_MATCH * (1.0 + dist * 0.01);
                    sPath = length(rel);
                }
            }
            float wS = sValid ? waterRefractScreenWeight(texcoord, sUv) : 0.0;
            vec3 vColor = vec3(0.0);
            float vPath = WATER_SKY_PATH;
            if (wS < 1.0 && waterRefractVoxel(surfPlayer, refrDir, floorPlayer, d1, lmT.y, vColor, vPath)) {
                vec4 sColor = wS > 0.0 ? hdrFromStore(texture(colortex0, sUv)) : vec4(0.0);
                behind = mix(vColor, sColor.rgb, wS);
                behindExcess = behindSparkle(sColor) * wS;
                pathLen = mix(vPath, sPath, wS);
                behindUv = sUv;
                behindW = wS;
                behindDir = refrDir;
                refrDone = true;
            } else if (sValid) {
                // ボクセルの範囲外 (遠景): 画面の像は 1 対 1 の対応なので端でも引き伸ばされない
                vec4 sColor = hdrFromStore(texture(colortex0, sUv));
                behind = sColor.rgb;
                behindExcess = behindSparkle(sColor);
                pathLen = sPath;
                behindUv = sUv;
                behindDir = refrDir;
                refrDone = true;
            }
            // どちらも無ければ方式 A で写す
        }
    #endif
        if (!refrDone) {
            /*
             * 方式 A: 上から見た水面は、波で曲がった分だけを画面へ写す。平らな水面でも視線は水へ入ると下へ折れ、水底は
             * 画面の下側 (手前) へ大きくずれる。画面の下端ではそのずれが画面の外を指し、映っていない所を描けずに
             * 端の画素を寄せ直した帯が引き伸ばされて縞に並ぶ。平らな水面の分 (見かけの浅さ) は落として水底を
             * 見えている位置のまま波で歪ませ、吸収の経路長だけ屈折した向きの物理的な長さ (水深 / cos) で測る
             * 方式 B: 屈折した向きそのままで写し、画面の端へ近いほどずれを弱める (softClampRefractUv)
             * 水中から見上げた時 (スネルの窓) と側面の水は、どの方式でも屈折した向きそのもの
             */
    #if WATER_REFRACTION_MODE == 1
            vec3 bendDir = refrDir;
    #else
            vec3 bendDir = checkHeight ? normalize(-V + (refrDir - flatRefr)) : refrDir;
    #endif
            vec3 refrView = playerToViewDir(bendDir);
            behindDir = bendDir;
            bool found = false;
    #if WATER_REFRACTION == 2
            // 水を出る所が分かった側面は下の板の近似で写す (屈折した向きのまま奥まで辿ると、薄い滝の向こうが厚い水のように大きくずれる)
            if (exitDist <= 0.0) {
                vec4 hit = traceScreenRay(surfView, refrView, WATER_REFRACT_MAX_DISTANCE * 4.0, WATER_REFRACT_STEPS, dither);
                if (hit.w > 0.5 && refractionInWater(hit.xy, d0, surfPlayer.y, checkHeight)) {
                    refrUv = hit.xy;
                    found = true;
                }
            }
    #endif
            if (!found) {
                // 曲げた向きは視線とほぼ同じなので、まっすぐ見た水底までの距離で投影する
                float reach = checkHeight ? (d1 >= 1.0 ? WATER_SKY_PATH : distance(floorPlayer, surfPlayer)) : pathLen;
                vec3 target = surfView + refrView * min(reach, WATER_REFRACT_MAX_DISTANCE);
                if (exitDist > 0.0) {
                    /*
                     * 側面の水を出た光は出る面で空気へもう一度屈折する (板・柱の水)。平らな面同士なら視線と平行に戻り、
                     * 波で傾いた分だけ向きがずれる (薄いプリズム)。奥の物は出た所からその向きに、まっすぐ見た距離の残りだけ進めて写す
                     */
                    vec3 exitPos = surfPlayer + refrDir * exitDist;
                    vec3 exitDir = refract(refrDir, -exitOutward, WATER_IOR);
                    if (dot(exitDir, exitDir) < 0.5) exitDir = refrDir;
                    float rest = d1 >= 1.0 ? WATER_SKY_PATH : max(distance(floorPlayer, surfPlayer) - exitDist, 0.0);
                    target = playerToView(exitPos + exitDir * min(rest, WATER_REFRACT_MAX_DISTANCE));
                }
                // 画面の外は描けないので、ずれを画面の内側に収まるまで縮める (端の画素を引き伸ばさない)
    #if WATER_REFRACTION_MODE == 1
                vec2 tuv = softClampRefractUv(texcoord, viewToScreen(target).xy);
    #else
                vec2 tuv = clampRefractUv(texcoord, viewToScreen(target).xy);
    #endif
                // 水の外を指したら元の画素の側へ寄せ直す (水際でも少しは歪み、岸の水面より上は拾わない)
                for (int k = 0; k < WATER_REFRACT_RETRY; k++) {
                    if (refractionInWater(tuv, d0, surfPlayer.y, checkHeight)) {
                        refrUv = tuv;
                        break;
                    }
                    tuv = mix(texcoord, tuv, 0.5);
                }
            }
            float dr = texture(depthtex1, refrUv).r;
            if (dr >= 1.0) {
                pathLen = WATER_SKY_PATH;
            } else {
                vec3 refrPlayer = screenToPlayer(vec3(refrUv, dr));
                // 上から見た水面は、水底から水面まで屈折した向きに進む長さ (水深 / cos(屈折角))
                pathLen = checkHeight ? max(surfPlayer.y - refrPlayer.y, 0.0) / max(-flatRefr.y, 0.05)
                    : distance(refrPlayer, surfPlayer);
            }
            if (exitDist > 0.0) pathLen = min(pathLen, exitDist);
        }
    }
#endif
    if (!refrDone) {
        vec4 sColor = hdrFromStore(texture(colortex0, refrUv));
        behind = sColor.rgb;
        behindExcess = behindSparkle(sColor);
        behindUv = refrUv;
    }
    if (behindDir != vec3(0.0)) {
        float floorDist = d1 >= 1.0 ? WATER_BEHIND_TRACE_DISTANCE : max(pathLen, distance(floorPlayer, surfPlayer)) + 1.0;
        float traceDist = min(floorDist, WATER_BEHIND_TRACE_DISTANCE);
        if (!waterBehindLayerNearby(surfView, behindDir, traceDist, behindUv, dither)) {
            // どこにも奥の層が無いので、読んでも 0。辿らない
            behindW = 0.0;
        } else {
            vec3 layerPlayer;
            int layerHit = traceWaterBehindLayer(surfPlayer, behindDir, traceDist, layerPlayer);
            vec2 layerUv = viewToScreen(playerToView(layerPlayer)).xy;
            if (layerHit == 1 && all(greaterThan(layerUv, vec2(0.0))) && all(lessThan(layerUv, vec2(1.0)))) {
                behindUv = layerUv;
                behindW = 1.0;
            } else if (layerHit == 1 || layerHit == -1) {
                // ボクセルの範囲外・画面の外は屈折させずに重ねる (読む所が無くて消えるよりよい)
                behindUv = texcoord;
                behindW = 1.0;
            } else if (layerHit == 0 || floorDist <= WATER_BEHIND_TRACE_DISTANCE) {
                // 水底までに半透明のブロックが無い。水底の屈折先の奥の層は別の所のもの (読むと水の中に無い氷が出る)
                behindW = 0.0;
            }
            // 2 で水底が探す距離より深い時は、水底の屈折先で読む (水底に置いた深いガラス)
        }
    }
    /*
     * 屈折先が水の画素でない (水の手前のガラスの画素) 時は読まない。そこの TEX_WATER_BEHIND には水より後に描かれた手前のガラスも入っていて、
     * 読むと手前のガラスの写しが水面にずれて出る (水面に乗せたガラスの縁の外にもう 1 つ色の塊が出ていた)
     */
    if (behindW > 0.0) {
        vec3 nB;
        vec2 lmB;
        int matB;
        decodeTranslucentData(texelFetch(colortex5, clamp(ivec2(behindUv * viewSize()), ivec2(0), ivec2(viewSize()) - 1), 0), nB, lmB, matB);
        if (matB != MAT_WATER) behindW = 0.0;
    }
    vec4 behindRefr = behindW > 0.0 ? texture(TEX_WATER_BEHIND, behindUv) * behindW : vec4(0.0);
    outTranslucent = refractBehindLayer(translucent, texelFetch(TEX_WATER_BEHIND, texel, 0), behindRefr);
#ifdef WATER_SELF_REFRACTION
    /*
     * 水に入った自分 (lib/surface/water_self.glsl): 屈折した視線を、影のパスで毎フレーム持っている自分の三角形に当てる
     * 自分の水の中の画素は gbuffers_entities_translucent が捨てるので、ここで水底の代わりに描く。色は三角形ごとの平均のアルベドを
     * 当たった点で照らしたもの (水の中の太陽の影・コースティクス・空)。体を描かない一人称では当てない
     * カメラが水の中の時は、水面の上へ屈折した視線を水面より上の体 (半透明の層が捨てた所) に当てる。全反射の画素は
     * 反射した視線を水の中の体に当て、鏡面の映り込み (STORE_SURFACE_MIRROR) に重ねる (画面の像に体が無く、SSR では映らない)
     */
    #if REFLECTIONS > 0
    bool selfMirror = below && !refracts;
    #else
    const bool selfMirror = false;
    #endif
    vec3 selfColor = vec3(0.0);
    float selfT = -1.0;
    if ((refracts || selfMirror) && !firstPersonCamera) {
        vec3 selfDir = selfMirror ? reflect(-V, N) : refrDir;
        vec3 eye = getEyePlayerPos();
        vec3 boxT0 = (eye + WATER_SELF_BOX_LO - surfPlayer) / selfDir;
        vec3 boxT1 = (eye + WATER_SELF_BOX_HI - surfPlayer) / selfDir;
        float reach = selfMirror ? WATER_SELF_TRACE_MAX : min(pathLen, WATER_SELF_TRACE_MAX);
        if (max(maxOf(min(boxT0, boxT1)), 0.0) <= min(minOf(max(boxT0, boxT1)), reach)) {
            float tHit;
            uint tri = traceEntityTrianglesClosest(playerToVoxel(surfPlayer), selfDir, 0.0, reach, 0, tHit);
            vec3 hitPlayer = surfPlayer + selfDir * tHit;
            /*
             * 半透明の層が捨てた所だけ描く (同じ判定。捨てずに残した体と二重にならない)
             * 全反射は水面から下へ戻った視線なので、当たるのは水の中の体だけ (判定は要らない)
             */
            bool drawn = selfMirror || (below ? waterSelfHeight(hitPlayer) > 0.0 : waterSelfDepth(hitPlayer) > 0.0);
            if (tri != ENTITY_TRI_NONE && drawn) {
                vec3 n = entityTriNormal(tri);
                selfColor = shadeSecondaryHit(hitPlayer, dot(n, selfDir) > 0.0 ? -n : n, entityTriAlbedo(tri), lmT.y);
                selfT = tHit;
            }
        }
    }
    if (selfT >= 0.0 && !selfMirror) {
        behind = selfColor;
        behindExcess = 0.0;
        // 水の中から見上げた時の経路長は合成で使わない (水の中の霧は sky のフォグが水面まで掛ける)
        pathLen = selfT;
    }
#endif
    outRefraction = vec4(hdrToStore(behind), pathLen);

    /*
     * 上から見た上向きの水面の太陽の可視率 (影の PCSS + 雲影)。PCSS も影マップの読みを待つ処理なので、合成ではなくここで求める
     * rgb = 内散乱・泡・波頭の透過光と太陽の照り返しに使う可視率, a = 屈折先の白飛び分の輝度
     * 側面と水中から見た面は合成が近似で決める
     */
    imageStore(STORE_WATER_SUNVIS, texel, vec4(sunVis, behindExcess));

#if REFLECTIONS > 0
    /*
     * 鏡面の物の映り込みのフル解像度の SSR (composite.csh の半分の解像度の結果を合成が引き伸ばすと、映り込みの輪郭が
     * ぼけて角張る)。反射方向は合成と同じ (下向きの反射は上向きの水面で平均水面にもう一度反射させる)
     * 当たりの色に画面端の重みを掛けた rgb と重み a を書き、合成が半分の解像度の反射に a で重ねる
     */
    // 画素より細かい波で映り込みを散らす水面は、半分の解像度の粗い反射 (reflection_trace.csh) だけを使う (鏡との境は重みで混ぜる)
    vec4 outMirror = vec4(0.0);
    float mirrorW = !below && !side && N.y > 0.5 ? waterLod(waterSeaState(lmT.y), dist, abs(V.y)).mirror : 1.0;
    vec3 R0 = reflect(-V, below ? N : waterReflectNormal(N, V));
    if (!below && !side) R0.y = abs(R0.y);
    float reach = mirrorTraceDistance();
    bool beam = hasBeaconBeams() && (mirrorW > 0.0 || beaconMayReflect(surfPlayer, R0, reach, dist));
    if (mirrorW > 0.0 || beam) {
        vec4 hit = traceReflectionHit(surfView, surfPlayer, N, R0, dist, reach, false, !below && !side, dither);
        float hitLen = hit.w > 0.5 ? distance(screenToPlayer(vec3(hit.xy, texture(depthtex1, hit.xy).r)), surfPlayer) : reach;
        if (hit.w > 0.5 && mirrorW > 0.0) {
            vec3 hitRadiance = reflectionHitRadiance(hit.xy);
#if REFLECTIONS >= 2
            // 上から見た水面の近い光源の像 (合成がローブを像へ渡した面。reflection_trace.csh と同じ倍率)
            if (!below && !side && dist < REFLECT_LIGHT_RECEIVER_RANGE) {
                bool placed = lmT.x > 0.0;
                bool entities = false;
            #ifdef ENTITY_LIGHTS
                entities = frameData.entityReflectionCount != 0u;
            #endif
                if (placed || entities) {
                    float gain = emissiveImageGain(fresnelDielectric(saturate(dot(N, V)), WATER_IOR));
                    hitRadiance *= emissiveScreenImageGain(ivec2(hit.xy * viewSize()), gain, hitLen, placed, entities);
                }
            }
#endif
            // 映り込みにも水面から当たりまでのフォグを掛ける (composite19 はカメラから水面までしか掛けない)
            if (!below && isEyeInWater == 0) hitRadiance = applyReflectionFog(hitRadiance, surfPlayer, R0, dist, hitLen);
            outMirror = vec4(hitRadiance, 1.0) * (hit.z * mirrorW);
        }
    #ifdef WATER_SELF_REFRACTION
        // 水面の裏に映る自分。SSR の当たりが体より手前ならそちら (体と水面の間の壁)
        if (selfT >= 0.0 && selfMirror && selfT < hitLen) {
            outMirror = vec4(selfColor, 1.0);
            hitLen = selfT;
        }
    #endif
        if (beam) outMirror.rgb += evalBeaconReflection(surfPlayer, R0, hitLen, dist);
    }
    imageStore(STORE_SURFACE_MIRROR, texel, hdrToStore(outMirror));
#endif
}
