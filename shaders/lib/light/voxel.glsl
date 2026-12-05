/*
 * ボクセルの読み書き (light モジュール)
 * 書き込みは shadow パス (地形: 頂点シェーダー / エンティティ: ジオメトリシェーダー) からのみ
 */
#ifndef LIGHT_VOXEL_GLSL
#define LIGHT_VOXEL_GLSL

//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/light/voxel_color.glsl"

const uint VOXEL_ENTITY_MASK = 0x00FFu; // 全エンティティ (自分を含む) の 2x2x2 サブセル占有
const uint VOXEL_PLAYER_MASK = 0xFF00u; // 自分 (current_player) だけのサブセル占有
const uint VOXEL_GI_ENTITY_SHIFT = 24u;  // GI だけを遮る額縁の占有 (標準の影には混ぜない)

uint packVoxelBlock(int voxelId, int emission) {
    return uint(voxelId & 0xFFF) | (uint(clamp(emission, 0, 15)) << 12u);
}
// 上位 16 bit は面の色 (lib/light/voxel_color.glsl) なので 4 bit で切る
int unpackVoxelEmission(uint v) { return int((v >> 12u) & 15u); }

// ボクセルのセルが、ID の無い発光ブロックの光源か (floodfill が種と光源リストに登録し、GI の発光には足さない)
bool isGenericLightVoxel(uint v) { return isGenericEmitter(unpackVoxelBlockId(v), unpackVoxelEmission(v)); }

uint readVoxelBlock(ivec3 cell) {
    if (!isInVoxelVolume(cell)) return 0u;
    return texelFetch(voxelBlockSampler, cell, 0).r;
}

uint readVoxelEntity(ivec3 cell) {
    if (!isInVoxelVolume(cell)) return 0u;
    return texelFetch(voxelEntitySampler, cell, 0).r;
}

// 光を完全に通さないボクセルか (floodfill の壁)。部分形状・植物・半透明は通す (部分形状の面は getShapeCoveredFaces)
bool isVoxelOpaque(int voxelId) {
    if (isPlainSolidBlock(voxelId) || (voxelId >= 10 && voxelId < 100)) return true;
    int light = getBlockLightIndex(voxelId);
    return light != LIGHT_NONE && (getLightDef(light).info.x & LIGHT_FLAG_OCCLUDES) != 0u;
}

// 部分形状のうち、形状判定なしでも完全なブロックとして遮るもの (階段は 3/4 が埋まっている。閉じたドア・トラップドアは薄いが光は遮る)
bool isShapeOccluderWithoutTrace(int voxelId) {
    return (voxelId >= BLOCK_STAIRS_FIRST && voxelId <= BLOCK_STAIRS_LAST)
        || (voxelId >= BLOCK_STAIRS_INNER_FIRST && voxelId <= BLOCK_STAIRS_INNER_LAST)
        || (voxelId >= BLOCK_PANEL_CLOSED_FIRST && voxelId <= BLOCK_PANEL_CLOSED_LAST)
        || reflectorPanelClosed(voxelId);
}

/*
 * floodfill が 1 セル通過する時の透過率。葉は光を弱める (バニラも葉で 1 段減衰する)
 * 部分形状は方向によらず通す (ハーフブロックの下に光が回り込まないと不自然に暗くなるため)
 */
const float FLOOD_LEAVES_TRANSMITTANCE = 0.7;

/*
 * ブロックライトがガラスなど色の付いた半透明のセルを通る時の透過率の色の濃さ (LIGHT_TRANSLUCENT_TINT_SATURATION)。
 * floodfill と光源の影のレイで共有する。輝度を保って掛け、0 で灰色 (白い光が暗くなって通る)。水の吸収は色の濃さを変えない
 */
vec3 voxelTintTransmittance(int voxelId, vec3 t) {
    if (voxelId == BLOCK_WATER) return t;
    return min(applySaturation(t, LIGHT_TRANSLUCENT_TINT_SATURATION), 1.0);
}

vec3 floodCellTransmittance(int voxelId) {
    if (voxelId == BLOCK_LEAVES) return vec3(FLOOD_LEAVES_TRANSMITTANCE);
    if (isTintBlock(voxelId)) {
        vec4 t = getTint(getTintIndex(voxelId));
#if TRANSLUCENT_BLOCK_MATERIAL > 0
        return t.rgb;
#else
        return voxelTintTransmittance(voxelId, t.rgb * (1.0 - t.a));
#endif
    }
    return vec3(1.0);
}

