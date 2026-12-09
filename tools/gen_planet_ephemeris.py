"""
惑星の暦の表 (shaders/textures/planet_ephemeris.dat, Iris の customTexture で読む RGBA32F の生データ) を生成する
シェーダーは shaders/lib/sky/planet_ephemeris.glsl (prepare1) が読む

- 日心の位置は JPL "Approximate Positions of the Planets" Table 2a/2b のケプラー要素 (tools/planet_elements.csv) で、
  どの日付でも連続に動く。地球は地球と月の重心の要素で求める
- 精密な期間 (2026-01-01 から 25 年) は、JPL Horizons (DE441) の日心の位置 (地球は地球中心) との差を区間ごとの
  Chebyshev 多項式で足す。最後の 1 年で差を 0 に下ろし、期間の外の近似へつなぐ
- 木星の 4 衛星は Horizons の木星中心の位置から、平均の軌道面の円軌道と平均経度 (元期と 1 日の回転) を当てはめる
- 平均経度・自転角は 1 周を 2^32 とする固定小数で持ち、uint の掛け算の折り返しで周回を落とす (float の日数の積では精度が足りない)。
  当てはめは同じ固定小数の式に対して行うので、丸めの差も補正に入る

生データの並び (texel は RGBA の float32、x が最速で幅 WIDTH)
- 天体 k (0 水星, 1 金星, 2 地球, 3 火星, 4 木星, 5 土星, 6 天王星, 7 海王星) の要素 BODY_TEXELS texel (先頭 k * BODY_TEXELS)
  0: (a, a の変化, e, e の変化)  1: (I, I の変化, 昇交点, その変化)  2: (近日点経度, その変化, b, f)  3: (c, s, 平均経度の 1 日 (rad), 0)
  4: 平均経度の固定小数 (元期の上位 16 bit, 下位 16 bit, 1 日の上位, 下位)  5: 補正 (最初の係数の texel, 区間の日数, 係数の数, 区間の数)
  変化は 1 世紀あたり、角は rad (b は rad/世紀^2、f は rad/世紀)
- MOON_FIRST から衛星 m ごとに 3 texel: (平均経度の固定小数 4 つ), (1 日の回転 (rad), 軌道半径 (木星の赤道半径), 照度の比, 衛星の半径 (木星の赤道半径)),
  (軌道面の北極 xyz, 0)
- JUPITER_ROTATION: 木星の System III の自転角の固定小数 4 つ、続く texel が (1 日の回転 (rad), 0, 0, 0)
- PLANET_LOOK_FIRST から惑星 p (0 水星, 1 金星, 2 火星, 3 木星, 4 土星, 5 天王星, 6 海王星) ごとに 2 texel:
  (線形 sRGB の色 (輝度 1), 位相の陰影の Lommel-Seeliger の割合), (赤道半径 km, 0, 0, 0)
- COEFFICIENT_FIRST から補正の係数: 区間ごとに係数の数だけ (x, y, z, 0) (黄道座標、au)

使い方: uv run tools/gen_planet_ephemeris.py   (Horizons の応答は tools/.cache/horizons/ に置き、2 回目から読み直す)
"""

from __future__ import annotations

import csv
import math
import re
import urllib.parse
import urllib.request

import numpy as np

from gen_star_catalog import star_color
from lib.paths import CACHE, ROOT

SRC = ROOT / "tools" / "planet_elements.csv"
OUT_DAT = ROOT / "shaders" / "textures" / "planet_ephemeris.dat"
SHADER = ROOT / "shaders" / "lib" / "sky" / "planet_ephemeris.glsl"
HORIZONS = "https://ssd.jpl.nasa.gov/api/horizons.api"
HORIZONS_CACHE = CACHE / "horizons"
# shaders.properties の customTexture.planetEphemerisTex と揃える
WIDTH = 256
HEIGHT = 36
BODY_TEXELS = 6
MOON_FIRST = 48
JUPITER_ROTATION = 60
PLANET_LOOK_FIRST = 64
COEFFICIENT_FIRST = 256

J2000_JD = 2451545.0
# 精密な期間の始め (2026-01-01 0 時 TDB) と長さ。ワールドの 0 日目がこの日 (star_frame.glsl の STAR_EPOCH_DAYS)
TABLE_START_DAY = 9496.5
TABLE_DAYS = 9132
TABLE_FADE_DAYS = 366.0
SAMPLE_HOURS = 6
FIXED_ONE = 2.0 ** 32
BODIES = ("199", "299", "399", "499", "599", "699", "799", "899")
# 補正の区間 (日) と係数の数。日心の位置の当てはめ誤差を、最も近づいた時の地心の距離で割って 0.1 秒角以下になる最も粗い組。
# 地球は月による地球中心の揺れ (27.3 日、約 4700 km) を含むので細かい。木星と土星の 1e-6 au 前後の残りは衛星による本体の揺れ
INTERVALS = ((32, 7), (64, 7), (16, 7), (128, 7), (256, 7), (256, 7), (512, 7), (512, 7))
OBLIQUITY = math.radians(84381.448 / 3600.0)

