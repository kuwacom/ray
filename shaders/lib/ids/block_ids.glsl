/*
 * ブロック ID (block.properties と同じ表から生成する)
 * tools/gen_block_properties.py が生成する (光源以外は同スクリプトの BLOCKS、光源は tools/id_tables.py)。手で編集しない
 *
 * 番号帯
 *   1        : 未登録の固体 (mc_Entity.x = -1 をボクセルではこれに置き換える)
 *   10-19    : マテリアルのヒント付き固体 (完全遮蔽)
 *   20-35    : 彩釉テラコッタ (完全遮蔽。扱いは BLOCK_GLOSSY と同じ)
 *   100-129  : 遮蔽しない植物・小物
 *   130-178  : 染めた小物 (カーペット・旗・火のないロウソク。扱いは BLOCK_NON_OCCLUDING と同じ)
 *   200-299  : 半透明 (透過色テーブル index = id - 200)
 *   300-399  : 部分形状 (形状テーブル index = id - 300)
 *   400-432  : 染めたブロックエンティティ (ベッド・シュルカーボックス。blockEntityId でだけ来る)
 *   433      : 水たまりを溜めない小物の描画用 ID (遮蔽は 106 と同じ)
 *   436-439  : 開いた木のトラップドアの描画用 ID (遮蔽は 302-305 と同じ)
 *   440-499  : 反射する部分形状 (材質と形状の対応は reflector_ids.glsl)
 *   1001-1255: 光源 (光源インデックス = id - 1000, lib/ids/light_ids.glsl)
 *   1257-1895: 光源の東・南・西と吊りランタン (id - 1000 の下位 8 bit が光源インデックス)
 *   1900-1921: 光源の形と向き (色と強さは元の光源番号)
 *   2000-4095: 色の付いた固体 (完全遮蔽。上の帯に無いブロックを平均の色ごとにまとめたもの。色は lib/ids/block_albedo.glsl)
 * ボクセルには下位 12bit しか入らないので 4095 を超える ID は作らない
 */
#ifndef IDS_BLOCK_IDS_GLSL
#define IDS_BLOCK_IDS_GLSL

//@include "/lib/settings/surface.glsl"

const int BLOCK_AIR = 0;
const int BLOCK_SOLID = 1;

const int BLOCK_METAL = 10;
const int BLOCK_GLOSSY = 11;
const int BLOCK_SNOW = 12;
// 光らないが鮮やかな鉱物ブロック (DECORATIVE_BLOCK_LIGHTS で発光・光源にする。光源インデックスは LIGHT_DECOR_FIRST から同じ順)
const int BLOCK_DECOR_LAPIS = 13;
const int BLOCK_DECOR_EMERALD = 14;
const int BLOCK_DECOR_DIAMOND = 15;
const int BLOCK_DECOR_GOLD = 16;
const int BLOCK_DECOR_REDSTONE = 17;
const int BLOCK_DECOR_AMETHYST = 18; // アメジストブロック・芽生えたアメジスト
// 20-35: 彩釉テラコッタ。質感・遮蔽は BLOCK_GLOSSY と同じで、反射率の設定 (ALBEDO_TERRACOTTA_STRENGTH) を掛けるために分ける
const int BLOCK_GLAZED_TERRACOTTA = 20;   // 20-35 (色の順は BLOCK_STAINED_GLASS と同じ)
const int BLOCK_GLAZED_LAST = 35;

const int BLOCK_PLANT_SHORT = 100;      // 草・花・苗木 (根元固定で揺れる)
const int BLOCK_PLANT_TALL_LOWER = 101; // 2 ブロックの植物の下半分
const int BLOCK_PLANT_TALL_UPPER = 102; // 2 ブロックの植物の上半分
const int BLOCK_LEAVES = 103;
const int BLOCK_VINES = 104;
const int BLOCK_CROPS = 105;
const int BLOCK_NON_OCCLUDING = 106;    // レール・ボタン等 (揺れない)
const int BLOCK_COBWEB = 107;
const int BLOCK_LILY_PAD = 108;
const int BLOCK_CANE = 109;             // サトウキビ・竹
const int BLOCK_SEAGRASS = 110;         // 海草 (井桁)
const int BLOCK_KELP = 111;             // コンブ (十字)
// 130-178: 染めた小物。質感・遮蔽・揺れは BLOCK_NON_OCCLUDING と同じで、反射率の設定 (ALBEDO_*_STRENGTH) を掛けるために分ける
const int BLOCK_CARPET = 130;             // 130-145 カーペット (色の順は BLOCK_STAINED_GLASS と同じ)
const int BLOCK_BANNER = 146;             // 146-161 旗・壁の旗 (同順)
const int BLOCK_CANDLE = 162;             // 火の付いていないロウソク。163-178 は色付き (同順)
const int BLOCK_DYED_LAST = 178;
const int BLOCK_CORAL = 180;            // サンゴ (十字)。サンゴブロックとは別
const int BLOCK_CORAL_FAN = 181;        // 床のサンゴのファン
const int BLOCK_CORAL_WALL_FAN_FIRST = 182; // 182-185 = 壁のファン (北・東・南・西)

