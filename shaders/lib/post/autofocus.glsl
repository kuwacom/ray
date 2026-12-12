#ifndef POST_AUTOFOCUS_GLSL
#define POST_AUTOFOCUS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/voxel_read.glsl"

const float FOCUS_TAP_SPACING = 0.012;
// dofDistance と同じ空の深度。有限距離の測距とガラスの探索は描画距離までに留める
const float FOCUS_SKY_SCALE = 4.0;

/*
 * 半透明の面は、見えている物の表面として焦点に入れる (depthtex2 は半透明を含まないので、入れないと奥に合う)
 * - 水面 (DOF_FOCUS_WATER): 海を見ると水底 (数十ブロック先) に合い、手前の水面と映り込みが前ボケになって
 *   つやの無いぼやけた面に見える。水中から見上げた水面は奥に合わせたいので、水の外にいる時に限る
 * - ガラス・氷など形のある物 (DOF_FOCUS_GLASS): 窓越しの景色はぼける
 * - 半透明の経路で描くエンティティ (プレイヤーのスキン・マネキン・旗等) は常に。三人称やフリーカメラで自分の体を見ると、
 *   奥の地面に合って体がぼけていた。光の柱・雷は透けて見えるので除く
 */
bool isFocusTranslucent(int mat) {
#ifdef DOF_FOCUS_WATER
    if (mat == MAT_WATER) return isEyeInWater == 0;
#endif
    return isEntityMaterial(mat) && mat != MAT_BEACON_BEAM && mat != MAT_LIGHTNING;
}

#ifdef DOF_FOCUS_GLASS
float focusPaneDistance(ivec3 cell, vec2 origin, vec2 invRay, float tEnter, float tExit) {
    vec2 local = origin - vec2(cell.xz);
    vec2 a = (GLASS_PANE_CENTER.x - local) * invRay;
    vec2 b = (GLASS_PANE_CENTER.y - local) * invRay;
    vec2 farT = max(a, b);
    vec2 enter = max(min(a, b), tEnter);
    vec2 leave = min(farT, tExit);
    float pillar = maxOf(enter);
    float hit = pillar < minOf(leave) ? pillar : tExit;

    // 柱より手前へ伸びる腕だけ、隣のセルとの接続を確かめる
    for (int axis = 0; axis < 2; axis++) {
        if (enter[axis] >= min(leave[axis], hit)) continue;
        int along = 1 - axis;
        bool positive = (enter[axis] >= farT[along]) == (invRay[along] > 0.0);
        ivec3 offset = axis == 0 ? ivec3(0, 0, 1) : ivec3(1, 0, 0);
        if (glassPaneConnects(cell + (positive ? offset : -offset))) hit = enter[axis];
    }
    return hit;
}

/*
 * 透明なガラス (cutout の BLOCK_GLASS・BLOCK_GLASS_PANE) は透明なテクセルが depthtex2 に入らず、枠の画素しか深度に残らない
 * ので、カメラから dir へ maxDist までのボクセルを辿って最初のガラスのセルまでの距離を返す (無ければ -1)
 * 板ガラスは接続した腕の形に当て、板の脇へ抜ける照準が手前に引かれないようにする
 */
float focusClearGlassDistance(vec3 dir, float maxDist) {
    vec3 origin = playerToVoxel(vec3(0.0));
    ivec3 cell = ivec3(floor(origin));
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 fr = origin - vec3(cell);
    vec3 tMax = mix(fr, 1.0 - fr, vec3(greaterThan(stepDir, ivec3(0)))) * tDelta;
    // セルは毎回進むので、奥の深度かボクセル窓の端で必ず止まる
    for (;;) {
        float tEnter = minOf(tMax);
        if (tEnter >= maxDist) break;
        if (tMax.x == tEnter) { cell.x += stepDir.x; tMax.x += tDelta.x; }
        else if (tMax.y == tEnter) { cell.y += stepDir.y; tMax.y += tDelta.y; }
        else { cell.z += stepDir.z; tMax.z += tDelta.z; }
        if (!isInVoxelVolume(cell)) break;
        int id = fetchVoxelBlockId(cell);
        float tExit = min(minOf(tMax), maxDist);
        if (id == BLOCK_GLASS && tEnter < tExit) return tEnter;
        if (id == BLOCK_GLASS_PANE) {
            float hit = focusPaneDistance(cell, origin.xz, tDelta.xz * vec2(stepDir.xz), tEnter, tExit);
            if (hit < tExit) return hit;
        }
    }
    return -1.0;
}
#endif

