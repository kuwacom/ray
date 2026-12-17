#ifndef SETTINGS_INTERNAL_GLSL
#define SETTINGS_INTERNAL_GLSL

//@include "/lib/settings/light.glsl"
//@include "/lib/settings/surface.glsl"
//@include "/lib/settings/post.glsl"

// 実絞り・固定絞りでは口径を変えず、ボケの量で作画する時だけ至近の模様より円盤を大きくする
// 露出のカメラモードと固定絞りのプリセットは properties でも判定できる設定値でそろえる
#if DOF_APERTURE_MODE == 0 && (EXPOSURE_MODE < 3 || EXPOSURE_MODE > 6) && LENS_PRESET != 10 && LENS_PRESET != 13 && LENS_PRESET != 19
    #define DOF_CLOSE_FOREGROUND 1
    #if defined DOF && defined DOF_BACKGROUND_TRACE && RAY_VOXEL_FACE_TABLE
        #define DOF_TRACE_ACTIVE 1
    #endif
#endif

// Iris の定数 (設定画面には出さない)
const float ambientOcclusionLevel = 1.0;
const float eyeBrightnessHalflife = 4.0;
const float centerDepthHalflife = 0.6;
// wetnessHalflife / drynessHalflife は書かない。Iris の wetness は使わず、濡れは rainWetness (shaders.properties) が設定 RAIN_WET_HALFLIFE / RAIN_DRY_HALFLIFE で平滑化する
// Iris 1.11 は drynessHalflife を濡れる側に代入するので、乾く側の半減期を const で変えられない
const int noiseTextureResolution = 256;

/*
 * VOXEL_LOD はボクセルの LOD の総スイッチ。OFF は窓の外のボクセルとレイの距離 LOD を 0 にし、本文を VOXEL_FAR_RANGE 0・VOXEL_RAY_LOD_MODE 0 と同じにする
 * 窓の外は影パスが描く地形 (描画距離、最大 32 チャンク = 512 ブロック) の中にしか中身が無いので、512 より上は 512 と同じ本文と大きさにする
 * (1 bit のまま 2048 まで持つと voxelFarImg が 768 MiB になり、毎フレームのクリアも 16 倍になる)
 * shaders.properties からはここの #undef が見えないので、image と SSBO の大きさの条件にも VOXEL_LOD と 512 の上限を書く
 */
#ifndef VOXEL_LOD
    #undef VOXEL_FAR_RANGE
    #define VOXEL_FAR_RANGE 0
    #undef VOXEL_RAY_LOD_MODE
    #define VOXEL_RAY_LOD_MODE 0
#elif VOXEL_FAR_RANGE > 512
    #undef VOXEL_FAR_RANGE
    #define VOXEL_FAR_RANGE 512
#endif

// SHADOW_LOD は影と GI の LOD の総スイッチ。画面ではこれ 1 つで切り替え、個別の切り替えは小画面に置くので、OFF は遠くの小物の省略・影の裏の面の省略・空のレイの粗いセルも外す
#ifndef SHADOW_LOD
    #undef SHADOW_PROP_LOD
    #undef SHADOW_BACK_FACE_LOD
    #undef GI_SKY_COARSE
#endif

// reversed shadow culling の非カリング半径。ボクセル体積の水平半径に合わせる
// shadowDistance がこれより小さいとボクセル化範囲が欠けるので、プロファイルでは常に shadowDistance >= voxelDistance にしている
/*
 * VOXEL_FAR_RANGE: 窓の外のボクセル (lib/light/voxel_far.glsl) の半径まで影パスに全周を描かせる (Iris の SAFE_ZONE の全周の立方体 = voxelDistance)
 * 外の立方体 (shadowDistance) と読み込んだチャンク (描画距離) より外は来ないので、届く半径は 3 つの小さいほう
 * shadowDistanceRenderMul で全周と外を一緒に広げる形も試したが、全周が広がらなかった (原因は未確認)。入れ子の #if にしない (確かめた形のまま)
 * 128 と 192 は細かい窓の水平半径 (VOXEL_VOLUME 2・4 は 128、3 は 192) より小さくしない
 */
