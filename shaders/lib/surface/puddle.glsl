#ifndef SURFACE_PUDDLE_GLSL
#define SURFACE_PUDDLE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"

#if defined GBUF_TERRAIN || defined PUDDLE_CAUSTICS
/*
 * 水たまりの模様。Iris 既定の noisetex (白色ノイズ) を 0.05/ブロックで読むと、
 * 1 ブロックに 13 テクセルの砂目になり、小さな水たまりがまばらに散る
 * 勾配ノイズの fbm を基本の大きさ PUDDLE_SCALE x PUDDLE_SIZE で敷き、上位 PUDDLE_AMOUNT の割合を水たまりにする
 * 3.5 ブロック・割合 0.3 で、1 つが中央値 3 ブロック^2・100 ブロック^2 あたり 3 個 (Nostalgia の再現では 2.4 ブロック^2・3.4 個、割合 0.37)
 */
const float PUDDLE_SCALE = 3.5;
const float PUDDLE_NOISE_SIGMA = 0.129;  // puddleNoise の標準偏差 (割合 -> しきい値の換算用)
const float PUDDLE_EDGE = 0.05;          // 水たまりの縁のぼかし幅 (ノイズの値)
const vec2 PUDDLE_GROWTH = vec2(0.3, 0.95); // rainWetness がこの範囲で水たまりが育つ。既定の半減期 (濡れ 30 秒 / 乾き 40 秒) では降り始めの 15 秒ほどで出始めて 2 分ほどで揃い、止んで 70 秒ほどで消える
const vec2 PUDDLE_SKYLIGHT = vec2(0.93, 0.965); // スカイライト 15 (0.97) だけ。屋根の下 (14 = 0.91) には溜めない
// 水の f0 (0.02) より強くする。地面の暗い緑・灰色の上では 0.02 の映り込みは近くで見るとほとんど見えず、水たまりと分からなかった
// 0.08 でも映り込みがくすんでマットに見えた。鏡のように映る見た目を優先する
const float PUDDLE_F0 = 0.2;

#if defined RAIN_PUDDLES && defined HAS_SKY
/*
 * 高さで雨が雪に変わる割合 (1 = 雨)。Minecraft は海面 + 17 (y 80) より上で 40 ブロックに 0.05 気温を下げ、0.15 未満は雪を降らせる
 * (Biome.getHeightAdjustedTemperature。高さに足す +-8 ブロックの揺らぎは幅で近似する)
 * biome_precipitation はプレイヤーの居る所の 1 点なので、山の下は雨・上は雪の時に画面全体が同じ判定になっていた
 * 気温はプレイヤーのバイオームのもの。隣の別のバイオームの地面は分からない
 */
const float RAIN_SNOW_TEMPERATURE = 0.15;
const float RAIN_SNOW_LAPSE_START = 80.0;
const float RAIN_SNOW_LAPSE = 0.05 / 40.0;
const float RAIN_SNOW_BLUR = 8.0 * RAIN_SNOW_LAPSE;

float rainClimate(float worldY) {
    float t = temperature - max(worldY - RAIN_SNOW_LAPSE_START, 0.0) * RAIN_SNOW_LAPSE;
    return smoothstep(RAIN_SNOW_TEMPERATURE - RAIN_SNOW_BLUR, RAIN_SNOW_TEMPERATURE + RAIN_SNOW_BLUR, t);
}

// 2D の勾配ノイズ (格子点ごとにランダムな向きの勾配)。値ノイズより格子に沿った角が出にくく、水たまりの輪郭が丸くなる
float puddleGradientNoise(vec2 p, uint seed) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    uvec2 c = uvec2(ivec2(i) + 32768);
    float a00 = hash3(uvec3(c, seed)).x * TAU;
    float a10 = hash3(uvec3(c + uvec2(1, 0), seed)).x * TAU;
    float a01 = hash3(uvec3(c + uvec2(0, 1), seed)).x * TAU;
    float a11 = hash3(uvec3(c + uvec2(1, 1), seed)).x * TAU;
    float n00 = dot(vec2(cos(a00), sin(a00)), f);
    float n10 = dot(vec2(cos(a10), sin(a10)), f - vec2(1.0, 0.0));
    float n01 = dot(vec2(cos(a01), sin(a01)), f - vec2(0.0, 1.0));
    float n11 = dot(vec2(cos(a11), sin(a11)), f - vec2(1.0, 1.0));
    return mix(mix(n00, n10, u.x), mix(n01, n11, u.x), u.y);
}

const mat2 PUDDLE_OCTAVE_ROT = mat2(0.8, 0.6, -0.6, 0.8);

