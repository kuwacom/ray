/*
 * ブロックライトの参照口 (light モジュールが実装、surface / sky モジュールが呼ぶ)
 *
 * 合成の考え方
 *   LIGHT_SHADOWS あり: 直接光 (colortex6, 上位 N 光源のトレース + デノイズ) + floodfill x FLOODFILL_STRENGTH (間接光)
 *   LIGHT_SHADOWS なし: floodfill をそのまま全光量として使う
 *   ボクセル体積の外: バニラのライトマップ (blockLightmapFallback) へ滑らかに戻す
 *
 * 鏡面 (LIGHT_SPECULAR): deferred30 は getBlockLightSpecular を evalDirectSpecular (鏡面のみ) に通す
 * 拡散は代表光源の分も含めて getBlockLightOpaque が全部返す (差し引くと代表光源の拡散が欠ける)
 */
#ifndef LIGHT_BLOCKLIGHT_GLSL
#define LIGHT_BLOCKLIGHT_GLSL

//@include "/lib/buffers/slots.glsl"

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/floodfill.glsl"
//@include "/lib/light/light_bins.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/light/light_table.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_far.glsl"

// バニラのブロックライトマップ値 [0,1] からの照度 (体積外のフォールバック)
vec3 blockLightmapFallback(float lm) {
#ifndef LIGHT_VANILLA_BLOCKLIGHT
    return vec3(0.0);
#else
    vec3 c = srgbToLinear(fireSrgb());
    float x = saturate(lm);
    // バニラの 1 段 = 1/15 の線形減衰を、逆二乗っぽい見た目に寄せる
    return c * (x * x * x * x) * BLOCKLIGHT_ILLUMINANCE * BLOCKLIGHT_BRIGHTNESS;
#endif
}

#if VOXEL_FAR_RANGE > 0 && defined LIGHT_SHADOWS
/*
 * 細かい窓の外の間接光 (floodfill の代わりのライトマップ x FLOODFILL_STRENGTH) を、同じ面のトレースした直接光の
 * FAR_INDIRECT_PER_DIRECT 倍までに抑える
 * バニラのライトマップは窓ガラスを素通りして外壁の面を 1 段ずつ回り込むので、そのまま足すと窓の並ぶ壁全体がぼんやり明るくなった。
 * 細かい窓の floodfill は 6 近傍の平均で広がるので、ガラスを出た所ですぐ弱まり、外壁はほとんど照らさない。
 * 外壁は部屋の光源の裏を向き直接光が 0 なので、ライトマップも 0 になる。光源から見える面 (部屋の中・窓の前の地面) はそのまま残る
 * 1 は「直接光より明るい間接光にしない」上限。夜の街の外壁は窓の中から見た同じ壁 (floodfill) とほぼ同じ明るさ (表示値 30 対 24) になり、
 * 抑えない時は 82 だった。小さくすると直接光の当たる面の回り込みも削れ、窓の外の影の中が暗くなる
 */
const float FAR_INDIRECT_PER_DIRECT = 1.0;

vec3 farIndirectFromLightmap(vec3 fallback, vec3 direct) {
    vec3 indirect = fallback * FLOODFILL_STRENGTH;
    float li = luminance(indirect);
    return indirect * saturate(luminance(direct) * FAR_INDIRECT_PER_DIRECT / max(li, 1e-8 * PHYSICAL_DARKEST));
}

#if LIGHT_CULL_MODE != 0 && defined LIGHT_VANILLA_BLOCKLIGHT
vec3 floorCulledBlockLight(vec3 playerPos, vec3 voxelLight, vec3 fallback) {
    float cutoff = globalLights.cullDistance;
    if (cutoff <= 0.0 || cutoff >= LIGHT_CULL_NONE) return voxelLight;

    float receiverDistance = length(playerPos);
#if LIGHT_CULL_MODE == 2
    // 間引き距離は光源の中心ではなく届く球で測る。近くの光源をまだ登録できる範囲では床を持ち上げない
    const float reach = max(max(LIGHT_RANGE_MAJOR_MAX, LIGHT_RANGE_MINOR_MAX), max(LIGHT_RANGE_MAJOR_MIN, LIGHT_RANGE_MINOR_MIN));
    receiverDistance = max(receiverDistance - reach, 0.0);
#endif
    float weight = smoothstep(cutoff - lightCullFadeWidth(cutoff), cutoff, receiverDistance);
    float fallbackLum = luminance(fallback);
    // 影で暗い所ではなく、総数の上限で遠い灯りを失う所だけ補う。まだ届く色付きの光に二重に足さない
    float missing = max(fallbackLum * weight - luminance(voxelLight), 0.0);
    return voxelLight + fallback * (missing / max(fallbackLum, 1e-8 * PHYSICAL_DARKEST));
}
#endif
#endif

