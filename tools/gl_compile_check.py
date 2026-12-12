"""
実際の GPU ドライバ (OpenGL 4.6 compatibility コンテキスト) で全プログラムを compile + link する検証ツール

glslangValidator は仕様の文法しか見ないので、ドライバ固有の上限 (NVIDIA の「image uniform は 8 個まで」等) や
リンク時のエラーを取りこぼす。ここでは validate_shaders.py と同じ Iris 前処理の再現結果を
不可視ウィンドウの GL コンテキストで実際にコンパイルし、info log を元ファイルの行番号に戻して表示する

あわせて実機の上限値をダンプし、プログラムごとの使用数と比較する
- 宣言数 (glslang -E で前処理した本文から数える。NVIDIA は未使用でも宣言数で弾くことがある)
- アクティブ数 (リンク後のイントロスペクション。Iris はこれを image unit / texture unit に割り当てる)
- compute の local size / workGroups / shared メモリ、カスタムイメージのサイズ、SSBO のサイズ
- 同じプログラムの段の間でブロック・uniform の宣言 (readonly などの修飾子、layout、メンバー、型) が食い違わないか (AMD はリンクで落とす)

使い方:
    uv run tools/gl_compile_check.py                    # 高速: 既定値 x world0 + 前回成功から変わったプログラムだけ
    uv run tools/gl_compile_check.py --full             # 既定値 x 3 ディメンション + 全プロファイル (world0)
    uv run tools/gl_compile_check.py --no-cache         # 検査結果のキャッシュを使わない (ドライバのキャッシュは別)
    uv run tools/gl_compile_check.py --profile MINIMAL  # 指定プロファイルのみ (DEFAULT で既定値)
    uv run tools/gl_compile_check.py --filter deferred  # プログラム名に文字列を含むものだけ
    uv run tools/gl_compile_check.py --gpu 1070         # 描画 GPU を選ぶ (ゲームを動かしていない GPU で回す)
    uv run tools/gl_compile_check.py --section shadow,gbuffers --world world-1  # プログラム名の先頭とディメンションで区切る
    uv run tools/gl_compile_check.py --full --section composite -j 4             # 全プロファイルを 1 セクションだけ、並列 4
    uv run tools/gl_compile_check.py --limits           # 上限値の一覧も表示
    uv run tools/gl_compile_check.py --report           # プログラムごとの使用数の表も表示
    uv run tools/gl_compile_check.py --all-programs     # program.*.enabled で無効なプログラムも検査する
    uv run tools/gl_compile_check.py --time --gpu 1070  # 検査の代わりにコールドのコンパイル時間を測る
    uv run tools/gl_compile_check.py --shaders <dir>    # 別のフォルダのシェーダーを検査する
    uv run tools/gl_compile_check.py --env 1.7.6        # ローダーを選ぶ (tools/capabilities.py の ENVS。既定 latest。能力が無くて読まれないプログラムは除く)
    uv run tools/gl_compile_check.py --asm --gpu 1070 --section gbuffers_hand_water   # NV のアセンブリの行数 (時間なし。--time を足すと時間も)
    uv run tools/gl_compile_check.py --asm --ray --gpu 1070                           # 保存した設定 (Ray.txt) で。パスも渡せる
    uv run tools/gl_compile_check.py --iris-print --gpu 1070 --margin 64              # Iris の印字の後の本文で NVIDIA の最適化の打ち切りと余裕を見る

必要なもの: glfw, PyOpenGL (uv sync で入る)
"""

from __future__ import annotations

import argparse
import concurrent.futures as cf
import ctypes
import hashlib
import io
import json
import multiprocessing as mp
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
import uuid
from collections import deque
from collections.abc import Callable, Iterator
from contextlib import closing, nullcontext, redirect_stdout
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import validate_shaders as vs  # noqa: E402 - 同じディレクトリの前処理を再利用する
from lib import iris_print  # noqa: E402
from lib import affected as changes  # noqa: E402
from lib.glsl_decls import stage_mismatches  # noqa: E402
from lib.glsl_text import normalize  # noqa: E402
from lib.properties import disabled_programs, preprocess_properties  # noqa: E402

try:
    import glfw
    from OpenGL import GL
except ImportError:
    sys.exit("glfw / PyOpenGL が無い: リポジトリ直下で uv sync を実行し、uv run tools/gl_compile_check.py で起動する")

STAGE_ORDER = ["vert", "tesc", "tese", "geom", "frag", "comp"]
# --section の例示用 (実際の判定はプログラム名の前方一致なので dh_ や gbuffers_water なども指定できる)
SECTIONS = ["setup", "begin", "shadow", "prepare", "deferred", "composite", "final", "gbuffers"]
GL_STAGE = {
    "vert": GL.GL_VERTEX_SHADER,
    "tesc": GL.GL_TESS_CONTROL_SHADER,
    "tese": GL.GL_TESS_EVALUATION_SHADER,
    "geom": GL.GL_GEOMETRY_SHADER,
    "frag": GL.GL_FRAGMENT_SHADER,
    "comp": GL.GL_COMPUTE_SHADER,
}
STAGE_PREFIX = {"vert": "VERTEX", "tesc": "TESS_CONTROL", "tese": "TESS_EVALUATION", "geom": "GEOMETRY", "frag": "FRAGMENT", "comp": "COMPUTE"}
# リンク後の info log はステージごとに見出しが付く (NVIDIA)
LOG_HEADER = {"vertex info": "vert", "geometry info": "geom", "fragment info": "frag", "compute info": "comp",
              "tessellation control info": "tesc", "tessellation evaluation info": "tese"}
REFERENCED_BY = {
    "vert": GL.GL_REFERENCED_BY_VERTEX_SHADER,
    "tesc": GL.GL_REFERENCED_BY_TESS_CONTROL_SHADER,
    "tese": GL.GL_REFERENCED_BY_TESS_EVALUATION_SHADER,
    "geom": GL.GL_REFERENCED_BY_GEOMETRY_SHADER,
    "frag": GL.GL_REFERENCED_BY_FRAGMENT_SHADER,
    "comp": GL.GL_REFERENCED_BY_COMPUTE_SHADER,
}

# NVIDIA: "0(123) : error C1008: ..." / "(0) : error C7624: ..."、AMD/Intel: "ERROR: 0:123: ..."
NV_LOG_RE = re.compile(r"^\s*(\d*)\((\d+)\)\s*:\s*(error|warning)\s+(\w+)\s*:\s*(.*)$", re.I)
GENERIC_LOG_RE = re.compile(r"^\s*(ERROR|WARNING):\s*\d+:(\d+):\s*(.*)$", re.I)

# 前処理済み本文から数える宣言 (glslang -E の出力は 1 宣言 1 行に近いが、念のため ; 区切りで見る)
IMAGE_DECL_RE = re.compile(r"\buniform\s+(?:(?:coherent|volatile|restrict|readonly|writeonly|highp|mediump|lowp)\s+)*[iu]?image\w+\s+(\w+)")
SAMPLER_DECL_RE = re.compile(r"\buniform\s+(?:(?:highp|mediump|lowp)\s+)*[iu]?sampler\w+\s+(\w+)")
SSBO_DECL_RE = re.compile(r"\bbuffer\s+(\w+)\s*\{")
# 行頭の空白に \s を使うと、glslang -E の出力の長い空行の並びで行ごとに先まで読み直して極端に遅くなる
SHARED_DECL_RE = re.compile(r"^[ \t]*shared\s+(\w+)\s+(\w+)\s*((?:\[[^\]]*\])*)\s*;", re.M)
LOCAL_SIZE_RE = re.compile(r"layout\s*\(([^)]*local_size_[xyz][^)]*)\)\s*in\s*;")
WORK_GROUPS_RE = re.compile(r"const\s+ivec3\s+workGroups\s*=\s*ivec3\s*\(([^)]*)\)")

SCALAR_BYTES = {"float": 4, "int": 4, "uint": 4, "bool": 4, "double": 8,
                "vec2": 8, "ivec2": 8, "uvec2": 8, "vec3": 12, "ivec3": 12, "uvec3": 12,
                "vec4": 16, "ivec4": 16, "uvec4": 16, "mat2": 16, "mat3": 36, "mat4": 64}

LIMIT_NAMES = [
    "GL_MAX_IMAGE_UNITS", "GL_MAX_COMBINED_IMAGE_UNIFORMS",
    "GL_MAX_VERTEX_IMAGE_UNIFORMS", "GL_MAX_GEOMETRY_IMAGE_UNIFORMS", "GL_MAX_FRAGMENT_IMAGE_UNIFORMS", "GL_MAX_COMPUTE_IMAGE_UNIFORMS",
    "GL_MAX_TESS_CONTROL_IMAGE_UNIFORMS", "GL_MAX_TESS_EVALUATION_IMAGE_UNIFORMS",
    "GL_MAX_COMBINED_IMAGE_UNITS_AND_FRAGMENT_OUTPUTS",
    "GL_MAX_SHADER_STORAGE_BUFFER_BINDINGS", "GL_MAX_COMBINED_SHADER_STORAGE_BLOCKS",
    "GL_MAX_VERTEX_SHADER_STORAGE_BLOCKS", "GL_MAX_GEOMETRY_SHADER_STORAGE_BLOCKS", "GL_MAX_FRAGMENT_SHADER_STORAGE_BLOCKS",
    "GL_MAX_COMPUTE_SHADER_STORAGE_BLOCKS", "GL_MAX_SHADER_STORAGE_BLOCK_SIZE",
    "GL_MAX_TEXTURE_IMAGE_UNITS", "GL_MAX_VERTEX_TEXTURE_IMAGE_UNITS", "GL_MAX_GEOMETRY_TEXTURE_IMAGE_UNITS",
    "GL_MAX_COMPUTE_TEXTURE_IMAGE_UNITS", "GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS",
    "GL_MAX_COMPUTE_SHARED_MEMORY_SIZE", "GL_MAX_COMPUTE_WORK_GROUP_INVOCATIONS", "GL_MAX_COMPUTE_UNIFORM_COMPONENTS",
    "GL_MAX_VERTEX_UNIFORM_COMPONENTS", "GL_MAX_FRAGMENT_UNIFORM_COMPONENTS", "GL_MAX_GEOMETRY_UNIFORM_COMPONENTS",
    "GL_MAX_VERTEX_ATTRIBS", "GL_MAX_VARYING_COMPONENTS", "GL_MAX_VERTEX_OUTPUT_COMPONENTS", "GL_MAX_FRAGMENT_INPUT_COMPONENTS",
    "GL_MAX_GEOMETRY_OUTPUT_VERTICES", "GL_MAX_GEOMETRY_TOTAL_OUTPUT_COMPONENTS", "GL_MAX_GEOMETRY_OUTPUT_COMPONENTS",
    "GL_MAX_DRAW_BUFFERS", "GL_MAX_COLOR_ATTACHMENTS", "GL_MAX_TEXTURE_SIZE", "GL_MAX_3D_TEXTURE_SIZE",
]
INDEXED_LIMITS = ["GL_MAX_COMPUTE_WORK_GROUP_SIZE", "GL_MAX_COMPUTE_WORK_GROUP_COUNT"]
# RTX 2080 Ti (ドライバ 581.57) の値。GTX 1070 (Pascal) は同じドライバでもこの 2 項目だけ 1536 と緩い
# (--limits で比較済み)。ドライバは緩い方の GPU では通してしまうので、上限との比較で拾う
TARGET_LIMITS: dict[str, int | tuple[int, ...]] = {
    "GL_MAX_COMPUTE_WORK_GROUP_INVOCATIONS": 1024,
    "GL_MAX_COMPUTE_WORK_GROUP_SIZE": (1024, 1024, 64),
}

