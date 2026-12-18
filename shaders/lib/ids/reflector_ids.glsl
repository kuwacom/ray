// tools/gen_block_properties.py が tools/id_tables.py から生成する。手で編集しない
#ifndef IDS_REFLECTOR_IDS_GLSL
#define IDS_REFLECTOR_IDS_GLSL

const int REFLECTOR_KIND_NONE = 0;
const int REFLECTOR_KIND_GLASS = 1;
const int REFLECTOR_KIND_PANE = 2;
const int REFLECTOR_KIND_ICE = 3;
const int REFLECTOR_KIND_METAL = 4;
const int REFLECTOR_KIND_GEM = 5;
const int REFLECTOR_KIND_GLOSSY = 6;
const int REFLECTOR_SHAPE_CUBE = 0;
const int REFLECTOR_SHAPE_CUTOUT = 1;
const int REFLECTOR_SHAPE_PANEL = 2;
const int REFLECTOR_SHAPE_PLATE = 3;
const int REFLECTOR_SHAPE_BARS = 4;
const int REFLECTOR_MAP_BLOCKS = 21;

int reflectorKind(int id) {
    if (uint(id - 10) < 32u) {
        if (id == 10 || id == 16 || uint(id - 39) < 3u) return REFLECTOR_KIND_METAL;
        if (uint(id - 13) < 3u || id == 18) return REFLECTOR_KIND_GEM;
        if (uint(id - 36) < 3u) return REFLECTOR_KIND_GLOSSY;
        return REFLECTOR_KIND_NONE;
    }
    if (uint(id - 201) < 45u) {
        if (id == 201) return REFLECTOR_KIND_ICE;
        if (id == 202 || id == 206 || uint(id - 210) < 16u) return REFLECTOR_KIND_GLASS;
        if (id == 203 || uint(id - 230) < 16u) return REFLECTOR_KIND_PANE;
        return REFLECTOR_KIND_NONE;
    }
    if (uint(id - 368) < 16u) return REFLECTOR_KIND_METAL;
    if (uint(id - 440) < 38u || uint(id - 480) < 6u || uint(id - 488) < 4u) return REFLECTOR_KIND_METAL;
    if (uint(id - 1024) < 24u) {
        if (id == 1024) return REFLECTOR_KIND_GLOSSY;
        if (id == 1047) return REFLECTOR_KIND_METAL;
        return REFLECTOR_KIND_NONE;
    }
    return REFLECTOR_KIND_NONE;
}

int reflectorShape(int id) {
    if (id == 40) return REFLECTOR_SHAPE_CUTOUT;
    if (uint(id - 440) < 38u || uint(id - 480) < 6u) return REFLECTOR_SHAPE_PANEL;
    if (uint(id - 488) < 4u) return REFLECTOR_SHAPE_PLATE;
    if (uint(id - 368) < 16u) return REFLECTOR_SHAPE_BARS;
    return REFLECTOR_SHAPE_CUBE;
}

// 反射用の ID から従来の遮蔽形状の ID に戻す (開いた板 4 通り、閉じた板 4 または 2 通り)
int reflectorPanelBaseId(int id) {
    if (uint(id - 440) < 32u) {
        int slot = (id - 0) & 7;
        return slot < 4 ? 302 + slot : 392 + slot - 4;
    }
    if (uint(id - 472) < 6u || uint(id - 480) < 6u) {
        int slot = (id - 0) & 7;
        return slot < 4 ? 302 + slot : 396 + slot - 4;
    }
    return id;
}

// 範囲内の未使用スロットも板専用。状態の復号は setup でだけ行う
bool reflectorPanelId(int id) { return uint(id - 440) < 46u; }
bool reflectorPanelClosed(int id) { return ((uint(id - 440) < 46u) && ((id - 0) & 4) != 0); }

bool reflectorTrapdoorId(int id) { return uint(id - 472) < 6u || uint(id - 480) < 6u; }

bool reflectorInteriorShape(int id) {
    return uint(id - 368) < 16u || uint(id - 440) < 38u || uint(id - 480) < 6u || uint(id - 488) < 4u;
}

bool reflectorPlatePressed(int id) {
    return id == 489 || id == 491;
}

// 凹凸の表がない材質・ブロックは平面として扱う
int reflectorMapIndex(int id) {
    if (id == 10 || uint(id - 488) < 2u) return 0;
    if (id == 13) return 1;
    if (id == 14) return 2;
    if (id == 15) return 3;
    if (id == 16 || uint(id - 490) < 2u) return 4;
    if (id == 18) return 5;
    if (id == 36) return 6;
    if (id == 37) return 7;
    if (id == 38) return 8;
    if (id == 39) return 9;
    if (id == 40) return 10;
    if (id == 41) return 11;
    if (uint(id - 368) < 16u) return 12;
    if (uint(id - 440) < 8u) return 13;
    if (uint(id - 448) < 8u) return 14;
    if (uint(id - 456) < 8u) return 15;
    if (uint(id - 464) < 8u) return 16;
    if (uint(id - 472) < 6u) return 17;
    if (uint(id - 480) < 6u) return 18;
    if (id == 1024) return 19;
    if (id == 1047) return 20;
    return -1;
}

#endif
