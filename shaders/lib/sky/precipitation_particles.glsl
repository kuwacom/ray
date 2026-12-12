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
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/sky/rain_trail.glsl"

#if SNOW_PARTICLES_MODE == 1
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
    vec2 rel = playerPos.xz + getCameraFract().xz;
    vec2 cellRel = floor(rel);
    // 向きはバニラと同じくカメラの列からの整数の差で決まる (中央の列は退化するので任意の向き)
    vec2 off = cellRel;
    vec2 perp = dot(off, off) > 0.0 ? normalize(vec2(-off.y, off.x)) : vec2(1.0, 0.0);
    PrecipColumn c;
    c.cell = ivec2(cellRel) + getCameraBlock().xz;
    c.lateral = dot(rel - cellRel - 0.5, perp);
    c.windLat = dot(precipitationWind(), perp);
    return c;
}
#endif

#if RAIN_PARTICLES_MODE == 1 || SNOW_PARTICLES_MODE == 1
// 横の距離を周期 1 で折り返す (列の端から出た粒は反対の端から入る。隣の列の四角形とは奥行きが違うので継ぎ目は見えない)
float precipWrap(float d) { return d - round(d); }

/*
 * 粒は四角形の幅を slots 本に分けた通り道に並べ、画素の通り道に縦に並ぶ区画の 1 粒だけを調べる
 * (候補を層ごとに全部調べるより、同じ数の粒を 1 回のハッシュで出せる。雨の四角形は画面を何重にも覆うので、画素ごとの手間がそのまま効く)
 * 区画の高さは通り道ごとに +-20% 変えて周期をずらす。戻り値: x = 通り道の中の位置 (通り道の幅を 1、中心 0)、y = 区画の中の位置 (区画の下端 0)、
 * z = 区画の高さ。hash は区画の種
 */
