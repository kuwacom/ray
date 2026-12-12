/*
 * deferred10_a (compute): 反射体の反射光 (lib/surface/reflector_light.glsl、REFLECTOR_LIGHT)。平らな鏡の経路 (芯) は光の向きと受ける面の照度で
 * TEX_REFLECTOR_LIGHT (lib/surface/reflector_store.glsl) に書いて deferred30 が光源と同じく受ける。
 * 金属・鉱物のコースティクスの一次は deferred30 がタイルから読み、ここでは照り返しだけ GI の生値 giRawImg に足す
 * (乱数の標本なので GI のデノイズと時間の蓄積で平均する)
 * surface モジュール (lib/surface)
 *
 * deferred10 (gi_raw.csh) と同じ画素・同じ乱数 (giRayNoise)・同じ作業グループ (照り返しのチェッカー) で求めるので、1 本で求めた時と同じ値になる
 * GI と反射光の本体を 1 本に入れると NVIDIA のリンクが本文の大きさに対して超線形に伸びる (GTX 1070、重い設定で deferred10 が 26 s。
 * GI だけ 4.9 s、反射光だけ約 10 s)。分けて 1 本ずつリンクさせる
 */
// このプログラムで読み書きする image (lib/buffers/images.glsl。宣言は 8 個まで)
#define IMG_GI_RAW
#define IMG_BLOCKLIGHT_RAW
#define GI_REFLECTOR_ENTITY_RAYS
#define TRACE_REFLECTOR_GLASS_EDGE
// 照り返しを辿る設定だけ、反射体のコースティクスのタイルを読む (lib/buffers/light_bins.glsl)
#define SSBO_LIGHT_BINS_BOUNCE_TILES
//@include "/lib/common/common.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/surface/gi.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/surface/material.glsl"
//@include "/lib/surface/reflector_light.glsl"
//@include "/lib/surface/reflector_store.glsl"
//@include "/lib/surface/reflector_caustic.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/light/voxel_color.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/buffers/slots.glsl"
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
#include "/lib/common/color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/buffers/light_bins.glsl"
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
#include "/lib/common/phase.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/polarizer.glsl"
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
#include "/lib/surface/material.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/surface/reflector_shape.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/surface/reflector_store.glsl"
#include "/lib/surface/reflector_caustic.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
// deferred10 と同じ dispatch (作業グループの番号で照り返しのチェッカーを決める)
#if !defined REFLECTOR_LIGHT
    const ivec3 workGroups = ivec3(1, 1, 1);
#elif GI_RES == 1
    const vec2 workGroupsRender = vec2(1.0, 1.0);
#else
    const vec2 workGroupsRender = vec2(0.5, 0.5);
#endif

// REFLECTOR_LIGHT が無い時も deferred10_b の前に残ることがあるので、本文は空にする (gen_wrappers.py)
#ifdef REFLECTOR_LIGHT
#if defined REFLECTOR_BOUNCE && REFLECTOR_BOUNCES > 0
const int REFLECTOR_HOPS = REFLECTOR_BOUNCES;
#else
const int REFLECTOR_HOPS = 0;
#endif
// 照り返しを求めるフレームの割合の逆数 (作業グループのチェッカーで 2 フレームに 1 回)
const float REFLECTOR_BOUNCE_SPLIT = 2.0;
// 反射光の照り返しのレイの届く距離 (ブロック)
const float REFLECTOR_BOUNCE_DISTANCE = 16.0;
// 照り返しのレイの乱数の列の位置 (GI のレイの列と重ならないよう後ろへずらす)
const int REFLECTOR_BOUNCE_NOISE_OFFSET = 64;

/*
 * 反射光の経路 (ほかの光の照り返しと同じ扱い)
 * 回 0: 着色点が受ける反射光。平らな鏡の経路 (芯) は全部求めて core に光の向きと受ける面の照度で返す (deferred30 が光源と同じく受ける)
 * 回 1 以降 (REFLECTOR_BOUNCE): 前の点から余弦分布のボクセルのレイを 1 本飛ばし、当たった面が受ける反射光 x その面のアルベドを照り返しとして足す。
 *   当たった面の経路は向きの上で届くものから重みで 1 つ選ぶ (時間の蓄積で平均)。照り返しは GI と同じ強さと色の調整 (GI_EFFECTIVE_STRENGTH、giBounceGrade、giSkyBounceAlbedo) を受ける
 *   芯は GI の多重反射の履歴に入らないので、SSGI / ボクセル RT で画面に映る当たりもここで数える。
 *   コースティクスは当たった面のタイルを引く (反射光が実際に積もった所だけが光る)
 * 鏡 2 枚の経路 (REFLECTOR_REREFLECT) も 1 回と数え、回数 (REFLECTOR_BOUNCES) の残りがある所だけ求める
 * 経路の評価は 1 つのループの 1 か所で呼び、重い関数の展開を 1 つにする
 * coreIrr / coreDir: 芯が受ける面を照らす照度と、明るさで重みを付けた光の来る向きの和
 */
