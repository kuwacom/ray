/*
 * 不透明ジオメトリ共通のフラグメントシェーダー (G バッファへ書く)
 * マテリアル: labPBR v1.3 (PBR_FORMAT=1) または ID + 色からの推定 (PBR_FORMAT=0)
 * 法線: labPBR 法線マップ / 輝度勾配からの自動生成、POM (+ 自己影)、雨の濡れと水たまり
 * surface モジュール (lib/surface)
 */
#ifdef GBUF_TERRAIN
    #define SSBO_CLEAR_GLASS
    #define SSBO_SURFACE_LAYERS_WRITE
#endif
//@include "/lib/common/common.glsl"
//@include "/lib/buffers/clear_glass.glsl"
//@include "/lib/ids/entity_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/surface/surface.glsl"
//@include "/lib/surface/generated_normal.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/surface/material_emission.glsl"
//@include "/lib/surface/puddle.glsl"
//@include "/lib/post/post.glsl"
#ifdef GBUF_TERRAIN
    // テラコッタの反射率がブロックの平均の色を引く (colorBlockMeanMax)
    //@include "/lib/light/block_data.glsl"
    //@include "/lib/common/rain_impact.glsl"
    //@include "/lib/surface/rain_wet.glsl"
    //@include "/lib/surface/puddle_ripples.glsl"
#endif
#ifdef GBUF_ENTITIES
    //@include "/lib/settings/capabilities.glsl"
    //@include "/lib/surface/lightning.glsl"
#endif
#ifdef GBUF_PARTICLES
    //@include "/lib/settings/capabilities.glsl"
#endif
#if defined GBUF_PARTICLES && defined FX_SPARKS_IN_PARTICLES && defined FIREWORK_GLOW
    //@include "/lib/surface/particle_glow.glsl"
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
#include "/lib/common/transforms.glsl"
#include "/lib/buffers/surface_layers.glsl"
#include "/lib/common/color.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/light_def.glsl"
#include "/lib/light/emissive_reflection_shape.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/buffers/clear_glass.glsl"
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
#include "/lib/buffers/frame_data.glsl"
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
#include "/lib/surface/generated_normal.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/common/specular_sparkle.glsl"
#include "/lib/surface/material_emission.glsl"
#include "/lib/surface/puddle.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/post/velocity.glsl"
#include "/lib/post/tonemap.glsl"
#include "/lib/post/post.glsl"
#ifdef GBUF_TERRAIN
    #include "/lib/light/block_data.glsl"
    #include "/lib/sky/precipitation.glsl"
    #include "/lib/common/rain_impact.glsl"
    #include "/lib/buffers/rain_roof.glsl"
    #include "/lib/light/voxel_read.glsl"
    #include "/lib/sky/precipitation_roof.glsl"
    #include "/lib/surface/rain_wet.glsl"
    #include "/lib/surface/puddle_ripples.glsl"
#endif
#ifdef GBUF_ENTITIES
    #include "/lib/settings/capabilities.glsl"
    #include "/lib/surface/lightning.glsl"
#endif
#ifdef GBUF_PARTICLES
    #include "/lib/settings/capabilities.glsl"
#endif
#if defined GBUF_PARTICLES && defined FX_SPARKS_IN_PARTICLES && defined FIREWORK_GLOW
    #include "/lib/surface/particle_glow.glsl"
#endif
// END GENERATED includes

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 viewPos;
in vec3 normalPlayer;
in vec4 tangentPlayer;
in vec2 tileMid;
in vec2 tileHalf;
flat in int blockId;
#if defined GBUF_TERRAIN && defined RAIN_ROOF_COLUMNS
    in vec2 wetEdgeDistances;
#endif
#if defined GBUF_TERRAIN && defined GENERIC_LIGHT
    flat in int genericGlow;
#endif
#ifdef GBUF_ENTITIES
    flat in int swirlLayer;
#endif
#if defined GBUF_PARTICLES && defined FX_SPARKS_IN_PARTICLES && defined FIREWORK_GLOW
    in vec2 glowCorner;
    in float glowGain;
#endif

#if defined GBUF_HAND || defined GBUF_ENTITIES || defined GBUF_BLOCK || defined GBUF_PARTICLES
#define CLEARS_TRANSLUCENT
#endif

#ifdef CLEARS_TRANSLUCENT
/*
 * MC 1.21.11 の Iris は半透明の物 (額縁の地図などの文字の経路) を、後から描かれる不透明の物 (落ちたブロックのアイテム・防具・手など) より
 * 先に描き、その色とデータは colortex4/5 に残る。不透明の物は深度では勝つが半透明の層を消さないので、composite2 が上に重ねる
 * バニラは 1 枚の色バッファに描くので、深度テストを通った画素は先に描かれた半透明を上書きする。同じに、画素では両方を空に戻す
 * 手・パーティクルはブレンドなしで 0 を上書きする
 * エンティティは電気の渦の層 (帯電したクリーパー・ウィザーの防壁) を colortex4 へ加算するので、a で切り替える
 * (渦の画素は a = 0 で足し、それ以外は a = 1 で消す。shaders.properties の blend)
 * 電気の渦はバニラが半透明の物と一緒に deferred の後に描くので、G バッファへ書いても映らない
 * ブロックエンティティも同じ a の切り替えで、消すのはブロックエンティティの描画だけ (下の main)
 */
/* RENDERTARGETS: 1,2,3,15,4,5 */
#elif defined GBUF_LINE
/* RENDERTARGETS: 1,2,3,15,4 */
#else
/* RENDERTARGETS: 1,2,3,15 */
#endif
layout(location = 0) out vec4 outAlbedo;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outMaterial;
layout(location = 3) out vec4 outVelocity;
#ifdef CLEARS_TRANSLUCENT
layout(location = 4) out vec4 outTranslucent;
layout(location = 5) out vec4 outTranslucentData;
#if defined GBUF_ENTITIES || defined GBUF_BLOCK
const vec4 TRANSLUCENT_CLEAR = vec4(0.0, 0.0, 0.0, 1.0);
#else
const vec4 TRANSLUCENT_CLEAR = vec4(0.0);
#endif
#ifdef GBUF_ENTITIES
// EMISSION_CHARGED_CREEPER_BRIGHTNESS が 1 増えるごとに足す、バニラの明るさの倍数
const float CHARGED_SWIRL_GAIN = 3.0;
#endif
#elif defined GBUF_LINE
layout(location = 4) out vec4 outTranslucent;
#endif

#if PBR_FORMAT == 1 && !defined GBUF_BASIC && !defined GBUF_LINE
    #define USE_LABPBR
#endif
#if defined POM && defined USE_LABPBR && defined GBUF_TERRAIN
    #define USE_POM
#endif
#if defined GENERATED_NORMALS && PBR_FORMAT == 0 && (defined GBUF_TERRAIN || defined GBUF_BLOCK || ((defined GBUF_ENTITIES || defined GBUF_HAND) && defined GENERATED_NORMAL_ENTITIES))
    #define USE_GENERATED_NORMALS
