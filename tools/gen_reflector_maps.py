"""
反射体の面の凹凸を、テクスチャの明るさを高さとみなして
ラプラシアン (面が光を集める・散らす度合い) の 4 段のミップと、テクセルごとの小さな面 (傾きと明るさ) にし、tools/reflector_maps.json に書く

lib/surface/reflector_light.glsl の reflectorPattern (まっすぐの反射) と reflectorFacet (リアル) が使う (表の持ち方は gen_block_properties.py が決める)
バニラのテクスチャには法線も高さも無いので明るさの勾配で代える。曲面の反射は、面から距離 d の点で光の密度が
1 + 2 d x ラプラシアン (1 次近似) になる。反射の広がりが大きいほどミップを粗くしてぼかす

リアルな模様の小さな面 (16x16):
- 傾き: 鉱物と金は明るさの勾配 (高い方から低い方へ法線が傾く) を二乗平均平方根 1 にそろえた値。鉄 (銅と ID を共有) は額縁の形で、
  外周の 1 テクセルを外向きに 1、中は 0 (平ら)。明るさを高さとみなすと暗い額縁が溝になり、光を集める凹面になる (実物は縁が盛り上がり外へ丸い)
- 明るさ: ブロックの平均に対する比 - 1。反射の明るさの模様 (鉄の横縞) に使う
- 広がり: 傾きの単位に対するローブの半幅。額縁は丸い縁なので広く、鉱物の面は平らな小さな面なので狭い

jar は読むだけ。バージョンを上げた時だけ実行し、結果の JSON をリポジトリに入れる (画像は入らない)
使い方: uv run tools/gen_reflector_maps.py <client.jar>
"""

from __future__ import annotations

import io
import json
import sys
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from id_tables import REFLECTORS, REFLECTOR_FRAMED  # noqa: E402
from lib.paths import ROOT  # noqa: E402

OUT = ROOT / "tools" / "reflector_maps.json"
SIZE = 16
LEVELS = 4
# ブロックの凹凸の強さの基準: 最も細かい段のラプラシアン (明るさ / ブロック^2) の二乗平均平方根がこの値のブロックを 1 とする
NORM = 50.0
# 傾きの 6bit の符号付きの最大値と、明るさの 4bit の符号付きの最大値
TILT_STEPS = 31
BRIGHT_STEPS = 7
# 勾配の傾きの上限 (二乗平均平方根 1 に対して)。孤立した明るい点の勾配だけが飛び抜けて量子化の段を潰さず、散らす標本の分布の外へ出ないように
TILT_CLIP = 1.5
# 額縁の縁の傾き (傾きの単位)。丸い縁は外へ大きく傾き、光を隣の面へ広げる
FRAME_TILT = 1.5
# 額縁の中の傾きの二乗平均平方根 (傾きの単位)。横縞の段差でわずかに傾き、芯の多くが近くの筋とムラに散る (像の縁がくっきりした帯にならない)
FRAMED_INNER = 0.35
# ローブの半幅 (傾きの単位に対する比)。表の語 217 に残すが、光の側から積むコースティクス (lib/surface/reflector_caustic.glsl) になってからシェーダーは読まない
SIGMA_FRAMED = 0.8
SIGMA_FACET = 0.8
LUMA = np.array([0.2126, 0.7152, 0.0722])


