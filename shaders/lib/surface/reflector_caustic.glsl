/*
 * 金属・鉱物の反射光のコースティクス (REFLECTOR_CAUSTIC、surface モジュール)
 * deferred_c (program/surface/reflector_caustic.csh) が、日の当たる金属・鉱物の面のテクセルごとの傾き (lib/surface/reflector_light.glsl の reflectorFacet) で
 * 太陽の光を光の側から反射させ、ボクセルのレイで当たった受ける面のタイル (世界の格子、面ごとに 1 ブロック) に積む。
 * deferred30 が受ける点の面のタイルを引く。拡散は面に入る照度のまま、鏡面だけ光の方向を使う
 * 光が密に集まる所が明るい筋、まばらな所が暗い所になる (水の入ったコップや凹凸のガラスの模様と同じ)。受ける点の側から面の点を選ぶ作りは、
 * 傾いた面が受ける点へ光を向ける経路を偶然でしか引けず、網目にならないか点のノイズになった
 *
 * タイル: lightBinsTiles.causticTiles の枠 (REFLECTOR_CAUSTIC_SLOTS 個のハッシュ、キー = 受ける面のセルと面の向き)。
 * 見出し [0] キー、[1] 光の来る向き (明るさ 16bit と八面体 8+8bit の atomicMax)、[2] 細かい段の使用ビット。その後ろに 16x16 と 4x4 の RGB。
 * さらに細かい段は実際に当たった所だけ 16x16 ページを取る。値は受け面の照度 x 露出 (RGB ごとの固定小数点)。固定した光子の格子を使うので時間蓄積は要らない
 */
#ifndef SURFACE_REFLECTOR_CAUSTIC_GLSL
#define SURFACE_REFLECTOR_CAUSTIC_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_read.glsl"

#ifdef CAUSTIC_TILE_BUFFER
/*
 * 積む値の単位: 照度 x 露出 (frameData.exposure。composite25 が書く前のフレームの値で、このフレームの中は変わらない)
 * 天体と点光源 (色と減衰が光源ごとに違う) を同じタイルに足すので、天体の照度に対する比では持てない。露出を掛けると画面の明るさにそろい、
 * 暗い月・現実の光の比の夜でも固定小数点の刻みが画面の白に対して同じになる。全体の強さ REFLECTOR_STRENGTH は読む時に掛ける
 */
const float REFLECTOR_CAUSTIC_UNIT_MIN = 1e-20;
float reflectorCausticUnit() { return max(frameData.exposure, REFLECTOR_CAUSTIC_UNIT_MIN); }
// 1 回の積み込みの上限 (固定小数点)。明るい光源のすぐ前の光子が uint を溢れさせない
const float REFLECTOR_CAUSTIC_ADD_MAX = 1e7;
// 上限の全光束が細かい 1 テクセルに重なっても uint に収まるよう、2 回目の反射の倍率の分だけ刻みを下げる
#if defined REFLECTOR_REREFLECT && REFLECTOR_BOUNCES > 0
const float REFLECTOR_CAUSTIC_MAX_GAIN = 1.0 + max(REFLECTOR_METAL_STRENGTH, REFLECTOR_GEM_STRENGTH);
#else
const float REFLECTOR_CAUSTIC_MAX_GAIN = 1.0;
#endif
const float REFLECTOR_CAUSTIC_FIXED = 8192.0 * min(1.0, 64.0 / float(REFLECTOR_CAUSTIC_CELLS)) / REFLECTOR_CAUSTIC_MAX_GAIN;
// ハッシュの添字に残す上位 bit の位置
const uint REFLECTOR_CAUSTIC_HASH_SHIFT = REFLECTOR_CAUSTIC_SLOTS == 512 ? 23u : (REFLECTOR_CAUSTIC_SLOTS == 1024 ? 22u : 21u);
#if defined REFLECTOR_CAUSTIC_PAGES && defined SSBO_LIGHT_BINS_TILES
const int REFLECTOR_CAUSTIC_LEVEL_BITS = 2;
const int REFLECTOR_CAUSTIC_PAGE_COORD_BITS = 6; // 最大 1024 / 16 = 64 ページ/辺
const int REFLECTOR_CAUSTIC_PAGE_PROBES = 16;
const int REFLECTOR_CAUSTIC_FINE_MASK = 2;
// 保存済みの 16 は 32 として読み、段を落とす時も受け面の端をページ境界にそろえる
const int REFLECTOR_CAUSTIC_TOP_PAGES = max(REFLECTOR_CAUSTIC_RESOLUTION, 32) / REFLECTOR_CAUSTIC_PAGE_SIDE;

