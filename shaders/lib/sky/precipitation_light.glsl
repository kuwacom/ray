/*
 * 写実の雨粒と雨の跳ねを照らす光 (sky モジュール。gbuffers_weather と雨の跳ねの composite3 が読む)
 * 水滴は屈折で前へ強く散らす: 光源を背にした粒 (逆光) は真横の約 500 倍、順光の約 160 倍明るい。位相は HG g=0.7 が 0〜50 度でよく合う
 * 設置した光源は floodfill に向きが無いので、近くの光源の向きで位相を掛け直す。明るさは floodfill (壁の遮りを含む) に合わせる
 * 数値の出典は docs/reference/techniques/rain-snow-weather.md
 */
#ifndef SKY_PRECIPITATION_LIGHT_GLSL
#define SKY_PRECIPITATION_LIGHT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/light_bins.glsl"
//@include "/lib/light/light_select.glsl"
//@include "/lib/sky/precipitation.glsl"

// 雨粒が逆光で光る前方散乱の強さ (水滴の屈折で光源側が明るく見える)
const float RAIN_FORWARD_SCATTER = 0.25;
const float RAIN_SCATTER_G = 0.7;

float rainForwardScatter(float cosTheta) {
    return phaseHG(cosTheta, RAIN_SCATTER_G) * RAIN_FORWARD_SCATTER;
}

/*
 * 逆光の側だけ物理の位相 (1) より白く寄せる。物理どおりでは光の中の雨が暗すぎる (ゲームの雨の経験則)
 * 順光・横は寄せない。光源を背にした雨は現実でもほとんど見えない
 */
const float RAIN_SCATTER_GAIN = 3.0;
// 雨粒を照らす光源の数 (ビンの先頭 = 重要度の高い順から)
const uint RAIN_LAMP_LIGHTS = 2u;

// 雨粒の散乱の位相 (1/sr)。光源と視線が一直線 (cosTheta = 1) で最大
float rainDropPhase(float cosTheta) {
    return phaseHG(cosTheta, RAIN_SCATTER_G) * (1.0 + (RAIN_SCATTER_GAIN - 1.0) * saturate(cosTheta));
}

/*
 * 設置した光源で照らされた雨粒の明るさ (照度 x 位相)。flood は floodfill の照度
 * 光源は辿らず、近くの光源の照度の和に対する floodfill の比を共通の可視率にして、壁の向こうの光源で雨が光らないようにする
 */
// 開けた所でも floodfill は解析の照度の数十分の 1 (撮影で確かめた)。この倍の比で可視率 1 にする。壁の裏は比がさらに 1 桁以上下がる
const float RAIN_LAMP_FLOOD_GAIN = 64.0;

vec3 rainLampRadiance(vec3 playerPos, vec3 V, vec3 flood) {
    vec3 fromVoxel = playerToVoxel(playerPos);
    if (!isInVoxelVolume(fromVoxel)) return flood * RCP_PI;
    // 細かい窓の中のビンだけを読む (lightBinIndex などは窓の外のビンの分岐も展開する)。溢れたビンの境界の重みも掛けない
    ivec3 b = lightBinCoord(ivec3(fromVoxel));
    int bin = b.x + b.y * LIGHT_BIN_GRID.x + b.z * LIGHT_BIN_GRID.x * LIGHT_BIN_GRID.y;
    uint n = min(lightBins.binCount[bin], RAIN_LAMP_LIGHTS);
    vec3 direct = vec3(0.0);
    vec3 scattered = vec3(0.0);
    for (uint k = 0u; k < n; k++) {
        LightInstance L = globalLights.lights[int(lightBins.binLights[uint(bin * LIGHT_BIN_STRIDE) + k] & LIGHT_KEY_INDEX_MASK)];
        vec3 toLight = L.posRadius.xyz - fromVoxel;
        float dist = length(toLight);
        // ランタンの窓・たいまつの棒の陰は掛けない (雨粒の照り方への効きが小さく、展開が増える)
        vec3 E = L.colorSize.rgb * lightFalloff(dist, L.posRadius.w);
        direct += E;
        scattered += E * rainDropPhase(dot(V, toLight) / max(dist, EPS));
    }
    float vis = saturate(RAIN_LAMP_FLOOD_GAIN * luminance(flood) / max(luminance(direct), 1e-8 * PHYSICAL_DARKEST));
    return vis * scattered;
}

#endif