#if VOXEL_FAR_RANGE == 128 && (VOXEL_VOLUME == 0 || VOXEL_VOLUME == 1)
    const float voxelDistance = 128.0;
#elif VOXEL_FAR_RANGE == 192 && VOXEL_VOLUME != 3
    const float voxelDistance = 192.0;
#elif VOXEL_FAR_RANGE == 256
    const float voxelDistance = 256.0;
#elif VOXEL_FAR_RANGE == 384
    const float voxelDistance = 384.0;
#elif VOXEL_FAR_RANGE == 512
    const float voxelDistance = 512.0;
#elif VOXEL_VOLUME == 0
    const float voxelDistance = 64.0;
#elif VOXEL_VOLUME == 1
    const float voxelDistance = 96.0;
#elif VOXEL_VOLUME == 2 || VOXEL_VOLUME == 4
    const float voxelDistance = 128.0;
#else
    const float voxelDistance = 192.0;
#endif

// 設定から導出される値 (ここだけで定義し、各モジュールはこれを参照する)
#if VOXEL_VOLUME == 0
    #define VOXEL_SIZE_X 128
    #define VOXEL_SIZE_Y 64
    #define VOXEL_SIZE_Z 128
#elif VOXEL_VOLUME == 1
    #define VOXEL_SIZE_X 192
    #define VOXEL_SIZE_Y 96
    #define VOXEL_SIZE_Z 192
#elif VOXEL_VOLUME == 2
    #define VOXEL_SIZE_X 256
    #define VOXEL_SIZE_Y 128
    #define VOXEL_SIZE_Z 256
#elif VOXEL_VOLUME == 4
    #define VOXEL_SIZE_X 256
    #define VOXEL_SIZE_Y 256
    #define VOXEL_SIZE_Z 256
#else
    #define VOXEL_SIZE_X 384
    #define VOXEL_SIZE_Y 128
    #define VOXEL_SIZE_Z 384
#endif

// ENTITY_LIGHTS は個別スイッチの総スイッチ。外れていれば個別スイッチも全部無効にする
#ifndef ENTITY_LIGHTS
    #undef ITEM_LIGHTS
    #undef PROJECTILE_LIGHTS
    #undef BURNING_ENTITY_LIGHTS
    #undef GLOWING_ENTITY_LIGHTS
    #undef CHARGED_CREEPER_LIGHT
#endif

// 反射体の反射光は GI のパス (deferred10) の出力に足すので、GI と AO が両方 0 でパスが止まる時は無効にする
#if GI_MODE == 0 && AO_MODE == 0
    #undef REFLECTOR_LIGHT
#endif
#ifndef REFLECTOR_LIGHT
    #undef REFLECTOR_SUN
    #undef REFLECTOR_BLOCKLIGHT
    #undef REFLECTOR_ENTITY_SHADOWS
    #undef REFLECTOR_BOUNCE
    #undef REFLECTOR_REREFLECT
    #undef REFLECTOR_FOG
    #undef REFLECTOR_WATER_FOG
#endif
// 再反射は太陽・月の経路だけ
#ifndef REFLECTOR_SUN
    #undef REFLECTOR_REREFLECT
#endif
#if (!defined REFLECTOR_SUN && (!defined REFLECTOR_BLOCKLIGHT || REFLECTOR_CAUSTIC_LIGHTS == 0)) || !defined WATER_WAVES
    #undef WATER_REFLECT_LIGHT
#endif

/*
 * 望遠鏡のレンズ (LENS_PRESET 19、lib/post/telescope.glsl)。鏡と直線投影の無収差の光学で、像の広がりは瞳の回折だけにする。
 * レンズの面の反射・羽根の光条・汚れ・収差・周辺減光は外す (設定の値はほかのレンズのために残す)
 * 値付きにして Iris のブール設定として拾われないようにする
 */
