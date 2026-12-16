/*
 * 二次光線のヒット点の照明と空のフォールバック (surface モジュール)
 * GI (deferred10)・反射 (composite)・水の屈折 (composite1)・半透明合成 (composite2) で共有する
 * 依存: lib/sky/sky.glsl (B), lib/light/light.glsl (A) を先に include すること
 */
#ifndef SURFACE_LIGHTING_GLSL
#define SURFACE_LIGHTING_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/look_presets.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/light/light_def.glsl"
//@include "/lib/light/voxel_color.glsl"
//@include "/lib/light/floodfill.glsl"
//@include "/lib/light/hand_light.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/water_lamp.glsl"
//@include "/lib/light/voxel_far.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/gi.glsl"
//@include "/lib/surface/sun_shadow.glsl"
//@include "/lib/surface/surface_lights.glsl"
//@include "/lib/light/blocklight.glsl"
//@include "/lib/surface/visible_emission.glsl"
//@include "/lib/surface/water_voxel_face.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/pre_exposure.glsl"

/*
 * ボクセルのヒット面の色が画面に無い時は、ブロックの平均の色の表 (lib/ids/block_albedo.glsl) を使う
 * 一定の灰色 (線形 0.3) では、色の付いた壁の照り返しや反射の色が画面の外で抜ける。表に無いブロックはこの灰色になる
 */

/*
 * 二次光線が当たった面の外向き放射輝度 (拡散のみ)
 * 太陽 (1 タップの色付き影 + 雲影) + floodfill + 空 (スカイライト)
 */
/*
 * 光源シャドウ ON では、ヒット点の floodfill を受ける面と同じ FLOODFILL_STRENGTH 倍にする。直接光は secondaryHitBlockLight が
 * 別に足すので、x1 では光源の近くの当たりだけが二重に明るくなり、当たりが稀な暗所でレイの明暗差 (GI のぶつぶつ) を広げていた
 */
#ifdef LIGHT_SHADOWS
const float GI_HIT_FLOOD_SCALE = FLOODFILL_STRENGTH;
#else
const float GI_HIT_FLOOD_SCALE = 1.0;
#endif

// sun: 太陽・月の照度、block: floodfill の照度。照り返しの色を光の出どころごとに変えるので分けて返す
void secondaryHitDirect(vec3 playerPos, vec3 normal, float skyLm, out vec3 sun, out vec3 block) {
    // 省く項: 手持ち光源と直接光 (secondaryHitBlockLight が別に返す)、GI と AO と鏡面 (拡散の放射輝度だけ)
    sun = surfaceVolumeSun(playerPos, normal, skyLm, true);
    block = sampleFloodfill(playerPos, normal) * GI_HIT_FLOOD_SCALE;
}

// ヒット点の空の拡散照度 (スカイライトの絞り込み)
vec3 secondaryHitSky(vec3 normal, float skyLm) {
    return getSkyIrradiance(normal) * skylightCurve(skyLm);
}

// caustics: 水の下の点にコースティクスを掛ける。2 つの点の照明の比だけに使う時は両方 false にして軽くする
vec3 shadeSecondaryHit(vec3 playerPos, vec3 normal, vec3 albedo, float skyLm, bool caustics, float floodScale) {
    return albedo * RCP_PI * (surfaceVolumeSun(playerPos, normal, skyLm, caustics)
        + sampleFloodfill(playerPos, normal) * floodScale + secondaryHitSky(normal, skyLm) + minAmbientIrradiance());
}

vec3 shadeSecondaryHit(vec3 playerPos, vec3 normal, vec3 albedo, float skyLm, bool caustics) {
    return shadeSecondaryHit(playerPos, normal, albedo, skyLm, caustics, 1.0);
}

vec3 shadeSecondaryHit(vec3 playerPos, vec3 normal, vec3 albedo, float skyLm) { return shadeSecondaryHit(playerPos, normal, albedo, skyLm, true); }

/*
 * 多重反射: GI のヒット点の間接光に前フレームの GI (colortex9 = deferred11 の履歴) を使う。
 * 1 フレームのレイは増やさず、フレームを重ねるごとに反射が 1 回ずつ増える (Lambert の多重反射の等比級数に収束する)
 * - 画面に映るヒット点だけ。映らない点は空の SH のまま (着色点の履歴で代用すると、地面を向く面のレイが当たる地面まで
 *   その面と同じ暗さになり、軒下が 0.6 倍まで暗くなる。面の向きが違うと代用にならない)
 * - 履歴は GI_STRENGTH 込み (GI_EFFECTIVE_STRENGTH) なので割ってから返す (返す量 x 反射率 < 1 で発散しない)
 * - GI_TRACES_SKY では履歴に空の光も入っているので、ヒット点の空の SH (方向の無い空の光) を履歴で置き換える。
 *   GI_SKY_OCCLUSION < 1 の時に deferred30 が空の環境光として足す分は履歴に入っていないので、その割合の SH を足す
 * 履歴の無い点 (画面外・前フレームの画面外) は prevIndirect.x < 0 で、空の SH のまま
 * blockDirect: 設置光源・手持ち光源の直接光の照度 (secondaryHitBlockLight x SECONDARY_BLOCKLIGHT_GAIN)
 * 太陽・月・空の光 (giSkyBounceAlbedo) と、ブロックライト (floodfill と直接光、giBlockBounceAlbedo) で当たった面の色を分ける。
 * 履歴は両方が混ざった後の光なので、彩度だけを当たりの照度の比で混ぜて掛ける (giHistoryBounceAlbedo)
 */
vec3 shadeSecondaryHitGi(vec3 playerPos, vec3 normal, vec3 albedo, float skyLm, vec3 prevIndirect, vec3 blockDirect,
                         vec3 emission, vec3 transmittance) {
    vec3 sky = secondaryHitSky(normal, skyLm);
    vec3 skyE, blockE;
    secondaryHitDirect(playerPos, normal, skyLm, skyE, blockE);
    blockE += blockDirect;
    vec3 prevE = vec3(0.0);
    if (prevIndirect.x >= 0.0) {
#ifdef GI_TRACES_SKY
        // mix(sky, prevIndirect + sky * (1 - 遮蔽), GI_MULTI_BOUNCE) を空と履歴に分けた形
        skyE += sky * (1.0 - GI_MULTI_BOUNCE * LOOK_GI_SKY_OCCLUSION);
#else
        skyE += sky;
#endif
        prevE = prevIndirect * GI_MULTI_BOUNCE;
    } else {
        skyE += sky;
    }
    vec3 reflected = RCP_PI * (giSkyBounceAlbedo(albedo) * skyE + giBlockBounceAlbedo(albedo) * blockE
        + giHistoryBounceAlbedo(albedo, skyE, blockE) * prevE + albedo * minAmbientIrradiance());
    // ブロックライトは光源自体に色がある。白い面を経由するたびにルックの彩度を重ねず、面の色はアルベドで反映する
    float blockLum = luminance(blockE);
    float blockShare = blockLum / max(luminance(skyE) + blockLum, EPS * PHYSICAL_DARKEST);
    float saturation = mix(bounceSat, min(bounceSat, 1.0), blockShare);
    return giBounceGrade((reflected + emission) * transmittance, saturation);
}

// GI の履歴 (照度, GI_STRENGTH を外した値)。前フレームの画面の外なら x = -1
const float GI_HISTORY_EDGE = 0.002;
vec3 giHistoryAtPlayer(vec3 playerPos) {
    vec2 uv = playerToPreviousScreen(playerPos).xy;
    if (any(lessThan(uv, vec2(GI_HISTORY_EDGE))) || any(greaterThan(uv, vec2(1.0 - GI_HISTORY_EDGE))) || !screenHistoryValid()) return vec3(-1.0);
    return hdrFromStorePrev(textureLod(TEX_GI_HIST, uv, 0.0).rgb) / max(GI_EFFECTIVE_STRENGTH * LK_GI_BOUNCE, 1e-3);
}

