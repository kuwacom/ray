/*
 * SSBO binding 0: フレーム共有データ (永続)
 * 確保: 10816 バイト、STAR_CATALOG の時は 11328 バイト (shaders.properties の bufferObject.0)
 * レイアウトは使う全プログラムで同一でなければならない (Iris の仕様)。書き込むモジュールをフィールドごとに明記。それ以外は読むだけ
 * 既定は readonly。書くプログラム (setup・begin・prepare・prepare2・deferred・deferred_a・composite21_a・composite25・composite25_a) は include の前に SSBO_FRAME_DATA_WRITE を定義する
 */
#ifndef BUFFERS_FRAME_DATA_GLSL
#define BUFFERS_FRAME_DATA_GLSL

#ifdef SSBO_FRAME_DATA_WRITE
    #define SSBO_FRAME_DATA_ACCESS
#else
    #define SSBO_FRAME_DATA_ACCESS readonly
#endif

const int FRAME_POST_PARAMS = 13;
// 1 フレームに描くビーコンの光線の区間 (柱の位置と色ごと) の上限。超えた分は描かない
// 頂点の処理順は決まっていないため、超えた分のどれが残るかがフレームごとに入れ替わって点滅になる
const int BEACON_BEAM_MAX = 32;
const int ENTITY_REFLECTION_MAX = 24;
const int ENTITY_REFLECTION_WORDS = 256; // グローバル光源 8192 個の印
layout(std430, binding = 0) SSBO_FRAME_DATA_ACCESS buffer FrameDataBuffer {
    // begin が書く間接 dispatch の引数 (shaders.properties のバイト 0 と 16)
    uvec4 rainDispatch;
    uvec4 rainSelectDispatch;

    // post (composite25 で書く)
    float exposure;           // 線形の露出倍率。シーン色に掛けて使う
    float exposureTarget;     // 順応前の目標露出
    float averageLuminance;   // 計測した平均輝度 (露出前)
    float focusDistance;      // オートフォーカス距離 (ブロック, 平滑化済み。composite25 または composite25_a)

    // begin で書く: xy = 画面の大きさ (変わったフレームだけ負、screenHistoryValid が読む)、z = 濡れの進み具合 (雨粒の跡が面を覆うまで、0-1)、w = 乾ききるまでの z の最大値
    vec4 screenState;

    // sky (prepare1 で書く)
    vec4 sunIrradiance;          // rgb = 地表での太陽直達照度 (大気透過込み), a = 太陽高度の sin
    vec4 moonIrradiance;         // rgb = 地表での月直達照度, a = 月高度の sin
    vec4 shadowLightIrradiance;  // rgb = 影を落とす側 (昼は太陽 / 夜は月) の直達照度, a = 1 なら太陽
    vec4 skySH[9];               // rgb = 空の放射の SH L2 係数 (照度は shEvalIrradiance で)
    vec4 skyParams[8];           // sky の自由領域 ([1] = (worldTime, 履歴のフレーム数) は prepare が書く (CLOUD_MOTION の時、zw = (低層の雲の層までの高さ, 層の中の近い雲までの距離 (層の外は CLOUD_NEAR_LENGTH)) は prepare2 が書く。lib/sky/clouds.glsl の cloudLayerGap)。[2].a は prepare1 が書く遠景フォグ用の目の周りの開け具合。[4] [5] [7] は prepare2 が書く、カメラの位置の雲の中の霧と、その板の上面・下面までの高さ。[6] は雨の空の置き換え)

    // light (begin / deferred_a で書く。handLights は下)
    uvec4 lightStats;            // x = 前フレームの光源数, y = 溢れ数, z = エンティティ光源の登録締め切りフラグ (light), w = 前フレームに距離で間引いた数

    // surface の自由領域 ([0..2] は prepare1 が書く開けた水面の海の状態。lib/common/water_waves.glsl。[3] は prepare1 が書くきらめきのフレームの長さ。lib/common/water_glitter.glsl。
    // [2].zw は写真の月の設定時、prepare1 が書く天体の鏡面の上限 (z = 円盤を基準、w = 水面用)。lib/surface/composite_specular.glsl
    // [4..5] は prepare1 が書く海・湖・川を混ぜた水の吸収・散乱・波頭の尖り・映り込みの散らし。lib/common/water_waves.glsl)
    vec4 surfaceParams[6];

    // light (deferred_a で書く): 手持ち光源の画素によらない値。手 h (0 = 利き手, 1 = オフハンド) ごとに 3 つ。lib/light/hand_light.glsl の handLightAt
    vec4 handLights[6];
    vec4 handReflection[2];       // deferred_a: 手のアイテムの像の中心 (player 空間) と光源 ID。0 は像なし
    vec4 handReflectionColor[2];  // RGB = 線形色、a = 発光の倍率
    mat3 handReflectionBasis[2];  // アイテムの向き (モデルから player 空間)
    // begin で空にし、deferred が近くの発光エンティティだけを登録する
    uint entityReflectionCount;
    uint entityReflectionBits[ENTITY_REFLECTION_WORDS];
    float rainDrift; // 降水中の風下への移動距離 (m)。後続の vec4 の整列で空く領域を使う
    vec4 entityReflection[ENTITY_REFLECTION_MAX]; // xyz = ボクセル空間の重心、w = 光源 ID
    vec4 entityReflectionColor[ENTITY_REFLECTION_MAX]; // RGB = 線形色、a = 発光の倍率

    // surface (gbuffers_beaconbeam の頂点が書き、begin が空にする): ビーコンの光線の区間。lib/sky/beacon_beam.glsl
    // key は柱と色のハッシュ (0 = 空き。前から詰めて使う), yMin / yMax は区間の下端と上端 (ワールドの y), cell は柱のブロックの xz, color は線形色 (packUnorm4x8)
    uint beaconBeamKey[BEACON_BEAM_MAX];
    int beaconBeamYMin[BEACON_BEAM_MAX];
    int beaconBeamYMax[BEACON_BEAM_MAX];
    uint beaconBeamColor[BEACON_BEAM_MAX];
    ivec2 beaconBeamCell[BEACON_BEAM_MAX];

    // begin で空にし、deferred が内部の面を探す必要のある反射体の形に印を付ける
    uint reflectorShapeFlags;
    uint reflectorInnerSlices[3]; // 軸ごとに、内部の面があるセル座標を 32 で折り返した bit

#ifdef STAR_CATALOG
    // sky (prepare1 で書く。lib/sky/planet_ephemeris.glsl): 惑星 (lib/sky/planets.glsl の並び) と木星の 4 衛星。向きは J2000 の赤道座標
    // 設定で全プログラムに同じく足すので並びは揃う。確保は 11328 バイトに増やす (shaders.properties)
    vec4 planetDir[7];       // xyz = 地心から見た向き, w = 赤道半径の視半径 (rad)
    vec4 planetSun[7];       // xyz = 惑星から太陽への向き, w = V 等級 0 に対する照度の比 (位相の減光込み。土星は本体だけ)
    vec4 planetColor[7];     // rgb = 色 (輝度 1), a = 陰影の Lommel-Seeliger の割合
    vec4 jupiterSaturn;      // x = 木星の System III の自転角 (rad), y = 土星の環の照度の比, z = 環の照度を明るさの分布に配る倍率
    vec4 jupiterMoons[4];    // xyz = 木星中心の位置 (木星の赤道半径), w = 照度の比 (掩蔽と食を込み)
#endif

    // post
    uint histogram[256];         // 露出ヒストグラム (composite25 内で毎フレームクリア)
    vec4 ghostRect;              // 全体の下限 xy と上限 zw (tan 座標)
    vec4 ghostBounds[24];        // 中心 xy、半径、表の番号。composite25 が通る光路だけ詰める
    vec4 ghostOptics[24 * 7];    // 最大 24 光路 x 7 波長の S, A, KA, A * KB (A は最小倍率の適用前)
    vec4 ghostWeight[24 * 7];    // RGB の重みと波長 (nm)
    vec4 postParams[];           // post の自由領域。要素数: FRAME_POST_PARAMS
} frameData;

