#ifndef SKY_PRECIPITATION_ROOF_GLSL
#define SKY_PRECIPITATION_ROOF_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/voxel_read.glsl"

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
bool rainUpwindBlocked(vec3 head, vec3 trail) {
    const float RAIN_WIND_TRACE_DISTANCE = 4.0;
    const int RAIN_WIND_TRACE_CELLS = 8;
    if (dot(trail.xz, trail.xz) < 0.0001) return false;
    vec3 origin = playerToVoxel(head);
    vec3 dir = normalize(trail);
    ivec3 cell = ivec3(floor(origin));
    ivec3 stepCell = ivec3(sign(dir));
    vec3 invDir = 1.0 / max(abs(dir), vec3(1e-6));
    vec3 edge = mix(fract(origin), 1.0 - fract(origin), greaterThan(dir, vec3(0.0)));
    vec3 next = mix(edge * invDir, vec3(1e6), equal(stepCell, ivec3(0)));
    // 粒がたどってきた短い道を調べ、風下側の壁の際で筋が突然現れるのを抑える
    for (int i = 0; i < RAIN_WIND_TRACE_CELLS; i++) {
        if (!isInVoxelVolume(cell)) break;
        if (!rainPassesBlock(fetchVoxelBlockId(cell))) return true;
        int a = next.x < next.y ? (next.x < next.z ? 0 : 2) : (next.y < next.z ? 1 : 2);
        if (next[a] >= RAIN_WIND_TRACE_DISTANCE) break;
        cell[a] += stepCell[a];
        next[a] += invDir[a];
    }
    return false;
}
#endif

#endif
