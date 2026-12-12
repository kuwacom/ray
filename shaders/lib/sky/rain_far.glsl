#ifndef SKY_RAIN_FAR_GLSL
#define SKY_RAIN_FAR_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/global_lights.glsl"
//@include "/lib/buffers/rain_far.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/sky/clouds.glsl"
//@include "/lib/sky/precipitation.glsl"
//@include "/lib/sky/precipitation_light.glsl"
//@include "/lib/sky/precipitation_roof.glsl"
//@include "/lib/sky/rain_far_range.glsl"

#if defined WORLD_OVERWORLD && RAIN_PARTICLES_MODE == 1 && defined RAIN_FAR_LAMPS
shared uint rainFarTileCount;
shared uint rainFarTileLights[RAIN_FAR_TILE_LIGHTS];
shared vec2 rainFarJitter;
shared vec3 rainFarTrail;

void prepareRainFarTile(uvec2 tileSize) {
    vec2 size = viewSize();
    rainFarJitter = removeTaaJitter(vec2(0.0));
    vec2 tileMin = vec2(gl_WorkGroupID.xy * tileSize) / size + rainFarJitter;
    vec2 tileMax = tileMin + vec2(tileSize) / size;
    uint written = 0u;
    for (uint i = 0u; i < rainFar.count && written < uint(RAIN_FAR_TILE_LIGHTS); i++) {
        vec4 bounds = rainFar.lights[i].bounds;
        if (any(greaterThan(tileMin, bounds.zw)) || any(lessThan(tileMax, bounds.xy))) continue;
        rainFarTileLights[written++] = i;
    }
    rainFarTileCount = written;
    vec2 wind = -precipitationWind() * (RAIN_STREAK_LENGTH / RAIN_FALL_SPEED);
    rainFarTrail = vec3(wind.x, RAIN_STREAK_LENGTH, wind.y);
}

vec3 rainFarLit(vec3 drop, vec3 dir, RainFarLight lamp, float distToLight) {
    vec3 voxel = playerToVoxel(drop);
    if (!isInVoxelVolume(voxel) || rainUnderRoof(drop)) return vec3(0.0);
    LightInstance light = globalLights.lights[lamp.lightIndex];
    if (rainLampBlocked(voxel, light.posRadius.xyz)) return vec3(0.0);
    vec3 direct = light.colorSize.rgb * lightFalloff(distToLight, light.posRadius.w);
    #ifdef FLOODFILL
    float requiredFlood = max(luminance(direct), 1e-8 * PHYSICAL_DARKEST) / RAIN_LAMP_FLOOD_GAIN;
    direct *= saturate(luminance(sampleFloodFiltered(voxel)) / requiredFlood);
    #endif
    float phase = rainDropPhase(dot(dir, lamp.sphere.xyz - drop) / max(distToLight, EPS));
    return direct * phase * rainParticleTransmission(drop, length(drop));
}

