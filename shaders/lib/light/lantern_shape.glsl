#ifndef LIGHT_LANTERN_SHAPE_GLSL
#define LIGHT_LANTERN_SHAPE_GLSL

//@include "/lib/ids/block_ids.glsl"

// バニラの template_lantern と template_hanging_lantern のモデル座標 (1/16 ブロック)
const vec3 LANTERN_BODY_MIN = vec3(5, 0, 5);
const vec3 LANTERN_BODY_MAX = vec3(11, 7, 11);
const vec3 LANTERN_CAP_MIN = vec3(6, 7, 6);
const vec3 LANTERN_CAP_MAX = vec3(10, 9, 10);
const vec3 LANTERN_LIGHT_CENTER = (LANTERN_BODY_MIN + LANTERN_BODY_MAX) * (0.5 / 16.0);
const float LANTERN_HANGING_OFFSET = 1.0 / 16.0;

bool isHangingLantern(int id) {
    return uint(id - BLOCK_LIGHT_MODEL_LANTERN_HANGING)
        <= uint(BLOCK_LIGHT_MODEL_COPPER_LANTERN_HANGING - BLOCK_LIGHT_MODEL_LANTERN_HANGING);
}

#endif
