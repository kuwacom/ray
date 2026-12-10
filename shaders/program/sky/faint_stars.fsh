/*
 * deferred28: 統計で置く暗い星 (STAR_FAINT) と天の川を空の画素に描く (sky モジュール)。STAR_FAINT が OFF の時は点を外した面の光だけ
 * 出力: TEX_FAINT_STARS (colortex14) の空の画素。大気の外の放射 (P 倍)。惑星と月の被覆・大気・夜の度合いは deferred30 の skyNightSky が掛ける
 * 星の候補の探索と天の川の模様は、最適化の打ち切りの限度に近い deferred30 から外してこのパスで描く
 */
#define SKY_DRAW_BACKGROUND
#define SKY_FAINT_STARS_PASS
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
#include "/lib/sky/planets.glsl"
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
    // 点を読む帯の判定には大気の透過を入れない (広く読むだけで、見た目は変わらない)
    outFaintStars = vec4(hdrToStore(starFaintRadiance(frame, dir, starToEquatorial(frame, dir), night * (1.0 - 0.9 * rainStrength))), 1.0);
#else
    discard;
#endif
}
