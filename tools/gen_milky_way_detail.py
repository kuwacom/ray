"""銀河面の星の雲と暗黒帯、細部を解像するための周期境界の表"""

from pathlib import Path

import numpy as np

from lib import milky_way_table as table

TEXTURES = Path(__file__).resolve().parents[1] / "shaders" / "textures"
HEIGHT = 512
LEVELS = (128, 256, HEIGHT)
LATITUDE = 22.5

# NGC 2000.0 (Sinnott 1988、NASA HEASARC ngc2000) の銀経・銀緯、直径 (分角)、見かけの等級
# 恒星の表では分離していない星団の光。幅は地図の標本の広がりも含める
OPEN_CLUSTERS = (
    (356.59, -0.72, 15, 4.2),  # M6
    (356.95, -1.56, 18, 5.7),  # NGC 6416
    (357.92, -1.59, 8, 7.2),   # NGC 6425
    (75.35, 1.31, 6, 7.3),     # IC 4996
    (76.92, 0.62, 7, 6.6),     # M29
    (78.68, 2.03, 8, 7.4),     # NGC 6910
)

# 銀経・銀緯、経度方向の幅、緯度方向の幅、傾き、中心の強さ。距離の違う星の雲を重ねる
STAR_CLOUDS = (
    (0, -2, 22, 7.5, 0, 127), (2, -3.5, 9, 2.7, -0.03, 245),
    (2.4, -2.8, 2.5, 1.35, -0.25, 380), (5.4, -4.2, 2.4, 1.5, -0.15, 105),
    (13.4, -0.5, 1.8, 0.67, -0.1, 160), (27, -2.4, 1.7, 2.2, 0.2, 135),
    (-8, 5.7, 6, 2.8, 0, 152), (6, 5.4, 6, 2.3, -0.18, 143),
    (4.4, 3.1, 1.7, 0.6, 0.12, 105), (-3.4, 3.8, 1.8, 1.3, 0.2, 76),
    (1.3, -1.3, 1.35, 0.7, 0.18, 178), (0.3, -2.0, 0.4, 0.7, 0.3, 105),
    (0.9, -1.0, 0.58, 0.32, 0.25, 167), (-0.2, -1.7, 0.52, 0.37, 0.22, 128),
    (1.2, 2.6, 1.4, 0.55, -0.2, 92), (-2.0, 2.3, 1.2, 0.62, 0.3, 86),
    (-29, -2.4, 5.5, 2, 0.1, 70), (-72, -0.6, 8, 2.5, 0, 65),
    (48, -3.5, 15, 1.9, -0.04, 24), (73, 3.2, 8, 2.9, 0.1, 68),
    (79, 2.1, 4.8, 0.89, 0.05, 38), (90, -1.2, 5, 2.5, 0.15, 35),
    (76.6, 2.2, 1.2, 0.46, -0.14, 49), (78.2, 3.4, 1.2, 0.4, 0.4, 25),
)

# サドル付近の散光星雲は星の分布よりも手前のため、暗い大裂け目を横切って残る
SADR_CLOUDS = (
    (78.8, 1.85, 0.37, 0.14, -0.6, 18), (78.2, 1.55, 0.24, 0.18, 0.42, 13),
    (77.4, 1.68, 0.5, 0.2, -0.45, 26), (77.23, 2.13, 0.21, 0.32, 0.33, 14),
    (79.2, 3.1, 0.55, 0.21, 0.45, 23), (78.1, 3.42, 0.49, 0.23, 0.41, 18),
)

# 大裂け目、パイプ、石炭袋。手前の雲はバルジと円盤の両方を遮る
DARK_CLOUDS = (
    (0, 0.8, 16, 1.4, 0.04, 2.1), (-1.1, -0.4, 1.2, 1.9, 0.2, 1.6),
    (-0.6, 0.2, 0.68, 0.9, 0.1, 1.25), (2.2, -1.5, 0.26, 0.59, -0.3, 2.35),
    (1.14, -2.22, 0.32, 0.18, -0.3, 1.65), (2.9, -1.36, 0.35, 0.29, 0.23, 1.65),
    (-1.1, -2.43, 0.24, 0.43, -0.3, 2.15), (-2.0, -2.65, 0.63, 0.26, 0.12, 1.45),
    (-2.2, -1.25, 0.55, 1.2, 0.8, 1.68), (1.5, -0.4, 0.36, 0.66, -0.4, 0.81),
    (1.5, 4.9, 1.9, 1.1, -0.25, 2.1), (4.4, 8, 2.7, 0.8, -0.27, 1.8),
    (9, 3.3, 1.2, 3, 0, 1.4), (12, -2.5, 1.2, 0.6, 0.65, 1.4),
    (21.4, -2.7, 1.2, 2.1, 0.28, 2.1), (25, 4.8, 10, 4.5, 0.1, 3.1),
    (42, 0.3, 15, 1.6, -0.02, 2.6), (63, 0.3, 8, 2.4, 0.14, 1.7),
    (78, -1.3, 7, 1.6, 0.16, 2.4), (84, 1, 1.5, 2.4, 0.35, 2.6),
    (79.7, 2.1, 1.8, 1.3, 0.23, 1.46), (78.4, 1.4, 0.5, 0.37, -0.6, 0.92),
    (77.8, 3.1, 1.6, 1.4, 0.26, 1.85), (78, 5.8, 3, 1.3, 0.15, 0.84),
    (91, 3.2, 4, 1.4, 0.45, 1.7), (-11, 0.6, 2.4, 1.5, 0.7, 1.8),
    (-19, 7, 7, 1.8, -0.25, 2.5), (-27, 1, 9, 1.2, -0.1, 1.5),
    (-56, -0.3, 2.7, 2.8, 0, 3.8), (-67, 0.9, 6, 1.3, -0.1, 1.8),
)