# Iris が gbuffers / shadow で予約するテクスチャユニット数 (IrisSamplers.WORLD_RESERVED_TEXTURE_UNITS)
IRIS_WORLD_RESERVED_UNITS = 3
# Iris のカスタムイメージは 16 枚まで (ShaderProperties の image.*)
IRIS_MAX_CUSTOM_IMAGES = 16

# Minecraft 26.1 の Iris: ShaderKey 72 本と Sodium 6 パスを Ray の fallback 先に割り付ける
# それ以外の全画面・compute パスは 1 回。古いローダーの内訳は未調査
IRIS_26_1_LINKS = {
    "gbuffers_basic": 3, "gbuffers_line": 1, "gbuffers_textured": 2, "gbuffers_textured_lit": 0,
    "gbuffers_terrain": 4, "gbuffers_block": 5, "gbuffers_entities": 6, "gbuffers_hand": 5, "gbuffers_particles": 1,
    "gbuffers_entities_translucent": 4, "gbuffers_block_translucent": 3, "gbuffers_hand_water": 4,
    "gbuffers_water": 2, "gbuffers_particles_translucent": 1,
    "gbuffers_damagedblock": 1, "gbuffers_armor_glint": 1, "gbuffers_spidereyes": 4,
    "gbuffers_skybasic": 2, "gbuffers_skytextured": 2, "gbuffers_clouds": 2,
    "gbuffers_weather": 1, "gbuffers_lightning": 1, "gbuffers_beaconbeam": 1,
    "shadow": 8, "shadow_solid": 1, "shadow_cutout": 2, "shadow_water": 2,
    "shadow_entities": 8, "shadow_block": 1,
}


def estimated_links(name: str, env: vs.Env) -> int:
    if env.name == "latest" and name.startswith(("gbuffers_", "shadow")) and not name.endswith(".csh") and not name.startswith("shadowcomp"):
        return IRIS_26_1_LINKS[name]
    return 1


def _gl_types(prefixes: list[str], kinds: list[str]) -> set[int]:
    out: set[int] = set()
    for p in prefixes:
        for k in kinds:
            v = getattr(GL, f"GL_{p}{k}", None)
            if v is not None:
                out.add(int(v))
    return out


IMAGE_TYPES = _gl_types(["IMAGE_", "INT_IMAGE_", "UNSIGNED_INT_IMAGE_"],
                        ["1D", "2D", "3D", "2D_RECT", "CUBE", "BUFFER", "1D_ARRAY", "2D_ARRAY", "CUBE_MAP_ARRAY", "2D_MULTISAMPLE", "2D_MULTISAMPLE_ARRAY"])
SAMPLER_TYPES = _gl_types(["SAMPLER_", "INT_SAMPLER_", "UNSIGNED_INT_SAMPLER_"],
                          ["1D", "2D", "3D", "CUBE", "1D_SHADOW", "2D_SHADOW", "1D_ARRAY", "2D_ARRAY", "1D_ARRAY_SHADOW", "2D_ARRAY_SHADOW",
                           "2D_MULTISAMPLE", "2D_MULTISAMPLE_ARRAY", "CUBE_SHADOW", "BUFFER", "2D_RECT", "2D_RECT_SHADOW", "CUBE_MAP_ARRAY", "CUBE_MAP_ARRAY_SHADOW"])


@dataclass
class StageSource:
    path: Path
    stage: str
    source: str
    linemap: list[tuple[str, int]]
    preprocessed: str = ""


@dataclass
class ProgramResult:
    ok: bool
    messages: list[str] = field(default_factory=list)
    usage: dict[str, int] = field(default_factory=dict)
    usage_problems: list[str] = field(default_factory=list)


# GL コンテキストと上限値

def nv_rendering_gpu(selector: str) -> tuple[str, str]:
    """
    NVIDIA の「OpenGL レンダリング GPU」と同じ指定文字列を NVAPI から組み立てる (selector は番号か名前の一部)
    GeForce は WGL_NV_gpu_affinity が無いが、ドライバは環境変数 OGL_DEFAULT_RENDERING_GPU
    (NvApiDriverSettings.h の OGL_IMPLICIT_GPU_AFFINITY_ENV_VAR) をプロファイル設定と同じ書式で読む
    書式: "id,2.0:<デバイスID><ベンダーID>,<バス<<8|スロット>,GF - (<arch>,<impl>,<rev>,<VRAM MB>) @ (0)"。全項目が一致しないと無視される
    """
    try:
        nv = ctypes.WinDLL("nvapi64")
    except OSError:
        sys.exit("--gpu は NVIDIA ドライバ (nvapi64.dll) が必要")
    qi = nv.nvapi_QueryInterface
    qi.restype, qi.argtypes = ctypes.c_void_p, [ctypes.c_uint]

    def fn(fid: int, *argtypes: object):
        return ctypes.CFUNCTYPE(ctypes.c_int, *argtypes)(qi(fid))

    vp, up = ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint)
    fn(0x0150E828)()  # NvAPI_Initialize
    handles, count = (vp * 64)(), ctypes.c_uint()
    fn(0xE5AC921F, vp, up)(ctypes.cast(handles, vp), ctypes.byref(count))  # NvAPI_EnumPhysicalGPUs
    gpus = []
    for i in range(count.value):
        h = handles[i]
        name = ctypes.create_string_buffer(64)
        fn(0xCEEE8E9F, vp, ctypes.c_char_p)(h, name)  # NvAPI_GPU_GetFullName
        gpus.append((i, h, name.value.decode(errors="replace")))
    # "1070" のような数字の名前もあるので、GPU 数より小さい数字だけを番号として扱う
    by_index = selector.isdigit() and int(selector) < len(gpus)
    hits = [g for g in gpus if (by_index and g[0] == int(selector)) or (not by_index and selector.lower() in g[2].lower())]
    if len(hits) != 1:
        sys.exit(f"--gpu {selector} に一致する GPU が 1 つに決まらない: " + ", ".join(f"{i}={n}" for i, _, n in gpus))
    _, h, name = hits[0]
    bus, slot, fb = ctypes.c_uint(), ctypes.c_uint(), ctypes.c_uint()
    fn(0x1BE0B8E5, vp, up)(h, ctypes.byref(bus))  # NvAPI_GPU_GetBusId
    fn(0x2A0A350F, vp, up)(h, ctypes.byref(slot))  # NvAPI_GPU_GetBusSlotId
    fn(0x46FBEB03, vp, up)(h, ctypes.byref(fb))  # NvAPI_GPU_GetPhysicalFrameBufferSize (KB)
    arch = (ctypes.c_uint * 4)(16 | (2 << 16), 0, 0, 0)  # NV_GPU_ARCH_INFO_V2
    fn(0xD8265D24, vp, vp)(h, ctypes.cast(arch, vp))  # NvAPI_GPU_GetArchInfo
    ids = [ctypes.c_uint() for _ in range(4)]
    fn(0x2DDFB66E, vp, up, up, up, up)(h, *(ctypes.byref(v) for v in ids))  # NvAPI_GPU_GetPCIIdentifiers
    brand = "GL" if any(k in name for k in ("Quadro", "RTX A", "NVIDIA RTX")) else "GF"
    spec = (f"id,2.0:{ids[0].value:08X},{(bus.value << 8) | slot.value:08X},{brand} - "
            f"({arch[1]},{arch[2]},{arch[3]},{round(fb.value / 1024)}) @ (0)")
    return spec, name


def create_context() -> object:
    if not glfw.init():
        sys.exit("glfw の初期化に失敗")
    glfw.window_hint(glfw.VISIBLE, glfw.FALSE)
    glfw.window_hint(glfw.CONTEXT_VERSION_MAJOR, 4)
    glfw.window_hint(glfw.CONTEXT_VERSION_MINOR, 6)
    glfw.window_hint(glfw.OPENGL_PROFILE, glfw.OPENGL_COMPAT_PROFILE)
    win = glfw.create_window(64, 64, "ray gl_compile_check", None, None)
    if not win:
        glfw.terminate()
        sys.exit("OpenGL 4.6 compatibility コンテキストを作れない")
    glfw.make_context_current(win)
    return win


def open_context(gpu: str = "") -> object:
    """create_context を、--gpu で選んだ GPU で開く (選んだ GPU にならなければ終了する)"""
    gpu_name = ""
    if gpu:
        # ICD はコンテキスト作成時に読み込まれるので、それより前に環境変数を置けば効く
        os.environ["OGL_DEFAULT_RENDERING_GPU"], gpu_name = nv_rendering_gpu(gpu)
    win = create_context()
    if gpu_name and not gl_string(GL.GL_RENDERER).startswith(gpu_name):
        glfw.terminate()
        sys.exit(f"--gpu {gpu}: {gpu_name} を指定したがドライバが別の GPU でコンテキストを作った")
    return win


def query_limits() -> dict[str, int | tuple[int, ...]]:
    limits: dict[str, int | tuple[int, ...]] = {}
    for name in LIMIT_NAMES:
        enum = getattr(GL, name, None)
        if enum is None:
            continue
        try:
            limits[name] = int(GL.glGetIntegerv(enum))
        except Exception:  # noqa: BLE001 - 未対応の enum は飛ばす
            GL.glGetError()
    for name in INDEXED_LIMITS:
        enum = getattr(GL, name)
        vals = []
        for i in range(3):
            v = ctypes.c_int()
            GL.glGetIntegeri_v(enum, i, ctypes.byref(v))
            vals.append(v.value)
        limits[name] = tuple(vals)
    # 別 GPU (--gpu) の方が緩い項目は、ゲームを動かす GPU の値で判定する
    for name, target in TARGET_LIMITS.items():
        cur = limits.get(name)
        if isinstance(cur, tuple) and isinstance(target, tuple):
            limits[name] = tuple(min(a, b) for a, b in zip(cur, target))
        elif isinstance(cur, int) and isinstance(target, int):
            limits[name] = min(cur, target)
    return limits


def gl_string(enum: int) -> str:
    v = GL.glGetString(enum)
    return v.decode(errors="replace") if v else "?"


# shaders.properties の #if を評価して program.*.enabled = false を拾う (Iris と同じく無効なプログラムは読まれない)

def effective_macros(overrides: dict[str, str | bool], options: dict[str, vs.Option], env: vs.Env | None = None) -> dict[str, str]:
    """設定の実効値 -> マクロ表 (ブール設定は定義の有無, 値設定は値)"""
    # ローダーの既定は最新の Iris (capabilities.ENVS の先頭)。--env で選んだものは本文と同じ値を渡す
    macros: dict[str, str] = {**vs.IRIS_MACROS, **(env or vs.ENVS[0]).macros}
    for name, opt in options.items():
        val = overrides.get(name, opt.default)
        if opt.kind == "bool":
            if val is True or val == "true":
                macros[name] = "1"
        else:
            macros[name] = str(val).rstrip("f") if re.fullmatch(r"-?[\d.]+f?", str(val)) else str(val)
    return macros


