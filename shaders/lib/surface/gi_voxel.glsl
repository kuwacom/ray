#ifndef SURFACE_GI_VOXEL_GLSL
#define SURFACE_GI_VOXEL_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/sky_height.glsl"
//@include "/lib/light/trace.glsl"
//@include "/lib/light/voxel_lod.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/surface/gi.glsl"
//@include "/lib/surface/lighting.glsl"

#if GI_MODE == 2 || GI_MODE == 3 || defined GI_SKY_RAYS
float giToGround(vec3 dir) { return smoothstep(0.0, 0.1, -dir.y); }

// 空へ抜けたレイの空の放射 (SH と同じ強さ・彩度の調整、地平線から地面へ移る分は除く)
vec3 giSkyMissRadiance(vec3 dir) { return shSkyGrade(getSkyRadiance(dir)) * (1.0 - giToGround(dir)); }
#endif

#if GI_MODE == 2 || GI_MODE == 3
/*
 * 何にも当たらなかったレイの放射
 * 下向きは遠くの地面 (deferred30 が空の SH から引いた灰色の地面) を見たとみなす。画面の外へ出た SSGI のレイや、
 * 崖の上・空中の足場から届かないボクセルのレイで、地面の照り返しが丸ごと消えないように
 * 上向きは方向ごとの空の色 (GI_TRACES_SKY。SH と同じ強さ・彩度の調整)。混ぜ方は prepare1 の SH と同じ (地平線から 0.1 で地面に切り替わる)
 * gate: 空の光に掛ける絞り (ボクセルは giVoxelSkyGate、SSGI は画面外の遮蔽が分からないのでスカイライトの曲線のまま)
 */
vec3 giGroundRadiance(float gate) {
    return shSkyGrade(skyGroundIrradianceRaw()) * (GI_GROUND_REPLACE * RCP_PI * gate);
}

vec3 giMissRadiance(vec3 dir, vec3 groundRadiance, float gate) {
    vec3 r = groundRadiance * giToGround(dir);
    // GI_RAY_SKY の空の光は GI_STRENGTH を掛けない別の合計で運ぶ (main)
#if defined GI_TRACES_SKY && !defined GI_RAY_SKY
    r += giSkyMissRadiance(dir) * (gate * LOOK_GI_SKY_OCCLUSION);
#endif
    return r;
}
#endif

// 増やした分のレイ (base 本目から) は、次のフレームの方向の列と重ならないよう半分ずらす
vec2 giExtraRayShift(int i, int base) { return i >= base ? vec2(0.5) : vec2(0.0); }

#if GI_MODE == 3 && (!defined OFFSCREEN_GI_UPDATE || defined RAY_WATER_OFFSCREEN_GI)
#if VOXEL_RAY_LOD_MODE > 0 || VOXEL_FAR_RANGE > 0
const float VOXEL_GI_DISTANCE = float(VOXEL_RAY_LOD_GI_DISTANCE);
#else
const float VOXEL_GI_DISTANCE = 32.0;
#endif

#ifdef OFFSCREEN_GI_UPDATE
const int GI_OFFSCREEN_RAYS = max(GI_SAMPLES / 2, 1);
#endif

// skyIrr: GI_RAY_SKY の時の空の光の照度 (GI_STRENGTH を掛けない別の合計)。そうでなければ 0
vec3 voxelIndirect(vec3 playerPos, vec3 normal, vec3 geoNormal, float skyLm, vec4 noise, int rayScale, out vec3 skyIrr) {
    mat3 basis = tbnFromNormal(normal);
#if defined GI_ENTITY_OCCLUSION_ACTIVE && defined GI_RAW_ENTITY_RAYS
    vec3 origin = voxelToPlayer(giEntityOrigin);
#else
    vec3 origin = voxelRayOrigin(playerPos, geoNormal);
#endif
    skyIrr = vec3(0.0);
    // ボクセル体積の外はレイを追えないので 0 (deferred30 が空の SH の環境光を使う)。端は GI_VOXEL_FADE の幅で 0 へ落とす
    float edge = giVoxelWeight(origin);
    if (edge <= 0.0) return vec3(0.0);
    vec3 sum = vec3(0.0);
    vec3 skySum = vec3(0.0);
#ifdef GI_TRACES_SKY
    float gate = giVoxelSkyGate(skyLm);
#else
    float gate = skylightCurve(skyLm);
#endif
    vec3 ground = giGroundRadiance(gate);
#if VOXEL_RAY_LOD_MODE > 0
    // 遠い着色点ほどレイの本数を減らす。フルは 1 本を細かいまま辿り、LOD は遠くを粗いセルで辿る (lib/light/trace.glsl traceVoxelRayLod)
    giVoxelLodTier = voxelRayLodTier(playerToVoxel(origin), noise.z);
    giVoxelLodOffset = voxelRayLodOffset(noise.z);
    int sampleDiv = giVoxelLodTier == 0 ? 1 : (giVoxelLodTier == 1 ? VOXEL_RAY_LOD_RAY_SCALE : VOXEL_RAY_LOD_RAY_SCALE * VOXEL_RAY_LOD_RAY_SCALE);
#else
    int sampleDiv = 1;
#endif
#if VOXEL_FAR_RANGE > 0 && VOXEL_FAR_RAY_SCALE > 1
    // 細かい窓の外の着色点もレイの本数を減らす (block_light_trace.csh と同じ)
    if (!isInVoxelVolume(playerToVoxel(origin))) sampleDiv *= VOXEL_FAR_RAY_SCALE;
#endif
#ifdef OFFSCREEN_GI_UPDATE
    const int maxRays = GI_OFFSCREEN_RAYS;
    int samples = max(GI_OFFSCREEN_RAYS / sampleDiv, 1);
#else
    const int maxRays = GI_SAMPLES * GI_EXTRA_RAYS;
    int samples = max(GI_SAMPLES * rayScale / sampleDiv, 1);
#endif
    for (int i = 0; i < maxRays; i++) {
        if (i >= samples) break;
        vec3 dir = basis * cosineHemisphere(fract(noise.xy + r2Sequence(i) + giExtraRayShift(i, GI_SAMPLES)));
        if (dot(dir, geoNormal) <= 0.0) continue;
        vec4 hit = traceVoxelRadiance(origin, dir, VOXEL_GI_DISTANCE, skyLm, false);
#ifdef GI_RAY_SKY
        // a = 2: 照り返しが届く距離の外の当たり。空は遮るが照り返しは返さない
        if (hit.a > 1.5) continue;
        if (hit.a > 0.5) {
            sum += giBounceGrade(hit.rgb * giRayTint);
        } else {
    #ifdef GI_SKY_HEIGHT
            // 空のレイの長さより先の遠い山・谷の壁は列の高さ場で受ける (遮っても照り返しは返さない、a = 2 と同じ)
            if (traceSkyHeight(playerToVoxel(origin), dir, float(GI_SKY_RAY_DISTANCE))) continue;
    #endif
            sum += giMissRadiance(dir, ground, gate) * giRayTint;
            skySum += giSkyMissRadiance(dir) * giRayTint;
        }
#else
        sum += hit.a > 0.5 ? giBounceGrade(hit.rgb * giRayTint) : giMissRadiance(dir, ground, gate) * giRayTint;
#endif
    }
#ifdef OFFSCREEN_GI_UPDATE
    // キャッシュのキーはワールド座標なので、カメラとボクセルの端の距離は読む時の重みに使う
    edge = 1.0;
#endif
    skyIrr = skySum * (PI * edge / float(samples));
    return sum * (PI * edge / float(samples));
}
#endif
#endif
