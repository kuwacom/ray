"""観測の形を手掛かりに、深天体の拡大用の放射を接平面のタイルにする"""

import numpy as np

from gen_star_catalog import ARCMIN, DEEP_SKY_FIRST_TEXEL, DEEP_SKY_MODEL, OUT_DAT


TEXTURES = OUT_DAT.parent
SIZES = (112, 224, 448)
LUMA = np.array((0.2126, 0.7152, 0.0722), np.float32)
LOG_LUMA = (-22.0, 20.0)
LOG_COLOR = 5.0
EXTENTS = {
    "M42": ((32.0, 32.0), (7.0, 7.0), (1.2, 1.2)),
    "M31": ((104.0, 39.0), (20.0, 14.0), (2.5, 2.5)),
    "M45": ((56.0, 56.0), (6.0, 6.0), (0.52, 0.52)),
}
IC349 = (-9.166, -10.595)
CENTERS = {
    "M42": ((0, 0), (0, -1), (1.2, -2.46)),
    "M31": ((0, 0), (0, 0), (-10, 6)),
    "M45": ((0, 0), IC349, IC349),
}
M31_AXIS = np.array((0.57357644, 0.81915204), np.float32)
M31_AXIS_RATIO = 0.31

# 北西が正。手前の腕はバルジを横切るが、奥の半周は手前の星の光に埋もれる
# 行ごとに分角で幅を変え、暗い帯の割れ目と隣の腕への合流を別々に置く
M31_LANES = (
    (0.92, 1.43, ((-39, -2), (-29, 2.8), (-18, 4.9), (-12, 5.3), (-6, 5.5), (1, 5.4), (10, 4.6), (15, 3.5), (25, 0.8))),
    (0.41, 0.64, ((-27, 2.6), (-18, 4.3), (-12, 5.5), (-8, 5.1), (-2, 4.6), (6, 3.9))),
    (0.48, 0.74, ((-17, 6.5), (-10, 7.5), (-5, 7.3), (3, 6.0), (11, 4.6), (19, 4.5))),
    (1.02, 1.28, ((-47, 1.2), (-34, 6.2), (-22, 8.4), (-10, 10.0), (-2, 10.2), (12, 9.1), (24, 8.6), (37, 4.6), (49, 2.3))),
    (0.41, 1.10, ((-26, 8.0), (-17, 9.8), (-10, 11.6), (1, 11.2), (10, 9.0))),
    (0.66, 0.74, ((-4, 10.2), (3, 8.7), (16, 7.8), (25, 5.2), (35, 4.9))),
    (0.89, 0.58, ((-69, -2.3), (-52, 3.2), (-37, 8.6), (-23, 12.9), (-9, 14.6), (-2, 14.2))),
    (0.53, 0.62, ((6, 14.2), (21, 12.3), (38, 8.4), (54, 3.0), (61, -1.5))),
    (0.84, 0.28, ((-64, -1.4), (-48, -6.3), (-33, -9.1), (-24, -9.6))),
    (0.76, 0.29, ((-37, -5.1), (-28, -7.4), (-18, -8.5), (-7, -10.7), (4, -11.3))),
    (0.58, 0.31, ((-26, -3.9), (-17, -4.8), (-13, -4.1), (-9, -5.7), (-3, -8.2))),
)

