/*
 * ボクセル空間 (カメラ追従のブロック単位グリッド)
 * - セル (0,0,0) のワールド座標 = cameraBlock - VOXEL_HALF
 * - voxelPos = playerPos + cameraFract + VOXEL_HALF。セル = ivec3(floor(voxelPos))
 * - 前フレームのデータは「今のセル + getVoxelFrameOffset()」に格納されている
 */
#ifndef COMMON_VOXEL_SPACE_GLSL
#define COMMON_VOXEL_SPACE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"

const ivec3 VOXEL_SIZE = ivec3(VOXEL_SIZE_X, VOXEL_SIZE_Y, VOXEL_SIZE_Z);
const ivec3 VOXEL_HALF = VOXEL_SIZE / 2;

// Iris の cameraPositionInt は切り捨てなので、負の座標でも床関数になるよう補正する
ivec3 getCameraBlock() { return cameraPositionInt + ivec3(floor(cameraPositionFract)); }
vec3 getCameraFract() { return cameraPositionFract - floor(cameraPositionFract); }
ivec3 getPreviousCameraBlock() { return previousCameraPositionInt + ivec3(floor(previousCameraPositionFract)); }

vec3 playerToVoxel(vec3 playerPos) { return playerPos + getCameraFract() + vec3(VOXEL_HALF); }
vec3 voxelToPlayer(vec3 voxelPos) { return voxelPos - getCameraFract() - vec3(VOXEL_HALF); }

ivec3 playerToVoxelCell(vec3 playerPos) { return ivec3(floor(playerToVoxel(playerPos))); }

bool isInVoxelVolume(ivec3 cell) {
    return all(greaterThanEqual(cell, ivec3(0))) && all(lessThan(cell, VOXEL_SIZE));
}

bool isInVoxelVolume(vec3 voxelPos) {
    return all(greaterThanEqual(voxelPos, vec3(0.0))) && all(lessThan(voxelPos, vec3(VOXEL_SIZE)));
}

// 今フレームのセル c に対応する前フレームのセル = c + getVoxelFrameOffset()
ivec3 getVoxelFrameOffset() { return getCameraBlock() - getPreviousCameraBlock(); }

// 体積の端に近づくほど 0 に落ちる重み (外側はバニラのライトマップへフォールバックさせる)
// margin は端からの幅 (ブロック)。短い辺で中心まで落ちないよう、各軸の長さの 3/8 (中心の 1/4 は 1 のまま) までに抑える
float voxelEdgeFade(vec3 voxelPos, float margin) {
    vec3 d = min(voxelPos, vec3(VOXEL_SIZE) - voxelPos);
    return saturate(minOf(d / min(vec3(margin), vec3(VOXEL_SIZE) * 0.375)));
}

#if VOXEL_FAR_RANGE > 0
/*
 * 細かい窓の外のボクセル (lib/light/voxel_far.glsl) に中身がある所の重み。playerPos はカメラからの相対。端で 0 に落ちる
 * 影パスが地形を描くのは、voxelDistance (= VOXEL_FAR_RANGE) と shadowDistance の立方体、描画距離 (far、水平の円) のいちばん内側までで、
 * その外は遮るものも光源も無い。VOXEL_FAR_RANGE の立方体の端で切ると、描画距離や影の距離のほうが短い時に、その先が
 * 光源の無い窓の外 (直接光 0、間接光は抑えたライトマップ) として暗くなり、届く所の縁から線で切り替わった
 * 幅は届く半径の VOXEL_FAR_FADE_FRACTION (最低 minFade) で、立方体の角も円の縁も同じ幅で溶かす
 */
const float VOXEL_FAR_MARGIN = 2.0;        // 立方体の外周の何ブロックを使わないか (影パスの描く範囲の縁で欠けやすい)
const float VOXEL_FAR_CHUNK_MARGIN = 16.0; // 描画距離の縁の 1 チャンクは欠けやすい
const float VOXEL_FAR_FADE_FRACTION = 0.15;

float voxelFarDataWeight(vec3 playerPos, float minFade) {
    float cubeReach = min(float(VOXEL_FAR_RANGE), shadowDistance) - VOXEL_FAR_MARGIN;
    float circleReach = far - VOXEL_FAR_CHUNK_MARGIN;
    float fade = max(minFade, min(cubeReach, circleReach) * VOXEL_FAR_FADE_FRACTION);
    float d = min(cubeReach - maxOf(abs(playerPos)), circleReach - length(playerPos.xz));
    return smoothstep(0.0, 1.0, d / fade);
}
#endif

#endif