/*
 * 不透明面のブロックライト照度 (拡散用)。deferred30 から呼ぶ
 * texel: 画面座標, normal: テクスチャ法線, geoNormal: 幾何法線, lm: バニラのブロックライトマップ
 */
vec3 getBlockLightOpaque(ivec2 texel, vec3 playerPos, vec3 geoNormal, vec3 normal, float lm) {
    float coverage = floodCoverage(playerPos);
    vec3 flood = sampleFloodfill(playerPos, geoNormal);
#ifdef LIGHT_SHADOWS
    vec3 direct = texelFetch(colortex6, texel, 0).rgb;
    vec3 voxelLight = direct + flood * FLOODFILL_STRENGTH;
    // 壁の照り返し (floodfill の伝搬の照り返しは上の FLOODFILL_STRENGTH 倍では見えないため、すぐ横の壁の分を足す)
    voxelLight += voxelLight * localWallBounce(playerPos, geoNormal);
    #if VOXEL_FAR_RANGE > 0
    // 細かい窓の外も直接光は光源の影のトレース (lib/light/voxel_far.glsl)。floodfill が無いので、間接光はバニラのライトマップで代える
    vec3 fallback = blockLightmapFallback(lm);
    vec3 farLight = mix(fallback, direct + farIndirectFromLightmap(fallback, direct), voxelFarCoverage(playerToVoxel(playerPos)));
    vec3 light = mix(farLight, voxelLight, coverage);
        #if LIGHT_CULL_MODE != 0 && defined LIGHT_VANILLA_BLOCKLIGHT
    light = floorCulledBlockLight(playerPos, light, fallback);
        #endif
    return light;
    #endif
#else
    vec3 voxelLight = flood;
#endif
    return mix(blockLightmapFallback(lm), voxelLight, coverage);
}

// 半透明・パーティクル・雲など (トレースなし)。gbuffers の前方シェーディングから呼ぶ
vec3 getBlockLightForward(vec3 playerPos, vec3 normal, float lm) {
    float coverage = floodCoverage(playerPos);
    return mix(blockLightmapFallback(lm), sampleFloodfill(playerPos, normal), coverage);
}

/*
 * 前方シェーディングする不透明物 (三人称の自分・半透明ブロックエンティティ) のブロックライト
 * Iris 26.1 は自分を deferred の後に描くので、deferred1 の直接光 (トレース) も GI も届かず、floodfill だけでは
 * 光源に向いた面も暗く、背中は真っ黒になる。ビンの光源を直接トレースし、
 * GI の代わりに、光源から見通せる位置の向きなしの照度の一定割合を周りの壁・床からの照り返しとして足す
 * (floodfill は光源から 2-3 ブロックで急に弱まり、照り返しの代わりにならない)
 * 自分の体で自分を遮らないよう、エンティティの遮蔽は使わない (裏側は NdotL で暗くなる)
 */
const int FORWARD_TRACED_LIGHTS = 8;
// 照り返しの割合。物理的には周りの反射率 0.3 前後 x 光が周囲に当たる割合だが、0.3 では服の色が読めない
// 三人称で背中も床の照り返しで服の色が見えるよう多めにする (iterationT の三人称の見え方)
const float FORWARD_ENTITY_BOUNCE = 0.5;

/*
 * 1 光源分の影を掛ける前の直接光 (戻り値)・影を掛けない光る箱の照度 box・照り返し bounceE
 * vis = blockLightShadow(トレースの可視率) として、直接光は 戻り値 x vis + box、照り返しは bounceE x vis を足す
 * トレースはビンの枠の順 (k の昇順) に、光の届く光源を FORWARD_TRACED_LIGHTS 個まで。ループは lib/surface/surface_lights.glsl の
 * gatherBlockTracedLights (鏡面と同じ 1 か所でトレースする)
 * 半影の揺らぎは入れない (この経路はデノイズも TAA の速度も無いので、ノイズがそのまま残る)
 */
