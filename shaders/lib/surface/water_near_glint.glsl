/* 近くの水面のきらめき (composite2_f 専用) */
#ifndef SURFACE_WATER_NEAR_GLINT_GLSL
#define SURFACE_WATER_NEAR_GLINT_GLSL

//@include "/lib/common/constants.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/water_glitter.glsl"
//@include "/lib/common/water_waves.glsl"

// 1 つの点の径は太陽の窓と表面張力波の曲率で決まり数 mm。1-2.5 cm では点が少なく、1 つずつ点像でにじんで丸い玉に見えた
const vec2 GLINT_WORLD_RADIUS = vec2(0.003, 0.016);
const vec2 GLINT_WORLD_PERIOD = vec2(0.28, 0.44);
const float GLINT_WORLD_EDGE = 0.90;
const vec2 GLINT_WORLD_STRETCH = vec2(1.05, 1.85);
// 点の間に残す滑らかな分。表面張力波の全部の傾きの広い窓では、0.16 で点の間が白いかすみになった
const float GLINT_WORLD_SMOOTH = 0.04;
/*
 * 太陽へ向く面 (鏡面点) のうち点として置く割合。中景の GLINT_KEEP (0.04) のままでは、広い窓の全体に点が散り、近くの波の
 * 白い照り返し 1 つに数個から 10 個並んだ。少なくして GLINT_PRESENT_MAX に届かないようにし、点の数を鏡面点の数に比例させる
 * (置かない分の光も置いた点に寄せるので、光の総量は変わらない)。0.008 でも近場の点が多かった
 */
const float GLINT_WORLD_KEEP = 0.003;
/*
 * 点の大きさの乱数のうち小さい側を置かない割合。小さい点は面積が小さく、白を超えてもブルームの輪が付かない粉になった
 * 置かない分の光は残る大きい点に寄せる (滑らかな照り返しへ回すと白い塊になった)
 */
const float GLINT_WORLD_SIZE_MIN = 0.65;
/*
 * 点を置くかは、乱数 (大きさ) が波で変わる鏡面点の数のしきい値の内にあるかで決まり、越えると 1 フレームで 0 から最大へ跳ぶ。
 * 大きさの両端のこの幅で 0 から上げる
 */
const float GLINT_WORLD_SIZE_SOFT = 0.1;

float waterNearGlintDensity(float halfAngleSlope, float alpha2, float curvature) {
    return exp(-clamp(halfAngleSlope / alpha2, 0.0, GLINT_X_MAX)) / alpha2 * curvature;
}

// 移行帯の端でも高さを読む 5 層は全部解像されるので、解像率は稜線の最短 2 層だけに残す
float waterNearGlintPatch(WaterSea sea, vec2 pos, float footprint, out vec4 waves, out vec2 crest) {
    float t = frameTimeCounter;
    vec3 longAmp = vec3(sea.amp[0], sea.amp[1], sea.amp[2]);
    vec2 shortAmp = vec2(sea.amp[3], sea.amp[4]);
    waves = waterLayer(pos, 0, longAmp.x, t) + waterLayer(pos, 1, longAmp.y, t) + waterLayer(pos, 2, longAmp.z, t);
    vec3 short0 = waterLayer(pos, 3, shortAmp.x, t).xyz;
    vec3 short1 = waterLayer(pos, 4, shortAmp.y, t).xyz;
    vec3 heightLong = longAmp * vec3(waterLayerTile(0), waterLayerTile(1), waterLayerTile(2)) * WATER_TEX_HEIGHT_SIGMA;
    vec2 heightShort = shortAmp * vec2(waterLayerTile(3), waterLayerTile(4)) * WATER_TEX_HEIGHT_SIGMA;
    float varLong = dot(heightLong, heightLong);
    float varShort = dot(heightShort, heightShort);
    const float longWeight = GLINT_PATCH_LONG * GLINT_PATCH_NORM;
    const float shortWeight = GLINT_PATCH_SHORT * GLINT_PATCH_NORM;
    const float gust = GLINT_PATCH_GUST * GLINT_PATCH_NORM;
    vec2 rc = vec2(waterLayerResolved(3, footprint * GLINT_CREST_SCALE), waterLayerResolved(4, footprint * GLINT_CREST_SCALE));
    vec2 crestAmp = shortAmp * rc;
    float slopeVar = dot(longAmp, longAmp) + dot(crestAmp, crestAmp);
    crest = slopeVar > 0.0 ? (waves.yz + short0.yz * rc.x + short1.yz * rc.y) * inversesqrt(slopeVar) : vec2(0.0);
    float g = 0.0;
    float v = 0.0;
    if (varLong > 0.0) {
        g += longWeight * waves.x * inversesqrt(varLong);
        v += longWeight * longWeight;
    }
    if (varShort > 0.0) {
        g += shortWeight * (short0.x + short1.x) * inversesqrt(varShort);
        v += shortWeight * shortWeight;
    }
    vec2 q = pos - vec2(cos(WATER_WIND_ANGLE), sin(WATER_WIND_ANGLE)) * (GLINT_GUST_DRIFT * t);
    g += gust * (valueNoise3d(vec3(q / GLINT_GUST_SIZE, t * GLINT_GUST_RATE)) - 0.5) / GLINT_GUST_SIGMA;
    v += gust * gust;
    return min(exp(GLINT_PATCH_SIGMA * g - 0.5 * sqr(GLINT_PATCH_SIGMA) * v), GLINT_PATCH_MAX);
}

