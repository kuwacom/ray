/*
 * 雨・雪の粒をバニラの列の四角形の中に作り直す (sky モジュール、gbuffers_weather の fragment 専用。画素の幅を fwidth で見る)
 * 粒はワールドに固定した格子から決め、1 つの粒の上で一定の座標を使うので、毎フレームの乱数で粒の生死が揺れない
 */
#ifndef SKY_PRECIPITATION_PARTICLES_GLSL
#define SKY_PRECIPITATION_PARTICLES_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/sky/rain_trail.glsl"
//@include "/lib/buffers/frame_data.glsl"

#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
// 投影幅、短辺の逆数、長辺の逆数
flat in vec3 precipFootprint;
#ifdef DOF
flat in vec2 rainBlurLayout;
// カメラの定義は DoF が有効な本体だけで読む
float rainBlurRadius(float dist);
#endif

// 単位正方形を通る距離は中央が長辺の逆数、両端で線形にゼロ。台形の面積は向きによらず 1
float precipEdge(float lateral) {
    return saturate((0.5 * precipFootprint.x - abs(lateral)) * precipFootprint.y);
}
#endif

#if SNOW_PARTICLES_MODE == 1
/*
 * 列の四角形の上の点を、粒を並べる座標 (u, w) に直す
 * u: 四角形の横 (m、-0.5..0.5 を周期で折り返す) から風の移動分を引いたもの。w: 高さに落下の距離を足したもの (1 つの粒の上で一定)
 * バニラは列 (x+0.5, z+0.5) に、カメラの列への向きと直角な幅 1 の四角形を立てる。中心から 0.5 以内なので列は floor で求まる
 */
