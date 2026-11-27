/*
 * 太陽・月の影 (surface モジュール)
 * 影マップの空間は lib/common/shadow_space.glsl (書き込み側と共通)
 *
 * バイアスは 3 層
 *   1. 法線オフセット: 受け点を幾何法線方向にずらす (量は歪み込みのテクセルサイズ x 傾き)
 *   2. 受け面の傾きに沿った深度 (receiver plane depth bias): PCF の各サンプル位置で受け面の深度を外挿して比較
 *   3. 歪み整合: 1, 2 の基準量を shadowTexelWorldSize (歪みで引き伸ばされた実テクセルサイズ) で決める
 * フィルタ
 *   SHADOW_FILTER 0 = 1 タップ (双線形比較), 1 = 固定半径 PCF, 2 = PCSS (ブロッカー探索と PCF を分離した 2 段)
 *   サンプル位置は歪み前のクリップ座標 (= ワールド単位) で円盤に並べ、1 つずつ歪ませる。歪みで半影の幅が場所により変わらない
 *   テクセルの粗い遠い画素は探索をやめ、少ない点の PCF にする (SHADOW_LOD_TEXEL)
 * 色付き影: shadowtex0 (半透明込み) と shadowtex1 (不透明のみ) の差分に shadowcolor0 の透過色を掛ける
 *   水 (shadowcolor1.a = 1) は透過色の代わりに水深による吸収 + コースティクス
 */
#ifndef SURFACE_SUN_SHADOW_GLSL
#define SURFACE_SUN_SHADOW_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/shadow_volume.glsl"
//@include "/lib/common/water_refract.glsl"

const float SHADOW_NORMAL_OFFSET_MIN = 0.6;   // 法線オフセット (テクセル)。正面向きの面
const float SHADOW_NORMAL_OFFSET_SLOPE = 1.4; // 法線オフセット (テクセル)。傾いた面での追加分
const float SHADOW_CONSTANT_BIAS = 0.75;      // 深度の量子化分 (テクセル)
const float SHADOW_MAX_DEPTH_SLOPE = 6.0;     // 受け面深度の外挿の上限 (かすめ角で影が消えないように)
// 太陽の見かけの半径 (ラジアン)。実物 (0.0047) より少し大きくして遠くのブロッカーの半影を見やすくする
const float SHADOW_SUN_ANGULAR_RADIUS = 0.0065;
const float SHADOW_MAX_BLOCKER_DISTANCE = 24.0; // ブロッカー探索で想定する最大距離 (ブロック)
const float SHADOW_PCF_RADIUS_TEXELS = 1.5;    // SHADOW_FILTER=1 の半径
const float SHADOW_SSS_FILTER_RADIUS = 0.12;   // SSS が 1 の面で足すフィルタ半径 (ブロック)。影の中で光がにじむ
const float SHADOW_SSS_SEARCH_RADIUS = 0.35;   // SSS の厚みを測る探索半径 (ブロック)
const float SHADOW_EDGE_FADE = 0.1;            // 影の範囲の外周 10% でフォールバックへ溶かす

#if SHADOW_SAMPLES >= 16
    const int SHADOW_BLOCKER_SAMPLES = SHADOW_SAMPLES / 2;
#else
    const int SHADOW_BLOCKER_SAMPLES = 6;
#endif
#ifdef SHADOW_LOD
/*
 * 遠い画素の読みの LOD (SHADOW_LOD): テクセルが SHADOW_LOD_TEXEL (ブロック) を越える所は半影がテクセルの大きさで決まり、PCSS の探索で変わらない。
 * 探索をやめて固定の半径 (SHADOW_PCF_RADIUS_TEXELS) の PCF を少ない点で読む
 * 境目は越えたかを画素ごとのディザで SHADOW_LOD_BAND 倍の幅に散らし、TAA でならす (点の数を連続に変えると半影の形が跳ぶ)
 */
const float SHADOW_LOD_DITHER_SCALE = 5.0; // 円盤の回転と同じディザを使うので、回転と選び方がそろわないように散らす
const int SHADOW_LOD_SAMPLES = max(SHADOW_SAMPLES / SHADOW_LOD_SAMPLE_DIV, 4);
#endif

