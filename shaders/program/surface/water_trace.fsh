/*
 * composite1: 水面の光線を辿る部分。屈折先の色と水の中の経路長 (colortex14。ブルームより前の空き)、上向きの水面の太陽の可視率と屈折先の白飛び分
 * (STORE_WATER_SUNVIS)、水面のフル解像度の鏡面 SSR (STORE_SURFACE_MIRROR) を書き、半透明の合成 (composite2) が読む
 * 後の 2 つは deferred だけで使う image を鏡面と合成の間だけ借りる (lib/buffers/slots.glsl)。colortex の枚数を 16 に収めるため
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
#define WATER_VOXEL_FACE_READ
#define OFFSCREEN_GI_READ
#define WATER_CAUSTICS_SECONDARY
#define SECONDARY_HAND_SHADOWS
#define SSBO_SPARK_SCREEN
//@include "/lib/common/common.glsl"
//@include "/lib/surface/surface.glsl"
//@include "/lib/sky/sky.glsl"
//@include "/lib/light/light.glsl"
//@include "/lib/common/water_normal.glsl"
//@include "/lib/surface/screen_trace.glsl"
//@include "/lib/surface/reflection.glsl"
#if GLASS_MATERIAL > 0
    //@include "/lib/surface/glass_optics.glsl"
    //@include "/lib/common/glass_depth.glsl"
    //@include "/lib/sky/sky_color.glsl"
#endif
//@include "/lib/common/front_depth.glsl"
//@include "/lib/surface/composite_specular.glsl"
//@include "/lib/surface/water_shading.glsl"
//@include "/lib/surface/water_self.glsl"
//@include "/lib/surface/water_underside.glsl"
//@include "/lib/light/entity_tri.glsl"
//@include "/lib/light/hand_light.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/sky/beacon_beam_shape.glsl"
#if REFLECTIONS > 0 && defined FIREWORK_LIGHT && defined FIREWORK_GLOW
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
#include "/lib/common/front_depth.glsl"
#include "/lib/common/joint_bilateral.glsl"
#include "/lib/common/exposure.glsl"
#include "/lib/surface/surface_lights.glsl"
#include "/lib/buffers/surface_scratch.glsl"
#include "/lib/surface/water_voxel_face.glsl"
#include "/lib/surface/lighting.glsl"
#include "/lib/surface/reflection.glsl"
#if GLASS_MATERIAL > 0
    #include "/lib/surface/glass_optics.glsl"
    #include "/lib/common/glass_depth.glsl"
#endif
#include "/lib/surface/composite_specular.glsl"
#include "/lib/surface/offscreen_gi.glsl"
#include "/lib/surface/water_shading.glsl"
#include "/lib/surface/water_self.glsl"
#include "/lib/surface/water_underside.glsl"
#include "/lib/sky/beacon_beam_shape.glsl"
#if REFLECTIONS > 0 && defined FIREWORK_LIGHT && defined FIREWORK_GLOW
    #include "/lib/buffers/firework_light.glsl"
    #include "/lib/light/firework_light.glsl"
    #include "/lib/buffers/surface_layers.glsl"
    #include "/lib/surface/spark_screen.glsl"
    #include "/lib/surface/firework_reflection.glsl"
#endif
// END GENERATED includes

/* RENDERTARGETS: 14,4 */
layout(location = 0) out vec4 outRefraction;
// 半透明の色 (TEX_TRANSLUCENT) を書き直す。水の画素だけ奥の層を屈折した位置から読み直し、他はそのまま写す
// (書く colortex は読む側と入れ替わるので、捨てた画素は古い中身になる。合成は全画素で読むため discard しない)
layout(location = 1) out vec4 outTranslucent;

#ifdef WATER_CHROMATIC_ABERRATION
/*
 * 水の色収差の倍率。赤と青を読む所の、波で曲がった画面上のずれに対する割合 (入射角から色ごとに求める実際の値) に掛ける。
 * 実際の幅のままでは波の縁でも 1 画素に満たないので、実写の波の縁の色の帯 (明るい線の幅の 3〜10 割) に合わせて広げる
 */
