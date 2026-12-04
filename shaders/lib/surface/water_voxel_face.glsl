#ifndef SURFACE_WATER_VOXEL_FACE_GLSL
#define SURFACE_WATER_VOXEL_FACE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/buffers/surface_scratch.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/ids/reflector_ids.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/glass_pane.glsl"

/*
 * 近くの単位面のアトラスの UV (影パスの地形の頂点が記録し、compute とフラグメントが customTexture のアトラスで読む)
 * 水の屈折の方式 D の水底と、ボクセルで辿った反射の当たり (REFLECTION_VOXEL_TEXTURE) が使う
 */
#if RAY_VOXEL_FACE_TABLE && (defined WATER_VOXEL_FACE_WRITE || defined WATER_VOXEL_FACE_READ || defined REFLECTION_VOXEL_FACE_READ)
#if RAY_REFLECTION_VOXEL_TEXTURE > 0
// 反射の当たりはカメラの周りのどの向きにもあるので、水平に ±R、縦に ±R/2 のセルの 6 面 (天井の下の面も映る)
const ivec3 WATER_FACE_SIZE = ivec3(2, 1, 2) * RAY_REFLECTION_VOXEL_TEXTURE;
const ivec3 WATER_FACE_ORIGIN = -WATER_FACE_SIZE / 2;
const int WATER_FACE_SLOTS = 6;
#elif defined RAY_GLASS_REFRACTION_TRACE
// ガラスは水底だけでなく、目の高さから上にある壁や天井にも当たる
const ivec3 WATER_FACE_SIZE = GLASS_FACE_TABLE_SIZE;
const ivec3 WATER_FACE_ORIGIN = -WATER_FACE_SIZE / 2;
const int WATER_FACE_SLOTS = 6;
#else
// 近景の水底と段差だけ
const ivec3 WATER_FACE_SIZE = ivec3(32, 8, 32);
const ivec3 WATER_FACE_ORIGIN = ivec3(-16, -8, -16);
const int WATER_FACE_SLOTS = 5;
#endif
// 語の最上位 bit は頂点色の無い四角形の印。1 つの面に地と色を掛ける重ね (草ブロックの側面) があると、atomicMax で地の UV と色を選ぶ
const uint WATER_FACE_PLAIN = 0x80000000u;
// UV は u 16 bit、v 15 bit (最上位は印)
const vec2 WATER_FACE_UV_LEVELS = vec2(65535.0, 32767.0);
const float WATER_FACE_SKY_LEVELS = 127.0;
#if RAY_WATER_SHAPE_FACES
// 形のある面は 3 頂点の位置 (面内の半ブロック格子) と UV を同じ語に入れる
const uint WATER_SHAPE_UV_MASK = 8191u;
const uint WATER_SHAPE_VERTEX_T_MASK = 15u;
const uint WATER_SHAPE_BOUNDARY = 1u << 30u;
const int WATER_CORAL_WALL_FAN_COUNT = 4;
const uint WATER_PICKLE_UV_MASK = 32767u;

bool hasWaterPlantFace(int id) {
    return uint(id - BLOCK_PLANT_SHORT) <= uint(BLOCK_PLANT_TALL_UPPER - BLOCK_PLANT_SHORT)
        || isSeagrassOrKelp(id) || uint(id - BLOCK_CORAL) < uint(2 + WATER_CORAL_WALL_FAN_COUNT)
        || id == BLOCK_LIGHT_BASE + LIGHT_SEA_PICKLE;
}

bool hasWaterPanelFace(int id) {
    int shape = reflectorPanelBaseId(id);
    return uint(shape - BLOCK_PANEL_OPEN_FIRST) < 4u
        || uint(shape - BLOCK_PANEL_CLOSED_FIRST) <= uint(BLOCK_PANEL_CLOSED_LAST - BLOCK_PANEL_CLOSED_FIRST);
}

