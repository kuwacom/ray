#ifndef SURFACE_GLASS_TRACE_GLSL
#define SURFACE_GLASS_TRACE_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/glass_depth.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/water.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/surface/glass_refraction.glsl"
//@include "/lib/surface/lighting.glsl"
//@include "/lib/surface/screen_trace.glsl"
//@include "/lib/surface/water_voxel_face.glsl"
//@include "/lib/light/glass_pane.glsl"
//@include "/lib/light/glass_coat.glsl"
//@include "/lib/light/trace.glsl"

#if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE || defined GLASS_FRAME_RESOLVE
const float GLASS_REFLECT_MATCH = 0.08;
const float GLASS_REFLECT_MATCH_REL = 0.02;
const int GLASS_TRACE_NONE = 0;
const int GLASS_TRACE_SCREEN = 1;
const int GLASS_TRACE_FAR = 2;
const int GLASS_TRACE_UNSHADED = 3;
const int GLASS_TRACE_BLEND_UNSHADED = 4;
const int GLASS_TRACE_WORLD = 5;
const int GLASS_TRACE_BLEND = 6;
const int GLASS_TRACE_SKY = 7;
const int GLASS_TRACE_UNSHARED = -1;
const int GLASS_TRACE_DEPTH_MISS = -2;
const int GLASS_TRACE_INTERNAL = 8;
const int GLASS_TRACE_SKY_SAMPLE = 16;
const int GLASS_TRACE_HIT_IN_WATER = 32;
// 画面だけを使う当たりでは、ボクセル面用の水中フラグをエンティティの印に使う
const int GLASS_TRACE_SCREEN_ENTITY = 32;
const int GLASS_TRACE_NEEDS_SHADE = 64;
const int GLASS_TRACE_SHADE_LANE_SHIFT = 7;
const int GLASS_TRACE_LIGHT_PART_SHIFT = 9;
// 光源の部品番号は世界着色専用なので、画面の遠い水の印と重ねられる
const int GLASS_TRACE_FAR_WATER = 512;
const int GLASS_TRACE_OCEAN = 1024;
const int GLASS_TRACE_WATER_EXIT = 8;
const int GLASS_TRACE_AVERAGE_FACE = 1024;
#if defined RAY_GLASS_FRAME_SHARED && (defined GLASS_FRAME_CLASSIFY || defined GLASS_FRAME_RESOLVE)
// DEBUG_VIEW=16 以外では同じビットが空いている。他の欄を変えず枠がないタイルだけを知らせる
const int GLASS_TRACE_NO_FRAME = 1024;
#endif

struct GlassTraceSample {
    vec3 transmission;
    vec3 color;
    float reflection;
    float waterLength;
    float waterMu;
    float waterFresnel;
    vec3 waterReflection;
    vec2 uv;
    ivec2 texel;
    float depth;
    float screenWeight;
    bool internal;
#if DEBUG_VIEW == 16
    bool averageFace;
    bool farWater;
    bool lightModel;
#endif
};

bool glassTraceWaterSurface(ivec2 texel, float depth, float terrainDepth) {
    return depth < terrainDepth && !isHandDepth(depth)
        && decodeId8(unpack2x8(texelFetch(colortex5, texel, 0).a).x) == MAT_WATER;
}

float glassTraceWaterCos(float incidentCos) {
    // 空気から水へ入るので全反射はなく、スネルの法則から透過側の余弦だけを求められる
    return sqrt(1.0 - (1.0 - sqr(incidentCos)) / sqr(WATER_IOR));
}

// 奇数サイズでは、最後の行・列に 3 区画すべての枠を持てないタイルがある
bool glassTraceTile(ivec2 tile, ivec2 screen, out ivec2 atlas) {
    atlas = (screen + 1) / 2;
    return all(lessThan(tile + atlas, screen));
}

#if defined GLASS_TRACE_SHADE
// 代表画素のスレッドだけが色を読む。タイル左上が水でも水の解決を取りこぼさず、同時に書き換える区画は他の画素から読まない
bool glassTraceShadeInput(ivec2 texel, out ivec2 tag, out vec4 seed, out int hitFlags) {
    ivec2 tile = texel / 2;
    ivec2 atlas;
    if (!glassTraceTile(tile, ivec2(viewSize()), atlas)) return false;
    hitFlags = int(texelFetch(TEX_GLASS_TRACE, tile + atlas, 0).a);
    int lane = (texel.x & 1) + 2 * (texel.y & 1);
    if ((hitFlags & GLASS_TRACE_NEEDS_SHADE) == 0 || ((hitFlags >> GLASS_TRACE_SHADE_LANE_SHIFT) & 3) != lane) return false;
    tag = tile + ivec2(atlas.x, 0);
    seed = imageLoad(STORE_GLASS_TRACE, tag);
    return true;
}
#elif !defined GLASS_TRACE_RESOLVE
bool readGlassTraceScreen(ivec2 texel, ivec2 anchor, ivec2 screen, float depth, vec2 offset, int flags, bool farWater, inout GlassTraceSample result) {
    vec2 pixel = vec2(texel) + 0.5 + offset;
    if (any(lessThan(pixel, vec2(0.0))) || any(greaterThanEqual(pixel, vec2(screen)))) return false;
    ivec2 hitTexel = ivec2(pixel);
    float terrainDepth = texelFetch(depthtex1, hitTexel, 0).r;
    float hitDepth = farWater ? texelFetch(depthtex0, hitTexel, 0).r : terrainDepth;
    if (farWater && !glassTraceWaterSurface(hitTexel, hitDepth, terrainDepth)) return false;
    bool sky = (flags & GLASS_TRACE_SKY_SAMPLE) != 0;
    if ((hitDepth >= 1.0) != sky || isHandDepth(hitDepth) || (!result.internal && hitDepth <= depth)) return false;
    if (!sky && anchor != texel) {
        bool entity = (flags & (GLASS_TRACE_SCREEN_ENTITY | GLASS_TRACE_NEEDS_SHADE)) == GLASS_TRACE_SCREEN_ENTITY;
        if (entity && !isEntityMaterial(readMaterialId(hitTexel))) return false;
        ivec2 anchorHit = clamp(ivec2(vec2(anchor) + 0.5 + offset), ivec2(0), screen - 1);
        float reference = linearizeDepth(farWater ? texelFetch(depthtex0, anchorHit, 0).r : texelFetch(depthtex1, anchorHit, 0).r);
        if (abs(linearizeDepth(hitDepth) - reference) > 0.05 * reference + 0.1) return false;
    }
    result.uv = pixel / viewSize();
    result.texel = hitTexel;
    result.depth = hitDepth;
    return true;
}

