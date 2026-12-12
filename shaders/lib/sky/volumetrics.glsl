/*
 * ボリューメトリックライト / 高さフォグのレイマーチ (sky モジュール, composite1_a 専用)
 * light の sampleBlockLightVolume と surface の sampleShadowVolume を使うので light.glsl / surface.glsl の後に include する
 *
 * - 指数分布のステップ (Chocapic13 / Solas): 近くを細かく、遠くを粗く。ステップ内の位置をディザで揺らす
 * - 各サンプルで影マップ (光芒)、雲影 (FOG_CLOUD_SHADOWS)、floodfill (FOG_BLOCKLIGHT: 松明が霧を照らす)
 * - 区間ごとの解析積分 (Hillaire 2015): (1 - exp(-sigma dt)) で段差の無いエネルギー保存の和
 * - 影マップの範囲より遠い区間は解析積分で続ける (空と地形のフォグ量を一致させる)
 */
#ifndef SKY_VOLUMETRICS_GLSL
#define SKY_VOLUMETRICS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/blocklight.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/common/shadow_volume.glsl"
//@include "/lib/common/water.glsl"
//@include "/lib/common/water_refract.glsl"
//@include "/lib/sky/atmosphere.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/fog.glsl"
//@include "/lib/sky/fog_styles.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/sky/sh.glsl"
//@include "/lib/sky/sky_color.glsl"

// 指数分布の強さ (大きいほど手前に集中)
const float VL_DISTRIBUTION = 3.0;
// 水中のマーチ範囲 (ブロック)。これより先は透過率がほぼ 0
const float VL_WATER_MAX_DIST = 48.0;
const float VL_MIN_TRANSMITTANCE = 0.005;
const float VL_WATER_COLUMN_DEFAULT = 4.0;
// 水中のマーチの歩数。光芒の揺れの筋は近くの 1〜2 ブロックの中で見分けるので、空気より 1.5 倍細かく刻む
#ifdef WATER_SHAFTS
    const int VL_WATER_SAMPLES = VL_SAMPLES + VL_SAMPLES / 2;
#else
    const int VL_WATER_SAMPLES = VL_SAMPLES;
#endif
// 水の粒子の位相関数: Henyey-Greenstein の非対称度と、等方散乱を混ぜる割合 (海の粒子は前方に強く尖る, Petzold の g は 0.9 前後)
const float WATER_PHASE_G = 0.75;
const float WATER_PHASE_ISO = 0.3;
// 水中のブロックライトの位相関数の向きを求めるのに見るライトビンの光源の数
const int WATER_PHASE_MAX_LIGHTS = 8;
// 水中のブロックライトの内散乱の倍率 (空気のフォグの FOG_BLOCKLIGHT_STRENGTH に掛ける)。水は空気の霧より散乱が多く、光源の周りがよく光る
const float WATER_BLOCKLIGHT_SCATTER = 4.0;
// 洞窟内でも霧が完全な黒にならない最低限の明るさ
const float VL_MIN_AMBIENT_SCALE = 0.25;
// ネザーは溶岩がどこにでもあり、一様な霧がその光で一面に光って地形を覆う。霧が照らされる量だけ弱める
#ifdef WORLD_NETHER
    const float VL_BLOCKLIGHT_SCALE = 0.35;
#else
    const float VL_BLOCKLIGHT_SCALE = 1.0;
#endif

/*
 * VL 用の太陽影 (rgb = 色付き透過率)。inside = 影マップの範囲内か
 * VL_COLORED_SHADOWS が無ければ不透明の 1 フェッチだけ
 */
vec3 vlShadowAt(vec3 playerPos, vec3 s, bool attenuateWater, float depth, out bool inside) {
#ifdef HAS_SUN_SHADOWS
    inside = all(greaterThan(s, vec3(0.0))) && all(lessThan(s, vec3(1.0)));
    if (!inside) return vec3(1.0);
    #ifdef VL_COLORED_SHADOWS
        float waterDepth;
        return sampleShadowVolumeScreen(playerPos, s, true, attenuateWater, depth, 0.0, waterDepth);
    #else
        return vec3(step(s.z, texture(shadowtex1, s.xy).r));
    #endif
#else
    inside = false;
    return vec3(1.0);
#endif
}

