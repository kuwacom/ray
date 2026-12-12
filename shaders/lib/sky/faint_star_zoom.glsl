#ifndef SKY_FAINT_STAR_ZOOM_GLSL
#define SKY_FAINT_STAR_ZOOM_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/zoom_star_tiles.glsl"
//@include "/lib/post/telescope.glsl"
//@include "/lib/sky/milky_way.glsl"
//@include "/lib/sky/star_frame.glsl"

#if defined SSBO_SKY_ZOOM_STAR_TILES && defined STAR_CATALOG && defined STAR_FAINT && defined STARS && defined WORLD_OVERWORLD && SKY_ZOOM_DETAIL > 0
const float ZOOM_STAR_ARCSEC = PI / (180.0 * 3600.0);
const float ZOOM_STAR_ANGLE = 8.0 * ZOOM_STAR_ARCSEC;
const float ZOOM_STAR_FIRST_MAG = 15.5;
const float ZOOM_STAR_BAND_WIDTH = 1.5;
const int ZOOM_STAR_BANDS = SKY_ZOOM_DETAIL + 1;
const float ZOOM_STAR_MAX_MAG = ZOOM_STAR_FIRST_MAG + ZOOM_STAR_BAND_WIDTH * float(ZOOM_STAR_BANDS);
const float ZOOM_STAR_FLUX_SLOPE = 1.32877124; // 0.4 log2(10)
const float ZOOM_STAR_COUNT_GROWTH = 2.6;
// 帯ごとの件数は等比級数。12 個の枠に平均 4 個を目安に、暗い端は面光に残す
const float ZOOM_STAR_BUDGET = float(ZOOM_STAR_TILE_CAPACITY) / 3.0;
const float ZOOM_STAR_LIGHT_GROWTH = 0.65309;
const float ZOOM_STAR_BASE_CELL_COUNT = 5756.0; // 14–15.5 等の帯のセルの一辺をさらに 2 倍に分ける
const uint ZOOM_STAR_TILE_SIZE = 16u;
const vec3 ZOOM_STAR_BLUE = vec3(0.9220, 0.9930, 1.2993);
const vec3 ZOOM_STAR_YELLOW = vec3(1.1594, 0.9694, 0.8339);
const vec3 ZOOM_STAR_RED = vec3(1.4188, 0.9239, 0.5202);
const float ZOOM_STAR_LOG_MIN = -45.0;
const float ZOOM_STAR_LOG_SPAN = 42.0;
const uint ZOOM_STAR_LIGHT_MASK = 1023u;

uint zoomStarTileSize(uvec2 viewSize) {
    // SSBO の上限を超えないよう、大きな写真では 1 区画の画素数を広げる
    return max(ZOOM_STAR_TILE_SIZE, (max(viewSize.x, viewSize.y) + ZOOM_STAR_MAX_TILES_AXIS - 1u) / ZOOM_STAR_MAX_TILES_AXIS);
}

uvec2 zoomStarTileGrid(uvec2 viewSize, uint size) { return (viewSize + size - 1u) / size; }

uint zoomStarTileOffset(uvec2 grid, uvec2 tile) { return ZOOM_STAR_TILE_STRIDE * (grid.x * tile.y + tile.x); }

float zoomStarPixelAngle() { return 2.0 / (viewHeight * gbufferProjection[1][1]); }

float zoomStarVariance(float pixelAngle) {
#if defined LENS_TELESCOPE
    return sqr(TELESCOPE_CORE_SIGMA * TELESCOPE_WAVELENGTH.g / (PI * TELESCOPE_DIAMETER * pixelAngle)) + TELESCOPE_PIXEL_VARIANCE;
#elif STAR_DEVELOPMENT == 1
    return 1.0;
#else
    return 0.42;
#endif
}

float zoomStarLimit(float pixelAngle) {
    return min(ZOOM_STAR_MAX_MAG, ZOOM_STAR_FIRST_MAG + 2.4 * log2(ZOOM_STAR_ANGLE / pixelAngle));
}

#if STAR_DEVELOPMENT == 0
float zoomStarVisualLimit(float pixelAngle, float physicalLimit) {
    float assist = 1.0 - smoothstep(3.0 * ZOOM_STAR_ARCSEC, ZOOM_STAR_ANGLE, pixelAngle);
    return mix(physicalLimit, max(physicalLimit, zoomStarLimit(pixelAngle)), assist);
}