int readGlassTrace(ivec2 texel, float depth, vec3 player, vec3 face, vec4 surface, float distance, out GlassTraceSample result) {
    ivec2 screen = ivec2(viewSize());
    ivec2 tile = texel / 2;
    ivec2 atlas;
    if (!glassTraceTile(tile, screen, atlas)) return GLASS_TRACE_UNSHARED;
    vec4 payload = texelFetch(TEX_GLASS_TRACE, tile + ivec2(atlas.x, 0), 0);
    int code = int(payload.a);
    int kind = code & 7;
    if (kind == GLASS_TRACE_NONE || kind == GLASS_TRACE_UNSHADED) return kind;
    if (kind == GLASS_TRACE_BLEND_UNSHADED) kind = GLASS_TRACE_SCREEN;

    int lane = (code >> 3) & 3;
    ivec2 anchor = tile * 2 + ivec2(lane & 1, lane >> 1);
    if (anchor != texel) {
        vec4 anchorSurface = texelFetch(colortex5, anchor, 0);
        bool sameFace = anchorSurface.a == surface.a && glassFaceAxis(octDecode(anchorSurface.rg)) == face;
        float anchorDepth = texelFetch(depthtex0, anchor, 0).r;
        vec3 anchorPlayer = screenToPlayer(vec3((vec2(anchor) + 0.5) / viewSize(), anchorDepth));
        bool samePlane = abs(dot(anchorPlayer - player, face)) < GLASS_FACE_INSET + distance * 0.0002;
        if (!sameFace || !samePlane) return GLASS_TRACE_UNSHARED;
    }

    vec4 hit = texelFetch(TEX_GLASS_TRACE, tile + atlas, 0);
    int hitFlags = int(hit.a);
    bool farWater = kind == GLASS_TRACE_FAR && (hitFlags & GLASS_TRACE_FAR_WATER) != 0;
    bool ocean = (kind == GLASS_TRACE_FAR || kind == GLASS_TRACE_SKY) && (hitFlags & GLASS_TRACE_OCEAN) != 0;
    result.internal = (hitFlags & GLASS_TRACE_INTERNAL) != 0;
    result.uv = (vec2(texel) + 0.5) / viewSize();
    result.texel = texel;
    result.depth = 1.0;
    result.screenWeight = 0.0;
    if (kind != GLASS_TRACE_SKY && kind != GLASS_TRACE_WORLD) {
        if (readGlassTraceScreen(texel, anchor, screen, depth, hit.xy, hitFlags, farWater, result)) {
            result.screenWeight = 1.0;
        } else if (kind == GLASS_TRACE_BLEND) {
            kind = GLASS_TRACE_WORLD;
        } else return GLASS_TRACE_DEPTH_MISS;
    }
    if (kind == GLASS_TRACE_SKY || kind == GLASS_TRACE_WORLD || kind == GLASS_TRACE_BLEND) {
        result.color = ocean ? vec3(0.0) : hdrFromStore(payload.rgb);
    }
    vec4 beam = texelFetch(TEX_GLASS_TRACE, tile + ivec2(0, atlas.y), 0);
    result.transmission = beam.rgb;
    result.waterLength = beam.a;
    result.waterMu = float((code >> 5) & 31) / 31.0;
    result.reflection = hit.b;
    result.waterFresnel = 0.0;
    result.waterReflection = vec3(0.0);
    if (farWater || ocean) {
        // 遠い水だけ入射側の余弦を持ち、水面の反射を水中の吸収とは別に合成する
        result.waterMu = sqr(result.waterMu);
        result.waterReflection = hdrFromStore(payload.rgb);
        result.waterFresnel = fresnelDielectric(result.waterMu, WATER_IOR);
        result.waterMu = glassTraceWaterCos(result.waterMu);
    }
    if (farWater) {
        // 水の方式 D が解決した水底色・水の距離を、画面に確認できた水面に限って使う
        vec4 resolved = hdrFromStore(texelFetch(TEX_WATER_REFR_SPLIT, result.texel, 0));
        result.color = resolved.rgb;
        result.waterLength += abs(resolved.a);
        result.screenWeight = 0.0;
        result.depth = 1.0;
        kind = GLASS_TRACE_WORLD;
    }
#if DEBUG_VIEW == 16
    result.averageFace = (code & GLASS_TRACE_AVERAGE_FACE) != 0;
    result.farWater = farWater || ocean;
    result.lightModel = !result.farWater && (hitFlags >> GLASS_TRACE_LIGHT_PART_SHIFT) != 0;
#endif
    return kind;
}
#else
const float GLASS_TRACE_DISTANCE = 32.0;
const int GLASS_TRACE_STEPS = 64;
const int GLASS_TRACE_INTERFACES = 6;
const int GLASS_TRACE_BOUNCES = 2;
const int GLASS_TRACE_HIT = 1;
const int GLASS_TRACE_MISS = 2;
const int GLASS_TRACE_OUTSIDE = 3;
const int GLASS_TRACE_TIR_LIMIT = 4;
const int GLASS_TRACE_BUDGET = 5;
const int GLASS_TRACE_UNSUPPORTED = 6;
const int GLASS_TRACE_STEP_LIMIT = 7;
const int GLASS_TRACE_FRAME = 8;
const int GLASS_TRACE_ENTITY = 9;
#ifdef GLASS_FRAME_RESOLVE
bool glassTraceFrameHit(vec3 point, vec3 outward, int medium, int nextMedium, int nextBlock, out vec3 frameNormal);
#endif
#if defined GLASS_FRAME_CLASSIFY && defined RAY_GLASS_FRAME_SHARED
bool glassTraceFrameCandidate(vec3 point, vec3 direction, vec3 outward, int medium, int nextMedium, int nextBlock);
#endif
const float GLASS_TRACE_PANE_EPS = 0.001;