#endif

// 手に持った物の自動法線の強さ (ブロックに対する割合)。目の前で 1 テクセルが大きく、ブロックと同じ強さでは近くの光源の照り返しが面ごとに散って光った
const float HAND_GENERATED_NORMAL_SCALE = 0.5;
/*
 * 鏡面のローブが狭い面 (推定の金属・つやのある石) の自動法線。銅の斜めの筋・鉄の横線・格子の穴の縁のテクセルごとの傾きで、
 * 映り込みと照り返しが筋ごとに出たり消えたりし、斜めに見ると帯の重なり (モアレ) になって光沢が抜けた
 * 傾きの分だけ粗さを足し (Toksvig と同じ考え。α^2 に傾きの二乗を足す)、筋の上の照り返しを点滅ではなく広い光沢の濃淡にする
 * 斜めに見るほど筋が画面で詰まって縞になるので、傾き自体も斜めほど弱める (正面は元の強さで凹凸を残す)
 */
const float GLOSSY_NORMAL_ROUGHNESS_GAIN = 1.0;     // 傾き (tan) の二乗に掛けて α^2 に足す量
const float GLOSSY_NORMAL_OBLIQUE_MIN = 0.5;        // 最も斜めに見た時の自動法線の強さ (正面に対する割合)
const vec2 GLOSSY_NORMAL_OBLIQUE_NOV = vec2(0.1, 0.5); // 視線と面の内積がこの範囲で、斜めの弱めを元の強さへ戻す
// 面の法線の最大成分がこれより大きいツタの面は軸に沿った平らな面 (十字の植物は 0.71)
const float FLAT_VINE_MIN_AXIS = 0.9;
const float POM_DISTANCE = 32.0;         // POM を掛ける距離 (ブロック)。この手前 30% で滑らかに消す
const int POM_SHADOW_STEPS = 12;
const float POM_SHADOW_SOFTNESS = 6.0;   // 自己影の縁の柔らかさ (高さ差に対する倍率)
const float FRONT_FACING_MIN_NOV = 0.05;     // テクスチャ法線と視線の内積の下限
const float VANILLA_AO_SOFTEN = 0.6;     // GTAO 併用時はバニラ AO を弱めて二重に暗くならないように
const float PUDDLE_FRINGE = 0.08;        // 水たまりの周りの湿った帯の幅 (ノイズの値)
const float PUDDLE_FRINGE_SOAK = 0.4;
const float PUDDLE_FRINGE_GLOSS = 0.8;
const float PUDDLE_SMOOTHNESS = 0.99;     // 鏡面 (0.93 は MIRROR_ROUGHNESS ぎりぎりで、8 bit の量子化で VNDF 側に落ちる画素があった)
const float PUDDLE_SOAK = 0.7;
const float WET_GLOSS = 0.7;             // 水たまりから離れた濡れた面の艶の強さ (x (1 - 多孔度))
const float WET_SMOOTHNESS = 0.8;
const float WET_DARKEN = 0.45;           // 濡れた多孔質の面のアルベド低下 (Lagarde 2013 の測定に近い値)
// 濡れた線路の金属。水の膜で照り返しを締めるが、水たまりの平らな鏡 (PUDDLE_SMOOTHNESS) にはしない
const float RAIL_WET_SMOOTHNESS = 0.9;

const float DECOR_EMISSION = 0.3;

/*
 * 開いたアイブロッサム: 発光テクスチャの橙の画素 (彩度が高い) は全力で、花びら (白〜灰) は淡い橙に染めて弱く光らせる
 * 花びらを白いまま光らせると白い点に見えるので、橙の乗算で色を付ける。茎の暗い画素は光らせない
 */
const vec2 EYEBLOSSOM_CORE_SATURATION = vec2(0.4, 0.6);
const vec2 EYEBLOSSOM_PETAL_RANGE = vec2(0.55, 0.85);
const float EYEBLOSSOM_PETAL_GLOW = 0.35;
const vec3 EYEBLOSSOM_PETAL_TINT = vec3(1.0, 0.45, 0.18);
// 植木鉢の縁の高さ (ブロック内、6/16) に少し足した値。これより上が鉢に植えた花
const float FLOWER_POT_TOP = 0.39;

// スプライト内で UV を折り返す (POM でスプライトの外を読まないため)
vec2 wrapTile(vec2 uv) {
    vec2 size = max(tileHalf * 2.0, vec2(1e-6));
    vec2 origin = tileMid - tileHalf;
    return origin + fract((uv - origin) / size) * size;
}

#ifdef USE_POM
/*
 * 視差オクルージョンマッピング (Tatarchuk 2006)。viewTs: 接空間の視線 (カメラ -> 面, z < 0)
 * 高さは labPBR の _n.a (1 = 表面, 0 = POM_DEPTH の深さ)。戻り値 xy = UV, z = 深さ [0,1]
 */
vec3 parallaxMapping(vec2 uv, vec3 viewTs, vec2 dx, vec2 dy, float depthScale, float dither) {
    vec2 perDepth = viewTs.xy / max(-viewTs.z, 0.05) * depthScale * tileHalf * 2.0;
    float layer = 1.0 / float(POM_SAMPLES);
    float depth = layer * dither;
    float prevDepth = 0.0;
    float h = textureGrad(normals, wrapTile(uv), dx, dy).a;
    float prevH = h;
    for (int i = 0; i < POM_SAMPLES; i++) {
        if (1.0 - h <= depth) break;
        prevDepth = depth;
        prevH = h;
        depth += layer;
        h = textureGrad(normals, wrapTile(uv + perDepth * depth), dx, dy).a;
    }
    // 直前の層との線形補間で段差を消す
    float a = (1.0 - h) - depth;
    float b = (1.0 - prevH) - prevDepth;
    float t = saturate(b / max(b - a, 1e-5));
    float hitDepth = mix(prevDepth, depth, t);
    return vec3(wrapTile(uv + perDepth * hitDepth), hitDepth);
}

// 光源方向に高さ場を辿る自己影 (1 = 遮蔽なし)
float parallaxShadow(vec2 hitUv, float hitDepth, vec3 lightTs, vec2 dx, vec2 dy, float depthScale) {
    if (lightTs.z <= 0.0) return 0.0;
    if (hitDepth <= 0.0) return 1.0;
    vec2 perDepth = lightTs.xy / lightTs.z * depthScale * tileHalf * 2.0;
    float shadow = 1.0;
    for (int i = 1; i <= POM_SHADOW_STEPS; i++) {
        float d = hitDepth * (1.0 - float(i) / float(POM_SHADOW_STEPS));
        vec2 uv = wrapTile(hitUv + perDepth * (hitDepth - d));
        float surfaceDepth = 1.0 - textureGrad(normals, uv, dx, dy).a;
        shadow = min(shadow, saturate(1.0 - (d - surfaceDepth) * POM_SHADOW_SOFTNESS * float(POM_SAMPLES) / 16.0));
    }
    return shadow;
}
#endif