/*
 * 点から光源方向に水面までの水の厚さ (ブロック)。shadowtex0 (半透明込み) は水面の深度を持つので、
 * 点の影空間の深度との差を view 空間の距離へ戻す (水中の光芒の減衰に使う)
 */
float vlWaterColumn(vec3 s) {
#ifdef HAS_SUN_SHADOWS
    if (any(lessThan(s, vec3(0.0))) || any(greaterThan(s, vec3(1.0)))) return VL_WATER_COLUMN_DEFAULT;
    float surface = texture(shadowtex0, s.xy).r;
    float dScreen = max(s.z - surface, 0.0);
    return dScreen * 2.0 / (SHADOW_DEPTH_SCALE * abs(shadowProjection[2][2]));
#else
    return VL_WATER_COLUMN_DEFAULT;
#endif
}

// 指数分布の区間境界 (x = 0..1 -> 0..maxDist)
float vlStepDistance(float x, float maxDist) {
    return maxDist * (exp2(VL_DISTRIBUTION * x) - 1.0) / (exp2(VL_DISTRIBUTION) - 1.0);
}

#ifdef VL_FAR
// 遠方区間の画面空間の光芒: 光の方向へ進める点の数と最大の距離 (ブロック)、深度の比較の余裕 (距離に対する割合)
const int VL_FAR_SAMPLES = 10;
const float VL_FAR_MAX_DIST = 256.0;
const float VL_FAR_DEPTH_BIAS = 0.02;
// 太陽が画面から外れていく視線では判定を弱める (cos: 100 度で使わない、60 度より近いと全部使う)
const float VL_FAR_FADE_COS_OFF = -0.17;
const float VL_FAR_FADE_COS_ON = 0.5;
// 画面の外へ出た点は端の画素の深度を外へ延ばして判定し、端から離れるほど信用しない (この幅 (UV) で 1 -> 0)
const float VL_FAR_OFFSCREEN_RANGE = 0.25;

/*
 * 影マップの範囲より遠い区間の太陽の見え方を画面空間で近似する (Mitchell 2007 の考え方を遠方区間だけに使う)
 * 遠方区間の中ほどの点から光の方向へ進み、画面に写した点より手前に地形があれば影とする。山・木・建物のシルエットから長い光芒が伸び、
 * 高い太陽の下の地形の上の空気 (光の方向へ進むと地形より手前を通る) は影にならない
 * 点が画面から出ても「見える」とはせず、端の画素で続けて判定する (太陽が画面の外で、手前の山の陰になる時も光が貫通しない)
 * dir: 視線 (player 空間), nearDist/farDist: 遠方区間, dither: 進める距離の揺らし (時間方向の積みで平均される)
 * 戻り値: x = 遠方区間の点の見え方、y = 影マップの範囲内の点の見え方 (影マップの外にある遮蔽物だけで下げる。範囲内の遮蔽は影マップが正確)
 */
vec2 vlFarScreenVisibility(vec3 dir, float nearDist, float farDist, float dither) {
    if (farDist <= nearDist) return vec2(1.0);
    float weight = smoothstep(VL_FAR_FADE_COS_OFF, VL_FAR_FADE_COS_ON, dot(dir, getShadowLightDir()));
    if (weight <= 0.0) return vec2(1.0);
    vec3 lightView = normalize(shadowLightPosition);
    vec3 origin = (mat3(gbufferModelView) * dir) * mix(nearDist, farDist, 0.5);
    vec2 texelMargin = vec2(0.5) / viewSize();
    vec2 blocked = vec2(0.0);
    for (int i = 0; i < VL_FAR_SAMPLES; i++) {
        float s = VL_FAR_MAX_DIST * sqr((float(i) + dither) / float(VL_FAR_SAMPLES));
        vec3 q = origin + lightView * s;
        if (q.z >= -0.05) break;
        vec2 p = projectAndDivide(gbufferProjection, q).xy * 0.5 + 0.5;
        vec2 edge = clamp(p, texelMargin, vec2(1.0) - texelMargin);
        float confidence = 1.0 - smoothstep(0.0, VL_FAR_OFFSCREEN_RANGE, length(p - edge));
        if (confidence <= 0.0) break;
        float depth = texelFetch(depthtex0, ivec2(edge * viewSize()), 0).r;
        if (depth >= 1.0 || isHandDepth(depth)) continue;
        float blocker = linearizeDepth(depth);
        if (blocker < -q.z * (1.0 - VL_FAR_DEPTH_BIAS)) {
            blocked.x = max(blocked.x, confidence);
            if (blocker >= nearDist) blocked.y = max(blocked.y, confidence);
            if (blocked.y >= 1.0) break;
        }
    }
    return 1.0 - weight * FS_VL_FAR * blocked;
}
#endif

