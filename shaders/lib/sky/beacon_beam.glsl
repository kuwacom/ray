/*
 * ビーコンの光線 (EMISSION_BEACON_*)。光線は細い円柱の中を上へ進む光が大気に散乱して見えるものとして、視線ごとに解析的に積分する
 * 光線の柱・高さ・色は gbuffers_beaconbeam の頂点が FrameData に登録する (program/surface/beacon_beam.vsh)。ジオメトリは描かない
 * 深度を書かないので、光線までの距離は視線が光線の軸に最も近づく点で決め、そこまでの雲・フォグ・空中遠近・半透明で弱めて足す
 * 明るさ: 芯は (空気の散乱 + もや・霧・雨の散乱) x 位相関数。光線の向き (上) に沿って目へ来る前方散乱ほど明るく、
 * 視線が軸に沿うほど光線の中を通る長さが延びて明るい。もや・霧・雨の分は周りに広いにじみも作る
 */
#ifndef SKY_BEACON_BEAM_GLSL
#define SKY_BEACON_BEAM_GLSL

//@include "/lib/common/common.glsl"
//@include "/lib/common/exposure.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/common/water.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/sky/celestial.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/fog.glsl"
//@include "/lib/sky/beacon_beam_shape.glsl"

const float BEACON_BEAM_HALO_RADIUS = 1.5;      // にじみのガウスの半径 (ブロック)
const float BEACON_BEAM_REACH = 3.5;            // 半径のこの倍より軸から離れた視線は寄与なしとして飛ばす (exp(-12))
/*
 * 視線が軸に沿うほど通る長さ (1 / sin) と前方散乱の位相で明るくなるが、見下ろした光線の根元が白い大きな塊になったので、
 * 通る長さ (横から見た値に対する倍率 1 / sin) と位相の比 (横から見た値に対する) に上限を置く
 * sin そのものに下限を置くと、軸に最も近づく点と距離の計算まで変わり、真上から見下ろした時に真下の周り
 * (視線の水平成分が MIN_SIN 未満の円) で光線が消えていた。下限は通る長さだけに掛ける
 * 確かめ方: 軸から数ブロック横の高い所 (高さ 80 など) から真下を見て、光線が根元のビーコンまで途切れずに届くこと
 */
const float BEACON_BEAM_MIN_SIN = 0.1;
const float BEACON_BEAM_ERF_SMALL = 1e-3;       // erf の近似で 1 - exp(-y) が float で桁落ちする y の境 (これ未満は y で近似)
/*
 * カメラが芯の中 (軸の真上など) にいると、どの向きの視線も芯の中を通り、細い線の明るさが画面全体に広がって白くかすむ
 * 軸までの水平の距離が INSIDE_RADIUS より近いほど芯を INSIDE_GAIN へ弱め、周りの薄い光にとどめる
 * (光線の高さの区間の中にいる時だけ。光線は空の上まで伸びるので、ビーコンより上で軸の上にいればいつも中)
 */
const float BEACON_BEAM_INSIDE_RADIUS = 0.4;
const float BEACON_BEAM_INSIDE_GAIN = 0.05;
const float BEACON_BEAM_PHASE_MAX = 4.0;
const float BEACON_BEAM_SQRT_PI = 1.7724539;
/*
 * 晴れた昼の地表のもやを 1 とした散乱の大きさ。空気そのもの (分子) の分は、もやの上端より上でも光線が消えないよう現実より多めに置く
 * 雨粒の消散係数 (1/ブロック) は雨の強さ 1 での値
 */
