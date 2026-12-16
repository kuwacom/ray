"""
天の川の空の表 (milky_way.dat と milky_way_stars.dat、Iris の customTexture で読む RGBA8 の生データ) を、銀河の 3D の模型を太陽から
視線積分して作る。表の並びと符号化は tools/lib/milky_way_table.py

模型 (値と出典は tools/milky_way/model.toml と sources.csv):
- 星: 薄い円盤・厚い円盤 (Jurić et al. 2008)、腕の若い星 (Reid et al. 2019 の対数螺旋)、箱型のバルジ (Dwek et al. 1995 の形) と長い棒
  (Wegg et al. 2015)。光度関数は Bahcall & Soneira (1980) の円盤の式を種族で分け、正規化は Allen (1973) の星数に合わせる
- 色: 絶対等級ごとの主系列と巨星の温度の黒体を CIE 1931 (Wyman et al. 2013 の近似) で線形 Rec.709 に、暗所視は桿体の吸収の近似
- 塵: 1.25 kpc までは Edenhofer et al. (2024) の 3D の地図 (取得してキャッシュに縮める。CC BY 4.0)、より遠くは Drimmel & Spergel (2001) の
  塵の円盤に対数正規の揺らぎ。赤化は Cardelli, Clayton & Mathis (1989) の R_V 3.1
- 輝線: 名のある HII 領域と殻 (tools/milky_way/hii_regions.csv、case B) と拡散した電離ガス (WIM、Hill et al. 2008 の規格化)。
  Hα・[NII]・[SII] (赤の群) と Hβ・[OIII] (青緑の群) をそれぞれの波長の塵で減らす
- 6.5 等より明るい星は実在の星の表が持つので面光に入れない。6.5〜15.5 等の 6 帯の見かけの件数と光量は面光と同じ積分から作る
- 距離の 2 層: 方向ごとに分け目 s* を選び、手前の層の光 F と、分け目の手前の塵 τ_mid の前の奥の層の光 B0 を持つ
  (表より細かい塵の細部を、実行時に τ_mid に掛けて奥の光にだけ効かせるため)

使い方:
  uv run tools/gen_milky_way.py                              表を書く (既定は tools/.cache/milky_way/table/)
  uv run tools/gen_milky_way.py --stats                      検証の数値も出す
  uv run tools/gen_milky_way.py --check                      書いた表が今の入力から作ったものか
  uv run --group milky-way tools/gen_milky_way.py --fetch-map   Edenhofer の地図を取得して縮める (初回だけ、約 3.3 GB)
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import math
import os
import re
import time
import tomllib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from gen_star_catalog import CMF, LAMBDA, STAR_COUNT_LATITUDES, STAR_COUNT_LOG_N, XYZ_TO_SRGB
from lib import milky_way_table as table
from lib.paths import CACHE, ROOT

INPUT_DIR = ROOT / "tools" / "milky_way"
MODEL_TOML = INPUT_DIR / "model.toml"
HII_CSV = INPUT_DIR / "hii_regions.csv"
DEEP_SKY_CSV = ROOT / "tools" / "deep_sky.csv"
CACHE_DIR = CACHE / "milky_way"
OUT_DIR = ROOT / "shaders" / "textures"
# 表の入力の要約と、シェーダーの定数に写す値 (--check とプレビューが読む)。配布の表の隣に置かないよう tools 側に書く
META_JSON = INPUT_DIR / "table.json"
SHADER = ROOT / "shaders" / "lib" / "sky" / "milky_way.glsl"
MAP_URL = "https://zenodo.org/api/records/10658339/files/mean_and_std_healpix.fits/content"
MAP_FITS = CACHE_DIR / "mean_and_std_healpix.fits"
MAP_REDUCED = CACHE_DIR / "edenhofer_reduced.npz"
# 同じ配布の補助の地図 (データを減らして 2 kpc まで)。1.25〜2 kpc の塵を延ばすのに使う (model.toml の dust.extend_map_2kpc)
MAP2_URL = "https://zenodo.org/api/records/10658339/files/validation_with_less_data_but_2kpc_mean_and_std_healpix.fits/content"
MAP2_FITS = CACHE_DIR / "validation_with_less_data_but_2kpc_mean_and_std_healpix.fits"
MAP2_REDUCED = CACHE_DIR / "edenhofer_2kpc_reduced.npz"
MAP2_EDGE_PC = 2000.0
# Dharmawardena et al. (2024) の 2.8 kpc までの地図 (l 0.41 度 x b 約 0.42 度 x d 1.7 pc の格子の累積の A_0 (550 nm))。
# 2 kpc より先の増分だけを使う (model.toml の dust.extend_map_dharmawardena)
DHARMA_URL = "https://zenodo.org/api/records/11448780/files/{}/content"
DHARMA_FILES = ("Ext_Median_lbd.pkl.npy", "lbdGrid_l_bounds.pkl.npy", "lbdGrid_b_bounds.pkl.npy", "lbdGrid_d_bounds.pkl.npy")
DHARMA_PREFIX = "dharma_"
DHARMA_REDUCED = CACHE_DIR / "dharmawardena_reduced.npz"
DHARMA_EDGE_PC = 2790.0
VERSION = 1

DEG2_PER_SR = (180.0 / math.pi) ** 2
# 1 sr あたりの V 0 等の光 (の数) を S10 (V 10 等を 1 平方度に) に
S10_PER_FLUX_SR = 1e4 / DEG2_PER_SR
# 1 S10 の輝度 (V 0 等の照度 2.54e-6 lx を 1e-4 倍して 1 平方度に広げた値、cd/m2)
S10_CD_M2 = 2.54e-6 * 1e-4 / math.radians(1.0) ** 2
A_PER_TAU = 2.5 / math.log(10.0)
# 距離の格子 (pc): 地図の端 MAP_EDGE_PC を格子の境界に置き、両側を同じ比の対数の刻みにする
S_MIN, S_MAX = 2.0, 30000.0
MAP_START_PC, MAP_EDGE_PC = 69.0, 1250.0
S_STEPS = 256
# 光度関数の絶対等級の格子
M_MIN, M_MAX, M_STEP = -9.0, 20.0, 0.02
# 分け目の候補 (pc)
SPLIT_CANDIDATES = np.geomspace(40.0, 8000.0, 20)
SPLIT_TEST_GAINS = (0.5, 2.0)
# 模型の塵に足す揺らぎの距離の殻 (pc)
FAR_SHELLS = (MAP_EDGE_PC, 2500.0, 5000.0, 10000.0, S_MAX)
# 揺らぎの場の細かさ (地図の標本の間隔、度)
FIELD_FINEST_DEG = 14.0 / 60.0
SEED = 0x4D57
SCOTOPIC_PEAK_NM = 507.0
SCOTOPIC_OBSERVER_AGE = 20.0
SCOTOPIC_PER_PHOTOPIC = 1700.0 / 683.0
# 輝線の波長 (nm)。群の中の比: [NII] 6548 = 6583 / 3、[SII] 6716 : 6731 = 1.4 : 1、[OIII] 4959 = 5007 / 3 (エネルギー)
LINE_HA, LINE_HB = 656.28, 486.13
RED_LINES = ((656.28, "ha", 1.0), (658.35, "nii", 1.0), (654.80, "nii", 1.0 / 3.0), (671.65, "sii", 1.4 / 2.4), (673.08, "sii", 1.0 / 2.4))
BLUE_LINES = ((486.13, "hb", 1.0), (500.68, "oiii", 1.0), (495.89, "oiii", 1.0 / 3.0))
# 1 R の放射輝度 (W m^-2 sr^-1) は 1e10 / (4π) 光子 s^-1 m^-2 sr^-1 に光子のエネルギーを掛けたもの
RAYLEIGH_PHOTONS = 1e10 / (4.0 * math.pi)
HC = 6.62607e-34 * 2.99792458e8
# 塵の色の効きを求める連続光の基準の温度 (K、天の川の積分光の代表)
DUST_REFERENCE_K = 4500.0
# 光度関数と密度を分ける種族
POPULATIONS = ("young", "thin_bright", "thin", "old")


def load_model() -> dict:
    """model.toml の値 (value の入れ子を外したもの)"""
    raw = tomllib.loads(MODEL_TOML.read_text(encoding="utf-8"))

    def strip(v):
        if isinstance(v, dict):
            return v["value"] if "value" in v else {k: strip(x) for k, x in v.items()}
        if isinstance(v, list) and v and isinstance(v[0], dict):
            return [strip(x) for x in v]
        return v

    return strip(raw)


def distance_grid() -> np.ndarray:
    """距離の格子の境界 (pc)。MAP_EDGE_PC がちょうど境界になる"""
    ratio = (S_MAX / S_MIN) ** (1.0 / S_STEPS)
    near = int(round(math.log(MAP_EDGE_PC / S_MIN) / math.log(ratio)))
    return np.concatenate([np.geomspace(S_MIN, MAP_EDGE_PC, near + 1), np.geomspace(MAP_EDGE_PC, S_MAX, S_STEPS - near + 1)[1:]])


# 色と塵


def scotopic_response(lam: np.ndarray) -> np.ndarray:
    # 可視域の暗所視を桿体の A1 色素の α 帯で近似する (Govardovskii et al. 2000, doi:10.1017/S0952523800174036)
    x = SCOTOPIC_PEAK_NM / lam
    a = 0.8795 + 0.0459 * math.exp(-(SCOTOPIC_PEAK_NM - 300.0) ** 2 / 11940.0)
    pigment = 1.0 / (np.exp(69.7 * (a - x)) + np.exp(28.0 * (0.922 - x)) + np.exp(-14.9 * (1.104 - x)) + 0.674)
    # 桿体までの短波長の減衰を含める (van de Kraats & van Norren 2007、CIE 203:2012 正誤表の式 4)
    media_nm = np.minimum(lam, 700.0)
    age_sq = SCOTOPIC_OBSERVER_AGE ** 2
    density = (
        (0.15 + 0.000031 * age_sq) * (400.0 / media_nm) ** 4
        + 14.19 * 10.68 * np.exp(-(0.057 * (media_nm - 273.0)) ** 2)
        + (1.05 - 0.000063 * age_sq) * 2.13 * np.exp(-(0.029 * (media_nm - 370.0)) ** 2)
        + (0.059 + 0.000186 * age_sq) * 11.95 * np.exp(-(0.021 * (media_nm - 325.0)) ** 2)
        + (0.016 + 0.000132 * age_sq) * 1.43 * np.exp(-(0.008 * (media_nm - 325.0)) ** 2)
        + 0.06
    )
    return pigment * 10.0 ** -density


SCOTOPIC_RESPONSE_PEAK = scotopic_response(LAMBDA).max()


def scotopic(lam: np.ndarray) -> np.ndarray:
    return scotopic_response(lam) / SCOTOPIC_RESPONSE_PEAK


SCOT = scotopic(LAMBDA)


def ccm(lam_nm: np.ndarray, r_v: float) -> np.ndarray:
    """Cardelli, Clayton & Mathis (1989) の可視と近赤外の A_λ / A_V"""
    x = 1000.0 / np.asarray(lam_nm, dtype=np.float64)
    y = x - 1.82
    a = 1 + 0.17699 * y - 0.50447 * y ** 2 - 0.02427 * y ** 3 + 0.72085 * y ** 4 + 0.01979 * y ** 5 - 0.77530 * y ** 6 + 0.32999 * y ** 7
    b = 1.41338 * y + 2.28305 * y ** 2 + 1.07233 * y ** 3 - 5.38434 * y ** 4 - 0.62251 * y ** 5 + 5.30260 * y ** 6 - 2.09002 * y ** 7
    opt = a + b / r_v
    xi = np.clip(x, 0.3, 1.1)
    ir = (0.574 - 0.527 / r_v) * xi ** 1.61
    return np.where(x < 1.1, ir, opt)


def rgbs(spectrum: np.ndarray) -> np.ndarray:
    """1 nm ごとのスペクトルを (R, G, B, S, Y) に (線形 Rec.709、S は暗所視の量を明所視と同じ単位にしたもの)"""
    xyz = CMF.T @ spectrum
    rgb = XYZ_TO_SRGB @ xyz
    return np.array([*rgb, SCOTOPIC_PER_PHOTOPIC * float(SCOT @ spectrum), xyz[1]])


def planck(t: float) -> np.ndarray:
    lam = LAMBDA * 1e-9
    return 1.0 / (lam ** 5 * (np.exp(1.4388e-2 / (lam * t)) - 1.0))


def star_rgbs(t: float) -> np.ndarray:
    """温度 t の黒体の (R, G, B, S) (明所視 Y を 1)"""
    v = rgbs(planck(t))
    return v[:4] / v[4]


def dust_channels(r_v: float) -> np.ndarray:
    """(R, G, B, S) の実効の A_ch / A_V。基準の温度の黒体を τ_V 1 で減らしたときの比から"""
    s = planck(DUST_REFERENCE_K)
    k = ccm(LAMBDA, r_v)
    a = rgbs(s)[:4]
    b = rgbs(s * np.exp(-k))[:4]
    return -np.log(b / a)


def line_rgbs(lam: float) -> np.ndarray:
    """エネルギー 1 の線の (R, G, B, S) / Y。RGB は負を 0 に切ってから明所視の Y を保つように縮める"""
    c = np.array([np.interp(lam, LAMBDA, CMF[:, i]) for i in range(3)])
    rgb = np.clip(XYZ_TO_SRGB @ c, 0.0, None)
    rgb *= c[1] / float(table.luminance(rgb))
    s = SCOTOPIC_PER_PHOTOPIC * float(scotopic(np.array([lam]))[0])
    return np.array([*rgb, s]) / c[1]


def rayleigh_s10(lam: float) -> float:
    """1 R の線の明所視の輝度 (S10)"""
    radiance = RAYLEIGH_PHOTONS * HC / (lam * 1e-9)
    y = float(np.interp(lam, LAMBDA, CMF[:, 1]))
    return 683.0 * y * radiance / S10_CD_M2


def line_groups(nii: float, sii: float, oiii: float, balmer: float) -> tuple[np.ndarray, np.ndarray]:
    """Hα 1 R あたりの赤の群と青緑の群の (R, G, B, S) (S10)。比はエネルギーで、Rayleigh は Hα の光子の数"""
    ratio = {"ha": 1.0, "nii": nii, "sii": sii, "hb": 1.0 / balmer, "oiii": oiii / balmer}

    def group(lines):
        total = np.zeros(4)
        for lam, key, share in lines:
            # エネルギーの比を、その線の光子の Rayleigh に直す (光子の数はエネルギー x 波長に比例)
            r = ratio[key] * share * lam / LINE_HA
            total += r * rayleigh_s10(lam) * line_rgbs(lam)
        return total

    return group(RED_LINES), group(BLUE_LINES)


# 光度関数


def luminosity_functions(p: dict) -> dict:
    """種族 (POPULATIONS) ごとの累積の数と光。M の格子で C[i] = M_i より明るい星の数 (pc^-3)、
    L[i, ch] = その光 (V 0 等を 10 pc に置いた数、ch は Y=V, R, G, B, S)"""
    lf, ms = p["luminosity_function"], p["main_sequence"]
    m = np.arange(M_MIN, M_MAX + 1e-9, M_STEP)
    mid = m[:-1] + 0.5 * M_STEP

    def phi_bs(x):
        delta = 1.0 / lf["inv_delta"]
        v = lf["n_star"] * 10.0 ** (lf["beta"] * x) / (1.0 + 10.0 ** (-(lf["alpha"] - lf["beta"]) * delta * (x - lf["m_star"]))) ** lf["inv_delta"]
        vc = lf["n_star"] * 10.0 ** (lf["beta"] * lf["m_c"]) / (1.0 + 10.0 ** (-(lf["alpha"] - lf["beta"]) * delta * (lf["m_c"] - lf["m_star"]))) ** lf["inv_delta"]
        v = np.where(x > lf["m_c"], vc, v)
        return np.where((x >= lf["m_bright"]) & (x <= lf["m_faint"]), v, 0.0) * lf["scale"]

    phi = phi_bs(mid)
    yd = p["young_disk"]
    w_y = np.clip((yd["young_faint_mag"] - mid) / (yd["young_faint_mag"] - yd["young_bright_mag"]), 0.0, 1.0)
    f_g = lf["giant_fraction"] * np.clip((lf["giant_faint_mag"] - mid) / (lf["giant_faint_mag"] - lf["giant_bright_mag"]), 0.0, 1.0)
    thick = p["thick_disk"]["local_ratio"]
    t_dwarf = np.exp(np.interp(mid, ms["m_v"], np.log(ms["teff_k"])))
    dwarf = np.array([star_rgbs(t) for t in t_dwarf])
    giant = star_rgbs(lf["giant_temperature_k"])
    old_dwarf = (mid >= lf["old_turnoff_mag"]).astype(float)
    td = p["thin_disk"]
    faint = np.clip((mid - td["bright_mag"]) / (td["faint_mag"] - td["bright_mag"]), 0.0, 1.0)
    # 巨星を薄い円盤の高さの層へ移すと、銀極と銀緯 30 度の明るい帯の数が Allen より 0.2 dex 多くなった (b 0 の多さは変わらない) ので、
    # 巨星も絶対等級で決まる低い層に残す (BS80 の高さを等級で決める形のまま)
    pops = {
        "young": (phi * w_y, np.zeros_like(mid)),
        "thin_bright": (phi * (1.0 - w_y) * (1.0 - faint) / (1.0 + thick), f_g),
        "thin": (phi * (1.0 - w_y) * faint / (1.0 + thick), f_g),
        # 古い種族は折れ曲がりより明るい主系列星を持たない (巨星だけ残す)
        "old": (phi * (f_g + (1.0 - f_g) * old_dwarf) / (1.0 + thick), np.where(old_dwarf > 0, f_g, 1.0)),
    }
    out = {"m": m}
    for name, (density, giants) in pops.items():
        color = (1.0 - giants)[:, None] * dwarf + giants[:, None] * giant
        light = density * 10.0 ** (-0.4 * mid)
        ch = np.concatenate([light[:, None], light[:, None] * color], axis=1)
        out[name] = (np.concatenate([[0.0], np.cumsum(density * M_STEP)]),
                     np.concatenate([np.zeros((1, 5)), np.cumsum(ch * M_STEP, axis=0)]))
    return out


def lookup(x: np.ndarray, tab: np.ndarray) -> np.ndarray:
    """累積の表 tab (M の格子、[成分]) を絶対等級の上限 x で線形に引く"""
    pos = np.clip((x - np.float32(M_MIN)) * np.float32(1.0 / M_STEP), 0.0, len(tab) - 1.001)
    i = pos.astype(np.int32)
    f = pos - i
    if tab.ndim == 2:
        f = f[..., None]
    return tab[i] * (1.0 - f) + tab[i + 1] * f


# 星と塵の 3D の密度


def disk_integral(length: float, height: float, r0: float, z_sun: float) -> float:
    """太陽の位置で 1 に正規化した指数円盤の体積の積分 (pc^3)"""
    return math.exp(r0 / length) * math.exp(z_sun / height) * 2.0 * math.pi * length ** 2 * 2.0 * height


def bar_frame(x: np.ndarray, y: np.ndarray, r0: float, angle_deg: float) -> tuple[np.ndarray, np.ndarray]:
    """太陽から見た (x: 銀河中心の向き、y: 銀経 90 度の向き) を棒の長軸 (近い端が銀経の正の側) と短軸の座標に"""
    a = math.radians(angle_deg)
    px, py = x - r0, y
    return -px * math.cos(a) + py * math.sin(a), px * math.sin(a) + py * math.cos(a)


def bulge_shape(xb: np.ndarray, yb: np.ndarray, z: np.ndarray, bar: dict) -> np.ndarray:
    rs4 = ((xb / bar["bulge_x0_pc"]) ** 2 + (yb / bar["bulge_y0_pc"]) ** 2) ** 2 + (z / bar["bulge_z0_pc"]) ** 4
    return np.exp(-0.5 * np.sqrt(rs4))


def long_bar_shape(xb: np.ndarray, yb: np.ndarray, z: np.ndarray, bar: dict) -> np.ndarray:
    half = bar["long_bar_half_length_pc"]
    # 長軸の向きは半長までほぼ平らで、端で滑らかに落とす (半長の 10 % の幅)
    along = 1.0 / (1.0 + np.exp((np.abs(xb) - half) / (0.1 * half)))
    return along * np.exp(-0.5 * (yb / bar["long_bar_width_pc"]) ** 2) * np.exp(-np.abs(z) / bar["long_bar_scale_height_pc"])


def bar_norms(p: dict) -> tuple[float, float]:
    """バルジと長い棒の密度の倍率 (太陽の位置の薄い円盤を 1 とした数の密度)。質量の比を円盤の体積の積分に掛ける"""
    sun, bar = p["sun"], p["bar"]
    thin, thick = p["thin_disk"], p["thick_disk"]
    disk = disk_integral(thin["scale_length_pc"], thin["scale_height_pc"], sun["r0_pc"], sun["z_old_pc"]) + thick["local_ratio"] * disk_integral(
        thick["scale_length_pc"], thick["scale_height_pc"], sun["r0_pc"], sun["z_old_pc"])
    g = np.linspace(-6000.0, 6000.0, 241)
    gz = np.linspace(-3000.0, 3000.0, 121)
    xb, yb, z = np.meshgrid(g, g, gz, indexing="ij")
    cell = (g[1] - g[0]) ** 2 * (gz[1] - gz[0])
    bulge = float(bulge_shape(xb, yb, z, bar).sum() * cell)
    long_bar = float(long_bar_shape(xb, yb, z, bar).sum() * cell)
    return bar["bulge_mass"] / bar["disk_mass"] * disk / bulge, bar["long_bar_mass"] / bar["disk_mass"] * disk / long_bar


def arm_strength(r_pc: np.ndarray, beta_deg: np.ndarray, p: dict) -> np.ndarray:
    """腕の芯からの距離のガウスの和 (0〜1)"""
    yd, r0 = p["young_disk"], p["sun"]["r0_pc"]
    width = np.maximum(yd["width_at_r0_pc"] + yd["width_slope_pc_per_kpc"] * (r_pc - r0) / 1000.0, 100.0)
    total = np.zeros_like(r_pc)
    ext = yd["arm_extension_deg"]
    # 延ばした方位角の範囲は -180〜180 度の中に収まるので、1 周ずらした枝は要らない
    for arm in p["arms"]:
        inside = (beta_deg >= arm["beta_min"] - ext) & (beta_deg <= arm["beta_max"] + ext)
        psi = np.radians(np.where(beta_deg < arm["beta_kink"], arm["psi_inner"], arm["psi_outer"]))
        ra = arm["r_kink_kpc"] * 1000.0 * np.exp(-np.radians(beta_deg - arm["beta_kink"]) * np.tan(psi))
        d = (r_pc - ra) * np.cos(psi)
        total += np.where(inside, np.exp(-0.5 * (d / width) ** 2), 0.0)
    return np.minimum(total, 1.0)


def young_raw(x: np.ndarray, y: np.ndarray, z_young: np.ndarray, p: dict) -> np.ndarray:
    yd, r0 = p["young_disk"], p["sun"]["r0_pc"]
    r = np.hypot(r0 - x, y)
    beta = np.degrees(np.arctan2(y, r0 - x))
    arms = yd["interarm"] + (1.0 - yd["interarm"]) * arm_strength(r, beta, p)
    return arms * np.exp(-(r - r0) / yd["scale_length_pc"] - np.abs(z_young) / yd["scale_height_pc"])


def densities(x: np.ndarray, y: np.ndarray, zh: np.ndarray, ctx: dict) -> dict[str, np.ndarray]:
    """種族ごとの数の密度 (太陽の位置の各種族の光度関数に掛ける倍率)。old は厚い円盤 + バルジ + 長い棒"""
    p = ctx["model"]
    sun, thin, thick = p["sun"], p["thin_disk"], p["thick_disk"]
    r0 = sun["r0_pc"]
    r = np.hypot(r0 - x, y)
    # 星の円盤の反り (D&S の星の振幅)。バルジと棒は反りの始まる半径より内側
    zw = warp(r, np.degrees(np.arctan2(y, r0 - x)), p["warp"]["stellar_amplitude_pc_per_kpc2"], p["warp"])
    z = zh + sun["z_old_pc"] - zw
    radial = -(r - r0) / thin["scale_length_pc"]
    rho_thin = np.exp(radial - (np.abs(z) - sun["z_old_pc"]) / thin["scale_height_pc"])
    rho_thin_bright = np.exp(radial - (np.abs(z) - sun["z_old_pc"]) / thin["bright_scale_height_pc"])
    rho_thick = np.exp(-(r - r0) / thick["scale_length_pc"] - (np.abs(z) - sun["z_old_pc"]) / thick["scale_height_pc"])
    xb, yb = bar_frame(x, y, r0, p["bar"]["angle_deg"])
    bulge = ctx["bulge_norm"] * bulge_shape(xb, yb, z, p["bar"]) + ctx["long_bar_norm"] * long_bar_shape(xb, yb, z, p["bar"])
    # 古い種族の光度関数は薄い円盤と同じ数の単位 (どちらも Φ / (1 + 厚い円盤の比)) なので、厚い円盤は局所の比を掛けて足す
    rho_old = thick["local_ratio"] * rho_thick + bulge
    rho_young = young_raw(x, y, zh + sun["z_young_pc"] - zw, p) / ctx["young_at_sun"]
    return {"young": rho_young, "thin_bright": rho_thin_bright, "thin": rho_thin, "old": rho_old}


def warp(r: np.ndarray, beta_deg: np.ndarray, amplitude: float, w: dict) -> np.ndarray:
    """Drimmel & Spergel (2001) の式 30-31 の反り Z_w = a_w (r - r_w)^2 sin(φ - φ_w) (pc)。φ は回転の向きの方位角 (太陽が 0)"""
    reach = np.maximum(r - w["start_pc"], 0.0) / 1000.0
    return amplitude * reach ** 2 * np.sin(np.radians(beta_deg - w["phase_deg"]))


def dust_disk(r: np.ndarray, z: np.ndarray, d: dict) -> np.ndarray:
    """塵の円盤 (式 13-14 と中心の穴) の形。中心の密度を 1"""
    def height(rr):
        return d["scale_height_pc"] + d["flare_slope"] * np.maximum(rr - d["flare_start_pc"], 0.0)

    hole = d["hole_radius_pc"]
    radial = np.where(r < hole, math.exp(-hole / d["scale_length_pc"]) * np.exp(-((r - hole) / d["hole_width_pc"]) ** 2),
                      np.exp(-r / d["scale_length_pc"]))
    return radial / np.cosh(z / height(r)) ** 2


def natural_spline(x: np.ndarray, y: np.ndarray, xs: np.ndarray) -> np.ndarray:
    """自然な 3 次スプライン (両端の 2 階微分 0) で xs の値"""
    n = len(x)
    h = np.diff(x)
    a = np.zeros((n, n))
    rhs = np.zeros(n)
    a[0, 0] = a[-1, -1] = 1.0
    for i in range(1, n - 1):
        a[i, i - 1], a[i, i], a[i, i + 1] = h[i - 1], 2.0 * (h[i - 1] + h[i]), h[i]
        rhs[i] = 6.0 * ((y[i + 1] - y[i]) / h[i] - (y[i] - y[i - 1]) / h[i - 1])
    m = np.linalg.solve(a, rhs)
    i = np.clip(np.searchsorted(x, xs) - 1, 0, n - 2)
    t0, t1 = x[i + 1] - xs, xs - x[i]
    return (m[i] * t0 ** 3 + m[i + 1] * t1 ** 3) / (6.0 * h[i]) + (y[i] / h[i] - m[i] * h[i] / 6.0) * t0 + (y[i + 1] / h[i] - m[i + 1] * h[i] / 6.0) * t1


def tc93_arm_curves(p: dict) -> list[tuple[str, np.ndarray, np.ndarray]]:
    """Taylor & Cordes (1993) の表 1 の腕の点を 3 次スプラインでつないだ曲線 (腕の名前, 方位角 β (度、密に), 半径 (pc))。
    表の θ は銀河中心を頂点に、銀河中心から太陽と反対の向きから反時計回り (銀経 90 度の側へ) なので β = 180 - θ。
    表の距離は R0 = 8.5 kpc での値なので、太陽の銀河中心距離の比で直す"""
    scale = p["sun"]["r0_pc"] / p["dust_arms"]["tc93_r0_pc"]
    out = []
    for arm in p["dust_arms"]["tc93"]:
        theta = np.asarray(arm["theta_deg"], dtype=float)
        dense = np.arange(theta[0], theta[-1] + 1e-9, 0.25)
        r = natural_spline(theta, np.asarray(arm["r_kpc"], dtype=float), dense) * 1000.0 * scale
        out.append((arm["name"], 180.0 - dense[::-1], r[::-1]))
    return out


def dust_arms(r: np.ndarray, beta_deg: np.ndarray, z: np.ndarray, p: dict) -> np.ndarray:
    """塵の腕 (式 15-17)。腕の位置は D&S と同じ Taylor & Cordes (1993) の表 1 の 4 本。
    中心の密度を 1 とした塵の円盤と同じ単位"""
    a = p["dust_arms"]
    r, beta_deg, z = np.broadcast_arrays(r, beta_deg, z)
    best = np.zeros(r.shape)
    # 腕の幅のこの倍より遠い点は寄与が e^-9 未満なので計算しない (生成の時間の大半がこの関数)
    reach = 3.0

    def width_of(ra, shrink):
        return a["width_coeff_pc_per_kpc"] * ra / 1000.0 * shrink

    def profile(ra, dist2, zz, shrink):
        width = width_of(ra, shrink)
        height = (a["base_height_pc"] + a["flare_coeff_pc_per_kpc2"] * (np.maximum(ra - a["flare_radius_pc"], 0.0) / 1000.0) ** 2) * shrink
        cut = np.where(ra > a["cutoff_radius_pc"], np.exp(-((ra - a["cutoff_radius_pc"]) / a["cutoff_length_pc"]) ** 2), 1.0)
        return cut * np.exp(-dist2 / (width * width) - (zz / height) ** 2)

    for name, beta_c, r_c in tc93_arm_curves(p):
        shrink = a["sgr_car_reduction"] if name == a["sgr_car_arm"] else 1.0
        # 腕の半径は方位角について 1 価なので、点の方位角での腕の半径と、そこでの傾き (ピッチ) から腕までの距離を近似する
        beta = (beta_deg - beta_c[0]) % 360.0 + beta_c[0]
        inside = beta <= beta_c[-1]
        ra = np.interp(beta, beta_c, r_c)
        i = np.nonzero(inside & (np.abs(r - ra) < reach * width_of(ra, shrink)))
        slope = np.interp(beta[i], beta_c, np.gradient(r_c, np.radians(beta_c)))
        psi = np.arctan(np.abs(slope) / np.maximum(ra[i], 1.0))
        best[i] = np.maximum(best[i], profile(ra[i], ((r[i] - ra[i]) * np.cos(psi)) ** 2, z[i], shrink))
        # D&S は腕の一番近い点を数値で探すので、腕の端より先は端の点からの距離で薄れる (切り口で密度が飛ばない)
        for be, re in ((beta_c[0], r_c[0]), (beta_c[-1], r_c[-1])):
            i = np.nonzero(~inside & (np.abs(r - re) < reach * width_of(re, shrink)))
            gap2 = r[i] ** 2 + re * re - 2.0 * r[i] * re * np.cos(np.radians(beta_deg[i] - be))
            best[i] = np.maximum(best[i], profile(np.float64(re), gap2, z[i], shrink))
    return a["density_ratio"] * best


def dust_model(x: np.ndarray, y: np.ndarray, zh: np.ndarray, p: dict, local: float, smooth_only: bool = True) -> tuple[np.ndarray, np.ndarray]:
    """Drimmel & Spergel (2001) の塵 (円盤 + 腕、反り) の V の消散 (mag / pc) を、R_V の違う内側 (inner_rv_radius_pc より内) と外側に分けて返す。
    local は太陽の位置の値で、形の全体の倍率を決める。分子雲を塊で置くときは、smooth_only なら分子の割合を除いた滑らかな残り"""
    d, sun = p["dust"], p["sun"]
    r0 = sun["r0_pc"]
    r = np.hypot(r0 - x, y)
    beta = np.degrees(np.arctan2(y, r0 - x))
    z = zh + d["z_sun_pc"] - warp(r, beta, d["warp_amplitude_pc_per_kpc2"], p["warp"])
    k = local * dust_shape(r, beta, z, p)
    if smooth_only and p["molecular_clouds"]["enabled"]:
        k = k * (1.0 - molecular_fraction(r, p))
    inner = r < d["inner_rv_radius_pc"]
    return np.where(inner, 0.0, k), np.where(inner, k, 0.0)


def dust_shape(r: np.ndarray, beta: np.ndarray, z: np.ndarray, p: dict) -> np.ndarray:
    """塵の円盤と腕の和 (太陽の位置を 1)"""
    d = p["dust"]
    r0 = p["sun"]["r0_pc"]
    at_sun = float(dust_disk(np.array([r0]), np.array([d["z_sun_pc"]]), d)[0] + dust_arms(np.array([r0]), np.zeros(1), np.array([d["z_sun_pc"]]), p)[0])
    return (dust_disk(r, z, d) + dust_arms(r, beta, z, p)) / at_sun


def molecular_fraction(r: np.ndarray, p: dict) -> np.ndarray:
    """塵のうち分子雲にある割合 Σ_H2 / (Σ_H2 + Σ_HI)。Σ_H2 は Miville-Deschênes et al. (2017) の雲の目録からの当てはめ
    83 exp(-R / 2.0 kpc) (4〜17 kpc で当てはめ。より内側は 4 kpc の値)、Σ_HI は一定とする"""
    mc = p["molecular_clouds"]
    rr = np.maximum(r, mc["h2_fit_min_radius_pc"])
    h2 = mc["h2_surface_density"] * np.exp(-rr / mc["h2_scale_length_pc"])
    return h2 / (h2 + mc["hi_surface_density"])


def molecular_clouds(p: dict, local: float, map_edge: float) -> np.ndarray:
    """分子雲の塊を 3D に置く (固定の種)。塵の円盤の分子の割合の柱を、質量関数・質量と大きさの関係・高さの分布に従う雲で置き換える。
    地図より手前の雲は置かない (地図が持つ)。返すのは雲ごとの (銀経, 銀緯 (度), 距離 (pc), ガウスの σ (pc), 中心の A_V, 内側の R_V か)"""
    mc, d = p["molecular_clouds"], p["dust"]
    sun = p["sun"]
    r0 = sun["r0_pc"]
    rng = np.random.default_rng(SEED + 101)
    dr, dbeta = 100.0, 1.0
    rc = np.arange(mc["min_radius_pc"], mc["max_radius_pc"], dr) + 0.5 * dr
    bc = np.arange(-180.0, 180.0, dbeta) + 0.5 * dbeta
    rr, bb = np.meshgrid(rc, bc, indexing="ij")
    # 鉛直に積分した塵の柱 (mag)。円盤と腕の形を z で数値積分する
    zs = np.linspace(-1500.0, 1500.0, 121)
    col = np.zeros_like(rr)
    for z in zs:
        col += dust_shape(rr, bb, np.full_like(rr, z), p)
    col *= local * (zs[1] - zs[0])
    weight = col * molecular_fraction(rr, p) * rr * math.radians(dbeta) * dr
    total = float(weight.sum())
    # 雲 1 つの A_V の質量 (mag pc^2) = 0.049 x 質量 (Msun)。質量関数 dN/dM ∝ M^-γ の平均から雲の数を決める
    g, m_lo, m_hi = mc["mass_slope"], mc["min_mass"], mc["max_mass"]
    mean_mass = ((m_hi ** (2.0 - g) - m_lo ** (2.0 - g)) / (2.0 - g)) / ((m_hi ** (1.0 - g) - m_lo ** (1.0 - g)) / (1.0 - g))
    n = int(round(total / (mc["av_per_msun_pc2"] * mean_mass)))
    cells = rng.choice(weight.size, size=n, p=(weight / total).ravel())
    r = rr.ravel()[cells] + (rng.random(n) - 0.5) * dr
    beta = bb.ravel()[cells] + (rng.random(n) - 0.5) * dbeta
    u = rng.random(n)
    mass = (m_lo ** (1.0 - g) + u * (m_hi ** (1.0 - g) - m_lo ** (1.0 - g))) ** (1.0 / (1.0 - g))
    radius = mc["typical_radius_pc"] * (mass / mc["typical_mass"]) ** (1.0 / mc["mass_radius_index"])
    sigma = radius / math.sqrt(2.0)
    z = rng.normal(0.0, mc["scale_height_pc"], n) + warp(r, beta, d["warp_amplitude_pc_per_kpc2"], p["warp"])
    xh = r0 - r * np.cos(np.radians(beta))
    yh = r * np.sin(np.radians(beta))
    zh = z - d["z_sun_pc"]
    dist = np.sqrt(xh * xh + yh * yh + zh * zh)
    keep = dist > map_edge
    peak = mc["av_per_msun_pc2"] * mass / (2.0 * math.pi * sigma ** 2)
    out = np.stack([np.degrees(np.arctan2(yh, xh)) % 360.0, np.degrees(np.arcsin(zh / dist)), dist, sigma, peak,
                    (r < d["inner_rv_radius_pc"]).astype(float)], axis=1)
    return out[keep]


# 揺らぎの場 (天球の 2D、平均 0、標準偏差 1)


def gaussian_field(shape: tuple[int, int], largest_deg: float, finest_deg: float, beta: float, seed: int) -> np.ndarray:
    """銀経 x 銀緯の等間隔の格子 (経度は繰り返し) に、パワースペクトル k^-β (largest〜finest の間) のガウスの場"""
    ny, nx = shape
    rng = np.random.default_rng(seed)
    noise = np.fft.rfft2(rng.standard_normal(shape))
    ky = np.fft.fftfreq(ny, d=180.0 / ny)[:, None]
    kx = np.fft.rfftfreq(nx, d=360.0 / nx)[None, :]
    k = np.hypot(kx, ky)
    k_lo, k_hi = 1.0 / largest_deg, 1.0 / finest_deg
    amp = np.where(k > 0, np.maximum(k, 1e-6) ** (-beta / 2.0), 0.0) * (1.0 - np.exp(-(k / k_lo) ** 2)) * np.exp(-(k / k_hi) ** 2)
    field = np.fft.irfft2(noise * amp, s=shape)
    return (field - field.mean()) / field.std()


def sample_field(field: np.ndarray, b: np.ndarray) -> np.ndarray:
    """等間隔の格子の場を表の行の銀緯で取り直す (列は同じ数)"""
    ny = field.shape[0]
    y = np.clip((90.0 - b) / 180.0 * ny - 0.5, 0.0, ny - 1.0)
    y0 = np.minimum(y.astype(int), ny - 2)
    f = (y - y0)[:, None]
    return field[y0] * (1.0 - f) + field[y0 + 1] * f


def smooth_sphere(values: np.ndarray, b: np.ndarray, sigma_deg: float) -> np.ndarray:
    """表の格子 (行 x 列) の値を、銀緯の等間隔の格子に取り直して sigma_deg のガウスでならし、表の行に戻す。
    経度の幅は余弦で広げない (銀河面の近くで使うので)"""
    h, w = values.shape
    ny = 2 * h
    bu = 90.0 - (np.arange(ny) + 0.5) / ny * 180.0
    rows = np.clip(table.row_of_b(bu, h).astype(int), 0, h - 1)
    grid = values[rows]
    # 銀緯の向きは極で繰り返さないように倍の大きさの 0 で囲う
    pad = np.zeros((2 * ny, w))
    pad[:ny] = grid
    mask = np.zeros_like(pad)
    mask[:ny] = 1.0
    ky = np.fft.fftfreq(2 * ny, d=180.0 / ny)[:, None]
    kx = np.fft.rfftfreq(w, d=360.0 / w)[None, :]
    kern = np.exp(-2.0 * (math.pi * sigma_deg) ** 2 * (kx * kx + ky * ky))
    num = np.fft.irfft2(np.fft.rfft2(pad) * kern, s=pad.shape)[:ny]
    den = np.fft.irfft2(np.fft.rfft2(mask) * kern, s=pad.shape)[:ny]
    return sample_field(num / np.maximum(den, 1e-9), b)


# HII 領域


def load_hii(p: dict) -> list[dict]:
    deep = set()
    with DEEP_SKY_CSV.open(encoding="utf-8", newline="") as f:
        deep = {row["id"] for row in csv.DictReader(r for r in f if not r.startswith("#"))}
    regions = []
    with HII_CSV.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(r for r in f if not r.startswith("#")):
            if row["deep_sky_id"] and row["deep_sky_id"] in deep:
                continue
            d = float(row["distance_pc"])
            theta = math.radians(float(row["radius_deg"]))
            omega = 2.0 * math.pi * (1.0 - math.cos(theta))
            if row["log_q"]:
                flux = p["hii"]["halpha_per_q"] * 10.0 ** float(row["log_q"]) / (4.0 * math.pi * (d * 3.0857e18) ** 2)
                # erg s^-1 cm^-2 sr^-1 を Hα の光子の Rayleigh (1 R = 1e6 / 4π 光子 s^-1 cm^-2 sr^-1) に
                halpha = flux / omega / (1e6 / (4.0 * math.pi) * HC / (LINE_HA * 1e-9) * 1e7)
            else:
                halpha = float(row["halpha_r"])
            red, blue = line_groups(float(row["nii_ha"]), float(row["sii_ha"]), float(row["oiii_hb"]), p["hii"]["balmer_decrement"])
            l, b = math.radians(float(row["l_deg"])), math.radians(float(row["b_deg"]))
            q = 1.0 - float(row["shell_fraction"]) if row["shape"] == "shell" else 0.0
            regions.append({"id": row["id"], "dir": np.array([math.cos(b) * math.cos(l), math.cos(b) * math.sin(l), math.sin(b)]),
                            "theta": theta, "inner": q, "distance": d, "halpha": halpha, "red": red, "blue": blue,
                            "b_deg": float(row["b_deg"]), "radius_deg": float(row["radius_deg"])})
    return regions


def region_profile(x: np.ndarray, inner: float) -> np.ndarray:
    """半径で割った角 x の投影の明るさ (円盤の上の平均が 1)。inner は殻の内側の半径の割合 (0 は一様な球)"""
    shell = np.sqrt(np.clip(1.0 - x * x, 0.0, None)) - np.sqrt(np.clip(inner * inner - x * x, 0.0, None))
    return shell / (2.0 / 3.0 * (1.0 - inner ** 3))


# 1 行の視線積分


_CTX: dict = {}


def _init_worker(ctx: dict) -> None:
    _CTX.update(ctx)


def integrate_row(task: tuple) -> dict:
    """銀緯 b の 1 行 (全部の銀経) を視線積分する"""
    b_deg, map_row, far_row, wim_row, join_row = task
    ctx = _CTX
    p = ctx["model"]
    l = ctx["l"]
    edges = ctx["edges"]
    s = np.sqrt(edges[:-1] * edges[1:])
    ds = np.diff(edges)
    cb, sb = math.cos(math.radians(b_deg)), math.sin(math.radians(b_deg))
    cl, sl = np.cos(np.radians(l))[:, None], np.sin(np.radians(l))[:, None]
    x, y, zh = s * cb * cl, s * cb * sl, (s * sb)[None, :]
    rho = densities(x, y, zh, ctx)

    # 塵: 境界での累積の A_V
    xe, ye, zhe = edges * cb * cl, edges * cb * sl, (edges * sb)[None, :]
    outer_k, inner_k = dust_model(xe, ye, zhe, p, ctx["dust_local"])
    map_edge = ctx["map_edge"]

    def accumulate(kappa, start):
        """模型の塵の累積の A_V (列 x 境界)。start より手前は 0 (地図か局所の泡)"""
        if map_row is not None:
            decay = np.exp(-np.maximum(edges - map_edge, 0.0) / p["dust"]["join_decay_pc"])[None, :]
            kappa = kappa * (1.0 + (join_row[:, None] - 1.0) * decay)
        kappa = np.where(edges[None, :] < start, 0.0, kappa)
        kappa = kappa * np.where(edges[None, :] > map_edge, _shell_factor(far_row, edges), 1.0)
        seg = 0.5 * (kappa[:, 1:] + kappa[:, :-1]) * ds
        return np.concatenate([np.zeros((len(l), 1)), np.cumsum(seg, axis=1)], axis=1)

    if map_row is not None:
        near = len(ctx["map_edges"])
        a_outer = accumulate(outer_k, map_edge)
        a_outer[:, :near] += map_row.astype(np.float64)
        a_outer[:, near:] += map_row[:, -1:].astype(np.float64)
    else:
        a_outer = accumulate(outer_k, p["dust"]["local_bubble_pc"])
    a_inner = accumulate(inner_k, map_edge)
    # 分子雲の塊: 雲の中心の距離から奥の境界に、方向ごとの柱の A_V を足す
    clouds = ctx["clouds"]
    if len(clouds):
        near_row = np.abs(clouds[:, 1] - b_deg) < 3.0 * np.degrees(clouds[:, 3] / clouds[:, 2])
        v_row = np.stack([cb * np.cos(np.radians(l)), cb * np.sin(np.radians(l)), np.full(len(l), sb)], axis=-1)
        for cl in clouds[near_row]:
            lc, bc = math.radians(cl[0]), math.radians(cl[1])
            c = np.array([math.cos(bc) * math.cos(lc), math.cos(bc) * math.sin(lc), math.sin(bc)])
            ang = np.arccos(np.clip(v_row @ c, -1.0, 1.0))
            hit = ang < 3.0 * cl[3] / cl[2]
            if not hit.any():
                continue
            av = np.where(hit, cl[4] * np.exp(-0.5 * (ang * cl[2] / cl[3]) ** 2), 0.0)
            i_d = int(np.searchsorted(edges, cl[2]))
            target = a_inner if cl[5] > 0.5 else a_outer
            target[:, i_d:] += av[:, None]
    a_e = a_outer + a_inner
    a = 0.5 * (a_e[:, 1:] + a_e[:, :-1])
    tau_v = a / A_PER_TAU
    tau_in = 0.5 * (a_inner[:, 1:] + a_inner[:, :-1]) / A_PER_TAU
    tau_out = tau_v - tau_in
    mu = 5.0 * np.log10(s / 10.0)[None, :]
    ext = 10.0 ** (-0.4 * a)

    # 星: 帯ごとの件数と光量、6.5 等より暗い星の面光 (塵の前、チャンネルごと)
    lf = ctx["lf"]
    mags = [table.FIRST_MAG + table.BAND_WIDTH * k for k in range(table.BANDS + 1)]
    count = np.zeros((table.BANDS, len(l)))
    light = np.zeros((table.BANDS, len(l)))
    a_weight = np.zeros(len(l))
    # 種族の表を横に並べて 1 回で引く。列は種族ごとに (数, V の光, R, G, B, S の光)。帯の境では最初の 2 列だけ
    # 引く量が多く、メモリの帯域で律速するので float32 で引く (和は float64)
    full, pair = lf
    n_pop = len(POPULATIONS)
    vol = (np.stack([rho[name] for name in POPULATIONS], axis=-1) * ds[None, :, None]).astype(np.float32)
    base = (-mu - a).astype(np.float32)
    s2 = (s ** 2).astype(np.float32)[None, :, None]
    prev_c = prev_l = None
    for e, m in enumerate(mags):
        xm = base + np.float32(m)
        if e == 0:
            cut = lookup(xm, full).reshape(*xm.shape, n_pop, 6)
            c_e, l_e = cut[..., 0], cut[..., 1]
            surface = 100.0 * (vol[..., None] * (full[-1].reshape(n_pop, 6)[None, None, :, 2:] - cut[..., 2:])).sum(axis=2, dtype=np.float64)
            all_light = 100.0 * ext * (vol * full[-1].reshape(n_pop, 6)[:, 1]).sum(axis=-1, dtype=np.float64)
        else:
            both = lookup(xm, pair).reshape(*xm.shape, n_pop, 2)
            c_e, l_e = both[..., 0], both[..., 1]
            count[e - 1] = (vol * s2 * (c_e - prev_c)).sum(axis=(1, 2), dtype=np.float64)
            dl = 100.0 * ext * (vol * (l_e - prev_l)).sum(axis=-1, dtype=np.float64)
            light[e - 1] = dl.sum(axis=1)
            a_weight += (dl * a).sum(axis=1)
        prev_c, prev_l = c_e, l_e
    count /= DEG2_PER_SR
    light *= S10_PER_FLUX_SR
    surface *= S10_PER_FLUX_SR
    all_light = all_light.sum(axis=1) * S10_PER_FLUX_SR

    # 2 層: 塵の後の光 j_ch e^(-τ k_ch) の累積から、分け目ごとの手前と奥を作る
    k_ch, k_in = ctx["k_ch"], ctx["k_ch_inner"]
    att = np.exp(-tau_out[..., None] * k_ch[None, None, :] - tau_in[..., None] * k_in[None, None, :])
    seen = surface * att
    cum = np.concatenate([np.zeros((len(l), 1, 4)), np.cumsum(seen, axis=1)], axis=1)
    total = cum[:, -1]
    tau_e = a_e / A_PER_TAU
    # 分け目の選び方: 細部が表す塵の揺れは視線の全部の塵の柱に掛かるとして、真の値は視線の全部の塵を g 倍、
    # 近似は奥の光だけを τ_mid の g 倍で減らしたもの。g 0.5・2 での面光の比の差が最も小さい分け目を選ぶ
    y_surface = table.luminance(surface[..., :3])
    y_total = table.luminance(total[:, :3])
    truth = [(y_surface * np.exp(-g * tau_v * ctx["k_y"])).sum(axis=1) for g in SPLIT_TEST_GAINS]
    best_err = np.full(len(l), np.inf)
    best = np.zeros(len(l), dtype=np.int64)
    for c in ctx["split_index"]:
        front_y = table.luminance(cum[:, c, :3])
        err = np.zeros(len(l))
        for g, true in zip(SPLIT_TEST_GAINS, truth):
            approx = front_y + (y_total - front_y) * np.exp((1.0 - g) * tau_e[:, c] * ctx["k_y"])
            err = np.maximum(err, np.abs(approx / np.maximum(true, 1e-30) - 1.0))
        better = (tau_e[:, c] <= table.TAU_MAX) & (err < best_err)
        best_err = np.where(better, err, best_err)
        best = np.where(better, c, best)
    idx = np.arange(len(l))
    front = cum[idx, best]
    tau_mid = tau_e[idx, best]
    # 奥の光は分け目の手前の塵を戻した値。内側の R_V の塵が手前にあればその曲線で戻す (実行時は R_V 3.1 の曲線で近似)
    tau_mid_in = a_inner[idx, best] / A_PER_TAU
    back0 = (total - front) * np.exp((tau_mid - tau_mid_in)[:, None] * k_ch[None, :] + tau_mid_in[:, None] * k_in[None, :])

    # 輝線: WIM と HII 領域。赤の群と青緑の群をそれぞれの波長の塵で減らす
    w = p["wim"]
    r0 = p["sun"]["r0_pc"]
    r = np.hypot(r0 - x, y)
    z = zh + p["sun"]["z_old_pc"]
    e_wim = ctx["wim_e0"] * np.exp(-np.abs(z) / w["scale_height_pc"] - (r - r0) / w["scale_length_pc"]) * ds[None, :]
    e_wim = e_wim * wim_row[:, None]
    def line_att(t_out, t_in, group):
        return np.exp(-t_out * ctx["k_" + group] - t_in * ctx["k_" + group + "_inner"])

    lines = (e_wim * line_att(tau_out, tau_in, "red")).sum(axis=1)[:, None] * ctx["wim_red"][None, :]
    lines += (e_wim * line_att(tau_out, tau_in, "blue")).sum(axis=1)[:, None] * ctx["wim_blue"][None, :]
    v = np.stack([cb * np.cos(np.radians(l)), cb * np.sin(np.radians(l)), np.full(len(l), sb)], axis=-1)
    for reg in ctx["regions"]:
        if abs(b_deg - reg["b_deg"]) > reg["radius_deg"] * 1.05:
            continue
        ang = np.arccos(np.clip(v @ reg["dir"], -1.0, 1.0))
        hit = ang < reg["theta"]
        if not hit.any():
            continue
        prof = np.where(hit, region_profile(ang / reg["theta"], reg["inner"]), 0.0) * reg["halpha"]
        i_d = int(np.searchsorted(edges, reg["distance"]))
        f = (reg["distance"] - edges[i_d - 1]) / (edges[i_d] - edges[i_d - 1])
        tau_d = (a_e[:, i_d - 1] * (1.0 - f) + a_e[:, i_d] * f) / A_PER_TAU
        tau_d_in = (a_inner[:, i_d - 1] * (1.0 - f) + a_inner[:, i_d] * f) / A_PER_TAU
        lines += (prof * line_att(tau_d - tau_d_in, tau_d_in, "red"))[:, None] * reg["red"][None, :]
        lines += (prof * line_att(tau_d - tau_d_in, tau_d_in, "blue"))[:, None] * reg["blue"][None, :]

    return {"count": count, "light": light, "a_pts": a_weight / np.maximum(light.sum(axis=0) / S10_PER_FLUX_SR, 1e-300),
            "front": front, "back0": back0, "tau_mid": tau_mid, "split": edges[best], "split_err": best_err,
            "lines": lines, "tau_total": tau_e[:, -1], "all_light": all_light}


def _shell_factor(far_row: np.ndarray | None, edges: np.ndarray) -> np.ndarray:
    """模型の塵の揺らぎ (列 x 境界)。殻ごとに独立の対数正規の場"""
    if far_row is None:
        return np.ones((1, len(edges)))
    shell = np.clip(np.searchsorted(np.array(FAR_SHELLS), edges, side="right") - 1, 0, far_row.shape[1] - 1)
    return far_row[:, shell]


# 全体


def build(rows: np.ndarray | None = None, width: int = table.HIGH_W, height: int = table.HIGH_H, jobs: int | None = None,
          use_map: bool = True) -> dict:
    """表の格子 (height x width) を全部積分する。rows を与えるとその行だけ (検査用)"""
    p = load_model()
    l = table.table_l(width)
    b = table.table_b(height)
    rows = np.arange(height) if rows is None else np.asarray(rows)
    edges = distance_grid()
    r_v = p["dust"]["r_v"]
    k_ch = dust_channels(r_v)
    wim_red, wim_blue = line_groups(p["wim"]["nii_ha"], p["wim"]["sii_ha"], p["wim"]["oiii_hb"], p["hii"]["balmer_decrement"])
    bulge_norm, long_bar_norm = bar_norms(p)
    sun = p["sun"]
    ctx = {
        "model": p, "l": l, "edges": edges, "lf": None, "k_ch": k_ch, "k_y": float(table.luminance(k_ch[:3])),
        "k_red": float(ccm(np.array([LINE_HA]), r_v)[0]), "k_blue": float(ccm(np.array([LINE_HB]), r_v)[0]),
        "k_ch_inner": dust_channels(p["dust"]["r_v_inner"]),
        "k_red_inner": float(ccm(np.array([LINE_HA]), p["dust"]["r_v_inner"])[0]),
        "k_blue_inner": float(ccm(np.array([LINE_HB]), p["dust"]["r_v_inner"])[0]),
        "wim_red": wim_red, "wim_blue": wim_blue,
        "wim_e0": p["wim"]["halpha_sin_b_r"] / p["wim"]["scale_height_pc"] * math.exp(sun["z_old_pc"] / p["wim"]["scale_height_pc"]),
        "bulge_norm": bulge_norm, "long_bar_norm": long_bar_norm,
        "young_at_sun": float(young_raw(np.zeros(1), np.zeros(1), np.full(1, sun["z_young_pc"]), p)[0]),
        "regions": load_hii(p), "dust_local": p["dust"]["local_av_per_pc"],
        "split_index": sorted({int(np.argmin(np.abs(edges - c))) for c in SPLIT_CANDIDATES}),
        "map_edge": 0.0,
    }
    lf = luminosity_functions(p)
    full = np.stack([np.concatenate([lf[name][0][:, None], lf[name][1]], axis=1) for name in POPULATIONS], axis=1)
    ctx["lf"] = (full.reshape(len(full), -1).astype(np.float32), np.ascontiguousarray(full[..., :2]).reshape(len(full), -1).astype(np.float32))

    map_data = load_reduced_map(edges, height, width) if use_map else None
    join = np.ones((height, width))
    # 模型の塵の揺らぎは地図と同じ統計にする: 地図の奥の殻の柱の ln の揺らぎ (5 度より大きい規模を引いた値) を測り、
    # 殻の奥行き L の柱では独立な雲の数の平方根で σ ∝ L^-1/2 とする (地図の殻の奥行きを変えて測ってもこの形に従う)
    sigma_ref, length_ref = p["dust"]["far_sigma_ln"], p["dust"]["far_cloud_pc"]
    if map_data is not None:
        ctx["map_edges"] = map_data["edges"]
        ctx["map_edge"] = float(map_data["edges"][-1])
        join, ctx["dust_local"] = map_join(map_data, p, l, b, ctx)
        sigma_ref, length_ref = map_shell_sigma(map_data["main"], edges[edges <= MAP_EDGE_PC + 1e-6], b)
    mc = p["molecular_clouds"]
    ctx["clouds"] = molecular_clouds(p, ctx["dust_local"], ctx["map_edge"]) if mc["enabled"] else np.zeros((0, 6))
    if mc["enabled"] and not mc["smooth_fluctuation"]:
        # 塊は雲で置くので、滑らかな残り (原子の塵) には揺らぎを足さない
        sigma_ref = 0.0

    # 揺らぎの場 (表の全部の行で同じ場を使い、行を切り出しても同じ値になるようにする)
    shape = (height * 2, width)
    beta = p["dust"]["power_beta"]
    far = []
    for k in range(len(FAR_SHELLS) - 1):
        mid = math.sqrt(FAR_SHELLS[k] * FAR_SHELLS[k + 1])
        largest = max(math.degrees(math.atan(p["dust"]["far_cloud_pc"] / mid)), 2.0 * FIELD_FINEST_DEG)
        g = sample_field(gaussian_field(shape, largest, FIELD_FINEST_DEG, beta, SEED + k), b)
        sig = sigma_ref * math.sqrt(length_ref / (FAR_SHELLS[k + 1] - FAR_SHELLS[k]))
        far.append(np.exp(sig * g - 0.5 * sig * sig))
    far = np.stack(far, axis=-1)
    ctx["far_sigma"] = (sigma_ref, length_ref)
    sig = p["wim"]["sigma_ln"]
    wim = np.exp(sig * sample_field(gaussian_field(shape, p["wim"]["largest_deg"], FIELD_FINEST_DEG, beta, SEED + 17), b) - 0.5 * sig * sig)
    tasks = [(float(b[i]), None if map_data is None else map_data["a"][i], far[i], wim[i], join[i]) for i in rows]
    t0 = time.time()
    jobs = jobs or min(os.cpu_count() or 1, 12)
    if jobs > 1 and len(tasks) > 4:
        with ProcessPoolExecutor(max_workers=jobs, initializer=_init_worker, initargs=(ctx,)) as pool:
            results = list(pool.map(integrate_row, tasks, chunksize=max(1, len(tasks) // (jobs * 8))))
    else:
        _init_worker(ctx)
        results = [integrate_row(t) for t in tasks]
    fields = {key: np.stack([r[key] for r in results], axis=-2 if results[0][key].ndim == 2 and key in ("count", "light") else 0)
              for key in results[0]}
    fields.update({"l": l, "b": b[rows], "rows": rows, "seconds": time.time() - t0, "k_ch": k_ch, "map": map_data is not None,
                   "dust_local": ctx["dust_local"], "far_sigma": ctx["far_sigma"], "lf": lf, "model": p, "edges": edges})
    return fields


def load_reduced_map(edges: np.ndarray, height: int, width: int) -> dict | None:
    """縮めた地図 (表の texel x 距離の境界の累積 A_V)。ないか格子が違えば None"""
    if not MAP_REDUCED.exists():
        return None
    data = np.load(MAP_REDUCED)
    near = edges[edges <= MAP_EDGE_PC + 1e-6]
    if data["a"].shape[:2] != (height, width) or not np.allclose(data["edges"], near):
        return None
    out = {"a": data["a"], "edge_density": data["edge_density"], "edges": near, "main": data["a"]}
    if load_model()["dust"]["extend_map_2kpc"] and MAP2_REDUCED.exists():
        # 1.25 kpc までは本の地図、その先は補助の地図の 1.25 kpc からの増分を足す
        # 補助の地図は遠い所の細かい構造に注意が要る (配布の説明) ので、増分を smooth_deg のガウスでならした低周波だけを使う
        extra = np.load(MAP2_REDUCED)
        e2 = extra["edges"]
        beyond = e2 > MAP_EDGE_PC + 1e-6
        i_edge = int(np.argmin(np.abs(e2 - MAP_EDGE_PC)))
        b = table.table_b(height)
        sigma = load_model()["dust"]["map_2kpc_smooth_deg"]
        increment = extra["a"][..., beyond] - extra["a"][..., i_edge:i_edge + 1]
        increment = np.stack([smooth_sphere(increment[..., k].astype(np.float64), b, sigma) for k in range(increment.shape[-1])], axis=-1)
        tail = data["a"][..., -1:] + np.maximum(increment, 0.0)
        out.update({"a": np.concatenate([data["a"], tail], axis=-1), "edge_density": extra["edge_density"], "edges": e2})
        if load_model()["dust"]["extend_map_dharmawardena"] and DHARMA_REDUCED.exists():
            # 補助の地図の端から先は Dharmawardena の地図の増分 (同じく低周波だけ)
            third = np.load(DHARMA_REDUCED)
            e3 = third["edges"]
            inc = third["a"][..., 1:] - third["a"][..., :1]
            inc = np.stack([smooth_sphere(inc[..., k].astype(np.float64), b, sigma) for k in range(inc.shape[-1])], axis=-1)
            tail3 = out["a"][..., -1:] + np.maximum(inc, 0.0)
            out.update({"a": np.concatenate([out["a"], tail3], axis=-1), "edge_density": third["edge_density"],
                        "edges": np.concatenate([e2, e3[1:]])})
    return out


def map_shell_sigma(a: np.ndarray, near: np.ndarray, b: np.ndarray) -> tuple[float, float]:
    """地図の奥の半分 (地図の端の半分の距離〜端) の殻の柱の ln の揺らぎ (|b| < 5、5 度でならした傾向を引いた標準偏差) と殻の奥行き"""
    i0 = int(np.argmin(np.abs(near - 0.5 * MAP_EDGE_PC)))
    col = np.log(np.maximum(a[..., -1] - a[..., i0], 1e-3))
    band = np.abs(b) < 5.0
    rest = (col - smooth_sphere(col, b, 5.0))[band]
    return float(rest.std()), float(MAP_EDGE_PC - near[i0])


def map_join(map_data: dict, p: dict, l: np.ndarray, b: np.ndarray, ctx: dict) -> tuple[np.ndarray, float]:
    """地図の端の密度に模型をつなぐ: 太陽の位置の中央面の値 (全体) と、方向ごとの比 (5 度でならす)"""
    d = p["dust"]
    s_mid = float(map_data["edges"][-1]) - 0.5 * d["join_window_pc"]
    cb = np.cos(np.radians(b))[:, None]
    lr = np.radians(l)[None, :]
    shape_model = sum(dust_model(s_mid * cb * np.cos(lr), s_mid * cb * np.sin(lr), (s_mid * np.sin(np.radians(b)))[:, None] + 0.0 * lr, p, 1.0,
                                 smooth_only=False))
    weight = np.repeat(solid_angle_weights(b)[:, None], len(l), axis=1)
    band = np.abs(b)[:, None] < 10.0
    local = float((map_data["edge_density"] * weight * band).sum() / (shape_model * weight * band).sum())
    if not d["normalize_to_map"]:
        local = d["local_av_per_pc"]
    sm_map = smooth_sphere(map_data["edge_density"], b, d["join_smooth_deg"])
    sm_model = smooth_sphere(shape_model * local, b, d["join_smooth_deg"])
    return np.clip(sm_map / np.maximum(sm_model, 1e-12), 0.2, 5.0), local


# 地図の取得と縮め (生成時だけの任意の依存: astropy, astropy-healpix)


def fetch_map() -> None:
    import urllib.request

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    if not MAP_FITS.exists():
        print(f"取得: {MAP_URL} -> {MAP_FITS} (約 3.3 GB)")
        urllib.request.urlretrieve(MAP_URL, MAP_FITS)
    reduce_map()


def reduce_dharma() -> None:
    """Dharmawardena の地図 (l x b x d の累積の A_0) を、表の texel の中心 x 距離の格子の境界 (補助の地図の端より先) の累積に縮める。
    numpy だけで読む (配布は .npy)"""
    p = load_model()
    load = lambda name: np.load(CACHE_DIR / (DHARMA_PREFIX + name), mmap_mode="r", allow_pickle=False)  # noqa: E731
    ext = load(DHARMA_FILES[0])
    lb, bb, db = (np.asarray(load(f), dtype=np.float64) for f in DHARMA_FILES[1:])
    d_mid = 0.5 * (db[1:] + db[:-1])
    edges = distance_grid()
    start = float(edges[edges <= MAP2_EDGE_PC + 1e-6][-1])
    nodes = edges[(edges >= start - 1e-6) & (edges <= d_mid[-1])]
    nodes = np.concatenate([nodes, [nodes[-1] - p["dust"]["join_window_pc"]]])
    i1 = np.clip(np.searchsorted(d_mid, nodes), 1, len(d_mid) - 1)
    w = (nodes - d_mid[i1 - 1]) / (d_mid[i1] - d_mid[i1 - 1])
    t0 = time.time()
    a_nodes = np.zeros((len(nodes), ext.shape[0], ext.shape[1]))
    chunk = 40
    for i in range(0, ext.shape[0], chunk):
        block = np.asarray(ext[i:i + chunk], dtype=np.float64)
        a_nodes[:, i:i + chunk] = np.moveaxis(block[..., i1 - 1] * (1.0 - w) + block[..., i1] * w, -1, 0)
    print(f"Dharmawardena の地図: {ext.shape}、距離 {db[0]:.0f}〜{db[-1]:.0f} pc、読み {time.time() - t0:.0f} 秒")
    # 表の texel の中心へ (経度は繰り返し、緯度は格子の中心で線形)
    l, b = table.table_l(table.HIGH_W), table.table_b(table.HIGH_H)
    lc, bc = 0.5 * (lb[1:] + lb[:-1]), 0.5 * (bb[1:] + bb[:-1])
    x = (l - lc[0]) / (lc[1] - lc[0])
    x0 = np.floor(x).astype(int)
    fx = x - x0
    x0 %= len(lc)
    x1 = (x0 + 1) % len(lc)
    y = np.interp(b, bc, np.arange(len(bc)))
    y0 = np.minimum(np.floor(y).astype(int), len(bc) - 2)
    fy = (y - y0)[:, None]
    out = np.zeros((len(nodes), table.HIGH_H, table.HIGH_W), dtype=np.float32)
    for j in range(len(nodes)):
        a = a_nodes[j]
        top = a[x0][:, y0].T * (1.0 - fx) + a[x1][:, y0].T * fx
        bottom = a[x0][:, y0 + 1].T * (1.0 - fx) + a[x1][:, y0 + 1].T * fx
        out[j] = top * (1.0 - fy) + bottom * fy
    near = nodes[:-1]
    edge_density = (out[len(near) - 1] - out[-1]) / p["dust"]["join_window_pc"]
    np.savez(DHARMA_REDUCED, a=np.moveaxis(out[:len(near)], 0, -1), edges=near, edge_density=edge_density.astype(np.float64))
    print(f"{DHARMA_REDUCED}: {time.time() - t0:.0f} 秒")


def reduce_map(fits_path: Path = MAP_FITS, out_path: Path = MAP_REDUCED, edge: float = MAP_EDGE_PC) -> None:
    """Edenhofer の地図 (HEALPix x 距離の密度) を、表の texel の中心 x 距離の格子の境界の累積 A_V に縮める。
    edge は使う距離の上限 (格子の境界のうちこれ以下)"""
    from astropy import units as u
    from astropy.io import fits
    from astropy_healpix import bilinear_interpolation_weights

    p = load_model()
    edges = distance_grid()
    near = edges[edges <= edge + 1e-6]
    join_start = near[-1] - p["dust"]["join_window_pc"]
    t0 = time.time()
    with fits.open(fits_path, memmap=True) as hdul:
        density = inner = bounds = None
        for hdu in hdul:
            name = hdu.name.lower()
            if name in ("primary", "mean", "healpix times distance") and hdu.data is not None and hdu.data.ndim == 2:
                density, nside = hdu.data, hdu.header["NSIDE"]
                order = "nested" if hdu.header["ORDERING"].lower().startswith("nest") else "ring"
                unit = hdu.header.get("CUNIT")
            elif isinstance(hdu, fits.BinTableHDU) and hdu.data.names == ["radial pixel boundaries"]:
                bounds = np.asarray(hdu.data["radial pixel boundaries"], dtype=np.float64).ravel()
            elif name.startswith("mean of integrated inner") or name.startswith("integrated inner"):
                inner = np.asarray(hdu.data, dtype=np.float64)
        print(f"地図: nside {nside} {order}、距離 {len(bounds) - 1} 段 {bounds[0]:.1f}〜{bounds[-1]:.1f} pc、単位 {unit}")
        nodes = np.concatenate([near, [join_start]])
        a_nodes = np.zeros((len(nodes), density.shape[1]), dtype=np.float64)
        cum = inner.copy() if inner is not None else np.zeros(density.shape[1])
        for j, s in enumerate(nodes):
            if s <= bounds[0]:
                a_nodes[j] = cum * s / bounds[0]
        for i in range(len(bounds) - 1):
            lo, hi = bounds[i], bounds[i + 1]
            row = np.asarray(density[i], dtype=np.float64)
            for j, s in enumerate(nodes):
                if lo < s <= hi:
                    a_nodes[j] = cum + row * (s - lo)
            cum += row * (hi - lo)
        # 地図の最後の境 (約 1248 pc) より遠い格子の境は、地図の全部の積分
        for j, s in enumerate(nodes):
            if s > bounds[-1]:
                a_nodes[j] = cum
    a_nodes *= p["dust"]["map_to_av"]
    print(f"距離の累積: {time.time() - t0:.0f} 秒")
    l, b = table.table_l(table.HIGH_W), table.table_b(table.HIGH_H)
    lon, lat = np.meshgrid(l, b)
    idx, wts = bilinear_interpolation_weights(lon.ravel() * u.deg, lat.ravel() * u.deg, nside=nside, order=order)
    out = np.zeros((len(nodes), lon.size), dtype=np.float32)
    for j in range(len(nodes)):
        out[j] = (a_nodes[j][idx] * wts).sum(axis=0)
    out = out.reshape(len(nodes), table.HIGH_H, table.HIGH_W)
    edge_density = (out[len(near) - 1] - out[-1]) / p["dust"]["join_window_pc"]
    np.savez(out_path, a=np.moveaxis(out[:len(near)], 0, -1).astype(np.float32), edges=near, edge_density=edge_density.astype(np.float64))
    print(f"{out_path}: {time.time() - t0:.0f} 秒")


# 表へ


def solid_angle_weights(b: np.ndarray) -> np.ndarray:
    """表の行の立体角の重み (cos b x 行の高さ)"""
    t = np.arcsinh(table.LATITUDE_STRETCH * np.sin(np.radians(b))) / math.asinh(table.LATITUDE_STRETCH)
    dbdt = 1.0 / np.maximum(np.abs(np.gradient(t, np.radians(b))), 1e-12)
    return np.cos(np.radians(b)) * dbdt


def downsample(v: np.ndarray, weight: np.ndarray, fx: int, fy: int) -> np.ndarray:
    """(..., 行, 列) を重み (行, 列) で fy x fx の平均に"""
    h, w = weight.shape
    wv = (v * weight).reshape(*v.shape[:-2], h // fy, fy, w // fx, fx).sum(axis=(-3, -1))
    ww = weight.reshape(h // fy, fy, w // fx, fx).sum(axis=(-3, -1))
    return wv / ww


def to_tables(f: dict) -> tuple[dict, dict]:
    """積分の結果を表の値の場 (高解像と星と色) に"""
    high = {"y_front": table.luminance(f["front"][..., :3]), "y_back0": table.luminance(f["back0"][..., :3]),
            "tau_mid": f["tau_mid"], "y_line": table.luminance(f["lines"][..., :3])}
    h, w = f["tau_mid"].shape
    fy, fx = h // table.STAR_SEG_H, w // table.STAR_W
    weight = np.repeat(solid_angle_weights(f["b"])[:, None], w, axis=1)
    seen = f["front"] + f["back0"] * np.exp(-f["tau_mid"][..., None] * f["k_ch"])
    band_light = f["light"]
    star = {"band_n": downsample(f["count"], weight, fx, fy), "band_light": downsample(band_light, weight, fx, fy),
            "rgb_front": downsample(np.moveaxis(f["front"][..., :3], -1, 0), weight, fx, fy).transpose(1, 2, 0),
            "rgb_back0": downsample(np.moveaxis(f["back0"][..., :3], -1, 0), weight, fx, fy).transpose(1, 2, 0),
            "rgb_line": downsample(np.moveaxis(f["lines"][..., :3], -1, 0), weight, fx, fy).transpose(1, 2, 0),
            "y_stars": downsample(table.luminance(seen[..., :3]), weight, fx, fy)}
    total_light = band_light.sum(axis=0)
    star["a_pts"] = downsample(f["a_pts"] * total_light, weight, fx, fy) / np.maximum(downsample(total_light, weight, fx, fy), 1e-30)
    return high, star


def input_digest() -> dict:
    files = [MODEL_TOML, HII_CSV, INPUT_DIR / "sources.csv", DEEP_SKY_CSV, Path(__file__), ROOT / "tools" / "lib" / "milky_way_table.py"]
    out = {f.name: hashlib.sha256(f.read_bytes()).hexdigest()[:16] for f in files}
    for key, path in (("map", MAP_REDUCED), ("map_2kpc", MAP2_REDUCED), ("map_dharmawardena", DHARMA_REDUCED)):
        if path.exists():
            out[key] = f"{path.stat().st_size}"
    return out


def write(f: dict, out_dir: Path) -> dict:
    high, star = to_tables(f)
    hi_bytes, star_bytes = table.pack(high, star)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "milky_way.dat").write_bytes(hi_bytes)
    (out_dir / "milky_way_stars.dat").write_bytes(star_bytes)
    meta = {"version": VERSION, "inputs": input_digest(), "map": f["map"], "dust_channels_rgbs": [round(float(v), 5) for v in f["k_ch"]],
            "dust_local_av_per_pc": f["dust_local"], "detail": detail_sigma(f), "scotopic_fit": scotopic_fit(f),
            "seconds": round(f["seconds"], 1)}
    meta_path(out_dir).write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    check_shader(meta)
    print(f"{out_dir}: milky_way.dat {len(hi_bytes) / 2 ** 20:.2f} MiB + milky_way_stars.dat {len(star_bytes) / 2 ** 20:.2f} MiB "
          f"(積分 {f['seconds']:.0f} 秒、地図 {'あり' if f['map'] else 'なし (模型だけ)'})")
    return meta


def scotopic_fit(f: dict) -> dict:
    """暗所視の比 S/P を色度の 1 次式で当てはめる。連続光は (1, log2(R/G), log2(B/G))、輝線は (1, r, b) (r, b は和に対する割合)。
    表は S を持たないので、実行時はこの式で色度から S/P を出す"""
    out = {}
    for name, rgbs_, chroma in (("star", np.concatenate([f["front"], f["back0"]]), "log"), ("line", f["lines"], "share")):
        v = rgbs_.reshape(-1, 4)
        y = table.luminance(v[:, :3])
        live = y > (0.05 if name == "line" else 0.5)
        v, y = v[live], y[live]
        if chroma == "log":
            x1 = np.log2(np.maximum(v[:, 0], 1e-30) / np.maximum(v[:, 1], 1e-30))
            x2 = np.log2(np.maximum(v[:, 2], 1e-30) / np.maximum(v[:, 1], 1e-30))
        else:
            total = np.maximum(v[:, :3].sum(axis=1), 1e-30)
            x1, x2 = v[:, 0] / total, v[:, 2] / total
        a = np.stack([np.ones_like(x1), x1, x2], axis=1)
        sp = v[:, 3] / y
        coef = np.linalg.lstsq(a, sp, rcond=None)[0]
        err = a @ coef / sp - 1.0
        out[name] = [round(float(c), 5) for c in coef]
        out[name + "_error_95"] = round(float(np.quantile(np.abs(err), 0.95)), 4)
        out[name + "_error_max"] = round(float(np.abs(err).max()), 4)
    return out


def detail_sigma(f: dict) -> dict:
    """表より細かい塵の細部の最初の段の振幅 σ_0 (ln τ): 表の τ_mid の 2〜4 texel の規模のゆらぎを測り、β で 1 段細かくした値"""
    p = f["model"]
    beta = p["dust"]["power_beta"]
    tau = f["tau_mid"]
    band = (np.abs(f["b"]) < 20.0)[:, None] & (tau > 0.05)
    ln = np.log(np.maximum(tau, 1e-3))

    def blur(v, n):
        k = np.ones(n) / n
        v = np.apply_along_axis(lambda r: np.convolve(np.concatenate([r[-n:], r, r[:n]]), k, "same")[n:-n], 1, v)
        return np.apply_along_axis(lambda c: np.convolve(np.pad(c, n, mode="edge"), k, "same")[n:-n], 0, v)

    lo, hi = p["detail"]["measure_texels"]
    octave = blur(ln, lo) - blur(ln, hi)
    var = float(np.var(octave[band]))
    ratio = 2.0 ** (-(beta - 2.0) / 2.0)
    sigma0 = math.sqrt(var) * ratio
    texel_arcsec = 360.0 / table.HIGH_W * 3600.0
    octaves = math.log2(2.0 * texel_arcsec / p["detail"]["finest_arcsec"])
    total = sigma0 * math.sqrt(sum(ratio ** (2 * i) for i in range(int(math.ceil(octaves)))))
    return {"sigma0_ln": round(sigma0, 4), "octave_ratio": round(ratio, 4), "octaves_to_finest": round(octaves, 2), "sigma_total_ln": round(total, 4)}


# 検証の数値


def allen_band_counts(b_abs: float) -> np.ndarray:
    """Allen の V の星数から 6 帯の件数 (1 平方度あたり、経度の平均)"""
    mags = sorted(STAR_COUNT_LOG_N)
    col = [np.interp(b_abs, STAR_COUNT_LATITUDES, STAR_COUNT_LOG_N[m]) for m in mags]
    n = lambda m: 10.0 ** np.interp(m, mags, col)  # noqa: E731
    return np.array([n(table.band_edges(k)[1]) - n(table.band_edges(k)[0]) for k in range(table.BANDS)])


def longitude_mean_at(f: dict, v: np.ndarray, b_abs: float) -> np.ndarray:
    """銀緯 ±b_abs に最も近い行の、経度の平均 (南北の平均)"""
    b = f["b"]
    i_n = int(np.argmin(np.abs(b - b_abs)))
    i_s = int(np.argmin(np.abs(b + b_abs)))
    return 0.5 * (v[..., i_n, :].mean(axis=-1) + v[..., i_s, :].mean(axis=-1))


def stats(f: dict) -> None:
    print("== 星の数 (表): 模型の見かけの件数の経度の平均 / Allen (1973)、log10 の差 ==")
    worst = 0.0
    for b_abs in (0.0, 10.0, 30.0, 90.0):
        model = longitude_mean_at(f, f["count"], b_abs)
        allen = allen_band_counts(b_abs)
        diff = np.log10(np.maximum(model, 1e-30) / allen)
        worst = max(worst, float(np.abs(diff).max()))
        print(f"  |b| {b_abs:4.0f}: " + " ".join(f"{d:+.3f}" for d in diff) + f"   (模型 {model[0]:.3g}〜{model[-1]:.3g} /deg2)")
    print(f"  最大の差 {worst:.3f} dex (合格 0.1 以下)")

    print("== 積分光: 模型の全部の星の光 (塵の後) の経度の平均 / Roach & Gordon 25 + 250 exp(-|b|/20) ==")
    # R&G の当てはめが含む等級の範囲は未確認なので、全部の星と 6.5 等より暗い星の両方で比べる
    rows, rows_faint = [], []
    faint = table.luminance((f["front"] + f["back0"] * np.exp(-f["tau_mid"][..., None] * f["k_ch"]))[..., :3])
    for b_abs in (0.0, 5.0, 10.0, 20.0, 30.0, 50.0, 90.0):
        model = float(longitude_mean_at(f, f["all_light"], b_abs))
        model_faint = float(longitude_mean_at(f, faint, b_abs))
        rg = 25.0 + 250.0 * math.exp(-b_abs / 20.0)
        rows.append(model / rg)
        rows_faint.append(model_faint / rg)
        print(f"  |b| {b_abs:4.0f}: R&G {rg:6.1f} S10、全部の星 {model:7.1f} ({model / rg:.2f})、6.5 等より暗い星 {model_faint:7.1f} ({model_faint / rg:.2f})")
    for name, r in (("全部の星", rows), ("6.5 等より暗い星", rows_faint)):
        dev = float(np.mean(np.abs(np.log(r))))
        print(f"  {name}: 比の範囲 {min(r):.2f}〜{max(r):.2f}、対数の平均の差 {dev:.3f} (合格 0.75〜1.25)")

    print("== 代表の向き: 6.5 等より暗い星 + 輝線 (塵の後)、等級 / 平方秒角 ==")
    seen = f["front"] + f["back0"] * np.exp(-f["tau_mid"][..., None] * f["k_ch"])
    y = table.luminance(seen[..., :3]) + table.luminance(f["lines"][..., :3])
    for name, l0, b0 in (("いて座の星の雲", 2.0, -4.5), ("Baade の窓", 1.0, -3.9), ("たて座の星の雲", 27.0, -2.0), ("はくちょう座", 75.0, 2.5),
                         ("ペルセウス座", 130.0, 0.0), ("反中心", 180.0, 0.0), ("りゅうこつ座", 287.0, -1.0), ("銀緯 30 度", 90.0, 30.0),
                         ("銀極", 0.0, 89.0)):
        j = int((l0 % 360.0) / 360.0 * len(f["l"]))
        i = int(np.argmin(np.abs(f["b"] - b0)))
        print(f"  {name} (l {l0}, b {b0}): {27.78 - 2.5 * math.log10(max(y[i, j], 1e-9)):.2f} 等/平方秒角 ({y[i, j]:.0f} S10、"
              f"A_V 全部 {f['tau_total'][i, j] * A_PER_TAU:.1f}、分け目 {f['split'][i, j]:.0f} pc τ_mid {f['tau_mid'][i, j]:.2f})")

    print("== 2 層の近似の誤差 (塵を 0.5 倍・2 倍にした面光、最大の比の差) ==")
    e = f["split_err"]
    band = np.abs(f["b"])[:, None] < 20.0
    for name, m in (("帯 |b|<20", band), ("全天", np.ones_like(band))):
        v = e[np.broadcast_to(m, e.shape)]
        print(f"  {name}: 中央 {np.median(v):.3f}、95 % {np.quantile(v, 0.95):.3f}、最大 {v.max():.3f}")

    print("== 縮めた表: 星と色の表を双一次で読んだ値 / 全解像の値 ==")
    hi_bytes, st_bytes = table.pack(*to_tables(f))
    high_d, star_d = table.unpack(hi_bytes, st_bytes)
    lon, lat = np.meshgrid(f["l"], f["b"])
    tau = f["tau_mid"]
    grad = np.hypot(*np.gradient(np.log(np.maximum(tau, 1e-3))))
    edge = band & (grad > np.quantile(grad[np.broadcast_to(band, grad.shape)], 0.95))
    for k in range(table.BANDS):
        n_s = table.sample(star_d["band_n"][k], lon, lat)
        l_s = table.sample(star_d["band_light"][k], lon, lat)
        dn = np.log10(np.maximum(n_s, 1e-30) / np.maximum(f["count"][k], 1e-30))
        dl = l_s / np.maximum(f["light"][k], 1e-30) - 1.0
        live = f["count"][k] > 10.0 ** table.band_n_range(k)[0]
        # 合格は光量 3 % (最も暗い帯は 15 %)、件数 0.05 dex
        print(f"  帯 {table.band_edges(k)[0]:.1f}〜{table.band_edges(k)[1]:.1f} (光量の合格 {15 if k == table.BANDS - 1 else 3} %): 帯の領域 件数 |差| 中央 {np.median(np.abs(dn[band & live])):.3f} dex "
              f"95 % {np.quantile(np.abs(dn[band & live]), 0.95):.3f}、光量 |差| 中央 {np.median(np.abs(dl[band & live])) * 100:.1f} % "
              f"95 % {np.quantile(np.abs(dl[band & live]), 0.95) * 100:.1f} %、暗黒星雲の縁 光量 95 % {np.quantile(np.abs(dl[edge & live]), 0.95) * 100:.1f} %")
    print("  解像度だけの誤差 (符号化なし、最も暗い帯の光量 |差| の 95 %: 帯の領域 / 暗黒星雲の縁):")
    weight = np.repeat(solid_angle_weights(f["b"])[:, None], len(f["l"]), axis=1)
    h, w = tau.shape
    for cols, rows_ in ((512, 256), (1024, 256), (512, 512), (1024, 512)):
        small = downsample(f["light"][-1], weight, w // cols, h // rows_)
        back = table.sample(small, lon, lat)
        dl = np.abs(back / np.maximum(f["light"][-1], 1e-30) - 1.0)
        live = f["count"][-1] > 10.0 ** table.band_n_range(table.BANDS - 1)[0]
        print(f"    {cols}x{rows_}: {np.quantile(dl[band & live], 0.95) * 100:.1f} % / {np.quantile(dl[edge & live], 0.95) * 100:.1f} % "
              f"(容量 {cols * rows_ * table.STAR_SEGMENTS * 4 / 2 ** 20:.1f} MiB)")
    y_total = table.luminance(seen[..., :3])
    y_dec = high_d["y_front"] + high_d["y_back0"] * np.exp(-high_d["tau_mid"] * f["k_ch"][1])
    q = y_dec / np.maximum(y_total, 1e-30) - 1.0
    print(f"  高解像の符号化 (Y_F + Y_B0 e^-τ / 真): |差| 中央 {np.median(np.abs(q)) * 100:.1f} %、95 % {np.quantile(np.abs(q), 0.95) * 100:.1f} %")

    print("== 帳尻 (星と色の表): 点にできる帯の光の和 / Y_stars ==")
    pts = star_d["band_light"].sum(axis=0) / np.maximum(star_d["y_stars"], 1e-30)
    print(f"  p (6 帯全部) 中央 {np.median(pts):.3f}、最大 {pts.max():.3f} (1 以下)")

    print("== 細部 ==")
    print("  " + json.dumps(detail_sigma(f), ensure_ascii=False))
    print("== 輝線と連続光の暗所視の比 S/P ==")
    lines = f["lines"]
    sp = lines[..., 3] / np.maximum(table.luminance(lines[..., :3]), 1e-30)
    live = table.luminance(lines[..., :3]) > 0.05
    print(f"  輝線 S/P: 中央 {np.median(sp[live]):.2f}、5〜95 % {np.quantile(sp[live], 0.05):.2f}〜{np.quantile(sp[live], 0.95):.2f}")
    sc = seen[..., 3] / np.maximum(y_total, 1e-30)
    print(f"  連続光 S/P: 中央 {np.median(sc):.2f}、5〜95 % {np.quantile(sc, 0.05):.2f}〜{np.quantile(sc, 0.95):.2f}")
    print(f"== 塵 == 太陽の位置の消散 {f['dust_local'] * 1000:.2f} mag/kpc、チャンネルの A/A_V (R, G, B, S) {np.round(f['k_ch'], 3)}、"
          f"模型の塵の揺らぎ σ_ln {f['far_sigma'][0]:.2f} (奥行き {f['far_sigma'][1]:.0f} pc の殻、L^-1/2 で殻ごとに)")
    i0, j0 = int(np.argmin(np.abs(f["b"]))), 0
    print(f"  銀河中心の向き (b {f['b'][i0]:.2f}) の A_V {f['tau_total'][i0, j0] * A_PER_TAU:.1f}")


def meta_path(out_dir: Path) -> Path:
    """表の要約の置き場。配布の表 (shaders/textures) の要約は tools 側、それ以外 (試しの出力) は表の隣"""
    return META_JSON if out_dir.resolve() == OUT_DIR.resolve() else out_dir / "milky_way.json"


def check_shader(meta: dict) -> None:
    """シェーダー (lib/sky/milky_way.glsl) の表の並び・符号化の定数と、生成で決まる値が表と同じか。違えば正しい値を出して止める"""
    glsl = SHADER.read_text(encoding="utf-8")

    def const(name: str) -> list[float]:
        m = re.search(rf"const (?:float|vec2|vec3) {name} = (?:vec[23]\()?([^;]*?)\)?;", glsl)
        if not m:
            raise SystemExit(f"{SHADER.name} に {name} がない")
        return [float(x) for x in m.group(1).split(",")]

    k = meta["dust_channels_rgbs"][:3]
    expected = {
        "MW_HIGH_SIZE": [table.HIGH_W, table.HIGH_H], "MW_STAR_SIZE": [table.STAR_W, table.STAR_SEG_H],
        "MW_STAR_SEGMENTS": [table.STAR_SEGMENTS], "MW_LATITUDE_STRETCH": [table.LATITUDE_STRETCH],
        "MW_SURFACE_LOG2": list(table.SURFACE_LOG2), "MW_LINE_LOG2": list(table.LINE_LOG2), "MW_TAU_MAX": [table.TAU_MAX],
        "MW_CHROMA_LOG2": list(table.CHROMA_LOG2), "MW_A_PTS_MAX": [table.A_PTS_MAX], "MW_STARS_LOG2": list(table.STARS_LOG2),
        "MW_BAND_LOG10_N_MAX_LOW": list(table.BAND_LOG10_N_MAX[:3]), "MW_BAND_LOG10_N_MAX_HIGH": list(table.BAND_LOG10_N_MAX[3:]),
        "MW_BAND_LOG10_N_SPAN": [table.BAND_LOG10_N_SPAN], "MW_FIRST_MAG": [table.FIRST_MAG], "MW_BAND_WIDTH": [table.BAND_WIDTH],
        "MW_DUST_K": k, "MW_DETAIL_SIGMA0": [meta["detail"]["sigma0_ln"]], "MW_DETAIL_SIGMA_TOTAL": [meta["detail"]["sigma_total_ln"]],
        "MW_DETAIL_RATIO": [meta["detail"]["octave_ratio"]],
        "MW_SCOTOPIC_STAR": meta["scotopic_fit"]["star"], "MW_SCOTOPIC_LINE": meta["scotopic_fit"]["line"],
    }
    bad = [f"const {name} = {', '.join(f'{v:g}' for v in want)}" for name, want in expected.items()
           if len(const(name)) != len(want) or any(abs(a - b) > 1e-5 * max(1.0, abs(b)) for a, b in zip(const(name), want))]
    if bad:
        raise SystemExit(f"{SHADER.name} の定数が表と違う:\n  " + "\n  ".join(bad))


def check(out_dir: Path) -> None:
    path = meta_path(out_dir)
    if not path.exists():
        raise SystemExit(f"{path} がない。uv run tools/gen_milky_way.py で生成する")
    meta = json.loads(path.read_text(encoding="utf-8"))
    check_shader(meta)
    now = input_digest()
    stale = [k for k in now if meta["inputs"].get(k) != now[k]]
    sizes = {"milky_way.dat": table.HIGH_W * table.HIGH_H * 4,
             "milky_way_stars.dat": table.STAR_W * table.STAR_SEG_H * table.STAR_SEGMENTS * 4}
    bad = [n for n, size in sizes.items() if not (out_dir / n).exists() or (out_dir / n).stat().st_size != size]
    if stale or bad or meta["version"] != VERSION:
        raise SystemExit(f"天の川の表が古い (入力の変更: {stale}、大きさ違い: {bad})。uv run tools/gen_milky_way.py で生成し直す")
    print("天の川の表は今の入力から作ったもの")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=OUT_DIR, help="表を書くフォルダ")
    ap.add_argument("--stats", action="store_true", help="検証の数値を出す")
    ap.add_argument("--check", action="store_true", help="書いた表が今の入力から作ったものかだけを見る")
    ap.add_argument("--no-map", action="store_true", help="塵の地図を使わず模型だけで作る")
    ap.add_argument("--fetch-map", action="store_true", help="Edenhofer の地図を取得して縮める (astropy・astropy-healpix が要る)")
    ap.add_argument("--reduce-map", action="store_true", help="取得済みの地図を縮め直す")
    ap.add_argument("--fetch-map-2kpc", action="store_true", help="2 kpc までの補助の地図を取得して縮める (dust.extend_map_2kpc で使う)")
    ap.add_argument("--fetch-map-dharmawardena", action="store_true",
                    help="Dharmawardena et al. (2024) の 2.8 kpc までの地図を取得して縮める (約 3.1 GB、dust.extend_map_dharmawardena で使う)")
    ap.add_argument("--jobs", type=int, default=None)
    args = ap.parse_args()
    if args.check:
        check(args.out)
        return
    if args.fetch_map:
        fetch_map()
    elif args.reduce_map:
        reduce_map()
    if args.fetch_map_2kpc:
        import urllib.request

        if not MAP2_FITS.exists():
            print(f"取得: {MAP2_URL} -> {MAP2_FITS} (約 4.1 GB)")
            urllib.request.urlretrieve(MAP2_URL, MAP2_FITS)
        reduce_map(MAP2_FITS, MAP2_REDUCED, MAP2_EDGE_PC)
    if args.fetch_map_dharmawardena:
        import urllib.request

        for name in DHARMA_FILES:
            path = CACHE_DIR / (DHARMA_PREFIX + name)
            if not path.exists():
                print(f"取得: {DHARMA_URL.format(name)} -> {path}")
                urllib.request.urlretrieve(DHARMA_URL.format(name), path)
        reduce_dharma()
    f = build(jobs=args.jobs, use_map=not args.no_map)
    if not f["map"]:
        print("塵の地図がない (または格子が違う) ので、模型の塵だけで作る。地図は --fetch-map で取得する")
    write(f, args.out)
    if args.stats:
        stats(f)


if __name__ == "__main__":
    main()