// 光芒の洞窟の上限が 1 になるスカイライト。面の太陽 (SUN_SKYLIGHT_GATE) より広く、霧は面より目立たない
const float VL_CAVE_GATE = 3.0 / 15.0;

// 目と視線の先の面のスカイライトの大きいほうで光芒の太陽を抑える。入口の外や縦穴の底の明るい面を見ている時は残す
// GI_RAY_SKY (スカイライトを使わない) では面の太陽と同じく使わない (sunSkylightGate)
float vlCaveGate(float surfaceSkyLm) {
#if defined CAVE_LEAK_PREVENTION && defined HAS_SKYLIGHT && !defined GI_RAY_SKY
    return smoothstep(0.0, VL_CAVE_GATE, max(float(eyeBrightnessSmooth.y) / 240.0, surfaceSkyLm));
#else
    return 1.0;
#endif
}

#if defined RAIN_BANDS && defined HAS_SKY
/*
 * もやのうち、今降っている雨で増えた分の割合 (lib/sky/fog.glsl の fogMediumEval の雨の倍率から)
 * 雨上がりに残る分 (rainWetness) と雪は濃淡で動かさない
 */
float rainHazeShare() {
    if (rainStrength <= 0.0) return 0.0;
#ifdef FOG_WEATHER
    float hazeRain = 1.0 + (FOG_HAZE_RAIN - 1.0) * optFogRainStrength;
#else
    float hazeRain = FOG_HAZE_RAIN;
#endif
    float rain = fogRainFactor();
    float lingering = min(rainWetness * 0.4, rain);
    return (1.0 - mix(1.0, hazeRain, lingering) / mix(1.0, hazeRain, rain)) * (1.0 - saturate(distantSnow));
}
#endif

/*
 * 空気中のフォグ (全ディメンション)。endDist: 地形 (空なら描画距離) までの距離
 * farVisibility: 影マップの範囲の外にある遮蔽物による太陽の見え方 (画面空間の光芒。無ければ 1)
 *   x = 範囲より遠い区間の点、y = 範囲内の点 (範囲内の点も、影マップに写らない遠い壁や山には遮られる)
 * aerial: 空中遠近を掛ける画素 (空以外)。空中遠近 (composite19) の内散乱は影を見ないので、視線上の影の分をここで引く
 * surfaceSkyLm: 影マップに穴があっても太陽が漏れないための上限と、洞窟から外を見ている視線の手がかり
 * 戻り値: rgb = 内散乱 (空中遠近の影の分を引いた後), a = 透過率 (灰色)
 */
