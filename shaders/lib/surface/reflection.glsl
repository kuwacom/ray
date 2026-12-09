/*
 * 反射の共有部 (surface モジュール: composite.csh が書き、composite2 が読む)
 *
 * reflectionImg のレイアウト: 画面の半分の解像度 (lowSize = 画面 / 2) を 2 面持ち、フレームの偶奇で書く面を入れ替える
 *   偶数フレーム: 左の面 [0, lowSize), 奇数フレーム: 右の面 [lowSize.x, 2 lowSize.x)
 *   もう片方の面が前フレームの結果 (ラフ反射の時間蓄積に使う)。同じイメージの別の領域なので読み書きが衝突しない
 *   rgb = 反射の放射輝度 (フレネル前), a = 反射した面のカメラからの距離 (0 = 無効)。距離はアップサンプルと再投影の判定に使う
 * 低解像度の 1 テクセルはフル解像度の (2L + lowResOffset(frameCounter)) を表す (GI と同じジッター)
 * 下の半分 (y が [lowSize.y, 2 lowSize.y) の左) は、そのフレームの面を空間でぼかした結果。composite_a が書き、合成が読む
 */
#ifndef SURFACE_REFLECTION_GLSL
#define SURFACE_REFLECTION_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/front_depth.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/joint_bilateral.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/surface/gi.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/surface/screen_trace.glsl"
//@include "/lib/common/pre_exposure.glsl"

// これより粗い面は SSR を飛ばさず空のフォールバックだけ (ほぼ拡散なので見た目が変わらない)
const float SSR_MAX_ROUGHNESS = 0.75;

bool isReflectiveTranslucent(int mat) {
    return mat == MAT_WATER || mat == MAT_GLASS || mat == MAT_STAINED_GLASS || mat == MAT_ICE
        || mat == MAT_SLIME_HONEY || mat == MAT_TRANSLUCENT;
}

// 半透明の知覚的ラフネス (半透明は labPBR を読まないので材質ごとの固定値)
float translucentRoughness(int mat, int flags) {
    if (mat == MAT_WATER) return 0.0;
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    const float frostedRoughness = 0.25;
    const float gelRoughness = 0.05;
    if ((flags & TRANSLUCENT_FROSTED) != 0) return frostedRoughness;
    if (mat == MAT_SLIME_HONEY) return gelRoughness;
#endif
    // 氷は PBR の質感を残して鏡にしない (0.02 の鏡面では氷の質感が失われた)
    if (mat == MAT_ICE) return 0.1;
    if (mat == MAT_SLIME_HONEY) return 0.35;
    if (mat == MAT_TRANSLUCENT) return 0.15;
#if TRANSLUCENT_BLOCK_MATERIAL == 1
    if (mat == MAT_GLASS || mat == MAT_STAINED_GLASS) return 0.0;
#endif
    return 0.03;
}

struct ReflectSurface {
    bool valid;
    bool translucent;
    int materialId;
    vec3 viewPos;
    vec3 normal;              // player 空間
    vec3 geoNormal;           // 幾何法線 (player 空間)。半透明は normal と同じ
    float perceptualRoughness;
    float skyLm;
    float depth;              // スクリーン深度 (再投影用)
};

