#ifndef SURFACE_VISIBLE_EMISSION_GLSL
#define SURFACE_VISIBLE_EMISSION_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/ids/light_ids.glsl"

#ifdef EMISSION_GLARE
/*
 * EMISSION_GLARE: 光源ブロックの発光部分の輝度の倍率 (露出に応じて下げる getVisibleEmissionLuminance の前の値に掛ける)
 * 1 では昼の炎の芯が露出後 1 前後で AgX の白に届かず、光って見えない。4 で昼は芯が白く飛び、露出の上がる夜・洞窟では芯が大きく飛ぶ。
 * 8 以上は夜のグロウストーンが模様の消えた白い板になる。露出の測光は上位 8% を除くので、小さな光源は露出を下げない
 * ブロック全体が光る光源 (グロウストーンなど) は発光の斑が画面の広い面積を占め、同じ倍率では全体が白い塊になって模様が消えるので抑える
 */
const float EMISSION_POINT_GAIN = 4.0;
const float EMISSION_AREA_GAIN = 1.5;
#else
const float EMISSION_POINT_GAIN = 1.0;
const float EMISSION_AREA_GAIN = 1.0;
#endif

// 開いたアイブロッサムの発光は暗い夜でも白く飛びやすいので、他の光源より抑える (設定 1.0 で淡く光る程度)
const float EYEBLOSSOM_GLOW_GAIN = 0.3;

float emissionBlockGain(uint flags) {
    return (flags & LIGHT_FLAG_OCCLUDES) != 0u ? EMISSION_BLOCK_BRIGHTNESS * EMISSION_AREA_GAIN : EMISSION_POINT_GAIN;
}

// 光源の種類ごとの見た目の明るさ (設定 EMISSION_*_BRIGHTNESS) x 倍率。種類は光源の表のフラグ。表に種類のない光源は倍率だけ
float emissionKindGain(uint flags) {
    if ((flags & LIGHT_FLAG_KIND_TORCH) != 0u) return EMISSION_TORCH_BRIGHTNESS * EMISSION_POINT_GAIN;
    if ((flags & LIGHT_FLAG_KIND_FIRE) != 0u) return EMISSION_FIRE_BRIGHTNESS * EMISSION_POINT_GAIN;
    if ((flags & LIGHT_FLAG_KIND_LANTERN) != 0u) return EMISSION_LANTERN_BRIGHTNESS * EMISSION_POINT_GAIN;
    if ((flags & LIGHT_FLAG_KIND_BEACON) != 0u) return EMISSION_BEACON_BRIGHTNESS * EMISSION_POINT_GAIN;
    if ((flags & LIGHT_FLAG_KIND_EYEBLOSSOM) != 0u) return EYEBLOSSOM_BRIGHTNESS * EYEBLOSSOM_GLOW_GAIN * EMISSION_POINT_GAIN;
    return emissionBlockGain(flags);
}

#endif
