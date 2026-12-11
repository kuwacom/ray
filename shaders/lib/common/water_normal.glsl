/*
 * 水面の法線: 水たまり・雨の波紋・流れ・側面の落ちる水・視差・コースティクス
 * lib/common/water.glsl が読む
 */
#ifndef COMMON_WATER_NORMAL_GLSL
#define COMMON_WATER_NORMAL_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/common/water_lod.glsl"

/*
 * 側面の幾何の向き (視線側)。波で揺れた法線の主軸 (x か z) で取る
 * (面内の座標を波で揺れた法線から取ると、大きなワールド座標に掛かって画素ごとの砂目になった)
 */
vec3 waterSideFaceNormal(vec3 N) {
    return abs(N.x) > abs(N.z) ? vec3(sign(N.x), 0.0, 0.0) : vec3(0.0, 0.0, sign(N.z));
}

/*
 * 水たまりの鏡面を広げる傾きの分散 (deferred30)
 * 水たまりは滑らかさ 0.99 の鏡なので、太陽・灯りの鏡面は光源の円盤の鏡像になる。風の揺れは下の小さな波 (法線) が受け持ち、
 * 粗さへ回すのは雨粒の跳ねと画素より細かい波紋だけ。止んだ後の水たまりは光源の円盤の大きさの鋭い鏡像になる
 */
const float PUDDLE_RAIN_SLOPE_VAR = 0.002;   // 本降りの雨粒の跳ねと画素より細かい波紋の傾きの分散 (PUDDLE_RIPPLES = 1)

float puddleSlopeVar() {
    return PUDDLE_RAIN_SLOPE_VAR * rainStrength * PUDDLE_RIPPLES;
}

/*
 * 水たまりのごく小さな波。吹送距離が水たまりの大きさしか無いので、水の波のテクスチャの短い 2 層だけを小さな傾きで足す
 * 傾きは反射の向きを 1 度ほど揺らすだけで、映り込みの輪郭がわずかに揺れる程度 (水面のような波模様は出さない)
 * 海の状態 (waterSeaState) は地形の全画素で呼ぶには重いので使わない
 */
const float PUDDLE_WAVE_SLOPE = 0.004;     // 層ごとの傾きの RMS
const float PUDDLE_WAVE_RAIN_GAIN = 1.5;   // 降っている間の倍率 (雨の風)
const int PUDDLE_WAVE_FIRST_LAYER = WATER_LAYERS - 2;

// footprint: 画素の大きさ (ブロック)。画素より細かい層は足さない (遠くの水たまりが砂目にならないように)
vec2 puddleWaveGradient(vec2 xz, float footprint) {
#ifdef WATER_WAVES
    float amp = PUDDLE_WAVE_SLOPE * WATER_RIPPLES * mix(1.0, PUDDLE_WAVE_RAIN_GAIN, rainStrength);
    float t = frameTimeCounter;
    vec2 g = vec2(0.0);
    for (int i = PUDDLE_WAVE_FIRST_LAYER; i < WATER_LAYERS; i++) {
        float r = waterLayerResolved(i, footprint);
        if (r <= 0.0) break;
        g += waterLayer(xz, i, amp * r, t).yz;
    }
    return g;
#else
    return vec2(0.0);
#endif
}

/*
 * 雨の波紋 (1 層)。セルの中に 1 つ、広がって消える輪を置く。戻り値は高さの勾配
 */
const float RIPPLE_CELL = 0.7;      // セルの大きさ (ブロック)
const float RIPPLE_RATE = 1.1;      // 1 秒あたりの発生回数
const float RIPPLE_FREQ = 55.0;     // 輪の細かさ
const float RIPPLE_STRENGTH = 0.012;

vec2 rippleLayer(vec2 p, float t, uint seed) {
    vec2 cell = floor(p);
    vec2 f = p - cell;
    vec3 h = hash3(uvec3(uvec2(ivec2(cell) + 32768), seed));
    vec2 c = 0.3 + 0.4 * h.xy;
    float phase = fract(t * RIPPLE_RATE + h.z);
    vec2 d = f - c;
    float r = length(d);
    // 輪の最大半径をセル端までに収めて隣のセルを見なくて済むようにする
    float x = (r - phase * 0.3) * RIPPLE_FREQ;
    float window = saturate(1.0 - abs(x) / TAU);
    float env = sqr(1.0 - phase) * window;
    return cos(x) * RIPPLE_FREQ * env * d / max(r, 1e-4);
}

// 雨の波紋の勾配 (ブロック座標)。strength は雨の強さ x 露天度
vec2 rainRipples(vec2 p, float strength) {
    if (strength <= 0.001) return vec2(0.0);
    float t = frameTimeCounter;
    vec2 g = rippleLayer(p / RIPPLE_CELL, t, 11u) + rippleLayer(p / RIPPLE_CELL + 0.5, t + 0.37, 23u);
    return g * RIPPLE_STRENGTH / RIPPLE_CELL * strength;
}