ReflectSurface getReflectSurface(ivec2 texel) {
    ReflectSurface s;
    s.valid = false;
    s.translucent = false;
    s.materialId = MAT_NONE;
    s.viewPos = vec3(0.0);
    s.normal = vec3(0.0, 1.0, 0.0);
    s.geoNormal = s.normal;
    s.perceptualRoughness = 1.0;
    s.skyLm = 0.0;
    s.depth = 1.0;

    vec2 uv = (vec2(texel) + 0.5) / viewSize();
    float d0 = texelFetch(depthtex0, texel, 0).r;
    float d1 = texelFetch(depthtex1, texel, 0).r;
    vec3 nT;
    vec2 lmT;
    int matT;
    vec4 dataT = texelFetch(colortex5, texel, 0);
    decodeTranslucentData(dataT, nT, lmT, matT);

    if (d0 < d1 && !isFrontHandDepth(d0, matT) && (isReflectiveTranslucent(matT) || matT == MAT_METAL_ARMOR)) {
        s.valid = true;
        s.translucent = true;
        s.materialId = matT;
        s.depth = d0;
        s.viewPos = screenToView(vec3(uv, d0));
        s.normal = nT;
        s.geoNormal = nT;
        // 防具は予備 8bit の滑らかさ (gbuffers_translucent.fsh)
        float extra = unpack2x8(dataT.a).y;
        s.perceptualRoughness = matT == MAT_METAL_ARMOR ? 1.0 - extra : translucentRoughness(matT, decodeId8(extra));
        s.skyLm = lmT.y;
    } else if (d1 < 1.0 && !isHandDepth(d1)) {
        GBufferData g = readGBuffer(texel);
        s.valid = true;
        s.materialId = g.materialId;
        s.depth = d1;
        s.viewPos = screenToView(vec3(uv, d1));
        s.normal = g.normal;
        s.geoNormal = g.geoNormal;
        s.perceptualRoughness = 1.0 - g.smoothness;
        s.skyLm = g.lightmap.y;
    }
    return s;
}

const float SKY_REFLECTION_MAX_RATIO = 6.0;   // 画面の空の画素を映す時の上限 (LUT の空の何倍まで。雲は通し、太陽円盤は抑える)
const float SKY_EXTRAPOLATION_FALLOFF = 4.0;  // 画面外の反射方向で画面端の空の明暗を借りる強さの減衰 (UV 距離 0.25 で 1/e)

/*
 * 何にも当たらず空へ抜けた鏡面の反射 (player 空間の方向 R)。空は無限遠なので面の位置によらず、カメラから見た R 方向の
 * 空の画素 (雲込み) と同じ。lut は同じ方向の LUT の空 (skyReflectionFallback)。地形に隠れた方向は lut のまま
 * LUT の空 (雲なし) のままだと、昼の水面の遠くが一様な水色の帯になり雲の映り込みが無かった
 */
vec3 skyPixelReflection(vec3 R, float skyLm, vec3 lut) {
    vec3 Rv = playerToViewDir(R);
    if (Rv.z >= -1e-3) return lut;
    /*
     * 反射方向が画面の外 (見下ろした時の画面の左右端・上端) を指す時も、画面端の最寄りの空の画素から
     * LUT の空との比 (雲の明暗と色) を借りて外挿する。LUT の空 (雲なし) へ溶かすだけだと、
     * 夕方の海で雲の照り返しが画面の端に向かって消えていた
     * 画面内の方向では edgeUv = skyUv なので、比を掛けた結果はその空の画素そのものになる
     */
    vec2 skyUv = viewToScreen(Rv * 1e4).xy;
    vec2 margin = 1.5 / viewSize();
    vec2 edgeUv = clamp(skyUv, margin, 1.0 - margin);
    if (textureLod(depthtex0, edgeUv, 0.0).r < 1.0) return lut;
    vec3 edgeDir = normalize(viewToPlayerDir(screenToView(vec3(edgeUv, 1.0))));
    vec3 edgeLut = skyReflectionFallback(edgeDir, skyLm, 0.0);
    vec3 sky = hdrFromStore(textureLod(colortex0, edgeUv, 0.0).rgb) * skylightCurve(skyLm);
    // 太陽円盤は水面の太陽の鏡面 (sunSpecular) が別に描くので、雲の明るさまでで頭を抑える
    float lumRatio = luminance(sky) / max(luminance(edgeLut), 1e-6 * PHYSICAL_DARKEST);
    if (lumRatio > SKY_REFLECTION_MAX_RATIO) {
        sky *= SKY_REFLECTION_MAX_RATIO / lumRatio;
        lumRatio = SKY_REFLECTION_MAX_RATIO;
    }
    // 画面から離れた方向ほど借りた明暗は当てにならないので LUT の空へ戻す。色味は明るさより早く LUT へ戻す
    // (チャンネルごとの比にすると、夕方の LUT の青のような小さい成分で比が発散する)
    float offDist = length(skyUv - edgeUv);
    float borrow = exp(-offDist * SKY_EXTRAPOLATION_FALLOFF);
    vec3 chroma = mix(lut / max(luminance(lut), 1e-6 * PHYSICAL_DARKEST), sky / max(luminance(sky), 1e-6 * PHYSICAL_DARKEST),
        exp(-offDist * SKY_EXTRAPOLATION_FALLOFF * 4.0));
    return chroma * luminance(lut) * mix(1.0, lumRatio, borrow);
}