const int BLOCK_WATER = 200;
const int BLOCK_ICE = 201;
const int BLOCK_GLASS = 202;
const int BLOCK_GLASS_PANE = 203;
const int BLOCK_SLIME = 204;
const int BLOCK_HONEY = 205;
const int BLOCK_TINTED_GLASS = 206;
const int BLOCK_WATER_FLOWING = 207;      // 上面が水源より低い流れる水。頂点で BLOCK_WATER に戻し、ボクセルには印だけ残す
const int BLOCK_STAINED_GLASS = 210;      // 210-225 (white, orange, magenta, light_blue, yellow, lime, pink, gray, light_gray, cyan, purple, blue, brown, green, red, black)
const int BLOCK_STAINED_GLASS_PANE = 230; // 230-245 (同順)

const int BLOCK_SLAB_BOTTOM = 300;
const int BLOCK_SLAB_TOP = 301;
const int BLOCK_PANEL_OPEN_FIRST = 302; // 302-305 = 開いたドア・トラップドア (厚さ 3/16 の縦の板が北・東・南・西の側)
const int BLOCK_LOW = 307;              // 石切台等の背の低いブロック
const int BLOCK_SNOW_LAYER = 308;       // 積もった雪 1 層 (高さ 1/8)
const int BLOCK_SNOW_LAYER_2 = 310;     // 310-316 = 積もった雪 2-8 層 (層の数 = ID - 308)
const int BLOCK_SNOW_LAYER_8 = 316;
const int BLOCK_STAIRS_FIRST = 320;     // 320-335 = 階段 (向き x 上下 x 外角の 16 通り。形は lib/light/light_table.glsl)
const int BLOCK_STAIRS_LAST = 335;
const int BLOCK_FENCE_FIRST = 336;      // 336-351 = フェンス (接続の向き 16 通り: 北 1 東 2 南 4 西 8 の和。形は lib/light/light_table.glsl)
const int BLOCK_WALL_FIRST = 352;       // 352-367 = 塀 (同じ接続の 16 通り)
const int BLOCK_PANE_BARS_FIRST = 368;  // 368-383 = 鉄格子 (同じ接続の 16 通り)
const int BLOCK_STAIRS_INNER_FIRST = 384; // 384-391 = 階段の内角 (上下 x 欠けた 1/4 の象限 北西・北東・南東・南西)
const int BLOCK_STAIRS_INNER_LAST = 391;
const int BLOCK_PANEL_CLOSED_FIRST = 392; // 392-397 = 閉じたドア (板が北・東・南・西の側) と閉じたトラップドア (下・上)
const int BLOCK_PANEL_CLOSED_LAST = 397;

// 400-432: 染めたブロックエンティティ (地形の面を持たず、blockEntityId でだけ来る)。反射率の設定 (ALBEDO_*_STRENGTH) を掛けるために分ける
const int BLOCK_BED = 400;                // 400-415 ベッド (色の順は BLOCK_STAINED_GLASS と同じ)
const int BLOCK_SHULKER_BOX = 416;        // 染めていないシュルカーボックス。417-432 は色付き (同順)
const int BLOCK_DYED_ENTITY_LAST = 432;

const int BLOCK_PUDDLE_SMALL_PROP = 433;  // 水たまりを溜めない小物 (遮蔽は 106 と同じ)
const int BLOCK_TRAPDOOR_OPEN_FIRST = 436; // 436-439 = 開いた木のトラップドア (板の側)

