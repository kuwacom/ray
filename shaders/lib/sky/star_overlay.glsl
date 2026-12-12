/*
 * 夜空の重ね表示 (STAR_OVERLAY_*、実在の星の案内。sky モジュール)
 * 星座線・明るい星と惑星の印・方角と天の極と赤道と黄道・深天体の枠を、表示値 (sRGB) に淡く重ねる。文字は使わない
 * 太さと大きさは画面の画素で決めるので、拡大 (スパイグラス) でも細いまま。位置は夜空と同じ starFrame と FrameData の惑星から毎画素に求める
 * 空の画素 (深度 1) にだけ描くので、地形・物・手の後ろでは隠れる。月と雲は透かす (雲や月の向こうの星の場所を示す案内なので)
 * 天体の線と印は地平線の下に描かない
 */
#ifndef SKY_STAR_OVERLAY_GLSL
#define SKY_STAR_OVERLAY_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/sky/planets.glsl"
//@include "/lib/sky/star_frame.glsl"
//@include "/lib/sky/star_overlay_data.glsl"

// 線の幅と、星座線の端を星から離す長さ (画素)。線が星の点像に重ならない
const float STAR_OVERLAY_LINE_WIDTH = 1.2;
const float STAR_OVERLAY_LINE_GAP = 3.5;
// 印の大きさ (画素): 明るい星の輪の半径、惑星の菱形の中心から角まで、天の極の輪の半径と十字の腕、深天体の枠の半分の最小、枠の角の長さの割合
const float STAR_OVERLAY_RING_RADIUS = 6.5;
const float STAR_OVERLAY_PLANET_RADIUS = 8.0;
// 惑星を探す黄道の帯の半幅 (sin 10 度)。拡大した土星の環の外の菱形もこの中に入る
const float STAR_OVERLAY_PLANET_BAND_SIN = 0.1736482;
const float STAR_OVERLAY_POLE_RADIUS = 6.0;
const float STAR_OVERLAY_POLE_ARM = 3.5;
const float STAR_OVERLAY_DEEP_SKY_MIN = 7.0;
const float STAR_OVERLAY_DEEP_SKY_CORNER = 0.35;
// 地平線の印 (画素): 北の三角の高さと幅の比、東・南・西の縦の線の長さ (間の 4 方位は半分)、高度の点の半径
const float STAR_OVERLAY_NORTH_HEIGHT = 11.0;
const float STAR_OVERLAY_NORTH_SLOPE = 0.5;
const float STAR_OVERLAY_TICK_LENGTH = 9.0;
const float STAR_OVERLAY_DOT_RADIUS = 1.5;
// 天頂の点を選ぶ高度 (75 度) の sin
const float STAR_OVERLAY_ZENITH_DOT_SIN = 0.9659258;
// 天の赤道と黄道の破線 (画素): 線の長さ、周期
const vec2 STAR_OVERLAY_DASH = vec2(6.0, 10.0);
// 黄道の北極 (J2000 の平均黄道傾斜 23.4393 度)
const vec3 STAR_OVERLAY_ECLIPTIC_POLE = vec3(0.0, -0.3977772, 0.9174821);
// 太陽の高さ (sin) で昼は消す。夜空の星の出方と同じくらいの範囲 (この間で薄くなる)
const vec2 STAR_OVERLAY_NIGHT_SUN_Y = vec2(-0.12, 0.05);

// 色 (表示値) と不透明度。星の光を隠さないよう淡くする
const vec4 STAR_OVERLAY_LINE_COLOR = vec4(0.55, 0.70, 1.00, 0.45);
const vec4 STAR_OVERLAY_RING_COLOR = vec4(0.85, 0.90, 1.00, 0.50);
const vec4 STAR_OVERLAY_DEEP_SKY_COLOR = vec4(0.60, 1.00, 0.70, 0.50);
const vec4 STAR_OVERLAY_EQUATOR_COLOR = vec4(0.45, 0.75, 1.00, 0.35);
const vec4 STAR_OVERLAY_ECLIPTIC_COLOR = vec4(1.00, 0.80, 0.45, 0.35);
const vec4 STAR_OVERLAY_NORTH_COLOR = vec4(1.00, 0.35, 0.30, 0.75);
const vec4 STAR_OVERLAY_SOUTH_POLE_COLOR = vec4(0.45, 0.85, 1.00, 0.60);
const vec4 STAR_OVERLAY_TICK_COLOR = vec4(0.90, 0.90, 0.90, 0.60);
const float STAR_OVERLAY_PLANET_ALPHA = 0.65;

