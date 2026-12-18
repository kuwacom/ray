/*
 * gbuffers_weather: 雨・雪 (deferred の後に描かれるので半透明バッファへ前方シェーディング)
 * sky モジュール (lib/sky)
 */
//@include "/lib/common/common.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/jitter.glsl"
//@include "/lib/common/transforms.glsl"
#if defined RAIN_BANDS || (RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD)
    //@include "/lib/sky/precipitation.glsl"
#endif
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
    //@include "/lib/common/voxel_space.glsl"
    //@include "/lib/sky/rain_trail.glsl"
    //@include "/lib/buffers/rain_roof.glsl"
#endif
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD && defined DOF
    //@include "/lib/sky/rain_focus.glsl"
#endif
// BEGIN GENERATED includes (tools/gen_includes.py)
#include "/lib/settings/look.glsl"
#include "/lib/settings/light.glsl"
#include "/lib/settings/surface.glsl"
#include "/lib/settings/sky.glsl"
#include "/lib/settings/post.glsl"
#include "/lib/settings/internal.glsl"
#include "/lib/settings/bool_refs.glsl"
#include "/lib/settings.glsl"
#include "/lib/common/dimension.glsl"
#include "/lib/common/constants.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/samplers.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/shading_types.glsl"
#include "/lib/common/common.glsl"
#include "/lib/common/jitter.glsl"
#include "/lib/common/transforms.glsl"
#if defined RAIN_BANDS || (RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD)
    #include "/lib/common/noise.glsl"
    #include "/lib/sky/precipitation.glsl"
#endif
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
    #include "/lib/common/voxel_space.glsl"
    #include "/lib/buffers/frame_data.glsl"
    #include "/lib/common/look_presets.glsl"
    #include "/lib/post/post_constants.glsl"
    #include "/lib/post/camera_exposure.glsl"
    #include "/lib/sky/rain_trail.glsl"
    #include "/lib/common/noise.glsl"
    #include "/lib/sky/precipitation.glsl"
    #include "/lib/buffers/rain_roof.glsl"
#endif
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD && defined DOF
    #include "/lib/buffers/frame_data.glsl"
    #include "/lib/post/lens_presets.glsl"
    #include "/lib/common/look_presets.glsl"
    #include "/lib/post/post_constants.glsl"
    #include "/lib/post/camera_exposure.glsl"
    #include "/lib/post/telescope.glsl"
    #include "/lib/post/camera.glsl"
    #include "/lib/sky/rain_focus.glsl"
#endif
// END GENERATED includes

out vec2 texcoord;
out vec4 glcolor;
out vec2 lmcoord;
out vec3 playerPos;
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
flat out vec2 rainPixelOffset;
flat out vec3 rainTrail;
flat out vec4 rainTrailClip;
out vec3 rainFlow;
flat out vec4 rainPlane;
flat out uint rainColumnSeed;
flat out vec4 rainPattern;
#ifdef DOF
flat out vec3 rainBlurLayout;
#endif
flat out vec3 precipFootprint;
#if defined RAIN_WIND_OCCLUSION && defined RAIN_ROOF_COLUMNS
flat out vec3 rainRoofBound;