vec3 forwardEntityLightUnshadowed(LightInstance L, vec3 fromVoxel, vec3 normal, vec3 geoNormal, out vec3 box, out vec3 bounceE) {
    vec3 d = fromVoxel - L.posRadius.xyz;
    box = lightBoxIrradiance(L, fromVoxel, geoNormal);
    float dist = length(d);
    bounceE = L.colorSize.rgb * (lightFalloff(dist, L.posRadius.w) * lightEmissionGate(L, d, dist));
    return evalLightIrradiance(L, fromVoxel, normal, geoNormal);
}

// 集めた直接光と照り返しに floodfill を合わせ、体積の端でバニラのライトマップへ戻す
vec3 forwardEntityBlockLight(vec3 playerPos, vec3 geoNormal, float lm, vec3 direct, vec3 bounce) {
    float coverage = floodCoverage(playerPos);
    vec3 flood = sampleFloodfill(playerPos, geoNormal);
#ifdef LIGHT_SHADOWS
    vec3 voxelLight = direct + bounce * FORWARD_ENTITY_BOUNCE + flood * FLOODFILL_STRENGTH;
#else
    vec3 voxelLight = flood;
#endif
    return mix(blockLightmapFallback(lm), voxelLight, coverage);
}

// 鏡面ハイライトを足す光源の数の上限 (着色点のビンの中で照度の大きい順)
#if defined BLOCK_SPECULAR_CROSSFADE && defined LIGHT_SPECULAR && defined LIGHT_SHADOWS
// 不透明面で最後の枠を分け合う次点の光源。呼び出しも分けて、このライブラリを読む他のパスの再リンクを避ける
const int BLOCKLIGHT_SPECULAR_LIGHTS = LIGHT_SPECULAR_COUNT + 1;
#else
const int BLOCKLIGHT_SPECULAR_LIGHTS = LIGHT_SPECULAR_COUNT;
#endif

#if (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2) && !defined EMISSIVE_REFLECTION_IMAGE_ONLY
// 画面の縁で SSR の像とそろえて渡す幅と、光源の前にある物とみなす奥行きの差 (ブロック)
const float REFLECT_LIGHT_SCREEN_EDGE = 0.05;
const float REFLECT_LIGHT_SCREEN_OCCLUSION = 0.5;

/*
 * 画面に見えている光源は、SSR が受け面や光源までの距離によらず像を拾う (倍率は lib/surface/lighting.glsl の emissiveScreenImageGain)
 * ボクセルのみの水面も設置光源の形を同じ割合で残す。画面の外の光源は映す点の距離 (emissiveMirrorOwnership) でローブへ戻す
 */
float emissiveScreenOwnership(vec3 sourcePlayer) {
    vec3 view = playerToView(sourcePlayer);
    vec3 screen = viewToScreen(view);
    float border = minOf(min(screen.xy, 1.0 - screen.xy));
    if (view.z >= 0.0 || border <= 0.0) return 0.0;
    float seen = linearizeDepth(texelFetch(depthtex1, ivec2(screen.xy * viewSize()), 0).r);
    if (seen < -view.z - REFLECT_LIGHT_SCREEN_OCCLUSION) return 0.0;
    return smoothstep(0.0, REFLECT_LIGHT_SCREEN_EDGE, border);
}
#endif

// レイが当たった画素だけでローブを消すと、その周囲の円盤を残してしまう。同じ設置光源の像へ範囲ごと渡す
float blockSpecularImageScale(int bin, uint slot, vec3 source, vec3 receiver, vec3 normal, bool emissive, bool dynamicEmissive, bool water) {
#if REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2
    if (emissive || dynamicEmissive) {
        uint index = lightBinEntry(bin, slot);
        bool placed = emissive && globalLights.lightPower[index] < 0.0;
        bool shaped = placed;
    #ifdef ENTITY_LIGHTS
        shaped = shaped || (dynamicEmissive && (frameData.entityReflectionBits[index >> 5u] & (1u << (index & 31u))) != 0u);
    #endif
        if (shaped) {
    #ifdef EMISSIVE_REFLECTION_IMAGE_ONLY
            return 0.0;
    #else
            float image = emissiveMirrorOwnership(source, receiver, normal, playerToVoxel(vec3(0.0)));
            // 方式 4 で遠くまで形を辿るのは、水面に映る設置光源だけ
            bool screenImage = water ? (REFLECTIONS != 4 || placed) : RAY_BLOCK_REFLECTIONS != 4;
            if (screenImage) image = max(image, emissiveScreenOwnership(voxelToPlayer(source)));
            return 1.0 - image;
    #endif
        }
    }
#endif
    return 1.0;
}