const float BEACON_BEAM_AIR_SCATTER = 0.3;
const float BEACON_BEAM_RAIN_SIGMA = 1.0e-3;
const float BEACON_BEAM_SCATTER_MAX = 4.0;      // 濃い霧の中で芯が白く飛び切らない上限
const float BEACON_BEAM_HALO_SHARE = 0.4;       // にじみの光の量 (芯に対する、もや 1 あたりの割合)
/*
 * 晴れた昼 (露出 1) に横から見た芯の放射輝度 = EMISSION_BEACON_BRIGHTNESS x GAIN。露出の -ADAPT 乗で暗い時ほど下げる
 * 光線の放射輝度は現実には昼夜で同じで、昼の明るい空に対しては淡く、夜は露出が上がってはっきり見える
 * そのままでは夜に白く飛ぶので、自動露出の分を一部だけ打ち消す (発光ブロックの getVisibleEmissionLuminance より強い)
 */
const float BEACON_BEAM_GAIN = 10.0;
const float BEACON_BEAM_EXPOSURE_ADAPT = 0.85;

// erf の近似 (Winitzki 2008。誤差 1e-3 程度)
float beaconBeamErf(float x) {
    const float A = 0.147;
    float x2 = x * x;
    float y = x2 * (4.0 / PI + A * x2) / (1.0 + A * x2);
    // 視線が軸に沿うと k が小さく x も小さい。1 - exp(-y) が 0 に潰れると光線が消える
    float e = sqrt(y < BEACON_BEAM_ERF_SMALL ? y : 1.0 - exp(-y));
    return x < 0.0 ? -e : e;
}

/*
 * 半径 r のガウスの円柱 (縦の軸) を、視線の区間 [s1, s2] で積分した値
 * h2: 視線と軸の水平の最短距離の 2 乗, s0: 最も近づく点までの距離, sinA: 視線と軸の角の sin
 * 横から見た中心で 1。画素に合わせて r を radius より広げても、断面で積分した光の量は radius のときと同じ
 * 通る長さは横から見た値の 1 / BEACON_BEAM_MIN_SIN 倍まで
 */
float beaconBeamProfile(float h2, float s0, float s1, float s2, float sinA, float radius, float r) {
    float k = sinA / r;
    float len = min(0.5 * BEACON_BEAM_SQRT_PI * (beaconBeamErf(k * (s2 - s0)) - beaconBeamErf(k * (s1 - s0))) / k,
                    min(s2 - s1, BEACON_BEAM_SQRT_PI * r / BEACON_BEAM_MIN_SIN));
    return exp(-h2 / (r * r)) * len * radius / (BEACON_BEAM_SQRT_PI * r * r);
}

/*
 * 視線 dir (player 空間の単位ベクトル) に見えるビーコンの光線の放射輝度
 * opaqueDist: 奥の不透明面までの距離 (空は BEACON_BEAM_FAR), frontDist: 手前の半透明までの距離 (無ければ opaqueDist), frontTransmission: 半透明の透過率
 * fogTransmittance: fogDist までの高さフォグ (VL) の透過率。光線の点までの分は距離の比の冪で近似する
 * waterDist: 水中から見た水面までの距離 (水面が無いなら opaqueDist)
 * texel: 雲 (getCloudLayer) を読む画素。雲は奥の不透明面 (空) まで積分してあるので、光線の点までの分に割り引く
 */
