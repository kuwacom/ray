#ifndef POST_DOF_BACKGROUND_GLSL
#define POST_DOF_BACKGROUND_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/transforms.glsl"

#if defined DOF && defined DOF_BACKGROUND_TRACE && RAY_VOXEL_FACE_TABLE
const vec2 DOF_TRACE_DISTANCE = vec2(1.05, 3.0);
const vec2 DOF_TRACE_REACH = vec2(0.012, 0.024);

// 短いレイが地形に当たらなかっただけで森や洞窟を空にしない。近くの同じ高さか上に空が見える時に限る
bool dofOpenSky() {
    // 視線と一緒に照会点をずらすと、別の草の抜き形を空の判定に転写してしまう
    const vec2 inset = vec2(0.125, 0.875);
    return texelFetch(depthtex1, ivec2(viewSize() * inset), 0).r >= 1.0
        || texelFetch(depthtex1, ivec2(viewSize() * inset.yy), 0).r >= 1.0
        || texelFetch(depthtex1, ivec2(viewSize() * vec2(0.5, inset.y)), 0).r >= 1.0
        || texelFetch(depthtex1, ivec2(viewSize() * vec2(inset.x, 0.5)), 0).r >= 1.0
        || texelFetch(depthtex1, ivec2(viewSize() * vec2(inset.y, 0.5)), 0).r >= 1.0;
}
#endif

#endif
