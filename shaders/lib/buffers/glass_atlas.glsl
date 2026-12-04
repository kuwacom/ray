#ifndef BUFFERS_GLASS_ATLAS_GLSL
#define BUFFERS_GLASS_ATLAS_GLSL

//@include "/lib/settings.glsl"

#if TRANSLUCENT_BLOCK_MATERIAL > 0 && GLASS_STAINED_COLOR_SOURCE == 1
#ifdef SSBO_GLASS_ATLAS_WRITE
    #define SSBO_GLASS_ATLAS_ACCESS
#else
    #define SSBO_GLASS_ATLAS_ACCESS readonly
#endif

// binding 1 の末尾を分けることで、影の頂点だけが書いても他ステージの BlockDataBuffer と修飾が食い違わない
layout(std430, binding = 1) SSBO_GLASS_ATLAS_ACCESS buffer GlassAtlasBuffer {
    layout(offset = 98304) uint candidate[16];
} glassAtlas;
#endif

#endif
