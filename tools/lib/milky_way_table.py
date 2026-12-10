"""
天の川の空の表の並びと符号化 (tools/gen_milky_way.py が書き、プレビューとテストが読む)

2 枚とも銀河座標で、列は銀経 l (0〜360 度、繰り返し)、行は t = asinh(K sin b) / asinh(K) (-1〜1。銀河面の近くほど行が細かい)。
RGBA8 の生データで、先頭の行が t = -1 (南の銀極)
- 高解像 (milky_way.dat、HIGH_W x HIGH_H)
  R: 手前の層の星の面光の輝度 Y_F (log2)、G: 奥の層の τ_mid の前の輝度 Y_B0 (log2)、B: 分け目の手前の塵の V の光学的厚さ τ_mid (平方根)、
  A: 輝線の明所視の輝度 Y_line (塵の後、log2)
- 星と色 (milky_way_stars.dat、STAR_W x STAR_SEG_H の段を STAR_SEGMENTS 段縦に積む)
  段 0〜2: 統計の星の帯 2 つずつ (log10 N_k, 帯の中の平均の明るさの位置 u_k, 次の帯の同じ 2 つ)。N_k は 1 平方度あたりの見かけの件数、
  u_k は帯の平均の光量 L_k / N_k を帯の暗い端 (0) から明るい端 (1) の光の間の位置で持つ (L_k = N_k の光量の精度を落とさないため)
  段 3: 手前と奥 (τ_mid の前) の連続光の色度 (線形 Rec.709 の log2(R/G), log2(B/G)) を 2 組
  段 4: 輝線の色度 (r = R / (R+G+B), b = B / (R+G+B))、統計の星の赤化 A_pts (帯の光で重みをつけた A_V、平方根)、
  星の光の合計 Y_stars (この表の解像度に均したもの、log2)
輝度の単位は S10 (V 10 等星 1 個を 1 平方度に広げた明るさ)。符号 0 は 0 を表す
"""

from __future__ import annotations

import math

import numpy as np

HIGH_W = 2048
HIGH_H = 512
STAR_W = 512
STAR_SEG_H = 256
STAR_SEGMENTS = 5
LATITUDE_STRETCH = 8.0

FIRST_MAG = 6.5
BAND_WIDTH = 1.5
BANDS = 6

# 面光の輝度 (S10) の log2 の範囲。銀極の奥の層 (数 S10) から、いて座の星の雲 (約 2000 S10) まで入れる
SURFACE_LOG2 = (-4.0, 12.0)
# 輝線 (S10)。銀極の WIM (約 0.01 S10) から明るい HII 領域 (数百 S10) まで
LINE_LOG2 = (-10.0, 9.0)
TAU_MAX = 6.0
# 帯ごとの log10 N (1 平方度あたり) の上限。Allen の銀河面の値に星の雲の分 (約 +0.8) を足した値で、範囲は 6 桁
# (塵で 12〜20 等ほど消えるまで。それより少ない所は 0 にする)
BAND_LOG10_N_MAX = (1.0, 1.7, 2.4, 3.1, 3.7, 4.3)
BAND_LOG10_N_SPAN = 6.0
CHROMA_LOG2 = (-2.0, 2.0)
A_PTS_MAX = 10.0
STARS_LOG2 = (-4.0, 12.0)


def table_b(height: int) -> np.ndarray:
    """行の中心の銀緯 (度)"""
    t = (np.arange(height) + 0.5) / height * 2.0 - 1.0
    s = np.sinh(t * math.asinh(LATITUDE_STRETCH)) / LATITUDE_STRETCH
    return np.degrees(np.arcsin(np.clip(s, -1.0, 1.0)))


def table_l(width: int) -> np.ndarray:
    """列の中心の銀経 (度)"""
    return (np.arange(width) + 0.5) / width * 360.0


def row_of_b(b_deg: np.ndarray, height: int) -> np.ndarray:
    """銀緯から行の座標 (texel の中心が整数 + 0.5)"""
    t = np.arcsinh(LATITUDE_STRETCH * np.sin(np.radians(b_deg))) / math.asinh(LATITUDE_STRETCH)
    return (t * 0.5 + 0.5) * height


def band_edges(k: int) -> tuple[float, float]:
    lo = FIRST_MAG + BAND_WIDTH * k
    return lo, lo + BAND_WIDTH


def band_flux_range(k: int) -> tuple[float, float]:
    """帯の暗い端と明るい端の星 1 個の光 (S10 の 1 平方度あたりに直した、V 10 等を 1 とする単位)"""
    lo, hi = band_edges(k)
    return 10.0 ** (-0.4 * (hi - 10.0)), 10.0 ** (-0.4 * (lo - 10.0))


