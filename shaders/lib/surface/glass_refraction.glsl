#ifndef SURFACE_GLASS_REFRACTION_GLSL
#define SURFACE_GLASS_REFRACTION_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_columns.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/glass_optics.glsl"

#if TRANSLUCENT_BLOCK_REFRACTION_MODE > 0
struct GlassRefraction {
    vec3 offset;
    vec3 direction;
    vec3 reflection;
    vec3 transmission;
    vec3 internalReflection;
    float fresnel;
    float eta;
    float thickness;
    float waterLength;
    vec3 waterOutward;
#if defined GLASS_FRAME_RESOLVE && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    vec3 exitFace;
#endif
};

uint glassVoxel(ivec3 cell) {
    return isInVoxelVolume(cell) ? fetchVoxelBlockData(cell) : 0u;
}

bool glassVoxelWater(uint data) { return voxelIsWaterMedium(data, unpackVoxelBlockId(data)); }

bool glassPathCube(int id) { return isGlassOrIceCube(id) || id == BLOCK_HONEY || id == BLOCK_SLIME; }

bool glassWaterColumn(vec3 voxelPos) {
#ifdef WATER_LIGHT_COLUMNS
    vec3 pos = voxelToPlayer(voxelPos);
    WaterColumn column = readWaterColumn(pos, pos.xz, true);
    return waterColumnDepth(column, pos.y) > 0.0;
#else
    return false;
#endif
}

// 交差距離は同じ原点から測る。角で 2 軸が同時に境を越えた場合は、その両方を越えたセルを読む
vec3 glassBoxPlanes(vec3 pos, ivec3 cell, vec3 stepDir, vec3 invDir) {
    return (vec3(cell) + max(stepDir, 0.0) - pos) * invDir;
}

vec3 glassRayStep(vec3 direction) { return mix(vec3(-1.0), vec3(1.0), greaterThanEqual(direction, vec3(0.0))); }

vec3 glassRayCellStep(vec3 planes, float distance, vec3 stepDir) {
    return stepDir * vec3(lessThanEqual(planes, vec3(distance)));
}

vec3 glassAbsorptionLog(int id) {
    // 氷の緑は中間波長の暫定値。散乱の白さは前方の層が受け持つ
    const float log2E = 1.4426950408889634;
    if (id == BLOCK_ICE) return vec3(0.5, 0.05, 0.005) * -log2E;
    if (id == BLOCK_HONEY) return log2(vec3(0.831, 0.571, 0.037));
    return log2(max(glassCellTransmittance(id), vec3(EPS)));
}

// 水槽の近い対岸はセルの面で止まり、3 セルより奥は不透明面の深度で止める
float glassWaterLength(vec3 pos, vec3 direction, ivec3 cell, float limit, out vec3 outward) {
    vec3 stepDir = glassRayStep(direction);
    vec3 invAbs = 1.0 / max(abs(direction), vec3(EPS));
    vec3 planes = glassBoxPlanes(pos, cell, stepDir, stepDir * invAbs);
    float edge = minOf(planes);
    vec3 crossed = glassRayCellStep(planes, edge, stepDir);
    bool wet = edge >= limit || glassVoxelWater(glassVoxel(cell + ivec3(crossed)));
    if (edge < limit && wet) {
        cell += ivec3(crossed);
        planes += abs(crossed) * invAbs;
        edge = minOf(planes);
        crossed = glassRayCellStep(planes, edge, stepDir);
        wet = edge >= limit || glassVoxelWater(glassVoxel(cell + ivec3(crossed)));
        if (edge < limit && wet) {
            cell += ivec3(crossed);
            planes += abs(crossed) * invAbs;
            edge = minOf(planes);
            crossed = glassRayCellStep(planes, edge, stepDir);
            wet = edge >= limit || glassVoxelWater(glassVoxel(cell + ivec3(crossed)));
        }
    }
    outward = wet ? vec3(0.0) : glassFaceAxis(crossed);
    return wet ? limit : max(edge, 0.0);
}

bool glassMayContinueSide(ivec3 cell) {
    // 記録の外で隣が空気だと仮定すると、つながった氷にもセルごとに側面ができる
    return !isInVoxelVolume(cell) || glassPathCube(fetchVoxelBlockId(cell));
}

float glassSideDistance(ivec3 cell, ivec3 stepDir, float first, float stride, float limit) {
    if (first >= limit || !glassMayContinueSide(cell + stepDir)) return first;
    float second = first + stride;
    if (second >= limit || !glassMayContinueSide(cell + 2 * stepDir)) return second;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 2
    float third = second + stride;
    // 見えている面の列が続くなら、奥行きの範囲で切る。セルごとの仮の側面で像がずれるのを防ぐ
    return third >= limit || !glassMayContinueSide(cell + 3 * stepDir) ? third : limit;
#else
    return limit;
#endif
}

