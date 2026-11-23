/*
 * 細かい窓の外の設置光源 (light モジュール, VOXEL_FAR_RANGE)
 * 影パスの地形の頂点が、窓の外の光源のブロックを位置の表 (binLights の後ろ、lib/light/light_bins.glsl) に 1 回ずつ入れる
 * (光源のブロックは面の数だけ四角形が来るので、位置をキーに atomicCompSwap で重ねない)
 * deferred の floodfill が表を読み、窓の中の光源と同じ式で光源の一覧に登録する (program/light/floodfill.csh)
 * ビンは窓の外だけ、ワールドの 32 ブロック格子でカメラ中心の立方体に置く (program/light/light_bins.csh)。読むのは窓の外の着色点だけ
 */
#ifndef LIGHT_FAR_LIGHTS_GLSL
#define LIGHT_FAR_LIGHTS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/light_bins.glsl"

#if VOXEL_FAR_RANGE > 0
// 空きを探す数。表の大きさ (16384) の半分を超えると入らない光源が出始める
const int FAR_LIGHT_PROBES = 16;

// 位置のキー (カメラのブロックからの相対、各軸 10 bit で ±512)。最上位の bit を立てて 0 (空き) と区別する
uint farLightKey(ivec3 rel) {
    uvec3 u = uvec3(rel + 512);
    return u.x | (u.y << 10u) | (u.z << 20u) | 0x80000000u;
}

ivec3 farLightKeyRel(uint key) {
    return ivec3(key & 1023u, (key >> 10u) & 1023u, (key >> 20u) & 1023u) - 512;
}

#ifdef SSBO_LIGHT_BINS_WRITE
// rel はカメラのブロックからの相対のセル、voxelData は細かい窓と同じ形 (packVoxelBlock)
void insertFarLight(ivec3 rel, uint voxelData) {
    uint key = farLightKey(rel);
    uint h = pcgHash(key) & uint(FAR_LIGHT_TABLE_SIZE - 1);
    for (int i = 0; i < FAR_LIGHT_PROBES; i++) {
        uint slot = uint(FAR_LIGHT_TABLE_BASE) + 2u * h;
        uint old = atomicCompSwap(lightBins.binLights[slot], 0u, key);
        if (old == 0u) {
            lightBins.binLights[slot + 1u] = voxelData;
            return;
        }
        if (old == key) return;
        h = (h + 1u) & uint(FAR_LIGHT_TABLE_SIZE - 1);
    }
}
#endif

// 段 lvl のビンの 1 辺 (ブロック)
int lightFarBinSize(int lvl) { return LIGHT_FAR_BIN_SIZE << lvl; }

// 段 lvl のビンの格子の座標。rel はカメラのブロックからの相対のセル
ivec3 lightFarBinCoord(ivec3 rel, int lvl) {
    ivec3 b = ((rel + (getCameraBlock() & (lightFarBinSize(lvl) - 1))) >> (LIGHT_FAR_BIN_SHIFT + lvl)) + LIGHT_FAR_BIN_HALF;
    return clamp(b, ivec3(0), ivec3(LIGHT_FAR_BIN_GRID - 1));
}

// 段 lvl が必ず覆う立方体の半径 (格子はワールドにそろえるので、カメラの位置によらず覆うのはこの内側)
int lightFarLevelReach(int lvl) { return LIGHT_FAR_BIN_HALF * lightFarBinSize(lvl); }

// 着色点 (カメラからの相対のセル rel) が読む段。覆う段のうち一番細かいもの
int lightFarBinLevel(ivec3 rel) {
    int m = max(max(max(rel.x, -1 - rel.x), max(rel.y, -1 - rel.y)), max(rel.z, -1 - rel.z));
    int lvl = 0;
    for (int k = 0; k < LIGHT_FAR_BIN_LEVELS - 1; k++) {
        if (m >= lightFarLevelReach(lvl)) lvl++;
    }
    return lvl;
}

// ビンの番号は細かいビンの後に段の順に続ける (LIGHT_BINS_ALLOC から)
int lightFarBinIndex(ivec3 b, int lvl) {
    return LIGHT_BINS_ALLOC + lvl * LIGHT_FAR_BINS_PER_LEVEL + b.x + LIGHT_FAR_BIN_GRID * (b.y + LIGHT_FAR_BIN_GRID * b.z);
}

// 段 lvl の格子の座標 b のビンの箱の下の角 (細かい窓の座標)
vec3 lightFarBinLow(ivec3 b, int lvl) {
    int s = lightFarBinSize(lvl);
    return vec3((b - LIGHT_FAR_BIN_HALF) * s - (getCameraBlock() & (s - 1)) + VOXEL_HALF);
}
#endif

#endif
