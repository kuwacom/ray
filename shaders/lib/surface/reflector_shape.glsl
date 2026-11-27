#ifndef SURFACE_REFLECTOR_SHAPE_GLSL
#define SURFACE_REFLECTOR_SHAPE_GLSL

//@include "/lib/buffers/block_data.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/reflector_ids.glsl"
//@include "/lib/light/block_data.glsl"

const int REFLECTOR_SUBDIV = 32;
const float REFLECTOR_PLATE_INSET = 1.0 / 16.0;
const float REFLECTOR_BAR_HALF = 1.0 / 16.0;
const int REFLECTOR_MASK_WORD = 220;

struct ReflectorRect {
    vec3 lo;
    vec3 hi;
};

int reflectorBarDirection(int axis, float signAxis) {
    return axis == 0 ? (signAxis > 0.0 ? 2 : 8) : (signAxis > 0.0 ? 4 : 1);
}

float reflectorBarPlane(int id, int axis) {
    int links = id - BLOCK_PANE_BARS_FIRST;
    // 腕が 1 本のとき、反対側には 2/16 幅のふたがある
    if (bitCount(links) == 1) {
        if ((links & reflectorBarDirection(axis, 1.0)) != 0) return 0.5 - REFLECTOR_BAR_HALF;
        if ((links & reflectorBarDirection(axis, -1.0)) != 0) return 0.5 + REFLECTOR_BAR_HALF;
    }
    return 0.5;
}

bool reflectorBarHasFace(int id, int axis) {
    int links = id - BLOCK_PANE_BARS_FIRST;
    return axis == 1 || (links & (axis == 0 ? 5 : 10)) != 0 || bitCount(links) < 2;
}

ReflectorRect reflectorRect(int id, int shape, int axis) {
    ReflectorRect r = ReflectorRect(vec3(0.0), vec3(1.0));
    if (shape == REFLECTOR_SHAPE_PANEL) {
        unpackShapeBox(getShape(getShapeIndex(id)).x, r.lo, r.hi);
    } else if (shape == REFLECTOR_SHAPE_PLATE) {
        r.lo.xz = vec2(REFLECTOR_PLATE_INSET);
        r.hi.xz = vec2(1.0 - REFLECTOR_PLATE_INSET);
        r.hi.y = (reflectorPlatePressed(id) ? 1.0 : 2.0) / float(REFLECTOR_SUBDIV);
    } else if (shape == REFLECTOR_SHAPE_BARS) {
        r.lo.xz = vec2(0.5 - REFLECTOR_BAR_HALF);
        r.hi.xz = vec2(0.5 + REFLECTOR_BAR_HALF);
        int links = id - BLOCK_PANE_BARS_FIRST;
        // 縦面はテクスチャを貼った厚みのない面。孤立・片端のふた以外は中心より先に延ばさない
        if (axis == 1) {
            if ((links & 8) != 0) r.lo.x = 0.0;
            if ((links & 2) != 0) r.hi.x = 1.0;
            if ((links & 1) != 0) r.lo.z = 0.0;
            if ((links & 4) != 0) r.hi.z = 1.0;
        } else {
            int t = 2 - axis;
            int arms = links & (axis == 0 ? 5 : 10);
            if (arms != 0) {
                float end = bitCount(links) >= 2 ? 0.0 : REFLECTOR_BAR_HALF;
                r.lo[t] = (arms & reflectorBarDirection(t, -1.0)) != 0 ? 0.0 : 0.5 - end;
                r.hi[t] = (arms & reflectorBarDirection(t, 1.0)) != 0 ? 1.0 : 0.5 + end;
            }
            r.lo[axis] = reflectorBarPlane(id, axis);
            r.hi[axis] = r.lo[axis];
        }
    }
    return r;
}

float reflectorRectPlane(ReflectorRect r, int axis, float outward) {
    return outward > 0.0 ? r.hi[axis] : r.lo[axis];
}

uint reflectorMapWord(int base, int w) {
    return blockData.lightMasks[base + (w >> 2)][w & 3];
}

// テクスチャの向きは隣のセルとの境界でも折り返さない
vec2 reflectorLocalUv(int axis, float outward, vec3 p) {
    if (axis == 1) return p.xz;
    if (axis == 0) return vec2(outward > 0.0 ? 1.0 - p.z : p.z, 1.0 - p.y);
    return vec2(outward > 0.0 ? p.x : 1.0 - p.x, 1.0 - p.y);
}

bool reflectorFaceMask(int id, int shape, int axis, float outward, vec3 p, ReflectorRect r) {
    if (shape == REFLECTOR_SHAPE_PANEL && r.hi[axis] - r.lo[axis] > PANEL_THICKNESS) return true;
    vec2 uv = reflectorLocalUv(axis, outward, p);
    if (shape == REFLECTOR_SHAPE_BARS) {
        if (axis == 1) return min(abs(p.x - 0.5), abs(p.z - 0.5)) <= REFLECTOR_BAR_HALF;
        if (!reflectorBarHasFace(id, axis)) return false;
        // 棒の並びは面の裏から見ても同じワールド座標 (影の barsPlaneBlocks と同じ向き)
        uv.x = axis == 0 ? 1.0 - p.z : p.x;
    }
    int base = REFLECTOR_MAP_BASE + reflectorMapIndex(id) * REFLECTOR_MAP_VEC4S;
    ivec2 t = ivec2(clamp(uv * 16.0, vec2(0.0), vec2(15.0)));
    int bit = t.x + (t.y & 1) * 16;
    return ((reflectorMapWord(base, REFLECTOR_MASK_WORD + (t.y >> 1)) >> uint(bit)) & 1u) != 0u;
}

#endif
