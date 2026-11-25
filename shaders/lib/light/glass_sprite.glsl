#ifndef LIGHT_GLASS_SPRITE_GLSL
#define LIGHT_GLASS_SPRITE_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/ids/block_ids.glsl"

#ifdef GLASS_CAUSTIC
ivec2 glassSpriteCoord(vec2 uv) {
    return clamp(ivec2(uv * float(GLASS_SPRITE_SIDE)), ivec2(0), ivec2(GLASS_SPRITE_SIDE - 1));
}

bool glassSpriteOpaque(vec2 uv) {
    ivec2 t = glassSpriteCoord(uv);
    return lightBins.glassSprite[t.y * GLASS_SPRITE_SIDE + t.x] != 0u;
}

#ifdef GLASS_SPRITE_WRITE
void storeGlassSprite(int id, vec2 vertexUv, vec2 midUv, vec3 normal, vec3 midBlock) {
    bool pane = id == BLOCK_GLASS_PANE;
    if ((id != BLOCK_GLASS && !pane) || lightBins.glassSpriteReady != 0u) return;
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
    if (atomicCompSwap(lightBins.glassSpriteReady, 0u, 1u) != 0u) return;
    for (int y = 0; y < GLASS_SPRITE_SIDE; y++) {
        for (int x = 0; x < GLASS_SPRITE_SIDE; x++) {
            vec2 uv = (vec2(x, y) + 0.5) / float(GLASS_SPRITE_SIDE);
            float alpha = textureLod(gtexture, midUv + (2.0 * uv - 1.0) * halfUv, 0.0).a;
            lightBins.glassSprite[y * GLASS_SPRITE_SIDE + x] = alpha < 0.1 ? 0u : 1u;
        }
    }
}
#endif
#endif

#endif