# 衛星: Horizons の ID と V(1,0) (Horizons の天体情報)、半径 km (JPL の衛星の物理値)
MOONS = (("501", -1.68, 1821.49), ("502", -1.41, 1560.80), ("503", -2.09, 2631.20), ("504", -1.05, 2410.30))
MOON_SAMPLE_HOURS = 12
JUPITER_RADIUS_KM = 71492.0
AU_KM = 149597870.7
# 木星の System III の自転角 W = 284.95 + 870.5360000 d (Archinal et al. 2018、IAU WGCCRE 2015)
JUPITER_W0 = 284.95
JUPITER_W_RATE = 870.5360000

# 惑星の色: Johnson B, V と Cousins Rc の等級 (Mallama et al. 2017 Table 3 の Reference) と太陽の色
# ((B-V) 0.653、(V-Rc) 0.352、Ramirez et al. 2012) から、帯域ごとの反射率の比を太陽の色に掛ける
SUN_B_V = 0.653
SUN_V_RC = 0.352
PLANETS = (
    # 名前, B, V, Rc, Lommel-Seeliger の割合 (表土の水星は月に近く、雲の惑星は周縁が暗い), 赤道半径 km (Horizons の天体情報)
    ("Mercury", 0.28, -0.69, -1.21, 0.8, 2440.53),
    ("Venus", -3.68, -4.38, -4.73, 0.3, 6051.893),
    ("Mars", -0.24, -1.60, -2.42, 0.5, 3396.19),
    ("Jupiter", -8.54, -9.40, -9.75, 0.15, 71492.0),
    ("Saturn", -7.84, -8.91, -9.59, 0.15, 60268.0),
    ("Uranus", -6.61, -7.11, -6.84, 0.0, 25559.0),
    ("Neptune", -6.55, -6.94, -6.61, 0.0, 24766.0),
)


def horizons(name: str, params: dict[str, str]) -> str:
    """Horizons の API の応答 (テキスト)。キャッシュがあれば読む"""
    path = HORIZONS_CACHE / f"{name}.txt"
    if path.exists():
        return path.read_text(encoding="utf-8")
    query = {"format": "text", "MAKE_EPHEM": "YES", "OBJ_DATA": "YES", **{k: f"'{v}'" for k, v in params.items()}}
    with urllib.request.urlopen(f"{HORIZONS}?{urllib.parse.urlencode(query)}", timeout=300) as response:
        text = response.read().decode("utf-8")
    if "$$SOE" not in text:
        raise SystemExit(f"Horizons の応答に表がない ({name}):\n{text[:2000]}")
    HORIZONS_CACHE.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    return text


def vectors(name: str, command: str, center: str, plane: str, step_hours: int) -> tuple[np.ndarray, np.ndarray]:
    """(J2000 からの日数 (TDB), 位置 au) の列"""
    start = TABLE_START_DAY + J2000_JD
    text = horizons(name, {
        "COMMAND": command, "EPHEM_TYPE": "VECTORS", "CENTER": center, "REF_PLANE": plane, "REF_SYSTEM": "ICRF",
        "START_TIME": f"JD{start}", "STOP_TIME": f"JD{start + TABLE_DAYS}", "STEP_SIZE": f"{step_hours} h",
        "VEC_TABLE": "1", "OUT_UNITS": "AU-D", "CSV_FORMAT": "YES", "VEC_LABELS": "NO",
    })
    rows = text.split("$$SOE", 1)[1].split("$$EOE", 1)[0].strip().splitlines()
    table = np.array([[float(row.split(",")[i]) for i in (0, 2, 3, 4)] for row in rows])
    return table[:, 0] - J2000_JD, table[:, 1:]


def load_elements() -> list[dict[str, float]]:
    with SRC.open(encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(r for r in f if not r.startswith("#")))
    return [{k: (v if k == "body" else float(v)) for k, v in row.items()} for row in rows]


def fixed(value_rev: float) -> int:
    return int(round(value_rev * FIXED_ONE)) % (1 << 32)


def fixed_rate(rate_deg_per_day: float) -> int:
    return int(round(rate_deg_per_day / 360.0 * FIXED_ONE)) % (1 << 32)


def fixed_angle(start_fixed: int, rate_fixed: int, rate_rad: float, day: np.ndarray) -> np.ndarray:
    """シェーダーと同じ: 整数の日は固定小数の折り返し、端数の日は float の積"""
    day_int = np.floor(day).astype(np.int64)
    whole = (start_fixed + rate_fixed * day_int) % (1 << 32)
    return whole * (2.0 * math.pi / FIXED_ONE) + rate_rad * (day - day_int)


