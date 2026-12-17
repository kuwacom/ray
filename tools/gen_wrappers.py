"""
ディメンション別ラッパー (shaders/world0, world-1, world1) と、shaders.properties の program.*.enabled を生成する

ラッパーは `#version` + ディメンション define + 本体ごとのマクロ + `/program/<本体>` の include だけのファイル。
プログラムと本体、本体に渡すマクロの対応は PROGRAMS と BODIES の表で持つ。
本体は shaders/program/<モジュール>/ に 1 セットだけ置く (BSL / Bliss 方式)。

設定で止めるプログラムは DISABLED の表で持ち、shaders.properties の `BEGIN GENERATED program enables` と
`END GENERATED program enables` の間に、ディメンションごとのフォルダ付きの名前 (`program.world0/composite1_a.enabled`) で書く。
Iris はプログラムをフォルダ付きの名前で引くので、ディメンションは WORLDS から展開する。
properties は ASCII のみ (Iris は ISO-8859-1 で読む)。

使い方:
    uv run tools/gen_wrappers.py            # 足りないラッパーと properties の生成ブロックを書く
    uv run tools/gen_wrappers.py --force    # ラッパーを全部作り直す
    uv run tools/gen_wrappers.py --check    # 本体の欠落・ラッパーの過不足・本文の不一致・properties の古さを報告するだけ
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

import gen_settings
from lib import generated
from lib.paths import SHADERS
from lib.properties import PROPERTIES

# ディメンションフォルダ -> 定義するマクロ
WORLDS = {
    "world0": "WORLD_OVERWORLD",
    "world-1": "WORLD_NETHER",
    "world1": "WORLD_END",
}

# ステージ -> (本体の program/ からのパス, 本体の前に定義するマクロ)。None は BODIES の本体でマクロなし
Body = tuple[str, tuple[str, ...]]

FULLSCREEN_VSH: Body = ("common/fullscreen.vsh", ())

# 同名の本体 (マクロなし) の置き場: ラッパーのファイル名 -> program/ からのパス (モジュールごとの役割名)
BODIES: dict[str, str] = {
    # light
    "setup.csh": "light/setup_tables.csh",
    "begin.csh": "light/frame_begin.csh",
    "shadow_entities.vsh": "light/shadow_entities.vsh",
    "shadow_entities.gsh": "light/shadow_entities.gsh",
    "shadow_entities.fsh": "light/shadow_entities.fsh",
    "deferred.csh": "light/floodfill.csh",
    "deferred_a.csh": "light/light_bins.csh",
    "deferred_b.csh": "light/sky_height.csh",
    "deferred_c.csh": "surface/reflector_caustic.csh",
    "deferred1.csh": "light/block_light_trace.csh",
    "deferred2.fsh": "light/block_light_denoise.fsh",
    "deferred7.csh": "surface/puddle_reflect_candidates.csh",
    "deferred7_a.csh": "surface/puddle_reflect.csh",
    "deferred8.csh": "surface/glass_caustic.csh",
    "deferred9.csh": "surface/water_reflect_candidates.csh",
    "deferred9_a.csh": "surface/water_reflect.csh",
    # sky
    "setup1.csh": "sky/transmittance_lut.csh",
    "setup2.csh": "sky/multiscatter_lut.csh",
    "prepare.csh": "sky/skyview_lut.csh",
    "prepare1.csh": "sky/sun_sky_light.csh",
    "prepare2.csh": "sky/cloud_weather.csh",
    "prepare3.csh": "surface/clear_glass_reset.csh",
    "prepare4.csh": "light/glass_sprite_bake.csh",
    "deferred20.fsh": "sky/cloud_march.fsh",
    "deferred21.fsh": "sky/cloud_upscale.fsh",
    "deferred27.csh": "sky/faint_star_candidates.csh",
    "deferred28.fsh": "sky/faint_stars.fsh",
    "composite_b.csh": "sky/reflector_fog.csh",
    "composite1_a.csh": "sky/fog_march.csh",
    "composite1.csh": "surface/mirror_trace.csh",
    "composite19.fsh": "sky/fog_apply.fsh",
    "composite20_a.csh": "surface/spark_screen_apply.csh",
    "composite3.csh": "sky/rain_splash.csh",
    "composite3_a.csh": "sky/rain_far_select.csh",
    "composite4.csh": "sky/rain_resolve.csh",
    "gbuffers_skybasic.vsh": "sky/vanilla_sky.vsh",
    "gbuffers_skybasic.fsh": "sky/vanilla_sky.fsh",
    "gbuffers_skytextured.vsh": "sky/sun_moon.vsh",
    "gbuffers_skytextured.fsh": "sky/sun_moon.fsh",
    "gbuffers_clouds.vsh": "sky/vanilla_clouds.vsh",
    "gbuffers_clouds.fsh": "sky/vanilla_clouds.fsh",
    "gbuffers_weather.vsh": "sky/weather.vsh",
    "gbuffers_weather.fsh": "sky/weather.fsh",
    # surface
    "gbuffers_beaconbeam.vsh": "surface/beacon_beam.vsh",
    "gbuffers_beaconbeam.fsh": "surface/beacon_beam.fsh",
    "gbuffers_lightning.vsh": "surface/lightning.vsh",
    "gbuffers_lightning.fsh": "surface/lightning.fsh",
    "deferred10.csh": "surface/gi_raw.csh",
    "deferred10_a.csh": "surface/reflector_gi.csh",
    "deferred10_b.csh": "surface/offscreen_gi_update.csh",
    "deferred14.csh": "surface/offscreen_gi_resolve.csh",
    "deferred29.fsh": "surface/glass_frame_clear.fsh",
    "deferred11.fsh": "surface/gi_denoise.fsh",
    "deferred30.fsh": "surface/opaque_shading.fsh",
    "deferred31.vsh": "sky/rain_clear.vsh",
    "deferred31.fsh": "sky/rain_clear.fsh",
    "composite.csh": "surface/reflection_trace.csh",
    "composite_a.csh": "surface/reflection_filter.csh",
    "composite1.fsh": "surface/water_trace.fsh",
    "composite1_b.csh": "surface/glass_frame_resolve.csh",
    "composite2.csh": "surface/water_curtain.csh",
    "composite2_a.csh": "surface/water_barrier.csh",
    "composite2_b.csh": "surface/clear_glass_reflection.csh",
    "composite2_c.csh": "surface/water_refraction_resolve.csh",
    "composite2_d.csh": "surface/water_entity_refraction.csh",
    "composite2_f.csh": "surface/water_near_glint.csh",
    "composite2.fsh": "surface/translucent_composite.fsh",
    # post
    "composite18.csh": "post/dof_tiles.csh",
    "composite20.fsh": "post/taa.fsh",
    "composite21.fsh": "post/motion_blur.fsh",
    "composite21_a.csh": "post/shutter_state.csh",
    "composite22.csh": "post/dof_near.csh",
    "composite22_a.csh": "post/dof_background.csh",
    "composite22.fsh": "post/dof.fsh",
    "composite23.fsh": "post/bloom_down.fsh",
    "composite24.fsh": "post/bloom_blur.fsh",
    "composite25.csh": "post/exposure_autofocus.csh",
    "composite25_a.csh": "post/glass_autofocus.csh",
    "composite26.csh": "post/analog_smear.csh",
    "final.fsh": "post/final.fsh",
}


def shared(body: str, macro: str, stages: tuple[str, ...] = ("vsh", "fsh")) -> dict[str, Body]:
    """複数のプログラムが 1 つの本体を共有し、マクロで分岐する"""
    return {s: (f"{body}.{s}", (macro,)) for s in stages}


def fullscreen(*own_stages: str) -> dict[str, Body | None]:
    """全画面クアッドの頂点シェーダーは共有し、残りのステージは同名の本体を使う"""
    return {"vsh": FULLSCREEN_VSH, **{s: None for s in own_stages}}


SHADOW_TERRAIN: dict[str, Body | None] = {"vsh": ("light/shadow_terrain.vsh", ()), "fsh": ("light/shadow_terrain.fsh", ())}

# プログラム名 -> ステージ。docs/architecture.md のパイプライン表と一致させる
# ステージを list で書いたものは、すべて BODIES の本体でマクロなし
PROGRAMS: dict[str, list[str] | dict[str, Body | None]] = {
    # setup (起動時 1 回)
    "setup": ["csh"],
    "setup1": ["csh"],
    "setup2": ["csh"],
    # begin (shadow の前)
    "begin": ["csh"],
    # shadow。地形は solid / cutout / water で受け、shadow は専用のプログラムが無いジオメトリの受け皿
    # (Iris 1.8 未満は全ジオメトリが shadow に来る。新しい Iris の地形を shadow から外し、受け皿だけの処理を地形に掛けない)
    "shadow": {**shared("light/shadow_terrain", "PROGRAM_SHADOW_FALLBACK"), "gsh": ("light/shadow_fallback.gsh", ())},
    # 不透明の段はアルファテストを外す (PROGRAM_SHADOW_SOLID)
    "shadow_solid": shared("light/shadow_terrain", "PROGRAM_SHADOW_SOLID"),
    "shadow_cutout": SHADOW_TERRAIN,
    "shadow_water": SHADOW_TERRAIN,
    "shadow_entities": ["vsh", "gsh", "fsh"],
    # ブロックエンティティ用。本体は shadow_entities と共通 (light モジュール)
    "shadow_block": shared("light/shadow_entities", "PROGRAM_SHADOW_BLOCK", ("vsh", "gsh", "fsh")),
    # prepare (shadow の後, gbuffers の前)
    "prepare": ["csh"],
    "prepare1": ["csh"],
    "prepare2": ["csh"],
    "prepare3": ["csh"],
    "prepare4": ["csh"],
    # gbuffers
    "gbuffers_basic": shared("surface/gbuffers_solid", "GBUF_BASIC"),
    "gbuffers_line": shared("surface/gbuffers_solid", "GBUF_LINE"),
    "gbuffers_textured": shared("surface/gbuffers_solid", "GBUF_TEXTURED"),
    "gbuffers_textured_lit": shared("surface/gbuffers_solid", "GBUF_TEXTURED_LIT"),
    "gbuffers_skybasic": ["vsh", "fsh"],
    "gbuffers_skytextured": ["vsh", "fsh"],
    "gbuffers_clouds": ["vsh", "fsh"],
    "gbuffers_terrain": shared("surface/gbuffers_solid", "GBUF_TERRAIN"),
    "gbuffers_damagedblock": shared("surface/gbuffers_overlay", "GBUF_DAMAGEDBLOCK"),
    "gbuffers_block": shared("surface/gbuffers_solid", "GBUF_BLOCK"),
    "gbuffers_beaconbeam": ["vsh", "fsh"],
    "gbuffers_entities": shared("surface/gbuffers_solid", "GBUF_ENTITIES"),
    "gbuffers_entities_translucent": shared("surface/gbuffers_translucent", "GBUF_ENTITIES_TRANSLUCENT"),
    "gbuffers_block_translucent": shared("surface/gbuffers_translucent", "GBUF_BLOCK_TRANSLUCENT"),
    "gbuffers_armor_glint": shared("surface/gbuffers_overlay", "GBUF_ARMOR_GLINT"),
    "gbuffers_spidereyes": shared("surface/gbuffers_overlay", "GBUF_SPIDEREYES"),
    "gbuffers_hand": shared("surface/gbuffers_solid", "GBUF_HAND"),
    "gbuffers_particles": shared("surface/gbuffers_solid", "GBUF_PARTICLES"),
    "gbuffers_weather": ["vsh", "fsh"],
    "gbuffers_lightning": ["vsh", "fsh"],
    "gbuffers_water": shared("surface/gbuffers_translucent", "GBUF_WATER"),
    "gbuffers_hand_water": shared("surface/gbuffers_translucent", "GBUF_HAND_WATER"),
    "gbuffers_particles_translucent": shared("surface/gbuffers_translucent", "GBUF_PARTICLES_TRANSLUCENT"),
    # deferred
    # deferred_c は金属・鉱物の反射光のコースティクスの光子 (floodfill の反射体の一覧の後、deferred10_a の前)
    "deferred": ["csh", "csh_a", "csh_b", "csh_c"],
    "deferred1": ["csh"],
    "deferred2": fullscreen("fsh"),
    # Iris は無効な接尾辞で読み込みを打ち切るので、ガラスの透過と水面は反射体と独立した番号に置く
    "deferred7": ["csh", "csh_a"],
    "deferred8": ["csh"],
    "deferred9": {"csh": None, "csh_a": None, "csh_b": ("surface/water_reflect.csh", ("WATER_TRANSMIT_PASS",))},
    # deferred10_a は反射光を GI の生値に足す (GI と 1 本にするとリンクが超線形に伸びる)
    "deferred10": ["csh", "csh_a", "csh_b"],
    "deferred11": fullscreen("fsh"),
    # GI の蓄積の後の空間フィルタ。2 段目 (GI_DENOISE 4) は同じ本体を倍の間隔で
    "deferred12": {"vsh": FULLSCREEN_VSH, "fsh": ("surface/gi_filter.fsh", ())},
    "deferred13": {"vsh": FULLSCREEN_VSH, "fsh": ("surface/gi_filter.fsh", ("GI_FILTER_WIDE",))},
    "deferred14": ["csh"],
    "deferred20": fullscreen("fsh"),
    "deferred21": fullscreen("fsh"),
    "deferred27": ["csh"],
    "deferred28": fullscreen("fsh"),
    "deferred29": fullscreen("fsh"),
    "deferred30": fullscreen("fsh"),
    "deferred31": ["vsh", "fsh"],
    # composite
    # composite_a は composite の反射を空間でぼかす (Iris が compute の間にバリアを入れる)
    # composite_b は反射光の光芒を composite1_a の書き先の枠に置く (fog_march と 1 本にするとリンクが伸びる)
    "composite": ["csh", "csh_a", "csh_b"],
    # 接尾辞付きの compute は途中が無効だと以降も読まれない。VL と独立な SSR は接尾辞なしに置く
    "composite1": fullscreen("fsh", "csh", "csh_a", "csh_b"),
    # composite2_a は composite1 の imageStore の後のバリアを Iris に出させる空の compute
    "composite2": {**fullscreen("fsh", "csh", "csh_a", "csh_b", "csh_c", "csh_d"),
                   "csh_e": ("surface/glass_frame_resolve.csh", ("GLASS_FRAME_SHARED_PASS",)),
                   "csh_f": None},
    # composite3 は雨の跳ねを雨筋と同じ層に描き足す (霧の composite19 より前)
    "composite3": ["csh"],
    "composite3_a": ["csh"],
    "composite4": ["csh"],
    # 画面空間の光芒の 3 パス。ラッパーは #define 名前 しか書けないので、パスはマクロの有無で分ける
    "composite12": {"vsh": FULLSCREEN_VSH, "fsh": ("sky/godrays.fsh", ("GODRAYS_PASS_0",))},
    "composite13": {"vsh": FULLSCREEN_VSH, "fsh": ("sky/godrays.fsh", ("GODRAYS_PASS_1",))},
    "composite14": {"vsh": FULLSCREEN_VSH, "fsh": ("sky/godrays.fsh", ("GODRAYS_PASS_2",))},
    # composite18 は被写界深度の前ボケのタイル。composite22 の compute が周りへ広げる前に、間のパスでバリアが要る
    "composite18": ["csh"],
    "composite19": fullscreen("fsh"),
    "composite20": fullscreen("fsh", "csh_a"),
    # composite21_a はシャッター速度の反映の状態をフレームに 1 回進める (fragment より先に走る)
    "composite21": fullscreen("fsh", "csh_a"),
    "composite22": fullscreen("fsh", "csh", "csh_a"),
    "composite23": fullscreen("fsh"),
    "composite24": fullscreen("fsh"),
    "composite25": ["csh", "csh_a"],
    "composite26": ["csh"],
    # アナログの現像: final の本体の現像までを表示値で colortex0 に書く (final は表示値の近傍を読む記録の段になる)
    "composite27": {"vsh": FULLSCREEN_VSH, "fsh": ("post/final.fsh", ("FINAL_DEVELOP_PASS",))},
    "final": fullscreen("fsh"),
}


def stage_file(name: str, stage: str) -> str:
    """csh_a -> name_a.csh のようにステージ名をファイル名へ変換する"""
    if stage.startswith("csh_"):
        return f"{name}_{stage[4:]}.csh"
    return f"{name}.{stage}"


def stage_bodies(name: str) -> dict[str, Body]:
    """ラッパーのファイル名 -> (本体, マクロ)"""
    spec = PROGRAMS[name]
    stages = {s: None for s in spec} if isinstance(spec, list) else spec
    result: dict[str, Body] = {}
    for stage, body in stages.items():
        file_name = stage_file(name, stage)
        result[file_name] = body if body is not None else (BODIES[file_name], ())
    return result


def version_line(file_name: str) -> str:
    # compute と line は core プロファイル、それ以外は Iris 推奨の compatibility
    # Iris は line を常に core の変換に通すが compatibility の語を残すので、Mesa がコンパイルを拒む
    core = file_name.endswith(".csh") or file_name.startswith("gbuffers_line.")
    return "#version 460" if core else "#version 460 compatibility"


def wrapper_text(file_name: str, world_define: str, body: Body) -> str:
    path, macros = body
    lines = [version_line(file_name), f"#define {world_define}"]
    lines += [f"#define {m}" for m in macros]
    lines.append(f'#include "/program/{path}"')
    return "\n".join(lines) + "\n"


def expected_wrappers() -> dict[str, Body]:
    return {f: b for n in PROGRAMS for f, b in stage_bodies(n).items()}


@dataclass(frozen=True)
class Disable:
    """
    ### Disable
    設定で止めるプログラム。condition (properties の `#if` の行。None なら常に) が真のとき、
    worlds のディメンションで programs (Iris のプログラム名。拡張子なし、compute の接尾辞付きは `composite1_a`) を無効にする
    """

    programs: tuple[str, ...]
    condition: str | None = None
    worlds: tuple[str, ...] = tuple(WORLDS)
    comment: str = ""


# shaders.properties の program.*.enabled = false。並びはそのまま出力に写す (ディメンション -> プログラムの順)
WATER_TRANSMIT_OFF = "!defined WATER_LAMP_CAUSTICS || WATER_CAUSTICS_STRENGTH == 0"
WATER_CAUSTIC_OFF = "!defined WATER_WAVES || !defined REFLECTOR_LIGHT || (GI_MODE == 0 && AO_MODE == 0)"
WATER_POINT_OFF = "!defined REFLECTOR_BLOCKLIGHT || REFLECTOR_CAUSTIC_LIGHTS == 0"
PUDDLE_OFF = "!defined PUDDLE_CAUSTICS || !defined RAIN_PUDDLES"
WATER_OFFSCREEN_GI_OFF = "!defined WATER_OFFSCREEN_GI || GI_MODE != 3 || WATER_REFRACTION < 1 || WATER_REFRACTION_MODE != 2"
WATER_REFRACTION_D_OFF = "WATER_REFRACTION < 1 || WATER_REFRACTION_MODE != 2"
WATER_REFRACTION_ENTITIES_OFF = f"{WATER_REFRACTION_D_OFF} || !defined WATER_REFRACTION_ENTITIES || LIGHT_OCCLUSION_MODE != 1 || !defined LIGHT_ENTITY_OCCLUSION"
WATER_NEAR_GLINT_OFF = "!defined WATER_WAVES || !defined WATER_NEAR_GLINT"
GLASS_FRAME_REFRACTION_OFF = "GLASS_SMOOTH_FRAME < 2 || TRANSLUCENT_BLOCK_MATERIAL == 0 || TRANSLUCENT_BLOCK_REFRACTION_MODE == 0 || VOXEL_VOLUME == 0"
GLASS_FRAME_SHARED_OFF = (f"({GLASS_FRAME_REFRACTION_OFF}) || !defined TRANSLUCENT_BLOCK_REFRACTION_TRACE"
                          f" || TRANSLUCENT_BLOCK_MATERIAL != 2 || ({WATER_REFRACTION_D_OFF}) || DEBUG_VIEW == 16")
GLASS_REFLECTION_OFF = "BLOCK_REFLECTIONS < 2 && (BLOCK_REFLECTIONS >= 0 || REFLECTIONS < 2)"
# lib/settings/internal.glsl の RAY_GLASS_CAUSTIC_ALL_MIRROR と同じ条件
GLASS_CAUSTIC_ALL_MIRROR = (
    "TRANSLUCENT_BLOCK_MATERIAL > 0 && (TRANSLUCENT_BLOCK_REFRACTION_MODE < 2 || !defined TRANSLUCENT_BLOCK_CAUSTIC_CLEAR)"
    " && (GLASS_REFLECTANCE_PRESET == 4 || (GLASS_REFLECTANCE_PRESET == 0 && "
    + " && ".join(f"GLASS_REFLECTANCE_C_{kind} == 100" for kind in (
        "CLEAR", "WHITE", "ORANGE", "MAGENTA", "LIGHT_BLUE", "YELLOW", "LIME", "PINK", "GRAY", "LIGHT_GRAY",
        "CYAN", "PURPLE", "BLUE", "BROWN", "GREEN", "RED", "BLACK",
    )) + "))"
)
CELESTIAL_WORLDS = ("world0", "world1")
DISABLED: list[Disable] = [
    Disable(("prepare3",), f"#if ({GLASS_REFLECTION_OFF}) && defined TRANSLUCENT_BLOCK_REFRACTION_TRACE && TRANSLUCENT_BLOCK_REFRACTION_MODE > 0 && TRANSLUCENT_BLOCK_MATERIAL == 2 && WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2 && VOXEL_VOLUME > 0"),
    Disable(("prepare4",), "#if TRANSLUCENT_BLOCK_MATERIAL != 2"),
    # Iris は欠けた接尾辞で読み込みを止めるので、方式 D が有効なら _b は空のパスを残す
    Disable(("composite2_b",), f"#if ({GLASS_REFLECTION_OFF}) && ({WATER_REFRACTION_D_OFF})", ("world-1", "world1")),
    Disable(("composite2_c",), f"#if {WATER_REFRACTION_D_OFF}", ("world-1", "world1")),
    Disable(("composite2_d",), f"#if ({WATER_REFRACTION_ENTITIES_OFF}) && ({GLASS_FRAME_SHARED_OFF})", ("world-1", "world1")),
    Disable(("composite2_e",), f"#if {GLASS_FRAME_SHARED_OFF}", ("world-1", "world1")),
    # 昼の近景のきらめきが有効なら _f まで連番を保ち、屈折を使わない compute は空のパスを残す
    Disable(("composite2_b",), f"#if ({GLASS_REFLECTION_OFF}) && ({WATER_REFRACTION_D_OFF}) && ({WATER_NEAR_GLINT_OFF})", ("world0",)),
    Disable(("composite2_c",), f"#if ({WATER_REFRACTION_D_OFF}) && ({WATER_NEAR_GLINT_OFF})", ("world0",)),
    Disable(("composite2_d",), f"#if ({WATER_REFRACTION_ENTITIES_OFF}) && ({GLASS_FRAME_SHARED_OFF}) && ({WATER_NEAR_GLINT_OFF})", ("world0",)),
    Disable(("composite2_e",), f"#if ({GLASS_FRAME_SHARED_OFF}) && ({WATER_NEAR_GLINT_OFF})", ("world0",)),
    Disable(("composite2_f",), f"#if {WATER_NEAR_GLINT_OFF}", ("world0",)),
    Disable(("composite2_f",), worlds=("world-1", "world1")),
    Disable(("composite20_a",), "#ifndef FIREWORK_GLOW"),
    Disable(("composite3",), "#ifndef RAIN_SPLASH", ("world0",)),
    Disable(("composite3",), None, ("world-1", "world1"), "Rain splashes need rain"),
    Disable(("composite3_a",), "#if RAIN_PARTICLES_MODE != 1 || !defined RAIN_FAR_LAMPS", ("world0",)),
    Disable(("composite3_a",), None, ("world-1", "world1"), "Distant rain needs rain"),
    # colortex13 の裏表は composite19 でも戻すため、雨のない次元も頂点だけ動かして裏返す
    Disable(("deferred31",), "#if RAIN_PARTICLES_MODE == 0 && !defined RAIN_SPLASH"),
    Disable(("composite4",), "#if RAIN_PARTICLES_MODE == 0 && !defined RAIN_SPLASH", ("world0",)),
    Disable(("composite4",), None, ("world-1", "world1"), "Rain resolve needs rain"),
    Disable(("deferred1", "deferred2"), "#ifndef LIGHT_SHADOWS"),
    Disable(("deferred10", "deferred11"), "#if GI_MODE == 0 && AO_MODE == 0"),
    Disable(("deferred12",), "#if GI_MODE == 0 || GI_DENOISE < 3"),
    Disable(("deferred13",), "#if GI_MODE == 0 || GI_DENOISE < 4"),
    # Iris は欠けた接尾辞で読み込みを止めるので、間接光が有効なら _a は空のパスを残す
    Disable(("deferred10_a",), f"#if (!defined REFLECTOR_LIGHT || (GI_MODE == 0 && AO_MODE == 0)) && ({WATER_OFFSCREEN_GI_OFF})"),
    Disable(("deferred10_b",), f"#if {WATER_OFFSCREEN_GI_OFF}"),
    Disable(("deferred14",), f"#if {WATER_OFFSCREEN_GI_OFF} || WATER_OFFSCREEN_GI_QUALITY != 1"),
    # lib/light/reflector_near.glsl の REFLECTOR_CAUSTIC と同じ条件 (properties からは internal.glsl の #undef が見えないので親の設定も書く)
    Disable(("deferred_c",), "#if !defined REFLECTOR_LIGHT || (GI_MODE == 0 && AO_MODE == 0)"
            " || (REFLECTOR_GLASS_CAUSTIC_MODE == 0 && (REFLECTOR_PATTERN_MODE != 1 || (!defined REFLECTOR_GEM_PATTERN && !defined REFLECTOR_METAL_PATTERN)))"
            " || (!defined REFLECTOR_SUN && (!defined REFLECTOR_BLOCKLIGHT || REFLECTOR_CAUSTIC_LIGHTS == 0))", CELESTIAL_WORLDS),
    # ネザーには天体の平行光がないので点光源の光子だけ
    Disable(("deferred_c",), "#if !defined REFLECTOR_LIGHT || (GI_MODE == 0 && AO_MODE == 0)"
            " || (REFLECTOR_GLASS_CAUSTIC_MODE == 0 && (REFLECTOR_PATTERN_MODE != 1 || (!defined REFLECTOR_GEM_PATTERN && !defined REFLECTOR_METAL_PATTERN)))"
            " || !defined REFLECTOR_BLOCKLIGHT || REFLECTOR_CAUSTIC_LIGHTS == 0", ("world-1",)),
    Disable(("deferred7", "deferred7_a"), f"#if {WATER_CAUSTIC_OFF} || {PUDDLE_OFF}"
            f" || (!defined REFLECTOR_SUN && ({WATER_POINT_OFF}))", ("world0",)),
    Disable(("deferred7", "deferred7_a"), worlds=("world-1", "world1")),
    Disable(("deferred8",), "#if (TRANSLUCENT_BLOCK_REFRACTION_MODE == 0 && TRANSLUCENT_BLOCK_CAUSTIC_MODE == 0) || (!defined TRANSLUCENT_BLOCK_CAUSTIC_CLEAR && !defined GLASS_CAUSTIC_STAINED)"
            f" || ({GLASS_CAUSTIC_ALL_MIRROR})", CELESTIAL_WORLDS),
    Disable(("deferred8",), "#if TRANSLUCENT_BLOCK_CAUSTIC_MODE == 0 || REFLECTOR_CAUSTIC_LIGHTS == 0 || (!defined TRANSLUCENT_BLOCK_CAUSTIC_CLEAR && !defined GLASS_CAUSTIC_STAINED)"
            f" || ({GLASS_CAUSTIC_ALL_MIRROR})",
            ("world-1",), "Only local lights contribute in the Nether"),
    # 透過は候補と _a (空でも可) を残し、Iris の連番を切らない
    Disable(("deferred9", "deferred9_a"), f"#if {WATER_CAUSTIC_OFF} || (({WATER_TRANSMIT_OFF} || {WATER_POINT_OFF})"
            f" && (!defined WATER_REFLECT_LIGHT || (!defined REFLECTOR_SUN && ({WATER_POINT_OFF}))))", CELESTIAL_WORLDS),
    Disable(("deferred9", "deferred9_a"), f"#if {WATER_CAUSTIC_OFF} || {WATER_POINT_OFF}"
            f" || (!defined WATER_REFLECT_LIGHT && ({WATER_TRANSMIT_OFF}))", ("world-1",), "For water placed by commands or mods"),
    Disable(("deferred9_b",), f"#if {WATER_CAUSTIC_OFF} || {WATER_POINT_OFF} || {WATER_TRANSMIT_OFF}"),
    # 空のレイの先の列の高さ場 (lib/settings/internal.glsl の GI_SKY_HEIGHT と同じ条件。properties からは #undef が見えないので親の設定も書く)
    # Iris は欠けた接尾辞で読み込みを止めるので、ガラスの反射光子 (deferred_c) を使う時は空の高さ場がなくても空のパスを置く
    Disable(("deferred_b",), "#if (!defined GI_SKY_HEIGHTFIELD || defined GI_VANILLA_SKYLIGHT || !defined VOXEL_LOD"
            " || VOXEL_FAR_RANGE == 0 || (GI_MODE == 0 && AO_MODE == 0))"
            " && (REFLECTOR_GLASS_CAUSTIC_MODE == 0 || !defined REFLECTOR_LIGHT || (GI_MODE == 0 && AO_MODE == 0)"
            " || (!defined REFLECTOR_SUN && (!defined REFLECTOR_BLOCKLIGHT || REFLECTOR_CAUSTIC_LIGHTS == 0)))", ("world0",)),
    Disable(("deferred_b",), "#if REFLECTOR_GLASS_CAUSTIC_MODE == 0 || !defined REFLECTOR_LIGHT || (GI_MODE == 0 && AO_MODE == 0)"
            " || (!defined REFLECTOR_SUN && (!defined REFLECTOR_BLOCKLIGHT || REFLECTOR_CAUSTIC_LIGHTS == 0))", ("world1",),
            "Keep the compute sequence contiguous when glass reflection caustics are active"),
    Disable(("deferred_b",), "#if REFLECTOR_GLASS_CAUSTIC_MODE == 0 || !defined REFLECTOR_LIGHT || (GI_MODE == 0 && AO_MODE == 0)"
            " || !defined REFLECTOR_BLOCKLIGHT || REFLECTOR_CAUSTIC_LIGHTS == 0", ("world-1",),
            "Keep the compute sequence contiguous when glass reflection caustics are active"),
    Disable(("deferred20", "deferred21", "prepare2"), "#if CLOUDS < 2", ("world0",)),
    Disable(("deferred28",), "#if !defined STAR_CATALOG || !defined STARS", ("world0",)),
    Disable(("deferred27",), "#if !defined STAR_CATALOG || !defined STARS || !defined STAR_FAINT || SKY_ZOOM_DETAIL == 0", ("world0",)),
    Disable(("deferred27",), None, ("world-1", "world1"), "Zoomed star candidates belong to the real Overworld sky"),
    Disable(("deferred28",), None, ("world-1", "world1"), "Statistical faint stars belong to the real Overworld sky"),
    Disable(("setup1", "setup2", "prepare", "prepare2", "deferred20", "deferred21"), None, ("world-1", "world1"),
            "Dimensions without a sky skip the atmosphere LUTs and clouds"),
    Disable(("composite12", "composite13", "composite14"), "#ifndef GODRAYS", ("world0",)),
    Disable(("composite12", "composite13", "composite14"), None, ("world-1", "world1"),
            "Screen-space god rays need the sun"),
    Disable(("setup1", "setup2", "prepare"), "#if ATMOSPHERE_MODE == 0", ("world0",)),
    Disable(("composite", "composite_a"), "#if REFLECTIONS == 0 && BLOCK_REFLECTIONS <= 0"),
    Disable(("composite1_a",), f"#if !defined VL && (({GLASS_FRAME_REFRACTION_OFF}) || !({GLASS_FRAME_SHARED_OFF}))"),
    Disable(("composite1_b",), f"#if ({GLASS_FRAME_REFRACTION_OFF}) || !({GLASS_FRAME_SHARED_OFF})"),
    Disable(("deferred29",), f"#if {GLASS_FRAME_REFRACTION_OFF}"),
    # properties からは internal.glsl の #undef が見えないので親の REFLECTOR_LIGHT も条件に書く
    Disable(("composite_b",), "#if !defined VL || !defined REFLECTOR_LIGHT || (!defined REFLECTOR_FOG && !defined REFLECTOR_WATER_FOG)"),
    Disable(("composite20",), "#ifndef TAA"),
    # シャッター速度の反映はモーションブラーが OFF でもシャッターのぶれを掛ける
    Disable(("composite21",), "#if !defined MOTION_BLUR && !defined SHUTTER"),
    Disable(("composite21_a",), "#ifndef SHUTTER"),
    Disable(("composite18", "composite22"), "#ifndef DOF"),
    # 水の屈折か反射の面表を借りる。表を作らない設定では通常の画面からの補間だけで足りる
    Disable(("composite22_a",), "#if !defined DOF || !defined DOF_BACKGROUND_TRACE || !(DOF_APERTURE_MODE == 0 && (EXPOSURE_MODE < 3 || EXPOSURE_MODE > 6) && LENS_PRESET != 10 && LENS_PRESET != 13 && LENS_PRESET != 19) || !((WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2) || (REFLECTION_VOXEL_TEXTURE > 0 && (REFLECTIONS >= 3 || BLOCK_REFLECTIONS >= 3)))"),
    # 局所トーンマップもブルームの縮小タイルを読む
    Disable(("composite23", "composite24"), "#if !defined BLOOM && LOCAL_TONEMAP == 0 && !(defined EXPOSURE_DR && (EXPOSURE_MODE == 1 || EXPOSURE_MODE == 2) && EXPOSURE_RESPONSE_MODE == 0)"),
    Disable(("composite25_a",), "#ifndef DOF_FOCUS_GLASS"),
    # properties からは internal.glsl の #undef が見えないので、アナログの効果は親の ANALOG も条件に書く
    Disable(("composite26",), "#if !defined ANALOG || !defined ANALOG_SMEAR"),
    Disable(("composite27",), "#ifndef ANALOG"),
]

ENABLES_BEGIN = "# BEGIN GENERATED program enables (tools/gen_wrappers.py)"
ENABLES_END = "# END GENERATED program enables"


def program_names() -> set[str]:
    """Iris のプログラム名 (拡張子なし) の一覧"""
    return {Path(f).stem for f in expected_wrappers()}


def render_enables() -> str:
    groups = []
    for d in DISABLED:
        lines = [f"# {d.comment}"] if d.comment else []
        if d.condition:
            lines.append(d.condition)
        lines += [f"program.{w}/{p}.enabled = false" for w in d.worlds for p in d.programs]
        if d.condition:
            lines.append("#endif")
        groups.append("\n".join(lines))
    text = "\n\n".join(groups)
    if not text.isascii():
        raise ValueError("DISABLED に ASCII 以外の文字がある (properties は ASCII のみ)")
    return text


def enables_problems(shaders: Path) -> list[str]:
    """DISABLED の名前の誤り (存在しないプログラム・ディメンション・設定)"""
    problems = []
    names = program_names()
    settings = gen_settings.parse_settings(shaders)
    for d in DISABLED:
        problems += [f"DISABLED: 未定義のプログラム {p}" for p in d.programs if p not in names]
        problems += [f"DISABLED: 未定義のディメンション {w}" for w in d.worlds if w not in WORLDS]
        cond = d.condition.split(None, 1)[1] if d.condition else ""
        for ident in re.findall(r"[A-Za-z_]\w*", cond):
            if ident not in settings and ident != "defined":
                problems.append(f"DISABLED: 条件 {d.condition} の {ident} が設定にない")
    return problems


def generated_properties(shaders: Path = SHADERS) -> dict[Path, str]:
    """shaders.properties の program.*.enabled の生成ブロックだけを差し替えた全文 (改行は LF)"""
    props = shaders / PROPERTIES
    text = generated.replace_block(props.read_bytes().decode("utf-8"), ENABLES_BEGIN, ENABLES_END, render_enables(), PROPERTIES)
    return {props: text.replace("\r\n", "\n")}


def check(shaders: Path = SHADERS) -> list[str]:
    """本体の欠落・ラッパーの過不足と不一致・properties の古さ (extra は報告するだけで数えない)"""
    wrappers = expected_wrappers()
    problems = enables_problems(shaders)
    for path in sorted({b[0] for b in wrappers.values()}):
        if not (shaders / "program" / path).exists():
            problems.append(f"[missing body] program/{path}")
    for world, define in WORLDS.items():
        wdir = shaders / world
        for f, body in wrappers.items():
            path = wdir / f
            if not path.exists():
                problems.append(f"[missing wrapper] {world}/{f}")
            elif path.read_bytes().decode("utf-8") != wrapper_text(f, define, body):
                problems.append(f"[mismatch wrapper] {world}/{f}")
        if wdir.exists():
            for p in wdir.iterdir():
                if p.name not in wrappers:
                    print(f"[extra wrapper] {world}/{p.name}")
    return problems + generated.check(generated_properties, shaders, "gen_wrappers.py")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    if args.check:
        problems = check()
        for p in problems:
            print(p)
        print("OK" if not problems else f"{len(problems)} problem(s)")
        return 1 if problems else 0

    wrappers = expected_wrappers()
    problems = enables_problems(SHADERS)
    for path in sorted({b[0] for b in wrappers.values()}):
        if not (SHADERS / "program" / path).exists():
            problems.append(f"[missing body] program/{path}")
    for p in problems:
        print(p)
    for world, define in WORLDS.items():
        wdir = SHADERS / world
        wdir.mkdir(parents=True, exist_ok=True)
        for f, body in wrappers.items():
            path = wdir / f
            text = wrapper_text(f, define, body)
            if path.exists() and not args.force and path.read_bytes().decode("utf-8") == text:
                continue
            path.write_text(text, encoding="utf-8", newline="\n")
        for p in wdir.iterdir():
            if p.name not in wrappers:
                print(f"[extra wrapper] {world}/{p.name}")
    if not problems:
        generated.write(generated_properties(SHADERS), SHADERS)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
