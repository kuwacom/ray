/*
 * deferred10 (compute): GI / AO の生値 (GI_RES 分の 1 解像度) を giRawImg に書く
 * GI_MODE: 1=RSM (shadowcolor0/1) 2=SSGI 3=ボクセル RT (light モジュールの traceVoxelRay + floodfill で着色)
 * surface モジュール (lib/surface)
 *
 * 出力 giRawImg (左上 1/GI_RES): rgb = 間接光の照度 (GI_STRENGTH と方式ごとの効き GI_MODE_GAIN 込み), a = AO (AO_STRENGTH 込み)
 * GI_RES=2 では 2x2 ブロックのうち lowResOffset(frameCounter) の 1 ピクセルだけを計算し、deferred11 が時空間で埋める
 *
 * AO
 *   AO_MODE=2 GTAO (Jimenez et al. 2016): 視線と法線を含むスライスで水平線角を探し、余弦重みの可視率を解析積分
 *             Minecraft は柵・草などの細い遮蔽物が多いので、半径の外側では水平線を戻す減衰 (XeGTAO の falloff) を入れる
 *   AO_MODE=1 法線方向の半球サンプルの SSAO (範囲チェック付き)
 * GI
 *   RSM (Dachsbacher & Stamminger 2005): 影マップの各テクセルを太陽に照らされた微小面光源 (VPL) とみなす。可視性は見ない
 *        ので、壁越しの漏れはスカイライトで抑える
 *   SSGI: 余弦重みの半球レイを深度バッファで辿り、当たった面を G バッファから照らし直す (前フレームの画像に頼らない)
 *   ボクセル RT: 同じレイをボクセルで辿る (画面外・厚みの問題が無い)。当たった面が画面に映っていればそのアルベドを使う
 * 空の光 (GI_RAY_SKY = GI_VANILLA_SKYLIGHT が OFF): バニラのスカイライトでなくボクセルのレイが運ぶ (lib/surface/gi.glsl)
 */
// このプログラムで書く image (lib/buffers/images.glsl。宣言は 8 個まで)
#define IMG_GI_RAW
//@include "/lib/common/common.glsl"
//@include "/lib/surface/surface.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/surface/screen_trace.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/surface/reflector_light.glsl"
//@include "/lib/light/sky_height.glsl"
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
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_space.glsl"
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
#include "/lib/buffers/light_bins.glsl"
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
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/light/entity_light.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/light/blocklight.glsl"
#include "/lib/light/light.glsl"
#include "/lib/surface/screen_trace.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/surface/reflector_light.glsl"
#include "/lib/light/sky_height.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
#if GI_RES == 1
    const vec2 workGroupsRender = vec2(1.0, 1.0);
#else
    const vec2 workGroupsRender = vec2(0.5, 0.5);
#endif

const float AO_RADIUS = 1.5;          // AO の探索半径 (ブロック)
const float AO_FALLOFF_START = 0.6;   // 半径のこの割合から先の遮蔽物を弱める
const float AO_MAX_RADIUS_PX = 160.0; // 近距離で半径が画面の大半を覆わないように
const int GTAO_SLICES = 2;
const int GTAO_STEPS = 6;
const int SSAO_SAMPLES = 8;

const float RSM_RADIUS = 10.0;        // VPL を集める半径 (ブロック)
const float RSM_MIN_DIST2 = 1.0;      // 近接 VPL の 1/d^2 の発散を抑える
const float RSM_SKY_MIN_COS = 0.2;    // 空の光の分で VPL の面積を太陽への投影から戻す時の下限 (かすめ角の発散を抑える)
const float SSGI_DISTANCE = 16.0;
const int SSGI_STEPS = 16;
#if VOXEL_RAY_LOD_MODE > 0 || VOXEL_FAR_RANGE > 0
const float VOXEL_GI_DISTANCE = float(VOXEL_RAY_LOD_GI_DISTANCE);
#else
const float VOXEL_GI_DISTANCE = 32.0;
#endif