const float WATER_CHROMATIC_GAIN = 30.0 * WATER_CHROMATIC_ABERRATION_STRENGTH / 100.0;

/*
 * 面の傾きが少し変わった時に屈折した光線の向きが変わる割合 1 - r cos(入射角) / cos(屈折角) (r = 入る側 / 出る側の屈折率)。
 * 真上から見ると 1 - 1/n で、色ごとの比は 1 / (n (n - 1)) だけ変わるが、浅い角度で見るほど比の差は小さくなる (80 度で 2 割)。
 * 水中から見上げた窓の縁 (屈折角が 90 度に近い所) では逆に大きくなる
 */
vec3 waterTiltDeflection(float cosI, bool below) {
    vec3 r = below ? WATER_IOR_CHANNEL : 1.0 / WATER_IOR_CHANNEL;
    return 1.0 - r * cosI * inversesqrt(max(1.0 - r * r * (1.0 - cosI * cosI), 1e-4));
}
#endif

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
        if (isVoxelOpaque(id) || isShapeBlock(id)) return 0;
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

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
    float d0 = texelFetch(depthtex0, texel, 0).r;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    vec3 nT;
    vec2 lmT;
    int matT;
#if GLASS_MATERIAL > 0
    vec4 surface = texelFetch(colortex5, texel, 0);
    decodeTranslucentData(surface, nT, lmT, matT);
#else
    decodeTranslucentData(texelFetch(colortex5, texel, 0), nT, lmT, matT);
#endif
    vec4 translucent = texelFetch(TEX_TRANSLUCENT, texel, 0);
    outTranslucent = translucent;
    bool hasSurface = d0 < d1 && !isFrontHandDepth(d0, matT) && isReflectiveTranslucent(matT);
    bool water = hasSurface && matT == MAT_WATER;
    outRefraction = vec4(0.0);
    if (!hasSurface) return;
    float dither = interleavedGradientNoise(gl_FragCoord.xy, frameCounter);
    vec3 surfView = screenToView(vec3(texcoord, d0));
    vec3 surfPlayer = viewToPlayer(surfView);
    float dist = length(surfPlayer);
    vec3 V = -surfPlayer / max(dist, 1e-4);
    // 表裏は合成 (composite2) と同じく面の向きで決める
    vec3 faceRef = !water ? nT : abs(nT.y) >= 0.5 ? vec3(0.0, sign(nT.y), 0.0) : waterSideFaceNormal(nT);
#if GLASS_MATERIAL > 0
    if (isGlassMaterial(matT)) faceRef = glassFaceAxis(nT);
#endif
    vec3 N = dot(faceRef, V) < 0.0 ? -nT : nT;
    bool below = isEyeInWater == 1;
    bool side = abs(N.y) < 0.5;
    // ガラスの PCSS もここで求め、composite2 に影マップのトレースを展開させない
    vec3 sunVis = vec3(0.0);
