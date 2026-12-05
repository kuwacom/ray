#ifndef SURFACE_CAUSTIC_DEPOSIT_GLSL
#define SURFACE_CAUSTIC_DEPOSIT_GLSL

//@include "/lib/common/color.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/surface/caustic_footprint.glsl"
//@include "/lib/surface/caustic_lod.glsl"
//@include "/lib/surface/reflector_caustic.glsl"
//@include "/lib/surface/reflector_light.glsl"

#if defined CAUSTIC_TILE_BUFFER && (!defined CAUSTIC_WATER_WRITER || defined WATER_REFLECT_BUFFER)
#if defined CAUSTIC_REFLECTOR_WRITER && (REFLECTOR_METAL_PATTERN_BLUR != 100 || REFLECTOR_GEM_PATTERN_BLUR != 100)
#define CAUSTIC_MATERIAL_BLUR
#define CAUSTIC_BLUR_PARAM , float materialBlur
#define CAUSTIC_BLUR_ARG(kind) , ((kind) == REFLECTOR_KIND_METAL ? 0.01 * float(REFLECTOR_METAL_PATTERN_BLUR) : ((kind) == REFLECTOR_KIND_GEM ? 0.01 * float(REFLECTOR_GEM_PATTERN_BLUR) : 1.0))
#else
#define CAUSTIC_BLUR_PARAM
#define CAUSTIC_BLUR_ARG(kind)
#endif
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
#define CAUSTIC_LOD_PARAM , int lodLevel
#define CAUSTIC_LOD_ARG , lodLevel
#else
#define CAUSTIC_LOD_PARAM
#define CAUSTIC_LOD_ARG
#endif

// 隣のセルで補間するときにだけビンをまたぐので、面に沿った端のセルでは隣のビンにも印を付ける
void markCausticTile(ivec3 cell, int axis) {
    ivec3 pad = ivec3(notEqual(ivec3(0, 1, 2), ivec3(axis)));
    ivec3 first = max(cell - pad, ivec3(0)) / REFLECTOR_NEAR_BIN;
    ivec3 last = min((cell + pad) / REFLECTOR_NEAR_BIN, REFLECTOR_NEAR_GRID - 1);
    for (int z = first.z; z <= last.z; z++) {
        for (int y = first.y; y <= last.y; y++) {
            for (int x = first.x; x <= last.x; x++) {
                int word = REFLECTOR_NEAR_SET + reflectorNearWord(ivec3(x, y, z));
                atomicOr(lightBins.reflectorNearBits[word], 1u << uint(x & 31));
            }
        }
    }
}

// 受ける面の枠を探し、無ければ空きを取る。取れなければ -1
#ifdef CAUSTIC_WATER_WRITER
const uint CAUSTIC_WATER_REJECTED = 1u << 31u;
#define CAUSTIC_WATER_PLANE_PARAM , int plane
#define CAUSTIC_WATER_PLANE_ARG , plane
#else
#define CAUSTIC_WATER_PLANE_PARAM
#define CAUSTIC_WATER_PLANE_ARG
#endif
int causticClaim(ivec3 cell, int axis, bool positive CAUSTIC_WATER_PLANE_PARAM) {
    if (!isInVoxelVolume(cell)) return -1;
#ifdef CAUSTIC_WATER_WRITER
    uint key = waterCausticKey(cell, axis, positive, plane);
#else
    uint key = reflectorCausticKey(cell, axis, positive);
#endif
    uint h = reflectorCausticHash(key);
    for (int i = 0; i < REFLECTOR_CAUSTIC_SLOTS; i++) {
        int base = int((h + uint(i)) & uint(REFLECTOR_CAUSTIC_SLOTS - 1)) * REFLECTOR_CAUSTIC_STRIDE;
#ifdef CAUSTIC_WATER_WRITER
        uint found = atomicAdd(lightBinsTiles.causticTiles[base], 0u);
        if (found == key) return base;
        if (found == (key | CAUSTIC_WATER_REJECTED)) return -1;
        if (found != 0u) continue;
        // 既にある面には重ね、新規の面だけ半分を上限にする
        if (atomicAdd(lightBins.waterReflectList[WATER_REFLECT_CLAIMS], 0u) >= uint(REFLECTOR_CAUSTIC_SLOTS / 2)) {
            found = atomicAdd(lightBinsTiles.causticTiles[base], 0u);
            if (found == key) return base;
            if (found == (key | CAUSTIC_WATER_REJECTED)) return -1;
            if (found != 0u) continue;
            atomicOr(lightBins.waterReflectList[WATER_REFLECT_OVERFLOW], 1u);
            return -1;
        }
#endif
        uint prev = atomicCompSwap(lightBinsTiles.causticTiles[base], 0u, key);
#ifdef CAUSTIC_WATER_WRITER
        // 同じ面への光子まで仮予約に数えると、枠が余っていても光子が競合順で欠ける
        if (prev == (key | CAUSTIC_WATER_REJECTED)) return -1;
        if (prev == 0u && atomicAdd(lightBins.waterReflectList[WATER_REFLECT_CLAIMS], 1u) >= uint(REFLECTOR_CAUSTIC_SLOTS / 2)) {
            // 先に積んだ並行スレッドがいても、このキーは読む側に一致せず、探索の連鎖だけを保つ
            atomicOr(lightBinsTiles.causticTiles[base], CAUSTIC_WATER_REJECTED);
            atomicAdd(lightBins.waterReflectList[WATER_REFLECT_CLAIMS], -1u);
            atomicOr(lightBins.waterReflectList[WATER_REFLECT_OVERFLOW], 1u);
            return -1;
        }
#endif
        if (prev == 0u) markCausticTile(cell, axis);
        if (prev == 0u || prev == key) return base;
    }
#ifdef CAUSTIC_WATER_WRITER
    atomicOr(lightBins.waterReflectList[WATER_REFLECT_OVERFLOW], 1u);
#else
    atomicOr(lightBins.causticList[REFLECTOR_CAUSTIC_OVERFLOW], 1u);
#endif
    return -1;
}

