/*
 * 惑星の形と模様 (STAR_CATALOG、実験的。sky モジュール)
 * prepare1 の暦 (lib/sky/planet_ephemeris.glsl) と夜空の描画 (lib/sky/celestial.glsl) が共有する。どちらも画像を使わず計算で描く
 * 位置・向きは J2000 の赤道座標、長さは惑星の赤道半径を 1 とする
 */
#ifndef SKY_PLANETS_GLSL
#define SKY_PLANETS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"

#ifdef STAR_CATALOG
// FrameData の並び: 0 水星, 1 金星, 2 火星, 3 木星, 4 土星, 5 天王星, 6 海王星
const int PLANET_COUNT = 7;
const int PLANET_JUPITER = 3;
const int PLANET_SATURN = 4;
const int JUPITER_MOON_COUNT = 4;
// 自転軸の北極 (Archinal et al. 2018 の J2000 の赤経・赤緯。数十年の動きは画素より小さいので固定)
const vec3 JUPITER_POLE = vec3(-0.014602, -0.430337, 0.902550);
const vec3 SATURN_POLE = vec3(0.085479, 0.073236, 0.993645);
const vec3 URANUS_POLE = vec3(-0.212000, -0.941559, -0.261768);
// 扁平率 (Horizons の天体情報)
const float JUPITER_FLATTENING = 0.06487;
const float SATURN_FLATTENING = 0.09796;
// 衛星の半径 (木星の赤道半径。JPL の衛星の物理値): イオ、エウロパ、ガニメデ、カリスト
const vec4 JUPITER_MOON_RADII = vec4(1821.49, 1560.80, 2631.20, 2410.30) / 71492.0;
// 太陽の視半径 (1 au、rad)。衛星の影の半影の幅
const float SUN_ANGULAR_RADIUS_AU = 0.004652;

// 土星の環の範囲 (土星の赤道半径 60268 km を 1 とする。PDS Ring-Moon Systems Node の表の C 環の内縁と A 環の外縁)
const float SATURN_RADIUS_KM = 60268.0;
const float SATURN_RING_INNER = 74491.0 / SATURN_RADIUS_KM;
const float SATURN_RING_OUTER = 136770.0 / SATURN_RADIUS_KM;

// 範囲 [a, b] の重み。縁は画素の大きさ fw でぼかして、ズームの途中で細い隙間や帯の縁がちらつかないようにする
float planetBand(float r, float a, float b, float fw) {
    return smoothstep(a - fw, a + fw, r) - smoothstep(b - fw, b + fw, r);
}

/*
 * 土星の環の明るさの分布 (視線の傾き mu のときの I/F に比例する量) と光学的厚さ
 * 光学的厚さは PDS の表 (C 環 0.05-0.35、B 環の 5 区分、カッシーニの間隙 0-0.2、A 環 0.4-1、エンケの間隙) の代表値を Ray が滑らかにつないだもの。
 * 粒子の反射率の比 (B 環が最も明るく C 環は暗い) は見た目の合わせ
 * x = 明るさ (反射率 x 覆う割合), y = 視線方向に後ろを隠す割合
 */
vec2 saturnRing(float rKm, float mu, float fw) {
    float c = planetBand(rKm, 74491.0, 91975.0, fw);
    float b = planetBand(rKm, 91975.0, 117570.0, fw);
    float cassini = planetBand(rKm, 117570.0, 122050.0, fw);
    float a = planetBand(rKm, 122050.0, 136770.0, fw) - planetBand(rKm, 133423.0, 133745.0, fw);
    // B 環の内側 (B1) は薄く、中ほど (B3) が最も厚い
    float tauB = mix(1.3, 3.6, smoothstep(96000.0, 106000.0, rKm)) - 1.2 * smoothstep(110000.0, 117000.0, rKm);
    float m = max(abs(mu), 1e-3);
    vec4 cover = 1.0 - exp(-vec4(0.1, tauB, 0.1, 0.6) / m);
    vec4 weight = vec4(c, b, cassini, a);
    return vec2(dot(weight * cover, vec4(0.25, 1.0, 0.35, 0.75)), dot(weight, cover));
}

/*
 * Lunar-Lambert の陰影 w = (1 - g) mu0 + g 2 mu0 / (mu0 + mu) を見える円盤 (半径 1) で積分した値
 * Lambert 球は 2 pi / 3 x (sin a + (pi - a) cos a) / pi、Lommel-Seeliger 球は pi x (1 - sin(a/2) tan(a/2) ln(cot(a/4)))
 * 明るさは観測の等級 (位相の減光込み) で決まるので、円盤の画素へ配る時にこれで割って二重に減光しない
 */
float planetPhaseIntegral(float phase, float g) {
    // 衝では a = 0 で ln の項が 0 x 無限大になる。1e-4 rad では項は 1e-8 以下
    float a = max(phase, 1e-4);
    float lambert = (2.0 / 3.0) * (sin(a) + (PI - a) * cos(a));
    float lommel = PI * (1.0 - sin(0.5 * a) * tan(0.5 * a) * log(1.0 / tan(0.25 * a)));
    return mix(lambert, lommel, g);
}

// 扁平な惑星を球に直す向きの伸ばし (極の向きを 1 / (1 - f) 倍)
vec3 planetStretch(vec3 v, vec3 pole, float flattening) { return v + (1.0 / (1.0 - flattening) - 1.0) * dot(v, pole) * pole; }