/*
 * ブロックライトの鏡面ハイライト用の光 (LIGHT_SPECULAR)。照度の大きい順に最大 BLOCKLIGHT_SPECULAR_LIGHTS 個を s に入れ、個数を返す
 * 代表光源 1 つだけだと、2 つの光源の拡散が釣り合う線で代表が入れ替わり、床の照り返しが斜めの直線で切れた
 * 光源ごとの可視率は無いので、deferred2 の可視率 (colortex7, トレースした光源全体の比) を共通に掛ける。
 * 体積の端ではフォールバックと同じ割合で弱める
 * 共通の比だけだと、見える光源がある所では隠れた光源の照り返しも残る (壁の陰のエメラルドが金属に緑の四角で映った)。
 * LIGHT_SPECULAR_OCCLUSION では、つやのある面で比が 1 未満の時に surface_lights.glsl の getBlockLightSpecularOccluded が光源ごとにトレースして隠れた光源を消す
 * colortex7 は不透明面の可視率なので、水・ガラスなど半透明の面は光源ごとにトレースして可視率を出す
 * (lib/surface/surface_lights.glsl の gatherBlockTracedLights。選び方と LightSample はここの関数を使う)
 */
#if defined LIGHT_SPECULAR && defined LIGHT_SHADOWS
// 照度の大きい順の枠の番号を topIdx に入れる (足りない枠は -1)。光源の選び方は deferred1 と同じ (幾何法線で地平線の下の光源を除く)
#ifdef BLOCK_SPECULAR_CROSSFADE
float selectBlockSpecularLights(int bin, uint n, vec3 fromVoxel, vec3 geoNormal, out int topIdx[BLOCKLIGHT_SPECULAR_LIGHTS]) {
#else
void selectBlockSpecularLights(int bin, uint n, vec3 fromVoxel, vec3 geoNormal, out int topIdx[BLOCKLIGHT_SPECULAR_LIGHTS]) {
#endif
    // ビンの中の枠の番号 (境界の重みを lightBinLight で掛けるため、光源のインデックスではなく枠で持つ)
    float topW[BLOCKLIGHT_SPECULAR_LIGHTS];
#ifdef BLOCK_SPECULAR_CROSSFADE
    float outside = 0.0;
#endif
    for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) { topIdx[j] = -1; topW[j] = 0.0; }
    for (uint k = 0u; k < n; k++) {
        int ci = int(k);
        float cw = luminance(evalLightIrradiance(lightBinLight(bin, k), fromVoxel, geoNormal, geoNormal));
        if (cw <= 0.0) continue;
        for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) {
            if (cw > topW[j]) {
                int ti = topIdx[j]; float tw = topW[j];
                topIdx[j] = ci; topW[j] = cw;
                ci = ti; cw = tw;
            }
        }
#ifdef BLOCK_SPECULAR_CROSSFADE
        outside = max(outside, cw);
#endif
    }
#ifdef BLOCK_SPECULAR_CROSSFADE
    // 拡散の照度が等しくても照り返しの向きは異なる。順位が入れ替わる所でだけ最後の枠を半分ずつに近づける
    const float CROSSFADE_WIDTH = 0.2;
    float last = topW[LIGHT_SPECULAR_COUNT - 1];
    float next = topW[LIGHT_SPECULAR_COUNT];
    // 前後の順位と並ぶ所まで混ぜると、そちらの入れ替わりに新しい線が出る
    float width = min(CROSSFADE_WIDTH * last, last - outside);
    #if LIGHT_SPECULAR_COUNT > 1
    width = min(width, topW[LIGHT_SPECULAR_COUNT - 2] - next);
    #endif
    float gap = last - next;
    if (gap < width) return 0.5 * (1.0 - smoothstep(0.0, width, gap));
    topIdx[LIGHT_SPECULAR_COUNT] = -1;
    return 0.0;
