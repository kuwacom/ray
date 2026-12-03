/*
 * フォグ (sky モジュール)
 * 3 つの層を同じパラメータから作る
 *   1. 空中遠近 (aerial perspective): 遠景が空の色 (SkyView LUT) に溶ける。空との境目が必ず一致する
 *   2. 高さフォグ: もや (海面からの指数減衰, Kappa / Nostalgia の 2 成分モデル) + 地表の霧 (FOG_MIST, 3D ノイズ)
 *      VL ON なら composite1_a が影マップ空間でマーチ、OFF なら解析積分 (指数高さフォグの閉形式)
 *   3. 描画距離端のフォグ: 地形の端を空へ溶かす
 * 景色の成分 (もやと空中遠近) は、遠景が同じ方位の地平線の空の色へ収束するように内散乱を空の色から作り、
 * 描画距離 R の端で光学的深さが FOG_EDGE_DEPTH になるよう距離を d (1 + d / D) に写して縮める (手前の霞み方は R によらない)。
 * 地表の霧は縮めない (霧の中の距離は本当の距離で見える)
 * 不透明・半透明の大半は composite1_a / composite19 (sky のパス) でまとめて掛ける
 * 前方シェーディングのパーティクル・雨もまとめ掛けに含まれる (個別のフォグは掛けない)
 */
#ifndef SKY_FOG_GLSL
#define SKY_FOG_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/color.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/look_presets.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/noise.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/sky/atmosphere.glsl"
//@include "/lib/sky/sh.glsl"
//@include "/lib/sky/sky_color.glsl"
//@include "/lib/buffers/frame_data.glsl"

//@include "/lib/sky/fog_template.glsl"
//@include "/lib/sky/climate.glsl"
//@include "/lib/sky/fog_styles.glsl"

/*
 * もや: 上端のある混合層 (上端は FOG_T_HAZE_TOP、ロジスティックで柔らかく) + 上に残る薄いもや (FOG_HAZE_FREE_SHARE)
 * 上端は朝と夜に低く、昼に雲底の 3/4 まで上がる (現実の混合層は朝夜 100-500 m、昼 1-2 km で積雲の雲底とほぼ同じ)
 */
const float FOG_HAZE_DENSITY = 5.0e-4;   // 晴れた昼の海面のもやの消散係数 (1/ブロック, 視程 約 8 km 相当)
const float FOG_HAZE_FREE_SHARE = 0.1;   // 上端より上に残る薄いもやの割合
// 時間帯の倍率 (夜明け前・朝・夕・夜) はスタイルごと (fog_styles.glsl)
// 上端の高さ (昼の厚みに対する割合)
const float FOG_HAZE_TOP_MORNING = 0.5;
const float FOG_HAZE_TOP_EVENING = 0.75;
const float FOG_HAZE_TOP_NIGHT = 0.5;
// 太陽が低い (朝夕) とみなす高さ (sin 15 度) と、夜とみなす高さ (sin -12 度)
const float FOG_LOW_SUN_Y = 0.26;
const float FOG_NIGHT_SUN_Y = -0.21;
// 雨・雪のもやの倍率。5 では雨の中景 (50-150 ブロック) の地形が白いもやに埋もれ、空の重さに対して地上だけ明るく白っぽく見えた
const float FOG_HAZE_RAIN = 1.6;
const float FOG_HAZE_SNOW = 2.5;
const float FOG_CAVE_DENSITY = 2.5;      // 海面より深い所 (洞窟) の空気の濁りの倍率
const float FOG_CAVE_DEPTH = 32.0;       // 海面からこの深さで洞窟の倍率に達する
/*
 * 中くらいの高さの霧の層 (霧の土手): 上下の面のある帯。濃さ FOG_LAYER_SIGMA (x 設定の FOG_LAYER_DENSITY) に、時間帯で変わる雲量の割合だけ
 * FOG_LAYER_SCALE ブロックの大きさの塊が浮かぶ。光学的深さ 0.3-1.5 で光芒が最もよく見える
 */
const float FOG_LAYER_SIGMA = 4.0e-3;
const float FOG_LAYER_SCALE = 450.0;
const float FOG_LAYER_DRIFT = 0.6;       // 塊の流れる速さ (ブロック/秒)
// 時間帯ごとの雲量 (朝 / 昼 / 夕 / 夜 / 雨)
const float FOG_LAYER_COVER_MORNING = 0.4;
const float FOG_LAYER_COVER_NOON = 0.15;
const float FOG_LAYER_COVER_EVENING = 0.3;
const float FOG_LAYER_COVER_NIGHT = 0.3;
const float FOG_LAYER_COVER_RAIN = 0.7;
// 塊の縁の柔らかさ (雲量の閾値の幅)
const float FOG_LAYER_EDGE = 0.18;
/*
 * 山の霧 (上昇霧、FOG_MOUNTAIN): 湿った空気が斜面を上がって雲底の少し下で凝結する帯。雲底 (CLOUD_BASE) から
 * FOG_MOUNTAIN_DEPTH ブロック下までに出て、斜面と山頂を包む。霧の層と同じ塊のノイズを読み、雲量だけ変える
 * 湿った日 (湿度 FOG_MOUNTAIN_HUMID_START から) と雨で出る。昼も消えない
 */
const float FOG_MOUNTAIN_SIGMA = 1.2e-2;
const float FOG_MOUNTAIN_HUMID_START = 0.7;
const float FOG_MOUNTAIN_HUMID_FULL = 0.95;
const float FOG_MOUNTAIN_NOON_SHARE = 0.3;  // 雨の無い日の太陽の高い間の割合
const float FOG_MOUNTAIN_COVER_MIN = 0.35;
const float FOG_MOUNTAIN_COVER_MAX = 0.9;
/*
 * 天候の霧 (FOG_WEATHER): 雷雨のもやの増し分 (thunderStrength 1 で)、雨が止んだ後に地面の近くに残る霧の濃さ
 * (地表の霧の FOG_GROUND_* と同じ単位。rainWetness が残る間)
 */
const float FOG_HAZE_THUNDER = 0.5;
const float FOG_GROUND_AFTER_RAIN = 8.0e-3;
/*
 * 地表の霧 (放射霧・谷霧・朝の雲海): 海面から FOG_T_GROUND_TOP までに溜まる。夜に増え、明け方に最大、日の出から約 2 時間 (sunAngle 0.08) で消える
 * 晴れて湿った日ほど濃い (日替わりの湿度)
 * 明け方の濃さ: 上から見下ろして雲海になるには板の縦の光学的厚さが 1 前後要る (現実の 100-200 m の放射霧で視程 数百 m)。
 * 6e-3 では縦に 0.1 も無く、見下ろすと谷が薄く白むだけだった
 */
const float FOG_GROUND_DAWN = 2.5e-2;
const float FOG_GROUND_EVENING = 2.0e-3;
const float FOG_GROUND_NIGHT = 1.0e-2;
const float FOG_GROUND_RAIN = 3.0e-3;
const float FOG_GROUND_BURN_OFF = 0.08;  // 日の出からこの sunAngle で消える
// 3D ノイズの濃淡で薄い所が抜けるので、ノイズの閾値を超えた所の濃さはこの倍率にする (平均で上の値に近くなる)
const float FOG_GROUND_PEAK = 2.0;
/*
 * ノイズの濃淡を含めた地表の霧の平均の割合 (解析積分で使う)
 * 3D ノイズの閾値の下げ幅 (塊の芯 0.2、縁 -0.1) での平均を数値で求めた値 (芯 0.82、縁 0.15) の中ほど
 */
const float FOG_GROUND_NOISE_MEAN = 0.55;
/*
 * 霧の塊 (雲海のむら): 2D の値ノイズを雲量で切った被覆 (0..1、平均はほぼ雲量) に FOG_GROUND_PATCH_GAIN を掛ける
 * 塊の芯は 3D ノイズの閾値を下げて埋め、縁と上の方はちぎれる (綿のような塊と、地面や木の透ける隙間)
 * FOG_GROUND_PATCH_SCALE: 塊の大きさ (ブロック), FOG_GROUND_PATCH_DRIFT: 流れる速さ (ブロック/秒)
 * FOG_GROUND_TOP_SWELL: 塊ごとに上端を上下させる幅 (上端の柔らかさに対する倍率。霧の海の上面をうねらせる)
 * FOG_GROUND_ERODE_CORE / EDGE: 3D ノイズの閾値の下げ幅 (塊の芯 / 縁)
 */
const float FOG_GROUND_PATCH_SCALE = 110.0;
const float FOG_GROUND_PATCH_DRIFT = 0.25;
const float FOG_GROUND_PATCH_EDGE = 0.22;
const float FOG_GROUND_PATCH_GAIN = 1.4;
const float FOG_GROUND_TOP_SWELL = 1.5;
const float FOG_GROUND_ERODE_CORE = 0.2;
const float FOG_GROUND_ERODE_EDGE = -0.1;
// 地表の霧の塊のノイズの層 (fogSheetPatch。板ごとに変えて模様を重ねない)
const float FOG_MIST_PATCH_SEED = 2.5;
/*
 * 雲海 (FOG_SEA): 晴れて風の弱い朝に、逆転層の高さ (FOG_T_SEA_TOP) まで谷と低地を埋める厚い霧。地表の霧と同じ板の関数で、
 * 上面が平らで (底に溜まる尺度が長い)、塊が大きく芯が詰まり、出る日が限られる (FOG_SEA_FREQUENCY)
 * FOG_SEA_SIGMA: 明け方の濃い所の消散係数 (塊の芯の視程 約 55 ブロック)。上から見下ろして面に見えるよう、板の縦の光学的厚さを 1 前後にする
 * 夜の後半に育ち (FOG_SEA_BUILD_START から明け方まで)、日の出から FOG_SEA_BURN_OFF (sunAngle) で消える。地表の霧より遅い
 */