def unread_programs(overrides: dict[str, str | bool], options: dict[str, vs.Option], env: vs.Env | None = None) -> set[str]:
    """Iris が読まないプログラム (world/name)。program.*.enabled で止めたものと、ローダーに能力が無くて読まれないもの"""
    env = env or vs.ENVS[0]
    disabled = disabled_programs(preprocess_properties(vs.PROPERTIES, effective_macros(overrides, options, env)))
    return disabled | {f"{w}/{p}" for w in vs.WORLDS for p in vs.loader_checks.missing_programs(env)}


# 前処理 (glslang -E) と宣言数

def glslang_preprocess(glslang: str | None, tmpdir: Path, src: StageSource, tag: str) -> str:
    if glslang is None:
        return ""
    safe = re.sub(r"[^\w.-]", "_", tag)
    tmp = tmpdir / f"{safe}.{src.stage}"
    tmp.write_text(src.source, encoding="utf-8")
    proc = subprocess.run([glslang, "-E", "-S", src.stage, str(tmp)], capture_output=True, text=True, encoding="utf-8", errors="replace")
    return proc.stdout if proc.returncode == 0 else ""


def shared_bytes(pre: str, consts: dict[str, int]) -> int | None:
    total = 0
    for m in SHARED_DECL_RE.finditer(pre):
        size = SCALAR_BYTES.get(m.group(1))
        if size is None:
            return None
        for dim in re.findall(r"\[([^\]]*)\]", m.group(3)):
            dim = dim.strip()
            if dim.isdigit():
                size *= int(dim)
            elif dim in consts:
                size *= consts[dim]
            else:
                return None
        total += size
    return total


def int_consts(pre: str) -> dict[str, int]:
    return {m.group(1): int(m.group(2)) for m in re.finditer(r"const\s+u?int\s+(\w+)\s*=\s*(\d+)u?\s*;", pre)}


INT_CONST_EXPR_RE = re.compile(r"const\s+u?int\s+(\w+)\s*=\s*([^;]+);")


def int_const_values(pre: str) -> dict[str, int]:
    """
    整数の定数を、他の定数を使った四則の式まで評価する (`A * B + 1` など)
    値が要るのは SSBO の要素数のような単純な式だけなので、関数呼び出しや三項演算子を含む式は評価しない
    """
    exprs = {m.group(1): m.group(2).strip() for m in INT_CONST_EXPR_RE.finditer(pre)}
    values: dict[str, int] = {}
    progress = True
    while progress:
        progress = False
        for name, expr in exprs.items():
            if name in values:
                continue
            body = re.sub(r"\b(\d+)u\b", r"\1", expr)
            refs = re.findall(r"[A-Za-z_]\w*", body)
            if any(r not in values for r in refs) or not re.fullmatch(r"[\w\s+\-*/%()]+", body):
                continue
            body = re.sub(r"[A-Za-z_]\w*", lambda m: str(values[m.group(0)]), body).replace("/", "//")
            try:
                values[name] = int(eval(body, {"__builtins__": {}}))  # noqa: S307 - 数字と四則演算子だけに絞ってある
            except (SyntaxError, ZeroDivisionError):
                continue
            progress = True
    return values


# lib/buffers/*.glsl の大きさなしの配列の注記: `uint binLights[]; // 要素数: LIGHT_BIN_KEYS_ALLOC`
# buffer の前の修飾 (readonly を切り替えるマクロ) は読み飛ばす
SSBO_BLOCK_RE = re.compile(r"layout\s*\(\s*std430\s*,\s*binding\s*=\s*(\d+)\s*\)\s*(?:\w+\s+)*buffer\s+\w+\s*\{(.*?)\}", re.S)
SSBO_TAIL_RE = re.compile(r"\w+\s+\w+\s*\[\s*\]\s*;[^\n]*要素数:\s*(\w+)(?:[ \t]+未使用枠:[ \t]*(\d+))?")


# 1 回の実行で大きさなしの配列の要素数を確保量と比べられた binding (どのプログラムにも定数が無ければ検査が抜ける)
TAIL_CHECKED: set[int] = set()


def ssbo_tail_counts() -> dict[int, tuple[str, int]]:
    """binding -> (配列の要素数、配列を使わない組で残す固定領域のバイト数)"""
    text = "\n".join(p.read_text(encoding="utf-8") for p in sorted((vs.SHADERS / "lib" / "buffers").glob("*.glsl")))
    out: dict[int, tuple[str, int]] = {}
    for m in SSBO_BLOCK_RE.finditer(text):
        t = SSBO_TAIL_RE.search(m.group(2))
        if t:
            out[int(m.group(1))] = (t.group(1), int(t.group(2) or "0"))
    return out


# GL でのコンパイルとリンク

def map_log(log: str, default_stage: str, sources: dict[str, StageSource], level: str) -> list[str]:
    msgs: list[str] = []
    stage = default_stage
    for raw in log.splitlines():
        line = raw.strip()
        if not line:
            continue
        low = line.lower().rstrip(":")
        if low in LOG_HEADER:
            stage = LOG_HEADER[low]
            continue
        if set(line) <= {"-"}:
            continue
        m = NV_LOG_RE.match(line)
        if m:
            sev, code, text = m.group(3).lower(), m.group(4), m.group(5)
            if sev == "warning" and level != "warning":
                continue
            where = f"<{stage}>"
            src = sources.get(stage)
            if m.group(1) != "" and src is not None:
                idx = int(m.group(2)) - 1
                if 0 <= idx < len(src.linemap):
                    where = f"{src.linemap[idx][0]}:{src.linemap[idx][1]}"
            msgs.append(f"{sev} {where}: {code}: {text}")
            continue
        m = GENERIC_LOG_RE.match(line)
        if m:
            sev = m.group(1).lower()
            if sev == "warning" and level != "warning":
                continue
            src = sources.get(stage)
            idx = int(m.group(2)) - 1
            where = f"{src.linemap[idx][0]}:{src.linemap[idx][1]}" if src and 0 <= idx < len(src.linemap) else f"<{stage}>"
            msgs.append(f"{sev} {where}: {m.group(3)}")
            continue
        if "error" in low:
            msgs.append(f"error <{stage}>: {line}")
        elif level == "warning":
            msgs.append(f"info <{stage}>: {line}")
    return msgs


def _info_log(obj: int, is_program: bool) -> str:
    log = GL.glGetProgramInfoLog(obj) if is_program else GL.glGetShaderInfoLog(obj)
    if isinstance(log, bytes):
        return log.decode(errors="replace")
    return log or ""


def _resource_props(prog: int, interface: int, index: int, props: list[int]) -> list[int]:
    p = (ctypes.c_uint * len(props))(*props)
    out = (ctypes.c_int * len(props))()
    length = ctypes.c_int()
    GL.glGetProgramResourceiv(prog, interface, index, len(props), p, len(props), ctypes.byref(length), out)
    return list(out)


def _active_count(prog: int, interface: int) -> int:
    v = ctypes.c_int()
    GL.glGetProgramInterfaceiv(prog, interface, GL.GL_ACTIVE_RESOURCES, ctypes.byref(v))
    return v.value


def introspect(prog: int, stages: list[str]) -> dict[str, int]:
    usage: dict[str, int] = {}
    images = samplers = 0
    stage_props = [REFERENCED_BY[s] for s in stages]
    for i in range(_active_count(prog, GL.GL_UNIFORM)):
        vals = _resource_props(prog, GL.GL_UNIFORM, i, [GL.GL_TYPE, GL.GL_ARRAY_SIZE, GL.GL_BLOCK_INDEX] + stage_props)
        typ, arr, block = vals[0], max(vals[1], 1), vals[2]
        if block != -1:
            continue
        if typ in IMAGE_TYPES:
            images += arr
            for s, ref in zip(stages, vals[3:]):
                if ref:
                    usage[f"activeImages.{s}"] = usage.get(f"activeImages.{s}", 0) + arr
        elif typ in SAMPLER_TYPES:
            samplers += arr
            for s, ref in zip(stages, vals[3:]):
                if ref:
                    usage[f"activeSamplers.{s}"] = usage.get(f"activeSamplers.{s}", 0) + arr
    usage["activeImages"] = images
    usage["activeSamplers"] = samplers
    ssbo = _active_count(prog, GL.GL_SHADER_STORAGE_BLOCK)
    usage["activeSSBO"] = ssbo
    max_binding = -1
    block_binding: dict[int, int] = {}
    for i in range(ssbo):
        binding, size = _resource_props(prog, GL.GL_SHADER_STORAGE_BLOCK, i, [GL.GL_BUFFER_BINDING, GL.GL_BUFFER_DATA_SIZE])
        max_binding = max(max_binding, binding)
        block_binding[i] = binding
        usage[f"ssboSize.{binding}"] = size
    usage["maxSSBOBinding"] = max_binding
    # 大きさなしの配列は GL_BUFFER_DATA_SIZE に 1 要素分しか入らないので、先頭の位置と要素の間隔を別に取っておき、
    # check_usage で要素数を掛けて確保量と比べる
    # 構造体の配列は GL_TOP_LEVEL_ARRAY_SIZE が 0、スカラー・ベクトルの配列は GL_ARRAY_SIZE が 0 で出る (NVIDIA)
    for i in range(_active_count(prog, GL.GL_BUFFER_VARIABLE)):
        block, arr_size, arr_stride, top_size, top_stride, offset = _resource_props(
            prog, GL.GL_BUFFER_VARIABLE, i,
            [GL.GL_BLOCK_INDEX, GL.GL_ARRAY_SIZE, GL.GL_ARRAY_STRIDE, GL.GL_TOP_LEVEL_ARRAY_SIZE, GL.GL_TOP_LEVEL_ARRAY_STRIDE, GL.GL_OFFSET])
        if block not in block_binding:
            continue
        if top_size == 0:
            stride = top_stride
        elif arr_size == 0:
            stride = arr_stride
        else:
            continue
        b = block_binding[block]
        # 構造体の配列はアクティブなメンバーごとに出る。先頭のメンバーが使われていないこともあるので、
        # 「ブロックの大きさ - 1 要素」とも比べて小さい方を配列の先頭とみなす (どちらも本当の先頭以上)
        start = min(offset, usage[f"ssboSize.{b}"] - stride)
        usage[f"ssboTailOffset.{b}"] = min(start, usage.get(f"ssboTailOffset.{b}", start))
        usage[f"ssboTailStride.{b}"] = stride
    if "comp" in stages:
        ls = (ctypes.c_int * 3)()
        GL.glGetProgramiv(prog, GL.GL_COMPUTE_WORK_GROUP_SIZE, ls)
        usage["localSizeX"], usage["localSizeY"], usage["localSizeZ"] = ls[0], ls[1], ls[2]
    return usage


# ドライバのコンパイルスレッドの既定の数。NVIDIA は重いプログラム (composite1 など) のリンクを同時に多く走らせると
# 1 本あたりが極端に遅くなる (GTX 1070 / i9-12900KF で composite1 を 8 本同時に 151 秒、1 本なら 9.5 秒)。
# equiv_check の既定 (1 プログラムに 5 回リンク) はスレッド 24 で 193 秒、3〜6 で 60〜67 秒だった
DRIVER_THREADS = 4


