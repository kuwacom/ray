"""
Iris の前処理を簡易再現して glslangValidator で全プログラムをコンパイル検証する

再現している内容
- `#include "/..."` の絶対パス解決 (shaders/ 起点, 再帰)。ガード付きのファイルの 2 回目以降の include は差し込まない
  (Iris は毎回差し込むが、前処理の後の本文は同じ。膨らんだ本文を glslang やドライバに渡すと遅い)
- 設定 (#define / const) の値の差し替え。プロファイル (shaders.properties の profile.*) を適用可能
- Iris が自動定義するマクロ (MC_VERSION, IS_IRIS, MC_RENDER_STAGE_*, IRIS_FEATURE_* 等) の注入
- エラー行を元のファイル名・行番号へ戻して表示

あわせて静的チェックも行う
- //@include の宣言の漏れ (使う記号の定義元を宣言しているか)、宣言の循環・書き方、lib のガード名 (tools/include_deps.py)
- 本体の #include の生成ブロックが最新か (tools/gen_includes.py)
- プロファイルと検証用の組 (VALIDATION_SETS) が参照する設定が lib/settings/ に存在し、値が値リストにあるか
- ラッパー (shaders/world*) と shaders.properties の program.*.enabled の生成が最新か、止める条件の設定が存在するか (tools/gen_wrappers.py)
- lang (en_US / ja_JP) に全設定・全画面のラベルがあるか
- shaders.properties の screen に全設定が載っているか
- 能力の生成物 (tools/gen_capabilities.py) が最新か、MC_VERSION / IRIS_VERSION / MAX_COLOR_BUFFERS を生成物の外で使っていないか、
  RENDERTARGETS のカンマの後に空白が無いか

ローダー (tools/capabilities.py の ENVS: latest / mid / 1.7.6) ごとに、マクロを変えてコンパイルし、次も調べる (tools/loader_checks.py)
- iris.features.required の flag、bufferObject の添字、image の数、image と customTexture の形式の列挙
- 前処理の後に有効なプログラムが colortex の上限以上を使っていないか (失敗にする)
--full では、分け合う colortex の区間の外の読み書きも調べる (tools/check_slots.py --intervals の既定値 x 3 ディメンション)

使い方:
    uv run tools/validate_shaders.py                    # 高速: 既定値・world0 のみ + 前回成功から変わったものだけ
    uv run tools/validate_shaders.py --full             # 既定値 + 全プロファイルと検証用の組 (world0) + 既定値 (world-1, world1)
    uv run tools/validate_shaders.py --profile HIGH     # 指定プロファイルのみ (検証用の組の名前 ANALOG_P1 なども指定できる)
    uv run tools/validate_shaders.py --filter deferred  # ファイル名に文字列を含むものだけ
    uv run tools/validate_shaders.py --no-cache         # キャッシュを使わず全部コンパイルし直す
    uv run tools/validate_shaders.py --shaders <dir>    # 別のフォルダのシェーダーを検証する
    uv run tools/validate_shaders.py --env 1.7.6        # このローダーだけ (既定は ENVS の全部)
    uv run tools/validate_shaders.py --colortex-report <path>   # colortex の上限を超える使用の一覧を書く

キャッシュ (tools/.cache/validate.json): include を展開し設定を差し替えた後の本文のハッシュを、成功したものだけ記録する
本文には依存ファイルと設定値がすべて入っているので、どのファイルを変えても影響するプログラムだけが再コンパイルされる

速さ (--full は約 2 万 3 千組)
- 本文のキーは、コメントの外のどこからも参照されない define (有効・無効・値の差) と、参照されない注入マクロを無視する。
  設定の組やローダーが違っても、そのプログラムに効かない差だけなら同じ本文として 1 回だけ glslang に掛け、結果を全部の組に配る
- glslang は起動に約 0.15〜0.2 秒かかるので、1 回の起動に複数のファイルを渡す (拡張子で段が決まり、ファイルごとに別々にコンパイルされる)。
  出力が読み切れないファイルは 1 本ずつやり直す
- ローダーの検査 (Python) は同じ本文なら 1 回にして、ラッパーごとに別のプロセスで回す (プロセスが持つ include の展開を 1 つにする)
- 並列数 (--jobs) の既定は物理コア数まで (最大 8)。ゲームと並べる時は --jobs 2

glslangValidator の場所: 環境変数 RAY_GLSLANG > PATH 上の glslangValidator / glslang
"""

from __future__ import annotations

import argparse
import concurrent.futures as cf
import functools
import hashlib
import json
import multiprocessing
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
from collections import Counter
from dataclasses import dataclass, field, replace
from pathlib import Path

# gen_block_properties が numpy を読み込む。OpenBLAS は import だけで CPU 数に比例したスレッドの領域をコミットする
# (24 スレッドで約 750MB)。検査の子プロセスごとに積み上がって MemoryError になるので、読み込む前に 1 スレッドにする
for _blas in ("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS", "MKL_NUM_THREADS"):
    os.environ.setdefault(_blas, "1")

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_slots  # noqa: E402
import gen_block_properties  # noqa: E402
import gen_capabilities  # noqa: E402
import gen_includes  # noqa: E402
import gen_settings  # noqa: E402
import gen_wrappers  # noqa: E402
import include_deps  # noqa: E402
import loader_checks  # noqa: E402
from capabilities import ENVS, Env  # noqa: E402
from gen_settings import CONST_RE, DEFINE_RE, Option  # noqa: E402
from lib import affected  # noqa: E402
from lib.glsl_text import INCLUDE_RE  # noqa: E402
from lib.paths import CACHE, ROOT, SHADERS  # noqa: E402
from lib.properties import disabled_programs, read_properties_logical_lines, resolve_profile  # noqa: E402
from lib.rig.store import file_lock, write_bytes  # noqa: E402


PROPERTIES = SHADERS / "shaders.properties"
LANG_FILES = [SHADERS / "lang" / "en_US.lang", SHADERS / "lang" / "ja_JP.lang"]
WORLDS = ["world0", "world-1", "world1"]

