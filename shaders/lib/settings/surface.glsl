#ifndef SETTINGS_SURFACE_GLSL
#define SETTINGS_SURFACE_GLSL

// 太陽影 / GI (surface モジュール)
const int shadowMapResolution = 4096; // [1024 2048 3072 4096 6144 8192]
const float shadowDistance = 192.0; // [64.0 96.0 128.0 160.0 192.0 256.0 320.0 384.0 512.0 768.0 1024.0 1536.0 2048.0]
const float shadowDistanceRenderMul = 1.0; // [-1.0 1.0]
const float shadowIntervalSize = 2.0;
const float entityShadowDistanceMul = 0.5; // [0.25 0.5 0.75 1.0]
const float sunPathRotation = -30.0; // [-60.0 -50.0 -40.0 -30.0 -20.0 -10.0 0.0 10.0 20.0 30.0 40.0 50.0 60.0]
#define SHADOW_DISTORT_MODE 1 // [0 1] 影マップの解像度の割り振り 0=中心に集中 (端で距離の 2 乗に粗くなる) 1=対数 (足元は 0 と同じ細かさで、距離に比例して粗く)
// 0.7 (使う面積 49%) は、影の距離 2048・解像度 6144 で 1.0 より 1〜1.7 ms 軽い。0.5 にしても軽くなるのは 0.3〜0.7 ms で、128〜2048 ブロックの影が 0.7 の 1.4〜1.5 倍粗くなる
#define SHADOW_LOD_MAP_SCALE 0.7 // [0.5 0.6 0.7 0.8 0.9 1.0] LOD の時に影マップを使う幅 (SHADOW_DISTORT_MODE 1)。足元の細かさは変えず、真ん中のこの幅だけを使い、外は描かないので影パスが軽くなる。小さいほど軽く、中間から遠くが粗い
#define SHADOW_FILTER 2 // [0 1 2] 0=ハード 1=PCF 2=PCSS
#define SHADOW_SAMPLES 12 // [4 8 12 16 24 32]
#define SHADOW_SOFTNESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0]
#define SHADOW_LOD // 影と GI の LOD の総スイッチ (OFF は SHADOW_PROP_LOD・SHADOW_BACK_FACE_LOD・GI_SKY_COARSE も外す、lib/settings/internal.glsl)。遠い画素の影の読みの LOD: テクセルの粗い画素は PCSS の探索をやめ、少ない点の PCF にする (SHADOW_FILTER が PCF か PCSS の時)
#define SHADOW_LOD_TEXEL 0.25 // [0.1 0.15 0.25 0.35 0.5 0.75 1.0] 影の読みの LOD を始める影マップのテクセルの大きさ (ブロック)。小さいほど近くから省く
#define SHADOW_LOD_BAND 0.5 // [0.0 0.25 0.5 1.0] LOD の境目を画素ごとにずらす幅 (SHADOW_LOD_TEXEL に対する比)。0 で境目が線になる
#define SHADOW_LOD_SAMPLE_DIV 4 // [1 2 4 8] LOD の画素の影のサンプル数 = SHADOW_SAMPLES をこの数で割った数 (最低 4)
#define SHADOW_PROP_LOD // 遠くの小物 (草・花・作物) を影パスで描かない。影マップの 1 テクセルに満たず、書いてもちらつくだけで影パスのラスタが増える
#define SHADOW_PROP_TEXEL 0.5 // [0.25 0.5 0.75 1.0 1.5 2.0] 小物の影を描かなくなる影マップのテクセルの大きさ (ブロック)。小さいほど近くから省く
//#define SHADOW_BACK_FACE_LOD // 太陽から見て裏を向いた不透明の地形の面を影パスで描かない (Iris は影パスの裏面カリングを外している)。閉じた形の影は表の面で決まるので変わらないが、表の面が描かれない所 (読み込み中のチャンク) では裏の面が塞いでいた光が抜ける
#define SUN_SHADOW_STRENGTH 1.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0] 太陽の影の濃さ 0=影なし 1=真っ暗な影
#define MOON_SHADOW_STRENGTH 1.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0] 月 (エンドの光も) の影の濃さ 0=影なし 1=真っ暗な影
#define SHADOW_COLORED // 半透明ブロックの色付き影
#define SHADOW_COLORED_SATURATION 1.5 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 色付きガラスなど水以外の半透明を通る太陽・月の光 (色付きの影と光芒) の色の濃さ (輝度を保つ) 0=色なし
#define TRANSLUCENT_BLOCK_MATERIAL 2 // [0 1 2] 透過ブロックの質感 0=テクスチャのまま 1=つるつる 2=リアル
#define TRANSLUCENT_BLOCK_DETAIL_QUALITY 0 // [0 1] リアルの透過ブロックの描画品質 0=軽量 1=詳細
//#define GLASS_REAL_HIGHLIGHTS // リアルのガラスにバニラの内側の白い筋を残す
#define TRANSLUCENT_BLOCK_REFRACTION_MODE 1 // [0 1 2] 透過ブロックの屈折 0=簡易 1=厚みを考慮 2=厚みと側面を詳細に
#define TRANSLUCENT_BLOCK_REFRACTION_TRACE // 透過ブロックを通る光路をボクセルで辿る
#define GLASS_SMOOTH_FRAME false // [false true 2 3] 透明ガラスの枠。false=標準 true=つるつるでも標準の枠 2=手前の輪郭 3=奥まで
#define GLASS_STAINED_DENSITY 0.67 // [0.00 0.25 0.50 0.67 0.80 1.00 1.25 1.50 2.00] 色付きガラスの吸収係数の倍率
#define GLASS_STAINED_COLOR_SOURCE 0 // [0 1] 色付きガラスの色 0=設定 1=テクスチャ
#define GLASS_REFLECTANCE_PRESET 1 // [0 1 2 3 4] 反射コート 0=カスタム 1=なし 2=遮熱ガラスの街 3=ミラーのビル 4=すべて鏡
#define GLASS_REFLECTANCE_C_CLEAR 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 普通のガラスと板ガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_TINTED 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 遮光ガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_WHITE 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 白のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_ORANGE 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 橙色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_MAGENTA 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 赤紫色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_LIGHT_BLUE 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 空色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_YELLOW 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 黄色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_LIME 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 黄緑色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_PINK 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 桃色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_GRAY 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 灰色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_LIGHT_GRAY 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 薄灰色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_CYAN 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 青緑色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_PURPLE 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 紫色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_BLUE 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 青色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_BROWN 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 茶色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_GREEN 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 緑色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_RED 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 赤色のガラスの反射率 (%)
#define GLASS_REFLECTANCE_C_BLACK 4 // [0 2 4 6 8 10 15 20 25 30 40 50 60 70 80 90 95 100] 黒色のガラスの反射率 (%)
#define GLASS_DYE_WHITE_R 0.98 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 0.98 1.00]
#define GLASS_DYE_WHITE_G 0.98 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 0.98 1.00]
#define GLASS_DYE_WHITE_B 0.98 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 0.98 1.00]
#define GLASS_DYE_ORANGE_R 0.98 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 0.98 1.00]
#define GLASS_DYE_ORANGE_G 0.50 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_ORANGE_B 0.11 // [0.00 0.05 0.10 0.11 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_MAGENTA_R 0.78 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.78 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_MAGENTA_G 0.31 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.31 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_MAGENTA_B 0.75 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_LIGHT_BLUE_R 0.23 // [0.00 0.05 0.10 0.15 0.20 0.23 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_LIGHT_BLUE_G 0.70 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_LIGHT_BLUE_B 0.85 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_YELLOW_R 1.00 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_YELLOW_G 0.85 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_YELLOW_B 0.24 // [0.00 0.05 0.10 0.15 0.20 0.24 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_LIME_R 0.50 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_LIME_G 0.78 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.78 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_LIME_B 0.10 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_PINK_R 0.95 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_PINK_G 0.55 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_PINK_B 0.67 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.67 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_GRAY_R 0.28 // [0.00 0.05 0.10 0.15 0.20 0.25 0.28 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_GRAY_G 0.31 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.31 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_GRAY_B 0.33 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.33 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_LIGHT_GRAY_R 0.62 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.62 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_LIGHT_GRAY_G 0.62 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.62 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_LIGHT_GRAY_B 0.59 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.59 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_CYAN_R 0.09 // [0.00 0.05 0.09 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_CYAN_G 0.61 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.61 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_CYAN_B 0.61 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.61 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_PURPLE_R 0.54 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.54 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_PURPLE_G 0.20 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_PURPLE_B 0.72 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.72 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_BLUE_R 0.24 // [0.00 0.05 0.10 0.15 0.20 0.24 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_BLUE_G 0.27 // [0.00 0.05 0.10 0.15 0.20 0.25 0.27 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_BLUE_B 0.67 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.67 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_BROWN_R 0.51 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.51 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_BROWN_G 0.33 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.33 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_BROWN_B 0.20 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_GREEN_R 0.37 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.37 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_GREEN_G 0.49 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.49 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_GREEN_B 0.09 // [0.00 0.05 0.09 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_RED_R 0.69 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.69 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_RED_G 0.18 // [0.00 0.05 0.10 0.15 0.18 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_RED_B 0.15 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_BLACK_R 0.11 // [0.00 0.05 0.10 0.11 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_BLACK_G 0.11 // [0.00 0.05 0.10 0.11 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define GLASS_DYE_BLACK_B 0.13 // [0.00 0.05 0.10 0.13 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define ENTITY_SHADOWS // エンティティの太陽影
#define BLOCK_ENTITY_SHADOWS // ブロックエンティティの太陽影
#define SCREEN_SPACE_SHADOWS // 太陽影のスクリーンスペース接触影
#define AO_MODE 2 // [0 1 2] 0=なし 1=SSAO 2=GTAO
#define AO_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0]
#define GI_MODE 3 // [0 1 2 3] 0=なし 1=RSM 2=SSGI 3=ボクセル RT
#define WATER_OFFSCREEN_GI // 画面に映らない水底の間接光をブロックの面ごとに蓄積する
#define WATER_OFFSCREEN_GI_QUALITY 1 // [1 2] 1=参照が軽い行の表、2=小さい表を直接参照
//#define GI_ENTITY_OCCLUSION // エンティティが近距離の照り返しと空のレイを遮る
#define GI_SAMPLES 2 // [1 2 4 8]
#define GI_STRENGTH 2.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 6.0 8.0] 既定 2 は、地面の照り返しを GI に置き換える (GI_GROUND_REPLACE) と暗くなる日陰・地面を向く面の明るさを補うため。方式ごとの効きは lib/surface/gi.glsl GI_MODE_GAIN
#define GI_MULTI_BOUNCE 1.0 // [0.0 0.25 0.5 0.75 1.0] 多重反射: GI のレイが当たった面に前フレームの GI を返す量 (フレームを重ねて反射の回数が増える) 0=1 回だけ
#define GI_SKY_BOUNCE_STRENGTH 1.25 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 1.75 2.0 2.5 3.0] 太陽・月・空の光が GI のレイの当たった面で照り返す量 0=照り返しなし
#define GI_SKY_BOUNCE_SATURATION 1.3 // [0.0 0.25 0.5 0.75 1.0 1.15 1.3 1.5 1.75 2.0 2.5 3.0] 太陽・月・空の光の照り返しに乗る面の色の濃さ (輝度をなるべく保つ) 0=灰色
#define GI_BLOCK_BOUNCE_STRENGTH 1.25 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 1.75 2.0 2.5 3.0] ブロックライトが GI のレイの当たった面と floodfill の壁 (BLOCKLIGHT_BOUNCE) で照り返す量 0=照り返しなし
#define GI_BLOCK_BOUNCE_SATURATION 1.3 // [0.0 0.25 0.5 0.75 1.0 1.15 1.3 1.5 1.75 2.0 2.5 3.0] ブロックライトの照り返し (GI と floodfill の壁) に乗る面の色の濃さ (輝度をなるべく保つ) 0=灰色
#define GI_BOUNCE_TEXTURE // 画面の外の照り返しの色 (ボクセルの当たり・floodfill の壁・発光ブロックの面・反射体) を、今のリソースパックのテクスチャとバイオームの色から影パスで取る。OFF はバニラのテクスチャの表の色
#define GI_SKY_OCCLUSION 0.5 // [0.0 0.25 0.5 0.75 1.0] SSGI / ボクセル RT で空の光を GI のレイの遮蔽 (向きあり) にする割合 0=スカイライトだけ (向きなし)
//#define GI_VANILLA_SKYLIGHT // バニラのスカイライト (ライトマップの空の明るさ) を環境光・空の遮り・GI の重みに使う。OFF は空の光をボクセルのレイだけで決める (洞窟の穴や窓の周りに光が回り込まない)
#define GI_SKY_RAY_DISTANCE 48 // [32 48 64 96 128 192 256] GI_VANILLA_SKYLIGHT が OFF の時、空を遮るものを探すレイの長さ (ブロック)。より遠くの遮るものは空を遮らない
#define GI_SKY_COARSE // GI_VANILLA_SKYLIGHT が OFF のボクセル RT で、空のレイの照り返しが届く距離より先を粗いセルで辿る。OFF は細かいセルのまま GI_SKY_RAY_DISTANCE まで辿る (重い)
#define GI_SKY_HEIGHTFIELD // GI_VANILLA_SKYLIGHT が OFF の時、空のレイの GI_SKY_RAY_DISTANCE より先を列の高さ (一番上の遮るブロック) で窓の外のボクセルの届く範囲まで辿り、遠くの山や谷の壁で空を遮る (VOXEL_FAR_RANGE が 0 では効かない、lib/light/sky_height.glsl)
#define VOXEL_RAY_LOD_GI_FINE 32 // [16 24 32 48 64] VOXEL_RAY_LOD_MODE が 2 の時、近い着色点のボクセル GI のレイを細かいセルで辿る長さ (ブロック)。その先は粗いセル
#define GI_GROUND_REPLACE 1.0 // [0.0 0.25 0.5 0.75 1.0] 空の環境光の灰色の地面の照り返しを GI (実際の地面の色) に置き換える割合 0=置き換えない (二重に数える)
#define GI_RES 2 // [1 2] GI 解像度の分母
#define GI_DENOISE 3 // [0 1 2 3 4] 0=なし 1=時間 2=時間+空間 3=時間+空間+蓄積の後の空間 (deferred12) 4=3 に倍の幅の段を足す (deferred13)
#define GI_HISTORY_MAX 64 // [8 16 32 64 128] GI の時間方向の蓄積に使う過去のフレーム数の上限。長いほど静止時の揺れが減る (光の変化は GI_RESPONSE_STRENGTH の検出で追う)
#define GI_HISTORY_STRETCH 4 // [1 2 4 8] 1 フレームの揺れが大きい所 (光の当たりが稀な暗所、空の小さな開口の奥) だけ、GI_HISTORY_MAX をこの倍まで伸ばす。1=伸ばさない
#define GI_EXTRA_RAYS 2 // [1 2 4] 履歴の短い画素 (振り向いて画面に入った直後、物の陰から出た所) と、光の当たりが稀な画素 (空の小さな開口の奥など) だけ GI のレイをこの倍に増やす (GI のノイズ除去が必要)。1=増やさない
#define GI_RESPONSE_STRENGTH 1.0 // [0.5 0.75 1.0 1.5 2.0] GI の履歴を光の変化で縮める強さ。上げると光を置く・消す時に早く追いつき、揺れが少し増える
#define GI_SHORT_HISTORY 8 // [0 4 8 16] 履歴がこのフレーム数より短い所 (画面の外から入った直後など) は GI を 2 倍の幅でぼかす。0=しない
#define GI_VOXEL_FADE 32 // [8 16 24 32 48 64] ボクセル RT (GI_MODE=3) の範囲の端で GI を外の空の環境光へ溶かす幅 (ブロック)。体積の各軸の長さの 3/8 まで
//#define GI_HIT_REUSE // SSGI / ボクセル RT で、画面に映る GI の当たりの設置光源の光を、光源を数え直さずに着色点の直接光から求める
#define GI_HIT_LIGHTS 16 // [0 8 16 24 32] SSGI / ボクセル RT で、画面の外の GI の当たりが数える設置光源の数の上限 (多いビンは等間隔に拾って比で戻す) 0=全部

