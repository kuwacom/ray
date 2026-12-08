/*
 * 光源の表を組み立てる道具 (炎や染料の色、makeLight)
 * 表の中身 (光源ごとの色・形・フラグ) は lib/light/light_table_data.glsl に生成される
 *
 * 色は sRGB で書き、ここで線形に変換する。到達半径は光源レベル 15 のときの値で、
 * 実際のレベル (at_midBlock.w またはテーブルの既定値) に比例して縮む
 */
#ifndef LIGHT_LIGHT_DEF_GLSL
#define LIGHT_LIGHT_DEF_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/light_ids.glsl"

// 炎の色。BLOCKLIGHT_WARMTH で中性からバニラ寄りの暖色まで動かす
// 黒体で 0 = 約 4300K, 0.25 = 約 3800K, 0.5 = 約 3300K。AgX は明るい所の彩度を落とすので、
// 0.25 では石や板が白〜灰に写り寒く見え、0.5 でも洞窟の R/B が 2.9 と中性すぎるので、
// 炎の暖かさが分かる既定 0.6 にする (たいまつの灯る洞窟での R/B 3.75)
const vec3 FIRE_NEUTRAL_SRGB = vec3(1.00, 0.86, 0.72);
const vec3 FIRE_WARM_SRGB = vec3(1.00, 0.62, 0.30);
const vec3 SOUL_SRGB = vec3(0.45, 0.85, 1.00);
const vec3 COPPER_FLAME_SRGB = vec3(0.55, 1.00, 0.65);
// 溶岩の光の色。夜の溶岩の実写では照らされた岩・煙は色相 5-15 度で、溶岩の面 (22 度前後) より赤い
// 0.45 では AgX を通った照らされた面が面と同じ橙 (色相 15-21 度) に写った。0.27 で 9-13 度
const vec3 LAVA_SRGB = vec3(1.00, 0.27, 0.10);

// 鉱物ブロックを光源にした時の明るさと光レベル (到達半径は 15 x レベル / 15 ブロック)
const float DECOR_LIGHT_BRIGHTNESS = 0.5;
const float DECOR_LIGHT_LEVEL = 7.0;
const float LIGHT_RANGE_MAX = 15.0; // レベル最大の光源の到達半径 (ブロック)

vec3 fireSrgb() { return mix(FIRE_NEUTRAL_SRGB, FIRE_WARM_SRGB, BLOCKLIGHT_WARMTH); }

// 染料 16 色 (white, orange, magenta, light_blue, yellow, lime, pink, gray, light_gray, cyan, purple, blue, brown, green, red, black)
vec3 dyeSrgb(int i) {
    const vec3 dyes[16] = vec3[16](
        vec3(0.98, 0.98, 0.98), vec3(0.98, 0.50, 0.11), vec3(0.78, 0.31, 0.75), vec3(0.23, 0.70, 0.85),
        vec3(1.00, 0.85, 0.24), vec3(0.50, 0.78, 0.10), vec3(0.95, 0.55, 0.67), vec3(0.28, 0.31, 0.33),
        vec3(0.62, 0.62, 0.59), vec3(0.09, 0.61, 0.61), vec3(0.54, 0.20, 0.72), vec3(0.24, 0.27, 0.67),
        vec3(0.51, 0.33, 0.20), vec3(0.37, 0.49, 0.09), vec3(0.69, 0.18, 0.15), vec3(0.11, 0.11, 0.13)
    );
    return dyes[clamp(i, 0, 15)];
}

/*
 * 届く距離の種類 (tools/id_tables.py の LIGHTS の reach)。弱い・群生する光源は LT_MINOR を立て、LIGHT_RANGE_MINOR_* を使う
 * LIGHT_FALLOFF_MODE 0 では種類を使わないので 0 にし、表とそれを読むコードを方式 0 の前と同じにする
 */
#if LIGHT_FALLOFF_MODE == 1
const uint LT_MINOR = LIGHT_FLAG_RANGE_MINOR;
#else
const uint LT_MINOR = 0u;
#endif

LightDef makeLight(vec3 srgb, float brightness, float level, float sourceSize, vec3 center, float flicker, uint flags) {
    LightDef d;
    vec3 c = srgbToLinear(srgb);
    d.color = vec4(c / max(maxOf(c), EPS), brightness);
    d.shape = vec4(center, sourceSize);
#if LIGHT_FALLOFF_MODE == 1
    // 種類ごとの届く距離 (x = 明るさ 1・レベル 15 の時、w = 下限) を表に入れ、lightRange で種類を分けずに済ませる
    bool minor = (flags & LIGHT_FLAG_RANGE_MINOR) != 0u;
    d.params = vec4(minor ? LIGHT_RANGE_MINOR_MAX : LIGHT_RANGE_MAJOR_MAX, flicker, level,
                    minor ? LIGHT_RANGE_MINOR_MIN : LIGHT_RANGE_MAJOR_MIN);
#else
    d.params = vec4(LIGHT_RANGE_MAX, flicker, level, 0.0);
#endif
    d.info = uvec4(flags, 0u, 0u, 0u);
    return d;
}