# 検証用の設定の組。プロファイル (profile.*) に載せない機能 (ANALOG など) を ON にした本文を --full で検証する。
# 利用者の画面には出ない。値は Iris と同じく文字列 (bool は "true" / "false")
VALIDATION_SETS: dict[str, dict[str, str]] = {
    # 雲の動きへの対応 (CLOUD_MOTION)。既定は 1 なので、従来 (0)・履歴を使わない (2)・補間画素の無い解像度・バニラの形 (柱の縁)・
    # 履歴なし (CLOUD_TEMPORAL OFF)・雲の中の判定なし (視程 0) の経路
    "CLOUD_MOTION0": {"CLOUD_MOTION": "0"},
    "CLOUD_MOTION2": {"CLOUD_MOTION": "2"},
    "CLOUD_MOTION2_RES1": {"CLOUD_MOTION": "2", "CLOUD_RES": "1"},
    "CLOUD_MOTION1_RES1_VANILLA": {"CLOUD_RES": "1", "CLOUD_STYLE": "3"},
    "CLOUD_MOTION1_RES4_NO_TEMPORAL": {"CLOUD_RES": "4", "CLOUD_TEMPORAL": "false"},
    "CLOUD_MOTION1_NO_INTERIOR": {"CLOUD_INTERIOR_VISIBILITY": "0"},
    "ANALOG_P1": {"ANALOG": "true"},
    # ブルーミングと、ニーを外してトーンマップに戻る経路
    "ANALOG_P4_NO_KNEE": {"ANALOG": "true", "ANALOG_PRESET": "4", "ANALOG_KNEE": "false"},
    # カスタムの端の値と、プリセットに無い選択 (HDV・フィールド表示・光の色の筋・最近傍の色差)
    "ANALOG_CUSTOM": {"ANALOG": "true", "ANALOG_PRESET": "0", "ANALOG_C_FORMAT_MODE": "2", "ANALOG_INTERLACE_MODE": "1",
                      "ANALOG_C_SMEAR_TINT_MODE": "0", "ANALOG_C_CHROMA_UPSAMPLE_MODE": "1", "ANALOG_C_KNEE_POINT": "1.0",
                      "ANALOG_C_KNEE_RANGE": "1.0", "ANALOG_C_BLOOMING_LENGTH": "16", "ANALOG_C_DROPOUT_RATE": "60.0",
                      "ANALOG_C_FPN_STRENGTH": "2.0", "ANALOG_C_HOT_PIXELS_DENSITY": "0.003", "ANALOG_C_AGC_MAX": "4"},
    # 光の量の届く距離で、下限が上限より大きい端の値 (lightRange は下限を優先する)
    "LIGHT_FALLOFF_FLUX": {"LIGHT_FALLOFF_MODE": "1", "LIGHT_RANGE_MAJOR_MAX": "12.0", "LIGHT_RANGE_MAJOR_MIN": "32.0",
                           "LIGHT_RANGE_MINOR_MAX": "32.0", "LIGHT_RANGE_MINOR_MIN": "4.0"},
    # レベルに比例する届く距離と窓関数 (以前の方式。プロファイルはどれも光の量)
    "LIGHT_FALLOFF_LEVEL": {"LIGHT_FALLOFF_MODE": "0"},
    # 測光の選択 (既定でない重みと、ハイライト重点の上限の経路)
    "METERING_SPOT": {"EXPOSURE_METERING_MODE": "2"},
    "METERING_HIGHLIGHT": {"EXPOSURE_METERING_MODE": "4"},
    "METERING_PARTIAL": {"EXPOSURE_METERING_MODE": "5"},
    # DR の補正 (ブルームを切っても局所の明るさのタイルを作る経路)
    "EXPOSURE_DR": {"EXPOSURE_DR": "true"},
    "EXPOSURE_DR_NO_BLOOM": {"EXPOSURE_DR": "true", "BLOOM": "false"},
    # 古い方式の自動露出 (アナログと合わせる想定)
    "RESPONSE_VHS": {"EXPOSURE_RESPONSE_MODE": "1", "ANALOG": "true", "EXPOSURE_DR": "true"},
    "RESPONSE_DV": {"EXPOSURE_RESPONSE_MODE": "2", "ANALOG": "true"},
    # カメラの露出 (F 値・SS・ISO)。アナログでは ISO がゲインを決める。絞りの無いレンズ (Hologon) と、古い方式を選んだまま
    "EXPOSURE_CAMERA": {"EXPOSURE_MODE": "3", "DOF_APERTURE_MODE": "1"},
    "EXPOSURE_CAMERA_ANALOG": {"EXPOSURE_MODE": "3", "ANALOG": "true", "EXPOSURE_RESPONSE_MODE": "2", "LENS_PRESET": "10"},
    # カメラの自動露出 P (ISO オート・シャッターの反映・アナログのゲイン)、ISO オートなしで絞りの無いレンズ
    "EXPOSURE_CAMERA_P": {"EXPOSURE_MODE": "4", "SHUTTER": "true", "ANALOG": "true"},
    "EXPOSURE_CAMERA_P_FIXED": {"EXPOSURE_MODE": "4", "EXPOSURE_ISO_AUTO": "false", "LENS_PRESET": "10", "EXPOSURE_METERING_MODE": "4"},
    # M + ISO オート (シャッターの反映とアナログのゲイン)
    "EXPOSURE_CAMERA_M_ISO_AUTO": {"EXPOSURE_MODE": "3", "EXPOSURE_ISO_AUTO_M": "true", "SHUTTER": "true", "ANALOG": "true"},
    # A と S (S は 1 枚ずつのシャッター、A はアナログ)
    "EXPOSURE_CAMERA_A": {"EXPOSURE_MODE": "5", "ANALOG": "true", "EXPOSURE_METERING_MODE": "1"},
    "EXPOSURE_CAMERA_S": {"EXPOSURE_MODE": "6", "SHUTTER": "true", "SHUTTER_MODE": "1", "EXPOSURE_ISO_AUTO": "false", "EXPOSURE_INFO_MODE": "2"},
    # レンズの前のフィルター: ゲーム向けの露出で PL の見た目だけ、M で ND と PL、A で ND とシャッターの反映
    "CAMERA_PL": {"CAMERA_PL": "true"},
    "CAMERA_FILTER_M": {"EXPOSURE_MODE": "3", "CAMERA_ND": "10", "CAMERA_PL": "true"},
    "CAMERA_FILTER_A": {"EXPOSURE_MODE": "5", "CAMERA_ND": "6", "SHUTTER": "true"},
    # M + ISO オートで ND、反射なしと太陽月のテクスチャで PL、マニュアルで PL (理想の偏光子の 1 段)
    "CAMERA_FILTER_M_ISO_AUTO": {"EXPOSURE_MODE": "3", "EXPOSURE_ISO_AUTO_M": "true", "CAMERA_ND": "10"},
    "CAMERA_PL_NO_REFLECTIONS": {"CAMERA_PL": "true", "REFLECTIONS": "0"},
    "CAMERA_PL_SUN_TEXTURE": {"CAMERA_PL": "true", "SUN_MOON_STYLE": "0"},
    "CAMERA_PL_MANUAL": {"CAMERA_PL": "true", "EXPOSURE_MODE": "0"},
    # シャッター速度の反映 (モーションブラーを切っても composite21 が走る)
    "SHUTTER": {"SHUTTER": "true", "MOTION_BLUR": "false"},
    # 1 枚ずつ (SSBO 8 も確保する) とカメラの露出・アナログ
    "SHUTTER_FRAMES": {"SHUTTER": "true", "SHUTTER_MODE": "1", "EXPOSURE_MODE": "3", "ANALOG": "true"},
    # バニラのスカイライトとブロックライトを使わない (GI の方式ごと。RSM・SSGI・AO だけは空だけを見るボクセルのレイ、ボクセル RT は GI のレイが運ぶ)
    # 既定は「バニラのスカイライト OFF」(MINIMAL_RT 以上のプロファイル)。ON は MINIMAL・LITE・LITE_PLUS だけなので、GI の方式ごとの ON を別に持つ
    "NO_LIGHTMAP_RSM": {"GI_VANILLA_SKYLIGHT": "false", "LIGHT_VANILLA_BLOCKLIGHT": "false"},
    "NO_LIGHTMAP_SSGI": {"GI_VANILLA_SKYLIGHT": "false", "GI_MODE": "2"},
    "NO_LIGHTMAP_VOXEL": {"GI_VANILLA_SKYLIGHT": "false", "GI_MODE": "3", "REFLECTIONS": "3"},
    "NO_LIGHTMAP_AO_ONLY": {"GI_VANILLA_SKYLIGHT": "false", "GI_MODE": "0"},
    "VANILLA_SKYLIGHT_RSM": {"GI_VANILLA_SKYLIGHT": "true"},
    "VANILLA_SKYLIGHT_SSGI": {"GI_VANILLA_SKYLIGHT": "true", "GI_MODE": "2"},
    "VANILLA_SKYLIGHT_VOXEL": {"GI_VANILLA_SKYLIGHT": "true", "GI_MODE": "3", "REFLECTIONS": "3"},
    # 影と GI の LOD を全部切った本文と、端の値 (読みの LOD の分割・小物の境・細かく辿る長さ)
    "LOD_OFF": {"SHADOW_LOD": "false", "SHADOW_PROP_LOD": "false", "GI_SKY_COARSE": "false", "GI_MODE": "3", "VOXEL_RAY_LOD_MODE": "2"},
    "LOD_EDGE": {"SHADOW_LOD_TEXEL": "0.1", "SHADOW_LOD_BAND": "0.0", "SHADOW_LOD_SAMPLE_DIV": "8", "SHADOW_PROP_TEXEL": "2.0",
                 "VOXEL_RAY_LOD_MODE": "2", "VOXEL_RAY_LOD_GI_FINE": "16", "GI_MODE": "3", "GI_SKY_RAY_DISTANCE": "128"},
    # 平均測光 + DR、マニュアル露出で DR と古い方式を選んだ時 (自動でないので働かない経路)
    "EXPOSURE_AVERAGE_DR": {"EXPOSURE_MODE": "1", "EXPOSURE_DR": "true"},
    "EXPOSURE_MANUAL_DR": {"EXPOSURE_MODE": "0", "EXPOSURE_DR": "true", "EXPOSURE_RESPONSE_MODE": "1", "BLOOM": "false"},
    "GLASS_PATH_CODES": {"DEBUG_VIEW": "16", "VOXEL_FAR_RANGE": "0", "TRANSLUCENT_BLOCK_MATERIAL": "2", "TRANSLUCENT_BLOCK_REFRACTION_MODE": "2"},
    "GLASS_PATH_COLORS": {"DEBUG_VIEW": "17", "VOXEL_FAR_RANGE": "0", "TRANSLUCENT_BLOCK_MATERIAL": "2"},
    "GLASS_COAT_CUSTOM": {"GLASS_REFLECTANCE_PRESET": "0", "GLASS_REFLECTANCE_C_CLEAR": "100", "GLASS_REFLECTANCE_C_LIGHT_BLUE": "0",
                          "CAMERA_PL": "true", "TRANSLUCENT_BLOCK_REFRACTION_MODE": "0"},
    "GLASS_COAT_MIRRORED_FACADES": {"GLASS_REFLECTANCE_PRESET": "3", "TRANSLUCENT_BLOCK_REFRACTION_MODE": "2", "TRANSLUCENT_BLOCK_CAUSTIC_MODE": "2"},
    "GLASS_COAT_ALL_MIRROR": {"GLASS_REFLECTANCE_PRESET": "4", "TRANSLUCENT_BLOCK_REFRACTION_MODE": "1", "TRANSLUCENT_BLOCK_CAUSTIC_MODE": "2"},
    "GLASS_TRACE": {"TRANSLUCENT_BLOCK_MATERIAL": "2", "TRANSLUCENT_BLOCK_REFRACTION_MODE": "1", "TRANSLUCENT_BLOCK_REFRACTION_TRACE": "true",
                    "WATER_REFRACTION": "1", "WATER_REFRACTION_MODE": "2"},
    "GLASS_TRACE_DEBUG": {"TRANSLUCENT_BLOCK_MATERIAL": "2", "TRANSLUCENT_BLOCK_REFRACTION_MODE": "2", "TRANSLUCENT_BLOCK_REFRACTION_TRACE": "true",
                          "WATER_REFRACTION": "1", "WATER_REFRACTION_MODE": "2", "BLOCK_REFLECTIONS": "0",
                          "DEBUG_VIEW": "16", "VOXEL_FAR_RANGE": "0"},
    # ボクセルのレイの距離 LOD: フルと LOD をボクセル GI・反射と、LOD の段の端の値 (8 ブロックまで、境目のずらしなし、ボクセルのエンティティ遮蔽)
    "VOXEL_RAY_LOD_FULL": {"VOXEL_RAY_LOD_MODE": "1", "GI_MODE": "3", "REFLECTIONS": "3"},
    "VOXEL_RAY_LOD_LOD": {"VOXEL_RAY_LOD_MODE": "2", "GI_MODE": "3", "REFLECTIONS": "3", "VOXEL_RAY_LOD_GI_DISTANCE": "128"},
    # 立方体の窓と窓の外のボクセル (ボクセル GI、窓の外の表示、LOD との組み合わせ、到着順のビンと大きいビン)
    "VOXEL_CUBE_FAR": {"VOXEL_VOLUME": "4", "VOXEL_FAR_RANGE": "512", "GI_MODE": "3", "REFLECTIONS": "3", "DEBUG_VIEW": "13"},
    "VOXEL_FAR_LOD": {"VOXEL_FAR_RANGE": "256", "VOXEL_FAR_RAY_SCALE": "1", "VOXEL_RAY_LOD_MODE": "2", "GI_MODE": "3", "VOXEL_RAY_LOD_GI_DISTANCE": "128", "LIGHT_CULL_MODE": "0", "LIGHT_BIN_LIGHTS": "96"},
    "VOXEL_RAY_LOD_LOD3": {"VOXEL_RAY_LOD_MODE": "2", "VOXEL_RAY_LOD_LEVELS": "3", "VOXEL_RAY_LOD_BAND": "0", "LIGHT_OCCLUSION_MODE": "0"},
    # ボクセルの LOD の総スイッチ OFF (範囲と方式を選んだまま)、窓の外なしの距離 LOD、範囲の端 (細かい窓より狭い 128 と、512 に丸める 2048)
    "VOXEL_LOD_OFF": {"VOXEL_LOD": "false", "VOXEL_FAR_RANGE": "512", "VOXEL_RAY_LOD_MODE": "2", "GI_MODE": "3", "REFLECTIONS": "3"},
    "VOXEL_RAY_LOD_NO_FAR": {"VOXEL_FAR_RANGE": "0", "GI_MODE": "3"},
    "VOXEL_FAR_128": {"VOXEL_FAR_RANGE": "128", "VOXEL_VOLUME": "1"},
    "VOXEL_FAR_2048": {"VOXEL_FAR_RANGE": "2048", "VOXEL_VOLUME": "3", "LIGHT_BIN_LIGHTS": "96", "DEBUG_VIEW": "13"},
    # 既定が写実でも、標準の雨雪・片方だけ写実・付属の判定なし・濃淡と描画距離の端も通す
    "WEATHER_STANDARD": {"RAIN_PARTICLES_MODE": "0", "SNOW_PARTICLES_MODE": "0", "RAIN_BANDS": "false", "RAIN_SPLASH": "false"},
    "WEATHER_DETAILED": {"RAIN_FAR_LAMPS": "false", "RAIN_WIND_OCCLUSION": "false"},
    "WEATHER_FAR": {"SNOW_PARTICLES_MODE": "0", "RAIN_SPLASH": "false", "RAIN_WIND_OCCLUSION": "false", "RAIN_FAR_LAMP_DISTANCE": "96"},
    "WEATHER_SHELTERED": {"SNOW_PARTICLES_MODE": "0", "RAIN_SPLASH": "false", "RAIN_BANDS_SCALE": "0.5"},
    "WEATHER_RAIN_ONLY": {"SNOW_PARTICLES_MODE": "0", "RAIN_SPLASH": "false", "RAIN_FAR_LAMPS": "false", "RAIN_WIND_OCCLUSION": "false"},
    "WEATHER_SNOW_ONLY": {"RAIN_PARTICLES_MODE": "0", "RAIN_BANDS": "false"},
    "RAIN_WET_WIND": {"RAIN_WET_WIND": "true", "RAIN_PARTICLES_MODE": "1"},
    # 実在の星 (実験的。プロファイルに入れない)。またたきあり・なしと、現実の光の比 (カメラの露出)
    "STAR_CATALOG": {"STAR_CATALOG": "true", "STAR_TURBULENCE": "true"},
    "STAR_CATALOG_STILL_CAMERA": {"STAR_CATALOG": "true", "STAR_TURBULENCE": "false", "STAR_DEVELOPMENT": "1", "EXPOSURE_MODE": "3"},
    # 統計で置く暗い星なし (天の川は元の面の光だけ)
    "STAR_CATALOG_NO_FAINT": {"STAR_CATALOG": "true", "STAR_FAINT": "false"},
    # 望遠鏡のレンズ: 反射望遠鏡 (支柱 4 本) の肉眼風の現像と、屈折望遠鏡 (支柱なし) のカメラ S、星の表なし
    "TELESCOPE": {"LENS_PRESET": "19", "STAR_CATALOG": "true", "STAR_TURBULENCE": "true"},
    "TELESCOPE_REFRACTOR_CAMERA": {"LENS_PRESET": "19", "STAR_CATALOG": "true", "TELESCOPE_OBSTRUCTION": "0", "STAR_DEVELOPMENT": "1", "EXPOSURE_MODE": "6"},
    "TELESCOPE_NO_CATALOG": {"LENS_PRESET": "19", "TELESCOPE_SPIDER": "3", "EXPOSURE_MODE": "4"},
    # 夜空の重ね表示。全部と、星座線だけ (ほかの種類の関数を外した本文)
    "STAR_OVERLAY": {"STAR_CATALOG": "true", "STAR_OVERLAY_LINES": "true", "STAR_OVERLAY_MARKS": "true",
                     "STAR_OVERLAY_GRID": "true", "STAR_OVERLAY_DEEP_SKY": "true"},
    "STAR_OVERLAY_LINES": {"STAR_CATALOG": "true", "STAR_OVERLAY_LINES": "true"},
}