// 画素の径でなくワールドの径で探すので、鎖より粗い段を使う。近くで模様全体が滑らないよう格子は流さない
float waterNearGlintLevel(vec2 pos, float level, float rho, vec2 axis, vec2 across, vec2 reach) {
    float cell = exp2(level);
    float present = min(rho * cell * cell * GLINT_WORLD_KEEP, GLINT_PRESENT_MAX);
    ivec2 lo = ivec2(floor((pos - reach) / cell));
    ivec2 hi = ivec2(floor((pos + reach) / cell));
    uint levelTag = uint(int(level) + 128);
    float sum = 0.0;
    float invPresent = 1.0 / present;
    for (int y = lo.y; y <= hi.y; y++) {
        for (int x = lo.x; x <= hi.x; x++) {
            uvec2 c = uvec2(ivec2(x, y));
            uint seed = c.x * 0x9E3779B1u ^ c.y * 0x85EBCA77u ^ levelTag * 0xC2B2AE3Du;
            float period = mix(GLINT_WORLD_PERIOD.x, GLINT_WORLD_PERIOD.y, hash1(seed ^ 0x59F3CA17u));
            float t = frameTimeCounter / period + hash1(seed);
            /*
             * 周期 (0.28-0.44 秒) の半分より長いフェードは三角で頭打ちにし、周期は伸ばさない。この点は格子を流さずワールドに
             * 止まっているので、長く光らせると波が過ぎた所に点だけが残る (GLINT_FADE の説明)
             */
            float fade = glintFade(period);
            for (int s = 0; s < 2; s++) {
                float slotTime = t + 0.5 * float(s);
                float envelope = glintEnvelope(fract(slotTime), fade);
                if (envelope <= 0.0) continue;
                uint slot = uint(int(floor(slotTime))) * 512u + levelTag * 2u + uint(s);
                vec3 h = hash3(uvec3(c, slot));
                if (h.x >= present || h.x < present * GLINT_WORLD_SIZE_MIN) continue;
                vec2 delta = (vec2(x, y) + h.yz) * cell - pos;
                float size = h.x * invPresent;
                envelope *= smoothstep(GLINT_WORLD_SIZE_MIN, GLINT_WORLD_SIZE_MIN + GLINT_WORLD_SIZE_SOFT, size)
                    * (1.0 - smoothstep(1.0 - GLINT_WORLD_SIZE_SOFT, 1.0, size));
                float radius = mix(GLINT_WORLD_RADIUS.x, GLINT_WORLD_RADIUS.y, size);
                float stretch = mix(GLINT_WORLD_STRETCH.x, GLINT_WORLD_STRETCH.y, size);
                float distance2 = sqr(dot(delta, axis) / stretch) + sqr(dot(delta, across) * stretch);
                float radius2 = sqr(radius);
                if (distance2 < radius2) sum += envelope * (1.0 - smoothstep(GLINT_WORLD_EDGE, 1.0, distance2 / radius2));
            }
        }
    }
    /*
     * 2 組の台形の平均は合計 1。置く確率と平たい核の平均面積で割り、期待倍率を 1 にそろえる
     * 大きさの両端の柔らかい幅は、それぞれ幅の半分だけ置く割合を減らす
     */
    const float radiusMin = mix(GLINT_WORLD_RADIUS.x, GLINT_WORLD_RADIUS.y, GLINT_WORLD_SIZE_MIN);
    const float meanR2 = (radiusMin * radiusMin + radiusMin * GLINT_WORLD_RADIUS.y + GLINT_WORLD_RADIUS.y * GLINT_WORLD_RADIUS.y) / 3.0;
    const float kernelArea = PI * meanR2 * (0.5 + 0.5 * GLINT_WORLD_EDGE);
    const float placed = 1.0 - GLINT_WORLD_SIZE_MIN - GLINT_WORLD_SIZE_SOFT;
    return mix(sum * (cell * cell) / (present * placed * kernelArea), 1.0, GLINT_WORLD_SMOOTH);
}

float waterNearGlintGain(vec2 pos, float footprint, float nearWeight, float rho, float fraction, vec2 crest) {
    vec2 axis = dot(crest, crest) > sqr(GLINT_CREST_FLAT.x) ? normalize(vec2(-crest.y, crest.x)) : gbufferModelViewInverse[0].xz;
    vec2 across = vec2(axis.y, -axis.x);
    // 大きな点ほど波の稜線に沿って長く、短軸も広いので、最大の点の外接範囲だけを探す
    vec2 along = axis * GLINT_WORLD_STRETCH.y;
    vec2 narrow = across / GLINT_WORLD_STRETCH.y;
    vec2 reach = GLINT_WORLD_RADIUS.y * sqrt(along * along + narrow * narrow) / dot(axis, axis);
    float level = log2(GLINT_CELL * (footprint + 0.5 * (GLINT_WORLD_RADIUS.x + GLINT_WORLD_RADIUS.y) * nearWeight));
    float blend = smoothstep(GLINT_LEVEL_BLEND.x, GLINT_LEVEL_BLEND.y, fract(level));
    float lo = floor(level) + 1.0;
    vec2 gains = vec2(0.0);
    for (int i = blend == 1.0 ? 1 : 0; i <= (blend == 0.0 ? 0 : 1); i++) {
        gains[i] = waterNearGlintLevel(pos, lo + float(i), rho, axis, across, reach);
    }
    return mix(1.0, mix(gains.x, gains.y, blend), fraction);
}

#endif