// ボクセル内の位置 [0,1)^3 -> サブセルのビット (下位 8bit 用)
uint entitySubcellBit(vec3 voxelPos) {
    ivec3 s = clamp(ivec3(fract(voxelPos) * 2.0), ivec3(0), ivec3(1));
    return 1u << uint(s.x + s.y * 2 + s.z * 4);
}

/*
 * 地形の頂点からボクセルへ書く (shadow.vsh)
 * cell: 頂点の位置 (揺れ適用前) に at_midBlock.xyz / 64 を足したブロック中心のセル
 * 下位 16 bit (ID と発光) は同じブロックの全頂点が同じ値を書く。上位 16 bit の面の色 (lib/light/voxel_color.glsl) は面ごとに違うので、
 * imageStore で書くと最後に描いた面がフレームごとに入れ替わってちらつく。不透明の段は imageAtomicMax で、上向きの面の色 (bit 15) を優先して
 * 面の描く順によらず同じ値にする。半透明の段 (水・ガラス) は上書きするが、方式 D の水は先に描いた地形を残す
 * 呼ぶプログラムは IMG_VOXEL_BLOCK を定義する (lib/buffers/images.glsl)
 * vertexUv / midUv: 頂点の UV と面のスプライトの中心 (mc_midTexCoord)、tint: 頂点色 (草・葉・水のバイオームの色)、up: 上向きの面か
 */
#if defined IMG_VOXEL_BLOCK && defined WATER_VOXEL_FACE_VERTEX
#if RAY_WATER_SHAPE_FACES
void voxelizeWaterQuad(ivec3 cell, int emission) {
    if (!isInVoxelVolume(cell)) return;
    uint old = imageAtomicCompSwap(voxelBlockImg, cell, 0u, packVoxelBlock(BLOCK_WATER, emission));
    // 水に浸かった地形の ID と色を残し、流体面があったことだけを別に印す
    if (voxelCanMarkWaterlogged(unpackVoxelBlockId(old)) && (old & VOXEL_WATERLOGGED) == 0u) {
        imageAtomicOr(voxelBlockImg, cell, VOXEL_WATERLOGGED);
    }
}
#endif
// Iris 1.11 + Sodium 0.9 の mid UV の読み直し (gbuffers_solid.vsh と同じ。範囲外の値は float のビット列 / 32768)
const float VOXEL_MID_UV_FIXED_SCALE = 32768.0;
vec2 decodeTerrainMidUv(vec2 midUv) {
    if (any(greaterThan(midUv, vec2(2.0)))) return uintBitsToFloat(uvec2(midUv * VOXEL_MID_UV_FIXED_SCALE)) / VOXEL_MID_UV_FIXED_SCALE;
    return midUv;
}

#ifdef GI_BOUNCE_TEXTURE
// 面の平均の色を取る格子の 1 辺のタップ数。ミップが無い (ミップマップ 0) 時も 16 点の平均になる
const int VOXEL_COLOR_TAPS = 4;
// アルファの和がこれ未満の面 (ほぼ透明) は色を書かない
const float VOXEL_COLOR_MIN_COVERAGE = 1e-3;

/*
 * 面のテクスチャの平均の色 (線形、アルファで重み付け)。色が取れなければ a = 0
 * 各タップは面を 4x4 に分けたマスの中心で、マスの大きさのミップを読む (16px のスプライトは lod 2 の 1 テクセル = 4x4 の平均)
 */
vec4 sampleTerrainFaceAlbedo(vec2 vertexUv, vec2 midUv, vec3 tint) {
    midUv = decodeTerrainMidUv(midUv);
    vec2 halfUv = abs(vertexUv - midUv);
    vec2 cellUv = halfUv * (2.0 / float(VOXEL_COLOR_TAPS));
    float lod = log2(max(maxOf(cellUv * vec2(atlasSize)), 1.0));
    vec4 sum = vec4(0.0);
    for (int y = 0; y < VOXEL_COLOR_TAPS; y++) {
        for (int x = 0; x < VOXEL_COLOR_TAPS; x++) {
            vec2 uv = midUv - halfUv + cellUv * (vec2(x, y) + 0.5);
            vec4 t = textureLod(gtexture, uv, lod);
            sum += vec4(srgbToLinear(t.rgb * tint) * t.a, t.a);
        }
    }
    return sum.a < VOXEL_COLOR_MIN_COVERAGE ? vec4(0.0) : vec4(sum.rgb / sum.a, 1.0);
}
#endif

