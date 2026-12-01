#ifndef COMMON_CONSTANTS_GLSL
#define COMMON_CONSTANTS_GLSL

//@include "/lib/settings.glsl"

// 半透明の屈折率 (合成のフレネルと、反射の像の倍率で共有)
const float GLASS_IOR = 1.5;
const float ICE_IOR = 1.31;

const float PI = 3.14159265358979;
const float TAU = 6.28318530717959;
const float HALF_PI = 1.57079632679490;
const float RCP_PI = 0.318309886183791;
const float GOLDEN_ANGLE = 2.39996322972865;
const float EPS = 1e-5;

/*
 * 放射量の基準 (全モジュール共通のスケール)
 * シーンは線形 HDR。値は物理単位ではなく、自動露出 (post モジュール) が吸収する前提の相対値
 * 各モジュールはこの定数を掛けて出力し、勝手に別スケールを作らない
 */
/*
 * 現実の光の比 (カメラの露出で EXPOSURE_PHYSICAL_LIGHT の時)。光の種類ごとの倍率を光源の側に掛ける
 * 太陽と昼の空は 1 (カメラの EV のずらしが晴れの昼に合わせてある。Ray の照度 1 は約 8200 lx、輝度 1 は約 8200 cd/m2)。
 * ほかの光は太陽に比べてゲーム向けに明るく、昼と夜の差が実写の約 12 段に対して約 6 段しかない。設定は 3 つの段
 * 夜 (EXPOSURE_PHYSICAL_NIGHT、既定 -8.5 段)
 *   MOON: 月の直射と月が照らす空。満月の照り返しは白い床で約 90 lx、実際は 0.05-0.3 lx
 *   NIGHT_SKY (夜の 8/8.5 倍の段、既定 -8): 星・天の川・大気光・夜空の底。夜空の底は約 0.25 cd/m2、実際の暗い夜空は約 1 mcd/m2
 *   MIN_AMBIENT (夜の 16/8.5 倍の段、既定 -16): 洞窟と新月の夜の最低限の光。掛ける前は約 33 lx、掛けた後は約 0.0005 lx。
 *   実際の星明かりは約 0.001 lx (空の光が地面を照らす分を足して合う)。-12 段 (0.008 lx) では、新月に f/2.8 20 秒 ISO 6400 で撮った雪の地面が
 *   実写 (空とほぼ同じ明るさ) より 4.6 段明るく、空より 3 段明るかった
 *   夜を 0 にすると 3 つとも元の明るさ。夜空と最低限の光は既定より下げない (下げても実写より暗くなるだけで、使い道が無い)
 * 灯り (EXPOSURE_PHYSICAL_BLOCKLIGHT、既定 -8.5 段)
 *   BLOCKLIGHT: ブロック・手持ち・エンティティ・溶岩・雷・花火の照らす光と、発光の面が GI で照らす光、暗視。
 *   たいまつから 1 ブロックの白い床で約 3800 lx (掛けた後は約 11 lx)。灯油ランタン (8-82 lm) の 1 m は 0.6-6.5 lx、60 W の電球 (800 lm) は約 64 lx
 *   DIMENSION: ネザー・エンドの環境光とエンドの平行光・空・霧。昼夜の無い場所で、溶岩や灯りとの比を保つため灯りにそろえる
 * 光る面 (EXPOSURE_PHYSICAL_EMISSION、既定 -6 段)
 *   EMISSION: 画面に見える発光の面の輝度 (露出に合わせて下げずに一定にする)。花火の火花も。
 *   炎の輝度 (約 1 万 cd/m2) のままの 1 では、夜の設定で小さな炎が何千倍も白を超え、ブルームとボケが大きな白い円になった
 * 雷の稲妻・ビーコンの光線・溶岩の面は露出に合わせた明るさのまま (固定の輝度では夜にブルームが画面を白く霞ませる)
 */
#ifdef PHYSICAL_LIGHT_ACTIVE
const float PHYSICAL_NIGHT_SKY_SLOPE = 8.0 / 8.5;
const float PHYSICAL_NIGHT_SKY_MIN_STOPS = -8.0;
const float PHYSICAL_MIN_AMBIENT_SLOPE = 16.0 / 8.5;
const float PHYSICAL_MIN_AMBIENT_MIN_STOPS = -16.0;
// 設定値が参照されないシェーダーの本文にも残り、ドライバのキャッシュを外すのを避ける
#define PHYSICAL_MOON exp2(EXPOSURE_PHYSICAL_NIGHT)
#define PHYSICAL_NIGHT_SKY exp2(max(EXPOSURE_PHYSICAL_NIGHT * PHYSICAL_NIGHT_SKY_SLOPE, PHYSICAL_NIGHT_SKY_MIN_STOPS))
#define PHYSICAL_MIN_AMBIENT exp2(max(EXPOSURE_PHYSICAL_NIGHT * PHYSICAL_MIN_AMBIENT_SLOPE, PHYSICAL_MIN_AMBIENT_MIN_STOPS))
#define PHYSICAL_BLOCKLIGHT exp2(EXPOSURE_PHYSICAL_BLOCKLIGHT)
#define PHYSICAL_EMISSION exp2(EXPOSURE_PHYSICAL_EMISSION)
#define PHYSICAL_DIMENSION PHYSICAL_BLOCKLIGHT
#else
#define PHYSICAL_MOON 1.0
#define PHYSICAL_NIGHT_SKY 1.0
#define PHYSICAL_MIN_AMBIENT 1.0
#define PHYSICAL_BLOCKLIGHT 1.0
#define PHYSICAL_EMISSION 1.0
#define PHYSICAL_DIMENSION 1.0
#endif
/*
 * 光の明るさを比べる絶対の下限・しきい値に掛ける倍率。ON で光が下がった分だけ下げ、元と同じ相対の位置で効かせる
 * (下限が値より大きいと、暗い夜に比が潰れたり、灯りの届く範囲が縮んだりする)
 */