#if LENS_PRESET == 19
    #define LENS_TELESCOPE 1
    #undef LENS_FLARE
    #undef LENS_GHOSTS
    #undef LENS_SCREEN_FLARE
    #undef LENS_STARBURST
    #undef LENS_HALO
    #undef LENS_DIRT
    #undef LENS_VEILING_GLARE
    #undef LENS_DISTORTION
    #undef LENS_CHROMATIC
    #undef LENS_AXIAL_CA
    #undef LENS_SOFT_FOCUS
    #undef LENS_SWIRL
    #undef LENS_OPTICAL_VIGNETTING
    #undef LENS_HALATION
    #undef VIGNETTE
    #define VIGNETTE 0.0
#endif

// 手持ち光源が OFF ならレイ・影も無効
#ifndef HAND_LIGHT
    #undef HAND_LIGHT_RAYS
    #undef HAND_LIGHT_SS_SHADOWS
#endif

// ANALOG はアナログの段の総スイッチ。外れていれば効果ごとのスイッチも全部無効にする
#ifndef ANALOG
    #undef ANALOG_SMEAR
    #undef ANALOG_CHROMA
    #undef ANALOG_RESOLUTION
    #undef ANALOG_SHARPEN
    #undef ANALOG_INTERLACE
    #undef ANALOG_NOISE
    #undef ANALOG_BLOCK
    #undef ANALOG_MOSQUITO
    #undef ANALOG_DROPOUT
    #undef ANALOG_KNEE
    #undef ANALOG_BLOOMING
#endif

// ANALOG_NOISE はセンサーのノイズ 5 種 (ショット・暗部・色・固定パターン・ホットピクセル) の総スイッチ
#ifndef ANALOG_NOISE
    #undef ANALOG_SHOT_NOISE
    #undef ANALOG_DARK_NOISE
    #undef ANALOG_CHROMA_NOISE
    #undef ANALOG_FPN
    #undef ANALOG_HOT_PIXELS
#endif

// 三角形方式のエンティティ遮蔽 (lib/light/entity_tri.glsl)。遮蔽が両方 OFF なら三角形も書かない
// 値付きにして Iris のブール設定として拾われないようにする
#if LIGHT_OCCLUSION_MODE == 1 && (defined LIGHT_ENTITY_OCCLUSION || defined LIGHT_PLAYER_OCCLUSION)
    #define ENTITY_TRI_OCCLUSION 1
#endif

// 画面に映る GI の当たりの直接光を deferred2 の結果から引く (lib/surface/lighting.glsl)。光源の影 (deferred2) と、当たりで光源を数える GI の方式が要る
#if defined GI_HIT_REUSE && defined LIGHT_SHADOWS && GI_MODE >= 2
    #define GI_HIT_DIRECT_REUSE 1
#endif

/*
 * 空の光をバニラのスカイライトでなくボクセルのレイだけで決める (GI_VANILLA_SKYLIGHT が OFF、lib/surface/gi.glsl)
 * レイを張る deferred10 が動く時 (GI か AO が有効) の、スカイライトのあるディメンション (オーバーワールド。lib/common/dimension.glsl の
 * HAS_SKYLIGHT と同じ条件。設定の入口に dimension.glsl の読み込みを足さないよう、ここでは WORLD_* で書く) だけ。値付きにして Iris のブール設定として拾われないようにする
 */
#if !defined GI_VANILLA_SKYLIGHT && !defined WORLD_NETHER && !defined WORLD_END && (GI_MODE > 0 || AO_MODE > 0)
    #define GI_RAY_SKY 1
#endif

#if defined TRANSLUCENT_BLOCK_REFRACTION_TRACE && TRANSLUCENT_BLOCK_REFRACTION_MODE >= 1 && TRANSLUCENT_BLOCK_MATERIAL == 2 && RAY_WATER_SHAPE_FACES && VOXEL_VOLUME > 0
    #define RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE 1