#if defined HAS_SKY && WATER_RAIN_RIPPLE_COUNT > 0
// 水たまりと同程度の本降りの着水数 (既定で 53 個/m^2/s)。風の波がある水面では近傍のセルを読まず短い輪だけ重ねる
const float WATER_DROP_CELL = 0.44;
const float WATER_DROP_RATE = 2.56;
const float WATER_DROP_FREQ = 44.0;  // 3 cm 間隔の輪は水底の模様と風の波に埋もれたので、見える輪は 6 cm 程度にする
const float WATER_DROP_REACH = 0.24;
const float WATER_DROP_MARGIN = WATER_DROP_REACH + TAU / WATER_DROP_FREQ;
const float WATER_DROP_SLOPE = 0.85; // 小さな輪でも水底の像が曲がるよう、旧の輪の最大の傾き (約 0.94) に近付ける
const int WATER_DROP_LAYERS = WATER_RAIN_RIPPLE_COUNT * 2;
const vec2 WATER_DROP_RESOLVE = vec2(2.0, 4.0);

vec2 waterRainRipples(vec2 p, float strength, float footprint) {
    const float wavelength = TAU * WATER_DROP_CELL / WATER_DROP_FREQ;
    if (strength <= 0.001 || footprint * WATER_DROP_RESOLVE.x >= wavelength) return vec2(0.0);
    float t = frameTimeCounter * WATER_DROP_RATE;
    vec2 q = p / WATER_DROP_CELL;
    vec2 g = vec2(0.0);
    for (int i = 0; i < WATER_DROP_LAYERS; i++) {
        vec2 grid = q + float(i) * vec2(0.5, 0.381966);
        uvec2 cell = uvec2(ivec2(floor(grid)));
        uint phaseBits = (cell.x * 0x9e3779b1u) ^ (cell.y * 0x85ebca77u) ^ (uint(i) * 0xc2b2ae3du);
        float localTime = t + float(phaseBits >> 8) * (1.0 / 16777216.0);
        vec3 drop = hash3(uvec3(cell.x, cell.y ^ (uint(i) << 20), uint(int(floor(localTime)))));
        if (drop.z >= strength) continue;
        float age = fract(localTime);
        vec2 center = mix(vec2(WATER_DROP_MARGIN), vec2(1.0 - WATER_DROP_MARGIN), drop.xy);
        vec2 delta = fract(grid) - center;
        float r = length(delta);
        float phase = (r - age * WATER_DROP_REACH) * WATER_DROP_FREQ;
        if (abs(phase) >= TAU) continue;
        float envelope = sqr(1.0 - age) * (1.0 - abs(phase) / TAU);
        g += cos(phase) * envelope * delta / max(r, 1e-4);
    }
    float resolve = smoothstep(WATER_DROP_RESOLVE.x, WATER_DROP_RESOLVE.y, wavelength / max(footprint, 1e-5));
    return g * (WATER_DROP_SLOPE * resolve * WATER_RIPPLES);
}
#endif

// 水面の 2D 座標系 (法線を z とする基底)。水平面はワールドの xz、側面は面内の 2 軸
mat3 waterBasis(vec3 geoNormal) {
    if (abs(geoNormal.y) > 0.5) {
        float s = sign(geoNormal.y);
        return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, s), geoNormal);
    }
    return tbnFromNormal(geoNormal);
}

/*
 * 流れの速度 (水面の 2D 座標, ブロック/秒)。faceNormal: 三角形の実際の向き (画面微分から)
 * バニラの流れる水の上面は角ごとに高さが違って傾き、法線は下流側へ倒れる。側面 (滝) は下へ流れる
 */
vec2 waterFlowVelocity(vec3 faceNormal, vec3 geoNormal) {
    if (abs(geoNormal.y) > 0.5) {
        vec2 tilt = faceNormal.xz * sign(geoNormal.y);
        float slope = length(tilt);
        if (slope < 0.02) return vec2(0.0);
        return tilt / slope * min(slope * WATER_FLOW_SPEED / max(abs(faceNormal.y), 0.2), WATER_FLOW_MAX);
    }
    mat3 basis = waterBasis(geoNormal);
    return vec2(-basis[0].y, -basis[1].y) * WATER_FALL_SPEED;
}

/*
 * 側面 (滝・流れの段差) の波。海の FFT の層をそのまま面に貼ると、海のバイオームでは 22 ブロックの長い波が
 * 1-2 ブロック幅の滝の上では一様な傾きになり、ゆっくり傾くだけの滑らかなガラス板に見えた
 * 落ちる水の乱れは流れの向きに引き伸ばされた細かい筋 (縦に長いさざ波) なので、同じ波テクスチャの短い帯だけを
 * 縦に引き伸ばして貼り、下へ流す。テクスチャの風下 (+x) を面の横に向けると波の峰が縦に並ぶ
 * 強さはバイオーム (風) によらない。滝の落ちる速さは WATER_FALL_SPEED
 */