def enable_parallel_compile(jobs: int | None = None) -> bool:
    """
    GL_KHR_parallel_shader_compile でドライバのコンパイルスレッドを使う
    glCompileShader がすぐ返るので、先に全部発行してから結果を順に読むと並列に進む
    jobs を指定するとスレッド数をその数にする (既定は DRIVER_THREADS。ゲーム起動中に CPU を食い合わないように絞ることもできる)。1 なら逐次
    """
    if jobs == 1:
        return False
    try:
        from OpenGL.GL.KHR import parallel_shader_compile as khr
        if not khr.glInitParallelShaderCompileKHR():
            return False
        khr.glMaxShaderCompilerThreadsKHR(jobs or DRIVER_THREADS)
        return True
    except Exception:  # noqa: BLE001 - 拡張が無ければ逐次で動かす
        GL.glGetError()
        return False


def start_compiles(stages: list[StageSource]) -> list[int]:
    """コンパイルを発行だけする (結果は compile_and_link が読む)"""
    shaders = []
    for s in stages:
        sh = GL.glCreateShader(GL_STAGE[s.stage])
        GL.glShaderSource(sh, s.source)
        GL.glCompileShader(sh)
        shaders.append(sh)
    return shaders


@dataclass
class PendingLink:
    stages: list[StageSource]
    shaders: list[int]
    prog: int  # 0 ならコンパイルに失敗してリンクしていない
    msgs: list[str]


def start_link(stages: list[StageSource], level: str, started: list[int] | None = None, retrievable: bool = False) -> PendingLink:
    """
    コンパイル結果を読んでリンクを発行だけする (結果は finish_link が読む)
    NVIDIA は最適化とコード生成をリンク時に行うので、ここが重い。並列コンパイル拡張があれば
    glLinkProgram はすぐ返るので、全部発行してから結果を読むとリンクも並列に進む
    retrievable: リンク後に program_binary でバイナリを取れるようにする (ヒントはリンクの前に立てる必要がある)
    """
    by_stage = {s.stage: s for s in stages}
    shaders: list[int] = []
    msgs: list[str] = []
    ok = True
    started = started or start_compiles(stages)
    for s, sh in zip(stages, started):
        status = GL.glGetShaderiv(sh, GL.GL_COMPILE_STATUS)
        msgs += map_log(_info_log(sh, False), s.stage, by_stage, level)
        if not status:
            ok = False
            if not any(m.startswith("error") for m in msgs):
                msgs.append(f"error <{s.stage}>: コンパイル失敗 (log なし)")
        shaders.append(sh)
    prog = 0
    if ok:
        prog = GL.glCreateProgram()
        for sh in shaders:
            GL.glAttachShader(prog, sh)
        if retrievable:
            GL.glProgramParameteri(prog, GL.GL_PROGRAM_BINARY_RETRIEVABLE_HINT, GL.GL_TRUE)
        GL.glLinkProgram(prog)
    return PendingLink(stages, shaders, prog, msgs)


def program_binary(prog: int) -> bytes:
    """リンク済みプログラムのドライバのバイナリ (start_link の retrievable で立てたものだけ取れる)"""
    n = int(GL.glGetProgramiv(prog, GL.GL_PROGRAM_BINARY_LENGTH))
    if n <= 0:
        return b""
    buf = (GL.GLubyte * n)()
    length = GL.GLsizei(0)
    fmt = GL.GLenum(0)
    GL.glGetProgramBinary(prog, n, length, fmt, buf)
    return bytes(buf)[: length.value]


def _resource_name(prog: int, interface: int, index: int) -> str:
    buf = ctypes.create_string_buffer(512)
    length = ctypes.c_int()
    GL.glGetProgramResourceName(prog, interface, index, len(buf), ctypes.byref(length), buf)
    return buf.value.decode(errors="replace")


def ssbo_layout(prog: int) -> dict[str, list[tuple[str, int, int, int, int]]]:
    """
    ### ssbo_layout
    SSBO ごとのメンバーの配置 (リンク後のイントロスペクション)。構造体を並べ替えた・型を変えた時に、オフセットがずれていないかを比べるため

    @param prog - リンク済みのプログラム
    @returns "binding <N> <ブロック名>" -> [(メンバー名, 型, オフセット, 配列の間隔, 最上位の配列の間隔)] をメンバー名順に。アクティブなメンバーだけが出る
    """
    blocks: dict[int, str] = {}
    for i in range(_active_count(prog, GL.GL_SHADER_STORAGE_BLOCK)):
        binding = _resource_props(prog, GL.GL_SHADER_STORAGE_BLOCK, i, [GL.GL_BUFFER_BINDING])[0]
        blocks[i] = f"binding {binding} {_resource_name(prog, GL.GL_SHADER_STORAGE_BLOCK, i)}"
    out: dict[str, list[tuple[str, int, int, int, int]]] = {b: [] for b in blocks.values()}
    for i in range(_active_count(prog, GL.GL_BUFFER_VARIABLE)):
        block, typ, offset, arr_stride, top_stride = _resource_props(
            prog, GL.GL_BUFFER_VARIABLE, i,
            [GL.GL_BLOCK_INDEX, GL.GL_TYPE, GL.GL_OFFSET, GL.GL_ARRAY_STRIDE, GL.GL_TOP_LEVEL_ARRAY_STRIDE])
        if block in blocks:
            out[blocks[block]].append((_resource_name(prog, GL.GL_BUFFER_VARIABLE, i), typ, offset, arr_stride, top_stride))
    for rows in out.values():
        rows.sort()
    return out


def finish_link(p: PendingLink, level: str) -> ProgramResult:
    by_stage = {s.stage: s for s in p.stages}
    ok = p.prog != 0
    usage: dict[str, int] = {}
    if p.prog:
        if not GL.glGetProgramiv(p.prog, GL.GL_LINK_STATUS):
            ok = False
            link_msgs = map_log(_info_log(p.prog, True), p.stages[-1].stage, by_stage, level)
            p.msgs += [f"link: {m}" for m in link_msgs] or ["link: error (log なし)"]
        else:
            usage = introspect(p.prog, [s.stage for s in p.stages])
        GL.glDeleteProgram(p.prog)
    for sh in p.shaders:
        GL.glDeleteShader(sh)
    return ProgramResult(ok, p.msgs, usage)


def compile_and_link(stages: list[StageSource], level: str, started: list[int] | None = None) -> ProgramResult:
    return finish_link(start_link(stages, level, started), level)


# 上限との比較 (静的チェック)

def check_usage(name: str, stages: list[StageSource], res: ProgramResult, limits: dict, buffer_sizes: dict[int, int],
                buffer_pixels: dict[int, int] | None = None) -> list[str]:
    problems: list[str] = []
    buffer_pixels = buffer_pixels or {}
    u = res.usage
    # GLSL のブロックが shaders.properties の bufferObject.N より大きいと範囲外アクセスになる
    for key, size in list(u.items()):
        if not key.startswith("ssboSize."):
            continue
        binding = int(key.split(".")[1])
        alloc = buffer_sizes.get(binding)
        if alloc is None:
            problems.append(f"SSBO binding {binding} に対応する bufferObject.{binding} が shaders.properties に無い")
        elif size > alloc:
            problems.append(f"SSBO binding {binding} のブロック {size} bytes > bufferObject.{binding} = {alloc}")
    # 大きさなしの最後の配列は、lib/buffers の注記の定数 (要素数) を掛けた大きさで比べる
    tails = {int(k.split(".")[1]): v for k, v in u.items() if k.startswith("ssboTailOffset.")}
    if tails:
        names = ssbo_tail_counts()
        pre_all = "\n".join(s.preprocessed for s in stages if s.preprocessed)
        values = int_const_values(pre_all) if pre_all else {}
        for binding, start in sorted(tails.items()):
            alloc = buffer_sizes.get(binding)
            tail = names.get(binding)
            if tail is None:
                problems.append(f"SSBO binding {binding} の大きさなしの配列に「要素数:」の注記が無い (lib/buffers)")
                continue
            const, _ = tail
            if const == SCREEN_PIXELS_NOTE:
                # 画面比の確保。要素数は画面の画素数なので、同じ想定の画面の画素数で比べる
                if binding not in buffer_pixels:
                    problems.append(f"SSBO binding {binding}: 要素数が画面の画素数なのに bufferObject.{binding} が画面比でない")
                    continue
                TAIL_CHECKED.add(binding)
                need = start + u[f"ssboTailStride.{binding}"] * buffer_pixels[binding]
                u[f"ssboNeed.{binding}"] = need
                if alloc is not None and need > alloc:
                    problems.append(f"SSBO binding {binding} の画面の画素数 ({ASSUMED_SCREEN[0]}x{ASSUMED_SCREEN[1]}) の要素で {need} bytes > bufferObject.{binding} = {alloc}")
                continue
            if not pre_all:
                continue  # glslang が無く定数を評価できない
            count = values.get(const)
            if count is None:
                # 設定で変わる要素数は使うモジュールのヘッダにだけある (lib/light/light_bins.glsl)。
                # 定数を持たないプログラムはその配列を添字で引けないので見なくてよい (1 回の実行で一度も見なければ main が警告する)
                if re.search(rf"\b{const}\b", pre_all):
                    problems.append(f"SSBO binding {binding}: 要素数の定数 {const} を評価できない")
                continue
            TAIL_CHECKED.add(binding)
            need = start + u[f"ssboTailStride.{binding}"] * count
            u[f"ssboNeed.{binding}"] = need
            if alloc is not None and need > alloc:
                problems.append(f"SSBO binding {binding} の {const} 要素で {need} bytes > bufferObject.{binding} = {alloc}")
    # AMD は段ごとに違う宣言 (readonly の有無など) をリンクで落とす。NVIDIA は通すのでここで拾う
    problems += stage_mismatches({s.stage: s.preprocessed for s in stages})
    declared_images_total = 0
    for s in stages:
        pre = s.preprocessed
        if not pre:
            continue
        prefix = STAGE_PREFIX[s.stage]
        n_img = len(set(IMAGE_DECL_RE.findall(pre)))
        n_smp = len(set(SAMPLER_DECL_RE.findall(pre)))
        n_ssbo = len(set(SSBO_DECL_RE.findall(pre)))
        declared_images_total += n_img
        u[f"declImages.{s.stage}"] = n_img
        u[f"declSamplers.{s.stage}"] = n_smp
        u[f"declSSBO.{s.stage}"] = n_ssbo
        lim = limits.get(f"GL_MAX_{prefix}_IMAGE_UNIFORMS")
        if isinstance(lim, int) and n_img > lim:
            problems.append(f"{s.stage}: image uniform の宣言 {n_img} > GL_MAX_{prefix}_IMAGE_UNIFORMS {lim}")
        lim = limits.get(f"GL_MAX_{prefix}_SHADER_STORAGE_BLOCKS")
        if isinstance(lim, int) and n_ssbo > lim:
            problems.append(f"{s.stage}: SSBO の宣言 {n_ssbo} > GL_MAX_{prefix}_SHADER_STORAGE_BLOCKS {lim}")
        if s.stage == "comp":
            consts = int_consts(pre)
            sh = shared_bytes(pre, consts)
            if sh is not None:
                u["sharedBytes"] = sh
                lim = limits.get("GL_MAX_COMPUTE_SHARED_MEMORY_SIZE")
                if isinstance(lim, int) and sh > lim:
                    problems.append(f"comp: shared {sh} bytes > GL_MAX_COMPUTE_SHARED_MEMORY_SIZE {lim}")
            wg = WORK_GROUPS_RE.search(pre)
            if wg:
                counts = [int(x) for x in re.findall(r"\d+", wg.group(1))]
                maxc = limits.get("GL_MAX_COMPUTE_WORK_GROUP_COUNT")
                if isinstance(maxc, tuple):
                    for axis, (c, m) in enumerate(zip(counts, maxc)):
                        if c > m:
                            problems.append(f"comp: workGroups[{axis}] {c} > GL_MAX_COMPUTE_WORK_GROUP_COUNT {m}")
    u["declImages"] = declared_images_total
    if res.ok:
        lim = limits.get("GL_MAX_IMAGE_UNITS")
        if isinstance(lim, int) and u.get("activeImages", 0) > lim:
            problems.append(f"アクティブな image {u['activeImages']} > GL_MAX_IMAGE_UNITS {lim} (Iris が image unit を割り当てられない)")
        lim = limits.get("GL_MAX_COMBINED_IMAGE_UNIFORMS")
        if isinstance(lim, int) and u.get("activeImages", 0) > lim:
            problems.append(f"アクティブな image {u['activeImages']} > GL_MAX_COMBINED_IMAGE_UNIFORMS {lim}")
        lim = limits.get("GL_MAX_TEXTURE_IMAGE_UNITS")
        is_world = name.split("/")[-1].startswith(("gbuffers_", "shadow"))
        if isinstance(lim, int):
            avail = lim - (IRIS_WORLD_RESERVED_UNITS if is_world else 0)
            if u.get("activeSamplers", 0) > avail:
                problems.append(f"アクティブな sampler {u['activeSamplers']} > Iris で使えるテクスチャユニット {avail}")
        lim = limits.get("GL_MAX_SHADER_STORAGE_BUFFER_BINDINGS")
        if isinstance(lim, int) and u.get("maxSSBOBinding", -1) >= lim:
            problems.append(f"SSBO binding {u['maxSSBOBinding']} >= GL_MAX_SHADER_STORAGE_BUFFER_BINDINGS {lim}")
        if "localSizeX" in u:
            inv = u["localSizeX"] * u["localSizeY"] * u["localSizeZ"]
            u["localInvocations"] = inv
            lim = limits.get("GL_MAX_COMPUTE_WORK_GROUP_INVOCATIONS")
            if isinstance(lim, int) and inv > lim:
                problems.append(f"local size の積 {inv} > GL_MAX_COMPUTE_WORK_GROUP_INVOCATIONS {lim}")
            lim = limits.get("GL_MAX_COMPUTE_WORK_GROUP_SIZE")
            ls = (u["localSizeX"], u["localSizeY"], u["localSizeZ"])
            if isinstance(lim, tuple) and any(a > b for a, b in zip(ls, lim)):
                problems.append(f"local size {ls} > GL_MAX_COMPUTE_WORK_GROUP_SIZE {lim}")
    return problems


