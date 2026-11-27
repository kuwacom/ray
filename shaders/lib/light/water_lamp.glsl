#ifndef LIGHT_WATER_LAMP_GLSL
#define LIGHT_WATER_LAMP_GLSL

//@include "/lib/common/dimension.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water_columns.glsl"
//@include "/lib/common/water_waves.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/light/block_data.glsl"
//@include "/lib/light/voxel_read.glsl"

#if defined WATER_LAMP_FOCUS_FIRST_LAYER && defined WATER_RECEIVE_LAMPS
    #define WATER_LAMP_IN_FOCUS
#endif
#ifdef WATER_RECEIVE_LAMPS
const float WATER_LAMP_FOCUS_STRENGTH = 0.8;
#endif

#if defined WATER_LAMP_REFRACTION || defined WATER_LAMP_IN_FOCUS || defined WATER_TRANSMIT_LAMPS
const float WATER_LAMP_PUSH = 0.05;
const float WATER_LAMP_SURFACE_EPS = 1.0 / 64.0;
const float WATER_LAMP_SURFACE_MATCH = 0.25;
const float WATER_LAMP_MAX_GAIN = 4.0;

#ifdef WATER_LAMP_IN_FOCUS
const float WATER_LAMP_FOCUS_TAP = 0.06;
const float WATER_LAMP_FOCUS_DEPTH_FADE = 0.08;

float waterLampFocus(vec2 entry, vec2 radial, float depth, float airShare, float radialScale, float cosA, float cosW, float radius) {
    WaterSea sea = waterSeaState(1.0);
    float bend = 1.0 - cosA / (WATER_IOR * cosW);
    // 波が強いほど着地点の幅が広がる。光源の大きさも水面側の幅に換算する
    float width = max(WATER_LAMP_FOCUS_TAP, (1.0 - airShare) * radius + depth * bend * airShare * sea.amp[WATER_LAYERS - 2]);
    vec2 worldEntry = entry + cameraPosition.xz - width / 3.0;
    vec2 slope[3];
    for (int i = 0; i < 3; i++) {
        vec2 p = worldEntry + vec2(i == 1 ? width : 0.0, i == 2 ? width : 0.0);
        slope[i] = waterChoppy(waterWaveSum(sea, p, WATER_LAMP_FOCUS_FIRST_LAYER, WATER_LAYERS - 1, width)).yz;
    }
    mat2 grad = mat2(slope[1] - slope[0], slope[2] - slope[0]);
    // 平面の光束の広がりは既存の屈折に含まれる。波による面積の一次変化だけを足し、折り返し付近は正負対称に抑える
    float stretch = radialScale / (cosW * cosW) - 1.0;
    float convergence = -(grad[0].x + grad[1].y + stretch * dot(radial, grad * radial) / max(dot(radial, radial), EPS))
                        * (depth * bend * airShare / width);
#if WATER_CAUSTICS_STRENGTH != 100
    convergence *= WATER_CAUSTICS_STRENGTH / 100.0;
#endif
    return WATER_LAMP_FOCUS_STRENGTH * exp(-WATER_LAMP_FOCUS_DEPTH_FADE * depth / cosW)
         * convergence * inversesqrt(1.0 + convergence * convergence);
}
#endif

struct WaterLampPath {
    vec3 direction;
    vec3 transport;
    bool absorbed;
};

// 同じ着色点から複数の光源を見るとき、受け手の列は一度だけ読む
WaterColumn waterLampReceiverColumn(vec3 receiver, vec3 normal) {
    vec3 test = receiver + normal * WATER_LAMP_PUSH;
    WaterColumn column = readWaterColumn(test, test.xz, true);
    if (waterColumnDepth(column, test.y) <= 0.0) column.weight = 0.0;
    return column;
}

