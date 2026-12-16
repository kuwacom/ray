"""
実在の星の表 (shaders/textures/star_catalog.dat, Iris の customTexture で読む RGBA32F の生データ) を生成する
並びの定数はシェーダー (shaders/lib/sky/celestial.glsl の STAR_CATALOG_*) と揃っているかを確かめる

元の表は tools/star_catalog.csv (Ray が選び直した明るい星の事実の表。出典は CREDITS.md)
- 位置は ICRS/J2000 の軸の赤経・赤緯 (度)、明るさは Johnson V 等級、色は B-V
- 色は B-V から有効温度 (Ballesteros 2012) を求め、黒体の放射を CIE 1931 の等色関数 (Wyman ら 2013 の解析近似) で
  XYZ にして、線形 sRGB (D65 白) に直し、輝度 Y = 1 に正規化する (明るさは V 等級だけが決める)
- 3.5 等から 6.5 等の背景星は、統計で置く暗い星 (シェーダーの STAR_FAINT) と同じ格子・ハッシュ・Allen の星数の密度で置き、同じ等級と色の表現で表に入れる (実在の星ではない)
- 代表の深天体は tools/deep_sky.csv の事実 (中心・積分の V・径・位置角) と、下の DEEP_SKY_MODEL (Ray の見え方の模型) から作る

生データの並び (texel は RGBA の float32、x が最速で幅 WIDTH)
- 先頭の 6 * FACE_CELLS^2 texel: 立方体の面のセルごとの (最初のレコードの texel, 星の数, 範囲が掛かる深天体のビット, 0)
- 続いてレコード (2 texel): (赤道座標の単位ベクトル xyz, V 等級 0 に対する照度の比), (線形 RGB の色, 星ごとの乱数の種)
  星は MARGIN 度の範囲が掛かるセルすべてに入れる (シェーダーは画素の向きのセルだけを読む)
- DEEP_SKY_FIRST_TEXEL から深天体: (天体の数, 0, 0, 0)、天体ごとに 2 texel
  (中心の単位ベクトル xyz, 光の届く範囲の角度 rad), (最初の成分の texel, 成分の数, 模様の周波数 1/rad, 0)、
  続いて成分ごとに 3 texel (中心からのずれ 東・北 rad, 長軸の位置角 rad, 長軸の向きの尺度 h rad), (短軸 / 長軸, 1 / Sérsic の指数, 輪の半径 h 単位, 模様の振幅),
  (立体角あたりの最大の照度 RGB。負は塵の光学的厚さ, 0)
- FAINT_FIRST_TEXEL から統計で置く暗い星の帯ごとに 1 texel (log10 の数の切片 a, 銀緯の係数 c, 1 等あたりの星の数の比の log2, 格子の面あたりの分割数)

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
# 背景星は 1.5 等ごとの 2 帯 (3.5〜5.0、5.0〜6.5)。統計の星の帯と同じ幅で、ハッシュの種を分ける
BACKGROUND_BANDS = 2
BACKGROUND_SEED = 0x6B47
FAINT_STARS_CATALOG_CLEARANCE = math.cos(math.radians(0.25))
# 肉眼で見える星の色の大まかな割合。青白い星と K 型の巨星の両方が多い
FAINT_STARS_COLOR_BANDS = ((-0.3, 0.0), (0.0, 0.4), (0.4, 0.8), (0.8, 1.4), (1.4, 1.85))
FAINT_STARS_COLOR_WEIGHTS = (0.20, 0.25, 0.13, 0.30, 0.12)
DEEP_SKY_SRC = ROOT / "tools" / "deep_sky.csv"
# 星のレコードの後ろの空き。シェーダーの DEEP_SKY_FIRST_TEXEL と揃える
DEEP_SKY_FIRST_TEXEL = 252 * WIDTH
# 成分の光がこの値 (中心の比) まで落ちる所までを天体の範囲にする (exp(-9) ≈ 1.2e-4)
DEEP_SKY_PROFILE_CUTOFF = 9.0
# セルの印に足す角度の余裕 (rad)。シェーダーの float の丸めでセルの縁の画素が漏れないように
DEEP_SKY_CELL_SLACK = 1e-4
ARCMIN = math.radians(1.0 / 60.0)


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
                "key": row["wikidata"] or row["name"],
                "v": unit_vector(float(row["ra_deg"]), float(row["dec_deg"])),
                "flux": 10.0 ** (-0.4 * float(row["vmag"])),
                "color": star_color(float(bv) if bv else None),
            })
    return stars


def pcg_hash(v: np.ndarray) -> np.ndarray:
    """シェーダーの pcgHash (lib/common/noise.glsl) と同じ 32 bit のハッシュ"""
    v = v.astype(np.uint64) & 0xFFFFFFFF
    state = (v * 747796405 + 2891336453) & 0xFFFFFFFF
    word = (((state >> ((state >> 28) + 4)) ^ state) * 277803737) & 0xFFFFFFFF
    return (word >> 22) ^ word


# 立方体の面の (法線, u 軸, v 軸)。シェーダーの starFaintRadiance と同じ並び
CUBE_FACES = tuple((np.array(n, float), np.array(u, float), np.array(v, float)) for n, u, v in (
    ((1, 0, 0), (0, 1, 0), (0, 0, 1)), ((-1, 0, 0), (0, 1, 0), (0, 0, 1)),
    ((0, 1, 0), (1, 0, 0), (0, 0, 1)), ((0, -1, 0), (1, 0, 0), (0, 0, 1)),
    ((0, 0, 1), (1, 0, 0), (0, 1, 0)), ((0, 0, -1), (1, 0, 0), (0, 1, 0)),
))


def generate_background(catalog: list[dict]) -> list[dict]:
    """肉眼の帯 (3.5〜6.5 等) の背景星。統計の星 (シェーダーの STAR_FAINT) と同じ等角の立方体の格子・ハッシュ・Allen の密度の式で置き、
    表に入れて実在の星と同じ描き方 (回折像・またたき) にする。実在の星の近く (FAINT_STARS_CATALOG_CLEARANCE) には置かない"""
    catalog_positions = np.stack([star["v"] for star in catalog])
    bands, _ = star_bands(FAINT_STARS_FIRST_MAG, BACKGROUND_BANDS)
    cumulative = np.cumsum(FAINT_STARS_COLOR_WEIGHTS)
    stars = []
    for band, (a, c, slope, resolution) in enumerate(bands):
        lo = FAINT_STARS_FIRST_MAG + FAINT_BAND_WIDTH * band
        cells = int(resolution)
        cell_angle = 0.5 * math.pi / resolution
        cy, cx, slot = np.meshgrid(np.arange(cells), np.arange(cells), np.arange(FAINT_SLOTS), indexing="ij")
        for face, (axis_n, axis_u, axis_v) in enumerate(CUBE_FACES):
            key = ((((face + 6 * band) * cells + cy) * cells + cx) << 2) + slot + BACKGROUND_SEED
            h = pcg_hash(key)
            chance = h.astype(np.float64) / 4294967295.0 + slot
            h = pcg_hash(h)
            jitter = np.stack([(h >> 16), (h & 0xFFFF)], axis=-1).astype(np.float64) / 65536.0
            position = np.stack([cx, cy], axis=-1) + jitter
            uv = np.tan(position * (0.5 * math.pi / resolution) - 0.25 * math.pi)
            direction = axis_n + uv[..., 0:1] * axis_u + uv[..., 1:2] * axis_v
            direction /= np.linalg.norm(direction, axis=-1, keepdims=True)
            uv2 = 1.0 + uv * uv
            radius2 = uv2[..., 0] + uv2[..., 1] - 1.0
            latitude = 1.0 - np.abs(direction @ MILKY_WAY_POLE) ** FAINT_LATITUDE_POWER
            occupancy = 10.0 ** (a + c * latitude) * DEG2_PER_SR * cell_angle ** 2 * uv2[..., 0] * uv2[..., 1] / (radius2 * np.sqrt(radius2))
            keep = (chance < occupancy) & (np.max(direction @ catalog_positions.T, axis=-1) < FAINT_STARS_CATALOG_CLEARANCE)
            h = pcg_hash(h)
            mag = lo + np.log2(1.0 + (h >> 16).astype(np.float64) / 65536.0 * (2.0 ** (slope * FAINT_BAND_WIDTH) - 1.0)) / slope
            pick = (h & 0xFFFF).astype(np.float64) / 65536.0
            for index in zip(*np.nonzero(keep)):
                color_band = int(np.searchsorted(cumulative, pick[index] * cumulative[-1], side="right"))
                within = (pick[index] * cumulative[-1] - (cumulative[color_band - 1] if color_band else 0.0)) / FAINT_STARS_COLOR_WEIGHTS[color_band]
                low, high = FAINT_STARS_COLOR_BANDS[color_band]
                stars.append({"key": "background-{}-{}-{}-{}-{}".format(band, face, *index), "v": direction[index],
                              "flux": 10.0 ** (-0.4 * mag[index]), "color": star_color(low + (high - low) * within)})
    return stars


"""
深天体の見え方の模型 (Ray の近似。観測の写真と見比べて置いた形で、細部の位置は測定値ではない)
成分は楕円の一般化した Sérsic の輪郭 exp(-|r - ring| ^ (1 / n)) (r は長軸を h で割った楕円の半径)。n 0.5 はガウス、1 は指数
- at: 位置の基準にする星 (星の表の wikidata)。無ければ天体の中心。offset: そこからのずれ (東, 北) 分角
- pa: 長軸の位置角 (北から東へ、度。無ければ表の値か 0)、h: 尺度 (分角)、ratio: 短軸 / 長軸 (無ければ表の径の比)
- share: 天体の積分の V の光のうちの割合 (天体ごとに和が 1)。tau: 塵の V の光学的厚さの最大 (同じ天体の光だけを減らす)
- color: 線形 sRGB (輝度は 1 に直す) か B-V、noise: 天体の模様で明るさを揺らす振幅 (1 を超えると途切れる。光の成分は 1 まで)
天体の noise_scale は模様の最も粗い波長 (分角)。members は天体に属する星の表の星 (背景の星の生成から外す)、
subtract は積分の V に含まれるとみなして面の光から引く星 (星と面の二重計上を避ける)。nebula_vmag は表の V を使わない時の面の光の V
"""
EMISSION_RED = (1.0, 0.22, 0.32)     # Hα と [N II] に Hβ が少し
EMISSION_PINK = (1.0, 0.55, 0.60)
OIII_TEAL = (0.30, 1.0, 0.85)        # [O III] 500.7 nm と Hβ
CORE_WHITE = (0.80, 1.0, 0.92)       # 明るい中心は輝線が混ざって白に近い緑
REFLECTION_BLUE = (0.45, 0.65, 1.0)  # 青い星の光の散乱
SYNCHROTRON = (0.75, 0.85, 1.0)
DUST_EXTINCTION = (0.80, 1.0, 1.30)  # 塵の減光の RGB の比 (V を 1。青ほど強い)
TRAPEZIUM = ("Q3990373", "Q3990372", "Q1196181", "Q3990375")

DEEP_SKY_MODEL = {
    # 中心は θ1 Ori C。明るい Huygens の領域はトラペジウムの南西、北東から暗い入り江 (Fish's Mouth) が食い込み、
    # 東の翼は東から南へ、西の翼は西から南西へ曲がる。オリオンバーは南東の細い帯
    "M42": {"noise_scale": 3.0, "members": TRAPEZIUM, "subtract": TRAPEZIUM, "components": [
        {"share": 0.18, "offset": (-0.8, -1.0), "h": 1.4, "ratio": 0.75, "pa": 40, "n": 1.0, "color": CORE_WHITE, "noise": 0.3},
        {"share": 0.285, "offset": (-1.5, -2.2), "h": 2.4, "ratio": 0.70, "pa": 30, "n": 1.0, "color": EMISSION_PINK, "noise": 0.5},
        {"share": 0.025, "offset": (1.5, -1.8), "h": 1.4, "ratio": 0.4, "pa": 50, "n": 0.5, "color": EMISSION_PINK, "noise": 0.8},
        {"share": 0.12, "offset": (7.0, -5.0), "h": 5.0, "ratio": 0.35, "pa": 150, "n": 1.0, "color": EMISSION_RED, "noise": 0.6},
        {"share": 0.10, "offset": (-7.0, -2.0), "h": 5.0, "ratio": 0.35, "pa": 20, "n": 1.0, "color": EMISSION_RED, "noise": 0.6},
        {"share": 0.23, "offset": (-1.0, -9.0), "h": 8.0, "ratio": 0.65, "pa": 10, "n": 1.0, "color": EMISSION_RED, "noise": 0.7},
        {"share": 0.06, "offset": (0.0, -6.0), "h": 6.0, "ratio": 0.80, "pa": 0, "n": 0.5, "ring": 2.2, "color": EMISSION_RED, "noise": 0.8},
        {"tau": 1.3, "offset": (1.8, 1.3), "h": 1.3, "ratio": 0.5, "pa": 120, "n": 0.5, "noise": 0.5},
        {"tau": 0.8, "offset": (4.5, 2.8), "h": 3.5, "ratio": 0.35, "pa": 100, "n": 0.5, "noise": 0.6},
    ]},
    # 中心は NU Ori。南東の暗い筋で、星の北西に開いた「コンマ」の形になる
    "M43": {"noise_scale": 1.5, "members": ("Q66531048",), "components": [
        {"share": 0.85, "offset": (-0.3, 0.2), "h": 1.3, "ratio": 0.85, "pa": 0, "n": 1.0, "color": EMISSION_RED, "noise": 0.4},
        {"share": 0.15, "h": 0.4, "ratio": 1.0, "pa": 0, "n": 0.5, "color": EMISSION_PINK},
        {"tau": 1.2, "offset": (1.2, -1.5), "h": 1.0, "ratio": 0.4, "pa": 60, "n": 0.5},
    ]},
    # 星団の星は星の表。反射星雲はメローペの南に扇形に広がり、マイア・エレクトラ・アルキオネの周りと全体の淡い筋。
    # 反射星雲の積分の明るさは測定値が無く、元はメローペの南の最も明るい所が暗い空 (約 21 等 / 平方秒角) 程度になる見た目の値
    # 点像は星表に任せ、肉眼風の現像で星の間をつなぐ青い裾が見えるよう、面光だけを持ち上げる
    "M45": {"noise_scale": 4.0, "nebula_vmag": 4.20, "members": ("Celaeno", "Asterope", "Pleione"), "components": [
        {"share": 0.18, "at": "Q13436", "offset": (-1.5, -3.0), "h": 3.3, "ratio": 0.54, "pa": 200, "n": 1.0, "color": REFLECTION_BLUE, "noise": 0.6},
        {"share": 0.04, "at": "Q13436", "offset": (0.0, -0.5), "h": 0.8, "ratio": 0.7, "pa": 200, "n": 1.0, "color": REFLECTION_BLUE},
        {"share": 0.10, "at": "Q13434", "h": 3.3, "ratio": 0.7, "pa": 45, "n": 1.0, "color": REFLECTION_BLUE, "noise": 0.6},
        {"share": 0.08, "at": "Q13429", "h": 3.3, "ratio": 0.7, "pa": 45, "n": 1.0, "color": REFLECTION_BLUE, "noise": 0.6},
        {"share": 0.12, "at": "Q13425", "h": 4.4, "ratio": 0.75, "pa": 45, "n": 1.0, "color": REFLECTION_BLUE, "noise": 0.6},
        {"share": 0.05, "at": "Q13439", "h": 2.5, "ratio": 0.75, "pa": 45, "n": 1.0, "color": REFLECTION_BLUE, "noise": 0.6},
        {"share": 0.07, "at": "Q13436", "offset": (-2.6, -7.8), "h": 5.8, "ratio": 0.29, "pa": 197, "n": 0.6, "color": REFLECTION_BLUE, "noise": 0.9},
        {"share": 0.04, "at": "Q13436", "offset": (-5.2, -6.0), "h": 5.5, "ratio": 0.19, "pa": 219, "n": 0.6, "color": REFLECTION_BLUE, "noise": 0.8},
        {"share": 0.05, "at": "Q13434", "offset": (3.1, 0.5), "h": 6.0, "ratio": 0.21, "pa": 65, "n": 0.7, "color": REFLECTION_BLUE, "noise": 0.7},
        {"share": 0.27, "h": 14.0, "ratio": 0.82, "pa": 140, "n": 1.0, "color": REFLECTION_BLUE, "noise": 0.6},
    ]},
    # 星のような核、Sérsic n 2 のバルジ、指数の円盤 (RC3 の有効径 41.7 分角に合う尺度)、半径約 45 分角の青い星形成の輪。
    # 塵の輪は中心を南東 (奥) へずらし、手前の北西では弧がバルジの近くを横切る暗い帯に、南東では淡い外側に外れるようにする
    "M31": {"noise_scale": 5.0, "components": [
        {"share": 0.02, "h": 0.05, "ratio": 0.8, "n": 1.0, "color": 1.0},
        {"share": 0.28, "h": 0.33, "ratio": 0.72, "pa": 45, "n": 2.0, "color": 1.0},
        {"share": 0.64, "h": 21.0, "ratio": 0.31, "n": 1.0, "color": 0.85, "noise": 0.4},
        {"share": 0.06, "h": 6.0, "ring": 7.5, "ratio": 0.31, "n": 0.5, "color": 0.55, "noise": 1.0},
        {"tau": 0.9, "offset": (4.1, -2.9), "h": 2.5, "ring": 9.6, "ratio": 0.31, "n": 0.5, "noise": 1.8},
        {"tau": 0.7, "offset": (6.6, -4.6), "h": 3.5, "ring": 11.4, "ratio": 0.31, "n": 0.5, "noise": 1.8},
    ]},
    # 有効半径は RC3 の有効径の半分 (M32 0.6 分角、M110 2.8 分角) を Sérsic の尺度に直した値
    "M32": {"noise_scale": 1.0, "components": [{"share": 1.0, "h": 0.0445, "n": 2.0, "color": 0.95}]},
    "M110": {"noise_scale": 3.0, "components": [{"share": 1.0, "h": 1.67, "n": 1.0, "color": 0.85, "noise": 0.15}]},
    # 円盤と、北西から南東へ伸びる棒、北東のタランチュラ星雲 (NGC 2070、中心から東へ 79.8 分角、北へ 39.3 分角)
    "LMC": {"noise_scale": 30.0, "components": [
        {"share": 0.72, "h": 100.0, "ratio": 0.85, "n": 1.0, "color": 0.55, "noise": 0.6},
        {"share": 0.25, "h": 65.0, "ratio": 0.38, "pa": 115, "n": 0.5, "color": 0.60, "noise": 0.5},
        {"share": 0.03, "offset": (79.8, 39.3), "h": 3.0, "ratio": 0.9, "n": 1.0, "color": EMISSION_PINK, "noise": 0.5},
    ]},
    "SMC": {"noise_scale": 20.0, "components": [
        {"share": 0.75, "h": 40.0, "n": 1.0, "color": 0.45, "noise": 0.5},
        {"share": 0.25, "offset": (-5.0, -10.0), "h": 25.0, "ratio": 0.4, "n": 0.5, "color": 0.50, "noise": 0.4},
    ]},
    # Harris の核半径 0.62 分角と半光度半径 1.69 分角に合う Sérsic (n 1.06、尺度 0.914 分角)。中心の面輝度は表の 16.59 等 / 平方秒角とほぼ一致する。
    # 細かい模様は未分解の星の粒
    "M13": {"noise_scale": 0.25, "components": [{"share": 1.0, "h": 0.914, "n": 1.06, "pa": 0, "color": 0.68, "noise": 0.5}]},
    # 主な輪は内側が [O III] の青緑、外側が赤。中は淡く埋まり、外に淡い殻。長軸の位置角は写真からの近似
    "M57": {"noise_scale": 0.1, "components": [
        {"share": 0.35, "h": 7.0 / 60.0, "ring": 3.7, "ratio": 0.72, "pa": 60, "n": 0.5, "color": OIII_TEAL, "noise": 0.3},
        {"share": 0.40, "h": 7.0 / 60.0, "ring": 4.7, "ratio": 0.74, "pa": 60, "n": 0.5, "color": EMISSION_RED, "noise": 0.3},
        {"share": 0.12, "h": 15.0 / 60.0, "ratio": 0.75, "pa": 60, "n": 0.5, "color": (0.5, 0.8, 1.0)},
        {"share": 0.13, "h": 25.0 / 60.0, "ratio": 0.85, "pa": 60, "n": 1.0, "color": EMISSION_RED, "noise": 0.3},
    ]},
    # 明るい「芯」は二つの葉と細い腰、淡い赤い外側が直角の向きに張り出す。向きは写真からの近似
    "M27": {"noise_scale": 0.5, "components": [
        {"share": 0.22, "offset": (0.4, 0.7), "h": 1.1, "ratio": 0.6, "pa": 120, "n": 0.5, "color": OIII_TEAL, "noise": 0.3},
        {"share": 0.22, "offset": (-0.4, -0.7), "h": 1.1, "ratio": 0.6, "pa": 120, "n": 0.5, "color": OIII_TEAL, "noise": 0.3},
        {"share": 0.12, "h": 0.8, "ratio": 0.7, "pa": 30, "n": 0.5, "color": CORE_WHITE},
        {"share": 0.30, "h": 1.6, "ratio": 0.55, "pa": 120, "n": 0.5, "color": EMISSION_RED, "noise": 0.4},
        {"share": 0.14, "h": 2.2, "ratio": 0.8, "pa": 120, "n": 1.0, "color": EMISSION_RED, "noise": 0.4},
    ]},
    # 青白いシンクロトロンの塊と、強い模様で筋になる赤い外側。向きは写真からの近似
    "M1": {"noise_scale": 0.3, "components": [
        {"share": 0.45, "h": 1.3, "ratio": 0.68, "pa": 125, "n": 0.5, "color": SYNCHROTRON, "noise": 0.3},
        {"share": 0.55, "h": 1.6, "ratio": 0.68, "pa": 125, "n": 0.5, "color": (1.0, 0.45, 0.3), "noise": 1.0},
    ]},
}


"""
統計で置く暗い星 (STAR_FAINT) の帯の表。FAINT_FIRST_TEXEL から帯ごとに 1 texel (a, c, 帯の中の 1 等あたりの星の数の比の log2, 格子の面あたりの分割数)
星の数は Allen, Astrophysical Quantities (3 版 1973) §117 の V の log N(<m) (1 平方度あたりの m 等より明るい星の数、銀緯 |b| ごと、経度の平均) を、
帯ごとに log10 A = a + c (1 - |sin b|^0.8) (A は帯の 1 平方度あたりの数) へ当てはめる
"""
STAR_COUNT_LATITUDES = (0.0, 5.0, 10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 90.0)
STAR_COUNT_LOG_N = {  # 等級: |b| ごとの log10 N(<m)
    # 3 等は表の 0 度 (-2.14) と 90 度 (-2.6) の間を 4 等の形で補った値 (推測)
    3: (-2.14, -2.20, -2.25, -2.33, -2.42, -2.47, -2.52, -2.55, -2.60),
    4: (-1.55, -1.63, -1.68, -1.81, -1.96, -2.05, -2.10, -2.12, -2.20),
    5: (-1.08, -1.16, -1.23, -1.36, -1.49, -1.56, -1.60, -1.63, -1.69),
    6: (-0.60, -0.68, -0.75, -0.88, -1.00, -1.07, -1.12, -1.15, -1.20),
    7: (-0.16, -0.23, -0.30, -0.43, -0.54, -0.61, -0.66, -0.69, -0.74),
    8: (0.29, 0.23, 0.15, 0.02, -0.08, -0.16, -0.21, -0.24, -0.30),
    9: (0.78, 0.69, 0.61, 0.48, 0.38, 0.30, 0.25, 0.20, 0.14),
    10: (1.25, 1.16, 1.08, 0.94, 0.82, 0.74, 0.68, 0.63, 0.55),
    11: (1.73, 1.63, 1.53, 1.38, 1.26, 1.17, 1.10, 1.05, 0.96),
    12: (2.18, 2.07, 1.93, 1.80, 1.67, 1.57, 1.49, 1.42, 1.33),
    13: (2.60, 2.49, 2.37, 2.20, 2.08, 1.94, 1.84, 1.77, 1.69),
    14: (3.02, 2.91, 2.78, 2.60, 2.44, 2.28, 2.18, 2.09, 2.01),
    15: (3.42, 3.30, 3.18, 2.95, 2.78, 2.61, 2.50, 2.40, 2.27),
    16: (3.78, 3.71, 3.54, 3.30, 3.09, 2.91, 2.78, 2.68, 2.54),
    17: (4.13, 4.08, 3.90, 3.60, 3.37, 3.19, 3.05, 2.94, 2.78),
}
STAR_COUNT_LOG_N_MEAN = {3: -2.43, 4: -1.90, 5: -1.41, 6: -0.93, 7: -0.46, 8: 0.00, 9: 0.45, 10: 0.91, 11: 1.34, 12: 1.76, 13: 2.17, 14: 2.56,
                         15: 2.94, 16: 3.29, 17: 3.64}
# シェーダーの STAR_FAINT_* と揃える
FAINT_FIRST_TEXEL = DEEP_SKY_FIRST_TEXEL - 16
FAINT_FIRST_MAG = 6.5
FAINT_BAND_WIDTH = 1.5
FAINT_BANDS = 6
FAINT_LATITUDE_POWER = 0.8
FAINT_SLOTS = 4
# 銀緯 FAINT_REFERENCE_LATITUDE 度の面の中央のセルの星の数の期待値。格子の細かさをここから決める。
# 銀河面で 1 個を超える分はシェーダーがセルに枠を足す (STAR_FAINT_SLOTS)。銀河面で 1 個にすると、銀河面の外でセルが細かすぎて点にできる倍率が上がる
FAINT_OCCUPANCY = 0.9
FAINT_REFERENCE_LATITUDE = 20.0
DEG2_PER_SR = (180.0 / math.pi) ** 2


def faint_star_bands() -> tuple[list[tuple[float, float, float, float]], list[float]]:
    """統計の星 (シェーダーの STAR_FAINT) の帯"""
    return star_bands(FAINT_FIRST_MAG, FAINT_BANDS)


def star_bands(first_mag: float, count: int) -> tuple[list[tuple[float, float, float, float]], list[float]]:
    """first_mag から FAINT_BAND_WIDTH 等ごとの count 帯の (a, c, 1 等あたりの星の数の比の log2, 分割数) と、
    全部の帯の光 (1 平方度あたり、V 0 等の比) の log10 を g = 1 - |sin b|^0.8 の 2 次式にした係数 (1, g, g^2)"""
    mags = sorted(STAR_COUNT_LOG_N)
    table = np.array([STAR_COUNT_LOG_N[m] for m in mags])
    g = 1.0 - np.abs(np.sin(np.radians(STAR_COUNT_LATITUDES))) ** FAINT_LATITUDE_POWER

    def n_below(m: float) -> np.ndarray:
        return 10.0 ** np.array([np.interp(m, mags, table[:, j]) for j in range(len(g))])

    def n_mean(m: float) -> float:
        return 10.0 ** np.interp(m, mags, [STAR_COUNT_LOG_N_MEAN[k] for k in mags])

    bands, light_terms = [], []
    for band in range(count):
        lo = first_mag + FAINT_BAND_WIDTH * band
        mid, hi = lo + 0.5 * FAINT_BAND_WIDTH, lo + FAINT_BAND_WIDTH
        a, c = np.linalg.lstsq(np.stack([np.ones_like(g), g], axis=1), np.log10(n_below(hi) - n_below(lo)), rcond=None)[0]
        # 帯の中は星の数が等級の指数で増えるとし、前半と後半の数の比から 1 等あたりの比を決める (シェーダーはこの分布で等級を引く)
        slope = math.log2((n_mean(hi) - n_mean(mid)) / (n_mean(mid) - n_mean(lo))) / (0.5 * FAINT_BAND_WIDTH)
        flux_slope = slope - 0.4 * math.log2(10.0)
        mean_flux = (10.0 ** (-0.4 * lo) * slope / (2.0 ** (slope * FAINT_BAND_WIDTH) - 1.0)
                     * (2.0 ** (flux_slope * FAINT_BAND_WIDTH) - 1.0) / flux_slope)
        g_ref = 1.0 - math.sin(math.radians(FAINT_REFERENCE_LATITUDE)) ** FAINT_LATITUDE_POWER
        resolution = math.ceil(0.5 * math.pi * math.sqrt(10.0 ** (a + c * g_ref) * DEG2_PER_SR / FAINT_OCCUPANCY))
        if 10.0 ** (c * (1.0 - g_ref)) * FAINT_OCCUPANCY > FAINT_SLOTS:
            raise SystemExit(f"{lo} 等の帯は銀河面でセルの星の枠 ({FAINT_SLOTS}) を超える")
        bands.append((float(a), float(c), slope, float(resolution)))
        light_terms.append((a, c, mean_flux))
    gs = np.linspace(0.0, 1.0, 101)
    light = sum(10.0 ** (a + c * gs) * f for a, c, f in light_terms)
    return bands, [float(v) for v in np.polyfit(gs, np.log10(light), 2)[::-1]]


def check_faint_star_bands(glsl: str) -> list[tuple[float, float, float, float]]:
    """シェーダーの帯の定数が計算と合うか。帯の星の数と光は天の川の表 (tools/gen_milky_way.py) から読むので、ここでは格子と帯の中の分布だけ"""
    bands, _ = faint_star_bands()
    for name, value in (("STAR_FAINT_FIRST_TEXEL", FAINT_FIRST_TEXEL - DEEP_SKY_FIRST_TEXEL), ("STAR_FAINT_FIRST_MAG", FAINT_FIRST_MAG),
                        ("STAR_FAINT_BAND_WIDTH", FAINT_BAND_WIDTH), ("STAR_FAINT_BANDS", FAINT_BANDS), ("STAR_FAINT_SLOTS", FAINT_SLOTS)):
        m = re.search(rf"const (?:int|float) {name} = (?:DEEP_SKY_FIRST_TEXEL )?([-+ \d.]+);", glsl)
        if not m or float(m.group(1).replace(" ", "")) != value:
            raise SystemExit(f"{SHADER.name} の {name} が {value} でない")
    return bands


def profile_integral(n: float, ring: float) -> float:
    """exp(-|r - ring| ^ (1 / n)) の平面での積分 (半径 1 の尺度、軸の比 1)"""
    if ring == 0.0:
        return 2.0 * math.pi * n * math.gamma(2.0 * n)
    r = np.linspace(0.0, ring + 40.0 ** n, 400001)
    f = np.exp(-np.abs(r - ring) ** (1.0 / n)) * 2.0 * math.pi * r
    return float(np.sum((f[1:] + f[:-1]) * 0.5 * np.diff(r)))


def tangent_offset(center: np.ndarray, point: np.ndarray) -> np.ndarray:
    """シェーダーと同じ接平面 (東, 北) の座標 (rad)"""
    east = np.cross([0.0, 0.0, 1.0], center)
    east /= np.linalg.norm(east)
    north = np.cross(center, east)
    return np.array([east @ point, north @ point]) / (center @ point)


def load_deep_sky(stars: dict[str, dict]) -> tuple[list[np.ndarray], list[np.ndarray]]:
    """天体のヘッダと成分の texel の並び"""
    objects, components = [], []
    with DEEP_SKY_SRC.open(encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(r for r in f if not r.startswith("#")))
    for row in rows:
        model = DEEP_SKY_MODEL[row["id"]]
        center = unit_vector(float(row["ra_deg"]), float(row["dec_deg"]))
        flux = 10.0 ** (-0.4 * model.get("nebula_vmag", float(row["vmag"])))
        flux -= sum(stars[key]["flux"] for key in model.get("subtract", ()))
        ratio = float(row["minor_arcmin"]) / float(row["major_arcmin"])
        pa = float(row["pa_deg"]) if row["pa_deg"] else 0.0
        first = len(components)
        reach = 0.0
        for c in model["components"]:
            offset = np.array(c.get("offset", (0.0, 0.0))) * ARCMIN
            if "at" in c:
                offset += tangent_offset(center, stars[c["at"]]["v"])
            h = c["h"] * ARCMIN
            q = c.get("ratio", ratio)
            ring = c.get("ring", 0.0)
            integral = profile_integral(c["n"], ring) * h * h * q
            if "tau" in c:
                value = -c["tau"] * np.array(DUST_EXTINCTION)
            else:
                color = star_color(c["color"]) if isinstance(c["color"], float) else np.array(c["color"])
                color = color / (0.2126 * color[0] + 0.7152 * color[1] + 0.0722 * color[2])
                value = color * c["share"] * flux / integral
            components.append(np.array([offset[0], offset[1], math.radians(c.get("pa", pa)), h]))
            components.append(np.array([q, 1.0 / c["n"], ring, c.get("noise", 0.0)]))
            components.append(np.array([*value, 0.0]))
            reach = max(reach, float(np.linalg.norm(offset)) + h * (ring + DEEP_SKY_PROFILE_CUTOFF ** c["n"]))
        shares = sum(c.get("share", 0.0) for c in model["components"])
        if abs(shares - 1.0) > 1e-6:
            raise SystemExit(f"{row['id']} の share の和が {shares}")
        objects.append(np.array([*center, reach]))
        objects.append(np.array([first, len(model["components"]), 1.0 / (model["noise_scale"] * ARCMIN), 0.0]))
    return objects, components


def cell_directions() -> tuple[np.ndarray, np.ndarray]:
    """セルの中心と 4 隅の向き (cell_of の逆)。(セル, 3) と (セル, 4, 3)"""
    def direction(face: np.ndarray, u: np.ndarray, v: np.ndarray) -> np.ndarray:
        sign = np.where(face % 2 == 0, 1.0, -1.0)
        axis = face // 2
        q = np.stack([np.where(axis == 0, sign, u), np.where(axis == 0, u, np.where(axis == 1, sign, v)),
                      np.where(axis == 2, sign, v)], axis=-1)
        return q / np.linalg.norm(q, axis=-1, keepdims=True)

    index = np.arange(6 * FACE_CELLS * FACE_CELLS)
    face, cy, cx = index // (FACE_CELLS * FACE_CELLS), (index // FACE_CELLS) % FACE_CELLS, index % FACE_CELLS
    u, v = cx / FACE_CELLS * 2.0 - 1.0, cy / FACE_CELLS * 2.0 - 1.0
    step = 2.0 / FACE_CELLS
    center = direction(face, u + 0.5 * step, v + 0.5 * step)
    corners = np.stack([direction(face, u + dx * step, v + dy * step) for dx in (0, 1) for dy in (0, 1)], axis=1)
    return center, corners


def build_deep_sky(data: np.ndarray, stars: list[dict]) -> None:
    objects, components = load_deep_sky({s["key"]: s for s in stars})
    # セルの見出しの z に、範囲がセルに掛かる天体の印 (ビット) を入れる。シェーダーは印の天体だけ調べる
    if len(objects) // 2 > 24:
        raise SystemExit("深天体の印が float の整数に入らない")
    center, corners = cell_directions()
    cell_radius = np.arccos(np.clip(np.einsum("ck,cjk->cj", center, corners).min(axis=1), -1.0, 1.0))
    for i in range(len(objects) // 2):
        head = objects[2 * i]
        # シェーダーは範囲を弦の長さで比べるので角度に直す
        reach = 2.0 * math.asin(head[3] / 2.0)
        near = np.arccos(np.clip(center @ head[:3], -1.0, 1.0)) <= reach + cell_radius + DEEP_SKY_CELL_SLACK
        data[:len(center), 2] += np.where(near, float(1 << i), 0.0)
    base = DEEP_SKY_FIRST_TEXEL + 1 + len(objects)
    data[DEEP_SKY_FIRST_TEXEL] = (len(objects) // 2, 0.0, 0.0, 0.0)
    for i, texel in enumerate(objects):
        if i % 2 == 1:
            texel = texel.copy()
            texel[0] = base + texel[0]
        data[DEEP_SKY_FIRST_TEXEL + 1 + i] = texel
    if base + len(components) > len(data):
        raise SystemExit("深天体が表に入らない")
    data[base:base + len(components)] = np.stack(components)
    print(f"深天体 {len(objects) // 2}、成分 {len(components) // 3}、texel {DEEP_SKY_FIRST_TEXEL}-{base + len(components)}")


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
            if cursor + 2 > FAINT_FIRST_TEXEL:
                raise SystemExit(f"星が暗い星の帯の表の前 ({FAINT_FIRST_TEXEL} texel) に入らない。HEIGHT と shaders.properties を増やす")
            data[cursor] = (*s["v"], s["flux"])
            data[cursor + 1] = (*s["color"], seed_of(s["key"]))
            cursor += 2
    print(f"星 {len(stars)}、レコード {(cursor - n_cells) // 2}、texel {cursor} / {WIDTH * HEIGHT}、"
          f"セルの最大 {max(len(m) for m in members)}")
    return data


def main() -> None:
    glsl = SHADER.read_text(encoding="utf-8")
    for name, value in (("STAR_CATALOG_WIDTH", WIDTH), ("STAR_CATALOG_FACE_CELLS", FACE_CELLS),
                        ("STAR_DEVELOPED_HALO_MIN_FLUX", BRIGHT_MARGIN_MIN_FLUX), ("DEEP_SKY_FIRST_TEXEL", DEEP_SKY_FIRST_TEXEL)):
        m = re.search(rf"const (?:int|float) {name} = ([\d.]+);", glsl)
        if not m or float(m.group(1)) != value:
            raise SystemExit(f"{SHADER.name} の {name} が {value} でない")
    faint_bands = check_faint_star_bands(glsl)
    catalog = load()
    # 深天体に属する星を足しても背景の星の並びを変えない
    members = {key for model in DEEP_SKY_MODEL.values() for key in model.get("members", ())}
    background = generate_background([s for s in catalog if s["key"] not in members])
    print(f"実在 {len(catalog)} 星、背景 {len(background)} 星")
    data = build(catalog + background)
    build_deep_sky(data, catalog)
    data[FAINT_FIRST_TEXEL:FAINT_FIRST_TEXEL + FAINT_BANDS] = np.array(faint_bands)
    OUT_DAT.write_bytes(data.astype("<f4").tobytes())


if __name__ == "__main__":
    main()
