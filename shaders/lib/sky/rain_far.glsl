#ifndef SKY_RAIN_FAR_GLSL
#define SKY_RAIN_FAR_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/buffers/rain_far.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/light/voxel_far.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/sky/precipitation_light.glsl"
//@include "/lib/sky/precipitation_roof.glsl"
//@include "/lib/sky/rain_far_range.glsl"
//@include "/lib/sky/rain_layer.glsl"
//@include "/lib/sky/rain_trail.glsl"

#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && (defined RAIN_FAR_LAMPS || defined RAIN_ZENITH_DROPS)
#ifdef DOF
bool rainDofForeground(float depth);
#endif
#ifdef DOF_TRACE_ACTIVE
float dofRainDepth(ivec2 texel, float depth);
bool dofIsHand(ivec2 p, float depth);
#endif
// 半透明合成がガラスだけに負の a を書く。鏡は透過率 0、手と水は手前の深度で止める
vec4 rainWindow(ivec2 texel, vec2 uv, inout float limit) {
    vec4 glass = texelFetch(TEX_TRANSLUCENT_TRANSMISSION, texel, 0);
    float front = limit;
    if (glass.a < 0.0 && maxOf(glass.rgb) > 0.0)
        limit = length(screenToView(vec3(uv, texelFetch(depthtex1, texel, 0).r)));
    return vec4(glass.rgb, front);
}
#endif

#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS
shared uint rainFarTileCount;
shared uint rainFarTileLights[RAIN_FAR_TILE_LIGHTS];
#ifdef DOF
float rainBlurRadius(float dist);
#endif
shared vec2 rainFarJitter;
shared vec3 rainFarTrail;

void prepareRainFarTile(uvec2 tileSize) {
    vec2 size = viewSize();
    rainFarJitter = removeTaaJitter(vec2(0.0));
    vec2 uv = (vec2(gl_WorkGroupID.xy) + 0.5) * vec2(tileSize) / size + rainFarJitter;
    vec3 dir = viewToPlayerDir(normalize(screenToView(vec3(uv, 0.5))));
    float reach = length(vec2(tileSize)) / (gbufferProjection[1][1] * viewHeight);
    vec2 best = vec2(0.0);
    uint written = 0u;
    float invHorizontal = 1.0 / max(dot(dir.xz, dir.xz), EPS);
    // 外接矩形に触れた順では、並んだ灯りの正面でも隣の二灯で埋まる
    for (uint i = 0u; i < rainFar.count; i++) {
        vec4 sphere = rainFar.lights[i].sphere;
        vec3 center = sphere.xyz - gbufferModelViewInverse[3].xyz;
        float along = dot(center, dir);
        vec3 delta = center - dir * along;
        float d2 = dot(delta, delta);
        // 光の届く下端まで縦に延ばした区間と視線の最近点。選ぶ順は光源自体との距離で保つ
        float extent = rainFar.lights[i].dropRange - sphere.w;
        float below = center.y - dir.y * dot(center.xz, dir.xz) * invHorizontal;
        vec3 closest = center - vec3(0.0, clamp(below, 0.0, extent), 0.0);
        vec3 gap = closest - dir * max(dot(closest, dir), 0.0);
        if (dot(gap, gap) > sqr(sphere.w + reach * (length(center) + extent))) continue;
        float score = rainFar.lights[i].power / (0.25 + d2);
        if (score <= best.y) continue;
        if (score > best.x) {
            if (written > 0u) rainFarTileLights[1] = rainFarTileLights[0];
            rainFarTileLights[0] = i;
            best = vec2(score, best.x);
        } else {
            rainFarTileLights[1] = i;
            best.y = score;
        }
        written = min(written + 1u, uint(RAIN_FAR_TILE_LIGHTS));
    }
    rainFarTileCount = written;
    float trailLength = rainTrailLength();
    vec2 wind = -precipitationWind() * (trailLength / RAIN_FALL_SPEED);
    rainFarTrail = vec3(wind.x, trailLength, wind.y);
}

vec3 rainFarLit(vec3 drop, vec3 dir, RainFarLight lamp, float distToLight) {
    vec3 voxel = playerToVoxel(drop);
    LightInstance light = globalLights.lights[lamp.lightIndex];
    bool nearDrop = isInVoxelVolume(voxel);
    #if VOXEL_FAR_RANGE > 0
    if (!nearDrop) {
        ivec3 cell = ivec3(floor(voxel));
        if (!isInVoxelFarGrid(voxelFarCell(cell)) || fetchVoxelFarOccluder(cell)) return vec3(0.0);
        if (traceVisibilityVoxelFar(voxel, light.posRadius.xyz) == 0.0) return vec3(0.0);
    } else
    #endif
    if (!nearDrop || rainLampBlocked(voxel, light.posRadius.xyz)) return vec3(0.0);
    vec3 direct = light.colorSize.rgb * lightFalloff(distToLight, light.posRadius.w);
    #ifdef FLOODFILL
    // 窓の外の光源は floodfill の種がない。縁では遮りを辿った結果だけに移る
    float floodWeight = min(floodCoverage(drop), floodCoverage(lamp.sphere.xyz));
    if (floodWeight > 0.0) {
        float requiredFlood = max(luminance(direct), 1e-8 * PHYSICAL_DARKEST) / RAIN_LAMP_FLOOD_GAIN;
        direct *= mix(1.0, saturate(luminance(sampleFloodFiltered(voxel)) / requiredFlood), floodWeight);
    }
    #endif
    float phase = rainDropPhase(dot(dir, lamp.sphere.xyz - drop) / max(distToLight, EPS));
    return direct * phase * rainParticleTransmission(drop, length(drop));
}

