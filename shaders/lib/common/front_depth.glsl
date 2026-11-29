#ifndef COMMON_FRONT_DEPTH_GLSL
#define COMMON_FRONT_DEPTH_GLSL

//@include "/lib/common/encoding.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/ids/material_ids.glsl"

// 水面も手の深度域に入るので、半透明の G バッファが使えるパスでは水を手の射影へ戻さない
bool isFrontHandDepth(float depth, int translucentMat) { return isHandDepth(depth) && translucentMat != MAT_WATER; }

bool isFrontHandDepth(float depth, ivec2 texel) {
    return isHandDepth(depth) && decodeId8(unpack2x8(texelFetch(colortex5, texel, 0).a).x) != MAT_WATER;
}

float fixFrontHandDepth(float depth, ivec2 texel) {
    return isFrontHandDepth(depth, texel) ? fixHandDepth(depth) : depth;
}

#endif
