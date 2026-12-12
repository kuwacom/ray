/*
 * 水たまりの雨の波紋 (PUDDLE_RIPPLE_MODE 1、gbuffers_solid.fsh)
 * 旧 (rainRipples、水面と共有) は 0.7 ブロックのセルに 2 つの輪が毎周期同じ所に落ち、前線は 0.21 ブロックで止まって 0.6 秒で消えた
 *
 * 着水 1 つの輪は、中心から広がる静かな円の外側に並ぶ帯 (Le Mehaute 1988)。静かな円は最小の群速度 0.18 m/s で広がり、
 * 外の縁は短い波が 0.25-0.3 m/s で進む (0.25 秒で半径 6-7 cm、0.5 秒で 12-15 cm)。帯の中の波は主に波長 3-5 cm
 * (Craeye ほか 1999 の実測 3.1 cm、Bliven ほか 1998 の自然の雨で 1 点の揺れが毎秒約 5 回)。水深 2 cm の分散で、
 * 波長 3.1 / 5 cm の山は 0.25 / 0.29 m/s で進み、静かな円より速く帯を外へ抜ける (1 点の揺れは毎秒 8 / 6 回)
 * 汚れた水面の減衰と帯の広がりを組み合わせ、着水後 0.5-1 秒で波紋が見えなくなるようにした
 * 前の版の 8 cm の輪は、山が帯に貼り付いて毎秒 3 回しか揺れず、ゆっくり揺れる大きな波に見えた
 * 描く輪は径 2 mm 以上の粒に当たる (5 mm/h で 56 個/m^2/s)。既定は本降りで 48 個/m^2/s、細かい粒の輪は粗さ (puddleSlopeVar) が受け持つ
 */
#ifndef SURFACE_PUDDLE_RIPPLES_GLSL
#define SURFACE_PUDDLE_RIPPLES_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/rain_impact.glsl"
//@include "/lib/common/samplers.glsl"

#if defined HAS_SKY && defined RAIN_PUDDLES && PUDDLE_RIPPLE_MODE == 1 && PUDDLE_RIPPLE_COUNT > 0
const float DROP_RING_INNER = 0.18;               // 静かな円が広がる速さ (最小の群速度、ブロック/秒)
const float DROP_RING_OUTER = 0.27;               // 帯の外の縁が進む速さ
// 粒ごとに 2 つの端の間を一様に選ぶ (小さい粒 / 大きい粒)
const vec2 DROP_RING_WAVELENGTH = vec2(0.031, 0.05); // 帯の中の波長 (ブロック)
const vec2 DROP_RING_PHASE = vec2(0.251, 0.293);     // 山が進む速さ (位相速度、水深 2 cm)
const vec2 DROP_RING_LIFE = vec2(0.7, 1.1);          // 振幅が出始めの 1 割になるまでの秒
const float DROP_RING_BASE_RATE = 24.0;           // 着水の数 (1 ブロック^2・1 秒あたり、PUDDLE_RIPPLE_COUNT = 1)
// 着水した直後の帯の傾き (大きい粒)。実物の振幅は 0.1 mm ほど (傾き 0.02) だが、空が明るく映る実物より映り込みの明暗が小さいので、
// 輪が見えるよう大きめにする (0.15 では真上寄りの近くで輪がほとんど見えなかった)
const float DROP_RING_SLOPE = 0.35;
const float DROP_RING_SMALL_SLOPE = 0.7;          // 小さい粒の傾き (大きい粒に対する割合)
const float DROP_RING_RISE = 0.2;                 // 帯の内側の立ち上がり (帯の幅に対する割合)。内側ほど振幅が大きい

