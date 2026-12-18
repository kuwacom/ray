"""
ID と光源の表から、シェーダー側の ID の定数・properties・光源のデータを生成する

    shaders/block.properties, item.properties, entity.properties
    shaders/lib/ids/block_ids.glsl, light_ids.glsl, entity_ids.glsl, block_albedo.glsl
    shaders/lib/light/light_table_data.glsl, light_mask_data.glsl, reflector_map_data.glsl

正本は、光源・エンティティ・ID の定数が tools/id_tables.py、光源でないブロックの表 (BLOCKS) がこのスクリプト、
ブロックの色と光源の面の光り方が tools/block_colors.json と tools/light_masks.json (tools/gen_block_colors.py が作る)、
反射体の面の凹凸が tools/reflector_maps.json (tools/gen_reflector_maps.py が作る)
未登録のブロックはボクセルで「完全な固体」として扱われるので、光を通す形のブロックは必ずどこかに載せる。
下の表に載っていないブロックのうち tools/block_colors.json に色のあるものは、色ごとに 2000 番台の ID (色の付いた固体) を振る

使い方
    uv run tools/gen_block_properties.py            # 生成物を書く
    uv run tools/gen_block_properties.py --check    # 生成物が最新か確認する (ずれていれば終了コード 1)
"""

from __future__ import annotations

import itertools
import json
import re
import struct
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from id_tables import (  # noqa: E402
    BLOCK_CONSTS, COLOR_BAND_FIRST, COLOR_BAND_LAST, COLORS, COPPER_PREFIX, ENTITIES, ENTITY_LIGHT_ID_BASE, LIGHT_BLOCK_LAST,
    BARS_FIRST, FACINGS, FENCE_FIRST, WALL_FIRST, LIGHT_ENTITY_FIRST, LIGHT_ENTITY_LAST, LIGHT_FACING_LAST, LIGHT_FACING_STRIDE, LIGHT_ID_BASE, LIGHT_ITEM_FIRST,
    LIGHT_ITEM_LAST, LIGHT_MODEL_STATES, LIGHTS, Light, PANEL_CLOSED_FIRST, PANEL_OPEN_FIRST, STAIRS_FIRST, STAIRS_INNER_FIRST, with_state,
    ENTITY_METAL_BASE, ITEMLESS_METAL_BLOCKS, METAL_ENTITIES, METAL_GATE_STRIDE, METAL_GATES, METAL_ITEMS, METAL_LIGHT_ITEMS,
    PUDDLE_SMALL_PROP, REFLECTORS, TRAPDOOR_OPEN_FIRST, Reflector, metal_blocks,
)
from lib.color import linear_to_srgb, srgb_to_linear  # noqa: E402
from lib.generated import check as generated_check  # noqa: E402
from lib.generated import cli  # noqa: E402
from lib.paths import ROOT, SHADERS  # noqa: E402

BLOCK_COLORS = ROOT / "tools" / "block_colors.json"
LIGHT_MASKS = ROOT / "tools" / "light_masks.json"
REFLECTOR_MAPS = ROOT / "tools" / "reflector_maps.json"
# lib/buffers/block_data.glsl の REFLECTOR_MAP_VEC4S と同じ値
REFLECTOR_MAP_VEC4S = 57
REFLECTOR_MAP_FACET_PARAMS = 54  # 216-219 語: 傾き・明るさ・ローブ幅・明るさの正規化。抜きの前
REFLECTOR_MAP_CHUNK_SIZE = 128

# この刻み (sRGB 8bit) で同じになる色は 1 つの ID にまとめる。照り返しの色にはこれで十分
COLOR_QUANT = 4
# 色の分からない ID (未登録の固体・MOD のブロック) の色。線形 0.3 の灰色
DEFAULT_ALBEDO_SRGB = (149, 149, 149)
# 番号帯ごとに表を分ける (ID がまばらなので 1 本の表にすると無駄が多い)。光源帯は 1000 + 光源インデックス
ALBEDO_BANDS = [(0, 100), (100, 200), (200, 300), (300, 400), (440, 500), (1000, 1256)]

WOODS = ["oak", "spruce", "birch", "jungle", "acacia", "dark_oak", "mangrove", "cherry", "pale_oak", "bamboo", "crimson", "warped"]
# 酸化していない銅ブロックの ID は copper_block (ワックス付きは waxed_copper_block)。"copper" というブロックは無い
COPPER = ["copper_block", "exposed_copper", "weathered_copper", "oxidized_copper"]

SLAB_STAIR_BASES = [
    *WOODS, "bamboo_mosaic", "stone", "cobblestone", "mossy_cobblestone", "stone_brick", "mossy_stone_brick",
    "sandstone", "smooth_sandstone", "red_sandstone", "smooth_red_sandstone", "brick", "mud_brick",
    "nether_brick", "red_nether_brick", "quartz", "smooth_quartz", "purpur", "prismarine", "prismarine_brick",
    "dark_prismarine", "granite", "polished_granite", "diorite", "polished_diorite", "andesite", "polished_andesite",
    "end_stone_brick", "blackstone", "polished_blackstone", "polished_blackstone_brick", "cobbled_deepslate",
    "polished_deepslate", "deepslate_brick", "deepslate_tile", "tuff", "polished_tuff", "tuff_brick", "resin_brick",
    *[f"{p}cut_copper" for p in COPPER_PREFIX], *[f"waxed_{p}cut_copper" for p in COPPER_PREFIX],
]
SLAB_ONLY = ["smooth_stone", "cut_sandstone", "cut_red_sandstone", "petrified_oak"]
WALL_BASES = ["cobblestone", "mossy_cobblestone", "stone_brick", "mossy_stone_brick", "granite", "diorite", "andesite",
              "sandstone", "red_sandstone", "brick", "mud_brick", "prismarine", "nether_brick", "red_nether_brick",
              "end_stone_brick", "blackstone", "polished_blackstone", "polished_blackstone_brick", "cobbled_deepslate",
              "polished_deepslate", "deepslate_brick", "deepslate_tile", "tuff", "polished_tuff", "tuff_brick", "resin_brick"]
DOOR_TRAPDOOR = [*WOODS, "iron", *[f"{p}copper" for p in COPPER_PREFIX], *[f"waxed_{p}copper" for p in COPPER_PREFIX]]


def wood_prefixed(suffix: str, woods=WOODS) -> list[str]:
    return [f"{w}_{suffix}" for w in woods]


def colored(suffix: str) -> list[str]:
    return [f"{c}_{suffix}" for c in COLORS]


STAIR_FACINGS = ["north", "east", "south", "west"]  # 時計回り (上から見て)
STAIR_SHAPES = ["straight", "inner_left", "inner_right", "outer_left", "outer_right"]


def stair_slot(facing: str, shape: str) -> int:
    """0-3 = 直線 (段のある側 N/E/S/W)、4-7 = 外角 (段のある 1/4 が NW/NE/SE/SW)、8-11 = 内角 (段の欠けた 1/4 が NW/NE/SE/SW)"""
    f = STAIR_FACINGS.index(facing)
    if shape == "straight":
        return f
    # facing=north の外角は left = 北西、right = 北東。内角は left が南東、right が南西を欠く。向きを時計回りに 1 つ回すと象限も 1 つ回る
    if shape in ("outer_left", "outer_right"):
        return 4 + (f + (0 if shape == "outer_left" else 1)) % 4
    return 8 + (f + (2 if shape == "inner_left" else 3)) % 4


def stair_entries() -> list[tuple[int, str, list[str]]]:
    out = []
    for h, half in enumerate(["bottom", "top"]):
        for slot in range(12):
            names = [f"{b}_stairs:half={half}:facing={f}:shape={s}"
                     for b in SLAB_STAIR_BASES for f in STAIR_FACINGS for s in STAIR_SHAPES if stair_slot(f, s) == slot]
            # 内角は直線・外角の帯 (320-335) の後ろに空きが無いので別の帯
            bid = STAIRS_FIRST + h * 8 + slot if slot < 8 else STAIRS_INNER_FIRST + h * 4 + slot - 8
            out.append((bid, f"stairs ({half}, shape {slot})", names))
    return out


def door_entries(doors: list[str], traps: list[str]) -> list[tuple[int, str, list[str]]]:
    """ドア・トラップドアを板の位置ごとに分ける。向きの番号は STAIR_FACINGS (時計回り)
    ドアのモデルは全部同じ板 (西の側) を回したもの。閉じると facing の反対、開くと hinge=left は反時計回りに 1 つ、right は時計回りに 1 つ
    開いたトラップドアは facing の反対の側、閉じたトラップドアは half で下か上"""
    open_names: list[list[str]] = [[] for _ in range(4)]
    closed_names: list[list[str]] = [[] for _ in range(6)]
    for f, facing in enumerate(STAIR_FACINGS):
        for name in doors:
            closed_names[(f + 2) % 4] += [f"{name}:facing={facing}:open=false"]
            for hinge, turn in (("left", 3), ("right", 1)):
                open_names[(f + turn) % 4] += [f"{name}:facing={facing}:hinge={hinge}:open=true"]
        open_names[(f + 2) % 4] += [f"{name}:facing={facing}:open=true" for name in traps]
    for k, half in enumerate(["bottom", "top"]):
        closed_names[4 + k] = [f"{name}:half={half}:open=false" for name in traps]
    return ([(PANEL_OPEN_FIRST + s, f"open doors / trapdoors (panel on side {STAIR_FACINGS[s]})", n) for s, n in enumerate(open_names)]
            + [(PANEL_CLOSED_FIRST + s, f"closed doors (panel on side {STAIR_FACINGS[s]})", closed_names[s]) for s in range(4)]
            + [(PANEL_CLOSED_FIRST + 4 + k, f"closed trapdoors ({half})", closed_names[4 + k]) for k, half in enumerate(["bottom", "top"])])


def reflector_entries(r: Reflector) -> list[tuple[int, str, list[str]]]:
    if not r.blocks:
        return []
    label = f"{r.material} reflector ({r.shape})"
    if r.shape.startswith("door_"):
        half = r.shape.split("_")[1]
        names = [with_state(n, f"half={half}") for _, _, n in door_entries(list(r.blocks), [])][:8]
    elif r.shape == "trapdoor":
        names = [n for _, _, n in door_entries([], list(r.blocks)) if n]
    elif r.shape == "plate":
        names = [with_state(list(r.blocks), "power=0"), [f"{n}:power={k}" for n in r.blocks for k in range(1, 16)]]
    else:
        names = [list(r.blocks)]
    return [(r.first + k, label, n) for k, n in enumerate(names)]


