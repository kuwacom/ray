#ifndef LIGHT_GLASS_SPRITE_GLSL
#define LIGHT_GLASS_SPRITE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/ids/block_ids.glsl"

#ifdef GLASS_CAUSTIC
bool glassCausticPane(int id) {
    return id == BLOCK_GLASS_PANE || (id >= BLOCK_STAINED_GLASS_PANE && id < BLOCK_STAINED_GLASS_PANE + 16);
}

int glassSpriteIndex(int id) {
    if (id == BLOCK_GLASS || id == BLOCK_GLASS_PANE) return 0;
    if (id >= BLOCK_STAINED_GLASS && id < BLOCK_STAINED_GLASS + 16) return 1 + id - BLOCK_STAINED_GLASS;
    if (id >= BLOCK_STAINED_GLASS_PANE && id < BLOCK_STAINED_GLASS_PANE + 16) return 1 + id - BLOCK_STAINED_GLASS_PANE;
    return -1;
}

bool glassCausticTarget(int id) {
#ifndef GLASS_CAUSTIC_PANES
    if (glassCausticPane(id)) return false;
#endif
    int sprite = glassSpriteIndex(id);
#ifdef GLASS_CAUSTIC_CLEAR
    if (sprite == 0) return true;
#endif
#ifdef GLASS_CAUSTIC_STAINED
    if (sprite > 0) return true;
#endif
    return false;
}

const uint GLASS_SPRITE_OPAQUE = 1u;

ivec2 glassSpriteCoord(vec2 uv) {
    return clamp(ivec2(uv * float(GLASS_SPRITE_SIDE)), ivec2(0), ivec2(GLASS_SPRITE_SIDE - 1));
}

bool glassSpriteOpaque(vec2 uv) {
    ivec2 t = glassSpriteCoord(uv);
    return (lightBins.glassSprite[t.y * GLASS_SPRITE_SIDE + t.x] & GLASS_SPRITE_OPAQUE) != 0u;
}

#if GLASS_CAUSTIC_MODE == 1
vec2 glassSpriteTiltTexel(int i, ivec2 t) {
    uint word = lightBins.glassSprite[i * GLASS_SPRITE_AREA + t.y * GLASS_SPRITE_SIDE + t.x];
    return unpackSnorm2x16(word & ~GLASS_SPRITE_OPAQUE);
}

vec2 glassSpriteTilt(int i, vec2 uv) {
    vec2 p = clamp(uv * float(GLASS_SPRITE_SIDE) - 0.5, vec2(0.0), vec2(GLASS_SPRITE_SIDE - 1));
    ivec2 a = min(ivec2(p), ivec2(GLASS_SPRITE_SIDE - 2));
    vec2 f = p - vec2(a);
    vec2 tilt = mix(mix(glassSpriteTiltTexel(i, a), glassSpriteTiltTexel(i, a + ivec2(1, 0)), f.x),
                   mix(glassSpriteTiltTexel(i, a + ivec2(0, 1)), glassSpriteTiltTexel(i, a + 1), f.x), f.y);
    return tilt * uintBitsToFloat(lightBins.glassSpriteScale[i]);
}
#endif

#ifdef GLASS_SPRITE_WRITE
vec4 sampleGlassSprite(ivec2 t, vec2 center, vec2 halfUv) {
    vec2 uv = (vec2(clamp(t, ivec2(0), ivec2(GLASS_SPRITE_SIDE - 1))) + 0.5) / float(GLASS_SPRITE_SIDE);
    return textureLod(gtexture, center + (2.0 * uv - 1.0) * halfUv, 0.0);
}

#if GLASS_CAUSTIC_MODE == 1
float glassGauss(int x) {
    int d = abs(x);
    return d == 0 ? 0.446 : (d == 1 ? 0.239 : 0.038);
}

vec2 glassTextureGradient(ivec2 t, vec2 center, vec2 halfUv) {
    vec2 grad = vec2(0.0);
    // ぼかしと勾配を一度の畳み込みにする。色のない透明な部分は高さ 0
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 offset = vec2(x, y);
            vec4 rgba = sampleGlassSprite(t + ivec2(x, y), center, halfUv);
            float h = rgba.a * (0.7 + 0.3 * luminance(rgba.rgb));
            grad += offset * (glassGauss(x) * glassGauss(y) * h / (0.9 * 0.9));
        }
    }
    return grad;
}
#endif

void storeGlassSprite(int id, vec2 vertexUv, vec2 midUv, vec3 normal, vec3 midBlock) {
    int i = glassSpriteIndex(id);
    if (i < 0 || i >= GLASS_SPRITE_TYPES || lightBins.glassSpriteScale[i] != 0u) return;
    bool pane = glassCausticPane(id);
    if (pane) {
        // 腕の広い面だけが本体と同じスプライト。板の上面と腕の先端は別の縁の絵
        int axis = abs(normal.x) > 0.9 ? 0 : 2;
        if (abs(normal[axis]) < 0.9 || abs(abs(midBlock[axis]) - 4.0) > 0.5) return;
    }
    // Iris + Sodium の mid UV は頂点形式によって float のビット列で来る (sampleTerrainFaceAlbedo と同じ)
    const float midUvScale = 32768.0;
    if (any(greaterThan(midUv, vec2(2.0)))) midUv = uintBitsToFloat(uvec2(midUv * midUvScale)) / midUvScale;
    vec2 halfUv = abs(vertexUv - midUv);
    if (pane) {
        // 板の UV は幅を切った四角形だが、縦はスプライト全体を覆う
        vec2 atlas = vec2(textureSize(gtexture, 0));
        float side = round(2.0 * halfUv.y * atlas.y);
        midUv.x = (floor(midUv.x * atlas.x / side) + 0.5) * side / atlas.x;
        halfUv = 0.5 * side / atlas;
    }
    if (atomicCompSwap(lightBins.glassSpriteScale[i], 0u, 1u) != 0u) return;
#if GLASS_CAUSTIC_MODE == 1
    const float maxSlope = 0.15;
    const float minGradient = 1e-3;
    float maxGrad = minGradient;
#endif
    for (int y = 0; y < GLASS_SPRITE_SIDE; y++) {
        for (int x = 0; x < GLASS_SPRITE_SIDE; x++) {
            ivec2 t = ivec2(x, y);
            uint word = sampleGlassSprite(t, midUv, halfUv).a < 0.1 ? 0u : GLASS_SPRITE_OPAQUE;
#if GLASS_CAUSTIC_MODE == 1
            vec2 grad = glassTextureGradient(t, midUv, halfUv);
            maxGrad = max(maxGrad, maxOf(abs(grad)));
            word |= packSnorm2x16(grad) & ~GLASS_SPRITE_OPAQUE;
#endif
            lightBins.glassSprite[i * GLASS_SPRITE_AREA + y * GLASS_SPRITE_SIDE + x] = word;
        }
    }
#if GLASS_CAUSTIC_MODE == 1
    lightBins.glassSpriteScale[i] = floatBitsToUint(maxSlope / maxGrad);
#endif
}
#endif
#endif

#endif
