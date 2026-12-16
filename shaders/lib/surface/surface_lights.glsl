/*
 * 表面の光の集め方 (surface モジュール)
 * 太陽の影・空・ブロックライト・手持ち光源・GI を、取り方 (モード) と足す項 (terms) を指定して 1 か所で集める
 * 返すのは照度と LightSample だけで、BRDF・AO・溶岩・水たまり・SSS の厚みの減衰は呼ぶ側で掛ける
 * モードと項はリテラルで渡すので、インライン展開の後に使わない分岐は消える
 * 呼ぶ側は使う組み合わせを const で書き、省いた項とその理由をコメントに残す
 */
#ifndef SURFACE_SURFACE_LIGHTS_GLSL
#define SURFACE_SURFACE_LIGHTS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/look_presets.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/common/shadow_volume.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_refract.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/light/blocklight.glsl"
//@include "/lib/light/floodfill.glsl"
//@include "/lib/light/hand_light.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_far.glsl"
//@include "/lib/light/water_lamp.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/gi.glsl"
//@include "/lib/surface/sun_shadow.glsl"
//@include "/lib/common/pre_exposure.glsl"

// 太陽の影の取り方 (どれか 1 つ)
// 影マップの外の扱い: SHADOW_MAP_FALLBACK だけスカイライトで日向を推定する。半透明の面と 2 次ヒットは軽さのため 1 (日向) にするので、
// 影の距離より遠い地下の水・ガラスは日向になり、太陽の鏡面と水の内散乱が出うる。遠くで画面に占める面積は小さいので近似しない
const int SL_SUN_NONE = 0;
const int SL_SUN_SHADOW_MAP = 1;          // PCSS。影マップの外は 1
const int SL_SUN_SHADOW_MAP_FALLBACK = 2; // PCSS。影マップの外と一人称の手はスカイライトで近似

// ブロックライトの集め方 (どれか 1 つ)
const int SL_BLOCK_NONE = 0;
const int SL_BLOCK_OPAQUE = 1;            // colortex6 の直接光 + floodfill x FLOODFILL_STRENGTH + 壁の照り返し
const int SL_BLOCK_FORWARD = 2;           // floodfill だけ
const int SL_BLOCK_FORWARD_ENTITY = 3;    // ビンの光源を直接トレース

// 足す項 (組み合わせ)
const uint SL_SUN_CONTACT = 1u << 0;
const uint SL_POM = 1u << 2;
const uint SL_SKY = 1u << 3;
const uint SL_GI = 1u << 4;               // GI の出力 (TEX_GI) を読み、GI が運ぶ空・地面の分を sky から引く
const uint SL_HAND = 1u << 5;             // 手持ち光源の LightSample (トレース付き)
const uint SL_HAND_FILL = 1u << 6;
const uint SL_BLOCK_SPECULAR = 1u << 7;
const uint SL_CELESTIAL = 1u << 8;      // 太陽の影を取らなくても、影を掛ける前の太陽 / 月を celestial に返す
const uint SL_BLOCK_SPECULAR_TRACED = 1u << 9; // 鏡面の光源を 1 つずつトレースして可視率を出す (colortex7 に無い半透明の面用)
// 呼ぶ側が決めた終点 (p.extraTraceTarget) への遮りを同じトレースのループで辿り、extraVis に返す (p.extraTrace の点だけ。花火の光など)
const uint SL_EXTRA_TRACE = 1u << 10;

// 影マップの外での日向の判定 (スカイライトがこれ以上なら日向とみなす)
const vec2 SHADOW_FALLBACK_SKYLIGHT = vec2(0.8, 0.97);
// GI が空の光を運ぶ時 (GI_TRACES_SKY): ボクセル体積の判定で面から浮かせる量
const float GI_VOLUME_TEST_OFFSET = 0.1;
/*
 * SL_BLOCK_SPECULAR (LIGHT_SPECULAR_OCCLUSION): colortex7 の比で、光源ごとのトレースの結果を混ぜる重みを x -> y で 1 -> 0 に下げる
 * y 以上はトレースしない (全部の光源が見えている画面の大半で重さを足さない)。境で照り返しが跳ばないよう間を混ぜる
 * 比は拡散の照度の重みで、鏡面は視線との向きで決まるので、比が y 以上でも向きの合う隠れた光源の照り返しは残りうる
 */
const vec2 BLOCK_SPECULAR_TRACE_VIS = vec2(0.9, 0.98);
// 太陽の可視率の上限 (CAVE_LEAK_PREVENTION)。スカイライトが 0 段なら 0、2 段以上なら 1
// 空が無い所に太陽は届かないので、上のチャンクのメッシュが描かれず影マップに穴が空いても、洞窟の奥には射さない
// 影マップの外の推定 (SHADOW_FALLBACK_SKYLIGHT) は 0.8 未満で 0 なので、手には重ねて掛からない
const vec2 SUN_SKYLIGHT_GATE = vec2(0.0, 2.0 / 15.0);