def fence_entries() -> list[tuple[int, str, list[str]]]:
    """フェンスに閉じたフェンスゲートを足す。ゲートは facing=north/south で東西に、east/west で南北に渡る
    フェンスの東西 (東 2 + 西 8) と南北 (北 1 + 南 4) の腕と同じ形で近似する。開いたゲートは両端の柱だけなので遮らない扱い"""
    out = connected_entries(FENCE_FIRST, "fences", [*wood_prefixed("fence"), "nether_brick_fence"], ["false", "true"])
    for facings, mask in ((("north", "south"), 10), (("east", "west"), 5)):
        out[mask][2].extend(f"{g}:facing={f}:open=false" for g in wood_prefixed("fence_gate") for f in facings)
    return out


def connected_entries(first: int, label: str, blocks: list[str], arm_values: list[str]) -> list[tuple[int, str, list[str]]]:
    """接続の向きごとに ID を分ける (フェンス・塀・鉄格子)。ID = first + 北 1 東 2 南 4 西 8 の和。
    腕の値は フェンス・鉄格子が true/false、塀が none/low/tall (none と false 以外を接続とする)。
    Iris の状態フィルタは 1 プロパティ 1 値の完全一致なので、組み合わせを全部書く"""
    names_of: list[list[str]] = [[] for _ in range(16)]
    for combo in itertools.product(arm_values, repeat=4):
        mask = sum((v not in ("false", "none")) << i for i, v in enumerate(combo))
        names_of[mask] += [f"{b}:" + ":".join(f"{s}={v}" for s, v in zip(STAIR_FACINGS, combo)) for b in blocks]
    return [(first + m, f"{label} (connection mask {m})", names) for m, names in enumerate(names_of)]


def block_const(name: str) -> int:
    return next(r[3] for r in BLOCK_CONSTS if r[0] == "const" and r[2] == name)


# 染めた小物 (カーペット・旗・火のないロウソク)。もとは BLOCK_NON_OCCLUDING の行にあったものを、反射率の設定を種類ごとに
# 掛けるために分けた。質感と遮蔽は BLOCK_NON_OCCLUDING と同じに扱い、BLOCK_NON_OCCLUDING のボクセルの色は分ける前と同じく
# これらを含めた平均にする (render_albedo_glsl)
DYED_PROPS: list[tuple[int, str, list[str]]] = [
    *[(block_const("BLOCK_CARPET") + i, f"{c} carpet", [f"{c}_carpet"]) for i, c in enumerate(COLORS)],
    *[(block_const("BLOCK_BANNER") + i, f"{c} banner", [f"{c}_banner", f"{c}_wall_banner"]) for i, c in enumerate(COLORS)],
    (block_const("BLOCK_CANDLE"), "unlit candle", ["candle:lit=false"]),
    *[(block_const("BLOCK_CANDLE") + 1 + i, f"unlit {c} candle", [f"{c}_candle:lit=false"]) for i, c in enumerate(COLORS)],
]
if DYED_PROPS[-1][0] != block_const("BLOCK_DYED_LAST"):
    raise SystemExit("BLOCK_DYED_LAST が染めた小物の最後の ID と合わない")
NON_OCCLUDING_ID = block_const("BLOCK_NON_OCCLUDING")
PUDDLE_SMALL_PROPS = [
    "lever", "redstone_wire", "repeater", "comparator", "tripwire", "tripwire_hook",
    "stone_pressure_plate", "polished_blackstone_pressure_plate", *wood_prefixed("pressure_plate"),
]
BUTTONS = ["stone_button", "polished_blackstone_button", *wood_prefixed("button")]

# 彩釉テラコッタ。もとは BLOCK_GLOSSY の行にあったものを、反射率の設定を掛けるために分けた。質感と遮蔽は BLOCK_GLOSSY と同じで、
# BLOCK_GLOSSY のボクセルの色は分ける前と同じく彩釉テラコッタを含めた平均にする (render_albedo_glsl)
GLAZED_PROPS: list[tuple[int, str, list[str]]] = [
    (block_const("BLOCK_GLAZED_TERRACOTTA") + i, f"{c} glazed terracotta", [f"{c}_glazed_terracotta"]) for i, c in enumerate(COLORS)
]
if GLAZED_PROPS[-1][0] != block_const("BLOCK_GLAZED_LAST"):
    raise SystemExit("BLOCK_GLAZED_LAST が彩釉テラコッタの最後の ID と合わない")
GLOSSY_ID = block_const("BLOCK_GLOSSY")

# サンゴブロックは引き続き色付きの固体。小面でできたサンゴだけを分ける
CORALS = [f"{prefix}{kind}_coral" for prefix in ("", "dead_") for kind in ("tube", "brain", "bubble", "fire", "horn")]
CORAL_FANS = [f"{b}_fan" for b in CORALS]
CORAL_WALL_FANS = [f"{b}_wall_fan" for b in CORALS]

# 染めたブロックエンティティ (ベッド・シュルカーボックス)。地形の面が無く、Iris はブロックエンティティを描く間の blockEntityId に
# block.properties の ID を入れる (Iris 1.7 / Oculus も同じ)。どの行にも無いと表に無いブロックエンティティ (-1) として来る
DYED_ENTITY_PROPS: list[tuple[int, str, list[str]]] = [
    *[(block_const("BLOCK_BED") + i, f"{c} bed", [f"{c}_bed"]) for i, c in enumerate(COLORS)],
    (block_const("BLOCK_SHULKER_BOX"), "shulker box", ["shulker_box"]),
    *[(block_const("BLOCK_SHULKER_BOX") + 1 + i, f"{c} shulker box", [f"{c}_shulker_box"]) for i, c in enumerate(COLORS)],
]
if DYED_ENTITY_PROPS[-1][0] != block_const("BLOCK_DYED_ENTITY_LAST"):
    raise SystemExit("BLOCK_DYED_ENTITY_LAST が染めたブロックエンティティの最後の ID と合わない")


