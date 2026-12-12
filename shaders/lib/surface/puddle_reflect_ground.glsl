#ifndef SURFACE_PUDDLE_REFLECT_GROUND_GLSL
#define SURFACE_PUDDLE_REFLECT_GROUND_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/rain_impact.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/puddle.glsl"
//@include "/lib/surface/rain_wet.glsl"

#ifdef PUDDLE_REFLECT
float puddleReflectThreshold(ivec3 cell, float growth) {
    float amount = PUDDLE_AMOUNT * growth;
    #if RAIN_WET_MODE == 1
    amount *= puddleRetention(blockColorKind(fetchVoxelBlockId(cell)));
    #endif
    return puddleThreshold(amount);
}

// 光子の自己交差を避ける浮かせ幅を含めず、実際の床の高さで雨の直撃だけを見る
float puddleReflectExposure(vec3 playerPos) {
    float climate = rainClimate(playerPos.y + cameraPosition.y);
    #ifdef RAIN_ROOF_COLUMNS
    return climate * rainRoofExposure(playerPos, vec3(0.0, 1.0, 0.0), 0.0, 0.0).x;
    #else
    return climate;
    #endif
}
#endif

#endif