/*
 * 二次ヒット点の設置光源・手持ち光の直接光の照度 (GI・反射の照り返し用)。光源シャドウ ON の時だけ
 * ヒット点の照明が floodfill だけだと、floodfill は光源から 2-3 ブロックで急に落ちるので、たいまつ 1 本の洞窟で
 * 照らされた壁からの照り返しがほとんど無く、光源の見えない側 (壁・天井・三人称の自分の背中) が真っ黒だった
 * - 画面に映っているヒット点 (screenTexel.x >= 0): deferred2 のデノイズ済みの直接光 (colortex6, 影込み)
 * - 画面外: ビンで一番強い光源を 1 本だけボクセルでトレースし、その可視率をビンの全光源の影なし照度に掛ける
 *   (光源ごとに追うと GI のレイ数 x 光源数のトレースになる。壁越しの光源を影なしで足すと光が漏れる)
 *   屈折や反射で直接見る面では、ガラスを通る影の色を可視率に残す
 * SECONDARY_HAND_SHADOWS を指定した水の屈折は手持ち光も地形の遮りを辿る。GI・反射では光源の裏を向く面だけ除く
 * 1 回の照り返しだけでは洞窟の壁の反射率 (0.2 前後) で光の当たる面の数 % にしかならず、影の側はまだ真っ黒だった。
 * 閉じた洞窟・部屋の多重反射 (反射率 rho で 1 / (1 - rho) 倍) と、ヒット点の floodfill (近距離しか届かない) の不足を
 * まとめて SECONDARY_BLOCKLIGHT_GAIN で補う (GI だけ。反射に映る面は直接光そのまま)
 */
// 多重反射 (GI_MULTI_BOUNCE) を入れた分は本物の多重反射が受け持つので、補いを 1 へ戻す
const float SECONDARY_BLOCKLIGHT_GAIN = 1.5 - 0.5 * GI_MULTI_BOUNCE;

/*
 * 当たりのビンの光源の影なし照度。strongest: 一番強い光源 (無ければ -1)
 * GI (nearField = false) では溶岩の光を LAVA_GI_DIRECT_GAIN 倍にする
 */