STAGE_OF_EXT = {".vsh": "vert", ".fsh": "frag", ".gsh": "geom", ".csh": "comp", ".tcs": "tesc", ".tes": "tese"}


def set_shaders_dir(path: Path) -> None:
    """
    ### set_shaders_dir
    検証するシェーダーのフォルダを差し替える (別のコミットを展開したツリーなどを、このリポジトリのツールで検証するため)
    include の展開のキャッシュは絶対パスがキーなので、ツリーを行き来しても混ざらない。キャッシュ (tools/.cache) の場所は変えない

    @param path - shaders.properties を含むフォルダ
    """
    global SHADERS, PROPERTIES, LANG_FILES
    SHADERS = Path(path).resolve()
    PROPERTIES = SHADERS / "shaders.properties"
    LANG_FILES = [SHADERS / "lang" / "en_US.lang", SHADERS / "lang" / "ja_JP.lang"]

# Iris が定義するレンダーステージのマクロ (値は検証用の仮の連番)
RENDER_STAGES = [
    "NONE", "SKY", "SUNSET", "CUSTOM_SKY", "SUN", "MOON", "STARS", "VOID", "TERRAIN_SOLID",
    "TERRAIN_CUTOUT_MIPPED", "TERRAIN_CUTOUT", "ENTITIES", "BLOCK_ENTITIES", "DESTROY", "OUTLINE",
    "DEBUG", "HAND_SOLID", "TERRAIN_TRANSLUCENT", "TRIPWIRE", "PARTICLES", "CLOUDS", "RAIN_SNOW",
    "WORLD_BORDER", "HAND_TRANSLUCENT",
]

# バージョンで変わるマクロ (MC_VERSION / IRIS_VERSION / MAX_COLOR_BUFFERS) は capabilities.ENVS のローダーごとに入れる
IRIS_MACROS = {
    "MC_GL_VERSION": "460",
    "MC_GLSL_VERSION": "460",
    "IS_IRIS": "",
    "IRIS_TAG_SUPPORT": "2",
    "MC_OS_WINDOWS": "",
    "MC_GL_VENDOR_NVIDIA": "",
    "MC_GL_RENDERER_GEFORCE": "",
    "MC_HAND_DEPTH": "0.125",
    "MC_MIPMAP_LEVEL": "4",
    "MC_NORMAL_MAP": "",
    "MC_SPECULAR_MAP": "",
}

