/*
 * deferred_c (compute): 金属・鉱物の反射光のコースティクスの光子 (lib/surface/reflector_caustic.glsl、REFLECTOR_CAUSTIC)
 * floodfill (deferred) が作った金属・鉱物のセルの一覧の、光の当たる面ごとに光子 (テクセルあたり既定 4x4、決まった位置) を、
 * テクセルの傾き (reflectorFacet) の局所の法線で反射させ、ボクセルのレイで当たった受ける面のタイルに積む
 * 光源は天体 (オーバーワールドの太陽・月、REFLECTOR_CAUSTIC_SUN) と、セルの近くの点光源 (設置光源と手持ち光源、REFLECTOR_CAUSTIC_LAMPS)
 * ガラスも模様モードを選ぶと同じ光子の経路で反射する
 * 隣の光子が同じ受ける面に落ちる位置との差から、傾きのある足跡を積む。足跡が大きい (傾きが急に変わる所で光子の間が空く) 光子は粗い段へ。
 * 光子の間が空くと破線や点になった (.work/reflcaustic526/offline.png)
 * surface モジュール (lib/surface)
 */
// このプログラムで書く SSBO (lib/buffers。ほかのプログラムでは readonly)
#define SSBO_LIGHT_BINS_WRITE
#define TRACE_VOXEL_RAY_VISIBILITY
//@include "/lib/common/common.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/encoding.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/light/reflector_near.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/surface/caustic_footprint.glsl"
//@include "/lib/surface/glass_caustic_geometry.glsl"
//@include "/lib/surface/glass_tilt.glsl"
//@include "/lib/surface/reflector_light.glsl"
//@include "/lib/surface/reflector_caustic.glsl"
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/common.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/transforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/light_bins.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/light/glass_sprite.glsl"
#include "/lib/light/reflector_near.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/buffers/entity_tris.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/floodfill.glsl"
#include "/lib/light/entity_tri.glsl"
#include "/lib/light/voxel_lod.glsl"
#include "/lib/light/voxel_far.glsl"
#include "/lib/light/trace.glsl"
#include "/lib/common/frame_offset.glsl"
#include "/lib/common/phase.glsl"
#include "/lib/buffers/frame_data.glsl"
#include "/lib/sky/cloud_styles.glsl"
#include "/lib/common/pre_exposure.glsl"
#include "/lib/sky/clouds.glsl"
#include "/lib/surface/caustic_footprint.glsl"
#include "/lib/surface/reflector_caustic.glsl"
#include "/lib/surface/glass_caustic_geometry.glsl"
#include "/lib/surface/glass_tilt.glsl"
#include "/lib/settings/capabilities.glsl"
#include "/lib/light/hand_pose.glsl"
#include "/lib/buffers/global_lights.glsl"
#include "/lib/light/light_bins.glsl"
#include "/lib/light/far_lights.glsl"
#include "/lib/light/light_select.glsl"
#include "/lib/light/hand_light.glsl"
#include "/lib/common/celestial_shape.glsl"
#include "/lib/common/look_presets.glsl"
#include "/lib/common/polarizer.glsl"
#include "/lib/sky/atmosphere.glsl"
#include "/lib/sky/celestial.glsl"
#include "/lib/sky/sh.glsl"
#include "/lib/sky/sky_color.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/surface/material.glsl"
#include "/lib/surface/brdf.glsl"
#include "/lib/common/shadow_space.glsl"
#include "/lib/common/water_waves.glsl"
#include "/lib/common/water_glitter.glsl"
#include "/lib/common/water_lod.glsl"
#include "/lib/common/water_normal.glsl"
#include "/lib/common/water.glsl"
#include "/lib/common/shadow_volume.glsl"
#include "/lib/surface/sun_shadow.glsl"
#include "/lib/surface/reflector_light.glsl"
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
// x: 面の光子の 16x16 の区画、y: 光の当たる面の何番目か (6 面のうち最大 3)、z: 一覧の開始番号
#if REFLECTOR_CAUSTIC_PHOTONS == 256
const ivec3 workGroups = ivec3(256, 3, 64);
#elif REFLECTOR_CAUSTIC_PHOTONS == 128
const ivec3 workGroups = ivec3(64, 3, 64);
#else
const ivec3 workGroups = ivec3(16, 3, 64);
#endif