vec4 marchAirFog(vec3 dir, float endDist, float dither, vec2 farVisibility, float surfaceSkyLm, bool aerial) {
    FogLighting fl = fogLightingSetup(dir);
    // 空の画素のフォグは変えず、地形までの視線は周囲の開け具合と出口の向こうの面で切り替える
    float outdoor = 1.0;
    float ambientOpen = 1.0 - getCaveFactor();
#if defined HAS_SKY
    if (aerial) {
        outdoor = fogPathOutdoor(dir, endDist, surfaceSkyLm, fogCameraOutdoor());
        ambientOpen = outdoor;
    }
#endif
    float caveGate = vlCaveGate(surfaceSkyLm);
#ifdef CAVE_LEAK_PREVENTION
    // 影マップの外では遮蔽が分からないので、目の位置の空の見え方と太陽の見え方で光芒を抑える
    float farSunVisibility = ambientOpen * farSunShade(dir) * farVisibility.x;
#else
    float farSunVisibility = farVisibility.x;
#endif

#if defined HAS_SKY
    FogMedium medium = fogMedium();
    float slabDepth = fogDropletSlabDepth(medium);
#elif defined WORLD_END
    float haze = END_FOG_EXTINCTION * END_FOG_DENSITY;
    float mist = 0.0;
#else
    float haze = netherFogExtinction();
    float mist = 0.0;
#endif

#ifdef HAS_SUN_SHADOWS
    float marchEnd = min(endDist, min(SHADOW_VL_RANGE, fogRenderDistance()));
#else
    float marchEnd = min(endDist, fogRenderDistance());
#endif
#if defined HAS_SKY
    float invD = fogScenicInvD();
    float caveDensity = fogCaveExtinction(outdoor);
#endif

    vec3 scattering = vec3(0.0);
    float transmittance = 1.0;
#if defined HAS_SKY
    // 空中遠近の光学的深さの重み (写像した距離) と、そのうち日陰の分
    float aerialWeight = 0.0;
    float aerialShaded = 0.0;
#endif
#if defined RAIN_BANDS && defined HAS_SKY
    float rainShare = rainHazeShare();
#endif
    float tPrev = 0.0;
    for (int i = 0; i < VL_SAMPLES; i++) {
        float tNext = vlStepDistance(float(i + 1) / float(VL_SAMPLES), marchEnd);
        float dt = tNext - tPrev;
        float t = tPrev + dt * dither;
        tPrev = tNext;
        vec3 p = dir * t;

#if defined HAS_SKY
        vec2 density = fogDensityAt(p, medium);
        // 景色の成分は写像した距離で積む
        density.x *= fogScenicStretch(t, invD);
    #ifdef RAIN_BANDS
        // 雨の増し分だけ、近くの雨と同じ濃淡で動かす (平均の濃さは変えない)
        if (rainShare > 0.0) density.x *= 1.0 + rainShare * (rainBandDensity(p + cameraPosition, dt) - 1.0);
    #endif
        density *= outdoor;
        float extinction = density.x + density.y + caveDensity;
#else
        // ネザー・エンドは一様な霞に、ゆっくり漂う濃淡だけを付ける
        vec3 wp = p + cameraPosition + vec3(frameTimeCounter * 0.4, frameTimeCounter * 0.15, 0.0);
        vec2 density = vec2(haze * (0.6 + 0.8 * valueNoise3d(wp * 0.03)), 0.0);
    #ifdef WORLD_NETHER
        density.x *= netherFogNearFade(t);
    #endif
        float extinction = density.x + density.y;
#endif
        if (extinction < 1e-7) continue;

        bool inside;
        // 空中のマーチは水面を含む depthtex0 で止まるので、水中の座標への歪みは要らない
        vec3 shadow = vlShadowAt(p, playerToShadowScreen(p), true, 0.0, inside);
#if defined FOG_CLOUD_SHADOWS && defined HAS_SKY
        shadow *= getCloudShadow(p);
#endif
        float sunVisibility = inside ? farVisibility.y * caveGate : farSunVisibility;
        float skyVisibility = inside ? max(ambientOpen, luminance(shadow)) : ambientOpen;

        float ambientVisibility = max(skyVisibility, VL_MIN_AMBIENT_SCALE * MIN_AMBIENT / max(luminance(fl.ambient), 1e-6 * PHYSICAL_MIN_AMBIENT));
#if defined HAS_SKY
        // もやは空の色から影の分を引き (fogHazeRadiance)、霧は太陽と空の光で照らす
        float sunShadow = luminance(shadow) * sunVisibility;
        float aerialStep = fogScenicStretch(t, invD) * dt;
        aerialWeight += aerialStep;
        aerialShaded += aerialStep * (1.0 - saturate(sunShadow));
        vec3 hazeLight = fogHazeRadiance(fl, sunShadow, ambientVisibility);
        // 霧の直射は霧の自己遮蔽で減らし (低い太陽の光は霧の上面だけを照らす)、霧の中で散らばる光を足す
        // 空の光も霧の上端までの深さで減る (濃い板の底は暗い)
        float skyScale = 1.0;
        vec3 sunScatter = density.y > 0.0 ? fogDropletSunLight(fl, medium, p.y + cameraPosition.y, slabDepth, skyScale) : fl.light * fl.phaseMist;
        vec3 mistLight = (sunScatter * shadow * (sunVisibility * FOG_VL_STRENGTH) + fl.ambient * (ambientVisibility * skyScale)) * FOG_ALBEDO;
        vec3 light = (density.x * hazeLight + density.y * mistLight + caveDensity * FOG_CAVE_RADIANCE) / extinction;
#else
        float phase = (density.x * fl.phaseHaze + density.y * fl.phaseMist) / extinction;
        vec3 light = fl.light * shadow * (phase * sunVisibility * optVlStrength);
        light += fl.ambient * ambientVisibility;
#endif
#ifdef FOG_BLOCKLIGHT
        light += sampleBlockLightVolume(p) * (FOG_BLOCKLIGHT_STRENGTH * VL_BLOCKLIGHT_SCALE * RCP_PI);
#endif

        float stepT = exp(-extinction * dt);
        scattering += transmittance * light * (1.0 - stepT);
        transmittance *= stepT;
        if (transmittance < VL_MIN_TRANSMITTANCE) break;
    }
    if (endDist > marchEnd && transmittance > VL_MIN_TRANSMITTANCE) {
        vec4 rest = fogAnalyticSegment(dir, marchEnd, endDist, fl, farSunVisibility, ambientOpen, outdoor);
        scattering += transmittance * rest.rgb;
        transmittance *= rest.a;
#if defined HAS_SKY
        float restWeight = fogScenicDistance(endDist, invD) - fogScenicDistance(marchEnd, invD);
        aerialWeight += restWeight;
        aerialShaded += restWeight * (1.0 - saturate(farSunVisibility));
#endif
    }
#if defined HAS_SKY
    /*
     * 空中遠近は地形の色を同じ方位の空の色へ溶かすだけで影を見ない。夕日の方位の空の色は太陽の暈で明るく、
     * 森や壁の陰を通る視線でも奥が地平線の橙に光った。もやと同じく、日陰の区間の割合だけ影の中の値まで下げる
     * composite19 は空中遠近の後にこの透過率を掛けるので、引く分にも透過率を掛ける
     */
    if (aerial && outdoor > 0.0 && aerialWeight > 0.0) {
        vec3 aerialT = fogAerialTransmittance(cameraPosition.y + dir.y * endDist, fogScenicDistance(endDist, invD), outdoor);
        vec3 shadedLoss = max(fl.air * outdoor - fogHazeRadiance(fl, 0.0, outdoor), 0.0);
        scattering -= transmittance * shadedLoss * (1.0 - aerialT) * (aerialShaded / aerialWeight);
    }
#endif
    return vec4(scattering, transmittance);
}

