/*
 * deferred28: 表の星を除く夜空の天体 (深天体・統計で置く暗い星 (STAR_FAINT) と天の川・惑星) を空の画素に描く (sky モジュール)。STAR_FAINT が OFF の時は点を外した面の光だけ
 * 出力: TEX_FAINT_STARS (colortex14) の空の画素。rgb は大気の外の放射 (P 倍)、a は惑星が表の星を透かす割合と縮めた段 (SKY_CELESTIAL_STORE_MAX)。
 * 表の星・月の被覆・大気・夜の度合いは deferred30 の skyNightSky が足す
 * 星の候補の探索と天の川の模様は、最適化の打ち切りの限度に近い deferred30 から外してこのパスで描く。
 * 深天体・惑星の円盤も、deferred30 にコードがあるだけで夜の広角が重かったので、ここで描く
 */
#define SKY_DRAW_BACKGROUND
#define SKY_FAINT_STARS_PASS
#define SSBO_SKY_ZOOM_STAR_TILES
//@include "/lib/common/common.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/sky/celestial.glsl"
//@include "/lib/buffers/slots.glsl"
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
#include "/lib/buffers/frame_data.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/sky/planets.glsl"
#include "/lib/sky/zodiacal_light.glsl"
#include "/lib/sky/deep_sky_detail.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/buffers/slots.glsl"
// END GENERATED includes

in vec2 texcoord;
/* RENDERTARGETS: 14 */
layout(location = 0) out vec4 outFaintStars;

void main() {
    // 設定とディメンションで止めたパスの本文も検証で読むので、星の表が無い時は何もしない
#ifdef SKY_FAINT_STARS
    ivec2 texel = ivec2(gl_FragCoord.xy);
    if (texelFetch(depthtex0, texel, 0).r < 1.0) discard;
    float night = skyNightFactor();
    if (night <= 0.0) discard;
    vec3 dir = normalize(viewToPlayerDir(screenToView(vec3(texcoord, 1.0))));
    StarFrame frame = starFrame();
    vec3 q = starToEquatorial(frame, dir);
    /*
     * 点を読む帯の判定には大気の透過を入れない (広く読むだけで、見た目は変わらない)。統計の星と天の川は前と同じく hdrToStore の上限で切ってから足す
     * (ほかの天体は deferred30 の最後で切る。P は 2 の冪なので戻しても値は変わらない)
     */
    vec3 faint = hdrFromStore(hdrToStore(starFaintRadiance(frame, dir, q, night * (1.0 - 0.9 * rainStrength))));
    vec4 celestial = skyCelestialRadiance(frame, dir, q, faint);
    float stops = max(ceil(log2(maxOf(celestial.rgb) * preExposure() / SKY_CELESTIAL_STORE_MAX)), 0.0);
    outFaintStars = vec4(hdrToStore(celestial.rgb * exp2(-stops)), celestial.a + 2.0 * stops);
#else
    discard;
#endif
}