float focusTapDistance(vec2 uv, out bool glassHit) {
    glassHit = false;
    ivec2 p = ivec2(uv * viewSize());
    float d = texelFetch(depthtex2, p, 0).r;
    float d0 = texelFetch(depthtex0, p, 0).r;
    if (d0 < d && !isHandDepth(d0)) {
        vec3 n;
        vec2 lm;
        int mat;
        decodeTranslucentData(texelFetch(colortex5, p, 0), n, lm, mat);
#ifdef DOF_FOCUS_GLASS
        glassHit = mat == MAT_GLASS || mat == MAT_STAINED_GLASS || mat == MAT_ICE || mat == MAT_SLIME_HONEY;
#endif
        if (glassHit || isFocusTranslucent(mat)) d = d0;
    }
    float dist = d >= 1.0 ? far : linearizeDepth(d);
#ifdef DOF_FOCUS_GLASS
    // 視線を view Z が -1 の長さに揃え、探索距離を線形深度と同じ単位にする
    vec2 rayUv = removeTaaJitter((vec2(p) + 0.5) * texelSize());
    vec3 viewRay = screenToView(vec3(rayUv, 0.5));
    vec3 dir = viewToPlayerDir(viewRay / -viewRay.z);
    float glass = focusClearGlassDistance(dir, dist);
    if (glass >= 0.0) {
        dist = glass;
        glassHit = true;
    }
#endif
    return d >= 1.0 && !glassHit ? far * FOCUS_SKY_SCALE : dist;
}

float updateFocus(float dt) {
#if DOF_FOCUS_MODE == 1
    frameData.postParams[1].x = optDofManualFocus;
    return optDofManualFocus;
#else
    float taps[9];
    bool centerGlass = false;
    for (int i = 0; i < 9; i++) {
        vec2 o = vec2(i % 3 - 1, i / 3 - 1) * FOCUS_TAP_SPACING * vec2(1.0 / aspectRatio, 1.0);
        bool glassHit;
        taps[i] = focusTapDistance(0.5 + o, glassHit);
        if (i == 4) centerGlass = glassHit;
    }
    // 細いガラスや遠いガラスは中央にあっても 9 点の過半数を覆わない
    if (!centerGlass) {
        // 挿入ソートで中央値
        for (int i = 1; i < 9; i++) {
            float v = taps[i];
            int j = i - 1;
            while (j >= 0 && taps[j] > v) {
                taps[j + 1] = taps[j];
                j--;
            }
            taps[j + 1] = v;
        }
    }
    float target = taps[4];
    #if DOF_FOCUS_MODE == 2
        // オート + オフセット: マニュアル距離 8 m を基準にした倍率でオートの距離をずらす (8 = オフセットなし)
        target *= optDofManualFocus / 8.0;
    #endif
    target = clamp(target, 0.1, taps[4] > far ? far * FOCUS_SKY_SCALE : max(far, 1.0));
    frameData.postParams[1].x = target;

    float prev = frameData.focusDistance;
    if (prev == 0.0) prev = optDofManualFocus;  // setup の初期値 (cameraFocusDistance と同じ)
    else if (!(prev > 0.0) || isinf(prev)) prev = target;
    float t = 1.0 - exp(-optDofFocusSpeed * dt);
    // 超望遠では対数補間の丸めで残るわずかな距離差でも星がぼける
    if (target > far && abs(prev - target) < target * 1e-4) return target;
    return exp2(mix(log2(prev), log2(target), t));
#endif
}

#endif