struct GlassTrace {
    vec3 player;
    vec3 direction;
    vec3 transmission;
    vec3 normal;
    ivec3 cell;
    int block;
    int stop;
    int steps;
    float reflection;
    float waterLength;
    float waterMu;
    bool waterExit;
    bool internal;
    bool inAir;
    bool inWater;
    uint lightPart;
#if defined GLASS_FRAME_CLASSIFY && defined RAY_GLASS_FRAME_SHARED
    bool frameCandidate;
#endif
#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    vec2 entityPixel;
#endif
};

bool glassTraceHiddenGlass(ivec3 cell, ivec3 nextCell, vec3 outward, int medium) {
#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    int boundary = isGlassOrIceCube(medium) ? glassVoxelBoundary(cell, outward) : -1;
    if (boundary >= 0) return boundary == 0;
#endif
    if (unpackVoxelBlockId(glassVoxel(nextCell + ivec3(outward))) != medium) return false;
    ivec3 a = abs(outward.y) > 0.5 ? ivec3(1, 0, 0) : ivec3(0, 1, 0);
    ivec3 b = ivec3(1) - ivec3(abs(outward)) - a;
    return (unpackVoxelBlockId(glassVoxel(nextCell + a)) == medium && unpackVoxelBlockId(glassVoxel(nextCell - a)) == medium)
        || (unpackVoxelBlockId(glassVoxel(nextCell + b)) == medium && unpackVoxelBlockId(glassVoxel(nextCell - b)) == medium);
}

bool glassTraceHiddenWater(ivec3 cell, vec3 point, vec3 outward) {
    if (outward.y <= 0.0) return true;
#ifdef WATER_LIGHT_COLUMNS
    return glassWaterColumn(point + outward * GLASS_FACE_INSET);
#else
    const int columnSteps = 8;
    for (int i = 1; i <= columnSteps; ++i) {
        ivec3 above = cell + ivec3(0, i, 0);
        if (!isInVoxelVolume(above)) break;
        uint data = fetchVoxelBlockData(above);
        int block = unpackVoxelBlockId(data);
        if (voxelIsWaterMedium(data, block)) return true;
        if (block != BLOCK_AIR) break;
    }
    return false;
#endif
}

// 屈折後の向きから透過側の余弦を取り、同じ界面の平方根を計算し直さない
float glassTraceInterfaceFresnel(float cosI, float cosT, float ior, float nextIor) {
    vec2 a = cosI * vec2(ior, nextIor);
    vec2 b = cosT * vec2(nextIor, ior);
    vec2 r = (a - b) / (a + b);
    return 0.5 * dot(r, r);
}

bool glassTracePaneSpanValid(float nearT, float farT, float start, bool inside) {
    return nearT < farT && (inside
        ? nearT <= start + GLASS_TRACE_PANE_EPS && farT >= start - GLASS_TRACE_PANE_EPS
        : nearT >= start - GLASS_TRACE_PANE_EPS && farT > start + GLASS_TRACE_PANE_EPS);
}

// 柱と腕の区間が重なる間は同じ板の内部で、間に空気との界面を作らない
bool glassTracePaneBoundary(ivec3 cell, vec3 origin, vec3 invDir, float start, bool inside, out float t, out int axis) {
    GlassPaneRaySpan x, z;
    glassPaneRaySpans(cell, origin, invDir, x, z);
    bool joined = x.nearT < x.farT && z.nearT < z.farT && max(x.nearT, z.nearT) <= min(x.farT, z.farT);
    bool useX;
    if (joined) {
        if (!glassTracePaneSpanValid(min(x.nearT, z.nearT), max(x.farT, z.farT), start, inside)) return false;
        useX = inside ? x.farT >= z.farT : x.nearT <= z.nearT;
    } else {
        bool validX = glassTracePaneSpanValid(x.nearT, x.farT, start, inside);
        bool validZ = glassTracePaneSpanValid(z.nearT, z.farT, start, inside);
        if (!validX && !validZ) return false;
        useX = validX && (!validZ || x.nearT <= z.nearT);
    }
    t = max(start, inside ? (useX ? x.farT : z.farT) : (useX ? x.nearT : z.nearT));
    axis = inside ? (useX ? x.exitAxis : z.exitAxis) : (useX ? x.entryAxis : z.entryAxis);
    return true;
}

