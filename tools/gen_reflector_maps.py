"""
反射体 (鉄・ラピスラズリ・エメラルド・ダイヤモンド・金のブロック) の面の凹凸を、テクスチャの明るさを高さとみなして
ラプラシアン (面が光を集める・散らす度合い) の 4 段のミップと、小さな面の傾き (8x8・4x4・2x2 の 3 段) にし、tools/reflector_maps.json に書く

lib/surface/reflector_light.glsl の reflectorPattern (まっすぐの反射) と reflectorScatter (リアル) が使う (表の持ち方は gen_block_properties.py が決める)
バニラのテクスチャには法線も高さも無いので明るさの勾配で代える。曲面の反射は、面から距離 d の点で光の密度が
1 + 2 d x ラプラシアン (1 次近似) になる。反射の広がりが大きいほどミップを粗くしてぼかす
傾きは小さな面の中の明るさの勾配の平均 (高い方から低い方へ法線が傾く)。段ごとに大きさの二乗平均平方根をそろえ、
最も細かい勾配の二乗平均平方根 / TILT_NORM のブロックの凹凸の相対の強さを掛ける (遠くで粗い段を使っても散り方が消えない)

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
from lib.paths import ROOT  # noqa: E402

OUT = ROOT / "tools" / "reflector_maps.json"
# ブロック ID (lib/ids/block_ids.glsl の BLOCK_METAL、BLOCK_DECOR_LAPIS..GOLD) とテクスチャの対。ID 10 は銅ブロックと同じ ID
BLOCKS = {10: "iron_block", 13: "lapis_block", 14: "emerald_block", 15: "diamond_block", 16: "gold_block"}
SIZE = 16
LEVELS = 4
# ブロックの凹凸の強さの基準: 最も細かい段のラプラシアン (明るさ / ブロック^2) の二乗平均平方根がこの値のブロックを 1 とする
NORM = 50.0
# 傾きの段 (1 = 8x8、2 = 4x4、3 = 2x2) と、強さの基準 (最も細かい段の勾配の二乗平均平方根、明るさ / ブロック)
TILT_LEVELS = (1, 2, 3)
TILT_NORM = 1.0
# 傾きの 4bit の符号付きの最大値
TILT_STEPS = 7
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


def tilt_levels(lum: np.ndarray) -> list[tuple[np.ndarray, np.ndarray]]:
    """小さな面ごとの法線の傾き (u, v。行 = v は下向き、列 = u)。段ごとに大きさの二乗平均平方根をブロックの相対の強さにそろえる"""
    step = 1.0 / SIZE
    gu = (np.roll(lum, -1, 1) - np.roll(lum, 1, 1)) / (2.0 * step)
    gv = (np.roll(lum, -1, 0) - np.roll(lum, 1, 0)) / (2.0 * step)
    contrast = float(np.sqrt((gu**2 + gv**2).mean())) / TILT_NORM
    out = []
    for level in TILT_LEVELS:
        n = SIZE >> level
        k = SIZE // n
        # 法線は明るい (高い) 方から離れる向きに傾く
        tu = -gu.reshape(n, k, n, k).mean(axis=(1, 3))
        tv = -gv.reshape(n, k, n, k).mean(axis=(1, 3))
        rms = max(float(np.sqrt((tu**2 + tv**2).mean())), 1e-9)
        out.append((tu / rms * contrast, tv / rms * contrast))
    return out


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("使い方: uv run tools/gen_reflector_maps.py <client.jar>")
    jar = Path(sys.argv[1])
    z = zipfile.ZipFile(jar)
    lines = []
    for block_id, name in BLOCKS.items():
        img = Image.open(io.BytesIO(z.read(f"assets/minecraft/textures/block/{name}.png"))).convert("RGB")
        if img.size != (SIZE, SIZE):
            raise SystemExit(f"{name}: {img.size} (16x16 のテクスチャだけ扱う)")
        lum = np.asarray(img, dtype=np.float64) / 255.0 @ LUMA
        levels = laplacian_levels(lum)
        scales = [max(float(np.abs(v).max()), 1e-3) for v in levels]
        packed = [np.rint(v / s * 127.0).astype(int).ravel().tolist() for v, s in zip(levels, scales)]
        tilts = []
        tilt_scales = []
        for tu, tv in tilt_levels(lum):
            s = max(float(np.abs(tu).max()), float(np.abs(tv).max()), 1e-3)
            qu = np.rint(tu / s * TILT_STEPS).astype(int).ravel()
            qv = np.rint(tv / s * TILT_STEPS).astype(int).ravel()
            tilts.append([[int(a), int(b)] for a, b in zip(qu, qv)])
            tilt_scales.append(round(s, 4))
        entry = {"block": name, "scales": [round(s, 4) for s in scales], "levels": packed,
                 "tilt_scales": tilt_scales, "tilts": tilts}
        lines.append(f'  "{block_id}": ' + json.dumps(entry))
    OUT.write_text('{\n "source": ' + json.dumps(jar.name) + f',\n "norm": {NORM},\n "tilt_norm": {TILT_NORM},\n "maps": {{\n' + ",\n".join(lines) + "\n }\n}\n",
                   encoding="utf-8", newline="\n")
    print(f"{OUT.relative_to(ROOT)}: {len(lines)} ブロック")


if __name__ == "__main__":
    main()
