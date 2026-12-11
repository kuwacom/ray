#ifndef SKY_DEEP_SKY_DETAIL_GLSL
#define SKY_DEEP_SKY_DETAIL_GLSL

//@include "/lib/common/math.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/settings.glsl"

#if defined SKY_FAINT_STARS_PASS && defined STAR_CATALOG && defined STARS && defined WORLD_OVERWORLD && SKY_ZOOM_DETAIL > 0
uniform sampler2D deepSkyDetailTex;

// 並びと符号は tools/gen_deep_sky_detail.py と同じ。周囲のタイルは画素の境界を越えて読まない
const float DEEP_SKY_DETAIL_ARCMIN = PI / (180.0 * 60.0);
const vec2 DEEP_SKY_DETAIL_M31_AXIS = vec2(0.57357644, 0.81915204);
const vec2 DEEP_SKY_DETAIL_BLEND_ANGLE = vec2(12.0, 32.0) * (DEEP_SKY_DETAIL_ARCMIN / 60.0);

vec4 deepSkyDetailTile(vec2 tile, vec2 uv, float padding) {
    return textureLod(deepSkyDetailTex, (tile + clamp(uv, padding, 1.0 - padding)) * 0.5, 0.0);
}

vec3 deepSkyDetailDecode(vec4 data) {
    float y = exp2(-22.0 + 42.0 * dot(data.xy, vec2(256.0, 1.0) / 257.0));
    vec2 color = exp2(data.zw * 10.0 - 5.0);
    vec3 rgb = vec3(color.x, 1.0, color.y);
    return rgb * (y / luminance(rgb));
}

// x/y がタイルの境界を通る時も、低解像度の広い領域へ連続的に戻す
vec4 deepSkyDetailLookup(vec2 tangent, float pixelAngle, bool galaxy) {
    vec2 xy = tangent / DEEP_SKY_DETAIL_ARCMIN;
    vec2 outerExtent = vec2(32.0);
    vec2 innerExtent = vec2(3.2);
    if (galaxy) {
        xy = vec2(dot(xy, DEEP_SKY_DETAIL_M31_AXIS), dot(xy, vec2(-DEEP_SKY_DETAIL_M31_AXIS.y, DEEP_SKY_DETAIL_M31_AXIS.x)));
        outerExtent = vec2(104.0, 39.0);
        innerExtent = vec2(7.5, 5.0);
    }
    vec2 outer = xy / outerExtent;
    float weight = (1.0 - smoothstep(DEEP_SKY_DETAIL_BLEND_ANGLE.x, DEEP_SKY_DETAIL_BLEND_ANGLE.y, pixelAngle))
                 * (1.0 - smoothstep(0.82, 1.0, maxOf(abs(outer))));
    if (weight <= 0.0) return vec4(0.0);

    float padding = 1.0 / float(textureSize(deepSkyDetailTex, 0).x);
    vec2 tile = vec2(float(galaxy), 0.0);
    vec2 inner = xy / innerExtent;
    float innerWeight = (1.0 - smoothstep(0.7, 0.98, maxOf(abs(inner))))
                      * (1.0 - smoothstep(3.0, 8.0, pixelAngle / (DEEP_SKY_DETAIL_ARCMIN / 60.0)));
    vec4 data = vec4(0.0);
    if (innerWeight < 1.0) data = deepSkyDetailTile(tile, outer * 0.5 + 0.5, padding);
    if (innerWeight > 0.0) {
        data = mix(data, deepSkyDetailTile(tile + vec2(0.0, 1.0), inner * 0.5 + 0.5, padding), innerWeight);
    }
    return vec4(deepSkyDetailDecode(data), weight);
}
#endif
#endif
