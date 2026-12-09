"""
夜空の重ね表示 (STAR_OVERLAY_*) の表を生成する
- shaders/textures/star_overlay.dat: Iris の customTexture で読む RGBA32F の生データ (幅 WIDTH、texelFetch で引く)
- shaders/lib/sky/star_overlay_data.glsl: 表の並びの定数

天球を立方体の面のセル (FACE_CELLS x FACE_CELLS x 6 面) に分け、線と印をそれが掛かるセルすべてに入れる。
シェーダーは画素の向きのセルだけを読む (全部の線と印を画素ごとに順に調べると、GTX 1070 の 1280x960 の全面の空で 1 ms を超えた)
- 先頭の 6 * FACE_CELLS^2 texel: セルごとの (最初の線の texel, 線の数, 最初の印の texel, 印の数)
- 線 (2 texel): 両端の星の向き。tools/star_overlay_lines.csv の端の星 (HIP の番号と今の星の表の名前) を、
  星の表 (tools/star_catalog.csv) の名前で引いて向きにする
- 印 (1 texel): (向き, 0 = 明るい星 (V 等級 BRIGHT_MAX_VMAG 以下) / 正 = 深天体の長径の半分 (rad))
向きはすべて J2000 の赤道座標の単位ベクトル

使い方: uv run tools/gen_star_overlay.py
"""

from __future__ import annotations

import csv
import math

import numpy as np

from lib.paths import ROOT, SHADERS

LINES = ROOT / "tools" / "star_overlay_lines.csv"
CATALOG = ROOT / "tools" / "star_catalog.csv"
OUT_DAT = SHADERS / "textures" / "star_overlay.dat"
OUT_GLSL = SHADERS / "lib" / "sky" / "star_overlay_data.glsl"
# shaders.properties の customTexture.starOverlayTex の大きさと揃える
WIDTH = 64
HEIGHT = 24
FACE_CELLS = 8
# 線と印の外にセルを広げる角度 (度)。印の大きさと線の幅を、広い画角 (縦 110 度・720 画素で 1 画素約 0.2 度) でも含む
MARGIN = 2.5
SAMPLE_STEP = 0.5
RING_SAMPLES = 48
BRIGHT_MAX_VMAG = 1.5
# 深天体の番号 (メシエ番号など、天体の表を替えても引ける同定)、中心 (J2000、度) と長径 (分角)。M42 は θ1 Ori C (SAO 132314) の位置
# M31・LMC・SMC は RC3 (de Vaucouleurs et al. 1991) の位置と D25、M13 は Harris (1996、2010 版) の位置と半光度半径の 2 倍、
# M57 は Acker et al. (1992) の位置と径、M27 は Acker の位置、M45・M42・M27・M1 の径と M45・M1 の位置は Sky Catalogue 2000.0 Vol. 2
DEEP_SKY = (
    ("M42", 83.8186189, -5.3896614, 66.0),
    ("M45", 56.7498173, 24.1166302, 110.0),
    ("M31", 10.6850000, 41.2688889, 190.5),
    ("LMC", 80.8945833, -69.7561111, 645.7),
    ("SMC", 13.1587500, -72.8002778, 316.2),
    ("M13", 250.4218333, 36.4598611, 3.38),
    ("M57", 283.3989282, 33.0278665, 1.27),
    ("M27", 299.9006276, 22.7168097, 8.0),
    ("M1", 83.6248155, 22.0166593, 6.0),
)


def unit_vector(ra_deg: float, dec_deg: float) -> np.ndarray:
    ra, dec = math.radians(ra_deg), math.radians(dec_deg)
    return np.array([math.cos(dec) * math.cos(ra), math.cos(dec) * math.sin(ra), math.sin(dec)])


def cell_of(q: np.ndarray) -> int:
    """シェーダーの starOverlayCell と同じ式"""
    a = np.abs(q)
    if a[0] >= a[1] and a[0] >= a[2]:
        face, uv = (0 if q[0] > 0 else 1), q[[1, 2]] / a[0]
    elif a[1] >= a[2]:
        face, uv = (2 if q[1] > 0 else 3), q[[0, 2]] / a[1]
    else:
        face, uv = (4 if q[2] > 0 else 5), q[[0, 1]] / a[2]
    c = np.clip(((uv * 0.5 + 0.5) * FACE_CELLS).astype(int), 0, FACE_CELLS - 1)
    return (face * FACE_CELLS + int(c[1])) * FACE_CELLS + int(c[0])