#endif

#if GLASS_SMOOTH_FRAME >= 2 && TRANSLUCENT_BLOCK_MATERIAL > 0 && TRANSLUCENT_BLOCK_REFRACTION_MODE > 0 && VOXEL_VOLUME > 0
    #define RAY_GLASS_FRAME_REFRACTION 1
    #if defined RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE && DEBUG_VIEW != 16
        #define RAY_GLASS_FRAME_SHARED 1
    #endif
#endif

#if GLASS_REFLECTANCE_PRESET == 0
    #define RAY_GLASS_R_CLEAR GLASS_REFLECTANCE_C_CLEAR
    #define RAY_GLASS_R_TINTED GLASS_REFLECTANCE_C_TINTED
    #define RAY_GLASS_R_WHITE GLASS_REFLECTANCE_C_WHITE
    #define RAY_GLASS_R_ORANGE GLASS_REFLECTANCE_C_ORANGE
    #define RAY_GLASS_R_MAGENTA GLASS_REFLECTANCE_C_MAGENTA
    #define RAY_GLASS_R_LIGHT_BLUE GLASS_REFLECTANCE_C_LIGHT_BLUE
    #define RAY_GLASS_R_YELLOW GLASS_REFLECTANCE_C_YELLOW
    #define RAY_GLASS_R_LIME GLASS_REFLECTANCE_C_LIME
    #define RAY_GLASS_R_PINK GLASS_REFLECTANCE_C_PINK
    #define RAY_GLASS_R_GRAY GLASS_REFLECTANCE_C_GRAY
    #define RAY_GLASS_R_LIGHT_GRAY GLASS_REFLECTANCE_C_LIGHT_GRAY
    #define RAY_GLASS_R_CYAN GLASS_REFLECTANCE_C_CYAN
    #define RAY_GLASS_R_PURPLE GLASS_REFLECTANCE_C_PURPLE
    #define RAY_GLASS_R_BLUE GLASS_REFLECTANCE_C_BLUE
    #define RAY_GLASS_R_BROWN GLASS_REFLECTANCE_C_BROWN
    #define RAY_GLASS_R_GREEN GLASS_REFLECTANCE_C_GREEN
    #define RAY_GLASS_R_RED GLASS_REFLECTANCE_C_RED
    #define RAY_GLASS_R_BLACK GLASS_REFLECTANCE_C_BLACK
#else
    #if GLASS_REFLECTANCE_PRESET == 2
        #define RAY_GLASS_R_CLEAR 8
        #define RAY_GLASS_R_TINTED 30
        #define RAY_GLASS_R_STAINED 15
    #elif GLASS_REFLECTANCE_PRESET == 3
        #define RAY_GLASS_R_CLEAR 4
        #define RAY_GLASS_R_TINTED 100
        #define RAY_GLASS_R_STAINED 50
    #elif GLASS_REFLECTANCE_PRESET == 4
        #define RAY_GLASS_R_CLEAR 100
        #define RAY_GLASS_R_TINTED 100
        #define RAY_GLASS_R_STAINED 100
    #else
        #define RAY_GLASS_R_CLEAR 4
        #define RAY_GLASS_R_TINTED 4
        #define RAY_GLASS_R_STAINED 4
    #endif
    #define RAY_GLASS_R_WHITE RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_ORANGE RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_MAGENTA RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_LIGHT_BLUE RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_YELLOW RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_LIME RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_PINK RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_GRAY RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_LIGHT_GRAY RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_CYAN RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_PURPLE RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_BLUE RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_BROWN RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_GREEN RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_RED RAY_GLASS_R_STAINED
    #define RAY_GLASS_R_BLACK RAY_GLASS_R_STAINED
#endif