// 既存の明るい星には集光を足さず、拡大で分離した暗い星だけを淡く持ち上げる
float zoomStarVisualFlux(float magnitude, float limit) {
    return 0.0011 * exp2(0.36 * (limit - magnitude)) * smoothstep(0.0, 1.2, limit - magnitude);
}
#else
float zoomStarPhotoLimit(float pixelAngle, float variance, float transmit) {
    float peak = MW_ZERO_MAG_SR * PHYSICAL_NIGHT_SKY * frameData.exposure * transmit / (TAU * variance * sqr(pixelAngle));
    float exposureLimit = log2(max(peak, 1e-30) / 8.6234e-4) / ZOOM_STAR_FLUX_SLOPE;
    return min(zoomStarLimit(pixelAngle), exposureLimit);
}
#endif

// 裾を含む区画の面積 (平方度)。星の属する天球のセルで等級を制限し、画面上の走査順による選別を避ける
float zoomStarArea(float pixelAngle, float variance) {
    float width = float(zoomStarTileSize(uvec2(viewWidth, viewHeight))) + 6.0 * sqrt(variance);
    return sqr(degrees(pixelAngle) * width);
}

#ifdef SKY_ZOOM_STAR_CANDIDATES
float zoomStarCandidateLimit(float pixelAngle, float variance) {
    #if STAR_DEVELOPMENT == 0
        #ifdef LENS_TELESCOPE
    float gain = telescopeVisualGain().x;
        #else
    // このパスを起動する倍率では、30 mm のスパイグラスは瞳径で決まる上限に達する
    float gain = sqr(30.0 / 7.0);
        #endif
    return zoomStarVisualLimit(pixelAngle, 6.5 + log2(gain) / ZOOM_STAR_FLUX_SLOPE);
    #else
    return zoomStarPhotoLimit(pixelAngle, variance, 1.0);
    #endif
}

uint zoomStarPackLight(float magnitude, float limit, float bv, vec2 uv) {
    vec3 color = bv < 1.0 ? mix(ZOOM_STAR_BLUE, ZOOM_STAR_YELLOW, bv) : mix(ZOOM_STAR_YELLOW, ZOOM_STAR_RED, bv - 1.0);
    float av = sqr(milkyWayStar(uv, 4.0).z / 255.0) * MW_A_PTS_MAX;
    color *= exp(-av / 1.0857 * (MW_DUST_K - MW_DUST_K.g));
    #if STAR_DEVELOPMENT == 0
    color = mix(vec3(1.0), color, 0.30);
    float flux = pow(zoomStarVisualFlux(magnitude, limit), MW_DEVELOPED_FLUX_EXPONENT);
    #else
    float flux = exp2(-ZOOM_STAR_FLUX_SLOPE * magnitude) * smoothstep(0.0, 0.75, limit - magnitude);
    #endif
    vec3 light = color * (flux / luminance(color));
    // 絶対値が fp16 の刻みより小さい星も、RGB を 1 語で画素へ渡す
    vec3 stops = log2(max(light, vec3(exp2(ZOOM_STAR_LOG_MIN)))) - ZOOM_STAR_LOG_MIN;
    uvec3 code = uvec3(round(saturate(stops / ZOOM_STAR_LOG_SPAN) * float(ZOOM_STAR_LIGHT_MASK)));
    return code.x | (code.y << 10u) | (code.z << 20u);
}