def cells_near(v: np.ndarray, radius_deg: float) -> set[int]:
    """v から radius_deg 以内のセル (同心の輪の点で調べる)"""
    helper = np.array([0.0, 0.0, 1.0]) if abs(v[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    e1 = np.cross(v, helper)
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(v, e1)
    cells = {cell_of(v)}
    rings = max(1, math.ceil(radius_deg / SAMPLE_STEP))
    for k in range(1, rings + 1):
        r = math.radians(radius_deg * k / rings)
        for j in range(RING_SAMPLES):
            a = 2.0 * math.pi * j / RING_SAMPLES
            cells.add(cell_of(v * math.cos(r) + (e1 * math.cos(a) + e2 * math.sin(a)) * math.sin(r)))
    return cells


def arc_cells(a: np.ndarray, b: np.ndarray) -> set[int]:
    angle = math.degrees(math.acos(min(1.0, float(a @ b))))
    steps = max(1, math.ceil(angle / SAMPLE_STEP))
    cells: set[int] = set()
    for k in range(steps + 1):
        # 大円の弧の上の点 (球面線形補間)
        t = k / steps
        w = math.radians(angle)
        p = (math.sin((1 - t) * w) * a + math.sin(t * w) * b) / math.sin(w)
        cells |= cells_near(p, MARGIN)
    return cells


def read_csv(path) -> list[dict[str, str]]:
    with path.open(encoding="utf-8", newline="") as f:
        return list(csv.DictReader(r for r in f if not r.startswith("#")))


def main() -> None:
    stars: dict[str, dict] = {}
    for row in read_csv(CATALOG):
        if row["name"] in stars:
            raise SystemExit(f"{CATALOG.name}: 名前 {row['name']} が 2 つある")
        stars[row["name"]] = {"v": unit_vector(float(row["ra_deg"]), float(row["dec_deg"])), "vmag": float(row["vmag"])}

    n_cells = 6 * FACE_CELLS * FACE_CELLS
    segments: list[list[tuple]] = [[] for _ in range(n_cells)]
    points: list[list[tuple]] = [[] for _ in range(n_cells)]
    rows = read_csv(LINES)
    # HIP と名前は 1 対 1 (星の表を替える時に HIP で引き直すため)
    hip_of: dict[str, str] = {}
    for row in rows:
        for name, hip in ((row["from"], row["from_hip"]), (row["to"], row["to_hip"])):
            if name not in stars:
                raise SystemExit(f"{LINES.name}: {name} が星の表に無い")
            if hip_of.setdefault(name, hip) != hip:
                raise SystemExit(f"{LINES.name}: {name} の HIP が {hip_of[name]} と {hip} で食い違う")
    if len(set(hip_of.values())) != len(hip_of):
        raise SystemExit(f"{LINES.name}: 同じ HIP の星が 2 つの名前で書かれている")
    for row in rows:
        a, b = stars[row["from"]]["v"], stars[row["to"]]["v"]
        for c in arc_cells(a, b):
            segments[c] += [(*a, 0.0), (*b, 0.0)]
    bright = [s["v"] for s in stars.values() if s["vmag"] <= BRIGHT_MAX_VMAG]
    for v in bright:
        for c in cells_near(v, MARGIN):
            points[c].append((*v, 0.0))
    for _, ra, dec, major in DEEP_SKY:
        v, half = unit_vector(ra, dec), math.radians(major / 120.0)
        # 枠は長径の正方形なので、対角の半分まで
        for c in cells_near(v, math.degrees(half) * math.sqrt(2.0) + MARGIN):
            points[c].append((*v, half))

    data = np.zeros((WIDTH * HEIGHT, 4), dtype="<f4")
    cursor = n_cells
    for c in range(n_cells):
        records = segments[c] + points[c]
        if cursor + len(records) > len(data):
            raise SystemExit(f"表が {WIDTH}x{HEIGHT} に入らない。HEIGHT と shaders.properties を増やす")
        data[c] = (cursor, len(segments[c]) // 2, cursor + len(segments[c]), len(points[c]))
        if records:
            data[cursor:cursor + len(records)] = records
        cursor += len(records)
    OUT_DAT.write_bytes(data.tobytes())
    OUT_GLSL.write_bytes("\n".join([
        "// 夜空の重ね表示の表 (shaders/textures/star_overlay.dat) の並び。uv run tools/gen_star_overlay.py が生成する (手で編集しない)",
        "#ifndef SKY_STAR_OVERLAY_DATA_GLSL",
        "#define SKY_STAR_OVERLAY_DATA_GLSL",
        "",
        f"const int STAR_OVERLAY_TEX_WIDTH = {WIDTH};",
        f"const int STAR_OVERLAY_FACE_CELLS = {FACE_CELLS};",
        "",
        "#endif",
        "",
    ]).encode("utf-8"))
    per_cell = [len(s) // 2 + len(p) for s, p in zip(segments, points)]
    print(f"線 {len(rows)}、明るい星 {len(bright)}、深天体 {len(DEEP_SKY)}、texel {cursor} / {WIDTH * HEIGHT}、"
          f"セルの最大 {max(per_cell)} (線 {max(len(s) // 2 for s in segments)}, 印 {max(len(p) for p in points)})")


if __name__ == "__main__":
    main()
