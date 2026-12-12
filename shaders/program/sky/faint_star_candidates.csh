/* deferred27: 暗い星の候補を 16x16 画素ごとに決め、deferred28 の画素で使い回す */
#define SKY_DRAW_BACKGROUND
#define SKY_ZOOM_STAR_CANDIDATES
#define SSBO_SKY_ZOOM_STAR_TILES
//@include "/lib/sky/faint_star_zoom.glsl"
//@include "/lib/common/transforms.glsl"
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
#include "/lib/common/math.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/color.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/buffers/zoom_star_tiles.glsl"
#include "/lib/post/telescope.glsl"
#include "/lib/sky/milky_way.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/sky/star_frame.glsl"
#include "/lib/sky/faint_star_zoom.glsl"
// END GENERATED includes

layout(local_size_x = 8, local_size_y = 8) in;
const vec2 workGroupsRender = vec2(0.0625, 0.0625);

void main() {
#if defined STAR_CATALOG && defined STAR_FAINT && defined STARS && defined WORLD_OVERWORLD && SKY_ZOOM_DETAIL > 0
    float pixelAngle = zoomStarPixelAngle();
    // skyNightFactor が 0 の昼は読み手も破棄する。正の太陽高度には薄明の補正がない
    if (pixelAngle >= ZOOM_STAR_ANGLE || getSunDir().y >= 0.05) return;
    uvec2 tile = gl_GlobalInvocationID.xy;
    uvec2 viewSize = uvec2(viewWidth, viewHeight);
    uint tileSize = zoomStarTileSize(viewSize);
    if (any(greaterThanEqual(tile, zoomStarTileGrid(viewSize, tileSize)))) return;
    zoomStarCandidates(tile, tileSize, viewSize, pixelAngle);
#endif
}