#endif
}

#ifdef BLOCK_SPECULAR_CROSSFADE
float blockSpecularShare(int j, float nextShare) {
    return j == LIGHT_SPECULAR_COUNT ? nextShare : (j == LIGHT_SPECULAR_COUNT - 1 ? 1.0 - nextShare : 1.0);
}
#endif

// 影を掛ける前の鏡面の光。voxelPos は着色点 (押し出し前)、scale は可視率と体積の端の弱め
LightSample blockSpecularSample(LightInstance L, vec3 voxelPos, float scale) {
    LightSample s;
    vec3 toL = L.posRadius.xyz - voxelPos;
    float dist = length(toL);
    s.direction = toL / max(dist, EPS);
    s.irradiance = L.colorSize.rgb * (lightFalloff(dist, L.posRadius.w) * lightEmissionGate(L, -toL, dist) * scale);
    s.angularSize = atan(lightSourceSize(L), max(dist, EPS));
    return s;
}
#endif

// deferred2 の可視率 (colortex7) の輝度。トレースした光源全体の比で、光源ごとの可視率ではない
float blockSpecularSharedVisibility(ivec2 texel) {
    return saturate(luminance(texelFetch(TEX_BLOCKLIGHT_HIST, texel, 0).rgb));
}

// 光源の直接光の重み (floodfill の範囲と、細かい窓の外のボクセルの範囲)。外はバニラのライトマップ
float blockDirectCoverage(vec3 playerPos) {
#if VOXEL_FAR_RANGE > 0
    return max(floodCoverage(playerPos), voxelFarCoverage(playerToVoxel(playerPos)));
#else
    return floodCoverage(playerPos);
#endif
}

// 不透明面の鏡面 (deferred30)。可視率は deferred2 の colortex7
int getBlockLightSpecular(ivec2 texel, vec3 playerPos, vec3 geoNormal, bool emissive, bool dynamicEmissive, out LightSample s[BLOCKLIGHT_SPECULAR_LIGHTS]) {
    for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) s[j] = noLight();
#if defined LIGHT_SPECULAR && defined LIGHT_SHADOWS
    vec3 fromVoxel = playerToVoxel(playerPos + geoNormal * TRACE_NORMAL_OFFSET);
    if (!isInLightVolume(fromVoxel)) return 0;
    int bin = lightBinIndex(ivec3(fromVoxel));
    int topIdx[BLOCKLIGHT_SPECULAR_LIGHTS];
    #ifdef BLOCK_SPECULAR_CROSSFADE
    float nextShare = selectBlockSpecularLights(bin, lightBinCount(bin), fromVoxel, geoNormal, topIdx);
    #else
    selectBlockSpecularLights(bin, lightBinCount(bin), fromVoxel, geoNormal, topIdx);
    #endif
    float scale = blockSpecularSharedVisibility(texel) * blockDirectCoverage(playerPos);
    vec3 voxelPos = playerToVoxel(playerPos);
    int count = 0;
    for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) {
        if (topIdx[j] < 0) break;
        uint slot = uint(topIdx[j]);
        LightInstance source = lightBinLight(bin, slot);
    #ifdef BLOCK_SPECULAR_CROSSFADE
        s[j] = blockSpecularSample(source, voxelPos, scale * blockSpecularShare(j, nextShare) * blockSpecularImageScale(bin, slot, source.posRadius.xyz, voxelPos, geoNormal, emissive, dynamicEmissive, false));
    #else
        s[j] = blockSpecularSample(source, voxelPos, scale * blockSpecularImageScale(bin, slot, source.posRadius.xyz, voxelPos, geoNormal, emissive, dynamicEmissive, false));
    #endif
        count++;
    }
    return count;
#else
    return 0;
#endif
}

// フォグ / VL 用: 体積内の点のブロックライト照度 (sky の FOG_BLOCKLIGHT が使う)
vec3 sampleBlockLightVolume(vec3 playerPos) {
    return sampleFloodfillVolume(playerPos);
}

#endif
