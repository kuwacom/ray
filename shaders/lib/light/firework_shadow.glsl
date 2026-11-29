/*
 * 花火の光の遮り (light モジュール)。着色点から花火へボクセルのレイを辿る (設置光源の影と同じ traceVisibility)
 * 花火は上空でボクセルの範囲の外にあることが多い。traceVisibility は細かい窓と外側の粗い範囲の端まで辿り、その外では遮りなしとみなす
 * 範囲の外の地形 (遠くの丘) では遮らない
 * firework_light.glsl から分けたのは、粒の頂点 (gbuffers) や begin・霧の合成がトレースの本文を読み込まないため
 */
#ifndef LIGHT_FIREWORK_SHADOW_GLSL
#define LIGHT_FIREWORK_SHADOW_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_far.glsl"
//@include "/lib/light/firework_light.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/light/voxel_lod.glsl"
//@include "/lib/buffers/images.glsl"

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
#if defined FIREWORK_FAR_SHADOWS && VOXEL_FAR_RANGE > 0
    if (!isInLightVolume(playerToVoxel(playerPos + geoNormal * TRACE_NORMAL_OFFSET))) return FIREWORK_SHADOW_PASS;
#else
    if (!isInVoxelVolume(playerToVoxel(playerPos + geoNormal * TRACE_NORMAL_OFFSET))) return FIREWORK_SHADOW_PASS;
#endif
    target = fireworkShadowTarget(s, dither);
    return FIREWORK_SHADOW_TRACE;
#else
    return FIREWORK_SHADOW_PASS;
#endif
}

#if defined LIGHT_SHADOWS && defined FIREWORK_FAR_SHADOWS && VOXEL_FAR_RANGE > 0
// 窓の外のかすかな光のために長いレイを出さない。細かい窓や映り込む火花の明るさは変えない
const float FIREWORK_FAR_SHADOW_MIN_IRRADIANCE = 0.003;

/*
 * 窓の外を始点にする花火のレイは空を長く通る。空の 4x2x4 テクセルでは DDA の歩幅を大きくし、
 * 塞がったテクセルと細かい窓では 1 ブロックの遮りを保つ (薄い壁を膨らませない)
 */
float traceFireworkFarShadow(vec3 fromVoxel, vec3 toVoxel) {
    const ivec3 size = ivec3(4, 2, 4);
    const float eps = 1e-4;
    ivec3 offset = voxelFarCell(ivec3(0));
    ivec3 gridLo = voxelFarAlign();
    ivec3 gridHi = gridLo + ivec3(VOXEL_FAR_SIZE, voxelFarHeight(), VOXEL_FAR_SIZE);
    vec3 o = fromVoxel + vec3(offset);
    vec3 delta = toVoxel - fromVoxel;
    float len = length(delta);
    if (len < eps) return 1.0;
    vec3 dir = delta / len;
    ivec3 first = ivec3(floor(fromVoxel)) + offset;
    ivec3 last = ivec3(floor(toVoxel)) + offset;
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    ivec3 nextFace = max(stepDir, ivec3(0));
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 invDir = vec3(stepDir) * tDelta;
    ivec3 q = first / size;
    vec3 tMax = (vec3((q + nextFace) * size) - o) * invDir;
    vec3 coarseDelta = tDelta * vec3(size);
    float t = 0.0;
    if (any(lessThan(first, gridLo)) || any(greaterThanEqual(first, gridHi))) return 1.0;
    while (t < len) {
        ivec3 base = q * size;
        ivec3 hi = base + size - 1;
        if (any(lessThan(hi, gridLo)) || any(greaterThanEqual(base, gridHi))) break;
        float nextT = minOf(tMax);
        uint mask = texelFetch(voxelFarSampler, voxelFarTexel(base), 0).r;
        bool overlapsFine = all(lessThan(base - offset, VOXEL_SIZE)) && all(greaterThanEqual(hi, offset));
        if (mask != 0u || overlapsFine) {
            ivec3 c = clamp(ivec3(floor(o + dir * (t + eps))), base, hi);
            vec3 cellT = (vec3(c + nextFace) - o) * invDir;
            float endT = min(nextT, len);
            for (int i = 0; i < 8; i++) { // 4 + 2 + 4 - 2 セルまで交差する
                if (any(lessThan(c, gridLo)) || any(greaterThanEqual(c, gridHi))) return 1.0;
                if (c == last) return 1.0;
                if (c != first) {
                    ivec3 v = c - offset;
                    bool blocked = overlapsFine && isInVoxelVolume(v) ? isVoxelLodOccluder(fetchVoxelBlockId(v)) : (mask & voxelFarBit(c)) != 0u;
                    if (blocked) return 0.0;
                }
                float cellNext = minOf(cellT);
                if (cellNext >= endT) break;
                if (cellT.x == cellNext) { c.x += stepDir.x; cellT.x += tDelta.x; }
                else if (cellT.y == cellNext) { c.y += stepDir.y; cellT.y += tDelta.y; }
                else { c.z += stepDir.z; cellT.z += tDelta.z; }
            }
        }
        t = nextT;
        if (tMax.x == nextT) { q.x += stepDir.x; tMax.x += coarseDelta.x; }
        else if (tMax.y == nextT) { q.y += stepDir.y; tMax.y += coarseDelta.y; }
        else { q.z += stepDir.z; tMax.z += coarseDelta.z; }
    }
    return 1.0;
}

// 始点 (fromVoxel) が細かい窓の外の時の遮り (shadowFireworkLight の窓の外の分)
LightSample shadowFireworkLightFar(LightSample s, vec3 fromVoxel, float dither) {
    float intensity = maxOf(s.irradiance);
    const float cutoff = FIREWORK_FAR_SHADOW_MIN_IRRADIANCE * PHYSICAL_DARKEST;
    if (intensity > cutoff && isInVoxelFarRange(fromVoxel)) {
        float strength = smoothstep(cutoff, 2.0 * cutoff, intensity);
        float visible = traceFireworkFarShadow(fromVoxel, fireworkShadowTarget(s, dither));
        s.irradiance *= 1.0 - strength * LIGHT_SHADOW_STRENGTH * (1.0 - visible);
    }
    return s;
}
#endif

/*
 * 遮りを掛けた花火の光。geoNormal: 幾何法線 (始点を面の手前へ押し出す。光源に背を向けた面は自分のブロックの影なので 0)
 * エンティティ (三角形・占有) では遮らない。花火 1 つの光に体の影を付けると、全画素で三角形を辿る分だけ重い
 */
LightSample shadowFireworkLight(LightSample s, vec3 playerPos, vec3 geoNormal, float dither) {
#ifdef LIGHT_SHADOWS
    if (maxOf(s.irradiance) <= 0.0) return s;
    if (dot(geoNormal, s.direction) <= 0.0) return noLight();
    vec3 fromVoxel = playerToVoxel(playerPos + geoNormal * TRACE_NORMAL_OFFSET);
#if defined FIREWORK_FAR_SHADOWS && VOXEL_FAR_RANGE > 0
    if (!isInVoxelVolume(fromVoxel)) return shadowFireworkLightFar(s, fromVoxel, dither);
#else
    if (!isInVoxelVolume(fromVoxel)) return s;
#endif
    uint flags = blockLightTraceFlags() & ~(TRACE_ENTITIES | TRACE_PLAYER);
    s.irradiance *= blockLightShadow(traceVisibility(fromVoxel, fireworkShadowTarget(s, dither), flags, dither, 0.0, 0.0));
#endif
    return s;
}

#endif