// 反射体の反射光 (ガラス・氷・金属・鉱物のブロックが太陽・月・ブロックライトを周りへ跳ね返す)。GI のパスに載る (GI と AO が両方 0 なら無効)
#define REFLECTOR_LIGHT // 反射体の反射光: 窓の形の明るい帯が隣の地面に落ち、金属・鉱物のブロックの色が周りを照らす
#define REFLECTOR_SUN // 太陽・月の光の反射
#define REFLECTOR_BLOCKLIGHT // ブロックライトの反射 (夜・洞窟・屋内)
#define REFLECTOR_STRENGTH 3.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 6.0 8.0] 反射光全体の倍率。光源別・材質別の倍率と掛け合わせる
#define REFLECTOR_SUN_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 2.5 3.0 4.0 6.0 8.0] 太陽・月の反射光にだけ掛ける倍率
#define REFLECTOR_BLOCKLIGHT_STRENGTH 2.5 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 2.5 3.0 4.0 6.0 8.0] 設置光源と手持ち光源の反射光にだけ掛ける倍率
#define REFLECTOR_GLASS_STRENGTH 2.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 6.0 8.0] ガラス・氷の反射光の倍率。1 は板 1 枚 (約 8%)。既定 2 は建築の反射コート・複層ガラス (約 15%) 相当で、全体の強さと合わせて鏡に近い反射
#define REFLECTOR_METAL_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] 金属ブロックの鏡の反射光の倍率。GI が拡散の照り返しとして既に返している分とは別に、鏡の反射が見える強さ
#define REFLECTOR_GEM_STRENGTH 2.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 6.0 8.0] 鉱物ブロック (ラピスラズリ・エメラルド・ダイヤモンド) の反射光の倍率
#define REFLECTOR_GEM_PATTERN // 鉱物ブロックの反射光の模様: 面の凹凸で反射の向きがずれ、受ける面に光の集まる所と散る所ができる
#define REFLECTOR_GEM_PATTERN_STRENGTH 1.5 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0] 鉱物の模様の濃さ
#define REFLECTOR_GEM_PATTERN_BLUR 100 // [25 50 75 100 150 200 300] 鉱物のリアルな反射模様のぼかし (光源の幅を除いた光子の広がり、%)
#define REFLECTOR_METAL_PATTERN // 金属ブロックの反射光の模様。鉱物より凹凸が小さく、穏やか
#define REFLECTOR_METAL_PATTERN_STRENGTH 1.5 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0] 金属の模様の濃さ
#define REFLECTOR_METAL_PATTERN_BLUR 100 // [25 50 75 100 150 200 300] 金属のリアルな反射模様のぼかし (光源の幅を除いた光子の広がり、%)
#define REFLECTOR_PATTERN_MODE 1 // [0 1] 金属・鉱物の模様の作り方 0=まっすぐ (平面の鏡の帯の濃淡) 1=リアル (テクセルごとの面の傾き。平らな所は模様の明暗のまま鏡に近く返り、鉄の縁・鉱石の面は向きを変えて四方へ散る)
#define REFLECTOR_CAUSTIC_STRENGTH 100 // [0 25 50 75 100 125 150 200 300] 反射のコースティクスの模様の濃さ (%)
#define REFLECTOR_PATTERN_SPREAD 6 // [2 4 6 8 12 16 24] リアルな模様の傾きの角度 (度)。鉄の額縁の縁と鉱石の面 (傾きの二乗平均平方根) の法線の傾き
#define REFLECTOR_CAUSTIC_RANGE 24 // [16 24 32 40] リアルな模様の範囲 (ブロック)
#define REFLECTOR_CAUSTIC_CELLS 64 // [32 64 128 256] リアルな模様の反射体の上限
#define REFLECTOR_CAUSTIC_PHOTONS 64 // [32 48 64 128 256] 反射面の 1 辺に並べる光子の数
#define REFLECTOR_CAUSTIC_RESOLUTION 64 // [32 64 128 192 256 384 512 768 1024] 受ける面の 1 ブロックの 1 辺の最大解像度
#define REFLECTOR_CAUSTIC_LOD_LEVELS 3 // [0 1 2 3] 反射光子を距離で粗くする回数。0 は近景の模様だけ
#define REFLECTOR_CAUSTIC_LOD_DISTANCE 80 // [48 64 80 96 128] 反射光子の遠景の上限 (ブロック)
#define REFLECTOR_CAUSTIC_LOD_REDUCTION 2 // [2 4] 遠景の段ごとに光子格子の 1 辺を何分の 1 にするか
#define REFLECTOR_GLASS_CAUSTIC_MODE 0 // [0 1 2 3 4 5 6] ガラス・板ガラスの表面で反射する光の模様
#define REFLECTOR_CAUSTIC_TILES 512 // [512 1024 2048] リアルな模様の受け面タイルの容量
#define REFLECTOR_CAUSTIC_SUN_BLUR 0.65 // [0.0 0.25 0.5 0.65 0.8 1.0 1.5] 太陽・月の円盤で広がる反射光子の足跡の幅の倍率
#define REFLECTOR_CAUSTIC_LIGHTS 1 // [0 1 2 4] リアルな模様を出す設置光源の数 (反射体ごとに近くの明るい順)。手持ち光源は別に両手まで。0=設置光源・手持ち光源はまっすぐの反射
#define WATER_REFLECT_LIGHT // 水面で反射した天体光や点光源の光を天井や壁に映す
#define WATER_REFLECT_LIGHT_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] 水面の反射光の倍率
#define WATER_REFLECT_PHOTONS 16 // [16 32] 水面 1 ブロックの 1 辺の光子の数
#define WATER_REFLECT_CELLS 64 // [64 128 256] 光子を出す水面のセルの上限 (近い順)
#define WATER_REFLECT_RANGE 16 // [8 12 16 24] カメラから水面までの範囲 (ブロック)
// BBS や Iris Uniforms は #define のスライダーを uniform に置き換え、依存する const も外す。次の 4 つは SSBO の配列の大きさや layout の
// 番地に使うので定数式でなければならない。#if に名前が出る設定は置き換えの対象から外れるので、ここで参照して定数のまま残す
#if defined REFLECTOR_CAUSTIC_RANGE
#endif
#if defined REFLECTOR_CAUSTIC_CELLS
#endif
#if defined REFLECTOR_CAUSTIC_LOD_DISTANCE
#endif
#if defined WATER_REFLECT_RANGE
#endif
#define WATER_REFLECT_DISTANCE 8 // [4 6 8 12 16 24 32 48 64] 水面から受け面までの光路長 (ブロック)。長いほど遠い壁・天井に届くが、光子のレイが長くなり重い
#define REFLECTOR_DISTANCE 32 // [16 24 32 48 64] 太陽・月の反射光が届く距離 (ブロック)。窓の高さ = 地面に落ちる距離 (太陽高度 45 度)
//#define REFLECTOR_BOUNCE // 反射光が当たった先の照り返し: 反射光に照らされた面が、ほかの光と同じく周りを照らす (高で +0.4〜1.5 ms)。余弦分布のレイが小さな帯にまれに当たる点のノイズが出るので既定は OFF
#define REFLECTOR_REREFLECT // 反射光の再反射: 太陽・月の反射光がもう 1 枚の反射体の面で反射する (縦の面と上面)
#define REFLECTOR_BOUNCES 2 // [0 1 2 3] 反射光が当たった先で照り返す・再反射する回数の上限。0=最初の反射だけ
#define REFLECTOR_FOG // 空気中の反射光の光芒: 霧・もやの中で反射光の通り道が光る (VL が ON の時)
#define REFLECTOR_WATER_FOG // 水中の反射光の光芒: 水の中で反射光の通り道が光る (VL が ON の時)
#define REFLECTOR_ENTITY_SHADOWS // 反射光にもプレイヤーなどエンティティの影を付ける (ボクセルのレイの光と同じ遮り)
#define REFLECTOR_BLOCKLIGHT_COUNT 2 // [1 2 3 4] ブロックライトの反射を求める光源の数 (受ける点のビンの明るい順)
//#define REFLECTOR_GLINT // 金属・鉱物ブロックの面のキラキラ: テクセルごとの細かい面が太陽・灯りの像を映し、歩くと点が入れ替わる
#define REFLECTOR_GLINT_STRENGTH 0.75 // [0.0 0.25 0.5 0.75 1.0] キラキラの強さ。照り返しの平均は変えず、テクセルごとの明るさのばらつきだけを上げる

