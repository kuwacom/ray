#ifndef COMMON_WATER_COLUMNS_GLSL
#define COMMON_WATER_COLUMNS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/buffers/light_bins.glsl"

#ifdef WATER_LIGHT_COLUMNS
const float WATER_COLUMN_SCALE = 16.0;
// 0 を未登録に残し、バニラより低い地形の水面も記録する
const float WATER_COLUMN_Y_ORIGIN = -2048.0;
const float WATER_COLUMN_EDGE = 16.0;
const float WATER_COLUMN_FLOOR_EPS = 1.0 / WATER_COLUMN_SCALE;
const uint WATER_COLUMN_Y_MAX = 65535u;
const uint WATER_COLUMN_STILL = 1u << 8u;
const uint WATER_COLUMN_Y_SHIFT = 9u;

struct WaterColumn {
    float surface;
    float bottom;
    float weight;
    float sky;
};

float decodeWaterColumnY(uint h) { return float(h) / WATER_COLUMN_SCALE + WATER_COLUMN_Y_ORIGIN; }
int waterColumnIndex(ivec2 c) {
    ivec2 p = c + WATER_LIGHT_REFRACTION_RANGE;
    return p.x + p.y * WATER_COLUMN_SIDE;
}

ivec2 waterColumnCell(vec2 column) {
    return ivec2(floor(column + getCameraFract().xz)) + getCameraBlock().xz - getPreviousCameraBlock().xz;
}

bool waterColumnContains(ivec2 c) {
    return all(lessThan(uvec2(c + WATER_LIGHT_REFRACTION_RANGE), uvec2(WATER_COLUMN_SIDE)));
}

float waterColumnWeight(ivec2 c) {
    ivec2 edge = min(ivec2(WATER_LIGHT_REFRACTION_RANGE) + c, ivec2(WATER_LIGHT_REFRACTION_RANGE - 1) - c);
    return smoothstep(0.0, WATER_COLUMN_EDGE, float(min(edge.x, edge.y)));
}

// 今フレームの影全体と受け手が、どちらも前フレームのカメラを原点とした同じ表を読む
WaterColumn readWaterColumn(vec3 p, vec2 column, bool allowFlow) {
    int layer = (frameCounter + 1) & 1;
    float y = p.y + cameraPosition.y;
    uint top = lightBins.waterColumnTop[layer];
    if (top == 0u || y >= decodeWaterColumnY(top)) return WaterColumn(0.0, 0.0, 0.0, 0.0);
    ivec2 c = waterColumnCell(column);
    if (!waterColumnContains(c)) return WaterColumn(0.0, 0.0, 0.0, 0.0);
    int i = layer * WATER_COLUMN_COUNT + waterColumnIndex(c);
    uint surface = lightBins.waterColumnSurface[i];
    if (surface == 0u || (!allowFlow && (surface & WATER_COLUMN_STILL) == 0u)) return WaterColumn(0.0, 0.0, 0.0, 0.0);
    uint bottom = lightBins.waterColumnBottom[i];
    float weight = waterColumnWeight(c);
    // 底が地形に接する列には底面自体が描かれない。0 を反転して最高の底と解釈すると水中全体が消える
    float bottomY = bottom == 0u ? WATER_COLUMN_Y_ORIGIN : decodeWaterColumnY(WATER_COLUMN_Y_MAX - bottom);
    return WaterColumn(decodeWaterColumnY(surface >> WATER_COLUMN_Y_SHIFT) - cameraPosition.y,
        bottomY - cameraPosition.y, weight, float(surface & 255u) / 255.0);
}

WaterColumn readWaterColumn(vec3 p, vec2 column) { return readWaterColumn(p, column, false); }

// 水側の列が見つかった後の交点ではトップ・底面・スカイライトを読み直さず、水面高だけを突き合わせる
float waterColumnExitWeight(vec2 point, float surface, float tolerance) {
    ivec2 c = waterColumnCell(point);
    if (!waterColumnContains(c)) return 0.0;
    int i = ((frameCounter + 1) & 1) * WATER_COLUMN_COUNT + waterColumnIndex(c);
    uint topWord = lightBins.waterColumnSurface[i];
    float top = decodeWaterColumnY(topWord >> WATER_COLUMN_Y_SHIFT) - cameraPosition.y;
    return topWord != 0u && abs(top - surface) <= tolerance ? waterColumnWeight(c) : 0.0;
}

float waterColumnDepth(WaterColumn c, float y) {
    return c.weight > 0.0 && y >= c.bottom - WATER_COLUMN_FLOOR_EPS ? max(c.surface - y, 0.0) : 0.0;
}

#ifdef SSBO_LIGHT_BINS_WRITE
void storeWaterColumn(vec3 p, vec2 center, bool upper, float sky, bool still) {
    ivec2 c = ivec2(floor(center + getCameraFract().xz));
    if (any(lessThan(c, ivec2(-WATER_LIGHT_REFRACTION_RANGE))) || any(greaterThanEqual(c, ivec2(WATER_LIGHT_REFRACTION_RANGE)))) return;
    uint y = uint(clamp(round((p.y + cameraPosition.y - WATER_COLUMN_Y_ORIGIN) * WATER_COLUMN_SCALE), 1.0, float(WATER_COLUMN_Y_MAX - 1u)));
    int layer = frameCounter & 1;
    int i = layer * WATER_COLUMN_COUNT + waterColumnIndex(c);
    if (upper) {
        // 高さを優先し、同じ高さなら天体の影も扱える静水を残す
        atomicMax(lightBins.waterColumnSurface[i], (y << WATER_COLUMN_Y_SHIFT) | (still ? WATER_COLUMN_STILL : 0u) | uint(round(sky * 255.0)));
        atomicMax(lightBins.waterColumnTop[layer], y);
    } else {
        atomicMax(lightBins.waterColumnBottom[i], WATER_COLUMN_Y_MAX - y);
    }
}
#endif
#endif

#endif