const int WATER_FALL_LAYERS = 3;
// 層の横のタイルの大きさ (ブロック)。帯の中心の波長はタイル / WATER_BAND_CENTER (0.94, 0.33, 0.12 ブロック)
const float WATER_FALL_TILE[WATER_FALL_LAYERS] = float[](8.0, 2.8, 1.0);
// 層ごとの傾きの RMS (横方向。縦は WATER_FALL_STRETCH で割れる)
const float WATER_FALL_SLOPE[WATER_FALL_LAYERS] = float[](0.10, 0.08, 0.05);
// 層ごとの落ちる速さの倍率。同じ速さだと模様が 1 枚の絵のまま滑り落ちて見えるので、細かい乱れほど少し速くする
const float WATER_FALL_LAYER_SPEED[WATER_FALL_LAYERS] = float[](1.0, 1.25, 1.6);
const vec2 WATER_FALL_LAYER_OFFSET[WATER_FALL_LAYERS] = vec2[](vec2(0.21, 0.63), vec2(0.77, 0.18), vec2(0.45, 0.91));
const float WATER_FALL_STRETCH = 3.0;          // 縦の引き伸ばし
// 波テクスチャの時間の進み (層の周期に対する倍率)。テクスチャの波は風下 (= 面の横) へ進むので、速いと峰が横へ流れて見える
const float WATER_FALL_EVOLVE = 0.35;

// 側面の面内の座標 (x = 面の横, y = 高さ) と、その横の向き
vec3 waterFallTangent(vec3 geoNormal) { return normalize(vec3(-geoNormal.z, 0.0, geoNormal.x)); }

float waterFallLayerResolved(int i, float footprint) {
    return footprint > 0.0 ? 1.0 - smoothstep(WATER_LOD_FADE_START, WATER_LOD_FADE_END, footprint * WATER_TEX_SIZE / WATER_FALL_TILE[i]) : 1.0;
}

// 側面の波の勾配 (面内の 2D: x = 横, y = 高さ)
vec2 waterFallGradient(vec3 worldPos, vec3 geoNormal, float footprint) {
    vec2 p = vec2(dot(worldPos, waterFallTangent(geoNormal)), worldPos.y);
    float t = frameTimeCounter;
    vec2 g = vec2(0.0);
    for (int i = 0; i < WATER_FALL_LAYERS; i++) {
        float r = waterFallLayerResolved(i, footprint);
        if (r <= 0.0) break;
        float tile = WATER_FALL_TILE[i];
        // 高さに落ちた距離を足すと、同じ模様が時間とともに下へ動く
        vec2 q = vec2(p.x / tile, (p.y + WATER_FALL_SPEED * WATER_FALL_LAYER_SPEED[i] * t) / (tile * WATER_FALL_STRETCH))
            + WATER_FALL_LAYER_OFFSET[i];
        vec4 s = texture(waterWaveTex, vec3(q, t * WATER_FALL_EVOLVE / waterLayerPeriod(tile))) * 2.0 - 1.0;
        // 縦に引き伸ばした分だけ縦の傾きは緩む
        g += vec2(s.x, s.y / WATER_FALL_STRETCH) * (WATER_TEX_SLOPE_RANGE * WATER_FALL_SLOPE[i] * r);
    }
    return g;
}

// 側面の画素より細かい乱れの傾きの分散 (太陽の鏡面の粗さへ回す)
float waterFallUnresolvedSlopeVar(float footprint) {
    float v = 0.0;
    for (int i = 0; i < WATER_FALL_LAYERS; i++) {
        float r = waterFallLayerResolved(i, footprint);
        v += (1.0 - r * r) * sqr(WATER_FALL_SLOPE[i]);
    }
    return v;
}

vec3 waterFallNormal(vec3 worldPos, vec3 geoNormal, float footprint) {
    vec2 g = waterFallGradient(worldPos, geoNormal, footprint);
    return normalize(mat3(waterFallTangent(geoNormal), vec3(0.0, 1.0, 0.0), geoNormal) * vec3(-g, 1.0));
}

/*
 * 法線で描く層の和 (高さ, 勾配, 発散)。振幅は WaterLod が距離で決めた値 (画素より細かい層は 0)
 * 近景は 3 次で補間する (法線だけ。視差・コースティクスは高さの位置しか使わないので双線形のまま)
 */
vec4 waterWaveSum(WaterLod lod, vec2 p) {
    float t = frameTimeCounter;
    vec4 sum = vec4(0.0);
    for (int i = 0; i < WATER_LAYERS; i++) {
        if (lod.amp[i] > 0.0) sum += waterLayer(p, i, lod.amp[i], t, lod.footprint);
    }
    float farPhase = t / waterFarPeriod();
    for (int k = 0; k < WATER_FAR_LAYERS; k++) {
        if (lod.farAmp[k] > 0.0) {
            sum += waterLayerTiled(p, waterFarTile(k), WATER_FAR_ANGLE[k], WATER_FAR_OFFSET[k], WATER_FAR_MIRROR[k], lod.farAmp[k], farPhase, 0.0);
        }
    }
    return sum;
}