int reflectorCausticPageLevel(int size) { return findMSB(size / REFLECTOR_CAUSTIC_PAGE_SIDE); }

uint reflectorCausticPageKey(int base, int size, ivec2 page) {
    uint tile = uint(base / REFLECTOR_CAUSTIC_STRIDE);
    uint level = uint(reflectorCausticPageLevel(size));
    // ページ数を 4 で割るたびに最上位 bit は 2 つ下がるので、2 bit の段番号で区別できる
    uint plane = (tile << REFLECTOR_CAUSTIC_LEVEL_BITS) | level / 2u;
    return 1u + ((plane << (2 * REFLECTOR_CAUSTIC_PAGE_COORD_BITS)) | (uint(page.y) << REFLECTOR_CAUSTIC_PAGE_COORD_BITS) | uint(page.x));
}

uint reflectorCausticPageSlot(uint key, int probe) {
    return (pcgHash(key) + uint(probe)) & uint(REFLECTOR_CAUSTIC_PAGE_COUNT - 1);
}

int reflectorCausticPageData(uint slot) {
    return REFLECTOR_CAUSTIC_PAGE_DATA + int(slot) * REFLECTOR_CAUSTIC_PAGE_WORDS;
}

// 上の段では面の同じ光束がより狭いマスへ集まるため、整数の蓄積が溢れないよう刻みを変える
float reflectorCausticFineScale(int size) {
    float ratio = max(float(size) / 64.0, 1.0);
    return ratio * ratio;
}

int reflectorCausticPageFind(uint key) {
    for (int i = 0; i < REFLECTOR_CAUSTIC_PAGE_PROBES; i++) {
        uint slot = reflectorCausticPageSlot(key, i);
        uint found = lightBinsTiles.causticTiles[uint(REFLECTOR_CAUSTIC_PAGE_KEYS) + slot];
        if (found == key) return reflectorCausticPageData(slot);
        if (found == 0u) break;
    }
    return -1;
}
#endif
#endif

#if defined CAUSTIC_TILE_BUFFER || defined GLASS_CAUSTIC
// 受ける面の点からセルの中へ入れる量 (ブロック)。深度から戻した位置の誤差でとなりのセルを引かないように
const float REFLECTOR_CAUSTIC_INSET = 0.03;
// 見出しの語数と、細かい段 (16x16) の後ろの粗い段 (4x4) の位置
const int REFLECTOR_CAUSTIC_HEAD = 8;
const int REFLECTOR_CAUSTIC_COARSE = REFLECTOR_CAUSTIC_HEAD + 256 * 3;

// 受ける面の軸 (法線の最も大きい成分)。軸に沿わない面は -1
int reflectorCausticAxis(vec3 n) {
    vec3 a = abs(n);
    if (a.x > 0.9) return 0;
    if (a.y > 0.9) return 1;
    if (a.z > 0.9) return 2;
    return -1;
}

bool reflectorCausticFullBlock(int id) { return isPlainSolidBlock(id) || (id >= 10 && id < 100); }

ivec3 reflectorCausticCell(vec3 xs, vec3 n) {
    return ivec3(floor(xs - n * REFLECTOR_CAUSTIC_INSET));
}

int reflectorCausticSurface(vec3 xs, vec3 n, ivec3 cell) {
    int axis = reflectorCausticAxis(n);
    if (axis < 0 || abs(xs[axis] - round(xs[axis])) > REFLECTOR_CAUSTIC_INSET || !isInVoxelVolume(cell)) return -1;
    return reflectorCausticFullBlock(fetchVoxelBlockId(cell)) ? axis : -1;
}

// 受ける面のキー (0 は空き)。セルは各軸 9bit (体積の最大 384)
uint reflectorCausticKey(ivec3 cell, int axis, bool positive) {
    uint face = uint(axis * 2 + (positive ? 0 : 1));
    return 1u + (uint(cell.x) | (uint(cell.y) << 9u) | (uint(cell.z) << 18u) | (face << 27u));
}

#if defined WATER_REFLECT_SUN || defined WATER_REFLECT_LAMPS
const int WATER_CAUSTIC_PLANES = 8;

bool waterCausticPartial(int id) { return isShapeBlock(id) || id == BLOCK_LEAVES; }