# 画面比の bufferObject (`bufferObject.N = <1 画素のバイト数> true <横の倍率> <縦の倍率>`) の確保量を見積もる画面。
# Iris は (int)(幅 x 倍率) x (int)(高さ x 倍率) x バイト数を確保するので、想定する最大の画面で上限と比べる
ASSUMED_SCREEN = (3840, 2160)
# lib/buffers の大きさなしの配列の注記で、画面比の確保の画素数を表す語 (`// 要素数: 画面の画素数`)
SCREEN_PIXELS_NOTE = "画面の画素数"
BUFFER_OBJECT_RE = re.compile(r"^\s*bufferObject\.(\d+)\s*=\s*(.+?)\s*$")


def parse_buffer_object(value: str) -> tuple[int, int | None] | None:
    """bufferObject の値 -> (想定の画面での確保バイト数, 画面比なら画素数 / 固定なら None)。読めなければ None"""
    parts = value.split()
    if len(parts) == 1 and parts[0].isdigit():
        return int(parts[0]), None
    if len(parts) == 4 and parts[0].isdigit():
        try:
            sx, sy = float(parts[2]), float(parts[3])
        except ValueError:
            return None
        if parts[1].lower() != "true":
            # Iris は 2 番目が true でなければ画面比にせず、1 番目のバイト数だけを確保する
            return int(parts[0]), None
        pixels = int(ASSUMED_SCREEN[0] * sx) * int(ASSUMED_SCREEN[1] * sy)
        return int(parts[0]) * pixels, pixels
    return None


def buffer_object_entries(prop_lines: list[str]) -> dict[int, tuple[int, int | None]]:
    out: dict[int, tuple[int, int | None]] = {}
    for ln in prop_lines:
        m = BUFFER_OBJECT_RE.match(ln)
        if m:
            parsed = parse_buffer_object(m.group(2))
            if parsed is not None:
                out[int(m.group(1))] = parsed
    return out


def buffer_object_sizes(prop_lines: list[str]) -> dict[int, int]:
    return {b: size for b, (size, _) in buffer_object_entries(prop_lines).items()}


def buffer_object_pixels(prop_lines: list[str]) -> dict[int, int]:
    """画面比の bufferObject の binding -> 想定の画面の画素数"""
    return {b: px for b, (_, px) in buffer_object_entries(prop_lines).items() if px is not None}


def check_properties(prop_lines: list[str], limits: dict) -> list[str]:
    """カスタムイメージ・SSBO・影マップの解像度を上限と比べる"""
    problems: list[str] = []
    images = [ln for ln in prop_lines if re.match(r"^\s*image\.\w+\s*=", ln)]
    if len(images) > IRIS_MAX_CUSTOM_IMAGES:
        problems.append(f"カスタムイメージ {len(images)} 枚 > Iris の上限 {IRIS_MAX_CUSTOM_IMAGES}")
    for ln in images:
        key, val = ln.split("=", 1)
        parts = val.split()
        if len(parts) < 7 or parts[5] == "true":
            continue
        dims = [int(x) for x in parts[6:]]
        lim = limits.get("GL_MAX_3D_TEXTURE_SIZE" if len(dims) == 3 else "GL_MAX_TEXTURE_SIZE")
        if isinstance(lim, int) and max(dims) > lim:
            problems.append(f"{key.strip()}: サイズ {dims} > 上限 {lim}")
    lim = limits.get("GL_MAX_SHADER_STORAGE_BLOCK_SIZE")
    for ln in prop_lines:
        m = BUFFER_OBJECT_RE.match(ln)
        if not m:
            continue
        parsed = parse_buffer_object(m.group(2))
        if parsed is None:
            problems.append(f"bufferObject.{m.group(1)} = {m.group(2)}: 書式を読めない")
            continue
        size, pixels = parsed
        if isinstance(lim, int) and size > lim:
            at = f" ({ASSUMED_SCREEN[0]}x{ASSUMED_SCREEN[1]} の画面で)" if pixels is not None else ""
            problems.append(f"bufferObject.{m.group(1)} = {size}{at} > GL_MAX_SHADER_STORAGE_BLOCK_SIZE {lim}")
    return problems


# メイン

def run_key(stages: list[StageSource]) -> str:
    # 前処理後の本文が同じなら結果も同じなので 1 回の実行の中で使い回す (設定差分が効かないプログラムが多い)
    key_src = "\0".join(s.stage + (s.preprocessed or s.source) for s in stages)
    return hashlib.sha1(key_src.encode()).hexdigest()


def collect_programs(world: str, flt: str, sections: list[str] | None = None,
                     impact: changes.Impact | None = None) -> dict[str, list[Path]]:
    progs: dict[str, list[Path]] = {}
    for f in sorted((vs.SHADERS / world).glob("*")):
        if f.suffix not in vs.STAGE_OF_EXT or flt not in f.stem:
            continue
        if sections and not any(f.stem.startswith(s) for s in sections):
            continue
        name = changes.program_name(f)
        if impact is None or impact.includes(world, name):
            progs.setdefault(name, []).append(f)
    for files in progs.values():
        files.sort(key=lambda p: STAGE_ORDER.index(vs.STAGE_OF_EXT[p.suffix]))
    return progs


def program_sources(ov: dict[str, str | bool], options: dict[str, vs.Option], features: list[str], env: vs.Env,
                     world: str, flt: str, sections: list[str], all_programs: bool,
                     impact: changes.Impact | None = None) -> Iterator[tuple[str, list[StageSource]]]:
    disabled = unread_programs(ov, options, env)
    for pname, files in collect_programs(world, flt, sections, impact).items():
        if f"{world}/{pname.removesuffix('.csh')}" in disabled and not all_programs:
            continue
        stages = []
        for f in files:
            src, lm = vs.build_source(f, ov, options, features, env)
            stages.append(StageSource(f, vs.STAGE_OF_EXT[f.suffix], src, lm))
        yield pname, stages


def program_texts(shaders: Path, configs: list[tuple[str, dict, list[str]]], env: vs.Env, glslang: str,
                  flt: str, sections: list[str], all_programs: bool, jobs: int | None) -> dict[tuple[str, str], dict[str, str]]:
    """各設定の前処理後の本文を比べる鍵。設定そのものやコメントの差は数えない"""
    previous = vs.SHADERS
    vs.set_shaders_dir(shaders)
    try:
        options = vs.parse_settings()
        features = sum(vs.parse_features(), [])
        texts: dict[tuple[str, str], dict[str, str]] = {}
        with tempfile.TemporaryDirectory(prefix="ray_impact_") as tmp, cf.ThreadPoolExecutor(max_workers=jobs) as ex:
            cache: dict[str, cf.Future[str]] = {}

            def text(stage: StageSource, key: str) -> str:
                pre = glslang_preprocess(glslang, Path(tmp), stage, key)
                if not pre:
                    sys.exit(f"glslang -E failed: {stage.path}")
                return "\n".join([stage.stage, *normalize(pre)])

            for cfg, ov, worlds in configs:
                for world in worlds:
                    pending = {}
                    for name, stages in program_sources(ov, options, features, env, world, flt, sections, all_programs):
                        futures = []
                        for stage in stages:
                            key = hashlib.sha1((stage.stage + stage.source).encode()).hexdigest()
                            if key not in cache:
                                cache[key] = ex.submit(text, stage, key)
                            futures.append(cache[key])
                        pending[name] = futures
                    texts[cfg, world] = {name: hashlib.sha1("\0".join(f.result() for f in futures).encode()).hexdigest()
                                         for name, futures in pending.items()}
            return texts
    finally:
        vs.set_shaders_dir(previous)


def report_impact(base: dict[tuple[str, str], dict[str, str]], new: dict[tuple[str, str], dict[str, str]],
                  env: vs.Env) -> dict[tuple[str, str], set[str]]:
    affected = {}
    for cfg_world, after in new.items():
        before = base[cfg_world]
        changed = {name for name in after if before.get(name) != after[name]}
        removed = before.keys() - after.keys()
        affected[cfg_world] = changed
        for name in sorted(changed):
            print(f"  {'changed' if name in before else 'added':7} {name}")
        for name in sorted(removed):
            print(f"  removed {name}")
        cfg, world = cfg_world
        summary = f"[{env.name}/{cfg}] {world}: {len(changed)} changed/added programs, {len(removed)} removed"
        if env.name == "latest":
            summary += f", {sum(estimated_links(name, env) for name in changed)} affected Iris links"
        print(summary, flush=True)
    return affected


