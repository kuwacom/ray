"""
実在の星の表 (shaders/textures/star_catalog.dat, Iris の customTexture で読む RGBA32F の生データ) を生成する
並びの定数はシェーダー (shaders/lib/sky/celestial.glsl の STAR_CATALOG_*) と揃っているかを確かめる

元の表は tools/star_catalog.csv (Ray が選び直した明るい星の事実の表。出典は CREDITS.md)
- 位置は ICRS/J2000 の軸の赤経・赤緯 (度)、明るさは Johnson V 等級、色は B-V
- 色は B-V から有効温度 (Ballesteros 2012) を求め、黒体の放射を CIE 1931 の等色関数 (Wyman ら 2013 の解析近似) で
  XYZ にして、線形 sRGB (D65 白) に直し、輝度 Y = 1 に正規化する (明るさは V 等級だけが決める)
- 3.5 等から 6.5 等の背景は同じ等級と色の表現で生成する。座標は銀河面に多く分布する乱数

生データの並び (texel は RGBA の float32、x が最速で幅 WIDTH)
- 先頭の 6 * FACE_CELLS^2 texel: 立方体の面のセルごとの (最初のレコードの texel, 星の数, 0, 0)
- 続いてレコード (2 texel): (赤道座標の単位ベクトル xyz, V 等級 0 に対する照度の比), (線形 RGB の色, 星ごとの乱数の種)
  星は MARGIN 度の範囲が掛かるセルすべてに入れる (シェーダーは画素の向きのセルだけを読む)

使い方: uv run tools/gen_star_catalog.py
"""

from __future__ import annotations

import csv
import math
import re

import numpy as np

from lib.paths import ROOT

SRC = ROOT / "tools" / "star_catalog.csv"
OUT_DAT = ROOT / "shaders" / "textures" / "star_catalog.dat"
SHADER = ROOT / "shaders" / "lib" / "sky" / "celestial.glsl"
# shaders.properties の customTexture.starCatalogTex の大きさと揃える
WIDTH = 256
HEIGHT = 256
FACE_CELLS = 32
# 星を入れるセルの範囲 (度)。明るい星の裾 (対角で約 4.24 画素) も FOV 110 の 720p で欠けないようにする
MARGIN = 1.0
BRIGHT_MARGIN = 1.55
BRIGHT_MARGIN_MIN_FLUX = 0.04
MARGIN_SAMPLES = 48
MILKY_WAY_POLE = np.array([-0.86767, -0.19806, 0.45598])
FAINT_STARS_FIRST_MAG = 3.5
FAINT_STARS_COUNT_RATIO = 3.2
FAINT_STARS_FIRST_COUNT = 570
FAINT_STARS_CATALOG_CLEARANCE = math.cos(math.radians(0.25))
# 肉眼で見える星の色の大まかな割合。青白い星と K 型の巨星の両方が多い
FAINT_STARS_COLOR_BANDS = ((-0.3, 0.0), (0.0, 0.4), (0.4, 0.8), (0.8, 1.4), (1.4, 1.85))
FAINT_STARS_COLOR_WEIGHTS = (0.20, 0.25, 0.13, 0.30, 0.12)


def unit_vector(ra_deg: float, dec_deg: float) -> np.ndarray:
    ra, dec = math.radians(ra_deg), math.radians(dec_deg)
    return np.array([math.cos(dec) * math.cos(ra), math.cos(dec) * math.sin(ra), math.sin(dec)])


def cell_of(q: np.ndarray) -> int:
    """シェーダーの starCatalogCell と同じ式"""
    a = np.abs(q)
    if a[0] >= a[1] and a[0] >= a[2]:
        face, uv = (0 if q[0] > 0 else 1), q[[1, 2]] / a[0]
    elif a[1] >= a[2]:
        face, uv = (2 if q[1] > 0 else 3), q[[0, 2]] / a[1]
    else:
        face, uv = (4 if q[2] > 0 else 5), q[[0, 1]] / a[2]
    c = np.clip(((uv * 0.5 + 0.5) * FACE_CELLS).astype(int), 0, FACE_CELLS - 1)
    return (face * FACE_CELLS + int(c[1])) * FACE_CELLS + int(c[0])