vec3 rainFarPlane(vec3 origin, vec3 dir, float limit, vec4 glass, RainFarLight lamp, int layer) {
    const float RAIN_FAR_COLUMNS = 14.0;
    const float RAIN_FAR_CELL_HEIGHT = 0.42;
    const float RAIN_FAR_PRESENCE = 0.44;
    vec3 center = lamp.sphere.xyz - origin;
    // 設定は光源までの距離。端の灯りも全層を残し、そこから光球の半径だけ先で消す
    float lampFade = 1.0 - smoothstep(RAIN_FAR_DISTANCE, RAIN_FAR_DISTANCE + lamp.sphere.w, length(center));
    float radius = lamp.sphere.w;

    // 視線の正面に近いワールド軸へ平面を固定し、深度が変わっても粒の位置を変えない
    bool normalX = abs(center.x) > abs(center.z);
    int n = normalX ? 0 : 2;
    int a = normalX ? 2 : 0;
    if (abs(dir[n]) < 0.3) return vec3(0.0);
    // 球の中心への視線で近似すると、球の縁で筋の頭と尾が別の列に入って途中で切れる
    vec3 planeTrail = rainFarTrail - dir * (rainFarTrail[n] / dir[n]);
    if (abs(planeTrail.y) < rainFarTrail.y * 0.08) return vec3(0.0);
    // 区画の上端までに尾が収まる高さを取り、長い設定でも列の途中で切らない
    // 視線ごとに高さを変えると経過時間に比例して隣の画素と行番号がずれる
    float cellHeight = max(RAIN_FAR_CELL_HEIGHT, 2.0 * RAIN_STREAK_LENGTH);
    float slope = planeTrail[a] / planeTrail.y;
    float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
    float columns = ceil(RAIN_FAR_COLUMNS * RAIN_STREAK_DENSITY);
    #ifdef DOF
    float lampDist = length(center);
    float spread = rainBlurRadius(lampDist) * (lampDist * pixelAngle);
    float lanes = min(columns, max(1.0, floor(1.0 / max(4.0 * spread, EPS))));
    float represented = columns / lanes;
    columns = lanes;
    #endif
    ivec3 lampCell = ivec3(floor(lamp.sphere.xyz + getCameraFract())) + getCameraBlock();
    uint lampSeed = uint(lampCell.y) * 1234567u;
    vec3 tail = rainFarTrail - dir * dot(rainFarTrail, dir);
    // 一層だけでも逆光の強い手前を残す
    float plane = float(layer - 1) * sign(center[n]) * RAIN_FAR_PLANE_GAP;
    float dist = (center[n] + plane) / dir[n];
    if (dist <= RAIN_STREAK_RANGE.x || dist >= limit) return vec3(0.0);
    vec3 point = dir * dist - center;
    if (abs(point[a]) >= radius || point.y > radius || point.y < -lamp.dropRange) return vec3(0.0);
    float y = point.y + RAIN_FALL_SPEED * frameTimeCounter;
    float u = point[a] - slope * point.y;
    float column = u * columns;
    uint columnSeed = precipColumnSeed(ivec2(int(floor(column)), layer) + lampCell.xz) ^ lampSeed;
    // 同じ高さから筋が始まると、灯りのぼけで筋どうしがつながって水平な縞になる
    float phase = float(pcgHash(columnSeed) & 0xffffu) * (1.0 / 65536.0);
    float row = floor(y / cellHeight + phase);
    uint h = pcgHash(columnSeed ^ (uint(int(row)) * 2654435761u));
    vec3 noise = vec3(uvec3(h, h >> 8u, h >> 16u) & 0xffu) * (1.0 / 256.0);
    if (noise.x >= RAIN_FAR_PRESENCE * 2.0) return vec3(0.0);
    float offset = mix(0.15, 0.32, noise.y);
    float dy = (row - phase + (planeTrail.y < 0.0 ? 1.0 - offset : offset)) * cellHeight - y;
    float aa = max(RAIN_STREAK_WIDTH * 0.5, dist * pixelAngle * 0.58);
    #ifndef DOF
    if (dy > max(-planeTrail.y, 0.0) + aa || dy < min(-planeTrail.y, 0.0) - aa) return vec3(0.0);
    #endif

    vec3 head = point + lamp.sphere.xyz;
    head.y += dy;
    head[a] += slope * dy + (mix(0.15, 0.85, noise.z) - fract(column)) / columns;
    vec3 delta = head - origin - dir * dist;
    vec3 fromRay = delta - dir * dot(delta, dir);
    vec2 shape = rainDropShape(float(h >> 24u) / 255.0);
    #ifdef DOF
    // 一つの面に並ぶ筋でも、頭から尾までの中点で奥行きを求める
    float depth = length(head + rainFarTrail * (0.5 * shape.y) - origin);
    float wide = aa + rainBlurRadius(depth) * (depth * pixelAngle);
    if (dy > max(-planeTrail.y, 0.0) + wide || dy < min(-planeTrail.y, 0.0) - wide) return vec3(0.0);
    #endif
    float s = clamp(-dot(fromRay, tail) / max(dot(tail, tail), EPS), 0.0, shape.y);
    vec3 miss = fromRay + tail * s;
    #ifdef DOF
    float coverage = 1.0 - smoothstep(0.0, sqr(wide), dot(miss, miss));
    coverage *= represented * rainAreaRatio(aa, wide, length(tail) * shape.y, RAIN_SMOOTH_CAP);
    #else
    float coverage = 1.0 - smoothstep(0.0, sqr(aa), dot(miss, miss));
    #endif
    if (coverage <= 0.0) return vec3(0.0);
    #ifdef RAIN_BANDS
    float density = clamp(rainBandDensity(head + cameraPosition, 0.0), RAIN_BAND_MIN_DENSITY, RAIN_BAND_MAX_DENSITY);
    #else
    const float density = 1.0;
    #endif
    if (noise.x >= RAIN_FAR_PRESENCE * density) return vec3(0.0);
    vec3 drop = head + rainFarTrail * s;
    if (dot(drop - origin, dir) >= limit) return vec3(0.0);
    float lightDistance = length(drop - lamp.sphere.xyz);
    // 横幅と上側の範囲はそのままに、下側だけ光源の到達距離まで延ばす。照度には実距離を使う
    vec3 offsetToLight = drop - lamp.sphere.xyz;
    offsetToLight.y *= offsetToLight.y < 0.0 ? radius / lamp.dropRange : 1.0;
    float falloff = (1.0 - smoothstep(radius * 0.5, radius, length(offsetToLight))) * rainAt(drop.y);
    if (falloff <= 0.0) return vec3(0.0);
    if (rainPathBlocked(head)) return vec3(0.0);
    float rangeFade = smoothstep(RAIN_STREAK_RANGE.x, RAIN_STREAK_RANGE.y, dist) * lampFade;
    // 画素が複数の列を覆っても一候補しか引かないので、画素内で重なる細粒の面積をまとめる
    float footprint = dist * pixelAngle;
    float drops = max(1.0, footprint * RAIN_FAR_COLUMNS) * max(1.0, footprint * RAIN_SLOTS_PER_METRE);
    float width = min(1.0, RAIN_STREAK_WIDTH * shape.x * 0.5 * drops / aa);
    vec3 transmission = dot(drop - origin, dir) > glass.a ? glass.rgb : vec3(1.0);
    return rainFarLit(drop, dir, lamp, lightDistance) * transmission * (coverage * width * falloff * rangeFade * (1.0 - 0.6 * s));
}