ERROR_RE = re.compile(r"^(ERROR|WARNING): 0:(\d+): (.*)$")


def parse_settings() -> dict[str, Option]:
    """lib/settings/ から設定項目を拾う (解析は gen_settings.py)"""
    return gen_settings.parse_settings(SHADERS)


def parse_profiles() -> dict[str, list[str]]:
    return gen_settings.parse_profiles(SHADERS)


def parse_features() -> tuple[list[str], list[str]]:
    req: list[str] = []
    opt: list[str] = []
    if not PROPERTIES.exists():
        return req, opt
    for line in read_properties_logical_lines(PROPERTIES):
        m = re.match(r"^\s*iris\.features\.(required|optional)\s*=\s*(.*)$", line)
        if m:
            (req if m.group(1) == "required" else opt).extend(m.group(2).split())
    return req, opt


@functools.lru_cache(maxsize=None)
def read_lines(path: Path) -> tuple[str, ...]:
    # 1 回の実行中は同じ lib を何百回も展開するので読み込みを使い回す
    return tuple(path.read_text(encoding="utf-8").splitlines())


# 展開中のファイル (循環 include の検出用)。スレッドから呼ばれるので展開全体を _EXPAND_LOCK で直列化する
_EXPANDING: set[Path] = set()
_EXPAND_LOCK = threading.RLock()

GUARD_IFNDEF_RE = re.compile(r"^\s*#\s*ifndef\s+(\w+)\s*(?://.*)?$")
COND_OPEN_RE = re.compile(r"^\s*#\s*if(?:n?def)?\b")
COND_CLOSE_RE = re.compile(r"^\s*#\s*endif\b")


@functools.lru_cache(maxsize=None)
def include_target(parent: Path, target: str) -> Path:
    inc = SHADERS / target.lstrip("/") if target.startswith("/") else parent / target
    return inc.resolve()


def _outside_guard_ok(lines: tuple[str, ...]) -> bool:
    """ガードの外の行が空行かコメントだけか (外に本文があると、2 回目以降を省くと消えてしまう)"""
    in_block = False
    for ln in lines:
        s = ln.strip()
        if in_block:
            in_block = "*/" not in s
            continue
        if not s or s.startswith("//"):
            continue
        if s.startswith("/*"):
            in_block = "*/" not in s[2:]
            continue
        return False
    return True


@functools.lru_cache(maxsize=None)
def include_guard(path: Path) -> str | None:
    """
    ### include_guard
    ファイル全体を囲むインクルードガード (`#ifndef X` / `#define X` ... 最後の `#endif`) のマクロ名

    @param path - 調べるファイル
    @returns ガードのマクロ名。ガードが無い・外に本文がある・途中でガードの #if が閉じる場合は None
    """
    lines = read_lines(path)
    idx = [i for i, ln in enumerate(lines) if ln.lstrip().startswith("#")]
    if len(idx) < 3:
        return None
    m = GUARD_IFNDEF_RE.match(lines[idx[0]])
    if not m or not re.match(rf"^\s*#\s*define\s+{m.group(1)}\b", lines[idx[1]]) or not COND_CLOSE_RE.match(lines[idx[-1]]):
        return None
    depth = 0
    for i in idx[:-1]:
        if COND_OPEN_RE.match(lines[i]):
            depth += 1
        elif COND_CLOSE_RE.match(lines[i]):
            depth -= 1
            if depth == 0:
                return None
    if not _outside_guard_ok(lines[:idx[0]]) or not _outside_guard_ok(lines[idx[-1] + 1:]):
        return None
    return m.group(1)


def _expand_unit(path: Path, done: set[Path], unconditional: bool, out: list[str], linemap: list[tuple[str, int]]) -> None:
    """
    ### _expand_unit
    1 つのプログラム (翻訳単位) の中で、ファイルを include 込みで展開する

    Iris の include 展開はガードを見ずに毎回全部を差し込むので、lib が自分の依存を include すると本文が数十倍に膨らむ
    (前処理の後はガードで同じ本文になる)。glslang やドライバに膨らんだ本文を渡すと遅いので、ガード付きのファイルの
    2 回目以降の include は差し込まない。条件付き (#if の中) で初めて読んだファイルは、その条件が偽ならガードが立たないので、
    条件なしで展開したファイルだけを「展開済み」にする

    @param path - 展開するファイル
    @param done - この翻訳単位で、条件なしで展開済みのガード付きファイル
    @param unconditional - この include に至る経路がすべて条件なしか
    @param out - 展開した行の出力先
    @param linemap - 各行の (元ファイル, 行番号) の出力先
    """
    if path in _EXPANDING:
        raise RuntimeError(f"include cycle: {path}")
    if not path.exists():
        raise FileNotFoundError(path)
    guard = include_guard(path)
    if guard and path in done:
        return
    if guard and unconditional:
        done.add(path)
    _EXPANDING.add(path)
    try:
        try:
            rel = path.relative_to(SHADERS).as_posix()
        except ValueError:
            rel = path.name  # shaders/ の外の試験用ファイル (tools/pass_preview.py に渡したもの)
        # ガードの #ifndef の中は条件なしと同じ (初めての展開ではガードは必ず真)
        base = 1 if guard else 0
        depth = 0
        for i, line in enumerate(read_lines(path), 1):
            if "#" in line:
                if COND_OPEN_RE.match(line):
                    depth += 1
                elif COND_CLOSE_RE.match(line):
                    depth -= 1
            m = INCLUDE_RE.match(line) if "include" in line else None
            if m:
                _expand_unit(include_target(path.parent, m.group(1)), done, unconditional and depth <= base, out, linemap)
                continue
            out.append(line)
            linemap.append((rel, i))
    finally:
        _EXPANDING.discard(path)


def expand_file(path: Path) -> tuple[tuple[str, ...], tuple[tuple[str, int], ...]]:
    """1 ファイルを翻訳単位の起点として include 込みで展開する (ガード付きのファイルは 1 回だけ差し込む)"""
    out: list[str] = []
    linemap: list[tuple[str, int]] = []
    _expand_unit(path, set(), True, out, linemap)
    return tuple(out), tuple(linemap)


def is_setting_line(line: str) -> bool:
    # 正規表現は重いので、define / const で始まる行だけに掛ける (全プログラム x 数千行を毎回処理するため)
    head = line.lstrip()[:9]
    return head.startswith("#") or head.startswith("//") or head.startswith("const")


COMMENT_RE = re.compile(r"//[^\n]*|/\*.*?\*/", re.S)
TOKEN_RE = re.compile(r"[A-Za-z_]\w*")
# colortex の使用や RENDERTARGETS を含む define は、有効か無効かで loader_checks の結果が変わるので本文のキーから外さない
KEEP_WORDS = ("colortex", "shadowcolor", "RENDERTARGETS", "DRAWBUFFERS")
# 本文のキーの作り方を変えたら上げる (古い成功のキャッシュと混ざらないように)
KEY_VERSION = "body-v3"