bool hasWaterShapeFace(int id) {
    return id == BLOCK_SLAB_BOTTOM || id == BLOCK_SLAB_TOP
        || uint(id - BLOCK_STAIRS_FIRST) <= uint(BLOCK_STAIRS_LAST - BLOCK_STAIRS_FIRST)
        || uint(id - BLOCK_STAIRS_INNER_FIRST) <= uint(BLOCK_STAIRS_INNER_LAST - BLOCK_STAIRS_INNER_FIRST)
        || id == BLOCK_SNOW_LAYER || uint(id - BLOCK_SNOW_LAYER_2) <= uint(BLOCK_SNOW_LAYER_8 - BLOCK_SNOW_LAYER_2)
        || hasWaterPanelFace(id);
}

vec3 waterShapeMiddle(int id) {
    if (hasWaterPanelFace(id) || id == BLOCK_SNOW_LAYER || uint(id - BLOCK_SNOW_LAYER_2) <= uint(BLOCK_SNOW_LAYER_8 - BLOCK_SNOW_LAYER_2)) {
        // 雪と板は箱が一つなので軸ごとに内側の座標は一つだけ。ハーフ・階段と同じ 3 値で持てる
        vec3 lo, hi;
        unpackShapeBox(getShape(getShapeIndex(id)).x, lo, hi);
        return mix(mix(hi, vec3(0.5), equal(hi, vec3(1.0))), lo, greaterThan(lo, vec3(0.0)));
    }
    return vec3(0.5);
}
#endif

int waterVoxelFaceCellBase(ivec3 cell) {
    ivec3 c = cell - VOXEL_HALF - WATER_FACE_ORIGIN;
#if RAY_REFLECTION_VOXEL_TEXTURE > 0
    // 水中では水面の裏が下を映す。上の空きの一部を水底へ回し、表のサイズを増やさない
    c.y += isEyeInWater == 1 ? RAY_REFLECTION_VOXEL_TEXTURE / 4 : 0;
#endif
    if (any(greaterThanEqual(uvec3(c), uvec3(WATER_FACE_SIZE)))) return -1;
    return (c.x + WATER_FACE_SIZE.x * (c.z + WATER_FACE_SIZE.z * c.y)) * WATER_FACE_SLOTS;
}

int waterVoxelFaceOffset(int axis, bool positive) {
    return axis == 1 ? (positive ? 0 : 5) : 1 + (axis == 2 ? 2 : 0) + int(positive);
}

#if defined RAY_GLASS_REFRACTION_TRACE && defined GLASS_TRACE_RESOLVE
// 窓に面の記録がない場合と、面を記録できない範囲を分ける
int glassVoxelBoundary(ivec3 cell, vec3 normal) {
    int base = waterVoxelFaceCellBase(cell);
    int axis = abs(normal.x) > 0.5 ? 0 : abs(normal.y) > 0.5 ? 1 : 2;
    if (base < 0 || (WATER_FACE_SLOTS == 5 && axis == 1 && normal.y < 0.0)) return -1;
    return int(waterVoxelFace.faces[base + waterVoxelFaceOffset(axis, normal[axis] > 0.0)].x != 0u);
}
#endif

ivec2 waterVoxelFaceAxes(int axis) {
    return axis == 0 ? ivec2(2, 1) : axis == 1 ? ivec2(0, 2) : ivec2(0, 1);
}

#ifdef WATER_VOXEL_FACE_VERTEX
const float WATER_FACE_CORNER_EPS = 0.01;
// 頂点色がこれ以上なら色を掛けない四角形
const float WATER_FACE_PLAIN_TINT = 0.999;

void storeWaterVoxelFace(int i, vec3 midOffset, vec3 normal, vec2 uv, vec3 tint, float sky) {
    // セルの境にある軸平行な単位面だけ。段・葉・板などに別の面の UV を当てはめない
    if (any(greaterThan(abs(abs(midOffset) - 0.5), vec3(WATER_FACE_CORNER_EPS)))) return;
    int axis = abs(normal.x) > 0.99 ? 0 : abs(normal.y) > 0.99 ? 1 : 2;
    if (abs(normal[axis]) <= 0.99 || (WATER_FACE_SLOTS == 5 && axis == 1 && normal.y < 0.0) || normal[axis] * midOffset[axis] >= 0.0) return;
    ivec2 axes = waterVoxelFaceAxes(axis);
    int corner = int(midOffset[axes.x] < 0.0) + 2 * int(midOffset[axes.y] < 0.0);
    if (corner == 3) return;
    i += waterVoxelFaceOffset(axis, normal[axis] > 0.0);
    uint plain = all(greaterThanEqual(tint, vec3(WATER_FACE_PLAIN_TINT))) ? WATER_FACE_PLAIN : 0u;
    uvec2 q = uvec2(round(saturate(uv) * WATER_FACE_UV_LEVELS));
    atomicMax(waterVoxelFace.faces[i][corner], max(q.x | (q.y << 16u) | plain, 1u));
    if (corner == 0) {
        uint w = (packUnorm4x8(vec4(tint, 0.0)) & 0x00FFFFFFu) | (uint(round(saturate(sky) * WATER_FACE_SKY_LEVELS)) << 24u) | plain;
        atomicMax(waterVoxelFace.faces[i].w, w);
    }
}

