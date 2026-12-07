/*
 * 水たまりの雨の波紋 (PUDDLE_RIPPLE_MODE 1、gbuffers_solid.fsh)
 * 旧 (rainRipples、水面と共有) は 0.7 ブロックのセルに 2 つの輪が毎周期同じ所に落ち、前線は 0.21 ブロックで止まって 0.6 秒で消えた
 * ここでは着水ごとに位置を引き直し、量・速さ・届く距離・輪の間隔・弱まり方を設定で変える。輪はセルの大きさまで広がり、隣の 3x3 セルから拾う
 * 速さの基準は旧の前線 0.23 ブロック/秒 (水深 5 mm の 8 cm の波の群速度 0.22 m/s に近い)。現実の輪は数秒・数十 cm 残る (清浄な水の 4-8 cm 波の減衰は 1/e で 3 m 以上)
 */
#ifndef SURFACE_PUDDLE_RIPPLES_GLSL
#define SURFACE_PUDDLE_RIPPLES_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"

#if PUDDLE_RIPPLE_MODE == 1 && PUDDLE_RIPPLE_COUNT > 0
const float DROP_RING_BASE_SPEED = 0.231;       // 旧の前線の速さ (ブロック/秒)
const float DROP_RING_BASE_WAVELENGTH = 0.08;   // 旧の輪の間隔 (ブロック)
const float DROP_RING_BASE_R10 = 0.144;         // 旧の前線が出始めの 1 割に弱まる半径 (ブロック)
const float DROP_RING_BASE_RATE = 4.49;         // 旧の着水の数 (1 ブロック^2・1 秒あたり)
const float DROP_RING_SLOPE = 0.94;             // 着水した直後の前線の傾き (旧と同じ)
const float DROP_RING_TRAIL = 1.5;              // 前線の後ろに続く輪の長さ (波長の倍数)。前は 1 波長

const float DROP_RING_SPEED = DROP_RING_BASE_SPEED * PUDDLE_RIPPLE_SPEED;
const float DROP_RING_WAVELENGTH = DROP_RING_BASE_WAVELENGTH * PUDDLE_RIPPLE_WAVELENGTH;
const float DROP_RING_POWER = 2.0 * PUDDLE_RIPPLE_DAMPING;
// 減衰が標準のとき、(1 - t / 寿命)^2 の前線が 1 割に弱まる半径を r10 にそろえる
// 減衰を変えても消える半径は固定し、波の届く範囲と探索負荷まで増えないようにする
const float DROP_RING_END = DROP_RING_BASE_R10 * PUDDLE_RIPPLE_REACH / (1.0 - sqrt(0.1));
const float DROP_RING_LIFE = DROP_RING_END / DROP_RING_SPEED;
// セルは輪の届く範囲 (消える半径 + 前の 1 波長) にし、隣の 3x3 セルで届く輪を全部拾う
const float DROP_RING_CELL = DROP_RING_END + DROP_RING_WAVELENGTH;
// 1 セルの着水の列の数。1 列は寿命ごとに 1 滴落とすので、列の数がセルの中で同時に広がる輪の数
const int DROP_RING_STREAMS = max(1, int(DROP_RING_BASE_RATE * float(PUDDLE_RIPPLE_COUNT) * DROP_RING_LIFE * DROP_RING_CELL * DROP_RING_CELL + 0.5));
const float DROP_RING_GOLDEN = 0.6180340;
// 輪の間隔が画面でこの画素数 (2 -> 4) より細かいと消す。細かい輪は折り返して砂目になり、輪の計算も省ける
const vec2 DROP_RING_RESOLVE_PX = vec2(2.0, 4.0);

/*
 * 波紋の高さの勾配 (ブロック座標)。footprint: 画素の大きさ (ブロック)
 * 雨が弱まると、着水ごとの乱数で落ちる粒を間引く (輪の強さは変えない)
 */
vec2 puddleRainGradient(vec2 xz, float footprint) {
    float resolve = smoothstep(DROP_RING_RESOLVE_PX.x, DROP_RING_RESOLVE_PX.y, DROP_RING_WAVELENGTH / max(footprint, 1e-5));
    if (resolve <= 0.0 || rainStrength <= 0.001) return vec2(0.0);
    float t = frameTimeCounter / DROP_RING_LIFE;
    vec2 p = xz / DROP_RING_CELL;
    ivec2 base = ivec2(floor(p));
    vec2 local = fract(p);
    vec2 g = vec2(0.0);
    // 二重ループだと NVIDIA がセルごとに着水の処理を展開し、地形のリンクが重くなる
    for (int candidate = 0; candidate < 9 * DROP_RING_STREAMS; candidate++) {
        int tile = candidate / DROP_RING_STREAMS;
        int stream = candidate % DROP_RING_STREAMS;
        ivec2 offset = ivec2(tile % 3, tile / 3) - 1;
        uvec2 key = uvec2(base + offset);
        // 列ごとに落ちる時刻をずらし、同じセルの着水を時間に均等に散らす
        uint phaseBits = (key.x * 0x9e3779b1u) ^ (key.y * 0x85ebca77u);
        float cellPhase = float(phaseBits >> 8) * (1.0 / 16777216.0);
        float ts = t + fract(cellPhase + float(stream) * DROP_RING_GOLDEN);
        float age = fract(ts);
        vec3 drop = hash3(uvec3(key.x, key.y ^ (uint(stream) << 20), uint(int(floor(ts)))));
        vec2 delta = (local - vec2(offset) - drop.xy) * DROP_RING_CELL;
        float r2 = dot(delta, delta);
        float front = age * DROP_RING_END;
        float outer = front + DROP_RING_WAVELENGTH;
        float inner = max(front - DROP_RING_WAVELENGTH * DROP_RING_TRAIL, 0.0);
        if (r2 >= outer * outer || r2 <= inner * inner || drop.z >= rainStrength) continue;

        // 輪の内外は距離の二乗で弾き、包絡と勾配は輪が届く画素だけ求める
        float r = sqrt(r2);
        float x = (r - front) / DROP_RING_WAVELENGTH;
        float window = 1.0 - max(x, -x / DROP_RING_TRAIL);
        float envelope = pow(1.0 - age, DROP_RING_POWER);
        g += (cos(x * TAU) * envelope * window / max(r, 1e-4)) * delta;
    }
    return g * (DROP_RING_SLOPE * PUDDLE_RIPPLES * resolve);
}
#endif

#endif