def kepler(el: dict[str, float], day: np.ndarray) -> np.ndarray:
    """Table 2a/2b の日心位置 (J2000 の黄道座標、au)。planet_ephemeris.glsl の planetKepler と同じ式"""
    t = day / 36525.0
    a = el["a"] + el["a_dot"] * t
    e = el["e"] + el["e_dot"] * t
    inc = np.radians(el["I"] + el["I_dot"] * t)
    node = np.radians(el["node"] + el["node_dot"] * t)
    peri = np.radians(el["peri"] + el["peri_dot"] * t)
    rate = el["L_dot"] / 36525.0
    mean_lon = fixed_angle(fixed(el["L"] / 360.0), fixed_rate(rate), math.radians(rate), day)
    ft = np.radians(el["f"] * t)
    m = mean_lon - peri + np.radians(el["b"] * t * t + el["c"] * np.cos(ft) + el["s"] * np.sin(ft))
    m = np.remainder(m + math.pi, 2.0 * math.pi) - math.pi
    ecc = m + e * np.sin(m)
    for _ in range(4):
        ecc -= (ecc - e * np.sin(ecc) - m) / (1.0 - e * np.cos(ecc))
    xp = a * (np.cos(ecc) - e)
    yp = a * np.sqrt(1.0 - e * e) * np.sin(ecc)
    w = peri - node
    cw, sw, cn, sn, ci, si = np.cos(w), np.sin(w), np.cos(node), np.sin(node), np.cos(inc), np.sin(inc)
    x = (cw * cn - sw * sn * ci) * xp + (-sw * cn - cw * sn * ci) * yp
    y = (cw * sn + sw * cn * ci) * xp + (-sw * sn + cw * cn * ci) * yp
    z = (sw * si) * xp + (cw * si) * yp
    return np.stack([x, y, z], axis=-1)


def fade(day: np.ndarray) -> np.ndarray:
    """補正の重み。期間の最後の TABLE_FADE_DAYS で 0 へ (planet_ephemeris.glsl と同じ)"""
    return np.clip((TABLE_START_DAY + TABLE_DAYS - day) / TABLE_FADE_DAYS, 0.0, 1.0)


def fit_residual(day: np.ndarray, residual: np.ndarray, interval: int, count: int) -> tuple[np.ndarray, float]:
    """区間ごとの Chebyshev の係数 (区間, 係数, xyz) と、標本点の最大誤差 (au)"""
    n = math.ceil(TABLE_DAYS / interval)
    coeffs = np.zeros((n, count, 3))
    worst = 0.0
    local = day - TABLE_START_DAY
    for k in range(n):
        sel = (local >= k * interval - 1e-6) & (local <= (k + 1) * interval + 1e-6)
        x = 2.0 * (local[sel] - k * interval) / interval - 1.0
        for axis in range(3):
            c = np.polynomial.chebyshev.chebfit(x, residual[sel, axis], count - 1)
            coeffs[k, :, axis] = c
            worst = max(worst, float(np.max(np.abs(np.polynomial.chebyshev.chebval(x, c) - residual[sel, axis]))))
    return coeffs, worst


def fit_moon(command: str) -> dict:
    day, pos = vectors(f"moon{command}", command, "500@599", "FRAME", MOON_SAMPLE_HOURS)
    km = pos * AU_KM
    pole = np.cross(km[:-1], km[1:]).sum(axis=0)
    pole /= np.linalg.norm(pole)
    node = np.cross([0.0, 0.0, 1.0], pole)
    node /= np.linalg.norm(node)
    other = np.cross(pole, node)
    lon = np.arctan2(km @ other, km @ node)
    rate, start = np.polyfit(day, np.unwrap(lon), 1)
    rate_fixed = fixed_rate(math.degrees(rate))
    start_fixed = fixed((start / (2.0 * math.pi)) % 1.0)
    model = fixed_angle(start_fixed, rate_fixed, rate, day)
    error = np.degrees(np.abs(np.angle(np.exp(1j * (lon - model)))))
    distance = np.linalg.norm(km, axis=1)
    radius = float(np.mean(distance))
    print(f"衛星 {command}: 周期 {2 * math.pi / rate:.6f} 日、半径 {radius:.0f} km、平均経度の最大のずれ {error.max():.3f} 度、"
          f"半径の最大のずれ {np.max(np.abs(distance - radius)):.0f} km、軌道面の傾きの最大 "
          f"{np.degrees(np.max(np.abs(np.arcsin(km @ pole / distance)))):.3f} 度")
    return {"start": start_fixed, "rate_fixed": rate_fixed, "rate": rate, "radius": radius / JUPITER_RADIUS_KM, "pole": pole}