vec3 secondaryHitBinLights(vec3 fromVoxel, vec3 normal, bool nearField, out int strongest, out vec3 box) {
    strongest = -1;
    box = vec3(0.0);
    if (!isInLightVolume(fromVoxel)) return vec3(0.0);
    int bin = lightBinIndex(ivec3(fromVoxel));
    uint n = lightBinCount(bin);
    vec3 E = vec3(0.0);
    float strongestW = 0.0;
    // 反射のパスは nearField のみなので、GI 用の光源選びはコンパイル時に外す
#if GI_HIT_LIGHTS > 0 && !defined TRACE_EMISSIVE_REFLECTION
    /*
     * 画面の外の GI の当たり (画面に映る当たりと反射は deferred2 の結果を使う) は、光源が多いビンでは
     * GI_HIT_LIGHTS 個だけを等間隔 (起点は乱数) に拾い、拾った数の比で戻す。ビンは重要度の順なので明るい順に層別される。
     * 光源ごとに拾われる確率は GI_HIT_LIGHTS / n で、時間で平均すると全部を回した和と同じ
     */
    float stride = 1.0;
    float start = 0.0;
    uint count = n;
    if (!nearField && n > uint(GI_HIT_LIGHTS)) {
        stride = float(n) / float(GI_HIT_LIGHTS);
        start = hash1(pcgHash(floatBitsToUint(fromVoxel.x) ^ pcgHash(floatBitsToUint(fromVoxel.y + fromVoxel.z))) ^ uint(frameCounter)) * stride;
        count = uint(GI_HIT_LIGHTS);
    }
    for (uint i = 0u; i < count; i++) {
        uint k = min(uint(start + float(i) * stride), n - 1u);
#else
    for (uint k = 0u; k < n; k++) {
#endif
        int ci = lightBinEntry(bin, k);
#ifdef WATER_REFRACTION_RESOLVE
        LightInstance L = lightBinLight(bin, k);
        vec3 e = evalLightIrradiance(L, fromVoxel, normal, normal, nearField, false);
        if (nearField) {
            // 着色点と同じ形態係数で、根元の光は影なし、離れた広がりは影付きにする
            vec3 spread;
            box += lightBoxTerms(L, fromVoxel, normal, false, spread);
            if (maxOf(spread) > 0.0 && lightBoxSpreadReaches(L, fromVoxel, normal)) e += spread;
        }
#else
        LightInstance L = globalLights.lights[ci];
        vec3 e = evalLightIrradiance(L, fromVoxel, normal, normal, nearField);
#endif
        if (maxOf(e) <= 0.0) continue;
#ifndef TRACE_EMISSIVE_REFLECTION
        if (!nearField && isLavaLight(L)) e *= LAVA_GI_DIRECT_GAIN;
#endif
        E += e;
        float w = luminance(e);
        if (w > strongestW) { strongestW = w; strongest = ci; }
    }
#if GI_HIT_LIGHTS > 0 && !defined TRACE_EMISSIVE_REFLECTION
    E *= stride;
#endif
    return E;
}

/*
 * handScale: 手持ち光の分に掛ける倍率。GI では handLightIndirectScale() (HAND_LIGHT_SHADOW_STRENGTH) を渡す
 * GI_MODE 2/3 では手持ち光の陰の中の明るさの半分ほどがこの GI の照り返しで、残りが getHandLightFill なので、両方に同じ倍率を掛ける
 * 反射に映る面は照り返しではなく直接見える面なので 1 を渡す
 * nearField: 光源のすぐ周りの近距離の放射 (evalLightIrradiance) を含めるか。GI は false、反射は true
 */
vec3 secondaryHitBlockLight(vec3 playerPos, vec3 normal, ivec2 screenTexel, float handScale, bool nearField) {
#ifdef LIGHT_SHADOWS
    vec3 E = vec3(0.0);
    vec3 box = vec3(0.0);
    vec3 fromVoxel = playerToVoxel(playerPos + normal * TRACE_NORMAL_OFFSET);
    int strongest = -1;
    bool offScreenBin = false;
    if (screenTexel.x >= 0) {
    #ifdef GI_HIT_DIRECT_REUSE
        // colortex6.a は、近距離の放射を除いた影込みの照度の輝度の比 (deferred2 がビンの和と一緒に求める)。光源のループを回さない
        vec4 direct = texelFetch(colortex6, screenTexel, 0);
        E = nearField ? direct.rgb : direct.rgb * direct.a;
    #else
        // colortex6 は近距離の放射込み。除く時は、近距離の放射の無い影なし照度に deferred2 の可視率 (colortex7) を掛ける
        E = nearField ? texelFetch(colortex6, screenTexel, 0).rgb
                      : secondaryHitBinLights(fromVoxel, normal, false, strongest, box) * texelFetch(TEX_BLOCKLIGHT_HIST, screenTexel, 0).rgb;
    #endif
    } else if (isInLightVolume(fromVoxel)) {
        E = secondaryHitBinLights(fromVoxel, normal, nearField, strongest, box);
        offScreenBin = true;
    }
    #ifdef HAND_LIGHT
    const int hands = 2;
    #else
    const int hands = 0;
    #endif
    // 設置と手持ちで屈折の計算を共有し、反射パスで同じ本体を二重に展開しない
    for (int i = offScreenBin ? -1 : 0; i < hands; i++) {
        bool placed = i < 0;
        if (!placed || strongest >= 0) {
            vec4 lamp;
            vec3 toLight;
            float dist;
            HandLight h;
            if (placed) {
                lamp = globalLights.lights[strongest].posRadius;
            } else {
                bool mainHand = i == 0;
                int level = mainHand ? heldBlockLightValue : heldBlockLightValue2;
                if (level <= 0) continue;
                h = handLightAt(mainHand);
            #ifdef SECONDARY_HAND_SHADOWS
                // 手の影を辿っても、直接見る面には不透明面と同じく手の照り返しを残す
                if (nearField) {
                    E += h.emission * lightFalloff(distance(h.handPos, playerPos), h.range)
                        * (HAND_LIGHT_FILL * HAND_LIGHT_BRIGHTNESS * handLightIndirectScale());
                }
            #endif
                toLight = h.pos - playerPos;
                dist = length(toLight);
                if (dist >= h.range) continue;
                lamp = vec4(h.pos, h.range);
            }
        #ifdef WATER_LAMP_REFRACTION
            vec3 source = placed ? voxelToPlayer(lamp.xyz) : lamp.xyz;
            WaterLampPath path = waterLampPath(playerPos, source, normal, lamp.w);
        #endif
        #ifdef SECONDARY_HAND_SHADOWS
            #ifdef WATER_LAMP_REFRACTION
            bool skipWaterTint = path.absorbed;
            #else
            const bool skipWaterTint = false;
            #endif
            vec3 handE = vec3(0.0);
        #endif
            if (placed) {
            #ifndef SECONDARY_HAND_SHADOWS
                uint flags = blockLightTraceFlags() & ~(TRACE_ENTITIES | TRACE_PLAYER);
                #ifdef WATER_LAMP_REFRACTION
                bool skipWaterTint = path.absorbed;
                #else
                const bool skipWaterTint = false;
                #endif
            #endif
            #ifdef WATER_LAMP_REFRACTION
                if (path.absorbed) {
                    E *= path.transport * waterLampDiffuseRatio(normal, normalize(source - playerPos), path.direction);
                }
            #endif
            #ifndef SECONDARY_HAND_SHADOWS
                vec3 vis = blockLightShadow(traceVisibility(fromVoxel, lamp.xyz, flags, 0.5, 0.0, 0.0, skipWaterTint));
                E *= nearField ? vis : vec3(luminance(vis));
            #endif
            } else {
                vec3 emission = h.emission * h.flicker;
            #ifdef WATER_LAMP_REFRACTION
                vec3 direction = path.direction;
                emission *= path.transport;
            #else
                vec3 direction = toLight / max(dist, EPS);
            #endif
                float ndl = sphereLightNdotL(normal, direction, dist, h.radius);
            #ifdef SECONDARY_HAND_SHADOWS
                handE = emission * lightFalloff(dist, h.range) * (ndl * HAND_LIGHT_BRIGHTNESS * handScale);
            #else
                E += emission * lightFalloff(dist, h.range) * (ndl * HAND_LIGHT_BRIGHTNESS * handScale);
            #endif
            }
        #ifdef SECONDARY_HAND_SHADOWS
        #if defined HAND_LIGHT && defined HAND_LIGHT_RAYS
            bool traceHand = !placed && nearField && maxOf(handE) > 0.0 && isInVoxelVolume(fromVoxel);
        #else
            const bool traceHand = false;
        #endif
            // 手持ちの遮りを別の呼び出しにすると、設置光と同じトレースがもう一度展開される
            if (placed || traceHand) {
                vec3 target = placed ? lamp.xyz : playerToVoxel(lamp.xyz);
                uint flags = blockLightTraceFlags() & ~(TRACE_ENTITIES | TRACE_PLAYER);
                vec3 vis = traceVisibility(fromVoxel, target, flags, 0.5, 0.0, 0.0, skipWaterTint);
                if (placed) E *= blockLightShadow(vis);
            #if defined HAND_LIGHT && defined HAND_LIGHT_RAYS
                else handE *= mix(vec3(1.0), vis, HAND_DIRECT_SHADOW_STRENGTH);
            #endif
            }
            if (!placed) E += handE;
        #endif
        }
        if (placed && nearField) {
        #ifdef WATER_REFRACTION_RESOLVE
            E += box;
        #else
            E += sumBinBoxIrradiance(fromVoxel, normal);
        #endif
        }
    }
    return E;
#else
    return vec3(0.0);
#endif
}

// 反射に映る 2 次ヒット点の拡散の放射輝度。shadeSecondaryHit に設置光源・手持ち光源の直接光を足す (倍率は掛けない)
// unitE: shadeSecondaryHit(playerPos, normal, vec3(1.0), skyLm)。アルベドに比例するので、呼び出し側が借りる処理と共有できる
vec3 shadeSecondaryHitReflectedFrom(vec3 unitE, vec3 playerPos, vec3 normal, vec3 albedo, ivec2 screenTexel) {
    return albedo * (unitE + RCP_PI * secondaryHitBlockLight(playerPos, normal, screenTexel, 1.0, true));
}

/*
 * 2 次ヒット点の発光 (albedo に掛ける放射輝度)。GI のレイが光源として拾う
 * 登録した光源 (たいまつ・グロウストーンなど) の光は着色点の直接光 (colortex6) と floodfill が数えているので除く
 * 溶岩は直接光を水平に間引いて登録している (deferred.csh) ので表面の発光を残す
 * 登録していない発光 (labPBR の発光、鉱物ブロック DECORATIVE_BLOCK_LIGHTS = 1、溶岩) は GI の方式によらず足す
 */
bool isRegisteredLightHit(int voxelId, int materialId) {
    if (materialId == MAT_EMISSIVE_ENTITY || isEmissiveHandMaterial(materialId) || materialId == MAT_LIGHTNING) return true;
    int light = getBlockLightIndex(voxelId);
    return light != LIGHT_NONE && (getLightDef(light).info.x & LIGHT_FLAG_FLUID) == 0u;
}

float secondaryHitEmission(float emission, int voxelId, int materialId) {
    if (emission <= 0.0 || isRegisteredLightHit(voxelId, materialId)) return 0.0;
    return emission * EMISSION_LUMINANCE * EMISSION_STRENGTH;
}

// 画面に映ったヒット点 (G バッファ h) の発光。ヒット点が属するボクセルは面から少し内側のセル
const float VOXEL_HIT_INSET = 0.05;
float screenHitEmission(GBufferData h, vec3 hitPlayer) {
    if (h.emission <= 0.0) return 0.0;
    uint voxelData = readVoxelBlock(ivec3(floor(playerToVoxel(hitPlayer - h.geoNormal * VOXEL_HIT_INSET))));
    // ID の無い発光ブロック (GENERIC_LIGHT) も登録した光源と同じ。直接光と floodfill が数えているので GI の発光に足さない
    if (isGenericLightVoxel(voxelData)) return 0.0;
    return secondaryHitEmission(h.emission, unpackVoxelBlockId(voxelData), h.materialId);
}

// 画面に映らないボクセルのヒットで分かる登録外の発光は溶岩だけ (G バッファの推定値 0.12-0.3 の中ほど)
const float LAVA_HIT_EMISSION = 0.2;

// CIE の曇天の空の天頂への倍率 (1 + 2 sinθ) の、水平面の照度を一様な空とそろえる係数 (∫(1 + 2 sinθ) cosθ dω = 7π/3)
const float RAIN_SKY_CIE_NORM = 3.0 / 7.0;

/*
 * 反射が何にも当たらなかった時の空 (太陽円盤なし)
 * 下向きの反射は地面に遮られる (Kappa の horizon 減衰)、スカイライトの低い所は空を映さない
 * 粗い面ほど空の SH (余弦畳み込み) に寄せて反射をぼかす
 */
vec3 skyReflectionFallback(vec3 dir, float skyLm, float perceptualRoughness) {
#ifdef HAS_SKY
    float horizon = exp(-max(-dir.y, 0.0) * 1.77);
    vec3 sharp = getSkyRadiance(dir);
    // 反射の空は照度ではなく放射輝度なので gatherSurfaceLights では集めない
    vec3 blurry = getSkyIrradiance(dir) * (RCP_PI * SH_LOOK_UNDO);
    float blur = saturate(perceptualRoughness * 1.5);
    vec3 sky = mix(sharp, blurry, blur);
#ifdef CLOUD_RAIN_KEEPS_SHAPE
    /*
     * 雨の日は、雲のバッファの空 (雲の向こうを雨雲の層の下面の灰色に置き換えたもの) と同じ灰色にそろえる (晴れは割合 0)
     * 一様な灰色では水面の傾きで映る明るさが変わらず、雨の輪が映らなかった。曇天の空は天頂が地平線の約 3 倍明るい
     * (CIE の曇天の空 L ∝ (1 + 2 sinθ)、Moon & Spencer 1942) ので、水平面の照度が一様な灰色と同じになるよう 3/7 を掛けて入れる。
     * 粗い面は広い範囲の平均なので差を弱める
     */
    float overcast = mix(RAIN_SKY_CIE_NORM * (1.0 + 2.0 * max(dir.y, 0.0)), 1.0, blur);
    sky = mix(sky, frameData.skyParams[6].rgb * overcast, frameData.skyParams[6].a);
#endif
    return sky * horizon * skylightCurve(skyLm);
#else
    return getSkyRadiance(dir) * 0.5;
#endif
}

/*
 * ボクセル空間で反射・GI のレイを飛ばしたヒット点の色 (REFLECTIONS=3, GI_MODE=3)
 * ヒット点が画面に映っていればその色 (照明済みのシーン色) を使い、無ければ代わりのアルベドで照らす
 * 戻り値 a = 1 ならヒット
 */
const float VOXEL_RAY_OFFSET = 0.05;        // 面から法線方向に浮かせる量 (ブロック)
const float VOXEL_RAY_OFFSET_DIST = 0.01;   // 距離 1 ブロックあたりの追加量 (深度から復元した位置とジッターの誤差が距離に比例するため)
const float VOXEL_RAY_FACE_EPS = 0.01;      // 固体セルから押し出した時の面からの距離 (ブロック)

/*
 * ボクセルのレイの始点 (player 空間)。面から少し浮かせ、それでも固体セルの中なら法線の主軸方向に隣のセルへ押し出す
 * 深度から復元した位置は遠いほど面からずれる。traceVoxelRay は開始セルを判定しないので、浮かせ方が足りないと
 * ブロックの境目でだけ隣の床に当たり、床に格子状の明るい線が出る (EXTREME の GI_MODE=3 で観察)
 */
vec3 voxelRayOrigin(vec3 playerPos, vec3 geoNormal) {
    vec3 v = playerToVoxel(playerPos + geoNormal * (VOXEL_RAY_OFFSET + VOXEL_RAY_OFFSET_DIST * length(playerPos)));
    ivec3 c = ivec3(floor(v));
    if (isInVoxelVolume(c) && isVoxelOpaque(fetchVoxelBlockId(c))) {
        vec3 a = abs(geoNormal);
        int axis = a.x >= a.y && a.x >= a.z ? 0 : (a.y >= a.z ? 1 : 2);
        v[axis] = geoNormal[axis] > 0.0 ? float(c[axis]) + 1.0 + VOXEL_RAY_FACE_EPS : float(c[axis]) - VOXEL_RAY_FACE_EPS;
    }
    return voxelToPlayer(v);
}

/*
 * 画面の画素が当たりと同じ面か。同じ向きで同じ平面の上にあれば、投影したその画素は当たりの点そのもの
 * 距離だけで見ると、底面の当たりがカメラから見える側面や手前のブロックの色を借り、面の中で別の面の模様と一色が混ざった
 * texel と scenePlayer を返す。false なら画面に映っていない (画面外・手前に隠れている・別の面)
 */
const float VOXEL_SCREEN_NORMAL_COS = 0.9;   // 画面の幾何法線と当たりの面の法線の cos の下限
const float VOXEL_SCREEN_PLANE_ABS = 0.08;   // 当たりの平面からの距離の許容 (ブロック)。土の道・耕地の 1/16 低い上面を含める
const float VOXEL_SCREEN_PLANE_REL = 0.004;  // 距離 1 ブロックあたりの追加 (深度の精度)

// カメラに背を向けた面 (橋の底面など) は画面のどの画素にも映らない。面に沿った移動では向きの判定は変わらない
bool voxelFaceTowardsCamera(vec3 hitPlayer, vec3 hitNormal) {
    return dot(hitNormal, hitPlayer) < 0.0;
}

#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && defined GLASS_TRACE_RESOLVE
bool voxelHitOnScreen(vec3 hitPlayer, vec3 hitNormal, out ivec2 texel, out vec3 scenePlayer, out vec2 uv) {
#else
bool voxelHitOnScreen(vec3 hitPlayer, vec3 hitNormal, out ivec2 texel, out vec3 scenePlayer) {
#endif
    texel = ivec2(-1);
    scenePlayer = vec3(0.0);
    if (!voxelFaceTowardsCamera(hitPlayer, hitNormal)) return false;
    vec3 s = viewToScreen(playerToView(hitPlayer));
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && defined GLASS_TRACE_RESOLVE
    uv = s.xy;
#endif
    if (any(lessThanEqual(s.xy, vec2(0.0))) || any(greaterThanEqual(s.xy, vec2(1.0))) || s.z <= 0.0 || s.z >= 1.0) return false;
    texel = ivec2(s.xy * viewSize());
    float d = texelFetch(depthtex1, texel, 0).r;
    if (d >= 1.0 || isHandDepth(d)) return false;
    scenePlayer = screenToPlayer(vec3(s.xy, d));
    vec3 sceneGeo = octDecode(unpack2x8(texelFetch(colortex2, texel, 0).b));
    if (dot(sceneGeo, hitNormal) < VOXEL_SCREEN_NORMAL_COS) return false;
    return abs(dot(scenePlayer - hitPlayer, hitNormal)) < VOXEL_SCREEN_PLANE_ABS + VOXEL_SCREEN_PLANE_REL * length(hitPlayer);
}

#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && defined GLASS_TRACE_RESOLVE
bool voxelHitOnScreen(vec3 hitPlayer, vec3 hitNormal, out ivec2 texel, out vec3 scenePlayer) {
    vec2 uv;
    return voxelHitOnScreen(hitPlayer, hitNormal, texel, scenePlayer, uv);
}

bool voxelScreenMaterialMatches(ivec2 texel, int block);
#endif

bool voxelScreenThroughWater(ivec2 texel, float depth, int block) {
    if (texelFetch(depthtex0, texel, 0).r >= depth) return false;
    vec3 n;
    vec2 lm;
    int frontMat;
    decodeTranslucentData(texelFetch(colortex5, texel, 0), n, lm, frontMat);
    if (frontMat != MAT_WATER) return false;
#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && defined GLASS_TRACE_RESOLVE
    return voxelScreenMaterialMatches(texel, block);
}

bool voxelScreenMaterialMatches(ivec2 texel, int block) {
#endif
    // ブロック ID は画面にはないので、不透明な地形か、葉の当たりと葉の材質が一致するかまで確かめる
    int mat = readMaterialId(texel);
#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
    if (isSeagrassOrKelp(block)) return mat == MAT_UNDERWATER_PLANT;
#endif
    return mat > MAT_NONE && mat != MAT_PLANT && mat < MAT_UNDERWATER_PLANT && (mat == MAT_LEAVES) == (block == BLOCK_LEAVES);
}

/*
 * 当たりから面に沿って整数ブロックずらした点 (同じブロック・同じ面・同じテクスチャの位置) が画面に映っていればその色を、
 * 照明の近似の比 (当たり / 借りた点) で明るさだけ直して返す。ブロックのテクスチャはブロックごとに繰り返すので、
 * 画面に映る同じ面の模様と境目が揃ったまま続く (周りの平均だとぼけた帯になった)
 * カメラから遠ざかる向きにずらす (手前の物に隠れた面は、奥ほど画面に映っている)
 * 明るさの比は輝度だけで取る (色ごとの比にすると、色付きの影の 1 タップの差で所々が染まった)
 * throughWater: 水越しに映っている点だけ借りる (岸の草ブロックの側面の縁など、水面より上の色を水底に借りない)
 * 借りた色は画面の発光込みなので、発光は足さない
 * 借りる点を探すこと (findVoxelBorrowPoint) と、照明の比で色を作ること (voxelBorrowColor) に分けてある。重い照明の近似を
 * 呼ぶ場所が 1 つで済むよう、呼び出し側が借りる点を決めてからループの中で照らす
 */
const int VOXEL_BORROW_TRIES = 6;
const vec2 VOXEL_BORROW_RATIO_CLAMP = vec2(0.0, 4.0);

// q, qt: 借りる点とその画面のテクセル。戻り値 false = 借りる点が無い
bool findVoxelBorrowPoint(vec3 hitPlayer, vec3 hitNormal, int hitBlock, bool throughWater, out vec3 q, out ivec2 qt) {
    q = hitPlayer;
    qt = ivec2(-1);
    if (!voxelFaceTowardsCamera(hitPlayer, hitNormal)) return false;
    vec3 nAbs = abs(hitNormal);
    ivec2 tAxes = nAbs.x > 0.5 ? ivec2(2, 1) : nAbs.y > 0.5 ? ivec2(0, 2) : ivec2(0, 1);
    if (abs(hitPlayer[tAxes.y]) > abs(hitPlayer[tAxes.x])) tAxes = tAxes.yx;
    vec3 awaySign = vec3(sign(hitPlayer.x), -sign(hitPlayer.y), sign(hitPlayer.z));
    // 試す順: 主軸 +1, +2 / 副軸 +1, -1 / 主軸 +3, -1
    for (int k = 0; k < VOXEL_BORROW_TRIES && qt.x < 0; k++) {
        int axis = (k == 2 || k == 3) ? tAxes.y : tAxes.x;
        float steps = k == 0 ? 1.0 : k == 1 ? 2.0 : k == 2 ? 1.0 : k == 3 ? -1.0 : k == 4 ? 3.0 : -1.0;
        vec3 p = hitPlayer;
        p[axis] += awaySign[axis] * steps;
        ivec3 pCell = ivec3(floor(playerToVoxel(p - hitNormal * 0.5)));
        if (!isInVoxelVolume(pCell) || fetchVoxelBlockId(pCell) != hitBlock) continue;
        ivec3 outside = ivec3(floor(playerToVoxel(p + hitNormal * 0.5)));
        if (!isInVoxelVolume(outside) || isVoxelOpaque(fetchVoxelBlockId(outside))) continue;
        ivec2 pt;
        vec3 pScene;
        if (!voxelHitOnScreen(p, hitNormal, pt, pScene)) continue;
        if (throughWater && !voxelScreenThroughWater(pt, texelFetch(depthtex1, pt, 0).r, hitBlock)) continue;
        q = p;
        qt = pt;
    }
    return qt.x >= 0;
}

// 借りた色 (借りた点の画面の色を、当たりの点と借りた点の照明の明るさの比で直す)。借りた点が暗くて比が取れなければ false
bool voxelBorrowColor(ivec2 qt, vec3 Ehit, vec3 Eq, out vec3 color) {
    color = vec3(0.0);
    if (luminance(Eq) <= 1e-6 * PHYSICAL_DARKEST) return false;
    color = hdrFromStore(texelFetch(colortex0, qt, 0).rgb) * clamp(luminance(Ehit) / luminance(Eq), VOXEL_BORROW_RATIO_CLAMP.x, VOXEL_BORROW_RATIO_CLAMP.y);
    return true;
}

/*
 * 当たりの点の照明 unitE (shadeSecondaryHit(hitPlayer, hitNormal, vec3(1.0), skyLm, false)) と、借りた色 (color) を作る
 * 戻り値 true = 借りられた。false = 借りられない (呼び出し側が unitE で代わりの色を作る)
 * 照明の近似は重く、呼ぶ所ごとに本体が展開される。当たりの点と借りる点を、回数を実行時に決める 1 つのループの 1 か所で呼んで、
 * 展開を 1 つにする
 */
#if defined TRACE_EMISSIVE_REFLECTION && RAY_HAS_VOXEL_ONLY_REFLECTIONS
bool shadeSecondaryHitBorrowing(vec3 hitPlayer, vec3 hitNormal, int hitBlock, float skyLm, out vec3 unitE, out vec3 color, bool voxelOnly) {
#else
bool shadeSecondaryHitBorrowing(vec3 hitPlayer, vec3 hitNormal, int hitBlock, float skyLm, out vec3 unitE, out vec3 color) {
#endif
    vec3 q;
    ivec2 qt;
#if defined TRACE_EMISSIVE_REFLECTION && RAY_HAS_VOXEL_ONLY_REFLECTIONS
    int steps = !voxelOnly && findVoxelBorrowPoint(hitPlayer, hitNormal, hitBlock, false, q, qt) ? 2 : 1;
#else
    int steps = findVoxelBorrowPoint(hitPlayer, hitNormal, hitBlock, false, q, qt) ? 2 : 1;
#endif
    unitE = vec3(0.0);
    color = vec3(0.0);
    for (int i = 0; i < steps; i++) {
        /*
         * コースティクスは掛けない。水の中から見上げた全反射は水底・池の壁に当たり、集光の細い線を当たりごとに 1 点で拾うと、
         * 半分の解像度とジッターで水面に横の線と明るい粒が並んだ (借りる時の比も、2 点の集光の比で跳ねる)
         */
        vec3 E = shadeSecondaryHit(i == 0 ? hitPlayer : q, hitNormal, vec3(1.0), skyLm, false);
        if (i == 0) unitE = E;
        else if (voxelBorrowColor(qt, unitE, E, color)) return true;
    }
    return false;
}

#if (defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)) || (defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && defined GLASS_TRACE_SHADE)
// 色はバニラの各モデル面のアルベド x 発光推定の平均。照明用の色や減衰は像の放射輝度に使わない
vec3 emissiveShapeRadiance(int id, int light, LightDef def, uint part, vec3 local, vec3 normal, vec3 albedo) {
    uint flags = def.info.x;
    vec3 glow = vec3(0.0);
#if !(defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && defined GLASS_TRACE_SHADE)
    if (part == REFLECT_LIGHT_BOX) {
        bool facing = (flags & LIGHT_FLAG_FACING) != 0u;
        if (!facing || dot(normal, facingDirection(blockLightFacing(id))) > 0.5) {
            vec3 axes = abs(normal);
            int axis = axes.x > 0.5 ? 0 : axes.y > 0.5 ? 1 : 2;
            float side = normal[axis];
            vec2 uv = axis == 0 ? vec2(-side * local.z, -local.y)
                : axis == 1 ? vec2(local.z, side * local.x) : vec2(side * local.x, -local.y);
            uv += 0.5;
            LightFaceMask m = (flags & LIGHT_FLAG_EMISSION_MASK) != 0u
                ? readLightMask(light, facing ? LIGHT_FACE_FRONT : lightFaceClass(axis, side)) : wholeLightFace();
            if (all(greaterThanEqual(uv, m.rect.xy)) && all(lessThan(uv, m.rect.zw))) {
                float emission = m.ratio;
                if (m.gridScale > 0.0) {
                    uvec2 q = uvec2(min(floor(4.0 * (uv - m.rect.xy) / (m.rect.zw - m.rect.xy)), vec2(3.0)));
                    uint word = q.y < 2u ? m.grid.x : m.grid.y;
                    emission = float((word >> (4u * (q.x + 4u * (q.y & 1u)))) & 15u) * (m.gridScale / 15.0);
                } else if (light != LIGHT_SEA_LANTERN) {
                    emission *= smoothstep(0.55, 0.9, maxOf(linearToSrgb(albedo)));
                }
                glow = (light == LIGHT_SEA_LANTERN ? vec3(0.444, 0.524, 0.483) : albedo) * emission;
            }
        }
    } else if (part == REFLECT_LIGHT_BODY) {
#else
    if (part == REFLECT_LIGHT_BODY) {
#endif
        if (light == LIGHT_END_ROD) glow = vec3(0.974, 0.898, 0.781);
        // 画面のポータル (gbuffers_translucent) と同じく、テクスチャの色をそのまま光らせる
        else if (light == LIGHT_NETHER_PORTAL) glow = albedo;
        else if (light >= LIGHT_LANTERN && light <= LIGHT_COPPER_LANTERN) {
            float height = local.y + 0.5 - (isHangingLantern(id) ? LANTERN_HANGING_OFFSET : 0.0);
            float u = abs(normal.x) > 0.5 ? local.z : local.x;
            if (abs(normal.y) < 0.5 && abs(u) <= 2.0 * REFLECT_MODEL_UNIT
                    && height >= REFLECT_MODEL_UNIT && height <= 6.0 * REFLECT_MODEL_UNIT) {
                // 窓だけに面全体の平均を配るので、暗い枠まで一様に光らせない
                glow = light == LIGHT_LANTERN ? vec3(0.417, 0.250, 0.079) * 2.1
                    : light == LIGHT_SOUL_LANTERN ? vec3(0.101, 0.314, 0.327) * 2.1 : vec3(0.233, 0.297, 0.162) * 2.1;
            }
        } else if (light <= LIGHT_COPPER_TORCH) {
            vec3 p = local + 0.5;
            if (isWallTorch(id)) {
                p = (p - emissiveWallTorchPivot(id)) * emissiveWallTorchBasis(id);
            }
            if (p.y >= 6.0 * REFLECT_MODEL_UNIT) glow = light == LIGHT_TORCH ? vec3(0.506, 0.374, 0.165) : def.color.rgb * 0.5;
        } else {
            // ロウソクの芯と炎の箱は全体が光る
            glow = def.color.rgb * 0.5;
        }
    }
    return (albedo * 0.01 + glow * emissionKindGain(flags) * EMISSION_STRENGTH) * getVisibleEmissionLuminance();
}
#endif

#if defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
// アイテムの表示はブロックを置いた時より小さく、光源の中心もモデルの原点とは異なる
const float REFLECT_ITEM_SCALE = 0.5;

bool reflectedItemHit(int light, vec3 origin, vec3 direction, mat3 basis, vec4 sourceColor, inout float t, out vec3 radiance) {
    bool rod = light == LIGHT_END_ROD;
    bool torch = light >= LIGHT_TORCH && light <= LIGHT_COPPER_TORCH;
    bool lantern = light >= LIGHT_LANTERN && light <= LIGHT_COPPER_LANTERN;
    bool cube = !rod && !torch && !lantern;
    float pivotY = rod || cube ? 0.5 : torch ? 5.0 / 16.0 : 3.5 / 16.0;
    vec3 ro = origin * basis / REFLECT_ITEM_SCALE + vec3(0.5, pivotY, 0.5);
    vec3 rd = direction * basis / REFLECT_ITEM_SCALE;
    vec3 invDir = mix(vec3(-1.0), vec3(1.0), greaterThanEqual(rd, vec3(0.0))) / max(abs(rd), vec3(1e-7));
    vec3 n = vec3(0.0);
    float hit = t;
    uint part = REFLECT_LIGHT_NONE;
    int pieces = rod || lantern ? 2 : 1;
    for (int i = 0; i < pieces; i++) {
        bool frame = i != 0;
        vec3 lo = cube ? vec3(0.0) : rod ? (frame ? ROD_BASE_MIN : ROD_CORE_MIN)
            : torch ? TORCH_MIN : (frame ? LANTERN_CAP_MIN : LANTERN_BODY_MIN);
        vec3 hi = cube ? vec3(16.0) : rod ? (frame ? ROD_BASE_MAX : ROD_CORE_MAX)
            : torch ? TORCH_MAX : (frame ? LANTERN_CAP_MAX : LANTERN_BODY_MAX);
        vec3 sn;
        if (emissiveBoxHit(ro, invDir, lo, hi, 0.0, hit, sn)) {
            part = cube ? REFLECT_LIGHT_BOX : frame ? REFLECT_LIGHT_FRAME : REFLECT_LIGHT_BODY;
            n = sn;
        }
    }
    if (part == REFLECT_LIGHT_NONE) return false;
    t = hit;
    vec3 local = ro + rd * hit - 0.5;
    vec3 glow = vec3(0.0);
    if (cube) {
        glow = light == LIGHT_SEA_LANTERN ? vec3(0.444, 0.524, 0.483) : sourceColor.rgb * 0.65;
    } else if (part == REFLECT_LIGHT_BODY) {
        if (light == LIGHT_END_ROD) glow = vec3(0.974, 0.898, 0.781);
        else if (light <= LIGHT_COPPER_TORCH) {
            if (local.y + 0.5 >= 6.0 * REFLECT_MODEL_UNIT) glow = light == LIGHT_TORCH ? vec3(0.506, 0.374, 0.165) : sourceColor.rgb * 0.5;
        } else {
            float u = abs(n.x) > 0.5 ? local.z : local.x;
            float height = local.y + 0.5;
            if (abs(n.y) < 0.5 && abs(u) <= 2.0 * REFLECT_MODEL_UNIT && height >= REFLECT_MODEL_UNIT && height <= 6.0 * REFLECT_MODEL_UNIT) {
                glow = light == LIGHT_LANTERN ? vec3(0.417, 0.250, 0.079) * 2.1
                    : light == LIGHT_SOUL_LANTERN ? vec3(0.101, 0.314, 0.327) * 2.1 : vec3(0.233, 0.297, 0.162) * 2.1;
            }
        }
    }
    radiance = vec3(0.22, 0.12, 0.05) * 0.01 + glow * sourceColor.a;
    return true;
}

bool reflectedEntityHit(int light, vec3 ro, vec3 rd, inout float t, out vec3 colorScale) {
    vec3 invDir = mix(vec3(-1.0), vec3(1.0), greaterThanEqual(rd, vec3(0.0))) / max(abs(rd), vec3(1e-7));
    colorScale = vec3(1.0);
    bool blaze = light == LIGHT_ENTITY_BLAZE;
    bool squid = light == LIGHT_ENTITY_GLOW_SQUID;
    bool flame = light == LIGHT_ENTITY_FLAME;
    int pieces = blaze ? 7 : squid ? 5 : flame ? 2 : 1;
    bool found = false;
    // 箱の交差を形ごとに展開すると、極限の反射 compute が局所メモリへ落ちる
    for (int i = 0; i < pieces; i++) {
        vec3 center = vec3(0.0);
        vec3 halfSize = vec3(0.14);
        if (blaze) {
            // 胴を囲む棒が頭と別に見えるように、棒の間は空ける
            float angle = float(i - 1) * (TAU / 6.0) + frameTimeCounter;
            center = i == 0 ? vec3(0.0, 0.48, 0.0) : vec3(cos(angle) * 0.43, i < 4 ? 0.03 : -0.38, sin(angle) * 0.43);
            halfSize = i == 0 ? vec3(0.24) : vec3(0.057, 0.32, 0.057);
        } else if (squid) {
            int arm = i - 1;
            vec2 offset = vec2((arm & 1) == 0 ? -0.19 : 0.19, arm < 2 ? -0.18 : 0.18);
            center = i == 0 ? vec3(0.0, 0.16, 0.0) : vec3(offset.x, -0.28, offset.y);
            halfSize = i == 0 ? vec3(0.32, 0.27, 0.29) : vec3(0.065, 0.27, 0.065);
        } else if (flame) {
            center = i == 0 ? vec3(0.0, -0.18, 0.0) : vec3(-0.09, 0.35, 0.06);
            halfSize = i == 0 ? vec3(0.29, 0.43, 0.29) : vec3(0.14, 0.33, 0.16);
        } else if (light == LIGHT_ENTITY_MAGMA_CUBE || light == LIGHT_ENTITY_TNT || light == LIGHT_ENTITY_END_CRYSTAL) halfSize = vec3(0.48);
        else if (light == LIGHT_ENTITY_TNT_MINECART) halfSize = vec3(0.49, 0.31, 0.35);
        else if (light == LIGHT_ENTITY_CREEPER) halfSize = vec3(0.26, 0.72, 0.22);
        else if (light == LIGHT_ENTITY_ALLAY) halfSize = vec3(0.17, 0.28, 0.14);
        else if (light == LIGHT_ENTITY_SPECTRAL_ARROW || light == LIGHT_ENTITY_FIREWORK) halfSize = vec3(0.052, 0.23, 0.052);
        else if (light == LIGHT_ENTITY_FIREBALL || light == LIGHT_ENTITY_DRAGON_FIREBALL) halfSize = vec3(0.23);
        vec3 n;
        if (emissiveBoxHit(ro - center, invDir, -halfSize / REFLECT_MODEL_UNIT, halfSize / REFLECT_MODEL_UNIT, 0.0, t, n)) {
            colorScale = flame && i == 1 ? vec3(0.85, 0.57, 0.42) : vec3(1.0);
            found = true;
        }
    }
    return found;
}

bool dynamicReflectionAvailable() {
    bool available = false;
#ifdef HAND_LIGHT
    available = frameData.handReflection[0].w > 0.0 || frameData.handReflection[1].w > 0.0;
#endif
#ifdef ENTITY_LIGHTS
    available = available || frameData.entityReflectionCount != 0u;
#endif
    return available;
}

vec4 traceDynamicReflection(vec3 originPlayer, vec3 originVoxel, vec3 dir, inout float t) {
    vec4 result = vec4(0.0);
#ifdef HAND_LIGHT
    const uint hands = 2u;
#else
    const uint hands = 0u;
#endif
#ifdef ENTITY_LIGHTS
    uint count = min(frameData.entityReflectionCount, uint(ENTITY_REFLECTION_MAX)) + hands;
#else
    const uint count = hands;
#endif
    for (uint i = 0u; i < count; i++) {
        bool hand = i < hands;
        vec4 source = vec4(0.0);
#ifdef HAND_LIGHT
        if (hand) source = frameData.handReflection[i];
#endif
#ifdef ENTITY_LIGHTS
        if (!hand) source = frameData.entityReflection[i - hands];
#endif
        if (source.w <= 0.0) continue;
        vec3 delta = source.xyz - (hand ? originPlayer : originVoxel);
        float along = dot(delta, dir);
        const float ENTITY_IMAGE_BOUND = 0.85;
        float bound = hand ? REFLECT_ITEM_SCALE : ENTITY_IMAGE_BOUND;
        if (along <= 0.0 || along > t + bound || dot(delta, delta) - along * along > sqr(bound)) continue;
        float weight = emissiveReflectionOwnership(length(delta)) * emissiveReceiverOwnership(length(originPlayer));
        if (weight <= 0.0) continue;
        vec4 sourceColor = vec4(0.0);
        mat3 basis = mat3(1.0);
#ifdef HAND_LIGHT
        if (hand) {
            sourceColor = frameData.handReflectionColor[i];
            basis = frameData.handReflectionBasis[i];
        }
#endif
#ifdef ENTITY_LIGHTS
        if (!hand) sourceColor = frameData.entityReflectionColor[i - hands];
#endif
        int light = int(source.w);
        vec3 color;
        if (light < LIGHT_ENTITY_BLAZE) {
            if (reflectedItemHit(light, -delta, dir, basis, sourceColor, t, color)) result = vec4(color, weight);
        } else if (reflectedEntityHit(light, -delta, dir, t, color)) {
            result = vec4(color * sourceColor.rgb * sourceColor.a, weight);
        }
    }
    if (result.a > 0.0) result.rgb *= EMISSION_STRENGTH * getVisibleEmissionLuminance();
    return result;
}
#endif

/*
 * SSR が画面の発光画素に当たった時の像の倍率 (gain = emissiveImageGain)。画面に見えている光源のローブは距離によらず像へ渡すので
 * (lib/light/blocklight.glsl の emissiveScreenOwnership)、ここも距離で弱めない
 */
float emissiveScreenImageGain(ivec2 texel, float gain, bool placed, bool dynamicLight) {
    // 手持ちで照らした面に対しても、設置光源の倍率の条件 (ライトマップ) は変えない
    if ((placed || (dynamicLight && isMovingEntityMaterial(readMaterialId(texel)))) && readGBufferEmission(texel) > 0.0) return gain;
    return 1.0;
}

#if defined REFLECTION_VOXEL_FACE_READ && RAY_REFLECTION_VOXEL_TEXTURE > 0
// 反射は半分の解像度なので画素 2 つ分、かすめる面で足跡が無限に伸びないよう cos の下限
const float REFLECTION_FACE_FOOTPRINT_SCALE = 2.0;
const float REFLECTION_FACE_MIN_COS = 0.05;
/*
 * 粗い反射 (VNDF の 1 本と時間の蓄積) のローブの広がり (当たりまでの 1 ブロックあたり)。呼び出し側が反射ごとに入れる
 * 細かいミップのまま読むと、フレームごとに散る向きで模様の 1 テクセルを拾い、蓄積しきれない砂目が水面に残った
 */
float reflectionFaceSpread = 0.0;
#endif

vec4 traceVoxelRadiance(vec3 originPlayer, vec3 dir, float maxDist, float skyLm, bool useSceneColor
#if defined TRACE_EMISSIVE_REFLECTION && RAY_HAS_VOXEL_ONLY_REFLECTIONS
        , bool voxelOnly, bool waterTop
#endif
#if defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
        , bool emissive, bool dynamicEmissive, bool shadeWorld, float emissiveGain, out float hitDist, out bool hitEmissive
#endif
) {
    vec3 hitVoxel, hitNormal;
    int hitBlock;
    vec3 originVoxel = playerToVoxel(originPlayer);
#if defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
    uint hitPart;
    hitDist = maxDist;
    hitEmissive = false;
    float dynamicDist = min(maxDist, REFLECT_LIGHT_RANGE);
    vec4 dynamicHit = dynamicEmissive ? traceDynamicReflection(originPlayer, originVoxel, dir, dynamicDist) : vec4(0.0);
    if (!emissive && !shadeWorld && dynamicHit.a == 0.0) return vec4(0.0);
    // 発光エンティティと手より前に遮るブロックがあるか、既存の 1 本で確かめる
    float voxelLimit = dynamicHit.a > 0.0 ? dynamicDist : maxDist;
    // 方式 4 は SSR の代わりに、地形まで辿る同じレイで遠くの設置光源の形も拾う
    float shapeRange = emissive ? REFLECT_LIGHT_RANGE : 0.0;
#if REFLECTIONS == 4
    if (waterTop) shapeRange = voxelLimit;
#endif
    if (!traceReflectionVoxelRay(originVoxel, dir, voxelLimit, shapeRange, hitPart, hitVoxel, hitNormal, hitBlock)) {
        if (dynamicHit.a > 0.0) {
            hitDist = dynamicDist;
            hitEmissive = true;
        }
        return vec4(dynamicHit.rgb * emissiveGain, dynamicHit.a);
    }
    hitDist = distance(hitVoxel, originVoxel);
    hitEmissive = hitPart != REFLECT_LIGHT_NONE;
    if (!shadeWorld && !hitEmissive) return vec4(0.0);
#else
#if defined GI_RAY_SKY && GI_MODE == 3
    // GI (反射でない呼び出し): 空を見たかをレイが決めるので、照り返しが届く距離 maxDist より遠くまで辿る。遠い当たりは空を遮るだけ (a = 2)
    // 当たった面のスカイライトも使わない。画面に映る当たりは前フレームの GI の履歴 (空の光込み) が、映らない当たりは太陽と floodfill が受け持つ
    float traceDist = useSceneColor ? maxDist : max(maxDist, float(GI_SKY_RAY_DISTANCE));
    if (!useSceneColor) skyLm = 0.0;
#else
    float traceDist = maxDist;
#endif
#ifdef GI_SKY_RAY_COARSE
    // 照り返しが届く距離までを細かく辿り、その先の空の区間は粗いセルで遮りだけを見る (lib/light/trace.glsl traceVoxelSkyCoarse)
    traceDist = maxDist;
#endif
#if VOXEL_RAY_LOD_MODE > 0 || VOXEL_FAR_RANGE > 0
    // GI だけ距離の LOD と粗い段で辿る (lib/light/trace.glsl traceVoxelRayGi)。反射は鏡像の形が崩れるので細かい窓のまま
    bool hit = useSceneColor ? traceVoxelRay(originVoxel, dir, traceDist, hitVoxel, hitNormal, hitBlock)
        : traceVoxelRayGi(originVoxel, dir, traceDist, hitVoxel, hitNormal, hitBlock);
#else
    bool hit = traceVoxelRay(originVoxel, dir, traceDist, hitVoxel, hitNormal, hitBlock);
#endif
#if defined GI_RAW_ENTITY_RAYS && defined GI_ENTITY_OCCLUSION_ACTIVE && GI_MODE == 3
    if (!useSceneColor && traceGiEntityOcclusion(dir, hit ? distance(hitVoxel, originVoxel) : traceDist, 0.0)) return vec4(0.0, 0.0, 0.0, 2.0);
#endif
#ifdef GI_SKY_RAY_COARSE
    if (!hit) return !useSceneColor && traceVoxelSkyCoarse(originVoxel, dir, maxDist, float(GI_SKY_RAY_DISTANCE)) ? vec4(0.0, 0.0, 0.0, 2.0) : vec4(0.0);
#else
    if (!hit) return vec4(0.0);
#endif
#if defined GI_RAY_SKY && GI_MODE == 3
    if (!useSceneColor && distance(hitVoxel, originVoxel) > maxDist) return vec4(0.0, 0.0, 0.0, 2.0);
#endif
#endif
    vec3 hitPlayer = voxelToPlayer(hitVoxel);
    ivec3 hitCell = ivec3(floor(hitVoxel - hitNormal * VOXEL_HIT_INSET));
    vec3 albedo = readVoxelAlbedo(readVoxelBlock(hitCell), hitBlock, hitNormal);
    ivec2 screenTexel = ivec2(-1);
    float emission = getBlockLightIndex(hitBlock) == LIGHT_LAVA ? LAVA_HIT_EMISSION : 0.0;
    int hitMaterial = MAT_TERRAIN;
    ivec2 t;
    vec3 scenePlayer;
#if defined TRACE_EMISSIVE_REFLECTION && RAY_HAS_VOXEL_ONLY_REFLECTIONS
    // 画面の手前の物を拾わないよう、当たりの色もボクセルの材質と照明で作る
    bool onScreen = !voxelOnly && voxelHitOnScreen(hitPlayer, hitNormal, t, scenePlayer);
#else
    bool onScreen = voxelHitOnScreen(hitPlayer, hitNormal, t, scenePlayer);
#endif
#if defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
    if (hitEmissive) {
        // 中心と色で同じ表を展開すると、形の増えた極限の反射 compute が打ち切りに近づく
        int light = getBlockLightIndex(hitBlock);
        LightDef def = getLightDef(light);
        float weight = emissiveReflectionOwnership(distance(vec3(hitCell) + def.shape.xyz, originVoxel)) * emissiveReceiverOwnership(length(originPlayer));
#if REFLECTIONS == 4 && !defined EMISSIVE_REFLECTION_IMAGE_ONLY
        if (waterTop && weight < 1.0) {
            // ローブの判定と同じ発光中心を投影する。画面の色は使わず、像の色はボクセルから作る
            vec3 center = def.shape.xyz;
            if (isHangingLantern(hitBlock)) center.y += LANTERN_HANGING_OFFSET;
        #ifdef LIGHT_TORCH_FLAME
            if ((def.info.x & LIGHT_FLAG_KIND_TORCH) != 0u) center = torchFlamePosition(hitBlock);
        #endif
            weight = max(weight, emissiveScreenOwnership(voxelToPlayer(vec3(hitCell) + center)));
        }
#endif
        // 細い物では同じ平面だけでは隣のブロックの画素を借り得る。セルも一致した画面色だけを使う
        if (onScreen
                && all(equal(playerToVoxelCell(scenePlayer - hitNormal * VOXEL_HIT_INSET), hitCell))) {
            return vec4(hdrFromStore(texelFetch(colortex0, t, 0).rgb) * (readGBufferEmission(t) > 0.0 ? emissiveGain : 1.0), weight);
        }
        return vec4(emissiveShapeRadiance(hitBlock, light, def, hitPart, hitVoxel - vec3(hitCell) - 0.5, hitNormal, albedo) * emissiveGain, weight);
    }
#endif
#if defined TRACE_EMISSIVE_REFLECTION_ONLY && RAY_BLOCK_REFLECTIONS >= 2 && RAY_BLOCK_REFLECTIONS != 4
    return vec4(0.0);
#else
#ifdef TRACE_EMISSIVE_REFLECTION
    // 反射専用パスは画面色を使う。GI の当たりの着色まで展開すると NVIDIA の最適化の余裕が減る
    if (onScreen) return vec4(hdrFromStore(texelFetch(colortex0, t, 0).rgb), 1.0);
    {
#else
    if (onScreen) {
        if (useSceneColor) return vec4(hdrFromStore(texelFetch(colortex0, t, 0).rgb), 1.0);
        albedo = srgbToLinear(texelFetch(colortex1, t, 0).rgb);
        // 空の光は当たった面のスカイライトで絞る (着色点のスカイライトだと、明るい屋外から洞窟の奥の壁に当たったレイが空に照らされる)。
        // 画面外の当たりは分からないので着色点の値のまま
#ifndef GI_RAY_SKY
        skyLm = unpack2x8(texelFetch(colortex2, t, 0).a).y;
#endif
        screenTexel = t;
        // 発光は画素が当たったブロックそのものの時だけ使う。壁の手前のたいまつの炎の画素を壁の発光として拾うと、
        // 登録した光源の判定 (hitBlock は壁) をすり抜け、たまに当たるレイだけが明るく跳ねて GI がノイズになった
        if (all(equal(ivec3(floor(playerToVoxel(scenePlayer) - hitNormal * VOXEL_HIT_INSET)), hitCell))) {
            emission = unpack2x8(texelFetch(colortex3, t, 0).g).y;
            hitMaterial = readMaterialId(t);
            if (isGenericLightVoxel(readVoxelBlock(hitCell))) emission = 0.0;
        }
    }
    // useSceneColor = false は GI (多重反射込み)、true は反射
    if (useSceneColor) {
#endif
#if defined REFLECTION_VOXEL_FACE_READ && RAY_REFLECTION_VOXEL_TEXTURE > 0
        /*
         * 近くの単位面は、影パスが記録したアトラスの UV で当たりの点の模様を読み、その面のスカイライトで照らす
         * 足跡は鏡に映った経路の長さ (カメラ -> 反射面 -> 当たり) で、反射の半分の解像度の画素の大きさ
         * 画面から借りる処理 (shadeSecondaryHitBorrowing) は展開しない。両方を入れると反射の compute が NVIDIA の最適化の
         * 打ち切りを越え、数 ms 遅くなった (窓の外の当たりは面の平均の色)
         */
#if defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
        float hitLen = hitDist;
#else
        float hitLen = distance(hitVoxel, originVoxel);
#endif
        float footprint = (REFLECTION_FACE_FOOTPRINT_SCALE * (length(originPlayer) + hitLen)
            * maxOf(texelSize() / vec2(gbufferProjection[0][0], gbufferProjection[1][1])) + reflectionFaceSpread * hitLen)
            / max(dot(-dir, hitNormal), REFLECTION_FACE_MIN_COS);
        vec4 pattern;
        float faceSky;
        if (readVoxelFacePattern(hitCell, hitVoxel, hitNormal, footprint, pattern, faceSky)) {
            // 葉などの抜けたテクセルは面の平均の色のまま (レイは葉のセルを固体として止まる)
            albedo = mix(albedo, min(albedo * pattern.rgb, 1.0), pattern.a);
            skyLm = faceSky;
        }
        vec3 unitE = shadeSecondaryHit(hitPlayer, hitNormal, vec3(1.0), skyLm, false);
#else
        // 借りる処理と代わりのアルベドの照明で、ヒット点の照明 (重い) を共有する
        vec3 unitE, borrowed;
#if defined TRACE_EMISSIVE_REFLECTION && RAY_HAS_VOXEL_ONLY_REFLECTIONS
        if (shadeSecondaryHitBorrowing(hitPlayer, hitNormal, hitBlock, skyLm, unitE, borrowed, voxelOnly)) return vec4(borrowed, 1.0);
#else
        if (shadeSecondaryHitBorrowing(hitPlayer, hitNormal, hitBlock, skyLm, unitE, borrowed)) return vec4(borrowed, 1.0);
#endif
#endif
        // 画面内は照明済みの色を返したので、ここで残る発光は溶岩だけ。GI 用の登録光源の除外を展開する必要はない
        return vec4(shadeSecondaryHitReflectedFrom(unitE, hitPlayer, hitNormal, albedo, screenTexel)
            + albedo * (emission * EMISSION_LUMINANCE * EMISSION_STRENGTH), 1.0);
    }
#ifndef TRACE_EMISSIVE_REFLECTION
#ifdef OFFSCREEN_GI_UPDATE
    // 画面の点は影付きの直接光を再利用し、画面外の点にも設置光源からの照り返しを残す
    vec3 E = vec3(0.0);
    #ifdef LIGHT_SHADOWS
    if (screenTexel.x >= 0) {
        vec4 direct = texelFetch(colortex6, screenTexel, 0);
        E = direct.rgb * SECONDARY_BLOCKLIGHT_GAIN;
        #ifdef GI_HIT_DIRECT_REUSE
            E *= direct.a;
        #endif
    } else {
        #ifdef RAY_WATER_OFFSCREEN_GI_RESOLVE
            // 軽い版は floodfill の照度から、shadeSecondaryHitGi が足す間接光の分を引いて近似する
            E = sampleFloodfillVolume(hitPlayer + hitNormal * 0.5) * max(1.0 - GI_HIT_FLOOD_SCALE, 0.0);
        #else
            E = secondaryHitBlockLight(hitPlayer, hitNormal, screenTexel, handLightIndirectScale(), false) * SECONDARY_BLOCKLIGHT_GAIN;
        #endif
    }
    #endif
    // 画面の長い GI 履歴は、屋根を置いた後も屋外の照り返しを返すことがある。面の更新は今の照明から 1 回だけ跳ね返す
    const vec3 prev = vec3(-1.0);
#else
    vec3 E = secondaryHitBlockLight(hitPlayer, hitNormal, screenTexel, handLightIndirectScale(), false) * SECONDARY_BLOCKLIGHT_GAIN;
    vec3 prev = GI_MULTI_BOUNCE > 0.0 && screenTexel.x >= 0 ? giHistoryAtPlayer(hitPlayer) : vec3(-1.0);
#endif
#ifdef TRACE_GI_GLASS
    vec3 transmittance = giRayTint;
#else
    const vec3 transmittance = vec3(1.0);
#endif
    vec3 emitted = albedo * secondaryHitEmission(emission, hitBlock, hitMaterial);
    return vec4(shadeSecondaryHitGi(hitPlayer, hitNormal, albedo, skyLm, prev, E, emitted, transmittance), 1.0);
#endif
#endif
}

#endif