def laplacian_levels(lum: np.ndarray) -> list[np.ndarray]:
    """明るさを 2x2 の平均で粗くしながら、各段の周期的なラプラシアンを返す (ブロックの面は同じテクスチャで繰り返す)"""
    laps = []
    h = lum
    for m in range(LEVELS):
        step = (2**m) / SIZE
        laps.append((np.roll(h, 1, 0) + np.roll(h, -1, 0) + np.roll(h, 1, 1) + np.roll(h, -1, 1) - 4.0 * h) / (step * step))
        h = h.reshape(h.shape[0] // 2, 2, h.shape[1] // 2, 2).mean(axis=(1, 3))
    # 段ごとに二乗平均平方根を 1 にそろえ、ブロックの凹凸の相対の強さ (最も細かい段の二乗平均平方根 / NORM) を掛ける。
    # 粗くぼかした段は物理どおりだと凹凸が平均に消えるが、遠くでも大きくぼけた模様として残すため段の強さを落とさない
    rms = [float(np.sqrt((v**2).mean())) for v in laps]
    contrast = rms[0] / NORM
    return [v / max(r, 1e-9) * contrast for v, r in zip(laps, rms)]


def facet_tilts(lum: np.ndarray, framed: bool) -> tuple[np.ndarray, np.ndarray]:
    """テクセルごとの法線の傾き (u, v。行 = v は下向き、列 = u)"""
    step = 1.0 / SIZE
    gu = (np.roll(lum, -1, 1) - np.roll(lum, 1, 1)) / (2.0 * step)
    gv = (np.roll(lum, -1, 0) - np.roll(lum, 1, 0)) / (2.0 * step)
    if framed:
        # 中は周りの額縁を含めない勾配 (明るい方から離れる向き) を二乗平均平方根 FRAMED_INNER に
        inner = np.zeros((SIZE, SIZE), dtype=bool)
        inner[2:-2, 2:-2] = True
        rms = max(float(np.sqrt((gu[inner] ** 2 + gv[inner] ** 2).mean())), 1e-9)
        tu = np.where(inner, -gu / rms * FRAMED_INNER, 0.0)
        tv = np.where(inner, -gv / rms * FRAMED_INNER, 0.0)
        tu[:, 0] = -1.0
        tu[:, -1] = 1.0
        tv[0, :] = -1.0
        tv[-1, :] = 1.0
        # 外周は外向きに FRAME_TILT。角は斜め外向きで、大きさは辺と同じ
        ring = ~np.pad(np.ones((SIZE - 2, SIZE - 2), dtype=bool), 1, constant_values=False)
        n = np.maximum(np.sqrt(tu**2 + tv**2), 1.0)
        tu = np.where(ring, tu / n * FRAME_TILT, tu)
        tv = np.where(ring, tv / n * FRAME_TILT, tv)
        return tu, tv
    # 法線は明るい (高い) 方から離れる向きに傾く
    rms = max(float(np.sqrt((gu**2 + gv**2).mean())), 1e-9)
    return np.clip(-gu / rms, -TILT_CLIP, TILT_CLIP), np.clip(-gv / rms, -TILT_CLIP, TILT_CLIP)


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("使い方: uv run tools/gen_reflector_maps.py <client.jar>")
    jar = Path(sys.argv[1])
    z = zipfile.ZipFile(jar)
    lines = []
    for name in dict.fromkeys(r.texture for r in REFLECTORS if r.texture):
        img = Image.open(io.BytesIO(z.read(f"assets/minecraft/textures/block/{name}.png"))).convert("RGBA")
        if img.size != (SIZE, SIZE):
            raise SystemExit(f"{name}: {img.size} (16x16 のテクスチャだけ扱う)")
        pixels = np.asarray(img)
        solid = pixels[:, :, 3] >= 128
        lum = pixels[:, :, :3] / 255.0 @ LUMA
        # 抜きの色を高さに入れると、実在しない面の境目の段差で強い集光が出る
        if not solid.all():
            lum = np.where(solid, lum, lum[solid].mean())
        levels = laplacian_levels(lum)
        scales = [max(float(np.abs(v).max()), 1e-3) for v in levels]
        packed = [np.rint(v / s * 127.0).astype(int).ravel().tolist() for v, s in zip(levels, scales)]
        framed = name in REFLECTOR_FRAMED
        tu, tv = facet_tilts(lum, framed)
        tilt_scale = max(float(np.abs(tu).max()), float(np.abs(tv).max()), 1e-3)
        bright = lum / lum.mean() - 1.0
        bright_scale = max(float(np.abs(bright).max()), 1e-3)
        qu = np.rint(tu / tilt_scale * TILT_STEPS).astype(int).ravel()
        qv = np.rint(tv / tilt_scale * TILT_STEPS).astype(int).ravel()
        qb = np.rint(bright / bright_scale * BRIGHT_STEPS).astype(int).ravel()
        entry = {"block": name, "scales": [round(s, 4) for s in scales], "levels": packed,
                 "facet_scales": [round(tilt_scale / TILT_STEPS, 6), round(bright_scale / BRIGHT_STEPS, 6),
                                  SIGMA_FRAMED if framed else SIGMA_FACET],
                 "facets": [[int(a), int(b), int(c)] for a, b, c in zip(qu, qv, qb)]}
        if not solid.all():
            entry["opaque"] = [int(row) for row in solid @ (1 << np.arange(SIZE))]
        lines.append(f'  "{name}": ' + json.dumps(entry))
    OUT.write_text('{\n "source": ' + json.dumps(jar.name) + f',\n "norm": {NORM},\n "maps": {{\n' + ",\n".join(lines) + "\n }\n}\n",
                   encoding="utf-8", newline="\n")
    print(f"{OUT.relative_to(ROOT)}: {len(lines)} ブロック")


if __name__ == "__main__":
    main()