#if RAY_WATER_SHAPE_FACES
bool storeWaterShapeFace(int i, int blockId, vec3 midOffset, vec3 normal, vec2 uv, vec2 midUv, vec3 tint, float sky) {
    int axis = abs(normal.x) > 0.99 ? 0 : abs(normal.y) > 0.99 ? 1 : 2;
    bool positive = normal[axis] > 0.0;
    if (abs(normal[axis]) <= 0.99 || (WATER_FACE_SLOTS == 5 && axis == 1 && !positive)) return true;
    // 完全に塞ぐ面は今までの形式を使い、反射の面の読み方を変えない
    uint covered = getShapeCoveredFaces(blockId) >> uint(2 * axis);
    if (hasWaterPanelFace(blockId) && (covered & 3u) != 0u) {
        // 板の広い両面は面内を一杯に覆う。内側でも単位面の形式にするとレイ中のアルファ判定で UV の基底を解かずに済む
        midOffset[axis] = positive ? -0.5 : 0.5;
        storeWaterVoxelFace(i, midOffset, normal, uv, tint, sky);
        return true;
    }
    if ((covered & (1u << uint(!positive))) != 0u) return false;
    vec3 pos = 0.5 - midOffset;
    vec3 middle = waterShapeMiddle(blockId);
    bvec3 onLo = lessThanEqual(abs(pos), vec3(WATER_FACE_CORNER_EPS));
    bvec3 onHi = lessThanEqual(abs(pos - 1.0), vec3(WATER_FACE_CORNER_EPS));
    if (any(greaterThan(abs(pos - mix(mix(middle, vec3(0.0), onLo), vec3(1.0), onHi)), vec3(WATER_FACE_CORNER_EPS)))) return true;
    ivec3 grid = mix(mix(ivec3(1), ivec3(0), onLo), ivec3(2), onHi);
    bvec2 highUv = greaterThan(uv, midUv);
    int corner = int(highUv.x) + 2 * int(highUv.y);
    if (corner == 3) return true;
    ivec2 axes = waterVoxelFaceAxes(axis);
    uint gridKey = uint(1 + grid[axes.x] + 3 * grid[axes.y]);
    uvec2 q = uvec2(round(saturate(uv) * float(WATER_SHAPE_UV_MASK)));
    // 同じ向きに複数の小面があれば境界を優先し、同一平面では UV の端を集める
    uvec2 rankUv = mix(uvec2(WATER_SHAPE_UV_MASK) - q, q, highUv);
    uint priority = (grid[axis] == (positive ? 2 : 0)) ? WATER_SHAPE_BOUNDARY : 0u;
    i += waterVoxelFaceOffset(axis, positive);
    atomicMax(waterVoxelFace.faces[i][corner], priority | (rankUv.x << 17u) | (rankUv.y << 4u) | gridKey);
    if (corner == 0) {
        // xyz の最上位 bit は 0。w の印をそろえず、単位面の読者がこの面を読まないようにする
        uint w = packUnorm4x8(vec4(tint, 0.0)) | (uint(round(saturate(sky) * WATER_FACE_SKY_LEVELS)) << 24u) | WATER_FACE_PLAIN;
        atomicMax(waterVoxelFace.faces[i].w, w);
    }
    return true;
}