// 天球のセルごとに線と印を並べた表 (tools/gen_star_overlay.py)。全部を画素ごとに順に調べると重いので、画素の向きのセルだけを読む
uniform sampler2D starOverlayTex;

vec4 starOverlayFetch(int i) { return texelFetch(starOverlayTex, ivec2(i % STAR_OVERLAY_TEX_WIDTH, i / STAR_OVERLAY_TEX_WIDTH), 0); }

// 惑星の印の色 (FrameData の並び)。const 配列を添字で引くと局所メモリに置かれたので比較で選ぶ
vec3 starOverlayPlanetColor(int i) {
    return i == 0 ? vec3(0.75, 0.75, 0.75)    // 水星
         : i == 1 ? vec3(1.00, 0.95, 0.70)    // 金星
         : i == 2 ? vec3(1.00, 0.45, 0.35)    // 火星
         : i == 3 ? vec3(1.00, 0.78, 0.55)    // 木星
         : i == 4 ? vec3(0.95, 0.85, 0.45)    // 土星
         : i == 5 ? vec3(0.55, 0.95, 0.95)    // 天王星
         : vec3(0.45, 0.60, 1.00);            // 海王星
}

// 画素の幾何。ndc と pixel は元画像 (再投影の前) の座標、ray は view 空間の視線 (単位)
struct StarOverlayPixel {
    vec2 ndc;
    vec2 pixel;
    vec3 ray;
    float angle; // 画面の中心の 1 画素の角 (rad)。外側の画素ほど角が小さいので、角で候補を絞る時の上限になる
};

// 前に重ねる (rgb は不透明度を掛けた値)
void starOverlayBlend(inout vec4 acc, vec4 color, float cover) {
    float a = color.a * cover;
    acc.rgb = acc.rgb * (1.0 - a) + color.rgb * a;
    acc.a += a * (1.0 - acc.a);
}

// 中心線から d 画素の所の、幅 width の線の覆い
float starOverlayStroke(float d, float width) { return saturate(0.5 * width + 0.5 - abs(d)); }

// view 空間の向きの画素の位置。カメラの後ろは画面のずっと外
vec2 starOverlayScreen(vec3 v) {
    if (v.z >= 0.0) return vec2(-1e9);
    return (projectAndDivide(gbufferProjection, v).xy * 0.5 + 0.5) * viewSize();
}

/*
 * view 空間の法線 n の大円までの画素の距離。直線投影では大円は画面の直線で、
 * 視線 ((x + P20) / P00, (y + P21) / P11, -1) と n の内積は画面の x, y の一次式になる
 */
float starOverlayCircleDistance(vec3 n, StarOverlayPixel px) {
    vec2 a = n.xy / vec2(gbufferProjection[0][0], gbufferProjection[1][1]);
    float f = dot(a, px.ndc + vec2(gbufferProjection[2][0], gbufferProjection[2][1])) - n.z;
    return abs(f) / length(a * 2.0 / viewSize());
}

// 立方体の面のセル (tools/gen_star_overlay.py の cell_of と同じ式)
int starOverlayCell(vec3 q) {
    vec3 a = abs(q);
    int face;
    vec2 uv;
    if (a.x >= a.y && a.x >= a.z) {
        face = q.x > 0.0 ? 0 : 1;
        uv = q.yz / a.x;
    } else if (a.y >= a.z) {
        face = q.y > 0.0 ? 2 : 3;
        uv = q.xz / a.y;
    } else {
        face = q.z > 0.0 ? 4 : 5;
        uv = q.xy / a.z;
    }
    ivec2 c = clamp(ivec2((uv * 0.5 + 0.5) * float(STAR_OVERLAY_FACE_CELLS)), ivec2(0), ivec2(STAR_OVERLAY_FACE_CELLS - 1));
    return (face * STAR_OVERLAY_FACE_CELLS + c.y) * STAR_OVERLAY_FACE_CELLS + c.x;
}