#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
// 地形ボクセルにはモブがないので、出射後の区間で画面の不透明なエンティティを先に拾う
bool glassTraceEntity(vec3 start, vec3 end, vec3 direction, out vec2 pixel) {
    const int entitySteps = 12;
    float reach = dot(end - start, direction);
    vec3 view = playerToView(voxelToPlayer(start));
    vec3 ray = playerToViewDir(direction);
    if (reach <= 0.0 || view.z >= -near) return false;
    vec4 hit = traceScreenRay(view, ray, reach, entitySteps, 1.0);
    if (hit.w == 0.0 || any(lessThan(hit.xy, vec2(0.0))) || any(greaterThanEqual(hit.xy, vec2(1.0)))) return false;
    pixel = hit.xy * viewSize();
    float along = dot(screenToView(hit.xyz) - view, ray);
    return along >= 0.0 && along <= reach && isEntityMaterial(readMaterialId(ivec2(pixel)));
}
#endif

#if defined GLASS_FRAME_RESOLVE && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
GlassTrace glassTracePath(vec3 player, vec3 normal, int medium, float behindDistance) {
#else
GlassTrace glassTracePath(vec3 player, vec3 normal, int medium) {
#endif
    vec3 incident = normalize(player);
    vec3 face = glassFaceAxis(normal);
    if (dot(face, incident) > 0.0) {
        face = -face;
        normal = -normal;
    }
    float frontIor = isEyeInWater == 1 ? WATER_IOR : 1.0;
    float ior = glassOpticalIor(medium);
    vec3 direction = refract(incident, normal, frontIor / ior);
    if (dot(direction, face) >= 0.0) {
        normal = face;
        direction = refract(incident, face, frontIor / ior);
    }
    float f = fresnelDielectric(dot(-incident, normal), ior / frontIor);
#ifdef RAY_GLASS_COAT_ACTIVE
    float fd = f;
    f = glassCoatFresnel(fd, glassCoatStrength(medium));
#endif
    vec3 origin = playerToVoxel(player);
    float coordinate = dot(origin, face);
    float snapped = isGlassPaneBlock(medium) ? round(coordinate * 16.0) / 16.0 : round(coordinate);
    origin += face * (snapped - coordinate);
    ivec3 cell = ivec3(floor(origin - face * GLASS_FACE_INSET));
    GlassTrace hit = GlassTrace(player, direction, vec3(1.0 - f), face, cell, medium, GLASS_TRACE_UNSUPPORTED, 0, f,
                                0.0, 0.0, false, false, false, false, REFLECT_LIGHT_NONE
#if defined GLASS_FRAME_CLASSIFY && defined RAY_GLASS_FRAME_SHARED
                                , false
#endif
#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
                                , vec2(0.0)
#endif
                                );
    if (!isInVoxelVolume(cell)) return hit;

    int block = medium;
    bool cellWet = isGlassPaneBlock(block) && fetchVoxelHasWaterSurface(cell);
#if defined GLASS_FRAME_RESOLVE && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    // 光路追跡を使わない時は背景と同じ板の近似で出射点を決め、以降は枠との交差だけを調べる
    #ifdef RAY_GLASS_COAT_ACTIVE
    GlassRefraction slab = glassRefraction(player, incident, normal, face, medium, behindDistance, glassCoatStrength(medium));
    #else
    GlassRefraction slab = glassRefraction(player, incident, normal, face, medium, behindDistance);
    #endif
    if (maxOf(slab.transmission) == 0.0) return hit;
    origin = (isGlassPaneBlock(medium) ? playerToVoxel(player) : origin) + slab.offset;
    direction = slab.direction;
    cell = ivec3(floor(origin + slab.exitFace * GLASS_FACE_INSET));
    uint exitData = glassVoxel(cell);
    block = unpackVoxelBlockId(exitData);
    cellWet = glassVoxelWater(exitData);
    int exitMedium = glassPathCube(block) ? block : cellWet ? BLOCK_WATER : BLOCK_AIR;
    vec3 frameNormal;
    if (glassTraceFrameHit(origin, slab.exitFace, medium, exitMedium, block, frameNormal)) {
        hit.stop = GLASS_TRACE_FRAME;
        hit.player = voxelToPlayer(origin);
        hit.normal = frameNormal;
        return hit;
    }
    medium = exitMedium;
#endif
    int waterEntryAxes;
    int interfaces = 1;
    int bounces = 0;
    vec3 stepDir = glassRayStep(direction);
    vec3 delta = 1.0 / max(abs(direction), vec3(EPS));
    vec3 planes = glassBoxPlanes(origin, cell, stepDir, stepDir * delta);
#if defined GLASS_FRAME_RESOLVE && !defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    vec3 entryNormal = -slab.exitFace;
#else
    vec3 entryNormal = face;
#endif
    vec3 absorption = glassAbsorptionLog(medium);
    vec3 logTint = vec3(0.0);
    float remaining = GLASS_TRACE_DISTANCE;
    float enter = 0.0;
    vec3 point = origin;
#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    vec3 airStart;
    bool traceEntities = isGlassBlock(medium) || isGlassPaneBlock(medium);
#endif
    hit.stop = GLASS_TRACE_STEP_LIMIT;
    // セル内で板の面に当たる分は界面・全反射の予算で止め、セルを越える歩数とは別に数える
    for (int i = 0; i < GLASS_TRACE_STEPS + GLASS_TRACE_INTERFACES + GLASS_TRACE_BOUNCES; ++i) {
        if (hit.steps == GLASS_TRACE_STEPS) break;
        float edge = minOf(planes);
#ifdef GLASS_FRAME_RESOLVE
        // 窓の間を空気だけで進む間は、板の形・光源・媒質の判定を繰り返さない
        if (medium == BLOCK_AIR && block == BLOCK_AIR && edge < enter + remaining) {
            vec3 crossed = glassRayCellStep(planes, edge, stepDir);
            ivec3 nextCell = cell + ivec3(crossed);
            if (isInVoxelVolume(nextCell) && fetchVoxelBlockData(nextCell) == 0u) {
                remaining -= edge - enter;
                enter = edge;
                planes += abs(crossed) * delta;
                cell = nextCell;
                entryNormal = -glassFaceAxis(crossed);
                ++hit.steps;
                continue;
            }
        }
#endif
        float leave = min(edge, enter + remaining);
        bool paneBoundary = false;
        vec3 paneOutward = vec3(0.0);
        if (isGlassPaneBlock(block)) {
            bool inside = isGlassPaneBlock(medium);
            float t;
            int axis;
            bool found = glassTracePaneBoundary(cell, origin, stepDir * delta, enter, inside, t, axis);
            if (inside && !found) {
                hit.stop = GLASS_TRACE_UNSUPPORTED;
                break;
            }
            paneBoundary = found && t < leave && t < edge - GLASS_TRACE_PANE_EPS;
            if (paneBoundary) {
                leave = t;
                paneOutward[axis] = stepDir[axis];
            }
        }
        vec3 hitNormal = entryNormal;
        bool solid = isVoxelOpaque(block) || block == BLOCK_LEAVES;
        bool shape = isShapeBlock(block);
        uint lightPart = REFLECT_LIGHT_NONE;
        if (solid) leave = enter;
        else if (shape) {
            float nearest;
            solid = shapeIntersect(block, origin - vec3(cell), stepDir * delta, enter, leave, false, nearest, hitNormal);
            if (solid) leave = nearest;
#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
        } else if (block > BLOCK_LIGHT_BASE && block <= BLOCK_LIGHT_MODEL_LAST) {
            int light = getBlockLightIndex(block);
            float t;
            vec3 normal;
            vec3 local = origin - vec3(cell);
            if (isCandleLight(light)) {
                // 発光レベル属性がない環境でも、点灯済みの ID から最低 1 本だと分かる
                int count = clamp(unpackVoxelEmission(fetchVoxelBlockData(cell)) / 3, 1, 4);
                lightPart = emissiveCandleHit(count, local, stepDir * delta, enter, leave, t, normal);
            } else lightPart = emissiveShapeHit(block, light, local, direction, enter, leave, t, normal);
            if (lightPart != REFLECT_LIGHT_NONE) {
                solid = true;
                leave = t;
                hitNormal = normal;
            }
#endif
        }
        // 水没した形の入口で固体に当たる光を曲げない。隙間へ入る時だけ水の界面を解く
        bool waterBoundary = cellWet && shape && medium != BLOCK_WATER && (!solid || leave > enter + GLASS_TRACE_PANE_EPS);
        if (waterBoundary) {
            solid = false;
            leave = enter;
        }
        bool innerBoundary = paneBoundary || waterBoundary;
        if (!innerBoundary) ++hit.steps;
        float span = max(leave - enter, 0.0);
        logTint += absorption * span;
        if (medium == BLOCK_WATER && span > 0.0) {
            if (hit.waterLength == 0.0) hit.waterMu = saturate(-direction.y);
            hit.waterLength += span;
        }
        point = origin + direction * leave;
        if (solid) {
            hit.stop = GLASS_TRACE_HIT;
            hit.cell = cell;
            hit.normal = glassFaceAxis(hitNormal);
            hit.block = block;
            hit.lightPart = lightPart;
            break;
        }
        if (!innerBoundary && edge >= enter + remaining) {
            hit.stop = GLASS_TRACE_MISS;
            break;
        }
        remaining -= span;

        vec3 crossed = innerBoundary ? vec3(0.0) : glassRayCellStep(planes, edge, stepDir);
        vec3 outward = waterBoundary ? -entryNormal : paneBoundary ? paneOutward : glassFaceAxis(crossed);
        ivec3 nextCell = cell + ivec3(crossed);
        if (!isInVoxelVolume(nextCell)) {
            hit.stop = GLASS_TRACE_OUTSIDE;
            break;
        }

        int nextBlock = block;
        bool nextWet = cellWet;
        int nextMedium = medium;
        if (waterBoundary) {
            nextMedium = BLOCK_WATER;
        } else if (paneBoundary) {
            nextMedium = isGlassPaneBlock(medium) ? (cellWet ? BLOCK_WATER : BLOCK_AIR) : block;
        } else {
            uint data = fetchVoxelBlockData(nextCell);
            nextBlock = unpackVoxelBlockId(data);
            nextWet = voxelIsWaterMedium(data, nextBlock);
            if (isGlassPaneBlock(nextBlock)) {
                int axis = abs(outward.x) > 0.5 ? 0 : abs(outward.y) > 0.5 ? 1 : 2;
                // 横から接するのは、隣の板・ガラスに腕がつながる場合だけ
                bool joined = axis == 1 || isGlassPaneBlock(block) || isGlassOrIceCube(block);
                nextMedium = joined && glassContactAt(nextBlock, nextCell, axis, point) ? nextBlock : nextWet ? BLOCK_WATER : BLOCK_AIR;
            } else if (nextWet) {
                // 流水もボクセルでは BLOCK_WATER なので、水源と同じセルの高さを使う
                if (medium != BLOCK_WATER && isShapeBlock(nextBlock)) waterEntryAxes = int(dot(abs(crossed), vec3(1.0, 2.0, 4.0)));
                else nextMedium = BLOCK_WATER;
            }
            else if (glassPathCube(nextBlock)) nextMedium = nextBlock;
            else if (nextBlock == BLOCK_AIR) {
                bool fromWater = medium == BLOCK_WATER || (isGlassPaneBlock(medium) && cellWet);
                if (fromWater) nextMedium = glassTraceHiddenWater(nextCell, point, outward) ? BLOCK_WATER : BLOCK_AIR;
                else if (!glassPathCube(medium) || !glassTraceHiddenGlass(cell, nextCell, outward, medium)) nextMedium = BLOCK_AIR;
            }
        }

        enter = edge;
        planes += abs(crossed) * delta;
        if (nextMedium != medium) {
#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
            if (traceEntities && medium == BLOCK_AIR && glassTraceEntity(airStart, point, direction, hit.entityPixel)) {
                hit.stop = GLASS_TRACE_ENTITY;
                break;
            }
            // 全反射後も、次の空気中の直線区間はこの界面から数える
            if (nextMedium == BLOCK_AIR || medium == BLOCK_AIR) airStart = point;
#endif
#if defined GLASS_FRAME_CLASSIFY && defined RAY_GLASS_FRAME_SHARED
            if (!hit.frameCandidate) hit.frameCandidate = glassTraceFrameCandidate(point, direction, outward, medium, nextMedium, nextBlock);
#endif
#ifdef GLASS_FRAME_RESOLVE
            // 光路の交点で枠を判定する。ガラス同士の接面はラスタと同じく枠にしない
            vec3 frameNormal;
            if (glassTraceFrameHit(point, outward, medium, nextMedium, nextBlock, frameNormal)) {
                hit.stop = GLASS_TRACE_FRAME;
                hit.normal = frameNormal;
                break;
            }
#endif
            float nextIor = nextMedium == BLOCK_AIR ? 1.0 : nextMedium == BLOCK_WATER ? WATER_IOR : glassOpticalIor(nextMedium);
#if !defined GLASS_FRAME_RESOLVE || defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
            if (ior != nextIor) {
                vec3 refracted = refract(direction, -outward, ior / nextIor);
                if (dot(refracted, refracted) < 0.5) {
                    if (bounces == GLASS_TRACE_BOUNCES) {
                        hit.stop = GLASS_TRACE_TIR_LIMIT;
                        break;
                    }
                    ++bounces;
                    nextMedium = medium;
                    nextIor = ior;
                    nextCell = cell;
                    nextBlock = block;
                    nextWet = cellWet;
                    if (waterBoundary) {
                        // 水の入口で全反射したら、判定のために先へ進めたセルから戻す
                        ivec3 axes = ivec3(waterEntryAxes, waterEntryAxes >> 1, waterEntryAxes >> 2) & 1;
                        nextCell = cell - ivec3(stepDir) * axes;
                        uint data = fetchVoxelBlockData(nextCell);
                        nextBlock = unpackVoxelBlockId(data);
                        nextWet = voxelIsWaterMedium(data, nextBlock);
                    }
                    refracted = reflect(direction, outward);
                } else {
                    // 全反射は専用の予算で止め、媒質を通過する界面の予算を消費しない
                    if (interfaces == GLASS_TRACE_INTERFACES) {
                        hit.stop = GLASS_TRACE_BUDGET;
                        break;
                    }
                    if (interfaces == 1 && bounces == 0 && nextIor == frontIor && outward == -face) {
                        vec3 reflected;
#ifdef RAY_GLASS_COAT_ACTIVE
                        glassSlabFresnel2(f, fd, exp2(logTint), reflected, hit.transmission);
#else
                        glassSlabFresnel(f, exp2(logTint), reflected, hit.transmission);
#endif
                        hit.reflection = luminance(reflected);
                        logTint = vec3(0.0);
                    } else {
#ifdef RAY_GLASS_COAT_ACTIVE
                        if (medium == BLOCK_AIR || medium == BLOCK_WATER) hit.transmission *= 1.0 - glassCoatStrength(nextMedium);
#endif
                        hit.transmission *= 1.0 - glassTraceInterfaceFresnel(dot(direction, outward), dot(refracted, outward), ior, nextIor);
                    }
                    hit.waterExit = hit.waterExit || (medium == BLOCK_WATER && nextMedium != BLOCK_WATER);
                    ++interfaces;
                }
                direction = refracted;
                origin = point;
                enter = 0.0;
                stepDir = glassRayStep(direction);
                delta = 1.0 / max(abs(direction), vec3(EPS));
                planes = glassBoxPlanes(origin, nextCell, stepDir, stepDir * delta);
            }
#endif
            medium = nextMedium;
            ior = nextIor;
            absorption = glassPathCube(medium) || isGlassPaneBlock(medium) ? glassAbsorptionLog(medium) : vec3(0.0);
        }
        cell = nextCell;
        block = nextBlock;
        cellWet = nextWet;
        entryNormal = -outward;
    }
#ifdef RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE
    if (traceEntities && medium == BLOCK_AIR && hit.stop != GLASS_TRACE_ENTITY && hit.stop != GLASS_TRACE_FRAME
        && glassTraceEntity(airStart, point, direction, hit.entityPixel)) hit.stop = GLASS_TRACE_ENTITY;
#endif
    hit.player = voxelToPlayer(point);
    hit.direction = direction;
    hit.transmission *= exp2(logTint);
    hit.internal = bounces > 0;
    hit.inAir = medium == BLOCK_AIR;
    hit.inWater = medium == BLOCK_WATER;
    return hit;
}

#ifndef GLASS_FRAME_RESOLVE
bool glassTraceScreenHit(GlassTrace hit, out vec2 pixel) {
    ivec2 texel;
    vec3 scenePlayer;
    vec2 uv;
    if (!voxelHitOnScreen(hit.player, hit.normal, texel, scenePlayer, uv) || !voxelScreenMaterialMatches(texel, hit.block)) return false;
    float planeError = dot(scenePlayer - hit.player, hit.normal);
    ivec3 cell = ivec3(floor(playerToVoxel(scenePlayer - hit.normal * (planeError + VOXEL_HIT_INSET))));
    pixel = uv * viewSize();
    return cell == hit.cell;
}

bool glassTraceFarScreen(vec3 origin, vec3 direction, out vec2 pixel, out bool sky, out bool water) {
    vec3 start = playerToView(origin);
    vec3 ray = playerToViewDir(direction);
    vec3 point = start;
    for (int i = 0; i < 3; ++i) {
        if (point.z >= -near) break;
        vec2 uv = viewToScreen(point).xy;
        if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) break;
        pixel = uv * viewSize();
        ivec2 texel = ivec2(pixel);
        float terrainDepth = texelFetch(depthtex1, texel, 0).r;
        float surfaceDepth = texelFetch(depthtex0, texel, 0).r;
        water = direction.y < 0.0 && glassTraceWaterSurface(texel, surfaceDepth, terrainDepth);
        float depth = water ? surfaceDepth : terrainDepth;
        sky = depth >= 1.0;
        if (sky) return true;
        if (isHandDepth(depth)) break;
        vec3 offset = screenToView(vec3(uv, depth)) - start;
        float along = dot(offset, ray);
        float tolerance = GLASS_REFLECT_MATCH + max(along, 0.0) * GLASS_REFLECT_MATCH_REL;
        vec3 miss = offset - ray * along;
        if (along >= 0.0 && dot(miss, miss) < sqr(tolerance)) return true;
        if (along <= 0.0) break;
        point = start + ray * along;
    }
    return false;
}

