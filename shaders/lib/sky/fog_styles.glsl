/*
 * フォグのスタイル (FOG_STYLE, sky モジュール。fog.glsl が読む)
 * スタイルは成分の形と比だけを決める。全体の濃さはルックのプリセット (LOOK_FOG_DENSITY) と FOG_DENSITY が持つ
 * どのスタイルでも、遠景の空気の色は同じ方位の地平線の空に収束し (灰色の霧・距離によらない青みを出さない)、
 * 太陽から離れた方位の虚空と霧の帯は地平線の空より明るくしない
 * 番号: 0 = Ray (物理)、1 = Bliss 風、2 = Nostalgia 風、3 = カスタム (FOG_C_*)
 *   FS_HAZE:        もやの濃さの倍率 (晴れた昼の海面 5e-4 /ブロックに掛ける)
 *   FS_EDGE:        描画距離の端の景色の成分の光学的深さ (大きいほど端が霞む)
 *   FS_HAZE_MORNING / EVENING / NIGHT / DAWN: 時間帯のもやの倍率 (昼 1)
 *   FS_HAZE_TOP / FS_HAZE_SOFT: もやの上端の高さと柔らかさの倍率 (大きいほど高く、上へなだらかに薄れる)
 *   FS_LAYER / FS_LAYER_COVER: 霧の層の濃さと雲量の倍率
 *   FS_GROUND / FS_GROUND_EVENING / FS_GROUND_NIGHT: 地表の霧の倍率 (全体 / 夕 / 夜に掛ける)
 *   FS_FORWARD:     日の当たるもやと霧の前方の輝き (光芒の強さに掛ける)
 *   FS_VL_FAR:      遠くの光芒の重み
 *   FS_PHASE_G1..G3 / FS_PHASE_W2, W3: もやの位相 (Cornette-Shanks の和)
 *   FS_MIST_G:      霧の位相の前方の g
 */
#ifndef SKY_FOG_STYLES_GLSL
#define SKY_FOG_STYLES_GLSL

//@include "/lib/settings.glsl"

/*
 * Ray (物理): 混合層のもや、朝に霧の層と谷霧、端は透過率 0.55
 * Bliss 風: 濃いめのもやと端の霞み、夕方と夜にも地表の霧、霧の層が多い。前方に強い位相で太陽側の霧が光る
 * 夜の地表の霧は Bliss の既定の半分 (夜に何も見えなくならないように)
 * Nostalgia 風: 霧の層なし。もやは上へなだらかに薄れ (指数に近い形)、端は透過率 0.65 の軽い霞み。
 * 朝が最も濃く、夕と夜は薄い。地表の霧は朝と雨だけ
 * カスタム: Ray (物理) の形に、スライダーの倍率を掛ける
 * スタイルを変えても本文が変わらないよう、値は shaders.properties のカスタム uniform から読む
 */
uniform float optFogStyleHaze;
uniform float optFogStyleEdge;
uniform float optFogStyleHazeMorning;
uniform float optFogStyleHazeEvening;
uniform float optFogStyleHazeNight;
uniform float optFogStyleHazeDawn;
uniform float optFogStyleHazeTop;
uniform float optFogStyleHazeSoft;
uniform float optFogStyleLayer;
uniform float optFogStyleLayerCover;
uniform float optFogStyleGround;
uniform float optFogStyleGroundEvening;
uniform float optFogStyleGroundNight;
uniform float optFogStyleForward;
uniform float optFogStyleVlFar;
uniform float optFogStylePhaseG1;
uniform float optFogStylePhaseG2;
uniform float optFogStylePhaseG3;
uniform float optFogStylePhaseW2;
uniform float optFogStylePhaseW3;
uniform float optFogStyleMistG;

#define FS_HAZE optFogStyleHaze
#define FS_EDGE optFogStyleEdge
#define FS_HAZE_MORNING optFogStyleHazeMorning
#define FS_HAZE_EVENING optFogStyleHazeEvening
#define FS_HAZE_NIGHT optFogStyleHazeNight
#define FS_HAZE_DAWN optFogStyleHazeDawn
#define FS_HAZE_TOP optFogStyleHazeTop
#define FS_HAZE_SOFT optFogStyleHazeSoft
#define FS_LAYER optFogStyleLayer
#define FS_LAYER_COVER optFogStyleLayerCover
#define FS_GROUND optFogStyleGround
#define FS_GROUND_EVENING optFogStyleGroundEvening
#define FS_GROUND_NIGHT optFogStyleGroundNight
#define FS_FORWARD optFogStyleForward
#define FS_VL_FAR optFogStyleVlFar
#define FS_PHASE_G1 optFogStylePhaseG1
#define FS_PHASE_G2 optFogStylePhaseG2
#define FS_PHASE_G3 optFogStylePhaseG3
#define FS_PHASE_W2 optFogStylePhaseW2
#define FS_PHASE_W3 optFogStylePhaseW3
#define FS_MIST_G optFogStyleMistG

#endif