struct PrecipColumn {
    ivec2 cell;     // 列のワールドの整数座標
    float lateral;  // 四角形の上の横の位置 (m)
    float windLat;  // 風向の四角形に沿った成分
    vec2 across;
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
    c.windLat = dot(PRECIP_WIND_DIR, perp);
    c.across = perp;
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
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
/*
 * 雨筋の被覆 [0,1]。四角形の幅を slots 本の通り道に分け、画素の通り道に縦に並ぶ区画の 1 本の候補だけを調べる
 * (候補を層ごとに全部調べるより、同じ本数を 1 回のハッシュで出せる。雨の四角形は画面を何重にも覆うので、画素ごとの手間がそのまま効く)
 * 濃さ m で採否の確率を変える (粒の数が変わる。明るさは変えない)。太さは画素の幅で広げ、細い筋は面積の割合だけ薄くする
 */
const float RAIN_CELL_JITTER = 0.2;     // 区画の中の筋の位置のずれ (区画の高さの割合)
const float RAIN_TAIL_FADE = 0.65;      // 尾の端で弱める割合
const float RAIN_VIEW_NEAR = 0.1;

float rainStreakCoverage(vec3 playerPos, vec2 pixel, vec3 trail, vec4 trailClip, vec3 flow, vec4 plane,
                          uint columnSeed, vec3 pattern, out vec3 dropPos, out vec3 headPos, out float glint) {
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
    float slots = pattern.x / precipFootprint.x;
    vec3 sc = precipSlotCell(columnSeed, u / precipFootprint.x, w, pattern.x, pattern.y, 0u, h);
    float presence = pattern.z; // 区画に筋がある確率 (濃さ m で増減し、1 で頭打ち)
    // 中央の増分は通り道の本数に含め、端では粒を間引く。灯りの粒の明るさは変えない
    presence *= precipEdge(flow.x);
    float pick = float(h & 0xffffu) / 65535.0;
    #ifdef RAIN_BANDS
    if (pick >= presence * RAIN_BAND_MAX_DENSITY) return 0.0;
    #else
    if (pick >= presence) return 0.0;
    #endif
    // 頭 (今の位置、w の小さい側) からの距離
    float head = (0.28 + (precipHashByte(h, 24u) - 0.5) * RAIN_CELL_JITTER) * sc.z;
    if (dy < 0.0) head = sc.z - head;
    float headDy = head - sc.y;
    float along = -sign(dy) * headDy;
    #ifdef DOF
    float endReach = fwW + rainBlurLayout.x;
    if (along < -endReach) return 0.0;
    #else
    if (along < -fwW) return 0.0;
    #endif
    float headY = ray.y + headDy;
    float headStretch = 1.0 - depthSlope * headY / trail.y;
    // 採否と同じビットで粒径を決めると薄い帯で大粒が消える
    vec2 shape = rainDropShape(hash1(h));
    // 空を見上げると短い筋が一画素にも満たなくなる。屈折した空の広がりは灯りの像と分ける
    vec3 dir = normalize(ray);
    float sky = smoothstep(0.10, 0.60, dir.y);
    float share = rainLayerShare(abs(dir.y), abs(dot(dir, normalize(trail))));
    float diameter = rainApparentWidth(shape.x, sky, share);
    float footprint = max(diameter * sqrt(1.0 + slope * slope) / max(abs(headStretch), 0.08), fwU);
    #ifdef DOF
    footprint += rainBlurLayout.x * sqrt(1.0 + slope * slope) / max(abs(headStretch), 0.08);
    #endif
    // 隣の通り道へはみ出さないよう、太さと縁のぼかしの分だけ内側に置く
    float room = max(0.5 - footprint * slots, 0.0);
    float du = (sc.x - (precipHashByte(h, 16u) - 0.5) * 2.0 * room) / slots;
    if (abs(du) > footprint) return 0.0;

    // 画素の通り道に雨筋がある時だけ、視線と落下軸の角度と画面上の頭・尾を求める
    // 水平層と同じ露光時間の上限に寄せ、尾を切り替えのためだけに短くしない
    float exposure = mix(1.0, min(1.0, RAIN_LAYER_TRAIL / trail.y), share);
    // 頭を動かさず、尾だけを短くする。板に投影した尾が次の縦区画まで伸びると候補から外れるので、区画内に収める
    float margin = max((dy < 0.0 ? head : sc.z - head) - fwW, 0.0);
    float trailScale = min(shape.y * exposure, 0.45 / max(-depthSlope, EPS));
    float headDyProjected = abs(trail.y - headY * depthSlope);
    trailScale = min(trailScale, margin / max(headDyProjected - margin * depthSlope, EPS));
    #ifdef DOF
    if (along > trailScale * headDyProjected / (1.0 + trailScale * depthSlope) + endReach) return 0.0;
    #else
    if (along > trailScale * headDyProjected / (1.0 + trailScale * depthSlope) + fwW) return 0.0;
    #endif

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
    #ifdef DOF
    vec3 midpoint = headPos + trail * (0.5 * trailScale) - gbufferModelViewInverse[3].xyz;
    float blur = rainBlurRadius(length(midpoint));
    float wide = radius + blur;
    if (d >= wide + 0.5) return 0.0;
    #endif
    #ifdef RAIN_BANDS
    #ifndef DOF
    if (d >= radius + 0.5) return 0.0;
    #endif
    // 板の上下の端から補間すると数ブロックの斑が消える。尾の画素も頭と同じ採否を使う
    presence *= clamp(rainBandDensity(headPos + cameraPosition, 0.0), RAIN_BAND_MIN_DENSITY, RAIN_BAND_MAX_DENSITY);
    if (pick >= presence) return 0.0;
    #endif
    dropPos = headPos + trail * (trailScale * s);
    glint = rainDropGlint(shape, precipHashByte(h, 0u), trail.y) * shape.x / (shape.x + sky);
    // 粒の大きさのばらつきを濃さに (採否に使った乱数を [0,1) に引き伸ばして使い回す)
    #ifdef DOF
    // smoothstep の遷移帯の中心が線の実効半径。端の半円には遷移帯の二次モーメントも含める
    float span = length(segment);
    float meanRadius = radius + 0.5 * blur;
    const float SMOOTH_VARIANCE = 1.0 / 20.0;
    float baseArea = span * radius + HALF_PI * (sqr(radius) + SMOOTH_VARIANCE);
    float softArea = span * meanRadius + HALF_PI * (sqr(meanRadius) + SMOOTH_VARIANCE * sqr(blur + 1.0));
    float edge = 1.0 - smoothstep(max(radius - 0.5, 0.0), wide + 0.5, d);
    return edge * (baseArea / softArea) * min(width, 1.0) * rainBlurLayout.y
        * (1.0 - RAIN_TAIL_FADE * s) * (0.55 + 0.45 * pick / presence) * (1.0 - share);
    #else
    return (1.0 - smoothstep(radius - 0.5, radius + 0.5, d)) * min(width, 1.0)
        * (1.0 - RAIN_TAIL_FADE * s) * (0.55 + 0.45 * pick / presence) * (1.0 - share);
    #endif
}
#endif

#if SNOW_PARTICLES_MODE == 1
/*
 * 雪片の被覆 [0,1]。ゆっくり落ちながら左右に揺れる丸い点と、その短い跡。小さい点は面積の割合だけ薄くする
 * 雪は風に流されやすいので、見かけの傾きに上限を置く (横殴りでも四角形の中で粒が途切れて見えないように)
 * 揺れても通り道からはみ出さない幅にする (通り道の半分 > 揺れ + 半径の上限)
 */
#if RAIN_PARTICLES_MODE != 1
const vec2 SNOW_FALL_SPEED = vec2(0.5, 1.5); // m/s (粉雪から湿った雪片まで)
const float SNOW_TILE = 0.276;
const float SNOW_CLUMP_RATE = 0.16;
const float SNOW_PRESENCE = 0.76;
#endif
const float SNOW_FLUTTER = 0.009;       // 左右の揺れの振れ幅 (m)
const float SNOW_TAIL_FADE = 0.7;

float snowFlakeCoverage(vec3 playerPos, PrecipColumn col, float lamp, out vec3 center) {
    float y = playerPos.y + cameraPosition.y;
    float t = frameTimeCounter;
    uint seed = precipColumnSeed(col.cell);
    #if RAIN_PARTICLES_MODE == 1
    float speed = SNOW_LAYER_SPEED[int(hash1(seed) >= 0.5)];
    #else
    float speed = mix(SNOW_FALL_SPEED.x, SNOW_FALL_SPEED.y, sqr(hash1(seed)));
    #endif
    // 風上の遮りと同じ傾きで運ぶ。現在の風は短い露光跡にだけ使い、過去の位置は動かさない
    float windScale = col.windLat * speed / RAIN_FALL_SPEED;
    float u = col.lateral - windScale * frameData.rainDrift;
    float w = y + speed * t;
    float fw = max(max(fwidth(col.lateral), fwidth(w)), 1e-5);
    // 縦一列を大粒に割り当てると、灯りの前に縦縞、見上げに放射状の線が残る
    // 列ごとに格子を回し、一つの区画にぼたん雪一つか、細分した粉雪を置く
    float turn = TAU * hash1(seed ^ 0x735b26abu);
    vec2 axis = vec2(cos(turn), sin(turn));
    mat2 axes = mat2(axis, vec2(-axis.y, axis.x));
    vec2 tile = (vec2(u, w) * axes) / SNOW_TILE;
    uvec2 id = uvec2(ivec2(floor(tile)));
    uint key = pcgHash(seed ^ (id.x * 83492791u) ^ (id.y * 2654435761u));
    bool clump = precipHashByte(key, 8u) < SNOW_CLUMP_RATE;
    float divisions = clump ? 1.0 : 3.0;
    vec2 subcell = fract(tile) * divisions;
    uint h = pcgHash(key ^ (uint(floor(subcell.x) + 3.0 * floor(subcell.y)) * 0x9e3779b9u));
    float pick = float(h & 0xffffu) / 65535.0;
    // 街灯の中では暗い小粒までよく見える。板を横から見る空は水平層に渡す
    float dist = length(playerPos);
    float presence = SNOW_PRESENCE * mix(1.0, 0.49, smoothstep(0.1, 0.6, lamp));
    #if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
    // 旧フェードの有効幅 (粉雪 0.90、ぼたん雪 0.83) を保つ
    presence *= (clump ? 0.83 : 0.90) * precipFootprint.z;
    #endif
#if RAIN_PARTICLES_MODE == 1 && defined RAIN_ZENITH_DROPS
    presence *= 1.0 - smoothstep(PRECIP_HANDOFF.x, PRECIP_HANDOFF.y, abs(playerPos.y) / dist);
#endif
    if (pick >= rainStrength * presence) return 0.0;
    float size = precipHashByte(h, 16u);
    float phase = precipHashByte(h, 24u);
    float rate = SNOW_FLUTTER_RATE * (0.8 + 0.9 * pick);
    float angle = rate * t + TAU * phase;
    float r = snowRadius(size) * (clump ? 1.75 : 0.89) * (0.9 + 0.1 * sin(2.0 * angle + TAU * size));
    float re = max(min(clump ? 0.060 : 0.017, r + snowBlur(dist) * (clump ? 1.0 : 0.24)), fw);
    float cell = SNOW_TILE / divisions;
    // 露光跡の中央を区画の中に置く。揺れは縁に近い粒ほど小さくして隣の区画で切らない
    uint shift = pcgHash(h);
    vec2 scatter = vec2(precipHashByte(shift, 0u), precipHashByte(shift, 8u)) * 2.0 - 1.0;
    float reach = clump ? 0.020 : 0.013;
    float room = max(0.5 * cell - re - reach, 0.0);
    vec2 delta = axes * ((fract(subcell) - 0.5) * cell - room * scatter);
    if (abs(delta.y) > re + reach) return 0.0;
    float amplitude = clump ? 0.043 : SNOW_FLUTTER;
    amplitude = min(amplitude, room * (1.0 - max(abs(scatter.x), abs(scatter.y))));
    delta.x -= amplitude * sin(angle);
    float vx = windScale * dot(precipitationWind(), PRECIP_WIND_DIR) + amplitude * rate * cos(angle);
    // 極端な横風でも隣の通り道に尾を残さない
    vec2 velocity = vec2(-vx, speed);
    #if RAIN_PARTICLES_MODE == 1
    // 奥行き方向の風も板へ投影し、水平層の三次元の尾と消失点を合わせる
    vec2 normal = vec2(col.across.y, -col.across.x);
    vec3 ray = playerPos - gbufferModelViewInverse[3].xyz;
    float slope = dot(precipitationWind(), normal) * speed / (RAIN_FALL_SPEED * max(dot(ray.xz, normal), 0.05));
    velocity += vec2(dot(ray.xz, col.across), ray.y) * slope;
    #endif
    vec2 trail = velocity * min(snowExposure(), 2.0 * reach / length(velocity));
    // 頭 (今の位置) は区画の下寄り、跡は w の大きい側へ伸びる
    vec2 headDelta = delta + 0.5 * trail;
    // 風で傾けた格子の中で距離だけを板の座標へ戻し、丸い粒を斜めに引き伸ばさない
    float back = saturate(dot(headDelta, trail) / max(dot(trail, trail), EPS * EPS));
    vec2 d = headDelta - back * trail;
    center = playerPos - vec3(col.across.x * headDelta.x, headDelta.y, col.across.y * headDelta.x);
    // 折り返した粒が板の反対側に突然現れないよう、粒の中心で両端をぼかす
    float edge = 1.0 - smoothstep(clump ? 0.34 : 0.41, 0.49, abs(col.lateral - headDelta.x));
    #if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
    edge = precipEdge(col.lateral - headDelta.x);
    #endif
    float weight = r / re;
    return edge * weight * (1.0 - smoothstep(0.08, 1.0, dot(d, d) / sqr(re))) * (1.0 - SNOW_TAIL_FADE * back);
}
#endif

#endif