def _code(x: np.ndarray, lo: float, hi: float) -> np.ndarray:
    return np.clip(np.rint((x - lo) / (hi - lo) * 254.0) + 1.0, 1, 255)


def _value(c: np.ndarray, lo: float, hi: float) -> np.ndarray:
    return (c.astype(np.float64) - 1.0) / 254.0 * (hi - lo) + lo


def encode_log2(v: np.ndarray, rng: tuple[float, float]) -> np.ndarray:
    """log2 の範囲で 1..255、範囲の下より暗い所は 0"""
    lo, hi = rng
    floor = 2.0 ** (lo - 0.5 * (hi - lo) / 254.0)
    code = _code(np.log2(np.maximum(v, 1e-30)), lo, hi)
    return np.where(v < floor, 0, code).astype(np.uint8)


def decode_log2(c: np.ndarray, rng: tuple[float, float]) -> np.ndarray:
    return np.where(c == 0, 0.0, 2.0 ** _value(c, *rng))


def encode_sqrt(v: np.ndarray, vmax: float) -> np.ndarray:
    return np.clip(np.rint(np.sqrt(np.clip(v, 0.0, vmax) / vmax) * 255.0), 0, 255).astype(np.uint8)


def decode_sqrt(c: np.ndarray, vmax: float) -> np.ndarray:
    return (c.astype(np.float64) / 255.0) ** 2 * vmax


def encode_linear(v: np.ndarray, lo: float, hi: float) -> np.ndarray:
    return np.clip(np.rint((v - lo) / (hi - lo) * 255.0), 0, 255).astype(np.uint8)


def decode_linear(c: np.ndarray, lo: float, hi: float) -> np.ndarray:
    return c.astype(np.float64) / 255.0 * (hi - lo) + lo


def band_n_range(k: int) -> tuple[float, float]:
    return BAND_LOG10_N_MAX[k] - BAND_LOG10_N_SPAN, BAND_LOG10_N_MAX[k]


def encode_bands(n: np.ndarray, light: np.ndarray, k: int) -> tuple[np.ndarray, np.ndarray]:
    """帯 k の件数 (1 平方度あたり) と光量 (S10) を (log10 N の符号, 平均の明るさの位置 u の符号) に"""
    lo, hi = band_n_range(k)
    floor = 10.0 ** (lo - 0.5 * (hi - lo) / 254.0)
    code_n = np.where(n < floor, 0, _code(np.log10(np.maximum(n, 1e-30)), lo, hi)).astype(np.uint8)
    f_dim, f_bright = band_flux_range(k)
    mean = light / np.maximum(n, 1e-30)
    u = np.clip((mean - f_dim) / (f_bright - f_dim), 0.0, 1.0)
    return code_n, encode_linear(u, 0.0, 1.0)


def decode_bands(code_n: np.ndarray, code_u: np.ndarray, k: int) -> tuple[np.ndarray, np.ndarray]:
    lo, hi = band_n_range(k)
    n = np.where(code_n == 0, 0.0, 10.0 ** _value(code_n, lo, hi))
    f_dim, f_bright = band_flux_range(k)
    mean = f_dim + decode_linear(code_u, 0.0, 1.0) * (f_bright - f_dim)
    return n, n * mean