# オリオンバー、魚の口、南西の翼。位置は θ1 Ori C から東・北へ分角で表す
ORION_FRONTS = (
    (0.060, 0.94, ((-1.4, -4.7), (-0.3, -3.9), (0.6, -2.9), (1.2, -2.5), (1.8, -1.7), (2.9, -1.1))),
    (0.046, 0.45, ((-1.1, -4.3), (-0.05, -3.2), (0.8, -2.9), (1.2, -2.5))),
    (0.024, 0.60, ((0.7, -3.1), (1.1, -3.0), (1.6, -2.4), (1.8, -1.9), (2.2, -1.7))),
    (0.080, 0.53, ((0.22, 0.6), (0.65, 0.72), (1.0, 1.2), (1.8, 1.5), (2.4, 1.5), (3.6, 2.0))),
    (0.045, 0.50, ((0.55, 0.59), (0.92, 0.38), (1.31, 0.45), (2.0, 0.89), (2.7, 1.2))),
    (0.092, 0.43, ((-3.3, -0.3), (-4.3, -2.0), (-3.2, -3.3), (-2.2, -3.7), (-1.9, -5.1), (-3.4, -7.3))),
    (0.160, 0.35, ((-1.3, -9.8), (1.5, -8.3), (2.9, -6.6), (4.6, -5.0), (6.7, -4.5), (8.6, -3.2))),
    (0.050, 0.39, ((-0.95, -0.95), (-0.73, -1.26), (-0.84, -1.71), (-1.38, -2.16), (-2.09, -2.35))),
    (0.14, 0.76, ((-2.6, -4.0), (-4.6, -5.7), (-6.3, -5.2), (-8.4, -3.1), (-10.2, 1.8), (-12.6, 6.2))),
    (0.11, 0.67, ((-4.7, -5.7), (-8.0, -4.9), (-10.4, -2.8), (-11.1, 1.6))),
    (0.16, 0.91, ((3.0, -1.2), (6.8, 0.0), (9.6, 1.6), (11.8, 4.4), (12.6, 6.7))),
    (0.10, 0.62, ((-0.3, -10.0), (3.7, -8.5), (7.6, -4.8), (10.4, -3.2), (11.9, 0.5))),
    (0.21, 0.70, ((-7.0, -4.3), (-9.1, -8.1), (-8.0, -13.3), (-4.7, -16.2), (2.3, -16.1), (6.5, -13.2))),
)
ORION_BAYS = (
    (0.32, 0.75, ((0.12, 0.65), (0.62, 0.6), (1.10, 0.84), (1.45, 1.45), (2.48, 1.88), (4.55, 2.64))),
    (0.19, 0.48, ((0.92, 0.26), (1.25, 0.54), (1.58, 1.09), (2.3, 1.47), (3.8, 1.23))),
    (0.28, 0.45, ((-3.1, 0.31), (-2.47, -0.76), (-2.5, -2.15), (-3.87, -3.8), (-5.2, -4.15))),
    (0.22, 0.42, ((0.16, -4.12), (0.65, -3.64), (1.1, -3.2), (1.54, -3.04), (2.5, -2.43))),
    (0.78, 1.15, ((2.4, 1.2), (4.8, 2.2), (6.4, 4.5), (8.5, 4.9), (10.9, 9.0))),
    (0.46, 0.68, ((2.1, 1.7), (5.8, 0.6), (8.2, 1.3), (11.8, 4.5))),
    (0.55, 0.81, ((-2.7, 1.0), (-5.1, -0.5), (-6.2, -3.8), (-5.9, -7.6), (-4.2, -8.9))),
)


def grid(size, extent):
    axis = (np.arange(size, dtype=np.float32) + 0.5) * (2.0 / size) - 1.0
    return np.meshgrid(axis * extent[0], axis * extent[1])


def noise(x, y, pitch, seed):
    x, y = x / pitch, y / pitch
    ix, iy = np.floor(x).astype(np.int32), np.floor(y).astype(np.int32)
    tx, ty = x - ix, y - iy
    tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)

    def corner(dx, dy):
        value = (ix + dx).astype(np.uint32) * np.uint32(374761393)
        value += (iy + dy).astype(np.uint32) * np.uint32(668265263) + np.uint32(seed)
        value = (value ^ (value >> 13)) * np.uint32(1274126177)
        return (value ^ (value >> 16)).astype(np.float32) * np.float32(2.0**-32)

    a = corner(0, 0) * (1 - tx) + corner(1, 0) * tx
    b = corner(0, 1) * (1 - tx) + corner(1, 1) * tx
    return (a * (1 - ty) + b * ty - 0.5).astype(np.float32)