// GI_RAY_SKY (スカイライトを使わない) では洞窟の判定にも使わず、影マップとボクセルの影だけで決める
float sunSkylightGate(float skyLm) {
#if defined CAVE_LEAK_PREVENTION && defined HAS_SKYLIGHT && !defined GI_RAY_SKY
    return smoothstep(SUN_SKYLIGHT_GATE.x, SUN_SKYLIGHT_GATE.y, skyLm);
#else
    return 1.0;
#endif
}

/*
 * 一人称の手の太陽の可視率。手は影マップ上で自分の体の影の中にあるので、手の位置では影を引かない
 * スカイライトには向きが無く、軒下・壁や木の陰・縦穴でも 14〜15 になるので、目から光源側の影マップの判定 (prepare1 の
 * sun_sky_light.csh) の小さいほうを使う。スカイライトは、影マップの深さの範囲より上の地形に覆われた洞窟を暗くするために残す
 */
float handSunVisibility(float skylightFallback) {
#ifdef HAS_SKY
    return min(skylightFallback, saturate(frameData.skyParams[3].w));
#else
    return skylightFallback;
#endif
}

// 影を落とす天体の影の濃さ (昼 = 太陽, 夜・エンド = 月)。可視率に mix(1, 可視率, 濃さ) で掛ける
float celestialShadowStrength() {
    return frameData.shadowLightIrradiance.a > 0.5 ? SUN_SHADOW_STRENGTH : MOON_SHADOW_STRENGTH;
}

// 洞窟の最低限の可視光と暗視の環境光 (照度)。AO は呼ぶ側で掛ける
float minAmbientIrradiance() { return MIN_AMBIENT + nightVision * NIGHT_VISION_AMBIENT; }

struct SurfacePoint {
    vec3 playerPos;
    vec3 viewPos;     // SL_SUN_CONTACT だけが使う
    vec3 normal;      // テクスチャ法線
    vec3 geoNormal;
    vec2 lightmap;
    ivec2 texel;      // 画面のテクセル。2 次ヒットでは画面に映ったヒット点のテクセル、映らなければ -1
    float dither;
    float pomShadow;  // SL_POM の時の太陽の可視率の倍率
    float sss;        // 太陽の影のブロッカー探索の SSS の強さ
    float sunFade;    // 太陽の影を別の呼び出しで集めた時の sunShadow.fade (SL_GI の RSM が空を置き換える範囲)
    bool hand;        // 一人称の手
    // SL_BLOCK_SPECULAR_TRACED を集めるか。装備の金属だけが実行時に決めるので、caustics と同じく点の値で渡す
    bool blockSpecular;
    bool emissiveReflection;
    bool dynamicReflection;
    bool waterReflection;
    // SL_BLOCK_SPECULAR で隠れた光源の照り返しを光源ごとのトレースで消す重み [0,1] (つやのある面ほど 1。deferred30 が決める)
    float specOcclusion;
    // 法線を上向きに固定した植物 (isUpNormalPlant)。SL_HAND の影の始点と画面空間の影を植物用にする (点の値)
    bool plant;
    // SL_EXTRA_TRACE (と SL_BLOCK_SPECULAR の遮りのトレース) で辿るか (点の値) と終点 (ボクセル座標)。dither は p.dither を使う
    bool extraTrace;
    vec3 extraTraceTarget;
};

// 使う項だけ呼ぶ側が上書きする。ほかは項を使わない時の値
SurfacePoint surfacePoint(vec3 playerPos, vec3 normal) {
    SurfacePoint p;
    p.playerPos = playerPos;
    p.viewPos = vec3(0.0);
    p.normal = normal;
    p.geoNormal = normal;
    p.lightmap = vec2(0.0);
    p.texel = ivec2(-1);
    p.dither = 0.0;
    p.pomShadow = 1.0;
    p.sss = 0.0;
    p.sunFade = 0.0;
    p.hand = false;
    p.blockSpecular = true;
    p.emissiveReflection = false;
    p.dynamicReflection = false;
    p.waterReflection = false;
    p.specOcclusion = 0.0;
    p.plant = false;
    p.extraTrace = false;
    p.extraTraceTarget = vec3(0.0);
    return p;
}

struct SurfaceLights {
    LightSample celestial;  // 影を掛ける前の太陽 / 月
    LightSample sun;        // 影・雲影・POM・接触影込み
    vec3 sunVis;            // sun に掛けた可視率 (雲影込み)
    SunShadow sunShadow;    // SSS の厚みと fade (SL_SUN_SHADOW_MAP_FALLBACK のみ)
    float sunFallback;      // 影マップの外の日向の推定 (SL_SUN_SHADOW_MAP_FALLBACK のみ)
    float cloudShadow;      // 雲影 (太陽の影を求めた時)
    LightSample handMain;
    LightSample handOff;
    vec3 sky;               // 空の SH x スカイライト。GI が運ぶ分を引いた後、AO の前
    vec3 block;             // ブロックライトの拡散照度 (AO の前)
    vec3 handFill;          // 手持ち光源の照り返し (AO の前)
    vec4 indirect;          // TEX_GI (rgb = GI, a = GTAO)
    float giSky;            // GI が空の光を運んでいる度合い (ボクセル RT の範囲の端で 0 へ落ちる)
    int blockSpecCount;
    LightSample blockSpec[BLOCKLIGHT_SPECULAR_LIGHTS];
    vec3 extraVis;          // SL_EXTRA_TRACE の遮り (blockLightShadow 込み)。辿らなければ 1
};

