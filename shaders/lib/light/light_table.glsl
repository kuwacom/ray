/*
 * 形状・透過色のデータ表 (正本)。光源の表は lib/light/light_table_data.glsl (生成)
 * setup.csh がこれを評価して SSBO blockData に書き込み、実行時は lib/light/block_data.glsl で引く
 * ID の追加は tools/id_tables.py と tools/gen_block_properties.py の表で行う
 */
#ifndef LIGHT_LIGHT_TABLE_GLSL
#define LIGHT_LIGHT_TABLE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/glass_transfer.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/reflector_ids.glsl"
//@include "/lib/light/light_def.glsl"
//@include "/lib/light/light_table_data.glsl"

/*
 * 部分形状の遮蔽 AABB (index = ブロック ID - 300)。1 ブロックの 1/16 刻みの座標を 5bit ずつ (min xyz, max xyz の 30bit) に詰めて
 * 1 個を 1 uint にし、4 個まで持つ (lib/buffers/block_data.glsl の unpackShapeBox が読む)。使う箱を前に詰めて、レイが空欄を辿らずに済むようにする
 */
uint packBox(vec3 bmin, vec3 bmax) {
    uvec3 a = uvec3(bmin * 16.0 + 0.5);
    uvec3 b = uvec3(bmax * 16.0 + 0.5);
    return a.x | (a.y << 5) | (a.z << 10) | (b.x << 15) | (b.y << 20) | (b.z << 25);
}

// 形が面全体をふさぐ向き (lib/buffers/block_data.glsl の shapeFaces)
// 箱の組み合わせは形ごとに決まっているので、面を 8x8 点で調べるループを setup に展開せず、形と一緒に求める
const uint SHAPE_FACE_EAST = 1u << 0, SHAPE_FACE_WEST = 1u << 1;
const uint SHAPE_FACE_UP = 1u << 2, SHAPE_FACE_DOWN = 1u << 3;
const uint SHAPE_FACE_SOUTH = 1u << 4, SHAPE_FACE_NORTH = 1u << 5;
const uint SHAPE_FACE_ALL = (1u << 6) - 1u;
const uint SHAPE_SIDE_FACES[4] = uint[4](SHAPE_FACE_NORTH, SHAPE_FACE_EAST, SHAPE_FACE_SOUTH, SHAPE_FACE_WEST);

uvec4 packShape(vec3 min0, vec3 max0, vec3 min1, vec3 max1) {
    return uvec4(packBox(min0, max0), packBox(min1, max1), SHAPE_NO_BOX, SHAPE_NO_BOX);
}

uvec4 packSingleBox(vec3 bmin, vec3 bmax) {
    return uvec4(packBox(bmin, bmax), uvec3(SHAPE_NO_BOX));
}

/*
 * フェンス・塀・鉄格子: 柱 + 接続した向きの腕 (北 = -z、東 = +x)。腕は軸ごとに 1 個の箱にまとめ、柱の中を通して反対側の腕とつなぐ
 * conn = 北 1 東 2 南 4 西 8 の和。post = 柱の半幅、armHalf = 腕の半幅、[y0, y1] = 腕の高さの範囲
 * bars = 腕を中央の面の棒の並びで判定する (鉄格子)。柱はテクスチャでも中央の 2 列が埋まっているので箱のまま
 */
uvec4 connectedShape(int conn, float post, float armHalf, float y0, float y1, bool bars) {
    float c = 0.5;
    vec3 pmin = vec3(c - post, 0.0, c - post);
    vec3 pmax = vec3(c + post, 1.0, c + post);
    float zLo = (conn & 1) != 0 ? 0.0 : c - post;
    float zHi = (conn & 4) != 0 ? 1.0 : c + post;
    float xLo = (conn & 8) != 0 ? 0.0 : c - post;
    float xHi = (conn & 2) != 0 ? 1.0 : c + post;
    bool armZ = (conn & 5) != 0;
    bool armX = (conn & 10) != 0;
    uint zBox = armZ ? packBox(vec3(c - armHalf, y0, zLo), vec3(c + armHalf, y1, zHi)) | (bars ? BOX_BARS_PLANE_X : 0u) : SHAPE_NO_BOX;
    uint xBox = armX ? packBox(vec3(xLo, y0, c - armHalf), vec3(xHi, y1, c + armHalf)) | (bars ? BOX_BARS_PLANE_Z : 0u) : SHAPE_NO_BOX;
    return uvec4(packBox(pmin, pmax), armZ ? zBox : xBox, armZ ? xBox : SHAPE_NO_BOX, SHAPE_NO_BOX);
}

