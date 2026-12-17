/*
 * ボクセル空間のレイトレース (light モジュール)
 * Amanatides & Woo 1987 の DDA を自前実装する。ブロック形状 (LIGHT_SHAPE_TRACE)、
 * 半透明の色 (LIGHT_TRANSLUCENT_TINT)、エンティティのサブセル占有 (三角形方式では三角形, lib/light/entity_tri.glsl) を判定に使う
 * 画面空間の接触影 (lightContactShadow) もここに置く (ボクセルに入らない細部の補完)
 */
#ifndef LIGHT_TRACE_GLSL
#define LIGHT_TRACE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/block_data.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/entity_tri.glsl"
//@include "/lib/light/emissive_reflection_shape.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/glass_coat.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_lod.glsl"
//@include "/lib/light/voxel_far.glsl"

// トレースのフラグ
const uint TRACE_ENTITIES = 1u; // エンティティ占有で遮る (LIGHT_ENTITY_OCCLUSION)
const uint TRACE_PLAYER = 2u;   // 自分 (current_player) で遮る。一人称の手持ち光源では外す
const uint TRACE_TINT = 4u;     // 半透明ブロックで色付け
const uint TRACE_SHAPES = 8u;   // 部分形状の AABB で判定
#ifdef TRACE_REFLECTOR_GLASS_EDGE
const uint TRACE_GLASS_EDGE = 16u; // 反射の中心線が接するガラスの共有辺を抜けないようにする
#endif
#ifdef TRACE_REFLECTOR_SOURCE_PLANE
const uint TRACE_SKIP_START_SHAPE = 32u; // 箱 1 個の鏡から外向きに出るレイは、始点の箱には当たらない
#endif

// 最大ステップ数。到達半径 15 の光源を対角に辿ると 45 セル前後、雷 (半径 30) で 90 セル前後
// 足りないと遠い光源の影が途中で打ち切られて光が漏れる (打ち切り = 見通せる扱い)
const int TRACE_MAX_STEPS = LIGHT_TRACE_STEPS;
// 透過率がこれを下回ったら完全な影として打ち切る
const float TRACE_MIN_TRANSMITTANCE = 0.01;
// 葉 1 セルの透過率 (完全に遮るとまばらな木の下が真っ暗になる)
const float TRACE_LEAVES_TRANSMITTANCE = 0.5;
// 着色点を幾何法線方向へ押し出す量 (ブロック)。開始セルを面の手前の空気セルに確定させる
const float TRACE_NORMAL_OFFSET = 0.05;
// エンティティ占有を無視する区間の既定値 (ブロック)。着色点自身・光源自身の体で遮らないため
const float TRACE_ENTITY_SKIP_START = 0.3;
const float TRACE_ENTITY_SKIP_START_ENTITY = 0.75; // 着色点がエンティティの表面の時
const float TRACE_ENTITY_SKIP_END = 0.75;
const float TRACE_STEPS_PER_BLOCK = 1.8;
const int TRACE_STEPS_CAP = 512;

#if (RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE) || TRANSLUCENT_BLOCK_REFRACTION_MODE == 2
struct TranslucentSpan {
    float enter;
    float leave;
    vec3 normal;
    int id;
};

bool traceTranslucentSpan(float enter, vec3 planes, float limit, vec3 normal, int id, out TranslucentSpan span) {
    span = TranslucentSpan(enter, min(minOf(planes), limit), normal, id);
    return span.leave > span.enter;
}
#endif

#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
bool traceWaterPaneSpan(ivec3 cell, vec3 ro, vec3 rdInv, float enter, float leave, int id, out TranslucentSpan span) {
    GlassPaneRaySpan x, z;
    glassPaneRaySpans(cell, ro, rdInv, x, z);
    float beginX = max(enter, x.nearT);
    float beginZ = max(enter, z.nearT);
    float endX = min(leave, x.farT);
    float endZ = min(leave, z.farT);
    bool hitX = beginX < endX;
    bool hitZ = beginZ < endZ;
    if (!hitX && !hitZ) return false;
    bool firstX = hitX && (!hitZ || x.nearT <= z.nearT);
    float start = firstX ? beginX : beginZ;
    float end = firstX ? endX : endZ;
    // 柱で腕が重なる間は連続したガラス。離れた腕は別の層なので最初の層だけを記録する
    if (hitX && hitZ && max(beginX, beginZ) <= min(endX, endZ)) end = max(endX, endZ);
    int axis = firstX ? x.entryAxis : z.entryAxis;
    vec3 normal = vec3(equal(ivec3(0, 1, 2), ivec3(axis))) * -sign(rdInv);
    span = TranslucentSpan(start, end, normal, id);
    return true;
}
#endif

#ifdef TRACE_EMISSIVE_REFLECTION
// 点灯したロウソクの本数 (emissiveShapeHit)。発光レベル属性がない環境でも、点灯済みの ID から最低 1 本だと分かる
int emissiveCandleCount(int light, ivec3 cell) {
    return isCandleLight(light) ? clamp(unpackVoxelEmission(fetchVoxelBlockData(cell)) / 3, 1, 4) : 1;
}
#endif

// 設定から既定のフラグを作る (設置光源用)
uint blockLightTraceFlags() {
    uint f = 0u;
#ifdef LIGHT_ENTITY_OCCLUSION
    f |= TRACE_ENTITIES;
#endif
#ifdef LIGHT_PLAYER_OCCLUSION
    f |= TRACE_PLAYER;
#endif
#ifdef LIGHT_TRANSLUCENT_TINT
    f |= TRACE_TINT;
#endif
#ifdef LIGHT_SHAPE_TRACE
    f |= TRACE_SHAPES;
#endif
    return f;
}

// 設置光源の影の濃さ。可視率の遮られた分を LIGHT_SHADOW_STRENGTH 倍にする (1 でそのまま、0 で影なし)
vec3 blockLightShadow(vec3 vis) { return mix(vec3(1.0), vis, LIGHT_SHADOW_STRENGTH); }

#ifdef TRACE_REFLECTOR_GLASS_EDGE
// 未使用の分岐でも NVIDIA の最適化の余裕を削るため、反射光・光子・光芒のパスだけに含める
// ボクセル座標への丸めと DDA の加算で共有辺の 2 軸がわずかにずれる
const float TRACE_GLASS_EDGE_EPS = 1.0 / 4096.0;

bool glassEdgeBlocks(ivec3 cell, ivec3 stepDir, int entered, vec3 tMax, vec3 origin, vec3 dir, float tEnter, float tLeave) {
    int leaving = tMax.x == tLeave ? 0 : (tMax.y == tLeave ? 1 : 2);
    int edge = 3 - entered - leaving;
    // 辺を横切る場合だけ塞ぎ、先端の頂点に触れただけでは塞がない
    float along = origin[edge] - float(cell[edge]) + dir[edge] * tEnter;
    if (along <= TRACE_GLASS_EDGE_EPS || along >= 1.0 - TRACE_GLASS_EDGE_EPS) return false;
    // DDA が入った短い区間の向かい側にも立方体がある場合だけ、色を付けずに遮る
    cell[entered] -= stepDir[entered];
    cell[leaving] += stepDir[leaving];
    return isInVoxelVolume(cell) && isGlassOrIceCube(fetchVoxelBlockId(cell));
}
#endif

/*
 * 鉄格子のテクスチャ (16x16、バニラの iron_bars / copper_bars は同じ並び) の不透明な画素の列。bit u = 列 u (左が 0)
 * 縦の棒は列 2-3、7-8、12-13。横木は行 2-3 に列 2-8、行 7-8 に列 0-3 と 12-15、行 12-13 に列 7-13 (行 v は上が 0)
 * 動的な添字の定数配列はスレッドごとのローカルメモリに展開されることがあるので、行の場合分けで持つ
 */
const uint BARS_COLUMNS = 0x318Cu;
const uint BARS_CROSS_TOP = 0x01FCu;
const uint BARS_CROSS_MIDDLE = 0xF00Fu;
const uint BARS_CROSS_BOTTOM = 0x3F80u;

/*
 * 鉄格子の腕の箱 [tn, tf] で、中央の面を通る点が棒に当たるか。面を通らずに抜ける (箱の上下の端をかすめる) レイは通す
 * バニラのモデルでは南北の腕の面のテクスチャの u が 16 - z、東西の腕 (南北を 90 度回したもの) は u = x
 */
bool barsPlaneBlocks(uint box, vec3 ro, vec3 rdInv, float tn, float tf) {
    bool planeX = (box & BOX_BARS_PLANE_X) != 0u;
    float tp = (0.5 - (planeX ? ro.x : ro.z)) * (planeX ? rdInv.x : rdInv.z);
    if (tp < tn || tp > tf) return false;
    float s = planeX ? ro.z + tp / rdInv.z : ro.x + tp / rdInv.x;
    uint u = uint(clamp(s * 16.0, 0.0, 15.0));
    if (planeX) u = 15u - u;
    uint v = 15u - uint(clamp((ro.y + tp / rdInv.y) * 16.0, 0.0, 15.0));
    uint row = BARS_COLUMNS;
    uint vm = v % 5u;
    if (vm == 2u || vm == 3u) row |= v < 5u ? BARS_CROSS_TOP : (v < 10u ? BARS_CROSS_MIDDLE : BARS_CROSS_BOTTOM);
    return ((row >> u) & 1u) != 0u;
}