/*
 * 流れのある面: 2 つの位相で流れの向きへずらした波を交互に混ぜる (flow map の定番)。flow は速度 (ブロック/秒)
 * 無相関な 2 つを重み w, 1 - w で混ぜると分散が w^2 + (1 - w)^2 倍に落ちるので戻す
 */
vec4 waterWaveSumFlow(WaterLod lod, vec2 p, vec2 flow) {
    if (dot(flow, flow) < 1e-4) return waterWaveSum(lod, p);
    float phase = fract(frameTimeCounter / WATER_FLOW_CYCLE);
    vec4 a = waterWaveSum(lod, p - flow * (phase * WATER_FLOW_CYCLE));
    vec4 b = waterWaveSum(lod, p - flow * (fract(phase + 0.5) * WATER_FLOW_CYCLE) + 0.37);
    float wa = 1.0 - abs(1.0 - 2.0 * phase);
    return (a * wa + b * (1.0 - wa)) * inversesqrt(sqr(wa) + sqr(1.0 - wa));
}

/*
 * 水面の法線 (player 空間)。worldPos は cameraPosition を足したワールド座標, lod は waterLod, flow は waterFlowVelocity
 */
vec3 getWaterNormal(WaterLod lod, vec3 worldPos, vec3 geoNormal, vec2 flow) {
#ifdef WATER_WAVES
    if (abs(geoNormal.y) <= 0.5) return waterFallNormal(worldPos, geoNormal, lod.footprint);
    mat3 basis = waterBasis(geoNormal);
    vec2 p = vec2(dot(worldPos, basis[0]), dot(worldPos, basis[1]));
    vec2 g = waterChoppy(waterWaveSumFlow(lod, p, flow)).yz;
    #ifdef HAS_SKY
        /*
         * 水中から見上げた水面 (下向きの面) にも上と同じ所に同じ波紋を出す。下向きの面の基底は z が逆 (p = (x, -z)) で、
         * 高さも下向きに測るので、p.y を戻して求めた勾配の x を反転する
         * (ワールドの xz を直に渡して上下を三項演算子で選ぶ書き方は、同じアセンブリのまま composite2.csh のリンクが 7 割延びた)
         */
        if (biome_precipitation == 1) {
            float s = geoNormal.y > 0.0 ? 1.0 : -1.0;
        #if WATER_RAIN_RIPPLE_COUNT > 0
            g += waterRainRipples(vec2(p.x, s * p.y), rainStrength, lod.footprint) * vec2(s, 1.0);
        #else
            g += rainRipples(vec2(p.x, s * p.y), rainStrength) * vec2(s, 1.0);
        #endif
        }
    #endif
    return normalize(basis * vec3(-g, 1.0));
#else
    return geoNormal;
#endif
}

/*
 * 反射方向に使う水面の法線。かすめ角では波の傾きを弱める
 * 遠くの島の映り込みは手前 (数十ブロック) の水面に入り、そこでは波が全部表せていて反射方向が島の見かけの高さ (数度) より
 * 大きく振れるので、映り込みが空と交互の細かい斑になって消えていた。太陽の照り返しと屈折・フレネルは元の法線のまま
 */
// 0.3 では中景の反射が地平線のもやを一様に映す白っぽい面になった。画素より細かい波は層ごと落とすようになり
// (waterFootprint を伸びた辺で測る)、中景に残るのは長い波だけで斑にならないので、傾きを多めに残して雲を映させる
// 画素より細かい波を法線に残さず映り込みの散らし (waterReflectAlpha) へ回す今は、斑の元が法線に無いので傾きを全部残す
// (0.6 では中景〜遠景の映り込みの向きの揺れが減り、波ごとに明るい空と暗い空を交互に映す細かい明暗が弱まった)
const float WATER_REFLECT_GRAZING_KEEP = 1.0; // 真横から見た時に残す傾きの割合
const float WATER_REFLECT_GRAZING_NOV = 0.4;  // 視線と水面の cos がこれ以上なら傾きをそのまま使う

vec3 waterReflectNormal(vec3 N, vec3 V) {
    if (abs(N.y) < 0.5) return N;
    float keep = mix(WATER_REFLECT_GRAZING_KEEP, 1.0, smoothstep(0.0, WATER_REFLECT_GRAZING_NOV, abs(V.y)));
    return normalize(vec3(N.x * keep, N.y, N.z * keep));
}

/*
 * 水面の視差: 平均水面上の点 worldPos から視線方向 viewDir (カメラ -> 水面, 正規化) に沿って
 * 波の高さ場との交点を探す。上向きの面だけ。波の高さの +-WATER_PARALLAX_RANGE x RMS の間を等間隔に探して、最後に割線で詰める
 * (固定点反復は斜面の傾きが視線の傾きより大きいかすめ角で発散する)
 * かすめ角では探す距離が WATER_PARALLAX_MAX に収まるよう高さを縮める。そのままだと手前の大きな波の斜面が画面の大半に
 * 引き伸ばされてぼやけ、探す範囲を切った所で視差が途切れて段差が出た
 */
