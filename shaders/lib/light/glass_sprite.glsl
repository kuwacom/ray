#ifndef LIGHT_GLASS_SPRITE_GLSL
#define LIGHT_GLASS_SPRITE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/voxel.glsl"

#if GLASS_MATERIAL == 2 || defined GLASS_CAUSTIC || defined REFLECTOR_GLASS_CAUSTIC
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
#ifndef GLASS_CAUSTIC_PANES
    if (glassCausticPane(id)) return false;
#endif
    int sprite = glassCausticSpriteIndex(id);
#ifdef GLASS_CAUSTIC_CLEAR
    if (sprite == 0) return true;
#endif
#ifdef GLASS_CAUSTIC_STAINED
    if (sprite > 0) return true;
#endif
    return false;
}
#endif

#if GLASS_MATERIAL == 2
const int GLASS_ICE_SPRITE = GLASS_CAUSTIC_SPRITE_TYPES;
#endif

int glassSpriteIndex(int id) {
#if GLASS_MATERIAL == 2
    if (id == BLOCK_ICE) return GLASS_ICE_SPRITE;
    if (id == BLOCK_SLIME) return GLASS_CAUSTIC_SPRITE_TYPES + 1;
    if (id == BLOCK_HONEY) return GLASS_CAUSTIC_SPRITE_TYPES + 2;
    if (id == BLOCK_TINTED_GLASS) return GLASS_CAUSTIC_SPRITE_TYPES + 3;
#endif
    return glassCausticSpriteIndex(id);
}
#endif

#ifdef GLASS_CAUSTIC_SPRITE
uint glassSpriteWord(int i, ivec2 t) {
    return lightBinsGlass.glassSprite[i * GLASS_SPRITE_AREA + t.y * GLASS_SPRITE_SIDE + t.x];
}

ivec2 glassSpriteTexel(vec2 uv) {
    return clamp(ivec2(uv * float(GLASS_SPRITE_SIDE)), ivec2(0), ivec2(GLASS_SPRITE_SIDE - 1));
}

vec2 glassSpriteTiltTexel(int i, ivec2 t) {
    uint word = glassSpriteWord(i, t);
#if GLASS_MATERIAL == 2
    word &= 0xfff0fff0u;
#endif
    return unpackSnorm2x16(word);
}

vec2 glassSpriteTilt(int i, vec2 uv) {
    uint scale = lightBinsGlass.glassSpriteScale[i];
    if (scale == 0u) return vec2(0.0);
#if defined GBUF_WATER && GLASS_MATERIAL == 2
    // 面では 16×16 のテクセルが見えるようにする。光子は足跡の微分を取るので、同じ中心値を補間する
    vec2 tilt = glassSpriteTiltTexel(i, glassSpriteTexel(uv));
#else
    vec2 p = clamp(uv * float(GLASS_SPRITE_SIDE) - 0.5, vec2(0.0), vec2(GLASS_SPRITE_SIDE - 1));
    ivec2 a = min(ivec2(p), ivec2(GLASS_SPRITE_SIDE - 2));
    vec2 f = p - vec2(a);
    vec2 tilt = mix(mix(glassSpriteTiltTexel(i, a), glassSpriteTiltTexel(i, a + ivec2(1, 0)), f.x),
                    mix(glassSpriteTiltTexel(i, a + ivec2(0, 1)), glassSpriteTiltTexel(i, a + 1), f.x), f.y);
#endif
#if GLASS_MATERIAL == 2
    return tilt * unpackHalf2x16(scale).x;
#else
    return tilt * uintBitsToFloat(scale);
#endif
}

#if GLASS_MATERIAL == 2
bool glassSpriteFrost(int i, vec2 uv) {
    uint scale = lightBinsGlass.glassSpriteScale[i];
    if (scale == 0u) return false;
    uint word = glassSpriteWord(i, glassSpriteTexel(uv));
    float height = float((word & 0xfu) | ((word >> 12u) & 0xf0u)) / 255.0;
    // 色そのものを変えず、地より明るい筋や不透明な筋だけ粗くする
    const float frostContrast = 0.045;
    // 氷のバニラの絵では、ガラスの筋ほどアルファが変わらず、反射に霜が出る白い筋もコントラストが低い
    const float iceFrostContrast = 0.018;
    float contrast = i == GLASS_ICE_SPRITE ? iceFrostContrast : frostContrast;
    return height > unpackHalf2x16(scale).y + contrast;
}
#endif

