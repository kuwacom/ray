#ifndef SKY_PRECIPITATION_ROOF_GLSL
#define SKY_PRECIPITATION_ROOF_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/precipitation.glsl"

const int RAIN_ROOF_CELLS = 24; // この上は雨が当たるとみなす

// 雨を通すブロック (草花・つる・作物・レールなど)。ほかの物が上にあれば屋根とみなす
bool rainPassesBlock(int id) {
    return id == BLOCK_AIR || (id >= BLOCK_PLANT_SHORT && id <= BLOCK_PLANT_TALL_UPPER) || id == BLOCK_VINES
        || id == BLOCK_CROPS || id == BLOCK_NON_OCCLUDING;
}

bool rainUnderRoof(vec3 pos) {
    for (int k = 0; k < RAIN_ROOF_CELLS; k++) {
        ivec3 cell = playerToVoxelCell(pos + vec3(0.0, float(k) + 0.5, 0.0));
        if (!isInVoxelVolume(cell)) return false;
        if (!rainPassesBlock(fetchVoxelBlockId(cell))) return true;
    }
    return false;
}

#if RAIN_PARTICLES_MODE == 1 && defined RAIN_WIND_OCCLUSION
bool rainUpwindBlocked(vec3 head, vec3 trail, float height, out float rise) {
    const int RAIN_WIND_TRACE_CELLS = 32;
    if (WEATHER_WIND_SPEED == 0.0) return false;
    vec3 origin = playerToVoxel(head);
    // 真上までの高さで打ち切ると、雷雨で傾いても高い壁の雨陰が縮まらない
    vec3 dir = trail / trail.y;
    ivec3 cell = ivec3(floor(origin));
    ivec3 stepCell = ivec3(sign(dir));
    vec3 invDir = 1.0 / max(abs(dir), vec3(1e-6));
    vec3 edge = mix(fract(origin), 1.0 - fract(origin), greaterThan(dir, vec3(0.0)));
    vec3 next = mix(edge * invDir, vec3(1e6), equal(stepCell, ivec3(0)));
    rise = 0.0;
    // 粒がたどってきた短い道を調べ、風下側の壁の際で筋が突然現れるのを抑える
    for (int i = 0; i < RAIN_WIND_TRACE_CELLS; i++) {
        if (!isInVoxelVolume(cell)) break;
        if (!rainPassesBlock(fetchVoxelBlockId(cell))) return true;
        #if defined DOF && defined PRECIP_FLAKES
        // 前景の裏の雨も辿る時は、可変添字で 3 軸を書き戻さず同時に進める。同値なら従来の z, y, x 順
        float t = min(next.x, min(next.y, next.z));
        if (t >= height) break;
        rise = t;
        bvec3 axis = bvec3(next.x < min(next.y, next.z), next.y <= next.x && next.y < next.z, next.z == t);
        cell += ivec3(axis) * stepCell;
        next += vec3(axis) * invDir;
        #else
        int a = next.x < next.y ? (next.x < next.z ? 0 : 2) : (next.y < next.z ? 1 : 2);
        if (next[a] >= height) break;
        rise = next[a];
        cell[a] += stepCell[a];
        next[a] += invDir[a];
        #endif
    }
    return false;
}
#endif

// 濡れの風投影が有効なとき、斜めに吹き込める軒下は真上の屋根で二重に遮らない
bool rainPathBlocked(vec3 head) {
#if RAIN_PARTICLES_MODE == 1 && defined RAIN_WIND_OCCLUSION
    float rise;
    if (rainUpwindBlocked(head, vec3(-precipitationWind(), RAIN_FALL_SPEED).xzy, RAIN_WIND_TRACE_HEIGHT, rise)) return true;
    #if defined RAIN_WET_WIND && defined RAIN_ROOF_COLUMNS
    if (WEATHER_WIND_SPEED > 0.0) return false;
    #endif
#endif
    return rainUnderRoof(head);
}

#endif
