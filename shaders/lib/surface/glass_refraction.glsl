#ifndef SURFACE_GLASS_REFRACTION_GLSL
#define SURFACE_GLASS_REFRACTION_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/surface/brdf.glsl"
//@include "/lib/surface/glass_optics.glsl"

#if GLASS_REFRACTION > 0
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
};

uint glassVoxel(ivec3 cell) {
    return isInVoxelVolume(cell) ? fetchVoxelBlockData(cell) : 0u;
}

bool glassVoxelWater(uint data) { return voxelIsWaterMedium(data, unpackVoxelBlockId(data)); }

bool glassPathCube(int id) { return isGlassOrIceCube(id) || id == BLOCK_HONEY || id == BLOCK_SLIME; }

// 交差距離は同じ原点から測る。角で 2 軸が同時に境を越えた場合は、その両方を越えたセルを読む
vec3 glassBoxPlanes(vec3 pos, ivec3 cell, vec3 stepDir, vec3 invDir) {
    return (vec3(cell) + max(stepDir, 0.0) - pos) * invDir;
}

vec4 glassBoxExit(vec3 planes, vec3 stepDir) {
    if (planes.x <= min(planes.y, planes.z)) return vec4(stepDir.x, 0.0, 0.0, planes.x);
    if (planes.y <= planes.z) return vec4(0.0, stepDir.y, 0.0, planes.y);
    return vec4(0.0, 0.0, stepDir.z, planes.z);
}

vec3 glassRayStep(vec3 direction) { return mix(vec3(-1.0), vec3(1.0), greaterThanEqual(direction, vec3(0.0))); }

vec3 glassRayCellStep(vec3 planes, float distance, vec3 stepDir) {
    return stepDir * vec3(lessThanEqual(planes, vec3(distance)));
}

vec3 glassAbsorptionLog(int id) {
    // 氷の緑は中間波長の暫定値。散乱の白さは前方の層が受け持つ
    if (id == BLOCK_ICE) return vec3(0.5, 0.05, 0.005) * -1.442695;
    if (id == BLOCK_HONEY) return log2(vec3(0.831, 0.571, 0.037));
    return log2(max(glassCellTransmittance(id), vec3(EPS)));
}

// 水槽の近い対岸はセルの面で止まり、3 セルより奥は不透明面の深度で止める
float glassWaterLength(vec3 pos, vec3 direction, ivec3 cell, float limit) {
    vec3 stepDir = glassRayStep(direction);
    vec3 invAbs = 1.0 / max(abs(direction), vec3(EPS));
    vec3 planes = glassBoxPlanes(pos, cell, stepDir, stepDir * invAbs);
    vec4 edge = glassBoxExit(planes, stepDir);
    vec3 crossed = glassRayCellStep(planes, edge.w, stepDir);
    cell += ivec3(crossed);
    if (edge.w >= limit || !glassVoxelWater(glassVoxel(cell))) return clamp(edge.w, 0.0, limit);
    planes += abs(crossed) * invAbs;
    edge = glassBoxExit(planes, stepDir);
    crossed = glassRayCellStep(planes, edge.w, stepDir);
    cell += ivec3(crossed);
    if (edge.w >= limit || !glassVoxelWater(glassVoxel(cell))) return clamp(edge.w, 0.0, limit);
    planes += abs(crossed) * invAbs;
    edge = glassBoxExit(planes, stepDir);
    cell += ivec3(glassRayCellStep(planes, edge.w, stepDir));
    return edge.w >= limit || !glassVoxelWater(glassVoxel(cell)) ? clamp(edge.w, 0.0, limit) : limit;
}

