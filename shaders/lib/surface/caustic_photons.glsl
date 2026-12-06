#ifndef SURFACE_CAUSTIC_PHOTONS_GLSL
#define SURFACE_CAUSTIC_PHOTONS_GLSL

//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/surface/caustic_footprint.glsl"
//@include "/lib/surface/caustic_source.glsl"
//@include "/lib/surface/glass_caustic.glsl"
//@include "/lib/surface/reflector_caustic.glsl"

#ifdef GLASS_CAUSTIC
// 積み込みの符号と書き先は金属と別にし、足跡だけを共有する (積み込みまで共通にすると NVIDIA の生成コードが変わる)
int causticLitFace(vec3 L, int litIndex, bool directional) {
    // 光の当たる面のうち指定した番号。点光源は面より手前にあれば当たる
    int face = -1;
    int lit = 0;
    int faces = directional ? 5 : 6;
    float threshold = directional ? CAUSTIC_TRANSMISSION_MIN_COS : 0.5;
    for (int f = 0; f < faces; f++) {
        if (dot(glassCausticFaceNormal(f), L) <= threshold) continue;
        if (lit == litIndex) {
            face = f;
            break;
        }
        lit++;
    }
    return face;
}

vec2 causticPhotonUv(uint groupsPerSide, float stepUv) {
    ivec2 pi = ivec2(gl_WorkGroupID.x % groupsPerSide, gl_WorkGroupID.x / groupsPerSide) * 16 + ivec2(gl_LocalInvocationID.xy);
    return (vec2(pi) + 0.5) * stepUv;
}

float causticIncidentVisibility(vec3 entryPoint) {
    vec3 player = voxelToPlayer(entryPoint);
    return glassEntrySunVisibility(player) * getCloudShadow(player);
}
#endif

#ifdef CAUSTIC_TRANSMISSION
// 隣のセルで補間するときにだけビンをまたぐので、面に沿った端のセルでは隣のビンにも印を付ける
void markTransmissionCausticTile(ivec3 cell, int axis) {
    ivec3 pad = ivec3(notEqual(ivec3(0, 1, 2), ivec3(axis)));
    ivec3 first = max(cell - pad, ivec3(0)) / REFLECTOR_NEAR_BIN;
    ivec3 last = min((cell + pad) / REFLECTOR_NEAR_BIN, REFLECTOR_NEAR_GRID - 1);
    for (int z = first.z; z <= last.z; z++) {
        for (int y = first.y; y <= last.y; y++) {
            for (int x = first.x; x <= last.x; x++) {
                int word = GLASS_CAUSTIC_NEAR_SET * REFLECTOR_NEAR_SET + reflectorNearWord(ivec3(x, y, z));
                atomicOr(lightBins.reflectorNearBits[word], 1u << uint(x & 31));
            }
        }
    }
}

// 受ける面の枠を探し、無ければ空きを取る。取れなければ -1
int claimTransmissionCausticTile(ivec3 cell, int axis, bool positive, int plane, uint level) {
    if (!isInVoxelVolume(cell)) return -1;
    uint key = glassCausticKey(cell, axis, positive, plane);
    for (int i = 0; i < GLASS_CAUSTIC_SLOTS; i++) {
        int slot = glassCausticProbe(key, i);
        int address = GLASS_CAUSTIC_KEYS + slot;
        uint prev = lightBinsTiles.causticTiles[address];
        if (prev == 0u) prev = atomicCompSwap(lightBinsTiles.causticTiles[address], 0u, key | level);
        if (prev == 0u) markTransmissionCausticTile(cell, axis);
        else if ((prev & GLASS_CAUSTIC_KEY_MASK) == key) {
            if ((prev & level) == 0u) atomicOr(lightBinsTiles.causticTiles[address], level);
        } else continue;
        return glassCausticBase(slot);
    }
    atomicOr(lightBins.causticList[GLASS_CAUSTIC_OVERFLOW], 1u);
    return -1;
}