void main() {
#ifdef GBUF_LINE
    // 釣り糸も gbuffers_line で来るので、消すのはブロック選択枠だけ
    #ifndef SELECTION_OUTLINE
        if (renderStage == MC_RENDER_STAGE_OUTLINE) discard;
    #endif
    // 26.1 の当たり判定と選択枠は deferred の後に来るため、G バッファだけでは色が届かない
    // deferred_a の光源登録締め切りを境に、先に来る釣り糸などは従来の G バッファ経路に残す
    outTranslucent = vec4(0.0);
    if (frameData.lightStats.z != 0u) {
        outTranslucent = vec4(srgbToLinear(glcolor.rgb) * (glcolor.a / getExposure()), glcolor.a);
    }
#endif
#ifdef GBUF_ENTITIES
    if (entityId == ENTITY_SHADOW) discard;
#endif
#if defined GBUF_ENTITIES && defined FX_LIGHTNING_IN_ENTITIES
    /*
     * gbuffers_lightning を読まないローダー (Oculus) は雷 (とドラゴンの死亡時の光線) をここで描く。頂点形式は POSITION_COLOR だけで
     * テクスチャ・法線が無く、下の G バッファの経路では法線が NaN になって TAA で黒い染みが広がる
     * gbuffers_lightning と同じ発光を colortex4 へ加算し、G バッファは光を受けない発光の面にする (deferred の後に描かれれば映らない。
     * 前なら発光の柱として映る)
     * 見分けは entityId (Iris は雷の間 lightning_bolt にする) と、法線が無いこと (ID の来ない版のため。NaN も拾う)
     */
    if (getEntityLightIndex(entityId) == LIGHT_ENTITY_LIGHTNING || !(dot(normalPlayer, normalPlayer) > 0.5)) {
        GBufferData lg = gbufferDefault();
        lg.albedo = srgbToLinear(glcolor.rgb / max(maxOf(glcolor.rgb), 1e-3));
        lg.materialId = MAT_LIGHTNING;
        lg.geoNormal = vec3(0.0, 1.0, 0.0);
        lg.normal = lg.geoNormal;
        lg.lightmap = vec2(1.0);
        lg.emission = 1.0;
        encodeGBuffer(lg, outAlbedo, outNormal, outMaterial);
        outVelocity = encodeVelocity(viewPos);
        // a = 0 で足すだけにして、先に描かれた半透明を消さない
        outTranslucent = vec4(lightningGlow(glcolor), 0.0);
        outTranslucentData = vec4(0.0);
        return;
    }
#endif
#if defined GBUF_PARTICLES && defined FX_SPARKS_IN_PARTICLES && defined FIREWORK_GLOW
    // 微分は分岐の外で取る
    vec2 glowCornerWidth = fwidth(glowCorner);
    if (glowGain > 0.0) {
        vec4 glow = evalParticleGlow(texture(gtexture, texcoord), glcolor, glowCorner, glowCornerWidth, glowGain, length(viewPos));
        /*
         * この経路はブレンドできないので、不透明度の割合で画素を間引き、TAA で混ぜる (半透明の経路の a のブレンドの代わり)
         * 残した画素の G バッファは光を受けない黒にして、発光は colortex4 へ書く
         * (半透明の経路と同じく composite2 が重ね、白を超えた分を TAA の外へ渡す。光らない粒は 0 を書いて後ろの粒の発光を隠す)
         * 加算にすると、奥から手前の順に描かれた重なる火花の分だけ足されて、玉が白く飛んだ (半透明の経路は重ねても 1 粒の明るさ)
         */
        if (glow.a <= interleavedGradientNoise(gl_FragCoord.xy, frameCounter)) discard;
        GBufferData sg = gbufferDefault();
        sg.albedo = vec3(0.0);
        sg.f0 = 0.0;
        sg.materialId = MAT_PARTICLE;
        sg.lightmap = lmcoord;
        encodeGBuffer(sg, outAlbedo, outNormal, outMaterial);
        outVelocity = vec4(0.0);
        outTranslucent = vec4(glow.rgb, 0.0);
        outTranslucentData = vec4(0.0);
        return;
    }
#endif

    vec3 geoN = normalize(normalPlayer);
    vec3 T = normalize(tangentPlayer.xyz - geoN * dot(geoN, tangentPlayer.xyz));
    // labPBR の法線は DirectX 形式 (+Y = テクスチャの下 = +v)。この B が +v を向く
    vec3 B = cross(T, geoN) * (tangentPlayer.w < 0.0 ? -1.0 : 1.0);
    mat3 tbn = mat3(T, B, geoN);
    vec3 playerPos = viewToPlayer(viewPos);
    vec3 viewDirPlayer = normalize(playerPos);
    float dither = interleavedGradientNoise(gl_FragCoord.xy, frameCounter);

    vec2 uv = texcoord;
    float pomShadow = 1.0;
    float pomDepth = 0.0;
#ifdef USE_POM
    vec2 dx = dFdx(texcoord);
    vec2 dy = dFdy(texcoord);
    float pomFade = 1.0 - smoothstep(POM_DISTANCE * 0.7, POM_DISTANCE, length(playerPos));
    if (pomFade > 0.0) {
        float depthScale = POM_DEPTH * pomFade;
        vec3 viewTs = viewDirPlayer * tbn;
        vec3 pom = parallaxMapping(texcoord, viewTs, dx, dy, depthScale, dither);
        uv = pom.xy;
        pomDepth = pom.z;
        #if defined HAS_SUN_SHADOWS && defined POM_SHADOW
            vec3 lightTs = getShadowLightDir() * tbn;
            pomShadow = mix(1.0, parallaxShadow(uv, pomDepth, lightTs, dx, dy, depthScale), pomFade);
        #endif
    }
    #define SAMPLE_ATLAS(tex) textureGrad(tex, uv, dx, dy)
#else
    #define SAMPLE_ATLAS(tex) texture(tex, uv)
#endif

#if defined GBUF_TERRAIN && defined RAIN_PUDDLES && defined HAS_SKY && RAIN_WET_MODE == 1 && (RAIN_WET_DETAIL_MODE == 0 || RAIN_WET_EDGE_MODE == 0 || PUDDLE_EDGE_MODE == 0)
    // POM の見かけのずれを使うと水膜の位置が視点で動くので、面のアトラス座標を使う
    vec2 wetAtlas = texcoord * vec2(textureSize(gtexture, 0));
    vec2 wetDx = dFdx(wetAtlas);
    vec2 wetDy = dFdy(wetAtlas);
    mat2x3 wetWorldDxDy = mat2x3(dFdx(playerPos), dFdy(playerPos));
#endif
#if defined GBUF_TERRAIN && defined RAIN_PUDDLES && defined HAS_SKY && RAIN_WET_MODE == 1
    vec2 wetSkyDxDy = vec2(dFdx(lmcoord.y), dFdy(lmcoord.y));
#endif

#if defined GBUF_BASIC || defined GBUF_LINE
    vec4 albedo = glcolor;
#elif defined GBUF_TERRAIN
    // separateAo=true なので頂点色の a はバニラ AO
    vec4 albedo = SAMPLE_ATLAS(gtexture) * vec4(glcolor.rgb, 1.0);
#else
    vec4 albedo = SAMPLE_ATLAS(gtexture) * glcolor;
#endif
    if (albedo.a < alphaTestRef) {
#if defined GBUF_TERRAIN && RAY_BLOCK_REFLECTIONS >= 2
        // 透明ガラスが cutout の経路で描かれる場合も、枠の描画と深度は変えずに反射面だけを記録する
        recordClearGlass(ivec2(gl_FragCoord.xy), gl_FragCoord.z, blockId, viewPos, normalPlayer, lmcoord);
#endif
        discard;
    }

    // 金属の判定はテクスチャの元の色で行う (エンティティのダメージの赤や点滅で変わらないように)
    vec3 texRgb = albedo.rgb;
    int surfaceBlockId = stripMetalGate(blockId);
    int blockBase = trapdoorPanelBaseId(surfaceBlockId);
    int metalGate = 0;
#ifdef AUTO_METAL_PARTS
    #if defined GBUF_TERRAIN
        metalGate = metalGateOfId(blockId);
    #elif defined GBUF_ENTITIES
        // 手に持った・落ちた・額縁の・身に着けたアイテムは currentRenderedItemId、金属のエンティティ (トロッコ) は entityId
        metalGate = max(metalGateOfId(currentRenderedItemId), entityMetalGate(entityId));
    #elif defined GBUF_HAND
        metalGate = metalGateOfId(currentRenderedItemId);
    #elif defined GBUF_BLOCK
        metalGate = metalGateOfId(blockEntityId);
    #endif
#endif

    int materialId = MAT_TERRAIN;
#if defined GBUF_TERRAIN
    materialId = vesselPixelMaterial(blockIdToMaterial(blockBase), metalGateOfId(blockId), texRgb);
    #ifdef GENERIC_LIGHT
    if (genericGlow != 0) materialId = MAT_EMISSIVE_BLOCK;
    #endif
    // 壁や地面に張り付くツタ・スカルクの脈は面が軸に沿う (垂れ下がるつるは十字で斜め)。葉と同じく面の向きと凹凸で照らす
    if (blockBase == BLOCK_VINES && maxOf(abs(geoN)) > FLAT_VINE_MIN_AXIS) materialId = MAT_LEAVES;
#elif defined GBUF_ENTITIES
    materialId = entityIdToMaterial(entityId, currentRenderedItemId);
    albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);
