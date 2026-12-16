/*
 * 被写界深度の画素ごとのボケ半径 (post モジュール)
 * composite18 (タイル)、composite22 の compute (層) と fragment (本体) で同じ値を使う。値がずれると前景の層と本体の判定が食い違う
 */
#ifndef POST_DOF_GLSL
#define POST_DOF_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/glass_depth.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/post/post_constants.glsl"
//@include "/lib/post/lens_presets.glsl"
//@include "/lib/post/camera.glsl"
//@include "/lib/post/lens_optics.glsl"

float dofDistance(float depth) {
    return depth >= 1.0 ? far * 4.0 : linearizeDepth(depth);
}

// カメラから約 11 cm までは地形も手の深度域に入るので、最前面の材質で手だけを残す
bool dofIsHand(ivec2 p, float depth) {
    if (!isHandDepth(depth)) return false;
    if (depth < texelFetch(depthtex1, p, 0).r) {
        return isHandMaterial(decodeId8(unpack2x8(texelFetch(colortex5, p, 0).a).x));
    }
    return isHandMaterial(decodeId8(texelFetch(colortex1, p, 0).a));
}

/*
 * ボケの計算に使う深度。水中から見た水面は水の外の景色を映す窓なので、面そのもの (数ブロック先) の深度で数えると
 * 水の外の遠景が手前の物としてすべてぼける。面の向こうの深度 (depthtex2) で数える
 * オートフォーカス (lib/post/autofocus.glsl) も水中では水面を焦点に入れず、同じ深度を見る
 * ガラスの枠とすりガラスの模様は、透過の印があっても表面の深度でぼかす。透過する芯は奥の深度でぼかす。面の深度で揃えると、
 * ガラスに焦点を合わせた時だけガラス越しの奥までピントが合って見える
 */
float dofDepth(ivec2 sourceTexel, float depth0) {
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    uint data = uint(round(texelFetch(colortex5, sourceTexel, 0).a * UNORM16_MAX));
    int mat = int(data & 255u);
    #if TRANSLUCENT_BLOCK_MATERIAL == 2
    // 霜の散乱は弱くても、模様の深度は透過像ではなくガラス面にある
    const uint background = uint(STAINED_GLASS_DOF_BEHIND) << 8u;
    const uint focusFlags = uint(STAINED_GLASS_DOF_BEHIND | TRANSLUCENT_FROSTED) << 8u;
    bool useBackground = (data & focusFlags) == background;
    #else
    bool useBackground = translucentHasBackgroundDepth(data);
    #endif
    if (isGlassMaterial(mat) && useBackground) return texelFetch(depthtex1, sourceTexel, 0).r;
    return mat == MAT_WATER && isEyeInWater != 0 ? texelFetch(depthtex2, sourceTexel, 0).r : depth0;
#else
    vec2 data = unpack2x8(texelFetch(colortex5, sourceTexel, 0).a);
    int mat = decodeId8(data.x);
    bool stainedGlassBehind = mat == MAT_STAINED_GLASS && (decodeId8(data.y) & STAINED_GLASS_DOF_BEHIND) != 0;
    return stainedGlassBehind || (mat == MAT_WATER && isEyeInWater != 0) ? texelFetch(depthtex2, sourceTexel, 0).r : depth0;
#endif
}

// 画面の位置ごとに変わるボケの条件 (深度を読む位置・ピントの距離・出力の拡大率・像面の焦点ずれ)
struct DofField {
    ivec2 sourceTexel;
    float r2;
    float rhoField;
    vec2 warpMag;
    float cocMag;
    float focus;
    vec2 fieldCoc;
    float cocBias;
};

DofField dofField(ivec2 texel) {
    DofField f;
    vec2 uv = (vec2(texel) + 0.5) * texelSize();
    // 歪曲・魚眼を TAA で組み立てた時は colortex0 が出力の座標なので、深度は元画像の位置で読む (lib/post/lens.glsl)
    f.sourceTexel = LENS_WARP_TAA ? postSourceTexel(uv) : texel;
    // 収差の強さを決める半径。魚眼は final で再投影されるので、出力 (レンズの画角) 側の半径で引く
#if LENS_PROJECTION == 1
    f.rhoField = lensFieldRho(uv);
    f.r2 = f.rhoField * f.rhoField;
#else
    f.r2 = lensRadius2(uv);
    f.rhoField = sqrt(f.r2);
#endif
    /*
     * TAA で組み立てた時は、画面がすでに出力の座標なので出力の半径で引く
     * ボケの大きさ (元画像の画素) は出力の拡大率を掛けて直し、放射と接線の拡大率の差はボケの縦横比にする
     */
    f.warpMag = postMagnification(uv);
    f.cocMag = 1.0;
    if (LENS_WARP_TAA) {
        lensProjectUv(uv, f.rhoField);
        f.r2 = f.rhoField * f.rhoField;
        f.cocMag = sqrt(f.warpMag.x * f.warpMag.y);
    }
#ifdef LENS_SWIRL
    const float fieldCurvature = LP_FIELD_CURVATURE * LENS_FIELD_CURVATURE_SCALE;
#else
    const float fieldCurvature = 0.0;
#endif
    // 像面湾曲: 正は周辺ほどピントが手前に来る (背景のボケが周辺で増える)、負は奥に来る
    f.focus = max(cameraFocusDistance(), 0.1) / max(1.0 + fieldCurvature * f.r2, LENS_FIELD_CURVATURE_MIN);
    /*
     * 処方の像面湾曲・非点収差 (lib/post/lens.glsl lensFieldDefocus): 像面の焦点ずれをボケ半径に足す
     * 子午と球欠の平均はボケの大きさに、差はボケの縦横比 (dof.fsh の axisScale) に効く
     */
#if defined LENS_SWIRL && defined LENS_FIELD_TABLE
    f.fieldCoc = lensFieldDefocus(f.rhoField);
#else
    f.fieldCoc = vec2(0.0);
#endif
    f.cocBias = 0.5 * (f.fieldCoc.x + f.fieldCoc.y);
    return f;
}

