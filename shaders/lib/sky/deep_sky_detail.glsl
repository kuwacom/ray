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
const vec2 DEEP_SKY_DETAIL_BLEND_ANGLE = vec2(24.0, 55.0) * MW_DETAIL_ARCSEC;
const vec2 DEEP_SKY_IC349 = vec2(-9.166, -10.595);

vec4 deepSkyDetailTile(vec2 tile, vec2 uv) {
    float padding = 1.5 / float(textureSize(deepSkyDetailTex, 0).x);
    return textureLod(deepSkyDetailTex, (tile + clamp(uv * 0.5 + 0.5, padding, 1.0 - padding)) / 3.0, 0.0);
}

vec3 deepSkyDetailDecode(vec4 data) {
    float y = exp2(-22.0 + 42.0 * dot(data.xy, vec2(256.0, 1.0) / 257.0));
    vec2 color = exp2(data.zw * 10.0 - 5.0);
    vec3 rgb = vec3(color.x, 1.0, color.y);
    return rgb * (y / luminance(rgb));
}

// 地図より細い枝は接平面に固定する。異なる尺度の位相をずらし、同じ繊維の繰り返しを避ける
vec3 deepSkyThreads(vec3 rgb, vec2 xy, float arcsec, int object) {
    #ifdef LENS_TELESCOPE
    arcsec = max(arcsec, 0.61 * TELESCOPE_WAVELENGTH.g / (TELESCOPE_DIAMETER * MW_DETAIL_ARCSEC));
    #endif
    // 銀河の塵は表のぼけた吸収だけに任せ、細かい尺度では未分離の星の光を色の違う点に移す
    if (object == 3) {
        float resolved = 1.0 - smoothstep(0.04, 1.3, arcsec);
        vec3 phase = skyStarPhase(vec4(0.0, 0.0, xy / 21600.0), arcsec * 1.35);
        float giants = skyStarCloud(phase, vec2(0.0));
        float hot = skyStarCloud(phase, vec2(0.41, 0.79));
        // 明るい星では青白い芯が吸収を透かして残る。点像の二乗平均は約 3.5
        vec3 stars = (giants - 1.0) * vec3(0.60, 0.38, 0.21) + (sqr(hot) / 3.5 - 1.0) * vec3(0.14, 0.24, 0.46);
        return rgb * (1.0 + resolved * stars);
    }
    // M45 はメローペの南へなびく反射の筋とマイア側で走向が異なる
    vec2 flow = mat2(0.84, -0.54, 0.54, 0.84) * xy;
    if (object == 2) {
        vec2 d = xy - DEEP_SKY_IC349;
        // 小雲の付近だけメローペの照射方向へ広がる。外側では星団を横断する幕と向きを合わせる
        float cone = exp(-dot(d, d) * 2.0);
        flow = vec2(d.y, d.x - 0.42 * d.y + 0.013 * d.y * d.y + cone * d.y * (0.68 + d.x));
    }
    vec2 p = flow * vec2(0.07, 0.18);
    float pitch = 360.0 / MW_FIELD_HEIGHT;
    float amplitude = 1.0;
    float gas = 0.0;
    while (arcsec < pitch * 5.0) {
        float layer = skyCondensations(p);
        gas += amplitude * layer * (1.0 - smoothstep(pitch, pitch * 5.0, arcsec));
        // 子の構造は親の濃い部分に集中する。平行の筋が続かないよう段ごとに傾ける
        amplitude *= clamp(0.80 + 0.12 * layer, 0.54, 0.96);
        p = mat2(4.5, 1.3, -1.3, 4.5) * p + vec2(0.21, 0.64);
        pitch *= 0.21;
    }
    // 銀河では赤化した帯を優先し、星雲では電離面とその手前の吸収を別の色にする
    float red = rgb.r / max(rgb.b, 1e-12);
    if (object == 2) {
        float head = 1.0 - smoothstep(0.07, 0.33, length(xy - DEEP_SKY_IC349));
        return rgb * max(0.0, 1.0 + (0.044 + 0.12 * head) * gas);
    }
    float emission = smoothstep(0.5, 1.6, red);
    return rgb * max(vec3(0.0), 1.0 + gas * mix(vec3(0.053, 0.10, 0.12), vec3(0.16, 0.067, 0.092), emission));
}

// x/y がタイルの境界を通る時も、低解像度の広い領域へ連続的に戻す
vec4 deepSkyDetailLookup(vec2 tangent, float pixelAngle, int object) {
    vec2 xy = tangent / DEEP_SKY_DETAIL_ARCMIN;
    vec2 outer = xy / 32.0;
    vec2 middle = (xy + vec2(0.0, 1.0)) / 7.0;
    vec2 inner = (xy - vec2(1.2, -2.46)) / 1.2;
    float column = 0.0;
    if (object == 3) {
        xy = vec2(dot(xy, DEEP_SKY_DETAIL_M31_AXIS), dot(xy, vec2(-DEEP_SKY_DETAIL_M31_AXIS.y, DEEP_SKY_DETAIL_M31_AXIS.x)));
        outer = xy / vec2(104.0, 39.0);
        middle = xy / vec2(20.0, 14.0);
        inner = (xy - vec2(-10.0, 6.0)) / 2.5;
        column = 1.0;
    } else if (object == 2) {
        outer = xy / 56.0;
        middle = (xy - DEEP_SKY_IC349) / 6.0;
        inner = (xy - DEEP_SKY_IC349) / 0.52;
        column = 2.0;
    }
    float weight = (1.0 - smoothstep(DEEP_SKY_DETAIL_BLEND_ANGLE.x, DEEP_SKY_DETAIL_BLEND_ANGLE.y, pixelAngle))
                 * (1.0 - smoothstep(0.68, 1.0, length(outer)));
    if (weight <= 0.0) return vec4(0.0);

    float arcsec = pixelAngle / MW_DETAIL_ARCSEC;
    float medium = (1.0 - smoothstep(0.68, 0.98, maxOf(abs(middle)))) * (1.0 - smoothstep(4.0, 12.0, arcsec));
    float close = (1.0 - smoothstep(0.68, 0.98, maxOf(abs(inner)))) * (1.0 - smoothstep(0.6, 2.5, arcsec));
    vec4 data = vec4(0.0);
    if (medium < 1.0) data = deepSkyDetailTile(vec2(column, 0.0), outer);
    if (medium > 0.0 && close < 1.0) data = mix(data, deepSkyDetailTile(vec2(column, 1.0), middle), medium);
    if (close > 0.0) data = mix(data, deepSkyDetailTile(vec2(column, 2.0), inner), close);
    return vec4(deepSkyDetailDecode(data), weight);
}
#endif
#endif