// 水の粒子の位相関数 (前方に尖る)。太陽とブロックライトで同じ形を使う
float waterPhase(float cosTheta) {
    return mix(phaseHG(cosTheta, WATER_PHASE_G), PHASE_ISOTROPIC, WATER_PHASE_ISO);
}

/*
 * 空の光の位相。水の中の空の光はスネルの窓 (半角 48.6 度) の中から下へ進むので、前方に尖った散乱で見上げると明るく、
 * 水平・見下ろしは暗い (澄んだ水の真上 : 水平 : 真下 の明るさの比は数十 : 1 : 1/数十, Jerlov)。窓の広がりで均した分、
 * HG の非対称度を窓の向きの平均の cos だけ下げる。等方 (旧: 全部の向きで同じ明るさ) では水平の背景が見上げと同じだけ明るく、
 * 一面の白っぽい青になった
 * cosUp: 視線の上向きの cos
 */
const float WATER_AMBIENT_PHASE_G = WATER_PHASE_G * 0.83;
/*
 * 太陽 (月) の光の位相は、直達の前方の山と、多重散乱で広がった分に分ける。広がった分は太陽のまわりではなく、空の光と同じく
 * 上から下へ進む光の分布 (見上げると明るい) になる。旧: 全部を太陽の向きの HG (g 0.75) + 等方 0.3 にしていて、太陽のまわり
 * 十数度が霧で白く飛び、水面の窓の縁と窓の中の空が見えなかった (Petzold の測定は 30 度で HG 0.75 + 等方の 1/7 ほど)
 * 前方の山は Petzold の 10〜30 度に近い HG 0.85。積分は旧と同じ 1 (直達 0.7 + 広がり 0.3)
 */