# 光源でないブロックの表。光源 (ID 1001-1255) は id_tables.py の LIGHTS
# (ID, コメント, ブロック一覧) の順に並べる
# コメントは .properties にそのまま出るので ASCII で書く (Iris は ISO-8859-1 で読み、UTF-8 の日本語は前処理を壊す)
BLOCKS: list[tuple[int, str, list[str]]] = [
    # 暗い金属 (ネザライト・金床) はアルベドをそのまま F0 にすると黒い鏡になるので、gbuffers が暗さを持ち上げる (lib/surface/material.glsl metalReflectance)
    (10, "metal (material hint)", ["iron_block",
                                     *COPPER, *[f"waxed_{c}" for c in COPPER], *[f"{p}cut_copper" for p in COPPER_PREFIX],
                                     *[f"waxed_{p}cut_copper" for p in COPPER_PREFIX], *[f"{p}chiseled_copper" for p in COPPER_PREFIX],
                                     *[f"waxed_{p}chiseled_copper" for p in COPPER_PREFIX],
                                     *[f"{p}copper_grate" for p in COPPER_PREFIX], *[f"waxed_{p}copper_grate" for p in COPPER_PREFIX]]),
    (11, "polished stone / minerals", ["quartz_block", "smooth_quartz", "quartz_bricks",
                            "polished_granite", "polished_diorite", "polished_andesite", "polished_deepslate", "polished_blackstone",
                            "polished_tuff", "polished_basalt", "packed_ice", "blue_ice", "obsidian"]),
    (12, "snow", ["snow_block", "powder_snow"]),
    # 光らないが鮮やかな鉱物ブロック。DECORATIVE_BLOCK_LIGHTS で発光・光源にできる (OFF では元のマテリアル, lib/ids/id_decode.glsl)
    (13, "decorative: lapis (glossy)", ["lapis_block"]),
    (14, "decorative: emerald (glossy)", ["emerald_block"]),
    (15, "decorative: diamond (glossy)", ["diamond_block"]),
    (16, "decorative: gold (metal)", ["gold_block"]),
    (17, "decorative: redstone", ["redstone_block"]),
    (18, "decorative: amethyst", ["amethyst_block", "budding_amethyst"]),
    *GLAZED_PROPS,
    (block_const("BLOCK_METAL_PROP"), "metal props without full cubes", ["anvil", "chipped_anvil", "damaged_anvil", "heavy_core"]),

    (100, "short plants (wave with fixed root)", ["short_grass", "grass", "fern", "dead_bush", "dandelion", "poppy", "blue_orchid", "allium",
                                         "azure_bluet", "red_tulip", "orange_tulip", "white_tulip", "pink_tulip", "oxeye_daisy",
                                         "cornflower", "lily_of_the_valley", "wither_rose", "torchflower", "closed_eyeblossom",
                                         "pink_petals", "wildflowers", "short_dry_grass", "tall_dry_grass", "bush",
                                         "cactus_flower", "oak_sapling", "spruce_sapling", "birch_sapling", "jungle_sapling",
                                         "acacia_sapling", "dark_oak_sapling", "cherry_sapling", "pale_oak_sapling", "mangrove_propagule",
                                         "brown_mushroom", "red_mushroom", "crimson_fungus", "warped_fungus", "crimson_roots",
                                         "warped_roots", "nether_sprouts", "sweet_berry_bush", "small_dripleaf", "leaf_litter"]),
    (101, "lower half of two-block plants", with_state(["tall_grass", "large_fern", "sunflower", "lilac", "rose_bush", "peony", "pitcher_plant"], "half=lower")),
    (102, "upper half of two-block plants", with_state(["tall_grass", "large_fern", "sunflower", "lilac", "rose_bush", "peony", "pitcher_plant"], "half=upper")),
    (103, "leaves", wood_prefixed("leaves", ["oak", "spruce", "birch", "jungle", "acacia", "dark_oak", "mangrove", "cherry", "pale_oak", "azalea"]) + ["flowering_azalea_leaves"]),
    (104, "vines / hanging plants", ["vine", "weeping_vines", "weeping_vines_plant", "twisting_vines", "twisting_vines_plant",
                              "cave_vines:berries=false", "cave_vines_plant:berries=false", "hanging_roots", "pale_hanging_moss",
                              "spore_blossom", "sculk_vein"]),
    (105, "crops", ["wheat", "carrots", "potatoes", "beetroots", "melon_stem", "pumpkin_stem", "attached_melon_stem",
                 "attached_pumpkin_stem", "torchflower_crop", "pitcher_crop", "nether_wart"]),
    (106, "small props that do not block light", ["rail", "powered_rail", "detector_rail", "activator_rail", *PUDDLE_SMALL_PROPS, *BUTTONS,
                         "ladder", "scaffolding", "chain", "iron_chain",
                         *[f"{p}copper_chain" for p in COPPER_PREFIX], *[f"waxed_{p}copper_chain" for p in COPPER_PREFIX],
                         *[f"{p}lightning_rod" for p in COPPER_PREFIX], *[f"waxed_{p}lightning_rod" for p in COPPER_PREFIX],
                         "pointed_dripstone", "turtle_egg", "frogspawn", "sea_pickle:waterlogged=false", "moss_carpet",
                         "pale_moss_carpet", "flower_pot", "bell", "redstone_torch:lit=false", "redstone_wall_torch:lit=false",
                         "light_weighted_pressure_plate", "heavy_weighted_pressure_plate",
                         *wood_prefixed("sign"), *wood_prefixed("wall_sign"), *wood_prefixed("hanging_sign"),
                         *wood_prefixed("wall_hanging_sign"),
                         *with_state(wood_prefixed("fence_gate"), "open=true"),
                         "end_portal_frame:eye=false", "big_dripleaf", "big_dripleaf_stem",
                         "campfire:lit=false", "soul_campfire:lit=false"]),
    (107, "cobweb", ["cobweb"]),
    (108, "lily pad", ["lily_pad"]),
    (109, "sugar cane / bamboo", ["sugar_cane", "bamboo", "bamboo_sapling"]),
    (block_const("BLOCK_SEAGRASS"), "seagrass", ["seagrass", "tall_seagrass"]),
    (block_const("BLOCK_KELP"), "kelp", ["kelp", "kelp_plant"]),
    *DYED_PROPS,
    (block_const("BLOCK_CORAL"), "coral plants", CORALS),
    (block_const("BLOCK_CORAL_FAN"), "coral fans", CORAL_FANS),
    *[(block_const("BLOCK_CORAL_WALL_FAN_FIRST") + i, f"coral wall fans ({facing})",
       with_state(CORAL_WALL_FANS, f"facing={facing}")) for i, facing in enumerate(FACINGS)],

    # 水の level は 0 が水源、1-7 が流れる水 (上面が低い)、8 以上が落ちる水 (上面は水源と同じ)
    (200, "water", ["water:level=0", *[f"water:level={k}" for k in range(8, 16)], "bubble_column"]),
    (207, "flowing water", [f"water:level={k}" for k in range(1, 8)]),
    (201, "ice", ["ice", "frosted_ice"]),
    (202, "glass", ["glass"]),
    (203, "glass pane", ["glass_pane"]),
    (204, "slime block", ["slime_block"]),
    (205, "honey block", ["honey_block"]),
    (206, "tinted glass", ["tinted_glass"]),
    *[(210 + i, f"{c} stained glass", [f"{c}_stained_glass"]) for i, c in enumerate(COLORS)],
    *[(230 + i, f"{c} stained glass pane", [f"{c}_stained_glass_pane"]) for i, c in enumerate(COLORS)],

    (300, "bottom slabs", with_state([f"{b}_slab" for b in SLAB_STAIR_BASES + SLAB_ONLY], "type=bottom")),
    (301, "top slabs", with_state([f"{b}_slab" for b in SLAB_STAIR_BASES + SLAB_ONLY], "type=top")),
    (307, "low blocks", ["stonecutter", "daylight_detector", "lectern", "composter", "farmland", "dirt_path", "sculk_shrieker"]),
    # 積もった雪は層の数で高さが違う (1 層 = 1/8)。遮蔽の形を高さに合わせるため層ごとに分ける (308 = 1 層, 310-316 = 2-8 層)
    (308, "snow layers (1)", ["snow:layers=1"]),
    *[(308 + k, f"snow layers ({k})", [f"snow:layers={k}"]) for k in range(2, 9)],
    *door_entries([f"{w}_door" for w in DOOR_TRAPDOOR], [f"{w}_trapdoor" for w in DOOR_TRAPDOOR]),
    *stair_entries(),
    *fence_entries(),
    *connected_entries(WALL_FIRST, "walls", [f"{b}_wall" for b in WALL_BASES], ["none", "low", "tall"]),
    *connected_entries(BARS_FIRST, "bars (panes other than glass)",
                       ["iron_bars", *[f"{p}copper_bars" for p in COPPER_PREFIX], *[f"waxed_{p}copper_bars" for p in COPPER_PREFIX]],
                       ["false", "true"]),
    *DYED_ENTITY_PROPS,
]

# 固体などの共有 ID から形・材質の異なる反射体だけを分ける。既存の光源 ID はそのまま使う
REFLECTOR_ENTRIES = [entry for r in REFLECTORS for entry in reflector_entries(r)]
REFLECTOR_BLOCK_NAMES = {n.split(":")[0] for _, _, names in REFLECTOR_ENTRIES for n in names}
BLOCKS = [(bid, label, [n for n in names if n.split(":")[0] not in REFLECTOR_BLOCK_NAMES]) for bid, label, names in BLOCKS]
BLOCKS += REFLECTOR_ENTRIES


HEADER = """#
# Ray {kind}.properties
# Generated by tools/gen_block_properties.py. Do not edit by hand (ID ranges: shaders/lib/ids/*.glsl)
# Keep this file ASCII only: Iris reads .properties as ISO-8859-1 and non-ASCII bytes break its preprocessor
#
"""


def render(kind: str, entries: list[tuple[int, str, list[str]]], metal: dict[str, list[str]] | None = None,
           metal_items: dict[str, list[str]] | None = None) -> str:
    """metal: 一部だけ金属の名前 (判定ごと)。元の ID の行から外し、ID + 判定の番号 x METAL_GATE_STRIDE の行へ出す
    metal_items: 元の ID を持たないアイテム。ID = 判定の番号 x METAL_GATE_STRIDE の行へ出す"""
    gate_of = {n: i + 1 for i, g in enumerate(METAL_GATES) for n in (metal or {}).get(g, [])}
    lines = [HEADER.format(kind=kind)]
    seen: dict[str, int] = {}
    registered: set[str] = set()
    for bid, comment, names in entries:
        for n in names:
            if n in seen:
                raise SystemExit(f"{kind}: {n} が ID {seen[n]} と {bid} に重複")
            seen[n] = bid
            registered.add(n.split(":")[0])
        plain = [n for n in names if n.split(":")[0] not in gate_of]
        if plain:
            lines.append(f"# {comment}")
            lines.append(f"{kind}.{bid} = " + " ".join(plain))
            lines.append("")
        for gate in sorted({gate_of[n.split(":")[0]] for n in names if n.split(":")[0] in gate_of}):
            lines.append(f"# {comment} (metal gate {METAL_GATES[gate - 1]})")
            lines.append(f"{kind}.{bid + gate * METAL_GATE_STRIDE} = "
                         + " ".join(n for n in names if gate_of.get(n.split(":")[0]) == gate))
            lines.append("")
    # どの行にも無いブロック (ブロックエンティティだけのもの) は未登録の固体 (ID 1) の判定付きとして出す
    if kind == "block":
        for gate, g in enumerate(METAL_GATES, start=1):
            rest = [n for n in (metal or {}).get(g, []) if n not in registered]
            if rest:
                lines += [f"# metal gate {g} (block entities and others not in any other row)",
                          f"{kind}.{1 + gate * METAL_GATE_STRIDE} = " + " ".join(rest), ""]
    for gate, g in enumerate(METAL_GATES, start=1):
        names = (metal_items or {}).get(g, [])
        if names:
            lines += [f"# metal gate {g}", f"{kind}.{gate * METAL_GATE_STRIDE} = " + " ".join(names), ""]
    text = "\n".join(lines)
    if not text.isascii():
        raise SystemExit(f"{kind}.properties に ASCII 以外の文字がある (コメントは ASCII で書く)")
    return text


def mean_srgb(colors: list[list[int]]) -> tuple[int, int, int]:
    """線形で平均してから sRGB 8bit へ (反射率の平均なので線形で取る)"""
    lin = [sum(srgb_to_linear(c[i] / 255.0) for c in colors) / len(colors) for i in range(3)]
    return tuple(int(round(linear_to_srgb(x, 1.0) * 255.0)) for x in lin)


Rgb = tuple[int, int, int]


