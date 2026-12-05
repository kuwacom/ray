#ifndef LIGHT_GLASS_COAT_GLSL
#define LIGHT_GLASS_COAT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/buffers/block_data.glsl"

#ifdef RAY_GLASS_COAT_ACTIVE
const int GLASS_COAT_TINT_BASE = 100;
const int GLASS_COAT_TYPES = 18;

int glassCoatIndex(int id) {
    if (id == BLOCK_GLASS || id == BLOCK_GLASS_PANE) return 0;
    if (id == BLOCK_TINTED_GLASS) return GLASS_COAT_TYPES - 1;
    int color = stainedGlassColorIndex(id);
    return color >= 0 ? color + 1 : -1;
}

float fetchGlassCoat(int index) { return blockData.tints[GLASS_COAT_TINT_BASE + index].x; }

float glassCoatStrength(int id) {
    int index = glassCoatIndex(id);
    return index >= 0 ? fetchGlassCoat(index) : 0.0;
}

float glassCoatTransmittance(int id) { return 1.0 - glassCoatStrength(id); }

float glassCoatFresnel(float fd, float coat) {
    // 水中などでは素のフレネルが空気中の F0 を下回るため、反射防止コートの下限を守る
    return max(0.0, coat + (1.0 - coat) * fd);
}
#endif
#endif