/*
 * 階段: ハーフ + 段 (上向きの階段は段が下)。並びは tools/gen_block_properties.py の stair_slot
 * xy = xz の最小, zw = 最大 (北 = -z、東 = +x)。0-3 = 直線 (段が北・東・南・西の半分)、4-7 = 外角 (段が北西・北東・南東・南西の 1/4)
 */
const vec4 STAIR_STEP_XZ[8] = vec4[8](
    vec4(0.0, 0.0, 1.0, 0.5), vec4(0.5, 0.0, 1.0, 1.0), vec4(0.0, 0.5, 1.0, 1.0), vec4(0.0, 0.0, 0.5, 1.0),
    vec4(0.0, 0.0, 0.5, 0.5), vec4(0.5, 0.0, 1.0, 0.5), vec4(0.5, 0.5, 1.0, 1.0), vec4(0.0, 0.5, 0.5, 1.0)
);

uvec4 stairShape(int k, out uint faces) {
    bool top = k >= 8;
    int side = k & 7;
    vec4 s = STAIR_STEP_XZ[side];
    // 段が 1/4 の外角は側面を埋めきらない
    faces = (top ? SHAPE_FACE_UP : SHAPE_FACE_DOWN) | (side < 4 ? SHAPE_SIDE_FACES[side] : 0u);
    float slabY = top ? 0.5 : 0.0;
    float stepY = top ? 0.0 : 0.5;
    return packShape(vec3(0.0, slabY, 0.0), vec3(1.0, slabY + 0.5, 1.0), vec3(s.x, stepY, s.y), vec3(s.z, stepY + 0.5, s.w));
}

/*
 * 階段の内角: ハーフ + 段の半分 + 段の 1/4。k = 上下 x 4 + 段の欠けた象限 (北西・北東・南東・南西)
 * 直線で近似すると欠けた象限の反対側の 1/4 が空き、角の階段で光が抜けた
 * 段の半分は欠けた象限と反対の北か南の半分、1/4 は欠けた象限の東西の隣 (象限の番号の bit 0 を反転)
 */
uvec4 stairInnerShape(int k, out uint faces) {
    bool top = k >= 4;
    int q = k & 3;
    vec4 h = STAIR_STEP_XZ[q >= 2 ? 0 : 2];
    vec4 s = STAIR_STEP_XZ[4 + (q ^ 1)];
    // 段が欠けた象限と反対側の 2 面は、ハーフと段で全面が埋まる
    faces = (top ? SHAPE_FACE_UP : SHAPE_FACE_DOWN) | (q >= 2 ? SHAPE_FACE_NORTH : SHAPE_FACE_SOUTH)
          | (q == 0 || q == 3 ? SHAPE_FACE_EAST : SHAPE_FACE_WEST);
    float slabY = top ? 0.5 : 0.0;
    float stepY = top ? 0.0 : 0.5;
    return uvec4(packBox(vec3(0.0, slabY, 0.0), vec3(1.0, slabY + 0.5, 1.0)),
                 packBox(vec3(h.x, stepY, h.y), vec3(h.z, stepY + 0.5, h.w)),
                 packBox(vec3(s.x, stepY, s.y), vec3(s.z, stepY + 0.5, s.w)),
                  SHAPE_NO_BOX);
}

// ドア・トラップドアの板 (厚さ 3/16)。side = 0-3 で北・東・南・西の縦の板、4 で下、5 で上の横の板
uvec4 panelShape(int side, out uint faces) {
    const float t = PANEL_THICKNESS;
    vec3 bmin = vec3(0.0), bmax = vec3(1.0);
    if (side == 0) bmax.z = t;
    else if (side == 1) bmin.x = 1.0 - t;
    else if (side == 2) bmin.z = 1.0 - t;
    else if (side == 3) bmax.x = t;
    else if (side == 4) bmax.y = t;
    else bmin.y = 1.0 - t;
    faces = side < 4 ? SHAPE_SIDE_FACES[side] : (side == 4 ? SHAPE_FACE_DOWN : SHAPE_FACE_UP);
    return packSingleBox(bmin, bmax);
}