def cold_build_time(stages: list[StageSource], nonce: str) -> tuple[float, float, bool]:
    """
    ### cold_build_time
    1 プログラムを Iris と同じく逐次に compile -> link し、かかった時間を測る

    @param stages - プログラムのステージ
    @param nonce - #version の直後に足す #define の名前の一部。ドライバのディスクキャッシュは本文がキーなので、実行ごとに変えるとキャッシュに当たらない
    @returns (全ステージの compile の秒, link の秒, 成功したか)
    """
    shaders = []
    ok = True
    t0 = time.perf_counter()
    for s in stages:
        head, rest = s.source.split("\n", 1)
        sh = GL.glCreateShader(GL_STAGE[s.stage])
        GL.glShaderSource(sh, f"{head}\n#define RAY_COLD_{nonce}\n{rest}")
        GL.glCompileShader(sh)
        ok &= bool(GL.glGetShaderiv(sh, GL.GL_COMPILE_STATUS))
        shaders.append(sh)
    t1 = time.perf_counter()
    prog = GL.glCreateProgram()
    for sh in shaders:
        GL.glAttachShader(prog, sh)
    GL.glLinkProgram(prog)
    ok &= bool(GL.glGetProgramiv(prog, GL.GL_LINK_STATUS))
    t2 = time.perf_counter()
    GL.glDeleteProgram(prog)
    for sh in shaders:
        GL.glDeleteShader(sh)
    return t1 - t0, t2 - t1, ok


def asm_stats(stages: list[StageSource], all_stages: bool = False, show_errors: bool = False) -> str | None:
    """
    ### asm_stats
    リンク後のドライバのバイナリに入っている NV のアセンブリの行・一時変数・ループの数を数える
    時間はほかの負荷で ±30〜50% 揺れるが、行は揺れないので、変更の前後の比較に使う

    @param stages - プログラムのステージ
    @param all_stages - 頂点・ジオメトリも数える (既定はフラグメントとコンピュート)
    @param show_errors - リンクに失敗したときはドライバの診断を出す
    @returns 「ステージ lines=.. temps=.. ...」を `; ` でつないだ文字列。リンクに失敗したら None
    """
    p = start_link(stages, "error", start_compiles(stages), retrievable=True)
    data = program_binary(p.prog) if p.prog and GL.glGetProgramiv(p.prog, GL.GL_LINK_STATUS) else b""
    result = finish_link(p, "error")
    if not result.ok:
        if show_errors:
            for message in result.messages:
                print(f"    {message}")
        return None
    text = data.decode("latin-1")
    out = []
    for m in re.finditer(r"!!NV(\w+)5\.0", text):
        if m.group(1) not in ("fp", "cp") and not all_stages:
            continue
        e = re.compile(r"\nEND\s*(\n|\x00|$)").search(text, m.start())
        a = text[m.start():e.start() + 4] if e else text[m.start():]
        temps = sum(len(x.split(",")) for x in re.findall(r"^TEMP (R\d+(?:, R\d+)*);", a, re.M))
        lmem = sum(int(x) for x in re.findall(r"TEMP lmem\d+\[(\d+)\];", a))
        calls = len(re.findall(r"^\s*CAL", a, re.M))
        rep, rep_n, rep_probe = iris_print.loop_marks(a)
        tex = len(re.findall(r"^\s*(?:TEX|TXL|TXF|TXD|TXG|TXB|LOAD|LDC)", a, re.M))
        out.append(f"{m.group(1)} lines={a.count(chr(10))} temps={temps} lmem={lmem} CAL={calls} REP={rep} REPn={rep_n} "
                   f"REP{iris_print.LOOP_PROBE_COUNT}={rep_probe} tex={tex}")
    return "; ".join(out) or "no-asm"


ASM_FIELD_RE = re.compile(rf"^(fp|cp) .*?\blmem=(\d+) .*?\bREP=(\d+) REPn=(\d+) REP{iris_print.LOOP_PROBE_COUNT}=(\d+)")

# ASM の採取・集計、余裕の判定、前処理・印字が変わるときは該当するキーの版を上げる
ASM_PROBE_VERSION = "iris-asm-v2"
CLIFF_CHECK_VERSION = "iris-cliff-v2"
PRINT_INPUT_VERSION = "iris-print-v1"


def iris_stages(stages: list[StageSource], printer: iris_print.IrisPrinter, glslang: str, tmpdir: Path) -> list[StageSource] | None:
    """glslang -E の後に Iris の glsl-transformer で印字し直した本文のステージ (ゲームのドライバが受け取る形)"""
    pres = [glslang_preprocess(glslang, tmpdir, s, f"iris_{s.path.parent.name}_{s.path.name}") for s in stages]
    if not all(pres):
        return None
    return [StageSource(s.path, s.stage, t, []) for s, t in zip(stages, printer.print_sources(pres))]


def cliff_check(stages: list[StageSource], st: str, margin: int,
                probe: Callable[[list[StageSource], int, bool], str | None]) -> tuple[str, str | None, bool, bool]:
    """
    ### cliff_check
    NVIDIA のコンパイラの最適化の打ち切りを見る。本文が限度を越えるとプログラム全体でループの回数の解析と
    定数の配列の畳み込みが外れ、回数が定数のループがあっても `REP.S {n}` が 0 個になり、lmem が増える

    @param stages - Iris の印字の後のステージ
    @param st - asm_stats の結果
    @param margin - 0 より大きければ、打ち切りの手前のプログラムに無害な式を 1, 2, 4.. 個 (margin まで) 足し、越える数を測る
    @returns (表示に足す文字列, 打ち切り側なら警告の文, 測定した余裕が指定未満か, 測定に成功したか)
    """
    m = next((ASM_FIELD_RE.match(x) for x in st.split("; ") if ASM_FIELD_RE.match(x)), None)
    main_stage = next((s for s in stages if s.stage in ("frag", "comp")), None)
    if not m or main_stage is None:
        return "", None, False, True
    loops = iris_print.const_loops(main_stage.source)
    rep, rep_n = int(m.group(3)), int(m.group(4))
    source = main_stage.source
    # 余裕の測定で見る数。ループを足した本文では、足したループ (REP.S {64}) だけを見る
    counted = 4
    # 打ち切り側では展開もされないので、ループは本文の定数のループ以上の数が残る (小さなプログラムで全部展開されて回数の分かる REP が無いのと分ける)
    if loops and rep >= loops and not rep_n:
        # 本文の定数のループが消える関数・枝の中だけだと、打ち切りの手前でも REP.S {n} が無い (DoF の composite18・22)。ループを足して見分ける
        source = iris_print.loop_source(source, main_stage.stage)
        if source is None:
            return f"打ち切りの確認用の main が見つからない (loops={loops})", None, False, False
        ls = probe([StageSource(s.path, s.stage, source, []) if s is main_stage else s for s in stages], 0, False)
        lm = next((ASM_FIELD_RE.match(x) for x in (ls or "").split("; ") if ASM_FIELD_RE.match(x)), None)
        if lm is None:
            return f"打ち切りの確認に失敗 (loops={loops})", None, False, False
        counted = 5
        rep_n = int(lm.group(counted))
        if not rep_n:
            return f"cliff (定数のループ {loops}、REP.S {{n}} 0/{rep}、足したループも REP.S {{64}} なし、lmem {m.group(2)})", \
                f"最適化の打ち切り側 (回数が定数のループ {loops} 個があり、足した回数 64 のループも REP.S {{64}} にならない、lmem {m.group(2)})", False, True
    if margin <= 0 or not rep_n:
        return f"loops={loops}", None, False, True
    k = 1
    while True:
        padded = iris_print.pad_source(source, main_stage.stage, k)
        if padded is None:
            return f"余裕の測定用の main が見つからない (loops={loops})", None, False, False
        ps = probe([StageSource(s.path, s.stage, padded, []) if s is main_stage else s for s in stages], k, False)
        pm = next((ASM_FIELD_RE.match(x) for x in (ps or "").split("; ") if ASM_FIELD_RE.match(x)), None)
        if pm is None:
            return f"余裕の測定に失敗 (式 {k} 個)", None, False, False
        if int(pm.group(counted)) == 0:
            return f"余裕 <{k} (足すと lmem {m.group(2)} -> {pm.group(2)})", None, True, True
        if k == margin:
            return f"余裕 >={margin}", None, False, True
        k = min(k * 2, margin)


def read_ray_settings(path: str) -> dict[str, str]:
    """保存済みのシェーダー設定 (Ray.txt) の `KEY=VALUE` を読む。path が空なら $RAY_MC_DIR/shaderpacks/Ray.txt"""
    if not path:
        if not os.environ.get("RAY_MC_DIR"):
            sys.exit("--ray にパスを渡すか、RAY_MC_DIR を指定する")
        path = str(Path(os.environ["RAY_MC_DIR"]) / "shaderpacks" / "Ray.txt")
    out: dict[str, str] = {}
    for ln in Path(path).read_text(encoding="latin-1").splitlines():
        ln = ln.strip()
        if ln and not ln.startswith("#") and "=" in ln:
            k, v = ln.split("=", 1)
            out[k.strip()] = v.strip()
    return out


@dataclass
class ProgramMeasurement:
    """検査の集計と、親プロセスがプログラム順に出す診断"""

    comp: float
    link: float
    links: list[float]
    ok: bool
    stats: str | None
    note: str = ""
    warn: str | None = None
    margin_short: bool = False
    diagnostics: str = ""
    cached_probes: int = 0


def measure_program(stages: list[StageSource], reps: int, nonce: str, asm: bool, all_stages: bool,
                    margin: int | None, probe_key: str = "") -> ProgramMeasurement:
    """同じコンテキストで原本と余裕を測り、判定をまとめて返す"""
    comps, links, ok = [], [], True
    for i in range(reps):
        comp, link, linked = cold_build_time(stages, f"{nonce}{i}")
        comps.append(comp)
        links.append(link)
        ok &= linked
    probes = closing(iris_print.CheckCache()) if probe_key else nullcontext()
    cached_probes = 0
    with redirect_stdout(io.StringIO()) as diagnostics, probes as cache:
        def probe(sources: list[StageSource], pad: int, all_stages: bool) -> str | None:
            nonlocal cached_probes
            if cache is None:
                return asm_stats(sources, all_stages, show_errors=True)
            key = vs.SuccessCache.key(probe_key, str(pad), str(all_stages), run_key(sources))
            if (hit := cache.get_asm(key)) is not None:
                cached_probes += 1
                return hit
            result = asm_stats(sources, all_stages, show_errors=True)
            if result and result != "no-asm":
                cache.put_asm(key, result)
            return result

        stats = probe(stages, 0, all_stages) if asm and ok else None
        ok &= not asm or stats is not None
        note, warn, short, measured = (cliff_check(stages, stats, margin, probe) if margin is not None and stats
                                        else ("", None, False, True))
    comp, link = (statistics.median(comps), statistics.median(links)) if reps else (0.0, 0.0)
    return ProgramMeasurement(comp, link, links, ok and measured, stats, note, warn, short, diagnostics.getvalue(), cached_probes)


