/*
 * 雨・雪の粒をバニラの列の四角形の中に作り直す (sky モジュール、gbuffers_weather の fragment 専用。画素の幅を fwidth で見る)
 * 粒はワールドに固定した格子から決め、1 つの粒の上で一定の座標を使うので、毎フレームの乱数で粒の生死が揺れない
 */
#ifndef SKY_PRECIPITATION_PARTICLES_GLSL
#define SKY_PRECIPITATION_PARTICLES_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/sky/precipitation.glsl"

#if RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
/*
 * 列の四角形の上の点を、粒を並べる座標 (u, w) に直す
 * u: 四角形の横 (m、-0.5..0.5 を周期で折り返す) に風の傾きを足したもの。w: 高さに落下の距離を足したもの (1 つの粒の上で一定)
 * バニラは列 (x+0.5, z+0.5) に、カメラの列への向きと直角な幅 1 の四角形を立てる。中心から 0.5 以内なので列は floor で求まる
 */
struct PrecipColumn {
    ivec2 cell;     // 列のワールドの整数座標
    float lateral;  // 四角形の上の横の位置 (m)
    float windLat;  // 風の四角形に沿った成分 (m/s)
};

PrecipColumn precipitationColumn(vec3 playerPos) {
    vec2 rel = playerPos.xz + cameraPositionFract.xz;
    vec2 cellRel = floor(rel);
    // 向きはバニラと同じくカメラの列からの整数の差で決まる (中央の列は退化するので任意の向き)
    vec2 off = cellRel;
    vec2 perp = dot(off, off) > 0.0 ? normalize(vec2(-off.y, off.x)) : vec2(1.0, 0.0);
    PrecipColumn c;
    c.cell = ivec2(cellRel) + cameraPositionInt.xz;
    c.lateral = dot(rel - cellRel - 0.5, perp);
    c.windLat = dot(precipitationWind(), perp);
    return c;
}

// 横の距離を周期 1 で折り返す (列の端から出た粒は反対の端から入る。隣の列の四角形とは奥行きが違うので継ぎ目は見えない)
float precipWrap(float d) { return d - round(d); }

/*
 * 粒は四角形の幅を slots 本に分けた通り道に並べ、画素の通り道に縦に並ぶ区画の 1 粒だけを調べる
 * (候補を層ごとに全部調べるより、同じ数の粒を 1 回のハッシュで出せる。雨の四角形は画面を何重にも覆うので、画素ごとの手間がそのまま効く)
 * 区画の高さは通り道ごとに +-20% 変えて周期をずらす。戻り値: x = 通り道の中の位置 (通り道の幅を 1、中心 0)、y = 区画の中の位置 (区画の下端 0)、
 * z = 区画の高さ。hash は区画の種
 */
vec3 precipSlotCell(PrecipColumn col, float u, float w, float slots, float cell, uint salt, out uint hash) {
    float su = (precipWrap(u) + 0.5) * slots;
    float slot = min(floor(su), slots - 1.0);
    uint key = (uint(col.cell.x + 32768) * 73856093u) ^ (uint(col.cell.y + 32768) * 19349663u) ^ (uint(slot) * 83492791u) ^ salt;
    float phase = hash1(key);
    float cellH = cell * (0.8 + 0.4 * phase);
    float k = floor(w / cellH + phase);
    hash = pcgHash(key ^ (uint(int(k)) * 2654435761u));
    return vec3(su - slot - 0.5, w - (k - phase) * cellH, cellH);
}

// 種の 8 bit を [0,1] に
float precipHashByte(uint hash, uint shift) { return float((hash >> shift) & 0xffu) / 255.0; }
#endif

/*
 * 粒は露光 PRECIP_TRAIL_TIME の間に通った跡 (頭が今の位置、尾ほど薄い) として描く
 * 目に見える雨は筋で、長さは目の時間の積分 (30〜100 ms) で決まる。1 フレームの位置の点では雨に見えない
 */
const float PRECIP_TRAIL_TIME = 0.12;

#if RAIN_PARTICLES_MODE == 1
/*
 * 雨筋の被覆 [0,1]。四角形の幅を RAIN_SLOTS 本の通り道に分け、画素の通り道に縦に並ぶ区画の 1 本の候補だけを調べる
 * (候補を層ごとに全部調べるより、同じ本数を 1 回のハッシュで出せる。雨の四角形は画面を何重にも覆うので、画素ごとの手間がそのまま効く)
 * 濃さ m で採否の確率を変える (粒の数が変わる。明るさは変えない)。太さは画素の幅で広げ、細い筋は面積の割合だけ薄くする
 */
const float RAIN_SLOTS = 12.0;
const float RAIN_FALL_SPEED = 6.5;      // m/s (直径 2 mm の終端速度)
const float RAIN_STREAK_LENGTH = RAIN_FALL_SPEED * PRECIP_TRAIL_TIME;
const float RAIN_CELL = 1.3;            // 区画の高さ (m)。筋が区画に収まる長さ。通り道ごとに +-20% 変えて周期をずらす
const float RAIN_CELL_JITTER = 0.1;     // 区画の中の筋の位置のずれ (区画の高さの割合)
const float RAIN_STREAK_WIDTH = 0.008;  // 見かけの筋の太さ (m)。粒の径 (2〜3 mm) に、ぶれ・ピントのぼけ・光のにじみを足した値
const float RAIN_TAIL_FADE = 0.65;      // 尾の端で弱める割合
const float RAIN_PRESENCE = 0.4;        // 区画に筋がある確率 (濃さ m で増減し、1 で頭打ち)