const float FOG_SEA_SIGMA = 5.0e-2;
const float FOG_SEA_BUILD_START = 0.65;
const float FOG_SEA_BUILD_FULL = 0.95;
const float FOG_SEA_BURN_OFF = 0.14;
const float FOG_SEA_PATCH_SCALE = 260.0;
const float FOG_SEA_PATCH_SEED = 6.5;
const float FOG_SEA_ERODE_CORE = 0.3;
// 塊の雲量 (育ち切った時 / 消える間際)
const float FOG_SEA_COVER_FULL = 0.85;
const float FOG_SEA_COVER_BURN = 0.35;
// 底に溜まる重みの尺度 (上端までの高さに対する倍率)。地表の霧 (0.6) より長く、上面まで濃さを保つ
const float FOG_SEA_SCALE_SHARE = 1.5;
// 日替わりの上端の上下の幅 (海面から上端までの高さに対する割合)
const float FOG_SEA_TOP_DAY_SPAN = 0.4;
// 雲海の日の判定のぼかし (日の判定の値の幅)。日の変わり目に急に現れない
const float FOG_SEA_DAY_EDGE = 0.05;
// 霧の塊の雲量 (明け方 / 消える間際 / 夜)。日の出の後は一様に薄まるのではなく、塊がちぎれて減りながら消える
const float FOG_GROUND_COVER_DAWN = 0.7;
const float FOG_GROUND_COVER_BURN = 0.2;
const float FOG_GROUND_COVER_NIGHT = 0.5;
/*
 * 明け方の上端の上がり幅 (テンプレートの海面から上端までの厚みに対する倍率) と、夜のうちの割合
 * 雲海の上面は逆転層の高さで平ら。テンプレートの上端 (バニラ y 71) のままでは川と海の上にしか溜まらず、
 * 高い所から見下ろしても平地や谷の大半が霧の上に出た
 */
const float FOG_GROUND_TOP_DAWN_RISE = 1.5;
const float FOG_GROUND_TOP_NIGHT_RISE = 0.5;
// 夕方の地表の霧が出始める太陽の高さ (sin 6 度)。放射霧は日没の後にできるので、夕日の当たる時間には出さない
const float FOG_GROUND_EVENING_SUN_Y = 0.1;
/*
 * 地表の霧の高さの重み: 海面で 1、上端までの高さの FOG_GROUND_SCALE_SHARE 倍で 1/e に薄れる
 * 冷えた空気は底に溜まるので、板のように一様ではなく谷底ほど濃くする (上から見ると上面の柔らかい霧の海)
 */
const float FOG_GROUND_SCALE_SHARE = 0.6;
/*
 * 地表の霧の手前を抜く距離 (ブロック、FOG_NEAR_CLEAR)。0 から線形に立ち上げる
 * 霧の中に立つと、数ブロック先のブロックまで霧の色で覆われ (朝夕は前方散乱で太陽の色に光る)、手前の物の色が消えた
 * 0 の時に割らないよう下限を置く
 */
#define FOG_GROUND_NEAR_CLEAR max(optFogNearClear, 1e-3)
// 視程の定義 (Koschmieder、物が背景に対して 2% まで霞む距離): σ = FOG_VISIBILITY_CONTRAST / 視程
const float FOG_VISIBILITY_CONTRAST = 3.912;
/*
 * 霧 (地表の霧と霧の層) の自己遮蔽: 点から太陽の方向へ霧の上までの光学的深さで直射を減らす
 * 低い太陽の光は霧の中を長く通って消えるので、霧の上面だけが朝日に光り、中は空の光の灰色になる (雲海の見え方)
 * FOG_DROPLET_SUN_MIN_Y: 光の道のりの上限 (霧の上端までの高さ / この値)。地平線の太陽で無限にしない
 */
const float FOG_DROPLET_SUN_MIN_Y = 0.03;
/*
 * 低い太陽の光が霧の中を通る道のりの上限 (ブロック。霧の塊の大きさの半分)
 * 横に無限の板として扱うと、日の出の後の林の中の霧が直射をほとんど受けず、光芒が出なかった
 */
const float FOG_DROPLET_SUN_MAX_PATH = 0.5 * FOG_GROUND_PATCH_SCALE;
/*
 * 霧の多重散乱 (オクターブ近似, Wrenninge 2013): J = 直達 + f Σ c^i exp(-a^i τ_sun) HG(g_eff b^i)
 * 直達だけでは霧の上面より下が空の光だけの灰色になり、実物の白く光る霧にならない。係数は水平に無限の一様な板の
 * モンテカルロの参照解 (霧粒の位相、太陽だけ、底は黒) への当てはめ
 * f = (1 - exp(-k1 H)) (1 - 0.5 exp(-k2 depth)): 薄い板と上面の近くで多重散乱を過大にしない (H = 板の縦の光学的厚さ、depth = 上端までの縦の光学的深さ)
 * FOG_MS_OCTAVES: 直達を含む項の数 (設定の FOG_MULTISCATTER、1〜4)。誤差の二乗平均平方根は 2 項で 0.83 段、3 項で 0.73 段、4 項で 0.70 段、
 * 1 項 (直達だけ) は 7.9 段で濃い霧が暗い
 */
#define FOG_MS_OCTAVES FOG_MULTISCATTER
/*
 * 霧の中の空の光の減り方: 点から上端までの縦の光学的深さ τ で exp(-FOG_SKY_DIFFUSE_PATH (1 - g) τ)
 * 拡散光の平均の道のりの倍率 (1.66) と、前方散乱で光が奥へ進む分の相似変換 (1 - g)。濃い板の底ほど空の光が届かず暗い
 */
const float FOG_SKY_DIFFUSE_PATH = 1.66;
const float FOG_MS_G_EFF = 0.655;  // 霧粒の位相の平均 cos (参照解の値)
/*
 * 多重散乱の項に入る光の彩度の落とし方 (0 で太陽の色のまま、1 で無彩色)。係数 (c, a, b) は参照解のままにして色だけを変える
 * 多重散乱の光は粒の間を何度も通った拡散光なので、直達の項 (太陽の周りの金色) より白に寄せる
 * 低い太陽の橙をそのまま入れると、霧の中の色が実写 (R/B 1.0-1.4) より暖かい 1.7 まで寄った
 */
const float FOG_MS_SUN_DESAT = 0.5;
#if FOG_MS_OCTAVES >= 4
    const float FOG_MS_A = 0.361;
    const float FOG_MS_B = 0.382;
    const float FOG_MS_C = 0.739;
    const float FOG_MS_K1 = 1.006;
    const float FOG_MS_K2 = 0.854;
#elif FOG_MS_OCTAVES >= 3
    const float FOG_MS_A = 0.239;
    const float FOG_MS_B = 0.283;
    const float FOG_MS_C = 0.832;
    const float FOG_MS_K1 = 1.092;
    const float FOG_MS_K2 = 0.746;
#else
    const float FOG_MS_A = 0.067;
    const float FOG_MS_B = 0.103;
    const float FOG_MS_C = 1.0;
    const float FOG_MS_K1 = 1.99;
    const float FOG_MS_K2 = 0.93;
#endif
const vec3 FOG_HAZE_TINT = vec3(0.88, 0.94, 1.0); // もやの散乱色 (わずかにレイリー寄りの青)
const float FOG_ALBEDO = 0.95;
// 空中遠近を実際の大気の何倍の濃さで掛けるか (描画距離は数百ブロックしかないので誇張する)
const float AERIAL_PERSPECTIVE_SCALE = 10.0;
const float AERIAL_PERSPECTIVE_RAIN = 1.5;
// 洞窟の中の空中遠近の濃さの倍率 (遠い洞窟の壁が霞みすぎないように)
const float AERIAL_OUTDOOR_MIN = 0.2;
const float FOG_CAVE_EXTINCTION = 8e-4;
const vec3 FOG_CAVE_RADIANCE = vec3(0.25 * MIN_AMBIENT);
const vec2 FOG_EXIT_RISE = vec2(8.0, 24.0); // 穴の上に出るまでの高さ (ブロック)
const vec2 FOG_EXIT_SLOPE = vec2(0.18, 0.60); // 真上の明るい列を横切るだけの視線を除く
// 描画距離に対する割合。端の霞みは景色の成分の写像 (FOG_EDGE_DEPTH) が作り、その先は虚空 (skyBelowHorizon) が同じ式で続けるので、
// 端のフォグは地形の切れ目を隠すだけにする
const float BORDER_FOG_START = 0.95;

float fogCameraOutdoor() {
#ifdef HAS_SKY
    return min(1.0 - getCaveFactor(), frameData.skyParams[2].a);
#else
    return 1.0;
#endif
}

// 洞窟から出口の向こうにある、明るい高所の地形を見る視線は屋外に戻す
float fogPathOutdoor(vec3 dir, float dist, float surfaceSkyLm, float cameraOutdoor) {
    float rise = dir.y * dist;
    float exitWeight = smoothstep(FOG_EXIT_RISE.x, FOG_EXIT_RISE.y, rise)
                     * smoothstep(FOG_EXIT_SLOPE.x, FOG_EXIT_SLOPE.y, dir.y) * sqr(surfaceSkyLm);
    return mix(cameraOutdoor, 1.0, exitWeight);
}

float fogCaveExtinction(float outdoor) { return FOG_CAVE_EXTINCTION * LOOK_FOG_DENSITY * (1.0 - outdoor); }

/*
 * 景色の成分の距離の写像 d (1 + (d / D)^2)
 * 手前から描画距離の中ほどまではほぼ本当の距離のまま霞み、端に近づくほど強く縮めて、描画距離の外の遠景の霞みを端の手前に入れる。
 * d (1 + d / D) では D が描画距離の 1/4 ほどになり、高い所から見下ろす中景 (描画距離の半分前後) まで白く霞んだ
 * FOG_EDGE_DEPTH: 晴れた昼に y FOG_SCENIC_REF_Y から水平に見た描画距離の端の光学的深さ。尾根の重なりが読める濃さ
 * scenicSigma0: その高さの景色の成分の消散 (もや + 空中遠近の緑)。D はこれと R から決める
 */