/*
 * 画面の大きさの履歴 (前フレームの画面を再投影して読む colortex・画面比の image・画面比の SSBO) を使ってよいか。再読み込みの最初のフレームと、
 * 画面の大きさが変わったフレーム (窓の大きさの変更、Fabrishot の撮影の始めと終わり) は捨てる。履歴を読む所はすべてこれを見る
 * 大きさが変わると Iris が画面の大きさの colortex・image・SSBO を作り直して中身が 0 (か不定) になる。0 の履歴を近傍クランプに通すと、
 * 雲では rgb が近傍クランプの余白 (固定の小さな値) に収まって残り、a (透過率) だけが近傍の雲の値へ引かれて、暗い夜ほど縁が黒く不透明になった。
 * 夜の暗い値は fp16 の非正規化数の刻みで混合が進まず、Fabrishot の後の普段の画面で、月夜の雲の縁の黒い線が 76 フレーム後も残った
 * 画面の大きさに依らない履歴は対象外: ボクセル・floodfill・雲影マップ (ワールドの座標の表)、露出・ピント・水のきらめき (FrameData の値)
 * 確かめ方: 月夜の雲を Fabrishot (F9) で撮り、撮った直後の普段の画面の雲の縁と、窓の大きさを変えた直後の画面を見る
 */
bool screenHistoryValid() {
    return frameData.screenState.x > 0.0;
}

#endif
