/*
 * gbuffers_weather: 雨・雪 (deferred の後に描かれるので半透明バッファへ前方シェーディング)
 * sky モジュール (lib/sky)
 */
//@include "/lib/common/common.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/sky/precipitation.glsl"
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
#include "/lib/common/jitter.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/sky/precipitation.glsl"
// END GENERATED includes

out vec2 texcoord;
out vec4 glcolor;
out vec2 lmcoord;
out vec3 playerPos;
#ifdef RAIN_BANDS
// 濃淡は 24 ブロックの大きさで、列の四角形の上ではほぼ直線に変わるので頂点で求める (雨の四角形は画面を何重にも覆う)
out float bandDensity;
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = saturate(((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy - 1.0 / LIGHTMAP_TEXELS) * LIGHTMAP_TEXELS / LIGHTMAP_RANGE);
    glcolor = gl_Color;
    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    playerPos = viewToPlayer(viewPos);
#ifdef RAIN_BANDS
    bandDensity = rainBandDensity(playerPos + cameraPosition, 0.0);
#endif
    gl_Position = gl_ProjectionMatrix * vec4(viewPos, 1.0);
    applyTaaJitter(gl_Position);
}