void storeWaterPlantFace(int i, int blockId, vec3 normal, vec2 uv, vec2 midUv, vec3 tint, float sky, float emission) {
    bool pickle = blockId == BLOCK_LIGHT_BASE + LIGHT_SEA_PICKLE;
    vec2 halfUv = abs(uv - midUv);
    vec2 lo = midUv - halfUv;
    vec2 hi = midUv + halfUv;
    uint countMinusOne = 0u;
    if (pickle) {
        if (maxOf(abs(normal.xz)) < 0.99) return;
        // 胴の 4 面で U が最小なのはモデルの南面 (0,5)。座標によるランダムな回転もこの面から復元する
        vec2 atlas = vec2(atlasSize);
        float side = round(8.0 * halfUv.x * atlas.x);
        vec2 extent = side / atlas;
        lo = round(lo * atlas) / atlas - vec2(0.0, extent.y * (5.0 / 16.0));
        uvec2 q = WATER_PICKLE_UV_MASK - uvec2(round(saturate(lo) * float(WATER_PICKLE_UV_MASK)));
        uint rotation = normal.x > 0.99 ? 3u : normal.x < -0.99 ? 1u : normal.z > 0.99 ? 0u : 2u;
        atomicMax(waterVoxelFace.faces[i].y, max((q.x << 17u) | (q.y << 2u) | rotation, 1u));
        uvec2 size = uvec2(round(extent * WATER_FACE_UV_LEVELS));
        atomicMax(waterVoxelFace.faces[i].z, size.x | (size.y << 16u));
        // 本数は光源レベル 6/9/12/15 から得る
        countMinusOne = uint(clamp(round(emission / 3.0) - 2.0, 0.0, 3.0));
    } else {
        uvec2 q0 = uvec2(round(saturate(lo) * WATER_FACE_UV_LEVELS));
        uvec2 q1 = uvec2(round(saturate(hi) * WATER_FACE_UV_LEVELS));
        atomicMax(waterVoxelFace.faces[i].y, max(q0.x | (q0.y << 16u), 1u));
        atomicMax(waterVoxelFace.faces[i].z, q1.x | (q1.y << 16u));
    }
    // x は 0 のままなので、既存の単位面としては解釈されない
    uint colorSky = packUnorm4x8(vec4(tint, 0.0)) | (uint(round(saturate(sky) * 63.0)) << 24u);
    atomicMax(waterVoxelFace.faces[i].w, colorSky | (countMinusOne << 30u));
}

void storeWaterPaneFace(int base, vec3 midOffset, vec3 normal, vec2 uv, vec2 midUv, vec3 tint, float sky) {
    int axis = abs(normal.x) > 0.99 ? 0 : 2;
    // 細い縁は別の絵。広い縦面からだけ本体スプライトの位置を復元する
    if (abs(normal[axis]) <= 0.99 || abs(abs(midOffset[axis]) - GLASS_PANE_HALF_THICKNESS) > WATER_FACE_CORNER_EPS) return;
    vec2 atlas = vec2(atlasSize);
    float side = round(2.0 * abs(uv.y - midUv.y) * atlas.y);
    if (side < 1.0) return;
    vec2 lo = vec2(floor(midUv.x * atlas.x / side) * side, round(midUv.y * atlas.y - 0.5 * side)) / atlas;
    uvec2 q = uvec2(round(saturate(lo) * WATER_FACE_UV_LEVELS));
    // 板には単位面がないので、先頭に 1 枠だけ使える。x を 0 に保ち単位面とは区別する
    atomicMax(waterVoxelFace.faces[base].y, q.x | (q.y << 16u));
    atomicMax(waterVoxelFace.faces[base].z, uint(side));
    uint colorSky = packUnorm4x8(vec4(tint, 0.0)) | (uint(round(saturate(sky) * WATER_FACE_SKY_LEVELS)) << 24u);
    atomicMax(waterVoxelFace.faces[base].w, colorSky);
}
#endif
#endif

#if defined WATER_VOXEL_FACE_READ || defined REFLECTION_VOXEL_FACE_READ
uniform sampler2D waterTerrainAtlas;

vec2 unpackWaterFaceUv(uint w) {
    return vec2(uvec2(w, w >> 16u) & uvec2(0xFFFFu, 0x7FFFu)) / WATER_FACE_UV_LEVELS;
}

float waterFaceSky(uint w) {
    return float((w >> 24u) & 0x7Fu) / WATER_FACE_SKY_LEVELS;
}