#if AO_MODE == 2
float gtao(vec3 viewPos, vec3 viewNormal, vec2 noise) {
    vec3 V = normalize(-viewPos);
    float radiusPx = AO_RADIUS * gbufferProjection[1][1] * 0.5 * viewHeight / max(-viewPos.z, 1e-3);
    if (radiusPx < 1.0) return 1.0;
    radiusPx = min(radiusPx, AO_MAX_RADIUS_PX);
    vec2 pxToUv = 1.0 / viewSize();
    vec2 uv0 = viewToScreen(viewPos).xy;

    float visibility = 0.0;
    for (int slice = 0; slice < GTAO_SLICES; slice++) {
        float phi = (float(slice) + noise.x) * PI / float(GTAO_SLICES);
        vec2 dir = vec2(cos(phi), sin(phi));
        vec3 dirV = vec3(dir, 0.0);
        vec3 orthoDir = dirV - dot(dirV, V) * V;
        vec3 axis = normalize(cross(dirV, V));
        vec3 projN = viewNormal - axis * dot(viewNormal, axis);
        float projLen = length(projN);
        if (projLen < 1e-4) continue;
        float cosN = saturate(dot(projN, V) / projLen);
        float n = (dot(orthoDir, projN) >= 0.0 ? 1.0 : -1.0) * acos(cosN);

        float h[2];
        for (int side = 0; side < 2; side++) {
            float s = side == 0 ? -1.0 : 1.0;
            // 面の接平面より下の水平線は数えない
            float lowCos = cos(n + s * HALF_PI);
            float maxCos = lowCos;
            for (int i = 0; i < GTAO_STEPS; i++) {
                float t = (float(i) + noise.y) / float(GTAO_STEPS);
                vec2 uv = uv0 + s * dir * (t * t * radiusPx + 1.0) * pxToUv;
                if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) break;
                float d = texture(depthtex1, uv).r;
                if (isHandDepth(d) || d >= 1.0) continue;
                vec3 S = screenToView(vec3(uv, d)) - viewPos;
                float dist = length(S);
                float c = dot(S / max(dist, 1e-4), V);
                float falloff = saturate((dist / AO_RADIUS - AO_FALLOFF_START) / (1.0 - AO_FALLOFF_START));
                maxCos = max(maxCos, mix(c, lowCos, falloff));
            }
            h[side] = s * acos(clamp(maxCos, -1.0, 1.0));
        }
        float h0 = max(h[0], n - HALF_PI);
        float h1 = min(h[1], n + HALF_PI);
        float sinN = sin(n);
        float a0 = (-cos(2.0 * h0 - n) + cosN + 2.0 * h0 * sinN) * 0.25;
        float a1 = (-cos(2.0 * h1 - n) + cosN + 2.0 * h1 * sinN) * 0.25;
        visibility += projLen * (a0 + a1);
    }
    return saturate(visibility / float(GTAO_SLICES));
}
#elif AO_MODE == 1
float ssao(vec3 viewPos, vec3 viewNormal, vec4 noise) {
    mat3 basis = tbnFromNormal(viewNormal);
    float occlusion = 0.0;
    for (int i = 0; i < SSAO_SAMPLES; i++) {
        vec2 xi = fract(noise.xy + r2Sequence(i));
        float r = AO_RADIUS * (float(i) + noise.z) / float(SSAO_SAMPLES);
        vec3 p = viewPos + basis * cosineHemisphere(xi) * r;
        vec3 s = viewToScreen(p);
        if (any(lessThan(s.xy, vec2(0.0))) || any(greaterThan(s.xy, vec2(1.0)))) continue;
        float d = texture(depthtex1, s.xy).r;
        if (isHandDepth(d)) continue;
        float diff = -p.z - linearizeDepth(d);
        // 遠いほど深度の精度が落ちるので閾値を距離に比例させる
        float bias = 0.02 - viewPos.z * 0.004;
        // 半径より大きく手前にある物は別の物体なので遮蔽に数えない
        occlusion += step(bias, diff) * saturate(1.0 - (diff - AO_RADIUS) / AO_RADIUS);
    }
    return 1.0 - occlusion / float(SSAO_SAMPLES);
}
#endif

