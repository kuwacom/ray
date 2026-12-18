/*
 * composite22: 被写界深度 (MIP-Bokeh + 前景/背景の 2 層 gather)
 * - ボケ半径は薄レンズの物理モデル (lib/post/camera.glsl)。画素ごとの層の分け方とボケ半径は同じパスの compute が書き、ミップで読む
 * - サンプル配置は Vogel 円板を絞り羽根の多角形へ写したもの。間隔に応じて colortex0 と層のミップを読むので点状のノイズが出ない
 * - 背景層: 前景の層を除いた色。中心より奥のサンプルは中心のボケ半径までしか寄与しない (ピントの合った前景へ背景が滲まない)
 * - 前景層: 大きな前ボケの画素だけの色 (同じパスの compute)。送り元のボケの円板が中心を覆う割合を不透明度にして上に重ねる
 *   (前ボケが輪郭の外へ広がり、ピントの合った物の上にも続く)。探索半径は compute がタイルで広げた前ボケの届く半径
 * - 手は除外 (ぼかさず、周りへも滲ませない)。TAA より後なのでサンプル配置は固定 (時間ノイズを出さない)
 * - レンズの収差 (プリセット lib/post/lens_presets.glsl): 口径食 (猫目), 非点収差 (ぐるぐるボケ), 像面湾曲,
 *   軸上色収差 (チャンネルごとのボケ半径), アナモルフィックの楕円ボケ, 縁の明るいボケ (球面収差), 縁の溶けるボケ (アポダイゼーション)
 * フォーカス距離は FrameData.focusDistance (composite25 または composite25_a が前フレームに平滑化して書いた値)
 * post モジュール (lib/post)
 */
//@include "/lib/common/common.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/post/dof.glsl"
//@include "/lib/post/dof_background.glsl"
//@include "/lib/post/post_internal.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/buffers/frame_data.glsl"
#if defined WORLD_OVERWORLD && defined DOF && (RAIN_PARTICLES_MODE == 1 || defined DOF_TRACE_ACTIVE)
    //@include "/lib/post/lens_optics.glsl"
    //@include "/lib/sky/rain_layer.glsl"
    //@include "/lib/common/jitter.glsl"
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
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/common/glass_depth.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/post/post_constants.glsl"
#include "/lib/post/lens_presets.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/post/camera_exposure.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/post/camera.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/post/sampling.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/post/bloom.glsl"
#include "/lib/post/velocity.glsl"
#include "/lib/post/lens_optics.glsl"
#include "/lib/post/dof.glsl"
#include "/lib/post/dof_background.glsl"
#include "/lib/post/tonemap.glsl"
#include "/lib/post/post.glsl"
#include "/lib/post/exposure.glsl"
#include "/lib/post/grading.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/post/lens_ghosts.glsl"
#include "/lib/post/lens_flare.glsl"
#include "/lib/post/lens.glsl"
#include "/lib/post/post_internal.glsl"
#if defined WORLD_OVERWORLD && defined DOF && (RAIN_PARTICLES_MODE == 1 || defined DOF_TRACE_ACTIVE)
    #include "/lib/sky/rain_layer.glsl"
#endif
// END GENERATED includes

const bool colortex0MipmapEnabled = true;
// TEX_DOF_NEAR と TEX_DOF_LAYER (lib/buffers/slots.glsl)
const bool colortex4MipmapEnabled = true;
const bool colortex14MipmapEnabled = true;

in vec2 texcoord;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

#if DOF_QUALITY == 0
const int DOF_SAMPLE_COUNT = 30;
#elif DOF_QUALITY == 1
const int DOF_SAMPLE_COUNT = 50;
#else
const int DOF_SAMPLE_COUNT = 75;
#endif

#ifdef LENS_SWIRL
const float SWIRL = LP_SWIRL * LENS_SWIRL_STRETCH;
#else
const float SWIRL = 0.0;
#endif
#ifdef LENS_OPTICAL_VIGNETTING
const bool CATS_EYE = LP_CATS_EYE > 0.0;
#else
const bool CATS_EYE = false;
#endif
// 縁の明るさの偏りにも掛ける。偏りの合計が 1 を超えると円板の縁か中心の重みが負になるので、そこまでで止める
const float RIM_GAIN = min(GLOW_GAIN, 1.0 / max(abs(LP_BOKEH_RIM) + abs(LP_SA_RIM), 1e-3));
// 背景の層が 1 つも無い所 (前景の内側) は前景の色で埋める。その重み
const float DOF_BACKGROUND_FALLBACK = 1e-3;
// 中心が前ボケの時、前景の層の送り元のボケ半径がその何倍より小さければ中心より奥 (中心の面に隠れる) とみなすか
const vec2 DOF_NEAR_BEHIND = vec2(0.9, 0.97);
// 背景の層の送り元を、中心を覆う前景として数え始める・全部数えるボケ半径の差 (サンプル間隔の倍数)
const vec2 DOF_OCCLUDER_COC = vec2(0.25, 0.5);
// 大径で標本を間引いた分だけミップを粗くし、縁の明るさは一部残してレンズごとの透け方を保つ
const float DOF_WIDE_LOD_BIAS = 0.25;
// TAA のずれを覆う両側の余白と細い花の茎を越えて、ピントの合った背景を補える幅
const int DOF_FOCUS_TAP = 4;
const vec2 DOF_THIN_LAYER = vec2(0.2, 0.45);
const vec2 DOF_FOCUS_SHARE = vec2(0.05, 0.40);

/*
 * 円板の中の位置 r (0-1、半径 rDisc px) のサンプルの重み。円板全体の平均は 1
 * 球面収差: ボケの縁が明るい (正) / 中心が明るい (負)。LP_SA_RIM は後ボケの値で、前ボケでは符号が逆になる
 * (補正不足のレンズは後ボケが柔らかく前ボケの縁が立つ)
 * アポダイゼーション (STF): ボケの円板の中での位置 rDisc / coc を瞳の半径にして、周辺ほど暗くする
 */