def smooth_curve(points):
    p = np.asarray(points, dtype=np.float32)
    p = np.concatenate((p[:1], p, p[-1:]))
    t = np.linspace(0.0, 1.0, 12, endpoint=False, dtype=np.float32)[:, None]
    pieces = []
    for a, b, c, d in zip(p, p[1:], p[2:], p[3:]):
        pieces.append(0.5 * (2*b + (c-a)*t + (2*a-5*b+4*c-d)*t**2 + (3*b-a-3*c+d)*t**3))
    return np.concatenate((*pieces, p[-2:-1]))


def brush(x, y, target, points, width, strength, gaps):
    # 曲線の重なりは和にしないので、点を増やしても明るさが変わらない
    low, high = points.min(axis=0) - 4 * width, points.max(axis=0) + 4 * width
    bounds_x = np.searchsorted(x[0], (low[0], high[0]))
    bounds_y = np.searchsorted(y[:, 0], (low[1], high[1]))
    rect = np.s_[bounds_y[0]:bounds_y[1], bounds_x[0]:bounds_x[1]]
    u, v = x[rect], y[rect]
    paint = np.zeros_like(u)
    for index, (a, b) in enumerate(zip(points, points[1:])):
        direction = b - a
        dx, dy = u - a[0], v - a[1]
        t = np.clip((dx * direction[0] + dy * direction[1]) / np.dot(direction, direction), 0.0, 1.0)
        distance_squared = (dx - t * direction[0]) ** 2 + (dy - t * direction[1]) ** 2
        position = (index + t) / (len(points) - 1)
        fade = np.minimum(1.0, 9.0 * np.minimum(position, 1.0 - position))
        ridge = fade * np.exp(-0.5 * distance_squared / width**2)
        np.maximum(paint, ridge, out=paint)
    target[rect] += strength * paint * gaps[rect]


def filaments(x, y, data, pitch, gaps):
    field = np.zeros_like(x)
    for width, strength, points in data:
        # サンプルより細い筋は光が一列に固まらないよう、面積を保って太くする
        effective_width = np.hypot(width, 0.45 * pitch)
        brush(x, y, field, smooth_curve(points), effective_width, strength * width / effective_width, gaps)
    return field


