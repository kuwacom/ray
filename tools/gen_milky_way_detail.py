"""銀河面の写真と、面光のうち分離しかけた星の点像を同じ表に持つ"""

import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates

from lib.paths import SHADERS
from milky_way_preview import ESO_DL, ESO_NODE, ESO_TILT


def panorama(path):
    # 大きな雲の形を観測表に任せ、星表に載る孤立した輝星の峰だけを抑える
    image = np.asarray(Image.open(path).convert("RGB"), np.float32)
    mean = gaussian_filter(image, (1.6, 1.6, 0), mode="wrap")
    return np.minimum(image, mean * 1.28 + 8)


def project(image, size):
    # milky_way_preview.eso_lookup と同じ星位置の補正。経度 0 を先頭に、緯度は ±45 度
    lon = (np.arange(4 * size) + 0.5) * (90 / size)
    lat = (np.arange(size)[:, None] + 0.5) * (90 / size) - 45
    h, w = image.shape[:2]
    x = (0.5 - (lon + ESO_DL) / 360) * w - 0.5
    y = (0.5 - (lat + ESO_TILT * np.sin(np.radians(lon - ESO_NODE))) / 180) * h - 0.5
    src = gaussian_filter(image, (w / (10 * size), w / (10 * size), 0), mode="wrap")
    coords = np.broadcast_arrays(y, x)
    return np.stack(
        [
            map_coordinates(c, coords, order=1, mode="grid-wrap")
            for c in src.transpose(2, 0, 1)
        ],
        axis=-1,
    )


def starlight(size):
    # 方向性を持たない暗い星を点像に広げる。平均を 1 にして倍率の違う点群の切り替えで明るさを変えない
    rng = np.random.default_rng(8842)
    u = rng.random((size, 4 * size), dtype=np.float32)
    peaks = np.maximum(u - 0.8, 0) ** 3
    light = gaussian_filter(peaks, 0.46, mode="wrap")
    return np.minimum(light / light.mean() * 16, 255)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("photo", type=Path)
    args = parser.parse_args()
    image = panorama(args.photo)
    for tier, size in enumerate((256, 512, 1024), start=1):
        rgb = project(image, size)
        atlas = np.dstack([rgb, starlight(size)])
        path = SHADERS / "textures" / f"milky_way_detail_{tier}.dat"
        np.rint(atlas).astype(np.uint8).tofile(path)
        print(f"{path.name}: {4 * size} x {size}")


if __name__ == "__main__":
    main()