#ifdef REFLECTOR_CAUSTIC
#if REFLECTOR_METAL_PATTERN_BLUR != 100 || REFLECTOR_GEM_PATTERN_BLUR != 100
#define CAUSTIC_MATERIAL_BLUR
#endif
#if defined REFLECTOR_CAUSTIC_SUN && defined HAS_SUN_SHADOWS
#define CAUSTIC_EMIT_SUN
#endif
const uint CAUSTIC_GROUPS_PER_SIDE = uint(REFLECTOR_CAUSTIC_PHOTONS / 16);
// 点光源から面の点までの距離の下限 (ブロック)。減衰を合わせる比 (D + d) / D を光源のすぐ前で発散させない
const float CAUSTIC_LAMP_NEAR = 0.05;
shared uint causticSourceCode;
shared float causticSourceCutoff;
#ifdef REFLECTOR_GLASS_CAUSTIC
shared int causticPaneAxis;
shared vec2 causticPaneEnds;
#else
const int causticPaneAxis = -1;
#endif
#ifdef REFLECTOR_CAUSTIC_LAMPS
/*
 * 点光源の光子は 1 辺の区画を半分 (面あたり 1/4) にする。光源の数だけ重さが増えるので天体より粗くし、光子の間は足跡が埋める
 * 遠い反射体の区画をさらに減らした版は、夜の多灯の場面で約 1 ms 重かった。足跡の箱が広がって受ける面のタイルの枠が増え、
 * ハッシュの探索 (積む所と deferred30 の読み) が伸びる見立て (切り分けは未。.work/reflblock533/decisions.md)
 */
const uint CAUSTIC_LAMP_GROUPS_PER_SIDE = CAUSTIC_GROUPS_PER_SIDE > 1u ? CAUSTIC_GROUPS_PER_SIDE / 2u : 1u;
/*
 * 面から光源への遮り: 面の中央と 4 隅 (CAUSTIC_LAMP_VIS_INSET) の 5 本を先に辿り、全部が通れば光子ごとのトレースを省き、全部が遮られれば面ごと捨てる。
 * 割れた面 (影の縁が面にかかる) だけ光子ごとに辿る
 */
const int CAUSTIC_LAMP_VIS_SAMPLES = 5;
const uint CAUSTIC_LAMP_VIS_ALL = (1u << uint(CAUSTIC_LAMP_VIS_SAMPLES)) - 1u;
const float CAUSTIC_LAMP_VIS_INSET = 0.4;
const uint CAUSTIC_LAMP_BLOCKED_SHIFT = 8u;
// 反射体ごとの点光源の枠: セルのビンの先頭 REFLECTOR_CAUSTIC_LIGHTS 個と両手
const int CAUSTIC_LAMP_SLOTS = REFLECTOR_CAUSTIC_LIGHTS + REFLECTOR_HANDS;
shared vec4 causticLampPos[CAUSTIC_LAMP_SLOTS];
shared vec4 causticLampColor[CAUSTIC_LAMP_SLOTS];
shared int causticLampCount;
shared uint causticLampHands;
// このグループの面 (gl_WorkGroupID.y) と、遮りの 5 本の結果 (通った bit と、CAUSTIC_LAMP_BLOCKED_SHIFT から遮られた bit)
shared int causticLampFace[CAUSTIC_LAMP_SLOTS];
shared uint causticLampVis[CAUSTIC_LAMP_SLOTS];
#endif

// 光の当たる面のうち gl_WorkGroupID.y 番目 (面の並びは reflectorFaceNormal)。点光源は面の平面より前にあれば当たる。無ければ -1
int causticLitFace(bool directional, vec3 lightDir, vec3 lampPos, vec3 center) {
    float faceOffset = 0.5;
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (causticPaneAxis >= 0) faceOffset = GLASS_PANE_HALF_THICKNESS;
#endif
    int lit = 0;
    for (int f = 0; f < 6; f++) {
        if (causticPaneAxis >= 0 && reflectorFaceAxis(f) != causticPaneAxis) continue;
        vec3 fn = reflectorFaceNormal(f);
        float facing = directional ? dot(fn, lightDir) : dot(fn, lampPos - center) - faceOffset;
        if (facing <= REFLECTOR_MIN_COS) continue;
        if (lit == int(gl_WorkGroupID.y)) return f;
        lit++;
    }
    return -1;
}

