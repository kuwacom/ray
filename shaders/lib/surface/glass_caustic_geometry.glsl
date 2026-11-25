#ifndef SURFACE_GLASS_CAUSTIC_GEOMETRY_GLSL
#define SURFACE_GLASS_CAUSTIC_GEOMETRY_GLSL

//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/reflector_near.glsl"

#ifdef GLASS_CAUSTIC
// 軸が一つに決まる板だけを使う。十字・曲がり角・単独の柱は元の影・反射を保つ
int glassPaneAxis(ivec3 cell, out vec2 ends) {
    uint links = glassPaneLinks(cell);
    bool x = (links & 3u) != 0u;
    bool z = (links & 12u) != 0u;
    if (x == z) return -1;
    ends = glassPaneBounds(links, x ? 0 : 2);
    return x ? 2 : 0;
}
#endif
#endif