#ifdef RAY_GLASS_COAT_ACTIVE
GlassRefraction glassRefraction(vec3 player, vec3 incident, vec3 normal, vec3 face, int id, float behindDistance, float coat) {
#else
GlassRefraction glassRefraction(vec3 player, vec3 incident, vec3 normal, vec3 face, int id, float behindDistance) {
#endif
    vec3 pos = playerToVoxel(player);
    bool pane = isGlassPaneBlock(id);
    // 深度の復元誤差で面の所属セルをまたがないよう、立方体は整数の面に戻す
    if (!pane) pos += face * (round(dot(pos, face)) - dot(pos, face));
    ivec3 cell = ivec3(floor(pos - face * GLASS_FACE_INSET));
    bool below = isEyeInWater == 1;
    bool fromWater = false;
    if (below || pane) {
        // 手前の水面を描かない場合と、水とセルを分け合う板ガラスだけを読めばよい
        ivec3 front = ivec3(floor(pos + face * GLASS_FACE_INSET));
        uint frontData = glassVoxel(front);
        fromWater = glassVoxelWater(frontData) || (unpackVoxelBlockId(frontData) == BLOCK_AIR && below);
    }
    float ior = glassOpticalIor(id);
    float eta = ior / (fromWater ? WATER_IOR : 1.0);
    float f = fresnelDielectric(dot(-incident, normal), eta);
#ifdef RAY_GLASS_COAT_ACTIVE
    float fd = f;
    f = glassCoatFresnel(fd, coat);
#endif
#if defined GLASS_FRAME_RESOLVE && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    GlassRefraction ray = GlassRefraction(vec3(0.0), incident, vec3(f), vec3(0.0), vec3(0.0), f, eta, 0.0, 0.0, vec3(0.0), vec3(0.0));
#else
    GlassRefraction ray = GlassRefraction(vec3(0.0), incident, vec3(f), vec3(0.0), vec3(0.0), f, eta, 0.0, 0.0, vec3(0.0));
#endif
    vec3 inside = refract(incident, normal, 1.0 / eta);
    if (dot(inside, inside) < 0.5) {
        ray.fresnel = 1.0;
        ray.reflection = vec3(1.0);
        return ray;
    }
    // 法線の凹凸が非常に浅い入射を面の外へ向けると、裏のセルが決まらない
    if (dot(inside, face) >= 0.0) inside = refract(incident, face, 1.0 / eta);
    if (dot(inside, inside) < 0.5) {
        ray.fresnel = 1.0;
        ray.reflection = vec3(1.0);
        return ray;
    }

    float axialCos = max(-dot(inside, face), EPS);
    vec3 outFace = -face;
    float axialDepth = glassThickness(id, face.y);
    float farAxialDepth = axialDepth;
    int second = id;
    int third = id;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 1
    uint backData;
    bool straightThroughCell = false;
#endif
    // セルの並びが不明なら、見えている面と材質の厚さから平行な裏面を使う
    if (!pane && isInVoxelVolume(cell)) {
        ivec3 axis = ivec3(face);
        ivec3 back = cell - axis;
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 1
        backData = glassVoxel(back);
        second = unpackVoxelBlockId(backData);
        third = second == BLOCK_AIR || glassPathCube(second)
            ? unpackVoxelBlockId(glassVoxel(back - axis)) : BLOCK_AIR;
#else
        second = unpackVoxelBlockId(glassVoxel(back));
        third = unpackVoxelBlockId(glassVoxel(back - axis));
#endif
        vec3 tangentA = abs(face.y) > 0.5 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
        vec3 tangentB = vec3(1.0) - abs(face) - tangentA;
        if (second == BLOCK_AIR && third == id) {
            // 全面が隠れたブロックは影パスに出ない。床際でも左右と奥が同じ材質なら塊の内部として扱う
            ivec3 a = ivec3(tangentA);
            ivec3 b = ivec3(tangentB);
            bool filled = (unpackVoxelBlockId(glassVoxel(back + a)) == id && unpackVoxelBlockId(glassVoxel(back - a)) == id)
                || (unpackVoxelBlockId(glassVoxel(back + b)) == id && unpackVoxelBlockId(glassVoxel(back - b)) == id);
            if (filled) second = id;
        }
        if (glassPathCube(second)) axialDepth = glassPathCube(third) ? 3.0 : 2.0;
        farAxialDepth = axialDepth;

#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 1
        // 同じ列の隣のセルに出る 1 ブロックの板は、横の面との交差がない。裏の媒質もそのまま使える
        float backDistance = axialDepth / axialCos;
        straightThroughCell = axialDepth == 1.0 && ivec3(floor(pos + inside * backDistance - face * GLASS_FACE_INSET)) == back;
        if (!straightThroughCell) {
#endif
        vec3 stepDir = glassRayStep(inside);
        vec3 invAbs = 1.0 / max(abs(inside), vec3(EPS));
        vec3 planes = glassBoxPlanes(pos, cell, stepDir, stepDir * invAbs);
        // 並んだガラスではセルの境界を飛ばし、塊の外側の側面か裏の平面のうち手前を選ぶ
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 2
        float backDistance = axialDepth / axialCos;
#endif
        vec3 faceA = stepDir * tangentA;
        vec3 faceB = stepDir * tangentB;
        float sideA = glassSideDistance(cell, ivec3(faceA), dot(planes, tangentA), dot(invAbs, tangentA), backDistance);
        float sideB = glassSideDistance(cell, ivec3(faceB), dot(planes, tangentB), dot(invAbs, tangentB), min(sideA, backDistance));
        if (min(sideA, sideB) < backDistance) {
            axialDepth = min(sideA, sideB) * axialCos;
            outFace = sideA <= sideB ? faceA : faceB;
        }
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 1
        }
#endif
    }
    ray.thickness = axialDepth / axialCos;
    ray.offset = inside * ray.thickness;
#if TRANSLUCENT_BLOCK_MATERIAL > 0
    vec3 absorption = glassAbsorptionLog(id);
    vec3 logTint = absorption * axialDepth;
    if (axialDepth > 1.0 && second != id) logTint += (glassAbsorptionLog(second) - absorption) * saturate(axialDepth - 1.0);
    if (axialDepth > 2.0 && third != id) logTint += (glassAbsorptionLog(third) - absorption) * (axialDepth - 2.0);
    vec3 tint = exp2(logTint / axialCos);
#else
    const vec3 tint = vec3(1.0);
#endif
    vec3 exitPos = pos + ray.offset;
#if defined GLASS_FRAME_RESOLVE && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    ray.exitFace = outFace;
#endif
    cell = ivec3(floor(exitPos + outFace * GLASS_FACE_INSET));
#if TRANSLUCENT_BLOCK_REFRACTION_MODE == 1
    uint next = straightThroughCell ? backData : glassVoxel(cell);
#else
    uint next = glassVoxel(cell);
#endif
    bool markedWater = glassVoxelWater(next);
    // 面のない水を補うのは、カメラが水中か、ガラスの下に水が隠れる下向きの出口だけ
    bool toWater = markedWater || ((below || outFace.y < 0.0) && unpackVoxelBlockId(next) == BLOCK_AIR
        && glassWaterColumn(exitPos + outFace * GLASS_FACE_INSET));
    float outEta = (toWater ? WATER_IOR : 1.0) / ior;
    bool parallel = dot(outFace, face) < -0.5;
    // 同じ媒質に戻る平らな板では、2 回目の屈折を解かなくても向きが元に戻る
    bool straight = parallel && fromWater == toWater && dot(normal, face) > 0.999999;
    vec3 outside = straight ? incident : refract(inside, -outFace, 1.0 / outEta);
    if (dot(outside, outside) < 0.5) {
        // 裏面で反射した光は入った面へ戻る。側面で反射した光は、板の裏の平面に向かう
        float returnDistance = parallel ? ray.thickness : (farAxialDepth - axialDepth) / axialCos;
        ray.offset += reflect(inside, outFace) * returnDistance;
        ray.direction = reflect(incident, outFace);
        ray.thickness += returnDistance;
        ray.internalReflection = (1.0 - f) * tint * tint;
        // 氷の上面で折り返すと、水中フォグは手前だけでなく氷を戻った所から映る物までにも掛かる
        if (id == BLOCK_ICE && fromWater && parallel) ray.waterLength = max(behindDistance - ray.thickness, 0.0);
    } else {
        ray.direction = outside;
        if (parallel && fromWater == toWater) {
#ifdef RAY_GLASS_COAT_ACTIVE
            glassSlabFresnel2(f, fd, tint, ray.reflection, ray.transmission);
#else
            glassSlabFresnel(f, tint, ray.reflection, ray.transmission);
#endif
        } else {
            float fOut = fresnelDielectric(dot(inside, outFace), outEta);
            ray.transmission = (1.0 - f) * (1.0 - fOut) * tint;
        }
        if (toWater) {
            float limit = max(behindDistance - ray.thickness, 0.0);
            // 上面直下では、中に流体面を持たない水のセルまで空気として切らない
            ray.waterLength = markedWater && !fromWater && outFace.y >= 0.0
                ? glassWaterLength(exitPos, outside, cell, limit, ray.waterOutward) : limit;
        }
    }
    return ray;
}
#endif

#endif