def clouds(lon, lat, objects):
    result = np.zeros_like(lon)
    for x, y, width, height, slope, strength in objects:
        dx = (lon - x + 180) % 360 - 180
        dy = lat - y - slope * dx
        result += strength * np.exp(-0.5 * ((dx / width)**2 + (dy / height)**2))
    return result


def cluster_light(lon, lat):
    # 明るい星を除いた裾を全体の約 1/20 とした見え方の模型。S10 は 10 等星の光を 1 平方度に広げた値
    sources = []
    for x, y, diameter, mag in OPEN_CLUSTERS:
        sigma = np.hypot(0.085, diameter / 150)
        total = 0.05 * 10**(0.4*(10 - mag))
        sources.append((x, y, sigma, sigma, 0, total/(2*np.pi*sigma**2)))
    return clouds(lon, lat, sources)


def field(rng, fx, fy, scale, direction, stretch):
    sine, cosine = np.sin(direction), np.cos(direction)
    along = (fx * cosine + fy * sine) * stretch
    across = fy * cosine - fx * sine
    radius = np.hypot(along, across) * scale
    # 大きな雲の形を観測表に任せ、ここでは細かい帯だけを残す
    response = np.exp(-0.5 * radius**2) * -np.expm1(-0.5 * (3.0 * radius)**2)
    src = rng.standard_normal((HEIGHT, 4 * HEIGHT))
    result = np.fft.irfft2(np.fft.rfft2(src) * response, s=src.shape)
    return result / result.std()


def streams(rng, density):
    # 親の濃い領域から短い弧が分岐する。両端を細くし、途中で崩れた小塊を周囲に散らす
    height, width = density.shape
    y, x = np.unravel_index(rng.choice(density.size, 820, p=density.ravel()/density.sum()), density.shape)
    angle = rng.normal(0, 0.72, x.size)
    curve = rng.normal(0, 0.27, x.size)
    length = rng.uniform(12, 78, x.size)
    result = np.zeros_like(density)
    for scale in (1.0, 0.39, 0.14):
        n = 76
        t = np.linspace(-0.5, 0.5, n)[:, None]
        along = t * length
        across = curve * t**2 * length + rng.normal(0, scale, (n, x.size))
        u = x + np.cos(angle)*along - np.sin(angle)*across
        v = y + np.sin(angle)*along + np.cos(angle)*across
        power = rng.exponential(1, (n, x.size)) * np.cos(np.pi*t)**2 * length/n
        stamp = np.zeros_like(result)
        np.add.at(stamp, (np.rint(v).astype(int)%height, np.rint(u).astype(int)%width), power)
        fx, fy = np.fft.rfftfreq(width), np.fft.fftfreq(height)[:, None]
        spread = np.exp(-2 * (np.pi * (0.6 + 2.4*scale))**2 * (fx*fx + fy*fy))
        result += scale**0.65 * np.fft.irfft2(np.fft.rfft2(stamp)*spread, s=stamp.shape)
        idx = rng.integers(0, n, (2, x.size)), np.arange(x.size)
        x, y = u[idx].ravel(), v[idx].ravel()
        angle = np.tile(angle, 2) + rng.normal(0, 0.43, x.size)
        curve = rng.normal(0, 0.53, x.size)
        length = np.tile(length, 2) * rng.uniform(0.21, 0.65, x.size)
    return result / result.std()


def broad(channel):
    # 0.5 度より小さな窓の位置は前景の観測で制約される。手で置いた帯には大きな構造だけを任せる
    fy = np.fft.fftfreq(HEIGHT)[:, None] * HEIGHT / (2*LATITUDE)
    fx = np.fft.rfftfreq(4*HEIGHT) * (4*HEIGHT) / 360
    window = np.exp(-2 * (np.pi*0.5)**2 * (fx*fx + fy*fy))
    return np.fft.irfft2(np.fft.rfft2(channel)*window, s=channel.shape)