// 探す幅 (WATER_PARALLAX_RANGE)・縮め (WATER_PARALLAX_MAX)・画素に満たない所の打ち切り (WATER_PARALLAX_FADE) は waterLod が決める
const int WATER_PARALLAX_STEPS = 5;

/*
 * 探す幅は高さの RMS の +-WATER_PARALLAX_RANGE 倍なので、うねりの山がそれより高いと始点ですでに視線が波の下にあり、
 * 谷がそれより深いとどの段でも交わらない。前者を外挿し、後者を平らな位置に戻していた頃は、その山と谷の周りの楕円の中だけ
 * 法線を引く位置が最大 WATER_PARALLAX_MAX 跳び、別の位置の波が楕円の縁で食い違ってうねりと一緒に流れた。
 * 始点で下なら始点、交わらなければ終点を当たりにする (外れの境で当たりがちょうど始点・終点に来るので、位置がつながる)
 */
vec3 waterParallax(WaterSea sea, WaterLod lod, vec3 worldPos, vec3 viewDir) {
#if defined WATER_WAVES && defined WATER_PARALLAX
    float footprint = lod.footprint;
    float range = lod.parallaxRange;
    float scale = lod.parallaxScale;
    float fade = lod.parallax;
    if (viewDir.y >= -0.01 || fade <= 0.0) return worldPos;
    float t0 = range / viewDir.y;
    float t1 = -t0;
    // 視線の高さ - 波の高さ。始点では視線が波の上 (正)
    float prevT = t0;
    float prevD = viewDir.y * t0 - scale * waterWaveSum(sea, worldPos.xz + viewDir.xz * t0, 0, WATER_PARALLAX_LAYERS, footprint).x;
    if (prevD <= 0.0) return worldPos + viewDir * (t0 * fade);
    for (int i = 1; i <= WATER_PARALLAX_STEPS; i++) {
        float t = mix(t0, t1, float(i) / float(WATER_PARALLAX_STEPS));
        float d = viewDir.y * t - scale * waterWaveSum(sea, worldPos.xz + viewDir.xz * t, 0, WATER_PARALLAX_LAYERS, footprint).x;
        if (d <= 0.0) {
            float hit = mix(prevT, t, prevD / max(prevD - d, 1e-5));
            return worldPos + viewDir * (hit * fade);
        }
        prevT = t;
        prevD = d;
    }
    return worldPos + viewDir * (t1 * fade);
#else
    return worldPos;
#endif
}

/*
 * 水底のコースティクス (集光率)。receiverWorld: 受け面のワールド座標, depth: 光の方向に測った水面までの距離, L: 光源方向,
 * Lw: 平らな水面で屈折した光の向き, waterDepth: 鉛直の水深
 * 水面の 3 点で屈折した光が水底でどれだけ広がるか (面積比 J) の逆数。平らな水面なら厳密に 1
 * 光芒・二次の当たりの安い版 (waterCaustics) は、受け点に対応する平水面の 3 点の J をそのまま受け点に置く。光芒では最小の層を除く
 * 詳しい版 (waterCausticsDetailed、色ごと) は WATER_CAUSTICS_DETAILED を書いたプログラム (deferred30) だけに入れる。光芒・反射の当たり・
 * 水面の照り返しの影のパスまで詳しい版の本文を持つと、composite と composite1 が NVIDIA の最適化の打ち切りを越えた。
 * 安い版は色ごとにしない (戻り値を vec3 にして引数を足すだけで、composite2 のリンクが 2 倍に延びた)
 */
const float CAUSTICS_EPS = 0.06;
const float CAUSTICS_MAX = 5.0;
const float CAUSTICS_FINE_DEPTH = 0.6;
const float CAUSTICS_FOCUS = 1.6;
// 層を消す画素の大きさ (層の波長に対する割合)
const vec2 CAUSTICS_LOD = vec2(0.03, 0.12);

#ifdef WATER_CAUSTICS_DETAILED
// 一様な太陽円盤を同じ分散のガウスで代用する。水中の円盤の直径は 0.53 度 / 屈折率、投影の標準偏差は直径の 1/4
// 網目の明暗 1 組の代表幅 (最小の波の層の線幅 0.032 ブロックの約 2 倍) でガウスの周波数応答を評価する
const float CAUSTICS_SUN_DIAMETER = (0.53 * PI / 180.0) / WATER_IOR;
const float CAUSTICS_FINE_PERIOD = 0.064;
const float CAUSTICS_DISK_FREQUENCY = (0.5 * PI * CAUSTICS_SUN_DIAMETER) / CAUSTICS_FINE_PERIOD;
const float CAUSTICS_DISK_DECAY = 0.5 * CAUSTICS_DISK_FREQUENCY * CAUSTICS_DISK_FREQUENCY;
/*
 * 詳しい版: 受け点へ届く光の出どころ (水面の点) を 1 回の不動点の反復で探してから J を測る。真上の点の J を受け点に置くと
 * 曲がりの大きい所がそのまま明るい斑になるだけで、実写の細く鋭い線の網目にならない (光が寄った先に明るさを置くと線に縮む)
 * footprint: 受け面の画素の大きさ (ブロック。網目の線が画素より細かくなる層を消す)
 */