#if defined STAR_OVERLAY_LINES || defined STAR_OVERLAY_MARKS || defined STAR_OVERLAY_DEEP_SKY
/*
 * 画素の向きのセルに入っている星座線・明るい星の輪・深天体の枠。生成側が線と印をその大きさと余白の範囲のセルすべてに入れてある
 * 深天体の枠は長径の正方形 (画面の中心の画素の角で換算) の四隅
 */
void starOverlayCatalog(inout vec4 acc, StarOverlayPixel px, vec3 q, mat3 eqToView) {
    vec4 head = starOverlayFetch(starOverlayCell(q));
#if defined STAR_OVERLAY_LINES
    float reach = (STAR_OVERLAY_LINE_WIDTH + 1.0) * px.angle;
    for (int s = 0; s < int(head.y); s++) {
        int at = int(head.x) + 2 * s;
        vec3 a = starOverlayFetch(at).xyz;
        vec3 b = starOverlayFetch(at + 1).xyz;
        vec3 n = cross(a, b);
        // 大円から離れている所と、2 つの星の間の短い弧の外を飛ばす
        if (abs(dot(q, n)) > reach * length(n) || dot(cross(a, q), n) < 0.0 || dot(cross(q, b), n) < 0.0) continue;
        float d = starOverlayCircleDistance(eqToView * n, px);
        float gap = min(distance(px.pixel, starOverlayScreen(eqToView * a)), distance(px.pixel, starOverlayScreen(eqToView * b)));
        starOverlayBlend(acc, STAR_OVERLAY_LINE_COLOR, starOverlayStroke(d, STAR_OVERLAY_LINE_WIDTH) * saturate(gap - STAR_OVERLAY_LINE_GAP));
    }
#endif
#if defined STAR_OVERLAY_MARKS || defined STAR_OVERLAY_DEEP_SKY
    for (int i = 0; i < int(head.w); i++) {
        vec4 mark = starOverlayFetch(int(head.z) + i);
        vec3 dc = q - mark.xyz;
        if (mark.w == 0.0) {
    #if defined STAR_OVERLAY_MARKS
            if (dot(dc, dc) > sqr((STAR_OVERLAY_RING_RADIUS + 2.0) * px.angle)) continue;
            float r = distance(px.pixel, starOverlayScreen(eqToView * mark.xyz));
            starOverlayBlend(acc, STAR_OVERLAY_RING_COLOR, starOverlayStroke(r - STAR_OVERLAY_RING_RADIUS, STAR_OVERLAY_LINE_WIDTH));
    #endif
        } else {
    #if defined STAR_OVERLAY_DEEP_SKY
            float halfSize = max(STAR_OVERLAY_DEEP_SKY_MIN, mark.w / px.angle + 3.0);
            if (dot(dc, dc) > sqr((halfSize * sqrt(2.0) + 2.0) * px.angle)) continue;
            vec2 a = abs(px.pixel - starOverlayScreen(eqToView * mark.xyz));
            float corner = saturate(min(a.x, a.y) - halfSize * (1.0 - STAR_OVERLAY_DEEP_SKY_CORNER) + 0.5);
            starOverlayBlend(acc, STAR_OVERLAY_DEEP_SKY_COLOR, starOverlayStroke(max(a.x, a.y) - halfSize, STAR_OVERLAY_LINE_WIDTH) * corner);
    #endif
        }
    }
#endif
}
#endif