#if defined WATER_TRANSMIT_LAMPS || (defined WATER_LAMP_REFRACTION && !defined WATER_LAMP_REFLECTION_HIT_LITE)
WaterColumn waterLampSourceColumn(vec3 source, out float airHeight) {
    WaterColumn column = readWaterColumn(source, source.xz, true);
    float gap = column.bottom - source.y;
    airHeight = 0.0;
    if (column.weight <= 0.0 || gap <= WATER_COLUMN_FLOOR_EPS || gap > 1.0) return column;
    ivec3 cell = playerToVoxelCell(source);
    if (!isInVoxelVolume(cell - ivec3(1, 0, 1)) || !isInVoxelVolume(cell + 1)) return column;
    if (fetchVoxelBlockId(cell + ivec3(0, 1, 0)) != BLOCK_WATER) return column;
    // 棒などの部分形状では上の水が底面を描くが、両側が水のセルを乾いた床下としては扱わない
    for (int axis = 0; axis < 2; axis++) {
        ivec3 side = axis == 0 ? ivec3(1, 0, 0) : ivec3(0, 0, 1);
        if (fetchVoxelBlockId(cell - side) == BLOCK_WATER && fetchVoxelBlockId(cell + side) == BLOCK_WATER) {
            airHeight = gap;
            column.bottom = source.y;
            break;
        }
    }
    return column;
}

WaterColumn waterLampSourceColumn(vec3 source) {
    float airHeight;
    return waterLampSourceColumn(source, airHeight);
}

float waterLampAbsorptionLength(float path, float airHeight, vec2 sourceLocal, vec3 direction) {
    if (airHeight <= 0.0) return path;
    // 形状のセルに開いた空気は、水に出る上面または側面のうち早い方までしか通らない
    vec2 edge = mix(sourceLocal, 1.0 - sourceLocal, greaterThanEqual(direction.xz, vec2(0.0)));
    vec2 sides = edge / max(abs(direction.xz), vec2(EPS));
    float top = airHeight / max(direction.y, EPS);
    return max(path - min(top, minOf(sides)), 0.0);
}
#endif