float bokehRim(float r, float rDisc, float cocSigned, float apodBeta, float apodNorm) {
    float coc = abs(cocSigned);
    float rim = 1.0 + (LP_BOKEH_RIM + (cocSigned >= 0.0 ? LP_SA_RIM : -LP_SA_RIM)) * (2.0 * r * r - 1.0) * RIM_GAIN
        * smoothstep(DOF_RIM_COC.x, DOF_RIM_COC.y, coc);
    if (LP_APODIZATION > 0.0) rim *= exp(-apodBeta * sqr(min(rDisc / max(coc, 0.5), 1.0))) * apodNorm;
    return rim;
}

/*
 * 半径 coc の円板を、幅 spacing のソフトな縁 (saturate((coc - r) / spacing + 0.5)) で覆った面積
 * 前景の不透明度はサンプルの覆いをこの面積で割って数える。一様な前景の内側で、ボケの大きさに依らず 1 になる
 */
vec3 coverageArea(vec3 coc, float spacing) {
    vec3 inner = PI * (coc * coc + spacing * spacing / 12.0);
    vec3 u = coc + 0.5 * spacing;
    vec3 small = PI * u * u * u / (3.0 * spacing);
    return mix(small, inner, step(0.5 * spacing, coc));
}

// タイル境界で探索範囲とミップが急に切り替わると、ボケの向こうの背景に縦横の段が出る
float dofNearReach(vec2 pixel) {
    ivec2 tiles = dofTileCount();
    vec2 cell = clamp(pixel / float(DOF_TILE_SIZE) - 0.5, vec2(0.0), vec2(tiles - 1));
    ivec2 lo = ivec2(cell);
    ivec2 hi = min(lo + 1, tiles - 1);
    vec2 blend = fract(cell);
    lo.y += tiles.y;
    hi.y += tiles.y;
    float r00 = texelFetch(TEX_DOF_TILES, lo, 0).r;
    float r10 = texelFetch(TEX_DOF_TILES, ivec2(hi.x, lo.y), 0).r;
    float r01 = texelFetch(TEX_DOF_TILES, ivec2(lo.x, hi.y), 0).r;
    float r11 = texelFetch(TEX_DOF_TILES, hi, 0).r;
    return mix(mix(r00, r10, blend.x), mix(r01, r11, blend.x), blend.y);
}

#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF
// 筋のぼけと遮蔽は描画時に決まっている。背景の層分けに混ぜると柱の縁で同じ筋の幅が変わる
vec4 dofRain(vec2 source) {
    return hdrFromStore(textureLod(TEX_RAIN_FOCUS, source, 0.0));
}
#endif

#if defined DOF_TRACE_ACTIVE
// 画面の左上 1/4 の領域のみが有効。無効点の色を混ぜないよう信頼度を掛けたまま補間する
vec4 sampleDofBackground(vec2 pixel) {
    ivec2 last = (ivec2(viewSize()) - 1) / 2;
    vec2 p = clamp(pixel * 0.5 - 0.5, vec2(0.0), vec2(last));
    ivec2 lo = ivec2(p);
    ivec2 hi = min(lo + 1, last);
    vec2 f = fract(p);
    vec4 a = hdrFromStore(texelFetch(TEX_DOF_BACKGROUND, lo, 0));
    vec4 b = hdrFromStore(texelFetch(TEX_DOF_BACKGROUND, ivec2(hi.x, lo.y), 0));
    vec4 c = hdrFromStore(texelFetch(TEX_DOF_BACKGROUND, ivec2(lo.x, hi.y), 0));
    vec4 d = hdrFromStore(texelFetch(TEX_DOF_BACKGROUND, hi, 0));
    vec4 value = mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
    // 揺れる葉の側面だけが追跡の下限に入っても、周りに同じ奥の面があれば隙間を生の色で埋めない
    const float quarterTexel = 0.25;
    float strongest = max(max(a.a, b.a), max(c.a, d.a));
    float support = strongest * smoothstep(0.0, quarterTexel, value.a);
    // support > value.a なら分母は正で、smoothstep の形から増幅率は最大 4.5 倍
    if (support > value.a) value *= support / value.a;
    return value;
}
#endif

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
    vec4 centerRaw = texelFetch(colortex0, texel, 0);
#if defined DOF_TRACE_ACTIVE && (defined SPECULAR_SPARKLE || defined BLOOM)
    // 点像の割合はこのパスまで。負の溶岩の印は残し、正の領域で現像へ前ボケの被覆を渡す
    float sparkleShare = saturate(centerRaw.a);
    centerRaw.a = min(centerRaw.a, 0.0);
#endif
    vec2 uv = (vec2(texel) + 0.5) * texelSize();
#ifdef DOF_RAIN_LAYER
    vec4 resolved = vec4(0.0);
    if (rainLayerActive()) {
        vec2 rainUv = postSourceUv(uv) - removeTaaJitter(vec2(0.0));
        resolved = hdrFromStore(textureLod(TEX_RAIN_RESOLVE, rainUv, 0.0));
    }
