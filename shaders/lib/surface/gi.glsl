/*
 * GI / AO の参照口 (surface モジュール)
 */
#ifndef SURFACE_GI_GLSL
#define SURFACE_GI_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/frame_offset.glsl"
//@include "/lib/common/look_presets.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/slots.glsl"

/*
 * deferred11 のデノイズ済み結果 (colortex9。GI の履歴と同じ枠)
 * rgb = 間接光の照度 (空・ブロックライトの拡散に加算), a = AO (空の照度に掛ける)
 */
vec4 getIndirectLight(ivec2 texel) {
#if GI_MODE > 0 || AO_MODE > 0
    return texelFetch(TEX_GI, texel, 0);
#else
    return vec4(0.0, 0.0, 0.0, 1.0);
#endif
}

/*
 * 方式ごとの GI_STRENGTH の効き。既定の GI_STRENGTH = 2 で、どの方式でも日陰・地面を向く面が近い明るさになるように合わせる
 * - ボクセル RT: 1 (2 倍)
 * - RSM: 0.75 (1.5 倍)。可視性を見ないので、2 倍では壁越しの照り返し (箱の奥の壁) と草の照り返しの緑の濃さが強くなりすぎる
 * - SSGI: 0.5 (1 倍)。地面を向く面のレイの多くが画面外へ出て灰色の遠くの地面になり、2 倍では軒下が明るくなりすぎる
 */
#if GI_MODE == 1
    const float GI_MODE_GAIN = 0.75;
#elif GI_MODE == 2
    const float GI_MODE_GAIN = 0.5;
#else
    const float GI_MODE_GAIN = 1.0;
#endif
const float GI_EFFECTIVE_STRENGTH = GI_STRENGTH * GI_MODE_GAIN;

/*
 * ルックの照り返し (LK_GI_BOUNCE / LK_GI_BOUNCE_SAT)。レイが当たった面からの照り返しだけを強め、輝度を保ったまま彩度を上げる
 * 空へ抜けたレイ (空の光) は変えないので、日陰の空の光の強さは方式によらず LK_SKY_AMBIENT だけで決まる
 * 照り返しの光は空の光と同じくらいの明るさで混ざるので、そのままでは日の当たる草の照り返しが空の青と打ち消し合い、
 * 洞窟の入り口・白樺の幹が青緑の灰色にしかならない
 * 多重反射の履歴は強さで割ってから返すので (giHistoryAtPlayer)、強さは 1 回だけ掛かり発散しない
 * RSM は影マップの色 (shadowcolor0) が G バッファより緑が濃い (照り返しの G/R が草の 1.75 に対して 1.97) ので、彩度は半分だけ上げる
 */
#if GI_MODE == 1
    float bounceSat = mix(1.0, LK_GI_BOUNCE_SAT, 0.5);
#else
    float bounceSat = LK_GI_BOUNCE_SAT;
#endif
vec3 giBounceGrade(vec3 c, float saturation) {
    if (LK_GI_BOUNCE == 1.0 && bounceSat == 1.0) return c;
    return max(mix(vec3(luminance(c)), c, saturation), 0.0) * LK_GI_BOUNCE;
}
vec3 giBounceGrade(vec3 c) { return giBounceGrade(c, bounceSat); }

/*
 * 照り返しの光の出どころごとの、当たった面のアルベド (GI_SKY_BOUNCE_* / GI_BLOCK_BOUNCE_*)
 * 外から差し込んだ光が色の付いた床に当たって部屋がその色に染まるように、面の色を光の出どころごとに濃くする
 * 彩度を上げたアルベドは各成分を 1 で止める。量は外から入る光 (太陽・空・ブロックライト) にだけ掛け、
 * 多重反射の履歴 (前フレームの GI) には量を掛けない (giHistoryBounceAlbedo) ので、フレームを重ねる反射の利得は 1 未満のまま発散しない
 */
vec3 giSkyBounceAlbedo(vec3 albedo) {
    return min(applySaturation(albedo, GI_SKY_BOUNCE_SATURATION), 1.0) * GI_SKY_BOUNCE_STRENGTH;
}
vec3 giBlockBounceAlbedo(vec3 albedo) {
    return min(applySaturation(albedo, GI_BLOCK_BOUNCE_SATURATION), 1.0) * GI_BLOCK_BOUNCE_STRENGTH;
}