def orion(x, y, pitch):
    # 電離面のうねりと、その背後に連なる暗いガスを同じ変位で曲げる
    warp = noise(x, y, 2.1, 201) + 0.4 * noise(x, y, 0.7, 186)
    cloud = noise(x + warp, y, 1.25, 17) + 0.65 * noise(x, y - warp, 0.44, 71)
    along = 0.65*x + 0.76*y
    across = 0.76*x - 0.65*y + 0.72*warp + 0.18*cloud
    pieces = noise(0.38*along, across, 0.26, 49) + 0.5 * noise(along, across, 0.096, 112)
    gaps = np.clip(0.69 + 1.1*cloud + 0.95*pieces, 0.08, 1.0)
    fronts = filaments(x, y, ORION_FRONTS, pitch, gaps)
    bays = filaments(x, y, ORION_BAYS, pitch, np.clip(0.78 + 0.8 * cloud, 0.10, 1.0))
    fine = 0.0
    for wavelength, amplitude in ((0.16, 0.22), (0.078, 0.16), (0.038, 0.112), (0.018, 0.074), (0.009, 0.05)):
        weight = np.clip(wavelength / (2 * pitch) - 0.5, 0.0, 1.0)
        fine += weight * amplitude * noise(0.4*along, across + 0.12*pieces, wavelength, int(10000*wavelength))
    # 密度の等高線に沿う薄い層。輪郭を連続した線にせず、照らされた側だけを青白く残す
    sheet = cloud + 0.48*pieces + fine
    bar = y - 0.65*x + 2.82 + 0.20*sheet
    rim = np.exp(-np.abs(bar) / (0.10 + pitch)) * np.exp(-((x-0.8)/2.9)**4)
    cavity = np.exp(-((x+1.4)**2 + (y+2.2)**2) / 65.0)
    front = 1 / (1 + np.exp(np.clip(-bar / 0.15, -40, 40)))
    gas = np.exp(0.31*warp + 0.46*sheet + 0.27*pieces + fine)
    color = (1 - front[..., None]) * (0.82, 0.62, 1.45) + front[..., None] * (1.14, 1.67, 1.68)
    # 強い Hα の縁から離れるほど散乱と酸素の青緑が支配的になる
    emission = gas[..., None] * (color * cavity[..., None] + (1-cavity[..., None]) * (0.37, 2.2, 2.75))
    emission += (fronts * (1.12 + 1.3*pieces) + rim)[..., None] * (1.42, 0.85, 1.22)
    # バーに向いた小さな噴流と、トラペジウムの西側の暗い柱
    jets = (
        (0.006, 0.8, ((1.41, -2.75), (1.48, -2.40), (1.55, -2.06))),
        (0.019, 1.3, ((-0.54, -2.29), (-0.45, -2.38), (-0.37, -2.39), (-0.30, -2.36))),
        (0.018, 0.9, ((-0.92, -1.38), (-0.82, -1.64), (-0.58, -1.76))),
    )
    emission += filaments(x, y, jets, pitch, gaps)[..., None] * (0.91, 1.08, 1.55)
    bays += 1.1*np.exp(-((x+1.44+0.46*(y+4.2))/0.40)**2 - ((y+4.2)/1.45)**2)
    return emission, bays * np.maximum(1.80 + 1.5*sheet, 0.25) + np.maximum(sheet - 0.21, 0) * 0.92


def pleiades(x, y, pitch):
    u, v = x - IC349[0], y - IC349[1]
    # 星ごとに筋を置くとハローの向きまで揃う。星団全体を斜めに横切る前景と、南へ開く扇を別に照らす
    cloud = noise(x, y, 6.2, 144) + 0.42*noise(x, y, 2.8, 212)
    sheet = noise(x*0.54, y-0.48*x + cloud, 2.1, 56)
    fan = np.exp(-((u - 0.26*v) / (3.4 + 0.28*np.abs(v)))**2 - ((v+6)/10)**2)
    offset = u - 0.52*v + 0.02*v*v + 0.53*cloud
    folds = noise(offset, v*0.23, 1.1, 289) + 0.31*noise(offset, v*0.32, 0.39, 111)
    reflected = 0.78 + 0.40*cloud + 0.32*sheet + fan * (0.48 + 0.69*folds)
    # IC 349 の頭部と、メローペの方を向く照射側の弧。長さの単位は分角
    knots = (
        (0.011, 1.6, ((-0.01, -0.23), (-0.02, -0.14), (-0.03, -0.04), (0.02, 0.01), (0.065, 0.043), (0.15, -0.02))),
        (0.009, 1.3, ((-0.035, -0.13), (0.015, -0.10), (0.08, -0.056), (0.14, -0.13))),
        (0.006, 1.0, ((-0.02, -0.21), (0.05, -0.14), (0.068, -0.10), (0.12, -0.052))),
        (0.003, 1.3, ((-0.020, -0.114), (-0.026, -0.07), (-0.017, -0.044), (-0.018, 0.003), (-0.01, 0.031))),
        (0.014, 0.82, ((-0.03, -0.07), (0.04, 0.01), (0.055, 0.06), (0.024, 0.12))),
    )
    fragments = noise(u, v, 0.034, 213) + 0.41*noise(u, v, 0.012, 35)
    arcs = filaments(u, v, knots, pitch, np.exp(1.2*fragments))
    cone = np.exp(-((u-0.04+0.31*v)/0.11)**2 - ((v+0.025)/0.19)**2)
    rays = noise(u/(0.65-np.minimum(v, 0.52)), v*0.09, 0.018, 61)
    # 星の直下には空洞があり、吹き払われずに残った小雲の照らされた側だけが明るい
    reflected *= 1 - 0.38*np.exp(-((u-0.42*v)/0.54)**2 - ((v+0.1)/0.92)**2)
    reflected += cone * np.exp(1.36*rays + 0.92*fragments)
    return reflected[..., None] * (0.87, 1.0, 1.25) + arcs[..., None] * (2.6, 1.6, 0.98), np.zeros_like(x)