#endif
    DofField field = dofField(texel);
    float depth0 = texelFetch(depthtex0, field.sourceTexel, 0).r;
    if (dofIsHand(field.sourceTexel, depth0)) {
        outColor = centerRaw;
#ifdef DOF_RAIN_LAYER
        outColor.rgb = centerRaw.rgb * (1.0 - resolved.a) + hdrToStore(resolved.rgb);
#endif
        return;
    }

    float maxRadius = dofNearLimit();
    float dist0 = dofDistance(dofDepth(field.sourceTexel, depth0));
    float objectCoc0 = dofObjectCoc(field, dist0);
    float cocSigned0 = clamp(objectCoc0 + field.cocBias, -maxRadius, dofMaxRadius());
    vec3 lca = dofAxialCa();
    vec3 coc03 = abs(cocSigned0 + lca);
    /*
     * 中心が前景の層に入る割合 (輪郭の外側 1 画素へ広げた値)。前景の層の中心は背景の層に入れず、
     * 奥のサンプルを円板全体から集める (前ボケの向こうの背景)
     */
    vec4 centerLayer = texelFetch(TEX_DOF_LAYER, texel, 0);
    float centerNear = centerLayer.a;
    float nearCoc0 = max(-cocSigned0, centerLayer.r);

    // 周りの前ボケが届く半径 (program/post/dof_near.csh)。中心がピント内でも、届く前景があれば探索半径を広げる
    float nearReach = dofNearReach(gl_FragCoord.xy);
    float centerRadius = min(max(coc03.r, max(coc03.g, coc03.b)), cocSigned0 < 0.0 ? maxRadius : dofMaxRadius());
    float radius = max(centerRadius, min(nearReach, maxRadius));
    // 前景の輪郭の内外で同じ円盤を使う。中心の深度で軸を入れ替えると葉の形に沿って被覆率が飛ぶ
#ifdef DOF_CLOSE_FOREGROUND
    #if defined DOF_TRACE_ACTIVE
    float wide = smoothstep(DOF_TRACE_REACH.x, DOF_TRACE_REACH.y, nearReach / viewHeight);
    #else
    float wide = smoothstep(DOF_WIDE_REACH.x, DOF_WIDE_REACH.y, nearReach / viewHeight);
    #endif
#else
    const float wide = 0.0;
#endif
    if (radius < 0.5) {
        outColor = centerRaw;
        #ifdef DOF_RAIN_LAYER
        outColor.rgb = centerRaw.rgb * (1.0 - resolved.a) + hdrToStore(resolved.rgb);
        #endif
        #if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF
        if (rainLayerActive()) {
            vec4 rain = dofRain(postSourceUv(uv) - removeTaaJitter(vec2(0.0)));
            #ifdef DOF_RAIN_LAYER
            outColor.rgb = outColor.rgb * (1.0 - rain.a) + hdrToStore(rain.rgb);
            #else
            outColor.rgb = centerRaw.rgb * (1.0 - rain.a) + hdrToStore(rain.rgb);
            #endif
        }
        #endif
        return;
    }

    // 大きなボケは、1 サンプルの受け持ち幅が DOF_SAMPLE_SPACING (1080p 換算) 以下になるまでサンプルを増やす
    float spacingLimit = DOF_SAMPLE_SPACING * viewHeight / REFERENCE_HEIGHT;
    int limit = int(mix(float(DOF_SAMPLE_LIMIT), float(DOF_WIDE_SAMPLES), wide));
    int sampleCount = clamp(int(ceil(PI * sqr(radius / spacingLimit))), DOF_SAMPLE_COUNT, limit);
    float sampleCountF = float(sampleCount);
    // サンプル 1 個が受け持つ円板の幅。ミップはこの幅に合わせる (MIP-Bokeh)
    float spacing = radius * sqrt(PI / sampleCountF);
    // 前ボケの円板の縁のぼかし (幅 spacing) の外側半分まで読む。届く半径で切ると、一番大きな前ボケの内側も不透明にならない
    if (nearReach >= 0.5) radius += 0.5 * spacing;
    /*
     * 既定の上限半径を超える大きなボケでは、サンプル間隔より粗いミップで読む
     * 間隔と同じ幅だと、Vogel 配置とミップの格子のうなりで玉ボケの中がまだらになり、縁も花のように欠ける
     */
    float largeBlend = saturate(radius / (DOF_MAX_RADIUS * viewHeight) - 1.0);
    float lod = clamp(log2(spacing) + DOF_LARGE_LOD_BIAS * largeBlend + DOF_WIDE_LOD_BIAS * wide,
                      0.0, largeBlend > 0.0 ? DOF_MAX_LOD_LARGE : DOF_MAX_LOD);
    // 背景を補う探索幅も輪郭の両側で連続にして、手前の元の輪郭に沿って背景の色が切り替わるのを防ぐ
    vec4 filteredLayer = textureLod(TEX_DOF_LAYER, uv, lod);
    vec3 fillCoc = filteredLayer.r - filteredLayer.a * lca;
    #if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF
    float caReach = max(abs(lca.r), abs(lca.b));
    float backgroundReach = max(fillCoc.r, max(fillCoc.g, fillCoc.b));
    #endif

    // 画面中心から見た放射方向 (縦横比込み)。猫目・ぐるぐるの向きに使う
    vec2 radial = (uv - 0.5) * vec2(aspectRatio, 1.0);
    radial = length(radial) > 1e-5 ? normalize(radial) : vec2(1.0, 0.0);
    vec2 tangent = vec2(-radial.y, radial.x);
    /*
     * 非点収差: 周辺のボケは接線方向と放射方向で大きさが違い、後ボケは接線方向に伸びて背景が渦を巻く (ぐるぐるボケ)
     * 前ボケでは伸びる向きが入れ替わる
     */
#if defined LENS_SWIRL && defined LENS_FIELD_TABLE
    // 処方の非点収差: 放射方向の広がりは子午、接線方向は球欠の焦点ずれで決まる (前ボケと後ボケで伸びる向きが入れ替わる)
    vec2 axisScale = clamp(abs(vec2(objectCoc0) + field.fieldCoc) / max(abs(cocSigned0), 1.0), 0.25, 4.0);