/*
 * 水底の網目を詳しく描くか (waterCaustics の detailed)。詳しい版は太陽の影の中に水面の 4 点と 5 つの屈折率を展開するので、
 * 画面の不透明面を描くプログラム (deferred30) だけが WATER_CAUSTICS_DETAILED で選ぶ。反射の当たり・水面の照り返しの影まで
 * 詳しい版にすると composite と composite1 が NVIDIA の最適化の打ち切りを越えた
 */
#ifdef WATER_CAUSTICS_DETAILED
const bool SUN_SHADOW_CAUSTICS_DETAILED = true;
#else
const bool SUN_SHADOW_CAUSTICS_DETAILED = false;
#endif

struct SunShadow {
    vec3 visibility; // 直接光の色付き透過率
    float thickness; // 受け点から光源側の最寄りの不透明物までの距離 (ブロック, SSS 用。遮蔽なしなら 0)
    float fade;      // 1 = 影マップの範囲内。0 に近いほど呼び出し側のフォールバックを使う
#ifdef WATER_LIGHT_REFRACTION_SUN
    float waterDepth;
#endif
};

vec2 shadowClipPerBlock() { return vec2(shadowProjection[0][0], shadowProjection[1][1]); }

vec2 shadowClipToUv(vec2 clipXY) { return clipXY / shadowDistortScale(clipXY) * 0.5 + 0.5; }
float shadowClipToDepth(float clipZ) { return clipZ * SHADOW_DEPTH_SCALE * 0.5 + 0.5; }

// 4 テクセルを比較して双線形に補間する (ハードウェア比較フィルタの代わり)
float shadowCompareBilinear(sampler2D tex, vec2 uv, float z) {
    const float res = float(shadowMapResolution);
    vec2 px = uv * res - 0.5;
    vec2 f = fract(px);
    vec4 d = textureGather(tex, (floor(px) + 1.0) / res, 0);
    vec4 v = step(vec4(z), d);
    return mix(mix(v.w, v.z, f.x), mix(v.x, v.y, f.x), f.y);
}

/*
 * 面の太陽影 (詳細版)。sss: 表面下散乱の強さ (厚みの探索とフィルタ半径に使う)
 */
