/*
 * 実在の星の天球の向き (STAR_CATALOG、sky モジュール)。J2000 の赤道座標の軸を、ワールドの日と太陽から恒星時で回す
 * 夜空の描画 (lib/sky/celestial.glsl) と重ね表示 (lib/sky/star_overlay.glsl) が同じ向きを使う
 */
#ifndef SKY_STAR_FRAME_GLSL
#define SKY_STAR_FRAME_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/celestial_shape.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"

// 夜空を描くパス (SKY_DRAW_BACKGROUND) と重ね表示のパス (STAR_OVERLAY_PASS) だけに入れる
#if defined STAR_CATALOG && defined WORLD_OVERWORLD && defined STARS && (defined SKY_DRAW_BACKGROUND || defined STAR_OVERLAY_PASS)
// ワールドの 0 日目の 0 時 (worldTime 0 = 6 時) を 2026-01-01 にする。J2000.0 (2000-01-01 12 時) からの日数
const float STAR_EPOCH_DAYS = 9496.5;

// 赤道座標 (J2000) の軸を player 空間で表したもの
struct StarFrame {
    vec3 x;
    vec3 y;
    vec3 z;
};

/*
 * 太陽の赤経 (rad)。USNO の低精度の式 (0.01 度) で、ワールドの日数を暦の日に読む
 * 1 日で約 0.986 度進むので、同じ時刻の星が日ごとに西へずれ、365 日で季節が一巡する
 */
float starSunRightAscension() {
    float n = STAR_EPOCH_DAYS + float(worldDay) + float(worldTime) / 24000.0 + 0.25;
    float meanLongitude = radians(mod(280.460 + 0.9856474 * n, 360.0));
    float anomaly = radians(mod(357.528 + 0.9856003 * n, 360.0));
    float lambda = meanLongitude + radians(1.915) * sin(anomaly) + radians(0.020) * sin(2.0 * anomaly);
    const float obliquity = radians(23.439);
    return atan(cos(obliquity) * sin(lambda), cos(lambda));
}

/*
 * 局所恒星時 = 太陽の赤経 + 太陽の時角。時角は画面の太陽 (Iris の補間された向き) から取るので、星は太陽と滑らかに回る
 * 緯度は太陽の通り道の傾き (sunPathRotation) と同じにする (-30 は北緯 30 度)。天の北極は celestialPole の逆向き
 */
StarFrame starFrame() {
    vec3 pole = -celestialPole();
    float a = radians(sunPathRotation);
    vec3 meridian = vec3(0.0, cos(a), -sin(a)); // 天の赤道が子午線を横切る上側の点 (時角 0)
    const vec3 west = vec3(-1.0, 0.0, 0.0);     // 時角 90 度
    vec3 sunDir = getSunDir();
    float sunHourAngle = atan(dot(sunDir, west), dot(sunDir, meridian));
    float sidereal = starSunRightAscension() + sunHourAngle;
    StarFrame f;
    f.x = cos(sidereal) * meridian + sin(sidereal) * west;
    f.y = sin(sidereal) * meridian - cos(sidereal) * west;
    f.z = pole;
    return f;
}

vec3 starToEquatorial(StarFrame f, vec3 dir) { return vec3(dot(dir, f.x), dot(dir, f.y), dot(dir, f.z)); }
#endif

#endif