#else
    float stretch = 1.0 + SWIRL * field.r2;
    vec2 axisScale = cocSigned0 >= 0.0 ? vec2(1.0 / sqrt(stretch), stretch) : vec2(stretch, 1.0 / sqrt(stretch));
#endif
    // 魚眼の周辺は放射方向に縮むので、出力ではボケも放射方向に潰れる
    axisScale = mix(axisScale, vec2(1.0), wide);
    if (LENS_WARP_TAA) axisScale *= field.warpMag / field.cocMag;
    // 口径食: 入射瞳 (半径 pupil) のうち、ずれた前玉の縁 (半径 1) の内側だけが通る -> 猫目 (レモン形) のボケ
    vec2 catsEye = lensCatsEyeRho(field.rhoField);
    // 至近では口径食で個々の標本を落とすと画面の端で前景の厚さが飛ぶ。瞳も一様な円盤へつなぐ
    catsEye = mix(catsEye, vec2(1.0, 0.0), wide);
    float catsShift = max(catsEye.y - (1.0 - catsEye.x), 0.0) * 0.5 / catsEye.x;

    /*
     * 上限を広げた大きなボケでは、中心も他のサンプルと同じミップで読む
     * 生の画素のままだと、遠くの点光源が広い円板に薄まった中に元の点として残る。既定の上限以下は生の画素のまま
     * 探索半径 (radius) ではなく中心自身のボケで決める。ピントの合った被写体が手前の大きな前ボケの近くにあると、
     * radius だけ大きくなり被写体までミップでぼけてしまう
     */
    float centerFiltered = saturate(max(coc03.r, max(coc03.g, coc03.b)) / (DOF_MAX_RADIUS * viewHeight) - 1.0);
    // ぼかさずに返す所は P 倍のまま書き戻すので、戻すのは混ぜる値だけ
    vec3 bgSum = sanitizeColor(hdrFromStore(centerRaw.rgb));
    if (centerFiltered > 0.0) bgSum = mix(bgSum, sanitizeColor(hdrFromStore(textureLod(colortex0, uv, lod).rgb)), centerFiltered);
    /*
     * 中心が前景の層の時は、中心の生の画素を背景層に入れない (前景の色なので、輪郭の内側が元の形のまま残る)
     * 奥のサンプルは「半透明にボケた前景の向こうの背景」として円板全体から集める
     */
    // 元の輪郭の外側でも中心の生の画素を少しずつ戻し、補った背景から急に切り替わらないようにする
    float centerWeight = 1.0 - max(centerNear, filteredLayer.a);
    bgSum *= centerWeight;
    vec3 bgWeight = vec3(centerWeight);
#if defined LENS_AXIAL_CA && defined SPECULAR_SPARKLE && defined TAA
    /*
     * 白飛び分 (TAA の後の a = 白飛び分の割合) は軸上色収差で色ごとに広げない (緑のボケ半径で全部の色を集める)
     * 白を大きく超えた点は、緑だけ鋭く赤と青が周りへ広がり、トーンマップで中心が緑・周りが紫の 1-2 px になった
     * (実際のセンサーは白で頭打ちになるので、明るい点の芯は白のまま縁だけ色付く)。白より下の縁の色付きは残る
     */
#if defined DOF_TRACE_ACTIVE
    vec3 sparkleSum = bgSum * sparkleShare;
#else
    vec3 sparkleSum = bgSum * saturate(centerRaw.a);
#endif
    float sparkleWeight = centerWeight;
    bgSum -= sparkleSum;
#endif
    vec3 nearSum = vec3(0.0);
    vec3 nearWeight = vec3(0.0);
#if defined DOF_TRACE_ACTIVE
    vec4 uncovered = vec4(0.0);
    vec2 defocusSum = vec2(0.0);
    float entitySum = 0.0;
    // 口径の中の前景の標本が持つ復元率の和と重み、植物の割合の和と前景の割合の和
    vec2 traceShare = vec2(0.0);
    vec2 plantShare = vec2(0.0);
    // 中心を覆う前景の標本の前ボケの半径の和と重み
    vec2 nearExtent = vec2(0.0);
    // 単独ならぼかさない半画素以下の焦点ずれで、奥の灯具を前景の口径まで広げない
    const float focusRadius = 0.5;
    float sharpRadius = focusRadius * viewHeight / REFERENCE_HEIGHT;