vec3 evalBeaconBeams(vec3 dir, float opaqueDist, float frontDist, vec3 frontTransmission, float fogTransmittance, float fogDist, float waterDist, ivec2 texel) {
    vec3 sum = vec3(0.0);
    float sinA = sqrt(max(dot(dir.xz, dir.xz), BEACON_BEAM_MIN_SIN2));
    float pixel = skyPixelAngle() * BEACON_BEAM_MIN_PIXELS;
    float fogT = max(fogTransmittance, 1e-4);
#if defined HAS_SKY && defined EMISSION_BEACON_SCATTER
    // 光線は上へ進むので、目へ向かう散乱の角の cos は -dir.y (上から光線を見下ろすほど前方散乱で明るい)
    float cosTheta = -dir.y;
    FogMedium m = fogMedium();
    float phaseAir = phaseRayleigh(cosTheta) / phaseRayleigh(0.0);
    float phaseHaze = min(fogPhaseHaze(cosTheta) / fogPhaseHaze(0.0), BEACON_BEAM_PHASE_MAX) / FOG_HAZE_DENSITY;
    float phaseDroplet = min(fogPhaseDroplet(cosTheta) / fogPhaseDroplet(0.0), BEACON_BEAM_PHASE_MAX) / FOG_HAZE_DENSITY;
    float rainSigma = fogRainFactor() * BEACON_BEAM_RAIN_SIGMA;
    float invD = fogScenicInvD();
    float outdoor = mix(AERIAL_OUTDOOR_MIN, 1.0, 1.0 - getCaveFactor());
    #if CLOUDS >= 2
        vec4 clouds = isEyeInWater == 0 ? getCloudLayer(texel) : vec4(0.0, 0.0, 0.0, 1.0);
        float cloudBack = opaqueDist >= BEACON_BEAM_FAR ? CLOUD_RAY_FAR : opaqueDist;
    #endif
#endif
    for (int i = 0; i < BEACON_BEAM_MAX; i++) {
        if (frameData.beaconBeamKey[i] == 0u) break;
        BeaconBeamSpan b;
        if (!beaconBeamSpan(i, vec3(0.0), dir, opaqueDist, b)) continue;
        float rCore = beaconBeamCoreRadius(b, pixel);
#if defined HAS_SKY && defined EMISSION_BEACON_SCATTER
        float rHalo = max(BEACON_BEAM_HALO_RADIUS, rCore);
#else
        float rHalo = rCore;
#endif
        if (b.h2 > sqr(BEACON_BEAM_REACH * rHalo)) continue;

        // 見える点までの媒質で弱める
        float sp = b.sp;
        vec3 T = isEyeInWater == 1 ? exp(-waterExtinction() * min(sp, waterDist)) : vec3(pow(fogT, sp / max(fogDist, 1.0)));
        if (sp > frontDist) T *= frontTransmission;
        float core = beaconBeamProfile(b.h2, b.s0, b.s1, b.s2, sinA, BEACON_BEAM_CORE_RADIUS, rCore);
        if (b.yMin < 0.0 && b.yMax > 0.0) core *= mix(1.0, BEACON_BEAM_INSIDE_GAIN, exp(-dot(b.c, b.c) / sqr(BEACON_BEAM_INSIDE_RADIUS)));
#if defined HAS_SKY && defined EMISSION_BEACON_SCATTER
        vec3 p = dir * sp;
        vec2 dens = fogDensityAt(p, m);
        float medium = min((dens.x * phaseHaze + (dens.y + rainSigma) * phaseDroplet), BEACON_BEAM_SCATTER_MAX);
        // 光の量を芯と同じにそろえ、割合は HALO_SHARE で決める
        float halo = beaconBeamProfile(b.h2, b.s0, b.s1, b.s2, sinA, BEACON_BEAM_CORE_RADIUS, rHalo);
        float amount = core * (BEACON_BEAM_AIR_SCATTER * phaseAir + medium) + halo * medium * (BEACON_BEAM_HALO_SHARE * EMISSION_BEACON_SCATTER_STRENGTH);
        if (isEyeInWater == 0) {
            T *= exp(-fogAerialExtinction(cameraPosition.y, cameraPosition.y + p.y) * fogScenicDistance(sp, invD) * outdoor);
    #if CLOUDS >= 2
            T *= cloudFrontPart(clouds, dir, sp, cloudBack).a;
    #endif
        }
#else
        float amount = core;
#endif
        sum += unpackUnorm4x8(frameData.beaconBeamColor[i]).rgb * T * amount;
    }
    return sum * (EMISSION_BEACON_BRIGHTNESS * BEACON_BEAM_GAIN * pow(getExposure(), -BEACON_BEAM_EXPOSURE_ADAPT));
}

float reflectedBeamRadius(BeaconBeamSpan b, float pixel, float surfaceDist) {
    // 画面での太さは、カメラから鏡を経由した全距離で決まる
    return max(BEACON_BEAM_CORE_RADIUS, pixel * (surfaceDist + b.sp));
}

