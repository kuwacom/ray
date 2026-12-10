"""
天の川の空の表 (tools/gen_milky_way.py の出力) を、ゲームなしで描いて ESO の全天の写真と比べる

- 全天 (銀河座標の正距円筒、中央が銀経 0、左へ銀経が増える。ESO の写真と同じ写像) と、主な向き (いて座・はくちょう座・りゅうこつ座・反中心、
  いて座の拡大) の透視投影を、実露光 (0.25 / 2 / 15 秒) と肉眼風で描く
- 実露光の明るさはゲームの写真の露出と同じ (1 S10 の放射と露出の積を AgX の対数の範囲で表示)。統計の星は表の帯ごとの件数で点を置き、
  点にした光を面光から引く (表の帳尻と同じ)。表より細かい塵は、表の細部の振幅 σ_0 で τ_mid に対数正規を掛ける
- 比べ: ESO/S. Brunier の全天のパノラマ (eso0932a、CC BY 4.0) をキャッシュに取り、同じ写像に取り直す。輝度は順位で合わせ、色は比の順序と
  符号で比べる (写真は現像の伸ばしと彩度の処理が入るため)。写真はリポジトリに入れない。比べの画像を公開するときは
  「ESO/S. Brunier、CC BY 4.0、再投影と輝度の順位合わせをした」と書く
- 数値: 設計の合格条件 (銀緯の輪郭、塵の位置、塵の統計、色、星の粒) を出す

使い方: uv run --group milky-way tools/milky_way_preview.py [--tables <表のフォルダ>] [--out <出力のフォルダ>]
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image

from gen_milky_way import MAP_REDUCED, allen_band_counts
from gen_star_catalog import faint_star_bands, star_color, star_bands
from lib import milky_way_table as table
from lib.paths import CACHE, ROOT

ESO_URL = "https://cdn.eso.org/images/large/eso0932a.jpg"
ESO_JPG = CACHE / "milky_way" / "eso0932a.jpg"
# ESO の写真の写像のずれ (度)。明るい星 (実在の星の表) が写真の名目の位置より約 3 度低い銀経に写り、塵の地図の模様は
# 銀経 -3.25 度・銀緯を最大 2.1 度傾けた所で写真の暗黒帯と最もよく重なった (|b|<15 の 1〜5 度の模様の相関 -0.03 -> 0.34)
ESO_DL = -3.25
ESO_TILT = 2.1
ESO_NODE = 240.0
OUT = CACHE / "milky_way" / "preview"
# 色 (3) の雲の縁を決める塵の深さ。へびつかい座 ρ とパイプ星雲 (約 140 pc) を含み、奥の雲を含まない
CLOUD_DEPTH_PC = 250.0
# ゲームの実露光で 1 S10 の放射 (lib/sky/celestial.glsl の MILKY_WAY_S10 x 0 等の放射、現実の光の比の既定) と、露出 (秒ごと)
RADIANCE_PER_S10 = 1.0178e-10
EXPOSURES = {"0.25s": 1.18e4, "2s": 9.4e4, "15s": 7.05e5}
# AgX の対数の範囲と入出力の行列 (lib/post/tonemap.glsl。GLSL の列優先の並びを行に直したもの)
AGX_MIN_EV, AGX_MAX_EV = -10.18, 2.82
AGX_INSET = np.array([[0.842479062253094, 0.0423282422610123, 0.0423756549057051],
                      [0.0784335999999992, 0.878468636469772, 0.0784336],
                      [0.0792237451477643, 0.0791661274605434, 0.879142973793104]]).T
AGX_OUTSET = np.array([[1.19687900512017, -0.0528968517574562, -0.0529716355144438],
                       [-0.0980208811401368, 1.15190312990417, -0.0980434501171241],
                       [-0.0990297440797205, -0.0989611768448433, 1.15107367264116]]).T
# 現実の明るさの天の川と組にする大気光 (天頂 約 170 S10、色は lib/sky/celestial.glsl の大気光)
AIRGLOW_S10 = 172.7 * np.array([0.40, 1.0, 0.55])
# 肉眼風: 暗所視の量を同じ暗所視の白 (5800 K の黒体の S/P) の輝度に直し、色はほぼ灰にする
EYE_WHITE_SP = 2.32
EYE_SATURATION = 0.15
EYE_EXPOSURE = 9.4e4
# 統計の星の B-V の範囲 (lib/sky/celestial.glsl の STAR_FAINT_COLOR_BLUE〜RED の B-V)
POINT_BV = (0.15, 1.4)
# 1 画素の点にする等級 (これより明るい星は 2 次の B スプラインの点像)。シェーダーの広角の写真と同じ境
BOX_POINT_MAG = 11.0
# 透視投影の向き (名前: 銀経, 銀緯, 縦の視野 (度))
VIEWS = {"center": (0.0, 0.0, 60.0), "cygnus": (75.0, 2.0, 60.0), "carina": (287.0, -1.0, 60.0),
         "anticenter": (180.0, 0.0, 60.0), "sgr_zoom": (5.0, -2.0, 20.0)}
VIEW_W, VIEW_H = 960, 640
ALLSKY_W, ALLSKY_H = 1440, 720
SEED = 0x51A7
LUM = np.array([0.2126, 0.7152, 0.0722])
GAL_CORE = np.array([-0.05487, -0.87344, -0.48389])
GAL_L90 = np.array([0.49410, -0.44486, 0.74697])
GAL_POLE = np.array([-0.86767, -0.19806, 0.45598])


def load_tables(folder: Path) -> tuple[dict, dict, dict]:
    high, star = table.unpack((folder / "milky_way.dat").read_bytes(), (folder / "milky_way_stars.dat").read_bytes())
    meta = json.loads((folder / "milky_way.json").read_text(encoding="utf-8"))
    return high, star, meta


def fetch_eso() -> np.ndarray:
    if not ESO_JPG.exists():
        ESO_JPG.parent.mkdir(parents=True, exist_ok=True)
        print(f"取得: {ESO_URL} (ESO/S. Brunier、CC BY 4.0。比べにだけ使う)")
        urllib.request.urlretrieve(ESO_URL, ESO_JPG)
    Image.MAX_IMAGE_PIXELS = None
    return np.asarray(Image.open(ESO_JPG).convert("RGB"))


# 写像


def allsky_lb(w: int, h: int) -> tuple[np.ndarray, np.ndarray]:
    l = ((0.5 - (np.arange(w) + 0.5) / w) * 360.0) % 360.0
    b = 90.0 - (np.arange(h) + 0.5) / h * 180.0
    return np.meshgrid(l, b)


def view_lb(l0: float, b0: float, fov: float, w: int, h: int) -> tuple[np.ndarray, np.ndarray, float]:
    """(l0, b0) を中心に銀河の北を上にした透視投影の画素の銀経・銀緯と、中心の画素の角 (rad)"""
    f = 1.0 / math.tan(math.radians(fov) / 2.0)
    y, x = np.mgrid[0:h, 0:w]
    ndc = np.stack([(x + 0.5) / w * 2 - 1, 1 - (y + 0.5) / h * 2], axis=-1)
    v = np.concatenate([ndc[..., :1] * w / h / f, ndc[..., 1:2] / f, -np.ones((h, w, 1))], axis=-1)
    v /= np.linalg.norm(v, axis=-1, keepdims=True)
    lr, br = math.radians(l0), math.radians(b0)
    fwd = np.array([math.cos(br) * math.cos(lr), math.cos(br) * math.sin(lr), math.sin(br)])
    up = np.array([0.0, 0.0, 1.0]) - fwd * math.sin(br)
    up /= np.linalg.norm(up)
    right = np.cross(fwd, up)
    g = v[..., 0:1] * right + v[..., 1:2] * up - v[..., 2:3] * fwd
    return np.degrees(np.arctan2(g[..., 1], g[..., 0])) % 360.0, np.degrees(np.arcsin(np.clip(g[..., 2], -1, 1))), 2.0 / (f * h)


def eso_lookup(eso: np.ndarray, l: np.ndarray, b: np.ndarray) -> np.ndarray:
    """銀河座標の向きの ESO の画素。写真の写像は銀河座標から少しずれているので、明るい星の位置と、塵の地図との相関が最も高くなる
    ずれ (銀経 ESO_DL、銀緯の傾き ESO_TILT を銀経 ESO_NODE + 90 度で最大) を測って戻す"""
    h, w = eso.shape[:2]
    lp = l + ESO_DL
    bp = b + ESO_TILT * np.sin(np.radians(l - ESO_NODE))
    px = ((0.5 - lp / 360.0) % 1.0) * w
    py = (0.5 - bp / 180.0) * h
    return eso[np.clip(py.astype(int), 0, h - 1), np.clip(px.astype(int) % w, 0, w - 1)]


def project(l: np.ndarray, b: np.ndarray, l0: float, b0: float, fov: float, w: int, h: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """銀経・銀緯の点を view_lb と同じ透視投影の画素 (x, y) に。見えるものは ok"""
    lr, br = math.radians(l0), math.radians(b0)
    fwd = np.array([math.cos(br) * math.cos(lr), math.cos(br) * math.sin(lr), math.sin(br)])
    up = np.array([0.0, 0.0, 1.0]) - fwd * math.sin(br)
    up /= np.linalg.norm(up)
    right = np.cross(fwd, up)
    lrr, brr = np.radians(l), np.radians(b)
    g = np.stack([np.cos(brr) * np.cos(lrr), np.cos(brr) * np.sin(lrr), np.sin(brr)], axis=-1)
    z = g @ fwd
    f = 1.0 / math.tan(math.radians(fov) / 2.0)
    xs = (g @ right) / np.maximum(z, 1e-9) * f * h / w
    ys = (g @ up) / np.maximum(z, 1e-9) * f
    px = (xs + 1.0) * 0.5 * w
    py = (1.0 - ys) * 0.5 * h
    return px, py, (z > 0) & (px >= 0) & (px < w) & (py >= 0) & (py < h)


# 表から放射へ


def transmission(tau: np.ndarray, sigma2: float) -> np.ndarray:
    """平均 1 の対数正規 g (ln g の分散 sigma2) を掛けた τ の平均の透過 E[exp(-τ g)] (Gauss-Hermite)"""
    if sigma2 <= 0.0:
        return np.exp(-tau)
    x, w = np.polynomial.hermite.hermgauss(24)
    g = np.exp(math.sqrt(2.0 * sigma2) * x - 0.5 * sigma2)
    return (np.exp(-tau[..., None] * g) * w).sum(axis=-1) / math.sqrt(math.pi)


"""
表より細かい塵の細部 (段 3 のシェーダーと同じ式。値ノイズはシェーダーの milkyWayNoise と同じ並び)
- τ = τ_mid g。ln g は値ノイズの段の和で、段 i の標準偏差 σ_i = σ_0 r^i (r = 2^-(β-2)/2 = 0.785、β 2.7)、波長は 14 分角 (地図の標本の間隔) から半分ずつ
- 段の重み w_i = saturate(log2(波長 / (DETAIL_PIXELS x 画素の角))) で、画素より細かい段は解像しない
- 解像した段: g_r = exp(Σ w_i σ_i n_i - Σ w_i^2 σ_i^2 / 2) (n_i は平均 0・分散 1 に直した値ノイズ)。解像していない分散
  σ_u^2 = σ_total^2 - Σ w_i^2 σ_i^2 は、画素の平均の透過 T(τ_mid g_r k, σ_u^2) で入れる (どの倍率でも画素の平均の光が同じ)