// マテリアル / 水 / 反射 (surface モジュール)
#define PBR_FORMAT 0 // [0 1] 0=なし 1=labPBR
#define NORMAL_MAPPING // リソースパックの法線マップ
#define GENERATED_NORMALS // テクスチャからの法線自動生成 (PBR なしのとき)
#define GENERATED_NORMAL_STRENGTH 1.5 // [0.5 0.75 1.0 1.25 1.5 1.75 2.0 2.5 3.0] 自動法線の凹凸の強さ。テクスチャの解像度によらず、16 テクセル/ブロックの絵の強さを 1 とする
#define GENERATED_NORMAL_ENTITIES // エンティティ (モブ・防具・手に持った物・落ちたアイテム) にも自動法線を付ける
#define ALBEDO_CONCRETE_STRENGTH 1.0 // [0.5 0.75 1.0 1.25 1.5 1.75 2.0 2.5 3.0 4.0] コンクリート・コンクリートパウダーの反射率の倍率 (見た目と照り返しの両方。色相と色の濃さを保ち、各成分 0.9 で止める)
#define ALBEDO_WOOL_STRENGTH 1.0 // [0.5 0.75 1.0 1.25 1.5 1.75 2.0 2.5 3.0 4.0] 羊毛・カーペット・ベッドの反射率の倍率
#define ALBEDO_TERRACOTTA_STRENGTH 1.0 // [0.5 0.75 1.0 1.25 1.5 1.75 2.0 2.5 3.0 4.0] テラコッタ・彩釉テラコッタの反射率の倍率 (ブロックの平均の色に対する比を保って掛け、明るくしきれない分は彩度で足す)
#define ALBEDO_DYED_STRENGTH 1.0 // [0.5 0.75 1.0 1.25 1.5 1.75 2.0 2.5 3.0 4.0] 旗・火の付いていないロウソク・シュルカーボックスの反射率の倍率
#define AUTO_METAL_PARTS // 一部だけ金属のブロック (レール・鉄格子・鎖・ランタンの枠・ホッパー) と、金属の道具・防具を、金属の画素だけ金属にする (PBR なしのとき)
//#define POM // 視差オクルージョンマッピング
#define POM_DEPTH 0.25 // [0.05 0.1 0.15 0.2 0.25 0.3 0.4 0.5 0.75 1.0]
#define POM_SAMPLES 32 // [16 32 48 64]
#define POM_SHADOW // POM の自己影
#define SSS // 葉・草・雪などの表面下散乱
#define SSS_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0]
#define ENTITY_SSS // プレイヤーとモブの表面下散乱
#define ENTITY_SSS_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0]
#define WAVING_PLANTS
#define WAVING_LEAVES
#define RAIN_PUDDLES // 雨の水たまり
//#define PUDDLE_CAUSTICS // 水たまりが壁や天井へ返す揺れる光
#define PUDDLE_AMOUNT 0.4 // [0.0 0.05 0.1 0.15 0.2 0.25 0.3 0.35 0.4 0.5 0.6 0.7 0.8 1.0] 雨が降りきった時に水たまりが覆う地面の割合 (Nostalgia は 0.37 相当)
#define PUDDLE_SIZE 0.75 // [0.25 0.3 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0] 水たまりの大きさの倍率 (0.5 で 1 つが 1-5 ブロック程度)
#define RAIN_WETNESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0] 雨に濡れた地面の暗さ・つやの強さ
#define PUDDLE_RIPPLES 1.0 // [0.0 0.5 1.0 1.5 2.0 3.0 4.0 5.0] 水たまりに落ちる雨の波紋の強さ
#define RAIN_WET_MODE 1 // [0 1] 地面の濡れ方。0=標準 (一様な艶) 1=水膜 (素材の吸水で暗くし、薄い水膜の斑で艶を出す)
#define RAIN_WET_DETAIL_MODE 0 // [0 1] 濡れた地面の艶の細かさ (水膜のとき)。0=テクスチャの画素にそろえる 1=なめらか
#define RAIN_WET_EXPOSURE_MODE 2 // [0 1 2] 雨の届く範囲 (水膜のとき)。0=天空光 1=天空光の境 (屋根の縁で切る) 2=上のブロック (ガラス・葉の屋根も雨を遮る。記録の外は 1)
#define RAIN_WET_WIND // 写実の雨粒の風に合わせ、屋根の風上の内側まで濡らし、真上が開いた所も濡らす (雨の届く範囲が「上のブロック」のとき)
#define RAIN_WET_EDGE_MODE 0 // [0 1] 濡れと乾きの境と雨粒の跡 (水膜のとき)。0=テクスチャの画素にそろえる 1=なめらかな境と丸い跡
#define RAIN_WET_EDGE_WIDTH 150 // [0 6 12 25 35 50 75 100 125 150] 濡れた所と乾いた所の境のぼかしの幅 (cm、水膜のとき)
#define RAIN_WET_FULL_TIME 200 // [0 100 150 200 300 400] 降り続いて地面全体が濡れるまでの時間 (RAIN_WET_HALFLIFE に対する %、既定は 60 秒)。0 で雨粒の跡が残る
#define RAIN_WET_REFLECTANCE_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0] 水膜が反射の鋭さと強さを変える割合 (水膜のとき)
#define RAIN_WET_GLINT_STRENGTH 50 // [0 10 20 35 50 75 100] テクセルごとの水膜の艶の差の強さ (%、水膜の艶をテクスチャにそろえるとき)
#define RAIN_WET_GLOSS_MIN 50 // [0 10 20 32 40 50 60 70 80 90 95 100] 水膜が張りきった後の艶の薄い所の強さ (%)。上限を超えない
#define RAIN_WET_GLOSS_MAX 95 // [0 10 20 32 40 50 60 70 80 90 95 100] 水膜が張りきった後の艶の濃い所の強さ (%)
#define PUDDLE_RIPPLE_MODE 1 // [0 1] 水たまりの波紋の描き方。0=定型 (セルに 2 つの輪) 1=解析 (着水ごとに位置を変え、量・速さ・距離を設定で変える)
#define PUDDLE_RIPPLE_COUNT 2 // [0 1 2 3 4] 波紋の量 (解析のとき)。同じ広さに落ちる雨粒の数の倍率
#define PUDDLE_RIPPLE_SPEED 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0] 波紋が広がる速さの倍率 (解析のとき)。1.0 は水深 2 cm の毛管重力波の速さ
#define PUDDLE_RIPPLE_REACH 1.0 // [0.5 0.75 1.0 1.5 2.0] 波紋が弱まるまでの距離の倍率 (解析のとき)。大きいほど重い
#define PUDDLE_RIPPLE_WAVELENGTH 1.0 // [0.5 0.75 1.0 1.25 1.5] 波紋の輪の間隔の倍率 (解析のとき)
#define PUDDLE_RIPPLE_DAMPING 1.0 // [0.5 0.75 1.0 1.5 2.0] 波紋の弱まり方 (解析のとき)。大きいほど広がる途中で早く薄くなる
#define PUDDLE_CLUSTER_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0] 水たまりの集まり方 (分散度)。小さいほど地面に均等に散り、大きいほど所々にまとまる
#define PUDDLE_SHARD_AMOUNT 0 // [0 1 2 3 4 5 8 12] 細かい水たまり (破片) が覆う地面の割合 (%)。主な水たまりの周りの窪みに多い
#define PUDDLE_SHARD_SIZE 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0] 細かい水たまりの大きさの倍率
//#define PUDDLE_SHARD_RIPPLES // 細かい水たまりにも雨の波紋を入れる
#define PUDDLE_DEPTH_SHADE 1.0 // [0.0 0.5 1.0 1.5 2.0 3.0] 水たまりの深さの濃淡 (水膜のとき)。深い所ほど濁りで地面の模様が隠れて暗い。0 は濡れた地面と水面の反射だけ
#define PUDDLE_PERMEABLE_GROUND 10 // [0 5 10 25 50 100] 砂・砂利・草の上に溜まる水たまりの量 (ほかの地面に対する %、水膜のとき)。水が染み込むので普通の雨ではほとんど溜まらない
#define PUDDLE_EDGE_MODE 0 // [0 1] 水たまりの縁 (水膜のとき)。0=テクスチャの画素にそろえる 1=なめらか
#define PUDDLE_EDGE_SOFTNESS 1.0 // [0.5 1.0 1.5 2.0 3.0 4.0] 水たまりの縁のぼかしの倍率 (水膜のとき)
// 濡れ (rainWetness) の時定数 (秒)。shaders.properties のカスタム uniform が読む。雨の雲とフォグもこの濡れに従う
#define RAIN_WET_HALFLIFE 30 // [5 10 15 20 30 40 60 90 120] 濡れる時間の基準 (秒)
#define RAIN_DRY_HALFLIFE 40 // [5 10 15 20 30 40 60 90 120] 止んでから濡れが半分まで乾く時間
#define EMISSION_STRENGTH 1.0 // [0.0 0.1 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 6.0 8.0] 光源ブロックの発光部分の明るさ (上げるほど芯が白く飛び、周りのにじみが広がる)
//#define EMISSION_GLARE // 光源ブロックの発光部分を 4 倍に明るくして白飛びさせ、白を超えた分を細かい光 (ブルーム・レンズ) として残す
#define EMISSION_TORCH_BRIGHTNESS 1.0 // [0.0 0.1 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] たいまつ (魂・レッドストーン・銅を含む) の光っている部分の見た目の明るさ
#define EMISSION_FIRE_BRIGHTNESS 1.0 // [0.0 0.1 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 炎 (火・魂の火・キャンプファイヤー・ロウソク) の見た目の明るさ
#define EMISSION_LANTERN_BRIGHTNESS 0.75 // [0.0 0.1 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] ランタン (魂・銅を含む) の光っている部分の見た目の明るさ
#define EMISSION_BLOCK_BRIGHTNESS 0.75 // [0.0 0.1 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 光源ブロック (グロウストーン・シーランタン・レッドストーンランプ・ジャック・オ・ランタンなど) の見た目の明るさ
#define EMISSION_BEACON_BRIGHTNESS 0.05 // [0.0 0.05 0.1 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] ビーコンのブロックとビームの見た目の明るさ
#define EMISSION_BEACON_SCATTER // ビーコンの光線を大気の散乱として描く (見る向き・霧・雨で明るさが変わり、霧の中では周りがにじむ)。OFF は一定の明るさの細い線
#define EMISSION_BEACON_SCATTER_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0] 霧や雨の中で光線の周りが照らされてにじむ強さ
#define EMISSION_CHARGED_CREEPER_BRIGHTNESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 帯電したクリーパーとウィザーの防壁の電気の渦の見た目の明るさ (0 でバニラと同じ明るさ。周りを照らす光は CHARGED_CREEPER_LIGHT)
#define CREAKING_EYE_BRIGHTNESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0] クリーキングの目の橙〜赤の発光の明るさ (0 で光らせない。周りは照らさない)
#define FIREWORK_GLOW // 花火の火花などの自己発光のパーティクルと花火の閃光を、色を保ったまま明るく光らせてブルームでにじませる。遠くの小さな火花も消えない大きさと明るさを保つ
#define FIREWORK_GLOW_STRENGTH 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] 光るパーティクルの明るさ
#define FIREWORK_TWINKLE_STRENGTH 0.3 // [0.0 0.1 0.2 0.3 0.4 0.5 0.75 1.0] 光るパーティクルの瞬き (明るさの揺らぎ) の強さ
#define LAVA_BRIGHTNESS 5.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 2.5 3.0 4.0 5.0] 溶岩の見た目の明るさ (表示だけ。0 で持ち上げなし、1 増やすごとに +100%。1 を超えると明るく淡い橙へ寄り、5 で根元の照り返しと同じくらい。周りへの光は変わらない)
#define LAVA_BLOOM 0.25 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 2.5 3.0 4.0 5.0] 溶岩のブルームの強さ (0 で他の物と同じ、1.0 でブルームの元を 10 倍)
#define LAVA_LIGHT 2.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0] 溶岩が周りの地形を照らす光の強さ (溶岩の面も周りから受ける光の分だけ少し明るくなることがある)
#define WATER_WAVES
#define WATER_WAVE_HEIGHT 1.0 // [0.0 0.1 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 風速から決まる波の高さに掛ける倍率
#define WATER_WAVE_LENGTH 1.0 // [0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0] 波長の倍率
#define WATER_WIND_SPEED 6.0 // [0.5 1.0 2.0 3.0 4.0 5.0 6.0 7.0 8.0 10.0 12.0 15.0 20.0 25.0] 海の風速 (m/s)。強いほど長く高い波と白波
#define WATER_CHOPPINESS 1.5 // [0.0 0.5 1.0 1.5 2.0 2.5 3.0 4.0 5.0] 波頭の尖り
#define WATER_RIPPLES 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] さざ波 (1 ブロックより短い波) の強さ
#define WATER_RAIN_RIPPLE_COUNT 2 // [-1 0 1 2 3 4] 水面に落ちる雨粒の数の倍率。-1=無効、0=従来の少ない波紋
#define WATER_FOAM 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] 泡 (沖の白波) の量
#define WATER_GLITTER // 画素より細かいさざ波が太陽・月を映す点のきらめき (OFF は滑らかな照り返し)
#define WATER_NEAR_GLINT // 近くの日向の水面では、画素の大きさでなく実寸の径を持つ点で太陽を映す
#define WATER_GLITTER_DENSITY 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] きらめきの点の量の倍率。多いと細かい点が密に、少ないと明るい点がまばらに出る (光の総量は同じ)
#define WATER_GLITTER_NIGHT_DENSITY 0.25 // [0.1 0.15 0.25 0.5 0.75 1.0] 月が光源の夜に掛けるきらめきの点の量の倍率。小さいほど月の道が少ない明るい点になる (光の総量は同じ)
#define WATER_GLITTER_LENGTH 1.0 // [0.5 0.75 1.0 1.5 2.0] きらめきの横長の光の長さの倍率
#define WATER_GLITTER_SINGLE 0.55 // [0.0 0.25 0.55 0.8 1.0] 横に割れずに丸い 1 つの点のまま光る、明るいきらめきの割合
#define WATER_GLITTER_FADE_MS 60 // [0 10 20 30 40 50 60 80 100 120 150 200] きらめきの点が点き始めてから最大になるまで (消え際も同じ) の長さ (ミリ秒)
#define WATER_REFLECT_SCATTER 0.3 // [0.0 0.1 0.2 0.3 0.4 0.5 0.7 1.0] 海の細かい波による水面の映り込みの散らし。0 で鏡、大きいほど映り込みがにじんで空の色に溶ける
#define WATER_LAKE_WAVES 0.3 // [0.0 0.2 0.3 0.4 0.6 0.8 1.0 1.5 2.0] 湖 (海・川以外) の風の強さ (海に対する割合)
#define WATER_RIVER_WAVES 0.4 // [0.0 0.2 0.4 0.6 0.8 1.0 1.5 2.0] 川の風の強さ (海に対する割合)
// 海・湖・川ごとの水 (カメラのバイオームで混ぜる)。倍率は共通の WATER_WAVE_HEIGHT / WATER_CHOPPINESS / WATER_FOG_DENSITY に掛ける
#define WATER_SEA_WAVE_HEIGHT 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 海の波の高さの倍率
#define WATER_LAKE_WAVE_HEIGHT 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 湖の波の高さの倍率
#define WATER_RIVER_WAVE_HEIGHT 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 川の波の高さの倍率
#define WATER_SEA_CHOPPINESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 海の波頭の尖りの倍率
#define WATER_LAKE_CHOPPINESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 湖の波頭の尖りの倍率
#define WATER_RIVER_CHOPPINESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 川の波頭の尖りの倍率
#define WATER_LAKE_REFLECT_SCATTER 0.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.7 1.0] 湖の映り込みの散らし。0 で鏡 (穏やかな湖は対岸がくっきり映る)
#define WATER_RIVER_REFLECT_SCATTER 0.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.7 1.0] 川の映り込みの散らし。0 で鏡
#define WATER_LAKE_TYPE 3 // [0 1 2 3 4] 湖の水の色 0=外洋 (青) 1=沿岸 (緑) 2=澄んだ水 3=湖 (青緑) 4=清流
#define WATER_RIVER_TYPE 4 // [0 1 2 3 4] 川の水の色 0=外洋 (青) 1=沿岸 (緑) 2=澄んだ水 3=湖 (青緑) 4=清流
#define WATER_SEA_ABSORPTION 1.0 // [0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0] 海の吸収の倍率。大きいほど深い所が早く暗く色づく
#define WATER_LAKE_ABSORPTION 1.0 // [0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0] 湖の吸収の倍率
#define WATER_RIVER_ABSORPTION 1.0 // [0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0] 川の吸収の倍率
#define WATER_SEA_TURBIDITY 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] 海の濁り (散乱の倍率)。大きいほど水が白っぽく濁って底が見えにくい
#define WATER_LAKE_TURBIDITY 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] 湖の濁り (散乱の倍率)
#define WATER_RIVER_TURBIDITY 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] 川の濁り (散乱の倍率)
#define WATER_PARALLAX // 水面の視差
#define WATER_REFRACTION 1 // [0 1 2] 0=なし 1=スクリーンスペース 2=レイトレース
#define WATER_REFRACTION_MODE 2 // [0 1 2] 上から見た水の屈折の方式 0=波の分だけ (水底は実際の深さ) 1=端で弱める (屈折のまま画面の端で弱める) 2=ボクセルで辿る (屈折のまま画面外はボクセルで辿る。水底が浅く見える)
#define WATER_REFRACTION_ENTITIES // 画面外の屈折にエンティティの三角形を半解像度で写す
#define WATER_CAUSTICS // 水中のコースティクス
#define WATER_CAUSTICS_STRENGTH 100 // [0 25 50 75 100 125 150 200 300] 水のコースティクスの模様の濃さ (%)
#define WATER_DISPERSION 100 // [0 50 100 150 200 300] 水の分散 (波長で屈折率が違う) の強さ (%)。水底の網目の線の縁と、水中から見た水面の窓の縁が青と橙に分かれる
#define WATER_CHROMATIC_ABERRATION // 水の色収差 (水面越しの景色が波の縁で色ごとにずれる)
#define WATER_CHROMATIC_ABERRATION_STRENGTH 100 // [25 50 100 150 200 300] 水の色収差の強さ (%)
#define WATER_LIGHT_REFRACTION_MODE 1 // [0 1 2]
#define WATER_LIGHT_REFRACTION_RANGE 64 // [64 128 256]
//#define WATER_LIGHT_REFRACTION_LAMPS
//#define WATER_LAMP_CAUSTICS // 水中の点光源の屈折を波で揺らす
//#define WATER_LAMP_IN_CAUSTICS // 水面から入る点光源の屈折を波で揺らす
//#define WATER_TEXTURE // バニラの水テクスチャを重ねる
#define WATER_FOG_DENSITY 1.0 // [0.05 0.1 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 6.0]
#define WATER_TYPE 0 // [0 1 2 3 4] 海の水の色 0=外洋 (青) 1=沿岸 (緑) 2=澄んだ水 3=湖 (青緑) 4=清流
#define WATER_SHAFTS // 水中の光芒を水面の波で揺らす (波の山が光を集めた筋)。VL が要る
#define WATER_SHAFTS_STRENGTH 100 // [25 50 75 100 150 200 300] 水中の光芒の筋の濃さ (%)
#define REFLECTIONS 2 // [0 1 2 3 4] 水面の反射の方式。0=空のみ 1=SSR 2=SSR+ラフ反射 3=SSR+ボクセル補完 4=ボクセルのみ
#define BLOCK_REFLECTIONS -1 // [-1 0 1 2 3 4] ブロックと水たまりの反射の方式。-1=水と同じ 4=ボクセルのみ
#if BLOCK_REFLECTIONS < 0
    #define RAY_BLOCK_REFLECTIONS REFLECTIONS