SunShadow evalSunShadow(vec3 playerPos, vec3 geoNormal, float sss, float dither) {
    SunShadow r;
    r.visibility = vec3(1.0);
    r.thickness = 0.0;
    r.fade = 0.0;
#ifdef WATER_LIGHT_REFRACTION_SUN
    r.waterDepth = 0.0;
#endif
#ifdef HAS_SUN_SHADOWS
    vec3 L = getShadowLightDir();
    float NoL = dot(geoNormal, L);
    float columnDepth = 0.0;
#ifdef WATER_SHADOW_WARP
    WaterColumn column = readWaterColumn(playerPos, playerPos.xz + geoNormal.xz * WATER_WARP_COLUMN_PUSH);
    columnDepth = waterColumnDepth(column, playerPos.y);
    r.waterDepth = columnDepth;
    if (columnDepth > 0.0) NoL = dot(geoNormal, waterRefractLightDir(L));
#endif
    // 裏を向いた面は SSS が無ければ光らないので探索しない
    if (NoL <= 0.0 && sss <= 0.0
#if defined WATER_LIGHT_REFRACTION_SUN && !defined WATER_SHADOW_WARP
        && dot(geoNormal, waterRefractLightDir(L)) <= 0.0
#endif
    ) {
        r.visibility = vec3(0.0);
        r.fade = 1.0;
        return r;
    }

    float dist = length(playerPos.xz);
    r.fade = saturate((1.0 - dist / shadowDistance) / SHADOW_EDGE_FADE);
    if (r.fade <= 0.0) return r;

    vec3 warped = playerPos;
    vec3 biasNormal = geoNormal;
#ifdef WATER_SHADOW_WARP
    vec2 slope = vec2(0.0);
    if (columnDepth > 0.0) {
        vec3 warpLight = waterShadowLightDir();
        slope = waterShadowWaveSlope(playerPos, waterWarpSlope(warpLight), columnDepth, warpLight, column.sky);
        warped = waterShadowWarp(playerPos, slope, columnDepth * column.weight);
        biasNormal = waterShadowWarpNormal(geoNormal, slope * column.weight, columnDepth * column.weight);
    }
#endif
    vec3 clip0 = playerToShadowClip(warped);
    float texelWorld = shadowTexelWorldSize(clip0.xy);
    float absNoL = max(abs(NoL), 0.02);
    float sinT = sqrt(saturate(1.0 - absNoL * absNoL));

    // 1. 法線オフセット (裏向きの面は光源側へ押すと自分の厚みを測れないので外向きのまま)
    vec3 biased = playerPos + geoNormal * texelWorld * (SHADOW_NORMAL_OFFSET_MIN + SHADOW_NORMAL_OFFSET_SLOPE * sinT);
#ifdef WATER_SHADOW_WARP
    if (columnDepth > 0.0) biased = waterShadowWarp(biased, slope, waterColumnDepth(column, biased.y) * column.weight);
#endif
    vec3 clip = playerToShadowClip(biased);
    vec2 clipPerBlock = shadowClipPerBlock();
    float depthPerBlock = shadowDepthPerBlock();

    // 2. 受け面の深度勾配 (影ビュー空間で面内の移動 1 ブロックあたりの深度変化)
    vec3 nS = mat3(shadowModelView) * biasNormal;
    vec2 dzdxy = -nS.xy / max(abs(nS.z), 1e-3) * sign(nS.z);
    dzdxy = clamp(dzdxy, -SHADOW_MAX_DEPTH_SLOPE, SHADOW_MAX_DEPTH_SLOPE);
    // 深度は影ビューの -z 方向に増えるので符号を反転して深度単位へ
    vec2 depthGrad = -dzdxy * depthPerBlock;
    float z0 = shadowClipToDepth(clip.z) - SHADOW_CONSTANT_BIAS * texelWorld * depthPerBlock * min(sinT / absNoL, SHADOW_MAX_DEPTH_SLOPE);

    vec2 uv0 = shadowClipToUv(clip.xy);
    if (any(lessThan(uv0, vec2(0.0))) || any(greaterThan(uv0, vec2(1.0)))) {
        r.fade = 0.0;
        return r;
    }

    float phi = dither * TAU;

#if SHADOW_FILTER == 0
    float vo = shadowCompareBilinear(shadowtex1, uv0, z0);
    float va = vo;
    #ifdef SHADOW_COLORED
        va = shadowCompareBilinear(shadowtex0, uv0, z0);
    #endif
    if (sss > 0.0) {
        float d = texture(shadowtex1, uv0).r;
        r.thickness = max(z0 - d, 0.0) / depthPerBlock;
    }
#else
#ifdef SHADOW_LOD
    // SSS の面は厚みに探索が要るので LOD にしない
    bool lod = sss <= 0.0 && texelWorld > SHADOW_LOD_TEXEL * (1.0 + SHADOW_LOD_BAND * fract(dither * SHADOW_LOD_DITHER_SCALE));
    // 回数は実行時の値にする (2 通りの回数で展開すると本文が大きくなり、最適化の打ち切りに近づく)
    int samples = lod ? SHADOW_LOD_SAMPLES : SHADOW_SAMPLES;
#elif SHADOW_FILTER == 2 && defined WATER_LIGHT_REFRACTION_SUN
    const bool lod = false;
    int samples = SHADOW_SAMPLES;
#else
    const bool lod = false;
    const int samples = SHADOW_SAMPLES;
#endif

    // 段 1: ブロッカー探索 (PCSS の半影幅と SSS の厚み)
    float searchRadius = SHADOW_MAX_BLOCKER_DISTANCE * SHADOW_SUN_ANGULAR_RADIUS * SHADOW_SOFTNESS + 2.0 * texelWorld;
    searchRadius = max(searchRadius, sss * SHADOW_SSS_SEARCH_RADIUS);
    float blockerSum = 0.0;
    float blockerCount = 0.0;
    #if SHADOW_FILTER == 2
        bool needSearch = !lod;
    #else
        bool needSearch = sss > 0.0;
    #endif
    if (needSearch) {
        for (int i = 0; i < SHADOW_BLOCKER_SAMPLES; i++) {
            vec2 off = vogelDisk(i, SHADOW_BLOCKER_SAMPLES, phi + 1.7) * searchRadius;
            vec2 uv = shadowClipToUv(clip.xy + off * clipPerBlock);
            float zr = z0 + dot(depthGrad, off);
            float d = texture(shadowtex1, uv).r;
            if (d < zr) {
                blockerSum += zr - d;
                blockerCount += 1.0;
            }
        }
    }
    float blockerDistance = blockerCount > 0.0 ? blockerSum / blockerCount / depthPerBlock : 0.0;
    r.thickness = blockerDistance;

    #if SHADOW_FILTER == 2 && !defined WATER_LIGHT_REFRACTION_SUN
        // ブロッカーが 1 つも無ければ不透明の影は無い。半透明の色だけ 1 タップで見る
        if (blockerCount <= 0.0 && sss <= 0.0 && !lod) {
            #ifdef SHADOW_COLORED
                float va0 = shadowCompareBilinear(shadowtex0, uv0, z0);
                float waterDepth;
                if (va0 < 0.999) r.visibility = mix(shadowTranslucentTint(uv0, z0, playerPos, true, true, 0.0, SUN_SHADOW_CAUSTICS_DETAILED, waterDepth), vec3(1.0), va0);
            #endif
            r.visibility *= step(0.0, NoL);
            return r;
        }
        float radius = lod ? SHADOW_PCF_RADIUS_TEXELS * texelWorld : blockerDistance * SHADOW_SUN_ANGULAR_RADIUS * SHADOW_SOFTNESS + texelWorld;
    #elif SHADOW_FILTER == 2
        float radius = lod ? SHADOW_PCF_RADIUS_TEXELS * texelWorld : blockerDistance * SHADOW_SUN_ANGULAR_RADIUS * SHADOW_SOFTNESS + texelWorld;
    #else
        float radius = SHADOW_PCF_RADIUS_TEXELS * texelWorld;
    #endif
    radius += sss * SHADOW_SSS_FILTER_RADIUS;

    // 段 2: 可変半径 PCF
    float vo = 0.0;
    float va = 0.0;
#if SHADOW_FILTER == 2 && defined WATER_LIGHT_REFRACTION_SUN
    // 水の模様の計算を PCSS の早期終了と通常の経路に重複して展開しない
    if (blockerCount <= 0.0 && sss <= 0.0 && !lod) {
        vo = 1.0;
    #ifdef SHADOW_COLORED
        va = shadowCompareBilinear(shadowtex0, uv0, z0);
    #else
        va = 1.0;
    #endif
        samples = 0;
    }
#endif
    for (int i = 0; i < samples; i++) {
        vec2 off = vogelDisk(i, samples, phi) * radius;
        vec2 uv = shadowClipToUv(clip.xy + off * clipPerBlock);
        float zr = z0 + dot(depthGrad, off);
        float o = shadowCompareBilinear(shadowtex1, uv, zr);
        vo += o;
        #ifdef SHADOW_COLORED
            va += o > 0.0 ? shadowCompareBilinear(shadowtex0, uv, zr) : 0.0;
        #else
            va += o;
        #endif
    }
    vo /= float(max(samples, 1));
    va /= float(max(samples, 1));
#endif

    // 不透明で遮られず半透明で遮られた割合に透過色を掛ける (透過色は中心 1 点で代表させる)
    vec3 tint = vec3(1.0);
    float waterDepth = 0.0;
    if (vo - va > 0.001) tint = shadowTranslucentTint(uv0, z0, playerPos, true, true, columnDepth, SUN_SHADOW_CAUSTICS_DETAILED, waterDepth);
#ifdef WATER_LIGHT_REFRACTION_SUN
    r.waterDepth = max(columnDepth, waterDepth);
    if (columnDepth <= 0.0 && waterDepth > 0.0) NoL = dot(geoNormal, waterRefractLightDir(L));
#endif
    r.visibility = vec3(va) + max(vo - va, 0.0) * tint;
    if (NoL <= 0.0) r.visibility = vec3(0.0);
#endif
    return r;
}