// ガラスに隠れた海面は深度に現れない。海面高度は候補にだけ使い、交点に静水の記録があることを確かめる
float glassTraceOcean(vec3 origin, vec3 dir, bool seenFloor, vec2 pixel, float mu) {
#ifdef WORLD_OVERWORLD
    if (dir.y >= 0.0) return 0.0;
    const float seaSurface = SKY_SEA_LEVEL - 1.0 / 9.0;
    float t = (seaSurface - cameraPosition.y - origin.y) / dir.y;
    if (t < 0.0) return 0.0;
    vec3 surface = origin + t * dir;
    ivec3 cell = playerToVoxelCell(surface);
    if (!isInVoxelVolume(cell)) return 0.0;
    uint data = fetchVoxelBlockData(cell);
    if (unpackVoxelBlockId(data) != BLOCK_WATER || unpackVoxelEmission(data) != 0) return 0.0;
    if (!seenFloor) return WATER_SKY_PATH_BLOCKS;
    float depth = texelFetch(depthtex1, ivec2(pixel), 0).r;
    float floorY = screenToPlayer(vec3(pixel / viewSize(), depth)).y;
    return max(surface.y - floorY, 0.0) / mu;
#else
    return 0.0;
#endif
}

void storeGlassTrace(ivec2 tile, ivec2 atlas, ivec2 screen) {
    ivec2 first = tile * 2;
    ivec2 anchor = first;
    ivec2 tag = tile + ivec2(atlas.x, 0);
    int lane;
    vec3 normal;
    vec2 lm;
    int block = BLOCK_AIR;
    float depth;
    for (lane = 0; lane < 4; ++lane) {
        anchor = first + ivec2(lane & 1, lane >> 1);
        if (any(greaterThanEqual(anchor, screen))) continue;
        vec4 surface = texelFetch(colortex5, anchor, 0);
        int material;
        decodeTranslucentData(surface, normal, lm, material);
        int flags = decodeId8(unpack2x8(surface.a).y);
        if ((!isGlassMaterial(material) && material != MAT_ICE) || (flags & TRANSLUCENT_FROSTED) != 0) continue;
        int tintIndex = translucentTintIndex(flags);
        int candidate = material == MAT_ICE ? BLOCK_ICE : tintIndex > 0 ? BLOCK_WATER + tintIndex - 1 : BLOCK_GLASS;
        if (!isGlassOrIceCube(candidate) && !isGlassPaneBlock(candidate)) continue;
#ifdef RAY_GLASS_ANY_MIRROR
        if (isMirrorGlass(candidate)) continue;
#endif
        depth = texelFetch(depthtex0, anchor, 0).r;
        if (isHandDepth(depth) || depth >= texelFetch(depthtex1, anchor, 0).r) continue;
        block = candidate;
        break;
    }

    int kind = GLASS_TRACE_NONE;
    int stop = GLASS_TRACE_UNSUPPORTED;
    int steps = 0;
    if (block != BLOCK_AIR) {
        vec2 anchorPixel = vec2(anchor) + 0.5;
        vec3 player = screenToPlayer(vec3(anchorPixel / viewSize(), depth));
        GlassTrace ray = glassTracePath(player, normal, block);
        vec2 pixel = anchorPixel;
        vec3 payload = vec3(0.0);
        bool sky = false;
        int hitFlags = ray.internal ? GLASS_TRACE_INTERNAL : 0;
        if (ray.stop == GLASS_TRACE_ENTITY) {
            kind = GLASS_TRACE_SCREEN;
            pixel = ray.entityPixel;
            hitFlags |= GLASS_TRACE_SCREEN_ENTITY;
        } else if (ray.stop == GLASS_TRACE_HIT) {
            hitFlags |= int(ray.lightPart) << GLASS_TRACE_LIGHT_PART_SHIFT;
            bool visible = glassTraceScreenHit(ray, pixel);
            if (visible) {
                float edge = minOf(min(pixel, viewSize() - pixel));
                kind = edge < WATER_SCREEN_BLEND_PIXELS ? GLASS_TRACE_BLEND_UNSHADED : GLASS_TRACE_SCREEN;
            } else {
                kind = GLASS_TRACE_UNSHADED;
                pixel = anchorPixel;
            }
            if (kind != GLASS_TRACE_SCREEN) {
                // fp16 で面の端を丸めても、同じセル側からテクスチャを読ませる
                vec3 hitVoxel = playerToVoxel(ray.player);
                vec3 inner = vec3(ray.cell) + GLASS_FACE_INSET;
                vec3 inset = clamp(hitVoxel, inner, inner + (1.0 - 2.0 * GLASS_FACE_INSET));
                vec3 safeHit = mix(inset, hitVoxel, abs(ray.normal));
                payload = voxelToPlayer(safeHit) - player;
                int axis = abs(ray.normal.x) > 0.5 ? 0 : abs(ray.normal.y) > 0.5 ? 1 : 2;
                hitFlags |= 2 * axis + int(ray.normal[axis] > 0.0);
                hitFlags |= GLASS_TRACE_NEEDS_SHADE | (lane << GLASS_TRACE_SHADE_LANE_SHIFT);
                if (ray.inWater) hitFlags |= GLASS_TRACE_HIT_IN_WATER;
            }
        } else if (ray.inAir && (ray.stop == GLASS_TRACE_OUTSIDE || ray.stop == GLASS_TRACE_MISS)) {
            bool water;
            bool visible = glassTraceFarScreen(ray.player, ray.direction, pixel, sky, water);
            water = visible && water;
            float ocean = water ? 0.0 : glassTraceOcean(ray.player, ray.direction, visible && !sky, pixel, glassTraceWaterCos(-ray.direction.y));
            if (water || ocean > 0.0) {
                hitFlags |= water ? GLASS_TRACE_FAR_WATER : GLASS_TRACE_OCEAN;
                // 斜めに見た水面ほど反射率が急に変わるので、低い角度に符号の刻みを多く割く
                ray.waterMu = sqrt(-ray.direction.y);
                ray.waterLength += ocean;
            }
            if (visible && (ocean == 0.0 || !sky)) {
                kind = GLASS_TRACE_FAR;
                if (sky) hitFlags |= GLASS_TRACE_SKY_SAMPLE;
            } else if (ocean > 0.0 || (ray.stop == GLASS_TRACE_OUTSIDE && ray.direction.y > 0.0)) {
                kind = GLASS_TRACE_SKY;
                pixel = anchorPixel;
            }
            if (kind == GLASS_TRACE_SKY || water || ocean > 0.0) {
                vec3 skyDirection = vec3(ray.direction.x, abs(ray.direction.y), ray.direction.z);
                payload = hdrToStore(skyReflectionFallback(skyDirection, lm.y, 0.0));
            }
        }
        stop = (ray.stop == GLASS_TRACE_ENTITY ? GLASS_TRACE_HIT : ray.stop) | (ray.waterExit ? GLASS_TRACE_WATER_EXIT : 0);
        steps = ray.steps;
        if (kind != GLASS_TRACE_NONE) {
            int code = kind | (lane << 3) | (int(round(ray.waterMu * 31.0)) << 5);
#if defined GLASS_FRAME_CLASSIFY && defined RAY_GLASS_FRAME_SHARED
            bool complete = ray.stop == GLASS_TRACE_HIT || ray.stop == GLASS_TRACE_ENTITY || ray.stop == GLASS_TRACE_MISS || ray.stop == GLASS_TRACE_OUTSIDE;
            if (complete && !ray.frameCandidate && !ray.internal && ray.waterLength == 0.0 && !ray.waterExit) code |= GLASS_TRACE_NO_FRAME;
#endif
            imageStore(STORE_GLASS_TRACE, tag, vec4(payload, float(code)));
            imageStore(STORE_GLASS_TRACE, tile + ivec2(0, atlas.y), vec4(ray.transmission, ray.waterLength));
            imageStore(STORE_GLASS_TRACE, tile + atlas, vec4(pixel - anchorPixel, ray.reflection, float(hitFlags)));
        }
    }
    if (kind == GLASS_TRACE_NONE) {
        imageStore(STORE_GLASS_TRACE, tag, vec4(0.0));
        imageStore(STORE_GLASS_TRACE, tile + atlas, vec4(0.0));
    }
#if (DEBUG_VIEW == 16 || DEBUG_VIEW == 17) && (!defined VOXEL_LOD || VOXEL_FAR_RANGE == 0)
    for (int i = 0; i < 4; ++i) {
        ivec2 texel = first + ivec2(i & 1, i >> 1);
        if (all(lessThan(texel, screen))) imageStore(debugImg, texel, vec4(0.0, 0.0, float(steps), float(stop)));
    }
#endif
}
#endif
#endif
#endif

#endif