int waterCausticPlane(float coordinate, int id) {
    if (!waterCausticPartial(id)) return -1;
    float snapped = round(coordinate * float(WATER_CAUSTIC_PLANES));
    if (abs(coordinate - snapped / float(WATER_CAUSTIC_PLANES)) > REFLECTOR_CAUSTIC_INSET) return -1;
    int plane = int(snapped) % WATER_CAUSTIC_PLANES;
    return id == BLOCK_LEAVES && plane != 0 ? -1 : 1 + plane;
}

uint waterCausticKey(ivec3 cell, int axis, bool positive, int plane) {
    if (plane == 0) return reflectorCausticKey(cell, axis, positive);
    // 部分形状の外面もフルブロックと混ぜず、境界の補間で既存の面へ漏らさない
    // 最大の体積でも 384 × 128 × 384 × 6 × 8 < 2^30、bit 31 は枠の拒否印
    const int volume = VOXEL_SIZE.x * VOXEL_SIZE.y * VOXEL_SIZE.z;
    int face = (plane - 1) * 6 + axis * 2 + (positive ? 0 : 1);
    int index = cell.x + VOXEL_SIZE.x * (cell.y + VOXEL_SIZE.y * cell.z);
    return (1u << 30u) | uint(1 + index + face * volume);
}
#else
uint waterCausticKey(ivec3 cell, int axis, bool positive, int plane) { return reflectorCausticKey(cell, axis, positive); }
#endif

#endif

#if defined CAUSTIC_TILE_BUFFER && defined SSBO_LIGHT_BINS_TILES
uint reflectorCausticHash(uint key) { return ((key ^ (key >> 16u)) * 2654435761u) >> REFLECTOR_CAUSTIC_HASH_SHIFT; }

// 受ける面の枠の先頭の語。無ければ -1
int reflectorCausticFind(uint key) {
    uint h = reflectorCausticHash(key);
    for (int i = 0; i < REFLECTOR_CAUSTIC_SLOTS; i++) {
        int base = int((h + uint(i)) & uint(REFLECTOR_CAUSTIC_SLOTS - 1)) * REFLECTOR_CAUSTIC_STRIDE;
        uint k = lightBinsTiles.causticTiles[base];
        if (k == key) return base;
        if (k == 0u) return -1;
    }
    return -1;
}

vec3 reflectorCausticTexel(int base, int offset, ivec2 t, int size) {
    if (base < 0) return vec3(0.0);
    int i = base + offset + (t.y * size + t.x) * 3;
    return vec3(lightBinsTiles.causticTiles[i], lightBinsTiles.causticTiles[i + 1], lightBinsTiles.causticTiles[i + 2]);
}

/*
 * 段ごとの双線形。タイルの外の隅は、となりのセルのタイル (bases。reflectorCausticAt が o0 と o1 の向きで引く) から読む
 * (タイルの中で切ると、受ける面のブロックの境目に段ができた)
 */
vec3 reflectorCausticLevel(int bases[4], ivec2 o0, int offset, vec2 uv, int size) {
    vec2 p = uv * float(size) - 0.5;
    ivec2 t0 = ivec2(floor(p));
    vec2 f = p - vec2(t0);
    vec3 c[4];
#ifdef REFLECTOR_CAUSTIC_PAGES
    uint lastKey = 0u;
    int lastPage = -1;
#endif
    for (int k = 0; k < 4; k++) {
        ivec2 t = t0 + ivec2(k & 1, k >> 1);
        ivec2 o = ivec2(floor(vec2(t) / float(size)));
        int b = bases[(o.x == o0.x ? 0 : 1) + (o.y == o0.y ? 0 : 2)];
        t -= o * size;
#ifdef REFLECTOR_CAUSTIC_PAGES
        if (size > REFLECTOR_CAUSTIC_PAGE_SIDE) {
            uint bit = 1u << uint(reflectorCausticPageLevel(size));
            c[k] = vec3(0.0);
            if (b < 0 || (lightBinsTiles.causticTiles[b + REFLECTOR_CAUSTIC_FINE_MASK] & bit) == 0u) continue;
            uint key = reflectorCausticPageKey(b, size, t / REFLECTOR_CAUSTIC_PAGE_SIDE);
            if (key != lastKey) {
                lastKey = key;
                lastPage = reflectorCausticPageFind(key);
            }
            c[k] = reflectorCausticTexel(lastPage, 0, t % REFLECTOR_CAUSTIC_PAGE_SIDE, REFLECTOR_CAUSTIC_PAGE_SIDE);
            continue;
        }
#endif
        c[k] = reflectorCausticTexel(b, offset, t, size);
    }
    return mix(mix(c[0], c[1], f.x), mix(c[2], c[3], f.x), f.y);
}