uvec4 shapeStatic(int i, out uint faces) {
    // 同じ遮蔽形状を反射用の ID にも入れる。トレース内に状態の復号を展開すると、反射パスの NVIDIA の最適化が打ち切られる
    i = reflectorPanelBaseId(i + 300) - 300;
    /*
     * 積もった雪は層の数 x 1/8 の高さ。層の数によらず 1/4 の箱にすると、自然に積もる 1 層 (1/8) では見えている面が
     * 箱の中に埋まる。面から少し浮かせたレイ (GI・反射・ブロックライトの影) が隣の雪の箱の側面に当たり、
     * 近い距離 (浮かせる量が 1/8 に届かない範囲) でだけブロックの継ぎ目に線が出る
     */
    faces = SHAPE_FACE_DOWN;
    if (i == BLOCK_SNOW_LAYER - 300) return packSingleBox(vec3(0.0), vec3(1.0, 0.125, 1.0));
    if (i >= BLOCK_SNOW_LAYER_2 - 300 && i <= BLOCK_SNOW_LAYER_8 - 300) {
        if (i == BLOCK_SNOW_LAYER_8 - 300) faces = SHAPE_FACE_ALL;
        return packSingleBox(vec3(0.0), vec3(1.0, float(i + 300 - BLOCK_SNOW_LAYER) / 8.0, 1.0));
    }
    if (i >= BLOCK_STAIRS_FIRST - 300 && i <= BLOCK_STAIRS_LAST - 300) return stairShape(i - (BLOCK_STAIRS_FIRST - 300), faces);
    if (i >= BLOCK_STAIRS_INNER_FIRST - 300 && i <= BLOCK_STAIRS_INNER_LAST - 300) return stairInnerShape(i - (BLOCK_STAIRS_INNER_FIRST - 300), faces);
    if (i >= BLOCK_PANEL_OPEN_FIRST - 300 && i < BLOCK_PANEL_OPEN_FIRST - 300 + 4) return panelShape(i - (BLOCK_PANEL_OPEN_FIRST - 300), faces);
    if (i >= BLOCK_PANEL_CLOSED_FIRST - 300 && i <= BLOCK_PANEL_CLOSED_LAST - 300) return panelShape(i - (BLOCK_PANEL_CLOSED_FIRST - 300), faces);
    // 腕はフェンスが上下 2 本の横木 (6/16-15/16)、塀は低い腕 14/16 と高い腕 16/16 の間、鉄格子は柱と同じ太さの板 (中は棒の並び)
    faces = 0u;
    if (i >= BLOCK_FENCE_FIRST - 300 && i < BLOCK_FENCE_FIRST - 300 + 16) return connectedShape(i - (BLOCK_FENCE_FIRST - 300), 0.125, 0.0625, 0.375, 0.9375, false);
    if (i >= BLOCK_WALL_FIRST - 300 && i < BLOCK_WALL_FIRST - 300 + 16) return connectedShape(i - (BLOCK_WALL_FIRST - 300), 0.25, 0.1875, 0.0, 0.9375, false);
    if (i >= BLOCK_PANE_BARS_FIRST - 300 && i < BLOCK_PANE_BARS_FIRST - 300 + 16) return connectedShape(i - (BLOCK_PANE_BARS_FIRST - 300), 0.0625, 0.0625, 0.0, 1.0, true);
    switch (i) {
        case BLOCK_SLAB_BOTTOM - 300:
            faces = SHAPE_FACE_DOWN;
            return packSingleBox(vec3(0.0), vec3(1.0, 0.5, 1.0));
        case BLOCK_SLAB_TOP - 300:
            faces = SHAPE_FACE_UP;
            return packSingleBox(vec3(0.0, 0.5, 0.0), vec3(1.0));
        case BLOCK_LOW - 300:
            faces = SHAPE_FACE_DOWN;
            return packSingleBox(vec3(0.0), vec3(1.0, 0.5625, 1.0));
    }
    faces = SHAPE_FACE_ALL;
    return packSingleBox(vec3(0.0), vec3(1.0));
}

/*
 * 色ガラスの透過率。染料の色をそのまま線形化すると赤や青の主成分でも 0.4-0.5 しか通さず、色ガラス越しの光が暗く濁った
 * 主成分を STAINED_GLASS_PEAK に揃える (明るさの下限 0.5 で割るので黒・灰のガラスは暗いまま)
 */
const float STAINED_GLASS_PEAK = 0.85;

vec3 stainedGlassTransmittance(vec3 dye) {
    vec3 c = srgbToLinear(mix(dye, vec3(1.0), 0.15));
    return c * (STAINED_GLASS_PEAK / max(maxOf(c), 0.5));
}

