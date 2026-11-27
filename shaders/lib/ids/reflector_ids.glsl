// tools/gen_block_properties.py が tools/id_tables.py から生成する。手で編集しない
#ifndef IDS_REFLECTOR_IDS_GLSL
#define IDS_REFLECTOR_IDS_GLSL

const int REFLECTOR_KIND_NONE = 0;
const int REFLECTOR_KIND_GLASS = 1;
const int REFLECTOR_KIND_PANE = 2;
const int REFLECTOR_KIND_ICE = 3;
const int REFLECTOR_KIND_METAL = 4;
const int REFLECTOR_KIND_GEM = 5;
const int REFLECTOR_MAP_BLOCKS = 5;

int reflectorKind(int id) {
    if (id == 202 || id == 206 || uint(id - 210) < 16u) return REFLECTOR_KIND_GLASS;
    if (id == 203 || uint(id - 230) < 16u) return REFLECTOR_KIND_PANE;
    if (id == 201) return REFLECTOR_KIND_ICE;
    if (id == 10 || id == 16) return REFLECTOR_KIND_METAL;
    if (id == 13 || id == 14 || id == 15) return REFLECTOR_KIND_GEM;
    return REFLECTOR_KIND_NONE;
}

// 凹凸の表がない材質・ブロックは平面として扱う
int reflectorMapIndex(int id) {
    if (id == 10) return 0;
    if (id == 13) return 1;
    if (id == 14) return 2;
    if (id == 15) return 3;
    if (id == 16) return 4;
    return -1;
}

#endif