const float DROP_RING_RATE = DROP_RING_BASE_RATE * float(PUDDLE_RIPPLE_COUNT);
const vec2 DROP_RING_LENGTH = DROP_RING_WAVELENGTH * PUDDLE_RIPPLE_WAVELENGTH;
const vec2 DROP_RING_DURATION = DROP_RING_LIFE * PUDDLE_RIPPLE_REACH / PUDDLE_RIPPLE_SPEED;
// 減衰が標準のとき振幅は 10^-(経過 / 寿命) で、寿命で 1 割から 0 へ落とす
const float DROP_RING_FLOOR = pow(0.1, PUDDLE_RIPPLE_DAMPING);
// 広がって薄くなった輪を早めに消すと、粒を増やしても既定で 4x4 セルに 1 列ずつのままで済む
const float DROP_RING_AGE_CUT = 0.67;
const float DROP_RING_END_FADE = 0.13;
const float DROP_RING_MAX_AGE = DROP_RING_DURATION.y * DROP_RING_AGE_CUT;
/*
 * セルは輪の届く範囲 (外の縁 + 1 波長) の 1/1.5 にし、画素がセルのどちら半分に居るかで隣の 4x4 のセルを選ぶと届く輪を全部拾える
 * (届く範囲を 1 セルにして 3x3 x 4 列を見るより候補が 36 -> 16 に減る。同じ着水の数)
 */
const int DROP_RING_SIDE = 4;
const float DROP_RING_REACH_CELLS = 1.5;
const float DROP_RING_CELL = (DROP_RING_OUTER * PUDDLE_RIPPLE_SPEED * DROP_RING_MAX_AGE + DROP_RING_LENGTH.y) / DROP_RING_REACH_CELLS;
// 1 セルの着水の列の数。1 列は周期ごとに 1 滴落とすので、周期を寿命以上にとって列の数を整数に切り上げ、着水の数を設定どおりにする
const int DROP_RING_STREAMS = max(1, int(ceil(DROP_RING_RATE * DROP_RING_MAX_AGE * DROP_RING_CELL * DROP_RING_CELL)));
// 時計の折り返しをまたぐ輪は同じ着水の種と経過秒を使う
const float DROP_RING_CYCLES = floor(RAIN_CLOCK_SECONDS * DROP_RING_RATE * DROP_RING_CELL * DROP_RING_CELL / float(DROP_RING_STREAMS));
const float DROP_RING_PERIOD = RAIN_CLOCK_SECONDS / DROP_RING_CYCLES;
const float DROP_RING_GOLDEN = 0.6180340;
const float DROP_RING_SIZE_HASH = 61.0;           // 間引きの乱数から粒の大きさを取る倍率 (間引きと相関しないように細かく折り返す)
// 帯の波長が画面でこの画素数 (2 -> 4) より細かいと消す。細かい輪は折り返して砂目になり、輪の計算も省ける
const vec2 DROP_RING_RESOLVE_PX = vec2(2.0, 4.0);

/*
 * 波紋の高さの勾配 (ブロック座標)。footprint: 画素の大きさ (ブロック)
 * 雨が弱まると、着水ごとの乱数で落ちる粒を間引く (輪の強さは変えない)
 */
