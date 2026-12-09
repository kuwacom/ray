#ifndef LIGHT_GLASS_SPRITE_GLSL
#define LIGHT_GLASS_SPRITE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/glass_coat.glsl"
//@include "/lib/light/voxel.glsl"

#if TRANSLUCENT_BLOCK_MATERIAL == 2 || defined GLASS_CAUSTIC || defined REFLECTOR_GLASS_CAUSTIC
bool glassCausticPane(int id) {
    return id == BLOCK_GLASS_PANE || (id >= BLOCK_STAINED_GLASS_PANE && id < BLOCK_STAINED_GLASS_PANE + 16);
}

int glassCausticSpriteIndex(int id) {
    if (id == BLOCK_GLASS || id == BLOCK_GLASS_PANE) return 0;
    if (id >= BLOCK_STAINED_GLASS && id < BLOCK_STAINED_GLASS + 16) return 1 + id - BLOCK_STAINED_GLASS;
    if (id >= BLOCK_STAINED_GLASS_PANE && id < BLOCK_STAINED_GLASS_PANE + 16) return 1 + id - BLOCK_STAINED_GLASS_PANE;
    return -1;
}

#ifdef GLASS_CAUSTIC
bool glassCausticTarget(int id) {
#ifdef RAY_GLASS_ANY_MIRROR
    if (isMirrorGlass(id)) return false;
#endif
#ifndef GLASS_CAUSTIC_PANES
    if (glassCausticPane(id)) return false;
#endif
    int sprite = glassCausticSpriteIndex(id);
#ifdef TRANSLUCENT_BLOCK_CAUSTIC_CLEAR
    if (sprite == 0) return true;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE >= 2
    if (id == BLOCK_ICE) return true;
#endif
#endif
#ifdef GLASS_CAUSTIC_STAINED
    if (sprite > 0) return true;
#endif
    return false;
}
#endif

#if TRANSLUCENT_BLOCK_MATERIAL == 2
const int GLASS_ICE_SPRITE = GLASS_CAUSTIC_SPRITE_TYPES;
// 氷のベイク状態 (glassSpriteScale) の上位に、ベイクが泡の濃さの平均 (8 bit) を置く
const uint GLASS_SPRITE_MEAN_SHIFT = 8u;
#endif

int glassSpriteIndex(int id) {
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    if (id == BLOCK_ICE) return GLASS_ICE_SPRITE;
    if (id == BLOCK_SLIME) return GLASS_CAUSTIC_SPRITE_TYPES + 1;
    if (id == BLOCK_HONEY) return GLASS_CAUSTIC_SPRITE_TYPES + 2;
    if (id == BLOCK_TINTED_GLASS) return GLASS_CAUSTIC_SPRITE_TYPES + 3;
#endif
    return glassCausticSpriteIndex(id);
}
#endif

#ifdef GLASS_CAUSTIC_SPRITE
#if TRANSLUCENT_BLOCK_MATERIAL == 2
const uint GLASS_SPRITE_FROST = 0x10u;
const uint GLASS_SPRITE_SLOPE_MASK = 0xfff0ffe0u;
const float GLASS_SPRITE_VOLUME_CONTRAST = 0.10;

float glassSpriteBubble(uint word) {
    return float((word & 0xfu) | ((word >> 12u) & 0xf0u)) * (1.0 / 255.0);
}

float glassSpriteMeanBubble(int i) {
    return float(lightBinsGlass.glassSpriteScale[i] >> GLASS_SPRITE_MEAN_SHIFT) * (1.0 / 255.0);
}

// 表の傾きはベイク時に正規化済み。面も光子も同じ語の傾きを読む
vec2 glassSurfaceTilt(uint word) {
    return unpackSnorm2x16(word & GLASS_SPRITE_SLOPE_MASK);
}
#endif

uint glassSpriteWord(int i, ivec2 t) {
    return lightBinsGlass.glassSprite[i * GLASS_SPRITE_AREA + t.y * GLASS_SPRITE_SIDE + t.x];
}

ivec2 glassSpriteTexel(vec2 uv) {
    return clamp(ivec2(uv * float(GLASS_SPRITE_SIDE)), ivec2(0), ivec2(GLASS_SPRITE_SIDE - 1));
}

vec2 glassSpriteTiltTexel(int i, ivec2 t) {
    uint word = glassSpriteWord(i, t);
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    return glassSurfaceTilt(word);
#else
    return unpackSnorm2x16(word);
#endif
}

