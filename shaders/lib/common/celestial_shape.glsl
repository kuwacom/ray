/*
 * 太陽と月の見かけの形 (丸い円盤 / バニラのテクスチャの四角)
 * 光源の大きさに依る処理 (雲影の面積の平均、レンズフレアの見え具合と形) はすべてこの形を使い、空に描く物と揃える
 */
#ifndef COMMON_CELESTIAL_SHAPE_GLSL
#define COMMON_CELESTIAL_SHAPE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"

// 従来の丸い円盤の半径 (rad)。実際の約 2 倍で、鏡面のローブやコースティクスのぼかしにも使う
const float SUN_ANGULAR_RADIUS = 0.0093;
#if SUN_MOON_STYLE == 2 && MOON_SIZE != 10 && !defined WORLD_NETHER && !defined WORLD_END
// 鏡面ローブと円盤を同じ倍率にして、鏡面の上限に使う面積比は保つ
const float MOON_ANGULAR_RADIUS = 0.0093 * (float(MOON_SIZE) / 10.0);
#else
const float MOON_ANGULAR_RADIUS = 0.0093;
#endif
// 従来の丸い月の見かけの大きさ (MOON_ANGULAR_RADIUS に対する倍率)
const float MOON_DISK_SCALE = 2.5;
#if SUN_MOON_STYLE == 2
const float SUN_DISK_RADIUS = radians(0.265);
#if MOON_SIZE != 10 && !defined WORLD_NETHER && !defined WORLD_END
const float MOON_DISK_RADIUS = radians(0.265) * (float(MOON_SIZE) / 10.0);
#else
const float MOON_DISK_RADIUS = radians(0.265);
#endif
#else
const float SUN_DISK_RADIUS = SUN_ANGULAR_RADIUS;
const float MOON_DISK_RADIUS = MOON_ANGULAR_RADIUS * MOON_DISK_SCALE;
#endif
/*
 * バニラの太陽と月のテクスチャの明るい四角の半幅 (tan)。どちらも 32 x 32 の中央 8 x 8 が光り、周りは 1 割ほどの淡い光。
 * バニラは太陽を距離 100 に半幅 30、月を半幅 20 の板で描くので 30 / 100 x 8 / 32 と 20 / 100 x 8 / 32
 */
const float VANILLA_SUN_HALF_SIZE = 0.075;
const float VANILLA_MOON_HALF_SIZE = 0.05;

/*
 * 写真の月は実寸にした分だけ高輝度になるので、夜は海とクレーターが白飛びしないよう倍率を抑える
 * 昼はゲーム向けに増幅された月光を現実の光の比 (-8.5 段) まで戻し、青空で白く飛ぶのを防ぐ
 */
#if SUN_MOON_STYLE == 2
#ifdef PHYSICAL_LIGHT_ACTIVE
// 現実の比では照度から求めた月面輝度をそのまま使い、露出はカメラに任せる
const float MOON_PHOTO_NIGHT_SCALE = 1.0;
#else
const float MOON_PHOTO_NIGHT_SCALE = 0.00025;
#endif
const float MOON_PHOTO_DAY_STOPS = -8.5;
float moonPhotoDiscScale(float sunY) {
    float dayScale = min(1.0, exp2(MOON_PHOTO_DAY_STOPS) / PHYSICAL_MOON);
    return mix(MOON_PHOTO_NIGHT_SCALE, dayScale, moonDayMix(sunY));
}
#endif

/*
 * 天球の極 (太陽の日周運動の回転軸, player 空間)
 * Iris は太陽を Ry(-90) Rz(sunPathRotation) Rx(角度) で回すので、回転軸は (0, sin a, cos a)
 */
vec3 celestialPole() {
    float a = radians(sunPathRotation);
    return vec3(0.0, sin(a), cos(a));
}

/*
 * 影を落とす天体 (昼は太陽、夜は月) の形。バニラの板は回転軸と、回転軸と光の向きの外積に沿う
 * size は丸なら半径、四角なら半幅 (tan)
 */
struct CelestialShape {
    vec3 dir;
    vec3 right;
    vec3 up;
    float size;
};

CelestialShape shadowLightShape() {
    CelestialShape s;
    s.dir = getShadowLightDir();
    s.right = normalize(cross(s.dir, celestialPole()));
    s.up = cross(s.right, s.dir);
    bool sun = dot(shadowLightPosition, sunPosition) > 0.0;
#if SUN_MOON_STYLE == 0
    s.size = sun ? VANILLA_SUN_HALF_SIZE : VANILLA_MOON_HALF_SIZE;
#else
    s.size = sun ? SUN_DISK_RADIUS : MOON_DISK_RADIUS;
#endif
    return s;
}

// [0,1)^2 の点を、形の中の一様な点 (板の 2 軸の座標, tan) に写す
vec2 celestialShapePoint(CelestialShape s, vec2 xi) {
#if SUN_MOON_STYLE == 0
    return (xi * 2.0 - 1.0) * s.size;
#else
    float a = TAU * xi.y;
    return sqrt(xi.x) * s.size * vec2(cos(a), sin(a));
#endif
}

// 形の中の点 p (板の 2 軸の座標, tan) の向き (player 空間)
vec3 celestialShapeDir(CelestialShape s, vec2 p) { return normalize(s.dir + s.right * p.x + s.up * p.y); }

#endif