#if GI_MODE == 1 && defined HAS_SUN_SHADOWS
vec3 rsmIndirect(vec3 playerPos, vec3 normal, float rotation) {
    LightSample sun = getCelestialLight();
    if (maxOf(sun.irradiance) <= 0.0) return vec3(0.0);
    const int count = GI_SAMPLES * 8;
    vec3 clip = playerToShadowClip(playerPos + normal * 0.25);
    vec2 clipPerBlock = shadowClipPerBlock();
    vec3 sum = vec3(0.0);
    vec3 sumSky = vec3(0.0);
    for (int i = 0; i < count; i++) {
        vec2 c = clip.xy + vogelDisk(i, count, rotation) * RSM_RADIUS * clipPerBlock;
        vec2 uv = shadowClipToUv(c);
        if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) continue;
        vec4 kind = textureLod(shadowcolor1, uv, 0.0);
        // 半透明・水の面は shadowcolor0 の色が下の不透明面と一致しないので VPL にしない
        if (kind.a > 0.25) continue;
        float d = textureLod(shadowtex1, uv, 0.0).r;
        if (d >= 1.0) continue;
        float clipZ = (d - 0.5) * 2.0 / SHADOW_DEPTH_SCALE;
        vec4 sv = shadowProjectionInverse * vec4(c, clipZ, 1.0);
        vec3 vpl = (shadowModelViewInverse * vec4(sv.xyz / sv.w, 1.0)).xyz;
        vec3 dv = playerPos - vpl;
        float dist2 = dot(dv, dv);
        if (dist2 < 1e-4) continue;
        vec3 dir = dv * inversesqrt(dist2);
        vec3 nV = octDecode(kind.rg);
        float cosV = saturate(dot(nV, dir));
        float cosR = saturate(-dot(normal, dir));
        // RSM の VPL は太陽に照らされた面なので、照り返しは太陽・空の光の分だけ
        vec3 albedo = giSkyBounceAlbedo(srgbToLinear(textureLod(shadowcolor0, uv, 0.0).rgb));
        vec3 w = albedo * (cosV * cosR / max(dist2, RSM_MIN_DIST2));
        sum += w;
        sumSky += w / max(dot(nV, sun.direction), RSM_SKY_MIN_COS);
    }
    /*
     * 影マップ上の 1 サンプルが受け持つ面積 (光源方向への投影面積なので太陽の照度をそのまま掛けられる)
     * VPL (太陽から見える面) は空からも照らされている。deferred30 は空の SH の地面の分を丸ごと引くので、空に照らされた分もここで足す
     * (空の照度は真上向きの面の値で代表する。面積は投影面積を太陽との角度の余弦で割って実面積に戻す)
     * 足さないと雲の影の中で照り返しがほぼ消えて、草地の照り返しが SH の灰色のままになる
     */
    float area = PI * RSM_RADIUS * RSM_RADIUS / float(count);
    vec3 skyUp = getSkyIrradiance(vec3(0.0, 1.0, 0.0));
    return giBounceGrade((sum * sun.irradiance * getCloudShadow(playerPos) + sumSky * (skyUp * GI_GROUND_REPLACE)) * area * RCP_PI);
}
#endif

#if GI_MODE == 2 || GI_MODE == 3 || defined GI_SKY_RAYS
float giToGround(vec3 dir) { return smoothstep(0.0, 0.1, -dir.y); }

// 空へ抜けたレイの空の放射 (SH と同じ強さ・彩度の調整、地平線から地面へ移る分は除く)
vec3 giSkyMissRadiance(vec3 dir) { return shSkyGrade(getSkyRadiance(dir)) * (1.0 - giToGround(dir)); }
#endif