const int BLOCK_LIGHT_BASE = 1000;      // 1001-1255 が光源 (光源インデックス = id - 1000)
const int BLOCK_LIGHT_FACING_STRIDE = 256; // 向きのある光源は 1000 + 256 x 向き (1 東 2 南 3 西) + 光源インデックス
const int BLOCK_LIGHT_LAST = 1895;      // 光源の ID の上限 (向きのある光源の西)

const int BLOCK_COLOR_FIRST = 2000;     // 2000 以降は色の付いた固体 (マテリアル・遮蔽は BLOCK_SOLID と同じ)

const int BLOCK_METAL_PROP = 42;        // マテリアルだけ金属で、鏡面を箱として扱わない小物
const int METAL_GATE_STRIDE = 4096;     // 一部だけ金属の ID = 元の ID + 判定の番号 x この値 (ブロック・アイテム)
const int METAL_GATE_ALL = 1;
const int METAL_GATE_GRAY = 2;
const int METAL_GATE_COOL = 3;
const int METAL_GATE_RAIL = 4;
const int METAL_GATE_GOLD = 5;
const int METAL_GATE_COPPER = 6;
const int METAL_GATE_NETHERITE = 7;
const int METAL_GATE_GEM = 8;

const int BLOCK_LIGHT_MODEL_LANTERN_HANGING = 1261;
const int BLOCK_LIGHT_MODEL_SOUL_LANTERN_HANGING = 1262;
const int BLOCK_LIGHT_MODEL_COPPER_LANTERN_HANGING = 1263;
const int BLOCK_LIGHT_MODEL_NETHER_PORTAL_Z = 1310;
const int BLOCK_LIGHT_MODEL_END_ROD_DOWN = 1900;
const int BLOCK_LIGHT_MODEL_END_ROD_NORTH = 1901;
const int BLOCK_LIGHT_MODEL_END_ROD_EAST = 1902;
const int BLOCK_LIGHT_MODEL_END_ROD_SOUTH = 1903;
const int BLOCK_LIGHT_MODEL_END_ROD_WEST = 1904;
const int BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH = 1906;
const int BLOCK_LIGHT_MODEL_TORCH_WALL_EAST = 1907;
const int BLOCK_LIGHT_MODEL_TORCH_WALL_SOUTH = 1908;
const int BLOCK_LIGHT_MODEL_TORCH_WALL_WEST = 1909;
const int BLOCK_LIGHT_MODEL_SOUL_TORCH_WALL_NORTH = 1910;
const int BLOCK_LIGHT_MODEL_SOUL_TORCH_WALL_EAST = 1911;
const int BLOCK_LIGHT_MODEL_SOUL_TORCH_WALL_SOUTH = 1912;
const int BLOCK_LIGHT_MODEL_SOUL_TORCH_WALL_WEST = 1913;
const int BLOCK_LIGHT_MODEL_REDSTONE_TORCH_WALL_NORTH = 1914;
const int BLOCK_LIGHT_MODEL_REDSTONE_TORCH_WALL_EAST = 1915;
const int BLOCK_LIGHT_MODEL_REDSTONE_TORCH_WALL_SOUTH = 1916;
const int BLOCK_LIGHT_MODEL_REDSTONE_TORCH_WALL_WEST = 1917;
const int BLOCK_LIGHT_MODEL_COPPER_TORCH_WALL_NORTH = 1918;
const int BLOCK_LIGHT_MODEL_COPPER_TORCH_WALL_EAST = 1919;
const int BLOCK_LIGHT_MODEL_COPPER_TORCH_WALL_SOUTH = 1920;
const int BLOCK_LIGHT_MODEL_COPPER_TORCH_WALL_WEST = 1921;
const int BLOCK_LIGHT_MODEL_LAST = 1921;
// バニラの側面マスクの窓の大きさ。光源の評価ごとに SSBO を引かずに済むように固定する
const vec2 LANTERN_WINDOW_UV_SIZE = vec2(169.0, 183.0) / 255.0;

int blockLightModelBaseId(int id) {
    if (id >= BLOCK_LIGHT_MODEL_END_ROD_DOWN && id <= BLOCK_LIGHT_MODEL_END_ROD_WEST) return 1018;
    if (id >= BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH && id <= BLOCK_LIGHT_MODEL_COPPER_TORCH_WALL_WEST) return 1001 + (id - BLOCK_LIGHT_MODEL_TORCH_WALL_NORTH) / 4;
    return id;
}

