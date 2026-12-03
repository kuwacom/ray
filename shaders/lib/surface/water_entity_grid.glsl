#ifndef SURFACE_WATER_ENTITY_GRID_GLSL
#define SURFACE_WATER_ENTITY_GRID_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/entity_tris.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/entity_tri.glsl"

#ifdef RAY_WATER_ENTITY_REFRACTION
// 水面の近くで細かく分けつつ、上下にも保存済みの三角形の範囲を覆う
const vec3 WATER_ENTITY_GRID_SCALE = vec3(2.0, 4.0, 2.0);
const ivec3 WATER_ENTITY_GRID_SIZE = ivec3(WATER_ENTITY_GRID_WIDTH, 32, WATER_ENTITY_GRID_WIDTH);
const vec3 WATER_ENTITY_GRID_CENTER = vec3(WATER_ENTITY_GRID_SIZE / 2);

uint waterEntityColumnMask(int bottom, int top) {
    return (0xffffffffu << uint(bottom)) & (0xffffffffu >> uint(31 - top));
}

int waterEntityColumnIndex(ivec2 column) {
    return column.y * WATER_ENTITY_GRID_WIDTH + column.x;
}

#ifdef SSBO_ENTITY_TRIS_REFRACT_WRITE
void markWaterEntityColumns(uint lane, uint lanes) {
    vec3 voxelCenter = playerToVoxel(vec3(0.0));
    for (int region = 1; region < 3; region++) {
        uint count = min(entityTris.counts[region], entityTriRegionCap(region));
        uint first = entityTriRegionStart(region) / uint(ENTITY_TRI_CLUSTER);
        uint clusters = (count + uint(ENTITY_TRI_CLUSTER - 1)) / uint(ENTITY_TRI_CLUSTER);
        for (uint c = first + lane; c < first + clusters; c += lanes) {
            uint base = c * 6u;
            vec3 lo = vec3(entityTriFloatFromOrdered(entityTris.clusterBounds[base]),
                entityTriFloatFromOrdered(entityTris.clusterBounds[base + 1u]), entityTriFloatFromOrdered(entityTris.clusterBounds[base + 2u]));
            vec3 hi = vec3(entityTriFloatFromOrdered(entityTris.clusterBounds[base + 3u]),
                entityTriFloatFromOrdered(entityTris.clusterBounds[base + 4u]), entityTriFloatFromOrdered(entityTris.clusterBounds[base + 5u]));
            ivec3 a = max(ivec3(floor((lo - voxelCenter - ENTITY_TRI_AABB_PAD) / WATER_ENTITY_GRID_SCALE + WATER_ENTITY_GRID_CENTER)), ivec3(0));
            ivec3 b = min(ivec3(floor((hi - voxelCenter + ENTITY_TRI_AABB_PAD) / WATER_ENTITY_GRID_SCALE + WATER_ENTITY_GRID_CENTER)), WATER_ENTITY_GRID_SIZE - 1);
            if (a.y > b.y) continue;
            uint mask = waterEntityColumnMask(a.y, b.y);
            for (int z = a.z; z <= b.z; z++) {
                for (int x = a.x; x <= b.x; x++) {
                    int column = waterEntityColumnIndex(ivec2(x, z));
                    atomicOr(entityTris.refractColumns[column][region - 1], mask);
                }
            }
        }
    }
}
#endif

// 領域の箱を通っても、群れと群れの隙間を通る画素に三角形の探索は要らない
bool waterEntityGridRay(int region, vec3 surfPlayer, vec3 originVoxel, vec3 dir, vec3 invDir, inout vec2 interval) {
    int box = (region - 1) * 2;
    vec4 lo = entityTris.refractBounds[box];
    if (lo.w == 0.0) return false;
    vec3 a = (lo.xyz - ENTITY_TRI_AABB_PAD - originVoxel) * invDir;
    vec3 b = (entityTris.refractBounds[box + 1].xyz + ENTITY_TRI_AABB_PAD - originVoxel) * invDir;
    interval.x = max(maxOf(min(a, b)), interval.x);
    interval.y = min(minOf(max(a, b)), interval.y);
    if (interval.x > interval.y) return false;

    vec3 start = (surfPlayer + dir * interval.x) / WATER_ENTITY_GRID_SCALE + WATER_ENTITY_GRID_CENTER;
    vec3 end = (surfPlayer + dir * interval.y) / WATER_ENTITY_GRID_SCALE + WATER_ENTITY_GRID_CENTER;
    ivec3 first = ivec3(floor(start));
    ivec3 last = ivec3(floor(end));
    // 格子の外まで届く大きなモデルも、領域の箱からは落とさない
    if (any(lessThan(min(first, last), ivec3(0))) || any(greaterThanEqual(max(first, last), WATER_ENTITY_GRID_SIZE))) return true;

    ivec2 cell = first.xz;
    ivec2 stepDir = ivec2(greaterThanEqual(dir.xz, vec2(0.0))) * 2 - 1;
    vec2 delta = abs(invDir.xz) * WATER_ENTITY_GRID_SCALE.xz;
    vec2 frac = fract(start.xz);
    vec2 edge = mix(frac, 1.0 - frac, greaterThan(stepDir, ivec2(0))) * delta;
    float travel = interval.y - interval.x;
    float enter = 0.0;
    for (;;) {
        vec2 nextEdge = mix(min(edge, vec2(travel)), vec2(travel), equal(cell, last.xz));
        float leave = min(nextEdge.x, nextEdge.y);
        uint mask = entityTris.refractColumns[waterEntityColumnIndex(cell)][region - 1];
        if (mask != 0u) {
            ivec2 y = ivec2(floor(start.y + vec2(enter, leave) * (dir.y / WATER_ENTITY_GRID_SCALE.y)));
            y = clamp(y, min(first.y, last.y), max(first.y, last.y));
            if ((mask & waterEntityColumnMask(min(y.x, y.y), max(y.x, y.y))) != 0u) {
                interval.x += enter;
                return true;
            }
        }
        if (leave >= travel) return false;
        enter = leave;
        if (nextEdge.x <= nextEdge.y) {
            cell.x += stepDir.x;
            edge.x += delta.x;
        } else {
            cell.y += stepDir.y;
            edge.y += delta.y;
        }
    }
}
#endif

#endif
