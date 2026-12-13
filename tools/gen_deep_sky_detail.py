"""天体写真を接平面に合わせ、拡大用の放射に変換する。入力と帰属は CREDITS.md 参照"""

import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import (
    distance_transform_edt,
    gaussian_filter,
    map_coordinates,
    minimum_filter,
    maximum_filter,
)

from gen_star_catalog import ARCMIN, DEEP_SKY_FIRST_TEXEL, DEEP_SKY_MODEL, OUT_DAT

TEXTURES = OUT_DAT.parent
SIZES = (256, 512, 1024)
LUMA = np.array((0.2126, 0.7152, 0.0722), np.float32)
LOG_LUMA = (-22.0, 20.0)
LOG_COLOR = 5.0
# 中心と半幅は東・北へ分角。M31 だけは長軸と短軸にそろえる
M31_AXIS = np.array((0.57357644, 0.81915204), np.float32)
FIELDS = {
    "M42": ((0, 0, 32, 32), (0, 0, 8, 8), (1.1, -2.1, 2.6, 2.6)),
    "M31": ((0, 0, 104, 39), (0, 3, 24, 10), (-10, 6, 4, 3)),
    "M45": ((0, 0, 46, 46), (-9.2, -12, 9, 9), (-9.166, -10.595, 0.245, 0.275)),
}
# 原画内の基準点と 1 分角あたりの横・縦ベクトル。原画幅を 600 として星・銀河核で合わせた値
PLATES = {
    "M42": (
        ("m42.png", 300.65, 199.75, 0.33, 4.08),
        ("heic0601a.jpg", 266.20, 270.75, -19.98, 0.0),
    ),
    "M31": (
        ("commons-scherer.jpg", 305.985, 176.078, 0.17142, -2.77538),
        ("heic2501a.jpg", 248.25, 92.15, 4.267, 0.0),
    ),
    "M45": (
        ("rahn.jpg", 307.071, 199.231, 0.19081, 3.62750),
        ("opo0036a.jpg", 300, 336.74, -1193.6, -273.4),
    ),
}


def grid(size, extent):
    axis = (np.arange(size, dtype=np.float32) + 0.5) * (2.0 / size) - 1.0
    return np.meshgrid(axis * extent[0], axis * extent[1])


def plate(path, geometry, x, y, step):
    name, cx, cy, a, b = geometry
    # 既知の大判モザイクだけ Pillow の画像サイズの上限を引き上げる
    Image.MAX_IMAGE_PIXELS = 42208 * 9870
    with Image.open(path / name) as src:
        width = src.width
        target = int(600 / (step * np.hypot(a, b)))
        src.draft("RGB", (target, 1))
        scale = width / (600 * round(width / src.width))
        px = (cx + a * x - b * y) * scale
        py = (cy + b * x + a * y) * scale
        # 大きい原画の全体を float に展開しない
        box = (
            int(px.min()) - 2,
            int(py.min()) - 2,
            int(px.max()) + 3,
            int(py.max()) + 3,
        )
        patch = src.crop(box).convert("RGB")
        size = tuple(
            max(1, round(v / max(1, scale * step * np.hypot(a, b)))) for v in patch.size
        )
        rgb = np.asarray(patch.resize(size, Image.Resampling.LANCZOS))
        coords = [
            (py - box[1]) * size[1] / patch.height - 0.5,
            (px - box[0]) * size[0] / patch.width - 0.5,
        ]
        return np.stack(
            [
                map_coordinates(c, coords, order=1, output=np.float32)
                for c in rgb.transpose(2, 0, 1)
            ],
            axis=-1,
        )


def suppress_stars(rgb, size):
    # 針状のピークだけを局所の面光に戻し、暗黒帯や明るい電離面は保つ
    window = (size, size, 1)
    floor = maximum_filter(minimum_filter(rgb, size=window), size=window)
    return np.minimum(rgb, floor + 0.12 * floor + 4)


