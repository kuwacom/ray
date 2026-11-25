/*
 * 金属・鉱物の反射光のコースティクス (REFLECTOR_CAUSTIC、surface モジュール)
 * deferred_c (program/surface/reflector_caustic.csh) が、日の当たる金属・鉱物の面のテクセルごとの傾き (lib/surface/reflector_light.glsl の reflectorFacet) で
 * 太陽の光を光の側から反射させ、ボクセルのレイで当たった受ける面のタイル (世界の格子、1 ブロック 16x16) に積む。
 * deferred30 が受ける点の面のタイルを引く。拡散は面に入る照度のまま、鏡面だけ光の方向を使う
 * 光が密に集まる所が明るい筋、まばらな所が暗い所になる (水の入ったコップや凹凸のガラスの模様と同じ)。受ける点の側から面の点を選ぶ作りは、
 * 傾いた面が受ける点へ光を向ける経路を偶然でしか引けず、網目にならないか点のノイズになった (.work/reflcaustic526/offline.png)
 *
 * タイル: lightBins.causticTiles の枠 (REFLECTOR_CAUSTIC_SLOTS 個のハッシュ、キー = 受ける面のセルと面の向き)。
 * 見出し [0] キー、[1] 光の来る向き (明るさ 16bit と八面体 8+8bit の atomicMax)。その後ろに細かい段 16x16 と粗い段 4x4 の RGB。
 * 値は天体の照度に対する受け面の照度の比 (RGB ごとの固定小数点)。固定した光子の格子を使うので時間蓄積は要らない
 */
#ifndef SURFACE_REFLECTOR_CAUSTIC_GLSL
#define SURFACE_REFLECTOR_CAUSTIC_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/voxel_read.glsl"

#if defined REFLECTOR_CAUSTIC || defined GLASS_CAUSTIC
struct CausticStorage {
    int tileStart;
    int slots;
    uint hashShift;
    int nearSet;
    int overflow;
    float fixedPoint;
    bool isSigned;
};

#ifdef REFLECTOR_CAUSTIC
// 上限の全光束が細かい 1 テクセルに重なっても uint に収まるよう、天体光と全体の強さは蓄積に含めない
#if defined REFLECTOR_REREFLECT && REFLECTOR_BOUNCES > 0
const float REFLECTOR_CAUSTIC_MAX_GAIN = 1.0 + max(REFLECTOR_METAL_STRENGTH, REFLECTOR_GEM_STRENGTH);
#else
const float REFLECTOR_CAUSTIC_MAX_GAIN = 1.0;
#endif
const float REFLECTOR_CAUSTIC_FIXED = 8192.0 * min(1.0, 64.0 / float(REFLECTOR_CAUSTIC_CELLS)) / REFLECTOR_CAUSTIC_MAX_GAIN;
// ハッシュの添字に残す上位 bit の位置
const uint REFLECTOR_CAUSTIC_HASH_SHIFT = REFLECTOR_CAUSTIC_SLOTS == 512 ? 23u : (REFLECTOR_CAUSTIC_SLOTS == 1024 ? 22u : 21u);
const CausticStorage REFLECTOR_CAUSTIC_STORAGE = CausticStorage(0, REFLECTOR_CAUSTIC_SLOTS, REFLECTOR_CAUSTIC_HASH_SHIFT,
    1, REFLECTOR_CAUSTIC_OVERFLOW, REFLECTOR_CAUSTIC_FIXED, false);
#endif
#ifdef GLASS_CAUSTIC
const CausticStorage GLASS_CAUSTIC_STORAGE = CausticStorage(REFLECTOR_CAUSTIC_UINTS, GLASS_CAUSTIC_SLOTS, 24u,
    GLASS_CAUSTIC_NEAR_SET, GLASS_CAUSTIC_OVERFLOW, 8192.0, true);
#endif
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

uint reflectorCausticHash(uint key, uint shift) { return ((key ^ (key >> 16u)) * 2654435761u) >> shift; }

// 受ける面の枠の先頭の語。無ければ -1
int reflectorCausticFind(uint key, CausticStorage storage) {
    uint h = reflectorCausticHash(key, storage.hashShift);
    for (int i = 0; i < storage.slots; i++) {
        int base = storage.tileStart + int((h + uint(i)) & uint(storage.slots - 1)) * REFLECTOR_CAUSTIC_STRIDE;
        uint k = lightBins.causticTiles[base];
        if (k == key) return base;
        if (k == 0u) return -1;
    }
    return -1;
}

vec3 reflectorCausticTexel(int base, int offset, ivec2 t, int size, bool isSigned) {
    if (base < 0) return vec3(0.0);
    int i = base + offset + (t.y * size + t.x) * 3;
    uvec3 words = uvec3(lightBins.causticTiles[i], lightBins.causticTiles[i + 1], lightBins.causticTiles[i + 2]);
    return isSigned ? vec3(ivec3(words)) : vec3(words);
}