// 実絞り・固定絞りでは口径を変えず、ボケの量で作画する時だけ至近の模様より円盤を大きくする
#if DOF_APERTURE_MODE == 0 && !defined EXPOSURE_CAMERA && !defined LENS_FIXED_APERTURE && !defined LENS_TELESCOPE
    #define DOF_CLOSE_FOREGROUND
#endif
const vec2 DOF_CLOSE_DISTANCE = vec2(0.5, 1.3);
const vec2 DOF_CLOSE_DEFOCUS = vec2(0.2, 0.7);
const float DOF_CLOSE_GAIN = 3.0;
const float DOF_CLOSE_LIMIT = 0.21;
const vec2 DOF_WIDE_REACH = vec2(0.025, 0.055);
#if DOF_QUALITY == 0
const int DOF_WIDE_SAMPLES = 64;
#elif DOF_QUALITY == 1
const int DOF_WIDE_SAMPLES = 96;
#else
const int DOF_WIDE_SAMPLES = 144;
#endif

float dofNearLimit() {
#ifdef DOF_CLOSE_FOREGROUND
    return min(dofMaxRadius() * DOF_CLOSE_GAIN, DOF_CLOSE_LIMIT * viewHeight);
#else
    return dofMaxRadius();
#endif
}

float dofObjectCoc(DofField f, float dist) {
    float coc = circleOfConfusion(dist, f.focus) * f.cocMag;
#ifdef DOF_CLOSE_FOREGROUND
    // マクロ撮影でピントの近くまで強めると、合焦した花までぼける
    float close = 1.0 - smoothstep(DOF_CLOSE_DISTANCE.x, DOF_CLOSE_DISTANCE.y, dist);
    float defocus = smoothstep(DOF_CLOSE_DEFOCUS.x, DOF_CLOSE_DEFOCUS.y, 1.0 - dist / f.focus);
    coc *= mix(1.0, DOF_CLOSE_GAIN, close * defocus);
#endif
    return coc;
}

// 符号付きのボケ半径 (px、負 = 前ボケ)。像面の焦点ずれを足して上限で止めたもの
float dofSignedCoc(DofField f, float dist, float maxRadius) {
    return clamp(dofObjectCoc(f, dist) + f.cocBias, -maxRadius, dofMaxRadius());
}

/*
 * 軸上色収差: 波長ごとにピント位置がずれる。緑を基準に赤と青 (マゼンタ) のボケ半径を負の側へずらすと、
 * 前ボケの縁が紫、後ボケの縁が緑に色付き、ピント面の明るい縁にも紫のにじみが出る (補正不足の大口径レンズの典型)
 */
vec3 dofAxialCa() {
#ifdef LENS_AXIAL_CA
    return -vec3(1.0, 0.0, 0.85) * (LENS_AXIAL_CA_PX * LP_AXIAL_CA * lensApertureFactor() * viewHeight / REFERENCE_HEIGHT);
#else
    return vec3(0.0);
#endif
}

// 前ボケを前景の層に入れ始める半径と、全部入れる半径 (DOF_SAMPLE_SPACING の倍数)
const vec2 DOF_NEAR_LAYER_COC = vec2(0.5, 1.0);
/*
 * 前ボケの届く半径を集めるタイルの 1 辺 (px)。composite18 と composite22 の compute の local_size と同じ値にする
 * 画素ごとに決まった数の点で探すと、細い柵や葉の前ボケを取りこぼして元の輪郭の形に切れたので、タイルの中の全画素の最大を周りへ広げる
 */
const int DOF_TILE_SIZE = 16;

/*
 * 前ボケの半径 (px) のうち、前景の層 (composite22 が上から重ねる層) に入れる割合
 * 小さな前ボケは背景の層のまま、中心の画素を重み 1 で残す。前景の層は中心も周りのサンプルと同じに扱うので、
 * サンプル間隔より小さなボケを入れると、近くに大きな前ボケがある所だけ間隔の分ぼやける
 */
float dofNearShare(float nearCoc) {
    float spacingLimit = DOF_SAMPLE_SPACING * viewHeight / REFERENCE_HEIGHT;
    return smoothstep(DOF_NEAR_LAYER_COC.x, DOF_NEAR_LAYER_COC.y, nearCoc / spacingLimit);
}

// タイル (DOF_TILE_SIZE 四方) の数。前ボケの届く半径を周りへ広げた値は、生のタイルの下に並べる
ivec2 dofTileCount() { return (ivec2(viewSize()) + DOF_TILE_SIZE - 1) / DOF_TILE_SIZE; }

#endif