def cells_near(v: np.ndarray, margin: float) -> set[int]:
    """v から指定の角度以内のセル (中心と円周の点で調べる)"""
    helper = np.array([0.0, 0.0, 1.0]) if abs(v[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    e1 = np.cross(v, helper)
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(v, e1)
    cells = {cell_of(v)}
    r = math.radians(margin)
    for k in range(MARGIN_SAMPLES):
        a = 2.0 * math.pi * k / MARGIN_SAMPLES
        p = v * math.cos(r) + (e1 * math.cos(a) + e2 * math.sin(a)) * math.sin(r)
        cells.add(cell_of(p))
    return cells


def bv_to_temperature(bv: float) -> float:
    """Ballesteros (2012) の B-V から有効温度。O・B 型では低めに出る (night-sky-realistic.md の注記)"""
    return 4600.0 * (1.0 / (0.92 * bv + 1.7) + 1.0 / (0.92 * bv + 0.62))


def cie_xyz_bar(lam_nm: np.ndarray) -> np.ndarray:
    """CIE 1931 2 度の等色関数の多峰ガウス近似 (Wyman, Sloan, Shirley 2013, JCGT 2(2))"""

    def g(x, mu, s1, s2):
        s = np.where(x < mu, s1, s2)
        return np.exp(-0.5 * ((x - mu) / s) ** 2)

    x = 1.056 * g(lam_nm, 599.8, 37.9, 31.0) + 0.362 * g(lam_nm, 442.0, 16.0, 26.7) - 0.065 * g(lam_nm, 501.1, 20.4, 26.2)
    y = 0.821 * g(lam_nm, 568.8, 46.9, 40.5) + 0.286 * g(lam_nm, 530.9, 16.3, 31.1)
    z = 1.217 * g(lam_nm, 437.0, 11.8, 36.0) + 0.681 * g(lam_nm, 459.0, 26.0, 13.8)
    return np.stack([x, y, z], axis=-1)


XYZ_TO_SRGB = np.array([
    [3.2404542, -1.5371385, -0.4985314],
    [-0.9692660, 1.8760108, 0.0415560],
    [0.0556434, -0.2040259, 1.0572252],
])
LAMBDA = np.arange(380.0, 781.0, 1.0)
CMF = cie_xyz_bar(LAMBDA)


def star_color(bv: float | None) -> np.ndarray:
    """B-V から線形 sRGB (輝度 1)。B-V の無い星は無彩色"""
    if bv is None:
        return np.ones(3)
    t = bv_to_temperature(bv)
    lam = LAMBDA * 1e-9
    planck = 1.0 / (lam ** 5 * (np.exp(1.4388e-2 / (lam * t)) - 1.0))
    xyz = (CMF * planck[:, None]).sum(axis=0)
    rgb = np.maximum(XYZ_TO_SRGB @ (xyz / xyz[1]), 0.0)
    return rgb / (0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2])


def seed_of(key: str) -> float:
    h = 2166136261
    for ch in key.encode():
        h = ((h ^ ch) * 16777619) & 0xFFFFFFFF
    return (h >> 8) / float(1 << 24)


def load() -> list[dict]:
    stars = []
    with SRC.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(r for r in f if not r.startswith("#")):
            bv = row["bv"].strip()
            stars.append({
                "key": row["wikidata"],
                "v": unit_vector(float(row["ra_deg"]), float(row["dec_deg"])),
                "flux": 10.0 ** (-0.4 * float(row["vmag"])),
                "color": star_color(float(bv) if bv else None),
            })
    return stars


def generate_background(catalog: list[dict]) -> list[dict]:
    """等級帯ごとの星数から実在分を引き、銀河面に多い背景星を補う"""
    rng = np.random.default_rng(0x736B79)
    catalog_positions = np.stack([star["v"] for star in catalog])
    stars = []
    for band in range(3):
        first_mag = FAINT_STARS_FIRST_MAG + band
        bright_flux = 10.0 ** (-0.4 * first_mag)
        faint_flux = 10.0 ** (-0.4 * (first_mag + 1.0))
        real = sum(faint_flux < star["flux"] <= bright_flux for star in catalog)
        count = round(FAINT_STARS_FIRST_COUNT * FAINT_STARS_COUNT_RATIO ** band) - real
        for _ in range(count):
            while True:
                z = rng.uniform(-1.0, 1.0)
                longitude = rng.uniform(0.0, math.tau)
                radius = math.sqrt(1.0 - z * z)
                v = np.array([radius * math.cos(longitude), radius * math.sin(longitude), z])
                plane = float(MILKY_WAY_POLE @ v)
                # 一定の全天密度を残し、既存の星と同じ幅で銀河面の密度を上げる
                density = 1.0 + 1.5 * math.exp(-25.0 * plane * plane)
                if rng.uniform(0.0, 2.5) < density and np.max(catalog_positions @ v) < FAINT_STARS_CATALOG_CLEARANCE:
                    break
            mag = first_mag + math.log1p(rng.random() * (FAINT_STARS_COUNT_RATIO - 1.0)) / math.log(FAINT_STARS_COUNT_RATIO)
            color_band = rng.choice(len(FAINT_STARS_COLOR_BANDS), p=FAINT_STARS_COLOR_WEIGHTS)
            bv = rng.uniform(*FAINT_STARS_COLOR_BANDS[color_band])
            stars.append({"key": f"background-{len(stars)}", "v": v, "flux": 10.0 ** (-0.4 * mag), "color": star_color(bv)})
    return stars


def build(stars: list[dict]) -> np.ndarray:
    n_cells = 6 * FACE_CELLS * FACE_CELLS
    members: list[list[int]] = [[] for _ in range(n_cells)]
    for i, s in enumerate(stars):
        margin = BRIGHT_MARGIN if s["flux"] > BRIGHT_MARGIN_MIN_FLUX else MARGIN
        for c in cells_near(s["v"], margin):
            members[c].append(i)
    data = np.zeros((WIDTH * HEIGHT, 4), dtype=np.float32)
    cursor = n_cells
    for c, idx in enumerate(members):
        idx.sort(key=lambda i: -stars[i]["flux"])
        data[c] = (cursor, len(idx), 0.0, 0.0)
        for i in idx:
            s = stars[i]
            if cursor + 2 > len(data):
                raise SystemExit(f"表が {WIDTH}x{HEIGHT} に入らない。HEIGHT と shaders.properties を増やす")
            data[cursor] = (*s["v"], s["flux"])
            data[cursor + 1] = (*s["color"], seed_of(s["key"]))
            cursor += 2
    print(f"星 {len(stars)}、レコード {(cursor - n_cells) // 2}、texel {cursor} / {WIDTH * HEIGHT}、"
          f"セルの最大 {max(len(m) for m in members)}")
    return data


def main() -> None:
    glsl = SHADER.read_text(encoding="utf-8")
    for name, value in (("STAR_CATALOG_WIDTH", WIDTH), ("STAR_CATALOG_FACE_CELLS", FACE_CELLS),
                        ("STAR_DEVELOPED_HALO_MIN_FLUX", BRIGHT_MARGIN_MIN_FLUX)):
        m = re.search(rf"const (?:int|float) {name} = ([\d.]+);", glsl)
        if not m or float(m.group(1)) != value:
            raise SystemExit(f"{SHADER.name} の {name} が {value} でない")
    catalog = load()
    background = generate_background(catalog)
    print(f"実在 {len(catalog)} 星、背景 {len(background)} 星")
    OUT_DAT.write_bytes(build(catalog + background).astype("<f4").tobytes())


if __name__ == "__main__":
    main()