// 半透明ブロックの透過色 (index = ブロック ID - 200)。rgb = 線形の透過率, a = 散乱で失う割合
#if GLASS_MATERIAL > 0
vec4 tintStaticBase(int i) {
#else
vec4 tintStatic(int i) {
#endif
    if (i >= 10 && i < 26) return vec4(stainedGlassTransmittance(dyeSrgb(i - 10)), 0.1);
    if (i >= 30 && i < 46) return vec4(stainedGlassTransmittance(dyeSrgb(i - 30)), 0.1);
    switch (i) {
        case BLOCK_WATER - 200:        return vec4(srgbToLinear(vec3(0.80, 0.92, 1.0)), 0.05);
        case BLOCK_ICE - 200:          return vec4(srgbToLinear(vec3(0.85, 0.93, 1.0)), 0.1);
        case BLOCK_GLASS - 200:        return vec4(vec3(0.95), 0.02);
        case BLOCK_GLASS_PANE - 200:   return vec4(vec3(0.95), 0.02);
        case BLOCK_SLIME - 200:        return vec4(srgbToLinear(vec3(0.55, 0.90, 0.45)), 0.2);
        case BLOCK_HONEY - 200:        return vec4(srgbToLinear(vec3(1.0, 0.70, 0.20)), 0.2);
        case BLOCK_TINTED_GLASS - 200: return vec4(srgbToLinear(vec3(0.15, 0.12, 0.18)), 0.8);
    }
    return vec4(vec3(1.0), 0.0);
}

#if GLASS_MATERIAL > 0 && GLASS_STAINED_COLOR_SOURCE == 0
vec3 stainedGlassSettingSrgb(int color) {
    const vec3 palette[16] = vec3[16](
        vec3(GLASS_DYE_WHITE_R, GLASS_DYE_WHITE_G, GLASS_DYE_WHITE_B),
        vec3(GLASS_DYE_ORANGE_R, GLASS_DYE_ORANGE_G, GLASS_DYE_ORANGE_B),
        vec3(GLASS_DYE_MAGENTA_R, GLASS_DYE_MAGENTA_G, GLASS_DYE_MAGENTA_B),
        vec3(GLASS_DYE_LIGHT_BLUE_R, GLASS_DYE_LIGHT_BLUE_G, GLASS_DYE_LIGHT_BLUE_B),
        vec3(GLASS_DYE_YELLOW_R, GLASS_DYE_YELLOW_G, GLASS_DYE_YELLOW_B),
        vec3(GLASS_DYE_LIME_R, GLASS_DYE_LIME_G, GLASS_DYE_LIME_B),
        vec3(GLASS_DYE_PINK_R, GLASS_DYE_PINK_G, GLASS_DYE_PINK_B),
        vec3(GLASS_DYE_GRAY_R, GLASS_DYE_GRAY_G, GLASS_DYE_GRAY_B),
        vec3(GLASS_DYE_LIGHT_GRAY_R, GLASS_DYE_LIGHT_GRAY_G, GLASS_DYE_LIGHT_GRAY_B),
        vec3(GLASS_DYE_CYAN_R, GLASS_DYE_CYAN_G, GLASS_DYE_CYAN_B),
        vec3(GLASS_DYE_PURPLE_R, GLASS_DYE_PURPLE_G, GLASS_DYE_PURPLE_B),
        vec3(GLASS_DYE_BLUE_R, GLASS_DYE_BLUE_G, GLASS_DYE_BLUE_B),
        vec3(GLASS_DYE_BROWN_R, GLASS_DYE_BROWN_G, GLASS_DYE_BROWN_B),
        vec3(GLASS_DYE_GREEN_R, GLASS_DYE_GREEN_G, GLASS_DYE_GREEN_B),
        vec3(GLASS_DYE_RED_R, GLASS_DYE_RED_G, GLASS_DYE_RED_B),
        vec3(GLASS_DYE_BLACK_R, GLASS_DYE_BLACK_G, GLASS_DYE_BLACK_B)
    );
    return palette[color];
}
#endif

#if GLASS_MATERIAL > 0
vec3 opticalGlassCellTint(vec4 tint, float density) {
    vec3 base = min(applySaturation(tint.rgb * (1.0 - tint.a), LIGHT_TRANSLUCENT_TINT_SATURATION), 1.0);
    base = COLORED_SHADOW_TRANSMITTANCE(base);
    // 密度は透過率を混ぜず、Beer-Lambert の吸収係数だけに掛ける
    return pow(max(base, vec3(EPS)), vec3(density));
}

vec4 tintStatic(int i) {
    vec4 t = tintStaticBase(i);
    int id = i + BLOCK_WATER;
    int color = stainedGlassColorIndex(id);
    if (color >= 0) {
#if GLASS_STAINED_COLOR_SOURCE == 0
        t.rgb = stainedGlassTransmittance(stainedGlassSettingSrgb(color));
#endif
        t.rgb = opticalGlassCellTint(t, GLASS_STAINED_DENSITY);
    } else if (isOpticalGlassBlock(id)) {
        t.rgb = opticalGlassCellTint(t, 1.0);
    } else {
        return t;
    }
    // 負の a は既に散乱と彩度を含む 1 ブロックの透過率。レイのループ内で ID の範囲を判定し直さない
    t.a = -t.a;
    return t;
}
#endif

#endif