#elif defined GBUF_BLOCK
    materialId = MAT_BLOCK_ENTITY;
#elif defined GBUF_HAND
    // 描画中のアイテムの ID を優先し、ブロック状態の ID などで手を特定できないときは画面上の位置で分ける
    bool mainHand = (viewPos.x >= 0.0) == isRightHanded;
    if (currentRenderedItemId > 0 && heldItemId != heldItemId2) {
        if (currentRenderedItemId == heldItemId) mainHand = true;
        else if (currentRenderedItemId == heldItemId2) mainHand = false;
    }
    if (mainHand && heldBlockLightValue > 0) materialId = MAT_HAND_EMISSIVE;
    else if (!mainHand && heldBlockLightValue2 > 0) materialId = MAT_HAND_EMISSIVE_OFF;
    else materialId = MAT_HAND;
#elif defined GBUF_PARTICLES
    materialId = MAT_PARTICLE;
#elif defined GBUF_BASIC || defined GBUF_LINE
    materialId = MAT_BASIC;
#endif
    // 質感の推定に使う ID。手に持った・落ちた・額縁のアイテムとブロックエンティティ (チェスト・看板・ベッドなど) は、モブの一律の滑らかさではなくブロックと同じ推定にする
    int estimateId = materialId;
#if defined GBUF_HAND
    estimateId = itemEstimateMaterial(currentRenderedItemId);
#elif defined GBUF_ENTITIES
    // モブ・防具立てが持つ物と頭にかぶった物は entityId が持ち主なので、アイテムを描いている間 (currentRenderedItemId が 0 以外) で分ける
    if (entityId == ENTITY_ITEM || entityId == ENTITY_ITEM_FRAME || currentRenderedItemId != 0) estimateId = itemEstimateMaterial(currentRenderedItemId);
#elif defined GBUF_BLOCK
    estimateId = itemEstimateMaterial(blockEntityId);
#endif

    // マテリアル
#ifdef USE_LABPBR
    vec4 normalTex = SAMPLE_ATLAS(normals);
    vec4 specTex = SAMPLE_ATLAS(specular);
    SurfaceParams sp = decodeLabPbr(specTex, normalTex);
    // _s が無いテクスチャ (Iris の既定は全 0) は ID からの推定で埋める。AO と高さは _n のまま
    bool estimated = dot(specTex, specTex) <= 0.0;
    if (estimated) {
        SurfaceParams est = estimateSurfaceParams(estimateId, albedo.rgb);
        est.ao = sp.ao;
        est.height = sp.height;
        sp = est;
    }
#else
    SurfaceParams sp = estimateSurfaceParams(estimateId, albedo.rgb);
    const bool estimated = true;
#endif
#if defined GBUF_TERRAIN && TRANSLUCENT_BLOCK_MATERIAL == 2
    if (estimated) estimateOpaqueIce(blockBase, sp);
#endif
    // 一部だけ金属のものは、PBR テクスチャの値があればそちらを使い、無い (推定の) 時だけ金属の画素を置き換える
    if (estimated) sp = applyMetalGate(sp, metalGate, texRgb);
#ifdef GBUF_ENTITIES
    // 額縁の金属は壁に埋めた灯りが映らないと黒くなるので、推定した艶を残しつつ元の色で拡散光を受ける
    if (entityId == ENTITY_ITEM_FRAME && estimated && labPbrMetalId(sp.f0) == METAL_ALBEDO) sp.f0 = surfaceParamsDefault().f0;
#endif
    bool autoMetal = estimated && labPbrMetalId(sp.f0) == METAL_ALBEDO;
    bool railMirror = autoMetal && metalGate == METAL_GATE_RAIL;

    // 法線
    // 金属にした画素は、レール・鎖などの植物扱い (法線を上向きにする) から外す
    bool isPlant = (materialId == MAT_PLANT || materialId == MAT_UNDERWATER_PLANT) && !autoMetal;
    vec3 normalTs = vec3(0.0, 0.0, 1.0);
#if defined USE_LABPBR && defined NORMAL_MAPPING
    vec2 nxy = normalTex.xy * 2.0 - 1.0;
    normalTs = vec3(nxy, sqrt(saturate(1.0 - dot(nxy, nxy))));