#define FOG_EDGE_DEPTH FS_EDGE
const float FOG_SCENIC_REF_Y = 70.0;
const float BLOCKS_TO_KM = 1e-3;
const float FOG_GROUND_FADE_FAR = 24.0;  // 海面からこの深さ (ブロック) で地表の霧が 0 になり、FOG_GROUND_FADE_NEAR で 1 になる
const float FOG_GROUND_FADE_NEAR = 4.0;
const float FOG_FLAT_SPAN = 0.05;      // 区間がこれより短いなら中点の値で代用する (ブロック)
// (R / D)^2 の上限。短い描画距離で中景まで急に霞まないように
const float FOG_SCENIC_MAX_STRETCH = 20.0;
// 遠景の空の色のうち、太陽の単散乱とみなして影で引いてよい割合の上限 (残りは多重散乱と空の光)
const float FOG_HAZE_SUN_SHARE = 0.8;
// 影の中のもやに残す空の色の割合の下限
const float FOG_HAZE_SHADOW_FLOOR = 0.1;
// 影の中のもやの明るさの上限 (等方に入る空の光に対する倍率)。夕方は太陽から離れた方位の影の中の値はこれより小さく、太陽の周りだけで効く
const float FOG_HAZE_SHADOW_AMBIENT = 1.0;
// 上限を超えた割合に対する、空の光の色へ寄せる速さ (1 では上限の 2 倍でも半分しか寄らず、赤橙の帯が残った)
const float FOG_HAZE_SHADOW_HUE = 3.0;
// 日の当たるもやと霧の太陽の分の強さ (光芒の強さ x スタイルの前方の輝き)
#define FOG_VL_STRENGTH float(optVlStrength * FS_FORWARD)
// もやの上端の柔らかさ (テンプレート x スタイル)
#define FOG_HAZE_SOFT (FOG_T_HAZE_SOFT * FS_HAZE_SOFT)

/*
 * バイオームのフォグの倍率 (FOG_BIOME): x = もや, y = 霧の層, z = 地表の霧
 * 湿地とジャングルは湿って霧が多く、川辺は水面から霧が立ち、砂漠・荒地は砂塵のもやだけ、雪原はもやが薄く明け方の氷霧、海は谷霧が少ない
 * 地表の霧の倍率 (z) は設定 (FOG_BIOME_*)
 */
vec3 fogBiomeScale() {
#ifdef FOG_BIOME
    vec3 s = vec3(1.0);
    s = mix(s, vec3(1.3, 1.5, optFogBiomeSwamp), saturate(fogSwamp));
    s = mix(s, vec3(1.5, 1.5, optFogBiomeJungle), saturate(fogJungle));
    // 川辺は地表の霧だけ (もやと霧の層は変えない)
    s.z = mix(s.z, optFogBiomeWater, saturate(waterRiver));
    s = mix(s, vec3(1.2, 0.3, optFogBiomeDesert), saturate(distantSand));
    s = mix(s, vec3(0.6, 0.8, optFogBiomeSnow), saturate(distantSnow));
    s = mix(s, vec3(1.1, 1.0, 0.5), saturate(distantOcean));
    return s;
#else
    return vec3(1.0);
#endif
}

/*
 * ネザーの霧は煤混じりの煙として、環境光より暗く (アルベド低め) 薄く掛ける。
 * 0.010 / 0.6 では 30 ブロック先で地形の倍の明るさの赤い霧になり、地面の細部と溶岩の色が消えた
 * 色と明るさはバイオームごと (sky_color.glsl getNetherPalette)。手前 NETHER_FOG_CLEAR_DIST までは濃さを 0 から立ち上げ、
 * 足元から中景の細部を残して奥だけを霞ませる (iterationT の霧も手前を抜いている)
 */
const float NETHER_FOG_EXTINCTION = 0.008;
const float NETHER_FOG_CLEAR_DIST = 32.0;
const float END_FOG_EXTINCTION = 0.0025;
const vec3 END_FOG_COLOR = vec3(0.30, 0.22, 0.45) * PHYSICAL_DIMENSION;

// 水中の係数は水面側 (lib/common/water.glsl) の waterAbsorption / waterScattering を共有する (上から見た水と潜った時の色を揃える)
const vec3 FOG_LAVA_EXTINCTION = vec3(1.6);
const vec3 FOG_LAVA_RADIANCE = vec3(1.0, 0.30, 0.04) * 1.5;
const vec3 FOG_POWDER_SNOW_EXTINCTION = vec3(1.2);
const float BLINDNESS_FOG_EXTINCTION = 0.6;
const float BLINDNESS_CLEAR_DIST = 2.0;

/*
 * VL の低解像度バッファ (composite1_a -> composite19)
 * 低解像度テクセル q はフル解像度の q * VL_RES + VL_RES / 2 のピクセルで計算する (アップサンプル側が同じ深度を引けるように)
 * 時間蓄積は colortex12 と fogHistoryImg をフレームの偶奇で交互に書く (偶数フレームは colortex12)
 */
ivec2 vlLowResSize() { return (ivec2(viewWidth, viewHeight) + VL_RES - 1) / VL_RES; }
ivec2 vlSampleTexel(ivec2 lowTexel) { return min(lowTexel * VL_RES + VL_RES / 2, ivec2(viewWidth, viewHeight) - 1); }
bool vlWritesColortex12() { return (frameCounter & 1) == 0; }

float fogRainFactor() { return max(rainStrength, rainWetness * 0.4); }

/*
 * フォグを積む描画距離 R (空の画素はここまで積み、景色の成分の写像もこれで決まる)
 * Distant Horizons に対応する時は、ここを DH の描画距離にする。その時は σ0 R が FOG_EDGE_DEPTH を超えるので縮めず (D = 無限)、
 * 代わりに景色の成分の濃さを FOG_EDGE_DEPTH / R まで下げる (docs/architecture.md「フォグ」)
 */
float fogRenderDistance() { return far; }

// 景色の成分の写像の 1 / D。物理のままで端の光学的深さが FOG_EDGE_DEPTH に届くなら 0 (縮めない)
float fogScenicInvD() {
    float R = fogRenderDistance();
    float scenicSigma0 = FOG_HAZE_DENSITY * FS_HAZE * (1.0 + FOG_HAZE_FREE_SHARE)
        + (13.558e-3 + ATMO_MIE_EXTINCT * exp(-(FOG_SCENIC_REF_Y - FOG_T_SEA) * FOG_T_LIGHT_SCALE * BLOCKS_TO_KM / ATMO_MIE_HEIGHT)) * BLOCKS_TO_KM * AERIAL_PERSPECTIVE_SCALE;
    float ratio = FOG_EDGE_DEPTH / (scenicSigma0 * R);
    return sqrt(min(max(ratio - 1.0, 0.0), FOG_SCENIC_MAX_STRETCH)) / R;
}

// 景色の成分の写像した距離 d (1 + (d / D)^2) と、その d の微分 (レイマーチの 1 歩の重み)
float fogScenicDistance(float d, float invD) { return d * (1.0 + sqr(d * invD)); }
float fogScenicStretch(float d, float invD) { return 1.0 + 3.0 * sqr(d * invD); }

float fogSoftplus(float x) { return max(x, 0.0) + log(1.0 + exp(-abs(x))); }
// 上端 top、幅 w のロジスティック (下で 1、上で 0) と、その y の原始関数 (閉形式で光学的深さを出す)
float fogLogistic(float y, float top, float w) { return 1.0 / (1.0 + exp((y - top) / w)); }
float fogLogisticIntegral(float y, float top, float w) { return y - w * fogSoftplus((y - top) / w); }

/*
 * 地表に溜まる霧の板 (地表の霧・雲海)。どの板も同じ関数 (fogSheet*) で、値だけが違う
 * 塊 (2D の値ノイズを雲量で切る) x 上端のロジスティック (塊ごとに上下する) x 底ほど濃い重み x 3D ノイズの浸食
 */
struct FogSheet {
    float sigma;      // 濃い所の消散係数 (1/ブロック。FOG_GROUND_PATCH_GAIN を掛ける前)。0 なら板なし
    float cover;      // 塊の雲量 (0..1)
    float top;        // 上端 (y)
    float soft;       // 上端の柔らかさ (ロジスティックの幅)
    float scale;      // 底ほど濃い重みが 1/e になる海面からの高さ
    float patchSize;  // 塊の大きさ (ブロック)
    float patchSeed;  // 塊のノイズの層 (板ごとに別の模様にする)
    float erodeCore;  // 塊の芯での 3D ノイズの閾値の下げ幅
};

/*
 * 視線ごとに 1 回だけ決める媒質の量 (時間帯・天気・バイオームの湿度)
 * haze: もやの上端より下の消散係数 (1/ブロック), hazeTop: もやの上端 (y)
 * layer: 霧の層の塊の中の消散係数, layerCover: 霧の層の雲量 (0..1), mist: 地表の霧の板, sea: 雲海の板
 */
struct FogMedium {
    float haze;
    float hazeTop;
    float layer;
    float layerCover;
    float mountain;       // 山の霧の塊の中の消散係数
    float mountainCover;  // 山の霧の雲量 (0..1)
    float mountainBase;   // 山の霧の帯の下面 (y。上面は雲底)
    FogSheet mist;
    FogSheet sea;
};

// 板なし (濃さ 0。ほかの値は使われない)
FogSheet fogSheetNone() { return FogSheet(0.0, 0.0, FOG_T_GROUND_TOP, FOG_T_GROUND_SOFT, 1.0, FOG_GROUND_PATCH_SCALE, 0.0, 0.0); }