/*
 * 設置光源のボクセルのトレース (光源ごとの鏡面・ビンの光源の直接光) を 1 本のループで集める
 * NVIDIA は関数を全部展開するので、traceVisibility を呼ぶ所が 1 つ増えるごとにトレースの本体 (数百〜千数百行) が増え、リンクが延びる
 * 鏡面とビンの光源は始点・フラグ・dither・無視区間がすべて同じなので、番号 t から種類だけを決めて 1 か所で呼ぶ (結果を配列に溜めるとローカルメモリになるので、番号から都度作る)
 * 手持ち光源は普通は別 (getHandLights)。フラグが違い (エンティティの遮蔽を使う)、同じループに混ぜるとエンティティの判定が実行時の分岐になって、
 * 設置光源のトレースの 1 ステップごとに残り、半透明のエンティティなど前方シェーディングの画素が遅くなった
 * SL_HAND_IN_BLOCK_TRACE のプログラムは、hand (リテラル) で手持ち光源の準備とエンティティの遮蔽 (traceEntityOcclusionNear) をループの前に済ませ、
 * 地形を辿る手のレイだけを設置光源のフラグ (エンティティなし) のまま同じ呼ぶ所で辿る。画面空間の影はループの後に手ごとに掛ける (トレース -> 画面空間の順は getHandLights と同じ)
 * 手の準備や遮蔽をループの中に置くと、手持ち光源のない場面でも前方シェーディングの画素が遅くなった
 * ほかのプログラムの本文は変えない (手の分を実行しない形でも残すと composite2 のバイナリが変わる)
 * 番号の並び: 手持ち光源 -> 呼ぶ側の終点 (extra) -> 鏡面 -> ビンの光源 (FORWARD_TRACED_LIGHTS 個トレースしたら打ち切るので最後)
 * extra: 呼ぶ側が別に辿る 1 本 (花火の光など) も同じ呼ぶ所で辿る。別に traceVisibility を呼ぶと、大きなパス (composite2) では
 * 展開の大きさが NVIDIA のコンパイラの限度を越え、最適化がプログラム全体で外れる (docs/shader-guidelines.md の表と配列)
 * specular / bins / extra はリテラルでも実行時の値 (p.blockSpecular) でもよい
 */
#ifdef SL_HAND_IN_BLOCK_TRACE
void gatherBlockTracedLights(SurfacePoint p, bool hand, bool specular, bool bins, bool extra, inout SurfaceLights L) {
#else
void gatherBlockTracedLights(SurfacePoint p, bool specular, bool bins, bool extra, inout SurfaceLights L) {
#endif
    for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) L.blockSpec[j] = noLight();
#ifdef SL_HAND_IN_BLOCK_TRACE
    int handCount = 0;
    #ifdef HAND_LIGHT
    // 光らない手は準備しない (呼ぶ側が noLight を置いた。evalHandLight も最初に noLight を返す)。番号 1 が左手なので、左手が光れば 2
    if (hand) handCount = heldBlockLightValue2 > 0 ? 2 : (heldBlockLightValue > 0 ? 1 : 0);
    #endif
#endif
    int bin = 0;
    int specCount = 0;
    int binCount = 0;
    int extraCount = 0;
    int topIdx[BLOCKLIGHT_SPECULAR_LIGHTS];
    float specScale = 0.0;
    vec3 fromVoxel = playerToVoxel(p.playerPos + p.geoNormal * TRACE_NORMAL_OFFSET);
#ifdef LIGHT_SHADOWS
#if defined FIREWORK_FAR_SHADOWS && VOXEL_FAR_RANGE > 0
    // 窓の外からも辿る花火は、呼び手がレイの範囲を判定する
    if (extra) extraCount = 1;
#else
    // ボクセルの範囲の外の始点は遮りなし (extraVis = 1)
    if (extra && isInVoxelVolume(fromVoxel)) extraCount = 1;
#endif
    if ((specular || bins) && isInVoxelVolume(fromVoxel)) {
        bin = lightBinIndex(ivec3(fromVoxel));
        uint n = lightBinCount(bin);
        if (bins) binCount = int(n);
    #ifdef LIGHT_SPECULAR
        if (specular) {
            selectBlockSpecularLights(bin, n, fromVoxel, p.geoNormal, topIdx);
            for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) specCount += topIdx[j] >= 0 ? 1 : 0;
            specScale = floodCoverage(p.playerPos);
        }
    #endif
    }
#endif
    // 半影の揺らぎは入れない (半透明の面・前方シェーディングはデノイズも TAA の速度も無い)。自分の体で自分を遮らないよう、エンティティの遮蔽は使わない
    uint flags = blockLightTraceFlags() & ~(TRACE_ENTITIES | TRACE_PLAYER);
    vec3 voxelPos = playerToVoxel(p.playerPos);
    vec3 direct = vec3(0.0);
    vec3 bounce = vec3(0.0);
    int traced = 0;