/*
 * 面の太陽影 (色付き透過率)。範囲外は 1 (呼び出し側が雲影等を掛ける)
 */
vec3 getSunShadow(vec3 playerPos, vec3 geoNormal, float dither) {
    SunShadow s = evalSunShadow(playerPos, geoNormal, 0.0, dither);
    return mix(vec3(1.0), s.visibility, s.fade);
}

/*
 * スクリーンスペースの接触影 (Bend Studio / Days Gone 方式の短距離マーチ)
 * 影マップのテクセルより細かい接地影 (草の根元・柵・エンティティの足元) を深度バッファで補う
 * viewPos: 着色点 (view 空間), geoNormalView: 幾何法線 (view 空間), lightView: 光源方向 (view 空間)
 */
const int SUN_CONTACT_STEPS = 12;
const float SUN_CONTACT_LENGTH = 0.35;      // 近距離のマーチ長 (ブロック)
const float SUN_CONTACT_LENGTH_SCALE = 0.012; // 距離に比例して伸ばす (遠景の小物の影を拾う)
const float SUN_CONTACT_THICKNESS = 0.15;   // 遮蔽物として扱う厚み (ブロック)
const float SUN_CONTACT_OFFSET = 0.01;      // 始点の押し出し (ブロック)。画素の大きさ / NoV を足す
const float SUN_CONTACT_THICKNESS_DIST = 0.01; // 厚みの距離に比例する分
const float SUN_CONTACT_BIAS = 0.01;        // 自分の面に当たらないための深度の余裕。距離に比例した分を足す
const float SUN_CONTACT_BIAS_DIST = 0.002;
const float SUN_CONTACT_MIN_NOV = 0.1;      // 押し出しの 1/NoV の上限 (真横から見た面で押し出しすぎない)