#elif defined USE_GENERATED_NORMALS
    // 磨いた線路は平らなまま (テクセルごとに向きが違う法線は、滑らかな面の映り込みを砂目にする)
    if (!isPlant && !railMirror) normalTs = generatedNormal(uv, playerPos, tileMid, tileHalf);
    if (autoMetal || materialId == MAT_GLOSSY) {
        float nov = abs(dot(geoN, normalize(playerPos)));
        float oblique = mix(GLOSSY_NORMAL_OBLIQUE_MIN, 1.0, smoothstep(GLOSSY_NORMAL_OBLIQUE_NOV.x, GLOSSY_NORMAL_OBLIQUE_NOV.y, nov));
        normalTs = normalize(mix(vec3(0.0, 0.0, 1.0), normalTs, oblique));
        float slope2 = dot(normalTs.xy, normalTs.xy) / max(normalTs.z * normalTs.z, 1e-4);
        float alpha = (1.0 - sp.smoothness) * (1.0 - sp.smoothness);
        sp.smoothness = 1.0 - min(sqrt(sqrt(alpha * alpha + GLOSSY_NORMAL_ROUGHNESS_GAIN * slope2)), 1.0);
    }
    #ifdef GBUF_HAND
        normalTs = normalize(mix(vec3(0.0, 0.0, 1.0), normalTs, HAND_GENERATED_NORMAL_SCALE));
    #endif
#endif
    vec3 normal = normalize(tbn * normalTs);
    vec3 geoNormal = geoN;
    if (isPlant) {
        // 十字の植物は面の向きがばらばらなので上向きにして地面と同じ明るさで照らす (裏からの光は透過で表す)
        normal = vec3(0.0, 1.0, 0.0);
        geoNormal = normal;
    }

    // 雨の濡れと水たまり (Lagarde 2013: 空隙が水で満ちると暗くなり、表面に水膜ができて滑らかになる)
    float puddle = 0.0;
    float wetAmount = 0.0;
    // 濡れで暗くする前の色。暗くした色で発光を推定すると、水たまりの下の光源ブロックが光らなくなる
    vec3 albedoDry = albedo.rgb;
    float dryEmission = max(estimateEmission(albedoDry, materialId), sp.emission);
    // 水膜の濡れの線形の暗さ (srgbToLinear の後に掛ける) と、後段のきらめきへ渡す膜の量
    float wetDarkLinear = 1.0;
    float wetFilm = 0.0;
    // 水たまりの濁りの色 (線形) と、その色が地面を隠す割合
    vec3 siltAlbedo = vec3(0.0);
    float siltCover = 0.0;
    // 雨に打たれた雪の色 (線形に掛ける)
    vec3 wetTint = vec3(1.0);