#ifdef SL_HAND_IN_BLOCK_TRACE
    HandShadowRay mainRay, offRay;
    mainRay.trace = false;
    offRay.trace = false;
    // 共通ループの中は手の光の値を作らず、同じ条件で準備したレイだけを使う
    for (int i = 0; i < handCount; i++) {
        HandShadowRay ray;
        vec3 normal = p.geoNormal;
        LightSample sampleLight = handLightPrepare(i == 0, p.playerPos, normal, p.dither, p.plant, ray);
        // 地形を辿る前に手の影が確定したらレイを共通ループに渡さない
        bool near = true;
    #if VOXEL_FAR_RANGE > 0
        near = isInVoxelVolume(ray.target);
    #endif
        if (ray.trace && near && traceEntityOcclusionNear(ray.fromVoxel, ray.target, handTraceFlags(), TRACE_ENTITY_SKIP_START, handTraceSkipEnd())) {
            sampleLight.irradiance *= mix(vec3(1.0), vec3(0.0), HAND_DIRECT_SHADOW_STRENGTH);
            ray.trace = false;
        }
        if (i == 0) {
            mainRay = ray;
            L.handMain = sampleLight;
        } else {
            offRay = ray;
            L.handOff = sampleLight;
        }
    }
    /*
     * 共通ループに回すのは地形を辿る手のレイだけ。手持ち光源のない場面では回数が設置光源の分だけになり、
     * 手の分の枝はトレースの前後のレイの選択と可視率の掛け算だけにする
     */
    int handTraces = offRay.trace ? 2 : (mainRay.trace ? 1 : 0);
    int total = handTraces + extraCount + specCount + binCount;
    for (int t = 0; t < total; t++) {
        bool isHand = hand && t < handTraces;
        bool isExtra = extra && !isHand && t - handTraces < extraCount;
        // 鏡面とビンの光源の番号 (手と extra の分を除く)
        int u = t - handTraces - extraCount;
        // 使わない種類の枝はリテラルの specular / bins で消す (残すと届かない添字の範囲外がリンクの誤りになる)
        bool isSpec = specular && !isHand && !isExtra && u < specCount;
#else
    int total = extraCount + specCount + binCount;
    for (int t = 0; t < total; t++) {
        bool isExtra = extra && t < extraCount;
        // 鏡面とビンの光源の番号 (extra の分を除く)
        int u = t - extraCount;
        // 使わない種類の枝はリテラルの specular / bins で消す (残すと届かない添字の範囲外がリンクの誤りになる)
        bool isSpec = specular && !isExtra && u < specCount;
#endif
        vec3 target = isExtra ? p.extraTraceTarget : vec3(0.0);
#ifdef WATER_LAMP_REFRACTION
        float range = 0.0;
#endif
        // トレースの前に影を掛ける前の光を求め、後は可視率を掛けて足すだけにする (光源の構造体をトレースの後まで持つとレジスタが増える)
        // cur: 鏡面は LightSample、ビンの光源は irradiance に影の前の直接光。box と bounceE はビンの光源だけ
        LightSample cur = noLight();
        vec3 box = vec3(0.0);
        vec3 bounceE = vec3(0.0);
#ifdef SL_HAND_IN_BLOCK_TRACE
        bool skipHandWaterTint = false;
        vec3 from = fromVoxel;
        if (isHand) {
            HandShadowRay handRay = t == 0 ? mainRay : offRay;
            if (!handRay.trace) continue;
            // 始点が設置光源と違うのは植物 (法線を光源へ向ける) だけ
            if (p.plant) from = handRay.fromVoxel;
            target = handRay.target;
            skipHandWaterTint = handRay.skipWaterTint;
        } else
#endif
        if (isSpec) {
#if defined LIGHT_SPECULAR && defined LIGHT_SHADOWS
            // 配列の添字を実行時の値にするとローカルメモリに置かれるので、展開されるリテラルの回数のループで選ぶ
            int slot = 0;
            for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) if (j == u) slot = topIdx[j];
            LightInstance B = lightBinLight(bin, uint(slot));
            float scale = specScale * blockSpecularImageScale(bin, uint(slot), B.posRadius.xyz, voxelPos, p.geoNormal, p.emissiveReflection, p.dynamicReflection, p.waterReflection);
            if (scale <= 0.0) continue;
            cur = blockSpecularSample(B, voxelPos, scale);
            target = B.posRadius.xyz;
        #ifdef WATER_LAMP_REFRACTION
            range = B.posRadius.w;
        #endif
#endif
        } else if (bins && !isExtra) {
            if (traced >= FORWARD_TRACED_LIGHTS) break;
            LightInstance B = lightBinLight(bin, uint(u - specCount));
            if (distance(B.posRadius.xyz, fromVoxel) >= B.posRadius.w) continue;
            cur.irradiance = forwardEntityLightUnshadowed(B, fromVoxel, p.normal, p.geoNormal, box, bounceE);
            target = B.posRadius.xyz;
        #ifdef WATER_LAMP_REFRACTION
            range = B.posRadius.w;
        #endif
        }
        bool skipWaterTint = false;
#ifdef WATER_LAMP_REFRACTION
        vec3 transport = vec3(1.0);
    #ifdef SL_HAND_IN_BLOCK_TRACE
        // 手持ち光源の水の光路は handLightPrepare が求めた
        skipWaterTint = skipHandWaterTint;
        if (!isExtra && !isHand) {
    #else
        if (!isExtra) {
    #endif
            vec3 source = voxelToPlayer(target);
            WaterLampPath path = waterLampPath(p.playerPos, source, p.geoNormal, range);
            skipWaterTint = path.absorbed;
            if (path.absorbed) {
                transport = path.transport;
                if (isSpec) cur.direction = path.direction;
                else if (!p.plant) transport *= waterLampDiffuseRatio(p.geoNormal, normalize(source - p.playerPos), path.direction);
            }
        }
#endif
#ifdef SL_HAND_IN_BLOCK_TRACE
        // 呼ぶ側の終点は半影を p.dither で揺らす (設置光源は揺らさない。手持ち光源は終点を handLightPrepare が揺らした)
        vec3 vis = traceVisibility(from, target, flags, isExtra ? p.dither : 0.5, 0.0, 0.0, skipWaterTint);
        if (isHand) {
            vec3 k = mix(vec3(1.0), vis, HAND_DIRECT_SHADOW_STRENGTH);
            if (t == 0) L.handMain.irradiance *= k;
            else L.handOff.irradiance *= k;
            continue;
        }
        vec3 w = blockLightShadow(vis);
#else
        // 呼ぶ側の終点は半影を p.dither で揺らす (設置光源は揺らさない)
        vec3 w = blockLightShadow(traceVisibility(fromVoxel, target, flags, isExtra ? p.dither : 0.5, 0.0, 0.0, skipWaterTint));
#endif
#ifdef WATER_LAMP_REFRACTION
        w *= transport;
#endif
        if (isExtra) {
            L.extraVis = w;
        } else if (isSpec) {
            cur.irradiance *= w;
            for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) if (j == u) L.blockSpec[j] = cur;
        } else if (bins) {
            direct += cur.irradiance * w + box;
            bounce += bounceE * w;
            traced++;
        }
    }