FogMedium fogMediumEval() {
    FogMedium m;
    float sunY = getSunDir().y;
    // 日の出から正午までと、真夜中から日の出までを「朝の側」とする (切り替わる正午と真夜中では下の重みが 0 か 1 なので段差は出ない)
    float rising = (sunAngle > 0.75 || sunAngle < 0.25) ? 1.0 : 0.0;
    float lowSun = 1.0 - smoothstep(0.0, FOG_LOW_SUN_Y, sunY);
    float night = 1.0 - smoothstep(FOG_NIGHT_SUN_Y, 0.0, sunY);
    float dawn = smoothstep(0.85, 0.97, sunAngle);
    float rain = fogRainFactor();
    vec3 region = climateFogRegion();
    float humidity = climateHumidity();
    vec3 biome = fogBiomeScale();

    float k = mix(1.0, mix(FS_HAZE_EVENING, FS_HAZE_MORNING, rising), lowSun);
    k = mix(k, mix(FS_HAZE_NIGHT, FS_HAZE_DAWN, dawn), night);
#ifdef FOG_WEATHER
    // 雨・雪の間のもやの増し分を設定の強さで、雷雨はさらに濃く
    float hazeRain = 1.0 + (FOG_HAZE_RAIN - 1.0) * optFogRainStrength;
    float hazeSnow = 1.0 + (FOG_HAZE_SNOW - 1.0) * optFogSnowStrength;
    k *= mix(1.0, mix(hazeRain, hazeSnow, saturate(distantSnow)), rain);
    k *= 1.0 + FOG_HAZE_THUNDER * thunderStrength * optFogThunderStrength;
#else
    k *= mix(1.0, mix(FOG_HAZE_RAIN, FOG_HAZE_SNOW, saturate(distantSnow)), rain);
#endif
    k *= 0.8 + 0.4 * saturate(rainfall);
    m.haze = FOG_HAZE_DENSITY * FS_HAZE * LOOK_FOG_DENSITY * k * region.x * biome.x;

    float top = mix(1.0, mix(FOG_HAZE_TOP_EVENING, FOG_HAZE_TOP_MORNING, rising), lowSun);
    top = mix(top, FOG_HAZE_TOP_NIGHT, night);
    // 雨の日は雲底まで混ざる
    top = mix(top, 1.0, rain);
    m.hazeTop = FOG_T_SEA + top * FS_HAZE_TOP * (FOG_T_HAZE_TOP - FOG_T_SEA);

#ifdef FOG_LAYER
    float cover = mix(FOG_LAYER_COVER_NOON, mix(FOG_LAYER_COVER_EVENING, FOG_LAYER_COVER_MORNING, rising), lowSun);
    cover = mix(cover, mix(FOG_LAYER_COVER_NIGHT, FOG_LAYER_COVER_MORNING, dawn), night);
    // 湿った日ほど多く、雨の日は一面に広がる
    cover = saturate(cover * mix(0.5, 1.5, humidity) * region.y * biome.y * FS_LAYER_COVER);
    m.layerCover = mix(cover, max(cover, FOG_LAYER_COVER_RAIN), rain);
    #if FOG_LAYER_MODE == 1
    // 常に出す: 雲量を 1 にして一面の帯にする
    m.layerCover = 1.0;
    #endif
    m.layer = FOG_LAYER_SIGMA * LOOK_FOG_DENSITY * FS_LAYER * optFogLayerDensity;
#else
    m.layerCover = 0.0;
    m.layer = 0.0;
#endif

#ifdef FOG_MOUNTAIN
    // 湿った日と雨の日に、雲底の少し下の帯が斜面を包む。晴れた日の昼は日射で混ざって薄い
    float humidMountain = smoothstep(FOG_MOUNTAIN_HUMID_START, FOG_MOUNTAIN_HUMID_FULL, humidity) * mix(FOG_MOUNTAIN_NOON_SHARE, 1.0, max(lowSun, night));
    float mountainGate = saturate(humidMountain + rain);
    m.mountain = FOG_MOUNTAIN_SIGMA * mountainGate * LOOK_FOG_DENSITY * region.y * optFogMountainStrength;
    m.mountainCover = mix(FOG_MOUNTAIN_COVER_MIN, FOG_MOUNTAIN_COVER_MAX, mountainGate);
    m.mountainBase = CLOUD_BASE - max(optFogMountainDepth, 1.0);
#else
    m.mountain = 0.0;
    m.mountainCover = 0.0;
    m.mountainBase = CLOUD_BASE;
#endif

#ifdef FOG_MIST
    #if FOG_MIST_MODE == 1
    // 常に出す: 時刻・天候・湿度・バイオームを見ず、塊の芯の視程から濃さを決める。塊と上端は明け方の値
    m.mist.sigma = FOG_VISIBILITY_CONTRAST / (max(optFogMistVisibility, 1.0) * FOG_GROUND_PATCH_GAIN);
    m.mist.cover = FOG_GROUND_COVER_DAWN;
    m.mist.top = FOG_T_GROUND_TOP + (FOG_T_GROUND_TOP - FOG_T_SEA) * FOG_GROUND_TOP_DAWN_RISE;
    #else
    // 朝の側の日中は日の出からの時間で消える。日の出前 (sunAngle が 1 に近い) は夜の側の値を使う
    float sinceSunrise = sunAngle < 0.5 ? sunAngle : 0.0;
    float burn = smoothstep(0.0, FOG_GROUND_BURN_OFF, sinceSunrise);
    float eveningMist = 1.0 - smoothstep(0.0, FOG_GROUND_EVENING_SUN_Y, sunY);
    float dayMist = rising > 0.5 ? FOG_GROUND_DAWN * (1.0 - burn) : FOG_GROUND_EVENING * FS_GROUND_EVENING * eveningMist;
    float ground = mix(dayMist, mix(FOG_GROUND_NIGHT * FS_GROUND_NIGHT, FOG_GROUND_DAWN, dawn), night);
    // 放射霧は晴れて湿った夜にでき、雨の後の朝は濃い
    ground *= mix(0.25, 1.5, humidity) * (1.0 + 0.5 * climateClearDay()) * (1.0 + 0.5 * rainWetness);
    ground += FOG_GROUND_RAIN * rain;
    #ifdef FOG_WEATHER
    // 雨が止んだ後、濡れた地面と冷えた空気で低い霧が残る (降っている間は出さない)
    ground += FOG_GROUND_AFTER_RAIN * saturate(rainWetness - rainStrength) * optFogRainStrength;
    #endif
    m.mist.sigma = ground * FOG_GROUND_PEAK * LOOK_FOG_DENSITY * region.z * biome.z * FS_GROUND * optFogMistDensity;
    float coverDay = rising > 0.5 ? mix(FOG_GROUND_COVER_DAWN, FOG_GROUND_COVER_BURN, burn) : FOG_GROUND_COVER_NIGHT;
    float mistCover = mix(coverDay, mix(FOG_GROUND_COVER_NIGHT, FOG_GROUND_COVER_DAWN, dawn), night);
    // 湿った日と雨の後は一面に広がる
    m.mist.cover = saturate(mix(mistCover * mix(0.8, 1.2, humidity), 1.0, max(rain, 0.5 * rainWetness)));
    // 冷気の層は夜のうちに厚くなり、明け方に最も高い。高さは日ごとに湿度で変わる
    float rise = mix(rising > 0.5 ? 1.0 - burn : 0.0, mix(FOG_GROUND_TOP_NIGHT_RISE, 1.0, dawn), night);
    m.mist.top = FOG_T_GROUND_TOP + (FOG_T_GROUND_TOP - FOG_T_SEA) * FOG_GROUND_TOP_DAWN_RISE * rise * mix(0.5, 1.5, humidity);
    #endif
    // 被覆の倍率 1 を超えると塊の隙間が埋まり、一様な霧に近づく
    m.mist.cover = saturate(m.mist.cover * optFogMistCover);
    m.mist.top += optFogMistTopOffset;
    m.mist.soft = FOG_T_GROUND_SOFT;
    m.mist.scale = max(m.mist.top - FOG_T_SEA, 4.0) * FOG_GROUND_SCALE_SHARE * optFogMistThickness;
    m.mist.patchSize = FOG_GROUND_PATCH_SCALE;
    m.mist.patchSeed = FOG_MIST_PATCH_SEED;
    m.mist.erodeCore = FOG_GROUND_ERODE_CORE;
#else
    m.mist = fogSheetNone();
#endif

#ifdef FOG_SEA
    float seaTop = FOG_T_SEA_TOP;
    #if FOG_SEA_MODE == 1
    // 毎日、時刻に関わらず出す。濃さは塊の芯の視程から
    m.sea.sigma = FOG_VISIBILITY_CONTRAST / (max(optFogSeaVisibility, 1.0) * FOG_GROUND_PATCH_GAIN);
    m.sea.cover = FOG_SEA_COVER_FULL;
    #else
    // 夜の後半に育ち、日の出から消える (sunAngle 0 が日の出、0.5 が日の入り)
    float seaBuild = sunAngle >= 0.5 ? smoothstep(FOG_SEA_BUILD_START, FOG_SEA_BUILD_FULL, sunAngle)
                                     : 1.0 - smoothstep(0.0, FOG_SEA_BURN_OFF, sunAngle);
    // 雲海の日だけ (日替わりの値が出る割合より小さい日)。雨の日と雨の後の湿った空気では出さない
    float seaDay = smoothstep(-FOG_SEA_DAY_EDGE, 0.0, optFogSeaFrequency - climateSeaFogDay()) * step(1e-3, optFogSeaFrequency);
    m.sea.sigma = FOG_SEA_SIGMA * seaBuild * seaDay * (1.0 - rain) * mix(0.7, 1.3, humidity)
                * LOOK_FOG_DENSITY * region.z * min(biome.z, 1.0) * FS_GROUND * optFogSeaDensity;
    m.sea.cover = mix(FOG_SEA_COVER_BURN, FOG_SEA_COVER_FULL, seaBuild);
    // 逆転層の高さは日ごとに違う
    seaTop += (climateSeaFogTop() - 0.5) * FOG_SEA_TOP_DAY_SPAN * (FOG_T_SEA_TOP - FOG_T_SEA);
    #endif
    m.sea.cover = saturate(m.sea.cover * optFogSeaCover);
    m.sea.top = seaTop + optFogSeaTopOffset;
    m.sea.soft = FOG_T_SEA_SOFT;
    m.sea.scale = max(m.sea.top - FOG_T_SEA, 4.0) * FOG_SEA_SCALE_SHARE * optFogSeaThickness;
    m.sea.patchSize = FOG_SEA_PATCH_SCALE;
    m.sea.patchSeed = FOG_SEA_PATCH_SEED;
    m.sea.erodeCore = FOG_SEA_ERODE_CORE;
#else
    m.sea = fogSheetNone();
#endif
    return m;
}

/*
 * FOG_MEDIUM_ONCE: 媒質の量を main の先頭の fogMediumInit() で 1 回だけ求め、fogMedium() はそれを返す
 * 媒質は uniform だけで決まるが、呼ぶ所ごとに本文が展開される。全画素の反射の霧 (composite2) はそれで NVIDIA の
 * コンパイラの最適化を打ち切る大きさを超え、ループの回数の解析と定数の配列の畳み込みが全部外れて
 * ローカルメモリが 56 -> 344 になり、1 フレーム約 5 ms 遅くなった (docs/shader-guidelines.md の「最適化の打ち切り」)
 */
#ifdef FOG_MEDIUM_ONCE
FogMedium fogMediumOnce;
void fogMediumInit() { fogMediumOnce = fogMediumEval(); }
FogMedium fogMedium() { return fogMediumOnce; }
#else
FogMedium fogMedium() { return fogMediumEval(); }
#endif