GlassRefraction glassRefraction(vec3 player, vec3 incident, vec3 normal, vec3 face, int id, float behindDistance) {
    vec3 pos = playerToVoxel(player);
    bool pane = isGlassPaneBlock(id);
    // 深度の復元誤差で面の所属セルをまたがないよう、立方体は整数の面に戻す
    if (!pane) pos += face * (round(dot(pos, face)) - dot(pos, face));
    ivec3 cell = ivec3(floor(pos - face * GLASS_FACE_INSET));
    ivec3 front = ivec3(floor(pos + face * GLASS_FACE_INSET));
    uint frontData = glassVoxel(front);
    // 水面より先にガラスが見えているとき、面を描かず未登録の水中セルでも手前の媒質は水になる
    bool fromWater = glassVoxelWater(frontData) || (unpackVoxelBlockId(frontData) == BLOCK_AIR && isEyeInWater == 1);
    float ior = glassOpticalIor(id);
    float eta = ior / (fromWater ? WATER_IOR : 1.0);
    float f = fresnelDielectric(dot(-incident, normal), eta);
    GlassRefraction ray = GlassRefraction(vec3(0.0), incident, vec3(f), vec3(0.0), vec3(0.0), f, eta, 0.0, 0.0);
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

    vec3 outFace = -face;
    float distance = glassThickness(id, face.y) / max(-dot(inside, face), EPS);
    uint next;
    vec3 logTint = vec3(0.0);
    if (pane) {
        cell = ivec3(floor(pos + inside * distance + outFace * GLASS_FACE_INSET));
        next = glassVoxel(cell);
    } else {
        vec3 stepDir = glassRayStep(inside);
        vec3 invAbs = 1.0 / max(abs(inside), vec3(EPS));
        vec3 planes = glassBoxPlanes(pos, cell, stepDir, stepDir * invAbs);
        vec4 edge = glassBoxExit(planes, stepDir);
        vec3 crossed = glassRayCellStep(planes, edge.w, stepDir);
        cell += ivec3(crossed);
        next = glassVoxel(cell);
        distance = edge.w;
        int second = unpackVoxelBlockId(next);
        if (glassPathCube(second)) {
            // 直に接した色付きガラスを含め、前と同じ材質なら長さを合計してから吸収を掛ける
            planes += abs(crossed) * invAbs;
            edge = glassBoxExit(planes, stepDir);
            crossed = glassRayCellStep(planes, edge.w, stepDir);
            cell += ivec3(crossed);
            next = glassVoxel(cell);
            int third = unpackVoxelBlockId(next);
            float secondEnd = edge.w;
            if (third == second) {
                planes += abs(crossed) * invAbs;
                edge = glassBoxExit(planes, stepDir);
                cell += ivec3(glassRayCellStep(planes, edge.w, stepDir));
                next = glassVoxel(cell);
                secondEnd = edge.w;
            }
#if GLASS_MATERIAL > 0
            if (second != id) logTint = glassAbsorptionLog(second) * max(secondEnd - distance, 0.0);
#endif
            if (second == id) distance = secondEnd;
        }
        outFace = edge.xyz;
        ray.thickness = edge.w;
    }
    ray.thickness = pane ? distance : ray.thickness;
    ray.offset = inside * ray.thickness;
#if GLASS_MATERIAL > 0
    vec3 tint = exp2(glassAbsorptionLog(id) * max(distance, 0.0) + logTint);
#else
    const vec3 tint = vec3(1.0);
#endif
    bool toWater = glassVoxelWater(next);
    float outEta = (toWater ? WATER_IOR : 1.0) / ior;
    vec3 outside = refract(inside, -outFace, 1.0 / outEta);
    bool parallel = dot(outFace, face) < -0.5;
    if (dot(outside, outside) < 0.5) {
        ray.direction = reflect(inside, -outFace);
        if (parallel) {
            // 平行な裏面なら反射した光は入った面へ戻る。水の中から見上げた氷の全反射に使う
            ray.offset += ray.direction * ray.thickness;
            ray.direction = refract(ray.direction, -face, eta);
        }
        ray.internalReflection = (1.0 - f) * tint * tint;
    } else {
        ray.direction = outside;
        if (parallel && fromWater == toWater) {
            glassSlabFresnel(f, tint, ray.reflection, ray.transmission);
        } else {
            float fOut = fresnelDielectric(dot(inside, outFace), outEta);
            ray.transmission = (1.0 - f) * (1.0 - fOut) * tint;
        }
        if (toWater) ray.waterLength = glassWaterLength(pos + ray.offset, outside, cell, max(behindDistance - ray.thickness, 0.0));
    }
    return ray;
}
#endif

#endif