#if defined WATER_LAMP_REFRACTION || defined WATER_LAMP_IN_FOCUS
// 空気側の tan θ を解くと、横距離は a t + b t / sqrt(n² + (n² - 1)t²)。臨界角をまたがず両向きで同じ解になる
#ifdef WATER_LAMP_IN_FOCUS
WaterLampPath waterLampPath(vec3 receiver, vec3 source, WaterColumn receiverColumn, float range, float focusRadius) {
#else
WaterLampPath waterLampPath(vec3 receiver, vec3 source, WaterColumn receiverColumn, float range) {
#endif
    vec3 delta = source - receiver;
    float dist = length(delta);
    WaterLampPath p = WaterLampPath(delta / max(dist, 1e-4), vec3(1.0), false);
#ifdef WATER_LAMP_REFRACTION
#ifdef WATER_LAMP_REFLECTION_HIT_LITE
    WaterColumn sourceColumn = readWaterColumn(source, source.xz, true);
#else
    float airGap;
    WaterColumn sourceColumn = waterLampSourceColumn(source, airGap);
#endif
    bool receiverWet = receiverColumn.weight > 0.0;
    bool sourceWet = waterColumnDepth(sourceColumn, source.y) > 0.0;
    if (!receiverWet && !sourceWet) return p;
    if (receiverWet && sourceWet) {
        float wetLength = dist;
#ifndef WATER_LAMP_REFLECTION_HIT_LITE
        wetLength = waterLampAbsorptionLength(wetLength, airGap, fract(playerToVoxel(source).xz), -p.direction);
#endif
        p.transport = mix(vec3(1.0), exp(-waterExtinction() * wetLength), min(receiverColumn.weight, sourceColumn.weight));
        p.absorbed = true;
        return p;
    }

    WaterColumn wetColumn = receiverWet ? receiverColumn : sourceColumn;
    float airHeight = (receiverWet ? source.y : receiver.y) - wetColumn.surface;
    // 岸の同じ高さの空気へ出る光は水平な界面を通らない
    if (airHeight <= 0.0 || dist >= range) return p;
#else
    WaterColumn wetColumn = receiverColumn;
    float airHeight = source.y - wetColumn.surface;
    if (wetColumn.weight <= 0.0 || airHeight <= 0.0 || dist >= range || focusRadius < 0.0) return p;
    if (waterColumnDepth(readWaterColumn(source, source.xz, true), source.y) > 0.0) return p;
    const bool receiverWet = true;
#endif
    float a = max(airHeight, WATER_LAMP_SURFACE_EPS);
    float b = max(wetColumn.surface - (receiverWet ? receiver.y : source.y), WATER_LAMP_SURFACE_EPS);
    float radial = length(delta.xz);
    const float n2 = WATER_IOR * WATER_IOR;
    const float k = n2 - 1.0;
    // どちらも解以下の初期値。臨界角に近い時は水中での最大の横距離から上側の残りを見積もる
    float t = max(radial / (a + b / WATER_IOR), (radial - b * inversesqrt(k)) / a);
    for (int i = 0; i < 3; i++) {
        float invQ = inversesqrt(n2 + k * t * t);
        t -= (t * (a + b * invQ) - radial) / (a + b * n2 * invQ * invQ * invQ);
    }
    float invQ = inversesqrt(n2 + k * t * t);
    float span = a + b * invQ;
    float airShare = a / span;
    vec2 entry = mix((receiverWet ? source : receiver).xz, (receiverWet ? receiver : source).xz, airShare);
    float exitWeight = waterColumnExitWeight(entry, wetColumn.surface, WATER_LAMP_SURFACE_MATCH);
    if (exitWeight <= 0.0) return p;

    float cosA = inversesqrt(1.0 + t * t);
    float sinA = t * cosA;
    float sinW = sinA / WATER_IOR;
    float cosW = sqrt(1.0 - sinW * sinW);
    float deriv = a + b * n2 * invQ * invQ * invQ;
    float weight = min(wetColumn.weight, exitWeight);
#ifdef WATER_LAMP_REFRACTION
    float cosR = receiverWet ? cosW : cosA;
    float rs = (cosA - WATER_IOR * cosW) / (cosA + WATER_IOR * cosW);
    float rp = (WATER_IOR * cosA - cosW) / (WATER_IOR * cosA + cosW);
    float transmission = 1.0 - 0.5 * (rs * rs + rp * rp);

    // 光源の立体角を受け面での光束の面積へ換算し、Ray の距離減衰に見かけの距離として渡す
    float sourceFactor = sourceWet ? invQ / WATER_IOR : 1.0;
    float ratio = dist * dist * (cosA * cosA * cosA * sourceFactor) / (span * deriv * cosR);
    float apparentDistance = dist * inversesqrt(max(ratio, 1e-4));
    float falloff = lightFalloff(apparentDistance, range) / max(lightFalloff(dist, range), 1e-5);
    vec2 xz = delta.xz / (span * (receiverWet ? WATER_IOR : 1.0)) * cosA;
    vec3 bent = vec3(xz.x, receiverWet ? cosR : -cosR, xz.y);
    p.direction = normalize(mix(p.direction, bent, weight));
    float wetLength = b / cosW;
#ifndef WATER_LAMP_REFLECTION_HIT_LITE
    vec2 wetDirection = (entry - source.xz) * (cosW / b);
    wetLength = waterLampAbsorptionLength(wetLength, airGap, fract(playerToVoxel(source).xz), vec3(wetDirection.x, cosW, wetDirection.y));
#endif
    p.transport = mix(vec3(1.0), exp(-waterExtinction() * wetLength) * (transmission * min(falloff, WATER_LAMP_MAX_GAIN)), weight);
    p.absorbed = true;
#endif
#ifdef WATER_LAMP_IN_FOCUS
    // 屈折 OFF でも波の強弱だけは直進光に掛け、方向・距離減衰・吸収は変えない
    if (focusRadius >= 0.0 && receiverWet) {
        p.transport *= 1.0 + weight * waterLampFocus(entry, delta.xz, b, airShare, span / deriv, cosA, cosW, focusRadius);
    }
#endif
    return p;
}
#endif

#ifdef WATER_LAMP_REFRACTION
WaterLampPath waterLampPath(vec3 receiver, vec3 source, vec3 normal, float range) {
#ifdef WATER_LAMP_IN_FOCUS
    return waterLampPath(receiver, source, waterLampReceiverColumn(receiver, normal), range, -1.0);
#else
    return waterLampPath(receiver, source, waterLampReceiverColumn(receiver, normal), range);
#endif
}

float waterLampDiffuseRatio(vec3 n, vec3 oldDirection, vec3 direction) {
    return clamp(1.0 + dot(n, direction - oldDirection) / max(dot(n, oldDirection), 1e-3), 0.0, WATER_LAMP_MAX_GAIN);
}
#endif
#endif

#endif