#ifdef WATER_VOXEL_FACE_READ
#if RAY_WATER_SHAPE_FACES
vec2 unpackWaterShapePosition(uint data, vec2 middle) {
    int index = int(data & WATER_SHAPE_VERTEX_T_MASK) - 1;
    ivec2 grid = ivec2(index % 3, index / 3);
    return mix(0.5 * vec2(grid), middle, equal(grid, ivec2(1)));
}

vec2 unpackWaterShapeUv(uint data, bvec2 highUv) {
    uvec2 q = uvec2(data >> 17u, data >> 4u) & WATER_SHAPE_UV_MASK;
    return vec2(mix(uvec2(WATER_SHAPE_UV_MASK) - q, q, highUv)) / float(WATER_SHAPE_UV_MASK);
}

bool waterShapeFaceUv(uvec3 data, vec2 middle, out vec2 uv0, out vec2 du, out vec2 dv) {
    if (any(equal(data & WATER_SHAPE_VERTEX_T_MASK, uvec3(0u)))) return false;
    vec2 p0 = unpackWaterShapePosition(data.x, middle);
    mat2 positions = mat2(unpackWaterShapePosition(data.y, middle) - p0, unpackWaterShapePosition(data.z, middle) - p0);
    float det = determinant(positions);
    if (det == 0.0) return false;
    vec2 s0 = unpackWaterShapeUv(data.x, bvec2(false));
    mat2 deltaUv = mat2(unpackWaterShapeUv(data.y, bvec2(true, false)) - s0,
                       unpackWaterShapeUv(data.z, bvec2(false, true)) - s0);
    mat2 uvBasis = deltaUv * mat2(positions[1].y, -positions[0].y, -positions[1].x, positions[0].x) * (1.0 / det);
    // 同じ向きの面の部分ごとに別の頂点を拾っても、セル全体の UV へ外挿できる
    uv0 = s0 - uvBasis * p0;
    du = uvBasis[0];
    dv = uvBasis[1];
    return true;
}
#endif

bool readWaterVoxelFace(ivec3 cell, vec3 hitVoxel, vec3 N, float footprint, int block, out vec3 albedo, out float sky) {
    int i = waterVoxelFaceCellBase(cell);
    if (i < 0) return false;
    int axis = abs(N.x) > 0.5 ? 0 : abs(N.y) > 0.5 ? 1 : 2;
    if (WATER_FACE_SLOTS == 5 && axis == 1 && N.y < 0.0) return false;
    i += waterVoxelFaceOffset(axis, N[axis] > 0.0);
    uvec4 data = waterVoxelFace.faces[i];
    if (any(equal(data.xyz, uvec3(0u)))) return false;
    ivec2 axes = waterVoxelFaceAxes(axis);
    vec2 uv0, du, dv;
#if RAY_WATER_SHAPE_FACES
    bool shaped = (data.w & WATER_FACE_PLAIN) != 0u && all(equal(data.xyz & WATER_FACE_PLAIN, uvec3(0u))) && hasWaterShapeFace(block);
    if (shaped) {
        vec3 middle = waterShapeMiddle(block);
        if (!waterShapeFaceUv(data.xyz, vec2(middle[axes.x], middle[axes.y]), uv0, du, dv)) return false;
    } else
#endif
    {
        // 地と重ねの隅が混ざった面 (印の違う隅がある) は読まない
        if (any(notEqual(data.xyz & WATER_FACE_PLAIN, uvec3(data.w & WATER_FACE_PLAIN)))) return false;
        uv0 = unpackWaterFaceUv(data.x);
        du = unpackWaterFaceUv(data.y) - uv0;
        dv = unpackWaterFaceUv(data.z) - uv0;
    }
    vec2 atlas = vec2(textureSize(waterTerrainAtlas, 0));
    // 同じ軸の UV が動くなら、別々の四角形の頂点を拾っている
    vec2 uTexels = abs(du) * atlas;
    vec2 vTexels = abs(dv) * atlas;
    if (min(maxOf(uTexels), maxOf(vTexels)) < 1.0 || maxOf(min(uTexels, vTexels)) > 0.5) return false;
    vec3 p = hitVoxel - vec3(cell);
    vec2 f = saturate(vec2(p[axes.x], p[axes.y]));
    float lod = log2(max(footprint * max(maxOf(uTexels), maxOf(vTexels)), 1.0));
    vec4 tint = unpackUnorm4x8(data.w);
    vec2 uv = uv0 + du * f.x + dv * f.y;
#if RAY_WATER_SHAPE_FACES
    if (shaped) {
        vec2 center = uv0 + 0.5 * (du + dv);
        vec2 halfUv = max(0.5 * (abs(du) + abs(dv) - 1.0 / atlas), 0.0);
        uv = clamp(uv, center - halfUv, center + halfUv);
    }
#endif
    vec3 rgb = textureLod(waterTerrainAtlas, uv, lod).rgb;
    albedo = applyColorBlockAlbedo(block, srgbToLinear(rgb * tint.rgb), isPatternAlbedoBlock(block) ? colorBlockMeanMax(block) : 0.0);
    sky = waterFaceSky(data.w);
    return true;
}

