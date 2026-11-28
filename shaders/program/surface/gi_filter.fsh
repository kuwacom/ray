/*
 * deferred12 (と deferred13): GI の時間の蓄積の後の空間フィルタ (colortex9 -> colortex9、GI_DENOISE 3 で 1 段、4 で間隔を倍にした 2 段目も)
 * surface モジュール (lib/surface)
 *
 * deferred11 は生値を 5x5 で均してから時間で混ぜるので、残るノイズはそのフィルタの幅 (10 画素前後) で相関した
 * ゆっくり形を変えるまだらになる。暗所 (当たりが稀・空の開口が小さい) ほどまだらの振幅が大きく、露出で持ち上がって見える
 * 蓄積の後の値を、同じ面の近傍で 3x3 (間隔 GI_FILTER_STEP 画素) に均して履歴にも戻す。履歴へ戻した分はフレームを重ねるごとに
 * 広がり、履歴の長さ n で幅 約 sqrt(n) 倍まで均される (同じ面の上での拡散。面の縁・法線の違いでは止める)
 * 明るさの段差は、蓄積の後の揺れの推定 (速い履歴の分散 / 蓄積の長さ) の数倍を超えたら止め、照明の形は残す
 * AO は画面空間の細かい陰なので均さない
 */
//@include "/lib/common/common.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/temporal.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/surface/gi.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/pre_exposure.glsl"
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
#include "/lib/common/encoding.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/temporal.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/buffers/slots.glsl"
#include "/lib/surface/gi.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/pre_exposure.glsl"
// END GENERATED includes

in vec2 texcoord;

/* RENDERTARGETS: 9 */
layout(location = 0) out vec4 outGi;

#ifdef GI_FILTER_WIDE
// 2 段目 (deferred13、GI_DENOISE 4): 倍の間隔 (a-trous の 2 段目)
const int GI_FILTER_STEP = 4 * GI_RES;
#else
const int GI_FILTER_STEP = 2 * GI_RES;      // タップの間隔 (画素)。deferred11 の 5x5 の幅の半分ほど
#endif
// 溶岩の面 (2/16 低い) と岸のような高さの違う平行な面を混ぜない幅 (照度はそこで本当に段になる。0.01 ではネザーの溶岩の湖が 1 割暗く寄った)
const float GI_FILTER_PLANE_REL = 0.004;    // 中心の面からの距離の許容 (視線距離に対する比)
const float GI_FILTER_PLANE_ABS = 0.02;     // 同 (ブロック)
const float GI_FILTER_LUM_K = 3.0;          // 明るさの差の許容 = 蓄積の後の揺れの標準偏差 x この数
const float GI_FILTER_LUM_REL = 0.03;       // 同、輝度に対する比の分 (揺れの推定が 0 に近い所で、平らな面の小さな差は均す)
/*
 * 1 フレームの揺れ (速い履歴の標準偏差) が平均のこの倍を超える画素 (当たりが稀: 空の小さな開口の奥) は均さず、タップにも使わない
 * 稀な当たりを均して履歴へ戻すと、入口の空の光だけの洞窟で床の GI が 2〜3 割暗く寄り、表示の揺れも main の 1.5〜2 倍になった
 * (ゲーム 2、同じ回の比べ。このフィルタを外すと main と同じ程度)。タップからも外すのは、片側だけ取り込むと重みが対称でなくなるため
 */
const float GI_FILTER_RARE_CV = 1.0;
bool giFilterRare(vec4 info) { return info.a > GI_FILTER_RARE_CV * info.b; }

vec3 readGeoNormal(ivec2 texel) { return octDecode(unpack2x8(texelFetch(colortex2, texel, 0).b)); }

// 明るさの差の許容。蓄積の後の揺れ = 1 フレームの入力の標準偏差 (付属の a、P 倍) x 指数移動平均の 1/n の標準偏差の比 (1 / sqrt(2n - 1))
float giFilterLumTolerance(vec4 info, float lum) {
    float sigmaAcc = hdrFromStore(vec3(info.a)).x * inversesqrt(max(2.0 * info.r - 1.0, 1.0));
    return GI_FILTER_LUM_K * sigmaAcc + GI_FILTER_LUM_REL * lum + 1e-9 * PHYSICAL_DARKEST;
}