#if defined STAR_OVERLAY_GRID
// 天の赤道と黄道の破線、天の北極と南極の輪と十字
void starOverlayCelestialGrid(inout vec4 acc, StarOverlayPixel px, vec3 q, mat3 eqToView) {
    float reach = (STAR_OVERLAY_LINE_WIDTH + 1.0) * px.angle;
    for (int i = 0; i < 2; i++) {
        vec3 n = i == 0 ? vec3(0.0, 0.0, 1.0) : STAR_OVERLAY_ECLIPTIC_POLE;
        if (abs(dot(q, n)) > reach) continue;
        // 円に沿った長さ (画面の中心の画素) で破線にする。基底は春分点と、円の上で 90 度先の向き
        vec3 e2 = cross(n, vec3(1.0, 0.0, 0.0));
        float along = atan(dot(q, e2), q.x) / px.angle;
        float dash = step(fract(along / STAR_OVERLAY_DASH.y), STAR_OVERLAY_DASH.x / STAR_OVERLAY_DASH.y);
        float d = starOverlayCircleDistance(eqToView * n, px);
        starOverlayBlend(acc, i == 0 ? STAR_OVERLAY_EQUATOR_COLOR : STAR_OVERLAY_ECLIPTIC_COLOR, starOverlayStroke(d, STAR_OVERLAY_LINE_WIDTH) * dash);
    }
    for (int i = 0; i < 2; i++) {
        float z = i == 0 ? 1.0 : -1.0;
        // 1 - q.z は拡大すると fp32 で潰れるので、弦の長さは xy から求める
        if (dot(q.xy, q.xy) + sqr(q.z - z) > sqr((STAR_OVERLAY_POLE_RADIUS + 2.0) * px.angle)) continue;
        vec2 d = px.pixel - starOverlayScreen(eqToView * vec3(0.0, 0.0, z));
        vec2 a = abs(d);
        float plus = max(starOverlayStroke(a.x, STAR_OVERLAY_LINE_WIDTH) * step(a.y, STAR_OVERLAY_POLE_ARM),
                         starOverlayStroke(a.y, STAR_OVERLAY_LINE_WIDTH) * step(a.x, STAR_OVERLAY_POLE_ARM));
        float ring = starOverlayStroke(length(d) - STAR_OVERLAY_POLE_RADIUS, STAR_OVERLAY_LINE_WIDTH);
        starOverlayBlend(acc, i == 0 ? STAR_OVERLAY_NORTH_COLOR : STAR_OVERLAY_SOUTH_POLE_COLOR, max(plus, ring));
    }
}

/*
 * 地平線の方角の印 (player 空間、北 = -z、東 = +x)。北は赤い三角、東・南・西は縦の線、間の 4 方位は短い線。
 * 高度の点は東西南北の 30 度・60 度と天頂。形は画面での地平線の向き (その点の真上の向き) に合わせる
 * 画素の方位と高度に最も近い印だけを調べる
 */
void starOverlayHorizon(inout vec4 acc, StarOverlayPixel px, vec3 player) {
    float azimuth = atan(player.x, -player.z);
    float reach = (STAR_OVERLAY_NORTH_HEIGHT + 2.0) * px.angle;
    if (abs(player.y) < reach) {
        int k = int(round(azimuth / (PI / 4.0))) & 7;
        float markAzimuth = float(k) * (PI / 4.0);
        vec3 base = vec3(sin(markAzimuth), 0.0, -cos(markAzimuth));
        vec3 dc = player - base;
        if (dot(dc, dc) < sqr(reach)) {
            vec2 origin = starOverlayScreen(playerToViewDir(base));
            vec2 up = normalize(starOverlayScreen(playerToViewDir(normalize(base + vec3(0.0, 4.0 * px.angle, 0.0)))) - origin);
            vec2 d = px.pixel - origin;
            vec2 local = vec2(abs(dot(d, vec2(up.y, -up.x))), dot(d, up));
            if (k == 0) {
                // 底辺が地平線の上向きの三角 (縁は斜辺と底辺の距離のうち遠い方)
                float side = (local.x - (STAR_OVERLAY_NORTH_HEIGHT - local.y) * STAR_OVERLAY_NORTH_SLOPE) * inversesqrt(1.0 + sqr(STAR_OVERLAY_NORTH_SLOPE));
                starOverlayBlend(acc, STAR_OVERLAY_NORTH_COLOR, saturate(0.5 - max(side, -local.y)));
            } else {
                float tick = STAR_OVERLAY_TICK_LENGTH * ((k & 1) == 0 ? 1.0 : 0.5);
                float t = distance(local, vec2(0.0, clamp(local.y, 0.0, tick)));
                starOverlayBlend(acc, STAR_OVERLAY_TICK_COLOR, starOverlayStroke(t, STAR_OVERLAY_LINE_WIDTH));
            }
        }
    }
    float dotAzimuth = round(azimuth / (PI / 2.0)) * (PI / 2.0);
    // 高度の点の間 (45 度と 75 度) で、近い方の点を選ぶ
    float altitude = player.y > STAR_OVERLAY_ZENITH_DOT_SIN ? PI / 2.0 : (player.y > sqrt(0.5) ? PI / 3.0 : PI / 6.0);
    vec3 point = vec3(sin(dotAzimuth) * cos(altitude), sin(altitude), -cos(dotAzimuth) * cos(altitude));
    vec3 dc = player - point;
    if (dot(dc, dc) < sqr((STAR_OVERLAY_DOT_RADIUS + 1.0) * px.angle)) {
        float d = distance(px.pixel, starOverlayScreen(playerToViewDir(point)));
        starOverlayBlend(acc, STAR_OVERLAY_TICK_COLOR, saturate(STAR_OVERLAY_DOT_RADIUS + 0.5 - d));
    }
}
#endif