vec2 glassSpriteTilt(int i, vec2 uv) {
#if TRANSLUCENT_BLOCK_MATERIAL != 2
    uint scale = lightBinsGlass.glassSpriteScale[i];
    if (scale == 0u) return vec2(0.0);
#endif
    vec2 p = clamp(uv * float(GLASS_SPRITE_SIDE) - 0.5, vec2(0.0), vec2(GLASS_SPRITE_SIDE - 1));
    ivec2 a = min(ivec2(p), ivec2(GLASS_SPRITE_SIDE - 2));
    vec2 f = p - vec2(a);
    vec2 tilt = mix(mix(glassSpriteTiltTexel(i, a), glassSpriteTiltTexel(i, a + ivec2(1, 0)), f.x),
                    mix(glassSpriteTiltTexel(i, a + ivec2(0, 1)), glassSpriteTiltTexel(i, a + 1), f.x), f.y);
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    return tilt;
#else
    return tilt * uintBitsToFloat(scale);
#endif
}

#if (defined GLASS_SPRITE_WRITE && TRANSLUCENT_BLOCK_MATERIAL != 2) || defined GLASS_SPRITE_BAKE
vec4 sampleGlassSprite(sampler2D atlas, ivec2 t, vec2 center, vec2 halfUv, float lod) {
    vec2 uv = (vec2(t) + 0.5) / float(GLASS_SPRITE_SIDE);
    return textureLod(atlas, center + (2.0 * uv - 1.0) * halfUv, lod);
}

float glassGauss(int x) {
    int d = abs(x);
    return d == 0 ? 0.446 : (d == 1 ? 0.239 : 0.038);
}

float glassSpriteHeight(vec4 rgba) {
    return rgba.a * (0.7 + 0.3 * luminance(rgba.rgb));
}
#endif

#if defined GLASS_SPRITE_WRITE && TRANSLUCENT_BLOCK_MATERIAL != 2
vec2 glassTextureGradient(ivec2 t, vec2 center, vec2 halfUv) {
    vec2 grad = vec2(0.0);
    // ぼかしと勾配を一度の畳み込みにする。色のない透明な部分は高さ 0
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 offset = vec2(x, y);
            ivec2 tap = clamp(t + ivec2(x, y), ivec2(0), ivec2(GLASS_SPRITE_SIDE - 1));
            float h = glassSpriteHeight(sampleGlassSprite(gtexture, tap, center, halfUv, 0.0));
            grad += offset * (glassGauss(x) * glassGauss(y) * h / (0.9 * 0.9));
        }
    }
    return grad;
}
#endif

#ifdef GLASS_SPRITE_WRITE
void storeGlassSprite(int id, vec2 vertexUv, vec2 midUv, vec3 normal, vec3 midBlock) {
    int i = glassSpriteIndex(id);
    if (i < 0 || lightBinsGlass.glassSpriteScale[i] != 0u) return;
    bool pane = glassCausticPane(id);
    if (pane) {
        // 腕の広い面だけが本体と同じスプライト。板の上面と腕の先端は別の縁の絵
        int axis = abs(normal.x) > 0.9 ? 0 : 2;
        if (abs(normal[axis]) < 0.9 || abs(abs(midBlock[axis]) - 4.0) > 0.5) return;
    }
    // Iris + Sodium の mid UV は頂点形式によって float のビット列で来る (sampleTerrainFaceAlbedo と同じ)
    midUv = decodeTerrainMidUv(midUv);
    vec2 halfUv = abs(vertexUv - midUv);
    if (pane) {
        // 板の UV は幅を切った四角形だが、縦はスプライト全体を覆う
        vec2 atlas = vec2(textureSize(gtexture, 0));
        float side = round(2.0 * halfUv.y * atlas.y);
        midUv.x = (floor(midUv.x * atlas.x / side) + 0.5) * side / atlas.x;
        halfUv = 0.5 * side / atlas;
    }
    if (atomicCompSwap(lightBinsGlass.glassSpriteScale[i], 0u, 1u) != 0u) return;
#if TRANSLUCENT_BLOCK_MATERIAL == 2
    // prepare が読むまでは未公開なので、使っていない表の先頭にアトラスの UV を預けられる
    int base = i * GLASS_SPRITE_AREA;
    lightBinsGlass.glassSprite[base] = floatBitsToUint(midUv.x);
    lightBinsGlass.glassSprite[base + 1] = floatBitsToUint(midUv.y);
    lightBinsGlass.glassSprite[base + 2] = floatBitsToUint(halfUv.x);
    lightBinsGlass.glassSprite[base + 3] = floatBitsToUint(halfUv.y);
#else
    const float maxSlope = 0.15;
    const float minGradient = 1e-3;
    float maxGrad = minGradient;
    for (int y = 0; y < GLASS_SPRITE_SIDE; y++) {
        for (int x = 0; x < GLASS_SPRITE_SIDE; x++) {
            ivec2 t = ivec2(x, y);
            vec2 grad = glassTextureGradient(t, midUv, halfUv);
            maxGrad = max(maxGrad, maxOf(abs(grad)));
            lightBinsGlass.glassSprite[i * GLASS_SPRITE_AREA + y * GLASS_SPRITE_SIDE + x] = packSnorm2x16(grad);
        }
    }
    lightBinsGlass.glassSpriteScale[i] = floatBitsToUint(maxSlope / maxGrad);
#endif
}
#endif
#endif

#endif