ivec3 causticSourceCell(uint code) { return ivec3(code & 1023u, (code >> 10u) & 1023u, code >> 20u); }

void selectCausticSource(uint index) {
    uint used = 0u;
    uint code = 0u;
    int cutoff = REFLECTOR_CAUSTIC_RANGE;
    for (int ring = 0; ring < REFLECTOR_CAUSTIC_RANGE; ring++) {
        uint count = lightBins.causticList[REFLECTOR_CAUSTIC_RING_START + ring];
        // 容量の境目の帯を丸ごと外せば、同じ距離の反射体が実行順で入れ替わらない
        if (used + count > uint(REFLECTOR_CAUSTIC_CELLS)) {
            cutoff = ring;
            break;
        }
        if (index >= used && index < used + count) {
            int start = REFLECTOR_CAUSTIC_LIST_START + ring * REFLECTOR_CAUSTIC_CELLS;
            code = 1u + lightBins.causticList[uint(start) + index - used];
        }
        used += count;
    }
    causticSourceCode = code;
    causticSourceCutoff = float(cutoff);
#ifdef REFLECTOR_GLASS_CAUSTIC
    causticPaneAxis = -1;
    if (code != 0u) {
        ivec3 cell = causticSourceCell(code - 1u);
        if (glassCausticPane(fetchVoxelBlockId(cell))) {
            vec2 ends;
            causticPaneAxis = glassPaneAxis(cell, ends);
            causticPaneEnds = ends;
        }
    }
#endif
    if (index == 0u && all(equal(gl_WorkGroupID.xy, uvec2(0u)))) lightBins.causticList[REFLECTOR_CAUSTIC_CUTOFF] = uint(cutoff);
#ifdef REFLECTOR_CAUSTIC_LAMPS
    /*
     * 点光源: セルの近くの明るい設置光源 (reflectorCausticLampSlots。平面の経路 reflectorCausticLamp と同じ選び方なので二重に足さない)。
     * 手持ち光源はビンに入らないので後ろに足す
     */
    int lamps = 0;
    uint hands = 0u;
    if (code != 0u && REFLECTOR_BLOCKLIGHT_STRENGTH > 0.0) {
        int bin;
        int slots[REFLECTOR_CAUSTIC_LIGHTS];
        reflectorCausticLampSlots(causticSourceCell(code - 1u), bin, slots);
        for (int j = 0; j < REFLECTOR_CAUSTIC_LIGHTS; j++) {
            if (slots[j] < 0) continue;
            LightInstance L = lightBinLight(bin, uint(slots[j]));
            causticLampPos[lamps] = L.posRadius;
            causticLampColor[lamps] = L.colorSize;
            lamps++;
        }
        for (int i = 0; i < REFLECTOR_HANDS; i++) {
            LightInstance L = reflectorHandLight(i == 0);
            if (maxOf(L.colorSize.rgb) <= 0.0) continue;
            hands |= 1u << uint(lamps);
            causticLampPos[lamps] = L.posRadius;
            causticLampColor[lamps] = L.colorSize;
            lamps++;
        }
    }
    causticLampCount = lamps;
    causticLampHands = hands;
#endif
}

// 着地が金属・鉱物なら 2 枚目で平面として返す。ガラスなどは既存の平面の経路 (reflectorLightAt) が受け持つ
#if defined REFLECTOR_REREFLECT && REFLECTOR_BOUNCES > 0
const int REFLECTOR_CAUSTIC_HOPS = 2;
#else
const int REFLECTOR_CAUSTIC_HOPS = 1;
#endif

ReflectorFacet causticFacet(int kind, int id, ivec3 cell, int face, vec2 uv, vec3 u) {
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (kind == REFLECTOR_KIND_GLASS || kind == REFLECTOR_KIND_PANE) {
        // 傾きは高さの勾配。反射の法線の接線成分は逆向き
        ivec3 worldCell = getCameraBlock() - VOXEL_HALF + cell;
        vec2 tilt = glassPhotonTilt(worldCell, face, uv, glassSpriteIndex(id), kind == REFLECTOR_KIND_PANE, u, REFLECTOR_GLASS_CAUSTIC_MODE);
        return ReflectorFacet(-GLASS_CAUSTIC_STRENGTH * tilt, 1.0);
    }
#endif
#ifdef REFLECTOR_FACET_PATTERN
    return reflectorFacet(kind, id, uv, 0.0);
#else
    return ReflectorFacet(vec2(0.0), 1.0);
#endif
}