const float SSR_MAX_DISTANCE = 128.0;
/*
 * 粗い反射の明るさの上限 (露出後の輝度)。VNDF の 1 サンプルが太陽の当たった鏡面を拾ったホタルを抑える
 * 露出後で決めるので昼と夜・洞窟で同じ見え方の所で効く。鏡面 (MIRROR_ROUGHNESS 未満) は確率のサンプルではないので掛けない
 * (掛けると鏡に映った太陽の照り返しや灯りが削れ、昼だけ映り込みの中の明るい点が潰れる)
 */
const float REFLECTION_MAX_EXPOSED = 64.0;
const float SSR_BACKFACE_EPS = 0.1;          // ヒット面の幾何法線と光線の内積がこれを超えたら裏面とみなす (oct 8 bit の量子化と深度の誤差の余裕)
const float SSR_SELF_PLANE_DIST = 0.05;      // 始点の平面からこの距離 (ブロック) 以内に当たったら自己交差。距離に比例した分を足す
const float SSR_SELF_PLANE_DIST_SCALE = 0.004;
const float REFLECTION_UPSAMPLE_MIN_WEIGHT = 0.05; // 低解像度の反射を引き直す重みの下限と深度の許容 (視線距離に対する比 + 固定分)
const float REFLECTION_UPSAMPLE_DEPTH_REL = 0.02;
const float REFLECTION_UPSAMPLE_DEPTH_ABS = 0.05;
const float SSR_SELF_PLANE_COS = 0.99;       // ヒット面と始点の幾何法線がこれ以上揃っていれば同じ向きの面
const float REFLECT_MIN_NOV = 0.05;          // 反射に使うテクスチャ法線と視線の内積の下限
const float REFLECT_MIN_ELEVATION = 0.02;    // 不透明面の反射の幾何面からの最低限の仰角 (cos)
const float WATER_REFLECT_HIT_EPS = 0.15;    // 水面の反射が水面よりこれ以上下の物に当たったら誤検出 (ブロック)
// 負の深度は空。色も負なら、このパスでは空を読まずフル解像度で求める
const float WATER_REFLECTION_SKY_EXACT = -1.0;

// 鏡面の SSR を辿る最大距離。遠くの島や岸も映るよう描画距離まで辿る。ステップは画面上で刻むので遠くでも密度は落ちにくい
float mirrorTraceDistance() { return max(SSR_MAX_DISTANCE, far * 1.5); }

// 当たりの種類 (traceReflectionHit の w)。層は deferred の後に描かれた半透明の層 (colortex4)
const float SSR_HIT_OPAQUE = 1.0;
const float SSR_HIT_ATTACHED_LAYER = 2.0; // 不透明の面に同じ深度で重なる層 (旗の模様・看板の文字)
const float SSR_HIT_FRONT_LAYER = 3.0;    // 不透明の面より手前の層 (プレイヤー・着た防具・ガラス・ネザーポータル)
// これより薄い層は当たりにしない (水面は色を composite2 で決めるので colortex4 の a が 0)
const float SSR_LAYER_MIN_ALPHA = 0.02;

/*
 * traceScreenRay と同じ歩みで、不透明の深度 (depthtex1) に加えて deferred の後に描かれた層 (depthtex0) にも当てる
 * Iris 26.1 は旗の模様・看板の文字・プレイヤー・着た防具・半透明のブロックを deferred の後に colortex4 へ描くので、
 * depthtex1 と colortex0 だけを辿ると映らなかった (旗は白い下地だけ映った)
 * 水面は層にせず、従来どおり奥の水底に当てる。戻り値 w = SSR_HIT_FRONT_LAYER なら層、1 なら不透明
 */