def photograph(path, name, field, size):
    cx, cy, rx, ry = field
    x, y = grid(size, (rx, ry))
    x, y = x + cx, y + cy
    step = 2 * min(rx, ry) / size
    wide, detail = PLATES[name]
    if name == "M31":
        east, north = M31_AXIS
        rgb = plate(path, wide, x * east - y * north, x * north + y * east, step)
        rgb = suppress_stars(rgb, 7)
        # 前景の星と M32・M110 は本体が描く。腕から離れた背景は指数円盤へ戻す
        radius = np.hypot(x, y / 0.31)
        # 広域写真で持ち上げられた空の色と中間調を戻して、モザイクの外も腕の吸収を残す
        rgb = np.maximum(rgb - (23, 18, 31), 0)
        rgb = (rgb / 240) ** 4 * 240**2.6 * (0.68, 0.64, 0.76)
        fade = np.clip((radius - 66) / 34, 0, 1)[..., None]
        rgb = rgb * (1 - fade) + fade * np.exp(-radius[..., None] / 21) * 2e5
    else:
        rgb = plate(path, wide, x, y, step)
        if name == "M45":
            # 星の飽和した芯を弱めて青い散乱光の広がりを残す
            # 広域とメローペ周辺で同じ角幅の星を除き、赤い前景星のハローを青く染めない
            width = min(size - 1, 2 * round(1.1 / step) + 1)
            blue = rgb[..., 2] - 0.45 * rgb[..., 0]
            light = gaussian_filter(
                suppress_stars(blue[..., None], width)[..., 0], max(1, 0.18 / step)
            )
            rgb = np.maximum(light[..., None] - 22, 0) ** 2.5 * (0.26, 0.56, 1.25)
            # 星団の外の前景星を反射星雲に含めない
            rgb *= np.clip((41 - np.hypot(x, y)) / 13, 0, 1)[..., None]
            if rx < 1:
                cloud = plate(path, detail, x - cx, y - cy, step)
                border = np.maximum(np.abs(x - cx) / rx, np.abs(y - cy) / ry)
                rgb *= (
                    1
                    + 4
                    * (cloud / 255) ** 2
                    * np.clip((0.79 - border) / 0.25, 0, 1)[..., None]
                )
            return rgb
        rgb = np.maximum(suppress_stars(rgb, 7) - 29, 0) ** 3.1
    # Hubble のモザイクの矩形の欠けを、周囲の広域写真で埋める
    hst = plate(path, detail, x, y, step)
    support = hst.mean(axis=2) > 5
    weight = (
        np.clip(distance_transform_edt(support) * step / 1.4, 0, 1)
        if not support.all()
        else np.ones_like(x)
    )
    weight = weight**2 * (3 - 2 * weight)
    if name == "M42":
        # オリオンバー、魚の口、南西の翼の輝度差を中心の白飛びで失わないようにする
        hst = suppress_stars(hst, 5)
        hst = (hst + 5) ** 2.4 * (1.0, 1.10, 1.23) * 42
        weight *= np.clip((14.0 - np.hypot(x + 1.7, y + 1.45)) / 5, 0, 1)
        rgb *= np.clip((31 - np.hypot(x, y)) / 6, 0, 1)[..., None]
    else:
        hst = np.maximum(hst - 8, 0) ** 2.6 * (0.58, 0.55, 0.64)
        # 滑らかなバルジの中心では基底の星状核の勾配を残す
        hst *= (1 + 3 * np.exp(-np.hypot(x, y) / 1.6))[..., None]
        weight *= 0.87
    return rgb + (hst - rgb) * weight[..., None]


def model(name, x, y, catalog):
    index = tuple(DEEP_SKY_MODEL).index(name)
    first, count, _, _ = catalog[DEEP_SKY_FIRST_TEXEL + 2 + index * 2]
    light = np.zeros((*x.shape, 3), np.float32)
    depth = np.zeros_like(light)
    if name == "M31":
        east, north = M31_AXIS
        x, y = x * east - y * north, x * north + y * east
    for shape, profile, value in catalog[
        int(first) : int(first) + 3 * int(count)
    ].reshape(-1, 3, 4):
        dx, dy = x * ARCMIN - shape[0], y * ARCMIN - shape[1]
        east, north = np.sin(shape[2]), np.cos(shape[2])
        r = (
            np.hypot(dx * east + dy * north, (dy * east - dx * north) / profile[0])
            / shape[3]
        )
        f = np.exp(-(np.abs(r - profile[2]) ** profile[1]))[..., None]
        light += f * np.maximum(value[:3], 0.0)
        depth += f * np.maximum(-value[:3], 0.0)
    return light, depth


def encode(rgb):
    luminance = rgb @ LUMA
    color = np.log2(
        np.maximum(rgb[..., (0, 2)], 1e-12) / np.maximum(rgb[..., 1:2], 1e-12)
    )
    bottom, top = LOG_LUMA
    log_luminance = np.clip(
        (np.log2(np.maximum(luminance, 2.0**bottom)) - bottom) / (top - bottom),
        0.0,
        1.0,
    )
    code = np.empty((*luminance.shape, 4), np.uint8)
    word = np.rint(log_luminance * 65535.0).astype(np.uint16)
    code[..., 0] = word >> 8
    code[..., 1] = word & 255
    code[..., 2:] = np.rint(np.clip(color / (2 * LOG_COLOR) + 0.5, 0.0, 1.0) * 255.0)
    return code


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("photos", type=Path)
    args = parser.parse_args()
    catalog = np.fromfile(OUT_DAT, "<f4").reshape(-1, 4)
    size = SIZES[-1]
    atlases = [np.empty((3 * s, 3 * s, 4), np.uint8) for s in SIZES]
    for col, (name, fields) in enumerate(FIELDS.items()):
        for row, field in enumerate(fields):
            rgb = photograph(args.photos, name, field, size)
            # 台地と中心タイルで同じ現像になるよう、大きい地図で求めた正規化を共有する
            if row == 0:
                x, y = grid(size, field[2:])
                light, depth = model(name, x, y, catalog)
                reference = light * np.exp(-depth)
                scale = (reference @ LUMA).sum() / (rgb @ LUMA).sum()
            for s, atlas in zip(SIZES, atlases):
                ratio = size // s
                reduced = rgb.reshape(s, ratio, s, ratio, 3).mean(axis=(1, 3))
                atlas[row * s : (row + 1) * s, col * s : (col + 1) * s] = encode(
                    reduced * scale
                )
            print(name, row, flush=True)
    for tier, atlas in enumerate(atlases, start=1):
        path = TEXTURES / f"deep_sky_detail_{tier}.dat"
        atlas.tofile(path)
        print(f"{path.name}: {atlas.nbytes / 2**20:.2f} MiB", flush=True)


if __name__ == "__main__":
    main()
