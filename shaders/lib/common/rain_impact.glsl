#ifndef COMMON_RAIN_IMPACT_GLSL
#define COMMON_RAIN_IMPACT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/sky/precipitation.glsl"

#ifdef HAS_SKY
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

// Iris が cameraPosition を 3 万ブロックごとに戻しても、模様は整数のワールド座標に固定する
// 遠方でも小数部を失わないよう、画素ごとに同じ位置で折り返す (折り返し線でも値は連続)
vec2 rainPatternPos(vec2 playerXZ) {
    const int HALF_TILE = 8192;
    ivec2 origin = (getCameraBlock().xz + 2 * HALF_TILE) & (4 * HALF_TILE - 1);
    vec2 p = vec2(origin - 2 * HALF_TILE) + (playerXZ + getCameraFract().xz);
    return p - 2.0 * sign(p) * max(abs(p) - float(HALF_TILE), 0.0);
}

// 約 0.4 秒前の雨量を平滑値から近似し、雨脚が変わっても途中の輪を一斉に出し入れしない
uniform float rainImpactMean;
const float RAIN_CLOCK_SECONDS = 3600.0;

float rainImpactWeight(vec3 worldPos, vec2 delta, float age, float seed) {
    float amount = saturate(rainStrength + (rainImpactMean - rainStrength) * min(age * 2.5, 1.5));
#ifdef RAIN_BANDS
    // 降水と同じ場を着水点で読む。帯が着水後に進んだ距離だけ風下へずらす
    worldPos.xz += PRECIP_WIND_DIR * (RAIN_BANDS_SPEED * age) - delta;
    amount *= rainBandDensity(worldPos, 0.0);
#endif
    return smoothstep(seed * 0.90, seed * 0.90 + 0.10, amount) * sqrt(max(1.0, amount));
}
#endif

#endif
