#define SSBO_LIGHT_BINS_WRITE
#define GLASS_SPRITE_BAKE
//@include "/lib/light/glass_sprite.glsl"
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
#include "/lib/buffers/light_bins.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/ids/block_ids.glsl"
#include "/lib/ids/entity_ids.glsl"
#include "/lib/ids/light_ids.glsl"
#include "/lib/ids/material_ids.glsl"
#include "/lib/ids/reflector_ids.glsl"
#include "/lib/ids/id_decode.glsl"
#include "/lib/buffers/block_data.glsl"
#include "/lib/light/glass_coat.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/voxel_space.glsl"
#include "/lib/buffers/images.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/light/block_data.glsl"
#include "/lib/light/voxel_read.glsl"
#include "/lib/light/voxel_color.glsl"
#include "/lib/light/voxel.glsl"
#include "/lib/light/glass_sprite.glsl"
// END GENERATED includes

layout(local_size_x = 16, local_size_y = 16) in;
const ivec3 workGroups = ivec3(21, 1, 1);

#if TRANSLUCENT_BLOCK_MATERIAL == 2
uniform sampler2D waterTerrainAtlas;
shared float spriteHeights[GLASS_SPRITE_AREA];
shared vec2 spriteStats[GLASS_SPRITE_AREA];

#ifndef GLASS_REAL_HIGHLIGHTS
float glassHeightWithoutHighlights(int sprite, ivec2 t, vec4 rgba, vec2 center, vec2 halfUv, float lod) {
    // 透明と色付きのバニラの内側は同じ 5 マスだけアルファが高い。別の凹凸や霜まで均さない
    bool highlight = (t.x + t.y == 6 && t.x >= 2 && t.x <= 4)
        || (t.x + t.y == 25 && (t.x == 12 || t.x == 13));
    if (sprite < GLASS_CAUSTIC_SPRITE_TYPES && highlight) {
        const float alphaTolerance = 1.0 / 255.0;
        bool clearGlass = sprite == 0;
        float highlightAlpha = clearGlass ? 1.0 : 155.0 / 255.0;
        float baseAlpha = clearGlass ? 0.0 : 102.0 / 255.0;
        if (abs(rgba.a - highlightAlpha) < alphaTolerance) {
            vec4 base = sampleGlassSprite(waterTerrainAtlas, t + ivec2(1, 0), center, halfUv, lod);
            if (abs(base.a - baseAlpha) < alphaTolerance) return glassSpriteHeight(base);
        }
    }
    return glassSpriteHeight(rgba);
}
#endif
#endif

void main() {
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    int sprite = int(gl_WorkGroupID.x);
    if (lightBinsGlass.glassSpriteScale[sprite] != GLASS_SPRITE_PENDING) return;
    int base = sprite * GLASS_SPRITE_AREA;
    vec2 center = uintBitsToFloat(uvec2(lightBinsGlass.glassSprite[base], lightBinsGlass.glassSprite[base + 1]));
    vec2 halfUv = uintBitsToFloat(uvec2(lightBinsGlass.glassSprite[base + 2], lightBinsGlass.glassSprite[base + 3]));
    float lod = log2(max(maxOf(2.0 * halfUv * vec2(textureSize(waterTerrainAtlas, 0))) / float(GLASS_SPRITE_SIDE), 1.0));
    int lane = int(gl_LocalInvocationIndex);
    ivec2 t = ivec2(gl_LocalInvocationID.xy);
#ifdef GLASS_REAL_HIGHLIGHTS
    float height = glassSpriteHeight(sampleGlassSprite(waterTerrainAtlas, t, center, halfUv, lod));
#else
    float height = glassHeightWithoutHighlights(sprite, t, sampleGlassSprite(waterTerrainAtlas, t, center, halfUv, lod), center, halfUv, lod);
#endif
    spriteHeights[lane] = height;
    barrier();

    // 各マスを 1 度だけアトラスから読み、勾配の 25 タップはワークグループで使い回す
    int rim = int(sprite < GLASS_CAUSTIC_SPRITE_TYPES);
    vec2 gradient = vec2(0.0);
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            // 枠の高さが畳み込みで隣のマスに広がると、接続した面に格子が残る
            ivec2 tap = clamp(t + ivec2(x, y), ivec2(rim), ivec2(GLASS_SPRITE_SIDE - 1 - rim));
            float h = spriteHeights[tap.y * GLASS_SPRITE_SIDE + tap.x];
            gradient += vec2(x, y) * (glassGauss(x) * glassGauss(y) * h / (0.9 * 0.9));
        }
    }
    bool interior = all(greaterThan(t, ivec2(0))) && all(lessThan(t, ivec2(GLASS_SPRITE_SIDE - 1)));
    spriteStats[lane] = vec2(maxOf(abs(gradient)), interior ? height : 0.0);
    barrier();
    for (int stride = GLASS_SPRITE_AREA / 2; stride > 0; stride /= 2) {
        if (lane < stride) {
            vec2 other = spriteStats[lane + stride];
            spriteStats[lane] = vec2(max(spriteStats[lane].x, other.x), spriteStats[lane].y + other.y);
        }
        barrier();
    }

    const float maxSlope = 0.15;
    const float minGradient = 1e-3;
    const float innerArea = float((GLASS_SPRITE_SIDE - 2) * (GLASS_SPRITE_SIDE - 2));
    const float frostContrast = 0.045;
    // 氷の白い筋と地のアルファの差はガラスより小さい
    const float iceFrostContrast = 0.018;
    uint h = uint(round(height * 255.0));
    float contrast = sprite == GLASS_ICE_SPRITE ? iceFrostContrast : frostContrast;
    float mean = spriteStats[0].y / innerArea;
    bool frost = sprite <= GLASS_ICE_SPRITE && float(h) / 255.0 > mean + contrast;
    // 氷は泡に使う平均との差を先に取っておくと、層ごとに読む語が 1 個で済む
    if (sprite == GLASS_ICE_SPRITE) h = uint(round(saturate((height - mean) / GLASS_SPRITE_VOLUME_CONTRAST) * 255.0));
    uint word = packSnorm2x16(gradient * (maxSlope / max(spriteStats[0].x, minGradient)));
    uint gradX = ((word & 0xffffu) + 16u) & 0xffe0u;
    uint gradY = ((word >> 16u) + 8u) & 0xfff0u;
    // 下位に高さ (氷は泡の濃さ) と霜をまとめると、面は同じ語を 1 回だけ読めばよい
    lightBinsGlass.glassSprite[base + lane] = gradX | (gradY << 16u) | (h & 0xfu) | ((h & 0xf0u) << 12u)
        | (frost ? GLASS_SPRITE_FROST : 0u);
    uint state = GLASS_SPRITE_READY;
    if (sprite == GLASS_ICE_SPRITE) {
        // 泡の模様を画素で分けられない遠くの氷は、模様の平均の濁りで描く
        barrier();
        spriteStats[lane].x = float(h);
        barrier();
        for (int stride = GLASS_SPRITE_AREA / 2; stride > 0; stride /= 2) {
            if (lane < stride) spriteStats[lane].x += spriteStats[lane + stride].x;
            barrier();
        }
        state |= uint(round(spriteStats[0].x / float(GLASS_SPRITE_AREA))) << GLASS_SPRITE_MEAN_SHIFT;
    }
    if (lane == 0) lightBinsGlass.glassSpriteScale[sprite] = state;
#endif
}
