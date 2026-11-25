#ifndef COMMON_WATER_REFRACT_GLSL
#define COMMON_WATER_REFRACT_GLSL

//@include "/lib/common/water_waves.glsl"

vec3 waterRefractLightDir(vec3 L) {
    vec2 horizontal = L.xz / WATER_IOR;
    return vec3(horizontal.x, sqrt(1.0 - dot(horizontal, horizontal)), horizontal.y);
}

// 水平面を通る光束を保ったまま、水中の面から見える光の向きに変える
void waterRefractSun(inout vec3 direction, inout vec3 irradiance, float waterDepth) {
    if (waterDepth <= 0.0 || direction.y <= 0.0) return;
    vec3 underwater = waterRefractLightDir(direction);
    irradiance *= direction.y / underwater.y;
    direction = underwater;
}

#endif