#if defined RAIN_PUDDLES && defined HAS_SKY && defined GBUF_TERRAIN
    /*
     * 線路は地面より上に浮いた薄い板なので水たまりは溜めず、金属と枕木を濡らすだけにする
     * 枕木は植物扱い (isPlant) だが、十字の草ではないので濡れは掛ける
     */
    bool isRail = metalGateOfId(blockId) == METAL_GATE_RAIL;
    // 降水のあるバイオームなら、プレイヤーの所が雪でも低い所は雨になりうるので、画素の高さで雨か雪かを決める
    if (rainWetness > RAIN_WET_MIN && biome_precipitation != 0 && (!isPlant || isRail)) {
        float footprint = waterFootprint(length(playerPos), abs(dot(geoN, -viewDirPlayer)));
        vec3 worldPos = playerPos + cameraPosition;
        worldPos.xz = rainPatternPos(playerPos.xz);
        float climate = rainClimate(worldPos.y);
    #if RAIN_WET_MODE == 1
        int wetAxis = rainSurfaceAxis(geoN);
        vec2 wetPlane = rainSurfacePos(worldPos, wetAxis);
        #if RAIN_WET_DETAIL_MODE == 0 || RAIN_WET_EDGE_MODE == 0 || PUDDLE_EDGE_MODE == 0
        vec2 atlasTexel = floor(wetAtlas);
        float atlasArea = determinant(mat2(wetDx, wetDy));
        // 画面の 1 画素より細かいテクセルは、境のちらつきを防ぐため連続した値へ戻す
        float texelDetail = 1.0 - smoothstep(0.25, 1.0, max(dot(wetDx, wetDx), dot(wetDy, wetDy)));
        vec2 texelScreenOffset = vec2(0.0);
        if (texelDetail > 0.0 && abs(atlasArea) > 1e-8) {
            vec2 delta = (atlasTexel + 0.5 - wetAtlas) * texelDetail;
            texelScreenOffset = mat2(wetDy.y, -wetDx.y, -wetDy.x, wetDx.x) * delta / atlasArea;
        }
        vec3 texelOffset = wetWorldDxDy * texelScreenOffset;
        #endif
        vec3 exposurePos = playerPos;
        float sky = lmcoord.y;
        #if RAIN_WET_EDGE_MODE == 0
        exposurePos += texelOffset;
        sky += dot(wetSkyDxDy, texelScreenOffset);
        #endif
        float skyWidth = abs(wetSkyDxDy.x) + abs(wetSkyDxDy.y);
        #if RAIN_WET_EXPOSURE_MODE == 0
        float exposure = smoothstep(0.88, 0.97, sky);
        #elif RAIN_WET_EXPOSURE_MODE == 1
        float exposure = rainSkyExposure(sky, skyWidth);
        #else
        vec2 roofExposure = rainRoofExposure(exposurePos, geoN, footprint, rainSkyExposure(sky, skyWidth), wetPlane, wetEdgeDistances);
        float exposure = roofExposure.y;
        #endif
        if (geoN.y < -0.5) exposure = 0.0;
    #else
        float exposure = smoothstep(0.88, 0.97, lmcoord.y);
    #endif
        exposure *= climate;
        wetAmount = rainWetness * exposure;
        if (wetAmount > 0.0) {
            float wetStrength = saturate(wetAmount * RAIN_WETNESS);
            // 水たまりは真上が空の所 (スカイライト 15) の上向きの面だけ。葉・溶岩の上には溜めない
            float growth = smoothstep(PUDDLE_GROWTH.x, PUDDLE_GROWTH.y, rainWetness);
    #if RAIN_WET_MODE == 1
            // 水膜では雨の当たる所 (屋根の判定) に合わせる。屋根の下の乾いた床に水たまりだけが出ないように
        #ifdef RAIN_ROOF_COLUMNS
            float puddleArea = smoothstep(0.7, 0.95, geoN.y) * roofExposure.x * climate * growth;
        #else
            float puddleArea = smoothstep(0.7, 0.95, geoN.y) * exposure * growth;
        #endif
    #else
            float puddleArea = smoothstep(0.7, 0.95, geoN.y) * smoothstep(PUDDLE_SKYLIGHT.x, PUDDLE_SKYLIGHT.y, lmcoord.y) * growth;
    #endif
            // 雪の上の雨は雪に染み込んでべちょべちょの雪になり、鏡の水面は張らない
            // 開いたトラップドアの細い上端や閉じた板にも水面は張らず、雨の濡れだけを残す
            if (materialId == MAT_LEAVES || materialId == MAT_LAVA || materialId == MAT_SNOW || isRail || isTrapdoorBlock(surfaceBlockId)) puddleArea = 0.0;
            float fringe = 0.0;
            float nearPuddle = 0.0;
            // 雨の波紋を入れる水の量 (破片に入れない設定のときは主な水たまりだけ)
            float rippleArea = 0.0;
    #if RAIN_WET_MODE == 1
            // 近景だけで艶のテクセル差を残し、遠くへなだらかに平均化する
            float filmClose = 1.0 - smoothstep(2.0 / 3.0, 2.0, footprint * float(RAIN_FILM_CELLS_PER_BLOCK));
            float filmGloss = RAIN_FILM_SMOOTHNESS;
        #if RAIN_WET_DETAIL_MODE == 0 && defined RAIN_WET_GLINT
            float texelGloss = 2.0 * hash3(uvec3(uvec2(atlasTexel), uint(blockBase))).x - 1.0;
            filmGloss += texelGloss * (RAIN_FILM_TEXEL_GLOSS * optRainWetGlint * filmClose * texelDetail);
        #endif
            float puddleDepth = 0.0;
            int groundKind = blockColorKind(blockBase);
    #endif
            if (puddleArea > 0.0) {
                // 降り始めは模様の一番低い所 (ノイズの山) から溜まり、雨が続くほど PUDDLE_AMOUNT まで広がる。乾く時はその逆
    #if RAIN_WET_MODE == 1
                vec2 puddlePos = worldPos.xz;
        #if PUDDLE_EDGE_MODE == 0
                puddlePos += texelOffset.xz;
        #endif
                float n = puddleNoise(puddlePos);
                // 砂・砂利・草は水が染み込み、普通の雨ではほとんど溜まらない
                float hold = puddleRetention(groundKind);
                float th = puddleThreshold(PUDDLE_AMOUNT * growth * hold);
                float depth = n - th;
                float shore = PUDDLE_SHORE;
                puddle = smoothstep(-0.5 * shore, 0.5 * shore, depth) * puddleArea;
                fringe = smoothstep(-PUDDLE_FRINGE - 0.5 * shore, 0.0, depth) * puddleArea;
                nearPuddle = smoothstep(-2.0 * PUDDLE_FRINGE, -PUDDLE_FRINGE, depth) * puddleArea;
                // POM の窪みは水面を途切れさせず、水の下の深さに残す
                puddleDepth = (max(depth, 0.0) + pomDepth * 0.15 * puddle) * (PUDDLE_DEPTH_PER_SIGMA / PUDDLE_NOISE_SIGMA) * puddleArea;
    #else
                float n = puddleNoise(worldPos.xz) + pomDepth * 0.15;
                float th = puddleThreshold(PUDDLE_AMOUNT * growth);
                puddle = smoothstep(th - PUDDLE_EDGE * 0.5, th + PUDDLE_EDGE * 0.5, n) * puddleArea;
                fringe = smoothstep(th - PUDDLE_FRINGE, th, n) * puddleArea;
                nearPuddle = smoothstep(th - 2.0 * PUDDLE_FRINGE, th - PUDDLE_FRINGE, n) * puddleArea;
    #endif
                rippleArea = puddle;
    #if PUDDLE_SHARD_AMOUNT > 0
        #if RAIN_WET_MODE == 1
                float shardFine = puddleFineNoise(puddlePos);
        #else
                float shardFine = puddleFineNoise(worldPos.xz);
        #endif
                // 細かい水たまりは浅いので、主な水たまりと同じく育ちに合わせて現れる
                float shard = puddleShard(shardFine, n - th, th, PUDDLE_SHARD_AMOUNT * 0.01 * growth, footprint);
                puddle = max(puddle, shard * puddleArea);
        #ifdef PUDDLE_SHARD_RIPPLES
                rippleArea = puddle;
        #endif
    #endif
            }

    #if RAIN_WET_MODE == 1
            bool dielectric = labPbrMetalId(sp.f0) == METAL_NONE;
            float progress = rainCoverageProgress();
            float coverage = 1.0;
            if (progress < 1.0) {
                // 屋根の境とは別に、面に固定した着水点を時間とともに増やす
                ivec3 wetBlock = ivec3(floor(playerPos + getCameraFract() - geoN * 0.01)) + getCameraBlock();
        #if RAIN_WET_EDGE_MODE == 0
                int face = wetAxis * 2 + int(geoN[wetAxis] < 0.0);
                coverage = mix(progress, rainPixelCoverage(atlasTexel, wetBlock, face, progress), texelDetail);
        #else
                coverage = rainRoundCoverage(wetPlane, wetBlock[wetAxis], progress, footprint);
        #endif
            }
            float retained = frameData.screenState.z / max(frameData.screenState.w, 1e-5);
            coverage *= retained;
            float W = saturate(progress * retained * RAIN_WETNESS);
            float soak = saturate(coverage * RAIN_WETNESS) * exposure;
            float variation = smoothstep(-0.45, 0.45, puddleGradientNoise(wetPlane / RAIN_FILM_VARIATION_SCALE, 10u));
            // 水膜: 張り始めは多孔度で遅れ、全面に張った後の厚みは露天でも場所ごとに異なる
            float onset = mix(RAIN_FILM_ONSET.x, RAIN_FILM_ONSET.y, sp.porosity) - RAIN_FILM_NEAR_PUDDLE * nearPuddle;
            float cap = mix(RAIN_FILM_CAP.x, RAIN_FILM_CAP.y, variation);
            float film = soak * smoothstep(onset, onset + RAIN_FILM_RISE, W) * cap * (1.0 - puddle);
            // 雪には膜が張らず、水は雪の中に染み込む (下のべちょべちょの雪)
            bool snow = materialId == MAT_SNOW;
            if (snow) film = 0.0;
            float filmSpec = saturate(film * optRainWetReflectance);
            float absorption = RAIN_SOAK_DARKEN * sqrt(sp.porosity * RAIN_SOAK_POROSITY_REF);
            float soakDark = 1.0 - absorption * soak * mix(RAIN_SOAK_VARIATION.x, RAIN_SOAK_VARIATION.y, variation);
            // 水たまりの周りと底は隙間が満ちきっている。底は水面で返る光をもう一度吸ってさらに少し暗い (灰色を足して暗くはしない)
            float bedDark = 1.0 - absorption;
            float puddleDark = mix(mix(1.0, bedDark, fringe), bedDark * PUDDLE_BED_DARKEN, puddle);
            // 光っている画素は水の下でも光って見えるので暗くしない (艶と水面の法線は掛ける)
            wetDarkLinear = mix(1.0, min(soakDark, puddleDark), 1.0 - dryEmission);
            // 土の水たまりは泥で濁り、深い所ほど地面の模様が濁りの一様な色に隠れる (往復の透過で混ぜる)。石や砂の水は澄んでいる
            if (PUDDLE_DEPTH_SHADE > 0.0 && puddleDepth > 0.0 && groundKind == COLOR_KIND_SOIL) {
                vec3 silt = srgbToLinear(textureLod(gtexture, uv, PUDDLE_SILT_LOD).rgb * glcolor.rgb) * (bedDark * PUDDLE_SILT_DARKEN);
                siltAlbedo = silt;
                siltCover = (1.0 - exp(-2.0 * PUDDLE_TURBIDITY * PUDDLE_DEPTH_SHADE * puddleDepth)) * (1.0 - dryEmission);
            }
            // 膜は乾いた面より滑らかにするだけ (元から鋭い面を粗くしない)。F0 は誘電体だけ水へ寄せる
            sp.smoothness = mix(sp.smoothness, max(sp.smoothness, railMirror ? RAIL_WET_SMOOTHNESS : filmGloss), filmSpec);
            sp.smoothness = mix(sp.smoothness, max(sp.smoothness, WET_SMOOTHNESS), fringe * PUDDLE_FRINGE_GLOSS);
            sp.smoothness = mix(sp.smoothness, PUDDLE_SMOOTHNESS, puddle);
            // 水面の F0 は水そのもの (0.02)。旧の 0.2 は真上から見ても空を 2 割映し、水たまりが灰色の板に見えた
            if (dielectric) sp.f0 = mix(mix(sp.f0, RAIN_FILM_F0, filmSpec), PUDDLE_WATER_F0, puddle);
            // 膜は細かい凹凸を埋めるので、自動法線の傾きを面へ寄せる (全部は消さず、下の模様を残す)
            float filmFlatten = RAIN_FILM_FLATTEN * filmSpec;
        #if RAIN_WET_DETAIL_MODE == 1
            filmFlatten = mix(filmFlatten, 1.0, filmSpec * filmClose);
        #endif
            normal = normalize(mix(normal, geoNormal, filmFlatten));
            if (dielectric) wetFilm = filmSpec;
            if (snow) {
                // 雨に打たれた雪: 粒が丸く粗く (ザラメ) なり、隙間の水で散乱が減って少し暗く青灰色で半透明に見える。
                // 水の染みた所は斑に暗く、粒の表面の水が細かく光る。鏡や波紋は出さない
                float slush = soak * mix(SLUSH_PATCH_MIN, 1.0, variation);
                float grainResolved = 1.0 - smoothstep(0.5, 2.0, footprint / SLUSH_GRAIN_SCALE);
                float grain = puddleGradientNoise(wetPlane / SLUSH_GRAIN_SCALE, 9u) * grainResolved;
                wetTint = mix(vec3(1.0), SLUSH_TINT * (1.0 - SLUSH_GRAIN_CONTRAST * grain), slush);
                sp.sss = mix(sp.sss, SLUSH_SSS, slush);
                sp.smoothness = mix(sp.smoothness, SLUSH_SMOOTHNESS, slush);
                sp.f0 = mix(sp.f0, RAIN_FILM_F0, slush);
                wetFilm = slush * SLUSH_GLINT;
            }
    #else
            // 水たまりの底は空隙が水で満ちきっているので、多孔度によらず暗くする (暗い底の上に空が映って水たまりが見える)
            // 周りの帯は水がしみて少し暗い (水たまりの縁が地面からいきなり切り替わらないように)
            float soak = max(max(wetStrength * sp.porosity, fringe * PUDDLE_FRINGE_SOAK), puddle * PUDDLE_SOAK);
            // 光っている画素は水の下でも光って見えるので暗くしない (艶と水面の法線は掛ける)
            albedo.rgb *= mix(1.0, WET_DARKEN, soak * (1.0 - dryEmission));
            // 雨が降り続くと空隙が満ちて表面に水膜が張るので、多孔質の面も艶が出る (水を吸う分だけ弱め)
            // 地面全体を水たまり並みに光らせると水たまりとの差が無くなって見えなくなった。艶は水たまりの周りの帯で強める
            float gloss = max(wetStrength * WET_GLOSS * (1.0 - sp.porosity), fringe * PUDDLE_FRINGE_GLOSS);
            sp.smoothness = mix(sp.smoothness, max(sp.smoothness, railMirror ? RAIL_WET_SMOOTHNESS : WET_SMOOTHNESS), gloss);
            sp.smoothness = mix(sp.smoothness, PUDDLE_SMOOTHNESS, puddle);
            if (labPbrMetalId(sp.f0) == METAL_NONE) sp.f0 = mix(sp.f0, PUDDLE_F0, puddle);
    #endif
            if (puddle > 0.0) {
                vec2 ripple = puddleWaveGradient(worldPos.xz, footprint);
                // 破片は水深が 1-2 mm しかなく、底の摩擦で輪が広がる前に消えるので、既定では雨の輪を入れない
                if (rippleArea > 0.0) {
    #if PUDDLE_RIPPLE_MODE == 1
        #if PUDDLE_RIPPLE_COUNT > 0
            #if RAIN_WET_MODE == 1
                    float ringDepth = puddleDepth;
            #else
                    float ringDepth = 0.02;
            #endif
                    ripple += puddleRainGradient(worldPos.xz, playerPos + cameraPosition, footprint, ringDepth);
        #endif
    #else
                    ripple += rainRipples(worldPos.xz, rainStrength * PUDDLE_RIPPLES);
    #endif
                }
                vec3 puddleNormal = normalize(vec3(-ripple.x, 1.0, -ripple.y));
                // 縁の半分から内側は自動法線の凹凸を残さない (映り込みがテクセルごとに散ってマットに見えた)
                normal = normalize(mix(normal, puddleNormal, saturate(puddle * 2.0)));
            }
            wetAmount = max(wetStrength, fringe * PUDDLE_FRINGE_SOAK);
        }
    }