#if TRANSLUCENT_BLOCK_MATERIAL > 0 && (RAY_GLASS_R_CLEAR != 4 || RAY_GLASS_R_TINTED != 4 || RAY_GLASS_R_WHITE != 4 || RAY_GLASS_R_ORANGE != 4 || RAY_GLASS_R_MAGENTA != 4 || RAY_GLASS_R_LIGHT_BLUE != 4 || RAY_GLASS_R_YELLOW != 4 || RAY_GLASS_R_LIME != 4 || RAY_GLASS_R_PINK != 4 || RAY_GLASS_R_GRAY != 4 || RAY_GLASS_R_LIGHT_GRAY != 4 || RAY_GLASS_R_CYAN != 4 || RAY_GLASS_R_PURPLE != 4 || RAY_GLASS_R_BLUE != 4 || RAY_GLASS_R_BROWN != 4 || RAY_GLASS_R_GREEN != 4 || RAY_GLASS_R_RED != 4 || RAY_GLASS_R_BLACK != 4)
    #define RAY_GLASS_COAT_ACTIVE 1
#endif

// ネザーは天体の照度が常に 0 (prepare1) で、きらめきは天体の照り返しにしか掛からないので求めない
#if defined RAY_GLASS_COAT_ACTIVE && defined WATER_GLITTER && !defined WORLD_NETHER
    #define RAY_WATER_GLINT_SPLIT 1
#endif

#ifdef RAY_GLASS_COAT_ACTIVE
    #if RAY_GLASS_R_CLEAR == 100 || RAY_GLASS_R_TINTED == 100 || RAY_GLASS_R_WHITE == 100 || RAY_GLASS_R_ORANGE == 100 || RAY_GLASS_R_MAGENTA == 100 || RAY_GLASS_R_LIGHT_BLUE == 100 || RAY_GLASS_R_YELLOW == 100 || RAY_GLASS_R_LIME == 100 || RAY_GLASS_R_PINK == 100 || RAY_GLASS_R_GRAY == 100 || RAY_GLASS_R_LIGHT_GRAY == 100 || RAY_GLASS_R_CYAN == 100 || RAY_GLASS_R_PURPLE == 100 || RAY_GLASS_R_BLUE == 100 || RAY_GLASS_R_BROWN == 100 || RAY_GLASS_R_GREEN == 100 || RAY_GLASS_R_RED == 100 || RAY_GLASS_R_BLACK == 100
        #define RAY_GLASS_ANY_MIRROR 1
    #endif
    #if RAY_GLASS_R_CLEAR == 100 && RAY_GLASS_R_WHITE == 100 && RAY_GLASS_R_ORANGE == 100 && RAY_GLASS_R_MAGENTA == 100 && RAY_GLASS_R_LIGHT_BLUE == 100 && RAY_GLASS_R_YELLOW == 100 && RAY_GLASS_R_LIME == 100 && RAY_GLASS_R_PINK == 100 && RAY_GLASS_R_GRAY == 100 && RAY_GLASS_R_LIGHT_GRAY == 100 && RAY_GLASS_R_CYAN == 100 && RAY_GLASS_R_PURPLE == 100 && RAY_GLASS_R_BLUE == 100 && RAY_GLASS_R_BROWN == 100 && RAY_GLASS_R_GREEN == 100 && RAY_GLASS_R_RED == 100 && RAY_GLASS_R_BLACK == 100
        // 遮光ガラスは光子を通さない。氷を対象にする設定だけはパスを残す
        #if TRANSLUCENT_BLOCK_REFRACTION_MODE < 2 || !defined TRANSLUCENT_BLOCK_CAUSTIC_CLEAR
            #define RAY_GLASS_CAUSTIC_ALL_MIRROR 1
        #endif
        #if RAY_GLASS_R_TINTED == 100
            #define RAY_GLASS_ALL_MIRROR 1
        #endif
    #endif
#endif