void voxelizeTerrainVertex(ivec3 cell, int blockId, float emissionLevel, vec2 vertexUv, vec2 midUv, vec3 tint, bool up, bool replace) {
    if (!isInVoxelVolume(cell)) return;
    int voxelId = blockIdToVoxelId(blockId);
    uint v = packVoxelBlock(voxelId, int(emissionLevel + 0.5));
#if !RAY_WATER_SHAPE_FACES
    // 書き手だけが方式を選べば、照明と水面を読むパスは屈折方式を変えても再リンクしなくてよい
    if (voxelCanMarkWaterlogged(voxelId)) v &= ~VOXEL_WATERLOGGED;
#endif
#ifdef GI_BOUNCE_TEXTURE
    vec4 face = sampleTerrainFaceAlbedo(vertexUv, midUv, tint);
    // 色の付いた固体の反射率 (ALBEDO_*_STRENGTH) を G バッファと同じく掛ける (テラコッタは表の平均の最大成分で同じ倍率)
    if (face.a > 0.0) v |= packVoxelColor(applyColorBlockAlbedo(voxelId, face.rgb, colorBlockMeanMax(voxelId)), up) << VOXEL_COLOR_SHIFT;
    if (!replace) {
        imageAtomicMax(voxelBlockImg, cell, v);
        return;
    }
#endif
    imageStore(voxelBlockImg, cell, uvec4(v));
}
#endif

/*
 * エンティティの三角形をボクセルの表面占有として書く (shadow_entities.gsh / shadow_block.gsh)
 * 閉じた箱の表面だけ埋めれば、箱を横切るレイは必ず表面セルを通るので遮蔽判定には十分
 * 呼ぶプログラムは IMG_VOXEL_ENTITY を定義する
 */
// サンプル間隔 = サブセル (0.5 ブロック) の半分。これより粗いと斜めの面に穴が開く
const float ENTITY_VOXEL_SAMPLES_PER_BLOCK = 4.0;
// 1 辺あたりの分割上限。巨大な三角形 (エンダードラゴン等) で GS が重くなり過ぎないように
const int ENTITY_VOXEL_MAX_SPLIT = 16;

#ifdef IMG_VOXEL_ENTITY
void voxelizeEntityTriangle(vec3 p0, vec3 p1, vec3 p2, bool isCurrentPlayer, bool giOnly) {
    vec3 v0 = playerToVoxel(p0);
    vec3 v1 = playerToVoxel(p1);
    vec3 v2 = playerToVoxel(p2);
    // 体積の外の三角形は丸ごと捨てる (遠くのエンティティで無駄な atomic を出さない)
    vec3 lo = min(v0, min(v1, v2));
    vec3 hi = max(v0, max(v1, v2));
    if (any(greaterThanEqual(lo, vec3(VOXEL_SIZE))) || any(lessThan(hi, vec3(0.0)))) return;

    float edge = max(length(v1 - v0), max(length(v2 - v0), length(v2 - v1)));
    int n = clamp(int(ceil(edge * ENTITY_VOXEL_SAMPLES_PER_BLOCK)), 1, ENTITY_VOXEL_MAX_SPLIT);
    uint playerShift = isCurrentPlayer ? 8u : 0u;
    // 直前に書いたセル・ビットと同じなら atomic を省く (小さい三角形はほぼ全サンプルが同じサブセルに落ちる)
    ivec3 lastCell = ivec3(-1);
    uint lastBit = 0u;
    for (int i = 0; i <= n; i++) {
        for (int j = 0; j <= n - i; j++) {
            vec3 p = v0 + (v1 - v0) * (float(i) / float(n)) + (v2 - v0) * (float(j) / float(n));
            ivec3 cell = ivec3(floor(p));
            if (!isInVoxelVolume(cell)) continue;
            uint bit = entitySubcellBit(p);
            if (cell == lastCell && bit == lastBit) continue;
            lastCell = cell;
            lastBit = bit;
            imageAtomicOr(voxelEntityImg, cell, giOnly ? bit << VOXEL_GI_ENTITY_SHIFT : bit | (bit << playerShift));
        }
    }
}
#endif

#endif