bool isSeagrassOrKelp(int id) { return uint(id - BLOCK_SEAGRASS) <= uint(BLOCK_KELP - BLOCK_SEAGRASS); }
#if defined RAIN_PUDDLES && RAIN_WET_MODE == 1 && (defined GBUF_TERRAIN || defined PUDDLE_REFLECT_PASS || (defined PUDDLE_REFLECT_MARK && defined PUDDLE_CAUSTICS))

// 色の付いた固体 (2000 番台) の種類。0 = その他 (種類の混ざった ID も 0)
const int COLOR_KIND_CONCRETE = 1; // コンクリート・コンクリートパウダー
const int COLOR_KIND_WOOL = 2; // 羊毛
const int COLOR_KIND_TERRACOTTA = 3; // テラコッタ (彩釉テラコッタは BLOCK_GLAZED_TERRACOTTA)
const int COLOR_KIND_PERMEABLE = 4; // 水が染み込む地面 (砂・砂利・草)
const int COLOR_KIND_SOIL = 5; // 土 (水たまりが泥で濁る)
const int COLOR_KIND_PLANKS = 6; // 板材 (板の隙間に水が抜ける)
const int COLOR_KIND_MASONRY = 7; // 石畳・煉瓦 (目地に水が抜ける)
const uint BLOCK_COLOR_KINDS[36] = uint[36](
    0x03281401u, 0x3FC78FC9u, 0x18002200u, 0x05000000u, 0x38030402u, 0x00E03039u, 0x002C00C9u, 0x00418000u,
    0x00200020u, 0x01200001u, 0x000061F8u, 0x000000F8u, 0x18080000u, 0x03C02E00u, 0x07000006u, 0x20000010u,
    0x0803F020u, 0x00000B00u, 0x00000201u, 0x18001000u, 0x28007800u, 0x19000007u, 0x00080000u, 0x1802B000u,
    0x03680207u, 0x08D80140u, 0x00000031u, 0x00000000u, 0x22600000u, 0x30180181u, 0x00007000u, 0x002181C8u,
    0x00100000u, 0x00181078u, 0x1200E041u, 0x0001000Au
);
int blockColorKind(int id) {
    uint i = uint(id - BLOCK_COLOR_FIRST);
    if (i >= 356u) return 0;
    return int((BLOCK_COLOR_KINDS[i / 10u] >> ((i % 10u) * 3u)) & 7u);
}
#else

// 色の付いた固体 (2000 番台) の種類。0 = その他 (種類の混ざった ID も 0)
const int COLOR_KIND_CONCRETE = 1; // コンクリート・コンクリートパウダー
const int COLOR_KIND_WOOL = 2; // 羊毛
const int COLOR_KIND_TERRACOTTA = 3; // テラコッタ (彩釉テラコッタは BLOCK_GLAZED_TERRACOTTA)
const int COLOR_KIND_PERMEABLE = 4; // 水が染み込む地面 (砂・砂利・草)
const int COLOR_KIND_SOIL = 5; // 土 (水たまりが泥で濁る)
const uint BLOCK_COLOR_KINDS[36] = uint[36](
    0x03281401u, 0x00040009u, 0x18002200u, 0x05000000u, 0x00000402u, 0x00003001u, 0x002C00C9u, 0x00418000u,
    0x00200020u, 0x01200001u, 0x00000000u, 0x000000C0u, 0x18080000u, 0x03002000u, 0x00000000u, 0x20000010u,
    0x08000020u, 0x00000B00u, 0x00000201u, 0x18001000u, 0x28000800u, 0x19000000u, 0x00080000u, 0x1802B000u,
    0x03680200u, 0x08000140u, 0x00000001u, 0x00000000u, 0x22600000u, 0x00000001u, 0x00000000u, 0x00218008u,
    0x00100000u, 0x00001040u, 0x12008041u, 0x0001000Au
);
int blockColorKind(int id) {
    uint i = uint(id - BLOCK_COLOR_FIRST);
    if (i >= 356u) return 0;
    return int((BLOCK_COLOR_KINDS[i / 10u] >> ((i % 10u) * 3u)) & 7u);
}
#endif

#endif