#if defined STAR_OVERLAY_MARKS
// 惑星の菱形 (色で惑星を分ける)。拡大で円盤が大きくなった惑星は、菱形も円盤と環の外へ広げる
void starOverlayPlanets(inout vec4 acc, StarOverlayPixel px, vec3 q, mat3 eqToView) {
    // 惑星は黄道から離れない (水星・金星でも黄緯 9 度ほどまで)。帯の外の画素は調べない
    if (abs(dot(q, STAR_OVERLAY_ECLIPTIC_POLE)) > STAR_OVERLAY_PLANET_BAND_SIN + (STAR_OVERLAY_PLANET_RADIUS + 2.0) * px.angle) return;
    for (int i = 0; i < PLANET_COUNT; i++) {
        vec4 body = frameData.planetDir[i];
        // 辺と中心の距離は頂点までの距離の 1 / √2
        float radius = STAR_OVERLAY_PLANET_RADIUS + sqrt(2.0) * body.w * (i == PLANET_SATURN ? SATURN_RING_OUTER : 1.0) / px.angle;
        vec3 dc = q - body.xyz;
        if (dot(dc, dc) > sqr((radius + 2.0) * px.angle)) continue;
        vec2 a = abs(px.pixel - starOverlayScreen(eqToView * body.xyz));
        float edge = (a.x + a.y - radius) * inversesqrt(2.0);
        starOverlayBlend(acc, vec4(starOverlayPlanetColor(i), STAR_OVERLAY_PLANET_ALPHA), starOverlayStroke(edge, STAR_OVERLAY_LINE_WIDTH));
    }
}
#endif

/*
 * 表示値 color に重ね表示を足す。uv は元画像 (歪曲・魚眼の再投影の前) の位置、depth はその位置の深度
 */
vec3 applyStarOverlay(vec3 color, vec2 uv, float depth) {
    float night = 1.0 - smoothstep(STAR_OVERLAY_NIGHT_SUN_Y.x, STAR_OVERLAY_NIGHT_SUN_Y.y, getSunDir().y);
    if (depth < 1.0 || night <= 0.0) return color;
    StarOverlayPixel px;
    px.ndc = uv * 2.0 - 1.0;
    px.pixel = uv * viewSize();
    px.ray = normalize(vec3((px.ndc + vec2(gbufferProjection[2][0], gbufferProjection[2][1])) / vec2(gbufferProjection[0][0], gbufferProjection[1][1]), -1.0));
    px.angle = 2.0 / (viewHeight * gbufferProjection[1][1]);
    vec3 player = mat3(gbufferModelViewInverse) * px.ray;

    vec4 acc = vec4(0.0);
    // 天体の線と印は地平線で切る
    float above = saturate(player.y / px.angle + 0.5);
    if (above > 0.0) {
        StarFrame f = starFrame();
        mat3 eqToView = mat3(gbufferModelView) * mat3(f.x, f.y, f.z);
        vec3 q = px.ray * eqToView;
    #if defined STAR_OVERLAY_GRID
        starOverlayCelestialGrid(acc, px, q, eqToView);
    #endif
    #if defined STAR_OVERLAY_LINES || defined STAR_OVERLAY_MARKS || defined STAR_OVERLAY_DEEP_SKY
        starOverlayCatalog(acc, px, q, eqToView);
    #endif
    #if defined STAR_OVERLAY_MARKS
        starOverlayPlanets(acc, px, q, eqToView);
    #endif
        acc *= above;
    }
#if defined STAR_OVERLAY_GRID
    starOverlayHorizon(acc, px, player);
#endif
    return color * (1.0 - acc.a * night) + acc.rgb * night;
}

#endif