#if GI_MODE == 2 || GI_MODE == 3
/*
 * 何にも当たらなかったレイの放射
 * 下向きは遠くの地面 (deferred30 が空の SH から引いた灰色の地面) を見たとみなす。画面の外へ出た SSGI のレイや、
 * 崖の上・空中の足場から届かないボクセルのレイで、地面の照り返しが丸ごと消えないように
 * 上向きは方向ごとの空の色 (GI_TRACES_SKY。SH と同じ強さ・彩度の調整)。混ぜ方は prepare1 の SH と同じ (地平線から 0.1 で地面に切り替わる)
 * gate: 空の光に掛ける絞り (ボクセルは giVoxelSkyGate、SSGI は画面外の遮蔽が分からないのでスカイライトの曲線のまま)
 */
vec3 giGroundRadiance(float gate) {
    return shSkyGrade(skyGroundIrradianceRaw()) * (GI_GROUND_REPLACE * RCP_PI * gate);
}

vec3 giMissRadiance(vec3 dir, vec3 groundRadiance, float gate) {
    vec3 r = groundRadiance * giToGround(dir);
    // GI_RAY_SKY の空の光は GI_STRENGTH を掛けない別の合計で運ぶ (main)
#if defined GI_TRACES_SKY && !defined GI_RAY_SKY
    r += giSkyMissRadiance(dir) * (gate * LOOK_GI_SKY_OCCLUSION);
#endif
    return r;
}
#endif

#ifdef GI_SKY_RAYS
/*
 * 空だけを見るボクセルのレイ (RSM / SSGI / GI なしで GI_RAY_SKY の時)。余弦重みの半球レイを GI_SKY_RAY_DISTANCE まで辿り、
 * 何にも当たらず抜けたレイだけが空の放射を運ぶ。当たった面は照らさない (照り返しは RSM / SSGI の受け持ち)
 * rgb = 空の照度 (GI_STRENGTH を掛けない。体積の端の重みは掛けた)、a = 空の見える割合 (RSM と SSGI の地面の絞りに使う。
 * 体積の外はバニラのスカイライト skyLm へ移る)
 */
const int GI_SKY_RAY_SAMPLES = max(GI_SAMPLES / 2, 1);
vec4 voxelSkyIrradiance(vec3 playerPos, vec3 geoNormal, float skyLm, vec4 noise) {
    vec3 originPlayer = voxelRayOrigin(playerPos, geoNormal);
    float edge = giSkyVoxelWeight(originPlayer);
    float lmOpen = skylightCurve(skyLm);
    if (edge <= 0.0) return vec4(0.0, 0.0, 0.0, lmOpen);
    mat3 basis = tbnFromNormal(geoNormal);
    vec3 origin = playerToVoxel(originPlayer);
    vec3 sum = vec3(0.0);
    float open = 0.0;
    int samples = GI_SKY_RAY_SAMPLES;
#if VOXEL_FAR_RANGE > 0 && VOXEL_FAR_RAY_SCALE > 1
    // 細かい窓の外の着色点は空のレイも減らす (voxelIndirect と同じ)。遠い面は画面で小さく、時間の蓄積で埋まる
    if (!isInVoxelVolume(origin)) samples = max(GI_SKY_RAY_SAMPLES / VOXEL_FAR_RAY_SCALE, 1);
#endif
    for (int i = 0; i < GI_SKY_RAY_SAMPLES; i++) {
        if (i >= samples) break;
        vec3 dir = basis * cosineHemisphere(fract(noise.xy + r2Sequence(i)));
        if (dot(dir, geoNormal) <= 0.0) continue;
        if (traceVoxelSkyRay(origin, dir, float(GI_SKY_RAY_DISTANCE))) continue;
    #ifdef GI_SKY_HEIGHT
        // 空のレイの長さより先の遠い山・谷の壁は列の高さ場で受ける
        if (traceSkyHeight(origin, dir, float(GI_SKY_RAY_DISTANCE))) continue;
    #endif
        sum += giSkyMissRadiance(dir);
        open += 1.0;
    }
    float n = float(samples);
    return vec4(sum * (PI * edge / n), mix(lmOpen, open / n, edge));
}
#endif