// 霧の層と山の霧の塊のノイズ (2 オクターブの値ノイズ。両方で 1 回だけ読む)
float fogLayerNoise(vec2 worldXZ) {
    vec2 q = (worldXZ + frameTimeCounter * FOG_LAYER_DRIFT) / FOG_LAYER_SCALE;
    return valueNoise3d(vec3(q, 0.5)) * 0.7 + valueNoise3d(vec3(q * 2.7 + 7.3, 1.5)) * 0.3;
}

// 塊のノイズ n を雲量 cover で切った被覆 (0..1)。平均が cover になるよう閾値を決める
float fogLayerCoverFrom(float n, float cover) {
    if (cover >= 0.999) return 1.0;
    // 2 オクターブの和は中央に寄るので、閾値を雲量から分布の幅に合わせて決める
    float threshold = 0.5 + (0.5 - cover) * 0.6;
    return smoothstep(threshold - FOG_LAYER_EDGE, threshold + FOG_LAYER_EDGE, n);
}

// 霧の層の雲量の塊 (0..1)
float fogLayerCoverAt(vec2 worldXZ, float cover) {
    if (cover >= 0.999) return 1.0;
    return fogLayerCoverFrom(fogLayerNoise(worldXZ), cover);
}

// 霧の層の帯 (下面と上面の間で 1)
float fogLayerBand(float y) {
    return fogLogistic(y, FOG_T_LAYER_TOP, FOG_T_LAYER_SOFT) - fogLogistic(y, FOG_T_LAYER_BASE, FOG_T_LAYER_SOFT);
}

// 山の霧の帯の柔らかさと帯 (下面 m.mountainBase から雲底まで)
float fogMountainSoft(FogMedium m) { return max((CLOUD_BASE - m.mountainBase) * 0.2, 2.0); }
float fogMountainBand(FogMedium m, float y) {
    float w = fogMountainSoft(m);
    return fogLogistic(y, CLOUD_BASE, w) - fogLogistic(y, m.mountainBase, w);
}

// 海面より深い所 (洞窟) の空気の濁りの倍率
float fogCaveScale(float y) { return mix(1.0, FOG_CAVE_DENSITY, saturate((FOG_T_SEA - y) / FOG_CAVE_DEPTH)); }

// 上に残る薄いもやの y の原始関数 (海面より下は一定として連続につなぐ)
float fogHazeFreeIntegral(float y) {
    float h = y - FOG_T_SEA;
    return h <= 0.0 ? h - FOG_T_HAZE_FREE : -FOG_T_HAZE_FREE * exp(-h / FOG_T_HAZE_FREE);
}

float fogHazeProfile(float y, float top) {
    float free = FOG_HAZE_FREE_SHARE * exp(-max(y - FOG_T_SEA, 0.0) / FOG_T_HAZE_FREE);
    return (fogLogistic(y, top, FOG_HAZE_SOFT) + free) * fogCaveScale(y);
}

// 高さ y0 から y1 までの直線上でのもや密度の平均
float fogHazeProfileMean(float y0, float y1, float top) {
    if (abs(y1 - y0) < FOG_FLAT_SPAN) return fogHazeProfile(0.5 * (y0 + y1), top);
    float layer = fogLogisticIntegral(y1, top, FOG_HAZE_SOFT) - fogLogisticIntegral(y0, top, FOG_HAZE_SOFT);
    float free = FOG_HAZE_FREE_SHARE * (fogHazeFreeIntegral(y1) - fogHazeFreeIntegral(y0));
    return (layer + free) / (y1 - y0) * fogCaveScale(0.5 * (y0 + y1));
}

// 板の底ほど濃い重み (fogSheetHeightFade に掛ける)
float fogSheetGradient(FogSheet s, float y) { return exp(-max(y - FOG_T_SEA, 0.0) / s.scale); }

// 板の高さの範囲 (上端 + topShift で頭打ち、谷に溜まる。海面より深い洞窟には入れない)
float fogSheetHeightFade(FogSheet s, float y, float topShift) {
    return fogLogistic(y, s.top + topShift, s.soft) * smoothstep(FOG_T_SEA - FOG_GROUND_FADE_FAR, FOG_T_SEA - FOG_GROUND_FADE_NEAR, y);
}

// 板の塊の被覆 (0..1)。霧の層の塊 (fogLayerCoverAt) と同じく、2 オクターブの値ノイズを雲量から決めた閾値で切る
float fogSheetPatch(FogSheet s, vec2 worldXZ) {
    if (s.cover >= 0.999) return 1.0;
    vec2 q = (worldXZ + frameTimeCounter * FOG_GROUND_PATCH_DRIFT * vec2(1.0, 0.5)) / s.patchSize;
    float n = valueNoise3d(vec3(q, s.patchSeed)) * 0.7 + valueNoise3d(vec3(q * 2.7 + 3.1, s.patchSeed + 1.0)) * 0.3;
    float threshold = 0.5 + (0.5 - s.cover) * 0.6;
    return smoothstep(threshold - FOG_GROUND_PATCH_EDGE, threshold + FOG_GROUND_PATCH_EDGE, n);
}

// 塊とノイズを平均した板の濃さの割合 (解析積分と自己遮蔽で使う。被覆の平均はほぼ雲量)
float fogSheetMeanShare(FogSheet s) { return FOG_GROUND_NOISE_MEAN * FOG_GROUND_PATCH_GAIN * s.cover; }

// 塊の被覆を上の上端の上げ下げ (ブロック) に写す。芯は上へ盛り上がり、縁は低い
float fogSheetTopShift(FogSheet s, float patchCover) { return (2.0 * patchCover - 1.0) * FOG_GROUND_TOP_SWELL * s.soft; }

/*
 * 板の塊と高さの形 (x = 塊の被覆, y = 高さの形)。板が無い時、塊で上端が最も上がった所より上と洞窟の深さでは
 * 塊のノイズを読まずに 0 を返す
 */
vec2 fogSheetShape(FogSheet s, float y, vec2 worldXZ) {
    if (s.sigma <= 0.0 || fogSheetHeightFade(s, y, FOG_GROUND_TOP_SWELL * s.soft) <= 0.01) return vec2(0.0);
    float patchCover = fogSheetPatch(s, worldXZ);
    float shape = patchCover > 0.01 ? fogSheetHeightFade(s, y, fogSheetTopShift(s, patchCover)) : 0.0;
    return vec2(patchCover, shape);
}

// 板の浸食の 3D ノイズ (全部の板で 1 回だけ読む)。worldPos: ワールド座標
float fogSheetErosionNoise(vec3 worldPos) {
    vec3 p = worldPos + vec3(frameTimeCounter * 0.7, 0.0, frameTimeCounter * 0.35);
    return valueNoise3d(p * 0.035) * 0.65 + valueNoise3d(p * 0.09 + 13.0) * 0.35;
}

// 板の消散係数。shape: fogSheetShape, n: fogSheetErosionNoise
float fogSheetDensity(FogSheet s, float y, vec2 shape, float n, float near) {
    // 塊の芯は閾値を下げて埋め、塊の縁と上端の近くはちぎれる
    float erode = mix(FOG_GROUND_ERODE_EDGE, s.erodeCore, shape.x * shape.y);
    return s.sigma * FOG_GROUND_PATCH_GAIN * shape.x * shape.y * fogSheetGradient(s, y) * smoothstep(0.38, 0.72, n + erode) * near;
}

// 距離 t0..t1 で、手前 L まで 0 から線形に立ち上がる濃さの道のり (濃さ 1 の長さに直した値)
float fogNearRampLength(float t0, float t1, float L) {
    float a = min(t0, L), b = min(t1, L);
    return (b * b - a * a) / (2.0 * L) + max(t1 - L, 0.0) - max(t0 - L, 0.0);
}

// 地表の霧の手前を抜く倍率 (カメラからの距離 t)
float fogMistNearFade(float t) { return saturate(t / FOG_GROUND_NEAR_CLEAR); }

/*
 * ワールド位置での消散係数: x = もや, y = 霧
 * playerPos: player 空間 (ノイズの座標にはカメラ位置を足す), mistNear: 地表の霧の手前を抜く倍率 (fogMistNearFade)
 */
vec2 fogDensityAt(vec3 playerPos, FogMedium m, float mistNear) {
    float y = playerPos.y + cameraPosition.y;
    vec2 density = vec2(m.haze * fogHazeProfile(y, m.hazeTop), 0.0);
#if defined FOG_LAYER && defined FOG_MOUNTAIN
    // 霧の層と山の霧は同じ塊のノイズを雲量だけ変えて使う
    float band = m.layerCover > 0.0 ? fogLayerBand(y) : 0.0;
    float mountainBand = m.mountain > 0.0 ? fogMountainBand(m, y) : 0.0;
    if (band > 1e-3 || mountainBand > 1e-3) {
        float n = (m.layerCover >= 0.999 && m.mountainCover >= 0.999) ? 0.0 : fogLayerNoise(playerPos.xz + cameraPosition.xz);
        density.y += m.layer * band * fogLayerCoverFrom(n, m.layerCover) + m.mountain * mountainBand * fogLayerCoverFrom(n, m.mountainCover);
    }
#elif defined FOG_LAYER
    float band = fogLayerBand(y);
    if (m.layerCover > 0.0 && band > 1e-3) {
        density.y += m.layer * band * fogLayerCoverAt(playerPos.xz + cameraPosition.xz, m.layerCover);
    }
#elif defined FOG_MOUNTAIN
    float mountainBand = fogMountainBand(m, y);
    if (m.mountain > 0.0 && mountainBand > 1e-3) {
        density.y += m.mountain * mountainBand * fogLayerCoverAt(playerPos.xz + cameraPosition.xz, m.mountainCover);
    }
#endif
#if defined FOG_MIST || defined FOG_SEA
    vec2 worldXZ = playerPos.xz + cameraPosition.xz;
    #ifdef FOG_MIST
    vec2 mistShape = fogSheetShape(m.mist, y, worldXZ);
    #else
    vec2 mistShape = vec2(0.0);
    #endif
    #ifdef FOG_SEA
    vec2 seaShape = fogSheetShape(m.sea, y, worldXZ);
    #else
    vec2 seaShape = vec2(0.0);
    #endif
    // 浸食の 3D ノイズは板の形のある所だけ、全部の板で 1 回
    if (max(mistShape.y, seaShape.y) > 0.01) {
        float n = fogSheetErosionNoise(playerPos + cameraPosition);
        float sheets = 0.0;
    #ifdef FOG_MIST
        sheets += fogSheetDensity(m.mist, y, mistShape, n, mistNear);
    #endif
    #ifdef FOG_SEA
        sheets += fogSheetDensity(m.sea, y, seaShape, n, mistNear);
    #endif
        density.y += sheets;
    }
#endif
    return density;
}