#if GLASS_MATERIAL > 0
    // ガラスは鏡面にだけ可視率を使うので、光が裏から来て鏡面が 0 の画素は影を読まない
    bool receivesSun = water ? !below && !side : !isGlassMaterial(matT) || dot(N, getCelestialLight().direction) > 0.0;
    if (receivesSun) {
#else
    if (!water || (!below && !side)) {
#endif
        sunVis = surfaceSunVisibility(surfPlayer, water ? vec3(0.0, 1.0, 0.0) : N, lmT.y, dither);
    }
    if (!water) {
#if GLASS_MATERIAL > 0
        int backId = BLOCK_AIR;
        if (isGlassMaterial(matT)) {
            int tintIndex = decodeId8(unpack2x8(surface.a).y) & ~STAINED_GLASS_DOF_BEHIND;
            int surfaceId = tintIndex > 0 ? BLOCK_WATER + tintIndex - 1 : BLOCK_GLASS;
            backId = glassBackCell(surfPlayer, faceRef, surfaceId);
        }
        // 水でない画素の a は空いているので、合成側にボクセルの読みを展開せずに済む
        imageStore(STORE_WATER_SUNVIS, texel, vec4(sunVis, float(backId)));
#else
        imageStore(STORE_WATER_SUNVIS, texel, vec4(sunVis, 0.0));
#endif
#if RAY_BLOCK_REFLECTIONS > 0
        if (translucentRoughness(matT) < MIRROR_ROUGHNESS) outRefraction = texelFetch(TEX_EARLY_MIRROR, texel, 0);
#endif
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
    float floorDist = d1 >= 1.0 ? WATER_SKY_PATH : distance(floorPlayer, surfPlayer);
    float pathLen = floorDist;
    if (exitDist > 0.0) pathLen = min(pathLen, exitDist);
    vec3 behind = vec3(0.0);
    float behindExcess = 0.0;  // 屈折の先の白飛び分の輝度 (ボクセルで辿った水底は持たない)
    bool refrDone = false;  // 方式 D で屈折先の色と経路長が決まった
    bool shadeVoxel = false;
    WaterRefractHit voxelHit;
    bool skyDirect = false;  // 水中から見上げた窓で、屈折先を画面の写しでなく屈折した向きの空で描く
    // 奥の半透明の層 (TEX_WATER_BEHIND) を読む位置と重み。ボクセルで辿った屈折先は画面の外なので、画面の像の重みの分だけ
    vec2 behindUv = texcoord;
    float behindW = 1.0;
    // 水底の屈折先と同じ向き (方式 D は屈折した向き、A / B は曲げた向き)。0 なら屈折させない
    vec3 behindDir = vec3(0.0);
    vec2 screenUv = vec2(-1.0);  // 屈折先の色を画面の写しから読んだ所 (色収差で赤と青を読み直す。負なら写しでない)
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
            vec3 projected = surfView + refrViewD * min(depthBelow / max(-refrDir.y, 0.05), WATER_REFRACT_D_DISTANCE);
            sValid = projected.z < -near;
            if (sValid) sUv = viewToScreen(projected).xy;
        #endif
            float sPath = 0.0;
            sValid = sValid && all(greaterThanEqual(sUv, vec2(0.0))) && all(lessThan(sUv, vec2(1.0)));
            if (sValid) {
                ivec2 st = ivec2(sUv * viewSize());
                float ds = texelFetch(depthtex1, st, 0).r;
                sValid = ds < 1.0 && ds > d0 && !isHandDepth(ds);
                if (sValid) {
                    // 画面の点が屈折した光線の上にあるか (投影の平らな水底の仮定が外れた所・手前の物を拾わない)
                    vec3 rel = screenToPlayer(vec3(sUv, ds)) - surfPlayer;
                    sPath = dot(rel, refrDir);
                    vec3 offRay = rel - refrDir * sPath;
                    sValid = rel.y < WATER_REFRACT_SURFACE_EPS && sPath > 0.0
                        && dot(offRay, offRay) < sqr(WATER_REFRACT_D_MATCH * (1.0 + dist * 0.01));
                }
            }
            float wS = sValid ? waterRefractScreenWeight(sUv) : 0.0;
            float vPath, vExcess;
            int vStatus = wS < 1.0 ? waterRefractVoxel(surfPlayer, refrDir, voxelHit, vPath, vExcess) : WATER_VOXEL_OUTSIDE;
            // 両方不明で窓内のときの着地は変えず、有限の床だけは未知の距離で吸収しない
            if (vStatus == WATER_VOXEL_HIT || (vStatus == WATER_VOXEL_MISS && !sValid)) {
                // ボクセルの枝で同じ交点の画面色まで決めるので、異なる深さの色と距離は混ぜない
                shadeVoxel = vStatus == WATER_VOXEL_HIT;
                behindExcess = vExcess;
                pathLen = vPath;
                behindUv = sUv;
                behindW = wS;
                behindDir = refrDir;
                refrDone = true;
            } else if (sValid) {
                // ボクセルで当たらなくても、画面の像は端で引き伸ばさずそのまま使える
                vec4 sColor = hdrFromStore(texture(colortex0, sUv));
                behind = sColor.rgb;
                behindExcess = behindSparkle(sColor);
                pathLen = sPath;
                behindUv = sUv;
                screenUv = sUv;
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
                float reach = checkHeight ? floorDist : pathLen;
                vec3 target = surfView + refrView * min(reach, WATER_REFRACT_MAX_DISTANCE);
                if (exitDist > 0.0) {
                    /*
                     * 側面の水を出た光は出る面で空気へもう一度屈折する (板・柱の水)。平らな面同士なら視線と平行に戻り、
                     * 波で傾いた分だけ向きがずれる (薄いプリズム)。奥の物は出た所からその向きに、まっすぐ見た距離の残りだけ進めて写す
                     */
                    vec3 exitPos = surfPlayer + refrDir * exitDist;
                    vec3 exitDir = refract(refrDir, -exitOutward, WATER_IOR);
                    if (dot(exitDir, exitDir) < 0.5) exitDir = refrDir;
                    float rest = d1 >= 1.0 ? WATER_SKY_PATH : max(floorDist - exitDist, 0.0);
                    target = playerToView(exitPos + exitDir * min(rest, WATER_REFRACT_MAX_DISTANCE));
                }
                // 画面の外は描けないので、ずれを画面の内側に収まるまで縮める (端の画素を引き伸ばさない)
                vec2 targetUv = viewToScreen(target).xy;
    #if WATER_REFRACTION_MODE == 1
                vec2 tuv = softClampRefractUv(texcoord, targetUv);
    #else
                vec2 tuv = clampRefractUv(texcoord, targetUv);
    #endif
                // 水の外を指したら元の画素の側へ寄せ直す (水際でも少しは歪み、岸の水面より上は拾わない)
                for (int k = 0; k < WATER_REFRACT_RETRY; k++) {
                    if (refractionInWater(tuv, d0, surfPlayer.y, checkHeight)) {
                        refrUv = tuv;
                        break;
                    }
                    tuv = mix(texcoord, tuv, 0.5);
                }
                /*
                 * 水中から見上げた窓: 屈折した向きは視線より広がり (空の半球が 97 度の窓に縮む)、窓の中ほどから画面の外を指す。
                 * 端へ寄せた写しと元の画素への寄せ直しは、屈折していない向き (窓の外側に近い、地平線寄りの空) を読むので、
                 * 窓の中が全反射の側より暗くなっていた。空へ抜ける向きで写しが屈折した向きを指せない時は、その向きの空を直接引く
                 */
                if (below && d1 >= 1.0 && refrDir.y > 0.0) {
                    skyDirect = any(greaterThan(abs(refrUv - targetUv), vec2(WATER_SKY_DIRECT_UV)));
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
    if (skyDirect) {
        // 太陽の円盤は足さない (画面の空の写しの太陽と重なって大きすぎた)
        behind = skyReflectionFallback(refrDir, lmT.y, 0.0);
    } else if (!refrDone) {
        vec4 sColor = hdrFromStore(texture(colortex0, refrUv));
        behind = sColor.rgb;
        behindExcess = behindSparkle(sColor);
        behindUv = refrUv;
        screenUv = refrUv;
    }
#ifdef WATER_SELF_REFRACTION
    /*
     * 水に入った自分 (lib/surface/water_self.glsl): 屈折した視線を、影のパスで毎フレーム持っている自分の三角形に当てる
     * 自分の水の中の画素は gbuffers_entities_translucent が捨てるので、ここで水底の代わりに描く。色は三角形ごとの平均のアルベドを
     * 当たった点で照らしたもの (水の中の太陽の影・コースティクス・空)。体を描かない一人称では当てない
     * カメラが水の中の時は、水面の上へ屈折した視線を水面より上の体 (半透明の層が捨てた所) に当てる。全反射の画素は
     * 反射した視線を水の中の体に当て、鏡面の映り込み (STORE_SURFACE_MIRROR) に重ねる (画面の像に体が無く、SSR では映らない)
     */
    #if REFLECTIONS > 0 && REFLECTIONS != 4
    bool selfMirror = below && !refracts;
    #else
    const bool selfMirror = false;
    #endif
    vec3 selfAlbedo = vec3(0.0);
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
                vec3 hitNormal = dot(n, selfDir) > 0.0 ? -n : n;
                voxelHit = WaterRefractHit(hitPlayer, hitNormal, vec3(0.0), ivec3(0), BLOCK_AIR, vec3(0.0), 0.0);
                selfAlbedo = entityTriAlbedo(tri);
                selfT = tHit;
            }
        }
    }
    bool selfHit = selfT >= 0.0;
#else
    const bool selfHit = false;
    const vec3 selfAlbedo = vec3(0.0);
#endif
#if (WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2) || defined WATER_SELF_REFRACTION
    if (shadeVoxel || selfHit) {
        vec3 hitColor = shadeWaterRefractHit(voxelHit, refrDir, surfPlayer, floorPlayer, d1, lmT.y, selfHit, selfAlbedo);
    #ifdef WATER_SELF_REFRACTION
        if (selfHit) selfColor = hitColor;
        else
    #endif
        behind = hitColor;
    }
#endif
#if defined WATER_CHROMATIC_ABERRATION && WATER_REFRACTION >= 1
    /*
     * 水の色収差: 青は赤より強く曲がるので、屈折先の像が色ごとにずれる。平らな水面で曲がる分 (水底が浅く見える分) のずれは
     * 像全体を一様に色ずれさせるだけなので除き、波の傾きで曲がった分に比例させる。波の縁 (傾きが急に変わる所) で
     * 水底の明るい線や物の縁が青と橙ににじむ (実写の浅瀬の色の多くはこの水面を出る時の屈折で付く)
     * 赤と青だけを、緑の屈折先から波で曲がった画面上のずれの割合だけずらして読み直す。割合は視線の入射角から色ごとに求める
     * (一定の割合だと、浅い角度で見た遠くの水面で実際より 5 倍ほど強くにじんでいた)
     */
    if (refracts && screenUv.x >= 0.0) {
        vec3 flatN = side ? faceN : vec3(0.0, sign(N.y), 0.0);
        vec3 flatDir = refract(-V, flatN, 1.0 / eta);
        if (dot(flatDir, flatDir) > 0.5) {
            vec3 bentView = playerToViewDir(-V + refrDir - flatDir);
            vec2 bend = viewToScreen(surfView + bentView * min(pathLen, WATER_REFRACT_MAX_DISTANCE)).xy - texcoord;
            vec3 tilt = waterTiltDeflection(saturate(dot(V, flatN)), below);
            vec2 shift = (tilt.rb / tilt.g - 1.0) * WATER_CHROMATIC_GAIN;
            // 水面より手前の物は拾わない (岸の高さまでは確かめない。ずれは数画素で、composite1 が最適化の打ち切りの際にあるため)
            vec2 uvR = screenUv + bend * shift.x;
            vec2 uvB = screenUv + bend * shift.y;
            if (texture(depthtex1, uvR).r > d0) behind.r = hdrFromStore(texture(colortex0, uvR)).r;
            if (texture(depthtex1, uvB).r > d0) behind.b = hdrFromStore(texture(colortex0, uvB)).b;
        }
    }
#endif
    if (behindDir != vec3(0.0)) {
        float layerReach = d1 >= 1.0 ? WATER_BEHIND_TRACE_DISTANCE : max(pathLen, floorDist) + 1.0;
        float traceDist = min(layerReach, WATER_BEHIND_TRACE_DISTANCE);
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
            } else if (layerHit == 0 || layerReach <= WATER_BEHIND_TRACE_DISTANCE) {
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
    if (selfT >= 0.0 && !selfMirror) {
        behind = selfColor;
        behindExcess = 0.0;
        // 水の中から見上げた時の経路長は合成で使わない (水の中の霧は sky のフォグが水面まで掛ける)
        pathLen = selfT;
    }
#endif
#if WATER_DISPERSION > 0
    /*
     * スネルの窓の縁: 臨界角の手前でフレネルが 1 へ急に上がる角度が波長で違う (赤 48.7 度、青 48.2 度)。
     * 縁の内側の空が赤みを帯び、外の全反射の映り込みとの境が青く縁取られる。波で割れた窓の斑の縁ごとに出る
     * 合成 (composite2) は水中から見た水面を 屈折先 x (1 - a) + 映り込み x F で混ぜる (a は gbuffers_water が足した緑の F を含む)。
     * 色ごとの F はここで掛けておく: 屈折先は (1 - 色ごとの F) / (1 - F) 倍、フル解像度の SSR の映り込みは 色ごとの F / F 倍
     * (composite2 で掛けると、窓の縁の数式を足すだけで composite2 のリンクが 2 倍に延びた。半分の解像度の反射は緑の F のまま)
     */
    vec3 dispersionRefl = vec3(1.0);
    if (below && refracts) {
        float NoV = saturate(dot(N, V));
        float F = fresnelDielectric(NoV, eta);
        vec3 ior = WATER_IOR + WATER_IOR_DISPERSION;
        vec3 Fc = vec3(fresnelDielectric(NoV, 1.0 / ior.r), F, fresnelDielectric(NoV, 1.0 / ior.b));
        behind *= (1.0 - Fc) / max(1.0 - F, 1e-4);
        dispersionRefl = Fc / F;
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
#if REFLECTIONS != 4
    float mirrorW = !below && !side && N.y > 0.5 ? waterLod(waterSeaState(lmT.y), dist, abs(V.y)).mirror : 1.0;
    if (mirrorW > 0.0) {
        vec3 R0 = reflect(-V, below ? N : waterReflectNormal(N, V));
        if (!below && !side) R0.y = abs(R0.y);
        float reach = mirrorTraceDistance();
        vec4 hit = traceReflectionHit(surfView, surfPlayer, N, R0, dist, reach, false, !below && !side, dither);
        float hitLen = hit.w > 0.5 ? distance(screenToPlayer(vec3(hit.xy, texture(depthtex1, hit.xy).r)), surfPlayer) : reach;
        if (hit.w > 0.5) {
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
        /*
         * 半分の解像度の映り込みへ溶かす重みは、反射先が見つかった画素の被覆率。水の減衰とは別で、光路の式は共有する
         * 減衰と内散乱の式は SSR と自分の体で別々に展開しない (極限の最適化の打ち切りを避ける)
         */
        if (below && outMirror.a > 0.0) outMirror.rgb = waterUndersideReflection(outMirror.rgb, R0, hitLen, lmT.y, outMirror.a);
    #if defined FIREWORK_LIGHT && defined FIREWORK_GLOW
        if (!below && !side && hasFireworkLight() && fireworkLight.sparkDraw.x != 0u) {
            // 背景の当たりより近い火花は背景に消されず、水面の鏡面の像に残る
            float gain = fireworkImageGain(fresnelDielectric(saturate(dot(N, V)), WATER_IOR));
            outMirror.rgb += fireworkSparksBefore(surfPlayer, R0, hitLen) * (mirrorW * gain);
        }
    #endif
    }
#endif
    if (hasBeaconBeams()) outMirror.rgb += hdrFromStore(texelFetch(TEX_EARLY_MIRROR, texel, 0).rgb);
#if WATER_DISPERSION > 0
    outMirror.rgb *= dispersionRefl;
#endif
    imageStore(STORE_SURFACE_MIRROR, texel, hdrToStore(outMirror));
#endif
}