def color_blocks(colors: dict[str, list[int]], tops: dict[str, list[int]]) -> tuple[list[tuple[int, str, list[str]]], list[Rgb], list[Rgb]]:
    """表に無いブロックを色 (全体と上面) でまとめて 2000 番台の ID を振る。戻り値は (BLOCKS と同じ形の項目, ID 順の色, ID 順の上面の色)"""
    # 状態付きで一部だけ載っているブロック (点灯したかまど等) は名前ごと外す。
    # 名前だけの項目を足すと Iris の状態の対応がどちらになるか定まらないため (残りの状態は今どおり未登録の固体)
    registered = {n.split(":")[0] for _, _, names in all_blocks() for n in names}
    # ほかのブロックの番号と平均色を変えないよう、サンゴを移した後も旧パレットの枠は詰めない
    moved = set(CORALS + CORAL_FANS + CORAL_WALL_FANS)
    registered -= moved
    groups: dict[tuple[int, ...], list[str]] = {}
    for name, c in colors.items():
        if name in registered:
            continue
        top = tops.get(name, c)
        groups.setdefault(tuple(v // COLOR_QUANT for v in c) + tuple(v // COLOR_QUANT for v in top), []).append(name)
    entries: list[tuple[int, str, list[str]]] = []
    palette: list[Rgb] = []
    palette_top: list[Rgb] = []
    for i, key in enumerate(sorted(groups)):
        bid = COLOR_BAND_FIRST + i
        if bid > COLOR_BAND_LAST:
            raise SystemExit("色の付いた固体の ID が 4095 を超えた (COLOR_QUANT を大きくする)")
        names = sorted(groups[key])
        rgb = mean_srgb([colors[n] for n in names])
        palette.append(rgb)
        palette_top.append(mean_srgb([tops.get(n, colors[n]) for n in names]))
        members = [n for n in names if n not in moved]
        if members:
            entries.append((bid, "colored solid #%02x%02x%02x" % rgb, members))
    return entries, palette, palette_top


def pack_srgb(rgb: tuple[int, int, int]) -> str:
    # unpackUnorm4x8 の x が最下位バイト
    return "0x%06Xu" % (rgb[0] | (rgb[1] << 8) | (rgb[2] << 16))


def render_albedo_glsl(colors: dict[str, list[int]], tops: dict[str, list[int]], palette: list[Rgb], palette_top: list[Rgb]) -> str:
    by_id: dict[int, Rgb] = {1: DEFAULT_ALBEDO_SRGB}
    top_by_id: dict[int, Rgb] = {}
    for bid, _, names in all_blocks():
        # 向きのある光源の東・南・西は向きなしと同じ色 (blockAlbedoBaseId で引く)
        if LIGHT_ID_BASE + 255 < bid < COLOR_BAND_FIRST:
            continue
        if bid == NON_OCCLUDING_ID:
            names = names + [n for _, _, ns in DYED_PROPS for n in ns]
        if bid == GLOSSY_ID:
            names = names + [n for _, _, ns in GLAZED_PROPS for n in ns]
        known = [n.split(":")[0] for n in names if n.split(":")[0] in colors]
        # モデルの状態を分けても、従来の光源と同じブロックの平均色を使う
        for _, _, index, states in LIGHT_MODEL_STATES:
            if bid == LIGHT_ID_BASE + index:
                for state in states:
                    name = state.split(":")[0]
                    if name in colors and name not in known:
                        known.append(name)
        if known:
            by_id[bid] = mean_srgb([colors[n] for n in known])
            top = mean_srgb([tops.get(n, colors[n]) for n in known])
            if top != by_id[bid]:
                top_by_id[bid] = top
    for i, (c, top) in enumerate(zip(palette, palette_top)):
        if top != c:
            top_by_id[COLOR_BAND_FIRST + i] = top
    default = pack_srgb(DEFAULT_ALBEDO_SRGB)

    def table(name: str, values: list[str], kind: str = "uint") -> list[str]:
        out = [f"const {kind} {name}[{len(values)}] = {kind}[{len(values)}]("]
        for k in range(0, len(values), 8):
            out.append("    " + ", ".join(values[k:k + 8]) + ("," if k + 8 < len(values) else ""))
        out.append(");")
        return out

    lines = [
        "/*",
        " * ブロックの平均の色 (sRGB 8bit を R | G << 8 | B << 16 に詰めたもの)",
        " * tools/gen_block_properties.py が tools/block_colors.json (バニラのテクスチャの平均) から生成する。手で編集しない",
        " * 2000 番台 (色の付いた固体) は ID ごとの色、それ以外の番号帯は帯の ID に載せたブロックの平均",
        " * バイオームで色が変わる草・葉・水は平原の色で代表させている",
        " * setup.csh が SSBO (blockData.albedo) へ展開し、実行時は lib/light/block_data.glsl の getBlockAlbedo で引く",
        " * 上面の色が違うブロック (草ブロック・原木など) は BLOCK_ALBEDO_TOP に上面だけの色を持つ (blockData.albedoUp)",
        " */",
        "#ifndef IDS_BLOCK_ALBEDO_GLSL",
        "#define IDS_BLOCK_ALBEDO_GLSL",
        "",
        '//@include "/lib/ids/block_ids.glsl"',
        "",
        f"const uint BLOCK_ALBEDO_DEFAULT = {default};",
        "",
    ]
    body = []
    for lo, hi in ALBEDO_BANDS:
        ids = [i for i in by_id if lo <= i < hi]
        if not ids:
            continue
        last = max(ids)
        name = f"BLOCK_ALBEDO_{lo}"
        lines += table(name, [pack_srgb(by_id[i]) if i in by_id else default for i in range(lo, last + 1)])
        body.append(f"    if (id >= {lo} && id <= {last}) return {name}[id - {lo}];")
    lines += table("BLOCK_ALBEDO_COLORED", [pack_srgb(c) for c in palette])
    lines += [
        "",
        "// 向きのある光源の ID (東・南・西) は向きなしの ID の色を使う",
        "int blockAlbedoBaseId(int id) {",
        "    return (id > BLOCK_LIGHT_BASE + 255 && id <= BLOCK_LIGHT_LAST) ? BLOCK_LIGHT_BASE + ((id - BLOCK_LIGHT_BASE) & 255) : blockLightModelBaseId(id);",
        "}",
        "",
        "uint blockAlbedoPacked(int id) {",
        "    id = blockAlbedoBaseId(id);",
        f"    if (id >= BLOCK_COLOR_FIRST) return id - BLOCK_COLOR_FIRST < {len(palette)} ? BLOCK_ALBEDO_COLORED[id - BLOCK_COLOR_FIRST] : BLOCK_ALBEDO_DEFAULT;",
        *body,
        "    return BLOCK_ALBEDO_DEFAULT;",
        "}",
        "",
    ]
    top_ids = sorted(top_by_id)
    lines += table("BLOCK_ALBEDO_TOP_ID", [str(i) for i in top_ids], "int")
    lines += table("BLOCK_ALBEDO_TOP", [pack_srgb(top_by_id[i]) for i in top_ids])
    lines += [
        "",
        "// 上面の色 (setup で 1 回だけ引くので線形探索)",
        "uint blockAlbedoTopPacked(int id) {",
        f"    id = blockAlbedoBaseId(id);",
        f"    for (int k = 0; k < {len(top_ids)}; k++) if (BLOCK_ALBEDO_TOP_ID[k] == id) return BLOCK_ALBEDO_TOP[k];",
        "    return blockAlbedoPacked(id);",
        "}",
        "",
        "#endif",
        "",
    ]
    return "\n".join(lines)


Entry = tuple[int, str, list[str]]


def light_block_entries() -> list[Entry]:
    out: list[Entry] = []
    for light in LIGHTS:
        if light.blocks and light.facing:
            # 北は向きなしと同じ ID、東・南・西は 256 ずつ上の帯 (向きは Iris の状態 facing で分ける)
            for f, facing in enumerate(FACINGS):
                out.append((LIGHT_ID_BASE + LIGHT_FACING_STRIDE * f + light.index, f"{light.title} (facing {facing})",
                            [f"{b}:facing={facing}" for b in light.blocks]))
        elif light.blocks:
            out.append((LIGHT_ID_BASE + light.index, light.title, list(light.blocks)))
        for k, (title, names) in enumerate(light.variants):
            out.append((LIGHT_ID_BASE + light.index + k, title, list(names)))
    out.extend((bid, states[0].replace(":", " "), list(states)) for bid, _, _, states in LIGHT_MODEL_STATES)
    return out


def light_item_entries() -> list[Entry]:
    return [(LIGHT_ID_BASE + light.index, light.title, list(light.items)) for light in LIGHTS if light.items]


def all_blocks() -> list[Entry]:
    return BLOCKS + light_block_entries()


def block_property_entries() -> list[Entry]:
    entries = []
    for bid, label, names in all_blocks():
        if bid == NON_OCCLUDING_ID:
            # 小物の平均色は従来と同じ組み合わせのまま、描画時の水たまりだけを分ける
            entries.append((PUDDLE_SMALL_PROP, "small props without puddles", PUDDLE_SMALL_PROPS + with_state(BUTTONS, "face=floor")))
            names = [n for n in names if n not in PUDDLE_SMALL_PROPS and n not in BUTTONS]
            names += with_state(BUTTONS, "face=wall") + with_state(BUTTONS, "face=ceiling")
        if PANEL_OPEN_FIRST <= bid < PANEL_OPEN_FIRST + 4:
            # 平均色の表ではドアとトラップドアを一緒に扱ってきたので、描画用 ID だけを分ける
            traps = [n for n in names if n.split(":", 1)[0].endswith("_trapdoor")]
            entries.append((TRAPDOOR_OPEN_FIRST + bid - PANEL_OPEN_FIRST, label.replace("doors / trapdoors", "trapdoors"), traps))
            names = [n for n in names if n.split(":", 1)[0].endswith("_door")]
            label = label.replace("doors / trapdoors", "doors")
        entries.append((bid, label, names))
    return entries


def item_metal_tables() -> tuple[dict[str, list[str]], dict[str, list[str]]]:
    """アイテム側の金属の判定。ブロックの金属は同じ名前のアイテム (手持ち・ドロップ・額縁) も同じ判定にする
    戻り値: (光源アイテムの ID を持つものの判定, 元の ID を持たないアイテムの判定)"""
    lit = {n for _, _, names in light_item_entries() for n in names}
    items = {g: list(v) for g, v in METAL_ITEMS.items()}
    hint = next(names for bid, _, names in BLOCKS if bid == 10)
    gold = next(names for bid, _, names in BLOCKS if bid == 16)
    items["all"] += [n for n in [*hint, *gold] if n not in lit]
    for gate, names in metal_blocks().items():
        items.setdefault(gate, []).extend(n for n in names if n not in lit and n not in ITEMLESS_METAL_BLOCKS and ":" not in n)
    items = {g: list(dict.fromkeys(names)) for g, names in items.items()}
    gates = {g: [*metal_blocks().get(g, []), *METAL_LIGHT_ITEMS.get(g, [])] for g in METAL_GATES}
    return gates, items


def check_tables() -> None:
    """光源の番号帯・ID の重複・定数と properties の対応を確かめる。ずれていれば生成を止める"""
    names: set[str] = set()
    prev_end = 0
    for light in LIGHTS:
        span = max(light.count, len(light.variants), 1)
        if light.index < prev_end or light.index + span - 1 > LIGHT_ENTITY_LAST:
            raise SystemExit(f"光源 {light.index} ({light.title}) の index が昇順でないか範囲外")
        prev_end = light.index + span
        if light.name:
            if light.name in names:
                raise SystemExit(f"光源の定数名 {light.name} が重複")
            names.add(light.name)
        in_block = light.index + span - 1 <= LIGHT_BLOCK_LAST
        if (light.blocks or light.variants) and not in_block:
            raise SystemExit(f"光源 {light.index} ({light.title}): ブロック光源の帯 (1-{LIGHT_BLOCK_LAST}) の外にブロックがある")
        if light.facing and (not in_block or span != 1 or not light.mask):
            raise SystemExit(f"光源 {light.index} ({light.title}): 向きのある光源はブロック光源の帯の 1 つで、前面を測る mask が要る")
        if light.items and light.index > LIGHT_ITEM_LAST:
            raise SystemExit(f"光源 {light.index} ({light.title}): アイテムはエンティティ光源の帯に置けない")
        if LIGHT_ITEM_FIRST <= light.index <= LIGHT_ITEM_LAST and not light.items:
            raise SystemExit(f"光源 {light.index} ({light.title}): アイテム専用光源の帯なのにアイテムが無い")
        if light.entities and light.index < LIGHT_ENTITY_FIRST:
            raise SystemExit(f"光源 {light.index} ({light.title}): エンティティはエンティティ光源の帯 ({LIGHT_ENTITY_FIRST}-) に置く")
        if light.index >= LIGHT_ENTITY_FIRST and not light.entities and not light.shader_only:
            raise SystemExit(f"光源 {light.index} ({light.title}): エンティティ光源の帯なのにエンティティが無い")
    ids: dict[int, str] = {}
    for bid, comment, _ in block_property_entries():
        if bid in ids:
            raise SystemExit(f"ブロック ID {bid} が重複: {ids[bid]} / {comment}")
        ids[bid] = comment
    for _kind, _width, name, value, _c, in_table in (r for r in BLOCK_CONSTS if r[0] == "const"):
        if in_table and value not in ids:
            raise SystemExit(f"{name} = {value} に対応する block.properties の行が無い")
    entity_ids = [e[0] for e in ENTITIES]
    if len(set(entity_ids)) != len(entity_ids) or max(entity_ids) >= ENTITY_LIGHT_ID_BASE:
        raise SystemExit("エンティティ ID が重複しているか、光源の帯 (5100-) に入っている")
    if ENTITY_METAL_BASE <= ENTITY_LIGHT_ID_BASE + LIGHT_ENTITY_LAST - LIGHT_ENTITY_FIRST:
        raise SystemExit("金属のエンティティ ID が光源の帯と重なる")
    for table in (metal_blocks(), METAL_ITEMS, METAL_ENTITIES):
        unknown = set(table) - set(METAL_GATES)
        if unknown:
            raise SystemExit(f"金属の判定の名前が METAL_GATES に無い: {sorted(unknown)}")
    # Iris はブロック ID を符号付き 16bit で頂点に持つので、ブロックの ID は 32767 以下
    if any((METAL_GATES.index(g) + 1) * METAL_GATE_STRIDE + 4095 > 32767 for g in metal_blocks()):
        raise SystemExit("金属の判定付きのブロック ID が 32767 を超える")


def trailing(line: str, width: int, comment: str) -> str:
    if not comment:
        return line
    return line + " " * max(width - len(line), 1) + "// " + comment


GENERATED_NOTE = "tools/gen_block_properties.py が tools/id_tables.py から生成する。手で編集しない"


def render_light_ids() -> str:
    def consts(lo: int, hi: int) -> list[str]:
        return [trailing(f"const int {l.name} = {l.index};", 0, l.comment) for l in LIGHTS if l.name and lo <= l.index <= hi]

    lines = [
        "/*",
        " * 光源インデックス (0-255)。光源テーブル (lib/light/light_table.glsl) の添字",
        f" * {GENERATED_NOTE}",
        f" *   1-{LIGHT_BLOCK_LAST}  : ブロック光源 (block.properties / item.properties の {LIGHT_ID_BASE} + index)",
        f" *   {LIGHT_ITEM_FIRST}-{LIGHT_ITEM_LAST}: アイテム専用光源 (item.properties の {LIGHT_ID_BASE} + index)",
        f" *   {LIGHT_ENTITY_FIRST}-{LIGHT_ENTITY_LAST}: エンティティ光源 (entity.properties の {ENTITY_LIGHT_ID_BASE} + (index - {LIGHT_ENTITY_FIRST}))",
        " */",
        "#ifndef IDS_LIGHT_IDS_GLSL",
        "#define IDS_LIGHT_IDS_GLSL",
        "",
        "const int LIGHT_NONE = 0;",
        "",
        "// ブロック光源",
        *consts(1, LIGHT_BLOCK_LAST),
        f"const int LIGHT_BLOCK_LAST = {LIGHT_BLOCK_LAST};",
        "",
        "// アイテム専用光源 (ドロップ・手持ち)",
        *consts(LIGHT_ITEM_FIRST, LIGHT_ITEM_LAST),
        f"const int LIGHT_ITEM_LAST = {LIGHT_ITEM_LAST};",
        "",
        "// エンティティ光源",
        *consts(LIGHT_ENTITY_FIRST, LIGHT_ENTITY_LAST),
        "",
        "// 光源フラグ (LightDef.info.x)",
        "const uint LIGHT_FLAG_OCCLUDES = 1u;        // 光源ブロック自体が完全遮蔽物 (グロウストーン等)",
        "const uint LIGHT_FLAG_FLUID = 2u;           // 液体 (溶岩)",
        "const uint LIGHT_FLAG_CAT_ITEM = 4u;        // ITEM_LIGHTS の対象",
        "const uint LIGHT_FLAG_CAT_PROJECTILE = 8u;  // PROJECTILE_LIGHTS の対象",
        "const uint LIGHT_FLAG_CAT_BURNING = 16u;    // BURNING_ENTITY_LIGHTS の対象",
        "const uint LIGHT_FLAG_CAT_GLOWING = 32u;    // GLOWING_ENTITY_LIGHTS の対象",
        "const uint LIGHT_FLAG_ENTITY_FLASH = 64u;   // entityColor.a (点滅) が強い時だけ光る (TNT・クリーパー)",
        "const uint LIGHT_FLAG_EMISSION_MASK = 128u; // 面の光り方のデータがある (lightMasks。setup_tables.csh が立てる)",
        "const uint LIGHT_FLAG_FACING = 256u;        // 向きのある光源 (前面だけが光る。向きはブロック ID の向きの番号 lib/ids/id_decode.glsl blockLightFacing)",
        "// 発光の見た目の明るさを設定で分ける種類 (EMISSION_*_BRIGHTNESS)。光源ブロックは LIGHT_FLAG_OCCLUDES で分ける",
        "const uint LIGHT_FLAG_KIND_TORCH = 512u;    // たいまつ (魂・レッドストーン・銅を含む)",
        "const uint LIGHT_FLAG_KIND_FIRE = 1024u;    // 炎 (火・魂の火・キャンプファイヤー・ロウソク)",
        "const uint LIGHT_FLAG_KIND_LANTERN = 2048u; // ランタン (魂・銅を含む)",
        "const uint LIGHT_FLAG_KIND_BEACON = 4096u;  // ビーコン (ブロック。ビームはマテリアルで分ける)",
        "const uint LIGHT_FLAG_FLOOD_ONLY = 8192u;   // floodfill の種だけ (点光源の登録と影を持たない。ホタルの茂み)",
        "const uint LIGHT_FLAG_KIND_EYEBLOSSOM = 16384u; // 開いたアイブロッサム (発光の明るさは EYEBLOSSOM_BRIGHTNESS)",
        "const uint LIGHT_FLAG_RANGE_MINOR = 32768u; // 弱い・群生する光源 (届く距離に LIGHT_RANGE_MINOR_* を使う。LIGHT_FALLOFF_MODE 1 の時だけ立つ)",
        "",
        "// 向きのある光源か (LIGHT_FLAG_FACING の光源。光源の表を引かずに gbuffers で判定する)",
        "bool isFacingLight(int light) {",
        "    return " + " || ".join(f"light == {l.name}" for l in LIGHTS if l.facing) + ";",
        "}",
        "",
        "#endif",
        "",
    ]
    return "\n".join(lines)


# 色の付いた固体 (2000 番台) の種類。反射率の設定 (ALBEDO_*_STRENGTH) を種類ごとに掛けるため。
# 色ごとにまとめた ID のうち、全部が同じ種類のものだけに付ける (まとめ方と ID の番号は変えない)
COLOR_KINDS = [
    ("COLOR_KIND_CONCRETE", re.compile(r"^(\w+_)?concrete(_powder)?$"), "コンクリート・コンクリートパウダー"),
    ("COLOR_KIND_WOOL", re.compile(r"^\w+_wool$"), "羊毛"),
    ("COLOR_KIND_TERRACOTTA", re.compile(r"^(\w+_)?terracotta$"), "テラコッタ (彩釉テラコッタは BLOCK_GLAZED_TERRACOTTA)"),
    # 雨の水たまり: 水が染み込んでほとんど溜まらない地面 (砂の透水 120 mm/h、草地は窪みに溜める量が大きい) と、溜まると泥で濁る土
    ("COLOR_KIND_PERMEABLE", re.compile(r"^(red_)?sand$|^gravel$|^grass_block$|^podzol$|^mycelium$|^moss_block$"),
     "水が染み込む地面 (砂・砂利・草)"),
    ("COLOR_KIND_SOIL", re.compile(r"^(coarse_|rooted_)?dirt$|^mud$|^dirt_path$|^farmland(:.*)?$|^clay$"), "土 (水たまりが泥で濁る)"),
]
PUDDLE_KINDS = [
    ("COLOR_KIND_PLANKS", re.compile(r"^\w+_planks$|^bamboo_mosaic$"), "板材 (板の隙間に水が抜ける)"),
    ("COLOR_KIND_MASONRY", re.compile(r"^(\w+_)?(cobblestone|bricks)$"), "石畳・煉瓦 (目地に水が抜ける)"),
]
COLOR_KIND_BITS = 3


def color_kind(names: list[str], kinds: list[tuple[str, re.Pattern[str], str]]) -> int:
    for k, (_, pat, _) in enumerate(kinds, start=1):
        if all(pat.match(n.split(":")[0]) for n in names):
            return k
    return 0


def render_color_kinds(colored: list[tuple[int, str, list[str]]], tags: list[tuple[str, re.Pattern[str], str]]) -> list[str]:
    per_word = 32 // COLOR_KIND_BITS
    # 添字は ID から取る。サンゴを移した後の空いた枠は項目が無く、並びの番号と ID がずれる
    kinds = [0] * (colored[-1][0] - COLOR_BAND_FIRST + 1)
    for bid, _, names in colored:
        kinds[bid - COLOR_BAND_FIRST] = color_kind(names, tags)
    words = [0] * ((len(kinds) + per_word - 1) // per_word)
    for i, k in enumerate(kinds):
        words[i // per_word] |= k << ((i % per_word) * COLOR_KIND_BITS)
    lines = ["", "// 色の付いた固体 (2000 番台) の種類。0 = その他 (種類の混ざった ID も 0)"]
    lines += [f"const int {name} = {k}; // {label}" for k, (name, _, label) in enumerate(tags, start=1)]
    lines.append(f"const uint BLOCK_COLOR_KINDS[{len(words)}] = uint[{len(words)}](")
    for j in range(0, len(words), 8):
        chunk = ", ".join("0x%08Xu" % w for w in words[j:j + 8])
        lines.append(f"    {chunk}{',' if j + 8 < len(words) else ''}")
    lines += [
        ");",
        "int blockColorKind(int id) {",
        f"    uint i = uint(id - BLOCK_COLOR_FIRST);",
        f"    if (i >= {len(kinds)}u) return 0;",
        f"    return int((BLOCK_COLOR_KINDS[i / {per_word}u] >> ((i % {per_word}u) * {COLOR_KIND_BITS}u)) & {(1 << COLOR_KIND_BITS) - 1}u);",
        "}",
    ]
    return lines


def render_block_ids(colored: list[tuple[int, str, list[str]]], masks: dict[str, dict]) -> str:
    extra_models = [(bid, name, index) for bid, name, index, _ in LIGHT_MODEL_STATES if bid > LIGHT_FACING_LAST]
    lines = [
        "/*",
        " * ブロック ID (block.properties と同じ表から生成する)",
        " * tools/gen_block_properties.py が生成する (光源以外は同スクリプトの BLOCKS、光源は tools/id_tables.py)。手で編集しない",
        " *",
        " * 番号帯",
        " *   1        : 未登録の固体 (mc_Entity.x = -1 をボクセルではこれに置き換える)",
        " *   10-19    : マテリアルのヒント付き固体 (完全遮蔽)",
        " *   20-35    : 彩釉テラコッタ (完全遮蔽。扱いは BLOCK_GLOSSY と同じ)",
        " *   100-129  : 遮蔽しない植物・小物",
        " *   130-178  : 染めた小物 (カーペット・旗・火のないロウソク。扱いは BLOCK_NON_OCCLUDING と同じ)",
        " *   200-299  : 半透明 (透過色テーブル index = id - 200)",
        " *   300-399  : 部分形状 (形状テーブル index = id - 300)",
        " *   400-432  : 染めたブロックエンティティ (ベッド・シュルカーボックス。blockEntityId でだけ来る)",
        " *   433      : 水たまりを溜めない小物の描画用 ID (遮蔽は 106 と同じ)",
        " *   436-439  : 開いた木のトラップドアの描画用 ID (遮蔽は 302-305 と同じ)",
        " *   440-499  : 反射する部分形状 (材質と形状の対応は reflector_ids.glsl)",
        f" *   {LIGHT_ID_BASE + 1}-{LIGHT_ID_BASE + LIGHT_ENTITY_LAST}: 光源 (光源インデックス = id - {LIGHT_ID_BASE}, lib/ids/light_ids.glsl)",
        f" *   {LIGHT_ID_BASE + LIGHT_FACING_STRIDE + 1}-{LIGHT_FACING_LAST}: 光源の東・南・西と吊りランタン (id - {LIGHT_ID_BASE} の下位 8 bit が光源インデックス)",
        f" *   {extra_models[0][0]}-{extra_models[-1][0]}: 光源の形と向き (色と強さは元の光源番号)",
        f" *   {COLOR_BAND_FIRST}-{COLOR_BAND_LAST}: 色の付いた固体 (完全遮蔽。上の帯に無いブロックを平均の色ごとにまとめたもの。色は lib/ids/block_albedo.glsl)",
        f" * ボクセルには下位 12bit しか入らないので {COLOR_BAND_LAST} を超える ID は作らない",
        " */",
        "#ifndef IDS_BLOCK_IDS_GLSL",
        "#define IDS_BLOCK_IDS_GLSL",
        "",
        '//@include "/lib/settings/surface.glsl"',
        "",
    ]
    for row in BLOCK_CONSTS:
        if row[0] == "raw":
            lines.append(row[1])
        else:
            _, width, name, value, comment, _in_table = row
            lines.append(trailing(f"const int {name} = {value};", width, comment))
    light = next(light for light in LIGHTS if light.name == "LIGHT_LANTERN")
    u0, v0, u1, v1 = (round(255 * v) for v in masks[str(light.index)]["side"]["rect"])
    lines += ["", *(f"const int BLOCK_LIGHT_MODEL_{name} = {bid};" for bid, name, _, _ in LIGHT_MODEL_STATES),
              f"const int BLOCK_LIGHT_MODEL_LAST = {extra_models[-1][0]};",
              "// バニラの側面マスクの窓の大きさ。光源の評価ごとに SSBO を引かずに済むように固定する",
              f"const vec2 LANTERN_WINDOW_UV_SIZE = vec2({u1 - u0}.0, {v1 - v0}.0) / 255.0;",
              "", "int blockLightModelBaseId(int id) {"]
    groups = [[(bid, name) for bid, name, i in extra_models if i == index]
              for index in dict.fromkeys(index for _, _, index in extra_models)]
    starts = {name: index for _, name, index in extra_models}
    # 同じ数ずつ続く光源番号の組 (壁掛けのたいまつ 4 種) は 1 つの比較と割り算にまとめる
    runs: list[list[list[tuple[int, str]]]] = []
    for group in groups:
        last = runs[-1][-1] if runs else None
        if (last and len(group) == len(last) > 1 and group[0][0] == last[-1][0] + 1
                and starts[group[0][1]] == starts[last[0][1]] + 1):
            runs[-1].append(group)
        else:
            runs.append([group])
    for run in runs:
        first, last = run[0][0][1], run[-1][-1][1]
        base = LIGHT_ID_BASE + starts[first]
        if len(run) > 1:
            lines.append(f"    if (id >= BLOCK_LIGHT_MODEL_{first} && id <= BLOCK_LIGHT_MODEL_{last}) "
                         f"return {base} + (id - BLOCK_LIGHT_MODEL_{first}) / {len(run[0])};")
        elif len(run[0]) == 1:
            lines.append(f"    if (id == BLOCK_LIGHT_MODEL_{first}) return {base};")
        else:
            lines.append(f"    if (id >= BLOCK_LIGHT_MODEL_{first} && id <= BLOCK_LIGHT_MODEL_{last}) return {base};")
    lines += ["    return id;", "}"]
    lines += ["", "bool isSeagrassOrKelp(int id) { return uint(id - BLOCK_SEAGRASS) <= uint(BLOCK_KELP - BLOCK_SEAGRASS); }"]
    # 濡れのための分類で無関係なパスまで再リンクされないよう、床を調べる所だけ表を切り替える
    lines.append("#if defined RAIN_PUDDLES && RAIN_WET_MODE == 1 && (defined GBUF_TERRAIN || defined PUDDLE_REFLECT_PASS || (defined PUDDLE_REFLECT_MARK && defined PUDDLE_CAUSTICS))")
    lines += render_color_kinds(colored, COLOR_KINDS + PUDDLE_KINDS)
    lines.append("#else")
    lines += render_color_kinds(colored, COLOR_KINDS)
    lines.append("#endif")
    lines += ["", "#endif", ""]
    return "\n".join(lines)


def render_entity_ids() -> str:
    last = ENTITY_LIGHT_ID_BASE + LIGHT_ENTITY_LAST - LIGHT_ENTITY_FIRST
    rows = [(f"const int {name} = {eid};", comment) for eid, name, comment, _n, _c in ENTITIES]
    rows.append((f"const int ENTITY_LIGHT_BASE = {ENTITY_LIGHT_ID_BASE};",
                 f"{ENTITY_LIGHT_ID_BASE}-{last} は光源エンティティ (光源インデックス {LIGHT_ENTITY_FIRST} + (id - {ENTITY_LIGHT_ID_BASE}))"))
    rows.append((f"const int ENTITY_LIGHT_LAST = {last};", ""))
    rows.append((f"const int ENTITY_METAL_BASE = {ENTITY_METAL_BASE};", f"{ENTITY_METAL_BASE} + 金属の判定の番号 (METAL_GATE_*) は一部だけ金属のエンティティ"))
    lines = [
        "/*",
        " * エンティティ ID (entity.properties と対応) とアイテム ID (item.properties と対応)",
        f" * {GENERATED_NOTE}",
        " * 未登録のエンティティは 65535、未登録 / 素手のアイテムは -1 (heldItemId) または 0",
        " */",
        "#ifndef IDS_ENTITY_IDS_GLSL",
        "#define IDS_ENTITY_IDS_GLSL",
        "",
        *[trailing(line, 40, comment) for line, comment in rows],
        "",
        f"// アイテム: 光るアイテムは {LIGHT_ID_BASE} + 光源インデックス。それ以外の特別扱い",
        f"const int ITEM_LIGHT_BASE = {LIGHT_ID_BASE};",
        f"const int ITEM_LIGHT_LAST = {LIGHT_ID_BASE + LIGHT_ENTITY_LAST};",
        "",
        "#endif",
        "",
    ]
    return "\n".join(lines)


def render_entity_properties() -> str:
    lines = [
        "#",
        "# Ray entity.properties",
        "# Generated by tools/gen_block_properties.py. Do not edit by hand (ID ranges: shaders/lib/ids/entity_ids.glsl)",
        f"# {ENTITY_LIGHT_ID_BASE}-{ENTITY_LIGHT_ID_BASE + LIGHT_ENTITY_LAST - LIGHT_ENTITY_FIRST} are light-emitting entities "
        f"(light index = {LIGHT_ENTITY_FIRST} + (ID - {ENTITY_LIGHT_ID_BASE}))",
        "# Keep this file ASCII only: Iris reads .properties as ISO-8859-1 and non-ASCII bytes break its preprocessor",
        "#",
        "",
    ]
    seen: dict[str, int] = {}

    def row(eid: int, names: tuple[str, ...], note: str) -> None:
        for n in names:
            if n in seen:
                raise SystemExit(f"entity: {n} が ID {seen[n]} と {eid} に重複")
            seen[n] = eid
        if note:
            lines.append(f"# {note}")
        lines.append(f"entity.{eid} = " + " ".join(names))

    for eid, _name, _c, names, note in ENTITIES:
        row(eid, names, note)
    lines += ["", "# Light-emitting entities"]
    for light in LIGHTS:
        if light.entities:
            row(ENTITY_LIGHT_ID_BASE + light.index - LIGHT_ENTITY_FIRST, light.entities, light.entity_note)
    lines += ["", f"# Partly metal entities ({ENTITY_METAL_BASE} + metal gate number)"]
    for gate, g in enumerate(METAL_GATES, start=1):
        if METAL_ENTITIES.get(g):
            row(ENTITY_METAL_BASE + gate, tuple(METAL_ENTITIES[g]), f"metal gate {g}")
    lines.append("")
    text = "\n".join(lines)
    if not text.isascii():
        raise SystemExit("entity.properties に ASCII 以外の文字がある (コメントは ASCII で書く)")
    return text


def render_light_table_data() -> str:
    headers = {
        1: (False, "// ブロック光源: (sRGB 色, 明るさ, 既定レベル, 光源半径, 発光中心, フリッカー, フラグ)"),
        63: (False, "// 鉱物ブロック (DECORATIVE_BLOCK_LIGHTS 2 の時だけ光源)。本物の光源より暗く狭い、鉱物の色のほのかな灯り"),
        LIGHT_ITEM_FIRST: (True, "// アイテム専用光源 (ドロップ / 手持ち)"),
        LIGHT_ENTITY_FIRST: (True, "// エンティティ光源"),
    }
    lines = [
        "/*",
        " * 光源のデータ表。makeLight の式は lib/light/light_def.glsl",
        f" * {GENERATED_NOTE}",
        " */",
        "#ifndef LIGHT_LIGHT_TABLE_DATA_GLSL",
        "#define LIGHT_LIGHT_TABLE_DATA_GLSL",
        "",
        '//@include "/lib/light/light_def.glsl"',
        '//@include "/lib/ids/light_ids.glsl"',
        "",
        "LightDef lightDefStatic(int i) {",
        "    vec3 fire = fireSrgb();",
    ]
    for light in LIGHTS:
        if light.count > 1:
            lines += [f"    {n}" for n in light.note]
            lines += [f"    if (i >= {light.name} && i < {light.name} + {light.count}) {{",
                      f"        return makeLight({light.make_expr()});", "    }"]
    lines.append("    switch (i) {")
    for light in LIGHTS:
        if light.index in headers:
            blank, text = headers[light.index]
            if blank:
                lines.append("")
            lines.append(f"        {text}")
        if light.count > 1:
            continue
        lines += [f"        {n}" for n in light.note]
        label = f"case {light.label or light.name}:"
        width = 29 if light.index <= LIGHT_BLOCK_LAST else 34
        label = label.ljust(width) if len(label) <= width else label + " "
        lines.append(f"        {label}return makeLight({light.make_expr()});")
    lines += [
        "    }",
        "    LightDef none;",
        "    none.color = vec4(0.0);",
        "    none.shape = vec4(LT_CENTER, 0.0);",
        "    none.params = vec4(0.0);",
        "    none.info = uvec4(0u);",
        "    return none;",
        "}",
        "",
        "#endif",
        "",
    ]
    return "\n".join(lines)


def glsl_float(v: float) -> str:
    s = f"{v:.4f}".rstrip("0")
    return s + "0" if s.endswith(".") else s


def mask_face_value(m: dict | None) -> str:
    """面の種類 1 つのデータ (uvec4): x = 光る範囲の四角、y = (割合, マスの最大の重み)、zw = 4x4 のマス (4 bit ずつ、1 行 = 4 マス)"""
    if m is None:
        return "uvec4(0u)"
    rows = m["grid"].split()
    # 行 0-1 が z、行 2-3 が w。マス (行 r、列 c) は bit 4 x (c + 4 x (r & 1))
    zw = [sum(int(rows[r][c], 16) << (4 * (c + 4 * (r & 1))) for r in (lo, lo + 1) for c in range(4)) for lo in (0, 2)]
    rect = ", ".join(glsl_float(v) for v in m["rect"])
    return (f"uvec4(packUnorm4x8(vec4({rect})), packHalf2x16(vec2({glsl_float(m['ratio'])}, {glsl_float(m['scale'])})), "
            f"0x{zw[0]:08X}u, 0x{zw[1]:08X}u)")


def render_light_mask_data(masks: dict[str, dict]) -> str:
    wanted = {str(l.index) for l in LIGHTS if l.mask_block()}
    if wanted != set(masks):
        raise SystemExit("tools/light_masks.json が光源の表とずれている (uv run tools/gen_block_colors.py <client.jar> で作り直す): "
                         + ", ".join(sorted(wanted ^ set(masks), key=int)))
    lines = [
        "/*",
        " * 光るブロックの面の光り方 (光る範囲の四角と 4x4 のマス)。面の種類は 0 = 上、1 = 下、2 = 側面 (4 面の平均)、3 = 前面 (向きのある光源だけ)",
        f" * {GENERATED_NOTE.replace('tools/id_tables.py', 'tools/light_masks.json')}",
        " * 中身の意味は lib/buffers/block_data.glsl の lightMasks",
        " */",
        "#ifndef LIGHT_LIGHT_MASK_DATA_GLSL",
        "#define LIGHT_LIGHT_MASK_DATA_GLSL",
        "",
        '//@include "/lib/ids/light_ids.glsl"',
        "",
        "uvec4 lightMaskStatic(int i, int faceClass) {",
        "    switch (i) {",
    ]
    for light in LIGHTS:
        m = masks.get(str(light.index))
        if m is None:
            continue
        lines += [f"        case {light.label or light.name}:",
                  f"            if (faceClass == 0) return {mask_face_value(m['up'])};",
                  f"            if (faceClass == 1) return {mask_face_value(m['down'])};"]
        # 前面は向きのある光源だけが持つ
        lines.append(f"            if (faceClass == 3) return {mask_face_value(m['front']) if 'front' in m else 'uvec4(0u)'};")
        lines.append(f"            return {mask_face_value(m['side'])};")
    lines += ["    }", "    return uvec4(0u);", "}", "", "#endif", ""]
    return "\n".join(lines)


def reflector_brightness_fit(m: dict) -> tuple[float, float, float, float]:
    # シェーダーと同じ双線形補間と縁の外挿で、max(1 + gain * detail, 0) の面平均を測る
    grid = (np.arange(64) + 0.5) / 4.0 - 0.5
    i = np.clip(np.floor(grid).astype(int), 0, 14)
    frac = grid - i
    texels = np.asarray(m["facets"])[:, 2].reshape(16, 16)
    rows = texels[:, i] * (1 - frac) + texels[:, i + 1] * frac
    scale = struct.unpack("<e", struct.pack("<e", m["facet_scales"][1]))[0]
    detail = ((rows[i, :] * (1 - frac[:, None]) + rows[i + 1, :] * frac[:, None]) * scale).ravel()
    gain = np.linspace(0, 27, 109)  # 材質の濃さ 3 x 全体の濃さ 3 x テクスチャ倍率 3
    mean = np.maximum(1 + gain[:, None] * detail, 0).mean(axis=1)
    dc = float(detail.mean())
    # 輝度の負の切り捨てで増える平均だけを近似する。0 では補正なし、大きいゲインでは線形に増える
    start, offset = (a.ravel() for a in np.meshgrid(np.linspace(0.5, 4.5, 41), np.linspace(0.5, 8.0, 51)))
    shape = np.maximum(gain - start[:, None], 0) ** 2 / (gain + offset[:, None]) / mean
    target = (mean - 1 - dc * gain) / mean
    coeff = (shape * target).sum(axis=1) / (shape * shape).sum(axis=1)
    best = int(np.abs(shape * coeff[:, None] - target).max(axis=1).argmin())
    return dc, float(start[best]), float(offset[best]), float(coeff[best])


def reflector_map_words(m: dict) -> list[int]:
    """反射体 1 ブロックの 228 語 (57 uvec4): 段 0-3 の 8bit の符号付き (16x16、8x8、4x4、2x2。4 個ずつ下位から) の後に、段の倍率の half 2 組と空き 1 語 (88 語)。
    続いてテクセルごとの小さな面 (128 語) と、その倍率 (2 語)、明るさの正規化 (2 語)、不透明なテクセルのビット列 (8 語)"""
    def pack4(values: list[int]) -> list[int]:
        values = values + [0] * (-len(values) % 4)
        return [sum((v & 0xFF) << (8 * k) for k, v in enumerate(values[i:i + 4])) for i in range(0, len(values), 4)]

    def half(v: float) -> int:
        return struct.unpack("<H", struct.pack("<e", v))[0]

    words = [w for level in m["levels"] for w in pack4(level)]
    s = m["scales"]
    words += [half(s[0]) | half(s[1]) << 16, half(s[2]) | half(s[3]) << 16, 0]
    # テクセルごとの小さな面 (16x16、行は v): 16bit に傾きの u (下位 6bit)・v (次の 6bit) と明るさ (上位 4bit) の符号付き、2 個ずつ下位から。
    # 後ろに傾きと明るさの 1 段の大きさ (half 2 個)、ローブの半幅 (傾きの単位に対する比、half) と明るさの正規化
    texels = [(u & 0x3F) | (v & 0x3F) << 6 | (b & 0xF) << 12 for u, v, b in m["facets"]]
    words += [texels[i] | texels[i + 1] << 16 for i in range(0, len(texels), 2)]
    t = m["facet_scales"]
    dc, start, offset, coeff = reflector_brightness_fit(m)
    words += [half(t[0]) | half(t[1]) << 16, half(t[2]), half(dc) | half(start) << 16, half(offset) | half(coeff) << 16]
    # 抜きが無い面は全 bit 1。抜きがあればバニラの実テクセルの位置にだけ反射を出す
    rows = m.get("opaque", [0xFFFF] * 16)
    words += [rows[i] | rows[i + 1] << 16 for i in range(0, 16, 2)]
    if len(words) != REFLECTOR_MAP_VEC4S * 4:
        raise SystemExit(f"tools/reflector_maps.json の 1 ブロックが {len(words)} 語 (期待 {REFLECTOR_MAP_VEC4S * 4})")
    return words


def reflector_textures() -> list[str]:
    return list(dict.fromkeys(r.texture for r in REFLECTORS if r.texture))


def render_reflector_ids() -> str:
    materials = ["none", "glass", "pane", "ice", "metal", "gem", "glossy"]
    shapes = ["cube", "cutout", "panel", "plate", "bars"]
    textures = reflector_textures()
    panels = [r for r in REFLECTORS if r.shape.startswith("door_") or r.shape == "trapdoor"]

    def test(first: int, count: int) -> str:
        return f"id == {first}" if count == 1 else f"uint(id - {first}) < {count}u"

    def ranges(rows: list[Reflector]) -> str:
        merged: list[tuple[int, int]] = []
        for r in sorted(rows, key=lambda r: r.first):
            if merged and sum(merged[-1]) == r.first:
                lo, count = merged[-1]
                merged[-1] = lo, count + r.count
            else:
                merged.append((r.first, r.count))
        return " || ".join(test(lo, count) for lo, count in merged)

    by_band: dict[int, list[Reflector]] = {}
    for r in REFLECTORS:
        by_band.setdefault(r.first // 100, []).append(r)
    kinds = []
    for _, rows in sorted(by_band.items()):
        first = min(r.first for r in rows)
        last = max(r.first + r.count for r in rows)
        if len({r.material for r in rows}) == 1:
            kinds.append(f"    if ({ranges(rows)}) return REFLECTOR_KIND_{rows[0].material.upper()};")
            continue
        kinds.append(f"    if ({test(first, last - first)}) {{")
        for m in dict.fromkeys(r.material for r in rows):
            group = [r for r in rows if r.material == m]
            kinds.append(f"        if ({ranges(group)}) return REFLECTOR_KIND_{m.upper()};")
        kinds.extend(("        return REFLECTOR_KIND_NONE;", "    }"))
    panel_remap = []
    panel_span = test(min(r.first for r in panels), max(r.first + r.count for r in panels) - min(r.first for r in panels)) if panels else "false"
    closed_panels = []
    for phase in dict.fromkeys(r.first % 8 for r in panels):
        band = panel_span if all(r.first % 8 == phase for r in panels) else ranges([r for r in panels if r.first % 8 == phase])
        closed_panels.append(f"(({band}) && ((id - {phase}) & 4) != 0)")
    for is_trapdoor in (False, True):
        rows = [r for r in panels if (r.shape == "trapdoor") == is_trapdoor]
        closed = PANEL_CLOSED_FIRST + (4 if is_trapdoor else 0)
        for phase in dict.fromkeys(r.first % 8 for r in rows):
            group = [r for r in rows if r.first % 8 == phase]
            panel_remap.extend((f"    if ({ranges(group)}) {{", f"        int slot = (id - {phase}) & 7;",
                                f"        return slot < 4 ? {PANEL_OPEN_FIRST} + slot : {closed} + slot - 4;", "    }"))
    shape = {s: ranges(panels if s == "panel" else [r for r in REFLECTORS if r.shape == s]) for s in shapes[1:]}
    return "\n".join([
        f"// {GENERATED_NOTE}",
        "#ifndef IDS_REFLECTOR_IDS_GLSL",
        "#define IDS_REFLECTOR_IDS_GLSL",
        "",
        *(f"const int REFLECTOR_KIND_{m.upper()} = {i};" for i, m in enumerate(materials)),
        *(f"const int REFLECTOR_SHAPE_{s.upper()} = {i};" for i, s in enumerate(shapes)),
        f"const int REFLECTOR_MAP_BLOCKS = {len(textures)};",
        "",
        "int reflectorKind(int id) {",
        *kinds,
        "    return REFLECTOR_KIND_NONE;",
        "}",
        "",
        "int reflectorShape(int id) {",
        *(f"    if ({tests}) return REFLECTOR_SHAPE_{s.upper()};" for s, tests in shape.items() if tests),
        "    return REFLECTOR_SHAPE_CUBE;",
        "}",
        "",
        "// 反射用の ID から従来の遮蔽形状の ID に戻す (開いた板 4 通り、閉じた板 4 または 2 通り)",
        "int reflectorPanelBaseId(int id) {",
        *panel_remap,
        "    return id;",
        "}",
        "",
        "// 範囲内の未使用スロットも板専用。状態の復号は setup でだけ行う",
        f"bool reflectorPanelId(int id) {{ return {panel_span}; }}",
        f"bool reflectorPanelClosed(int id) {{ return {' || '.join(closed_panels) or 'false'}; }}",
        "",
        "bool reflectorInteriorShape(int id) {",
        f"    return {ranges(panels + [r for r in REFLECTORS if r.shape in ('plate', 'bars')])};",
        "}",
        "",
        "bool reflectorPlatePressed(int id) {",
        f"    return {' || '.join(test(r.first + 1, 1) for r in REFLECTORS if r.shape == 'plate')};",
        "}",
        "",
        "// 凹凸の表がない材質・ブロックは平面として扱う",
        "int reflectorMapIndex(int id) {",
        *(f"    if ({ranges([r for r in REFLECTORS if r.texture == t])}) return {i};"
          for i, t in enumerate(textures)),
        "    return -1;",
        "}",
        "",
        "#endif",
        "",
    ])


def render_reflector_map_data(maps: dict[str, dict]) -> str:
    textures = reflector_textures()
    if set(maps) != set(textures):
        raise SystemExit("反射体のテクスチャの一覧が違う (tools/gen_reflector_maps.py で再生成)")
    if len(textures) > 38:  # 反射体の表の開始位置 63408 B、bufferObject.1 は 98304 B
        raise SystemExit("反射体の凹凸の表が bufferObject.1 に収まらない")
    data = [reflector_map_words(maps[texture]) for texture in textures]
    count = len(textures) * REFLECTOR_MAP_VEC4S
    lines = [
        "/*",
        f" * 反射体の面の凹凸と抜き (ラプラシアンの 4 段のミップ、テクセルごとの傾きと明るさ、アルファのビット列)。ブロック x {REFLECTOR_MAP_VEC4S} uvec4。添字 j は SSBO の lightMasks の REFLECTOR_MAP_BASE からの位置",
        f" * {GENERATED_NOTE.replace('tools/id_tables.py', 'tools/reflector_maps.json')}",
        " * 中身の意味は lib/buffers/block_data.glsl の lightMasks。ブロックの順は lib/ids/reflector_ids.glsl の reflectorMapIndex",
        " */",
        "#ifndef LIGHT_REFLECTOR_MAP_DATA_GLSL",
        "#define LIGHT_REFLECTOR_MAP_DATA_GLSL",
        "",
        '//@include "/lib/settings/surface.glsl"',
        "",
        "// 要素ごとの switch は 256 case を超えると全 case が 0 を返し、1 本の大きな定数配列も NVIDIA のリンクが重い",
        "// ページ単位の switch と短い定数配列に分け、setup でだけ引く",
    ]
    chunk_size = REFLECTOR_MAP_CHUNK_SIZE
    chunks = range(0, count, chunk_size)
    for chunk, start in enumerate(chunks):
        end = min(start + chunk_size, count)
        size = end - start
        lines.append(f"const uvec4 REFLECTOR_MAP_DATA_{chunk}[{size}] = uvec4[{size}](")
        for index in range(start, end):
            block, entry = divmod(index, REFLECTOR_MAP_VEC4S)
            values = [f"0x{word:08X}u" for word in data[block][entry * 4:entry * 4 + 4]]
            suffix = ")," if index + 1 < end else ")"
            if entry == REFLECTOR_MAP_FACET_PARAMS:
                lines += ["#if REFLECTOR_CAUSTIC_STRENGTH != 100", "    uvec4(" + ", ".join(values) + suffix, "#else"]
                values[2:] = ["0x00000000u", "0x00000000u"]
                lines += ["    uvec4(" + ", ".join(values) + suffix, "#endif"]
            else:
                lines.append("    uvec4(" + ", ".join(values) + suffix)
        lines += [");", ""]
    last_chunk = len(chunks) - 1
    lines += [
        "uvec4 reflectorMapStatic(int j) {",
        f"    switch (j / {chunk_size}) {{",
        *(f"        case {chunk}: return REFLECTOR_MAP_DATA_{chunk}[j % {chunk_size}];" for chunk in range(last_chunk)),
        f"        default: return REFLECTOR_MAP_DATA_{last_chunk}[j % {chunk_size}];",
        "    }",
        "}",
        "",
        "#endif",
        "",
    ]
    return "\n".join(lines)


def generated(shaders: Path = SHADERS) -> dict[Path, str]:
    check_tables()
    data = json.loads(BLOCK_COLORS.read_text(encoding="utf-8"))
    colors: dict[str, list[int]] = data["colors"]
    tops: dict[str, list[int]] = data.get("top", {})
    masks = json.loads(LIGHT_MASKS.read_text(encoding="utf-8"))["lights"]
    colored, palette, palette_top = color_blocks(colors, tops)
    ids = shaders / "lib" / "ids"
    item_gates, item_metal = item_metal_tables()
    return {
        shaders / "block.properties": render("block", block_property_entries() + colored, metal_blocks()),
        shaders / "item.properties": render("item", light_item_entries(), item_gates, item_metal),
        shaders / "entity.properties": render_entity_properties(),
        ids / "block_albedo.glsl": render_albedo_glsl(colors, tops, palette, palette_top),
        ids / "block_ids.glsl": render_block_ids(colored, masks),
        ids / "light_ids.glsl": render_light_ids(),
        ids / "reflector_ids.glsl": render_reflector_ids(),
        ids / "entity_ids.glsl": render_entity_ids(),
        shaders / "lib" / "light" / "light_table_data.glsl": render_light_table_data(),
        shaders / "lib" / "light" / "light_mask_data.glsl": render_light_mask_data(masks),
        shaders / "lib" / "light" / "reflector_map_data.glsl": render_reflector_map_data(
            json.loads(REFLECTOR_MAPS.read_text(encoding="utf-8"))["maps"]),
    }


def check(shaders: Path = SHADERS) -> list[str]:
    return generated_check(generated, shaders, "gen_block_properties.py")


def main() -> int:
    return cli(generated, "gen_block_properties.py")


if __name__ == "__main__":
    sys.exit(main())