def disk_arc(radius, start, stop, expansion, seed):
    angle = np.linspace(start, stop, 68, dtype=np.float32)
    r = radius * np.exp(expansion * (angle - (start + stop) * 0.5))
    r += 0.55 * np.sin(angle * 7.0 + seed) + 0.30 * np.sin(angle * 19.0 - seed)
    return np.column_stack((r * np.cos(angle), -r * np.sin(angle) * M31_AXIS_RATIO))


def andromeda(x, y, pitch):
    knots = np.zeros_like(x)
    haze = noise(x, y, 3.2, 42) + 0.52 * noise(x, y, 1.05, 851)
    gaps = np.clip(0.78 + 0.96*haze + 0.56*noise(x, y, 6.0, 257), 0.06, 1.25)
    gaps *= 0.72 - 0.28*np.tanh((x-2.0)/9.0)
    dust = filaments(x, y, M31_LANES, pitch, gaps)
    rng = np.random.default_rng(3151)
    # 輪の一周を同じ密度にせず、近い側の暗い帯と不連続な星形成域を区別する
    for radius, start, stop, expansion, strength in (
        (35.7, -2.77, -1.44, 0.11, 0.34), (44.0, -1.56, -0.11, 0.08, 0.44),
        (55.5, -2.88, -1.62, 0.13, 0.27), (40.5, 0.05, 1.02, 0.10, 0.18),
        (47.5, 1.54, 2.72, 0.08, 0.11), (63.0, 0.32, 1.36, 0.12, 0.15),
    ):
        main = disk_arc(radius, start, stop, expansion, radius)
        width = 0.68 - radius * 0.004
        brush(x, y, dust, main, np.hypot(width, 0.45*pitch), strength, gaps)
        for offset in (-1.3, 0.6, 2.1):
            count = int(rng.integers(12, 37))
            index = int(rng.integers(1, len(main) - count))
            branch = main[index:index+count].copy()
            along = np.linspace(0.0, 1.0, count)
            # 一部の枝は元の腕に合流させ、投影した短軸方向へ細く裂く
            split = along**2 if offset > 0 else np.sin(np.pi * along)
            branch[:, 0] += np.sign(branch[0, 0]) * split * offset * 1.6
            branch[:, 1] += split * (offset + 0.09*rng.standard_normal(count))
            brush(x, y, dust, branch, np.hypot(width * 0.36, 0.41*pitch), strength * 1.28, gaps)
        for index in rng.integers(1, len(main) - 1, size=31):
            location = main[index] + rng.normal(0.0, (1.3, 0.36))
            # 大きな HII 域の周りにより細かい青い星団を寄せる
            for _ in range(4):
                center = location + rng.normal(0.0, (0.38, 0.19))
                width = rng.uniform(0.038, 0.18)
                sigma = np.hypot(width, 0.42 * pitch)
                low = center - 4 * sigma
                high = center + 4 * sigma
                i, j = np.searchsorted(x[0], (low[0], high[0]))
                k, l = np.searchsorted(y[:, 0], (low[1], high[1]))
                rect = np.s_[k:l, i:j]
                radius_squared = (x[rect] - center[0])**2 + (y[rect] - center[1])**2
                knots[rect] += rng.uniform(0.45, 2.4) * (width / sigma)**2 * np.exp(-0.5 * radius_squared / sigma**2)
    radius = np.hypot(x, y/M31_AXIS_RATIO)
    shreds = noise(x + 0.16*haze, y, 0.83, 871) + 0.51*noise(x, y, 0.34, 14)
    shreds += 0.37*noise(x, y, 0.15, 378) + 0.24*noise(x, y, 0.061, 618)
    # 核の光には円盤のむらを掛けず、青い星と HII は腕の外縁に偏らせる
    disk = 1 - np.exp(-radius**2 / 1800)
    arm = disk * (1 - np.exp(-2.4*dust))
    emission = (1.32, 1.0, 0.76) + disk[..., None] * (-0.70, -0.08, 1.22) + arm[..., None] * (0.08, 0.35, 0.72)
    emission += (knots * disk**2)[..., None] * (1.38, 0.63, 1.22)
    # 北西の手前の腕はバルジを斜めに横切る。接線方向に星が見える隙間を残す
    lane = y - 5.37 + 0.010*(x+10)**2 + 0.18*haze
    dust += np.exp(-((x+12)/5.3)**2) * (0.91*np.exp(-(lane/0.46)**2) + 0.35*np.exp(-((lane-1.95)/0.17)**2))
    # 平らな帯を描かず、塵の腕の周囲で切れた雲の端が分かれるようにする
    diffuse = (1.0 - np.exp(-2.8*dust)) * np.maximum(shreds + 0.22, 0.0)
    return emission, 0.78*dust * np.exp(0.78*shreds) + 0.33*diffuse