#if RAY_WATER_SHAPE_FACES
bool waterPanelFaceOpaque(ivec3 cell, int id, vec3 voxel, vec3 normal) {
    if (!hasWaterPanelFace(id)) return true;
    int axis = abs(normal.x) > 0.5 ? 0 : abs(normal.y) > 0.5 ? 1 : 2;
    int base = waterVoxelFaceCellBase(cell);
    if (base < 0 || (WATER_FACE_SLOTS == 5 && axis == 1 && normal.y < 0.0)) return true;
    uvec4 data = waterVoxelFace.faces[base + waterVoxelFaceOffset(axis, normal[axis] > 0.0)];
    // 広い両面の穴だけを通す。厚みのある縁の狭い面は部分形状の形式なのでここには入らない
    if (any(equal(data.xyz, uvec3(0u))) || any(notEqual(data.xyz & WATER_FACE_PLAIN, uvec3(data.w & WATER_FACE_PLAIN)))) return true;
    vec2 uv0 = unpackWaterFaceUv(data.x);
    ivec2 axes = waterVoxelFaceAxes(axis);
    vec3 local = voxel - vec3(cell);
    vec2 uv = uv0 + (unpackWaterFaceUv(data.y) - uv0) * saturate(local[axes.x])
                  + (unpackWaterFaceUv(data.z) - uv0) * saturate(local[axes.y]);
    return textureLod(waterTerrainAtlas, uv, 0.0).a >= 0.1;
}
#endif

#ifdef WATER_REFRACTION_RESOLVE
bool readWaterPaneFace(ivec3 cell, vec3 voxel, vec3 normal, out vec4 rgba, out float sky) {
    vec3 p = voxel - vec3(cell) - 0.5;
    if (normal.y != 0.0 || abs(abs(dot(p, normal)) - GLASS_PANE_HALF_THICKNESS) > 1.0 / 1024.0) return false;
    int base = waterVoxelFaceCellBase(cell);
    if (base < 0) return false;
    uvec4 data = waterVoxelFace.faces[base];
    if (data.z == 0u) return false;
    // 腕はスプライトの左右を中央の柱の両側に割り振る
    float u = normal.x != 0.0 ? p.z : p.x;
    u += u < 0.0 ? GLASS_PANE_CENTER.y : -GLASS_PANE_CENTER.x;
    vec2 atlas = vec2(textureSize(waterTerrainAtlas, 0));
    vec2 lo = round(unpackWaterFaceUv(data.y) * atlas);
    vec2 uv = (lo + clamp(vec2(u, 0.5 - p.y) * float(data.z), 0.5, float(data.z) - 0.5)) / atlas;
    rgba = textureLod(waterTerrainAtlas, uv, 0.0);
    rgba.rgb = srgbToLinear(rgba.rgb * unpackUnorm4x8(data.w).rgb);
    sky = waterFaceSky(data.w);
    return true;
}

