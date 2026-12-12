/*
 * 惑星の暦 (STAR_CATALOG、実験的。sky モジュール)
 * prepare1 がフレームごとに 1 回、7 惑星と木星の 4 衛星の地心の向き・視半径・太陽の向き・明るさを FrameData に書く
 * 表 (shaders/textures/planet_ephemeris.dat、tools/gen_planet_ephemeris.py) は JPL の近似のケプラー要素と、2026-2050 年の
 * JPL Horizons との差の補正。日付と時刻は実在の星と同じで、ワールドの 0 日目の 0 時が 2026-01-01 0 時 (TT として読む)
 * 地心の位置は光の届く時間だけ前の惑星の位置 (J2000 の星表と同じ astrometric の向き。光行差は星にも掛けていない)
 */
#ifndef SKY_PLANET_EPHEMERIS_GLSL
#define SKY_PLANET_EPHEMERIS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/sky/planets.glsl"

#if defined STAR_CATALOG && defined STARS
uniform sampler2D planetEphemerisTex;
// 表の並び (tools/gen_planet_ephemeris.py と揃える)
const int PLANET_EPHEMERIS_WIDTH = 256;
const int PLANET_BODY_TEXELS = 6;
const int PLANET_MOON_FIRST = 48;
const int PLANET_JUPITER_ROTATION = 60;
const int PLANET_LOOK_FIRST = 64;
const float PLANET_TABLE_START_DAY = 9496.5;
const float PLANET_TABLE_DAYS = 9132.0;
const float PLANET_TABLE_FADE_DAYS = 366.0;
// ワールドの 0 日目の 0 時 (worldTime 0 = 6 時) の J2000.0 からの日数を、整数と端数に分けたもの (star_frame.glsl の STAR_EPOCH_DAYS と同じ日)
const int PLANET_EPOCH_DAY = 9496;
const float PLANET_EPOCH_FRACTION = 0.75;
const float AU_KM = 149597870.7;
// 光が 1 au を進む日数
const float LIGHT_DAYS_PER_AU = 0.0057755183;
// J2000 の黄道傾斜角 (Horizons の ICRF の黄道と同じ 84381.448 秒)
const float PLANET_OBLIQUITY = 0.40909280422;

vec4 planetTexel(int i) { return texelFetch(planetEphemerisTex, ivec2(i % PLANET_EPHEMERIS_WIDTH, i / PLANET_EPHEMERIS_WIDTH), 0); }

/*
 * 1 周を 2^32 とする固定小数の角 (rad)。整数の日の分は uint の掛け算の折り返しで周回を落とす
 * (float で「1 日の回転 x 日数」を作ると、水星やイオでは 1 万日で角の刻みが数秒角から度の単位になる)
 */
float planetFixedAngle(vec4 fixedTexel, float rate, int day, float fraction) {
    uint start = (uint(fixedTexel.x) << 16u) | uint(fixedTexel.y);
    uint perDay = (uint(fixedTexel.z) << 16u) | uint(fixedTexel.w);
    return float(start + perDay * uint(day)) * (TAU / 4294967296.0) + rate * fraction;
}

// 黄道座標から赤道座標へ
vec3 planetEquatorial(vec3 v) {
    float c = cos(PLANET_OBLIQUITY), s = sin(PLANET_OBLIQUITY);
    return vec3(v.x, c * v.y - s * v.z, s * v.y + c * v.z);
}

/*
 * 天体 k の日心位置 (J2000 の黄道座標、au)。JPL の Table 2a/2b の手順 (tools/gen_planet_ephemeris.py の kepler と同じ式) に、
 * 期間内なら区間ごとの Chebyshev の補正 (Clenshaw の漸化式) を足す
 */