const float PUDDLE_REGION = 0.35;    // 地域差の重み (PUDDLE_CLUSTER_STRENGTH = 1)

// 水たまりの模様 (平均 0.5, 標準偏差 PUDDLE_NOISE_SIGMA)。3 オクターブ + 7 倍の大きさの地域差 (水たまりの多い窪地と少ない所)
float puddleNoise(vec2 xz) {
    vec2 p = xz / (PUDDLE_SCALE * PUDDLE_SIZE);
    float n = puddleGradientNoise(p, 1u);
    vec2 q = PUDDLE_OCTAVE_ROT * p * 2.03 + 17.1;
    n += puddleGradientNoise(q, 2u) * 0.5;
    q = PUDDLE_OCTAVE_ROT * q * 2.07 + 31.7;
    n += puddleGradientNoise(q, 3u) * 0.25;
    n += puddleGradientNoise(p / 7.0 + vec2(5.3, 9.1), 4u) * (PUDDLE_REGION * optPuddleCluster);
    return 0.5 + 0.5 * n;
}

// 地面を覆う割合 -> puddleNoise のしきい値 (正規分布とみなし、逆関数はロジスティック近似)
float puddleThreshold(float coverage) {
    float p = clamp(1.0 - coverage, 0.001, 0.999);
    // 地域差の重みを変えた分だけ模様の広がり (標準偏差) が変わるので、覆う割合が同じになるよう合わせる (各オクターブを独立とみなす)
    const float octaves = 1.0 + 0.5 * 0.5 + 0.25 * 0.25;
    float region = PUDDLE_REGION * optPuddleCluster;
    float sigma = PUDDLE_NOISE_SIGMA * sqrt((octaves + region * region) / (octaves + PUDDLE_REGION * PUDDLE_REGION));
    return 0.5 + sigma * log(p / (1.0 - p)) / 1.702;
}

#if defined GBUF_TERRAIN && (PUDDLE_SHARD_AMOUNT > 0 || RAIN_WET_MODE == 1)
/*
 * 細かい模様 (2 オクターブ、標準偏差 PUDDLE_FINE_SIGMA)。細かい水たまり (破片) と、濡れた地面の水膜の斑が共有する
 */
const float PUDDLE_FINE_SCALE = 0.45;    // 模様の大きさ (ブロック、PUDDLE_SHARD_SIZE = 1)。破片 1 つが 5-35 cm 程度
const float PUDDLE_FINE_SIGMA = 0.24;

float puddleFineNoise(vec2 xz) {
    vec2 p = xz / (PUDDLE_FINE_SCALE * optPuddleShardSize);
    return puddleGradientNoise(p, 7u) + 0.5 * puddleGradientNoise(PUDDLE_OCTAVE_ROT * p * 2.13 + 3.7, 8u);
}
#endif

#if PUDDLE_SHARD_AMOUNT > 0 && defined GBUF_TERRAIN
/*
 * 細かい水たまり (破片)。細かい模様の上位を水にする
 * 主な模様の低さ (n - しきい値) を足して、主な水たまりの周りの窪みに多く、離れた高い所には少なくする
 * コースティクスの候補 (5 点の採取) は細かすぎて拾えないので主な模様だけを使う
 */
const float PUDDLE_SHARD_PULL = 0.8;     // 主な模様の低さを足す割合
const float PUDDLE_SHARD_EDGE = 0.02;    // 縁のぼかし (模様の値)

/*
 * 破片の水の割合 (0-1)。fine: puddleFineNoise、mainOffset: 主な模様の値 - しきい値、coverage: 覆う割合、footprint: 画素の大きさ (ブロック)
 */
float puddleShard(float fine, float mainOffset, float mainThreshold, float coverage, float footprint) {
    float scale = PUDDLE_FINE_SCALE * optPuddleShardSize;
    float field = fine + PUDDLE_SHARD_PULL * mainOffset;
    // 足した主な模様の分も含めた広がりで、割合からしきい値を決める
    float sigma = sqrt(PUDDLE_FINE_SIGMA * PUDDLE_FINE_SIGMA + sqr(PUDDLE_SHARD_PULL * PUDDLE_NOISE_SIGMA));
    float q = clamp(1.0 - coverage, 0.001, 0.999);
    float th = PUDDLE_SHARD_PULL * (0.5 - mainThreshold) + sigma * log(q / (1.0 - q)) / 1.702;
    // 遠くで縁が画素より細くならないよう、画素の中の模様の変化の分だけぼかす
    float edge = max(PUDDLE_SHARD_EDGE, footprint * PUDDLE_FINE_SIGMA / scale);
    return smoothstep(th - edge, th + edge, field);
}
#endif
#endif

#endif
#endif