#if defined GLASS_CAUSTIC_PAGES && defined GLASS_CAUSTIC_LAMP_WRITER
int glassCausticClaimPage(uint key) {
    int keys = glassCausticPageKeys();
    for (int probe = 0; probe < GLASS_CAUSTIC_PAGE_PROBES; probe++) {
        int slot = glassCausticPageSlot(key, probe);
        uint found = atomicCompSwap(lightBinsTiles.causticTiles[keys + slot], 0u, key);
        if (found == 0u || found == key) return glassCausticPageData(slot);
    }
    return -1;
}
#endif

int causticBlockId(ivec3 cell) { return isInVoxelVolume(cell) ? fetchVoxelBlockId(cell) : BLOCK_AIR; }

void glassCausticAddRgb(int index, uvec3 delta) {
    if (delta.r != 0u) atomicAdd(lightBinsTiles.causticTiles[index], delta.r);
    if (delta.g != 0u) atomicAdd(lightBinsTiles.causticTiles[index + 1], delta.g);
    if (delta.b != 0u) atomicAdd(lightBinsTiles.causticTiles[index + 2], delta.b);
}

#ifdef CAUSTIC_TRANSMISSION_LAMPS
const uint GLASS_LAMP_SPLAT_SLOTS = 512u;
const uint GLASS_LAMP_SPLAT_PROBES = 4u;
shared uvec4 glassLampSplat[GLASS_LAMP_SPLAT_SLOTS];

void glassCausticClearSplats(uint lanes) {
    for (uint i = gl_LocalInvocationIndex; i < GLASS_LAMP_SPLAT_SLOTS; i += lanes) {
        glassLampSplat[i] = uvec4(0u);
    }
}

void glassCausticFlushSplats(uint lanes) {
    barrier();
    for (uint i = gl_LocalInvocationIndex; i < GLASS_LAMP_SPLAT_SLOTS; i += lanes) {
        uvec4 splat = glassLampSplat[i];
        if (splat.x != 0u) glassCausticAddRgb(int(splat.x - 1u), splat.yzw);
    }
}

void glassCausticAddLamp(int index, uvec3 delta) {
    // 同じ画素に重なった符号付きの光束をまとめ、相殺分を SSBO の atomic に送らない
    if (delta == uvec3(0u)) return;
    uint key = uint(index) + 1u;
    uint hash = (key * 2654435761u) >> 23u;
    for (uint j = 0u; j < GLASS_LAMP_SPLAT_PROBES; j++) {
        uint i = (hash + j) & (GLASS_LAMP_SPLAT_SLOTS - 1u);
        uint prev = atomicCompSwap(glassLampSplat[i].x, 0u, key);
        if (prev != 0u && prev != key) continue;
        if (delta.r != 0u) atomicAdd(glassLampSplat[i].y, delta.r);
        if (delta.g != 0u) atomicAdd(glassLampSplat[i].z, delta.g);
        if (delta.b != 0u) atomicAdd(glassLampSplat[i].w, delta.b);
        return;
    }
    // 局所表でまとめられない光束も、同じ固定小数点値を直接足す
    glassCausticAddRgb(index, delta);
}
#endif

/*
 * 受ける面の点 hv (法線 hn) に光子 e (天体光の比、または点光源の面照度 x 露出、それぞれ光子の面積込み) を積む。xu / xv: 隣の光子の同じ面の上の位置
 * 足跡がタイルの外へ出た分は、同じ平面の露出したとなりのセルへ。金属と違い、影の直射を補正するので鏡面の方向は持たない
 */
