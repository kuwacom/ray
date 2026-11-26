/*
 * 花火の光の遮り (light モジュール)。着色点から花火へボクセルのレイを辿る (設置光源の影と同じ traceVisibility)
 * 花火は上空でボクセルの範囲の外にあることが多い。traceVisibility は細かい窓と外側の粗い範囲の端まで辿り、その外では遮りなしとみなす
 * 範囲の外の地形 (遠くの丘) では遮らない
 * firework_light.glsl から分けたのは、粒の頂点 (gbuffers) や begin・霧の合成がトレースの本文を読み込まないため
 */
#ifndef LIGHT_FIREWORK_SHADOW_GLSL
#define LIGHT_FIREWORK_SHADOW_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_far.glsl"
//@include "/lib/light/firework_light.glsl"

// 終点を火花の球の半径のこの割合の円板で揺らして半影にする (TAA で均す)。球いっぱいでは影がぼけすぎて壁の裏も明るんだ
const float FIREWORK_SHADOW_SOFTNESS = 0.4;
// 円板の半径の位相を角度と別にする倍率 (同じ dither で角度と半径がそろうと点が渦の線に並ぶ)
const float FIREWORK_SHADOW_DISK_PHASE = 7.31;

// fireworkShadowSetup の結果
const int FIREWORK_SHADOW_PASS = 0;  // 辿らずそのまま (光が無い・ボクセルの範囲の外)
const int FIREWORK_SHADOW_BACK = 1;  // 光源に背を向けた面 (光なし)
const int FIREWORK_SHADOW_TRACE = 2; // target へ辿る

/*
 * 遮りの辿り方と終点 (ボクセル座標)。始点は playerToVoxel(playerPos + geoNormal * TRACE_NORMAL_OFFSET)、
 * フラグは blockLightTraceFlags() からエンティティを外したもの、半影の揺らぎは dither
 * (設置光源の鏡面と同じ始点・フラグなので、composite2 は lib/surface/surface_lights.glsl の SL_EXTRA_TRACE で同じループで辿る)
 */
// 半影の終点 (ボクセル座標)。火花の球の半径の円板の上で dither で揺らす
vec3 fireworkShadowTarget(LightSample s, float dither) {
    mat3 tbn = tbnFromNormal(s.direction);
    float a = dither * TAU;
    vec2 disk = sqrt(fract(dither * FIREWORK_SHADOW_DISK_PHASE)) * vec2(cos(a), sin(a)) * (fireworkLight.posRadius.w * FIREWORK_SHADOW_SOFTNESS);
    return playerToVoxel(fireworkLight.posRadius.xyz) + tbn[0] * disk.x + tbn[1] * disk.y;
}

// shadowFireworkLight と同じ判定で、辿り方と終点だけを返す
int fireworkShadowSetup(LightSample s, vec3 playerPos, vec3 geoNormal, float dither, out vec3 target) {
    target = vec3(0.0);
#ifdef LIGHT_SHADOWS
    if (maxOf(s.irradiance) <= 0.0) return FIREWORK_SHADOW_PASS;
    if (dot(geoNormal, s.direction) <= 0.0) return FIREWORK_SHADOW_BACK;
    if (!isInLightVolume(playerToVoxel(playerPos + geoNormal * TRACE_NORMAL_OFFSET))) return FIREWORK_SHADOW_PASS;
    target = fireworkShadowTarget(s, dither);
    return FIREWORK_SHADOW_TRACE;
#else
    return FIREWORK_SHADOW_PASS;
#endif
}

/*
 * 遮りを掛けた花火の光。geoNormal: 幾何法線 (始点を面の手前へ押し出す。光源に背を向けた面は自分のブロックの影なので 0)
 * エンティティ (三角形・占有) では遮らない。花火 1 つの光に体の影を付けると、全画素で三角形を辿る分だけ重い
 */
LightSample shadowFireworkLight(LightSample s, vec3 playerPos, vec3 geoNormal, float dither) {
#ifdef LIGHT_SHADOWS
    if (maxOf(s.irradiance) <= 0.0) return s;
    if (dot(geoNormal, s.direction) <= 0.0) return noLight();
    vec3 fromVoxel = playerToVoxel(playerPos + geoNormal * TRACE_NORMAL_OFFSET);
    if (!isInLightVolume(fromVoxel)) return s;
    uint flags = blockLightTraceFlags() & ~(TRACE_ENTITIES | TRACE_PLAYER);
    s.irradiance *= blockLightShadow(traceVisibility(fromVoxel, fireworkShadowTarget(s, dither), flags, dither, 0.0, 0.0));
#endif
    return s;
}

#endif