#endif
    #if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF
    float nearMoment = 0.0;
    #endif
    float accepted = 0.0;
    /*
     * アポダイゼーションの瞳の透過率 exp(-β ρp^2)。絞ると開口の外側 (透過率の低い所) が切れて普通の円板に近づくので、
     * ρp の範囲は開放の口径に対する今の口径の比まで。円板全体の平均の重みが 1 になるよう割る
     */
    float apodScale = clamp(LP_F_OPEN / lensFNumber(), 0.05, 1.0);
    float apodBeta = LP_APODIZATION * apodScale * apodScale;
    float apodNorm = apodBeta > 1e-4 ? apodBeta / (1.0 - exp(-apodBeta)) : 1.0;

    for (int i = 0; i < sampleCount; i++) {
        float r = sqrt((float(i) + 0.5) / sampleCountF);
        float theta = float(i) * GOLDEN_ANGLE;
        // 円板上の半径 r の点を、絞りの形の同じ「等高線」上へ移す (単位は開口半径)
#if defined DOF_TRACE_ACTIVE
        // 羽根の形は送り元の深度に依存しないので、至近でも口径食と一緒に円へ戻す必要はない
        vec2 o = vec2(cos(theta), sin(theta)) * (r * apertureShape(theta));
#else
        vec2 o = vec2(cos(theta), sin(theta)) * (r * mix(apertureShape(theta), 1.0, wide));
#endif
        if (CATS_EYE) {
            if (length(o * catsEye.x - radial * catsEye.y) > 1.0) continue;
            o -= radial * catsShift;
        }
        o = radial * (dot(o, radial) * axisScale.x) + tangent * (dot(o, tangent) * axisScale.y);
        // アナモルフィック: 横に圧縮された縦長の楕円ボケ
        o.x /= LP_SQUEEZE;

        float rDisc = r * radius;
        vec2 uvS = uv + o * radius * texelSize();
#if defined DOF_TRACE_ACTIVE
        // 画面の外の標本を捨てると、端に近づくにつれ行や列ごとに標本が 1 個ずつ消え、大きな前ボケに端と平行な縞が出る。端の画素を延ばして読む
        // 前景のない所は縞が目立たないので今までどおり捨て、画面外の読みを増やさない
        if (wide > 0.0) {
            uvS = clamp(uvS, 0.5 * texelSize(), 1.0 - 0.5 * texelSize());
        } else if (any(lessThan(uvS, vec2(0.0))) || any(greaterThan(uvS, vec2(1.0)))) {
            continue;
        }
#else
        // 画面の外は分からないので、前景の不透明度の分母にも数えない (画面の端で前ボケが薄くならない)
        if (any(lessThan(uvS, vec2(0.0))) || any(greaterThan(uvS, vec2(1.0)))) continue;
#endif
        accepted += 1.0;

        // 同じミップの箱で、前景の層 (乗算済み) と残りの背景の層に分ける。手の割合は背景にも数えない
        vec4 rawS = hdrFromStore(textureLod(colortex0, uvS, lod));
        vec4 nearS = hdrFromStore(textureLod(TEX_DOF_NEAR, uvS, lod));
        vec4 layerS = textureLod(TEX_DOF_LAYER, uvS, lod);
#if defined DOF_TRACE_ACTIVE
        float entityShare = max(-nearS.a, 0.0);
        nearS.a = layerS.a;
        plantShare += vec2(max(-layerS.b, 0.0), layerS.a);
        layerS.b = max(layerS.b, 0.0);
#endif
        float farShare = max(1.0 - nearS.a - layerS.b, 0.0);

#ifdef DOF_TRACE_ACTIVE
        if (wide > 0.0 && farShare > 1e-3) {
            // 復元範囲外の背景も元の輪郭の両側で同じ口径から集める。端の標本が抜ける時は重みを 0 にする
            float kernel = layerS.b == 0.0 ? sqr(1.0 - r * r) : 0.0;
            uncovered += vec4(max(rawS.rgb - nearS.rgb, vec3(0.0)), farShare) * kernel;
            entitySum += entityShare * kernel;
            // 合焦面より遠い空を含めると、手前の抜きから見える小さな街灯まで広がる
            defocusSum += vec2(max(-layerS.g - sharpRadius * farShare, 0.0), farShare) * (1.0 - r * r);
        }
        float discShare = farShare;
#else
        // 追跡しない時は円板以外に使わないので、雨単体と同じ本文に戻す
        #define discShare farShare
#endif
        #if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF
        // 雨の遮蔽に数える送り元も含め、円板の縁が全色で届かない標本は重みが 0
        float inner = rDisc - 0.5 * spacing;
        if (inner > backgroundReach && abs(layerS.g) < (inner - caReach) * farShare) discShare = 0.0;
        #endif
        if (discShare > 1e-3) {
            float cocSignedS = layerS.g / discShare;
            vec3 cocS3 = abs(cocSignedS + lca);
            vec3 colorS = sanitizeColor((rawS.rgb - nearS.rgb) / (1.0 - nearS.a));
            float rim = bokehRim(r, rDisc, cocSignedS, apodBeta, apodNorm) * discShare;
            #undef discShare
            /*
             * 中心より手前で、ボケが中心よりサンプル間隔の半分ほど大きい送り元は、中心を覆う前景として前景層に数える
             * 背景層に入れると中心の重み 1 と平均されて広がりが弱まり、小さな前ボケの草や柵が元の形のまま切り抜いたように残った
             */
            float occluder = smoothstep(DOF_OCCLUDER_COC.x * spacing, DOF_OCCLUDER_COC.y * spacing, -cocSignedS - nearCoc0);
            if (occluder > 0.0) {
                vec3 occluded = saturate((cocS3 - rDisc) / spacing + 0.5) * (rim * occluder) / coverageArea(cocS3, spacing);
                nearSum += colorS * occluded;
                nearWeight += occluded;
                #if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF
                nearMoment -= occluded.g * cocSignedS;
                #endif
                rim *= 1.0 - occluder;
            }
            vec3 cocEff = cocSignedS > cocSigned0 ? min(cocS3, coc03) : cocS3;
            cocEff = max(cocEff, fillCoc);
            vec3 coverage = saturate((cocEff - rDisc) / spacing + 0.5) * rim;
#if defined LENS_AXIAL_CA && defined SPECULAR_SPARKLE && defined TAA
            vec3 sparkleS = colorS * saturate(rawS.a);
            sparkleSum += sparkleS * coverage.g;
            sparkleWeight += coverage.g;
            colorS -= sparkleS;
#endif
            bgSum += colorS * coverage;
            bgWeight += coverage;
        }
        if (nearS.a > 1e-3) {
            float cocN = layerS.r / nearS.a;
            vec3 cocN3 = cocN - lca;
            vec3 colorN = sanitizeColor(nearS.rgb / nearS.a);
#if defined DOF_TRACE_ACTIVE
            if (wide > 0.0) {
                ivec2 q = min(ivec2(uvS * viewSize() * 0.5), (ivec2(viewSize()) - 1) / 2);
                traceShare += vec2(hdrFromStore(texelFetch(TEX_DOF_BACKGROUND, q, 0)).a, 1.0) * nearS.a;
            }
            nearExtent += vec2(cocN, 1.0) * (nearS.a * saturate((cocN - rDisc) / spacing + 0.5));
#endif
            #if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF
            // 至近の円板では前景の割合が 1 で、奥へ回る重みは 0。雨の前後判定も同じ重みで集める
            if (wide == 1.0) {
                if (cocN + caReach < inner) continue;
                vec3 w = saturate((cocN3 - rDisc) / spacing + 0.5) * nearS.a / coverageArea(cocN3, spacing);
                nearSum += colorN * w;
                nearWeight += w;
                nearMoment += w.g * cocN;
                continue;
            }
            #endif
            // 縁の明るいレンズでも、大きな前ボケの一部が口径食で欠けた時に被覆率が落ちて背景が浮かないようにする
            float rim = mix(bokehRim(r, rDisc, -cocN, apodBeta, apodNorm), 1.0, wide) * nearS.a;
            /*
             * 中心が前ボケで、送り元がそれより奥 (ボケが小さい) なら、中心の面に隠れる背景として扱う
             * 前ボケの半径は距離に反比例するので、比で同じ面 (3% ほど) を手前に含める
             */
            float front = nearCoc0 > 0.0 ? smoothstep(DOF_NEAR_BEHIND.x, DOF_NEAR_BEHIND.y, cocN / nearCoc0) : 1.0;
            // 至近の花の板が交差する所で、中心が別の板に変わっても前景の積分から送り元を急に外さない
            front = mix(front, 1.0, wide);
            vec3 coverage = saturate((cocN3 - rDisc) / spacing + 0.5) * rim;
            vec3 w = coverage * front / coverageArea(cocN3, spacing);
            nearSum += colorN * w;
            nearWeight += w;
            #if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF
            nearMoment += w.g * cocN;
            #endif
            vec3 behind = saturate((max(min(cocN3, coc03), fillCoc) - rDisc) / spacing + 0.5) * (rim * (1.0 - front));
            bgSum += colorN * behind;
            bgWeight += behind;
        }
    }

    vec3 nearColor = nearSum / max(nearWeight, vec3(1e-8));