#ifdef SL_HAND_IN_BLOCK_TRACE
    /*
     * 影の段まで進まなかった手は、一人称の手そのもの (光をそのまま返す) の他は光が 0 なので handContactShadow が掛けない
     * 距離は handLightPrepare と同じ式で求め直す (ループの間に持つとレジスタが増える)
     */
    bool handSelf = firstPersonCamera && length(p.playerPos) < HAND_SELF_DIST;
    for (int i = 0; i < handCount && !handSelf; i++) {
        LightSample s = i == 0 ? L.handMain : L.handOff;
        float dist = length(handLightAt(i == 0).pos - p.playerPos);
        s.irradiance = handContactShadow(s, p.playerPos, p.geoNormal, dist, p.dither, p.plant);
        if (i == 0) L.handMain = s;
        else L.handOff = s;
    }
#endif
    L.blockSpecCount = specCount;
    if (bins) L.block = forwardEntityBlockLight(p.playerPos, p.geoNormal, p.lightmap.x, direct, bounce);
}

#if defined LIGHT_SPECULAR && defined LIGHT_SHADOWS && defined LIGHT_SPECULAR_OCCLUSION
/*
 * 不透明面の鏡面の光 (getBlockLightSpecular と同じ選び方) に、隠れた光源を光源ごとのトレースで消す分を混ぜる
 * colortex7 の比は光源全体の 1 つの値なので、それだけを掛けると、見える光源がある所では壁の陰の光源の照り返しも比のぶん残る
 * (壁の陰のエメラルドが金属の上面に緑の四角で映った)。見える光源には今までどおり比を掛ける (デノイズした半影の柔らかさと明るさを変えない)
 * トレースは光源の中心へ 1 本で揺らさないので、見える / 隠れるの境は光源ごとの硬い影になる。本数は最大 LIGHT_SPECULAR_COUNT、
 * 最後の枠を次点と分け合う所だけ、片方の遮りをもう片方に掛けないように次点へも 1 本辿る
 * 1 本の歩数は光源までの距離で決まり (到達半径 15 で 45 セル前後)、LIGHT_TRACE_STEPS で止まる
 * 確かめ方: 金属のブロックの上から、角の先の発光ブロック (エメラルド・グロウストーン) が直接見えない配置で四角が映らないか
 * p.extraTrace の点は、呼ぶ側の終点 (花火の光など) への遮りも同じループで辿って extraVis に返す (始点・フラグが同じなので、
 * 別に traceVisibility を呼んでトレースの本体をもう 1 つ展開しない)。鏡面の光源の有無や比の条件によらず辿る
 */