vec3 planetHeliocentric(int k, int day, float fraction) {
    int base = k * PLANET_BODY_TEXELS;
    vec4 e0 = planetTexel(base);
    vec4 e1 = planetTexel(base + 1);
    vec4 e2 = planetTexel(base + 2);
    vec4 e3 = planetTexel(base + 3);
    float t = (float(day) + fraction) / 36525.0;
    float a = e0.x + e0.y * t;
    float e = e0.z + e0.w * t;
    float inc = e1.x + e1.y * t;
    float node = e1.z + e1.w * t;
    float peri = e2.x + e2.y * t;
    float meanLongitude = planetFixedAngle(planetTexel(base + 4), e3.z, day, fraction);
    float ft = e2.w * t;
    float m = meanLongitude - peri + e2.z * t * t + e3.x * cos(ft) + e3.y * sin(ft);
    m -= TAU * floor(m / TAU + 0.5);
    float ecc = m + e * sin(m);
    for (int i = 0; i < 4; i++) ecc -= (ecc - e * sin(ecc) - m) / (1.0 - e * cos(ecc));
    vec2 orbit = a * vec2(cos(ecc) - e, sqrt(1.0 - e * e) * sin(ecc));
    float w = peri - node;
    float cw = cos(w), sw = sin(w), cn = cos(node), sn = sin(node), ci = cos(inc), si = sin(inc);
    vec3 pos = vec3((cw * cn - sw * sn * ci) * orbit.x + (-sw * cn - cw * sn * ci) * orbit.y,
                    (cw * sn + sw * cn * ci) * orbit.x + (-sw * sn + cw * cn * ci) * orbit.y,
                    sw * si * orbit.x + cw * si * orbit.y);

    float local = float(day) - PLANET_TABLE_START_DAY + fraction;
    if (local >= PLANET_TABLE_DAYS) return pos;
    vec4 table = planetTexel(base + 5); // (最初の係数, 区間の日数, 係数の数, 区間の数)
    int segment = min(int(local / table.y), int(table.w) - 1);
    float x = 2.0 * (local - float(segment) * table.y) / table.y - 1.0;
    int first = int(table.x) + segment * int(table.z);
    vec3 b1 = vec3(0.0), b2 = vec3(0.0);
    for (int j = int(table.z) - 1; j >= 1; j--) {
        vec3 next = 2.0 * x * b1 - b2 + planetTexel(first + j).xyz;
        b2 = b1;
        b1 = next;
    }
    vec3 correction = x * b1 - b2 + planetTexel(first).xyz;
    return pos + correction * saturate((PLANET_TABLE_DAYS - local) / PLANET_TABLE_FADE_DAYS);
}

/*
 * 見かけの等級の位相と距離以外の項 (Mallama & Hilton 2018 の式。phase は度)。土星は本体だけ (式 11)
 * 火星の経度・季節の補正、海王星の年ごとの変化は省く (どちらも 0.1 等以下)
 */
float planetMagnitude(int p, float phase, vec3 toEarth, vec3 toSun) {
    float a = phase;
    if (p == 0) return -0.613 + a * (6.3280e-2 + a * (-1.6336e-3 + a * (3.3644e-5 + a * (-3.4265e-7 + a * (1.6893e-9 - 3.0334e-12 * a)))));
    if (p == 1) return a <= 163.7 ? -4.384 + a * (-1.044e-3 + a * (3.687e-4 + a * (-2.814e-6 + 8.938e-9 * a)))
                                  : 236.05828 + a * (-2.81914 + 8.39034e-3 * a);
    if (p == 2) return -1.601 + a * (0.02267 - 0.0001302 * a);
    if (p == 3) return -9.395 + a * (-3.7e-4 + 6.16e-4 * a);
    if (p == 4) return -8.95 + a * (-3.7e-4 + 6.16e-4 * a);
    if (p == 5) {
        // 地球と太陽から見た緯度の絶対値の平均 (度)。天王星の扁平率は小さく、惑星中心の緯度で代える
        float latitude = 0.5 * (abs(degrees(asin(dot(toEarth, URANUS_POLE)))) + abs(degrees(asin(dot(toSun, URANUS_POLE)))));
        return -7.110 - 8.4e-4 * latitude + a * (6.587e-3 + 1.045e-4 * a);
    }
    return -7.00;
}

// 土星の環と本体を合わせた等級 (Mallama & Hilton 2018 の式 10)。環が裏から照らされる時は環の分が 0
float saturnSystemMagnitude(float phase, vec3 toEarth, vec3 toSun) {
    float earthLat = asin(dot(toEarth, SATURN_POLE));
    float sunLat = asin(dot(toSun, SATURN_POLE));
    float b = earthLat * sunLat > 0.0 ? sqrt(earthLat * sunLat) : 0.0;
    return -8.914 - 1.825 * sin(b) + 0.026 * phase - 0.378 * sin(b) * exp(-2.25 * phase);
}


// 土星の環の明るさの分布を見える面積で積分した値 (赤道半径の 2 乗の単位)。環の分の明るさを画素へ配る時に割る
float saturnRingIntegral(float mu) {
    const int SAMPLES = 64;
    float step = (SATURN_RING_OUTER - SATURN_RING_INNER) / float(SAMPLES);
    float sum = 0.0;
    for (int i = 0; i < SAMPLES; i++) {
        float r = SATURN_RING_INNER + (float(i) + 0.5) * step;
        sum += saturnRing(r * SATURN_RADIUS_KM, mu, 1.0).x * r;
    }
    return sum * TAU * step * abs(mu);
}