/*
 * 受ける面の点 xs (ボクセル空間、面の上) の照度 (REFLECTOR_STRENGTH 込み)。dir: 鏡面用の光の来る向き (無ければ 0)
 */
vec3 reflectorCausticAt(vec3 xs, vec3 n, out vec3 dir) {
    dir = vec3(0.0);
    if (!causticTilesReadable()) return vec3(0.0);
    ivec3 cell = reflectorCausticCell(xs, n);
    if (!reflectorCausticTileNear(cell)) return vec3(0.0);
    int plane = 0;
#if defined WATER_REFLECT_SUN || defined WATER_REFLECT_LAMPS
    int axis = reflectorCausticAxis(n);
    if (axis < 0 || !isInVoxelVolume(cell)) return vec3(0.0);
    int id = fetchVoxelBlockId(cell);
    if (reflectorCausticFullBlock(id)) {
        if (abs(xs[axis] - round(xs[axis])) > REFLECTOR_CAUSTIC_INSET) return vec3(0.0);
    } else {
        plane = waterCausticPlane(xs[axis], id);
        if (plane < 0) return vec3(0.0);
    }
#else
    int axis = reflectorCausticSurface(xs, n, cell);
    if (axis < 0) return vec3(0.0);
#endif
    bool positive = n[axis] > 0.0;
    int ua = (axis + 1) % 3;
    int va = (axis + 2) % 3;
    vec2 uv = vec2(xs[ua] - float(cell[ua]), xs[va] - float(cell[va]));
    // 粗い段の隅がタイルの外へ出る向き (細かい段が出る時は必ず同じ向きに出る)
    vec2 pc = uv * 4.0 - 0.5;
    ivec2 o0 = -ivec2(lessThan(pc, vec2(0.0)));
    ivec2 o1 = ivec2(greaterThanEqual(pc, vec2(3.0)));
    int base0 = reflectorCausticFind(waterCausticKey(cell, axis, positive, plane));
    if (base0 < 0 && o0 == ivec2(0) && o1 == ivec2(0)) return vec3(0.0);
    int bases[4];
#ifdef REFLECTOR_CAUSTIC_PAGES
    uint fineMask = 0u;
#endif
    for (int k = 0; k < 4; k++) {
        ivec2 o = ivec2((k & 1) == 0 ? o0.x : o1.x, (k & 2) == 0 ? o0.y : o1.y);
        ivec3 c = cell;
        c[ua] += o.x;
        c[va] += o.y;
        bases[k] = o == ivec2(0) ? base0 : (isInVoxelVolume(c) ? reflectorCausticFind(waterCausticKey(c, axis, positive, plane)) : -1);
#ifdef REFLECTOR_CAUSTIC_PAGES
        if (bases[k] >= 0) fineMask |= lightBinsTiles.causticTiles[bases[k] + REFLECTOR_CAUSTIC_FINE_MASK];
#endif
    }
    vec3 e = reflectorCausticLevel(bases, o0, REFLECTOR_CAUSTIC_HEAD, uv, 16) + reflectorCausticLevel(bases, o0, REFLECTOR_CAUSTIC_COARSE, uv, 4);
#ifdef REFLECTOR_CAUSTIC_PAGES
    for (int pages = REFLECTOR_CAUSTIC_TOP_PAGES; pages > 1; pages /= 4) {
        int size = pages * REFLECTOR_CAUSTIC_PAGE_SIDE;
        if ((fineMask & (1u << uint(reflectorCausticPageLevel(size)))) != 0u) {
            e += reflectorCausticLevel(bases, o0, 0, uv, size) * reflectorCausticFineScale(size);
        }
    }
#endif
    // 照度だけをつないでも鏡面の代表方向をタイルごとに切り替えると、受け面の格子が見える
    vec2 f = fract(pc);
    vec3 sumDir = vec3(0.0);
    if (maxOf(e) > 0.0) {
        for (int k = 0; k < 4; k++) {
            if (bases[k] < 0) continue;
            uint d = lightBinsTiles.causticTiles[bases[k] + 1];
            if (d == 0u) continue;
            float w = ((k & 1) == 0 ? 1.0 - f.x : f.x) * (k < 2 ? 1.0 - f.y : f.y);
            sumDir += w * octDecode(vec2(float(d & 255u), float((d >> 8u) & 255u)) / 255.0);
        }
    }
    if (dot(sumDir, sumDir) > 0.0) dir = normalize(sumDir);
    return e * (REFLECTOR_STRENGTH / (REFLECTOR_CAUSTIC_FIXED * reflectorCausticUnit()));
}
#endif

#endif