#ifdef GLASS_SPRITE_WRITE
vec4 sampleGlassSprite(ivec2 t, vec2 center, vec2 halfUv, float lod) {
    vec2 uv = (vec2(t) + 0.5) / float(GLASS_SPRITE_SIDE);
    return textureLod(gtexture, center + (2.0 * uv - 1.0) * halfUv, lod);
}

float glassGauss(int x) {
    int d = abs(x);
    return d == 0 ? 0.446 : (d == 1 ? 0.239 : 0.038);
}

float glassSpriteHeight(vec4 rgba) {
    return rgba.a * (0.7 + 0.3 * luminance(rgba.rgb));
}

vec2 glassTextureGradient(ivec2 t, vec2 center, vec2 halfUv, float lod, int rim) {
    vec2 grad = vec2(0.0);
    // ぼかしと勾配を一度の畳み込みにする。色のない透明な部分は高さ 0
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            vec2 offset = vec2(x, y);
            // 枠の高さを勾配に混ぜると、縁の 1 テクセルを消しても畳み込みが隣のテクセルに格子を残す
            ivec2 tap = clamp(t + ivec2(x, y), ivec2(rim), ivec2(GLASS_SPRITE_SIDE - 1 - rim));
            float h = glassSpriteHeight(sampleGlassSprite(tap, center, halfUv, lod));
            grad += offset * (glassGauss(x) * glassGauss(y) * h / (0.9 * 0.9));
        }
    }
    return grad;
}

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
    const float maxSlope = 0.15;
    const float minGradient = 1e-3;
    float maxGrad = minGradient;
#if GLASS_MATERIAL == 2
    // 高解像度の絵も光と面で同じ 16×16 の格子に落とす
    float lod = log2(max(maxOf(2.0 * halfUv * vec2(textureSize(gtexture, 0))) / float(GLASS_SPRITE_SIDE), 1.0));
    int rim = int(i < GLASS_CAUSTIC_SPRITE_TYPES);
    float innerHeight = 0.0;
#else
    const float lod = 0.0;
    const int rim = 0;
#endif
    for (int y = 0; y < GLASS_SPRITE_SIDE; y++) {
        for (int x = 0; x < GLASS_SPRITE_SIDE; x++) {
            ivec2 t = ivec2(x, y);
            vec2 grad = glassTextureGradient(t, midUv, halfUv, lod, rim);
            maxGrad = max(maxGrad, maxOf(abs(grad)));
            uint word = packSnorm2x16(grad);
#if GLASS_MATERIAL == 2
            // 勾配は 12 bit で足りる。空いた 8 bit に霜と泡に使う高さを残す
            float height = glassSpriteHeight(sampleGlassSprite(t, midUv, halfUv, lod));
            uint h = uint(round(height * 255.0));
            uint gradX = ((word & 0xffffu) + 8u) & 0xfff0u;
            uint gradY = ((word >> 16u) + 8u) & 0xfff0u;
            word = gradX | (gradY << 16u) | (h & 0xfu) | ((h & 0xf0u) << 12u);
            if (x > 0 && y > 0 && x < GLASS_SPRITE_SIDE - 1 && y < GLASS_SPRITE_SIDE - 1) innerHeight += height;
#endif
            lightBinsGlass.glassSprite[i * GLASS_SPRITE_AREA + y * GLASS_SPRITE_SIDE + x] = word;
        }
    }
#if GLASS_MATERIAL == 2
    const float innerArea = float((GLASS_SPRITE_SIDE - 2) * (GLASS_SPRITE_SIDE - 2));
    lightBinsGlass.glassSpriteScale[i] = packHalf2x16(vec2(maxSlope / maxGrad, innerHeight / innerArea));
#else
    lightBinsGlass.glassSpriteScale[i] = floatBitsToUint(maxSlope / maxGrad);
#endif
}
#endif
#endif

#endif