float sunContactShadow(vec3 viewPos, vec3 geoNormalView, vec3 lightView, float dither) {
    float dist = -viewPos.z;
    float len = SUN_CONTACT_LENGTH + dist * SUN_CONTACT_LENGTH_SCALE;
    vec3 stepVec = lightView * (len / float(SUN_CONTACT_STEPS));
    /*
     * 始点を幾何法線の方向へ 1 画素の奥行きぶん浮かせる。かすめ角の面では 1 画素の中で深度が大きく変わり、
     * 面から少し上がっただけのレイが隣の画素の自分の面より奥と判定されて、遠くの雪・氷の床の日向が
     * 一面に影になっていた (段差の縁だけ判定を逃れて明るく残り、ブロックごとのマス目に見えた)
     */
    float pixelSize = dist * 2.0 / (gbufferProjection[1][1] * viewSize().y);
    float NoV = max(dot(geoNormalView, -viewPos / max(dist, 1e-4)), SUN_CONTACT_MIN_NOV);
    vec3 p = viewPos + geoNormalView * (SUN_CONTACT_OFFSET + pixelSize / NoV) + stepVec * dither;
    float thickness = SUN_CONTACT_THICKNESS + dist * SUN_CONTACT_THICKNESS_DIST;
    for (int i = 0; i < SUN_CONTACT_STEPS; i++) {
        p += stepVec;
        if (p.z > -near) break;
        vec3 s = viewToScreen(p);
        if (any(lessThan(s.xy, vec2(0.0))) || any(greaterThan(s.xy, vec2(1.0)))) break;
        float d = texture(depthtex1, s.xy).r;
        if (isHandDepth(d)) continue;
        float delta = -p.z - linearizeDepth(d);
        // 自分の面に当たらないよう、深度の精度分の余裕を取る
        if (delta > SUN_CONTACT_BIAS_DIST * dist + SUN_CONTACT_BIAS && delta < thickness) return 0.0;
    }
    return 1.0;
}

#endif