// 視線の上の点の消散係数 (地表の霧はカメラの手前を抜く)
vec2 fogDensityAt(vec3 playerPos, FogMedium m) { return fogDensityAt(playerPos, m, fogMistNearFade(length(playerPos))); }

// 区間の高さ y0..y1 での平均 (ロジスティックの閉形式)
float fogLogisticMean(float y0, float y1, float top, float w) {
    if (abs(y1 - y0) < FOG_FLAT_SPAN) return fogLogistic(0.5 * (y0 + y1), top, w);
    return (fogLogisticIntegral(y1, top, w) - fogLogisticIntegral(y0, top, w)) / (y1 - y0);
}

// 板の高さ y0 から y1 の区間の平均の消散係数 (塊とノイズは平均の濃さ)
float fogSheetLocalMean(FogSheet s, float y0, float y1) {
    float yMid = 0.5 * (y0 + y1);
    float ground = fogLogisticMean(y0, y1, s.top, s.soft) * smoothstep(FOG_T_SEA - FOG_GROUND_FADE_FAR, FOG_T_SEA - FOG_GROUND_FADE_NEAR, yMid)
                 * fogSheetGradient(s, yMid);
    return s.sigma * fogSheetMeanShare(s) * ground;
}

/*
 * 局所の成分 (縮めない霧の層と地表の板) の高さ y0 から y1、長さ len の区間の光学的深さ (塊とノイズは平均の濃さで近似)
 * nearLen: 板の手前を抜いた後の道のり (fogNearRampLength), sheetPatch: 板ごとの塊のむら (fogSheetSegmentPatch。x = 地表の霧)
 */
float fogLocalDepth(FogMedium m, float y0, float y1, float len, float nearLen, vec2 sheetPatch) {
    float od = 0.0;
#ifdef FOG_LAYER
    float band = fogLogisticMean(y0, y1, FOG_T_LAYER_TOP, FOG_T_LAYER_SOFT) - fogLogisticMean(y0, y1, FOG_T_LAYER_BASE, FOG_T_LAYER_SOFT);
    od += m.layer * m.layerCover * band * len;
#endif
#ifdef FOG_MOUNTAIN
    float mw = fogMountainSoft(m);
    od += m.mountain * m.mountainCover * (fogLogisticMean(y0, y1, CLOUD_BASE, mw) - fogLogisticMean(y0, y1, m.mountainBase, mw)) * len;
#endif
#ifdef FOG_MIST
    od += fogSheetLocalMean(m.mist, y0, y1) * (nearLen * sheetPatch.x);
#endif
#ifdef FOG_SEA
    od += fogSheetLocalMean(m.sea, y0, y1) * (nearLen * sheetPatch.y);
#endif
    return od;
}

// 高さ y の点から真上へ板を抜けるまでの光学的深さ (塊とノイズは平均。高さの重みは点と上端の中ほどの値で代える)
float fogSheetColumn(FogSheet s, float y) {
    float column = s.soft * fogSoftplus((s.top - y) / s.soft);
    return s.sigma * fogSheetMeanShare(s) * column * fogSheetGradient(s, 0.5 * (y + s.top));
}

/*
 * 高さ y の点から真上へ、霧 (地表の板と霧の層) を抜けるまでの光学的深さ (塊とノイズは平均の濃さ)
 * ロジスティックの上側の積分は w softplus((上端 - y) / w)
 */
float fogDropletColumn(FogMedium m, float y) {
    float od = 0.0;
#ifdef FOG_LAYER
    float band = FOG_T_LAYER_SOFT * (fogSoftplus((FOG_T_LAYER_TOP - y) / FOG_T_LAYER_SOFT) - fogSoftplus((FOG_T_LAYER_BASE - y) / FOG_T_LAYER_SOFT));
    od += m.layer * m.layerCover * band;
#endif
#ifdef FOG_MOUNTAIN
    float mw = fogMountainSoft(m);
    od += m.mountain * m.mountainCover * mw * (fogSoftplus((CLOUD_BASE - y) / mw) - fogSoftplus((m.mountainBase - y) / mw));
#endif
#ifdef FOG_MIST
    od += fogSheetColumn(m.mist, y);
#endif
#ifdef FOG_SEA
    od += fogSheetColumn(m.sea, y);
#endif
    return od;
}

/*
 * 解析区間の板の塊のむら (平均 1 に対する倍率)。区間のうち板の中を通る部分の中ほどの塊を 1 回だけ読み、
 * その部分が塊より長いほど平均へ寄せる (遠くの雲海にもむらを残し、水平の長い視線では縞にしない)
 * origin: 距離 0 の点 (player 空間。カメラからの視線なら 0、反射の経路なら反射面から距離を延ばした仮の始点)
 */
float fogSheetSegmentPatch(FogSheet s, vec3 origin, vec3 dir, float startDist, float endDist) {
    if (s.sigma <= 0.0 || s.cover >= 0.999) return 1.0;
    float top = s.top + s.soft;
    float camY = cameraPosition.y + origin.y;
    float tTop = abs(dir.y) > 1e-4 ? (top - camY) / dir.y : (camY < top ? 1e9 : -1e9);
    float t0 = startDist, t1 = endDist;
    if (dir.y < 0.0) t0 = max(t0, tTop); else t1 = min(t1, camY < top ? tTop : -1.0);
    if (t1 <= t0) return 1.0;
    float tMid = 0.5 * (t0 + t1);
    float share = fogSheetPatch(s, origin.xz + dir.xz * tMid + cameraPosition.xz) / max(s.cover, 0.05);
    return mix(1.0, share, saturate(s.patchSize / (t1 - t0)));
}

// 板ごとの解析区間の塊のむら (x = 地表の霧, y = 雲海)
vec2 fogSheetSegmentPatches(FogMedium m, vec3 origin, vec3 dir, float startDist, float endDist) {
    vec2 r = vec2(1.0);
#ifdef FOG_MIST
    r.x = fogSheetSegmentPatch(m.mist, origin, dir, startDist, endDist);
#endif
#ifdef FOG_SEA
    r.y = fogSheetSegmentPatch(m.sea, origin, dir, startDist, endDist);
#endif
    return r;
}

// 高さ y の板の平均の消散係数 (塊とノイズは平均)
float fogSheetMean(FogSheet s, float y) { return s.sigma * fogSheetMeanShare(s) * fogSheetHeightFade(s, y, 0.0) * fogSheetGradient(s, y); }

// 高さ y の霧 (地表の板と霧の層) の平均の消散係数 (塊とノイズは平均)
float fogDropletMean(FogMedium m, float y) {
    float sigma = 0.0;
#ifdef FOG_LAYER
    sigma += m.layer * m.layerCover * fogLayerBand(y);
#endif
#ifdef FOG_MOUNTAIN
    sigma += m.mountain * m.mountainCover * fogMountainBand(m, y);
#endif
#ifdef FOG_MIST
    sigma += fogSheetMean(m.mist, y);
#endif
#ifdef FOG_SEA
    sigma += fogSheetMean(m.sea, y);
#endif
    return sigma;
}

/*
 * カメラが濃い霧や雲の中にいる度合い (0..1)。霧の消散係数を視程に直し、FOG_INSIDE_VIS_OUT ブロックで 0、
 * FOG_INSIDE_VIS_IN ブロックで 1 (対数の smoothstep)。cloudInside: 雲の中の濃さ (frameData.skyParams[4].a)
 * 自動露出が FOG_INSIDE_EXPOSURE を掛けて露出を上げる (白い媒体の中で平均の輝度が上がり、画が暗く沈むのを抑える)
 */
const float FOG_INSIDE_VIS_OUT = 2000.0;
const float FOG_INSIDE_VIS_IN = 50.0;
float fogInsideAmount(float cloudInside) {
    float sigma = fogDensityAt(vec3(0.0), fogMedium(), 1.0).y;
    float fog = smoothstep(log(FOG_VISIBILITY_CONTRAST / FOG_INSIDE_VIS_OUT), log(FOG_VISIBILITY_CONTRAST / FOG_INSIDE_VIS_IN), log(max(sigma, 1e-8)));
    return max(fog, saturate(cloudInside));
}

// 霧の板の縦の光学的厚さ (海面から上。多重散乱の板の厚みの係数に使う)
float fogDropletSlabDepth(FogMedium m) { return fogDropletColumn(m, FOG_T_SEA); }

#ifdef WORLD_NETHER
// ネザーの霧の消散係数 (手前の立ち上げを掛ける前)
float netherFogExtinction() { return NETHER_FOG_EXTINCTION * NETHER_FOG_DENSITY * getNetherPalette().density; }
// カメラからの距離 t での濃さの倍率 (手前を抜く)
float netherFogNearFade(float t) { return saturate(t / NETHER_FOG_CLEAR_DIST); }
// 距離 t0..t1 の光学的厚さ / 消散係数 (netherFogNearFade の積分)
float netherFogPathLength(float t0, float t1) { return fogNearRampLength(t0, t1, NETHER_FOG_CLEAR_DIST); }
#endif

/*
 * 視線ごとのフォグの光 (サンプル間で変わらない部分)
 * light: 影を落とす天体の照度, ambient: 全方位から入る光の平均放射 (等方位相を掛けた後の値)
 */
struct FogLighting {
    vec3 light;
    vec3 lightMs;  // 多重散乱の項に入る光の色 (light の彩度を落としたもの)
    float lightY;  // 光源の方向の y (霧の自己遮蔽の道のり)
    float phaseHaze;
    float phaseMist;
    vec2 phaseMs;  // 多重散乱のオクターブ 1, 2 の位相 (fogDropletSunLight)
#if FOG_MS_OCTAVES >= 4
    float phaseMs3;
#endif
    vec3 ambient;
    vec3 air;      // 景色の成分の飽和した放射 (同じ方位の空の色。地平線より下は地平線の色)
    vec3 airSun;   // air のうち太陽の単散乱の分 (影の中で引く)
};

// もやの位相: g を半分ずつにしたオクターブ和 (多重散乱で位相が丸くなる近似, Kappa の 4 オクターブと同じ考え方)
float fogPhaseHaze(float cosTheta) {
    return (phaseCS(cosTheta, FS_PHASE_G1) + FS_PHASE_W2 * phaseCS(cosTheta, FS_PHASE_G2) + FS_PHASE_W3 * phaseCS(cosTheta, FS_PHASE_G3))
         / (1.0 + FS_PHASE_W2 + FS_PHASE_W3);
}