/*
 * 部分形状の AABB (最大 4 個) とレイ区間 [tEnter, tLeave] の交差。ro はセルローカルの原点。箱の詰め方は lib/light/light_table.glsl の packBox
 * skipContaining: ro を含む箱は無視する (着色点のセルの判定用。面から押し出した点が、腕でふさがれた柱の面や横木の間の箱の中に入る)
 */
#ifdef TRACE_SHAPE_ANY_HIT
bool shapeIntersect(int voxelId, vec3 ro, vec3 rdInv, float tEnter, float tLeave, bool skipContaining, out float tHit, out vec3 hitNormal, bool anyHit) {
#else
bool shapeIntersect(int voxelId, vec3 ro, vec3 rdInv, float tEnter, float tLeave, bool skipContaining, out float tHit, out vec3 hitNormal) {
#endif
    uvec4 s = getShape(getShapeIndex(voxelId));
    tHit = 1e9;
    hitNormal = vec3(0.0);
    bool hit = false;
    for (int b = 0; b < 4; b++) {
        uint p = s[b];
        if (p == SHAPE_NO_BOX) break;
        vec3 bmin, bmax;
        unpackShapeBox(p, bmin, bmax);
        if (skipContaining && all(greaterThan(ro, bmin)) && all(lessThan(ro, bmax))) continue;
        vec3 t0 = (bmin - ro) * rdInv;
        vec3 t1 = (bmax - ro) * rdInv;
        vec3 tmin = min(t0, t1);
        vec3 tmax = max(t0, t1);
        float tn = max(maxOf(tmin), tEnter);
        float tf = min(minOf(tmax), tLeave);
        if (tn < tf && tn < tHit) {
            if ((p & (BOX_BARS_PLANE_X | BOX_BARS_PLANE_Z)) != 0u && !barsPlaneBlocks(p, ro, rdInv, tn, tf)) continue;
#ifdef TRACE_SHAPE_ANY_HIT
            // 可視率だけなら、最も近い箱を探すための値を箱のループで持ち回らない
            if (anyHit) return true;
#endif
            tHit = tn;
            hit = true;
            // 入射面の法線 = tmin が最大の軸の逆向き
            vec3 axis = vec3(equal(tmin, vec3(maxOf(tmin))));
            hitNormal = -sign(rdInv) * axis;
        }
    }
    return hit;
}

#ifdef TRACE_SHAPE_ANY_HIT
bool shapeIntersect(int voxelId, vec3 ro, vec3 rdInv, float tEnter, float tLeave, bool skipContaining, out float tHit, out vec3 hitNormal) {
    return shapeIntersect(voxelId, ro, rdInv, tEnter, tLeave, skipContaining, tHit, hitNormal, false);
}
#endif

#if defined RAY_GLASS_COAT_ACTIVE && (!defined TRACE_GLASS_COAT_MIRRORS_ONLY || defined RAY_GLASS_ANY_MIRROR)
    #define TRACE_GLASS_COAT 1
float traceGlassCoatThrough(float alpha) {
#ifdef TRACE_GLASS_COAT_MIRRORS_ONLY
    return float(alpha != -GLASS_TINT_COAT_TAG);
#else
    return glassTintCoatThrough(alpha);
#endif
}
#endif

/*
 * ブロックボクセル 1 セルの透過率 (rgb)。lightT は光が進む向きの始点で、DDA の始点とは限らない
 */
vec3 voxelCellTransmittance(int id, ivec3 cell, vec3 origin, vec3 rdInv, float tEnter, float tLeave, float lightT, uint flags, bool skipWaterTint) {
    if (isPlainSolidBlock(id) || (id >= 10 && id < 100)) return vec3(0.0);
    if (id < 200) return id == BLOCK_LEAVES ? vec3(TRACE_LEAVES_TRANSMITTANCE) : vec3(1.0);
    if (id < 300) {
#ifdef WATER_LAMP_REFRACTION
        // 屈折光路で体積の吸収を掛けるので、ボクセルの水だけは二重に数えない
        if (id == BLOCK_WATER && skipWaterTint) return vec3(1.0);
#endif
        if ((flags & TRACE_TINT) != 0u) {
#if TRANSLUCENT_BLOCK_MATERIAL > 0 && defined TRACE_GLASS_PATH_LENGTH
            if (tLeave <= tEnter) return vec3(1.0);
            vec4 t = getTint(getTintIndex(id));
            if (t.a < 0.0) {
                // 光がかすめたセルや板の腕では、セル数ではなく実体の中を通った長さだけ吸収させる
                float path = isGlassPaneBlock(id) ? glassPaneRayLength(cell, origin, rdInv, tEnter, tLeave) : tLeave - tEnter;
#ifdef TRACE_GLASS_COAT
                return pow(t.rgb, vec3(path)) * (path > 0.0 ? traceGlassCoatThrough(t.a) : 1.0);
#else
                return pow(t.rgb, vec3(path));
#endif
            }
#else
            // 辺や角に触れただけのセル、板の実体へ光が入らない区間では色付けしない
            if (tLeave <= tEnter || (isGlassPaneBlock(id) && !glassPaneRayEntry(cell, origin, rdInv, tEnter, tLeave, lightT))) return vec3(1.0);
            vec4 t = getTint(getTintIndex(id));
#endif
#if TRANSLUCENT_BLOCK_MATERIAL > 0
            vec3 cellT = t.rgb;
#else
            vec3 cellT = voxelTintTransmittance(id, t.rgb * (1.0 - t.a));
#endif
            /*
             * 水はセルを通る長さで減衰させる。1 セル 1 回の透過率だと、光が横切るセルの数が変わる所 (水のブロックの
              * 境目を受け面へ写した線) で明るさが 16% ずつ段になり、水の中の床や壁にブロックの境目の線が出る。従来のガラスは 1 回のまま
             */
            if (id == BLOCK_WATER) return pow(cellT, vec3(max(tLeave - tEnter, 0.0)));
#ifdef TRACE_GLASS_COAT
            return cellT * traceGlassCoatThrough(t.a);
#else
            return cellT;
#endif
        }
        // 色付けしない時も遮光ガラスだけは光を止める (バニラでも光を通さない)
#ifdef TRACE_GLASS_COAT
        if (id != BLOCK_TINTED_GLASS && tLeave > tEnter) {
            float through = traceGlassCoatThrough(getTint(getTintIndex(id)).a);
            if (through != 1.0 && (!isGlassPaneBlock(id) || glassPaneRayEntry(cell, origin, rdInv, tEnter, tLeave, lightT))) return vec3(through);
        }
#endif
        return id == BLOCK_TINTED_GLASS ? vec3(0.0) : vec3(1.0);
    }
    if (isShapeBlock(id)) {
        return isShapeOccluderWithoutTrace(id) ? vec3(0.0) : vec3(1.0);
    }
    int light = getBlockLightIndex(id);
    if (light != LIGHT_NONE) {
        return (getLightDef(light).info.x & LIGHT_FLAG_OCCLUDES) != 0u ? vec3(0.0) : vec3(1.0);
    }
    return vec3(1.0);
}

// フラグに応じて使うサブセル占有ビット (8bit) を取り出す
uint entityOccupancyForFlags(uint raw, uint flags) {
    uint everyone = raw & VOXEL_ENTITY_MASK;
    uint player = (raw & VOXEL_PLAYER_MASK) >> 8u;
    bool ent = (flags & TRACE_ENTITIES) != 0u;
    bool ply = (flags & TRACE_PLAYER) != 0u;
    if (ent && ply) return everyone;
    // 自分と他のエンティティが同じサブセルにいると他方も消えるが、密着している時だけなので許容する
    if (ent) return everyone & ~player;
    if (ply) return player;
    return 0u;
}

/*
 * セル内の 2x2x2 サブセルを辿り、占有されたサブセルにレイ区間 [t0, t1] が入るか
 * ro はセルローカルの原点、dir は単位方向、rdInv = 1/dir (符号付き)
 */
bool traceSubcells(uint mask, vec3 ro, vec3 dir, vec3 rdInv, ivec3 stepDir, float t0, float t1) {
    if (mask == 0u) return false;
    if (mask == 0xFFu) return true;
    vec3 p = ro + dir * (t0 + 1e-4);
    ivec3 s = clamp(ivec3(floor(p * 2.0)), ivec3(0), ivec3(1));
    vec3 tiny = vec3(lessThan(abs(dir), vec3(1e-6)));
    // 1 セル内のサブセル境界は各軸 1 枚なので最大 4 サブセルを通る
    for (int k = 0; k < 4; k++) {
        if ((mask & (1u << uint(s.x + s.y * 2 + s.z * 4))) != 0u) return true;
        vec3 boundary = (vec3(s) + vec3(greaterThan(stepDir, ivec3(0)))) * 0.5;
        vec3 tb = mix((boundary - ro) * rdInv, vec3(1e9), tiny);
        float tn = minOf(tb);
        if (tn >= t1) return false;
        if (tb.x == tn) s.x += stepDir.x;
        else if (tb.y == tn) s.y += stepDir.y;
        else s.z += stepDir.z;
        if (any(lessThan(s, ivec3(0))) || any(greaterThan(s, ivec3(1)))) return false;
    }
    return false;
}

#if defined GI_ENTITY_OCCLUSION_ACTIVE && (defined GI_RAW_ENTITY_RAYS || defined GI_REFLECTOR_ENTITY_RAYS)
// 地形は呼び出し側が判定済み。細かい窓のレイの手前だけを辿り、体の色は照り返しに足さない
bool traceGiEntityOcclusion(vec3 ro, uvec2 nearby, float start, vec3 dir, float endDist, float endInset) {
    if (nearby == uvec2(0u)) return false;
    uint flags = blockLightTraceFlags() & (TRACE_ENTITIES | TRACE_PLAYER);
    float tEnd = min(endDist - endInset, GI_ENTITY_RANGE);
#ifdef ENTITY_TRI_OCCLUSION
    if (nearby.x != 0u && traceEntityTriangles(ro, dir, ENTITY_TRI_T_MIN, tEnd,
            (flags & TRACE_PLAYER) != 0u, (flags & TRACE_ENTITIES) != 0u, true)) return true;
#endif
    if (nearby.y == 0u) return false;
    if (endInset > 0.0) tEnd = min(endDist - TRACE_ENTITY_SKIP_START, tEnd);
    float t = start;
    if (t >= tEnd) return false;
    ivec3 cell = ivec3(floor(ro + dir * t));
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 rdInv = vec3(stepDir) * tDelta;
    vec3 tMax = (vec3(cell) + vec3(greaterThan(stepDir, ivec3(0))) - ro) * rdInv;
    while (t < tEnd && isInVoxelVolume(cell)) {
        float nextT = minOf(tMax);
        if (t < nextT) {
            uint raw = texelFetch(voxelEntitySampler, cell, 0).r;
            uint mask = entityOccupancyForFlags(raw, flags);
            if ((flags & TRACE_ENTITIES) != 0u) mask |= raw >> VOXEL_GI_ENTITY_SHIFT;
            if (traceSubcells(mask, ro - vec3(cell), dir, rdInv, stepDir, t, min(nextT, tEnd))) return true;
        }
        t = nextT;
        if (tMax.x == t) { cell.x += stepDir.x; tMax.x += tDelta.x; }
        else if (tMax.y == t) { cell.y += stepDir.y; tMax.y += tDelta.y; }
        else { cell.z += stepDir.z; tMax.z += tDelta.z; }
    }
    return false;
}

#ifdef GI_RAW_ENTITY_RAYS
vec3 giEntityOrigin;
uvec2 giEntityNearby;
float giEntityStart;

void setupGiEntityRays(vec3 originVoxel, bool entitySurface) {
    giEntityOrigin = originVoxel;
    giEntityNearby = giEntityCandidates(originVoxel);
    giEntityStart = entitySurface ? TRACE_ENTITY_SKIP_START_ENTITY : ENTITY_TRI_T_MIN;
}

bool traceGiEntityOcclusion(vec3 dir, float endDist, float endInset) {
    return traceGiEntityOcclusion(giEntityOrigin, giEntityNearby, giEntityStart, dir, endDist, endInset);
}

bool giEntityBlocksTo(vec3 hitPlayer) {
    if (giEntityNearby == uvec2(0u)) return false;
    vec3 delta = playerToVoxel(hitPlayer) - giEntityOrigin;
    float len = length(delta);
    return len > TRACE_NORMAL_OFFSET && traceGiEntityOcclusion(delta / len, len, TRACE_NORMAL_OFFSET);
}
#endif
#endif

/*
 * fromVoxel -> toVoxel の透過率 (rgb, 0 = 完全に遮られた)。光源ブロック自身・着色点のブロック自身では遮らない
 * ただし、水・部分形状・ガラスの立方体は着色点側にも、板の実体は両端にもあり得る
 * エンティティ占有は区間 [entSkipStart, 長さ - entSkipEnd] だけで判定する (着色点・光源自身の体を除くため)
 * 体積の外に出たら以降は遮蔽なしとみなす
 * traceVisibilityNear は細かい窓のボクセルだけで辿る (窓の外の分岐を持たない。展開ごとに分岐の両側が付き、リンクが伸びるため。反射光が使う)
 * 画素ごとに決まる skipWaterTint を flags に混ぜると、エンティティなど無効な分岐まで展開される
 */
#ifndef WATER_LAMP_REFLECTION_HIT_LITE
// ボクセル反射の当たりは軽い照明に留め、二次レイの水の判定で NVIDIA の最適化の上限を越えないようにする
#define TRACE_WATERLOGGED_TINT
#endif
vec3 traceVisibilityNear(vec3 fromVoxel, vec3 toVoxel, uint flags, float dither, float entSkipStart, float entSkipEnd, bool skipWaterTint) {
    vec3 delta = toVoxel - fromVoxel;
    float len = length(delta);
    if (len < 1e-4) return vec3(1.0);
    vec3 dir = delta / len;

    ivec3 cell = ivec3(floor(fromVoxel));
    ivec3 endCell = ivec3(floor(toVoxel));
    /*
     * 三角形方式では両端が同じセルでも打ち切らない (下の DDA はすぐ抜ける)。三人称で手の光源が足元と同じセルにある時、
     * 足元のタイルだけ自分の三角形の判定が飛ばされ、影がタイルの境目で直線に切れていた
     */
#ifndef ENTITY_TRI_OCCLUSION
    if (cell == endCell && (flags & TRACE_TINT) == 0u) return vec3(1.0);
#endif

    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 rdInv = vec3(stepDir) * tDelta;
    vec3 fr = fromVoxel - vec3(cell);
    vec3 tMax = mix(fr, 1.0 - fr, vec3(greaterThan(stepDir, ivec3(0)))) * tDelta;

    bool testEntities = (flags & (TRACE_ENTITIES | TRACE_PLAYER)) != 0u;
    bool testTint = (flags & TRACE_TINT) != 0u;
#ifdef TRACE_REFLECTOR_SOURCE_PLANE
    bool testStartShape = (flags & TRACE_SKIP_START_SHAPE) == 0u;
#else
    const bool testStartShape = true;
#endif
#ifdef TRACE_REFLECTOR_GLASS_EDGE
    bool sealGlassEdge = (flags & TRACE_GLASS_EDGE) != 0u;
#endif
    float entT0 = entSkipStart;
    float entT1 = len - entSkipEnd;

    vec3 transmit = vec3(1.0);
    /*
     * 着色点が水の中なら、始点のセルの水も通る長さで減衰させる。始点のセルは判定しないので、光が始点のセルを出るまでの
     * 水の分だけ減衰が抜ける。その長さはブロックの中の位置で変わり、水の中の床の明るさがブロックの境目で段になっていた
     * 着色点のセルが形のあるブロックなら、そのセルの中の形でも遮る。判定しないと、柱や横木の足元の床 (同じセル)
     * には自分の影が落ちず、影がセルの境目から始まる。ハーフブロックの上面や階段の段の上 (同じセル) には、床の下の光が抜けていた
     */
    // 始点・途中・終点の板を 1 か所で判定し、通常のセルでは板の箱を計算しない
    for (int i = -1; i < TRACE_MAX_STEPS; i++) {
        bool firstCell = i < 0;
        float tEnter = 0.0;
#ifdef TRACE_REFLECTOR_GLASS_EDGE
        int entered = 0;
#endif
        if (firstCell) {
            if ((flags & (TRACE_TINT | TRACE_SHAPES)) == 0u || !isInVoxelVolume(cell)) {
                if (cell == endCell) break;
                continue;
            }
        } else {
            tEnter = minOf(tMax);
            if (tEnter >= len) break;
#ifdef TRACE_REFLECTOR_GLASS_EDGE
            entered = tMax.x == tEnter ? 0 : (tMax.y == tEnter ? 1 : 2);
#endif
            if (tMax.x == tEnter) { cell.x += stepDir.x; tMax.x += tDelta.x; }
            else if (tMax.y == tEnter) { cell.y += stepDir.y; tMax.y += tDelta.y; }
            else { cell.z += stepDir.z; tMax.z += tDelta.z; }
            if ((!testTint && cell == endCell) || !isInVoxelVolume(cell)) break;
#ifdef VOXEL_RAY_STEP_DEBUG
            voxelRayStepCount++;
#endif
        }
        float tLeave = min(minOf(tMax), len);
#ifdef TRACE_WATERLOGGED_TINT
        uint data = fetchVoxelBlockData(cell);
        int id = unpackVoxelBlockId(data);
#else
        int id = fetchVoxelBlockId(cell);
#endif
        bool lastCell = cell == endCell;
        if (id != BLOCK_AIR) {
            // 界面はセルの中にあるので、光線が板を横切れば端点のセルでも透過率を見る
            bool interior = !firstCell && !lastCell;
#ifdef TRACE_REFLECTOR_GLASS_EDGE
            if (sealGlassEdge && interior && tLeave < len && tLeave - tEnter <= TRACE_GLASS_EDGE_EPS && isGlassOrIceCube(id)
                && glassEdgeBlocks(cell, stepDir, entered, tMax, fromVoxel, dir, tEnter, tLeave)) return vec3(0.0);
#endif
#ifdef TRACE_WATERLOGGED_TINT
            bool wet = testTint && voxelHasWaterSurface(data, id);
            int tintId = wet ? BLOCK_WATER : id;
#else
            int tintId = id;
#endif
#if TRANSLUCENT_BLOCK_MATERIAL > 0 && defined TRACE_GLASS_PATH_LENGTH
            bool receiverTint = firstCell && (tintId == BLOCK_WATER || (!lastCell && isOpticalGlassBlock(id)));
#else
            bool receiverTint = firstCell && (tintId == BLOCK_WATER || (!lastCell && isGlassOrIceCube(id)));
#endif
            bool testCell = interior || (testTint && (receiverTint || isGlassPaneBlock(id)));
            // 着色点のセルと途中のセルで部分形状の交差を共有し、反射の二次ヒットの影で二重に展開しない
#ifdef TRACE_WATERLOGGED_TINT
            bool testShape = (flags & TRACE_SHAPES) != 0u && (interior || (firstCell && testStartShape)) && isShapeBlock(id);
            if (testShape) {
#else
            if ((flags & TRACE_SHAPES) != 0u && (interior || (firstCell && testStartShape)) && isShapeBlock(id)) {
#endif
                float tHit;
                vec3 n;
#ifdef TRACE_SHAPE_ANY_HIT
                if (shapeIntersect(id, fromVoxel - vec3(cell), rdInv, tEnter, tLeave, firstCell, tHit, n, true)) return vec3(0.0);
#else
                if (shapeIntersect(id, fromVoxel - vec3(cell), rdInv, tEnter, tLeave, firstCell, tHit, n)) return vec3(0.0);
#endif
#ifdef TRACE_WATERLOGGED_TINT
            }
            // 水入りの形を通過したレイにも水の吸収を掛ける
            if (testCell && (!testShape || wet)) {
#else
            } else if (testCell) {
#endif
                // 光源から見れば逆順なので、着色点がガラスの中でも光が入る面がある。光源の入った立方体は含めない
                transmit *= voxelCellTransmittance(tintId, cell, fromVoxel, rdInv, tEnter, tLeave, lastCell ? len : 1e9, flags, skipWaterTint);
            }
            if (testCell && !firstCell && maxOf(transmit) < TRACE_MIN_TRANSMITTANCE) return vec3(0.0);
        }

        if (lastCell) break;
        if (testEntities && !firstCell) {
            float t0 = max(tEnter, entT0);
            float t1 = min(tLeave, entT1);
            if (t0 < t1) {
                uint mask = entityOccupancyForFlags(texelFetch(voxelEntitySampler, cell, 0).r, flags);
                if (traceSubcells(mask, fromVoxel - vec3(cell), dir, rdInv, stepDir, t0, t1)) return vec3(0.0);
            }
        }
    }
#ifdef ENTITY_TRI_OCCLUSION
    /*
     * 三角形方式: ボクセルの占有にはブロックエンティティと容量から溢れたエンティティだけが残っている
     * 三角形は形どおりなので着色点側の無視区間は要らない (自分の面での即ヒットは ENTITY_TRI_T_MIN と法線の押し出しで防ぐ)
     * 光源側の無視区間 (光源自身の体・手持ちの腕) は呼び出し側の entSkipEnd をそのまま使う
     */
    if (testEntities && traceEntityTriangles(fromVoxel, dir, ENTITY_TRI_T_MIN, len - entSkipEnd,
                                             (flags & TRACE_PLAYER) != 0u, (flags & TRACE_ENTITIES) != 0u)) {
        return vec3(0.0);
    }
#endif
    return transmit;
}

vec3 traceVisibilityNear(vec3 fromVoxel, vec3 toVoxel, uint flags, float dither, float entSkipStart, float entSkipEnd) {
    return traceVisibilityNear(fromVoxel, toVoxel, flags, dither, entSkipStart, entSkipEnd, false);
}

#ifdef SL_HAND_IN_BLOCK_TRACE
/*
 * traceVisibilityNear のエンティティの判定だけ。地形は呼ぶ側がエンティティを外したフラグで別に辿る
 * (地形とエンティティのどちらで遮られても結果は 0 なので、同じセルを同じ終わり方 (端のセル・窓の外・歩数) で辿れば
 * 当たれば 0・外れれば地形の透過率となり、1 回で辿った結果と同じになる)。手持ち光源のトレースを設置光源と同じ呼ぶ所に入れるため
 */
bool traceEntityOcclusionNear(vec3 fromVoxel, vec3 toVoxel, uint flags, float entSkipStart, float entSkipEnd) {
    if ((flags & (TRACE_ENTITIES | TRACE_PLAYER)) == 0u) return false;
    vec3 delta = toVoxel - fromVoxel;
    float len = length(delta);
    if (len < 1e-4) return false;
    vec3 dir = delta / len;

    ivec3 cell = ivec3(floor(fromVoxel));
    ivec3 endCell = ivec3(floor(toVoxel));
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 rdInv = vec3(stepDir) * tDelta;
    vec3 fr = fromVoxel - vec3(cell);
    vec3 tMax = mix(fr, 1.0 - fr, vec3(greaterThan(stepDir, ivec3(0)))) * tDelta;
    float entT1 = len - entSkipEnd;
#ifdef ENTITY_TRI_OCCLUSION
    if (traceEntityTriangles(fromVoxel, dir, ENTITY_TRI_T_MIN, entT1, (flags & TRACE_PLAYER) != 0u, (flags & TRACE_ENTITIES) != 0u)) return true;
#endif
    // 始点のセルと端のセルは判定しない (traceVisibilityNear は端のセルの地形を見た後に止まる)
    // 無視区間に入ったら、これ以降のセルで t0 < t1 にはならない
    if (entSkipStart < entT1 && cell != endCell) {
        for (int i = 0; i < TRACE_MAX_STEPS; i++) {
            float tEnter = minOf(tMax);
            if (tEnter >= entT1) break;
            if (tMax.x == tEnter) { cell.x += stepDir.x; tMax.x += tDelta.x; }
            else if (tMax.y == tEnter) { cell.y += stepDir.y; tMax.y += tDelta.y; }
            else { cell.z += stepDir.z; tMax.z += tDelta.z; }
            if (cell == endCell || !isInVoxelVolume(cell)) break;
            float t0 = max(tEnter, entSkipStart);
            float t1 = min(min(minOf(tMax), len), entT1);
            if (t0 < t1) {
                uint mask = entityOccupancyForFlags(texelFetch(voxelEntitySampler, cell, 0).r, flags);
                if (traceSubcells(mask, fromVoxel - vec3(cell), dir, rdInv, stepDir, t0, t1)) return true;
            }
        }
    }
    return false;
}
#endif

// VOXEL_FAR_RANGE: 端のどちらかが細かい窓の外なら、窓の外のボクセル (1 bit、形・色付け・エンティティなし) で辿る (lib/light/voxel_far.glsl)
vec3 traceVisibility(vec3 fromVoxel, vec3 toVoxel, uint flags, float dither, float entSkipStart, float entSkipEnd, bool skipWaterTint) {
#if VOXEL_FAR_RANGE > 0
    if (!isInVoxelVolume(fromVoxel) || !isInVoxelVolume(toVoxel)) return vec3(traceVisibilityVoxelFar(fromVoxel, toVoxel));
#endif
    return traceVisibilityNear(fromVoxel, toVoxel, flags, dither, entSkipStart, entSkipEnd, skipWaterTint);
}

vec3 traceVisibility(vec3 fromVoxel, vec3 toVoxel, uint flags, float dither, float entSkipStart, float entSkipEnd) {
    return traceVisibility(fromVoxel, toVoxel, flags, dither, entSkipStart, entSkipEnd, false);
}

#ifdef TRACE_VOXEL_RAY_VISIBILITY
vec3 voxelRayCellVisibility(ivec3 cell, int id, vec3 ro, vec3 dir, vec3 rdInv, ivec3 stepDir, float t0, float t1, uint flags) {
    if (t1 <= t0) return vec3(1.0);
    if ((flags & (TRACE_ENTITIES | TRACE_PLAYER)) != 0u) {
        uint mask = entityOccupancyForFlags(texelFetch(voxelEntitySampler, cell, 0).r, flags);
        if (traceSubcells(mask, ro - vec3(cell), dir, rdInv, stepDir, t0, t1)) return vec3(0.0);
    }
    if ((flags & TRACE_TINT) != 0u && isTintBlock(id)) {
#ifdef TRACE_GI_GLASS
        if (!isGlassOrIceCube(id) && !isGlassPaneBlock(id)) return vec3(1.0);
        // GI は面・空からの光を受ける側から辿る。レイ始点がガラスの内側でも、光の入射面は途中にある
        return voxelCellTransmittance(id, cell, ro, rdInv, t0, t1, 1e9, flags, false);
#else
        if (t0 == 0.0 && isGlassOrIceCube(id)) return vec3(1.0);
        return voxelCellTransmittance(id, cell, ro, rdInv, t0, t1, 0.0, flags, false);
#endif
    }
    return vec3(1.0);
}
#endif

#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
// 屈折のパスだけが SSBO の植物面とアトラスを読む
bool hasWaterPlantFace(int id);
bool traceWaterPlantFace(ivec3 cell, int id, vec3 ro, vec3 dir, vec3 rdInv, float t0, float t1,
                         out float hitT, out vec3 hitNormal, inout uint faceColorSky);
#endif

/*
 * 視線方向のレイが最初に当たる固体ボクセル (反射・GI 用, surface モジュールが使う)
 * 戻り値: true なら hitVoxel に交点 (voxel 空間), hitNormal に面法線, hitBlockId にブロック ID
 * 開始セルは形のあるブロックの時だけ判定する。半透明・植物・光を遮らない光源 (たいまつ等) は素通りする。葉は当たる
 * 画面外の屈折は開始セルも含めて、専用の記録がある植物にだけアルファで当たる
 * 部分形状は常に AABB で判定する (反射に形が映るため)。通常の当たり探しではエンティティは対象外。
 * コースティクスの出射だけ透過率とエンティティも同じ DDA で見て、着地までの区間を二度辿らない
 */
#ifdef TRACE_VOXEL_RAY_VISIBILITY
bool traceVoxelRayWithVisibility(vec3 originVoxel, vec3 dir, float maxDist, uint flags, out vec3 transmittance, out vec3 hitVoxel, out vec3 hitNormal, out int hitBlockId) {
    transmittance = vec3(1.0);
#elif defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
bool traceReflectionVoxelRay(vec3 originVoxel, vec3 dir, float maxDist, bool emissive, out uint hitPart, out vec3 hitVoxel, out vec3 hitNormal, out int hitBlockId) {
    hitPart = REFLECT_LIGHT_NONE;
#elif RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
bool traceWaterVoxelRay(vec3 originVoxel, vec3 dir, float maxDist, bool cutout, out vec3 hitVoxel, out vec3 hitNormal,
                         out int hitBlockId, out ivec3 hitCell, out uint plantFaceColorSky, out TranslucentSpan glassSpan) {
    plantFaceColorSky = 0u;
    glassSpan.id = BLOCK_AIR;
#else
bool traceVoxelRay(vec3 originVoxel, vec3 dir, float maxDist, out vec3 hitVoxel, out vec3 hitNormal, out int hitBlockId) {
#endif
    hitVoxel = originVoxel;
    hitNormal = vec3(0.0, 1.0, 0.0);
    hitBlockId = 0;
#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
    // 屈折 resolve の向きは refract の単位ベクトル。共通のレイの呼び出しだけ正規化する
    if (!cutout) {
        float dl = length(dir);
        if (dl < 1e-6) return false;
        dir /= dl;
    }
#else
    float dl = length(dir);
    if (dl < 1e-6) return false;
    dir /= dl;
#endif

    ivec3 cell = ivec3(floor(originVoxel));
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 rdInv = vec3(stepDir) * tDelta;
    vec3 fr = originVoxel - vec3(cell);
    vec3 tMax = mix(fr, 1.0 - fr, vec3(greaterThan(stepDir, ivec3(0)))) * tDelta;
    int maxSteps = min(int(maxDist * TRACE_STEPS_PER_BLOCK) + 2, TRACE_STEPS_CAP);

#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
    int firstStep = cutout || isInVoxelVolume(cell) ? -1 : 0;
#elif defined TRACE_RAY_FIRST_CELL
    // 始点と途中で同じ部分形状と透過率の判定を使い、リンク時に本体を二重に展開しない
    int firstStep = isInVoxelVolume(cell) ? -1 : 0;
#elif defined DOF_TRACE_LANTERN && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
    // 前ボケを作る灯体の裏面も同じセルなので、背景の追跡は次のセルから始める
    const int firstStep = 0;
#elif defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
    // 発光体が窓に接している時は、窓から押し出したセル自身にも小さな形があり得る
    // 始点も同じループで判定して、2 種類の形状の交差処理を重複して展開しない
    int firstStep = isInVoxelVolume(cell) ? -1 : 0;
#else
    const int firstStep = 0;
    // 開始セルが形のあるブロックなら、そのセルの形で当たる (ハーフブロックの上の壁ぎわから下向きのレイが床の下へ抜けていた)
    if (isInVoxelVolume(cell)) {
        int startId = fetchVoxelBlockId(cell);
        float tHit;
        vec3 sn;
#if defined TRACE_REFLECTOR_SOURCE_PLANE && defined TRACE_VOXEL_RAY_VISIBILITY
        bool testStartShape = (flags & TRACE_SKIP_START_SHAPE) == 0u;
#else
        const bool testStartShape = true;
#endif
        if (testStartShape && isShapeBlock(startId) && shapeIntersect(startId, fr, rdInv, 0.0, minOf(tMax), true, tHit, sn) && tHit < maxDist) {
            hitVoxel = originVoxel + dir * tHit;
            hitNormal = sn;
            hitBlockId = startId;
            return true;
        }
#ifdef TRACE_VOXEL_RAY_VISIBILITY
        if (flags != 0u) {
            transmittance *= voxelRayCellVisibility(cell, startId, originVoxel, dir, rdInv, stepDir, 0.0, min(minOf(tMax), maxDist), flags);
#ifndef TRACE_GI_GLASS
            if (maxOf(transmittance) < TRACE_MIN_TRANSMITTANCE) return false;
#endif
        }
#endif
    }
#endif

    for (int i = firstStep; i < maxSteps; i++) {
#if defined TRACE_RAY_FIRST_CELL || (defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)) || (RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE)
        bool initial = i < 0;
#else
        const bool initial = false;
#endif
        float tEnter = 0.0;
        vec3 axis = vec3(0.0);
        if (!initial) {
            tEnter = minOf(tMax);
            if (tEnter >= maxDist) return false;
            if (tMax.x == tEnter) { cell.x += stepDir.x; tMax.x += tDelta.x; axis = vec3(1.0, 0.0, 0.0); }
            else if (tMax.y == tEnter) { cell.y += stepDir.y; tMax.y += tDelta.y; axis = vec3(0.0, 1.0, 0.0); }
            else { cell.z += stepDir.z; tMax.z += tDelta.z; axis = vec3(0.0, 0.0, 1.0); }
            if (!isInVoxelVolume(cell)) return false;
        }

        int id = fetchVoxelBlockId(cell);
#ifdef TRACE_DOF_BACKGROUND
        // 揺れた葉の側面では始点が葉のセルから外れる。直後の同じ葉で背景を遮ると復元率が細い筋状に落ちる
        const float leafSpan = 1.0;
        if (id == BLOCK_LEAVES && tEnter < leafSpan) continue;
#endif
#if defined TRACE_VOXEL_RAY_VISIBILITY && !defined TRACE_GI_GLASS
        if (id == BLOCK_AIR && flags == 0u) continue;
#elif RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
        // 水入りの形は個別の ID を保つので、水そのものは形の分岐に入れる必要がない
        if (id == BLOCK_AIR || id == BLOCK_WATER) continue;
        if (cutout && glassSpan.id == BLOCK_AIR) {
            if (!initial && isGlassOrIceCube(id)) {
                if (!traceTranslucentSpan(tEnter, tMax, maxDist, -vec3(stepDir) * axis, id, glassSpan)) glassSpan.id = BLOCK_AIR;
            } else if (isGlassPaneBlock(id)) {
                if (!traceWaterPaneSpan(cell, originVoxel, rdInv, tEnter, min(minOf(tMax), maxDist), id, glassSpan)) glassSpan.id = BLOCK_AIR;
            }
        }
#elif defined TRACE_RAY_FIRST_CELL
        if (!initial && id == BLOCK_AIR) continue;
#else
        if (id == BLOCK_AIR) continue;
#endif
        bool solid = false;
        float tHit = tEnter;
        vec3 n = -vec3(stepDir) * axis;
#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
        if (cutout && hasWaterPlantFace(id)) {
            solid = traceWaterPlantFace(cell, id, originVoxel - vec3(cell), dir, rdInv, tEnter,
                min(minOf(tMax), maxDist), tHit, n, plantFaceColorSky);
        } else
#endif
#ifdef TRACE_RAY_FIRST_CELL
    #ifdef TRACE_REFLECTOR_SOURCE_PLANE
        bool testShape = !initial || (flags & TRACE_SKIP_START_SHAPE) == 0u;
    #else
        const bool testShape = true;
    #endif
        if (testShape && isShapeBlock(id)) {
#else
        if (isShapeBlock(id)) {
#endif
            vec3 sn;
            float tLeave = minOf(tMax);
#ifdef TRACE_RAY_FIRST_CELL
            if (shapeIntersect(id, originVoxel - vec3(cell), rdInv, tEnter, tLeave, initial, tHit, sn)
                && (!initial || tHit < maxDist)) {
#else
            if (shapeIntersect(id, originVoxel - vec3(cell), rdInv, tEnter, tLeave, initial, tHit, sn)) {
#endif
                solid = true;
                n = sn;
            }
#if defined TRACE_VOXEL_RAY_VISIBILITY && !defined TRACE_GI_GLASS
        } else if (id != BLOCK_AIR) {
#else
        } else {
#endif
            solid = !initial && (isVoxelOpaque(id) || id == BLOCK_LEAVES);
        }
#if defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
        if (emissive && (initial || tEnter < REFLECT_LIGHT_RANGE)) {
            int light = getBlockLightIndex(id);
            if (!initial && solid) {
                if (light != LIGHT_NONE) hitPart = REFLECT_LIGHT_BOX;
            } else {
                vec3 sn;
                float modelHit;
                float end = initial ? maxDist : min(maxDist, REFLECT_LIGHT_RANGE);
                hitPart = emissiveShapeHit(id, light, emissiveCandleCount(light, cell), originVoxel - vec3(cell), dir, tEnter,
                                           min(minOf(tMax), end), modelHit, sn);
                if (hitPart != REFLECT_LIGHT_NONE) {
                    solid = true;
                    tHit = modelHit;
                    n = sn;
                }
            }
        }
#endif
        if (solid) {
            if (tHit >= maxDist) {
                if (initial) continue;
                return false;
            }
#if defined TRACE_VOXEL_RAY_VISIBILITY && defined ENTITY_TRI_OCCLUSION
#ifdef TRACE_RAY_FIRST_CELL
            if (!initial && (flags & (TRACE_ENTITIES | TRACE_PLAYER)) != 0u && traceEntityTriangles(originVoxel, dir, ENTITY_TRI_T_MIN, tHit,
#else
            if ((flags & (TRACE_ENTITIES | TRACE_PLAYER)) != 0u && traceEntityTriangles(originVoxel, dir, ENTITY_TRI_T_MIN, tHit,
#endif
                                                       (flags & TRACE_PLAYER) != 0u, (flags & TRACE_ENTITIES) != 0u)) return false;
#endif
            hitVoxel = originVoxel + dir * tHit;
            hitNormal = n;
            hitBlockId = id;
#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
            hitCell = cell;
#endif
            return true;
        }
#ifdef TRACE_VOXEL_RAY_VISIBILITY
        if (flags != 0u) {
#ifdef TRACE_REFLECTOR_GLASS_EDGE
            float tLeave = min(minOf(tMax), maxDist);
#ifdef TRACE_RAY_FIRST_CELL
            if (!initial && (flags & TRACE_GLASS_EDGE) != 0u && tLeave < maxDist && tLeave - tEnter <= TRACE_GLASS_EDGE_EPS && isGlassOrIceCube(id)) {
#else
            if ((flags & TRACE_GLASS_EDGE) != 0u && tLeave < maxDist && tLeave - tEnter <= TRACE_GLASS_EDGE_EPS && isGlassOrIceCube(id)) {
#endif
                int entered = axis.x != 0.0 ? 0 : (axis.y != 0.0 ? 1 : 2);
                if (glassEdgeBlocks(cell, stepDir, entered, tMax, originVoxel, dir, tEnter, tLeave)) return false;
            }
            transmittance *= voxelRayCellVisibility(cell, id, originVoxel, dir, rdInv, stepDir, tEnter, tLeave, flags);
#else
            transmittance *= voxelRayCellVisibility(cell, id, originVoxel, dir, rdInv, stepDir, tEnter, min(minOf(tMax), maxDist), flags);
#endif
#ifndef TRACE_GI_GLASS
            if (maxOf(transmittance) < TRACE_MIN_TRANSMITTANCE) return false;
#endif
        }
#endif
    }
    return false;
}

#if RAY_WATER_SHAPE_FACES && defined TRACE_WATER_PLANT_FACE
bool traceVoxelRay(vec3 originVoxel, vec3 dir, float maxDist, out vec3 hitVoxel, out vec3 hitNormal, out int hitBlockId) {
    ivec3 cell;
    uint plantFaceColorSky;
    TranslucentSpan glassSpan;
    return traceWaterVoxelRay(originVoxel, dir, maxDist, false, hitVoxel, hitNormal, hitBlockId, cell, plantFaceColorSky, glassSpan);
}
#endif

#ifdef TRACE_VOXEL_RAY_VISIBILITY
// flags=0 の薄いラッパーでも水のリンク結果が変わるため、出射を求めるパスだけに透過版を持たせる
#ifdef TRACE_GI_GLASS
// GI は当たりが無くても空の光を着色する。照り返しと空に同じレイの透過率を渡す
vec3 giRayTint = vec3(1.0);
#endif
bool traceVoxelRay(vec3 originVoxel, vec3 dir, float maxDist, out vec3 hitVoxel, out vec3 hitNormal, out int hitBlockId) {
#ifdef TRACE_GI_GLASS
    return traceVoxelRayWithVisibility(originVoxel, dir, maxDist, TRACE_TINT, giRayTint, hitVoxel, hitNormal, hitBlockId);
#else
    vec3 transmittance;
    return traceVoxelRayWithVisibility(originVoxel, dir, maxDist, 0u, transmittance, hitVoxel, hitNormal, hitBlockId);
#endif
}
#elif defined TRACE_EMISSIVE_REFLECTION && (REFLECTIONS >= 2 || RAY_BLOCK_REFLECTIONS >= 2)
bool traceVoxelRay(vec3 originVoxel, vec3 dir, float maxDist, out vec3 hitVoxel, out vec3 hitNormal, out int hitBlockId) {
    uint hitPart;
    return traceReflectionVoxelRay(originVoxel, dir, maxDist, false, hitPart, hitVoxel, hitNormal, hitBlockId);
}
#endif

#if VOXEL_RAY_LOD_MODE > 0
/*
 * 遠い着色点の光源の影 (VOXEL_RAY_LOD_MODE) はフルも LOD も別の関数を持たない。deferred1 が traceVisibility のフラグを外して、
 * 中の段はエンティティ、遠い段は形・色付けも省く (2 つ目の DDA を inline するとレイの経路のレジスタが増えた)
 */
// LOD の時、近い着色点の GI のレイを細かいセルで辿る長さ (ブロック、VOXEL_RAY_LOD_GI_FINE)。その先は粗いセル
const float VOXEL_LOD_GI_FINE_DISTANCE = float(VOXEL_RAY_LOD_GI_FINE);

/*
 * ボクセル GI のレイ (VOXEL_RAY_LOD_MODE)。近い着色点は traceVoxelRay と同じ結果
 * フル: traceVoxelRay のまま (遠い着色点はレイの本数だけ減る)
 * LOD: 遠い着色点は始点から、近い着色点は VOXEL_RAY_LOD_GI_FINE ブロックより先を粗いセルで辿る。粗いセルの当たりも形は見ない
 */
bool traceVoxelRayLod(vec3 originVoxel, vec3 dir, float maxDist, int tier, float lodOffset, out vec3 hitVoxel, out vec3 hitNormal, out int hitBlockId) {
    hitVoxel = originVoxel;
    hitNormal = vec3(0.0, 1.0, 0.0);
    hitBlockId = 0;
#if VOXEL_RAY_LOD_MODE == 2
#ifdef TRACE_GI_GLASS
    giRayTint = vec3(1.0);
#endif
    float fine = tier == 0 ? min(maxDist, VOXEL_LOD_GI_FINE_DISTANCE) : 0.0;
    if (fine > 0.0 && traceVoxelRay(originVoxel, dir, fine, hitVoxel, hitNormal, hitBlockId)) return true;
    if (fine >= maxDist) return false;
    dir = normalize(dir);
    // 近い着色点は細かく辿った後なので始点の段 1 は要らない
    float ends = tier == 0 ? 0.0 : VOXEL_LOD_END_CELLS * float(1 << VOXEL_RAY_LOD_LEVELS);
    vec3 n;
    float t = traceVoxelLod(originVoxel, dir, fine, maxDist, lodOffset, ends, 1e9, ivec3(floor(originVoxel)), ivec3(-1 << 20),
                            min(int(maxDist * TRACE_STEPS_PER_BLOCK) + 2, TRACE_STEPS_CAP), n);
    if (t < 0.0) return false;
    // 始点のセルの中で当たった時は入った面が無いので、レイの主軸の面にする
    if (dot(n, n) < 0.5) {
        vec3 a = abs(dir);
        n = a.x >= a.y && a.x >= a.z ? vec3(-sign(dir.x), 0.0, 0.0) : (a.y >= a.z ? vec3(0.0, -sign(dir.y), 0.0) : vec3(0.0, 0.0, -sign(dir.z)));
    }
    hitVoxel = originVoxel + dir * t;
    hitNormal = n;
    hitBlockId = fetchVoxelLodHitBlock(hitVoxel, n);
    return true;
#else
    return traceVoxelRay(originVoxel, dir, maxDist, hitVoxel, hitNormal, hitBlockId);
#endif
}
#endif

#if VOXEL_RAY_LOD_MODE > 0 || VOXEL_FAR_RANGE > 0
#if VOXEL_RAY_LOD_MODE > 0
// GI の距離 LOD の段 (gi_raw.csh が着色点ごとに決める)
int giVoxelLodTier = 0;
float giVoxelLodOffset = 0.0;
#endif

/*
 * ボクセル GI のレイ。細かい窓の中は traceVoxelRay (VOXEL_RAY_LOD_MODE では traceVoxelRayLod)、
 * 窓を出た所と窓の外の着色点は窓の外のボクセル (lib/light/voxel_far.glsl) で続ける。窓の外の当たりは ID が分からないので 1 (未登録の固体)
 */
bool traceVoxelRayGi(vec3 originVoxel, vec3 dir, float maxDist, out vec3 hitVoxel, out vec3 hitNormal, out int hitBlockId) {
#if VOXEL_FAR_RANGE > 0
#ifdef TRACE_GI_GLASS
    giRayTint = vec3(1.0);
#endif
    bool inFine = isInVoxelVolume(originVoxel);
    if (inFine) {
#endif
#if VOXEL_RAY_LOD_MODE > 0
        if (traceVoxelRayLod(originVoxel, dir, maxDist, giVoxelLodTier, giVoxelLodOffset, hitVoxel, hitNormal, hitBlockId)) return true;
#else
        if (traceVoxelRay(originVoxel, dir, maxDist, hitVoxel, hitNormal, hitBlockId)) return true;
#endif
#if VOXEL_FAR_RANGE > 0
    }
    hitVoxel = originVoxel;
    hitNormal = vec3(0.0, 1.0, 0.0);
    hitBlockId = 0;
    dir = normalize(dir);
    // 窓の外の着色点は始点のセル (床のすぐ上の空気か、床そのもの) を判定しない
    float t0 = inFine ? voxelVolumeExitT(originVoxel, dir) : 0.0;
    if (t0 >= maxDist) return false;
    ivec3 skip = inFine ? ivec3(-1 << 20) : ivec3(floor(originVoxel));
    vec3 n;
    float t = traceVoxelFar(originVoxel, dir, t0, maxDist, skip, skip, int((maxDist - t0) * 1.75) + 3, n);
    if (t < 0.0) return false;
    if (dot(n, n) < 0.5) {
        vec3 a = abs(dir);
        n = a.x >= a.y && a.x >= a.z ? vec3(-sign(dir.x), 0.0, 0.0) : (a.y >= a.z ? vec3(0.0, -sign(dir.y), 0.0) : vec3(0.0, 0.0, -sign(dir.z)));
    }
    hitVoxel = originVoxel + dir * t;
    hitNormal = n;
    ivec3 hitCell = ivec3(floor(hitVoxel - n * 0.5));
    hitBlockId = isInVoxelVolume(hitCell) ? fetchVoxelBlockId(hitCell) : 1;
    return true;
#else
    return false;
#endif
}
#endif

/*
 * 空を遮るものがあるかだけを見るレイ (GI_VANILLA_SKYLIGHT が OFF の空のレイ)。当たりの点・法線・ID は返さない
 * 細かい窓を出た所と窓の外の着色点は、窓の外のボクセルで続ける。細かい窓だけで辿ると、窓の外の着色点のレイは 1 歩目で窓を出て
 * 空が見えた扱いになり、範囲の重みが 1 の窓の外で空が全部開いた
 */
bool traceVoxelSkyRay(vec3 originVoxel, vec3 dir, float maxDist) {
    vec3 hitVoxel, hitNormal;
    int hitBlock;
#if VOXEL_FAR_RANGE > 0
#ifdef TRACE_GI_GLASS
    giRayTint = vec3(1.0);
#endif
    bool inFine = isInVoxelVolume(originVoxel);
    if (inFine && traceVoxelRay(originVoxel, dir, maxDist, hitVoxel, hitNormal, hitBlock)) return true;
    dir = normalize(dir);
    float t0 = inFine ? voxelVolumeExitT(originVoxel, dir) : 0.0;
    if (t0 >= maxDist) return false;
    ivec3 skip = inFine ? ivec3(-1 << 20) : ivec3(floor(originVoxel));
    vec3 n;
    return traceVoxelFar(originVoxel, dir, t0, maxDist, skip, skip, int((maxDist - t0) * 1.75) + 3, n) >= 0.0;
#else
    return traceVoxelRay(originVoxel, dir, maxDist, hitVoxel, hitNormal, hitBlock);
#endif
}

#ifdef GI_SKY_RAY_COARSE
// 空の区間の粗いセル (ブロック)。細かい窓は LOD の段 2 の印の 4 ブロックの立方体、窓の外は窓の外のボクセルの 1 texel
const vec3 SKY_COARSE_FINE_CELL = vec3(4.0);
const vec3 SKY_COARSE_FAR_CELL = vec3(4.0, 2.0, 4.0);
// 区間の始まりのセルを決める点を、境目 (窓の面) からレイの先へずらす量 (ブロック)
const float SKY_COARSE_EPS = 1e-3;

#if VOXEL_FAR_RANGE > 0
/*
 * 窓の外の 0 でない texel (4x2x4、窓の外のセルの座標で角 base) の中を区間 [t0, t1] で 1 ブロックずつ辿り、bit の立つセルに入れば true
 * texel 丸ごとで遮ると、窓の外の谷の底で壁の入った texel が谷の幅を削り、空の見える割合が細かいトレースより 11% 暗くなった
 * 範囲の縁の texel は巻き戻した反対側のセルの bit も持つので、セルごとに範囲を見る
 */
bool traceSkyFarTexelBits(uint m, vec3 o, vec3 dir, vec3 rdInv, ivec3 stepDir, ivec3 base, float t0, float t1) {
    ivec3 hi = base + ivec3(3, 1, 3);
    ivec3 c = clamp(ivec3(floor(o + dir * (t0 + SKY_COARSE_EPS))), base, hi);
    vec3 tMax = (vec3(c) + vec3(greaterThan(stepDir, ivec3(0))) - o) * rdInv;
    vec3 tDelta = abs(rdInv);
    // texel の中で通るセルは最大 4 + 2 + 4 - 2 = 8 個
    for (int k = 0; k < 8; k++) {
        if ((m & voxelFarBit(c)) != 0u && isInVoxelFarGrid(c)) return true;
        float tn = minOf(tMax);
        if (tn >= t1) return false;
        if (tMax.x == tn) { c.x += stepDir.x; tMax.x += tDelta.x; }
        else if (tMax.y == tn) { c.y += stepDir.y; tMax.y += tDelta.y; }
        else { c.z += stepDir.z; tMax.z += tDelta.z; }
        if (any(lessThan(c, base)) || any(greaterThan(c, hi))) return false;
    }
    return false;
}
#endif

/*
 * 区間 [tStart, tEnd] を粗いセルの DDA で辿り、中に遮るブロックが 1 つでもあるセルに入ったら true (保守側)
 * far: 窓の外のボクセルの texel で辿る (o は窓の外のセルの座標)。そうでなければ細かい窓の段 2 の印 (o は細かい窓の座標 + voxelLodAlign)
 * どちらも粗いセルの区切りはワールドの格子にそろう (カメラが動いても同じ所で区切る)
 * 歩ごとの判定は texel が 0 でないかだけで、0 でないセルだけ中 (細かい窓は 2 ブロックの子、窓の外は 1 ブロックの bit) を辿る。
 * 空の塊を飛ばす形 (lib/light/voxel_far.glsl traceVoxelFar のコメント) と違い、空のセルの中は辿らない
 */
bool traceSkyCoarseSegment(vec3 o, vec3 dir, float tStart, float tEnd, bool far) {
    vec3 size = far ? SKY_COARSE_FAR_CELL : SKY_COARSE_FINE_CELL;
    ivec3 q = ivec3(floor((o + dir * (tStart + SKY_COARSE_EPS)) / size));
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = size / max(abs(dir), vec3(1e-7));
    vec3 rdInv = vec3(stepDir) / max(abs(dir), vec3(1e-7));
    vec3 tMax = ((vec3(q) + vec3(greaterThan(stepDir, ivec3(0)))) * size - o) * rdInv;
    // そろえた格子は窓・範囲から最大 1 セルはみ出す
    ivec3 limit = (ivec3(VOXEL_SIZE) >> 2) + 2;
    ivec3 align = voxelLodAlign();
#if VOXEL_FAR_RANGE > 0
    if (far) limit = ivec3((VOXEL_FAR_SIZE >> 2) + 1, (voxelFarHeight() + 1) >> 1, (VOXEL_FAR_SIZE >> 2) + 1);
#endif
    int maxSteps = int((tEnd - tStart) * dot(abs(dir), 1.0 / size)) + 4;
    float t = tStart;
    for (int i = 0; i < maxSteps && t < tEnd; i++) {
        if (any(lessThan(q, ivec3(0))) || any(greaterThanEqual(q, limit))) return false;
        ivec3 lodTexel = voxelLodTexel((q << 2) - align, 2);
#if VOXEL_FAR_RANGE > 0
        ivec3 farBase = q * ivec3(4, 2, 4);
        uint m = far ? texelFetch(voxelFarSampler, voxelFarTexel(farBase), 0).r
                     : (isInVoxelVolume(lodTexel) ? (texelFetch(voxelEntitySampler, lodTexel, 0).r >> VOXEL_LOD_SHIFT) & 0xFFu : 0u);
#else
        uint m = isInVoxelVolume(lodTexel) ? (texelFetch(voxelEntitySampler, lodTexel, 0).r >> VOXEL_LOD_SHIFT) & 0xFFu : 0u;
#endif
        float tNext = minOf(tMax);
        /*
         * 細かい窓は 4 ブロックの中の 2 ブロックの子 8 個まで見る。4 ブロックのセルを丸ごと遮ると、幅 12 の谷の底で
         * 壁の入ったセルが谷の幅を削り、空の見える割合が細かいトレースより 15% 暗くなった
         */
        if (m != 0u) {
#if VOXEL_FAR_RANGE > 0
            if (far) {
                if (traceSkyFarTexelBits(m, o, dir, rdInv, stepDir, farBase, t, min(tNext, tEnd))) return true;
            } else
#endif
            {
                vec3 hn;
                if (traceVoxelLodChildren(m & 0xFFu, (o - vec3(q << 2)) / size, dir, rdInv, stepDir, t / size.x, min(tNext, tEnd) / size.x, vec3(0.0), hn) >= 0.0) return true;
            }
        }
        t = tNext;
        if (tMax.x == t) { q.x += stepDir.x; tMax.x += tDelta.x; }
        else if (tMax.y == t) { q.y += stepDir.y; tMax.y += tDelta.y; }
        else { q.z += stepDir.z; tMax.z += tDelta.z; }
    }
    return false;
}

/*
 * GI_MODE 3 の空のレイの、照り返しが届く距離より先 [tStart, tEnd] (細かいトレースで何にも当たらなかった残り)。空を遮るものがあれば true
 * 細かく辿ると空の長さ 128 で極限が 20 ms 近く重くなった。照り返しを返さない区間なので、粗いセルの「中に何かある」で遮る
 * 区間の始まりのセルは細かく辿った所も含むので、境目の壁は抜けない
 * 窓の外の着色点のレイは窓へ入ってまた出ることがあるので、窓の外 -> 細かい窓 -> 窓の外の 3 区間を順に辿る
 */
bool traceVoxelSkyCoarse(vec3 originVoxel, vec3 dir, float tStart, float tEnd) {
    dir = normalize(dir);
    // 細かい窓 [0, VOXEL_SIZE] に入る t と出る t
    vec3 inv = 1.0 / mix(dir, vec3(1e-7), lessThan(abs(dir), vec3(1e-7)));
    vec3 t0 = (vec3(0.0) - originVoxel) * inv;
    vec3 t1 = (vec3(VOXEL_SIZE) - originVoxel) * inv;
    float tIn = maxOf(min(t0, t1));
    float tOut = minOf(max(t0, t1));
    if (tIn >= tOut) { tIn = tEnd; tOut = tEnd; }
#if VOXEL_FAR_RANGE > 0
    vec3 fineO = originVoxel + vec3(voxelLodAlign());
    vec3 farO = originVoxel + vec3(voxelFarCell(ivec3(0)));
    for (int k = 0; k < 3; k++) {
        float a = k == 0 ? tStart : max(tStart, k == 1 ? tIn : tOut);
        float b = k == 0 ? min(tEnd, tIn) : (k == 1 ? min(tEnd, tOut) : tEnd);
        if (a >= b) continue;
        if (traceSkyCoarseSegment(k == 1 ? fineO : farO, dir, a, b, k != 1)) return true;
    }
    return false;
#else
    float a = max(tStart, tIn);
    float b = min(tEnd, tOut);
    return a < b && traceSkyCoarseSegment(originVoxel + vec3(voxelLodAlign()), dir, a, b, false);
#endif
}
#endif

/*
 * 画面空間の接触影 (深度バッファのレイマーチ)。1 = 遮蔽なし
 * ボクセルに入らない細部 (手・小さいエンティティ・植物・ランタンの鎖等) を補う
 * depthtex1 (半透明を含まない) を使うので、deferred でも gbuffers_water でも同じ結果になる
 * 手 (手持ちアイテム) の深度は遮蔽物として扱わない (手持ち光源そのものを持っているため)
 * steps は指数的に伸ばす (近くほど細かく)。thickness より奥にある物は遮蔽物とみなさない
 */
const float LIGHT_CONTACT_THICKNESS = 0.35;     // 遮蔽物の厚みの想定 (ブロック, 距離に比例して増やす)
const float LIGHT_CONTACT_THICKNESS_DIST = 0.02;
const float LIGHT_CONTACT_MIN_LENGTH = 0.05;
const float LIGHT_CONTACT_OFFSET = 0.01;      // 開始点の押し出し (ブロック)。距離に比例した分を足す
const float LIGHT_CONTACT_OFFSET_DIST = 0.003;
const float LIGHT_CONTACT_BIAS = 0.02;        // 自己遮蔽を避ける深度の差の最小値。距離に比例した分を足す
const float LIGHT_CONTACT_BIAS_DIST = 0.002;
const float LIGHT_CONTACT_FADE_START = 0.75;

float lightContactShadow(vec3 playerPos, vec3 geoNormal, vec3 toLight, float maxDist, int steps, float dither) {
    if (maxDist <= LIGHT_CONTACT_MIN_LENGTH) return 1.0;
    vec3 startView = playerToView(playerPos);
    float startDist = -startView.z;
    // 遠いほど深度の精度が落ちるので押し出しを増やす
    startView += playerToViewDir(geoNormal) * (LIGHT_CONTACT_OFFSET + LIGHT_CONTACT_OFFSET_DIST * startDist);
    vec3 dirView = playerToViewDir(toLight);
    float rayLen = maxDist;
    // near 面の手前で止める (カメラに向かうレイ)
    if (dirView.z > 1e-4) rayLen = min(rayLen, (-near * 2.0 - startView.z) / dirView.z);
    if (rayLen <= 0.0) return 1.0;

    vec2 screenSize = viewSize();
    for (int i = 0; i < steps; i++) {
        float x = (float(i) + dither) / float(steps);
        float t = rayLen * x * x;
        vec3 p = startView + dirView * t;
        vec3 sp = viewToScreen(p);
        if (any(lessThan(sp.xy, vec2(0.0))) || any(greaterThanEqual(sp.xy, vec2(1.0)))) break;
        float d = texelFetch(depthtex1, ivec2(sp.xy * screenSize), 0).r;
        if (isHandDepth(d) || d >= 1.0) continue;
        float sceneDist = -screenToView(vec3(sp.xy, d)).z;
        float rayDist = -p.z;
        float diff = rayDist - sceneDist;
        float bias = LIGHT_CONTACT_BIAS + LIGHT_CONTACT_BIAS_DIST * rayDist;
        float thickness = LIGHT_CONTACT_THICKNESS + LIGHT_CONTACT_THICKNESS_DIST * rayDist;
        if (diff > bias && diff < thickness) {
            // レイの終わり近くの遮蔽は弱めて、打ち切り位置の境界を目立たなくする
            return smoothstep(LIGHT_CONTACT_FADE_START, 1.0, x);
        }
    }
    return 1.0;
}

#endif