#if GI_MODE == 2
// gate: 画面外へ抜けたレイの空と地面に掛ける絞り (スカイライトの曲線。GI_RAY_SKY は空だけを見るボクセルのレイの見える割合)
vec3 ssgiIndirect(vec3 viewPos, vec3 normal, float gate, vec4 noise) {
    mat3 basis = tbnFromNormal(normal);
    vec3 start = viewPos + playerToViewDir(normal) * (0.05 - viewPos.z * 0.002);
    vec3 sum = vec3(0.0);
    vec3 ground = giGroundRadiance(gate);
    for (int i = 0; i < GI_SAMPLES; i++) {
        vec3 dir = basis * cosineHemisphere(fract(noise.xy + r2Sequence(i)));
        vec4 hit = traceScreenRay(start, playerToViewDir(dir), SSGI_DISTANCE, SSGI_STEPS, fract(noise.z + r1Sequence(i)));
        if (hit.w < 0.5) {
            sum += giMissRadiance(dir, ground, gate);
            continue;
        }
        ivec2 ht = ivec2(hit.xy * viewSize());
        GBufferData h = readGBuffer(ht);
        if (dot(h.normal, dir) >= 0.0) continue;
        vec3 hitPlayer = screenToPlayer(hit.xyz);
        vec3 prev = GI_MULTI_BOUNCE > 0.0 ? giHistoryAtPlayer(hitPlayer) : vec3(-1.0);
        vec3 blockE = secondaryHitBlockLight(hitPlayer, h.normal, ht, handLightIndirectScale(), false) * SECONDARY_BLOCKLIGHT_GAIN;
#ifdef GI_RAY_SKY
        float hitSkyLm = 0.0;
#else
        float hitSkyLm = h.lightmap.y;
#endif
        sum += giBounceGrade(shadeSecondaryHitGi(hitPlayer, h.normal, h.albedo, hitSkyLm, prev, blockE)
            + h.albedo * screenHitEmission(h, hitPlayer));
    }
    // 余弦重みサンプルの照度の推定量 E = pi / N * sum(L)
    return sum * PI / float(GI_SAMPLES);
}
#endif