#ifdef DOF_TRACE_ACTIVE
    // 標本のループの後でしか使わない。先に読むとループの間レジスタを占め、大径の前ボケの集積が遅くなる
    vec4 restored = vec4(0.0);
    if (wide > 0.0) restored = sampleDofBackground(gl_FragCoord.xy);
    // ごく近いと 1 テクセルが円盤より大きくなる。背景や被覆率まで同じ幅で均すと合焦した線が欠ける
    const vec2 detailReach = vec2(0.05, 0.14);
    const float detailScale = 2.0;
    // タイルから補間した届く半径は帯の端の 1 タイルで急に縮み、粗い色への置き換えが階段状に切れる。中心を覆った前景の半径を使う
    float coverReach = nearExtent.x / max(nearExtent.y, 1e-8);
    float soften = wide * smoothstep(detailReach.x, detailReach.y, coverReach / viewHeight);
    // 明るい芯を粗い色や被覆圧縮で置き換えると、背後の面の有無で光量が急変する。口径内の露光量で連続的に外す
    const vec2 highlightRange = vec2(0.18, 0.75);
    float diffuseShare = 1.0;
    float glassShare = 0.0;
    // 奥の面の有無で前景色を切り替えると、完全に覆った灯具にも背景の角が写る
    if (soften > 0.0) {
        vec4 coarse = hdrFromStore(textureLod(TEX_DOF_NEAR, uv, log2(coverReach * detailScale)));
        // ガラスの細い枠から離れた光源の色まで混ぜると、背後の街灯の像が枠の両側に二重に広がる
        const vec2 glassRange = vec2(0.01, 0.15);
        glassShare = smoothstep(glassRange.x, glassRange.y, coarse.a) * soften;
        coarse.a = textureLod(TEX_DOF_LAYER, uv, log2(coverReach * detailScale)).a;
        soften *= 1.0 - glassShare;
        if (coarse.a > 0.0) {
            vec3 average = coarse.rgb / coarse.a;
            // 円盤の外で積分値だけが暗くなっても、粗いミップの明るい芯を戻して二重の輪を作らない
            float peak = max(maxOf(average), maxOf(nearColor)) * frameData.exposure;
            diffuseShare = 1.0 - smoothstep(highlightRange.x, highlightRange.y, peak);
            soften *= diffuseShare;
            nearColor = mix(nearColor, average, soften * smoothstep(0.0, 0.25, coarse.a));
        }
    }
#endif
    // サンプル 1 個が受け持つ面積 (円板の空間) x 送り元の円板に対する覆い = 前景が中心を覆う割合
    vec3 alpha = saturate(nearWeight * (PI * radius * radius / max(accepted, 1.0)));
    vec3 result = (bgSum + nearColor * DOF_BACKGROUND_FALLBACK) / (bgWeight + DOF_BACKGROUND_FALLBACK);
#if defined LENS_AXIAL_CA && defined SPECULAR_SPARKLE && defined TAA
    result += sparkleSum / (sparkleWeight + DOF_BACKGROUND_FALLBACK);