vec4 traceReflectionScreenRay(vec3 startView, vec3 dirView, float maxDist, float dither) {
    float len = maxDist;
    if (dirView.z > 0.0) len = min(len, (-near * 1.5 - startView.z) / dirView.z);
    if (len <= 0.0) return vec4(0.0);
    vec3 endView = startView + dirView * len;
    vec3 s0 = viewToScreen(startView);
    vec3 s1 = viewToScreen(endView);
    vec2 d = s1.xy - s0.xy;
    float tMax = 1.0;
    if (d.x != 0.0) tMax = min(tMax, max((d.x > 0.0 ? 1.0 - s0.x : -s0.x) / d.x, 0.0));
    if (d.y != 0.0) tMax = min(tMax, max((d.y > 0.0 ? 1.0 - s0.y : -s0.y) / d.y, 0.0));
    float invZ0 = 1.0 / startView.z;
    float invZ1 = 1.0 / endView.z;
    float tPrev = 0.0;
    float tHit = -1.0;
    bool layer = false;
    for (int i = 0; i < SSR_STEPS; i++) {
        float t = pow((float(i) + dither) / float(SSR_STEPS), SCREEN_TRACE_STEP_POWER) * tMax;
        vec2 uv = mix(s0.xy, s1.xy, t);
        float rayLin = -1.0 / mix(invZ0, invZ1, t);
        // depthtex0 は depthtex1 より手前なので、その手前を通る歩み (多くは空の中) は不透明の深度を読まずに進める
        float frontDepth = texture(depthtex0, uv).r;
        float frontDiff = rayLin - linearizeDepth(frontDepth);
        if (frontDiff <= 0.0) { tPrev = t; continue; }
        float sceneDepth = texture(depthtex1, uv).r;
        if (isHandDepth(sceneDepth)) { tPrev = t; continue; }
        float prevLin = -1.0 / mix(invZ0, invZ1, tPrev);
        float thickness = abs(rayLin - prevLin) * 1.5 + 0.2 + rayLin * 0.015;
        layer = frontDepth < sceneDepth && frontDiff < thickness && !isHandDepth(frontDepth)
            && textureLod(TEX_TRANSLUCENT, uv, 0.0).a > SSR_LAYER_MIN_ALPHA;
        float diff = rayLin - linearizeDepth(sceneDepth);
        if (layer || (diff > 0.0 && diff < thickness && sceneDepth < 1.0)) { tHit = t; break; }
        tPrev = t;
    }
    if (tHit < 0.0) return vec4(0.0);
    // 二分探索はループの外に 1 つだけ置く (歩みごとに展開するとリンクが伸びる)
    float lo = tPrev;
    float hi = tHit;
    for (int j = 0; j < SCREEN_TRACE_REFINE; j++) {
        float mid = 0.5 * (lo + hi);
        vec2 muv = mix(s0.xy, s1.xy, mid);
        float mLin = -1.0 / mix(invZ0, invZ1, mid);
        float mDepth = layer ? texture(depthtex0, muv).r : texture(depthtex1, muv).r;
        if (mLin > linearizeDepth(mDepth)) hi = mid; else lo = mid;
    }
    vec2 huv = mix(s0.xy, s1.xy, hi);
    float hitDepth = layer ? texture(depthtex0, huv).r : texture(depthtex1, huv).r;
    return vec4(huv, hitDepth, layer ? SSR_HIT_FRONT_LAYER : SSR_HIT_OPAQUE);
}

/*
 * 反射の SSR の当たり (composite.csh の半分の解像度と、composite2 の鏡面のフル解像度で共有)
 * viewPos / playerPos: 反射面, Ng: 視線側を向いた幾何法線 (始点を浮かせる), opaque: 不透明面 (自己交差の判定),
 * waterTop: 上から見た水面 (水面より下の物への誤検出の判定)
 * 戻り値 xy = 当たりの UV, z = 画面端の重み, w = 当たりの種類 (SSR_HIT_*、0 なら外れ)
 * hitLen は面から当たりまでの距離 (外れは maxDist)。遮り判定で復元済みの深度を使い、反射フォグのために深度を読み直さない
 */
