#ifndef LIGHT_GLASS_COAT_GLSL
#define LIGHT_GLASS_COAT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/buffers/block_data.glsl"

#ifdef RAY_GLASS_COAT_ACTIVE
const int GLASS_COAT_TINT_BASE = 100;
const int GLASS_COAT_TYPES = 18;
const float GLASS_TINT_COAT_TAG = 2.0;

int glassCoatIndex(int id) {
    if (id == BLOCK_GLASS || id == BLOCK_GLASS_PANE) return 0;
    if (id == BLOCK_TINTED_GLASS) return GLASS_COAT_TYPES - 1;
    int color = stainedGlassColorIndex(id);
    return color >= 0 ? color + 1 : -1;
}

float fetchGlassCoat(int index) {
#ifdef RAY_GLASS_ALL_MIRROR
    return 1.0;
#else
    return blockData.tints[GLASS_COAT_TINT_BASE + index].x;
#endif
}

float glassCoatStrength(int id) {
    int index = glassCoatIndex(id);
    return index >= 0 ? fetchGlassCoat(index) : 0.0;
}

float glassCoatTransmittance(int id) { return 1.0 - glassCoatStrength(id); }

// 遮りのレイは透過色を読むので、同じ vec4 に透過倍率も持たせてセルごとの共有表の読みを増やさない
float glassTintCoatThrough(float alpha) {
    return alpha <= -GLASS_TINT_COAT_TAG ? -alpha - GLASS_TINT_COAT_TAG : 1.0;
}

float glassCoatFresnel(float fd, float coat) {
    // 水中などでは素のフレネルが空気中の F0 を下回るため、反射防止コートの下限を守る
    return max(0.0, coat + (1.0 - coat) * fd);
}

#ifdef CAMERA_PL
float glassCoatPolarization(float dielectric, float fd, float f) {
    // コートが増やす反射は非偏光。反射防止のときは素のガラスより偏光度を高めない
    return mix(1.0, dielectric, min(fd / max(f, 1e-8), 1.0));
}
#endif

#ifdef RAY_GLASS_ANY_MIRROR
// 動的に引く定数配列はスレッドごとのローカルメモリになるため 1 語に収める
const uint GLASS_MIRROR_MASK = uint(RAY_GLASS_R_CLEAR == 100)
    | (uint(RAY_GLASS_R_WHITE == 100) << 1u) | (uint(RAY_GLASS_R_ORANGE == 100) << 2u)
    | (uint(RAY_GLASS_R_MAGENTA == 100) << 3u) | (uint(RAY_GLASS_R_LIGHT_BLUE == 100) << 4u)
    | (uint(RAY_GLASS_R_YELLOW == 100) << 5u) | (uint(RAY_GLASS_R_LIME == 100) << 6u)
    | (uint(RAY_GLASS_R_PINK == 100) << 7u) | (uint(RAY_GLASS_R_GRAY == 100) << 8u)
    | (uint(RAY_GLASS_R_LIGHT_GRAY == 100) << 9u) | (uint(RAY_GLASS_R_CYAN == 100) << 10u)
    | (uint(RAY_GLASS_R_PURPLE == 100) << 11u) | (uint(RAY_GLASS_R_BLUE == 100) << 12u)
    | (uint(RAY_GLASS_R_BROWN == 100) << 13u) | (uint(RAY_GLASS_R_GREEN == 100) << 14u)
    | (uint(RAY_GLASS_R_RED == 100) << 15u) | (uint(RAY_GLASS_R_BLACK == 100) << 16u)
    | (uint(RAY_GLASS_R_TINTED == 100) << 17u);

bool isMirrorGlass(int id) {
    int index = glassCoatIndex(id);
#ifdef RAY_GLASS_ALL_MIRROR
    return index >= 0;
#else
    return index >= 0 && ((GLASS_MIRROR_MASK >> uint(index)) & 1u) != 0u;
#endif
}
#endif
#endif
#endif