def time_programs(configs: list[tuple[str, dict, list[str]]], options: dict[str, vs.Option], features: list[str],
                  flt: str, sections: list[str], all_programs: bool, reps: int = 1, asm: bool = False,
                  all_stages: bool = False, env: vs.Env | None = None,
                  printer: iris_print.IrisPrinter | None = None, glslang: str | None = None, margin: int = 0,
                  affected: dict[tuple[str, str], set[str]] | None = None,
                  persist: iris_print.CheckCache | None = None,
                  executor: cf.ProcessPoolExecutor | None = None, *,
                  impact: changes.Impact | None = None, cliff_only: bool = False) -> int:
    """
    --time / --asm: 有効なプログラムのコールドのコンパイル時間とアセンブリの統計を表示する。同じ本文は 1 回の実行の中で 1 回だけ測る
    reps が 2 以上なら回ごとに nonce を変えて繰り返し、時間は中央値 (リンクは全回の値も表示)。0 ならアセンブリだけ
    printer があれば (--iris-print) Iris の印字の後の本文で測り、最適化の打ち切りを見る
    """
    nonce = uuid.uuid4().hex[:12]
    env = env or vs.ENVS[0]
    seen: dict[tuple[str, str], ProgramMeasurement] = {}
    total = 0.0
    count = failed = cached = cached_probes = 0
    cliffs: list[str] = []
    margin_failures: list[str] = []
    tmpdir = Path(tempfile.mkdtemp(prefix="ray_glcheck_"))
    t_all = time.perf_counter()
    probe_key = ""
    if persist and printer and glslang:
        # 印字済みの本文が同一なら、ローダーや設定が別でもドライバが調べる内容は同じ
        probe_key = vs.SuccessCache.key(ASM_PROBE_VERSION, gl_string(GL.GL_VENDOR), gl_string(GL.GL_RENDERER),
                                         gl_string(GL.GL_VERSION))
        check_key = vs.SuccessCache.key(CLIFF_CHECK_VERSION, probe_key, str(all_stages), str(margin))
        print_key = vs.SuccessCache.key(PRINT_INPUT_VERSION, check_key, printer.digest, vs.tool_version(glslang),
                                        vs.tool_version(str(printer.bin / ("java.exe" if os.name == "nt" else "java"))))
    if printer:
        # リンクの途中で未読の本体だけ新しい版になると、先に読んだ共有コードと食い違う
        suffixes = {".glsl", *vs.STAGE_OF_EXT}
        for path in vs.SHADERS.rglob("*"):
            if path.suffix in suffixes:
                vs.read_lines(path)

    def prepare(programs: Iterator[tuple[str, list[StageSource]]], selected: set[str] | None) -> Iterator[
            tuple[tuple[str, str], list[str], bool, ProgramMeasurement | cf.Future[ProgramMeasurement] | None]]:
        # 前処理しながらリンクを進め、行と診断は従来のプログラム順に返す
        pending = deque()
        in_flight: dict[str, cf.Future[ProgramMeasurement]] = {}
        for pname, stages in programs:
            if selected is not None and pname not in selected:
                continue
            key = pname, run_key(stages)
            cache_keys = []
            hit = None
            result: ProgramMeasurement | cf.Future[ProgramMeasurement] | None = None
            if key not in seen:
                if persist:
                    raw_key = vs.SuccessCache.key(print_key, key[1])
                    hit = persist.get(raw_key)
                if printer and hit is None:
                    printed = iris_stages(stages, printer, glslang or "", tmpdir)
                    if printed is not None:
                        stages = printed
                        if persist:
                            printed_key = vs.SuccessCache.key(check_key, run_key(stages))
                            hit = persist.get(printed_key)
                            cache_keys = [raw_key] if hit is not None else [raw_key, printed_key]
                else:
                    printed = stages
                if hit is not None:
                    result = ProgramMeasurement(0.0, 0.0, [], True, *hit)
                elif printed is not None:
                    measure_args = stages, reps, nonce, asm, all_stages, margin if printer else None, probe_key
                    if executor:
                        if cache_keys:
                            result = in_flight.get(printed_key)
                        if result is None:
                            result = executor.submit(measure_program, *measure_args)
                            if cache_keys:
                                in_flight[printed_key] = result
                    else:
                        result = measure_program(*measure_args)
            pending.append((key, cache_keys, hit is not None, result))
            while pending:
                first = pending[0][-1]
                if isinstance(first, cf.Future) and not first.done():
                    break
                yield pending.popleft()
        yield from pending

    for cfg_name, ov, worlds in configs:
        for world in worlds:
            config_total = weighted = 0.0
            programs = link_count = 0
            sources = program_sources(ov, options, features, env, world, flt, sections, all_programs, impact)
            selected = affected[cfg_name, world] if affected is not None else None
            for key, cache_keys, hit, result in prepare(sources, selected):
                pname = key[0]
                prog_key = f"{world}/{pname.removesuffix('.csh')}"
                line = f"[{env.name}/{cfg_name}] {prog_key:36s} "
                reused = key in seen
                if not reused:
                    if result is None:
                        failed += 1
                        print(line + " FAIL (glslang -E)", flush=True)
                        continue
                    measurement = result.result() if isinstance(result, cf.Future) else result
                    if measurement.diagnostics:
                        print(measurement.diagnostics, end="", flush=True)
                    if persist and cache_keys and measurement.ok and measurement.stats and measurement.stats != "no-asm":
                        persist.put(cache_keys, (measurement.stats, measurement.note, measurement.warn,
                                                 measurement.margin_short))
                    if measurement.margin_short:
                        margin_failures.append(f"[{cfg_name}] {prog_key}: {measurement.note}")
                    seen[key] = measurement
                    total += measurement.comp + measurement.link
                    count += 1
                    failed += not measurement.ok
                    cached += hit
                    cached_probes += measurement.cached_probes
                measurement = seen[key]
                if reps:
                    line += (f"{measurement.comp + measurement.link:7.2f}s "
                             f"(compile {measurement.comp:6.2f} link {measurement.link:6.2f}")
                    line += (" all " + " ".join(f"{x:.2f}" for x in measurement.links) if reps > 1 else "") + ")"
                    if measurement.ok:
                        uses = estimated_links(pname, env)
                        config_total += measurement.comp + measurement.link
                        weighted += uses * (measurement.comp + measurement.link)
                        link_count += uses
                        programs += 1
                        if env.name == "latest":
                            line += f" x{uses}"
                if measurement.warn and not reused:
                    cliffs.append(f"[{cfg_name}] {prog_key}: {measurement.warn}")
                if reused:
                    line += " (reused)"
                print(line + ("" if measurement.ok else "  FAIL")
                      + (f"  [{measurement.stats}]" if measurement.stats else "")
                      + (f"  {measurement.note}" if measurement.note else ""), flush=True)
            if reps:
                summary = f"[{env.name}/{cfg_name}] {world}: {programs} programs, cold sum {config_total:.1f}s"
                if env.name == "latest":
                    summary += f", {link_count} Iris links, weighted estimate {weighted:.1f}s"
                else:
                    summary += ", Iris link counts unknown"
                print(summary, flush=True)
    shutil.rmtree(tmpdir, ignore_errors=True)
    for c in cliffs:
        print(f"[warn] {c}")
    for m in margin_failures:
        print(f"[warn] {m}")
    print(f"\n{count} programs" + (f", cold sum {total:.1f}s" if reps or not printer else "")
          + f", wall {time.perf_counter() - t_all:.1f}s, {failed} failed"
          + (f", {cached} cached, {cached_probes} cached probes" if persist else "")
          + (f", {len(cliffs)} cliff, {len(margin_failures)} below margin" if printer else ""))
    return 1 if failed or (margin > 0 and (cliffs or margin_failures)) or (cliff_only and cliffs) else 0


