import math
import sys
from pathlib import Path

import numpy as np
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import gen_milky_way as gen
from lib import milky_way_table as table


def test_log_codes_round_trip():
    v = np.geomspace(2.0 ** -3.9, 2.0 ** 11.9, 500)
    back = table.decode_log2(table.encode_log2(v, table.SURFACE_LOG2), table.SURFACE_LOG2)
    step = (table.SURFACE_LOG2[1] - table.SURFACE_LOG2[0]) / 254.0
    assert np.all(np.abs(np.log2(back / v)) <= 0.5 * step + 1e-9)
    assert table.decode_log2(table.encode_log2(np.array([0.0, 1e-9]), table.SURFACE_LOG2), table.SURFACE_LOG2).tolist() == [0.0, 0.0]


def test_band_codes_keep_light_with_count():
    for k in range(table.BANDS):
        lo, hi = table.band_n_range(k)
        n = 10.0 ** np.linspace(lo + 0.1, hi - 0.1, 50)
        f_dim, f_bright = table.band_flux_range(k)
        mean = f_dim + np.linspace(0.05, 0.95, 50) * (f_bright - f_dim)
        n2, l2 = table.decode_bands(*table.encode_bands(n, n * mean, k), k)
        assert np.all(np.abs(np.log10(n2 / n)) <= 0.5 * table.BAND_LOG10_N_SPAN / 254.0 + 1e-9)
        # 光量の誤差は件数の誤差と平均の明るさの刻み (1/255) の和に収まる
        assert np.all(np.abs(l2 / (n * mean) - 1.0) < 0.03)


def test_chroma_codes():
    rgb = np.array([[1.2, 1.0, 0.7], [0.9, 1.0, 1.3]])
    back = table.decode_chroma(*table.encode_chroma(rgb))
    expect = rgb / table.luminance(rgb)[:, None]
    assert np.allclose(back, expect, rtol=0.02)
    lines = np.array([[4.7, 0.0, 0.0], [2.0, 1.0, 0.8]])
    back = table.decode_line_chroma(*table.encode_line_chroma(lines))
    assert np.allclose(back, lines / table.luminance(lines)[:, None], rtol=0.03, atol=0.02)


def test_pack_sizes_and_sample():
    h, w = table.HIGH_H, table.HIGH_W
    lv = table.table_l(w)
    high = {"y_front": np.ones((h, w)), "y_back0": np.ones((h, w)), "tau_mid": np.zeros((h, w)), "y_line": np.zeros((h, w))}
    sh, sw = table.STAR_SEG_H, table.STAR_W
    star = {"band_n": np.ones((table.BANDS, sh, sw)), "band_light": np.ones((table.BANDS, sh, sw)) * 0.1,
            "rgb_front": np.ones((sh, sw, 3)), "rgb_back0": np.ones((sh, sw, 3)), "rgb_line": np.ones((sh, sw, 3)),
            "a_pts": np.zeros((sh, sw)), "y_stars": np.ones((sh, sw))}
    hi, st = table.pack(high, star)
    assert len(hi) == 4 * 2 ** 20 and len(st) == int(2.5 * 2 ** 20)
    # texel の中心で読むと値そのもの、経度は 360 度で繰り返す
    field = np.arange(h * w, dtype=float).reshape(h, w)
    b = table.table_b(h)
    assert table.sample(field, lv[5], b[7]) == pytest.approx(field[7, 5])
    assert table.sample(field, lv[5] + 360.0, b[7]) == pytest.approx(field[7, 5])


def test_line_colors():
    ha = gen.line_rgbs(656.28)
    assert ha[:3] == pytest.approx([1.0 / 0.2126, 0.0, 0.0], rel=1e-3)
    # 暗所視の比: Hα はほぼ 0、Hβ と [OIII] は大きい (CIE の原表で 0.014・12.1・7.3。等色関数は解析の近似なので幅を持たせる)
    assert ha[3] < 0.03
    assert 9.0 < gen.line_rgbs(486.13)[3] < 15.0
    assert 5.5 < gen.line_rgbs(500.68)[3] < 9.5
    # 1 R の Hα は明所視で約 0.015 S10
    assert gen.rayleigh_s10(656.28) == pytest.approx(0.015, rel=0.25)


def test_luminosity_functions_are_cumulative():
    lf = gen.luminosity_functions(gen.load_model())
    for name in gen.POPULATIONS:
        count, light = lf[name]
        assert np.all(np.diff(count) >= 0) and np.all(np.diff(light[:, 0]) >= 0)
    total = sum(lf[name][0][-1] for name in gen.POPULATIONS)
    # 太陽の近くの星の数の密度は 0.1 個 / pc^3 程度
    assert 0.03 < total < 0.3


@pytest.fixture(scope="module")
def rows():
    b = table.table_b(table.HIGH_H)
    picks = [int(np.argmin(np.abs(b - v))) for v in (-2.0, 40.0)]
    return gen.build(rows=picks, jobs=1, use_map=False)


def test_row_balance(rows):
    seen = rows["front"] + rows["back0"] * np.exp(-rows["tau_mid"][..., None] * rows["k_ch"])
    y_stars = table.luminance(seen[..., :3])
    # 点にできる 6 帯の光は 6.5 等より暗い星の光の一部
    assert np.all(rows["light"].sum(axis=0) <= y_stars * 1.0001)
    assert np.all(rows["count"] > 0)
    # 2 層を戻すと塵の後の光 (分け目の手前 + 奥) になる。奥の光は τ_mid の前
    assert np.all(rows["tau_mid"] <= table.TAU_MAX + 1e-9)
    assert np.all(rows["back0"] >= 0.0)


def test_row_counts_near_allen(rows):
    i = int(np.argmin(np.abs(rows["b"] - 40.0)))
    model = rows["count"][:, i, :].mean(axis=1)
    allen = gen.allen_band_counts(abs(float(rows["b"][i])))
    assert np.all(np.abs(np.log10(model / allen)) < 0.3)


def test_build_is_deterministic(rows):
    again = gen.build(rows=[int(np.argmin(np.abs(table.table_b(table.HIGH_H) + 2.0)))], jobs=1, use_map=False)
    assert np.array_equal(again["count"][:, 0], rows["count"][:, 0])
    assert np.array_equal(again["lines"][0], rows["lines"][0])


def test_distance_grid_has_map_edge():
    edges = gen.distance_grid()
    assert np.any(np.isclose(edges, gen.MAP_EDGE_PC))
    assert len(edges) == gen.S_STEPS + 1 and np.all(np.diff(edges) > 0)
    ratio = edges[1:] / edges[:-1]
    assert ratio.max() / ratio.min() < 1.01
    assert math.isclose(edges[0], gen.S_MIN) and math.isclose(edges[-1], gen.S_MAX)