#define PHYSICAL_DARKEST min(min(PHYSICAL_MOON, PHYSICAL_NIGHT_SKY), min(PHYSICAL_MIN_AMBIENT, PHYSICAL_BLOCKLIGHT))
const float SUN_ILLUMINANCE = 6.0;        // 正午の太陽直達照度 (大気透過前)
#define MOON_ILLUMINANCE (0.012 * PHYSICAL_MOON) // 満月の直達照度
/*
 * 夜の月の放射の倍率 (見た目の調整)。物理的な放射のままだと、鏡像が空の月より桁違いに明るい白い塊になり、
 * フレアも小さな円盤から昼の太陽並みに伸びるので、地球照・フレアの基準はこの値にする。
 * 昼の月は青空と同じくらいの明るさで淡く見えるのが正しいので 1 にする
 */
const float MOON_NIGHT_BRIGHTNESS = 0.004;
/*
 * 空に描く夜の円盤の倍率 (MOON_NIGHT_BRIGHTNESS に掛ける)。AgX の肩は緩く、基準のままだと円盤は灰色 (Y 180 前後) で、
 * 8 倍で芯が Y 245 に届き、16 倍で白飛びする。それ以上は縁にブルームの輝きが乗る (周りの暈は大気の散乱が決めるので変わらない)。
 * 掛けた後の円盤 (照度どおりの放射の 0.128 倍、実寸の円盤に直すと 1/49) が鏡像の上限の基準になる。フレアの強さ・地面の月光には掛けない
 */
const float MOON_DISK_NIGHT_GAIN = 32.0;
/*
 * 鏡面の上限に掛ける、太陽の円盤の中心の放射輝度 / 平均 (周縁減光 SUN_LIMB_DARKENING が 0.6 のとき 1 / (1 - 0.6 / 3))
 * 周縁減光の無い月の円盤は中心も平均と同じなので、月の側は掛けた分を割って戻す (celestialDiscScale)
 */
const float SPECULAR_DISC_PEAK = 1.25;

// 昼の度合い (太陽の高さ sunY で 0 = 夜 .. 1 = 昼)。月の放射の昼夜の切り替え
float moonDayMix(float sunY) { return smoothstep(-0.1, 0.1, sunY); }
// 空に描く月の円盤の放射が、フレアの基準 (MOON_NIGHT_BRIGHTNESS) の何倍か。昼は 1
float moonDiscBoost(float sunY, float nightGain) {
    float day = moonDayMix(sunY);
    return mix(MOON_NIGHT_BRIGHTNESS * nightGain, 1.0, day) / mix(MOON_NIGHT_BRIGHTNESS, 1.0, day);
}
const float SKY_ILLUMINANCE = 1.0;        // 空の拡散照度の基準
#define BLOCKLIGHT_ILLUMINANCE (2.5 * PHYSICAL_BLOCKLIGHT) // 光源レベル 15 の光源から 1 ブロック離れた面の照度
#define EMISSION_LUMINANCE (4.0 * PHYSICAL_BLOCKLIGHT)     // 発光テクスチャ (emission=1) の輝度
#define MIN_AMBIENT (0.004 * PHYSICAL_MIN_AMBIENT)          // 洞窟の最低限の可視光 (真っ暗を避ける)
#define NIGHT_VISION_AMBIENT (0.6 * PHYSICAL_BLOCKLIGHT)
const float LIGHT_LEVEL_MAX = 15.0;       // バニラの光源レベルの最大値

// ライトマップ座標を [0,1] に直す: (x - 1/32) * 32 / 30 で、1/32 が 0、31/32 が 1
const float LIGHTMAP_TEXELS = 32.0;
const float LIGHTMAP_RANGE = 30.0;

// 深度がこれ未満なら手持ちアイテム (Iris は手を near 寄りの深度で描く)
const float HAND_DEPTH_THRESHOLD = 0.56;

// 上に水のない平らな水源の水面 (ブロック内の高さ)。波は形を動かさず法線で描く
const float WATER_SELF_SURFACE = 8.0 / 9.0;

#endif