#else
    #define RAY_BLOCK_REFLECTIONS BLOCK_REFLECTIONS
#endif
#define RAY_HAS_VOXEL_ONLY_REFLECTIONS (REFLECTIONS == 4 || RAY_BLOCK_REFLECTIONS == 4)
#define REFLECTION_VOXEL_TEXTURE 32 // [0 16 32] ボクセルで辿った反射の当たりにテクスチャを付ける範囲 (水平の半径、縦はその半分のブロック)。0=付けない (ブロックの平均の色)。ボクセル補完・ボクセルのみの反射で効く
#if REFLECTION_VOXEL_TEXTURE > 0 && (REFLECTIONS >= 3 || RAY_BLOCK_REFLECTIONS >= 3)
    #define RAY_REFLECTION_VOXEL_TEXTURE REFLECTION_VOXEL_TEXTURE
#else
    #define RAY_REFLECTION_VOXEL_TEXTURE 0
#endif
// 近くの単位面の UV の表 (lib/surface/water_voxel_face.glsl) を作るか
#define RAY_WATER_SHAPE_FACES (WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2)
#define RAY_VOXEL_FACE_TABLE (RAY_REFLECTION_VOXEL_TEXTURE > 0 || RAY_WATER_SHAPE_FACES)
#define SSR_STEPS 24 // [8 12 16 24 32 48 64]
#define REFLECTION_FILTER_STRENGTH 2 // [0 1 2 3] 粗い反射の粒を近くの同じ面と混ぜてならす強さ。0=なし 1=弱 2=中 3=強
#define SPECULAR_SUN_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 6.0 8.0] 昼の太陽の鏡面 (水面・ガラス・金属・水たまり) の明るさ。1 = 太陽の円盤の鏡像どおり
#define SPECULAR_MOON_STRENGTH 1.0 // [0.0 0.1 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 6.0 8.0 12.0 16.0] 夜の月 (エンドの光も) の鏡面の明るさ。1 = 空に描く月の円盤の鏡像どおり
//#define EMISSIVE_REFLECTION_IMAGE_ONLY // 形のある光源は画面の外でも点の照り返しに切り替えず、像だけで映す
#define EMISSIVE_REFLECTION_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0 6.0 8.0] 近くの発光体そのものの映り込みの明るさの倍率
#define SPECULAR_BLOCK_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 6.0 8.0] 設置・手持ち・アイテムなどの光源の鏡面の明るさ。1 = 光源の円盤の鏡像どおり
#define SPECULAR_SPARKLE // 水面・ガラス・金属の照り返しの白く飛んだ所を TAA の外で運び、ブルームとレンズの効果へ届ける

#endif