/*
 * 霧粒の位相: 前方に鋭い Draine の山に、粒の間の多重散乱で方向の均された分を (1 + cos^2) の対称な裾で足す
 * 係数は霧の前方の輝き (太陽の周り 15 度) を重く見た対数の差の当てはめで決めた (FS_MIST_G 0.75-0.88 で共通)
 */
const float FOG_DROPLET_G_SCALE = 1.01;
const float FOG_DROPLET_ALPHA = 4.5;
const float FOG_DROPLET_SPREAD = 0.27;

float fogPhaseDroplet(float cosTheta) {
    return mix(phaseDraine(cosTheta, FS_MIST_G * FOG_DROPLET_G_SCALE, FOG_DROPLET_ALPHA), phaseRayleigh(cosTheta), FOG_DROPLET_SPREAD);
}

#if defined HAS_SKY
/*
 * 地平線より下の視線の空気の色を読む方向: 地平線の上 (高さ mu) で、太陽との角度が視線と同じになる方位
 * 同じ方位の地平線を読むと、太陽の真下の地形や虚空が太陽のすぐ横の地平線の輝きで光る柱になる
 */
vec3 fogAirSkyDir(vec3 dir, float mu) {
    vec3 sunDir = getSunDir();
    float cosSun = dot(dir, sunDir);
    float sinMu = sqrt(max(1.0 - mu * mu, 0.0));
    float sunHorizontal = max(length(sunDir.xz), 1e-3);
    // 地平線の上の点と太陽の角: cos = sinMu sunHorizontal cos(方位差) + mu sunDir.y
    float cosAz = clamp((cosSun - mu * sunDir.y) / (sinMu * sunHorizontal), -1.0, 1.0);
    vec2 sunXZ = sunDir.xz / sunHorizontal;
    vec2 side = vec2(-sunXZ.y, sunXZ.x);
    float sinAz = sqrt(max(1.0 - cosAz * cosAz, 0.0)) * (dot(dir.xz, side) < 0.0 ? -1.0 : 1.0);
    return vec3((sunXZ * cosAz + side * sinAz) * sinMu, mu).xzy;
}

/*
 * 景色の成分 (もや・空中遠近) の飽和した放射: 空の色 (地平線より下は fogAirSkyDir の地平線の色)
 * sunPart: そのうち太陽の単散乱とみなす分 (影の中で引く。上限は空の色の FOG_HAZE_SUN_SHARE)
 */
vec3 fogAirRadiance(vec3 dir, out vec3 sunPart) {
    float horizonMu = atmoHorizonMu(atmoViewerRadius());
    // 地平線より下は虚空 (skyBelowHorizon) と同じ高さの地平線の色を読む (虚空ともやの色を揃える)
    vec3 sky = getSkyRadiance(dir.y > horizonMu ? dir : fogAirSkyDir(dir, horizonMu + SKY_HORIZON_SAMPLE_MU));
    LightSample celestial = getCelestialLight();
    vec3 sunScatter = celestial.irradiance * fogPhaseHaze(dot(dir, celestial.direction)) * (FOG_HAZE_TINT * FOG_ALBEDO);
    sunPart = sunScatter * min(1.0, FOG_HAZE_SUN_SHARE * luminance(sky) / max(luminance(sunScatter), 1e-9));
    return sky;
}

vec3 fogAirRadiance(vec3 dir) {
    vec3 sunPart;
    return fogAirRadiance(dir, sunPart);
}
#endif

FogLighting fogLightingSetup(vec3 dir) {
    FogLighting f;
    LightSample celestial = getCelestialLight();
    float cosTheta = dot(dir, celestial.direction);
    f.light = celestial.irradiance;
    f.lightMs = mix(celestial.irradiance, vec3(luminance(celestial.irradiance)), FOG_MS_SUN_DESAT);
    f.lightY = celestial.direction.y;
    f.phaseHaze = fogPhaseHaze(cosTheta);
    f.phaseMist = fogPhaseDroplet(cosTheta);
    f.phaseMs = vec2(phaseHG(cosTheta, FOG_MS_G_EFF * FOG_MS_B), phaseHG(cosTheta, FOG_MS_G_EFF * FOG_MS_B * FOG_MS_B));
#if FOG_MS_OCTAVES >= 4
    f.phaseMs3 = phaseHG(cosTheta, FOG_MS_G_EFF * FOG_MS_B * FOG_MS_B * FOG_MS_B);
#endif
#if defined HAS_SKY
    // 上半球 (空) と下半球 (地面の照り返し) から等方に入る光: (E_up + E_down) / 2pi
    f.ambient = shEvalIrradianceUpDown() * (SH_LOOK_UNDO / TAU);
    // SH は日陰の見た目のために彩度を落としてあるので、霧の光としては空の彩度に戻す (灰色の霧にしない)
    float ambientLum = luminance(f.ambient);
    f.ambient = max(vec3(ambientLum) + (f.ambient - ambientLum) / max(SH_SKY_SATURATION, 0.05), 0.0);
    /*
     * もやと空中遠近は消散と内散乱を組にし、内散乱は同じ方位の空の色にする (遠い霞は地平線の空に収束する)。
     * 空の色は太陽の単散乱を含むので、影の中の点ではその分を引いて光芒にする。引く分は空の色の FOG_HAZE_SUN_SHARE までに留める
     */
    f.air = fogAirRadiance(dir, f.airSun);
#elif defined WORLD_END
    f.ambient = END_FOG_COLOR * 0.05;
    f.air = vec3(0.0);
    f.airSun = vec3(0.0);
#else
    f.ambient = getNetherFogRadiance();
    f.air = vec3(0.0);
    f.airSun = vec3(0.0);
#endif
    return f;
}

/*
 * 霧 (地表の板・霧の層・山の霧) の点が受ける光源の光の位相込みの倍率: 直達 (自己遮蔽) + 多重散乱のオクターブ
 * 影マップ・洞窟・光芒の強さは呼び出し側が掛ける
 * y: 点の高さ, slabDepth: 霧の板の縦の光学的厚さ (fogDropletSlabDepth。視線ごとに 1 回)
 * skyScale: 空の光の倍率 (上端までの深さで減る。FOG_SKY_DIFFUSE_PATH)
 */
vec3 fogDropletSunLight(FogLighting fl, FogMedium m, float y, float slabDepth, out float skyScale) {
    float depth = fogDropletColumn(m, y);
    skyScale = exp(-FOG_SKY_DIFFUSE_PATH * (1.0 - FOG_MS_G_EFF) * depth);
    // 霧の塊は横に限りがあり、低い太陽の光は塊の間の隙間から横に入る。点の濃さで FOG_DROPLET_SUN_MAX_PATH ブロック分を上限にする
    float tauSun = min(depth / max(fl.lightY, FOG_DROPLET_SUN_MIN_Y), fogDropletMean(m, y) * FOG_DROPLET_SUN_MAX_PATH);
    float direct = fl.phaseMist * exp(-tauSun);
#if FOG_MS_OCTAVES >= 2
    float f = (1.0 - exp(-FOG_MS_K1 * slabDepth)) * (1.0 - 0.5 * exp(-FOG_MS_K2 * depth));
    float ms = f * FOG_MS_C * exp(-FOG_MS_A * tauSun) * fl.phaseMs.x;
    #if FOG_MS_OCTAVES >= 3
    ms += f * (FOG_MS_C * FOG_MS_C) * exp(-(FOG_MS_A * FOG_MS_A) * tauSun) * fl.phaseMs.y;
    #endif
    #if FOG_MS_OCTAVES >= 4
    ms += f * (FOG_MS_C * FOG_MS_C * FOG_MS_C) * exp(-(FOG_MS_A * FOG_MS_A * FOG_MS_A) * tauSun) * fl.phaseMs3;
    #endif
    return fl.light * direct + fl.lightMs * ms;
#else
    return fl.light * direct;
#endif
}

/*
 * もや (景色の成分) の内散乱の放射 (消散 1 あたり)
 * sunVisibility: 太陽の見え方 (影), ambientVisibility: 空の見え方 (洞窟)
 * 日の当たる所は空の色そのもの (VL_STRENGTH で太陽の分を増減)、影の中は太陽の単散乱を引いた空の光だけ
 */
vec3 fogHazeRadiance(FogLighting fl, float sunVisibility, float ambientVisibility) {
    vec3 lit = fl.air * ambientVisibility + fl.airSun * (sunVisibility * FOG_VL_STRENGTH - 1.0);
    vec3 floorLit = fl.air * (FOG_HAZE_SHADOW_FLOOR * ambientVisibility);
    /*
     * 影の中の値は等方に入る空の光 (霧の ambient) の FOG_HAZE_SHADOW_AMBIENT 倍で頭打ちにする
     * 太陽の方位の空の色は太陽の前方散乱の暈がほとんどで、引く分を空の色の FOG_HAZE_SUN_SHARE に留めると、
     * 森や壁の陰の空気が夕日の方位で地平線の橙に光った。日の当たる所 (sunVisibility 1) は変えない
     */
    vec3 shadowed = max(fl.air * ambientVisibility - fl.airSun, floorLit);
    vec3 ambientLit = fl.ambient * (FOG_ALBEDO * FOG_HAZE_SHADOW_AMBIENT * ambientVisibility);
    float cap = luminance(ambientLit);
    float over = max(1.0 - cap / max(luminance(shadowed), 1e-9), 0.0);
    // 明るさだけ縮めると夕日の方位の赤橙が残って帯に見えたので、上限を大きく超えるほど空の光の色へ寄せる (境では元の色)
    vec3 capped = mix(shadowed * (1.0 - over), ambientLit, saturate(over * FOG_HAZE_SHADOW_HUE));
    return max(lit, floorLit) - (shadowed - capped) * (1.0 - saturate(sunVisibility));
}

/*
 * 解析的な高さフォグ (VL OFF の時と、VL のマーチ範囲より遠い区間)
 * origin: 距離 0 の点 (player 空間。fogSheetSegmentPatch), dir: 視線, startDist/endDist: 区間,
 * sunVisibility: 区間の太陽の見え方 (影マップが無いので洞窟度などで近似)
 * outdoor: 屋外の媒質を通る割合。残りは距離を縮めず弱い無彩色の洞窟の霧を積む
 * 戻り値: rgb = 内散乱, a = 透過率
 */
