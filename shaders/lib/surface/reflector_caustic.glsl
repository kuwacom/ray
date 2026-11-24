/*
 * 金属・鉱物の反射光のコースティクス (REFLECTOR_CAUSTIC、surface モジュール)
 * deferred_c (program/surface/reflector_caustic.csh) が、日の当たる金属・鉱物の面のテクセルごとの傾き (lib/surface/reflector_light.glsl の reflectorFacet) で
 * 太陽の光を光の側から反射させ、ボクセルのレイで当たった受ける面のタイル (世界の格子、1 ブロック 16x16) に積む。
 * deferred10_a (program/surface/reflector_gi.csh) が受ける点の面のタイルを引き、芯 (TEX_REFLECTOR_LIGHT) に足す
 * 光が密に集まる所が明るい筋、まばらな所が暗い所になる (水の入ったコップや凹凸のガラスの模様と同じ)。受ける点の側から面の点を選ぶ作りは、
 * 傾いた面が受ける点へ光を向ける経路を偶然でしか引けず、網目にならないか点のノイズになった (.work/reflcaustic526/offline.png)
 *
 * タイル: lightBins.causticTiles の枠 (REFLECTOR_CAUSTIC_SLOTS 個のハッシュ、キー = 受ける面のセルと面の向き)。
 * 見出し [0] キー、[1] 光の来る向き (明るさ 16bit と八面体 8+8bit の atomicMax)。その後ろに細かい段 16x16 と粗い段 4x4 の RGB。
 * 値は太陽の照度の明るさに対する受ける面の照度 (面に垂直な成分) の比の固定小数点。光子の位置が毎フレーム同じなので時間の蓄積は要らない
 */
#ifndef SURFACE_REFLECTOR_CAUSTIC_GLSL
#define SURFACE_REFLECTOR_CAUSTIC_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/voxel_space.glsl"

#ifdef REFLECTOR_CAUSTIC
// 固定小数点の 1 (太陽の照度の明るさに対する比)
const float REFLECTOR_CAUSTIC_FIXED = 4096.0;
// ハッシュの枠を探す回数 (線形探索)。見つからない光子は捨てる
const int REFLECTOR_CAUSTIC_PROBES = 8;
// 512 枠のハッシュの添字に残す上位 bit の位置
const uint REFLECTOR_CAUSTIC_HASH_SHIFT = 23u;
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

// 受ける面のキー (0 は空き)。セルは各軸 9bit (体積の最大 384)
uint reflectorCausticKey(ivec3 cell, int axis, bool positive) {
    uint face = uint(axis * 2 + (positive ? 0 : 1));
    return 1u + (uint(cell.x) | (uint(cell.y) << 9u) | (uint(cell.z) << 18u) | (face << 27u));
}

uint reflectorCausticHash(uint key) { return (key * 2654435761u) >> REFLECTOR_CAUSTIC_HASH_SHIFT; }

// 受ける面の枠の先頭の語。無ければ -1
int reflectorCausticFind(uint key) {
    uint h = reflectorCausticHash(key);
    for (int i = 0; i < REFLECTOR_CAUSTIC_PROBES; i++) {
        int base = int((h + uint(i)) & uint(REFLECTOR_CAUSTIC_SLOTS - 1)) * REFLECTOR_CAUSTIC_STRIDE;
        uint k = lightBins.causticTiles[base];
        if (k == key) return base;
        if (k == 0u) return -1;
    }
    return -1;
}

vec3 reflectorCausticTexel(int base, int offset, ivec2 t, int size) {
    int i = base + offset + (t.y * size + t.x) * 3;
    return vec3(lightBins.causticTiles[i], lightBins.causticTiles[i + 1], lightBins.causticTiles[i + 2]);
}

// 段 (size 16 か 4) の双線形。タイルの外は縁のテクセル
vec3 reflectorCausticLevel(int base, int offset, vec2 uv, int size) {
    vec2 p = clamp(uv * float(size) - 0.5, vec2(0.0), vec2(float(size - 1)));
    ivec2 t0 = ivec2(floor(p));
    ivec2 t1 = min(t0 + 1, ivec2(size - 1));
    vec2 f = p - vec2(t0);
    vec3 a = mix(reflectorCausticTexel(base, offset, t0, size), reflectorCausticTexel(base, offset, ivec2(t1.x, t0.y), size), f.x);
    vec3 b = mix(reflectorCausticTexel(base, offset, ivec2(t0.x, t1.y), size), reflectorCausticTexel(base, offset, t1, size), f.x);
    return mix(a, b, f.y);
}

/*
 * 受ける面の点 xs (ボクセル空間、面の上) の照度 (面に垂直な成分、太陽の照度の明るさに対する比)。dir: 光の来る向き (無ければ n)
 */
vec3 reflectorCausticAt(vec3 xs, vec3 n, out vec3 dir) {
    dir = n;
    int axis = reflectorCausticAxis(n);
    if (axis < 0) return vec3(0.0);
    ivec3 cell = ivec3(floor(xs - n * REFLECTOR_CAUSTIC_INSET));
    if (!isInVoxelVolume(cell)) return vec3(0.0);
    int base = reflectorCausticFind(reflectorCausticKey(cell, axis, n[axis] > 0.0));
    if (base < 0) return vec3(0.0);
    int ua = (axis + 1) % 3;
    int va = (axis + 2) % 3;
    vec2 uv = vec2(xs[ua] - float(cell[ua]), xs[va] - float(cell[va]));
    vec3 e = reflectorCausticLevel(base, REFLECTOR_CAUSTIC_HEAD, uv, 16) + reflectorCausticLevel(base, REFLECTOR_CAUSTIC_COARSE, uv, 4);
    uint d = lightBins.causticTiles[base + 1];
    if (d != 0u) dir = octDecode(vec2(float(d & 255u), float((d >> 8u) & 255u)) / 255.0);
    return e * (1.0 / REFLECTOR_CAUSTIC_FIXED);
}
#endif

#endif