#endif
#ifdef DOF_CLOSE_FOREGROUND
    // 粗いミップで補うのは背景が隠れた所だけ。花の細い縁で背景の模様が平均色に切り替わるのを防ぐ
    if (wide > 0.0) {
        if (centerNear == 0.0) {
#if defined DOF_TRACE_ACTIVE
            // 大径用の標本間隔では 1〜2 px の後ボケも粗い平均色に変わる。補った面の足跡に近い所は原画を保つ
            float focus = 1.0 - dofNearShare(abs(cocSigned0));
#else
            float focus = 1.0 - smoothstep(0.5, 1.0, abs(cocSigned0));
#endif
            result = mix(result, sanitizeColor(hdrFromStore(centerRaw.rgb)), wide * focus);
        } else if (filteredLayer.a < 1.0) {
            // 太い境界の裏は半幅のミップから、前景の色を引いた背景だけを延ばす
            float fillLod = max(lod - 1.0, 0.0);
            vec4 layer = textureLod(TEX_DOF_LAYER, uv, fillLod);
#ifdef DOF_TRACE_ACTIVE
            layer.b = max(layer.b, 0.0);
#endif
            float visible = 1.0 - layer.a;
            if (visible > DOF_FOCUS_SHARE.x && layer.b == 0.0) {
                vec3 raw = hdrFromStore(textureLod(colortex0, uv, fillLod).rgb);
                vec3 nearPart = hdrFromStore(textureLod(TEX_DOF_NEAR, uv, fillLod).rgb);
                float focus = 1.0 - smoothstep(0.5, 1.0, abs(layer.g) / visible);
                float weight = smoothstep(DOF_FOCUS_SHARE.x, DOF_FOCUS_SHARE.y, visible);
                result = mix(result, sanitizeColor((raw - nearPart) / visible), wide * focus * weight);
            }
            // 手前の縁にも細い茎と同じ補間を使い、合焦面に切り替わる位置で色が飛ぶのを防ぐ
            // 粗いミップの格子では境界の直前でも前景率が 1 近くになるので、実際に見える背景までの距離でつなぐ
            float thin = 1.0 - smoothstep(DOF_THIN_LAYER.x, DOF_THIN_LAYER.y, filteredLayer.a);
            const ivec2 offsets[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
            vec3 focusSum = vec3(0.0);
            float focusWeight = 0.0;
            for (int i = 0; i < 4; i++) {
                ivec2 p = clamp(texel + DOF_FOCUS_TAP * offsets[i], ivec2(0), ivec2(viewSize()) - 1);
                vec4 tap = texelFetch(TEX_DOF_LAYER, p, 0);
#ifdef DOF_TRACE_ACTIVE
                tap.b = max(tap.b, 0.0);
#endif
                if (tap.a + tap.b > 0.0 || abs(tap.g) >= 1.0) continue;
                float weight = 1.0;
                // 先端の色で埋めると背景の縞がタップの幅だけずれて二重に出る。縁に一番近い合焦色を使う
                for (int j = DOF_FOCUS_TAP - 1; j > 0; j--) {
                    ivec2 q = clamp(texel + j * offsets[i], ivec2(0), ivec2(viewSize()) - 1);
                    vec4 neighbor = texelFetch(TEX_DOF_LAYER, q, 0);
#ifdef DOF_TRACE_ACTIVE
                    neighbor.b = max(neighbor.b, 0.0);
#endif
                    if (neighbor.a + neighbor.b > 0.0 || abs(neighbor.g) >= 1.0) break;
                    p = q;
                    weight += 1.0;
                }
                weight = max(thin, weight / float(DOF_FOCUS_TAP));
                focusSum += sanitizeColor(hdrFromStore(texelFetch(colortex0, p, 0).rgb)) * weight;
                focusWeight += weight;
            }
            if (focusWeight > 0.0) result = mix(result, focusSum / focusWeight, wide * min(focusWeight, 1.0));
        }
    }
#endif
#if defined DOF_TRACE_ACTIVE
    // 画面で拾える奥の面も、追跡できた面もない時、最後の 1 標本が消える所に段が出るのを防ぐ
    const float visibleShare = 0.12;
    float backgroundSupport = smoothstep(0.0, visibleShare * sampleCountF, bgWeight.g);
    if (wide > 0.0 && (alpha.g > 0.0 || entitySum > 0.0)) {
        // 復元色を使う範囲も元のマスクではなく口径内の被覆で決める
        float blend = wide * smoothstep(0.0, visibleShare, alpha.g);
#if defined DOF && (defined SPECULAR_SPARKLE || defined BLOOM)
        if (centerRaw.a >= 0.0) centerRaw.a = blend;
#endif
        // 可視側では縁を越えた範囲だけをつなぐ。口径全域を半解像度の面で覆うと合焦した木目まで鈍る
        const float transitionScale = 0.45;
        const float minTransitionLod = 3.5;
        float broad = smoothstep(DOF_WIDE_REACH.x, DOF_WIDE_REACH.y, nearReach / viewHeight);
        float entityCoverage = alpha.g;
        // 茎や花の裏は口径内の隙間から見える画面の背景のほうが主画像に近い。追跡した面と口径の平均色は植物の割合だけ外す
        // 茎の間の隙間より狭いミップで測ると、隙間の中だけ追跡した面に替わる
        const float shareFloor = 1e-3;
        float unplanted = 1.0 - saturate(plantShare.x / max(plantShare.y, shareFloor));
        restored *= unplanted;
        // 中心 1 点の復元率は、厚い前景で追跡を始められない所や空の照会点の境で画素単位に跳ぶ。口径内の前景の標本の平均へ寄せる
        if (restored.a > 0.0) {
            float known = smoothstep(0.0, visibleShare * sampleCountF, traceShare.y);
            restored *= mix(1.0, traceShare.x / max(traceShare.y, shareFloor) / restored.a, known);
        }
        // 大径ではミップの箱が葉の穴に収まると、口径被覆が十分でも合焦色に切り替わってしまう
        if (broad < 1.0) {
            float transitionLod = max(minTransitionLod, log2(nearReach * transitionScale));
            float vicinity = textureLod(TEX_DOF_LAYER, uv, transitionLod).a;
            // 中径では葉の側面だけで被覆が途切れる。人物の輪郭に空の筋を残さないよう周囲の被覆でつなぐ
            entityCoverage = max(entityCoverage, vicinity);
            blend *= mix(smoothstep(0.0, visibleShare, vicinity), 1.0, broad);
        }
        // 柵のように面を引けない所で原画が 1 px だけ残ると、前景の透けた縁に筋が立つ
        // 小径では広い口径から拾うと近くの点光源が漏れるので、縁の近傍の色を残す
        if (broad < 1.0 && blend > 0.0 && restored.a < 1.0) {
            const float edgeLod = 2.0;
            vec4 layer = textureLod(TEX_DOF_LAYER, uv, edgeLod);
            layer.b = max(layer.b, 0.0);
            float visible = 1.0 - layer.a;
            if (visible > DOF_FOCUS_SHARE.x && layer.b == 0.0) {
                vec3 raw = hdrFromStore(textureLod(colortex0, uv, edgeLod).rgb);
                vec3 front = hdrFromStore(textureLod(TEX_DOF_NEAR, uv, edgeLod).rgb);
                float weight = blend * (1.0 - restored.a) * unplanted * smoothstep(DOF_FOCUS_SHARE.x, DOF_FOCUS_SHARE.y, visible);
                result = mix(result, sanitizeColor((raw - front) / visible), weight * (1.0 - broad));
            }
        }
        // 追跡で埋まらない分だけ、手前の色を除いた同じ口径で縁の両側をつなぐ
        if (broad > 0.0 && uncovered.a > 0.0 && restored.a < 1.0) {
            const float edgeCoverage = 0.44;
            const float kernelMean = 1.0 / 3.0;
            float support = smoothstep(0.0, visibleShare * kernelMean * sampleCountF, uncovered.a);
            float weight = broad * smoothstep(0.0, edgeCoverage, alpha.g) * (1.0 - restored.a) * unplanted;
            result = mix(result, sanitizeColor(uncovered.rgb / uncovered.a), weight * support);
        }
        result = result * (1.0 - blend * restored.a) + blend * restored.rgb;
        // 隠れた面には主画像の直接光がない。奥にもボケがある時は口径全体でつなぎ、合焦した面の細部は残す
        if ((broad > 0.0 || entitySum > 0.0) && uncovered.a > 0.0) {
            const float supportShare = 0.025;
            const vec2 defocusRange = vec2(0.01, 0.08);
            float support = smoothstep(0.0, supportShare * sampleCountF, uncovered.a);
            vec3 ambient = sanitizeColor(uncovered.rgb / uncovered.a);
            float defocus = (defocusSum.x / defocusSum.y) * REFERENCE_HEIGHT / viewHeight;
            float fill = smoothstep(defocusRange.x, defocusRange.y, defocus);
            // ボクセルに無い物は葉の隙間だけで復元が切れる。口径内で見える分を周りにも連続的に残す
            const float entityThreshold = 0.02;
            float entity = smoothstep(0.0, entityThreshold * uncovered.a, entitySum);
            entity *= smoothstep(0.0, visibleShare, min(wide, entityCoverage));
            result = mix(result, ambient, max(fill * (1.0 - glassShare) * broad * blend, entity) * support * unplanted);
        }
        backgroundSupport = max(backgroundSupport, blend * restored.a);
    }
    if (wide > 0.0) {
        // 画面に収まらない口径では、中心付近の飽和した被覆だけを圧縮し、縁の傾きは保つ
        // 葉の穴で手前の模様が浮かないよう、画面と追跡のどちらで奥の光を得ても同じ曲線にする
        const vec2 veilReach = vec2(0.08, 0.20);
        const float veilKnee = 0.35;
        const float veilSlope = 0.75;
        // 面を復元できない時は口径積分の色を使う。粗い色と被覆の圧縮を重ねると遠景と明るさが揃い、縁だけが際立つ
        float veil = smoothstep(veilReach.x, veilReach.y, nearReach / viewHeight) * restored.a * diffuseShare;
        alpha -= veilSlope * veil * backgroundSupport * sqr(max(alpha - veilKnee, 0.0));
    }
#endif
    #ifdef DOF_RAIN_LAYER
    result = result * (1.0 - resolved.a) + resolved.rgb;
    #endif
    #if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined DOF
    if (rainLayerActive()) {
        vec2 source = postSourceUv(uv) - removeTaaJitter(vec2(0.0));
        vec4 rain = dofRain(source);
        // 元の輪郭の内外で同じ送り元の奥行きを使う。雨が前景より近い時だけ前景の上にも重ねる
        if (nearWeight.g > 0.0 && rain.a > 0.0) {
            #ifdef DOF_TRACE_ACTIVE
            // 水面のきらめきや装備の正値を雨の負の逆深度に混ぜない
            vec4 moments = max(-textureGather(TEX_VELOCITY, source, 2), 0.0);
            #ifdef RAY_WATER_GLINT_SPLIT
            moments = max(moments, -textureGather(TEX_VELOCITY, source, 3));
            #endif
            vec2 f = fract(source * viewSize() - 0.5);
            float moment = mix(mix(moments.w, moments.z, f.x), mix(moments.x, moments.y, f.x), f.y);
            #else
            float moment = -textureLod(TEX_VELOCITY, source, 0.0).b;
            #endif
            if (moment > 0.0) {
                float rainCoc = -dofSignedCoc(field, rain.a / moment, maxRadius);
                float front = smoothstep(DOF_NEAR_BEHIND.x, DOF_NEAR_BEHIND.y, rainCoc * nearWeight.g / max(nearMoment, 1e-8));
                nearColor += (rain.rgb - nearColor * rain.a) * front;
            }
        }
        result = result * (1.0 - rain.a) + rain.rgb;
    }
    #endif
    result = mix(result, nearColor, alpha);
    outColor = vec4(hdrToStore(result), centerRaw.a);
}