// テクセルの傾きで決まる局所の法線
vec3 causticNormal(vec2 t, vec3 n, vec3 u, vec3 v) {
    return normalize(n + u * t.x + v * t.y);
}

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
int causticClaim(ivec3 cell, int axis, bool positive) {
    if (!isInVoxelVolume(cell)) return -1;
    uint key = reflectorCausticKey(cell, axis, positive);
    uint h = reflectorCausticHash(key);
    for (int i = 0; i < REFLECTOR_CAUSTIC_SLOTS; i++) {
        int base = int((h + uint(i)) & uint(REFLECTOR_CAUSTIC_SLOTS - 1)) * REFLECTOR_CAUSTIC_STRIDE;
        uint prev = atomicCompSwap(lightBins.causticTiles[base], 0u, key);
        if (prev == 0u) markCausticTile(cell, axis);
        if (prev == 0u || prev == key) return base;
    }
    atomicOr(lightBins.causticList[REFLECTOR_CAUSTIC_OVERFLOW], 1u);
    return -1;
}

#ifdef REFLECTOR_CAUSTIC_PAGES
int causticClaimPage(uint key) {
    for (int i = 0; i < REFLECTOR_CAUSTIC_PAGE_PROBES; i++) {
        uint slot = reflectorCausticPageSlot(key, i);
        uint prev = atomicCompSwap(lightBins.causticTiles[uint(REFLECTOR_CAUSTIC_PAGE_KEYS) + slot], 0u, key);
        if (prev == 0u || prev == key) return reflectorCausticPageData(slot);
    }
    return -1;
}
#endif

/*
 * 受ける面の点 hv (法線 hn) に光子 e (面照度 x 面積 x 露出) を積む。xu / xv: 隣の光子の同じ面の上の位置
 * 足跡がタイルの外へ出た分は、同じ平面の露出したとなりのセルへ。鏡面用の方向は光が届く各タイルに残す
 */
void causticDeposit(vec3 hv, vec3 hn, int axis, vec3 xu, vec3 xv, vec3 e, vec3 toLight, float discWidth, uint photonSeed
#ifdef CAUSTIC_MATERIAL_BLUR
    , float materialBlur
#endif
) {
    bool positive = hn[axis] > 0.0;
    ivec3 cell = ivec3(floor(hv - hn * REFLECTOR_CAUSTIC_INSET));
    int ua = (axis + 1) % 3;
    int va = (axis + 2) % 3;
    vec2 hit = vec2(hv[ua], hv[va]);
    vec2 slope = vec2(toLight[ua], toLight[va]) / max(abs(toLight[axis]), REFLECTOR_MIN_COS);
    CausticFootprint footprint = causticFootprint(vec2(xu[ua], xu[va]) - hit, vec2(xv[ua], xv[va]) - hit, slope, discWidth);
#ifdef CAUSTIC_MATERIAL_BLUR
    // 幅だけを変え、正規化した足跡で同じ光束を積む
    footprint.width *= materialBlur;
#endif
    float width = maxOf(footprint.width);
    bool coarse = width * 16.0 > CAUSTIC_FINE_MAX;
    int size = coarse ? 4 : 16;
    int offset = coarse ? REFLECTOR_CAUSTIC_COARSE : REFLECTOR_CAUSTIC_HEAD;
#ifdef REFLECTOR_CAUSTIC_PAGES
    for (int pages = REFLECTOR_CAUSTIC_TOP_PAGES; pages > 1; pages /= 4) {
        int level = pages * REFLECTOR_CAUSTIC_PAGE_SIDE;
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
    #if REFLECTOR_CAUSTIC_PHOTONS > 64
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
    for (int ty = t0.y; ty <= t1.y; ty++) {
        for (int tx = t0.x; tx <= t1.x; tx++) {
            ivec2 tile = ivec2(tx, ty);
            ivec3 tc = cell;
            tc[ua] += tx;
            tc[va] += ty;
            bool samePlane = tile == ivec2(0) || (reflectorCausticFullBlock(reflectorBlockId(tc)) &&
                                                  !reflectorCausticFullBlock(reflectorBlockId(tc + ivec3(hn))));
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
            int base = causticClaim(tc, axis, positive);
            if (base < 0) continue;
            uint lum = uint(clamp(directionWeight * share, 1.0, 65535.0));
            atomicMax(lightBins.causticTiles[base + 1], (lum << 16u) | (oct.y << 8u) | oct.x);
            int tileSize = size;
            vec2 al = a - vec2(start);
            vec2 bl = b - vec2(start);
            CausticRaster localRaster = raster;
            localRaster.center -= vec2(start);
            vec3 amount = add;
#ifdef REFLECTOR_CAUSTIC_PAGES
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
                    atomicOr(lightBins.causticTiles[base + REFLECTOR_CAUSTIC_FINE_MASK], 1u << uint(reflectorCausticPageLevel(size)));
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
#ifdef REFLECTOR_CAUSTIC_PAGES
                    if (tileSize > REFLECTOR_CAUSTIC_PAGE_SIDE) {
                        ivec2 t = ivec2(i, j);
                        ivec2 p = t / REFLECTOR_CAUSTIC_PAGE_SIDE - page0;
                        t %= REFLECTOR_CAUSTIC_PAGE_SIDE;
                        idx = pages[p.x + 2 * p.y] + (t.y * REFLECTOR_CAUSTIC_PAGE_SIDE + t.x) * 3;
                    }
#endif
                    if (v.r > 0u) atomicAdd(lightBins.causticTiles[idx], v.r);
                    if (v.g > 0u) atomicAdd(lightBins.causticTiles[idx + 1], v.g);
                    if (v.b > 0u) atomicAdd(lightBins.causticTiles[idx + 2], v.b);
                }
            }
        }
    }
}

