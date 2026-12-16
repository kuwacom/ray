#ifndef SKY_DEEP_SKY_DETAIL_GLSL
#define SKY_DEEP_SKY_DETAIL_GLSL

//@include "/lib/common/math.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/settings.glsl"
//@include "/lib/post/telescope.glsl"
//@include "/lib/sky/milky_way.glsl"

#if defined SKY_FAINT_STARS_PASS && defined STAR_CATALOG && defined STARS && defined WORLD_OVERWORLD && SKY_ZOOM_DETAIL > 0
uniform sampler2D deepSkyDetailTex;

// 並びと符号は tools/gen_deep_sky_detail.py と同じ。周囲のタイルは画素の境界を越えて読まない
const float DEEP_SKY_DETAIL_ARCMIN = PI / (180.0 * 60.0);
const vec2 DEEP_SKY_DETAIL_M31_AXIS = vec2(0.57357644, 0.81915204);
const vec2 DEEP_SKY_DETAIL_BLEND_ANGLE = vec2(8.0, 20.0) * (DEEP_SKY_DETAIL_ARCMIN / 60.0);

vec4 deepSkyDetailTile(vec2 tile, vec2 uv, float padding) {
    return textureLod(deepSkyDetailTex, (tile + clamp(uv, padding, 1.0 - padding)) * 0.5, 0.0);
}

vec3 deepSkyDetailDecode(vec4 data) {
    float y = exp2(-22.0 + 42.0 * dot(data.xy, vec2(256.0, 1.0) / 257.0));
    vec2 color = exp2(data.zw * 10.0 - 5.0);
    vec3 rgb = vec3(color.x, 1.0, color.y);
    return rgb * (y / luminance(rgb));
}

// 地図より細い枝は接平面に固定する。異なる尺度の位相をずらし、同じ繊維の繰り返しを避ける
vec3 deepSkyThreads(vec3 rgb, vec2 xy, float pixelAngle, bool galaxy) {
    float arcsec = pixelAngle / MW_DETAIL_ARCSEC;
    #ifdef LENS_TELESCOPE
    arcsec = max(arcsec, 0.61 * TELESCOPE_WAVELENGTH.g / (TELESCOPE_DIAMETER * MW_DETAIL_ARCSEC));
    #endif
    vec2 p = galaxy ? vec2(xy.x * 0.49, xy.y + 0.24 * sin(xy.x))
                    : vec2(dot(xy, vec2(0.54, 0.44)), dot(xy, vec2(-0.63, 0.78)));
    float resolved = 1.0 - smoothstep(0.9, 3.5, arcsec);
    vec2 threads = skyFilaments(p / 20.0) * resolved;
    #if SKY_ZOOM_DETAIL >= 2
    if (arcsec < 0.9) {
        vec2 finer = skyFilaments(mat2(0.26, 0.17, -0.17, 0.26) * p + threads * 0.004 + 0.37);
        threads += finer * (0.76 * (1.0 - smoothstep(0.2, 0.9, arcsec)));
        #if SKY_ZOOM_DETAIL == 3
        if (arcsec < 0.2) threads += skyFilaments(p.yx * 1.83 + finer * 0.004) * (0.51 * (1.0 - smoothstep(0.05, 0.2, arcsec)));
        #endif
    }
    #endif
    // 銀河では赤化した帯を優先し、星雲では電離面とその手前の吸収を別の色にする
    float dust = galaxy ? mix(0.075, 0.23, smoothstep(1.2, 2.2, rgb.r / max(rgb.b, 1e-12))) : 0.105;
    return rgb * exp(-dust * MW_DUST_K * threads.x - 0.5 * sqr(dust * resolved))
               * max(vec3(0.0), 1.0 + threads.y * (galaxy ? vec3(0.036, 0.05, 0.08) : vec3(0.22, 0.14, 0.17)));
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
    vec3 rgb = deepSkyDetailDecode(data);
    if (pixelAngle < 3.5 * MW_DETAIL_ARCSEC) rgb = deepSkyThreads(rgb, xy, pixelAngle, galaxy);
    return vec4(rgb, weight);
}
#endif
#endif
