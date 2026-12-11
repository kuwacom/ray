#ifndef SKY_PRECIPITATION_ROOF_GLSL
#define SKY_PRECIPITATION_ROOF_GLSL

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

#endif