void causticDeposit(vec3 hv, vec3 hn, int axis, vec3 xu, vec3 xv, vec3 e, vec3 toLight, float discWidth, bool subtract, bool directional) {
#if defined GLASS_CAUSTIC_LAMP_WRITER && defined GLASS_CAUSTIC
    int plane = glassCausticPlane(hv[axis]);
    if (plane < 0) return;
#else
    const int plane = 0;
#endif
    bool positive = hn[axis] > 0.0;
    ivec3 cell = ivec3(floor(hv - hn * REFLECTOR_CAUSTIC_INSET));
    int ua = (axis + 1) % 3;
    int va = (axis + 2) % 3;
    vec2 hit = vec2(hv[ua], hv[va]);
    vec2 slope = vec2(toLight[ua], toLight[va]) / max(abs(toLight[axis]), CAUSTIC_TRANSMISSION_MIN_COS);
    CausticFootprint footprint = causticFootprint(vec2(xu[ua], xu[va]) - hit, vec2(xv[ua], xv[va]) - hit, slope, discWidth);
    bool coarse = max(footprint.width.x, footprint.width.y) * 16.0 > CAUSTIC_FINE_MAX;
    int size = coarse ? 4 : 16;
    int offset = coarse ? GLASS_CAUSTIC_COARSE : 0;
#if defined GLASS_CAUSTIC_PAGES && defined GLASS_CAUSTIC_LAMP_WRITER
    float fixedScale = GLASS_CAUSTIC_FIXED;
    int pageLevel = 0;
    for (int fineSize = TRANSLUCENT_BLOCK_CAUSTIC_RESOLUTION; fineSize > 16; fineSize /= 2, pageLevel++) {
        if (maxOf(footprint.width) * float(fineSize) > CAUSTIC_SPLAT_MAX) continue;
        size = fineSize;
        fixedScale /= glassCausticPageScale(size);
        break;
    }
#endif
#if defined CAUSTIC_TRANSMISSION_LAMPS && defined GLASS_CAUSTIC
    if (!directional) offset += GLASS_CAUSTIC_RGB_WORDS;
#endif
    CausticRaster raster = causticRaster(footprint, hit - vec2(cell[ua], cell[va]), float(size));
    // テクセルの面積 (1/size^2 ブロック^2) で割って照度に
#if defined GLASS_CAUSTIC_PAGES && defined GLASS_CAUSTIC_LAMP_WRITER
    vec3 add = e * (float(size * size) * fixedScale);
#else
    vec3 add = e * (float(size * size) * GLASS_CAUSTIC_FIXED);
#endif
    // どのテクセルも固定小数点で 0 に丸まる足跡に、タイルの枠を使わない
    if (maxOf(add) < 0.5) return;
    vec2 lo = raster.center - 0.5 * raster.width;
    vec2 hi = raster.center + 0.5 * raster.width;
    ivec2 i0 = ivec2(floor(lo));
    ivec2 i1 = ivec2(ceil(hi)) - 1;
    ivec2 t0 = ivec2(floor(vec2(i0) / float(size)));
    ivec2 t1 = ivec2(floor(vec2(i1) / float(size)));
    for (int ty = t0.y; ty <= t1.y; ty++) {
        for (int tx = t0.x; tx <= t1.x; tx++) {
            ivec2 tile = ivec2(tx, ty);
            ivec3 tc = cell;
            tc[ua] += tx;
            tc[va] += ty;
            bool samePlane = tile == ivec2(0);
            if (!samePlane) {
                int id = causticBlockId(tc);
#if defined GLASS_CAUSTIC_LAMP_WRITER && defined GLASS_CAUSTIC
                samePlane = isShapeBlock(id) || (plane == 0 && reflectorCausticFullBlock(id) &&
                                                  !reflectorCausticFullBlock(causticBlockId(tc + ivec3(hn))));
#else
                samePlane = reflectorCausticFullBlock(id) && !reflectorCausticFullBlock(causticBlockId(tc + ivec3(hn)));
#endif
            }
            if (!samePlane) continue;
            ivec2 start = tile * size;
#if defined GLASS_CAUSTIC_PAGES && defined GLASS_CAUSTIC_LAMP_WRITER
            uint level = size > 16 ? 0u : (coarse ? GLASS_CAUSTIC_COARSE_BIT : GLASS_CAUSTIC_FINE_BIT);
            int base = claimTransmissionCausticTile(tc, axis, positive, plane, level);
#else
            int base = claimTransmissionCausticTile(tc, axis, positive, plane, coarse ? GLASS_CAUSTIC_COARSE_BIT : GLASS_CAUSTIC_FINE_BIT);
#endif
            if (base < 0) continue;
            ivec2 first = max(i0, start);
            ivec2 last = min(i1, start + size - 1);
#if defined GLASS_CAUSTIC_PAGES && defined GLASS_CAUSTIC_LAMP_WRITER
            int tileSize = size;
            int tileOffset = offset;
            vec3 amount = add;
            CausticRaster localRaster = raster;
            localRaster.center -= vec2(start);
            first -= start;
            last -= start;
            ivec4 pages = ivec4(-1);
            ivec2 page0 = first / GLASS_CAUSTIC_PAGE_SIDE;
            if (size > 16) {
                int slot = (base - GLASS_CAUSTIC_DATA) / GLASS_CAUSTIC_STRIDE;
                ivec2 page1 = last / GLASS_CAUSTIC_PAGE_SIDE;
                bool complete = true;
                for (int p = 0; p < 4; p++) {
                    ivec2 page = page0 + ivec2(p & 1, p >> 1);
                    if (any(greaterThan(page, page1))) continue;
                    pages[p] = glassCausticClaimPage(glassCausticPageKey(slot, pageLevel, page));
                    complete = complete && pages[p] >= 0;
                }
                if (complete) {
                    atomicOr(lightBinsTiles.causticTiles[glassCausticPageMask(slot)], 1u << uint(pageLevel));
                    tileOffset = directional ? 0 : GLASS_CAUSTIC_PAGE_RGB;
                } else {
                    // ページ不足でも光の差を失わないよう、面の中の足跡全体を 16 マスの段へ移す
                    tileSize = 16;
                    tileOffset = directional ? 0 : GLASS_CAUSTIC_RGB_WORDS;
                    float scale = 16.0 / float(size);
                    localRaster.center *= scale;
                    localRaster.width *= scale;
                    localRaster.shear *= scale;
                    localRaster.span *= scale;
                    first = max(ivec2(floor(localRaster.center - 0.5 * localRaster.width)), ivec2(0));
                    last = min(ivec2(ceil(localRaster.center + 0.5 * localRaster.width)) - 1, ivec2(15));
                    amount = e * (256.0 * GLASS_CAUSTIC_FIXED);
                    atomicOr(lightBinsTiles.causticTiles[GLASS_CAUSTIC_KEYS + slot], GLASS_CAUSTIC_FINE_BIT);
                }
            }
#endif
#if defined GLASS_CAUSTIC_PAGES && defined GLASS_CAUSTIC_LAMP_WRITER
    #define GLASS_SPLAT_RASTER localRaster
    #define GLASS_SPLAT_AMOUNT amount
#else
    #define GLASS_SPLAT_RASTER raster
    #define GLASS_SPLAT_AMOUNT add
#endif
            for (int j = first.y; j <= last.y; j++) {
                CausticRow row = causticRow(GLASS_SPLAT_RASTER, vec2(j, j + 1));
                int left = max(first.x, int(floor(row.center - row.halfWidth)));
                int right = min(last.x, int(ceil(row.center + row.halfWidth)) - 1);
                uvec3 prev = causticPrefix(row, float(left), GLASS_SPLAT_AMOUNT, 0.5);
                for (int i = left; i <= right; i++) {
                    uvec3 next = causticPrefix(row, float(i + 1), GLASS_SPLAT_AMOUNT, 0.5);
                    uvec3 v = next - prev;
                    prev = next;
#if defined GLASS_CAUSTIC_PAGES && defined GLASS_CAUSTIC_LAMP_WRITER
                    ivec2 t = ivec2(i, j);
                    int idx = base + tileOffset + (t.y * tileSize + t.x) * 3;
                    if (tileSize > 16) {
                        ivec2 p = t / GLASS_CAUSTIC_PAGE_SIDE - page0;
                        t %= GLASS_CAUSTIC_PAGE_SIDE;
                        idx = pages[p.x + 2 * p.y] + tileOffset + (t.y * GLASS_CAUSTIC_PAGE_SIDE + t.x) * 3;
                    }
#else
                    ivec2 t = ivec2(i, j) - start;
                    int idx = base + offset + (t.y * size + t.x) * 3;
#endif
                    uvec3 delta = subtract ? uvec3(0u) - v : v;
#ifdef CAUSTIC_TRANSMISSION_LAMPS
                    if (!directional) glassCausticAddLamp(idx, delta);
                    else
#endif
                    glassCausticAddRgb(idx, delta);
                }
            }
        }
    }
#undef GLASS_SPLAT_RASTER
#undef GLASS_SPLAT_AMOUNT
}
#endif

#endif