#if GI_MODE == 3
// skyIrr: GI_RAY_SKY の時の空の光の照度 (GI_STRENGTH を掛けない別の合計)。そうでなければ 0
vec3 voxelIndirect(vec3 playerPos, vec3 normal, vec3 geoNormal, float skyLm, vec4 noise, out vec3 skyIrr) {
    mat3 basis = tbnFromNormal(normal);
    vec3 origin = voxelRayOrigin(playerPos, geoNormal);
    skyIrr = vec3(0.0);
    // ボクセル体積の外はレイを追えないので 0 (deferred30 が空の SH の環境光を使う)。端は GI_VOXEL_FADE の幅で 0 へ落とす
    float edge = giVoxelWeight(origin);
    if (edge <= 0.0) return vec3(0.0);
    vec3 sum = vec3(0.0);
    vec3 skySum = vec3(0.0);
#ifdef GI_TRACES_SKY
    float gate = giVoxelSkyGate(skyLm);
#else
    float gate = skylightCurve(skyLm);
#endif
    vec3 ground = giGroundRadiance(gate);
#if VOXEL_RAY_LOD_MODE > 0
    // 遠い着色点ほどレイの本数を減らす。フルは 1 本を細かいまま辿り、LOD は遠くを粗いセルで辿る (lib/light/trace.glsl traceVoxelRayLod)
    giVoxelLodTier = voxelRayLodTier(playerToVoxel(origin), noise.z);
    giVoxelLodOffset = voxelRayLodOffset(noise.z);
    int sampleDiv = giVoxelLodTier == 0 ? 1 : (giVoxelLodTier == 1 ? VOXEL_RAY_LOD_RAY_SCALE : VOXEL_RAY_LOD_RAY_SCALE * VOXEL_RAY_LOD_RAY_SCALE);
#else
    int sampleDiv = 1;
#endif
#if VOXEL_FAR_RANGE > 0 && VOXEL_FAR_RAY_SCALE > 1
    // 細かい窓の外の着色点もレイの本数を減らす (block_light_trace.csh と同じ)
    if (!isInVoxelVolume(playerToVoxel(origin))) sampleDiv *= VOXEL_FAR_RAY_SCALE;
#endif
    int samples = max(GI_SAMPLES / sampleDiv, 1);
    for (int i = 0; i < GI_SAMPLES; i++) {
        if (i >= samples) break;
        vec3 dir = basis * cosineHemisphere(fract(noise.xy + r2Sequence(i)));
        if (dot(dir, geoNormal) <= 0.0) continue;
        vec4 hit = traceVoxelRadiance(origin, dir, VOXEL_GI_DISTANCE, skyLm, false);
#ifdef GI_RAY_SKY
        // a = 2: 照り返しが届く距離の外の当たり。空は遮るが照り返しは返さない
        if (hit.a > 1.5) continue;
        if (hit.a > 0.5) {
            sum += giBounceGrade(hit.rgb);
        } else {
    #ifdef GI_SKY_HEIGHT
            // 空のレイの長さより先の遠い山・谷の壁は列の高さ場で受ける (遮っても照り返しは返さない、a = 2 と同じ)
            if (traceSkyHeight(playerToVoxel(origin), dir, float(GI_SKY_RAY_DISTANCE))) continue;
    #endif
            sum += giMissRadiance(dir, ground, gate);
            skySum += giSkyMissRadiance(dir);
        }
#else
        sum += hit.a > 0.5 ? giBounceGrade(hit.rgb) : giMissRadiance(dir, ground, gate);
#endif
    }
    skyIrr = skySum * (PI * edge / float(samples));
    return sum * (PI * edge / float(samples));
}
#endif

/*
 * GI のレイの乱数: ブルーノイズを低解像度の画素で読み (2x2 の巡回の画素で読むと 2 画素おきになり、ブルーノイズの性質が崩れる)、
 * 全画素を同じだけずらす回転 (Cranley-Patterson) を r2(フレーム x サンプル数) で進める
 * 1 画素の方向がフレームをまたいで 1 本の R2 列になるので、時間方向の蓄積で方向が層別され、空間フィルタも隣と打ち消し合う
 * (テクスチャの位置を毎フレームずらすだけでは、1 画素の時間方向の並びは白色ノイズに近い)
 * 周期で回すのは、frameCounter を掛けたままだと float の精度で列が崩れるため
 */
#ifdef REFLECTOR_LIGHT
#if defined REFLECTOR_BOUNCE && REFLECTOR_BOUNCES > 0
const int REFLECTOR_HOPS = REFLECTOR_BOUNCES;
#else
const int REFLECTOR_HOPS = 0;
#endif
// 照り返しを求めるフレームの割合の逆数 (作業グループの市松で 2 フレームに 1 回)
const float REFLECTOR_BOUNCE_SPLIT = 2.0;
// 反射光の照り返しのレイの届く距離 (ブロック)
const float REFLECTOR_BOUNCE_DISTANCE = 16.0;
// 照り返しのレイの乱数の列の位置 (GI のレイの列と重ならないよう後ろへずらす)
const int REFLECTOR_BOUNCE_NOISE_OFFSET = 64;