const float WATER_SUN_PHASE_G = 0.85;
float waterAmbientPhase(float cosUp) {
    return mix(phaseHG(cosUp, WATER_AMBIENT_PHASE_G), PHASE_ISOTROPIC, WATER_PHASE_ISO);
}

#ifdef WATER_SHAFTS
/*
 * 光芒の揺れ: 波の山 (凸) がレンズになって、その下の光を集める。水面の 1 点から屈折して入った光が経路 s で
 * 横にずれる量は s (1 - 1/n) grad h なので、広がりの比 (Jacobian) は 1 + s (1 - 1/n) lap h。帯の狭い 1 層では
 * lap h = -k^2 h (k は帯の中心の波数) なので、層の高さだけ (勾配の 3 点を取らずに) 1 回の読みで集光が求まる。
 * 集光は光の向きに沿って同じなので、体積の中では光の向きに伸びた筋 (光芒) になり、波と一緒に揺れて動く。
 * 視線が光の向きに近いほど筋の中を長く通り、見上げた時・太陽を背に見下ろした時に放射状の筋がはっきり出る
 * 水底の網目 (waterCaustics) と同じ 3 層 (波長 7.8 / 2.7 / 0.93 ブロック)。風の弱い湖・川の波は 1 m 前後の層にしか無く、
 * 粗い 2 層だけでは光芒が出なかった。深いほど波の重なりでぼけて弱まる
 * entry: 光が水面に入った点 (ワールドの xz), path: そこから点までの水の中の経路
 */
const int WATER_SHAFT_FIRST = 1;
const int WATER_SHAFT_LAST = 4;
const float WATER_SHAFT_LENS = 1.0 - 1.0 / WATER_IOR;
const float WATER_SHAFT_JMIN = 0.25;          // 焦点の明るさの上限 (1 / Jacobian の下限)
const float WATER_SHAFT_FADE = 0.06;          // 深さでぼけて弱まる速さ (1/ブロック)

/*
 * 1 / |J| の平均 (J - 1 の標準偏差 sigma ごと、0 から 6 まで 0.5 刻み)。光を集めた所の明るさの分だけ平均が 1 を超え、
 * そのままでは光芒のある水が全体に最大 1.5 倍明るくなる。集光は光を寄せるだけなので平均で割って光の量を保つ
 * (波テクスチャの 3 層の高さの分布で数えた値。湖と海で 1% 以内で同じ)
 */
const float WATER_SHAFT_MEAN[13] = float[](1.0, 1.34, 1.47, 1.32, 1.16, 1.03, 0.92, 0.835, 0.765, 0.707, 0.658, 0.615, 0.579);

float waterShaftMean(float sigma) {
    float x = sigma * 2.0;
    if (x >= 12.0) return WATER_SHAFT_MEAN[12] * 12.0 / x;
    int i = int(x);
    return mix(WATER_SHAFT_MEAN[i], WATER_SHAFT_MEAN[i + 1], x - float(i));
}

/*
 * 1 歩の間に入射点が水面を進む長さ segLen で、層ごとの模様を弱める。VL の 1 歩 (1〜12 ブロック) の中の 1 点だけで模様を引くと、
 * 筋を横切る視線で 1 歩が何本もの筋をまたぎ、時間の積みで均しきれない斑のちらつきになる。不規則な筋を長さ L で均した揺れは
 * 1 / sqrt(k L) の割合でしか減らないので、その割合 1 / sqrt(1 + k L / 4) を層の lap に掛ける (正弦波の包絡 1 / (1 + (k L / 2)^2) では
 * 太陽の方の数度の外の筋が全部消えた)。光の向きに近い視線は入射点がほとんど動かず、細い筋のまま残る。平均の割り算も同じ重みで均した標準偏差で引く
 * shaftAmp: 層ごとの lap h の標準偏差 (海の状態で決まる)
 */