#define SL_BLOCK_SPECULAR_EXTRA_TRACE
int getBlockLightSpecularOccluded(SurfacePoint p, out LightSample s[BLOCKLIGHT_SPECULAR_LIGHTS], inout vec3 extraVis) {
    for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) s[j] = noLight();
    vec3 fromVoxel = playerToVoxel(p.playerPos + p.geoNormal * TRACE_NORMAL_OFFSET);
    int bin = 0;
    int topIdx[BLOCKLIGHT_SPECULAR_LIGHTS];
    int count = 0;
    int specTraces = 0;
    float traceWeight = 0.0;
    if (isInLightVolume(fromVoxel)) {
        bin = lightBinIndex(ivec3(fromVoxel));
        uint n = lightBinCount(bin);
#ifdef BLOCK_SPECULAR_CROSSFADE
        float nextShare = selectBlockSpecularLights(bin, n, fromVoxel, p.geoNormal, topIdx);
#else
        selectBlockSpecularLights(bin, n, fromVoxel, p.geoNormal, topIdx);
#endif
        float sharedVis = blockSpecularSharedVisibility(p.texel);
        vec3 voxelPos = playerToVoxel(p.playerPos);
        float scale = sharedVis * blockDirectCoverage(p.playerPos);
        for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) {
            if (topIdx[j] < 0) break;
            uint slot = uint(topIdx[j]);
            LightInstance source = lightBinLight(bin, slot);
#ifdef BLOCK_SPECULAR_CROSSFADE
            s[j] = blockSpecularSample(source, voxelPos, scale * blockSpecularShare(j, nextShare) * blockSpecularImageScale(bin, slot, source.posRadius.xyz, voxelPos, p.geoNormal, p.emissiveReflection, p.dynamicReflection, false));
#else
            s[j] = blockSpecularSample(source, voxelPos, scale * blockSpecularImageScale(bin, slot, source.posRadius.xyz, voxelPos, p.geoNormal, p.emissiveReflection, p.dynamicReflection, false));
#endif
            count++;
        }
        // ビンの光源が 1 つなら比がその光源の可視率なのでトレースしない (LIGHT_SPECULAR_COUNT = 1 でもビンに別の光源があればトレースする)
        traceWeight = p.specOcclusion * (1.0 - smoothstep(BLOCK_SPECULAR_TRACE_VIS.x, BLOCK_SPECULAR_TRACE_VIS.y, sharedVis));
        if (traceWeight > 0.0 && scale > 0.0 && n >= 2u) specTraces = count;
    }
    int extraCount = p.extraTrace ? 1 : 0;
    // 半影の揺らぎとエンティティの遮蔽は使わない (gatherBlockTracedLights と同じ)。トレースを呼ぶ所は 1 つにして、回数は実行時の値にする (展開させない)
    uint flags = blockLightTraceFlags() & ~(TRACE_ENTITIES | TRACE_PLAYER);
    for (int t = 0; t < extraCount + specTraces; t++) {
        bool isExtra = t < extraCount;
        int u = t - extraCount;
        vec3 target = p.extraTraceTarget;
        if (!isExtra) {
            int slot = 0;
            for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) if (j == u) slot = topIdx[j];
            target = lightBinLight(bin, uint(slot)).posRadius.xyz;
        }
        vec3 w = blockLightShadow(traceVisibility(fromVoxel, target, flags, 0.5, 0.0, 0.0));
        if (isExtra) {
            extraVis = w;
        } else {
            vec3 k = mix(vec3(1.0), w, traceWeight);
            for (int j = 0; j < BLOCKLIGHT_SPECULAR_LIGHTS; j++) if (j == u) s[j].irradiance *= k;
        }
    }
    return count;
}
#endif

// 二次ヒットには面の照明をまとめて展開せず、NoL 込みの体積の 1 タップ影だけを求める
// caustics は照明の比だけに使う二次ヒットで false。項の組に入れて面の照明全体をリンクさせない
vec3 surfaceVolumeSun(vec3 playerPos, vec3 normal, float skyLm, bool caustics) {
    float shadowStrength = celestialShadowStrength();
    LightSample sun = getCelestialLight();
#ifdef WATER_LIGHT_REFRACTION_SUN
    float waterDepth;
    vec3 visibility = sampleShadowVolume(playerPos + normal * 0.08, caustics, waterDepth);
    waterRefractSun(sun.direction, sun.irradiance, waterDepth);
    float NoL = saturate(dot(normal, sun.direction));
    sun.irradiance *= NoL * mix(vec3(1.0), visibility, shadowStrength) * getCloudShadow(playerPos) * sunSkylightGate(skyLm);
    return sun.irradiance;
#else
    float NoL = saturate(dot(normal, sun.direction));
    vec3 E = vec3(0.0);
    if (NoL > 0.0) {
        E += sun.irradiance * NoL * mix(vec3(1.0), sampleShadowVolume(playerPos + normal * 0.08, caustics), shadowStrength) * getCloudShadow(playerPos) * sunSkylightGate(skyLm);
    }
    return E;
#endif
}