#if defined WATER_OFFSCREEN_GI && GI_MODE == 3 && WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
    #define RAY_WATER_OFFSCREEN_GI 1
    #if WATER_OFFSCREEN_GI_QUALITY == 1
        #define RAY_WATER_OFFSCREEN_GI_RESOLVE 1
    #endif
#endif

#if defined GI_ENTITY_OCCLUSION && (defined LIGHT_ENTITY_OCCLUSION || defined LIGHT_PLAYER_OCCLUSION) && (GI_MODE > 0 || defined GI_RAY_SKY || (AO_MODE > 0 && defined REFLECTOR_LIGHT && defined REFLECTOR_BOUNCE && REFLECTOR_BOUNCES > 0))
    #define GI_ENTITY_OCCLUSION_ACTIVE 1
#endif

/*
 * GI_MODE 3 の空のレイの、照り返しが届く距離 (gi_raw.csh の VOXEL_GI_DISTANCE) より先を粗いセルで辿る (GI_SKY_COARSE、lib/light/trace.glsl traceVoxelSkyCoarse)
 * 細かい窓の中は LOD の段 2 の印 (lib/light/voxel_lod.glsl) を使うので、VOXEL_RAY_LOD_MODE が 2 でなくても floodfill.csh が段 2 の印を作る
 */
#if defined GI_RAY_SKY && GI_MODE == 3 && defined GI_SKY_COARSE
    #if VOXEL_RAY_LOD_MODE > 0 || VOXEL_FAR_RANGE > 0
        #if GI_SKY_RAY_DISTANCE > VOXEL_RAY_LOD_GI_DISTANCE
            #define GI_SKY_RAY_COARSE 1
        #endif
    #elif GI_SKY_RAY_DISTANCE > 32
        #define GI_SKY_RAY_COARSE 1
    #endif
#endif

/*
 * 空のレイの先を列の高さ場で受ける (GI_SKY_HEIGHTFIELD、lib/light/sky_height.glsl)。高さ場は窓の外のボクセルから作るので VOXEL_FAR_RANGE が要る
 * 作る deferred_b を止める条件 (tools/gen_wrappers.py の DISABLED) もこれと同じにする
 */
#if defined GI_RAY_SKY && VOXEL_FAR_RANGE > 0 && defined GI_SKY_HEIGHTFIELD
    #define GI_SKY_HEIGHT 1
#endif

// 光源の明るさを現実の比にする (lib/common/constants.glsl)。カメラの露出 (3 = M、4〜6 = P・A・S) の時だけ効かせる
#if EXPOSURE_MODE >= 3 && defined EXPOSURE_PHYSICAL_LIGHT
    #define PHYSICAL_LIGHT_ACTIVE 1
#endif

/*
 * HDR のバッファを露出に近い倍率を掛けて持つ (lib/common/pre_exposure.glsl)。現実の光の比は暗い所を fp16 の非正規化数まで下げ、
 * 高い感度・長い SS で持ち上げると刻みが段になるので、その時だけ効かせる
 */
#ifdef PHYSICAL_LIGHT_ACTIVE
    #define PRE_EXPOSURE_ACTIVE 1
#endif

// 水に入った自分を、屈折した視線を自分の三角形に当てて描く (water_trace.fsh)。自分の三角形と水の屈折の両方が要る
#if defined ENTITY_TRI_OCCLUSION && defined LIGHT_PLAYER_OCCLUSION && WATER_REFRACTION >= 1
    #define WATER_SELF_REFRACTION 1
#endif

#if defined WATER_REFRACTION_ENTITIES && defined ENTITY_TRI_OCCLUSION && defined LIGHT_ENTITY_OCCLUSION && WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
    #define RAY_WATER_ENTITY_REFRACTION 1
#endif

// DEBUG_VIEW 12 で、光源の影のレイが辿ったセルの数を deferred1 が出す (program/light/block_light_trace.csh)
#if DEBUG_VIEW == 12 && VOXEL_FAR_RANGE == 0
    #define VOXEL_RAY_STEP_DEBUG 1
#endif

#endif