/*
 * 反射光の経路 (ほかの光の照り返しと同じ扱い)
 * 回 0: 着色点が受ける反射光 (全部の経路)
 * 回 1 以降 (REFLECTOR_BOUNCE): 前の点から余弦分布のボクセルのレイを 1 本飛ばし、当たった面が受ける反射光 x その面のアルベドを照り返しとして足す。
 *   当たった面の経路は 1 つだけ乱数で選ぶ (時間の蓄積で平均)。照り返しは GI と同じ強さと色の調整 (GI_EFFECTIVE_STRENGTH、giBounceGrade、giSkyBounceAlbedo) を受ける
 *   SSGI / ボクセル RT で画面に映る当たりは、GI の多重反射の履歴 (反射光込み) が照り返すので数えない
 * 鏡 2 枚の経路 (REFLECTOR_REREFLECT) も 1 回と数え、回数 (REFLECTOR_BOUNCES) の残りがある所だけ求める
 * 経路の評価は 1 つのループの 1 か所で呼び、重い関数の展開を 1 つにする
 */
vec3 reflectorLightPaths(vec3 originPlayer, vec3 N, float skipStart, vec4 noise) {
    ReflectorReceiver r = reflectorSurface(playerToVoxel(originPlayer), N, skipStart, -1.0);
    // 近くに反射体が無ければ照り返しの先も受けない (印の範囲は届く距離より 1 ビン広い)。照り返しのレイを飛ばさない
    if (!reflectorNear(r.xVox)) return vec3(0.0);
    r.chainPick = noise.w;
    vec3 direct = vec3(0.0);
    vec3 bounce = vec3(0.0);
    vec3 throughput = vec3(1.0);
    /*
     * 照り返しは作業グループの市松で 1 フレームおきに求め、2 倍して戻す (GI の時間の蓄積 (GI_HISTORY_MAX) が平均する)。
     * 画素ごとに分けるとワープの中で分かれるだけで軽くならない
     */
    int hops = ((gl_WorkGroupID.x + gl_WorkGroupID.y + uint(frameCounter)) & 1u) == 0u ? REFLECTOR_HOPS : 0;
    for (int hop = 0; hop <= REFLECTOR_HOPS; hop++) {
        vec3 e = throughput * reflectorLightAt(r, hop < REFLECTOR_BOUNCES ? 2 : 1);
        if (hop == 0) direct = e;
        else bounce += e;
        if (hop >= hops) break;
        vec3 dir = tbnFromNormal(r.N) * cosineHemisphere(fract(noise.xy + r2Sequence(REFLECTOR_BOUNCE_NOISE_OFFSET + hop)));
        vec3 hv, hn;
        int hb;
        if (!traceVoxelRay(r.xVox, dir, REFLECTOR_BOUNCE_DISTANCE, hv, hn, hb)) break;
        vec3 hp = voxelToPlayer(hv);
#if GI_MODE == 2 || GI_MODE == 3
        ivec2 t;
        vec3 sp;
        if (hop == 0 && GI_MULTI_BOUNCE > 0.0 && voxelHitOnScreen(hp, hn, t, sp)) break;
#endif
        throughput *= giSkyBounceAlbedo(readVoxelAlbedo(readVoxelBlock(ivec3(floor(hv - hn * VOXEL_HIT_INSET))), hb, hn));
        r = reflectorSurface(playerToVoxel(voxelRayOrigin(hp, hn)), hn, TRACE_ENTITY_SKIP_START, fract(noise.z + r1Sequence(REFLECTOR_BOUNCE_NOISE_OFFSET + hop)));
        r.chainPick = fract(noise.w + r1Sequence(REFLECTOR_BOUNCE_NOISE_OFFSET + REFLECTOR_HOPS + hop));
    }
    return direct + giBounceGrade(bounce) * (GI_EFFECTIVE_STRENGTH * REFLECTOR_BOUNCE_SPLIT);
}
#endif

const int GI_NOISE_PERIOD = 1023;
vec4 giRayNoise(ivec2 low) {
    int n = (frameCounter & GI_NOISE_PERIOD) * GI_SAMPLES;
    return fract(blueNoise(low, 0) + vec4(r2Sequence(n), vec2(r1Sequence(n))));
}