def encode_chroma(rgb: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """線形 Rec.709 (..., 3) の連続光を log2(R/G), log2(B/G) の符号に"""
    g = np.maximum(rgb[..., 1], 1e-30)
    r = np.log2(np.maximum(rgb[..., 0], 1e-30) / g)
    b = np.log2(np.maximum(rgb[..., 2], 1e-30) / g)
    return encode_linear(r, *CHROMA_LOG2), encode_linear(b, *CHROMA_LOG2)


def decode_chroma(code_r: np.ndarray, code_b: np.ndarray) -> np.ndarray:
    """輝度 1 の線形 Rec.709 (..., 3)"""
    r = 2.0 ** decode_linear(code_r, *CHROMA_LOG2)
    b = 2.0 ** decode_linear(code_b, *CHROMA_LOG2)
    rgb = np.stack([r, np.ones_like(r), b], axis=-1)
    return rgb / luminance(rgb)[..., None]


def encode_line_chroma(rgb: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """輝線は G が 0 の線 (Hα) があるので比の対数でなく、和に対する R と B の割合で持つ"""
    total = np.maximum(rgb.sum(axis=-1), 1e-30)
    return encode_linear(rgb[..., 0] / total, 0.0, 1.0), encode_linear(rgb[..., 2] / total, 0.0, 1.0)


def decode_line_chroma(code_r: np.ndarray, code_b: np.ndarray) -> np.ndarray:
    r = decode_linear(code_r, 0.0, 1.0)
    b = decode_linear(code_b, 0.0, 1.0)
    rgb = np.stack([r, np.clip(1.0 - r - b, 0.0, 1.0), b], axis=-1)
    return rgb / np.maximum(luminance(rgb), 1e-30)[..., None]


def luminance(rgb: np.ndarray) -> np.ndarray:
    return rgb @ np.array([0.2126, 0.7152, 0.0722])


def pack(high: dict[str, np.ndarray], star: dict[str, np.ndarray]) -> tuple[bytes, bytes]:
    """値の場 (行 x 列) を 2 枚の表のバイト列に。high は HIGH_H x HIGH_W、star は STAR_SEG_H x STAR_W"""
    hi = np.stack([encode_log2(high["y_front"], SURFACE_LOG2), encode_log2(high["y_back0"], SURFACE_LOG2),
                   encode_sqrt(high["tau_mid"], TAU_MAX), encode_log2(high["y_line"], LINE_LOG2)], axis=-1)
    segments = []
    for pair in range(3):
        codes = []
        for k in (2 * pair, 2 * pair + 1):
            codes.extend(encode_bands(star["band_n"][k], star["band_light"][k], k))
        segments.append(np.stack(codes, axis=-1))
    front = encode_chroma(star["rgb_front"])
    back = encode_chroma(star["rgb_back0"])
    segments.append(np.stack([*front, *back], axis=-1))
    line = encode_line_chroma(star["rgb_line"])
    segments.append(np.stack([*line, encode_sqrt(star["a_pts"], A_PTS_MAX), encode_log2(star["y_stars"], STARS_LOG2)], axis=-1))
    return hi.astype(np.uint8).tobytes(), np.concatenate(segments, axis=0).astype(np.uint8).tobytes()


def unpack(high_bytes: bytes, star_bytes: bytes) -> tuple[dict[str, np.ndarray], dict[str, np.ndarray]]:
    hi = np.frombuffer(high_bytes, np.uint8).reshape(HIGH_H, HIGH_W, 4)
    st = np.frombuffer(star_bytes, np.uint8).reshape(STAR_SEGMENTS, STAR_SEG_H, STAR_W, 4)
    high = {"y_front": decode_log2(hi[..., 0], SURFACE_LOG2), "y_back0": decode_log2(hi[..., 1], SURFACE_LOG2),
            "tau_mid": decode_sqrt(hi[..., 2], TAU_MAX), "y_line": decode_log2(hi[..., 3], LINE_LOG2)}
    n, light = [], []
    for k in range(BANDS):
        seg, ch = divmod(k, 2)
        nk, lk = decode_bands(st[seg, ..., 2 * ch], st[seg, ..., 2 * ch + 1], k)
        n.append(nk)
        light.append(lk)
    star = {"band_n": np.stack(n), "band_light": np.stack(light),
            "rgb_front": decode_chroma(st[3, ..., 0], st[3, ..., 1]), "rgb_back0": decode_chroma(st[3, ..., 2], st[3, ..., 3]),
            "rgb_line": decode_line_chroma(st[4, ..., 0], st[4, ..., 1]), "a_pts": decode_sqrt(st[4, ..., 2], A_PTS_MAX),
            "y_stars": decode_log2(st[4, ..., 3], STARS_LOG2)}
    return high, star


def sample(field: np.ndarray, l_deg: np.ndarray, b_deg: np.ndarray) -> np.ndarray:
    """表 (行 x 列 [x 成分]) を銀経・銀緯で双一次に読む。経度は繰り返し、緯度は端の texel の中心まで (シェーダーと同じ)"""
    h, w = field.shape[:2]
    x = (np.asarray(l_deg) % 360.0) / 360.0 * w - 0.5
    y = np.clip(row_of_b(np.asarray(b_deg), h) - 0.5, 0.0, h - 1.0)
    x0 = np.floor(x).astype(np.int64)
    y0 = np.minimum(np.floor(y).astype(np.int64), h - 2)
    fx = x - x0
    fy = y - y0
    x0 %= w
    x1 = (x0 + 1) % w
    if field.ndim == 3:
        fx, fy = fx[..., None], fy[..., None]
    top = field[y0, x0] * (1.0 - fx) + field[y0, x1] * fx
    bottom = field[y0 + 1, x0] * (1.0 - fx) + field[y0 + 1, x1] * fx
    return top * (1.0 - fy) + bottom * fy