void zoomStarCandidates(uvec2 tile, uint tileSize, uvec2 viewSize, float pixelAngle) {
    uint offset = zoomStarTileOffset(zoomStarTileGrid(viewSize, tileSize), tile);
    float variance = zoomStarVariance(pixelAngle);
    float limitingMagnitude = zoomStarCandidateLimit(pixelAngle, variance);
    if (limitingMagnitude <= ZOOM_STAR_FIRST_MAG) {
        zoomStarTiles.cells[offset] = 0u;
        return;
    }

    float reach = 3.0 * sqrt(variance);
    float maxDensity = ZOOM_STAR_BUDGET / zoomStarArea(pixelAngle, variance);
    vec2 lo = vec2(tile * tileSize);
    vec2 hi = min(lo + float(tileSize), vec2(viewSize));
    vec2 center = (lo + hi) * (0.5 / vec2(viewSize));
    // 視線の向きだけが必要なので、無限遠投影でも逆投影が有限になる深度を選ぶ
    vec3 dir = normalize(viewToPlayerDir(screenToView(vec3(center, 0.5))));
    StarFrame frame = starFrame();
    vec3 q = starToEquatorial(frame, dir);
    float radius = pixelAngle * (0.5 * length(hi - lo) + reach) * 1.03;
    vec3 a = abs(q);
    uvec3 faces = uvec3(lessThanEqual(vec3(maxOf(a)) - a, vec3(sqrt(2.0) * radius)));
    uint faceMask = faces.x | (faces.y << 1u) | (faces.z << 2u);

    uint count = 0u;
    float cellCount = ZOOM_STAR_BASE_CELL_COUNT;
    float densityGrowth = ZOOM_STAR_COUNT_GROWTH;
    for (int band = 0; band < ZOOM_STAR_BANDS; band++) {
        float firstMagnitude = ZOOM_STAR_FIRST_MAG + ZOOM_STAR_BAND_WIDTH * float(band);
        if (firstMagnitude >= limitingMagnitude || count >= ZOOM_STAR_TILE_CAPACITY) break;
        float cellAngle = HALF_PI / cellCount;
        float angularArea = sqr(degrees(cellAngle));
        for (uint candidates = faceMask; candidates != 0u; candidates &= candidates - 1u) {
            int axis = findLSB(candidates);
            vec3 ray = starFaintFaceAxes(q, axis);
            float normal = abs(ray.z);
            float side = sign(ray.z);
            uint face = 2u * uint(axis) + uint(ray.z < 0.0);
            vec2 p = atan(ray.xy / normal) / cellAngle + 0.5 * cellCount;
            vec2 bounds = (radius / cellAngle) * inversesqrt(ray.xy * ray.xy + sqr(normal) - sqr(radius));
            ivec2 first = max(ivec2(floor(p - bounds)), ivec2(0));
            ivec2 last = min(ivec2(floor(p + bounds)), ivec2(int(cellCount) - 1));
            for (int y = first.y; y <= last.y && count < ZOOM_STAR_TILE_CAPACITY; y++) {
                for (int x = first.x; x <= last.x && count < ZOOM_STAR_TILE_CAPACITY; x++) {
                    vec2 cell = vec2(x, y);
                    vec2 cellUv = tan((cell + 0.5) * cellAngle - 0.25 * PI);
                    vec3 cellDir = starFaintFaceDir(cellUv, side, axis);
                    vec2 uv2 = 1.0 + cellUv * cellUv;
                    float r2 = uv2.x + uv2.y - 1.0;
                    vec2 coord = milkyWayCoord(milkyWayGalactic(cellDir, MILKY_WAY_EQUATORIAL_POLE, MILKY_WAY_EQUATORIAL_CORE));
                    float density = milkyWayBand(milkyWayBandCode(coord, 5), 5).x;
                    // この帯より明るい星の累積密度を先に引く。セルごとに上限を等級に戻す対数は不要
                    float bandDensity = density * densityGrowth;
                    float remaining = maxDensity - (bandDensity - density * ZOOM_STAR_COUNT_GROWTH) / (ZOOM_STAR_COUNT_GROWTH - 1.0);
                    if (remaining <= 0.0) continue;
                    float occupancy = bandDensity * angularArea * (uv2.x * uv2.y / (r2 * sqrt(r2)));
                    uint key = uint(x) * 0x27d4eb2du ^ uint(y) * 0x165667b1u ^ (face + 6u * uint(band)) * 0x9e3779b9u;
                    for (int slot = 0; slot < min(4, int(ceil(occupancy))) && count < ZOOM_STAR_TILE_CAPACITY; slot++) {
                        uint hash = pcgHash(key ^ uint(slot) * 0x85ebca6bu);
                        if (float(hash) / UINT32_MAX_F + float(slot) >= occupancy) continue;
                        hash = pcgHash(hash);
                        vec2 jitter = vec2(hash >> 16u, hash & 0xFFFFu) / 65536.0;
                        vec2 position = cell + jitter;
                        if (any(greaterThan(abs(position - p), bounds))) continue;
                        vec3 star = starFaintFaceDir(tan(position * cellAngle - 0.25 * PI), side, axis);
                        vec3 player = frame.x * star.x + frame.y * star.y + frame.z * star.z;
                        vec2 pixel = viewToScreen(mat3(gbufferModelView) * player).xy * vec2(viewSize);
                        if (any(lessThan(pixel, lo - reach)) || any(greaterThan(pixel, hi + reach))) continue;
                        hash = pcgHash(hash);
                        float u = float(hash >> 16u) / 65536.0;
                        if (u * bandDensity >= remaining) continue;
                        float magnitude = firstMagnitude + ZOOM_STAR_BAND_WIDTH * log(1.0 + (ZOOM_STAR_COUNT_GROWTH - 1.0) * u) / log(ZOOM_STAR_COUNT_GROWTH);
                        if (magnitude >= limitingMagnitude) continue;
                        float color = float(hash & 0xFFFFu) / 32768.0;
                        zoomStarTiles.cells[offset + 1u + 2u * count] = packHalf2x16(pixel - lo);
                        zoomStarTiles.cells[offset + 2u + 2u * count] = zoomStarPackLight(magnitude, limitingMagnitude, color, coord);
                        count++;
                    }
                }
            }
        }
        densityGrowth *= ZOOM_STAR_COUNT_GROWTH;
        cellCount *= 2.0;
    }
    zoomStarTiles.cells[offset] = count;
}
#else
vec3 zoomStarPoints(vec2 pixel, float variance) {
    uvec2 viewSize = uvec2(viewWidth, viewHeight);
    uint tileSize = zoomStarTileSize(viewSize);
    uvec2 tile = uvec2(pixel) / tileSize;
    uint offset = zoomStarTileOffset(zoomStarTileGrid(viewSize, tileSize), tile);
    uint count = zoomStarTiles.cells[offset];
    vec2 relative = pixel - vec2(tile * tileSize);
    vec3 sum = vec3(0.0);
    for (uint i = 0u; i < count; i++) {
        vec2 d = relative - unpackHalf2x16(zoomStarTiles.cells[offset + 1u + 2u * i]);
        float r2 = dot(d, d) / variance;
        if (r2 >= 9.0) continue;
        uint data = zoomStarTiles.cells[offset + 2u + 2u * i];
        vec3 code = vec3(uvec3(data, data >> 10u, data >> 20u) & ZOOM_STAR_LIGHT_MASK);
        sum += exp2(code * (ZOOM_STAR_LOG_SPAN / float(ZOOM_STAR_LIGHT_MASK)) + (ZOOM_STAR_LOG_MIN - 0.5 * r2 * 1.44269504));
    }
    #if STAR_DEVELOPMENT == 0
    // 観望補助の点は回折の広がりを保ち、画素を細かくしても峰が黒へ沈まないようにする
    variance = min(variance, 1.0);
    #endif
    return sum / (TAU * variance * (1.0 - exp(-4.5)));
}