// 画素の中心を通る視線の、視線距離 1 の点 (view 空間)。位置は付属の視線距離 (g) を掛けて作り、深度を読まない
vec3 giFilterViewRay(vec2 pixel) {
    vec2 ndc = pixel / viewSize() * 2.0 - 1.0 - vec2(gbufferProjection[2][0], gbufferProjection[2][1]);
    return vec3(ndc / vec2(gbufferProjection[0][0], gbufferProjection[1][1]), -1.0);
}

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
    vec4 center = hdrFromStore(texelFetch(TEX_GI, texel, 0));
    // 付属の長さ 0 は空・手・履歴の無い画素 (deferred11 が書かない)
    vec4 info = texelFetch(TEX_GI_AUX, texel, 0);
    if (info.r <= 0.0 || giFilterRare(info)) {
        outGi = hdrToStore(center);
        return;
    }
    vec3 viewPos = giFilterViewRay(vec2(texel) + 0.5) * info.g;
    vec3 normal = readGeoNormal(texel);
    vec3 viewNormal = mat3(gbufferModelView) * normal;
    float lumC = luminance(center.rgb);
    float lumTol = giFilterLumTolerance(info, lumC);
    float planeTol = GI_FILTER_PLANE_REL * info.g + GI_FILTER_PLANE_ABS;
    ivec2 maxTexel = ivec2(viewSize()) - 1;

    /*
     * タップの格子を画素とフレームごとに回す。出力を履歴に戻すので、決まった向きの 3x3 では稀な当たり (空の小さな開口の奥) が
     * 格子の形の四角い塊に広がって見えた。回した格子は時間で均すと丸く広がる
     */
    // 角度は 2x2 の画素で共有する (隣の画素のタップが近くにまとまり、読みのキャッシュが効く)
#ifdef GI_FILTER_WIDE
    float angle = blueNoise(texel >> 1).y * HALF_PI;
#else
    float angle = blueNoise(texel >> 1).x * HALF_PI;
#endif
    mat2 rotation = mat2(cos(angle), sin(angle), -sin(angle), cos(angle)) * float(GI_FILTER_STEP);

    vec3 sum = center.rgb * 4.0;
    float wsum = 4.0;
    for (int i = 0; i < 9; i++) {
        if (i == 4) continue;
        ivec2 o = ivec2(i % 3, i / 3) - 1;
#ifdef GI_FILTER_WIDE
        // 2 段目は十字の 4 タップ (間隔が倍で読みがばらけて重いので数を半分に。角度は毎フレーム変わり、時間で丸く埋まる)
        if (o.x != 0 && o.y != 0) continue;
#endif
        ivec2 p = clamp(texel + ivec2(round(rotation * vec2(o))), ivec2(0), maxTexel);
        vec4 tapInfo = texelFetch(TEX_GI_AUX, p, 0);
        if (tapInfo.r <= 0.0 || giFilterRare(tapInfo)) continue;
        vec3 q = giFilterViewRay(vec2(p) + 0.5) * tapInfo.g;
        vec3 g = hdrFromStore(texelFetch(TEX_GI, p, 0).rgb);
        float lumG = luminance(g);
        /*
         * 許容は中心とタップの大きい方 (両側で同じ重み)。中心の側だけで決めると、稀な明るい当たりの画素は暗い周りを取り込んで
         * 暗くなるのに、揺れの小さい周りの画素はその明るい画素を取り込まず、当たりのエネルギーが消えて暗く偏る
         */
        // 法線は読まない (帯域が主の重さで、1 タップの読みを 3 -> 2 にした)。直角の面は中心の面からの距離で、角の線の数画素の他は止まる
        float w = (o.x == 0 || o.y == 0 ? 2.0 : 1.0)
            * exp(-abs(dot(q - viewPos, viewNormal)) / planeTol)
            * exp(-abs(lumG - lumC) / max(lumTol, giFilterLumTolerance(tapInfo, lumG)));
        sum += g * w;
        wsum += w;
    }
    outGi = ditherHalfStore(hdrToStore(vec4(sum / wsum, center.a)), blueNoise(texel).w);
}