vec3 rainFarRadiance(ivec2 texel) {
    float depth = texelFetch(depthtex0, texel, 0).r;
    #ifdef DOF_TRACE_ACTIVE
    if (dofIsHand(texel, depth)) return vec3(0.0);
    depth = dofRainDepth(texel, depth);
    #else
    if (isHandDepth(depth)) return vec3(0.0);
    #ifdef DOF
    if (rainDofForeground(depth) && depth >= texelFetch(depthtex1, texel, 0).r) depth = 1.0;
    #endif
    #endif
    vec2 uv = (vec2(texel) + 0.5) / viewSize() + rainFarJitter;
    vec3 view = screenToView(vec3(uv, depth));
    float limit = length(view);
    vec3 origin = gbufferModelViewInverse[3].xyz;
    vec3 dir = viewToPlayerDir(view / limit);
    vec4 glass = rainWindow(texel, uv, limit);
    if (limit <= RAIN_STREAK_RANGE.x) return vec3(0.0);
    vec3 color = vec3(0.0);
    // 遮蔽を辿る本体を二重ループに入れるとリンクが重い。灯りごとに手前から加算する順は保つ
    vec3 light = vec3(0.0);
    for (uint k = 0u; k < rainFarTileCount * uint(RAIN_FAR_PLANES); k++) {
        uint i = k / uint(RAIN_FAR_PLANES);
        int layer = int(k % uint(RAIN_FAR_PLANES));
        light += rainFarPlane(origin, dir, limit, glass, rainFar.lights[rainFarTileLights[i]], layer);
        if (layer + 1 < RAIN_FAR_PLANES) continue;
        color += light;
        light = vec3(0.0);
    }
    float strength = RAIN_LIGHT_STRENGTH * rainStrength * cloudRainBelowDeck();
    return hdrToStore(color * strength);
}
#endif

#endif
