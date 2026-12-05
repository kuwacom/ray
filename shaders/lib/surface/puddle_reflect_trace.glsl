#ifndef SURFACE_PUDDLE_REFLECT_TRACE_GLSL
#define SURFACE_PUDDLE_REFLECT_TRACE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/glass_coat.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_read.glsl"

#ifdef PUDDLE_REFLECT
// 水たまりの光路は近景だけ。受け面はブロック全面に絞り、階段や葉は遮る側だけに使う
float tracePuddleSegment(vec3 origin, vec3 ray, float limit, bool toLamp, uint flags, float entityEnd, out vec3 through, out vec3 normal) {
    through = vec3(1.0);
    normal = vec3(0.0);
    ivec3 cell = ivec3(floor(origin));
    ivec3 endCell = ivec3(floor(origin + ray * limit));
    if (toLamp && cell == endCell) return -1.0;
    ivec3 stepDir = ivec3(greaterThanEqual(ray, vec3(0.0))) * 2 - 1;
    vec3 delta = 1.0 / max(abs(ray), vec3(1e-7));
    vec3 edge = mix(fract(origin), 1.0 - fract(origin), greaterThan(stepDir, ivec3(0))) * delta;
    for (;;) {
        float t = minOf(edge);
        if (t >= limit) return -1.0;
        int axis = edge.x == t ? 0 : edge.y == t ? 1 : 2;
        cell[axis] += stepDir[axis];
        edge[axis] += delta[axis];
        if (!isInVoxelVolume(cell) || (toLamp && cell == endCell)) return -1.0;
        int id = fetchVoxelBlockId(cell);
        if (isVoxelOpaque(id) || id == BLOCK_LEAVES || isShapeOccluderWithoutTrace(id)) {
            if (isPlainSolidBlock(id) || (id >= 10 && id < 100)) normal[axis] = -float(stepDir[axis]);
            return t;
        }
        float leave = min(minOf(edge), limit);
        if (leave <= t) continue;
#ifdef RAY_GLASS_COAT_ACTIVE
        float coat = glassCoatTransmittance(id);
        if (coat != 1.0 && (!isGlassPaneBlock(id) || glassPaneRayEntry(cell, origin, vec3(stepDir) * delta, t, leave, toLamp ? limit : 0.0))) {
            through *= coat;
            if (maxOf(through) < TRACE_MIN_TRANSMITTANCE) return t;
        }
#endif
        if ((flags & TRACE_TINT) != 0u && isTintBlock(id)) {
            if (id == BLOCK_TINTED_GLASS) return t;
            if (isGlassOrIceCube(id)) {
                vec4 tint = getTint(getTintIndex(id));
            #if TRANSLUCENT_BLOCK_MATERIAL > 0
                through *= tint.a < 0.0 ? pow(tint.rgb, vec3(leave - t)) : tint.rgb;
            #else
                through *= voxelTintTransmittance(id, tint.rgb * (1.0 - tint.a));
            #endif
                if (maxOf(through) < TRACE_MIN_TRANSMITTANCE) return t;
            }
        }
        if ((flags & (TRACE_ENTITIES | TRACE_PLAYER)) != 0u && t < entityEnd) {
            uint mask = entityOccupancyForFlags(texelFetch(voxelEntitySampler, cell, 0).r, flags);
            // 近景の弱い反射では区間の中央の占有だけで遮り、サブセル用の DDA を展開しない
            vec3 p = (origin - vec3(cell)) + ray * (0.5 * (t + min(leave, entityEnd)));
            uvec3 octant = uvec3(greaterThanEqual(p, vec3(0.5)));
            uint bit = octant.x | (octant.y << 1u) | (octant.z << 2u);
            if ((mask & (1u << bit)) != 0u) return t;
        }
    }
}
#endif

#endif