class WrapperInfo:
    """
    # WrapperInfo
    1 つのラッパーを include 展開した本文 (設定に依らない) と、設定の差し替えの索引・本文のキーの材料

    ### 特徴
    - 設定の差し替えは、差し替える名前の行だけを触る (全行を正規表現で調べない)
    - 本文のキーは「前処理の後の本文が同じなら同じ」になるよう、どこからも参照されない define の差を無視する。
      参照されない define は、有効にしても無効にしても値を変えてもコンパイルの結果に影響しない
      (コメントの外にその名前が現れない。## が無い。同じ名前の define が複数あるときは同じ文面)
    """

    def __init__(self, wrapper: Path):
        self.raw, self.linemap, candidates = expanded(wrapper)
        self.digest = hashlib.sha1("\n".join(self.raw).encode("utf-8", "surrogatepass")).hexdigest()
        self.line_compat = wrapper.name.startswith("gbuffers_line.") and "compatibility" not in self.raw[0]
        # 名前 -> [(行, 正規表現の結果, const か)]
        self.index: dict[str, list[tuple[int, re.Match, bool]]] = {}
        for idx in candidates:
            line = self.raw[idx]
            m = DEFINE_RE.match(line)
            if m:
                self.index.setdefault(m.group(3), []).append((idx, m, False))
                continue
            c = CONST_RE.match(line)
            if c:
                self.index.setdefault(c.group(3), []).append((idx, c, True))
        stripped = COMMENT_RE.sub(lambda m: "\n" * m.group(0).count("\n"), "\n".join(self.raw))
        counts = Counter(TOKEN_RE.findall(stripped))
        self.words = frozenset(counts)
        self.normalizable = "##" not in stripped
        unref: set[int] = set()
        if self.normalizable:
            for name, entries in self.index.items():
                defs = [(idx, m) for idx, m, is_const in entries if not is_const]
                if not defs:
                    continue
                active = sum(1 for _, m in defs if m.group(2) is None)
                texts = {self.raw[idx].strip() for idx, _ in defs}
                if counts[name] == active and len(texts) == 1 and not any(w in t for t in texts for w in KEEP_WORDS):
                    unref.update(idx for idx, _ in defs)
        self.unref_idx = frozenset(unref)

    def override_lines(self, overrides: dict[str, str | bool], options: dict[str, Option]) -> dict[int, str]:
        """設定の差し替えで文面が変わる行 (行番号 -> 新しい文面)"""
        changed: dict[int, str] = {}
        for name, val in overrides.items():
            for idx, m, is_const in self.index.get(name, ()):
                if is_const:
                    line = f"const {m.group(2)} {name} = {val};"
                else:
                    opt = options.get(name)
                    if not opt:
                        continue
                    if opt.kind == "bool":
                        line = f"#define {name}" if val is True or val == "true" else f"//#define {name}"
                    elif opt.kind == "value" and m.group(2) is None:
                        line = f"#define {name} {val}"
                    else:
                        continue
                if line != self.raw[idx]:
                    changed[idx] = line
        return changed

    def body_key(self, overrides: dict[str, str | bool], options: dict[str, Option], env: Env, features: list[str],
                 stage: str, glslang_id: str) -> str:
        """前処理の後の本文が同じ組で同じになるキー (未参照の define と注入するマクロの差を無視する)"""
        changed = self.override_lines(overrides, options)
        if self.normalizable:
            changed = {i: ln for i, ln in changed.items() if i not in self.unref_idx}
        inject = [ln for name, ln in inject_lines(env, features) if not self.normalizable or name in self.words]
        line_mode = "line-color-at-1" if self.line_compat and stage == "vert" else str(self.line_compat)
        return SuccessCache.key(glslang_id, stage, KEY_VERSION, self.digest, line_mode,
                                repr(sorted(changed.items())), "\n".join(inject))


@functools.lru_cache(maxsize=None)
def wrapper_info(wrapper: Path) -> WrapperInfo:
    return WrapperInfo(wrapper)


def inject_lines(env: Env, features: list[str]) -> list[tuple[str, str]]:
    """本文の #version の次に差し込む Iris のマクロ (名前, 行)"""
    out = [(k, f"#define {k} {v}".rstrip()) for k, v in {**IRIS_MACROS, **env.macros}.items()]
    out += [(f"MC_RENDER_STAGE_{s}", f"#define MC_RENDER_STAGE_{s} {i}") for i, s in enumerate(RENDER_STAGES)]
    out += [(f"IRIS_FEATURE_{f}", f"#define IRIS_FEATURE_{f}") for f in features]
    return out


@functools.lru_cache(maxsize=None)
def expanded(wrapper: Path) -> tuple[tuple[str, ...], tuple[tuple[str, int], ...], tuple[int, ...]]:
    # include 展開は設定に依らないので、プロファイルを変えて何度も検証する時に使い回す
    with _EXPAND_LOCK:
        lines, linemap = expand_file(wrapper.resolve())
    candidates = tuple(i for i, ln in enumerate(lines) if is_setting_line(ln))
    return lines, linemap, candidates

def env_named(name: str | None) -> Env:
    """ローダーの名前 -> Env。None なら最新 (ENVS の先頭)"""
    if name is None:
        return ENVS[0]
    for e in ENVS:
        if e.name == name:
            return e
    sys.exit(f"--env {name}: 未知のローダー (候補: {', '.join(e.name for e in ENVS)})")


def build_source(wrapper: Path, overrides: dict[str, str | bool], options: dict[str, Option], features: list[str],
                 env: Env | None = None) -> tuple[str, list[tuple[str, int]]]:
    # 既定値を定義時の ENVS[0] にすると、呼び出し側で選んだローダーが届かない経路が残るので呼ぶ時に決める
    env = env or ENVS[0]
    info = wrapper_info(wrapper)
    linemap = list(info.linemap)
    lines = list(info.raw)
    for idx, line in info.override_lines(overrides, options).items():
        lines[idx] = line
    assert lines[0].startswith("#version"), f"{wrapper}: 1 行目が #version ではない"
    inject = [ln for _, ln in inject_lines(env, features)]
    if info.line_compat:
        # Iris は line の固定機能の入力を core の変換で置き換えるが、検証では compatibility で代用する
        lines[0] = lines[0].rstrip() + " compatibility"
        if wrapper.suffix == ".vsh":
            # 固定機能の色 (位置 3) は線幅と衝突するので、Iris が結ぶ位置 1 に合わせる
            lines = [re.sub(r"\bgl_Color\b", "validationLineColor", line) for line in lines]
            inject.append("layout(location = 1) in vec4 validationLineColor;")
    out = [lines[0]] + inject + lines[1:]
    lm = [linemap[0]] + [("<iris>", 0)] * len(inject) + linemap[1:]
    return "\n".join(out) + "\n", lm


CACHE_DIR = CACHE
SHARED_CACHE = os.environ.get("RAY_SHARED_VALIDATION_CACHE")
SHARED_CHECKS = {"validate", "validate-loader", "slots"}
CACHE_LIMIT = 60000


class SuccessCache:
    """
    # SuccessCache
    成功した検証結果のハッシュを JSON に残し、同じ入力の再検証を省く

    ### 特徴
    - キーは呼び出し側が作る (前処理後の本文 + ツールの版などのハッシュ)
    - 値は任意の JSON (gl_compile_check はプログラムの使用数を入れる)
    - 失敗した結果は記録しないので、直すまで毎回検証される
    """

    def __init__(self, name: str, enabled: bool = True):
        directory = Path(SHARED_CACHE) if SHARED_CACHE and name in SHARED_CHECKS else CACHE_DIR
        self.path = directory / f"{name}.json"
        self.enabled = enabled
        self.data: dict = self._read() if enabled else {}
        self.used: set[str] = set()

    def _read(self) -> dict:
        try:
            return json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}

    @staticmethod
    def key(*parts: str) -> str:
        h = hashlib.sha1()
        for p in parts:
            h.update(p.encode("utf-8", "surrogatepass"))
            h.update(b"\0")
        return h.hexdigest()

    def get(self, key: str):
        if not self.enabled or key not in self.data:
            return None
        self.used.add(key)
        return self.data[key]

    def put(self, key: str, value=True) -> None:
        self.data[key] = value
        self.used.add(key)

    def save(self) -> None:
        if not self.enabled or not self.used:
            return
        # 古いエントリが溜まり続けないよう、今回参照したものを末尾に移し、上限を超えたら古いものから落とす
        # --full は本文と検査で約 2 万キーを使うので、その倍以上まで残す (超えたら部分実行が --full の分を捨ててしまう)
        with file_lock(self.path.with_suffix(".lock")):
            # 並行するジョブが保存した成功結果も残し、読み手には書きかけを見せない
            merged = self._read()
            for key in self.used:
                merged.pop(key, None)
                merged[key] = self.data[key]
            if len(merged) > CACHE_LIMIT:
                merged = dict(list(merged.items())[-CACHE_LIMIT:])
            write_bytes(self.path, json.dumps(merged).encode("utf-8"))


def tool_version(exe: str) -> str:
    """キャッシュのキーに入れる実行ファイルの識別子 (更新されたら無効化する)"""
    try:
        st = Path(exe).stat()
        return f"{exe}:{st.st_size}:{int(st.st_mtime)}"
    except OSError:
        return exe


@functools.lru_cache
def validation_tool_id(exe: str) -> str:
    # 共有時は同じ名前・大きさ・時刻でも異なるバイナリを区別する
    if SHARED_CACHE:
        return hashlib.sha256(Path(exe).read_bytes()).hexdigest()
    return tool_version(exe)


def find_glslang() -> str:
    env = os.environ.get("RAY_GLSLANG")
    if env and Path(env).exists():
        return env
    for name in ("glslangValidator", "glslang"):
        p = shutil.which(name)
        if p:
            return p
    # PATH に無くても tools/glslang/ (gitignore 済み) に展開しておけば使える
    fallback = Path(__file__).resolve().parent / "glslang" / "bin" / "glslang.exe"
    if fallback.exists():
        return str(fallback)
    sys.exit("glslangValidator が見つからない。RAY_GLSLANG を設定するか PATH に置くこと")