/*
 * 視線 (惑星の中心を通る向き dir、接平面の点 o から) と扁平な惑星の手前の交点。戻り値は (交点までの距離, 輪郭からの距離)。
 * 輪郭からの距離は伸ばした空間で中心から視線までの距離 - 1 (負なら当たる)
 */
vec2 planetSpheroidHit(vec3 o, vec3 dir, vec3 pole, float flattening) {
    vec3 so = planetStretch(o, pole, flattening);
    vec3 sd = planetStretch(dir, pole, flattening);
    float a = dot(sd, sd);
    float b = dot(so, sd);
    float perp = dot(so, so) - b * b / a;
    float t = (-b - sqrt(max(1.0 - perp, 0.0) * a)) / a;
    return vec2(t, sqrt(max(perp, 0.0)) - 1.0);
}

// 扁平な惑星の表面の法線
vec3 planetSpheroidNormal(vec3 p, vec3 pole, float flattening) {
    float k = 1.0 / sqr(1.0 - flattening);
    return normalize(p + (k - 1.0) * dot(p, pole) * pole);
}

/*
 * 点 p (惑星の赤道半径の単位) が、向き dir に沿って惑星の後ろにある時の見える割合。衛星の掩蔽・食、土星の本体が環に落とす影に使う
 * blur は輪郭をぼかす幅 (衛星の半径と半影)
 */
float planetBehindVisibility(vec3 p, vec3 dir, vec3 pole, float flattening, float blur) {
    vec2 hit = planetSpheroidHit(p, dir, pole, flattening);
    return dot(p, dir) <= 0.0 ? 1.0 : smoothstep(-blur, blur, hit.y);
}
/*
 * 帯の縁を波打たせるノイズ。x = 粗い 2 段の和 (平均 0.75)、y = 細かい濃淡 (平均 0.5)
 * valueNoise3d は 1 か所から呼ぶ (夜空を描いていた deferred30 は最適化の打ち切りの限度に近く、呼ぶ所ごとの展開を増やさない)
 */
vec2 planetNoise(vec3 p) {
    float n[3];
    for (int i = 0; i < 3; i++) n[i] = valueNoise3d(p * vec3(1.0, 1.0, 3.0) * (6.0 * exp2(1.2 * float(i))) + 3.7 * float(i));
    return vec2(n[0] + 0.5 * n[1], n[2]);
}

/*
 * 木星の雲の帯 (緯度の帯と大赤斑)。色は惑星全体の色に掛ける倍率で、円盤の平均がおよそ 1
 * 帯の緯度は代表の配置 (赤道帯、南北の赤道縞・熱帯帯・温帯縞、極域) を Ray が近似したもの。縁はノイズで波打たせる
 * 大赤斑の経度は System III で固定した代表値で、実際の位置の暦ではない
 * p: 体に固定した座標の表面の点 (x = 本初子午線, z = 北極)、noise: planetNoise
 */
const float JUPITER_GRS_LATITUDE = -22.0;
const float JUPITER_GRS_LONGITUDE = 1.1;
const vec2 JUPITER_GRS_SIZE = vec2(0.10, 0.075);
vec3 jupiterBands(vec3 p, vec2 noise) {
    float lat = degrees(asin(clamp(p.z, -1.0, 1.0))) + 2.2 * (noise.x - 0.75);
    float belt = 0.0;
    belt += planetBand(lat, 7.0, 18.0, 1.5);       // 北赤道縞
    belt += planetBand(lat, -19.0, -7.0, 1.5);     // 南赤道縞
    belt += 0.6 * planetBand(lat, 24.0, 31.0, 1.2); // 北温帯縞
    belt += 0.5 * planetBand(lat, -32.0, -27.0, 1.2);
    belt += 0.3 * planetBand(lat, 35.0, 39.0, 1.0);
    belt += 0.3 * planetBand(lat, -40.0, -36.0, 1.0);
    float polar = smoothstep(42.0, 60.0, abs(lat));
    vec3 zone = vec3(1.10, 1.08, 1.04);
    vec3 beltColor = vec3(0.78, 0.60, 0.47);
    vec3 color = mix(zone, beltColor, saturate(belt)) * mix(1.0, 0.82, polar);
    // 縞の中の細かい濃淡
    color *= 1.0 + 0.06 * (noise.y - 0.5) * saturate(belt + 0.3);
    vec2 grs = vec2(atan(p.y, p.x) - JUPITER_GRS_LONGITUDE, radians(degrees(asin(clamp(p.z, -1.0, 1.0))) - JUPITER_GRS_LATITUDE));
    grs.x -= TAU * floor(grs.x / TAU + 0.5);
    float spot = exp(-dot(sqr(grs / JUPITER_GRS_SIZE), vec2(1.0)) * 1.5);
    return mix(color, vec3(1.02, 0.70, 0.52), spot * 0.8);
}

// 土星の淡い帯。赤道帯が明るく、極に向かって灰色がかる
vec3 saturnBands(float sinLatitude, vec2 noise) {
    float lat = abs(degrees(asin(clamp(sinLatitude, -1.0, 1.0)))) + 1.5 * (noise.x - 0.75);
    float belt = planetBand(lat, 15.0, 28.0, 2.0) + 0.5 * planetBand(lat, 38.0, 46.0, 2.0);
    vec3 color = mix(vec3(1.05, 1.04, 1.0), vec3(0.90, 0.84, 0.76), saturate(belt));
    return color * mix(vec3(1.0), vec3(0.82, 0.86, 0.92), smoothstep(55.0, 75.0, lat));
}
#endif

#endif
