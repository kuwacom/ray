#ifndef SURFACE_CAUSTIC_SOURCE_GLSL
#define SURFACE_CAUSTIC_SOURCE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/common/water_refract.glsl"
//@include "/lib/surface/sun_shadow.glsl"

#ifdef CAUSTIC_TRANSMISSION
// 面の向きに対する光の cos の下限 (かすめ角で面を見つけても受信側の寄与がほぼ 0)
const float CAUSTIC_TRANSMISSION_MIN_COS = 0.02;
#endif
#ifdef GLASS_CAUSTIC
// 面の向き 0-3: ±x ±z、4: 上向きの面 (上から受けた光は上へ返り、下向きの面を照らす)、5: 下向きの面
vec3 glassCausticFaceNormal(int k) {
    vec3 n = vec3(0.0);
    if (k >= 4) n.y = k == 4 ? 1.0 : -1.0;
    else n[k < 2 ? 0 : 2] = (k & 1) == 0 ? 1.0 : -1.0;
    return n;
}

int glassCausticFaceAxis(int k) { return k < 2 ? 0 : (k < 4 ? 2 : 1); }

// テクスチャの u, v が増える向き (ボクセル空間)。reflectorFaceUv と同じ向き
void glassCausticFaceBasis(int axis, float outward, out vec3 U, out vec3 V) {
    U = vec3(0.0);
    V = vec3(0.0);
    if (axis == 1) {
        U.x = 1.0;
        V.z = 1.0;
        return;
    }
    V.y = -1.0;
    if (axis == 0) U.z = outward > 0.0 ? -1.0 : 1.0;
    else U.x = outward > 0.0 ? 1.0 : -1.0;
}
// ガラスまでの光は入口で受ける。透過・屈折した後の経路は出射レイで別に遮る
float glassEntrySunVisibility(vec3 player) {
    vec3 clip = playerToShadowClip(waterShadowPoint(player, vec3(0.0)));
    vec2 uv = shadowClipToUv(clip.xy);
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return 1.0;
    float z = shadowClipToDepth(clip.z) - shadowTexelWorldSize(clip.xy) * shadowDepthPerBlock();
    return shadowCompareBilinear(shadowtex1, uv, z);
}
#endif

#endif