bool reflectedBeamInRange(BeaconBeamSpan b, float radius, float sinA2) {
    return b.h2 + sinA2 * sqr(b.sp - b.s0) <= sqr(BEACON_BEAM_REACH * radius);
}

// SSR を省いている粗い水でも、芯が届きそうな反射方向だけは手前の地形を調べる
bool beaconMayReflect(vec3 origin, vec3 dir, float len, float surfaceDist) {
    float pixel = skyPixelAngle() * BEACON_BEAM_MIN_PIXELS;
    float sinA2 = dot(dir.xz, dir.xz);
    for (int i = 0; i < BEACON_BEAM_MAX; i++) {
        if (frameData.beaconBeamKey[i] == 0u) break;
        BeaconBeamSpan b;
        if (beaconBeamSpan(i, origin, dir, len, b) && reflectedBeamInRange(b, reflectedBeamRadius(b, pixel, surfaceDist), sinA2)) return true;
    }
    return false;
}

// composite19 は反射を合成した後なので、colortex0 の SSR ではなく反射方向に芯を積分する
vec3 evalBeaconReflection(vec3 origin, vec3 dir, float len, float surfaceDist) {
    vec3 sum = vec3(0.0);
    float sinA2 = dot(dir.xz, dir.xz);
    float sinA = sqrt(max(sinA2, BEACON_BEAM_MIN_SIN2));
    float pixel = skyPixelAngle() * BEACON_BEAM_MIN_PIXELS;
    for (int i = 0; i < BEACON_BEAM_MAX; i++) {
        if (frameData.beaconBeamKey[i] == 0u) break;
        BeaconBeamSpan b;
        if (!beaconBeamSpan(i, origin, dir, len, b)) continue;
        float r = reflectedBeamRadius(b, pixel, surfaceDist);
        if (!reflectedBeamInRange(b, r, sinA2)) continue;
        float amount = beaconBeamProfile(b.h2, b.s0, b.s1, b.s2, sinA, BEACON_BEAM_CORE_RADIUS, r);
        if (b.yMin < 0.0 && b.yMax > 0.0) amount *= mix(1.0, BEACON_BEAM_INSIDE_GAIN, exp(-dot(b.c, b.c) / sqr(BEACON_BEAM_INSIDE_RADIUS)));
        vec3 T = isEyeInWater == 1 ? exp(-waterExtinction() * b.sp) : vec3(1.0);
#if defined HAS_SKY && defined EMISSION_BEACON_SCATTER
        float cosTheta = -dir.y;
        float phaseAir = BEACON_BEAM_AIR_SCATTER * phaseRayleigh(cosTheta) / phaseRayleigh(0.0);
        float phaseHaze = min(fogPhaseHaze(cosTheta) / fogPhaseHaze(0.0), BEACON_BEAM_PHASE_MAX) / FOG_HAZE_DENSITY;
        float phaseDroplet = min(fogPhaseDroplet(cosTheta) / fogPhaseDroplet(0.0), BEACON_BEAM_PHASE_MAX) / FOG_HAZE_DENSITY;
        float rainSigma = fogRainFactor() * BEACON_BEAM_RAIN_SIGMA;
        vec3 p = origin + dir * b.sp;
        vec2 dens = fogDensityAt(p, fogMedium());
        amount *= phaseAir + min(dens.x * phaseHaze + (dens.y + rainSigma) * phaseDroplet, BEACON_BEAM_SCATTER_MAX);
        if (isEyeInWater == 0) T *= exp(-fogAerialExtinction(cameraPosition.y + origin.y, cameraPosition.y + p.y) * fogScenicDistance(b.sp, fogScenicInvD()));
#endif
        sum += unpackUnorm4x8(frameData.beaconBeamColor[i]).rgb * T * amount;
    }
    return sum * (EMISSION_BEACON_BRIGHTNESS * BEACON_BEAM_GAIN * pow(getExposure(), -BEACON_BEAM_EXPOSURE_ADAPT));
}

#endif