vec3 reflectorLightPaths(vec3 originPlayer, vec3 N, float skipStart, bool terrain, vec4 noise, out vec3 coreIrr, out vec3 coreDir) {
    coreIrr = vec3(0.0);
    coreDir = vec3(0.0);
    ReflectorReceiver r = reflectorSurface(playerToVoxel(voxelRayOrigin(originPlayer, N)), N, skipStart, -1.0);
    // 近くに反射体が無ければ照り返しの先も受けない (印の範囲は届く距離より 1 ビン広い)。照り返しのレイを飛ばさない
    if (!reflectorNear(r.xVox)) return vec3(0.0);
    r.split = true;
#ifdef REFLECTOR_CAUSTIC
    bool causticAvailable = reflectorCausticAvailable();
    vec3 xs = playerToVoxel(originPlayer);
    r.causticReceiver = terrain && causticAvailable && reflectorCausticSurface(xs, N, reflectorCausticCell(xs, N)) >= 0;
#endif
    vec3 direct = vec3(0.0);
    vec3 bounce = vec3(0.0);
    vec3 throughput = vec3(1.0);
    /*
     * 照り返しは作業グループのチェッカーで 1 フレームおきに求め、2 倍して戻す (GI の時間の蓄積 (GI_HISTORY_MAX) が平均する)。
     * 画素ごとに分けるとワープの中で分かれるだけで軽くならない
     */
    int hops = ((gl_WorkGroupID.x + gl_WorkGroupID.y + uint(frameCounter)) & 1u) == 0u ? REFLECTOR_HOPS : 0;
    for (int hop = 0; hop <= REFLECTOR_HOPS; hop++) {
        vec3 e = throughput * reflectorLightAt(r, hop < REFLECTOR_BOUNCES ? 2 : 1);
        if (hop == 0) {
            direct = e;
            coreIrr = reflectorCoreIrradiance;
            coreDir = reflectorCoreDirection;
        } else {
            bounce += e;
        }
        if (hop >= hops) break;
        vec3 dir = tbnFromNormal(r.N) * cosineHemisphere(fract(noise.xy + r2Sequence(REFLECTOR_BOUNCE_NOISE_OFFSET + hop)));
        vec3 hv, hn;
        int hb;
        if (!traceVoxelRay(r.xVox, dir, REFLECTOR_BOUNCE_DISTANCE, hv, hn, hb)) break;
#if defined GI_ENTITY_OCCLUSION_ACTIVE && defined REFLECTOR_ENTITY_SHADOWS && defined REFLECTOR_BOUNCE && REFLECTOR_BOUNCES > 0
        if (traceGiEntityOcclusion(r.xVox, giEntityCandidates(r.xVox), hop == 0 && !terrain ? TRACE_ENTITY_SKIP_START_ENTITY : ENTITY_TRI_T_MIN,
                                   dir, distance(r.xVox, hv), 0.0)) break;
#endif
        vec3 hp = voxelToPlayer(hv);
        throughput *= giSkyBounceAlbedo(readVoxelAlbedo(readVoxelBlock(ivec3(floor(hv - hn * VOXEL_HIT_INSET))), hb, hn));
#if defined CAUSTIC_TILE_BUFFER && defined SSBO_LIGHT_BINS_TILES
        vec3 causticDir;
        bounce += throughput * reflectorCausticAt(hv, hn, causticDir);
#endif
        r = reflectorSurface(playerToVoxel(voxelRayOrigin(hp, hn)), hn, TRACE_ENTITY_SKIP_START, fract(noise.z + r1Sequence(REFLECTOR_BOUNCE_NOISE_OFFSET + hop)));
#ifdef REFLECTOR_CAUSTIC
        r.causticReceiver = causticAvailable && reflectorCausticFullBlock(hb);
#endif
    }
    return direct + giBounceGrade(bounce) * (GI_EFFECTIVE_STRENGTH * REFLECTOR_BOUNCE_SPLIT);
}
#endif

void main() {
#ifdef REFLECTOR_LIGHT
    ivec2 low = ivec2(gl_GlobalInvocationID.xy);
    ivec2 screen = ivec2(viewSize());
#if GI_RES == 1
    ivec2 lowSize = screen;
    ivec2 texel = low;
#else
    ivec2 lowSize = (screen + 1) / 2;
    ivec2 texel = min(low * 2 + lowResOffset(frameCounter), screen - 1);
#endif
    if (any(greaterThanEqual(low, lowSize))) return;
    // 芯は deferred30 が全部の画素で読むので、空・手・反射光の無い画素にも毎フレーム 0 を書く (枠は deferred1 のブロックライトの生値と共用)
    vec4 core = vec4(0.0);
    // 空と手は deferred10 が 0 を書いている
    float depth = texelFetch(depthtex1, texel, 0).r;
    if (depth < 1.0 && !isHandDepth(depth)) {
        vec2 uv = (vec2(texel) + 0.5) / viewSize();
        // タイルを読む deferred30 と同じ面の点に戻さないと、軸面の判定がずれて平面光が重なる
        vec3 playerPos = viewToPlayer(screenToView(vec3(removeTaaJitter(uv), depth)));
        GBufferData g = readGBuffer(texel);
        // 鏡像の光はレイの方式の補正を受けない (反射率と設定の強さだけで決まる)
        // エンティティの表面は自分の体で遮らないよう、光源の影 (deferred1) と同じく無視する区間を長くする
        bool terrain = !isEntityMaterial(g.materialId) && g.materialId != MAT_BLOCK_ENTITY;
        float skip = terrain ? TRACE_ENTITY_SKIP_START : TRACE_ENTITY_SKIP_START_ENTITY;
        vec3 coreIrr, coreDir;
        vec3 refl = reflectorLightPaths(playerPos, g.geoNormal, skip, terrain, giRayNoise(low), coreIrr, coreDir);
        if (maxOf(coreIrr) > 0.0) {
            float len = length(coreDir);
            core = vec4(hdrToStore(coreIrr), reflectorDirEncode(len > 0.0 ? coreDir / len : g.geoNormal));
        }
        if (maxOf(refl) > 0.0) {
            vec4 raw = hdrFromStore(imageLoad(STORE_GI_RAW, low));
            imageStore(STORE_GI_RAW, low, vec4(hdrToStore(max(raw.rgb + refl, 0.0)), raw.a));
        }
    }
    imageStore(STORE_REFLECTOR_LIGHT, low, core);
#endif
}
