/*
 * 反射光の芯 (平らな鏡の経路) の受け渡し (REFLECTOR_LIGHT、surface モジュール)
 * deferred10_a (program/surface/reflector_gi.csh) が GI の解像度の画素ごとに、光源の向きに垂直な照度と光の来る向きを TEX_REFLECTOR_LIGHT に書き、
 * deferred30 (program/surface/opaque_shading.fsh) がほかの光源と同じく拡散と鏡面 (金属・鉱物の照り返し、キラキラ、白飛びの受け渡し) で受ける
 * GI の照度に足すと金属 (拡散がほぼ 0) が反射光で明るくならず、GI の多重反射の履歴に入って GI のレイがまれに当てる明るい点のノイズになった
 * 向きは八面体の 45 x 45 の格子の番号を a に入れる (fp16 は 2048 までの整数をそのまま持てる。1 マスは約 4 度)。0 は反射光なし
 */
#ifndef SURFACE_REFLECTOR_STORE_GLSL
#define SURFACE_REFLECTOR_STORE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/encoding.glsl"

const float REFLECTOR_DIR_GRID = 45.0;
// 反射光の像の見かけの半径 (ラジアン)。太陽の像が金属の芯のローブでぼけた大きさ。受け手の鏡面のローブを広げる
const float REFLECTOR_IMAGE_ANGULAR_SIZE = 0.05;

float reflectorDirEncode(vec3 dir) {
    vec2 c = floor(octEncode(dir) * (REFLECTOR_DIR_GRID - 1.0) + 0.5);
    return c.y * REFLECTOR_DIR_GRID + c.x + 1.0;
}

vec3 reflectorDirDecode(float code) {
    code -= 1.0;
    float y = floor((code + 0.5) / REFLECTOR_DIR_GRID);
    float x = floor(code + 0.5) - y * REFLECTOR_DIR_GRID;
    return octDecode(vec2(x, y) / (REFLECTOR_DIR_GRID - 1.0));
}

// 画面の画素 texel の芯を持つ GI の解像度の画素 (reflector_gi.csh の low)
ivec2 reflectorStoreTexel(ivec2 texel) {
#if GI_RES == 1
    return texel;
#else
    return texel >> 1;
#endif
}

#endif