const float CAUSTICS_DETAILED_MAX = 12.0;
/*
 * 層の網目が崩れる深さ (層の焦点の深さに対する倍率)。波長 λ・傾き s の波は水深 λ / (1.6 s) (水の屈折で曲がる割合 1 - 1/n = 0.25 の
 * レンズの焦点) 前後で線が最も鋭くなり、それより深いといくつもの線が重なって細かく乱れる。乱れた網目は実写では太陽の円盤と水の散乱で
 * ならされて見えないので、深さに合わせて層の傾きを弱める (浅い水底は短い波の細かい網目、深い水底は長い波の大きな網目になる)
 */
const float CAUSTICS_LAYER_DEPTH[WATER_LAYERS] = float[](2.0, 2.0, 2.0, 2.0, CAUSTICS_FINE_DEPTH);
/*
 * 1/J の頭打ち (無次元)。網目の線の幅は太陽の円盤 (水の中で 0.4 度) で水深に比例して広がり、線の明るさの山はその分低くなる
 * x: 浅い所の下限 (画素の中の平均と露光の間の揺れ), y: 光の道のり 1 ブロックあたりの増え
 */
const vec2 CAUSTICS_BLUR = vec2(0.05, 0.012);

/*
 * 網目の分散の倍率。網目の線の幅は波のテクスチャの細かさで決まり、実際の線 (太陽の円盤で水深 x 0.007) より数倍太いので、
 * 色ごとの線のずれと線の幅の比を実写 (浅い砂底・プールの線の縁の青と橙、線の幅の 3〜10 割) に合わせて広げる
 */
const float CAUSTICS_DISPERSION_GAIN = 16.0;
const float CAUSTICS_FLAT_DISPERSION_GAIN = 5.8;
const float CAUSTICS_FLAT_DISPERSION_CAP_GAIN = 7.0;
const float CAUSTICS_FLAT_DISPERSION_CAP_SIN = 0.5; // 旧版の昼 (天頂から 30 度) の角度
const float CAUSTICS_FLAT_DISPERSION_CAP_SIN2 = CAUSTICS_FLAT_DISPERSION_CAP_SIN * CAUSTICS_FLAT_DISPERSION_CAP_SIN;
const vec3 CAUSTICS_FLAT_DISPERSION_CAP_IOR = WATER_IOR
    + (WATER_IOR_SPECTRAL - WATER_IOR_SPECTRAL.g) * CAUSTICS_FLAT_DISPERSION_CAP_GAIN;
const vec3 CAUSTICS_FLAT_DISPERSION_CAP = inversesqrt(CAUSTICS_FLAT_DISPERSION_CAP_IOR * CAUSTICS_FLAT_DISPERSION_CAP_IOR
    - CAUSTICS_FLAT_DISPERSION_CAP_SIN2) - inversesqrt(WATER_IOR * WATER_IOR - CAUSTICS_FLAT_DISPERSION_CAP_SIN2);

vec2 causticsSlope(vec2 p, WaterSea sea, float t) {
    vec4 sum = vec4(0.0);
    for (int i = 1; i < WATER_LAYERS; i++) {
        if (sea.amp[i] > 0.0) sum += waterLayer(p, i, sea.amp[i], t);
    }
    return waterChoppy(sum).yz;
}

vec3 causticsNormal(vec2 g) { return normalize(vec3(-g.x, 1.0, -g.y)); }

vec2 causticsHit(vec2 p, vec3 n, vec3 L, float eta, float vertical) {
    vec3 r = refract(-L, n, 1.0 / eta);
    return p + r.xz * (vertical / max(-r.y, 0.05));
}

// 水面の 3 点 (s, s + x, s + z) の着地の差 a = x の着地 - s の着地, b = z の着地 - s の着地 からの集光率。平らな水面で 1 になるよう頭打ち blur の分を割り戻す
float causticsRatio(vec2 a, vec2 b, float blur) {
    float J = (a.x * b.y - a.y * b.x) / (CAUSTICS_EPS * CAUSTICS_EPS);
    return min(sqrt(1.0 + blur * blur) * inversesqrt(J * J + blur * blur), CAUSTICS_DETAILED_MAX);
}