float waterShaftFocus(WaterSea sea, vec3 shaftAmp, vec2 entry, float path, float segLen) {
    float t = frameTimeCounter;
    float lap = 0.0;
    float var = 0.0;
    for (int i = WATER_SHAFT_FIRST; i < WATER_SHAFT_LAST; i++) {
        float k = TAU * WATER_BAND_CENTER / waterLayerTile(i);
        float w = inversesqrt(1.0 + k * segLen * 0.25);
        lap -= w * k * k * waterLayer(entry, i, sea.amp[i], t).x;
        var += sqr(w * shaftAmp[i - WATER_SHAFT_FIRST]);
    }
    float lens = path * WATER_SHAFT_LENS;
    float J = 1.0 + lens * lap;
    // 焦点より深い所では光が交差して J が負になり、また広がる
    float focus = 1.0 / (max(abs(J), WATER_SHAFT_JMIN) * waterShaftMean(lens * sqrt(var)));
    return mix(1.0, focus, exp(-path * WATER_SHAFT_FADE) * (WATER_SHAFTS_STRENGTH / 100.0));
}

vec3 waterShaftAmp(WaterSea sea) {
    vec3 a = vec3(0.0);
    for (int i = WATER_SHAFT_FIRST; i < WATER_SHAFT_LAST; i++) {
        float tile = waterLayerTile(i);
        float k = TAU * WATER_BAND_CENTER / tile;
        a[i - WATER_SHAFT_FIRST] = k * k * sea.amp[i] * tile * WATER_TEX_HEIGHT_SIGMA;
    }
    return a;
}
#endif

#ifdef FOG_BLOCKLIGHT
/*
 * 水中のブロックライトの前方散乱の重み (等方散乱を 1 とした倍率)
 * floodfill の照度は遮蔽込みだが向きを持たないので、散乱点のライトビンの光源の向きから位相関数を照度で重み付け平均する
 * 視線の先にある光源ほど、カメラとの間の水が強く光る (水中の光源の周りのにじみ)
 * voxelPos: 散乱点 (voxel 空間), dir: 視線 (カメラ -> 散乱点)
 */
float waterBlockLightPhaseWeight(vec3 voxelPos, vec3 dir) {
    if (!isInVoxelVolume(voxelPos)) return 1.0;
    int bin = lightBinIndex(ivec3(voxelPos));
    uint n = min(lightBinCount(bin), uint(WATER_PHASE_MAX_LIGHTS));
    float sumE = 0.0;
    float sumP = 0.0;
    for (uint k = 0u; k < n; k++) {
        LightInstance L = globalLights.lights[lightBinEntry(bin, k)];
        vec3 toL = L.posRadius.xyz - voxelPos;
        float d = length(toL);
        if (d >= L.posRadius.w) continue;
        float e = luminance(L.colorSize.rgb) * lightFalloff(d, L.posRadius.w) * lightEmissionGate(L, voxelPos);
        // 光は光源 -> 散乱点へ進み、カメラ (-dir) へ曲がる。その角の cos は dot(toL, dir) / d
        sumP += e * waterPhase(dot(toL, dir) / max(d, 1e-3));
        sumE += e;
    }
    return sumE > 0.0 ? sumP / (sumE * PHASE_ISOTROPIC) : 1.0;
}
#endif

/*
 * 水中 (カメラが水の中): 水面からの光の減衰込みの光芒。透過率は composite19 が距離から解析的に掛けるので内散乱だけ返す
 * ステップは空気と同じ指数分布 (近くを細かく)。等間隔では 1 歩が 3-6 ブロックになり、近くの光源の周りの光り方が粗かった
 */