void planetEphemerisStore() {
    int day = PLANET_EPOCH_DAY + worldDay;
    float fraction = PLANET_EPOCH_FRACTION + float(worldTime) / 24000.0;
    vec3 earth = planetHeliocentric(2, day, fraction);
    vec3 jupiterView = vec3(0.0);
    vec3 jupiterSun = vec3(0.0);
    float jupiterDistance = 1.0, jupiterSunDistance = 1.0, jupiterLightTime = 0.0;
    for (int p = 0; p < PLANET_COUNT; p++) {
        int k = p < 2 ? p : p + 1;
        float lightTime = distance(planetHeliocentric(k, day, fraction), earth) * LIGHT_DAYS_PER_AU;
        vec3 helio = planetEquatorial(planetHeliocentric(k, day, fraction - lightTime));
        vec3 geo = helio - planetEquatorial(earth);
        float delta = length(geo);
        float r = length(helio);
        vec3 view = geo / delta;
        vec3 toSun = -helio / r;
        float phase = atan(length(cross(toSun, view)), dot(toSun, -view));
        float magnitude = 5.0 * log2(r * delta) / log2(10.0) + planetMagnitude(p, degrees(phase), -view, toSun);
        vec4 look = planetTexel(PLANET_LOOK_FIRST + 2 * p);
        vec4 size = planetTexel(PLANET_LOOK_FIRST + 2 * p + 1);
        frameData.planetDir[p] = vec4(view, size.x / (delta * AU_KM));
        float flux = exp2(-0.4 * magnitude * log2(10.0));
        frameData.planetSun[p] = vec4(toSun, flux);
        frameData.planetColor[p] = look;
        if (p == PLANET_JUPITER) {
            jupiterView = view;
            jupiterSun = toSun;
            jupiterDistance = delta;
            jupiterSunDistance = r;
            jupiterLightTime = lightTime;
            vec4 rotation = planetTexel(PLANET_JUPITER_ROTATION);
            float w = planetFixedAngle(rotation, planetTexel(PLANET_JUPITER_ROTATION + 1).x, day, fraction - lightTime);
            frameData.jupiterSaturn.x = w - TAU * floor(w / TAU);
        }
        if (p == PLANET_SATURN) {
            // 環の分の明るさ = 環と本体の等級 - 本体の等級。環を画素へ配る倍率をそのぶんの照度 / 環の面積の積分にする
            float system = exp2(-0.4 * (5.0 * log2(r * delta) / log2(10.0) + saturnSystemMagnitude(degrees(phase), -view, toSun)) * log2(10.0));
            float ring = max(system - flux, 0.0);
            frameData.jupiterSaturn.yz = vec2(ring, ring / max(saturnRingIntegral(dot(view, SATURN_POLE)), 1e-6));
        }
    }

    // 木星の 4 衛星: 平均の軌道面の円軌道。木星と同じ光の時間だけ前の位置
    float sunBlur = SUN_ANGULAR_RADIUS_AU / jupiterSunDistance;
    for (int m = 0; m < JUPITER_MOON_COUNT; m++) {
        vec4 orbit = planetTexel(PLANET_MOON_FIRST + 3 * m + 1); // (1 日の回転, 軌道半径, V(1,0) の照度の比, 衛星の半径)
        vec3 pole = planetTexel(PLANET_MOON_FIRST + 3 * m + 2).xyz;
        vec3 x = normalize(cross(vec3(0.0, 0.0, 1.0), pole));
        float lon = planetFixedAngle(planetTexel(PLANET_MOON_FIRST + 3 * m), orbit.x, day, fraction - jupiterLightTime);
        vec3 offset = orbit.y * (cos(lon) * x + sin(lon) * cross(pole, x));
        float visible = planetBehindVisibility(offset, jupiterView, JUPITER_POLE, JUPITER_FLATTENING, orbit.w);
        float lit = planetBehindVisibility(offset, -jupiterSun, JUPITER_POLE, JUPITER_FLATTENING, orbit.w + sunBlur * dot(offset, -jupiterSun));
        float flux = orbit.z / sqr(jupiterSunDistance * jupiterDistance);
        frameData.jupiterMoons[m] = vec4(offset, flux * visible * lit);
    }
}
#endif

#endif
