#ifndef SURFACE_MATERIAL_EMISSION_GLSL
#define SURFACE_MATERIAL_EMISSION_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/specular_sparkle.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/material_ids.glsl"

const float LAVA_EMISSION_MIN = 0.12;
// 明るい筋も 1.0 では AgX の肩に入って彩度が抜け、溶岩の滝が白っぽいサーモン色になった。AgX は明るい橙の青を持ち上げるので、橙を残すには暗めに置く (0.5 でもまだ薄い橙)
const float LAVA_EMISSION_MAX = 0.3;

// マテリアル ID 別の発光推定 (labPBR の _s.a がある時はそちらと max を取る)。光源ブロックは明るい画素だけ光らせる
float estimateEmission(vec3 albedoSrgb, int materialId) {
    // 溶岩は暗い殻の部分まで全力で光らせると、ネザーの溶岩の滝が AgX で白く飛んで橙色が残らない
    // 明るい黄色の筋だけ強く (LAVA_EMISSION_MAX) 光らせ、橙〜暗赤の部分は LAVA_EMISSION_MIN まで落とす
    if (materialId == MAT_LAVA) return mix(LAVA_EMISSION_MIN, LAVA_EMISSION_MAX, smoothstep(0.3, 0.8, luminance(albedoSrgb)));
    if (materialId == MAT_BEACON_BEAM || materialId == MAT_LIGHTNING) return 1.0;
    if (materialId == MAT_EMISSIVE_BLOCK || materialId == MAT_EMISSIVE_ENTITY || isEmissiveHandMaterial(materialId)) {
        return smoothstep(0.55, 0.9, maxOf(albedoSrgb));
    }
    return 0.0;
}

/*
 * 向きのある光源 (点灯したかまど・ジャック・オ・ランタン) は前面の火の部分だけが光る
 * 火は彩度の高い橙〜黄か、芯の白熱 (最大成分が FACING_FIRE_CORE 以上)。石の灰色は明るくても彩度が無いので光らせない
 * tools/gen_block_colors.py の面の光り方 (light_masks.json) と同じ式
 */
const vec2 FACING_FIRE_SATURATION = vec2(0.26, 0.36);
const vec2 FACING_FIRE_CORE = vec2(0.93, 0.98);

float facingFireMask(vec3 albedoSrgb) {
    float mx = maxOf(albedoSrgb);
    float sat = (mx - min(albedoSrgb.r, min(albedoSrgb.g, albedoSrgb.b))) / max(mx, EPS);
    return max(smoothstep(FACING_FIRE_SATURATION.x, FACING_FIRE_SATURATION.y, sat), smoothstep(FACING_FIRE_CORE.x, FACING_FIRE_CORE.y, mx));
}

/*
 * ジャック・オ・ランタンの顔以外の面の発光。中の火がカボチャの皮を透けて淡く光る
 * 皮の色 (アルベド) を一様に光らせる。明るい画素だけの推定 (estimateEmission) のままでは皮の筋の模様が光の模様になる
 */
const float JACK_O_LANTERN_SHELL_EMISSION = 0.03;

// facing: 前面の向き (0 北 1 東 2 南 3 西。lib/ids/id_decode.glsl blockLightFacing)。shell: 前面以外の面の発光
float facingLightEmission(float emission, vec3 albedoSrgb, vec3 geoNormal, int facing, float shell) {
    return dot(geoNormal, facingDirection(facing)) > 0.5 ? emission * facingFireMask(albedoSrgb) : shell;
}

vec3 visibleEmissionRadiance(vec3 albedo, float emission, float gain) {
    return albedo * emission * (getVisibleEmissionLuminance() * gain * EMISSION_STRENGTH);
}

float visibleEmissionExcess(vec3 glow) {
#ifdef EMISSION_GLARE
    return luminance(sparkleExcess(glow, getExposure()));
#else
    return 0.0;
#endif
}

#endif