def model(name, x, y, catalog):
    index = tuple(DEEP_SKY_MODEL).index(name)
    first, count, _, _ = catalog[DEEP_SKY_FIRST_TEXEL + 2 + index * 2]
    light = np.zeros((*x.shape, 3), np.float32)
    depth = np.zeros_like(light)
    if name == "M31":
        east, north = M31_AXIS
        x, y = x*east - y*north, x*north + y*east
    for shape, profile, value in catalog[int(first):int(first) + 3*int(count)].reshape(-1, 3, 4):
        dx, dy = x * ARCMIN - shape[0], y * ARCMIN - shape[1]
        east, north = np.sin(shape[2]), np.cos(shape[2])
        r = np.hypot(dx*east + dy*north, (dy*east - dx*north) / profile[0]) / shape[3]
        f = np.exp(-np.abs(r - profile[2])**profile[1])[..., None]
        light += f * np.maximum(value[:3], 0.0)
        depth += f * np.maximum(-value[:3], 0.0)
    return light, depth


def encode(rgb):
    luminance = rgb @ LUMA
    color = np.log2(np.maximum(rgb[..., (0, 2)], 1e-12) / np.maximum(rgb[..., 1:2], 1e-12))
    bottom, top = LOG_LUMA
    log_luminance = np.clip((np.log2(np.maximum(luminance, 2.0**bottom)) - bottom) / (top-bottom), 0.0, 1.0)
    code = np.empty((*luminance.shape, 4), np.uint8)
    word = np.rint(log_luminance * 65535.0).astype(np.uint16)
    code[..., 0] = word >> 8
    code[..., 1] = word & 255
    code[..., 2:] = np.rint(np.clip(color / (2*LOG_COLOR) + 0.5, 0.0, 1.0) * 255.0)
    return code