vec2 puddleRainGradient(vec2 xz, vec3 worldPos, float footprint, float depth) {
    const float DEEP_WATER = 0.012;
    const mat2 PUDDLE_FINE_ROT = mat2(0.8, 0.6, -0.6, 0.8);
    const float FINE_SCALE = 0.045;
    const float FINE_SLOPE = 0.11;
    float rain = max(rainImpactMean, rainStrength);
    if (PUDDLE_RIPPLES == 0.0 || rain <= 0.001 || footprint >= 0.12) return vec2(0.0);
    // 浅い縁では底の抵抗で波が遅れ、広がる前に消える。2 mm の所は約 0.13 m/s
    float deep = smoothstep(0.0, DEEP_WATER, depth);
    float speed = PUDDLE_RIPPLE_SPEED * mix(0.43, 1.0, deep);
    float life = mix(0.45, 1.0, deep);
    // 輪の間を埋める細かな揺れ。画素より小さな輪が消える距離でも、鏡像の方向を分散させる
    // 逆向きに流す 2 枚は 1 時間で整数周にして、時計が戻るときの飛びを防ぐ
    vec2 drift = frameTimeCounter * (vec2(81.0, 55.0) / RAIN_CLOCK_SECONDS);
    vec2 uv = xz / (FINE_SCALE * float(noiseTextureResolution));
    vec2 fine = textureLod(noisetex, uv + drift, 0.0).rg + textureLod(noisetex, PUDDLE_FINE_ROT * uv - drift.yx, 0.0).gb - 1.0;
    fine *= FINE_SLOPE * sqrt(rain * float(PUDDLE_RIPPLE_COUNT) * 0.5) * (1.0 - smoothstep(0.025, 0.12, footprint));
    fine *= mix(0.3, 1.0, deep) * PUDDLE_RIPPLES;
    if (DROP_RING_LENGTH.y < DROP_RING_RESOLVE_PX.x * footprint) return fine;
    float t = frameTimeCounter / DROP_RING_PERIOD;
    vec2 p = xz / DROP_RING_CELL;
    ivec2 base = ivec2(floor(p));
    vec2 local = fract(p);
    // 届く範囲は ±1.5 セルなので、セルの左半分なら -2..1、右半分なら -1..2
    ivec2 first = ivec2(step(0.5, local)) - 2;
    vec2 g = vec2(0.0);
    /*
     * 1 重のループにし、輪の計算も中に書く。二重ループだと NVIDIA がセルごとに着水の処理を展開し、地形のリンクが重くなる
     * 帯が届く候補を先に配列へ拾って後で回すと、添字が実行時に決まる配列がローカルメモリに置かれ、雨の地面で重くなった
     */
    for (int candidate = 0; candidate < DROP_RING_SIDE * DROP_RING_SIDE * DROP_RING_STREAMS; candidate++) {
        int tile = candidate / DROP_RING_STREAMS;
        int stream = candidate % DROP_RING_STREAMS;
        ivec2 offset = ivec2(tile % DROP_RING_SIDE, tile / DROP_RING_SIDE) + first;
        uvec2 key = uvec2(base + offset);
        // 列ごとに落ちる時刻をずらし、同じセルの着水を時間に均等に散らす
        uint phaseBits = (key.x * 0x9e3779b1u) ^ (key.y * 0x85ebca77u);
        float cellPhase = float(phaseBits >> 8) * (1.0 / 16777216.0);
        float ts = t + fract(cellPhase + float(stream) * DROP_RING_GOLDEN);
        float age = fract(ts) * DROP_RING_PERIOD;
        if (age >= DROP_RING_MAX_AGE * life) continue;
        vec3 drop = hash3(uvec3(key.x, key.y ^ (uint(stream) << 20), uint(floor(ts)) % uint(DROP_RING_CYCLES)));
        float size = fract(drop.z * DROP_RING_SIZE_HASH);
        float spent = (age / life) / mix(DROP_RING_DURATION.x, DROP_RING_DURATION.y, size);
        float wavelength = mix(DROP_RING_LENGTH.x, DROP_RING_LENGTH.y, size);
        float inner = DROP_RING_INNER * speed * age;
        float outer = DROP_RING_OUTER * speed * age + wavelength;
        vec2 delta = (local - vec2(offset) - drop.xy) * DROP_RING_CELL;
        float r2 = dot(delta, delta);
        // 帯の内外は距離の二乗で弾き、振幅と勾配は帯が届く画素だけ求める
        if (spent >= 1.0 || r2 >= outer * outer || r2 <= inner * inner) continue;
        float r = sqrt(r2);
        float u = (r - inner) / (outer - inner);
        float window = smoothstep(0.0, DROP_RING_RISE, u) * sqr(1.0 - u);
        float crest = (r - mix(DROP_RING_PHASE.x, DROP_RING_PHASE.y, size) * speed * age) / wavelength;
        float envelope = (pow(DROP_RING_FLOOR, spent) - DROP_RING_FLOOR) / (1.0 - DROP_RING_FLOOR);
        envelope *= 1.0 - smoothstep((DROP_RING_AGE_CUT - DROP_RING_END_FADE) * DROP_RING_DURATION.y, DROP_RING_MAX_AGE, age / life);
        float resolve = smoothstep(DROP_RING_RESOLVE_PX.x, DROP_RING_RESOLVE_PX.y, wavelength / max(footprint, 1e-5));
        float slope = mix(DROP_RING_SMALL_SLOPE, 1.0, size) * resolve * rainImpactWeight(worldPos, delta, age, drop.z);
        g += (cos(crest * TAU) * envelope * window * slope / max(r, 1e-4)) * delta;
    }
    return fine + g * (DROP_RING_SLOPE * PUDDLE_RIPPLES * life);
}
#endif

#endif