#endif

    // 鏡面のちらつき対策
    // テクスチャ法線が視線の裏を向くと NoV が 0 に張り付き、かすめ角の照り返しがテクセル単位で明滅する
    if (!isPlant && dot(geoNormal, -viewDirPlayer) > 0.0) normal = frontFacingNormal(normal, -viewDirPlayer, FRONT_FACING_MIN_NOV);
    // 鏡面 AA (法線の画面微分で alpha^2 を広げる) は逆効果なので入れない。自動法線はテクセル内で一定のため
    // 微分がテクセルの境目の 2x2 だけ大きくなり、ジッターでその画素の粗さが毎フレーム変わってちらつきが増える

    GBufferData g = gbufferDefault();
    g.albedo = mix(srgbToLinear(albedo.rgb) * wetDarkLinear * wetTint, siltAlbedo, siltCover);
#ifdef GBUF_TERRAIN
    if (COLOR_ALBEDO_ACTIVE && isColorAlbedoBlock(blockBase)) {
        g.albedo = applyColorBlockAlbedo(blockBase, g.albedo, isPatternAlbedoBlock(blockBase) ? colorBlockMeanMax(blockBase) : 0.0);
    }
#elif defined GBUF_BLOCK
    /*
     * 旗・ベッド・シュルカーボックスはブロックエンティティとして描かれる。ブロックのアイテムを描く間 (blockEntityId = 1、
     * ブロックの ID は currentRenderedItemId に入る) は掛けない。手持ち・落ちたアイテムは GBUF_HAND / GBUF_ENTITIES で描かれ、掛からない
     */
    if (isBlockEntityDraw(blockEntityId)) g.albedo = applyColorBlockAlbedo(stripMetalGate(blockEntityId), g.albedo, 0.0);