SurfaceLights gatherSurfaceLights(SurfacePoint p, int sunMode, int blockMode, uint terms) {
    SurfaceLights L;
    L.celestial = (terms & SL_CELESTIAL) != 0u ? getCelestialLight() : noLight();
    L.sun = noLight();
    L.sunVis = vec3(0.0);
    L.sunShadow.visibility = vec3(1.0);
    L.sunShadow.thickness = 0.0;
    L.sunShadow.fade = 0.0;
#ifdef WATER_LIGHT_REFRACTION_SUN
    L.sunShadow.waterDepth = 0.0;
#endif
    L.sunFallback = 0.0;
    L.cloudShadow = 1.0;
    L.sky = vec3(0.0);
    L.block = vec3(0.0);
    L.handFill = vec3(0.0);
    L.indirect = vec4(0.0, 0.0, 0.0, 1.0);
    L.giSky = 0.0;
    L.blockSpecCount = 0;
    L.extraVis = vec3(1.0);

    if ((terms & SL_GI) != 0u) L.indirect = hdrFromStore(getIndirectLight(p.texel));

    // 影の濃さ (SUN_SHADOW_STRENGTH / MOON_SHADOW_STRENGTH) は影マップ・接触影・POM の可視率だけに掛け、雲影は対象外
    float shadowStrength = celestialShadowStrength();
    if (sunMode == SL_SUN_SHADOW_MAP) {
        L.celestial = getCelestialLight();
        L.sun = L.celestial;
#ifdef WATER_LIGHT_REFRACTION_SUN
        SunShadow ss = evalSunShadow(p.playerPos, p.geoNormal, 0.0, p.dither);
        waterRefractSun(L.sun.direction, L.sun.irradiance, ss.waterDepth);
        vec3 sunVisibility = mix(vec3(1.0), ss.visibility, ss.fade);
#else
        vec3 sunVisibility = getSunShadow(p.playerPos, p.geoNormal, p.dither);
#endif
        L.cloudShadow = getCloudShadow(p.playerPos);
        L.sunVis = mix(vec3(1.0), sunVisibility, shadowStrength) * L.cloudShadow * sunSkylightGate(p.lightmap.y);
        L.sun.irradiance *= L.sunVis;
    } else if (sunMode == SL_SUN_SHADOW_MAP_FALLBACK) {
        L.celestial = getCelestialLight();
#if defined SL_HAND_ONLY && !defined WATER_LIGHT_REFRACTION_SUN
        // 手の可視率は下で推定に置き換わり、影マップの結果は水の屈折の水深にしか使わない (L.sunShadow は影なしの値になる)
        SunShadow ss = L.sunShadow;
#else
        SunShadow ss = evalSunShadow(p.playerPos, p.geoNormal, p.sss, p.dither);
#endif
        // 影マップの外はスカイライトから日向を推定する。GI_RAY_SKY でも、影の距離の外はボクセルのデータが届かず空の光もライトマップに戻る範囲なので同じにする
        // (日向 1 にすると、影の距離の外の洞窟の口や張り出しの下に日が射す)
        float fallback = smoothstep(SHADOW_FALLBACK_SKYLIGHT.x, SHADOW_FALLBACK_SKYLIGHT.y, p.lightmap.y);
        if (p.hand) {
            fallback = handSunVisibility(fallback);
            // SSS の厚さ (opaque_shading.fsh) も手の位置の影マップではなく推定から決める
            ss.fade = 0.0;
        }
        L.sunShadow = ss;
        L.sunFallback = fallback;
        vec3 vis = mix(vec3(fallback), ss.visibility, ss.fade);
        if ((terms & SL_POM) != 0u) vis *= p.pomShadow;
        // 一人称の手は影マップ上で自分の体の影の中にあるので、スカイライトから日向を推定する
        if (p.hand) vis = vec3(fallback);
        L.sun = L.celestial;
#ifdef WATER_LIGHT_REFRACTION_SUN
        waterRefractSun(L.sun.direction, L.sun.irradiance, ss.waterDepth);
#endif
#ifdef SCREEN_SPACE_SHADOWS
        if ((terms & SL_SUN_CONTACT) != 0u && !p.hand && maxOf(vis) > 0.0) {
            vis *= sunContactShadow(p.viewPos, playerToViewDir(p.geoNormal), playerToViewDir(L.sun.direction), p.dither);
        }
#endif
        L.cloudShadow = getCloudShadow(p.playerPos);
        L.sunVis = mix(vec3(1.0), vis, shadowStrength) * L.cloudShadow * sunSkylightGate(p.lightmap.y);
        L.sun.irradiance *= L.sunVis;
    }

#ifdef SL_HAND_IN_BLOCK_TRACE
    // 手持ち光源も設置光源のトレースと同じ呼ぶ所で辿る (gatherBlockTracedLights)
    bool handTraced = (terms & SL_HAND) != 0u;
    L.handMain = noLight();
    L.handOff = noLight();
    // 設置光源のトレース (鏡面とビンの光源) は同じ呼び出しで集めるとトレースが 1 か所になる
    bool tracedBins = blockMode == SL_BLOCK_FORWARD_ENTITY;
    if ((terms & (SL_BLOCK_SPECULAR_TRACED | SL_EXTRA_TRACE)) != 0u || tracedBins || handTraced) {
        gatherBlockTracedLights(p, handTraced, (terms & SL_BLOCK_SPECULAR_TRACED) != 0u && p.blockSpecular, tracedBins,
            (terms & SL_EXTRA_TRACE) != 0u && p.extraTrace, L);
    }
#else
    if ((terms & SL_HAND) != 0u) {
        getHandLights(p.playerPos, p.geoNormal, p.dither, p.plant, L.handMain, L.handOff);
    } else {
        L.handMain = noLight();
        L.handOff = noLight();
    }
    // 設置光源のトレース (鏡面とビンの光源) は同じ呼び出しで集めるとトレースが 1 か所になる
    bool tracedBins = blockMode == SL_BLOCK_FORWARD_ENTITY;
    if ((terms & (SL_BLOCK_SPECULAR_TRACED | SL_EXTRA_TRACE)) != 0u || tracedBins) {
        gatherBlockTracedLights(p, (terms & SL_BLOCK_SPECULAR_TRACED) != 0u && p.blockSpecular, tracedBins,
            (terms & SL_EXTRA_TRACE) != 0u && p.extraTrace, L);
    }
#endif
    if ((terms & SL_BLOCK_SPECULAR) != 0u) {
#if defined LIGHT_SPECULAR && defined LIGHT_SHADOWS && defined LIGHT_SPECULAR_OCCLUSION
        L.blockSpecCount = getBlockLightSpecularOccluded(p, L.blockSpec, L.extraVis);
#else
        L.blockSpecCount = getBlockLightSpecular(p.texel, p.playerPos, p.geoNormal, p.emissiveReflection, p.dynamicReflection, L.blockSpec);
#endif
    }

    if (blockMode == SL_BLOCK_OPAQUE) {
        L.block = getBlockLightOpaque(p.texel, p.playerPos, p.geoNormal, p.normal, p.lightmap.x);
    } else if (blockMode == SL_BLOCK_FORWARD) {
        L.block = getBlockLightForward(p.playerPos, p.normal, p.lightmap.x);
    }

    if ((terms & SL_SKY) != 0u) {
        vec3 skyE = getSkyIrradiance(p.normal);
        // GI が運ぶ空・地面の分を引く (二重に数えない)。一人称の手には GI が無いので引かない
        if ((terms & SL_GI) != 0u) {
#if GI_MODE == 2 || GI_MODE == 3 || defined GI_SKY_RAYS
    #ifdef GI_TRACES_SKY
            // GI のレイが空の光を向きと遮蔽込みで運ぶので、空の環境光は置き換えない分 (GI_SKY_OCCLUSION, GI_GROUND_REPLACE) だけ残す
            // (lib/surface/gi.glsl)。ボクセル体積の外は GI が 0 なので空の環境光をそのまま使い、端 (GI_VOXEL_FADE) では GI と同じ重みで移る
        #ifdef GI_SKY_RAYS
            L.giSky = p.hand ? 0.0 : giSkyVoxelWeight(p.playerPos + p.geoNormal * GI_VOLUME_TEST_OFFSET);
        #elif GI_MODE == 3 || defined GI_RAY_SKY
            L.giSky = p.hand ? 0.0 : giVoxelWeight(p.playerPos + p.geoNormal * GI_VOLUME_TEST_OFFSET);
        #else
            L.giSky = p.hand ? 0.0 : 1.0;
        #endif
            if (L.giSky > 0.0) {
                vec3 groundE = getSkyGroundIrradiance(p.normal);
                // 地面の照り返しを GI に置き換える割合。RSM は影マップの中だけ、GI なしは置き換えない
        #if GI_MODE == 1
                float groundReplace = GI_GROUND_REPLACE * (sunMode == SL_SUN_SHADOW_MAP_FALLBACK ? L.sunShadow.fade : p.sunFade);
        #elif GI_MODE == 0
                const float groundReplace = 0.0;
        #else
                const float groundReplace = GI_GROUND_REPLACE;
        #endif
                vec3 replaced = max(skyE - groundE, 0.0) * (1.0 - LOOK_GI_SKY_OCCLUSION) + groundE * (1.0 - groundReplace);
                skyE = mix(skyE, replaced, L.giSky);
            }
    #else
            if (!p.hand) skyE = max(skyE - getSkyGroundIrradiance(p.normal) * GI_GROUND_REPLACE, 0.0);
    #endif
#elif GI_MODE == 1 && defined HAS_SUN_SHADOWS && !defined GI_SKY_RAYS
            // RSM が置き換えるのは影マップの中だけ (deferred10 と同じスカイライトの絞り)
            float sunFade = sunMode == SL_SUN_SHADOW_MAP_FALLBACK ? L.sunShadow.fade : p.sunFade;
            if (!p.hand) skyE = max(skyE - getSkyGroundIrradiance(p.normal) * (GI_GROUND_REPLACE * sunFade * smoothstep(RSM_SKYLIGHT_MIN, RSM_SKYLIGHT_MAX, p.lightmap.y)), 0.0);
#endif
        }
#ifdef GI_RAY_SKY
        // 体積の中 (giSky = 1) の空の光はレイが決めるので、スカイライトで絞らない。端と外 (手も) はスカイライトのまま
        L.sky = skyE * mix(skylightCurve(p.lightmap.y), 1.0, L.giSky);
#else
        L.sky = skyE * skylightCurve(p.lightmap.y);
#endif
    }

    if ((terms & SL_HAND_FILL) != 0u) L.handFill = getHandLightFill(p.playerPos);
    return L;
}

#endif