// 板から風上へ通る列の最高点を頂点で一度だけ取る。開けた場所の全粒でボクセルを辿らずに済む
float upwindRoofTop(ivec2 cell) {
    const float unknown = 1e6;
    if (rainWetness <= RAIN_WET_MIN) return unknown;
    vec2 span = -precipitationWind() * (RAIN_WIND_TRACE_HEIGHT / RAIN_FALL_SPEED);
    // 投影で頭が隣の列に来る分を一列ずつ含める。板は 11 m、風の最大移動は 75 m なので範囲内
    ivec2 lo = cell + ivec2(floor(min(span, vec2(0.0)))) - 1;
    ivec2 hi = cell + ivec2(ceil(max(span, vec2(0.0)))) + 1;
    uint top = 0u;
    for (int z = lo.y; z <= hi.y; z++) {
        int index = rainRoofIndex(ivec2(lo.x, z));
        for (int x = lo.x; x <= hi.x; x++) {
            uint height = rainRoof.columns[index++];
            if (height == 0u) return unknown;
            top = max(top, height);
        }
    }
    return float(int(top) - RAIN_ROOF_Y_BIAS + 1) - getCameraFract().y;
}
#endif
#endif
#if defined RAIN_BANDS && !(RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD)
// 濃淡の帯は個々の雨筋より広いので頂点で求める (雨の四角形は画面を何重にも覆う)
out float bandDensity;
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = saturate(((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy - 1.0 / LIGHTMAP_TEXELS) * LIGHTMAP_TEXELS / LIGHTMAP_RANGE);
    glcolor = gl_Color;
    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    playerPos = viewToPlayer(viewPos);
#if RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD
    if (SNOW_PARTICLES_MODE == 1 || biome_precipitation != 2) {
        vec2 cameraFract = getCameraFract().xz;
        vec2 grid = playerPos.xz + cameraFract;
        vec2 cell = floor(grid);
        // 幅 1 の板の端がセル境界と一致するのは軸に直角な列だけ。その軸はカメラと同じ列になる
        vec2 edge = min(abs(grid), abs(grid - 1.0));
        cell = mix(vec2(0.0), cell, step(vec2(0.0005), edge));
        vec2 center = cell + 0.5 - cameraFract;
        if (dot(center, center) > sqr(RAIN_STREAK_RANGE.y + 0.5)) {
            gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
            return;
        }
        vec2 n = dot(cell, cell) > 0.0 ? normalize(cell) : vec2(0.0, -1.0);
        vec2 across = vec2(-n.y, n.x);
        // 仰角で幅を変えると通り道の本数が変わり、板全体の粒が入れ替わる
        float major = max(abs(n.x), abs(n.y));
        float minor = min(abs(n.x), abs(n.y));
        float span = major + minor;
        precipFootprint = vec3(span, 1.0 / max(minor, EPS), 1.0 / major);
        playerPos.xz = center + (playerPos.xz - center) * span;
        viewPos = playerToView(playerPos);
        vec3 ray = playerPos - gbufferModelViewInverse[3].xyz;
        float depth = dot(ray.xz, n);
        // ライトマップは細粒を増やす列の選択だけに使う。照度と遮りは粒の位置で判定する
        // 灯りの近くでは長い一本の代わりに、短い露光の間に光を返す多数の滴を置く
        const float LAMP_TRAIL_RATIO = 0.35;
        const float LAMP_COVERAGE = 0.9;
        const float LAMP_CHANCE = 0.68;
        bool lit = lmcoord.x > 2.5 / 15.0 && RAIN_LIGHT_STRENGTH > 0.0;
        float trailLength = min(rainTrailLength(), RAIN_STREAK_LENGTH * (lit ? LAMP_TRAIL_RATIO : 1.0));
        float cellHeight = lit ? max(0.115, 2.0 * LAMP_TRAIL_RATIO * RAIN_STREAK_LENGTH) : RAIN_CELL_HEIGHT;
        float slots = lit ? 58.0 * RAIN_STREAK_DENSITY : RAIN_VOLUME * cellHeight / RAIN_CELL_CHANCE;
        // 粒を間引くほど重なって隠れていた筋も見える。夜に見える面積を半分にするには候補を約 1/4 に絞る
        float lampScale = 1.0 - 0.75 * rainNight();
        rainPattern = vec4(ceil(slots * span / major), cellHeight,
                           lit ? LAMP_CHANCE * lampScale : RAIN_CELL_CHANCE, lit ? LAMP_COVERAGE * lampScale : 0.0);
        #ifdef DOF
        // ぼけが隣の通り道にまたがる範囲では、その幅の粒を一つで代表させる。板の中で本数が変わらないよう中心で決める
        float planeDistance = length(cell);
        float blurPx = rainBlurRadius(planeDistance);
        float blur = blurPx * (2.0 * planeDistance / (viewHeight * gbufferProjection[1][1]));
        float lanes = min(rainPattern.x, max(1.0, floor(span / max(4.0 * blur, EPS))));
        // 至近の大きな錯乱円に、別々の位置と照り返しを持つ雨粒の光をまとめると一粒だけが強く光る
        // その範囲では代表粒を一粒分に戻し、奥や小さなぼけでは本数を減らした分を補う
        const vec2 RAIN_ISOLATED_DISTANCE = vec2(1.0, 3.0);
        const vec2 RAIN_ISOLATED_RADIUS = vec2(3.0, 8.0);
        float isolated = (1.0 - smoothstep(RAIN_ISOLATED_DISTANCE.x, RAIN_ISOLATED_DISTANCE.y, planeDistance))
            * smoothstep(RAIN_ISOLATED_RADIUS.x, RAIN_ISOLATED_RADIUS.y, blurPx * REFERENCE_HEIGHT / viewHeight);
        // 灯りの薄い部分を補う係数も、面積で薄めた後に掛けると光の総量を増やすので上限を相殺する
        float represented = mix(rainPattern.x / lanes, 1.0 / (1.0 + rainPattern.w), isolated);
        rainBlurLayout = vec3(blur, represented, rainForegroundDepth());
        rainPattern.x = lanes;
        #endif
        vec2 wind = -precipitationWind() * (trailLength / RAIN_FALL_SPEED);
        float depthSlope = dot(wind, n) / max(depth, 0.05);

        // 板の向きと種は列内で一定。投影速度の分子・分母は線形なので頂点から別々に補間できる
        rainColumnSeed = precipColumnSeed(ivec2(cell) + getCameraBlock().xz);
        #if defined RAIN_WIND_OCCLUSION && defined RAIN_ROOF_COLUMNS
        rainRoofBound = vec3(center, upwindRoofTop(ivec2(cell)));
        #endif
        rainPlane = vec4(across, depthSlope, depth);
        rainFlow = vec3(dot(playerPos.xz - center, across), dot(wind - ray.xz * depthSlope, across),
                        trailLength - ray.y * depthSlope);
        rainPixelOffset = removeTaaJitter(vec2(0.0)) * viewSize();
        rainTrail = vec3(wind.x, trailLength, wind.y);
        rainTrailClip = gbufferProjection * vec4(playerToViewDir(rainTrail), 0.0);
    }
#endif
#if defined RAIN_BANDS && !(RAIN_PARTICLES_MODE == 1 && defined WORLD_OVERWORLD)
    bandDensity = rainBandDensity(playerPos + cameraPosition, 0.0);
#endif
    gl_Position = gl_ProjectionMatrix * vec4(viewPos, 1.0);
    applyTaaJitter(gl_Position);
}