vec4 traceReflectionHit(vec3 viewPos, vec3 playerPos, vec3 Ng, vec3 R, float dist, float maxDist, bool opaque, bool waterTop, float dither, out float hitLen) {
    hitLen = maxDist;
    // 始点は幾何法線で浮かせる (テクスチャ法線で浮かせると傾いた分だけ面に近いまま始まる)
    vec3 start = viewPos + playerToViewDir(Ng) * (0.02 + dist * 0.002);
    vec4 hit = traceReflectionScreenRay(start, playerToViewDir(R), maxDist, dither);
    if (hit.w < 0.5) return vec4(0.0);
    vec3 hitPlayer = screenToPlayer(hit.xyz);
    // 手前の層の画素の G バッファは奥の不透明の面なので、裏面と自己交差の判定は掛けない
    if (hit.w > SSR_HIT_ATTACHED_LAYER) {
        hitLen = distance(hitPlayer, playerPos);
        return vec4(hit.xy, screenEdgeFade(hit.xy), hit.w);
    }
    /*
     * 面の裏側に当たったものは誤検出 (カリングされて裏面は描かれない)。かすめ角の面では深度の勾配が大きく、
     * 光線が自分自身の隣の画素に当たったと判定され、金属の側面に自分の (拡散の無い暗い) 色が映って黒くなっていた
     * 裏面の判定は幾何法線で行う。テクスチャ法線は自動生成法線でテクセルごとに大きく傾き、表の面に当たった
     * 光線までテクセル単位で捨てられて、反射が SSR とフォールバックの斑になっていた
     */
    ivec2 ht = ivec2(hit.xy * viewSize());
    vec3 hitGeo = octDecode(unpack2x8(texelFetch(colortex2, ht, 0).b));
    /*
     * 十字の植物は G バッファの幾何法線を上向きに固定している (gbuffers_solid の isPlant)。上へ出た光線がすべて裏面・同じ平面と
     * みなされ、水たまりや水面に草・花が映らなかった。植物は両面で描かれるので、どちらの判定も掛けない
     */
    bool plant = isUpNormalPlant(readMaterialId(ht), hitGeo);
    bool backface = !plant && dot(hitGeo, R) > SSR_BACKFACE_EPS;
    // 始点と同じ平面 (隣の画素・隣の床ブロック) に当たったものは自己交差。上へ出た光線は同じ平面に戻らない
    bool selfPlane = opaque && !plant && dot(hitGeo, Ng) > SSR_SELF_PLANE_COS && abs(dot(hitPlayer - playerPos, Ng)) < SSR_SELF_PLANE_DIST + dist * SSR_SELF_PLANE_DIST_SCALE;
    /*
     * 水面から上へ出た反射は水面より下の物に当たらない。深度 (depthtex1) は水を除いた水底なので、地平線の近くへ
     * ほぼ水平に出た光線が、遠くの水底 (水を通して見えている位置) に当たったと判定され、水底の明るい色が
     * 地平線の手前に四角い斑になって並んでいた
     */
    bool belowWater = waterTop && hitPlayer.y < playerPos.y - WATER_REFLECT_HIT_EPS;
    if (backface || selfPlane || belowWater) return vec4(0.0);
    hitLen = distance(hitPlayer, playerPos);
    // 旗の模様・看板の文字は白い下地と同じ深度に描かれ、層の当たりにならないので、同じ深度の層もここで重ねる
    bool attached = textureLod(depthtex0, hit.xy, 0.0).r >= hit.z;
    return vec4(hit.xy, screenEdgeFade(hit.xy), attached ? SSR_HIT_ATTACHED_LAYER : SSR_HIT_OPAQUE);
}

vec4 traceReflectionHit(vec3 viewPos, vec3 playerPos, vec3 Ng, vec3 R, float dist, float maxDist, bool opaque, bool waterTop, float dither) {
    float hitLen;
    return traceReflectionHit(viewPos, playerPos, Ng, R, dist, maxDist, opaque, waterTop, dither, hitLen);
}

// 鏡面の当たった画素の放射輝度 (上限は掛けない。REFLECTION_MAX_EXPOSED)。層の当たりは colortex4 (乗算済み、絶対値) を重ねる
vec3 reflectionHitRadiance(vec4 hit) {
    vec3 scene = max(hdrFromStore(textureLod(colortex0, hit.xy, 0.0).rgb), 0.0);
    if (hit.w < SSR_HIT_ATTACHED_LAYER) return scene;
    vec4 layer = textureLod(TEX_TRANSLUCENT, hit.xy, 0.0);
    // 色付きガラスの色は composite2 が透過に掛け、colortex4 には拡散しか無い。同じ表の透過色を奥に掛ける
    int tint = translucentTintIndex(decodeId8(unpack2x8(texelFetch(colortex5, ivec2(hit.xy * viewSize()), 0).a).y));
    vec3 transmit = vec3(1.0 - layer.a) * (tint > 0 ? getTint(tint - 1).rgb : vec3(1.0));
    return scene * transmit + layer.rgb;
}