#if defined REFLECTOR_CAUSTIC_PAGES && !defined CAUSTIC_PUDDLE_WRITER
int causticClaimPage(uint key) {
    for (int i = 0; i < REFLECTOR_CAUSTIC_PAGE_PROBES; i++) {
        uint slot = reflectorCausticPageSlot(key, i);
        uint prev = atomicCompSwap(lightBinsTiles.causticTiles[uint(REFLECTOR_CAUSTIC_PAGE_KEYS) + slot], 0u, key);
        if (prev == 0u || prev == key) return reflectorCausticPageData(slot);
    }
    return -1;
}
#endif

/*
 * 受ける面の点 hv (法線 hn) に光子 e (面照度 x 面積 x 露出) を積む。xu / xv: 隣の光子の同じ面の上の位置
 * 足跡がタイルの外へ出た分は、同じ平面の露出したとなりのセルへ。鏡面用の方向は光が届く各タイルに残す
 */
void causticDeposit(vec3 hv, vec3 hn, int axis CAUSTIC_WATER_PLANE_PARAM, vec3 xu, vec3 xv, vec3 e, vec3 toLight, float discWidth, uint photonSeed CAUSTIC_BLUR_PARAM CAUSTIC_LOD_PARAM) {
    bool positive = hn[axis] > 0.0;
    ivec3 cell = ivec3(floor(hv - hn * REFLECTOR_CAUSTIC_INSET));
    int ua = (axis + 1) % 3;
    int va = (axis + 2) % 3;
    vec2 hit = vec2(hv[ua], hv[va]);
    vec2 slope = vec2(toLight[ua], toLight[va]) / max(abs(toLight[axis]), REFLECTOR_MIN_COS);
#ifdef CAUSTIC_MATERIAL_BLUR
    // 隣の着地点の差だけを伸縮する。光源自体の見かけの幅は残し、正規化した足跡で同じ光束を積む
    vec2 du = (vec2(xu[ua], xu[va]) - hit) * materialBlur;
    vec2 dv = (vec2(xv[ua], xv[va]) - hit) * materialBlur;
    CausticFootprint footprint = causticFootprint(du, dv, slope, discWidth);
#else
    CausticFootprint footprint = causticFootprint(vec2(xu[ua], xu[va]) - hit, vec2(xv[ua], xv[va]) - hit, slope, discWidth);
#endif
    float width = maxOf(footprint.width);
    bool coarse = width * 16.0 > CAUSTIC_FINE_MAX;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0 && !defined CAUSTIC_PUDDLE_WRITER
    int maxSize = REFLECTOR_CAUSTIC_TOP_PAGES * REFLECTOR_CAUSTIC_PAGE_SIDE;
    #ifdef CAUSTIC_WATER_WRITER
    maxSize = min(maxSize, 64);
    #endif
    maxSize = causticLodResolution(maxSize, lodLevel);
    coarse = coarse || maxSize < 16;
#endif
    int size = coarse ? 4 : 16;
    int offset = coarse ? REFLECTOR_CAUSTIC_COARSE : REFLECTOR_CAUSTIC_HEAD;
#if defined REFLECTOR_CAUSTIC_PAGES && !defined CAUSTIC_PUDDLE_WRITER
    for (int pages = REFLECTOR_CAUSTIC_TOP_PAGES; pages > 1; pages /= 4) {
        int level = pages * REFLECTOR_CAUSTIC_PAGE_SIDE;
#if REFLECTOR_CAUSTIC_LOD_LEVELS > 0
        if (level > maxSize) continue;
#elif defined CAUSTIC_WATER_WRITER
        // 円盤と波が網目を広げるので水は 64 より細かいページを要らない
        if (level > 64) continue;
#endif
        if (width * float(level) > CAUSTIC_SPLAT_MAX) continue;
        size = level;
        break;
    }
#endif
    CausticRaster raster = causticRaster(footprint, hit - vec2(cell[ua], cell[va]), float(size));
    // マスの面積 (1/size^2 ブロック^2) で割って照度に
    float fixedScale = REFLECTOR_CAUSTIC_FIXED;
#ifdef REFLECTOR_CAUSTIC_PAGES
    fixedScale /= reflectorCausticFineScale(size);
#endif
    vec3 add = min(e * (float(size * size) * fixedScale), vec3(REFLECTOR_CAUSTIC_ADD_MAX));
    float rounding = 0.5;
    #if REFLECTOR_CAUSTIC_PHOTONS > 64 || defined CAUSTIC_WATER_WRITER || REFLECTOR_CAUSTIC_LOD_LEVELS > 0
    // 光子を増やすと 1 本の光束が刻み未満になる。時間で変わらない丸めで暗い光も保つ
    rounding = float(photonSeed >> 8u) * (1.0 / 16777216.0);
    #endif
    if (maxOf(add) + rounding < 1.0) return;
    float directionWeight = luminance(e) * (256.0 * REFLECTOR_CAUSTIC_FIXED);
    vec2 lo = raster.center - 0.5 * raster.width;
    vec2 hi = raster.center + 0.5 * raster.width;
    ivec2 i0 = ivec2(floor(lo));
    ivec2 i1 = ivec2(ceil(hi)) - 1;
    ivec2 t0 = ivec2(floor(vec2(i0) / float(size)));
    ivec2 t1 = ivec2(floor(vec2(i1) / float(size)));
    uvec2 oct = uvec2(octEncode(toLight) * 255.0 + 0.5);
#if defined CAUSTIC_WATER_WRITER && !defined CAUSTIC_PUDDLE_WRITER
    // 水面は二重ループを残す。平坦化するとゲームのプールの描画が遅くなった
    for (int ty = t0.y; ty <= t1.y; ty++) {
        for (int tx = t0.x; tx <= t1.x; tx++) {
            ivec2 tile = ivec2(tx, ty);
#else
    // x を先に進めてタイルを取る順を保ち、足跡の処理を二重ループに入れない
    for (ivec2 tile = t0; tile.x <= t1.x && tile.y <= t1.y;
         tile = tile.x < t1.x ? tile + ivec2(1, 0) : ivec2(t0.x, tile.y + 1)) {
#endif
        ivec3 tc = cell;
#if defined CAUSTIC_WATER_WRITER && !defined CAUSTIC_PUDDLE_WRITER
        tc[ua] += tx;
        tc[va] += ty;
#else
        tc[ua] += tile.x;
        tc[va] += tile.y;
#endif
        bool samePlane = tile == ivec2(0);
        if (!samePlane) {
            int id = reflectorBlockId(tc);
#if defined CAUSTIC_WATER_WRITER && (defined WATER_REFLECT_SUN || defined WATER_REFLECT_LAMPS)
            if (plane != 0) samePlane = waterCausticPartial(id);
            else
#endif
            samePlane = reflectorCausticFullBlock(id) && !reflectorCausticFullBlock(reflectorBlockId(tc + ivec3(hn)));
        }
        if (!samePlane) continue;
        ivec2 start = tile * size;
        vec2 a = max(lo, vec2(start));
        vec2 b = min(hi, vec2(start + size));
        float share = 1.0;
        if (t0 != t1) {
            CausticRow tileRow = causticRow(raster, vec2(a.y, b.y));
            share = (tileRow.y.y - tileRow.y.x) * (causticRowCdf(tileRow, b.x) - causticRowCdf(tileRow, a.x));
            if (share <= 0.0) continue;
        }
        int base = causticClaim(tc, axis, positive CAUSTIC_WATER_PLANE_ARG);
        if (base < 0) continue;
        uint lum = uint(clamp(directionWeight * share, 1.0, 65535.0));
        atomicMax(lightBinsTiles.causticTiles[base + 1], (lum << 16u) | (oct.y << 8u) | oct.x);
        int tileSize = size;
        vec2 al = a - vec2(start);
        vec2 bl = b - vec2(start);
        CausticRaster localRaster = raster;
        localRaster.center -= vec2(start);
        vec3 amount = add;
#if defined REFLECTOR_CAUSTIC_PAGES && !defined CAUSTIC_PUDDLE_WRITER
        ivec4 pages = ivec4(-1);
        ivec2 page0 = ivec2(al) / REFLECTOR_CAUSTIC_PAGE_SIDE;
        if (size > REFLECTOR_CAUSTIC_PAGE_SIDE) {
            ivec2 page1 = (ivec2(ceil(bl)) - 1) / REFLECTOR_CAUSTIC_PAGE_SIDE;
            bool fine = true;
            for (int p = 0; p < 4; p++) {
                ivec2 page = page0 + ivec2(p & 1, p >> 1);
                if (any(greaterThan(page, page1))) continue;
                pages[p] = causticClaimPage(reflectorCausticPageKey(base, size, page));
                fine = fine && pages[p] >= 0;
            }
            if (fine) {
                atomicOr(lightBinsTiles.causticTiles[base + REFLECTOR_CAUSTIC_FINE_MASK], 1u << uint(reflectorCausticPageLevel(size)));
            } else {
                // ページ不足時はこの面にかかる足跡を丸ごと粗く積む。半分だけ足したり二重に足したりしない
                tileSize = REFLECTOR_CAUSTIC_PAGE_SIDE;
                float scale = float(tileSize) / float(size);
                al *= scale;
                bl *= scale;
                localRaster.center *= scale;
                localRaster.width *= scale;
                localRaster.shear *= scale;
                localRaster.span *= scale;
                amount = min(e * (float(tileSize * tileSize) * REFLECTOR_CAUSTIC_FIXED), vec3(REFLECTOR_CAUSTIC_ADD_MAX));
            }
        }
#endif
        ivec2 first = ivec2(floor(al));
        ivec2 last = ivec2(ceil(bl)) - 1;
        for (int j = first.y; j <= last.y; j++) {
            CausticRow row = causticRow(localRaster, vec2(j, j + 1));
            int left = max(first.x, int(floor(row.center - row.halfWidth)));
            int right = min(last.x, int(ceil(row.center + row.halfWidth)) - 1);
            uvec3 prev = causticPrefix(row, float(left), amount, rounding);
            for (int i = left; i <= right; i++) {
                uvec3 next = causticPrefix(row, float(i + 1), amount, rounding);
                uvec3 v = next - prev;
                prev = next;
                int idx = base + offset + (j * tileSize + i) * 3;
#if defined REFLECTOR_CAUSTIC_PAGES && !defined CAUSTIC_PUDDLE_WRITER
                if (tileSize > REFLECTOR_CAUSTIC_PAGE_SIDE) {
                    ivec2 t = ivec2(i, j);
                    ivec2 p = t / REFLECTOR_CAUSTIC_PAGE_SIDE - page0;
                    t %= REFLECTOR_CAUSTIC_PAGE_SIDE;
                    idx = pages[p.x + 2 * p.y] + (t.y * REFLECTOR_CAUSTIC_PAGE_SIDE + t.x) * 3;
                }
#endif
                if (v.r > 0u) atomicAdd(lightBinsTiles.causticTiles[idx], v.r);
                if (v.g > 0u) atomicAdd(lightBinsTiles.causticTiles[idx + 1], v.g);
                if (v.b > 0u) atomicAdd(lightBinsTiles.causticTiles[idx + 2], v.b);
            }
        }
#if defined CAUSTIC_WATER_WRITER && !defined CAUSTIC_PUDDLE_WRITER
        }
#endif
    }
}

#endif

#endif