def select_configs(args: argparse.Namespace, worlds: list[str]) -> list[tuple[str, dict, list[str]]]:
    if args.ray is not None:
        return [("RAY", read_ray_settings(args.ray), worlds or ["world0"])]
    profiles = vs.parse_profiles()
    if args.profile:
        # プロファイルに載せない機能を ON にした検証用の組の名前も受け付ける
        return [(p, {} if p == "DEFAULT" else vs.VALIDATION_SETS[p] if p in vs.VALIDATION_SETS else vs.resolve_profile(p, profiles),
                 worlds or ["world0"]) for p in args.profile.split(",")]
    if args.full:
        return [("DEFAULT", {}, worlds or vs.WORLDS), *[(p, vs.resolve_profile(p, profiles), ["world0"]) for p in profiles]]
    return [("DEFAULT", {}, worlds or ["world0"])]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--profile", help="このプロファイルだけ (DEFAULT で既定値。カンマ区切りで複数)")
    ap.add_argument("--filter", default="", help="プログラム名にこの文字列を含むものだけ")
    ap.add_argument("--section", default="", help=f"プログラム名の先頭で区切る (カンマ区切り。例 {','.join(SECTIONS)})")
    ap.add_argument("--world", default="", help="ディメンションを指定 (カンマ区切り。例 world-1,world1。--full の DEFAULT 以外は既定 world0)")
    ap.add_argument("--gpu", default="", help="NVIDIA の描画 GPU を番号か名前の一部で選ぶ (例 1070。ゲームと別の GPU で回す)")
    ap.add_argument("-j", "--jobs", type=int, help=f"並列数 (既定: glslang は CPU 数、ドライバは {DRIVER_THREADS}、"
                    "--iris-print は 1)。--iris-print では別コンテキストでプログラム単位に検査する。--time は逐次")
    ap.add_argument("--full", action="store_true", help="既定値 x 3 ディメンション + 全プロファイル")
    ap.add_argument("--quick", action="store_true", help="既定値 x world0 のみ (既定の動作。互換のため残す)")
    ap.add_argument("--no-cache", action="store_true", help="検査結果のキャッシュを使わずリンクし直す (ドライバのキャッシュは別)")
    ap.add_argument("--limits", action="store_true", help="上限値の一覧を表示")
    ap.add_argument("--report", action="store_true", help="プログラムごとの使用数を表示")
    ap.add_argument("--warnings", action="store_true", help="ドライバの警告も表示")
    ap.add_argument("--all-programs", action="store_true", help="program.*.enabled で無効なプログラムも検査")
    ap.add_argument("--time", action="store_true", help="検査の代わりに、ドライバのキャッシュを外したコンパイル時間をプログラムごとに測る")
    ap.add_argument("--reps", type=int, default=1, help="--time で同じ本文を回ごとに nonce を変えて繰り返す回数 (中央値を出す)")
    ap.add_argument("--asm", action="store_true", help="リンク後の NV のアセンブリの行・一時変数・ループの数も出す (--time なしならアセンブリだけ)")
    ap.add_argument("--all-stages", action="store_true", help="--asm で頂点・ジオメトリも数える")
    ap.add_argument("--iris-print", action="store_true",
                    help="Iris の glsl-transformer で印字し直した本文 (ゲームと同じ形) で --asm を取り、NVIDIA の最適化の打ち切りの印があれば警告 "
                         "(Iris の jar は RAY_IRIS_JAR か $RAY_MC_DIR/mods、JDK は RAY_JAVA_HOME か JAVA_HOME)")
    cliff = ap.add_mutually_exclusive_group()
    cliff.add_argument("--margin", type=int, default=0, metavar="N",
                       help="--iris-print で無害な式を N 個まで足して余裕を測り、打ち切りまたは余裕不足なら失敗する")
    cliff.add_argument("--cliff-only", action="store_true",
                       help="開発用: --iris-print で余裕の測定をせず、元の本文だけで打ち切りを検査し、検出したら失敗する")
    ap.add_argument("--ray", nargs="?", const="", metavar="Ray.txt", help="既定値の代わりに保存した設定 (Ray.txt) を当てる (パス省略で $RAY_MC_DIR/shaderpacks/Ray.txt)")
    ap.add_argument("--shaders", type=Path, help="検査するシェーダーのフォルダ (既定: このリポジトリの shaders/)")
    ap.add_argument("--env", help=f"ローダー (tools/capabilities.py の ENVS の名前。既定 {vs.ENVS[0].name})")
    comparison = ap.add_mutually_exclusive_group()
    comparison.add_argument("--change", metavar="KEY=VALUE", help="この設定を変えたとき前処理後の本文が変わるプログラムを列挙。--time でその分だけ計測")
    comparison.add_argument("--compare-shaders", type=Path, metavar="BEFORE", help="変更前の shaders フォルダ。--time で変わったプログラムだけ計測")
    changes.add_argument(comparison)
    args = ap.parse_args()
    if args.cliff_only and (not args.iris_print or args.time):
        ap.error("--cliff-only は --iris-print と使う (--time とは併用不可)")
    env = vs.env_named(args.env)
    level = "warning" if args.warnings else "error"
    if args.shaders:
        vs.set_shaders_dir(args.shaders)
    impact = changes.requested(vs.SHADERS, args.changed)

    options = vs.parse_settings()
    required, optional = vs.parse_features()
    features = required + optional
    sections = [s for s in args.section.split(",") if s]
    worlds_opt = [w for w in args.world.split(",") if w]
    for w in worlds_opt:
        if w not in vs.WORLDS:
            sys.exit(f"--world {w}: {', '.join(vs.WORLDS)} のどれか")
    configs = select_configs(args, worlds_opt)
    affected = None
    if args.change is not None or args.compare_shaders:
        glslang = vs.find_glslang()
        current = vs.SHADERS
        before = args.compare_shaders or current
        vs.set_shaders_dir(before)
        base_configs = select_configs(args, worlds_opt)
        vs.set_shaders_dir(current)
        if args.change is not None:
            name, sep, value = args.change.partition("=")
            opt = options.get(name)
            if not sep or opt is None or value not in (("true", "false") if opt.kind == "bool" else opt.values):
                ap.error(f"--change: 設定と候補値を KEY=VALUE で指定してください: {args.change}")
            configs = [(cfg, {**ov, name: value}, worlds) for cfg, ov, worlds in configs]
        before_texts = program_texts(before, base_configs, env, glslang, args.filter, sections, args.all_programs, args.jobs)
        after_texts = program_texts(current, configs, env, glslang, args.filter, sections, args.all_programs, args.jobs)
        affected = report_impact(before_texts, after_texts, env)
        if not (args.time or args.asm or args.iris_print):
            return 0

    try:
        glslang: str | None = vs.find_glslang()
    except SystemExit:
        glslang = None
        print("[warn] glslangValidator が無いので宣言数のチェックを省略する")

    win = open_context(args.gpu)
    limits = query_limits()
    # 時間を測る時は Iris と同じく逐次にする
    measuring = args.time or args.asm or args.iris_print
    printer = iris_print.IrisPrinter() if args.iris_print else None
    if printer and glslang is None:
        sys.exit("--iris-print には glslang が要る")
    parallel = False if measuring else enable_parallel_compile(args.jobs)
    print(f"GL: {gl_string(GL.GL_VENDOR)} / {gl_string(GL.GL_RENDERER)} / {gl_string(GL.GL_VERSION)}")
    print(f"ローダー: {env.name} {env.macros}")
    if args.limits:
        for k, v in limits.items():
            print(f"  {k:52s} {v}")

    if measuring:
        try:
            cache = closing(iris_print.CheckCache()) if printer and not args.time and not args.no_cache else nullcontext()
            jobs = args.jobs or 1
            workers = (cf.ProcessPoolExecutor(max_workers=jobs, mp_context=mp.get_context("spawn"),
                                              initializer=open_context, initargs=(args.gpu,))
                       if printer and not args.time and jobs > 1 else nullcontext())
            with cache as persist, workers as executor:
                return time_programs(configs, options, features, args.filter, sections, args.all_programs,
                                      args.reps if args.time else 0, args.asm or args.iris_print, args.all_stages, env,
                                      printer, glslang, args.margin, affected, persist, executor,
                                      impact=impact, cliff_only=args.cliff_only)
        finally:
            glfw.destroy_window(win)
            glfw.terminate()

    tmpdir = Path(tempfile.mkdtemp(prefix="ray_glcheck_"))
    cache: dict[str, ProgramResult] = {}
    persist = vs.SuccessCache("gl_compile", enabled=not args.no_cache)
    driver_id = f"{gl_string(GL.GL_RENDERER)} {gl_string(GL.GL_VERSION)}"
    glslang_id = vs.tool_version(glslang) if glslang else "-"
    failed = checked = skipped = persisted = 0
    static_problems: list[str] = []
    seen_static: set[str] = set()
    report_rows: list[tuple[str, dict[str, int]]] = []
    # どれかの設定で shaders.properties が確保した binding (設定で確保を外す SSBO は、確保の無い設定では宣言するプログラムも無い)
    allocated_bindings: dict[int, int] = {}

    try:
        for cfg_name, ov, worlds in configs:
            macros = effective_macros(ov, options, env)
            prop_lines = preprocess_properties(vs.PROPERTIES, macros)
            disabled = unread_programs(ov, options, env)
            buffer_sizes = buffer_object_sizes(prop_lines)
            buffer_pixels = buffer_object_pixels(prop_lines)
            for binding, size in buffer_sizes.items():
                allocated_bindings[binding] = max(allocated_bindings.get(binding, 0), size)
            for p in check_properties(prop_lines, limits):
                if p not in seen_static:
                    seen_static.add(p)
                    static_problems.append(f"[{cfg_name}] {p}")

            for world in worlds:
                progs = collect_programs(world, args.filter, sections, impact)
                # glslang -E はプロセス起動が重いので並列に回す。前回成功した入力のプログラムは -E も省く
                stage_jobs: dict[tuple[str, int], StageSource] = {}
                persist_keys: dict[str, str] = {}
                with cf.ThreadPoolExecutor(max_workers=args.jobs) as ex:
                    futures = {}
                    for pname, files in progs.items():
                        prog_key = f"{world}/{pname.removesuffix('.csh')}"
                        if prog_key in disabled and not args.all_programs:
                            continue
                        srcs = []
                        for i, f in enumerate(files):
                            src, lm = vs.build_source(f, ov, options, features, env)
                            ss = StageSource(f, vs.STAGE_OF_EXT[f.suffix], src, lm)
                            stage_jobs[(pname, i)] = ss
                            srcs.append(ss.stage + ss.source)
                        # 結果は本文・プログラム名 (予約ユニットの判定)・SSBO サイズ・ドライバ・警告レベルで決まる
                        pk = vs.SuccessCache.key(driver_id, glslang_id, level, prog_key, json.dumps(buffer_sizes, sort_keys=True), *srcs)
                        persist_keys[pname] = pk
                        if persist.get(pk) is not None:
                            continue
                        for i in range(len(files)):
                            ss = stage_jobs[(pname, i)]
                            futures[ex.submit(glslang_preprocess, glslang, tmpdir, ss, f"{cfg_name}_{world}_{ss.path.name}")] = ss
                    for fut, ss in futures.items():
                        ss.preprocessed = fut.result()

                # 検証が必要なプログラムのコンパイルを先に全部発行する (並列コンパイル拡張があればドライバが並列に進める)
                started: dict[str, tuple[list[StageSource], list[int]]] = {}
                if parallel:
                    for pname, files in progs.items():
                        prog_key = f"{world}/{pname.removesuffix('.csh')}"
                        if (prog_key in disabled and not args.all_programs) or persist.get(persist_keys[pname]) is not None:
                            continue
                        stages = [stage_jobs[(pname, i)] for i in range(len(files))]
                        k = run_key(stages)
                        if k not in cache and k not in started:
                            started[k] = (stages, start_compiles(stages))
                # リンクも先に全部発行する (コンパイル待ちの間も先のリンクが裏で進む)
                linking = {k: start_link(stages, level, shs) for k, (stages, shs) in started.items()}

                for pname, files in progs.items():
                    prog_key = f"{world}/{pname.removesuffix('.csh')}"
                    if prog_key in disabled and not args.all_programs:
                        skipped += 1
                        continue
                    hit = persist.get(persist_keys[pname])
                    if hit is not None:
                        checked += 1
                        persisted += 1
                        cache[persist_keys[pname]] = ProgramResult(True, usage=hit)
                        continue
                    stages = [stage_jobs[(pname, i)] for i in range(len(files))]
                    key = run_key(stages)
                    res = cache.get(key)
                    if res is None:
                        pend = linking.pop(key, None)
                        res = finish_link(pend, level) if pend else compile_and_link(stages, level)
                        res.usage_problems = check_usage(prog_key, stages, res, limits, buffer_sizes, buffer_pixels)
                        cache[key] = res
                    checked += 1
                    label = f"[{env.name}/{cfg_name}] {prog_key} ({'+'.join(s.stage for s in stages)})"
                    if args.report:
                        report_rows.append((label, res.usage))
                    errors = [m for m in res.messages if "error" in m.split(":")[0] or m.startswith("link")]
                    if not res.ok or errors:
                        failed += 1
                        print(f"FAIL {label}")
                        for m in res.messages[:20]:
                            print(f"    {m}")
                    elif res.messages:
                        print(f"WARN {label}")
                        for m in res.messages[:10]:
                            print(f"    {m}")
                    elif not res.usage_problems:
                        persist.put(persist_keys[pname], res.usage)
                    for p in res.usage_problems:
                        sp = f"{label}: {p}"
                        if sp not in seen_static:
                            seen_static.add(sp)
                            static_problems.append(sp)
                for pend in linking.values():
                    finish_link(pend, level)
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)
        glfw.destroy_window(win)
        glfw.terminate()
    persist.save()
    # 全プログラムをリンクした時だけ、大きさなしの配列の検査が抜けていないか見る (キャッシュや絞り込みで省いたプログラムは見ていない)
    if glslang and not args.filter and not sections and (impact is None or impact.broad) and persisted == 0 and checked:
        for binding, (const, inactive_size) in sorted(ssbo_tail_counts().items()):
            if allocated_bindings.get(binding, 0) > inactive_size and binding not in TAIL_CHECKED:
                static_problems.append(f"SSBO binding {binding}: 要素数 {const} を定義したプログラムが無く、確保量と比べられなかった")

    if args.report:
        cols = ["declImages", "activeImages", "activeSamplers", "activeSSBO", "localInvocations", "sharedBytes"]
        print("\n" + f"{'program':64s} " + " ".join(f"{c:>16s}" for c in cols))
        for label, u in report_rows:
            print(f"{label:64s} " + " ".join(f"{str(u.get(c, '-')):>16s}" for c in cols))

    for p in static_problems:
        print(f"[static] {p}")
    max_decl = max((r.usage.get("declImages", 0) for r in cache.values()), default=0)
    max_act = max((r.usage.get("activeImages", 0) for r in cache.values()), default=0)
    max_smp = max((r.usage.get("activeSamplers", 0) for r in cache.values()), default=0)
    print(f"\n最大使用数: image 宣言 {max_decl} / アクティブ image {max_act} (GL_MAX_IMAGE_UNITS {limits.get('GL_MAX_IMAGE_UNITS')}) / "
          f"アクティブ sampler {max_smp} (GL_MAX_TEXTURE_IMAGE_UNITS {limits.get('GL_MAX_TEXTURE_IMAGE_UNITS')})")
    print(f"{checked} programs linked ({len(cache)} unique, {persisted} unchanged, cached), {failed} failed, {skipped} disabled skipped, {len(static_problems)} static problem(s)")
    return 1 if failed or static_problems else 0


if __name__ == "__main__":
    sys.exit(main())