#if STAR_DEVELOPMENT == 1
float zoomStarDensityLimit(float density, float area) {
    float bands = log(1.0 + ZOOM_STAR_BUDGET * (1.0 - 1.0 / ZOOM_STAR_COUNT_GROWTH) / max(density * area, 1e-8)) / log(ZOOM_STAR_COUNT_GROWTH);
    return ZOOM_STAR_FIRST_MAG + ZOOM_STAR_BAND_WIDTH * bands;
}

float zoomStarLight(vec2 uv, float limit, float area) {
    // 面の連続光から、点へ移した帯に対応する平均光量を除く
    vec2 previous = milkyWayBand(milkyWayBandCode(uv, 5), 5);
    float resolved = min(limit - 0.25, zoomStarDensityLimit(previous.x, area));
    float bands = clamp((resolved - ZOOM_STAR_FIRST_MAG) / ZOOM_STAR_BAND_WIDTH, 0.0, float(ZOOM_STAR_BANDS));
    float weight = pow(ZOOM_STAR_LIGHT_GROWTH, floor(bands));
    float bandShare = ZOOM_STAR_LIGHT_GROWTH * ((1.0 - weight) / (1.0 - ZOOM_STAR_LIGHT_GROWTH) + weight * fract(bands));
    return previous.x * previous.y * (bandShare / MW_S10_TO_ZERO_MAG);
}
#endif
#endif
#endif
#endif