// 当たりの画素の発光の像の倍率。手前の層の画素の G バッファは層の奥の面なので掛けない
float reflectionHitImageGain(vec4 hit, float gain, float hitDist, bool placed, bool dynamicLight) {
    return hit.w > SSR_HIT_ATTACHED_LAYER ? 1.0 : emissiveScreenImageGain(ivec2(hit.xy * viewSize()), gain, hitDist, placed, dynamicLight);
}

ivec2 reflectionLowResSize() { return ivec2(viewSize()) / 2; }
ivec2 reflectionRegion(int frame) { return (frame & 1) == 0 ? ivec2(0) : ivec2(reflectionLowResSize().x, 0); }
ivec2 reflectionFilteredRegion() { return ivec2(0, reflectionLowResSize().y); }

// アップサンプルの法線の重み (不透明面のみ)。下限があるのは、全近傍の法線が違う時に反射が空のフォールバックへ落ちないため
const float REFLECTION_NORMAL_POWER = 16.0;
const float REFLECTION_NORMAL_WEIGHT_MIN = 0.02;

/*
 * フル解像度のピクセル texel の反射 (低解像度の 2x2 近傍を距離の近さで重み付け)
 * dist: このピクセルの反射面のカメラからの距離。戻り値 a = 重みの合計 (0 なら呼び出し側がフォールバック)
 * normal: 不透明面のテクスチャ法線 (G バッファ)。0 ベクトルなら法線の重みを使わない (半透明)
 */
vec4 sampleReflection(ivec2 texel, float dist, vec3 normal) {
    ivec2 lowSize = reflectionLowResSize();
    ivec2 region = reflectionFilteredRegion();
    ivec2 offset = lowResOffset(frameCounter);
    ivec2 base = (texel - offset) >> 1;
    bool useNormal = dot(normal, normal) > 0.5;
    vec3 sum = vec3(0.0);
    float csum = 0.0;
    float wsum = 0.0;
    for (int j = 0; j <= 1; j++) {
        for (int i = 0; i <= 1; i++) {
            ivec2 L = clamp(base + ivec2(i, j), ivec2(0), lowSize - 1);
            vec4 r = texelFetch(reflectionSampler, L + region, 0);
            if (r.a <= 0.0) continue;
            ivec2 src = L * 2 + offset;
            vec2 delta = abs(vec2(src - texel)) * 0.5;
            float wBilinear = max(1.0 - delta.x, REFLECTION_UPSAMPLE_MIN_WEIGHT) * max(1.0 - delta.y, REFLECTION_UPSAMPLE_MIN_WEIGHT);
            float wDepth = bilateralDepthWeight(r.a, dist, dist * REFLECTION_UPSAMPLE_DEPTH_REL + REFLECTION_UPSAMPLE_DEPTH_ABS);
            float w = wBilinear * wDepth;
            /*
             * 低解像度の 1 テクセルは隣のピクセルの法線で反射を求めている。自動生成法線はテクセルごとに向きが違うので
             * 距離だけで混ぜると反射の模様がテクスチャから 1 画素ずれ、ジッターで毎フレーム位置が変わる
             * 色の重みだけ同じ向きの近傍を優先し、合計 (呼び出し側のフォールバック判定) は距離の重みだけで決める
             */
            float wc = w;
            if (useNormal) {
                vec3 ns = readGBufferNormal(min(src, ivec2(viewSize()) - 1));
                wc *= REFLECTION_NORMAL_WEIGHT_MIN + bilateralNormalWeight(normal, ns, REFLECTION_NORMAL_POWER);
            }
            sum += r.rgb * wc;
            csum += wc;
            wsum += w;
        }
    }
    return vec4(csum > 0.0 ? sum / csum : vec3(0.0), wsum);
}

#endif