const vec3 LT_CENTER = vec3(0.5);

// バニラの template_lantern と template_hanging_lantern のモデル座標 (1/16 ブロック)
const vec3 LANTERN_BODY_MIN = vec3(5, 0, 5);
const vec3 LANTERN_BODY_MAX = vec3(11, 7, 11);
const vec3 LANTERN_CAP_MIN = vec3(6, 7, 6);
const vec3 LANTERN_CAP_MAX = vec3(10, 9, 10);
const vec3 LANTERN_LIGHT_CENTER = (LANTERN_BODY_MIN + LANTERN_BODY_MAX) * (0.5 / 16.0);
const float LANTERN_HANGING_OFFSET = 1.0 / 16.0;
const float LANTERN_SOURCE_RADIUS = 0.15;

bool isHangingLantern(int id) {
    return uint(id - BLOCK_LIGHT_MODEL_LANTERN_HANGING)
        <= uint(BLOCK_LIGHT_MODEL_COPPER_LANTERN_HANGING - BLOCK_LIGHT_MODEL_LANTERN_HANGING);
}

// バニラの template_torch と template_torch_wall のモデル (1/16 ブロック)。壁掛けは壁際の根元を軸に 22.5 度傾く
const float TORCH_STICK_LENGTH = 10.0 / 16.0;
const float TORCH_STICK_HALF_WIDTH = 1.0 / 16.0;
const float TORCH_WALL_PIVOT_HEIGHT = 3.5 / 16.0;
const float TORCH_WALL_COS = 0.92387953;
const float TORCH_WALL_SIN = 0.38268343;
// LIGHT_TORCH_FLAME の炎の中心は棒の先端からこれだけ棒の向きに離す。壁掛けではバニラの炎の粒 (高さ 0.92、壁から 0.23) とほぼ同じ所
const float TORCH_FLAME_LIFT = 2.0 / 16.0;
// 壁掛けの炎のセルの中心からの水平の距離 (壁の側へ)。光源の位置から傾きの向きを戻すのに使う
const float TORCH_WALL_FLAME_INSET = 0.5 - (TORCH_STICK_LENGTH + TORCH_FLAME_LIFT) * TORCH_WALL_SIN;
// 炎から光るたいまつの半径はこれ以下 (かまど・ランタンの印と半径で見分ける)
const float TORCH_SOURCE_RADIUS_MAX = 0.1;

bool isWallTorch(int id) {
    return uint(id - BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH)
        <= uint(BLOCK_LIGHT_MODEL_COPPER_TORCH_WALL_WEST - BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH);
}

const uint LT_OCC = LIGHT_FLAG_OCCLUDES;
const uint LT_CAT_ITEM = LIGHT_FLAG_CAT_ITEM;
const uint LT_CAT_PROJ = LIGHT_FLAG_CAT_PROJECTILE;
const uint LT_CAT_BURN = LIGHT_FLAG_CAT_BURNING;
const uint LT_CAT_GLOW = LIGHT_FLAG_CAT_GLOWING;
const uint LT_FLOOD = LIGHT_FLAG_FLOOD_ONLY;
const uint LT_TORCH = LIGHT_FLAG_KIND_TORCH;
const uint LT_FIRE = LIGHT_FLAG_KIND_FIRE;
const uint LT_LANTERN = LIGHT_FLAG_KIND_LANTERN;
const uint LT_BEACON = LIGHT_FLAG_KIND_BEACON;
const uint LT_EYEBLOSSOM = LIGHT_FLAG_KIND_EYEBLOSSOM;

#ifdef GENERIC_LIGHT
/*
 * ID の無い発光ブロック (MOD など) の光源。表には載せず、色はこの設定だけで決める (Iris から色は渡されない)
 * 形は点光源。レベル 15 の時の届く距離は、主要な光源 (レベル GENERIC_LIGHT_MAJOR_LEVEL 以上) と弱い・群生する光源で分ける
 */
const float GENERIC_LIGHT_SIZE = 0.3;
const float GENERIC_LIGHT_MAJOR_LEVEL = 10.0;

vec3 genericLightSrgb() {
#if GENERIC_LIGHT_COLOR == 1
    return vec3(1.0);
#elif GENERIC_LIGHT_COLOR == 2
    return vec3(0.85, 0.95, 1.0);
#else
    return fireSrgb();
#endif
}

LightDef genericLightDef(float level) {
    return makeLight(genericLightSrgb(), GENERIC_LIGHT_BRIGHTNESS, LIGHT_LEVEL_MAX, GENERIC_LIGHT_SIZE, LT_CENTER, 0.0,
                     level >= GENERIC_LIGHT_MAJOR_LEVEL ? 0u : LT_MINOR);
}
#endif

#endif