/*
 * 多重反射の履歴 (前フレームの GI) に掛けるアルベド。量は掛けず彩度だけ (各成分 1 以下なので反射の利得は 1 未満のまま)
 * 履歴は太陽・空の光とブロックライトが混ざった光で、出どころの割合は持っていないので、当たった面に今入る照度
 * (skyE / blockE) の輝度の比で 2 つの彩度を混ぜて代わりにする (照り返しの多くは同じ光の出どころから来るため)
 * 日の差す部屋は白い床の照り返しで壁が照らされ、色の付いた壁の色はこの 2 回目からの照り返しで回るので、ここに掛けないと彩度が効かない
 */
vec3 giHistoryBounceAlbedo(vec3 albedo, vec3 skyE, vec3 blockE) {
    if (GI_SKY_BOUNCE_SATURATION == 1.0 && GI_BLOCK_BOUNCE_SATURATION == 1.0) return albedo;
    float sky = luminance(skyE);
    float skyShare = sky / max(sky + luminance(blockE), EPS);
    float saturation = mix(GI_BLOCK_BOUNCE_SATURATION, GI_SKY_BOUNCE_SATURATION, skyShare);
    return min(applySaturation(albedo, saturation), 1.0);
}

/*
 * GI のレイが空の光も運ぶ (SSGI / ボクセル RT, 空のあるディメンション)
 * 空へ抜けたレイが方向ごとの空の色を返し、deferred30 は空の環境光 (方向の無いスカイライト x AO の遮蔽) をこれで置き換える。
 * 抜けたレイを 0 にして当たったレイの照り返しを空の光に足すと、軒下・洞窟の入り口・森の中で空の光の向きが無く、
 * 照り返しも二重になる。RSM (GI_MODE=1) は可視性を見ないので、空の環境光はスカイライトと AO のまま
 */
#if ((GI_MODE == 2 || GI_MODE == 3) && defined HAS_SKY) || defined GI_RAY_SKY
    #define GI_TRACES_SKY
#endif
/*
 * GI_VANILLA_SKYLIGHT が OFF の時 (GI_RAY_SKY) は、空の光をバニラのスカイライトでなくボクセルのレイだけで決める
 * - ボクセル RT: GI のレイが空の光も運ぶ。当たりまでの距離の上限を GI_SKY_RAY_DISTANCE まで伸ばし、照り返しが届く距離 (VOXEL_GI_DISTANCE)
 *   より遠い当たりは空を遮るだけにする (スカイライトが止めていた、届く距離より大きな洞窟の奥への空の光の漏れを、レイが空を見たかで止める)
 * - それ以外 (RSM / SSGI / GI なしで AO だけ): 空だけを見るボクセルのレイ (GI_SKY_RAYS) を deferred10 が別に張る。
 *   空の光はこのレイが運び、RSM と SSGI の地面の分と GI の照り返しは今までどおり
 * レイが追えない体積の外 (端は GI_VOXEL_FADE の幅で移る) は、バニラのスカイライトで絞った空の環境光のまま
 */
#if defined GI_RAY_SKY && GI_MODE != 3
    #define GI_SKY_RAYS
#endif
/*
 * GI_RAY_SKY の空の光に掛ける倍率。スカイライトを使う時の空の光の合計 (レイが運ぶ分 x GI_STRENGTH + スカイライトで残す向きの無い分
 * (1 - GI_SKY_OCCLUSION)) と同じにして、遮るものの無い屋外の明るさを変えない。RSM と GI なしの空の光は元から SH のままで 1
 */
#if GI_MODE >= 2
    #define GI_RAY_SKY_GAIN mix(1.0, GI_EFFECTIVE_STRENGTH, LOOK_GI_SKY_OCCLUSION_SETTING)
#else
    #define GI_RAY_SKY_GAIN 1.0
#endif
/*
 * ボクセル RT の空へ抜けたレイに掛けるスカイライトの絞り。遮蔽はレイが見るので、スカイライトは
 * 届く距離 (VOXEL_GI_DISTANCE) より大きな洞窟の奥へ空の光が漏れるのを止めるだけに使う (スカイライト 0 で 0、5 段で 1)
 * GI_RAY_SKY ではスカイライトを使わない
 */
const float GI_SKY_GATE_LIGHTMAP = 0.35;
float giVoxelSkyGate(float skyLm) {
#ifdef GI_RAY_SKY
    return 1.0;
#else
    return smoothstep(0.0, GI_SKY_GATE_LIGHTMAP, skyLm);
#endif
}

/*
 * ボクセル RT の範囲 (カメラ追従の体積) の中での重み。体積の端から GI_VOXEL_FADE ブロックで 1 -> 0 に落とし、
 * 外の空の環境光 (スカイライトと SH) へ溶かす。レイが追えない外で GI が 0 になる境目が、空から降りる時に体積の下面が地面を横切る線として見えた
 * 幅は各軸の長さの 3/8 まで (voxelEdgeFade)
 */