bool readWaterGlassFace(ivec3 cell, vec3 voxel, vec3 normal, int id, out vec4 rgba, out float sky) {
    if (isGlassPaneBlock(id)) return readWaterPaneFace(cell, voxel, normal, rgba, sky);
    int base = waterVoxelFaceCellBase(cell);
    int axis = abs(normal.x) > 0.5 ? 0 : abs(normal.y) > 0.5 ? 1 : 2;
    if (base < 0 || (WATER_FACE_SLOTS == 5 && axis == 1 && normal.y < 0.0)) return false;
    uvec4 data = waterVoxelFace.faces[base + waterVoxelFaceOffset(axis, normal[axis] > 0.0)];
    if (any(equal(data.xyz, uvec3(0u)))) return false;
    vec2 uv0 = unpackWaterFaceUv(data.x);
    vec2 du = unpackWaterFaceUv(data.y) - uv0;
    vec2 dv = unpackWaterFaceUv(data.z) - uv0;
    ivec2 axes = waterVoxelFaceAxes(axis);
    vec3 p = voxel - vec3(cell);
    vec2 atlas = vec2(textureSize(waterTerrainAtlas, 0));
    vec2 inset = 0.5 / max(vec2(maxOf(abs(du) * atlas), maxOf(abs(dv) * atlas)), vec2(1.0));
    vec2 f = clamp(vec2(p[axes.x], p[axes.y]), inset, 1.0 - inset);
    rgba = textureLod(waterTerrainAtlas, uv0 + du * f.x + dv * f.y, 0.0);
    rgba.rgb = srgbToLinear(rgba.rgb * unpackUnorm4x8(data.w).rgb);
    sky = waterFaceSky(data.w);
    return true;
}
#endif
#endif

#ifdef REFLECTION_VOXEL_FACE_READ
// 模様の比の分母の下限 (真っ黒なスプライトで割らない)
const float VOXEL_FACE_MEAN_FLOOR = 0.02;

/*
 * 反射の当たりの面の模様。rgb = スプライト全体のミップに対する線形の比 (sRGB の 2 乗で近似。頂点色は比で消える)、a = アルファ
 * ボクセルの面の平均の色 (反射率の設定込み) に掛けて使う。反射の compute は NVIDIA の最適化の打ち切りの際にあるので、
 * 水の屈折 (readWaterVoxelFace) と違い、反射率の表・頂点色・UV の小さすぎる面の検査を展開しない
 * 窓の外、単位面でない、四角形が混ざった面は false。footprint: 当たりの点での画素の大きさ (ブロック)
 */
bool readVoxelFacePattern(ivec3 cell, vec3 hitVoxel, vec3 N, float footprint, out vec4 pattern, out float sky) {
    int i = waterVoxelFaceCellBase(cell);
    if (i < 0) return false;
    int axis = abs(N.x) > 0.5 ? 0 : abs(N.y) > 0.5 ? 1 : 2;
    if (WATER_FACE_SLOTS == 5 && axis == 1 && N.y < 0.0) return false;
    uvec4 data = waterVoxelFace.faces[i + waterVoxelFaceOffset(axis, N[axis] > 0.0)];
    if (any(equal(data.xyz, uvec3(0u))) || any(notEqual(data.xyz & WATER_FACE_PLAIN, uvec3(data.w & WATER_FACE_PLAIN)))) return false;
    vec2 uv0 = unpackWaterFaceUv(data.x);
    vec2 atlas = vec2(textureSize(waterTerrainAtlas, 0));
    vec2 du = (unpackWaterFaceUv(data.y) - uv0) * atlas;
    vec2 dv = (unpackWaterFaceUv(data.z) - uv0) * atlas;
    // 同じ軸の UV が動くなら、別々の四角形の頂点を拾っている
    if (maxOf(min(abs(du), abs(dv))) > 0.5) return false;
    vec3 p = hitVoxel - vec3(cell);
    vec2 f = saturate(axis == 0 ? p.zy : axis == 1 ? p.xz : p.xy);
    float side = maxOf(abs(du) + abs(dv));
    vec4 t = textureLod(waterTerrainAtlas, uv0 + (du * f.x + dv * f.y) / atlas, log2(max(footprint * side, 1.0)));
    vec3 mean = textureLod(waterTerrainAtlas, uv0 + 0.5 * (du + dv) / atlas, log2(side)).rgb;
    pattern = vec4(sqr(t.rgb / max(mean, VOXEL_FACE_MEAN_FLOOR)), t.a);
    sky = waterFaceSky(data.w);
    return true;
}
#endif
#endif
#endif

#endif