/*
 * 光源 s (0 = 天体、1 から点光源の枠) の、このグループの面の光子を積む。天体と点光源で本文を 1 つにする (呼ぶ所ごとにトレースと積み込みが展開される)
 * 点光源: 光子ごとに光の来る向きが違い、隣の光子もそれぞれの向きで反射させるので、光源からの広がりも足跡に入る。
 * 面の点の照度は光源の減衰と片面の門、面から光源へのトレースの遮り
 */
void emitCausticPhoton(ivec3 cell, int id, int kind, float sourceWeight, uint lampGroups, int s) {
    bool directional = s == 0;
    vec3 lightDir = vec3(0.0, 1.0, 0.0);
    vec3 sunIrr = vec3(0.0);
    float sunSize = 0.0;
    LightInstance lamp;
    lamp.posRadius = vec4(0.0);
    lamp.colorSize = vec4(0.0);
    bool hand = false;
    uint groups = CAUSTIC_GROUPS_PER_SIDE;
    // 点光源の遮りを光子ごとに辿るか (面の 5 本が割れた時だけ)
    bool traceLamp = false;
    int face = -1;
    if (directional) {
#ifdef CAUSTIC_EMIT_SUN
        LightSample sun = getCelestialLight();
        lightDir = sun.direction;
        sunIrr = sun.irradiance * REFLECTOR_SUN_STRENGTH;
        sunSize = sun.angularSize * REFLECTOR_CAUSTIC_SUN_BLUR;
#endif
        if (maxOf(sunIrr) <= 0.0) return;
    } else {
#ifdef REFLECTOR_CAUSTIC_LAMPS
        lamp.posRadius = causticLampPos[s - 1];
        lamp.colorSize = causticLampColor[s - 1];
        hand = ((causticLampHands >> uint(s - 1)) & 1u) != 0u;
        groups = lampGroups;
        face = causticLampFace[s - 1];
        uint vis = causticLampVis[s - 1];
        if ((vis >> CAUSTIC_LAMP_BLOCKED_SHIFT) == CAUSTIC_LAMP_VIS_ALL) return;
        traceLamp = (vis & CAUSTIC_LAMP_VIS_ALL) != CAUSTIC_LAMP_VIS_ALL;
#endif
    }
    if (gl_WorkGroupID.x >= groups * groups) return;
    vec3 center = vec3(cell) + 0.5;
    if (directional) face = causticLitFace(true, lightDir, vec3(0.0), center);
    if (face < 0) return;
    vec3 N = reflectorFaceNormal(face);
    int axis = reflectorFaceAxis(face);
    // 面の前が固体・反射体なら面は隠れている (reflectorProbe の手前のセルと同じ判定)
    int fid = reflectorBlockId(cell + ivec3(N));
    if (reflectorCausticFullBlock(fid)) return;
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (kind == REFLECTOR_KIND_GLASS && reflectorKind(fid) == REFLECTOR_KIND_GLASS) return;
#endif

    vec3 U, V;
    reflectorFaceBasis(axis, N[axis], U, V);
    // 歪みを決める面番号と底面の向きは、ガラスの透過側とそろえる
    int facetFace = axis * 2 + (N[axis] < 0.0 ? 1 : 0);
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (kind == REFLECTOR_KIND_GLASS && N.y < 0.0) V = -V;
#endif
    ivec2 pi = ivec2(gl_WorkGroupID.x % groups, gl_WorkGroupID.x / groups) * 16 + ivec2(gl_LocalInvocationID.xy);
    float du = 1.0 / (16.0 * float(groups));
    vec2 uv = (vec2(pi) + 0.5) * du;
    vec2 stepUv = vec2(du);
    float faceOffset = 0.5;
#ifdef REFLECTOR_GLASS_CAUSTIC
    if (causticPaneAxis >= 0) {
        vec2 ends = causticPaneEnds;
        if (U.x + U.z < 0.0) ends = 1.0 - ends.yx;
        uv.x = mix(ends.x, ends.y, uv.x);
        stepUv.x *= ends.y - ends.x;
        faceOffset = GLASS_PANE_HALF_THICKNESS;
    }
#endif
    vec3 q = center + faceOffset * N + (uv.x - 0.5) * U + (uv.y - 0.5) * V;
    ReflectorFacet f = causticFacet(kind, id, cell, facetFace, uv, U);
    if (f.bright <= 0.0) return;
    vec3 n = causticNormal(f.tilt, N, U, V);
    // 隣の光子の線 (足跡)。同じ面の上の u, v に 1 つ先
    vec3 ou = q + U * stepUv.x;
    vec3 ov = q + V * stepUv.y;
    vec3 L = lightDir;
    vec3 Lu = lightDir;
    vec3 Lv = lightDir;
    float lampDist = 0.0;
    if (!directional) {
        lampDist = length(lamp.posRadius.xyz - q);
        if (lampDist >= lamp.posRadius.w) return;
        L = normalize(lamp.posRadius.xyz - q);
        Lu = normalize(lamp.posRadius.xyz - ou);
        Lv = normalize(lamp.posRadius.xyz - ov);
    }
    float cosI = dot(n, L);
    float cosN = dot(N, L);
    if (cosI <= 0.0 || cosN <= 0.0) return;
    vec3 r = reflect(-L, n);
    if (dot(r, N) <= REFLECTOR_MIN_COS) return;
    vec3 o = q + N * REFLECTOR_FACE_OFFSET;
    // 面の点の照度 (光源の色・強さ込み)。タイルは照度 x 露出で持つ (reflectorCausticUnit)
    vec3 incident = vec3(0.0);
    // 光源の見かけの半径 (ラジアン)。足跡の最小の幅
    float discRadius = sunSize;
    float lampNear = max(lampDist, CAUSTIC_LAMP_NEAR);
    if (directional) {
#ifdef CAUSTIC_EMIT_SUN
        vec3 qPlayer = voxelToPlayer(q);
        incident = sunIrr * (reflectorSunVisibility(qPlayer, N) * getCloudShadow(qPlayer));
#endif
    } else {
        incident = lamp.colorSize.rgb * (lightFalloff(lampDist, lamp.posRadius.w) * lightOneSidedGate(lamp, q) * REFLECTOR_BLOCKLIGHT_STRENGTH);
        if (maxOf(incident) <= 0.0) return;
        if (traceLamp) {
            float skipEnd;
            uint flags = reflectorLampTraceFlags(lamp, hand, skipEnd);
            incident *= traceVisibilityNear(o, lamp.posRadius.xyz, flags, 0.5, 0.0, skipEnd);
        }
        discRadius = lightSourceSize(lamp) / lampNear;
    }
    if (maxOf(incident) <= 0.0) return;
    vec2 tiltU = causticFacet(kind, id, cell, facetFace, uv + vec2(stepUv.x, 0.0), U).tilt;
    vec2 tiltV = causticFacet(kind, id, cell, facetFace, uv + vec2(0.0, stepUv.y), U).tilt;
    vec3 ru = reflect(-Lu, causticNormal(tiltU, N, U, V));
    vec3 rv = reflect(-Lv, causticNormal(tiltV, N, U, V));
    vec3 e = reflectorReflectance(kind, id, cell, cosI) * incident * (cosN * stepUv.x * stepUv.y * f.bright * reflectorCausticUnit());
    // 点光源は届く距離の残りまで。鏡像の距離 (光源 -> 面 -> 受ける面) が届く距離を越えると平面の経路も 0
    float maxPath = directional ? REFLECTOR_CAUSTIC_DISTANCE : min(REFLECTOR_CAUSTIC_DISTANCE, lamp.posRadius.w - lampDist);
    float falloffAtFace = directional ? 1.0 : lightFalloff(lampDist, lamp.posRadius.w);
    float path = 0.0;
    for (int hop = 0; hop < REFLECTOR_CAUSTIC_HOPS; hop++) {
        vec3 hv, hn, transmit;
        int hb;
        uint traceFlags = reflectorTraceFlags();
#ifdef REFLECTOR_GLASS_CAUSTIC
        if (hop == 0 && causticPaneAxis >= 0) traceFlags |= TRACE_SKIP_START_TINT;
#endif
        if (!traceVoxelRayWithVisibility(o, r, maxPath - path, traceFlags, transmit, hv, hn, hb)) return;
        int a = reflectorCausticAxis(hn);
        if (a < 0 || !reflectorCausticFullBlock(hb)) return;
        path += length(hv - q);
        float pathWeight = reflectorCausticPathWeight(path);
        if (pathWeight <= 0.0) return;
        /*
         * 点光源の光子の広がりは逆二乗 ((D + d) / D)^2 で、平面の経路は鏡像の距離の減衰 lightFalloff(D + d) を使う。
         * 着いた所で比を掛けて、平面の帯と同じ明るさにそろえる (lightFalloff は遠くを持ち上げた形で、逆二乗より緩い)
         */
        float spread = directional ? 1.0 : lightFalloff(lampDist + path, lamp.posRadius.w) / falloffAtFace * sqr((lampNear + path) / lampNear);
        vec3 xu = causticOnPlane(ou, ru, a, hv[a]);
        vec3 xv = causticOnPlane(ov, rv, a, hv[a]);
        float weight = sourceWeight * pathWeight * voxelEdgeFade(hv, REFLECTOR_VOLUME_FADE) * spread;
        e *= transmit;
        if (maxOf(e) <= 0.0) return;
        uint photonSeed = 0u;
#if REFLECTOR_CAUSTIC_PHOTONS > 64
        uvec3 worldCell = uvec3(getCameraBlock() - VOXEL_HALF + cell);
        uint sourceSeed = pcgHash(worldCell.x ^ pcgHash(worldCell.y ^ pcgHash(worldCell.z)));
        photonSeed = pcgHash(sourceSeed ^ (uint(face + 6 * s) << 16u) ^ (uint(pi.y) << 8u) ^ uint(pi.x));
#endif
        causticDeposit(hv, hn, a, xu, xv, e * weight, -r, 2.0 * discRadius * path, photonSeed
#ifdef CAUSTIC_MATERIAL_BLUR
            , kind == REFLECTOR_KIND_METAL ? 0.01 * float(REFLECTOR_METAL_PATTERN_BLUR)
                : (kind == REFLECTOR_KIND_GEM ? 0.01 * float(REFLECTOR_GEM_PATTERN_BLUR) : 1.0)
#endif
        );
        if (hop + 1 == REFLECTOR_CAUSTIC_HOPS) break;

        int hitKind = reflectorKind(hb);
        if (hitKind != REFLECTOR_KIND_METAL && hitKind != REFLECTOR_KIND_GEM) break;
        ivec3 hitCell = ivec3(floor(hv - hn * REFLECTOR_CAUSTIC_INSET));
        e *= reflectorReflectance(hitKind, hb, hitCell, dot(-r, hn));
        r = reflect(r, hn);
        ru = reflect(ru, hn);
        rv = reflect(rv, hn);
        q = hv;
        o = hv + hn * REFLECTOR_FACE_OFFSET;
        ou = xu;
        ov = xv;
    }
}