def tile(name, catalog, size, extent, center):
    x, y = grid(size, extent)
    x += center[0]
    y += center[1]
    pitch = 2.0 * max(extent) / size
    emission, extra_depth = {"M42": orion, "M31": andromeda, "M45": pleiades}[name](x, y, pitch)
    light, depth = model(name, x, y, catalog)
    reference = light * np.exp(-depth)
    if name == "M31":
        # 基底の滑らかな二重の輪も塵の切れ目を通して見る
        strand = noise(x, y, 1.7, 813) + 0.65*noise(x, y, 0.48, 748)
        depth *= 0.065 * np.exp(1.6*strand - 0.24)[..., None]
        # 既存の中心星の光を広いバルジに分配し、核と腕が同時に見える面輝度にする
        bulge = np.hypot(x, y/0.61)
        disk = np.hypot(x, y/M31_AXIS_RATIO)
        surface = 1.35*np.exp(-bulge/8.4) + 0.39*np.exp(-disk/24) + 2.9*np.exp(-bulge/1.05)
        light = (surface * np.exp(-(disk/68)**2))[..., None]
    if name == "M45":
        # 反射光を星団全体に広げ、扇の桁だけが突出しないようにする
        light = 0.045*light + 0.59*np.sqrt(light * 9.0)
        for east, north, width in ((-9.23, -10.09, 7.0), (-16.02, 15.08, 7.4), (6.65, -0.70, 6.7), (-29.08, -0.14, 5.1)):
            halo = np.exp(-((x-east)**2 + (y-north)**2)/width**2)
            light += halo[..., None] * (55.0, 90.0, 145.0)
        # 星ごとの円い光を増やすだけでは星間が暗いままなので、マイアからアルキオネとメローペへ続く幕を置く
        bridge = np.exp(-((x + 6.0 + 0.82*y)/8.8)**2 - ((y-5.0)/12.5)**2)
        bridge += 0.72*np.exp(-((x + 12.0 + 0.18*y)/6.2)**2 - ((y+1.5)/14.0)**2)
        light += bridge[..., None] * (17.0, 31.0, 56.0)
        # メローペの下の扇には星団の外から入る散乱光もあり、中央の細い二筋より裾が広い
        u, v = x - IC349[0], y - IC349[1]
        veil = np.exp(-((u - 0.33*v)/(4.5 + 0.28*np.abs(v)))**2 - ((v+9.0)/8.0)**2)
        light += veil[..., None] * (54.0, 82.0, 125.0)
    if name == "M42":
        # 南の殻の外側に漏れた光と北の反射星雲。M43 は別の天体として加わる
        halo = np.exp(-((x+3.0)/14)**2 - ((y+6.0)/15)**2)
        north = np.exp(-((x+0.8)/6.5)**2 - ((y-25.0+0.25*x)/3.6)**2)
        north *= np.exp(noise(x, y, 2.3, 42) + 0.7*noise(x, y, 0.8, 43))
        light += (20*halo + 12*north)[..., None] * (0.5, 0.9, 1.22)
    absorption = (0.42, 1.0, 1.97) if name == 'M31' else (0.80, 1.0, 1.30)
    rgb = light * emission * np.exp(-depth - extra_depth[..., None] * absorption)
    # 台地と中心タイルで同じ現像になるよう、大きい地図で求めた正規化を共有する
    return rgb, reference


def main():
    catalog = np.fromfile(OUT_DAT, "<f4").reshape(-1, 4)
    for tier, size in enumerate(SIZES, start=1):
        atlas = np.empty((3*size, 3*size, 4), np.uint8)
        for index, (name, extents) in enumerate(EXTENTS.items()):
            columns = slice(index*size, (index+1)*size)
            for level, extent in enumerate(extents):
                rgb, reference = tile(name, catalog, size, extent, CENTERS[name][level])
                if level == 0:
                    scale = (reference @ LUMA).sum() / (rgb @ LUMA).sum()
                atlas[level*size:(level+1)*size, columns] = encode(rgb * scale)
        path = TEXTURES / f"deep_sky_detail_{tier}.dat"
        atlas.tofile(path)
        print(f"{path.name}: {3*size} x {3*size}, {atlas.nbytes / 2**20:.2f} MiB", flush=True)


if __name__ == "__main__":
    main()