vec3 waterCausticsDetailed(vec3 receiverWorld, float depth, vec3 L, vec3 Lw, float waterDepth, float footprint) {
#if defined WATER_CAUSTICS && defined WATER_WAVES && WATER_CAUSTICS_STRENGTH != 0
    if (L.y <= 0.05) return vec3(1.0);
    WaterSea sea = waterSeaState(1.0);
#ifdef WATER_LIGHT_REFRACTION_SUN
    float vertical = waterDepth;
    if (vertical <= 0.02) return vec3(1.0);
    vec2 p0 = receiverWorld.xz + Lw.xz / Lw.y * vertical;
    float path = vertical / Lw.y;
#else
    if (depth <= 0.02) return vec3(1.0);
    float vertical = depth * L.y;
    vec2 p0 = receiverWorld.xz + L.xz / L.y * depth;
    float path = depth;
#endif
    // 層 0 (波長 22) は浅い水底ではほとんど集光しないので使わない。最小の層 (0.32) は浅い所の細かい網目
    for (int i = 1; i < WATER_LAYERS; i++) {
        float lambda = waterLayerTile(i) / WATER_BAND_CENTER;
        float amp = sea.amp[i] * (WATER_CAUSTICS_STRENGTH / 100.0);
        float focus = lambda / (CAUSTICS_FOCUS * max(amp, 1e-4));
        // 網目の線が画素より細くなる層は消す (線の幅は波長の 1 割ほど。残すと遠くの水底が砂目にちらつく)
        float resolved = 1.0 - smoothstep(CAUSTICS_LOD.x, CAUSTICS_LOD.y, footprint / lambda);
        sea.amp[i] = amp * resolved / (1.0 + sqr(path / (CAUSTICS_LAYER_DEPTH[i] * focus)));
    }
    float t = frameTimeCounter;
    // 受け点へ届く光が出る水面の点 (平らな水面なら p0)
    vec3 np = causticsNormal(causticsSlope(p0, sea, t));
    vec2 hit = causticsHit(p0, np, L, WATER_IOR, vertical);
    vec2 hitFlat = causticsHit(p0, vec3(0.0, 1.0, 0.0), L, WATER_IOR, vertical);
    vec2 s = p0 - (hit - hitFlat);
    float blur = CAUSTICS_BLUR.x + CAUSTICS_BLUR.y * path;
    float diskBlur = CAUSTICS_DISK_DECAY * path;
#if WATER_DISPERSION > 0
    /*
     * 色ごとに、その色の光が受け点へ届く水面の点 (緑の点 s から、同じ傾きで屈折した時の着地のずれだけ戻した所) で集光率を測る。
     * 同じ点 s のまま屈折率だけ変えると、線の位置 (面積比が 0 になる所の着地) はほとんど動かず山の高さが少し変わるだけで、
     * 色の縁が出なかった。ずれには平らな水面の分 (太陽が斜めだと網目全体が色ごとに横へずれる) と波の傾きの分の両方が入る
     * (傾きは出どころを探した時の p0 の法線で代える。ずれは線の幅より小さいので、s で引き直すほどの差は出ない)
     * 色と 3 点の二重のループにすると、波の層のループと合わせて三重になり NVIDIA のリンクが 3 割延びたので、9 点を 1 本で回す
     * 色ごとの着地は、波の傾きと平らな水面の分を別々に広げる。平らな水面の分は昼の縁を残しつつ、低い太陽で網目が
     * 色ごとに離れて虹色にならないよう、色ごとの水底でのずれを旧版の昼 (天頂から 30 度、倍率 7) の大きさで止める
     * 波の分も太陽が低いほど水底で 1 / cos^2 (水の中の光の角) に伸びるので、倍率の上乗せに cos^2 を掛けて伸びは実際の大きさにする
     */
    float sinTheta2 = 1.0 - L.y * L.y;
    float cosT2 = 1.0 - sinTheta2 / (WATER_IOR * WATER_IOR);
    float waveGain = 1.0 + (CAUSTICS_DISPERSION_GAIN * max(WATER_DISPERSION / 100.0, 1.0) - 1.0) * cosT2;
    // 色の縁は明暗の半分の周期で近似し、ガウスの指数の差 4 - 1 の一次近似で緑の着地へ寄せる
    float dispersion = max(1.0 - 3.0 * diskBlur * path, 0.0);
    vec3 ior = WATER_IOR + WATER_IOR_DISPERSION_REAL * (waveGain * dispersion);
    const vec3 iorFlat = WATER_IOR + WATER_IOR_DISPERSION * CAUSTICS_FLAT_DISPERSION_GAIN;
    float greenSlope = inversesqrt(WATER_IOR * WATER_IOR - sinTheta2);
    vec3 flatSlopeDelta = inversesqrt(iorFlat * iorFlat - sinTheta2) - greenSlope;
    // ずれは L.xz の長さにも比例するので、上限を掛ける前にその長さの分を割り戻す
    vec3 flatCap = CAUSTICS_FLAT_DISPERSION_CAP * (CAUSTICS_FLAT_DISPERSION_CAP_SIN / max(length(L.xz), CAUSTICS_FLAT_DISPERSION_CAP_SIN));
    vec3 flatSlope = greenSlope + dispersion * clamp(flatSlopeDelta, min(flatCap, 0.0), max(flatCap, 0.0));
    vec3 ratio;
    vec2 h0, a;
    for (int i = 0; i < 9; i++) {
        int c = i / 3;
        int k = i - 3 * c;
        // 波の計算に含まれる平らな水面の分を、別に決めた着地に差し替える
        vec2 flatFix = L.xz * vertical * (inversesqrt(ior[c] * ior[c] - sinTheta2) - flatSlope[c]);
        vec2 p = s - (causticsHit(p0, np, L, ior[c], vertical) + flatFix - hit) + CAUSTICS_EPS * vec2(k == 1, k == 2);
        vec2 h = causticsHit(p, causticsNormal(causticsSlope(p, sea, t)), L, ior[c], vertical);
        if (k == 0) h0 = h;
        else if (k == 1) a = h - h0;
        else ratio[c] = causticsRatio(a, h - h0, blur);
    }
#else
    vec2 h0 = causticsHit(s, causticsNormal(causticsSlope(s, sea, t)), L, WATER_IOR, vertical);
    vec2 sx = s + vec2(CAUSTICS_EPS, 0.0);
    vec2 sz = s + vec2(0.0, CAUSTICS_EPS);
    vec2 a = causticsHit(sx, causticsNormal(causticsSlope(sx, sea, t)), L, WATER_IOR, vertical) - h0;
    vec2 b = causticsHit(sz, causticsNormal(causticsSlope(sz, sea, t)), L, WATER_IOR, vertical) - h0;
    vec3 ratio = vec3(causticsRatio(a, b, blur));
#endif
    // 水の散乱が網目をならす (濁った水ほど浅い所で消える)
    // さらに太陽円盤の平均化で山の頭打ちだけでは残る谷をならす。吸収色は影の経路で掛ける
    return mix(vec3(1.0), ratio, exp(-path * (waterScattering().g + diskBlur)));
#else
    return vec3(1.0);
#endif
}
#endif