@dataclass
class Pair:
    """1 つのローダー x 設定の組 x プログラム"""

    env: Env
    cfg_name: str
    overrides: dict[str, str | bool]
    wrapper: Path
    scan: bool  # shaders.properties で止められていない (ローダーの検査を掛ける)
    label: str = ""
    key: str = ""  # 前処理の後の本文のキー。前処理に失敗した組は空
    msgs: list[str] = field(default_factory=list)

    def __post_init__(self) -> None:
        self.label = f"[{self.env.name}/{self.cfg_name}] {self.wrapper.relative_to(SHADERS).as_posix()}"

    @property
    def failed(self) -> bool:
        return any(m.startswith("ERROR") or m.startswith("preprocess") for m in self.msgs)


def plan_pairs(pairs: list[Pair], options: dict[str, Option], features: list[str], glslang_id: str) -> dict[str, list[Pair]]:
    """
    ### plan_pairs
    各組の本文のキーを作り、同じキーの組をまとめる。前処理に失敗した組は msgs に入れて除く

    @returns キー -> 同じ本文の組 (最初の組がコンパイルする)
    """
    groups: dict[str, list[Pair]] = {}
    for p in pairs:
        try:
            p.key = wrapper_info(p.wrapper).body_key(p.overrides, options, p.env, features, STAGE_OF_EXT[p.wrapper.suffix], glslang_id)
        except Exception as e:  # noqa: BLE001 - 前処理の失敗はそのまま報告する
            p.msgs = [f"preprocess: {e}"]
            continue
        groups.setdefault(p.key, []).append(p)
    return groups


def glslang_messages(lines: list[str], linemap: list[tuple[str, int]]) -> list[str]:
    """glslang の出力から ERROR / WARNING を拾い、元のファイルの行に直す"""
    msgs: list[str] = []
    for line in lines:
        m = ERROR_RE.match(line.strip())
        if not m:
            continue
        idx = int(m.group(2)) - 1
        where = f"{linemap[idx][0]}:{linemap[idx][1]}" if 0 <= idx < len(linemap) else f"?:{idx + 1}"
        msgs.append(f"{m.group(1)} {where}: {m.group(3)}")
    return msgs