def layers():
    rng = np.random.default_rng(8842)
    fx = np.fft.rfftfreq(4 * HEIGHT)[None, :] * HEIGHT
    fy = np.fft.fftfreq(HEIGHT)[:, None] * HEIGHT
    slow = field(rng, fx, fy, 0.16, 0.14, 1.8)
    cross = field(rng, fx, fy, 0.072, -0.61, 1.6)
    fragments = field(rng, fx, fy, 0.038, 0.92, 1.2)
    # 支流だけを局所的に分け、どの方向にも平行な筋が続かないようにする
    branches = 0.59*slow + 0.41*cross + (0.28 + 0.12*np.tanh(slow))*fragments
    for i, angle in enumerate((0.3, -0.9, 0.07)):
        detail = field(rng, fx, fy, 0.022 / 2**i, angle, 1.0 + i)
        branches += (0.23 / 1.3**i) * detail * np.clip(1 + 0.6*branches, 0.2, 2.4)
    density = np.exp(0.62*branches)
    lon, lat = np.meshgrid(table.table_l(4*HEIGHT), ((np.arange(HEIGHT)+0.5)/HEIGHT*2-1)*LATITUDE)
    stars = 22*np.exp(-0.5*(lat/5.1)**2) + clouds(lon, lat, STAR_CLOUDS)
    dust = clouds(lon + 0.29*cross, lat + 0.28*slow, DARK_CLOUDS)
    high, _ = table.unpack((TEXTURES/'milky_way.dat').read_bytes(), (TEXTURES/'milky_way_stars.dat').read_bytes())
    # 既存の三次元模型での星数と遮蔽を残し、薄い前景まで星の雲に含めない
    surface = high['y_front'] + high['y_back0'] * np.exp(-high['tau_mid'])
    observed = table.sample(surface, lon, lat)
    stars *= np.clip(observed / 260, 0.12, 2.2)**0.85
    dust = (dust + 0.28*table.sample(high['tau_mid'], lon, lat)) * (0.48 + 0.42*density)
    # 手前の星の光と暗黒帯を抜けた光を分け、銀河中心の暗部が黒一色にならないようにする
    sadr = clouds(lon + 0.09*cross, lat + 0.12*slow, SADR_CLOUDS) * np.exp(0.36*fragments)
    foreground = 0.020*table.sample(high['y_front'], lon, lat) * np.exp(-(lat/6.5)**2)
    # 遮蔽の強い箇所で透過が発散しないよう、光学的厚さの差を連続的に圧縮する
    density_log = np.log(observed)
    windows = np.exp(1.22*np.tanh(1.65*(density_log - broad(density_log))))
    transmitted = broad(stars * np.exp(-dust) + foreground + sadr) * windows
    red = broad(dust * np.exp(-0.44*dust)) * 1.34 + sadr / (4 + transmitted)
    # サドルの淡い散乱光は手前の星の近くに残し、背後の IC 1318 の赤い輝線とは分ける
    scattered = clouds(lon, lat, (
        (78.15, 1.866, 0.116, 0.116, 0, 290.0),
        (78.68, 2.03, 0.13, 0.09, 0.23, 74.0),  # NGC 6910 付近の淡い散乱
    ))
    local = cluster_light(lon, lat) + scattered
    red *= (1 + transmitted) / (1 + transmitted + local)
    transmitted += local
    return transmitted, red, density + 0.55*streams(rng, density)


def encode(transmitted, red, density, size):
    ratio = HEIGHT // size

    def mean(channel):
        return channel.reshape(size, ratio, 4*size, ratio).mean(axis=(1, 3))

    # 透過した光を平均し、縮小で窓を閉じない
    light = np.sqrt(mean(transmitted) / 1536)
    depth = mean(red) / 5
    fine = mean(density)
    # 等級によって振幅を変えず、量子化後も 128 が平均になるようにする
    fine = np.clip((fine - fine.mean()) / fine.std(), -3.8, 3.8)
    fine = (128 + 30*(fine - fine.mean())) / 255
    # 星の位置を縮小で平均せず、どの段でも同じ等級分布にする
    # 同じ密度で一面を埋めるのを避け、近い星団ほど淡い星も多く分離する
    # 塵と同じ向きの場を流用すると、分離した星が平行な列になってしまう
    rng = np.random.default_rng(191)
    fy = np.fft.fftfreq(size)[:, None]
    fx = np.fft.rfftfreq(4*size)
    population = np.fft.irfft2(np.fft.rfft2(rng.standard_normal(light.shape))*np.exp(-2400*(fx*fx+fy*fy)), s=light.shape)
    population = np.exp(0.34*population/population.std())
    points = rng.random(light.shape)**(19/np.clip(population, 0.3, 3.0) - 1)
    # 点像のごく淡い裾を隣接画素に分け、双一次補間の四角い芯だけを強調しない
    for axis in (0, 1):
        points += 0.085*(np.roll(points, 1, axis) + np.roll(points, -1, axis))
    points /= 15*points.mean()
    return np.rint(255 * np.clip(np.stack((light, depth, fine, points), axis=-1), 0, 1)).astype(np.uint8)


def main():
    components = layers()
    for tier, size in enumerate(LEVELS, start=1):
        # 広域の 2 成分で十分なので、観測値を持つ大きい表は複製しない
        image = encode(*components, size)
        path = TEXTURES / f"milky_way_detail_{tier}.dat"
        image.tofile(path)
        print(f"{path.name}: {4*size} x {size}, {image.nbytes / 2**20:.2f} MiB", flush=True)


if __name__ == "__main__":
    main()