/*
 * 段 (size 16 か 4) の双線形。タイルの外の隅は、となりのセルのタイル (bases。reflectorCausticAt が o0 と o1 の向きで引く) から読む
 * (タイルの中で切ると、受ける面のブロックの境目に段ができた)
 */
vec3 reflectorCausticLevel(int bases[4], ivec2 o0, int offset, vec2 uv, int size, bool isSigned) {
    vec2 p = uv * float(size) - 0.5;
    ivec2 t0 = ivec2(floor(p));
    vec2 f = p - vec2(t0);
    vec3 c[4];
    for (int k = 0; k < 4; k++) {
        ivec2 t = t0 + ivec2(k & 1, k >> 1);
        ivec2 o = ivec2(floor(vec2(t) / float(size)));
        int b = bases[(o.x == o0.x ? 0 : 1) + (o.y == o0.y ? 0 : 2)];
        c[k] = reflectorCausticTexel(b, offset, t - o * size, size, isSigned);
    }
    return mix(mix(c[0], c[1], f.x), mix(c[2], c[3], f.x), f.y);
}

/*
 * 受ける面の点 xs (ボクセル空間、面の上) の照度 (天体光に対する比)。dir: 鏡面用の光の来る向き (無ければ 0)
 */
vec3 causticAt(vec3 xs, vec3 n, CausticStorage storage, out vec3 dir) {
    dir = vec3(0.0);
    ivec3 cell = reflectorCausticCell(xs, n);
    if (!reflectorNearBit(cell, storage.nearSet)) return vec3(0.0);
    int axis = reflectorCausticSurface(xs, n, cell);
    if (axis < 0) return vec3(0.0);
    bool positive = n[axis] > 0.0;
    int ua = (axis + 1) % 3;
    int va = (axis + 2) % 3;
    vec2 uv = vec2(xs[ua] - float(cell[ua]), xs[va] - float(cell[va]));
    // 粗い段の隅がタイルの外へ出る向き (細かい段が出る時は必ず同じ向きに出る)
    vec2 pc = uv * 4.0 - 0.5;
    ivec2 o0 = -ivec2(lessThan(pc, vec2(0.0)));
    ivec2 o1 = ivec2(greaterThanEqual(pc, vec2(3.0)));
    int base0 = reflectorCausticFind(reflectorCausticKey(cell, axis, positive), storage);
    if (base0 < 0 && o0 == ivec2(0) && o1 == ivec2(0)) return vec3(0.0);
    int bases[4];
    for (int k = 0; k < 4; k++) {
        ivec2 o = ivec2((k & 1) == 0 ? o0.x : o1.x, (k & 2) == 0 ? o0.y : o1.y);
        ivec3 c = cell;
        c[ua] += o.x;
        c[va] += o.y;
        bases[k] = o == ivec2(0) ? base0 : (isInVoxelVolume(c) ? reflectorCausticFind(reflectorCausticKey(c, axis, positive), storage) : -1);
    }
    vec3 e = reflectorCausticLevel(bases, o0, REFLECTOR_CAUSTIC_HEAD, uv, 16, storage.isSigned)
           + reflectorCausticLevel(bases, o0, REFLECTOR_CAUSTIC_COARSE, uv, 4, storage.isSigned);
    // 照度だけをつないでも鏡面の代表方向をタイルごとに切り替えると、受け面の格子が見える
    vec2 f = fract(pc);
    vec3 sumDir = vec3(0.0);
    if (!storage.isSigned && maxOf(e) > 0.0) {
        for (int k = 0; k < 4; k++) {
            if (bases[k] < 0) continue;
            uint d = lightBins.causticTiles[bases[k] + 1];
            if (d == 0u) continue;
            float w = ((k & 1) == 0 ? 1.0 - f.x : f.x) * (k < 2 ? 1.0 - f.y : f.y);
            sumDir += w * octDecode(vec2(float(d & 255u), float((d >> 8u) & 255u)) / 255.0);
        }
    }
    if (dot(sumDir, sumDir) > 0.0) dir = normalize(sumDir);
    return e * (1.0 / storage.fixedPoint);
}

#ifdef REFLECTOR_CAUSTIC
vec3 reflectorCausticAt(vec3 xs, vec3 n, out vec3 dir) {
    dir = vec3(0.0);
    if (!reflectorCausticAvailable()) return vec3(0.0);
    return causticAt(xs, n, REFLECTOR_CAUSTIC_STORAGE, dir);
}
#endif

#ifdef GLASS_CAUSTIC
vec3 glassCausticAt(vec3 xs, vec3 n) {
    // 一方の枠が溢れたら差全体を読まない。曲げた光だけ失って黒い穴が開くのを避ける
    if (lightBins.causticList[GLASS_CAUSTIC_OVERFLOW] != 0u) return vec3(0.0);
    vec3 dir;
    return causticAt(xs, n, GLASS_CAUSTIC_STORAGE, dir);
}
#endif
#endif

#endif