void main() {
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

    float depth = texelFetch(depthtex1, texel, 0).r;
    if (depth >= 1.0 || isHandDepth(depth)) {
        imageStore(STORE_GI_RAW, low, vec4(0.0, 0.0, 0.0, 1.0));
        return;
    }
    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    vec3 viewPos = screenToView(vec3(uv, depth));
    vec3 playerPos = viewToPlayer(viewPos);
    GBufferData g = readGBuffer(texel);
    vec4 noise = blueNoise(texel);

    /*
     * AO と GI の半球は幾何法線で張る。テクスチャ法線 (特に自動生成法線) はテクセルごとに向きが飛ぶので
     * - サンプルが面の裏に潜って全部遮蔽と数えられ黒い斑になる (SSAO)
     * - テクセルごとに違うノイズになり、deferred11 の空間フィルタも効かず静止していてもちらつく
     * 細かい凹凸の陰影は直接光 (deferred30) がテクスチャ法線で付ける
     */
    float ao = 1.0;
#if AO_MODE == 2
    ao = gtao(viewPos, playerToViewDir(g.geoNormal), noise.xy);
#elif AO_MODE == 1
    ao = ssao(viewPos, playerToViewDir(g.geoNormal), noise);
#endif
    ao = pow(ao, AO_STRENGTH);

    vec3 gi = vec3(0.0);
#if GI_MODE > 0 || defined GI_RAY_SKY
    vec4 giNoise = giRayNoise(low);
#endif
    // GI_RAY_SKY: 空の光 (GI_STRENGTH を掛けない)。skyOpen は空の見える割合で、RSM と SSGI のスカイライトの絞りの代わり
    vec3 skyIrr = vec3(0.0);
    float skyOpen = 1.0;
#ifdef GI_SKY_RAYS
    vec4 skyRays = voxelSkyIrradiance(playerPos, g.geoNormal, g.lightmap.y, giNoise);
    skyIrr = skyRays.rgb;
    skyOpen = skyRays.a;
#endif
#if GI_MODE == 1 && defined HAS_SUN_SHADOWS
    // RSM は可視性を見ないので、空の見えない屋内・洞窟へ壁越しに漏れないようスカイライトで絞る
    #ifdef GI_RAY_SKY
    gi = rsmIndirect(playerPos, g.geoNormal, giNoise.z * TAU) * smoothstep(RSM_SKYLIGHT_MIN, RSM_SKYLIGHT_MAX, skyOpen);
    #else
    gi = rsmIndirect(playerPos, g.geoNormal, giNoise.z * TAU) * smoothstep(RSM_SKYLIGHT_MIN, RSM_SKYLIGHT_MAX, g.lightmap.y);
    #endif
#elif GI_MODE == 2
    #ifdef GI_RAY_SKY
    gi = ssgiIndirect(viewPos, g.geoNormal, skyOpen, giNoise);
    #else
    gi = ssgiIndirect(viewPos, g.geoNormal, skylightCurve(g.lightmap.y), giNoise);
    #endif
#elif GI_MODE == 3
    gi = voxelIndirect(playerPos, g.geoNormal, g.geoNormal, g.lightmap.y, giNoise, skyIrr);
#endif
    gi = gi * GI_EFFECTIVE_STRENGTH + skyIrr * GI_RAY_SKY_GAIN;
#ifdef REFLECTOR_LIGHT
    // 鏡像の光はレイの方式の補正を受けない (反射率と設定の強さだけで決まる)
    // エンティティの表面は自分の体で遮らないよう、光源の影 (deferred1) と同じく無視する区間を長くする
    float reflectorSkip = isEntityMaterial(g.materialId) || g.materialId == MAT_BLOCK_ENTITY ? TRACE_ENTITY_SKIP_START_ENTITY : TRACE_ENTITY_SKIP_START;
    gi += reflectorLightPaths(voxelRayOrigin(playerPos, g.geoNormal), g.geoNormal, reflectorSkip, giRayNoise(low));
#endif

    imageStore(STORE_GI_RAW, low, vec4(hdrToStore(max(gi, 0.0)), ao));
}