float rainStreakCoverage(vec3 playerPos, PrecipColumn col, float m) {
    float y = playerPos.y + cameraPosition.y;
    float slope = col.windLat / RAIN_FALL_SPEED;
    float u = col.lateral + slope * y;
    float w = y + RAIN_FALL_SPEED * frameTimeCounter;
    float fwU = max(fwidth(u), 1e-5);
    float fwW = max(fwidth(w), 1e-5);
    // 傾いた筋を横に切った幅は太さより広い
    float width = RAIN_STREAK_WIDTH * sqrt(1.0 + slope * slope);
    float halfWidth = 0.5 * max(width, fwU);
    float thin = width / max(width, fwU);

    uint h;
    vec3 sc = precipSlotCell(col, u, w, RAIN_SLOTS, RAIN_CELL, 0u, h);
    float pick = float(h & 0xffffu) / 65535.0 / (RAIN_PRESENCE * m);
    if (pick >= 1.0) return 0.0;
    // 通り道の中の横の位置。隣の通り道へはみ出さないよう、太さと縁のぼかしの分だけ内側に置く
    float room = max(0.5 - (halfWidth + 0.5 * fwU) * RAIN_SLOTS, 0.0);
    float du = abs(sc.x - (precipHashByte(h, 16u) - 0.5) * 2.0 * room) / RAIN_SLOTS;
    // 頭 (今の位置、w の小さい側) からの距離
    float head = (0.5 + (precipHashByte(h, 24u) - 0.5) * 2.0 * RAIN_CELL_JITTER) * sc.z - 0.5 * RAIN_STREAK_LENGTH;
    float s = (sc.y - head) / RAIN_STREAK_LENGTH;
    float across = 1.0 - smoothstep(halfWidth - 0.5 * fwU, halfWidth + 0.5 * fwU, du);
    float along = smoothstep(-fwW, fwW, sc.y - head) * (1.0 - smoothstep(1.0 - fwW / RAIN_STREAK_LENGTH, 1.0, s));
    // 粒の大きさのばらつきを濃さに (採否に使った乱数を [0,1) に引き伸ばして使い回す)
    return across * along * (1.0 - RAIN_TAIL_FADE * saturate(s)) * thin * (0.55 + 0.45 * pick);
}
#endif

#if SNOW_PARTICLES_MODE == 1
/*
 * 雪片の被覆 [0,1]。ゆっくり落ちながら左右に揺れる丸い点と、その短い跡。小さい点は面積の割合だけ薄くする
 * 雪は風に流されやすいので、見かけの傾きに上限を置く (横殴りでも四角形の中で粒が途切れて見えないように)
 * 揺れても通り道からはみ出さない幅にする (通り道の半分 > 揺れ + 半径の上限)
 */
const float SNOW_SLOTS = 6.0;
const float SNOW_FALL_SPEED = 0.6;      // m/s (雪片の終端速度の代表 0.4〜1.0)
const float SNOW_TRAIL = SNOW_FALL_SPEED * PRECIP_TRAIL_TIME;
const float SNOW_CELL = 0.6;
const float SNOW_FLAKE_RADIUS = 0.015;  // m (径 1.5〜4.5 cm のぼたん雪の塊)
const float SNOW_PRESENCE = 0.5;
const float SNOW_SLOPE_MAX = 0.6;
const float SNOW_FLUTTER = 0.04;        // 左右の揺れの振れ幅 (m)
const float SNOW_FLUTTER_RATE = 3.5;    // 揺れの角速度 (rad/s)
const float SNOW_TAIL_FADE = 0.7;

float snowFlakeCoverage(vec3 playerPos, PrecipColumn col) {
    float y = playerPos.y + cameraPosition.y;
    float t = frameTimeCounter;
    float slope = clamp(col.windLat / SNOW_FALL_SPEED, -SNOW_SLOPE_MAX, SNOW_SLOPE_MAX);
    float u = col.lateral + slope * y;
    float w = y + SNOW_FALL_SPEED * t;
    float fw = max(max(fwidth(u), fwidth(w)), 1e-5);
    uint h;
    vec3 sc = precipSlotCell(col, u, w, SNOW_SLOTS, SNOW_CELL, 0x9e3779b9u, h);
    float pick = float(h & 0xffffu) / 65535.0 / SNOW_PRESENCE;
    if (pick >= 1.0) return 0.0;
    float size = precipHashByte(h, 16u);
    float r = SNOW_FLAKE_RADIUS * (0.5 + size);
    // 頭 (今の位置) は区画の下寄り、跡は w の大きい側へ伸びる
    float head = (0.2 + 0.4 * precipHashByte(h, 24u)) * sc.z;
    float back = clamp(sc.y - head, 0.0, SNOW_TRAIL);
    float rate = SNOW_FLUTTER_RATE * (1.0 + 0.5 * pick);
    float sway = SNOW_FLUTTER * sin(rate * (t - back / SNOW_FALL_SPEED) + TAU * size);
    vec2 d = vec2(sc.x / SNOW_SLOTS - sway, sc.y - head - back);
    float re = max(r, fw);
    return sqr(r / re) * (1.0 - smoothstep(0.25, 1.0, dot(d, d) / (re * re))) * (1.0 - SNOW_TAIL_FADE * back / SNOW_TRAIL);
}
#endif

#endif