def split16(value: int) -> tuple[float, float]:
    return float(value >> 16), float(value & 0xFFFF)


def planet_color(b: float, v: float, rc: float) -> np.ndarray:
    """太陽の色に B・V・Rc の反射率の比を掛けた線形 sRGB (輝度 1)"""
    reflect_b = 10.0 ** (-0.4 * ((b - v) - SUN_B_V))
    reflect_r = 10.0 ** (-0.4 * ((rc - v) + SUN_V_RC))
    rgb = star_color(SUN_B_V) * np.array([reflect_r, 1.0, reflect_b])
    return rgb / (0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2])


def main() -> None:
    glsl = SHADER.read_text(encoding="utf-8")
    for name, value in (("PLANET_EPHEMERIS_WIDTH", WIDTH), ("PLANET_BODY_TEXELS", BODY_TEXELS), ("PLANET_MOON_FIRST", MOON_FIRST),
                        ("PLANET_JUPITER_ROTATION", JUPITER_ROTATION), ("PLANET_LOOK_FIRST", PLANET_LOOK_FIRST),
                        ("PLANET_TABLE_START_DAY", TABLE_START_DAY), ("PLANET_TABLE_DAYS", TABLE_DAYS),
                        ("PLANET_TABLE_FADE_DAYS", TABLE_FADE_DAYS)):
        m = re.search(rf"const (?:int|float) {name} = ([\d.]+);", glsl)
        if not m or float(m.group(1)) != value:
            raise SystemExit(f"{SHADER.name} の {name} が {value} でない")

    data = np.zeros((WIDTH * HEIGHT, 4), dtype=np.float64)
    cursor = COEFFICIENT_FIRST
    for k, (el, command, (interval, count)) in enumerate(zip(load_elements(), BODIES, INTERVALS)):
        day, pos = vectors(f"helio{command}", command, "500@10", "ECLIPTIC", SAMPLE_HOURS)
        residual = pos - kepler(el, day)
        coeffs, worst = fit_residual(day, residual, interval, count)
        print(f"{el['body']}: 近似の差の最大 {np.max(np.linalg.norm(residual, axis=1)):.2e} au、"
              f"補正の当てはめ誤差 {worst:.2e} au、区間 {interval} 日 x {len(coeffs)}、係数 {count}")
        rate = el["L_dot"] / 36525.0
        base = k * BODY_TEXELS
        data[base] = (el["a"], el["a_dot"], el["e"], el["e_dot"])
        data[base + 1] = np.radians([el["I"], el["I_dot"], el["node"], el["node_dot"]])
        data[base + 2] = np.radians([el["peri"], el["peri_dot"], el["b"], el["f"]])
        data[base + 3] = (math.radians(el["c"]), math.radians(el["s"]), math.radians(rate), 0.0)
        data[base + 4] = (*split16(fixed(el["L"] / 360.0)), *split16(fixed_rate(rate)))
        data[base + 5] = (cursor, interval, count, len(coeffs))
        flat = coeffs.reshape(-1, 3)
        if cursor + len(flat) > len(data):
            raise SystemExit(f"表が {WIDTH}x{HEIGHT} に入らない。HEIGHT と shaders.properties を増やす")
        data[cursor:cursor + len(flat), :3] = flat
        cursor += len(flat)

    for m, (command, v10, radius_km) in enumerate(MOONS):
        moon = fit_moon(command)
        base = MOON_FIRST + 3 * m
        data[base] = (*split16(moon["start"]), *split16(moon["rate_fixed"]))
        data[base + 1] = (moon["rate"], moon["radius"], 10.0 ** (-0.4 * v10), radius_km / JUPITER_RADIUS_KM)
        data[base + 2] = (*moon["pole"], 0.0)
    data[JUPITER_ROTATION] = (*split16(fixed((JUPITER_W0 / 360.0) % 1.0)), *split16(fixed_rate(JUPITER_W_RATE)))
    data[JUPITER_ROTATION + 1] = (math.radians(JUPITER_W_RATE), 0.0, 0.0, 0.0)

    for p, (name, b, v, rc, lommel, radius_km) in enumerate(PLANETS):
        color = planet_color(b, v, rc)
        data[PLANET_LOOK_FIRST + 2 * p] = (*color, lommel)
        data[PLANET_LOOK_FIRST + 2 * p + 1] = (radius_km, 0.0, 0.0, 0.0)
        print(f"{name}: 色 {np.round(color, 3)}")

    print(f"texel {cursor} / {WIDTH * HEIGHT}")
    OUT_DAT.write_bytes(data.astype("<f4").tobytes())


if __name__ == "__main__":
    main()
