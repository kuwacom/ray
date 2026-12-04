#ifndef SURFACE_CAUSTIC_FOOTPRINT_GLSL
#define SURFACE_CAUSTIC_FOOTPRINT_GLSL

//@include "/lib/settings/light.glsl"
//@include "/lib/settings/surface.glsl"

// 足跡が大きい光子を粗い段に回し、どの段でも最大 7×7 マスに収める
const float CAUSTIC_FINE_MAX = 3.0;
const float CAUSTIC_SPLAT_MAX = 6.0;

// 点光源を増やしても天体と同じ密度を繰り返さないよう、1 辺を半分にする
const uint CAUSTIC_POINT_GRID_DIVISOR = 2u;

#if TRANSLUCENT_BLOCK_CAUSTIC_MODE != 0 || REFLECTOR_GLASS_CAUSTIC_MODE != 0
uint glassCausticPhotonSide(float distance, const int mode) {
    const float fineRange = 8.0;
    // 反射と透過のガラスは同じ面模様を使う。テクスチャの細い枠がある場合だけ格子を増やす
    uint nearSide = mode == 1 ? 64u : 32u;
    return distance < fineRange ? nearSide : nearSide / 2u;
}
#endif

// 線 (o, d) と軸 a の面 (座標 plane) の交点。平行か後ろなら遠くの点 (足跡が粗い段の上限になる)
vec3 causticOnPlane(vec3 o, vec3 d, int a, float plane) {
    float t = abs(d[a]) > 1e-4 ? (plane - o[a]) / d[a] : -1.0;
    return o + d * (t > 0.0 ? t : 1e3);
}

struct CausticFootprint {
    vec2 width;
    float skew;
};

CausticFootprint causticFootprint(vec2 du, vec2 dv, vec2 slope, float discWidth) {
    // J J^T と投影した光源円盤の相関を使う。各軸の幅は広い方を残し、円盤のぼけを折り返しでも狭めない
    vec2 jacobian = du * du + dv * dv;
    float discSq = discWidth * discWidth;
    vec2 disc = discSq * (1.0 + slope * slope);
    vec2 sum = jacobian + disc;
    float offAxis = du.x * du.y + dv.x * dv.y + discSq * slope.x * slope.y;
    float rho = clamp(offAxis * inversesqrt(max(sum.x * sum.y, 1e-20)), -1.0, 1.0);
    return CausticFootprint(sqrt(max(jacobian, disc)), rho / (abs(rho) + sqrt(1.0 - rho * rho)));
}

struct CausticRaster {
    vec2 center;
    vec2 width;
    float shear;
    float span;
};

CausticRaster causticRaster(CausticFootprint f, vec2 center, float size) {
    vec2 width = clamp(f.width * size, vec2(1.0), vec2(CAUSTIC_SPLAT_MAX));
    // 平行四辺形の横幅に最低 1 マスを残し、折り返した細い足跡も 1 点にしない
    float shear = (width.x - 1.0) * f.skew;
    return CausticRaster(center * size, width, shear, width.x - abs(shear));
}

struct CausticRow {
    vec2 y;
    float center;
    float halfWidth;
    float edge;
    float invEdge;
    float invWidth;
};

CausticRow causticRow(CausticRaster f, vec2 yBounds) {
    vec2 y = clamp((yBounds - f.center.y) / f.width.y + 0.5, 0.0, 1.0);
    float shift = abs(f.shear) * (y.y - y.x);
    float edge = min(f.span, shift);
    return CausticRow(y, f.center.x + (0.5 * (y.x + y.y) - 0.5) * f.shear,
                      0.5 * (f.span + shift), edge, 0.5 / max(edge, 1e-7), 1.0 / max(f.span, shift));
}

float causticRowCdf(CausticRow r, float x) {
    // 行内のせん断と横幅は二つの一様分布の和。台形の累積を引けば区間の質量になり、分割しても総和は 1
    float dx = x - r.center;
    float t = max(r.halfWidth - abs(dx), 0.0);
    float edge = min(t, r.edge);
    float tail = (t - edge + edge * edge * r.invEdge) * r.invWidth;
    return dx < 0.0 ? tail : 1.0 - tail;
}

uvec3 causticPrefix(CausticRow row, float x, vec3 amount, float rounding) {
    // 重みごとに丸めると光子が薄い所で消えるため、累積の固定小数点値の差を取る
    return uvec3(amount * mix(row.y.x, row.y.y, causticRowCdf(row, x)) + rounding);
}

#endif
