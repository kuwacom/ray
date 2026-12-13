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
const vec2 DEEP_SKY_DETAIL_BLEND_ANGLE = vec2(20.0, 55.0) * (DEEP_SKY_DETAIL_ARCMIN / 60.0);

vec4 deepSkyDetailTile(vec2 tile, vec2 uv, float padding) {
    return textureLod(deepSkyDetailTex, (tile + clamp(uv * 0.5 + 0.5, padding, 1.0 - padding)) / 3.0, 0.0);
}

vec3 deepSkyDetailDecode(vec4 data) {
    float y = exp2(-22.0 + 42.0 * dot(data.xy, vec2(256.0, 1.0) / 257.0));
    vec2 color = exp2(data.zw * 10.0 - 5.0);
    vec3 rgb = vec3(color.x, 1.0, color.y);
    return rgb * (y / luminance(rgb));
}

// x/y がタイルの境界を通る時も、低解像度の広い領域へ連続的に戻す
float deepSkyFieldWeight(vec2 uv) {
    return 1.0 - smoothstep(0.76, 0.98, maxOf(abs(uv)));
}

vec4 deepSkyDetailLookup(vec2 tangent, float pixelAngle, int objectId) {
    vec2 xy = tangent / DEEP_SKY_DETAIL_ARCMIN;
    float column = 0.0;
    vec2 outer = xy / 32.0;
    vec2 inner = xy / 8.0;
    vec2 closeUp = (xy - vec2(1.1, -2.1)) / 2.6;
    if (objectId == 3) {
        column = 1.0;
        xy = vec2(dot(xy, DEEP_SKY_DETAIL_M31_AXIS), dot(xy, vec2(-DEEP_SKY_DETAIL_M31_AXIS.y, DEEP_SKY_DETAIL_M31_AXIS.x)));
        outer = xy / vec2(104.0, 39.0);
        inner = (xy - vec2(0.0, 3.0)) / vec2(24.0, 10.0);
        closeUp = (xy - vec2(-10.0, 6.0)) / vec2(4.0, 3.0);
    } else if (objectId == 2) {
        column = 2.0;
        outer = xy / 46.0;
        inner = (xy + vec2(9.2, 12.0)) / 9.0;
        closeUp = (xy + vec2(9.166, 10.595)) / vec2(0.245, 0.275);
    }
    float weight = (1.0 - smoothstep(DEEP_SKY_DETAIL_BLEND_ANGLE.x, DEEP_SKY_DETAIL_BLEND_ANGLE.y, pixelAngle)) * deepSkyFieldWeight(outer);
    if (weight <= 0.0) return vec4(0.0);

    // 角度は秒角。電離面・塵の腕・メローペ直下を、解像した段から順に置き換える
    float arcsec = pixelAngle * (60.0 / DEEP_SKY_DETAIL_ARCMIN);
    float padding = 1.5 / float(textureSize(deepSkyDetailTex, 0).x);
    float innerWeight = deepSkyFieldWeight(inner) * (1.0 - smoothstep(1.5, 8.0, arcsec));
    float closeWeight = deepSkyFieldWeight(closeUp) * (1.0 - smoothstep(0.25, 1.4, arcsec));
    vec4 data = vec4(0.0);
    if (innerWeight < 1.0) data = deepSkyDetailTile(vec2(column, 0.0), outer, padding);
    if (innerWeight > 0.0 && closeWeight < 1.0) data = mix(data, deepSkyDetailTile(vec2(column, 1.0), inner, padding), innerWeight);
    if (closeWeight > 0.0) data = mix(data, deepSkyDetailTile(vec2(column, 2.0), closeUp, padding), closeWeight);
    return vec4(deepSkyDetailDecode(data), weight);
}
#endif
#endif