def glslang_single(glslang: str, cwd: Path, name: str, linemap: list[tuple[str, int]]) -> tuple[list[str], bool]:
    """1 ファイルだけを glslang に掛ける。戻り値: (メッセージ, 終了コードが 0 か)"""
    proc = subprocess.run([glslang, name], cwd=cwd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = proc.stdout + proc.stderr
    msgs = glslang_messages(out.splitlines(), linemap)
    if proc.returncode != 0 and not any(s.startswith("ERROR") for s in msgs):
        msgs.append("ERROR (glslang): " + out.strip().splitlines()[-1] if out.strip() else "ERROR (glslang): unknown")
    return msgs, proc.returncode == 0


def compile_batch(glslang: str, tmpdir: Path, batch_id: int, reps: list[Pair], options: dict[str, Option],
                  features: list[str]) -> list[tuple[list[str], bool]]:
    """
    ### compile_batch
    本文を書き出し、複数のファイルを 1 回の glslang の起動で検証する。
    glslang の起動 1 回が約 0.15〜0.2 秒で、本文のコンパイル (数十ミリ秒) より重いため、ファイルをまとめて渡す

    - 拡張子で段が決まる (.vert / .frag / .geom / .comp / .tesc / .tese)。ファイルごとに別々にコンパイルされ (-l を付けない)、
      出力はファイル名の行で区切られる
    - 出力が読み切れない (ファイル名の行がない・ERROR の行が解釈できない・終了コードだけ失敗) ファイルは 1 本ずつやり直し、
      失敗の見え方 (メッセージ) を 1 本ずつの実行と同じにする

    @param reps - 本文ごとの代表の組
    @returns 代表ごとの (メッセージ, 成功か)。成功は終了コード 0 で、メッセージが空とは限らない (警告)
    """
    d = tmpdir / f"b{batch_id}"
    d.mkdir(parents=True, exist_ok=True)
    results: list[tuple[list[str], bool] | None] = [None] * len(reps)
    ready: list[tuple[int, str, list[tuple[str, int]]]] = []
    for n, p in enumerate(reps):
        try:
            src, linemap = build_source(p.wrapper, p.overrides, options, features, p.env)
        except Exception as e:  # noqa: BLE001 - 前処理の失敗はそのまま報告する
            results[n] = ([f"preprocess: {e}"], False)
            continue
        name = f"{n}.{STAGE_OF_EXT[p.wrapper.suffix]}"
        (d / name).write_text(src, encoding="utf-8")
        ready.append((n, name, linemap))
    if ready:
        proc = subprocess.run([glslang, *(name for _, name, _ in ready)], cwd=d, capture_output=True, text=True,
                              encoding="utf-8", errors="replace")
        names = {name for _, name, _ in ready}
        blocks: dict[str, list[str]] = {}
        current: list[str] | None = None
        for line in (proc.stdout + proc.stderr).splitlines():
            if line.strip() in names:
                current = blocks.setdefault(line.strip(), [])
            elif current is not None:
                current.append(line)
        redo: list[tuple[int, str, list[tuple[str, int]]]] = []
        attributed = False  # 失敗の原因をファイルに結べたか
        for n, name, linemap in ready:
            block = blocks.get(name)
            if block is None:
                redo.append((n, name, linemap))
                continue
            msgs = glslang_messages(block, linemap)
            if any(m.startswith("ERROR") for m in msgs):
                attributed = True
                results[n] = (msgs, False)
            elif any(ln.strip().startswith("ERROR") for ln in block):
                redo.append((n, name, linemap))
            else:
                results[n] = (msgs, True)
        if proc.returncode != 0 and not attributed:
            redo = ready
        for n, name, linemap in redo:
            results[n] = glslang_single(glslang, d, name, linemap)
    shutil.rmtree(d, ignore_errors=True)
    return [r if r is not None else (["ERROR (glslang): no result"], False) for r in results]


def compile_groups(groups: dict[str, list[Pair]], options: dict[str, Option], features: list[str], glslang: str, tmpdir: Path,
                   cache: SuccessCache | None, ex: cf.Executor, jobs: int, batch_size: int = 32) -> tuple[int, int]:
    """
    ### compile_groups
    本文のキーごとに 1 回だけコンパイルし、同じキーの組すべてに結果を入れる。成功 (警告なし) は cache に記録する

    @returns (キャッシュにあって省いたキーの数, コンパイルしたキーの数)
    """
    todo: list[list[Pair]] = []
    cached = 0
    for key, members in groups.items():
        if cache is not None and cache.get(key) is not None:
            cached += 1
        else:
            todo.append(members)
    # 同じラッパーの include の展開を使い回すので、ラッパーごとに並べる
    todo.sort(key=lambda members: str(members[0].wrapper))
    # 少ない本数でも jobs 本に散らす (1 回の起動のまとめすぎで並列が使えなくならないように)
    size = max(1, min(batch_size, -(-len(todo) // max(1, jobs))))
    batches = [todo[i:i + size] for i in range(0, len(todo), size)]
    futs = [(ex.submit(compile_batch, glslang, tmpdir, i, [m[0] for m in b], options, features), b) for i, b in enumerate(batches)]
    for fut, batch in futs:
        for members, (msgs, ok) in zip(batch, fut.result()):
            for p in members:
                p.msgs = list(msgs)
            # 警告付きも記録しない (毎回表示されるように)
            if cache is not None and ok and not msgs:
                cache.put(members[0].key)
    return cached, len(todo)


_SCAN_STATE: dict[str, tuple[dict[str, Option], list[str]]] = {}


def scan_wrapper(shaders: str, wrapper: str, variants: list[tuple[int, str, str, dict]]) -> list[tuple[int, list[loader_checks.ColortexUse], list[str]]]:
    """
    ### scan_wrapper
    1 つのラッパーのローダーの検査 (loader_checks.program_scan) を、ローダー x 設定の組ごとにまとめて行う。
    前処理の評価は Python で重いので、別のプロセスで回す。ラッパー単位にするのは、プロセスが持つ include の展開を 1 つにするため
    (全ラッパーを展開すると 1 プロセスで数百 MB になる)

    @param variants - (呼び出し側の番号, ローダー名, 設定の組の名前, 設定の差し替え)
    @returns (呼び出し側の番号, colortex の使用, 問題)
    """
    if Path(shaders) != SHADERS:
        set_shaders_dir(Path(shaders))
    if shaders not in _SCAN_STATE:
        req, opt = parse_features()
        _SCAN_STATE[shaders] = (parse_settings(), req + opt)
    options, features = _SCAN_STATE[shaders]
    path = Path(wrapper)
    out = []
    for sid, env_name, cfg_name, overrides in variants:
        env = env_named(env_name)
        src, linemap = build_source(path, overrides, options, features, env)
        found, msgs = loader_checks.program_scan(env, cfg_name, f"{path.parent.name}/{path.name}", src, linemap)
        out.append((sid, found, msgs))
    wrapper_info.cache_clear()
    expanded.cache_clear()
    return out


def scan_tool_id() -> str:
    """ローダーの検査の成功のキャッシュのキーに入れる、検査のコードの識別子 (検査を直したら無効にする)"""
    tools = Path(__file__).resolve().parent
    h = hashlib.sha1()
    for name in ("loader_checks.py", "capabilities.py", "include_deps.py", "lib/cpp.py"):
        h.update((tools / name).read_bytes())
    return h.hexdigest()


def submit_scans(px: cf.Executor, pairs: list[Pair], cache: SuccessCache | None = None
                 ) -> tuple[list[list[Pair]], list[str], list[cf.Future]]:
    """
    ### submit_scans
    ローダーの検査を、同じローダー・同じ本文・同じプログラムの組で 1 回にして、ラッパーごとに別のプロセスへ出す
    (前処理の後の本文が同じなら結果は同じ。設定の組の名前だけ付け替える)。問題が無かった検査は cache に記録し、次回は省く

    @returns (検査の番号 -> その結果を使う組, 検査の番号 -> キャッシュのキー, 実行中の検査)
    """
    by_scan: dict[tuple[str, str, str], list[Pair]] = {}
    for p in pairs:
        if p.scan and p.key:
            by_scan.setdefault((p.env.name, p.key, p.wrapper.parent.name + "/" + p.wrapper.name), []).append(p)
    tool_id = scan_tool_id()
    scan_groups: list[list[Pair]] = []
    scan_keys: list[str] = []
    variants: dict[Path, list[tuple[int, str, str, dict]]] = {}
    for (env_name, key, program), members in by_scan.items():
        skey = SuccessCache.key("scan", tool_id, env_name, key, program)
        if cache is not None and cache.get(skey) is not None:
            continue
        rep = members[0]
        variants.setdefault(rep.wrapper, []).append((len(scan_groups), env_name, rep.cfg_name, rep.overrides))
        scan_groups.append(members)
        scan_keys.append(skey)
    return scan_groups, scan_keys, [px.submit(scan_wrapper, str(SHADERS), str(w), v) for w, v in variants.items()]


def default_jobs() -> int:
    """既定の並列数。ゲームが動いていない時の値で、物理コアの数までに抑える (ゲームと並べる時は --jobs 2)"""
    return max(1, min(8, (os.cpu_count() or 4) // 2))


def properties_checks() -> list[str]:
    """Iris が .properties を読む時の制約"""
    problems: list[str] = []
    for path in sorted(SHADERS.glob("*.properties")):
        raw = path.read_bytes()
        # Iris は ISO-8859-1 で読み、Java の \R (U+0085 を含む) で行分割してから C プリプロセッサに通す。
        # UTF-8 の日本語はコメント行でも途中で分割されて不正トークンになり、ファイル全体の前処理が止まる
        for i, line in enumerate(raw.split(b"\n"), 1):
            if not line.isascii():
                problems.append(f"{path.name}:{i}: ASCII 以外の文字がある (Iris の前処理が失敗する)")
                break
        if path.name in ("block.properties", "item.properties"):
            # Iris の状態フィルタは 1 値の完全一致のみ。"prop=a,b" は何にも一致しない
            for i, line in enumerate(raw.decode("latin-1").splitlines(), 1):
                if line.lstrip().startswith("#"):
                    continue
                for tok in line.split("=", 1)[-1].split():
                    if "=" in tok and "," in tok.split("=", 1)[1]:
                        problems.append(f"{path.name}:{i}: 状態値のカンマ区切りは Iris で一致しない: {tok}")
    return problems


def static_checks(options: dict[str, Option], profiles: dict[str, list[str]]) -> list[str]:
    problems: list[str] = properties_checks()
    problems += include_deps.Tree(SHADERS).problems()
    problems += gen_includes.check(SHADERS)
    problems += gen_wrappers.check(SHADERS)
    problems += check_slots.check(SHADERS)
    problems += gen_settings.check(SHADERS)
    problems += gen_settings.definition_problems(SHADERS)
    problems += gen_block_properties.check(SHADERS)
    problems += gen_capabilities.check(SHADERS)
    problems += loader_checks.rendertargets_spacing(SHADERS)
    problems += loader_checks.direct_loader_macros(SHADERS)
    sets = [(f"profile.{p}", resolve_profile(p, profiles)) for p in profiles]
    sets += [(f"検証用の組 {n}", ov) for n, ov in VALIDATION_SETS.items()]
    for label, ov in sets:
        for k, v in ov.items():
            opt = options.get(k)
            if opt is None:
                problems.append(f"{label}: 未定義の設定 {k}")
            # Iris は値を文字列で値リストと比べる
            elif opt.kind != "bool" and opt.values and v not in opt.values:
                problems.append(f"{label}: {k}={v} が値リストにない")
    # 素の既定値は HIGH と一致させる方針 (docs/architecture.md)
    if "HIGH" in profiles:
        for k, v in resolve_profile("HIGH", profiles).items():
            opt = options.get(k)
            if opt is None:
                continue
            default = opt.default
            same = (v is True) == default if opt.kind == "bool" else v == default
            if not same:
                problems.append(f"HIGH と既定値が不一致: {k} (HIGH={v}, 既定={default})")
    # Iris の <profile> ボタン (1.7 系も 1.11 も ProfileSet) は、継承を解決した後のオプション数の多い順に回り、同数は宣言順になる。
    # 宣言順が軽い順なので、全プロファイルのオプション数を同じにしておかないと、数の多い高い方のプロファイルが先に来る
    counts = {p: len(resolve_profile(p, profiles)) for p in profiles}
    if sorted(profiles, key=lambda p: -counts[p]) != list(profiles):
        problems.append("プロファイルのボタンの順が宣言順 (軽い順) と違う (オプション数: "
                        + ", ".join(f"{p}={n}" for p, n in counts.items()) + ")。全プロファイルが同じオプションを書く")
    # Iris は workGroups / workGroupsRender をリテラルとしてしか読めない (式やマクロは #if で分岐して書く)
    for csh in (SHADERS / "program").rglob("*.csh"):
        for i, line in enumerate(csh.read_text(encoding="utf-8").splitlines(), 1):
            m = re.search(r"const\s+(ivec3|vec2)\s+(workGroups|workGroupsRender)\s*=\s*\w+\(([^)]*)\)", line)
            if m and not re.fullmatch(r"[\d.,\s]+", m.group(3)):
                problems.append(f"{csh.relative_to(SHADERS).as_posix()}:{i}: {m.group(2)} がリテラルでない")
    if PROPERTIES.exists():
        text = "\n".join(read_properties_logical_lines(PROPERTIES))
        screen_items: set[str] = set()
        screens: set[str] = set()
        for m in re.finditer(r"^\s*screen(?:\.(\w+))?\s*=\s*(.*)$", text, re.M):
            if m.group(1) and m.group(1).endswith("columns"):
                continue
            for tok in m.group(2).split():
                if tok.startswith("[") and tok.endswith("]"):
                    screens.add(tok[1:-1])
                elif tok not in ("<empty>", "<profile>", "*"):
                    screen_items.add(tok)
        for name in options:
            if name not in screen_items:
                problems.append(f"screen に載っていない設定: {name}")
        for tok in screen_items:
            if tok not in options:
                problems.append(f"screen の未定義の設定: {tok}")
        for m in re.finditer(r"^\s*sliders\s*=\s*(.*)$", text, re.M):
            for tok in m.group(1).split():
                if tok not in options:
                    problems.append(f"sliders の未定義の設定: {tok}")
        for lang in LANG_FILES:
            if not lang.exists():
                problems.append(f"lang がない: {lang.name}")
                continue
            keys = {ln.split("=", 1)[0].strip() for ln in lang.read_text(encoding="utf-8").splitlines() if "=" in ln and not ln.lstrip().startswith("#")}
            for name in options:
                if f"option.{name}" not in keys:
                    problems.append(f"{lang.name}: option.{name} がない")
            for s in screens:
                if f"screen.{s}" not in keys:
                    problems.append(f"{lang.name}: screen.{s} がない")
    return problems


def properties_by_loader(env: Env, cfg_name: str, ov: dict, options: dict[str, Option]) -> tuple[set[str], list[str], list[loader_checks.ColortexUse]]:
    """
    ### properties_by_loader
    1 つのローダーと設定の組で shaders.properties を前処理して調べる (tools/loader_checks.py)

    @returns (読まれないプログラム `world0/shadow_entities` の形。properties で止めたものと、能力が無くて読まれないもの,
              問題, 上限を超える colortex の項目)
    """
    macros = {**IRIS_MACROS, **env.macros, **loader_checks.settings_macros(options, ov)}
    props = loader_checks.preprocessed_properties(SHADERS, macros)
    skipped = disabled_programs(props) | {f"{w}/{p}" for w in WORLDS for p in loader_checks.missing_programs(env)}
    problems = [f"[{env.name}/{cfg_name}] {p}" for p in loader_checks.properties_problems(env, props)]
    return skipped, problems, loader_checks.properties_colortex(env, cfg_name, props)


def colortex_rows(uses: list[loader_checks.ColortexUse]) -> list[tuple[str, int, str, str, list[str], list[str]]]:
    """(ローダー, 番号, 種類, 場所) ごとにまとめた行 (使うプログラムと設定の組の一覧付き)"""
    grouped: dict[tuple[str, int, str, str], tuple[set[str], set[str]]] = {}
    for u in uses:
        progs, cfgs = grouped.setdefault((u.env, u.index, u.kind, u.where), (set(), set()))
        progs.add(u.program)
        cfgs.add(u.config)
    def order(k: tuple[str, int, str, str]):
        file, _, line = k[3].rpartition(":")
        return (k[0], k[1], k[2], file, int(line) if line.isdigit() else 0)

    return [(*k, sorted(grouped[k][0]), sorted(grouped[k][1])) for k in sorted(grouped, key=order)]


def write_colortex_report(path: Path, rows, envs: list[Env], configs: list[tuple[str, dict, list[str]]]) -> None:
    out = ["# colortex の上限を超える使用", "",
           "`uv run tools/validate_shaders.py --colortex-report <path>` が書く一覧。前処理の後に有効なプログラムだけを数える"
           " (sampler の宣言だけの行は数えない。種類の「指定」は colortexN の Format / Clear / ClearColor / MipmapEnabled)", "",
           "設定の組: " + ", ".join(f"{name} ({' '.join(worlds)})" for name, _, worlds in configs), ""]
    for env in envs:
        sel = [r for r in rows if r[0] == env.name]
        out += [f"## {env.name} (colortex {env.colortex_count} 枚。{env.note})", ""]
        if not sel:
            out += ["なし", ""]
            continue
        out += [f"{len(sel)} 件。番号ごとの件数: " + ", ".join(f"colortex{n} {sum(1 for r in sel if r[1] == n)}" for n in sorted({r[1] for r in sel})), ""]
        out += ["| colortex | 種類 | 場所 | プログラム | 設定 |", "|---|---|---|---|---|"]
        for _, n, kind, where, progs, cfgs in sel:
            shown = ", ".join(progs[:6]) + (f" ほか {len(progs) - 6}" if len(progs) > 6 else "")
            out.append(f"| {n} | {kind} | `{where}` | {shown} | {', '.join(cfgs)} |")
        out.append("")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(out), encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--profile", help="このプロファイルか検証用の組だけ検証する (DEFAULT で既定値)")
    ap.add_argument("--filter", default="", help="ファイル名にこの文字列を含むものだけ")
    ap.add_argument("--full", action="store_true", help="既定値 x 3 ディメンション + 全プロファイルと検証用の組")
    ap.add_argument("--quick", action="store_true", help="既定値 x world0 のみ (既定の動作。互換のため残す)")
    ap.add_argument("--no-cache", action="store_true", help="前回成功したものも含めて全部コンパイルする")
    ap.add_argument("--jobs", type=int, default=default_jobs(), help="並列数 (glslang の起動と、ローダーの検査のプロセスの数)")
    ap.add_argument("--shaders", type=Path, help="検証するシェーダーのフォルダ (既定: このリポジトリの shaders/)")
    ap.add_argument("--env", help="このローダーだけ検証する (カンマ区切り。tools/capabilities.py の ENVS の名前)")
    ap.add_argument("--colortex-report", type=Path, help="colortex の上限を超える使用の一覧を Markdown で書く")
    affected.add_argument(ap)
    args = ap.parse_args()
    if args.shaders:
        set_shaders_dir(args.shaders)
    impact = affected.requested(SHADERS, args.changed)
    cache = SuccessCache("validate", enabled=not args.no_cache)
    loader_cache = SuccessCache("validate-loader", enabled=not args.no_cache)

    options = parse_settings()
    profiles = parse_profiles()
    required, optional = parse_features()
    features = required + optional
    glslang = find_glslang()

    problems = static_checks(options, profiles)
    for p in problems:
        print(f"[static] {p}")

    configs: list[tuple[str, dict, list[str]]] = []
    if args.profile:
        if args.profile in VALIDATION_SETS:
            ov = VALIDATION_SETS[args.profile]
        else:
            ov = {} if args.profile == "DEFAULT" else resolve_profile(args.profile, profiles)
        configs.append((args.profile, ov, ["world0"]))
    elif args.full:
        configs.append(("DEFAULT", {}, WORLDS))
        for p in profiles:
            configs.append((p, resolve_profile(p, profiles), ["world0"]))
        for n, ov in VALIDATION_SETS.items():
            configs.append((n, ov, ["world0"]))
    else:
        configs.append(("DEFAULT", {}, ["world0"]))

    envs = ENVS
    if args.env:
        names = args.env.split(",")
        envs = [e for e in ENVS if e.name in names]
        if len(envs) != len(names):
            sys.exit(f"--env: 未知のローダー (候補: {', '.join(e.name for e in ENVS)})")

    tmpdir = Path(tempfile.mkdtemp(prefix="ray_glsl_"))
    glslang_id = validation_tool_id(glslang)
    loader: dict[str, str] = {}  # 同じ文面は最初の組だけ出す (文面 -> 表示)
    uses: list[loader_checks.ColortexUse] = []
    pairs: list[Pair] = []
    for env in envs:
        for cfg_name, ov, worlds in configs:
            skipped, props_problems, props_uses = properties_by_loader(env, cfg_name, ov, options)
            for p in props_problems:
                loader.setdefault(p.split("] ", 1)[1], p)
            uses += props_uses
            for w in worlds:
                for f in sorted((SHADERS / w).glob("*")):
                    if f.suffix in STAGE_OF_EXT and args.filter in f.name:
                        if impact is not None and not impact.includes(w, affected.program_name(f)):
                            continue
                        pairs.append(Pair(env, cfg_name, ov, f, f"{w}/{f.stem}" not in skipped))
    # glslang はプロセスとして起動するのでスレッドから呼べば並列に走る。ローダーの検査は Python の処理なので別のプロセスで回す
    # Linux の既定の fork は、コンパイルのスレッドが _EXPAND_LOCK を持った瞬間の状態を複製し、子が expanded() で永久に待つので spawn にそろえる
    spawn = multiprocessing.get_context("spawn")
    with cf.ThreadPoolExecutor(max_workers=args.jobs) as ex, cf.ProcessPoolExecutor(max_workers=args.jobs, mp_context=spawn) as px:
        groups = plan_pairs(pairs, options, features, glslang_id)
        scan_groups, scan_keys, scans = submit_scans(px, pairs, loader_cache)
        cached, compiled = compile_groups(groups, options, features, glslang, tmpdir, cache, ex, args.jobs)
        for fut in cf.as_completed(scans):
            for sid, found, msgs in fut.result():
                if not found and not msgs:
                    loader_cache.put(scan_keys[sid])
                for p in scan_groups[sid]:
                    uses += [replace(u, config=p.cfg_name) for u in found]
                    for m in msgs:
                        loader.setdefault(m, f"[{p.env.name}/{p.cfg_name}] {m}")
        failed = 0
        warned = 0
        for p in pairs:
            if p.failed:
                failed += 1
                print(f"FAIL {p.label}")
                for m in p.msgs[:20]:
                    print(f"    {m}")
            elif p.msgs:
                warned += 1
        for p in loader.values():
            print(f"[loader] {p}")
        problems += list(loader.values())
        rows = colortex_rows(uses)
        # 上限が同じローダーでは同じ箇所が並ぶので、ローダーの名前をまとめて 1 行にする
        merged: dict[tuple[int, str, str], list[str]] = {}
        for env_name, n, kind, where, _, _ in rows:
            merged.setdefault((n, kind, where), []).append(env_name)
        for (n, kind, where), env_names in merged.items():
            msg = f"colortex{n} を{kind} {where} ({', '.join(env_names)})"
            print(f"[colortex] {msg}")
            problems.append(msg)
        if args.colortex_report:
            write_colortex_report(args.colortex_report, rows, envs, configs)
    if args.full and not args.filter:
        # 分け合う枠の区間の外の読み書き (check_slots.py --intervals の既定値 x 3 ディメンション)。glslang を全プログラムにもう 1 回掛けるので --full だけ
        for p in check_slots.interval_check(SHADERS, ["DEFAULT"], args.jobs, False, V=sys.modules[__name__],
                                            use_cache=not args.no_cache, impact=impact):
            print(f"[slots] {p}")
            problems.append(p)
    shutil.rmtree(tmpdir, ignore_errors=True)
    cache.save()
    loader_cache.save()
    print(f"\n{len(pairs)} compiled ({len(groups)} distinct bodies: {compiled} compiled, {cached} unchanged, cached), "
          f"{failed} failed, {warned} with warnings, {len(problems)} static problem(s)")
    return 1 if failed or problems else 0


if __name__ == "__main__":
    sys.exit(main())