vec4 fogAnalyticPath(vec3 origin, vec3 dir, float startDist, float endDist, FogLighting fl, float sunVisibility, float ambientVisibility, float outdoor) {
    float len = max(endDist - startDist, 0.0);
    if (len <= 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
#if defined HAS_SKY
    float y0 = cameraPosition.y + origin.y + dir.y * startDist;
    float y1 = cameraPosition.y + origin.y + dir.y * endDist;
    float invD = fogScenicInvD();
    float scenicLen = fogScenicDistance(endDist, invD) - fogScenicDistance(startDist, invD);
    FogMedium m = fogMedium();
    float odHaze = m.haze * scenicLen * fogHazeProfileMean(y0, y1, m.hazeTop) * outdoor;
    float odMist = fogLocalDepth(m, y0, y1, len, fogNearRampLength(startDist, endDist, FOG_GROUND_NEAR_CLEAR), fogSheetSegmentPatches(m, origin, dir, startDist, endDist)) * outdoor;
    float odCave = fogCaveExtinction(outdoor) * len;
    float od = odHaze + odMist + odCave;
    if (od <= 1e-6) return vec4(0.0, 0.0, 0.0, 1.0);
    float transmittance = exp(-od);
    float skyScale;
    vec3 sunScatter = fogDropletSunLight(fl, m, 0.5 * (y0 + y1), fogDropletSlabDepth(m), skyScale);
    vec3 mistRadiance = (sunScatter * (sunVisibility * FOG_VL_STRENGTH) + fl.ambient * (ambientVisibility * skyScale)) * FOG_ALBEDO;
    vec3 radiance = (odHaze * fogHazeRadiance(fl, sunVisibility, ambientVisibility) + odMist * mistRadiance + odCave * FOG_CAVE_RADIANCE) / od;
    return vec4(radiance * (1.0 - transmittance), transmittance);
#elif defined WORLD_END
    float transmittance = exp(-END_FOG_EXTINCTION * END_FOG_DENSITY * len);
    vec3 radiance = (fl.light * fl.phaseHaze * sunVisibility + fl.ambient) + END_FOG_COLOR * 0.02;
    return vec4(radiance * (1.0 - transmittance), transmittance);
#else
    float transmittance = exp(-netherFogExtinction() * netherFogPathLength(startDist, endDist));
    return vec4(fl.ambient * (1.0 - transmittance), transmittance);
#endif
}
// カメラからの視線の区間 (fogAnalyticPath の距離 0 がカメラ)
vec4 fogAnalyticSegment(vec3 dir, float startDist, float endDist, FogLighting fl, float sunVisibility, float ambientVisibility, float outdoor) {
    return fogAnalyticPath(vec3(0.0), dir, startDist, endDist, fl, sunVisibility, ambientVisibility, outdoor);
}

/*
 * 空中遠近: カメラから playerPos までの大気の減衰と、その方向の地平線の空の色への溶け込み
 * 洞窟の中では空の色に溶かさない (遠い洞窟の壁が青くならないように)
 */
#if defined HAS_SKY
/*
 * 空中遠近の消散係数 (1/ブロック)。高さ y0 から y1 までの直線上の平均
 * ミー散乱 (エアロゾル) は高さで速く減るので閉形式の平均にする (山頂どうしの視線は霞まず、谷底は霞む)
 */
vec3 fogAerialExtinction(float y0, float y1) {
    float h0 = max(y0 - FOG_T_SEA, 0.0) * (FOG_T_LIGHT_SCALE * BLOCKS_TO_KM);
    float h1 = max(y1 - FOG_T_SEA, 0.0) * (FOG_T_LIGHT_SCALE * BLOCKS_TO_KM);
    float mie = abs(h1 - h0) < 1e-4 ? exp(-0.5 * (h0 + h1) / ATMO_MIE_HEIGHT)
              : ATMO_MIE_HEIGHT * (exp(-h0 / ATMO_MIE_HEIGHT) - exp(-h1 / ATMO_MIE_HEIGHT)) / (h1 - h0);
    vec3 extinction = ATMO_RAYLEIGH_SCATTER * exp(-0.5 * (h0 + h1) / ATMO_RAYLEIGH_HEIGHT)
                    + ATMO_MIE_EXTINCT * mie * (1.0 + AERIAL_PERSPECTIVE_RAIN * fogRainFactor());
    return extinction * (BLOCKS_TO_KM * AERIAL_PERSPECTIVE_SCALE * LOOK_FOG_DENSITY);
}

vec3 fogAerialTransmittance(float endY, float scenicDist, float outdoor) {
    return exp(-fogAerialExtinction(cameraPosition.y, endY) * (scenicDist * outdoor));
}

/*
 * 地平線より下の虚空 (描画距離の外) の視線の透過率。仮想の地面までの距離 groundDist まで、描画距離の中の地形と同じ式で積む
 * 空中遠近は全区間、もやと地表の霧は描画距離の外の区間だけ (中の区間は composite1_a / composite19 が空の画素に積む)
 */
vec3 fogVoidTransmittance(vec3 dir, float groundDist) {
    float R = min(fogRenderDistance(), groundDist);
    float invD = fogScenicInvD();
    float yC = cameraPosition.y;
    float yR = yC + dir.y * R;
    float yG = yC + dir.y * groundDist;
    float scenicG = fogScenicDistance(groundDist, invD);
    vec3 od = fogAerialExtinction(yC, yG) * scenicG;
    FogMedium m = fogMedium();
    od += m.haze * (scenicG - fogScenicDistance(R, invD)) * fogHazeProfileMean(yR, yG, m.hazeTop);
    od += fogLocalDepth(m, yR, yG, groundDist - R, fogNearRampLength(R, groundDist, FOG_GROUND_NEAR_CLEAR), vec2(1.0));
    return exp(-od);
}
#endif

/*
 * 反射の経路 (反射面から反射の先まで) のフォグ (空中遠近と高さフォグ)。radiance T + S で掛ける
 * 画面を読む反射は composite19 のフォグより前の色を読み、composite19 はカメラから反射面までしか掛けないので、
 * 霧で霞んだ景色の水面の映り込みだけがくっきりして上下で分かれて見えた
 * surfacePlayer: 反射面, R: 反射の向き, surfaceDist: カメラから反射面までの距離 (景色の成分の写像は視線から続ける),
 * len: 反射面から反射の先までの距離 (空へ抜けたら fogRenderDistance())。影は見ない (洞窟度で近似)
 */
void reflectionFogTerms(vec3 surfacePlayer, vec3 R, float surfaceDist, float len, out vec3 T, out vec3 S) {
    T = vec3(1.0);
    S = vec3(0.0);
#if defined HAS_SKY
    if (len <= 0.0) return;
    float outdoor = 1.0 - getCaveFactor();
    FogLighting fl = fogLightingSetup(R);
    float y0 = cameraPosition.y + surfacePlayer.y;
    float invD = fogScenicInvD();
    float scenic = fogScenicDistance(surfaceDist + len, invD) - fogScenicDistance(surfaceDist, invD);
    T = exp(-fogAerialExtinction(y0, y0 + R.y * len) * scenic * mix(AERIAL_OUTDOOR_MIN, 1.0, outdoor));
    S = fl.air * (1.0 - T) * outdoor;
    vec4 f = fogAnalyticPath(surfacePlayer - R * surfaceDist, R, surfaceDist, surfaceDist + len, fl, outdoor, max(outdoor, 0.05), 1.0);
    T *= f.a;
    S = S * f.a + f.rgb;
#endif
}

/*
 * 空への反射 (len は描画距離) のフォグ。空中遠近ともやだけで、地表の霧と霧の層は掛けない
 * composite2 は全画素のパスで、reflectionFogTerms の地表の霧と霧の層の分 (reflectionAt が引く applyReflectionFog にも入る) を足すと
 * ローカルメモリの配列が +260 バイト増え、水の無い画素も含めて +6 ms 以上遅くなった。composite2 は REFLECTION_FOG_SKY_ONLY を定義して
 * applyReflectionFog もこの軽い版にする。composite2 に足す時は asm の lmem (gl_compile_check.py --asm) を見る
 */
void reflectionFogTermsSky(vec3 surfacePlayer, vec3 R, float surfaceDist, float len, out vec3 T, out vec3 S) {
    T = vec3(1.0);
    S = vec3(0.0);
#if defined HAS_SKY
    float outdoor = 1.0 - getCaveFactor();
    FogLighting fl = fogLightingSetup(R);
    float y0 = cameraPosition.y + surfacePlayer.y;
    float y1 = y0 + R.y * len;
    float invD = fogScenicInvD();
    float scenic = fogScenicDistance(surfaceDist + len, invD) - fogScenicDistance(surfaceDist, invD);
    T = exp(-fogAerialExtinction(y0, y1) * scenic * mix(AERIAL_OUTDOOR_MIN, 1.0, outdoor));
    S = fl.air * (1.0 - T) * outdoor;
    FogMedium m = fogMedium();
    float hazeT = exp(-m.haze * scenic * fogHazeProfileMean(y0, y1, m.hazeTop));
    T *= hazeT;
    S = S * hazeT + fogHazeRadiance(fl, outdoor, max(outdoor, 0.05)) * (1.0 - hazeT);
#endif
}

vec3 applyReflectionFog(vec3 radiance, vec3 surfacePlayer, vec3 R, float surfaceDist, float len) {
    vec3 T, S;
#ifdef REFLECTION_FOG_SKY_ONLY
    reflectionFogTermsSky(surfacePlayer, R, surfaceDist, len, T, S);
#else
    reflectionFogTerms(surfacePlayer, R, surfaceDist, len, T, S);
#endif
    return radiance * T + S;
}

// 描画距離端のフォグ率 [0,1] (1 = 完全に空へ溶ける)
float getBorderFog(vec3 playerPos) {
#ifdef BORDER_FOG
    float d = length(playerPos.xz) / far;
    return smoothstep(BORDER_FOG_START, 1.0, d);
#else
    return 0.0;
#endif
}

// 地形が描画距離端で溶ける先の色 (空のピクセルと同じ値)
vec3 getBorderFogColor(vec3 dir) {
    return skyBelowHorizon(dir, getSkyRadiance(dir));
}

#endif