vec3 marchWaterFog(vec3 dir, float endDist, float dither) {
    LightSample celestial = getCelestialLight();
    vec3 phaseDir = celestial.direction;
#ifdef WATER_LIGHT_REFRACTION_SUN
    // 水の中の太陽 (月) は水面で屈折した向きから来る (水面の窓に見える太陽の位置と光の暈の中心を合わせる)
    phaseDir = waterRefractLightDir(celestial.direction);
#endif
#ifdef WATER_SHADOW_WARP
    vec3 warpLight = waterShadowLightDir();
    vec2 warpSlope = waterWarpSlope(warpLight);
#endif
    float phase = (1.0 - WATER_PHASE_ISO) * phaseHG(dot(dir, phaseDir), WATER_SUN_PHASE_G);
    float sunDiffuse = WATER_PHASE_ISO * waterAmbientPhase(dir.y);
    // 空の光の等方の 2 倍 (0.5 / pi) を、窓から下へ進む光の位相に置き換える (積分は同じ 2 倍のまま)
    vec3 skyLight = shEvalIrradiance(vec3(0.0, 1.0, 0.0)) * (2.0 * waterAmbientPhase(dir.y));
    vec3 extinction = waterExtinction();
    vec3 lightExt = waterLightExtinction();
    vec3 scatter = waterScattering();
    float lightY = max(celestial.direction.y, 0.1);
#ifdef WATER_LIGHT_REFRACTION_SUN
    float refractedY = phaseDir.y;
    lightY = max(celestial.direction.y, 0.0);
#endif
#ifdef WATER_SHAFTS
    WaterSea sea = waterSeaState(1.0);
    vec3 shaftAmp = waterShaftAmp(sea);
    // 光が水面に入った点は視線に沿って直線で動く (水の中で光源へ戻る向きの xz / y)
    vec2 entryStep = phaseDir.xz / max(phaseDir.y, 0.05);
    // 入射点が視線の 1 ブロックあたりに水面を進む長さ
    float entryRate = length(dir.xz - entryStep * dir.y);
#endif

    float marchEnd = min(endDist, VL_WATER_MAX_DIST);
    vec3 result = vec3(0.0);
    vec3 transmittance = vec3(1.0);
    float tPrev = 0.0;
    for (int i = 0; i < VL_WATER_SAMPLES; i++) {
        float tNext = vlStepDistance(float(i + 1) / float(VL_WATER_SAMPLES), marchEnd);
        float dt = tNext - tPrev;
        float t = tPrev + dt * dither;
        tPrev = tNext;
        vec3 p = dir * t;
        bool inside;
        vec3 warped = p;
        float h = 0.0;
#ifdef WATER_SHADOW_WARP
        WaterColumn c = readWaterColumn(p, p.xz);
        h = waterColumnDepth(c, p.y);
        if (h > 0.0) warped = waterShadowColumnPoint(p, c, warpSlope, h, warpLight);
#endif
        vec3 shadowPos = playerToShadowScreen(warped);
#ifdef WATER_LIGHT_REFRACTION_SUN
        // 水中のマーチではこの直後に経路の吸収を掛けるので、色付き影には水の吸収を重ねない
        vec3 shadow = vlShadowAt(p, shadowPos, false, h, inside);
        float vertical = h > 0.0 ? h : vlWaterColumn(shadowPos) * lightY;
        float sunPath = vertical / refractedY;
        vec3 lightT = exp(-lightExt * sunPath);
        vec3 ambientT = exp(-lightExt * vertical);
#else
        float column = vlWaterColumn(shadowPos);
        float vertical = column * lightY;
        float sunPath = column;
        vec3 shadow = vlShadowAt(p, shadowPos, true, h, inside);
        vec3 lightT = exp(-lightExt * column);
        // 空の光は水面からの深さ (光源方向の水の厚さ x 光源の高さ) だけ減衰する
        vec3 ambientT = exp(-lightExt * vertical);
#endif
#ifdef WATER_SHAFTS
        // 波の集光は直達の山だけに掛ける (広がった光は筋を持たない)
        float focus = waterShaftFocus(sea, shaftAmp, p.xz + cameraPosition.xz + entryStep * vertical, sunPath, entryRate * dt);
#else
        float focus = 1.0;
#endif
        vec3 light = celestial.irradiance * shadow * lightT * (phase * focus + sunDiffuse) * optVlStrength + skyLight * ambientT;
#ifdef FOG_BLOCKLIGHT
        vec3 blockE = sampleBlockLightVolume(p);
        if (maxOf(blockE) > 1e-5 * PHYSICAL_BLOCKLIGHT) {
            light += blockE * (FOG_BLOCKLIGHT_STRENGTH * WATER_BLOCKLIGHT_SCATTER * RCP_PI)
                * waterBlockLightPhaseWeight(playerToVoxel(p), dir);
        }
#endif
        vec3 stepT = exp(-extinction * dt);
        result += transmittance * light * scatter * (1.0 - stepT) / extinction;
        transmittance *= stepT;
    }
    return result;
}

#endif
