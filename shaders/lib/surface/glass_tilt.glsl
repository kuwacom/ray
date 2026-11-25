#ifndef SURFACE_GLASS_TILT_GLSL
#define SURFACE_GLASS_TILT_GLSL

//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/light/glass_sprite.glsl"

#if defined GLASS_CAUSTIC || defined REFLECTOR_GLASS_CAUSTIC
const float GLASS_IOR_DELTA = 0.5;

// 高さの勾配。正のふくらみの中心へ光を寄せるため、法線の接線成分とは符号が逆
vec2 glassSurfaceTilt(ivec3 worldCell, int face, vec2 uv, int sprite, const int mode) {
#ifdef GLASS_CAUSTIC_SPRITE
    if (mode == 1) return glassSpriteTilt(sprite, uv);
#endif
#if GLASS_CAUSTIC_MODE == 2 || GLASS_CAUSTIC_MODE == 3 || REFLECTOR_GLASS_CAUSTIC_MODE == 2 || REFLECTOR_GLASS_CAUSTIC_MODE == 3
    if (mode == 2 || mode == 3) {
        const float height = 1.0 / (16.0 * GLASS_LENS_FOCUS * GLASS_IOR_DELTA);
        float direction = mode == 2 ? -1.0 : 1.0;
        return direction * 8.0 * height * (uv - 0.5);
    }
#endif
#if GLASS_CAUSTIC_MODE == 4 || REFLECTOR_GLASS_CAUSTIC_MODE == 4
    if (mode == 4) {
        vec2 tilt = vec2(0.0);
        uvec3 seed = uvec3(worldCell) + uvec3(401, 733, 1531) * uint(face);
        for (int i = 0; i < 5; i++) {
            vec3 r = hash3(seed + uvec3(137, 331, 197) * uint(i));
            vec2 d = uv - mix(vec2(0.1), vec2(0.9), r.xy);
            float radius = i < 3 ? mix(0.15, 0.35, r.z) : 0.03;
            float height = i < 3 ? mix(0.005, 0.011, r.z) * (r.x < 0.5 ? -1.0 : 1.0) : 0.0018;
            float invR2 = 1.0 / (radius * radius);
            tilt -= 2.0 * height * invR2 * exp(-dot(d, d) * invR2) * d;
        }
        vec3 wave = hash3(seed + uvec3(179, 271, 487));
        const vec2 waveDir = vec2(0.8, 0.6);
        float frequency = (2.0 * PI) / mix(0.6, 0.9, wave.x);
        return tilt + (0.004 * frequency * cos(frequency * dot(uv, waveDir) + 2.0 * PI * wave.y)) * waveDir;
    }
#endif
#if GLASS_CAUSTIC_MODE == 5 || REFLECTOR_GLASS_CAUSTIC_MODE == 5
    if (mode == 5) {
        const float frequency = 8.0 * PI;
        return vec2(-0.006 * frequency * sin(frequency * uv.x), 0.0);
    }
#endif
#if GLASS_CAUSTIC_MODE == 6 || REFLECTOR_GLASS_CAUSTIC_MODE == 6
    if (mode == 6) {
        const float frequency = 8.0 * PI;
        vec2 p = frequency * uv;
        return -0.005 * frequency * sin(p) * cos(p.yx);
    }
#endif
    return vec2(0.0);
}

vec2 glassPhotonTilt(ivec3 cell, int face, vec2 uv, int sprite, bool pane, vec3 U, const int mode) {
#ifdef GLASS_CAUSTIC_SPRITE
    if (pane && mode == 1) {
        // バニラの腕はスプライトの左右を中央の柱の両側に割り振る
        bool flip = U.x + U.z < 0.0;
        float u = flip ? 1.0 - uv.x : uv.x;
        uv.x = u < 0.5 ? u + 9.0 / 16.0 : u - 9.0 / 16.0;
        vec2 tilt = glassSpriteTilt(sprite, uv);
        if (flip) tilt.x = -tilt.x;
        return tilt;
    }
#endif
    return glassSurfaceTilt(cell, face, uv, sprite, mode);
}
#endif

#endif