float waterCaustics(vec3 receiverWorld, float depth, vec3 L, vec3 Lw, float waterDepth, float footprint) {
#if defined WATER_CAUSTICS && defined WATER_WAVES && WATER_CAUSTICS_STRENGTH != 0
    if (L.y <= 0.05) return 1.0;
    WaterSea sea = waterSeaState(1.0);
#ifdef WATER_LIGHT_REFRACTION_SUN
    float vertical = waterDepth;
    if (vertical <= 0.02) return 1.0;
    vec2 p0 = receiverWorld.xz + Lw.xz / Lw.y * vertical;
    float path = vertical / Lw.y;
#else
    if (depth <= 0.02) return 1.0;
    float vertical = depth * L.y;
    vec2 p0 = receiverWorld.xz + L.xz / L.y * depth;
    float path = depth;
#endif
#ifdef WATER_CAUSTICS_SECONDARY
    // 二次ヒットも浅い網目を拾うが、光芒と面自身の影は従来の読み取り数のままにする
    const int fineLayer = WATER_LAYERS - 1;
    float fineAmp = 0.0;
    if (footprint > 0.0) {
        float lambda = waterLayerTile(fineLayer) / WATER_BAND_CENTER;
        float amp = sea.amp[fineLayer];
        float focus = lambda * (CAUSTICS_FINE_DEPTH / CAUSTICS_FOCUS);
        float resolved = 1.0 - smoothstep(CAUSTICS_LOD.x, CAUSTICS_LOD.y, footprint / lambda);
        fineAmp = amp * resolved / (1.0 + sqr(path * amp * (WATER_CAUSTICS_STRENGTH / 100.0) / focus));
    }
#endif
    vec2 hit[3];
    for (int i = 0; i < 3; i++) {
        vec2 p = p0 + (i == 1 ? vec2(CAUSTICS_EPS, 0.0) : (i == 2 ? vec2(0.0, CAUSTICS_EPS) : vec2(0.0)));
        vec4 wave = waterWaveSum(sea, p, 1, WATER_LAYERS - 1, 0.0);
    #ifdef WATER_CAUSTICS_SECONDARY
        // 層の上限を固定し、既存の波のループを動的な回数にしない
        if (fineAmp > 0.0) wave += waterLayer(p, fineLayer, fineAmp, frameTimeCounter);
    #endif
        vec2 g = waterChoppy(wave).yz;
#if WATER_CAUSTICS_STRENGTH != 100
        g *= WATER_CAUSTICS_STRENGTH / 100.0;
#endif
        vec3 n = normalize(vec3(-g.x, 1.0, -g.y));
        vec3 r = refract(-L, n, 1.0 / WATER_IOR);
        hit[i] = p + r.xz * (vertical / max(-r.y, 0.05));
    }
    vec2 a = hit[1] - hit[0];
    vec2 b = hit[2] - hit[0];
    float area = abs(a.x * b.y - a.y * b.x);
    // 平らな水面なら 3 点とも同じだけずれるので面積は eps^2 のまま (比は厳密に 1)
    float ratio = (CAUSTICS_EPS * CAUSTICS_EPS) / max(area, 1e-6);
    // 深いほど焦点がずれてぼやけるので浅い所だけ強く出す
    float fade = exp(-path * 0.08);
    return mix(1.0, min(ratio, CAUSTICS_MAX), fade);
#else
    return 1.0;
#endif
}

#endif