void emitCausticSource(uint index) {
    if (gl_LocalInvocationIndex == 0u) selectCausticSource(index);
    barrier();
    if (causticSourceCode == 0u) return;
    ivec3 cell = causticSourceCell(causticSourceCode - 1u);
    int id = fetchVoxelBlockId(cell);
    int kind = reflectorKind(id);
    float sourceWeight = reflectorCausticSourceWeight(cell, causticSourceCutoff);
    int sources = 1;
    uint lampGroups = 0u;
#ifdef REFLECTOR_CAUSTIC_LAMPS
    lampGroups = CAUSTIC_LAMP_GROUPS_PER_SIDE;
    // 点光源の区画のグループだけが、面と遮りの 5 本を先に求める (グループの番号で決まるので barrier はグループの全員が通る)
    if (gl_WorkGroupID.x < lampGroups * lampGroups) {
        sources += causticLampCount;
        uint t = gl_LocalInvocationIndex;
        if (t < uint(CAUSTIC_LAMP_SLOTS)) causticLampVis[t] = 0u;
        barrier();
        int s = int(t) / CAUSTIC_LAMP_VIS_SAMPLES;
        int k = int(t) % CAUSTIC_LAMP_VIS_SAMPLES;
        if (s < causticLampCount) {
            LightInstance lamp;
            lamp.posRadius = causticLampPos[s];
            lamp.colorSize = causticLampColor[s];
            vec3 center = vec3(cell) + 0.5;
            int face = causticLitFace(false, vec3(0.0), lamp.posRadius.xyz, center);
            if (k == 0) causticLampFace[s] = face;
            if (face >= 0) {
                vec3 N = reflectorFaceNormal(face);
                vec3 U, V;
                reflectorFaceBasis(reflectorFaceAxis(face), N[reflectorFaceAxis(face)], U, V);
                vec2 corner = k == 0 ? vec2(0.0) : vec2((k & 1) == 0 ? -1.0 : 1.0, k < 3 ? -1.0 : 1.0) * CAUSTIC_LAMP_VIS_INSET;
                float faceOffset = 0.5;
#ifdef REFLECTOR_GLASS_CAUSTIC
                if (causticPaneAxis >= 0) {
                    vec2 ends = causticPaneEnds;
                    if (U.x + U.z < 0.0) ends = 1.0 - ends.yx;
                    corner.x = mix(ends.x, ends.y, corner.x + 0.5) - 0.5;
                    faceOffset = GLASS_PANE_HALF_THICKNESS;
                }
#endif
                vec3 p = center + (faceOffset + REFLECTOR_FACE_OFFSET) * N + corner.x * U + corner.y * V;
                float skipEnd;
                uint flags = reflectorLampTraceFlags(lamp, ((causticLampHands >> uint(s)) & 1u) != 0u, skipEnd);
                vec3 vis = traceVisibilityNear(p, lamp.posRadius.xyz, flags, 0.5, 0.0, skipEnd);
                if (minOf(vis) >= 1.0) atomicOr(causticLampVis[s], 1u << uint(k));
                else if (maxOf(vis) <= 0.0) atomicOr(causticLampVis[s], 1u << (CAUSTIC_LAMP_BLOCKED_SHIFT + uint(k)));
            }
        }
        barrier();
    }
#endif
    // 光源の数は共有メモリの値なのでループは展開されず、本文は 1 つ
    for (int s = 0; s < sources; s++) emitCausticPhoton(cell, id, kind, sourceWeight, lampGroups, s);
}
#endif

void main() {
#ifdef REFLECTOR_CAUSTIC
    if (gl_WorkGroupID.x >= CAUSTIC_GROUPS_PER_SIDE * CAUSTIC_GROUPS_PER_SIDE) return;
    uint count = min(lightBins.causticList[REFLECTOR_CAUSTIC_COUNT], uint(REFLECTOR_CAUSTIC_CELLS));
    uint index = gl_WorkGroupID.z;
    #if REFLECTOR_CAUSTIC_CELLS <= 64
    if (index < count) emitCausticSource(index);
    #else
    // 上限を上げた時だけ同じグループを再利用し、既定で空のグループを増やさない
    for (; index < count; index += gl_NumWorkGroups.z) {
        emitCausticSource(index);
        barrier();
    }
    #endif
#endif
}