vec3 precipSlotCell(uint columnSeed, float u, float w, float slots, float cell, uint salt, out uint hash) {
    float su = (precipWrap(u) + 0.5) * slots;
    float slot = min(floor(su), slots - 1.0);
    uint key = columnSeed ^ (uint(slot) * 83492791u) ^ salt;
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
#if SNOW_PARTICLES_MODE == 1
const float PRECIP_TRAIL_TIME = 0.015;
#endif

#if RAIN_PARTICLES_MODE == 1
/*
 * 雨筋の被覆 [0,1]。四角形の幅を RAIN_SLOTS 本の通り道に分け、画素の通り道に縦に並ぶ区画の 1 本の候補だけを調べる
 * (候補を層ごとに全部調べるより、同じ本数を 1 回のハッシュで出せる。雨の四角形は画面を何重にも覆うので、画素ごとの手間がそのまま効く)
 * 濃さ m で採否の確率を変える (粒の数が変わる。明るさは変えない)。太さは画素の幅で広げ、細い筋は面積の割合だけ薄くする
 */
const float RAIN_SLOTS = ceil(30.0 * RAIN_STREAK_DENSITY);
const float RAIN_CELL = max(0.38, 2.0 * RAIN_STREAK_LENGTH);
const float RAIN_CELL_JITTER = 0.2;     // 区画の中の筋の位置のずれ (区画の高さの割合)
const float RAIN_TAIL_FADE = 0.65;      // 尾の端で弱める割合
const float RAIN_PRESENCE = 0.4;        // 区画に筋がある確率 (濃さ m で増減し、1 で頭打ち)
const float RAIN_VIEW_NEAR = 0.1;

float rainStreakCoverage(vec3 playerPos, vec2 pixel, vec3 trail, vec4 trailClip, vec3 flow, vec4 plane,
                          uint columnSeed, out vec3 dropPos, out vec3 headPos, out float glint) {
    float y = playerPos.y + cameraPosition.y;
    vec3 ray = playerPos - gbufferModelViewInverse[3].xyz;
    vec2 across = plane.xy;
    float depthSlope = plane.z;
    float depth = plane.w;

    // 3D の跡をカメラから板へ投影すると、これらの線は同じ消失点へ向かう
    // 視点の高さを通る横座標 u はその線上で一定なので、太い板を回さず、1 候補だけ選べる
    float dy = flow.z;
    // 落下軸を越すと尾が下へ反転する。投影が潰れる狭い範囲だけ水平層に任せる
    float minDy = trail.y * 0.08;
    float slope = flow.y / (abs(dy) < minDy ? minDy : dy);
    float u = flow.x - slope * ray.y;
    float w = y + RAIN_FALL_SPEED * frameTimeCounter;
    float fwU = max(fwidth(u), 1e-5);
    float fwW = max(fwidth(w), 1e-5);
    if (depth < 0.05 || abs(dy) < minDy) return 0.0;

    uint h;
    vec3 sc = precipSlotCell(columnSeed, u, w, RAIN_SLOTS, RAIN_CELL, 0u, h);
    float presence = RAIN_PRESENCE;
    float pick = float(h & 0xffffu) / 65535.0;
    #ifdef RAIN_BANDS
    if (pick >= presence * 2.0) return 0.0;
    #else
    if (pick >= presence) return 0.0;
    #endif
    // 頭 (今の位置、w の小さい側) からの距離
    float head = (0.28 + (precipHashByte(h, 24u) - 0.5) * RAIN_CELL_JITTER) * sc.z;
    if (dy < 0.0) head = sc.z - head;
    float headDy = head - sc.y;
    float along = -sign(dy) * headDy;
    if (along < -fwW) return 0.0;
    float headY = ray.y + headDy;
    float headStretch = 1.0 - depthSlope * headY / trail.y;
    // 採否と同じビットで粒径を決めると薄い帯で大粒が消える
    vec2 shape = rainDropShape(hash1(h));
    // 空を見上げると短い筋が一画素にも満たなくなる。屈折した空の広がりは灯りの像と分ける
    float sky = smoothstep(0.10, 0.60, -gbufferModelView[1].z);
    float diameter = RAIN_STREAK_WIDTH * (shape.x + sky);
    float footprint = max(diameter * sqrt(1.0 + slope * slope) / max(abs(headStretch), 0.08), fwU);
    // 隣の通り道へはみ出さないよう、太さと縁のぼかしの分だけ内側に置く
    float room = max(0.5 - footprint * RAIN_SLOTS, 0.0);
    float du = (sc.x - (precipHashByte(h, 16u) - 0.5) * 2.0 * room) / RAIN_SLOTS;
    if (abs(du) > footprint) return 0.0;

    // 画素の通り道に雨筋がある時だけ、視線と落下軸の角度と画面上の頭・尾を求める
    float axial = abs(dot(ray, trail)) * inversesqrt(dot(ray, ray) * dot(trail, trail));
    // カメラが鉛直を向く時は周縁の尾も短くして、中央だけが抜ける輪を作らない
    vec2 board = rainBoardWeight(abs(gbufferModelView[1].z), axial);
    // 頭を動かさず、尾だけを短くする。板に投影した尾が次の縦区画まで伸びると候補から外れるので、区画内に収める
    float margin = max((dy < 0.0 ? head : sc.z - head) - fwW, 0.0);
    float trailScale = min(shape.y * board.x, 0.45 / max(-depthSlope, EPS));
    float headDyProjected = abs(trail.y - headY * depthSlope);
    trailScale = min(trailScale, margin / max(headDyProjected - margin * depthSlope, EPS));
    if (along > trailScale * headDyProjected / (1.0 + trailScale * depthSlope) + fwW) return 0.0;

    float lateral = slope * headDy - du * headStretch;
    headPos = playerPos + vec3(across.x * lateral, headDy, across.y * lateral);
    vec3 viewHead = playerToView(headPos);
    if (viewHead.z >= -RAIN_VIEW_NEAR) return 0.0;
    vec4 headClip = gbufferProjection * vec4(viewHead, 1.0);
    // 投影行列をもう一度掛けず、頂点で投影した尾の差だけを足す
    trailScale = min(trailScale, (headClip.w - RAIN_VIEW_NEAR) / max(-trailClip.w, EPS));
    vec4 tailClip = headClip + trailScale * trailClip;
    vec2 headPx = (headClip.xy / headClip.w * 0.5 + 0.5) * viewSize();
    vec2 tailPx = (tailClip.xy / tailClip.w * 0.5 + 0.5) * viewSize();
    vec2 segment = tailPx - headPx;
    float s = saturate(dot(pixel - headPx, segment) / max(dot(segment, segment), EPS));
    float width = diameter * (0.5 * viewHeight * gbufferProjection[1][1]) / -viewHead.z;
    float radius = 0.5 * max(width, 1.0);
    float d = length(pixel - headPx - segment * s);
    #ifdef RAIN_BANDS
    if (d >= radius + 0.5) return 0.0;
    // 板の上下の端から補間すると数ブロックの斑が消える。尾の画素も頭と同じ採否を使う
    presence *= max(RAIN_BAND_MIN_DENSITY, rainBandDensity(headPos + cameraPosition, 0.0));
    if (pick >= presence) return 0.0;
    #endif
    dropPos = headPos + trail * (trailScale * s);
    glint = rainDropGlint(shape, precipHashByte(h, 0u)) * shape.x / (shape.x + sky);
    // 粒の大きさのばらつきを濃さに (採否に使った乱数を [0,1) に引き伸ばして使い回す)
    return (1.0 - smoothstep(radius - 0.5, radius + 0.5, d)) * min(width, 1.0)
        * (1.0 - RAIN_TAIL_FADE * s) * (0.55 + 0.45 * pick / presence) * board.y;
}
#endif

#if SNOW_PARTICLES_MODE == 1
/*
 * 雪片の被覆 [0,1]。ゆっくり落ちながら左右に揺れる丸い点と、その短い跡。小さい点は面積の割合だけ薄くする
 * 雪は風に流されやすいので、見かけの傾きに上限を置く (横殴りでも四角形の中で粒が途切れて見えないように)
 * 揺れても通り道からはみ出さない幅にする (通り道の半分 > 揺れ + 半径の上限)
 */
const float SNOW_SLOTS = 10.0;
const float SNOW_FALL_SPEED = 0.6;      // m/s (雪片の終端速度の代表 0.4〜1.0)
const float SNOW_CELL = 0.36;
const float SNOW_FLAKE_RADIUS = 0.014;  // m (大粒は径 4 cm ほどのぼたん雪の塊)
const float SNOW_PRESENCE = 0.72;
const float SNOW_SLOPE_MAX = 1.25;
const float SNOW_FLUTTER = 0.02;        // 左右の揺れの振れ幅 (m)
const float SNOW_FLUTTER_RATE = 3.5;    // 揺れの角速度 (rad/s)
const float SNOW_TAIL_FADE = 0.7;

float snowFlakeCoverage(vec3 playerPos, PrecipColumn col) {
    float y = playerPos.y + cameraPosition.y;
    float t = frameTimeCounter;
    uint seed = precipColumnSeed(col.cell);
    float speed = SNOW_FALL_SPEED * mix(0.7, 1.3, hash1(seed));
    float slope = clamp(0.12 * col.windLat / speed, -SNOW_SLOPE_MAX, SNOW_SLOPE_MAX);
    float u = col.lateral + slope * playerPos.y;
    float w = y + speed * t;
    float fw = max(max(fwidth(col.lateral), fwidth(w)), 1e-5);
    uint h;
    vec3 sc = precipSlotCell(seed, u, w, SNOW_SLOTS, SNOW_CELL, 0x9e3779b9u, h);
    float pick = float(h & 0xffffu) / 65535.0 / SNOW_PRESENCE;
    if (pick >= 1.0) return 0.0;
    float size = precipHashByte(h, 16u);
    float r = SNOW_FLAKE_RADIUS * (0.4 + size * size);
    // 頭 (今の位置) は区画の下寄り、跡は w の大きい側へ伸びる
    float head = (0.2 + 0.4 * precipHashByte(h, 24u)) * sc.z;
    float trail = speed * PRECIP_TRAIL_TIME * (0.4 + size);
    float back = clamp(sc.y - head, 0.0, trail);
    float rate = SNOW_FLUTTER_RATE * (1.0 + 0.5 * pick);
    float sway = SNOW_FLUTTER * sin(rate * (t - back / speed) + TAU * size);
    // 風で傾けた格子の中で距離だけを板の座標へ戻し、丸い粒を斜めに引き伸ばさない
    float dy = sc.y - head - back;
    vec2 d = vec2(sc.x / SNOW_SLOTS - sway - slope * dy, dy);
    float re = max(r, fw);
    return sqr(r / re) * (1.0 - smoothstep(0.25, 1.0, dot(d, d) / (re * re))) * (1.0 - SNOW_TAIL_FADE * back / trail);
}
#endif

#endif