vec3 rainFarStreaks(vec3 origin, vec3 dir, float limit, RainFarLight lamp) {
    const int RAIN_FAR_PLANES = 3;
    const float RAIN_FAR_COLUMNS = 14.0;
    const float RAIN_FAR_CELL_HEIGHT = 0.68;
    const float RAIN_FAR_PRESENCE = 0.44;
    vec3 center = lamp.sphere.xyz - origin;
    float centerT = dot(center, dir);
    float radius = lamp.sphere.w;
    vec3 offRay = center - dir * centerT;
    if (dot(offRay, offRay) >= sqr(radius) || centerT <= 0.0 || centerT - radius >= limit) return vec3(0.0);

    // 視線の正面に近いワールド軸へ平面を固定し、深度が変わっても粒の位置を変えない
    bool normalX = abs(center.x) > abs(center.z);
    int n = normalX ? 0 : 2;
    int a = normalX ? 2 : 0;
    if (abs(dir[n]) < 0.3) return vec3(0.0);
    // 球の中心への視線で近似すると、球の縁で筋の頭と尾が別の列に入って途中で切れる
    vec3 planeTrail = rainFarTrail - dir * (rainFarTrail[n] / dir[n]);
    if (planeTrail.y <= 0.12) return vec3(0.0);
    float slope = planeTrail[a] / planeTrail.y;
    float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
    float columns = ceil(RAIN_FAR_COLUMNS * RAIN_STREAK_DENSITY);
    ivec3 lampCell = ivec3(floor(lamp.sphere.xyz + getCameraFract())) + getCameraBlock();
    uint lampSeed = uint(lampCell.y) * 1234567u;
    vec3 tail = rainFarTrail - dir * dot(rainFarTrail, dir);
    vec3 result = vec3(0.0);
    for (int layer = 0; layer < RAIN_FAR_PLANES; layer++) {
        float plane = float(layer - 1) * RAIN_FAR_PLANE_GAP;
        float dist = (center[n] + plane) / dir[n];
        if (dist <= RAIN_STREAK_RANGE.x || dist >= min(limit, RAIN_FAR_DISTANCE)) continue;
        vec3 point = dir * dist - center;
        float y = point.y + RAIN_FALL_SPEED * frameTimeCounter;
        float u = point[a] - slope * point.y;
        float column = u * columns;
        uint columnSeed = precipColumnSeed(ivec2(int(floor(column)), layer) + lampCell.xz) ^ lampSeed;
        // 同じ高さから筋が始まると、灯りのぼけで筋どうしがつながって水平な縞になる
        float phase = float(pcgHash(columnSeed) & 0xffffu) * (1.0 / 65536.0);
        float row = floor(y / RAIN_FAR_CELL_HEIGHT + phase);
        uint h = pcgHash(columnSeed ^ (uint(int(row)) * 2654435761u));
        vec3 noise = vec3(uvec3(h, h >> 8u, h >> 16u) & 0xffu) * (1.0 / 256.0);
        if (noise.x >= RAIN_FAR_PRESENCE * 2.0) continue;
        float dy = (row - phase + mix(0.15, 0.32, noise.y)) * RAIN_FAR_CELL_HEIGHT - y;
        float aa = max(RAIN_STREAK_WIDTH * 0.5, dist * pixelAngle * 0.58);
        if (dy > aa || dy < -planeTrail.y - aa) continue;

        vec3 head = point + lamp.sphere.xyz;
        head.y += dy;
        head[a] += slope * dy + (mix(0.15, 0.85, noise.z) - fract(column)) / columns;
        vec3 delta = head - origin - dir * dist;
        vec3 fromRay = delta - dir * dot(delta, dir);
        float s = saturate(-dot(fromRay, tail) / max(dot(tail, tail), EPS));
        vec3 miss = fromRay + tail * s;
        float coverage = 1.0 - smoothstep(0.0, sqr(aa), dot(miss, miss));
        if (coverage <= 0.0) continue;
        #ifdef RAIN_BANDS
        float density = max(RAIN_BAND_MIN_DENSITY, rainBandDensity(head + cameraPosition, 0.0));
        #else
        const float density = 1.0;
        #endif
        if (noise.x >= RAIN_FAR_PRESENCE * density) continue;
        vec3 drop = head + rainFarTrail * s;
        if (dot(drop - origin, dir) >= limit) continue;
        float lightDistance = length(drop - lamp.sphere.xyz);
        float falloff = 1.0 - smoothstep(radius * 0.5, radius, lightDistance);
        if (falloff <= 0.0) continue;
        #ifdef RAIN_WIND_OCCLUSION
        if (rainUpwindBlocked(head, rainFarTrail)) continue;
        #endif
        float rangeFade = smoothstep(RAIN_STREAK_RANGE.x, RAIN_STREAK_RANGE.y, dist)
                        * (1.0 - smoothstep(RAIN_FAR_DISTANCE - 5.0, RAIN_FAR_DISTANCE, dist));
        float width = min(1.0, RAIN_STREAK_WIDTH * 0.5 / aa);
        result += rainFarLit(drop, dir, lamp, lightDistance) * (coverage * width * falloff * rangeFade * (1.0 - 0.6 * s));
    }
    return result;
}

vec3 rainFarRadiance(ivec2 texel) {
    float depth = texelFetch(depthtex0, texel, 0).r;
    if (isHandDepth(depth)) return vec3(0.0);
    vec2 uv = (vec2(texel) + 0.5) / viewSize() + rainFarJitter;
    vec3 view = screenToView(vec3(uv, depth));
    float limit = length(view);
    if (limit <= RAIN_STREAK_RANGE.x) return vec3(0.0);
    vec3 origin = gbufferModelViewInverse[3].xyz;
    vec3 dir = viewToPlayerDir(view / limit);
    vec3 color = vec3(0.0);
    for (uint i = 0u; i < rainFarTileCount; i++) {
        color += rainFarStreaks(origin, dir, limit, rainFar.lights[rainFarTileLights[i]]);
    }
    return hdrToStore(color * (RAIN_LIGHT_STRENGTH * rainStrength * cloudRainBelowDeck()));
}
#endif

#endif