#endif
    if (railMirror) g.albedo = min(g.albedo * RAIL_F0_GAIN, vec3(1.0));
#if defined GBUF_ENTITIES || defined GBUF_HAND
    if (autoMetal) g.albedo = gearMetalReflectance(g.albedo);
#else
    if (autoMetal) g.albedo = metalReflectance(g.albedo);
#endif
    g.materialId = materialId;
    g.geoNormal = geoNormal;
    g.normal = normal;
    g.lightmap = lmcoord;
    g.smoothness = sp.smoothness;
    g.f0 = sp.f0;
    g.sss = sp.sss;
#if defined GBUF_ENTITIES && defined ENTITY_SSS
    float entitySss = entityScatteringEstimate(entityId, currentRenderedItemId);
    if (entitySss > 0.0 && (estimated || labPbrMetalId(sp.f0) == METAL_NONE)) {
        if (estimated) g.sss = entitySss;
        if (materialId == MAT_ENTITY) g.materialId = MAT_ENTITY_SSS;
    } else if (materialId == MAT_PLAYER) {
        g.sss = 0.0;
    }
#endif
#ifdef GBUF_TERRAIN
    float vanillaAo = glcolor.a;
    #if AO_MODE > 0
        vanillaAo = pow(vanillaAo, VANILLA_AO_SOFTEN);
    #endif
    g.ao = vanillaAo * sp.ao;
#else
    g.ao = sp.ao;
#endif
#if RAIN_WET_MODE == 1
    // 水膜では水たまりを除いた膜の量
    g.wetness = wetFilm;
#else
    g.wetness = max(wetAmount, puddle);
#endif
    g.emission = dryEmission;
#if defined GBUF_TERRAIN
    int lightIndex = getBlockLightIndex(blockBase);
    if (isFacingLight(lightIndex)) {
        float shell = lightIndex == LIGHT_JACK_O_LANTERN ? JACK_O_LANTERN_SHELL_EMISSION : 0.0;
        g.emission = facingLightEmission(g.emission, albedoDry, geoN, blockLightFacing(blockBase), shell);
    }
#endif
#if defined GBUF_ENTITIES
    // クリーパー・TNT は点滅の白さ (entityColor) の分だけ、発光エンティティと同じ式で明るい画素を光らせる。点滅していない時は光らない
    if (isFlashEntity(entityId)) {
        g.emission = max(g.emission, entityFlashStrength(entityColor) * smoothstep(0.55, 0.9, maxOf(albedo.rgb)));
    }
#endif
#if defined GBUF_TERRAIN
    if (blockBase == BLOCK_LIGHT_BASE + LIGHT_EYEBLOSSOM || blockBase == BLOCK_LIGHT_BASE + LIGHT_POTTED_EYEBLOSSOM) {
        float mx = maxOf(albedoDry);
        float sat = (mx - min(albedoDry.r, min(albedoDry.g, albedoDry.b))) / max(mx, EPS);
        float core = smoothstep(EYEBLOSSOM_CORE_SATURATION.x, EYEBLOSSOM_CORE_SATURATION.y, sat);
        float petal = (1.0 - core) * smoothstep(EYEBLOSSOM_PETAL_RANGE.x, EYEBLOSSOM_PETAL_RANGE.y, mx);
        // 植木鉢の赤茶の鉢と土は彩度が高く花の橙と見分けられないので、鉢の縁より上 (花) の画素だけ光らせる
        float flower = 1.0;
        if (blockBase == BLOCK_LIGHT_BASE + LIGHT_POTTED_EYEBLOSSOM) flower = step(FLOWER_POT_TOP, fract(playerPos.y + cameraPosition.y));
        g.albedo *= mix(vec3(1.0), EYEBLOSSOM_PETAL_TINT, petal * flower);
        g.emission = max(core, petal * EYEBLOSSOM_PETAL_GLOW) * flower;
    }
#endif
#if defined GBUF_TERRAIN && DECORATIVE_BLOCK_LIGHTS > 0
    // 鉱物ブロック (DECORATIVE_BLOCK_LIGHTS)。光源ブロックより弱く、模様の明るい所ほど光らせる
    if (isDecorGlowBlock(blockBase)) {
        float glow = smoothstep(0.15, 0.85, maxOf(albedoDry));
        g.emission = max(g.emission, min(DECOR_EMISSION * DECOR_BRIGHTNESS, 1.0) * glow);
        // 発光の色はアルベドなので、光る画素ほど光源と同じ色の濃さ (DECOR_SATURATION) に寄せる。光らせない時は元の色のまま
        if (DECOR_BRIGHTNESS > 0.0) g.albedo = mix(g.albedo, min(applyVividSaturation(g.albedo, decorSaturation(blockBase - BLOCK_DECOR_LAPIS)), 1.0), glow);
    }
#endif
    encodeGBuffer(g, outAlbedo, outNormal, outMaterial);
    outMaterial.a = encodeSurfaceExtra(pomShadow, puddle);

#ifdef CLEARS_TRANSLUCENT
    outTranslucent = TRANSLUCENT_CLEAR;
#endif
#ifdef GBUF_BLOCK
    // 26.x はピストンで動く半透明ブロックを deferred の後にここで描く。奥の半透明を消さないよう、消すのはブロックエンティティの描画だけ
    if (renderStage != MC_RENDER_STAGE_BLOCK_ENTITIES) outTranslucent = vec4(0.0);
#endif
#if defined GBUF_ENTITIES
    outVelocity = encodeVelocity(viewPos);
    // バニラの渦は光を受けない加算 (テクスチャ x 頂点色) なので、光源ブロックの発光と同じ明るさの単位で足す
    if (swirlLayer != 0) {
        // 帯電したクリーパーとウィザーの防壁は夜でも一目で分かるように、バニラの明るさより強く光らせる
        bool strongSwirl = getEntityLightIndex(entityId) == LIGHT_ENTITY_CREEPER || entityId == ENTITY_WITHER;
        float swirlGain = strongSwirl ? 1.0 + EMISSION_CHARGED_CREEPER_BRIGHTNESS * CHARGED_SWIRL_GAIN : 1.0;
        outTranslucent = vec4(srgbToLinear(albedoDry) * (swirlGain * getVisibleEmissionLuminance() * EMISSION_STRENGTH), 0.0);
    }
#elif defined GBUF_HAND
    outVelocity = encodeHandVelocity();
#else
    outVelocity = vec4(0.0);
#endif
#ifdef CLEARS_TRANSLUCENT
    // colortex5 のブレンドは自分の a で先に描かれた分を残す量を決める (a = 0 の渦の画素では残す)
    outTranslucentData = vec4(0.0, 0.0, 0.0, outTranslucent.a);
#endif
}