- T(t, v) は 3 点のガウス・エルミート (z = -√3, 0, √3、重み 1/6, 2/3, 1/6) で E[exp(-t g)]、g = exp(√v z - v / 2)。
  v ≤ 0.2、t ≤ 5 で 24 点の値との差 0.5 % 以内 (2 次のキュムラントの式は v 0.05・t 5 で 13 % ずれたので使わない)
"""
DETAIL_WAVELENGTH = math.radians(14.0 / 60.0)
DETAIL_OCTAVES = 5
DETAIL_PIXELS = 1.5
DETAIL_LACUNARITY = 2.0
DETAIL_OFFSET = 17.1
# 値ノイズ (milkyWayNoise) の標準偏差の逆数 (一様な乱数を smoothstep の 3 線形で補間した値。下の noise_scale() で測った値)
DETAIL_NOISE_SCALE = 5.41


def pcg_hash(v: np.ndarray) -> np.ndarray:
    """lib/common/noise.glsl の pcgHash (uint32)"""
    state = v * np.uint32(747796405) + np.uint32(2891336453)
    word = ((state >> ((state >> np.uint32(28)) + np.uint32(4))) ^ state) * np.uint32(277803737)
    return (word >> np.uint32(22)) ^ word


def milky_way_noise(p: np.ndarray) -> np.ndarray:
    """lib/sky/celestial.glsl の milkyWayNoise と同じ値ノイズ (0〜1)"""
    i = np.floor(p)
    f = p - i
    f = f * f * (3.0 - 2.0 * f)
    c = (i.astype(np.int64) + 32768).astype(np.uint32) * np.array([73856093, 19349663, 83492791], dtype=np.uint32)
    x = (c[..., 0], c[..., 0] + np.uint32(73856093))
    y = (c[..., 1], c[..., 1] + np.uint32(19349663))
    z = (c[..., 2], c[..., 2] + np.uint32(83492791))
    scale = 1.0 / 4294967295.0
    with np.errstate(over="ignore"):
        n = {(a, bb, cc): pcg_hash(x[a] ^ y[bb] ^ z[cc]).astype(np.float64) * scale for a in (0, 1) for bb in (0, 1) for cc in (0, 1)}
    xy = {}
    for a in (0, 1):
        for bb in (0, 1):
            xy[a, bb] = n[a, bb, 0] * (1.0 - f[..., 2]) + n[a, bb, 1] * f[..., 2]
    e0 = xy[0, 0] * (1.0 - f[..., 0]) + xy[1, 0] * f[..., 0]
    e1 = xy[0, 1] * (1.0 - f[..., 0]) + xy[1, 1] * f[..., 0]
    return e0 * (1.0 - f[..., 1]) + e1 * f[..., 1]


def noise_scale(samples: int = 400000) -> float:
    rng = np.random.default_rng(1)
    return float(1.0 / milky_way_noise(rng.random((samples, 3)) * 1000.0).std())


def detail_field(l: np.ndarray, b: np.ndarray, pixel_rad: float, detail: dict) -> tuple[np.ndarray, np.ndarray]:
    """解像した段の ln g (平均 1 にした値) と、解像していない段の分散 (画素ごと)"""
    lr, br = np.radians(l), np.radians(b)
    q = np.stack([np.cos(br) * np.cos(lr), np.cos(br) * np.sin(lr), np.sin(br)], axis=-1)
    sigma = detail["sigma0_ln"]
    ratio = detail["octave_ratio"]
    var_total = detail["sigma_total_ln"] ** 2
    ln_g = np.zeros(l.shape)
    var_r = np.zeros(l.shape)
    wavelength = DETAIL_WAVELENGTH
    for i in range(DETAIL_OCTAVES):
        w = float(np.clip(math.log2(wavelength / (DETAIL_PIXELS * pixel_rad)), 0.0, 1.0))
        if w <= 0.0:
            break
        n = (milky_way_noise(q / wavelength + DETAIL_OFFSET * i) - 0.5) * DETAIL_NOISE_SCALE
        ln_g += w * sigma * n
        var_r += (w * sigma) ** 2
        sigma *= ratio
        wavelength /= DETAIL_LACUNARITY
    return ln_g - 0.5 * var_r, np.maximum(var_total - var_r, 0.0)


def detail_transmission(t: np.ndarray, var: np.ndarray) -> np.ndarray:
    """段 3 の T(t, v) (上の説明の 3 点のガウス・エルミート)"""
    root = np.sqrt(var)
    out = np.zeros(np.broadcast(t, var).shape)
    for z, w in ((-math.sqrt(3.0), 1.0 / 6.0), (0.0, 2.0 / 3.0), (math.sqrt(3.0), 1.0 / 6.0)):
        out += w * np.exp(-t * np.exp(root * z - 0.5 * var))
    return out


def sp_fit(coef: list[float], rgb: np.ndarray, log: bool) -> np.ndarray:
    """生成ツールの当てはめ (milky_way.json の scotopic_fit) で色度から S/P"""
    if log:
        x1 = np.log2(np.maximum(rgb[..., 0], 1e-30) / np.maximum(rgb[..., 1], 1e-30))
        x2 = np.log2(np.maximum(rgb[..., 2], 1e-30) / np.maximum(rgb[..., 1], 1e-30))
    else:
        total = np.maximum(rgb.sum(axis=-1), 1e-30)
        x1, x2 = rgb[..., 0] / total, rgb[..., 2] / total
    return coef[0] + coef[1] * x1 + coef[2] * x2


def surface_radiance(high: dict, star: dict, meta: dict, l: np.ndarray, b: np.ndarray, pixel_rad: float,
                     points: bool) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """面光 (塵の後、S10 の線形 Rec.709)、点にする統計の星の割合 p、面光の暗所視の量 (明所視と同じ単位)。
    points が偽なら帯の光は全部面に残す"""
    k = np.array(meta["dust_channels_rgbs"][:3])
    y_f = table.sample(high["y_front"], l, b)
    y_b = table.sample(high["y_back0"], l, b)
    tau = table.sample(high["tau_mid"], l, b)
    y_line = table.sample(high["y_line"], l, b)
    c_f = table.sample(star["rgb_front"], l, b)
    c_b = table.sample(star["rgb_back0"], l, b)
    c_l = table.sample(star["rgb_line"], l, b)
    ln_g, var_u = detail_field(l, b, pixel_rad, meta["detail"])
    t = np.stack([detail_transmission(tau * np.exp(ln_g) * kc, var_u) for kc in k], axis=-1)
    stars = y_f[..., None] * c_f + y_b[..., None] * c_b * t
    p = np.zeros(l.shape)
    if points:
        p = np.clip(table.sample(star["band_light"].transpose(1, 2, 0), l, b).sum(axis=-1) /
                    np.maximum(table.sample(star["y_stars"], l, b), 1e-30), 0.0, 1.0)
    stars = stars * (1.0 - p)[..., None]
    lines = y_line[..., None] * c_l
    fit = meta["scotopic_fit"]
    scot = (stars @ LUM) * sp_fit(fit["star"], stars, True) + y_line * sp_fit(fit["line"], c_l, False)
    return stars + lines, p, scot


def splat(img: np.ndarray, px: np.ndarray, py: np.ndarray, rgb: np.ndarray, spline: np.ndarray) -> None:
    """点の光 (rgb は画素に入れる S10 x 画素の立体角の和ではなく、画素の値の和) を画素に配る"""
    h, w = img.shape[:2]
    ix, iy = np.floor(px).astype(int), np.floor(py).astype(int)
    box = ~spline
    np.add.at(img, (np.clip(iy[box], 0, h - 1), np.clip(ix[box], 0, w - 1)), rgb[box])
    if spline.any():
        fx, fy = px[spline] - ix[spline] - 0.5, py[spline] - iy[spline] - 0.5
        wx = [0.5 * (0.5 - fx) ** 2, 0.75 - fx * fx, 0.5 * (0.5 + fx) ** 2]
        wy = [0.5 * (0.5 - fy) ** 2, 0.75 - fy * fy, 0.5 * (0.5 + fy) ** 2]
        for a in range(3):
            for c in range(3):
                yy = np.clip(iy[spline] + a - 1, 0, h - 1)
                xx = np.clip(ix[spline] + c - 1, 0, w - 1)
                np.add.at(img, (yy, xx), rgb[spline] * (wy[a] * wx[c])[:, None])


def star_points(star: dict, meta: dict, l: np.ndarray, b: np.ndarray, l0: float, b0: float, fov: float, rng: np.random.Generator) -> np.ndarray:
    """統計の星 (6.5〜15.5 等) と、明るい星 (6.5 等まで: 実在の表と、その下の背景星の代わりの乱数) の点 (S10 の画素の値)"""
    h, w = l.shape
    img = np.zeros((h, w, 3))
    pixel_sr = (math.radians(fov) / h) ** 2
    pixel_deg2 = pixel_sr * (180.0 / math.pi) ** 2
    bands, _ = faint_star_bands()
    a_pts = table.sample(star["a_pts"], l, b)
    k = np.array(meta["dust_channels_rgbs"][:3])
    # 統計の星の色はシェーダーと同じ: B-V を POINT_BV の範囲で一様に引き、表の A_pts で赤くする
    colors = np.array([star_color(bv) for bv in np.linspace(*POINT_BV, 32)])
    for kb in range(table.BANDS):
        n = table.sample(star["band_n"][kb], l, b)
        light = table.sample(star["band_light"][kb], l, b)
        counts = rng.poisson(n * pixel_deg2)
        ys, xs = np.nonzero(counts)
        reps = counts[ys, xs]
        ys, xs = np.repeat(ys, reps), np.repeat(xs, reps)
        lo, hi = table.band_edges(kb)
        slope = bands[kb][2]
        u = rng.random(len(ys))
        mag = lo + np.log2(1.0 + u * (2.0 ** (slope * table.BAND_WIDTH) - 1.0)) / slope
        flux = 10.0 ** (-0.4 * (mag - 10.0))
        # 帯の中の分布の平均を、表の平均の光量 L / N に合わせる
        mean_model = float(np.mean(10.0 ** (-0.4 * (lo + np.log2(1.0 + np.linspace(0, 1, 4001) * (2.0 ** (slope * table.BAND_WIDTH) - 1.0)) / slope - 10.0))))
        flux *= (light / np.maximum(n, 1e-30))[ys, xs] / mean_model
        col = colors[rng.integers(0, len(colors), len(ys))] * np.exp(-(a_pts[ys, xs] / 1.0857)[:, None] * (k - 1.0)[None, :])
        col /= (col @ LUM)[:, None]
        px, py = xs + rng.random(len(xs)), ys + rng.random(len(ys))
        splat(img, px, py, col * (flux / pixel_deg2)[:, None], mag < BOX_POINT_MAG)
    # 明るい星: 実在の表 (6.5 等まで) と、表にない 3.5〜6.5 等の背景星の代わり (Allen の星数で乱数)
    bright = []
    with (ROOT / "tools" / "star_catalog.csv").open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(r for r in f if not r.startswith("#")):
            eq = equatorial(float(row["ra_deg"]), float(row["dec_deg"]))
            gl = math.degrees(math.atan2(eq @ GAL_L90, eq @ GAL_CORE)) % 360.0
            gb = math.degrees(math.asin(float(np.clip(eq @ GAL_POLE, -1, 1))))
            bright.append((gl, gb, float(row["vmag"]), float(row["bv"]) if row["bv"] else 0.6))
    bg_bands, _ = star_bands(3.5, 2)
    area = (math.radians(fov) * w / h) * math.radians(fov) * (180.0 / math.pi) ** 2 * 1.3
    for kb, (a, c, slope, _) in enumerate(bg_bands):
        lat = 1.0 - abs(math.sin(math.radians(b0))) ** 0.8
        nb = rng.poisson(10.0 ** (a + c * lat) * area)
        cl = l0 + (rng.random(nb) - 0.5) * fov * w / h * 1.3 / max(math.cos(math.radians(b0)), 0.2)
        cb = np.clip(b0 + (rng.random(nb) - 0.5) * fov * 1.3, -89.9, 89.9)
        mag = 3.5 + 1.5 * kb + np.log2(1.0 + rng.random(nb) * (2.0 ** (slope * 1.5) - 1.0)) / slope
        bright.extend(zip(cl % 360.0, cb, mag, rng.uniform(0.0, 1.4, nb)))
    if bright:
        arr = np.array(bright)
        px, py, ok = project(arr[:, 0], arr[:, 1], l0, b0, fov, w, h)
        cols = np.array([star_color(bv) for bv in arr[ok, 3]])
        flux = 10.0 ** (-0.4 * (arr[ok, 2] - 10.0))
        splat(img, px[ok], py[ok], cols * (flux / pixel_deg2)[:, None], np.ones(ok.sum(), dtype=bool))
    return img


def equatorial(ra: float, dec: float) -> np.ndarray:
    r, d = math.radians(ra), math.radians(dec)
    return np.array([math.cos(d) * math.cos(r), math.cos(d) * math.sin(r), math.sin(d)])


def agx(x: np.ndarray) -> np.ndarray:
    """ゲームのトーンマップ (lib/post/tonemap.glsl の tonemapAgx、ルックなし)。ホワイトバランスの既定 (WHITE_BALANCE 6500) は
    D65 のままで何も掛けないので、ゲームの色は測色の線形 Rec.709 をこの AgX に通したもの。出力は 2.2 乗の表示の値"""
    v = np.maximum(x, 0.0) @ AGX_INSET.T
    v = np.clip(np.log2(np.maximum(v, 1e-10)), AGX_MIN_EV, AGX_MAX_EV)
    v = (v - AGX_MIN_EV) / (AGX_MAX_EV - AGX_MIN_EV)
    v2 = v * v
    v4 = v2 * v2
    v = np.clip(15.5 * v4 * v2 - 40.14 * v4 * v + 31.96 * v4 - 6.868 * v2 * v + 0.4298 * v2 + 0.1191 * v - 0.00232, 0.0, 1.0)
    return np.clip(v @ AGX_OUTSET.T, 0.0, 1.0)


def develop(s10: np.ndarray, exposure: float, airglow: bool = True) -> np.ndarray:
    """ゲームの写真と同じ露出の放射を AgX で表示に"""
    return agx((s10 + (AIRGLOW_S10 if airglow else 0.0)) * RADIANCE_PER_S10 * exposure)


def eye(s10: np.ndarray, scot: np.ndarray, airglow: bool = True) -> np.ndarray:
    """肉眼風: 暗所視の量を同じ暗所視の白の輝度に直し、色はほぼ灰にする (大気光は白の S/P とみなす)"""
    glow = AIRGLOW_S10 if airglow else np.zeros(3)
    total = s10 + glow
    y = total @ LUM
    y_eye = (scot + float(glow @ LUM) * EYE_WHITE_SP) / EYE_WHITE_SP
    gray = np.repeat(y_eye[..., None], 3, axis=-1)
    color = total * (y_eye / np.maximum(y, 1e-30))[..., None]
    return develop(gray * (1.0 - EYE_SATURATION) + color * EYE_SATURATION, EYE_EXPOSURE, airglow=False)


def save(path: Path, v: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((np.clip(v, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path)


def match_luminance(img: np.ndarray, target_lum: np.ndarray, weight: np.ndarray | None = None) -> np.ndarray:
    """img (線形) の輝度の順位を target の輝度の分布 (0〜1) に合わせる。色の比は img のまま"""
    y = img @ LUM
    order = np.argsort(y, axis=None)
    t_order = np.argsort(target_lum, axis=None)
    t_sorted = target_lum.ravel()[t_order]
    if weight is None:
        mapped = np.empty(y.size)
        mapped[order] = np.interp(np.linspace(0, 1, y.size), np.linspace(0, 1, t_sorted.size), t_sorted)
    else:
        cw = np.cumsum(weight.ravel()[order])
        cw /= cw[-1]
        ct = np.cumsum(weight.ravel()[t_order])
        ct /= ct[-1]
        mapped = np.empty(y.size)
        mapped[order] = np.interp(cw, ct, t_sorted)
    mapped = mapped.reshape(y.shape)
    return img * (mapped / np.maximum(y, 1e-30))[..., None]


def neutral_tint(img: np.ndarray) -> np.ndarray:
    """写真の処理と同じく、暗い空 (輝度の下 30 %) の色を灰にそろえる係数"""
    y = img @ LUM
    tint = np.median(img[y <= np.quantile(y, 0.3)], axis=0)
    return tint / float(tint @ LUM)


def srgb_to_linear(v: np.ndarray) -> np.ndarray:
    v = v / 255.0
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)


def blur(img: np.ndarray, sigma_px: float) -> np.ndarray:
    """ガウスのぼかし (FFT、端は繰り返し)"""
    h, w = img.shape[:2]
    ky = np.fft.fftfreq(h)[:, None]
    kx = np.fft.rfftfreq(w)[None, :]
    kern = np.exp(-2.0 * (math.pi * sigma_px) ** 2 * (kx * kx + ky * ky))
    if img.ndim == 3:
        return np.stack([np.fft.irfft2(np.fft.rfft2(img[..., c]) * kern, s=(h, w)) for c in range(img.shape[2])], axis=-1)
    return np.fft.irfft2(np.fft.rfft2(img) * kern, s=(h, w))


# 合格条件の数値


def profile_score(eso_lum: np.ndarray, ours_lum: np.ndarray, l: np.ndarray, b: np.ndarray) -> tuple[float, float, list[str]]:
    windows = {"中心 l-8..8": (-8, 8), "たて l20..35": (20, 35), "はくちょう l60..80": (60, 80), "カシオペヤ l100..140": (100, 140),
               "反中心 l170..190": (170, 190), "ほ l250..270": (-110, -90), "りゅうこつ l280..295": (-80, -65),
               "みなみじゅうじ l300..320": (-60, -40), "さそり l330..348": (-30, -12)}
    bs = [-30, -20, -15, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3, 5, 7, 10, 15, 20, 30]
    rl = (l + 180.0) % 360.0 - 180.0
    lat = b[:, 0]
    diffs, lines = [], []
    for name, (a, c) in windows.items():
        m = (rl[0] >= a) & (rl[0] <= c)
        rows = [int(np.argmin(np.abs(lat - v))) for v in bs]
        e = np.array([np.median(eso_lum[k, m]) for k in rows])
        o = np.array([np.median(ours_lum[k, m]) for k in rows])
        diffs.append(np.abs(e - o))
        lines.append(f"  {name}: ESO " + " ".join(f"{v:.3f}" for v in e) + "\n" + " " * (len(name) + 4) + "Ray " + " ".join(f"{v:.3f}" for v in o))
    d = np.array(diffs)
    high = [i for i, v in enumerate(bs) if abs(v) >= 10]
    return float(d.mean()), float(d[:, high].mean()), lines


def dust_position(eso_lum: np.ndarray, ours_lum: np.ndarray, b: np.ndarray, px_deg: float) -> float:
    """|b| < 15 の明るさを 1 度でならし、5 度のぼかしを引いた地図の相関"""
    def band(v):
        return blur(v, 1.0 / px_deg / 2.355) - blur(v, 5.0 / px_deg / 2.355)

    m = np.abs(b) < 15.0
    e, o = band(eso_lum)[m], band(ours_lum)[m]
    return float(np.corrcoef(e, o)[0, 1])


def box_of(view: str, dl: float, db: float, half_deg: float) -> tuple[slice, slice, float]:
    fov = VIEWS[view][2]
    f = (VIEW_H / 2) / math.tan(math.radians(fov / 2))
    cy = int(VIEW_H / 2 - f * math.tan(math.radians(db)))
    cx = int(VIEW_W / 2 - f * math.tan(math.radians(dl)))
    half = int(f * math.tan(math.radians(half_deg)))
    return slice(max(cy - half, 0), cy + half), slice(max(cx - half, 0), cx + half), f


def grain_stats(img: np.ndarray, view: str, dl: float, db: float) -> tuple[float, float]:
    """塵の統計: 箱の細かい揺れ (7 画素の中央値を引いた残りの MAD / 明るさ) と、星を除いた対数の明るさの 2D パワースペクトルの傾き (0.2〜3 度)"""
    from scipy.ndimage import median_filter

    ys, xs, f = box_of(view, dl, db, 3.0)
    box = img[ys, xs] @ LUM if img.ndim == 3 else img[ys, xs]
    base = median_filter(box, 7)
    rest = box - base
    mad = float(np.median(np.abs(rest - np.median(rest))) / max(np.mean(base), 1e-3))
    smooth = np.log(np.maximum(median_filter(box, 5), 1e-4))
    smooth -= smooth.mean()
    n = min(smooth.shape)
    smooth = smooth[:n, :n] * np.outer(np.hanning(n), np.hanning(n))
    power = np.abs(np.fft.fft2(smooth)) ** 2
    k = np.hypot(*np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n)))
    deg_per_px = math.degrees(1.0 / f)
    kdeg = k / deg_per_px
    sel = (kdeg >= 1.0 / 3.0) & (kdeg <= 1.0 / 0.2)
    slope = float(np.polyfit(np.log(kdeg[sel]), np.log(power[sel] + 1e-30), 1)[0])
    return mad, slope


EDGES = [0.03, 0.06, 0.12, 0.25, 0.5, 1.01]


def point_counts(gray: np.ndarray, view: str, dl: float, db: float, half_deg: float) -> np.ndarray:
    """9 画素の中央値からの高さの段ごとの点の数 (/ 平方度)"""
    from scipy.ndimage import maximum_filter, median_filter

    ys, xs, f = box_of(view, dl, db, half_deg)
    box = gray[max(ys.start - 3, 0):ys.stop + 3, max(xs.start - 3, 0):xs.stop + 3]
    rest = box - median_filter(box, 9)
    peaks = (rest == maximum_filter(rest, 3)) & (rest >= EDGES[0])
    peaks[:3, :] = peaks[-3:, :] = False
    peaks[:, :3] = peaks[:, -3:] = False
    area = ((ys.stop - ys.start) / f * 57.2958) * ((xs.stop - xs.start) / f * 57.2958)
    return np.histogram(rest[peaks], EDGES)[0] / area


def psf_sigma(gray: np.ndarray) -> float:
    """明るく孤立した点 (9 画素の中央値からの高さ 0.25 以上で、5 画素以内に同じ高さの点がない) の 2 次のモーメントから点像のガウスの σ (画素)"""
    from scipy.ndimage import maximum_filter, median_filter

    rest = gray - median_filter(gray, 9)
    peaks = (rest == maximum_filter(rest, 11)) & (rest >= 0.25)
    peaks[:6, :] = peaks[-6:, :] = False
    peaks[:, :6] = peaks[:, -6:] = False
    yy, xx = np.mgrid[-3:4, -3:4]
    sig = []
    for y, x in zip(*np.nonzero(peaks)):
        w = np.clip(rest[y - 3:y + 4, x - 3:x + 4], 0.0, None)
        m = w.sum()
        cy, cx = (w * yy).sum() / m, (w * xx).sum() / m
        sig.append(math.sqrt(max(((w * ((yy - cy) ** 2 + (xx - cx) ** 2)).sum() / m) / 2.0, 0.0)))
    return float(np.median(sig)) if sig else 1.0


def spearman(a: np.ndarray, b: np.ndarray) -> float:
    ra = np.argsort(np.argsort(a))
    rb = np.argsort(np.argsort(b))
    return float(np.corrcoef(ra, rb)[0, 1])


def angular(l: np.ndarray, b: np.ndarray, l0: float, b0: float) -> np.ndarray:
    lr, br, l0r, b0r = np.radians(l), np.radians(b), math.radians(l0), math.radians(b0)
    c = np.sin(br) * math.sin(b0r) + np.cos(br) * math.cos(b0r) * np.cos(lr - l0r)
    return np.degrees(np.arccos(np.clip(c, -1, 1)))


def color_checks(eso_lin: np.ndarray, ours: np.ndarray, l: np.ndarray, b: np.ndarray) -> list[str]:
    """色の合格条件 (1)〜(4)。どちらも線形で、R/G・B/G の比を比べる"""
    out = []

    def ratio(img, mask, a, c):
        return float(img[mask][:, a].sum() / max(img[mask][:, c].sum(), 1e-30))

    rl = (l + 180.0) % 360.0 - 180.0
    bulge = (np.abs(rl) <= 8) & (b <= -3) & (b >= -8)
    cyg = (rl >= 70) & (rl <= 80) & (b >= 0) & (b <= 5)
    res = []
    for img in (eso_lin, ours):
        res.append(ratio(img, bulge, 0, 1) - ratio(img, cyg, 0, 1))
    # (1) は物理の向き (古い星と赤化でバルジの方が赤い) を合格にする。ESO は Hα と現像の彩度ではくちょう座が赤紫に寄るので参考
    out.append(f"  (1) バルジの窓の R/G - はくちょう座の R/G: Ray {res[1]:+.3f} -> {'正 (合格)' if res[1] > 0 else '負 (不合格)'} (ESO {res[0]:+.3f}、参考)")
    for name, l0, b0, r in (("Barnard's Loop", 207.0, -17.0, 7.0), ("Gum", 258.0, -2.0, 18.0)):
        d = angular(l, b, l0, b0)
        inner = (d > r - 1.5) & (d < r)
        outer = (d > r + 1.0) & (d < r + 3.0)
        res = [ratio(img, inner, 0, 2) - ratio(img, outer, 0, 2) for img in (eso_lin, ours)]
        out.append(f"  (2) {name} の縁の R/B - 2 度外の輪: ESO {res[0]:+.3f} / Ray {res[1]:+.3f} -> {'同じ符号' if res[0] * res[1] > 0 else '符号が違う'}")
    if not MAP_REDUCED.exists():
        out.append("  (3) 塵の地図がないので雲の縁を取れない")
        cloud_av = None
    else:
        # 雲の縁と外は、塵の地図の CLOUD_DEPTH_PC までの A_V (雲の距離の塵だけ) で決める。模型や表によらない固定の領域なので、
        # 版を変えても ESO の値が同じになる (表の τ で決めると、遠くの塵の模型を変えるたびに ESO の領域も動いた)
        reduced = np.load(MAP_REDUCED)
        k = int(np.argmin(np.abs(reduced["edges"] - CLOUD_DEPTH_PC)))
        cloud_av = table.sample(reduced["a"][..., k].astype(np.float64), l, b)
    # 中心と半径は、地図の 250 pc までの A_V 1 以上の重心 (へびつかい座 ρ 354.1, +16.9、パイプ星雲は鉢 1, +4 と柄 357, +7 の中ほど)
    for name, l0, b0 in (("へびつかい座 ρ", 354.0, 17.0), ("パイプ星雲", 358.5, 5.5)):
        if cloud_av is None:
            break
        # 4 度以内の A_V の分布の位置で、縁は 50〜80 %、外は下の 25 %
        d = angular(l, b, l0, b0)
        near = d < 4.0
        q = np.quantile(cloud_av[near], [0.25, 0.5, 0.8])
        edge = near & (cloud_av > q[1]) & (cloud_av < q[2])
        outside = near & (cloud_av < q[0])
        if edge.sum() < 5 or outside.sum() < 5:
            out.append(f"  (3) {name}: 表の τ で縁を取れない (縁 {edge.sum()}、外 {outside.sum()} 画素)")
            continue
        res = [ratio(img, edge, 0, 1) - ratio(img, outside, 0, 1) for img in (eso_lin, ours)]
        out.append(f"  (3) {name} の縁の R/G - 外: ESO {res[0]:+.3f} / Ray {res[1]:+.3f} -> {'同じ符号' if res[0] * res[1] > 0 else '符号が違う'}")
    # (4) 帯の 1 度ごとの R/G と B/G の順位相関
    px = 360.0 / l.shape[1]
    n = max(int(round(1.0 / px)), 1)
    m = np.abs(b[:, 0]) < 20.0
    rows = np.nonzero(m)[0]
    rows = rows[: len(rows) // n * n]

    def binned(img, a, c):
        v = img[rows][:, : img.shape[1] // n * n]
        num = v[..., a].reshape(len(rows) // n, n, -1, n).sum(axis=(1, 3))
        den = v[..., c].reshape(len(rows) // n, n, -1, n).sum(axis=(1, 3))
        return (num / np.maximum(den, 1e-30)).ravel()

    rg = spearman(binned(eso_lin, 0, 1), binned(ours, 0, 1))
    bg = spearman(binned(eso_lin, 2, 1), binned(ours, 2, 1))
    out.append(f"  (4) |b|<20 の 1 度ごとの順位相関: R/G {rg:.2f}、B/G {bg:.2f} (合格 0.5 以上)")
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--tables", type=Path, default=CACHE / "milky_way" / "table")
    ap.add_argument("--out", type=Path, default=OUT)
    ap.add_argument("--no-eso", action="store_true", help="ESO の写真との比べをしない")
    args = ap.parse_args()
    high, star, meta = load_tables(args.tables)
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(SEED)
    report: list[str] = []
    eso = None if args.no_eso else fetch_eso()

    # 全天 (点なし、帯の光は面)
    l, b = allsky_lb(ALLSKY_W, ALLSKY_H)
    sky, _, sky_scot = surface_radiance(high, star, meta, l, b, math.radians(360.0 / ALLSKY_W), points=False)
    save(out / "allsky_ray_eye.png", eye(sky, sky_scot))
    for tag, e in EXPOSURES.items():
        save(out / f"allsky_ray_{tag}.png", develop(sky, e))
    if eso is not None:
        eso_small = eso_lookup(eso, *allsky_lb(ALLSKY_W * 4, ALLSKY_H * 4)).astype(np.float64)
        eso_lin4 = srgb_to_linear(eso_small)
        eso_lum4 = (eso_small / 255.0) @ LUM
        # 4x4 の中央値で星を外す
        eso_lum = np.median(eso_lum4.reshape(ALLSKY_H, 4, ALLSKY_W, 4).transpose(0, 2, 1, 3).reshape(ALLSKY_H, ALLSKY_W, 16), axis=-1)
        eso_lin = np.median(eso_lin4.reshape(ALLSKY_H, 4, ALLSKY_W, 4, 3).transpose(0, 2, 1, 3, 4).reshape(ALLSKY_H, ALLSKY_W, 16, 3), axis=2)
        # 比べは大気光を足さない (写真は空の背景を引いてから伸ばしているので)。Ray の色は測色のまま (暗い空を灰にそろえると、
        # 高銀緯の星の光が赤いので全体が青くなる)。色の合格条件は比の符号と順位なので、そろえ方に依らない
        weight = np.cos(np.radians(b))
        tint = np.ones(3)
        ours = match_luminance(sky, eso_lum, weight)
        save(out / "allsky_eso.png", eso_small[::4, ::4] / 255.0)
        save(out / "allsky_ray_matched.png", ours)
        ours_game = match_luminance(develop(sky, EXPOSURES["15s"], airglow=False), eso_lum, weight)
        sheet = np.concatenate([eso_small[::4, ::4] / 255.0, np.clip(ours, 0, 1), np.clip(ours_game, 0, 1)], axis=0)
        save(out / "sheet_allsky.png", sheet)
        mean, high_b, lines = profile_score(eso_lum, ours @ LUM, l, b)
        report.append(f"== 銀緯の輪郭 (9 つの銀経の窓 x 19 の銀緯の中央値、順位合わせ): 平均の差 {mean:.4f}、|b| 10 度以上 {high_b:.4f} "
                      f"(合格 0.030 / 0.014 以下) ==")
        report.extend(lines)
        corr = dust_position(eso_lum, ours @ LUM, b, 360.0 / ALLSKY_W)
        report.append(f"== 塵の位置 (|b|<15、1 度でならして 5 度のぼかしを引いた地図の相関): {corr:.3f} (合格 0.6 以上) ==")
        eso_tint = neutral_tint(eso_lin)
        report.append("== 色 (線形、暗い空を灰にそろえた比) ==")
        report.extend(color_checks(eso_lin / eso_tint, sky / tint, l, b))

    # 主な向き
    from scipy.ndimage import gaussian_filter

    grain_rows, point_rows, psf_sigmas = [], [], []
    for name, (l0, b0, fov) in VIEWS.items():
        vl, vb, pixel = view_lb(l0, b0, fov, VIEW_W, VIEW_H)
        surface, p, scot = surface_radiance(high, star, meta, vl, vb, pixel, points=True)
        pts = star_points(star, meta, vl, vb, l0, b0, fov, rng)
        img = surface + pts
        # 点の暗所視は代表の星の色の S/P (生成ツールの連続光の当てはめの定数項) で
        scot = scot + (pts @ LUM) * meta["scotopic_fit"]["star"][0]
        for tag, e in EXPOSURES.items():
            save(out / f"{name}_ray_{tag}.png", develop(img, e))
            save(out / f"{name}_ray_{tag}_noairglow.png", develop(img, e, airglow=False))
        save(out / f"{name}_ray_eye.png", eye(img, scot))
        save(out / f"{name}_ray_eye_noairglow.png", eye(img, scot, airglow=False))
        if eso is None:
            continue
        ref = eso_lookup(eso, vl, vb)
        matched = match_luminance(img, (ref / 255.0) @ LUM)
        # ゲームの色 (既定のホワイトバランスと AgX) で表示した 15 秒 (大気光なし) の輝度を、ESO の表示の輝度の順位に合わせる
        game = develop(img, EXPOSURES["15s"], airglow=False)
        game_matched = match_luminance(game, (ref / 255.0) @ LUM)
        save(out / f"{name}_eso.png", ref / 255.0)
        save(out / f"{name}_ray_matched.png", matched)
        save(out / f"{name}_ray_matched_game.png", game_matched)
        row = [ref / 255.0, np.clip(matched, 0, 1), np.clip(game_matched, 0, 1),
               develop(img, EXPOSURES["15s"]), develop(img, EXPOSURES["15s"], airglow=False), eye(img, scot, airglow=False)]
        save(out / f"sheet_{name}.png", np.concatenate([np.concatenate(row[:3], axis=1), np.concatenate(row[3:], axis=1)], axis=0))
        exposures = [develop(img, e, airglow=glow) for glow in (True, False) for e in EXPOSURES.values()]
        save(out / f"sheet_{name}_exposures.png", np.concatenate([np.concatenate(exposures[:3], axis=1), np.concatenate(exposures[3:], axis=1)], axis=0))
        gray_e, gray_r = (ref / 255.0) @ LUM, matched @ LUM
        # 写真の点像の太さに合わせて Ray をぼかしてから順位を合わせた版 (点の数の差が星の数か点像の形かを分ける)
        sigma = psf_sigma(gray_e)
        psf_sigmas.append(sigma)
        gray_rb = match_luminance(np.stack([gaussian_filter(img[..., c], sigma) for c in range(3)], axis=-1), gray_e) @ LUM
        for box_name, view, dl, db in (("center 帯 b-5", "center", 0.0, -5.0), ("center 帯 b+6", "center", 0.0, 6.0),
                                       ("cygnus 帯 b+1", "cygnus", 0.0, -1.0), ("carina 帯", "carina", 0.0, 0.0),
                                       ("anticenter 帯", "anticenter", 0.0, 0.0)):
            if view == name:
                me, se = grain_stats(gray_e, view, dl, db)
                mr, sr = grain_stats(gray_r, view, dl, db)
                mb, sb_ = grain_stats(gray_rb, view, dl, db)
                grain_rows.append(f"  {box_name}: MAD/明るさ ESO {me:.3f} / Ray {mr:.3f} (比 {mr / max(me, 1e-9):.2f})、"
                                  f"傾き ESO {se:.2f} / Ray {sr:.2f} (差 {sr - se:+.2f})。写真の点像でぼかした Ray: MAD 比 "
                                  f"{mb / max(me, 1e-9):.2f}、傾きの差 {sb_ - se:+.2f}")
        for box_name, view, dl, db, half in (("center 帯 b-5", "center", 0.0, -5.0, 4.0), ("cygnus 帯 b+1", "cygnus", 0.0, -1.0, 4.0),
                                             ("carina 帯", "carina", 0.0, 0.0, 4.0), ("anticenter 帯", "anticenter", 0.0, 0.0, 4.0),
                                             ("center 外 b-20", "center", 0.0, -20.0, 4.0), ("sgr 20 度 帯 b-5", "sgr_zoom", 0.0, -3.0, 1.5),
                                             ("パイプ星雲の中", "center", 3.0, 6.0, 1.0), ("パイプ星雲の外", "center", 3.0, 12.0, 1.0),
                                             ("コールサックの中", "carina", -14.0, -0.5, 1.0), ("コールサックの外", "carina", -14.0, -6.0, 1.0)):
            if view == name:
                ce, cr = point_counts(gray_e, view, dl, db, half), point_counts(gray_r, view, dl, db, half)
                cb = point_counts(gray_rb, view, dl, db, half)
                ratio = np.where(ce > 0, cr / np.maximum(ce, 1e-9), np.nan)
                ratio_b = np.where(ce > 0, cb / np.maximum(ce, 1e-9), np.nan)
                # 箱の中心の表の帯ごとの件数と Allen の件数 (経度の平均、同じ銀緯) の比 (log10)
                ys, xs, _ = box_of(view, dl, db, half)
                cl, cbb = float(vl[(ys.start + ys.stop) // 2, (xs.start + xs.stop) // 2]), float(vb[(ys.start + ys.stop) // 2, (xs.start + xs.stop) // 2])
                table_n = np.array([float(table.sample(star["band_n"][k], cl, cbb)) for k in range(table.BANDS)])
                allen = allen_band_counts(abs(cbb))
                point_rows.append((box_name, ce, cr, ratio, cb, ratio_b, np.log10(np.maximum(table_n, 1e-9) / allen)))
    if grain_rows:
        report.append("== 塵の統計 (塵の後の画像、帯の 5 つの窓): 合格は MAD の比 0.8〜1.25、傾きの差 ±0.3 ==")
        report.extend(grain_rows)
    if point_rows:
        report.append("== 星の粒 (9 画素の中央値からの高さの段 " + " ".join(f"{a:.2f}-{c:.2f}" for a, c in zip(EDGES, EDGES[1:])) + "、/ 平方度) ==")
        report.append(f"  (Ray は今の点像。「ぼかし」は写真の点像 (σ {np.median(psf_sigmas):.2f} 画素) に合わせてぼかした Ray。"
                      "「表/Allen」は箱の中心の表の 6 帯の件数と Allen の同じ銀緯の件数の比 (log10、6.5〜15.5 等の順))")
        for box_name, ce, cr, ratio, cb, ratio_b, vs_allen in point_rows:
            report.append(f"  {box_name:16} ESO " + " ".join(f"{v:7.1f}" for v in ce) + " | Ray " + " ".join(f"{v:7.1f}" for v in cr)
                          + " | 比 " + " ".join("   -" if np.isnan(v) else f"{v:4.2f}" for v in ratio))
            report.append(f"  {'':16} ぼかし " + " ".join(f"{v:7.1f}" for v in cb) + " | 比 "
                          + " ".join("   -" if np.isnan(v) else f"{v:4.2f}" for v in ratio_b)
                          + " | 表/Allen " + " ".join(f"{v:+.2f}" for v in vs_allen))
        rows = {r[0]: r[:4] for r in point_rows}
        for cloud in ("パイプ星雲", "コールサック"):
            inside, outside = rows.get(f"{cloud}の中"), rows.get(f"{cloud}の外")
            if inside and outside:
                re = inside[1].sum() / max(outside[1].sum(), 1e-9)
                rr = inside[2].sum() / max(outside[2].sum(), 1e-9)
                report.append(f"  {cloud} の中 / 外 の点の数: ESO {re:.2f} / Ray {rr:.2f} (比 {rr / max(re, 1e-9):.2f}、合格 1/1.5〜1.5)")
    text = "\n".join(report)
    (out / "metrics.txt").write_text(text + "\n", encoding="utf-8")
    print(text)
    print(f"画像: {out}")


if __name__ == "__main__":
    main()
