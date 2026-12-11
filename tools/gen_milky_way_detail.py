"""天の川の観測表より細かい塵と輝線の残差を、周期境界のタイルにする"""

from pathlib import Path

import numpy as np


TEXTURES = Path(__file__).resolve().parents[1] / "shaders" / "textures"
SIZE = 1024
LEVELS = (256, 512, SIZE)


def field(rng, fx, fy, scale, direction, stretch):
    sine, cosine = np.sin(direction), np.cos(direction)
    along = (fx * cosine + fy * sine) * stretch
    across = fy * cosine - fx * sine
    radius = np.hypot(along, across) * scale
    # 大きな雲の形を観測表に任せ、ここでは細かい帯だけを残す
    response = np.exp(-0.5 * radius**2) * -np.expm1(-0.5 * (3.0 * radius)**2)
    src = rng.standard_normal((SIZE, SIZE))
    result = np.fft.irfft2(np.fft.rfft2(src) * response, s=src.shape)
    return result / result.std()


def pointed(value, width):
    ridge = np.exp(-0.5 * (value / width)**2)
    return ridge


def layers():
    rng = np.random.default_rng(8842)
    fx = np.fft.rfftfreq(SIZE)[None, :] * SIZE
    fy = np.fft.fftfreq(SIZE)[:, None] * SIZE
    slow = field(rng, fx, fy, 0.036, 0.14, 1.8)
    cross = field(rng, fx, fy, 0.021, -0.61, 1.6)
    fragments = field(rng, fx, fy, 0.010, 0.92, 1.2)
    mask = np.clip(0.52 + 0.23 * cross + 0.11 * fragments, 0.0, 1.0)
    lanes = pointed(slow + 0.24 * cross, 0.17) * mask
    # 支流だけを局所的に分け、どの方向にも平行な筋が続かないようにする
    branches = pointed(slow - 0.25 * cross + 0.13 * fragments, 0.11) * mask**2
    dust = lanes + 0.59 * branches + 0.11 * fragments
    ions = np.maximum(field(rng, fx, fy, 0.014, 0.37, 1.4) - 0.72, 0.0)
    lines = np.clip(0.7 * ions + 0.30 * branches - 0.28 * lanes, -0.75, 2.0)
    return dust, lines


def encode(channel, size):
    ratio = SIZE // size
    result = channel.reshape(size, ratio, size, ratio).mean(axis=(1, 3))
    result -= result.mean()
    result = np.clip(result / result.std(), -3.8, 3.8)
    result -= result.mean()
    # 等級によって振幅を変えず、量子化後も 128 が平均になるようにする
    return np.clip(np.rint(128.0 + 30.0 * result), 0.0, 255.0).astype(np.uint8)


def main():
    dust, lines = layers()
    for tier, size in enumerate(LEVELS, start=1):
        # 2 成分で十分なので、観測値を持つ大きい表は複製しない
        image = np.stack((encode(dust, size), encode(lines, size)), axis=-1)
        path = TEXTURES / f"milky_way_detail_{tier}.dat"
        image.tofile(path)
        print(f"{path.name}: {size} x {size}, {image.nbytes / 2**20:.2f} MiB", flush=True)


if __name__ == "__main__":
    main()
