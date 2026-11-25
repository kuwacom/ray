#ifndef SURFACE_CAUSTIC_SOURCE_GLSL
#define SURFACE_CAUSTIC_SOURCE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/light_bins.glsl"
//@include "/lib/common/shadow_space.glsl"
//@include "/lib/surface/sun_shadow.glsl"

// 面の向きに対する光の cos の下限 (かすめ角で面を見つけても受信側の寄与がほぼ 0)
const float REFLECTOR_MIN_COS = 0.02;
// 面の向き 0-3: ±x ±z、4: 上向きの面 (上から受けた光は上へ返り、下向きの面を照らす)
vec3 reflectorFaceNormal(int k) {
    vec3 n = vec3(0.0);
    if (k == 4) n.y = 1.0;
    else n[k < 2 ? 0 : 2] = (k & 1) == 0 ? 1.0 : -1.0;
    return n;
}

int reflectorFaceAxis(int k) { return k < 2 ? 0 : (k < 4 ? 2 : 1); }

// テクスチャの u, v が増える向き (ボクセル空間)。reflectorFaceUv と同じ向き
void reflectorFaceBasis(int axis, float outward, out vec3 U, out vec3 V) {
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
// 影マップの遮蔽の自己交差を避ける面からの浮かせ量 (影マップのテクセルの何倍か)
const float REFLECTOR_SHADOW_BIAS_TEXELS = 1.5;
const float REFLECTOR_SHADOW_OFFSET_MIN = 0.1;

#if defined HAS_SUN_SHADOWS && (defined REFLECTOR_SUN || defined GLASS_CAUSTIC)
// 面の点の太陽の可視率 (影マップを 1 回引く。面から離して自分の影を避ける)。範囲外は 1
float reflectorSunVisibility(vec3 qPlayer, vec3 n) {
    vec3 clip0 = playerToShadowClip(qPlayer);
    float texel = shadowTexelWorldSize(clip0.xy);
    vec3 clip = playerToShadowClip(qPlayer + n * (REFLECTOR_SHADOW_OFFSET_MIN + REFLECTOR_SHADOW_BIAS_TEXELS * texel));
    vec2 uv = shadowClipToUv(clip.xy);
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return 1.0;
    float z = shadowClipToDepth(clip.z) - SHADOW_CONSTANT_BIAS * texel * shadowDepthPerBlock();
    return shadowCompareBilinear(shadowtex1, uv, z);
}
#endif

#endif