#if GI_MODE == 3 || defined GI_RAY_SKY
#if VOXEL_FAR_RANGE > 0
// 窓の外のボクセル (lib/light/voxel_far.glsl) があれば、中身がある所 (影の距離と描画距離でも切れる) の端で溶かす
float giVoxelWeight(vec3 playerPos) { return voxelFarDataWeight(playerPos, float(GI_VOXEL_FADE)); }
#else
float giVoxelWeight(vec3 playerPos) { return voxelEdgeFade(playerToVoxel(playerPos), float(GI_VOXEL_FADE)); }
#endif
#endif

/*
 * 空だけを見るレイ (GI_SKY_RAYS) で空を決める重み。窓の外のボクセルが無い時は、縦の幅を GI_SKY_VOXEL_FADE_Y に縮める
 * 空のレイは多くが上向きで、窓の上の面を出たレイは本当に空が見えていることが多い。GI と同じ縦の幅 (高では縦 128 の上下 32 ずつ) では、
 * カメラから高さ 32 ブロックでスカイライトへ戻り、谷の底や高台の下の面の空の遮りが届かなかった
 * 窓の上のすぐ外に天井がある所 (窓の上端の近くの張り出しの下) は、この幅の中だけ空が漏れる
 */
#ifdef GI_SKY_RAYS
#if VOXEL_FAR_RANGE > 0
float giSkyVoxelWeight(vec3 playerPos) { return giVoxelWeight(playerPos); }
#else
const float GI_SKY_VOXEL_FADE_Y = 8.0;
float giSkyVoxelWeight(vec3 playerPos) {
    vec3 v = playerToVoxel(playerPos);
    vec3 d = min(v, vec3(VOXEL_SIZE) - v);
    vec3 margin = min(vec3(float(GI_VOXEL_FADE), GI_SKY_VOXEL_FADE_Y, float(GI_VOXEL_FADE)), vec3(VOXEL_SIZE) * 0.375);
    return saturate(minOf(d / margin));
}
#endif
#endif

// RSM は可視性を見ないので、スカイライトがこの範囲で 0 -> 1 になるように絞る (deferred10)。deferred30 が SH から引く地面の分も同じ絞り
const float RSM_SKYLIGHT_MIN = 0.1;
const float RSM_SKYLIGHT_MAX = 0.6;

/*
 * バニラのスカイライト [0,1] -> 空の照度に掛ける可視率
 * バニラは 1 段 = 1/15 の線形だが、実際の空の見え方は開口部から離れると急に落ちる。
 * 3 乗寄りの曲線で洞窟の奥を暗くしつつ、開口部付近 (0.8 以上) はほぼ 1 に保つ
 */
float skylightCurve(float lm) {
#ifndef HAS_SKYLIGHT
    // ネザー・エンドはスカイライトが常に 0 なので、掛けると環境光 (prepare1 の一様な SH) が全部消えて真っ黒になる
    // バニラのディメンションの環境光と同じく、場所によらず一様に当てる
    return 1.0;
#else
    float x = saturate(lm);
    return x * x * (0.25 + 0.75 * x);
#endif
}

/*
 * 低解像度パス (GI_RES / 反射) のジッター: 2x2 ブロックの中の 1 ピクセルを 4 フレームで巡回する
 * デノイズ側はこのオフセットで低解像度テクセルが表すフル解像度のピクセルを復元する
 */
const ivec2 LOW_RES_OFFSETS[4] = BAYER2_ORDER;

ivec2 lowResOffset(int frame) { return LOW_RES_OFFSETS[frame & 3]; }

/*
 * GI のレイの乱数: ブルーノイズを低解像度の画素で読み (2x2 の巡回の画素で読むと 2 画素おきになり、ブルーノイズの性質が崩れる)、
 * 全画素を同じだけずらす回転 (Cranley-Patterson) を r2(フレーム x サンプル数) で進める
 * 1 画素の方向がフレームをまたいで 1 本の R2 列になるので、時間方向の蓄積で方向が層別され、空間フィルタも隣と打ち消し合う
 * (テクスチャの位置を毎フレームずらすだけでは、1 画素の時間方向の並びは白色ノイズに近い)
 * 周期で回すのは、frameCounter を掛けたままだと float の精度で列が崩れるため
 * deferred10 (GI) と deferred10_a (反射光) が同じ画素で同じ値を使う
 */
const int GI_NOISE_PERIOD = 1023;
vec4 giRayNoise(ivec2 low) {
    int n = (frameCounter & GI_NOISE_PERIOD) * GI_SAMPLES;
    return fract(blueNoise(low, 0) + vec4(r2Sequence(n), vec2(r1Sequence(n))));
}

#endif
