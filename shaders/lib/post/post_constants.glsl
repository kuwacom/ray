/*
 * post モジュールの内部定数 (ユーザー設定ではない調整値)
 * ユーザーに見せる設定は lib/settings/ にしかない。ここは「なぜその値か」を残すための置き場
 */
#ifndef POST_POST_CONSTANTS_GLSL
#define POST_POST_CONSTANTS_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/look_presets.glsl"

// 露出
/*
 * 自動露出か (測光の選択・夜の持ち上げ・DR の補正・古い方式の対象)。0 はマニュアル。後から足す露出の方式も、自動でなければここに入れない
 * 自動かどうかの判定はこのマクロだけで書く (EXPOSURE_MODE != 0 と書くと、新しい方式が自動の側に落ちる)
 */
#if EXPOSURE_MODE == 1 || EXPOSURE_MODE == 2
    #define EXPOSURE_AUTO
#endif
// カメラのモード (F 値・シャッター速度・ISO から EV100 を出す。自動ではない)。露出と被写界深度の F 値を同じにする
#if EXPOSURE_MODE >= 3 && EXPOSURE_MODE <= 6
    #define EXPOSURE_CAMERA
#endif
/*
 * カメラの自動露出 (4 = P、5 = A (絞り優先)、6 = S (シャッター優先)、3 = M で ISO オートの時)。測った明るさから SS・F 値・ISO を実機と同じ考え方で決め、その組で EV100 を出す
 * ゲーム向けの自動露出 (EXPOSURE_AUTO) の曲線・夜の持ち上げ・屋内の減光は掛けない (実機と同じく中間グレーへ完全に補正する)
 */
#if (EXPOSURE_MODE >= 4 && EXPOSURE_MODE <= 6) || (EXPOSURE_MODE == 3 && defined EXPOSURE_ISO_AUTO_M)
    #define EXPOSURE_CAMERA_AE
#endif
/*
 * カメラの EV100 (実写の露出表の値) から Ray の EV100 (シーン単位の輝度で測った値) を引く量
 * Ray の場面の輝度は実写の cd/m^2 より桁が小さい (晴れの昼の測光が 1.3〜2.4、実写の晴天は 15)。
 * 晴天の 16 の法則 (f/16・1/100 s・ISO 100 = EV100 14.6) が晴れの昼の測光に当たるようにずらす。26.1.2 の晴れの昼に f/16・1/125 s・ISO 100
 * で撮ると、自動露出 (曲線で昼を明るく残す) より 1.0 段暗く写る
 * Ray の夜は実写より昼との差が小さい (夜の測光 -7、実写の月夜 -3〜-2)。灯りの点いた夜の村は f/29・2 s・ISO 100 (EV100 8.7) で自動露出より
 * 約 1.6 段明るく写り、実写の夜景の設定 (EV100 2〜4) より 5〜6 段暗い側の設定で合う
 */
const float EXPOSURE_CAMERA_EV_OFFSET = 13.0;
/*
 * カメラの自動露出の数値。どれもカメラの EV100 (実写の露出表の値) で持ち、Ray の EV への変換は EXPOSURE_CAMERA_EV_OFFSET の 1 か所だけ
 * P の線 (Nikon D850 の取説のプログラム線図、ISO 100・f/1.4 のレンズ): EV 4 (f/1.4・1/8 s) までは開放のまま SS だけ、その先は
 * SS と絞りに 1/2 段ずつ。斜線は (F 値, SS) の上で 1 本なので、暗いレンズほど速い SS で斜線に入る (折れ点 = EV_REF + 4 log2(N0 / N_REF))。
 * f/1.4 より明るいレンズは式だと折れ点が遅い SS になる (f/0.95 で約 1/4 s) ので、折れ点の SS を CORNER_SHUTTER より遅くしない
 */
const float CAMERA_PROGRAM_EV_REF = 4.0;
const float CAMERA_PROGRAM_F_REF = 1.4;
const float CAMERA_PROGRAM_CORNER_SHUTTER = 0.125;
/*
 * P・S で自動で決める F 値の最小絞り。A・M で選べる F 値 (DOF_F_NUMBER の選択肢) の上限 f/32 にそろえる
 * (A・M の側を LENS_F_MAX (22) で止めると M の機械語が main と変わるので、P・S の側を広げた。レンズの効果の F 値はどのモードも LENS_F_MAX で止まる)
 */
const float CAMERA_F_CLOSED = 32.0;
// 自動で決める SS の範囲 (秒)。実機の機械シャッターの 1/8000〜30 秒。M と S で選べる SS は設定の範囲 (120 秒まで)
const float CAMERA_SHUTTER_FAST = 1.0 / 8000.0;
const float CAMERA_SHUTTER_SLOW = 30.0;
/*
 * 評価測光の明るい側の上限 (カメラの EV100)。Nikon D850 の取説の注記「マルチパターン測光では 16 1/3 EV を超える値は 16 1/3 EV に下げる」から。
 * 目的は書かれていない (雪・砂を明るく写す意図か、測光の範囲か) ので Ray の調整値。晴れの昼 (14.3) には効かず、雪原・空を見上げた時だけ明るめに写す
 */
const float CAMERA_EVALUATIVE_EV_MAX = 16.0 + 1.0 / 3.0;
/*
 * カメラの自動露出で暗い場面を暗いまま残す (exposure_autofocus.csh の cameraDarkRetention)。カメラの EV100 が ANCHOR より暗い分の RETAIN 倍
 * ANCHOR 3 は灯りの点いた村の通り (この明るさではカメラとゲーム向けの自動露出が同じ明るさに写る)。RETAIN 0.3 はゲーム向けの曲線が残す
 * 1 - 0.55 = 0.45 を、場面の明暗の幅の比 (ゲーム向けの昼と夜の差 約 9 段 / 現実の光の比の約 16 段) で縮めた約 0.25 に近い値
 */
const float CAMERA_DARK_ANCHOR_EV = 3.0;
const float CAMERA_DARK_RETAIN = 0.3;
// 絞り (S) と ISO (M + ISO オート) が限界と見なす比 (約 1/17 段)。ちょうど端で合わせた時に、丸めの誤差で限界の表示が点かないように
const float CAMERA_LIMIT_TOLERANCE = 1.02;
// FrameData.postParams の、自動で決めた SS・F 値・ISO と限界の印を置く場所 (lib/post/exposure.glsl)
const int CAMERA_AE_PARAM = 8;
// 限界の印 (postParams[CAMERA_AE_PARAM].w)。SS が遅い側 / 速い側、絞りが開放 / 最小、ISO が範囲の端に着いて、露出が合わない
const uint CAMERA_LIMIT_SLOW = 1u;
const uint CAMERA_LIMIT_FAST = 2u;
const uint CAMERA_LIMIT_OPEN = 4u;
const uint CAMERA_LIMIT_CLOSED = 8u;
// M + ISO オートで ISO が下限か上限に着いて露出が合わない (Sony は ISO の表示が点滅)
const uint CAMERA_LIMIT_ISO = 16u;
/*
 * レンズの前のフィルター (ND・PL) の減光 (段)。ND はカメラのモードの時だけ露出に掛ける (ゲーム向けのオートは打ち消し、マニュアルは EV そのものを選ぶ)
 * PL は実物の C-PL の 1.3〜1.7 段の中の値 (理想の偏光子の 1 段に吸収を足した分)。偏光の向きによる比 (理想の偏光子が非偏光を通す 1/2 を 1 とした比、
 * 最大 2) は空と鏡面が掛ける (lib/common/polarizer.glsl)。理想の 1 段を掛けないと比が 1 を超えて OFF より明るくなるので、ゲーム向けの
 * マニュアルにも理想の偏光子の 1 段を掛ける。ゲーム向けのオートは画全体に一様に掛かる段を測光が打ち消すので掛けない
 */
#if defined EXPOSURE_CAMERA && (CAMERA_ND > 0 || defined CAMERA_PL)
    #define CAMERA_FILTER
    #ifdef CAMERA_PL
const float CAMERA_PL_STOPS = 1.5;
const float CAMERA_FILTER_STOPS = float(CAMERA_ND) + CAMERA_PL_STOPS;
    #else
const float CAMERA_FILTER_STOPS = float(CAMERA_ND);
    #endif
#elif EXPOSURE_MODE == 0 && defined CAMERA_PL
    #define CAMERA_FILTER
const float CAMERA_FILTER_STOPS = 1.0;
#endif
// DR の補正が働くか (今の方式の自動露出だけ。局所の明るさのタイルもこの時だけ作る)
#if defined EXPOSURE_DR && defined EXPOSURE_AUTO && EXPOSURE_RESPONSE_MODE == 0
    #define EXPOSURE_DR_ACTIVE
#endif
// 自動露出が平均輝度を写す先の中間グレー (AgX は 0.18 を表示値 0.5 付近に置く)
const float EXPOSURE_KEY = 0.18;
// 反射光式の較正定数 (EV100 = log2(L * 100 / K))。設定の EV はこの EV100 として扱う
const float EXPOSURE_CALIBRATION = 12.5;
/*
 * 露出の追従を完全補正にしない (pow(L, -0.7) 相当の「カメラ感」。iterationT の考え方)
 * 暗い場面は少し暗いまま、明るい場面は少し明るいままにして明暗の印象を残す
 * 基準 EV で補正量 1、そこから離れるほど (1 - 曲線) の分だけ取り残す
 */
/*
 * 実測の計測 EV100: 晴れの昼 1.3-2.4、森の中 0、室内・洞窟のたいまつ -2.4..-2.8、夜 -7 (2026-10-19)
 * 基準を昼より上 (3.0) に置くと昼まで暗く写るので、夕方と洞窟の間 (-0.5) に置き、
 * 曲線 0.55 で昼を +0.8..+1.3 EV 明るく (雪が白く飛ぶ手前)、室内・洞窟を約 -0.9 EV 暗く残す
 */
const float EXPOSURE_CURVE = 0.55;
const float EXPOSURE_ANCHOR_EV = -0.5;
/*
 * 明るい場面ほど補正をさらに緩める (晴れの雪原・砂漠で白が白く写るように)
 * 計測 EV が LOW .. HIGH の間で、最大 BOOST EV だけ追加で明るく写す。夕方・室内・夜には効かない
 */
const float EXPOSURE_BRIGHT_BOOST = 0.4;
const float EXPOSURE_BRIGHT_EV_LOW = 0.0;
const float EXPOSURE_BRIGHT_EV_HIGH = 2.5;
/*
 * 屋外の夜だけ補正を強める (計測 EV が START より暗い分に SLOPE を掛けた EV だけ明るく写す。最大 MAX)
 * 曲線 0.55 のままだと晴れの夜 (計測 -7) が -3.9 にしか補正されず、地形が読めない。
 * 雨の夜 (計測 -8.5) は下限 -4 で止まってほぼ真っ黒になる
 * 一律に持ち上げると雨の夜だけ暗いまま残るので、暗いほど補正を 0.55 -> 0.9 に近づける形にする
 * 洞窟は暗さを残したいので、目の位置のスカイライトが低いと効かせない
 * -4.5 / 0.4 は、晴れの夜 (計測 -6.5) で地形が読め、灰色に浮かない明るさ (-4.8 / 0.35 では暗く、0.5 では明るく灰色に浮く)。上限 1.3 で雨の夜 (計測 -8.3) も同じくらいの明るさにする
 */
const float EXPOSURE_NIGHT_EV_START = -4.5;
const float EXPOSURE_NIGHT_SLOPE = 0.4;
const float EXPOSURE_NIGHT_MAX_LIFT = 1.3;
/*
 * 灯りの点いた屋内・洞窟 (計測 EV -1.5 .. -3.5、目の位置のスカイライトが低い) を DIM EV 暗く写す
 * ブロックライトの届く範囲が広いので計測 EV が上がり、そのままでは灯りを点けた部屋やたいまつの灯る洞窟が 1 段明るく平板で、
 * AgX で明るい面の色が抜けて灯りが白っぽく見える
 * EV の窓 (x..y で 0 -> 1, z..w で 1 -> 0)。両側とも 2 EV 前後かけて変え、計測 EV に対して表示の明るさが逆転しないようにする
 * 0.5 EV では灯りを点けた部屋がまだ明るく平板なので強めにする。
 * たいまつ 1 本の暗い洞窟 (計測 -4 前後) はそれ以上暗くしないよう、窓の暗い側を -5.5 .. -2.5 に寄せる (幅 3 EV で計測 EV に対する表示の明るさの逆転を防ぐ)
 */
const float EXPOSURE_INDOOR_DIM = 1.0;
const vec4 EXPOSURE_INDOOR_EV = vec4(-4.0, -1.5, -1.0, 0.5);
/*
 * 屋内の減光は目の位置のブロックライト (eyeBrightnessSmooth.x / 240) がこの範囲で 0 -> 1 で効かせる
 * 灯りの無い窓だけの部屋まで暗くすると、日だまりが暗い琥珀色に沈む (窓だけの部屋の床 p90 が 170 から 69 に下がる)
 * 灯りを点けた部屋・たいまつの灯る洞窟の目の位置は 0.6 / 0.8、窓だけの部屋は 0
 */
const vec2 EXPOSURE_INDOOR_BLOCKLIGHT = vec2(0.1, 0.4);
/*
 * 屋外の夜の最低限の持ち上げ (EV)。計測 EV による持ち上げは、たいまつの灯りが画面に入ると計測 EV が上がって消え、
 * 灯りの周りの夜景が真っ黒に沈む。太陽高度で夜を判定して下支えする
 */
const float EXPOSURE_NIGHT_MIN_LIFT = 0.4;
/*
 * 夜の持ち上げを決める計測は、画面の暗い側 (ヒストグラムの x..y の区間) で測る。平均の区間 (35..92%) では夜の海の暗い水面が
 * 捨てられ、月の暈・光芒・照り返しの道が平均を決めるので、道が白に届かない。円盤と照り返しの白飛びはこの区間の外になる
 * 曲線と下限 (灯りの点いた村など) は平均の計測のまま使い、暗い所の計測は持ち上げにだけ使う (曲線まで暗い所で測ると、村の灯りが白く飛ぶ)
 * 0.05..0.5: 夜の海で平均の区間より 1.4〜1.9 EV 暗く測り、陸 (地面と空が近い明るさ) では 0.1〜0.3 EV しか変わらない。
 * 0.02..0.35 にすると灯りの点いた村の暗い所まで拾い、村が 0.5〜0.75 EV 明るくなる
 */
const vec2 EXPOSURE_NIGHT_DARK_PERCENT = vec2(0.05, 0.5);
/*
 * 灯りの多い夜景では夜の持ち上げを下支え (EXPOSURE_NIGHT_MIN_LIFT) まで外す。持ち上げは月明かりの地形を読ませるためのもので、
 * 灯りの点いた村・街では暗い空と地面に合わせて持ち上げた分 (最大 1.3 EV) だけ照らされた壁と地面が明るく平たくなり、昼のように見えた
 * 灯りに照らされた所 = 暗い側の計測より LIGHT_EV 明るく、ライトマップのブロックライトが LIGHT_BLOCK 以上の所 (月の照り返しと月明かりの雪を数えない。
 * 雷は G バッファに光源として書かれるので材質で除く)。その重みの割合が SHARE.x .. y で持ち上げを 1 -> 下支えにする
 * 測った割合 (ブロックライトで数えた後): 村の中で 1〜3%、丘から 70〜130 ブロック先の灯りの村を見渡すと 0.5〜6% (空が多いと 0.5〜1.4%)、
 * 灯りの無い月明かりの草原・雪原・海は 0%。遠くの灯りの少ない村 (1% 前後) は途中まで外れる
 * 割合は LIGHT_SPEED (/秒) で時間方向に均す。範囲が 1% 幅と狭いので、64x64 点の数え方の揺れ (0.7% 付近で標準偏差 約 0.13%) が
 * 持ち上げで約 0.26 EV の揺れになる。指数の平滑 a = 1 - exp(-k dt) は白い揺れを sqrt(a / (2 - a)) 倍にするので、
 * 0.5 /秒・60 fps で 0.064 倍 (約 0.017 EV)、30 fps で 0.09 倍 (約 0.024 EV)。EXPOSURE_SPEED_DARK を 10 にした設定でも変わらないよう、順応の速さとは分ける
 */
const float EXPOSURE_NIGHT_LIGHT_EV = 5.0;
const vec2 EXPOSURE_NIGHT_LIGHT_SHARE = vec2(0.002, 0.012);
const float EXPOSURE_NIGHT_LIGHT_BLOCK = 0.5;
const float EXPOSURE_NIGHT_LIGHT_SPEED = 0.5;
/*
 * 評価測光の夜の屋外: 白 (CLIP_LEVEL。AgX の白は露出後の約 1.3) を超える所が重みの CLIP_SHARE を超えないよう、最大 CLIP_MAX EV まで暗く写す
 * 実写の灯りの多い夜景で 3 チャンネルとも飛ぶ画素は 0.1〜1.4%、どれかのチャンネルが飛ぶ画素は 0.3〜5%
 */
const float EXPOSURE_NIGHT_CLIP_SHARE = 0.02;
const float EXPOSURE_NIGHT_CLIP_LEVEL = 1.3;
const float EXPOSURE_NIGHT_CLIP_MAX = 1.0;
/*
 * DR の補正 (EXPOSURE_DR)。撮る側: 重みの上位 PROTECT_SHARE が露出後に PROTECT_LEVEL (白の手前) を超える分だけ、最大 HIGHLIGHT_MAX EV 暗く撮る
 * (ハイライト優先は 1 段暗く撮って戻す。最低 ISO が 1 段上がるのはそのため)
 * 現像の側 (applyDynamicRange): 局所の明るさが平均の RESTORE_EV.x 段上までは暗く撮った分を戻し、.y 段上からは戻さない。
 * 平均より SHADOW_START 段暗い所から、SHADOW_SLOPE の傾きで最大 SHADOW_MAX 段持ち上げる
 */
const float DR_PROTECT_SHARE = 0.02;
const float DR_PROTECT_LEVEL = 1.0;
const float DR_HIGHLIGHT_MAX = 1.0;
const vec2 DR_RESTORE_EV = vec2(0.5, 2.0);
const float DR_SHADOW_START = 0.5;
const float DR_SHADOW_SLOPE = 0.5;
const float DR_SHADOW_MAX = 1.5;
/*
 * 古い方式の自動露出 (EXPOSURE_RESPONSE_MODE)。速さ・ゲイン以外の時間の数字は出典が無く、見た目で決めた調整値
 * 曲線: 測光の平均を中間グレーに近づける (今の方式の 0.55 より完全補正に近い。夜も昼も明るさの差が小さい)
 * 絞りの開放: これより明るく写すにはゲインを上げる (晴れの昼と室内・洞窟のたいまつまでは絞りで足りる)
 * ゲインの上限: DV は 18 dB (2000 年代の民生 DV の手動のゲインの最大、約 3 段)。VHS は 12 dB (2 段。民生機の値は未確認で、DV より暗く残す)
 */
const float RESPONSE_CURVE = 0.7;
/*
 * 設定の下限 EXPOSURE_MIN_EV も守る。今の方式は夜の持ち上げで下限より EXPOSURE_NIGHT_MAX_LIFT だけ明るく写せるので、同じ所 (既定 -5.3) を下限にする
 * (既定では DV の 18 dB も届く。下限を上げると、絞りの開放とゲインの上限がその分狭まる)
 */
const float RESPONSE_EV_MIN = EXPOSURE_MIN_EV - EXPOSURE_NIGHT_MAX_LIFT;
const float RESPONSE_IRIS_OPEN_EV = max(-1.5, RESPONSE_EV_MIN);
const float RESPONSE_GAIN_MAX = min(EXPOSURE_RESPONSE_MODE == 1 ? 12.0 / 6.02 : 18.0 / 6.02, RESPONSE_IRIS_OPEN_EV - RESPONSE_EV_MIN);
const float RESPONSE_STEP_MAX = 0.02;
/*
 * VHS: 測光の検波 (整流して平滑) の速さ、絞りのサーボの固有角周波数 (rad/s) と減衰比。減衰比 0.25 で 1 回目の行き過ぎが約 44%、
 * 揺れの周期は約 3.6 秒。ハンチングを抑えるため応答を遅くした閉ループ (絞りの自動調整の特許の説明) を、遅れと行き過ぎの両方で出す
 * AGC は絞りより遅く上がる
 */
const float VHS_SENSE_SPEED = 1.0;
const float VHS_SERVO_OMEGA = 1.8;
const float VHS_SERVO_DAMPING = 0.25;
const float VHS_AGC_SPEED = 0.6;
// DV: 明るくなる向き (絞る・ゲインを下げる) が遅いので、明るい所に入ると数秒白く飛んでから戻る
const float DV_SPEED_BRIGHT = 0.6;
const float DV_SPEED_DARK = 0.5;
/*
 * 月が照らす夜 (満ち欠け x 晴れ) だけ、暗い側の計測と持ち上げの傾きを足す。新月・雨の夜は平均の計測と EXPOSURE_NIGHT_SLOPE のまま暗く残す
 * 上限は月夜も EXPOSURE_NIGHT_MAX_LIFT のまま (見た目の判断)。月夜だけ上限を 2.8 EV まで上げると、月の照る暗い草原も 1.3〜1.5 EV
 * 持ち上がり、地形の暗さと空が灰色に浮いて霧っぽくなり、月の照り返しで光る草が浮いて見えなくなった。海の月の道は暗めになる
 */
const float EXPOSURE_NIGHT_MOON_SLOPE = 0.1;
/*
 * 水中を暗く写す EV。水中は画面全体が内散乱のフォグになり、自動露出がそれを中間調まで持ち上げるので、
 * 吸収を強めても表示の明るさがほとんど変わらず、明るく白っぽい青になる
 * 空の光に向きを付けて (水平・見下ろしは暗い) 一様な明るさでなくなった後は、0.9 では昼の澄んだ海が暗い紺に沈んだ (実写の水中は中間調の群青)
 */
const float EXPOSURE_UNDERWATER_DIM = 0.4;
// 水中で屋外とみなすスカイライト (0-1)。水の中は 1 ブロックごとに 1/15 減るので、陸の範囲 (OUTDOOR_SKYLIGHT) より下げる。水面から 8〜12 ブロック下まで
const vec2 EXPOSURE_WATER_OUTDOOR_SKYLIGHT = vec2(0.2, 0.45);
/*
 * 昼の雨・雷雨を暗く写す EV (屋外だけ)。曇天は計測 EV が下がった分を自動露出が半分以上戻すので、
 * 雷雨の空が晴れの日とほぼ同じ明るさの明るい灰色に持ち上がり、重い空にならない
 * 夜の雨は夜の露出の持ち上げ (EXPOSURE_NIGHT_*) で明るさを決めているので、計測 EV が夜の側 (EXPOSURE_NIGHT_EV_START 付近) では効かせない
 */
const float EXPOSURE_RAIN_DIM = 0.45;
const float EXPOSURE_THUNDER_DIM = 1.0;
// ヒストグラムの範囲 (log2 輝度)。MIN_AMBIENT 付近の暗所から太陽円盤の手前まで
/*
 * カメラの自動露出 (P・A・S) は下を -28 まで広げる。現実の光の比では満月の野原の輝度が約 2^-19 (カメラの EV100 約 -3) で、
 * -16 のままだと黒のビンに落ちて測光がカメラの EV100 約 0 で止まり、ISO 5000・1/15 で 3 段暗く写った。-28 は fp16 の非正規化数の下 (2^-24) より下
 */
#ifdef EXPOSURE_CAMERA_AE
const float HISTOGRAM_LOG_MIN = -28.0;
#else
const float HISTOGRAM_LOG_MIN = -16.0;
#endif
const float HISTOGRAM_LOG_MAX = 10.0;
const float HISTOGRAM_LAST_BIN = 255.0;   // ビンは 0 (黒) と 1-255 (log2 輝度の等間隔)
// パーセンタイル: 暗すぎる影と空・太陽の外れ値を平均から除く (UE 4.25 方式)
const float HISTOGRAM_LOW_PERCENT = 0.35;
const float HISTOGRAM_HIGH_PERCENT = 0.92;
// 評価測光とハイライト重点の測光の重み: 中央から離れた所の重み (中央から緩やかに下げる)
const float METERING_EDGE_WEIGHT = 0.35;
/*
 * 中央重点測光: 画面の幅の 1/3 の円に重みの 75% を置く (一眼レフの 12 mm の円。3:2 の画面で円の面積は約 13%)。
 * 円の外の画素の重みは中の 1/20 になる (0.25 / 0.87 と 0.75 / 0.13 の比)。16:9 の画面では円が約 15.5% になり、重みは約 80%
 */
const float METERING_CENTER_DIAMETER = 1.0 / 3.0;
const float METERING_CENTER_OUTSIDE = 0.05;
// スポット測光: 画面の幅の 1/9 の円 (3:2 で面積の約 1.5%、16:9 で約 1.7%) だけを測る
const float METERING_SPOT_DIAMETER = 1.0 / 9.0;
/*
 * 部分測光: 画面の幅の 0.22 の円だけを測る (3:2 で面積の約 5.9% = Canon の部分測光、16:9 で約 6.7%)
 * 大きさは Nikon の中央重点の「小」(8 mm の円) とほぼ同じで、違いは円の外を測らないこと
 */
const float METERING_PARTIAL_DIAMETER = 0.22;
// 円の縁をぼかす幅 (半径に対する割合)。格子の点が縁を出入りする時に測光が跳ばないように
const vec2 METERING_CIRCLE_EDGE = vec2(0.8, 1.2);
/*
 * ハイライト重点測光: 明るい側 (重みの上位 HIGHLIGHT_PERCENT) の log 平均が露出後に METERING_HIGHLIGHT_LEVEL になるより明るくは写さない
 * 1.0 は AgX の白 (約 1.3) の手前で、明るい所の色と階調が残る
 */
const vec2 METERING_HIGHLIGHT_PERCENT = vec2(0.97, 0.995);
const float METERING_HIGHLIGHT_LEVEL = 1.0;

// Purkinje 効果 (薄暗視の青シフト)
// 強さは設定 PURKINJE_STRENGTH。青すぎると不評になりやすいので既定は控えめ
// 順応輝度 (露出前のシーン単位) がこの範囲で錐体 -> 桿体へ移る
// 室内・洞窟のたいまつ (順応輝度 0.015-0.025) で効くと木材や石が灰緑に濁るので、月明かりの水準 (0.002 前後) から下だけにする
// 現実の光の比では夜の明るさが月の倍率で下がるので、同じ月明かりの水準で効くようにそろえる
const float PURKINJE_LUM_LOW = 0.0005 * PHYSICAL_MOON;
const float PURKINJE_LUM_HIGH = 0.008 * PHYSICAL_MOON;

// TAA
// 静止時の今フレームの重み (= 履歴の実効長 1/α フレーム)
const float TAA_BLEND_STATIC = 0.07;
// 動いている時の重み (ゴーストを減らしつつ AA を残す)
const float TAA_BLEND_MOVING = 0.2;
// 手は画面に貼り付いて別の動きをするので履歴を短くする
const float TAA_BLEND_HAND = 0.35;
// 雲の画素 (CLOUD_MOTION): 雲は無限遠で戻すので平行移動の視差を知らない。視差のずれの履歴の遅れを収める画素数と、今フレームの重みの上限
// (上限を上げるほど残像は減り、雲のノイズを均せなくなる)
const float TAA_CLOUD_LAG_TOLERANCE = CLOUD_RES == 1 ? 1.0 : (CLOUD_RES == 2 ? 3.0 : 4.0);
const float TAA_CLOUD_ALPHA_MAX = 0.5;// variance clipping の幅 (σ の倍数)。静止時は緩く、動くと狭く
const float TAA_GAMMA_STATIC = 2.0;
const float TAA_GAMMA_MOVING = 0.85;
// ディスオクルージョン判定: 前フレームの距離との相対誤差
const float TAA_DEPTH_TOLERANCE = 0.04;
// 履歴の a に書く空の距離 (RGBA16F で表せる範囲)
const float TAA_SKY_DISTANCE = 60000.0;

// モーションブラー (McGuire 2012)
const int MOTION_BLUR_SAMPLES = 12;
// シャッター角 180 度 = 1 フレームの半分の移動量
const float MOTION_BLUR_SHUTTER = 0.5;
// ブラー長の上限 (画面高さ比)。タイルの近傍探索距離もこれで決まる
const float MOTION_BLUR_MAX_LENGTH = 0.04;
// 深度の前後判定の柔らかさ (ブロック)
const float MOTION_BLUR_DEPTH_SOFTNESS = 0.5;
// シャッター速度の反映 (SHUTTER)。フレームの長さの下限 (秒): 止まった直後の極端に短いフレームでシャッター角を出し過ぎない
const float SHUTTER_DT_MIN = 0.001;
// 溜める 1 フレームの長さの上限 (秒)。引っかかった 1 フレームが長時間露光に強く焼き付かない
const float SHUTTER_DT_MAX = 0.1;
/*
 * 状態 (FrameData.postParams[SHUTTER_PARAM]) の w の印。COMPLETE = このフレームで露光を終えた、SHOWN = 撮れた絵がある、RESET = 溜め直し
 */
const int SHUTTER_PARAM = 7;
const uint SHUTTER_FLAG_COMPLETE = 1u;
const uint SHUTTER_FLAG_SHOWN = 2u;
const uint SHUTTER_FLAG_RESET = 4u;
/*
 * 1 枚ずつの溜め直し (再読み込み・画面の大きさの変更) の後、最初の露光を始めるまでの待ち。待ちの間は今のフレームを出す
 * 再読み込みの最初のフレームは P・A の SS がまだ決まっておらず設定の SS で露光するので、短い SS ではそのフレーム (地形の読み込み前で、
 * 雲と TAA の履歴も揃っていない絵) が 1 枚目として出る。測光はその絵を測って SS を長く (上限の 30 秒まで) 決め、正しい 1 枚まで
 * その長い露光を待った。MIN 秒たち、自動露出の順応が今の測光に SETTLE EV まで追いついたら始める (遅くとも MAX 秒)
 * 1 フレームで進む待ちは STEP 秒までにして、フレームの遅い時もフレームの数で揃うのを待つ
 */
const float SHUTTER_WARMUP_MIN = 1.0;
const float SHUTTER_WARMUP_MAX = 10.0;
const float SHUTTER_WARMUP_SETTLE = 0.25;
const float SHUTTER_WARMUP_STEP = 1.0 / 30.0;

// 被写界深度
/*
 * センサー高さ (mm)。FOV から焦点距離を出すのに使う (画面の縦 = センサーの縦)
 * 同じ画角・同じ F 値なら、センサーが大きいほど焦点距離が伸びてボケ (画面比) がセンサー高さに比例して増える
 * 大判は実フィルムの画面寸法 (4x5 = 約 96x120mm, 8x10 = 約 194x245mm)
 */
const float DOF_SENSOR_HEIGHT_FULL = 24.0;
#if DOF_SENSOR == 1
const float DOF_SENSOR_HEIGHT = 15.6;   // APS-C
#elif DOF_SENSOR == 2
const float DOF_SENSOR_HEIGHT = 33.0;   // 中判デジタル 44x33
#elif DOF_SENSOR == 3
const float DOF_SENSOR_HEIGHT = 56.0;   // 中判 6x7
#elif DOF_SENSOR == 4
const float DOF_SENSOR_HEIGHT = 96.0;   // 大判 4x5
#elif DOF_SENSOR == 5
const float DOF_SENSOR_HEIGHT = 194.0;  // 大判 8x10
#else
const float DOF_SENSOR_HEIGHT = DOF_SENSOR_HEIGHT_FULL;  // 35mm 判 36x24
#endif
/*
 * 絞りの直径 (mm, DOF_STRENGTH = 1 の時)
 * Minecraft の FOV (70 度前後) は 17mm 前後の広角なので、実在の F 値では殆どボケない
 * 薄レンズの式はそのまま使い、絞り径だけ誇張してボケを見える量にする
 * 80mm (DOF_STRENGTH 0.5 で 40mm = f/0.4 相当) では、近くの壁や床にピントが合った時に遠くのたいまつが
 * 10 px 以上の玉ボケになり「遠くの光が距離に比例して滲む」という報告があった
 * 16mm (DOF_STRENGTH 0.5 で 8mm = f/2 相当) にして、手前 2m に合焦した時の遠景のボケを約 2 px@752p (3 px@1080p) に抑える
 */
const float DOF_APERTURE_DIAMETER = 16.0;
// 基準 (DOF_STRENGTH 0.5, フルサイズ。既定は 2.0) の絞り径。ボケ半径の上限を広げる基準
const float DOF_APERTURE_REFERENCE = 8.0;
// ボケ半径の上限 (画面高さ比)。既定の絞りの時の値
const float DOF_MAX_RADIUS = 0.022;
/*
 * 絞り径 (遠景のボケの画面比はこれに比例) が既定の何倍かに合わせて上限を広げる、その倍率の上限
 * 0.022 x 7 = 画面高さの 15% (1080p で半径 166 px)。マクロ撮影の背景の大きなボケまで出し、
 * それ以上はサンプル数と前ボケの探索が追いつかないので打ち切る
 */
const float DOF_MAX_RADIUS_SCALE = 7.0;
// ミップの上限 (これ以上は四角いブロックが見える)
const float DOF_MAX_LOD = 4.0;
/*
 * 大きなボケのサンプル数: 1 サンプルの受け持ち幅がこの値 (px, 1080p 換算) 以下になる数まで増やす
 * 幅が粗いと点光源の玉ボケがサンプル配置のまだら・花のように欠けた縁になる (16 はまだら、11 で滑らか)
 * 既定の上限半径 (画面高さの 2.2%) では基本数 (DOF_QUALITY) のままなので、既定の見た目と負荷は解像度に依らず変わらない
 */
const float DOF_SAMPLE_SPACING = 11.0;
const float REFERENCE_HEIGHT = 1080.0;  // px: 画素数で決めた値を画面の高さに合わせて拡縮する基準
#if DOF_QUALITY == 0
#define DOF_SAMPLE_LIMIT 256
#elif DOF_QUALITY == 1
#define DOF_SAMPLE_LIMIT 384
#else
#define DOF_SAMPLE_LIMIT 512
#endif
/*
 * 前ボケを前景の層に入れ始める半径と、全部入れる半径 (DOF_SAMPLE_SPACING の倍数)
 * 層は composite22 の compute が分け、fragment が背景の層の上に覆う割合だけ重ねる (lib/post/dof.glsl dofNearShare)
 */
const vec2 DOF_NEAR_LAYER_COC = vec2(0.5, 1.0);
// 中心が前ボケの時、前景の層の送り元のボケ半径がその何倍より小さければ中心より奥 (中心の面に隠れる) とみなすか
const vec2 DOF_NEAR_BEHIND = vec2(0.9, 0.97);
// 背景の層の送り元を、中心を覆う前景として数え始める・全部数えるボケ半径の差 (サンプル間隔の倍数)
const vec2 DOF_OCCLUDER_COC = vec2(0.25, 0.5);
/*
 * 前ボケの届く半径を集めるタイルの 1 辺 (px)。composite18 と composite22 の compute の local_size と同じ値にする
 * 画素ごとに決まった数の点で探すと、細い柵や葉の前ボケを取りこぼして元の輪郭の形に切れたので、タイルの中の全画素の最大を周りへ広げる
 */
const int DOF_TILE_SIZE = 16;
/*
 * 既定の上限半径を超えるボケのミップの上限と、サンプル間隔に対するミップの上乗せ (log2)
 * 上乗せ 0 はまだら、1 以上は玉ボケの縁がガウスのように柔らかくなりすぎる (プレビューで 0 / 0.5 / 0.75 / 1 / 1.5 を比較)
 */
const float DOF_MAX_LOD_LARGE = 6.0;
const float DOF_LARGE_LOD_BIAS = 0.75;
// 絞り羽根の回転 (rad)
const float DOF_BLADE_ROTATION = 0.2;
/*
 * 縁の明るいボケ (LP_BOKEH_RIM / LP_SA_RIM) を効かせるボケ半径 (px) の範囲。実際の縁は円板の数 % の細い輪で、数 px の小さなボケでは
 * 画素と回折でならされて見えない。小さなボケにもそのまま掛けると、白飛びの点が中心の暗い 2-4 px の輪になり、点の中心が黒く抜けて見えた
 */
const vec2 DOF_RIM_COC = vec2(1.5, 4.0);
// 絞り羽根の丸みはレンズプリセット (LP_BLADE_ROUNDNESS)

/*
 * にじみ全体の強さ (設定 LENS_GLOW_STRENGTH)。明るい物の周りに光が広がる効果の「広げる量」に掛ける
 * ブルームの混合率、点像の配る割合、フレア系 (ゴースト・光条・ハロー・グレア・汚れ・ストリーク)、球面収差の滲み、ハレーション、玉ボケの縁
 * 配り直す効果 (点像) は総量を変えず、配る割合にだけ掛ける
 */
#define GLOW_GAIN float(LENS_GLOW_STRENGTH)
#define FLARE_GAIN float(LENS_FLARE_STRENGTH * GLOW_GAIN)
#define POINT_SPREAD_GAIN float(LENS_POINT_SPREAD_STRENGTH * GLOW_GAIN)

// ブルーム
const int BLOOM_LEVELS = 7;          // 1/2 .. 1/128
const int BLOOM_PADDING = 4;         // タイル間の隙間 (ピクセル)。ぼかしの滲み込みを防ぐ
// 合成時のレベル間の減衰 (幾何級数)。小さいほど狭くタイトな光
// ルックのプリセットの値 (ナチュラルは 0.82)
#define BLOOM_LEVEL_DECAY float(LK_BLOOM_SPREAD)
/*
 * シーンとの混合率 (BLOOM_STRENGTH = 1 の時)
 * 加算ではなく mix なので総エネルギーは保存される (PSF の畳み込みとして扱う)
 */
const float BLOOM_AMOUNT = 0.16;
/*
 * 夜 (太陽が地平線の下) のブルームの混合率の倍率。夜は露出が上がって月とその照り返し・光源だけが飛び抜けて明るく、
 * 昼と同じ混合率では滲みが薄くて光って見えない。地面や空は一様なので、混合しても全体の明るさは変わらない
 * 夜の判定と屋外の判定は露出の持ち上げ (applyEnvironmentExposure) と同じにそろえる (地上の屋外だけ。洞窟・屋内・ネザー・エンドは昼と同じ)
 * ブルームを強めた設定で画面全体がぼけないよう、増した後の混合率は元の値と NIGHT_BLOOM_MIX_MAX の大きいほうまでに止める
 * 3 倍では満月の夜に丘から見た遠くの村の灯りのにじみの半径 (幅 1280 で) が 12〜19 px になり、実写の遠景の夜景 (3.5〜14 px) より広く霞んで
 * まぶしく見えた (撮影で測った値)。1.5 倍で 13〜15 px、1 倍 (昼と同じ) で 9〜14 px。新月の 17〜22 px は倍率によらない (灯りに照らされた雪の広がりで、にじみではない)
 * 今は 1 にしたので、この倍率と NIGHT_BLOOM_SUN_Y・NIGHT_BLOOM_MIX_MAX は効かない (final の式は昼と同じ混合率になる)。夜だけ強める時に戻すため残す
 */
const float NIGHT_BLOOM_GAIN = 1.0;
const vec2 NIGHT_BLOOM_SUN_Y = vec2(-0.2, -0.05);
const float NIGHT_BLOOM_MIX_MAX = 0.35;
// 雨・水中で広いブルームを足す量
const float BLOOM_RAIN_BOOST = 0.6;
const float BLOOM_WATER_BOOST = 1.0;
// ブルーミーフォグ: この距離 (ブロック) で約 63% 効く
const float BLOOM_FOG_DISTANCE = 160.0;
/*
 * 溶岩のブルームの元の明るさの倍率。溶岩の見た目は露出後 LAVA_EXPOSED_MAX (deferred30) で頭打ちにしてあり、
 * そのままではブルーム (混合率 BLOOM_AMOUNT) の滲みが周りの壁より暗く、光って見えない
 * シーンの HDR は変えず (露出・DoF・反射の色はそのまま)、ブルームの縮小 (composite23) でだけ溶岩の分を明るくする
 */
// 設定 LAVA_BLOOM。1.0 で 10 倍、0 で他と同じ (倍率なし)
const float LAVA_BLOOM_GAIN = 1.0 + 9.0 * LAVA_BLOOM;
// 溶岩の画素で下げるブルームの混合率の割合 (final)
// 倍率によらず、溶岩の上に乗る自分のブルームが元の 1.5 倍 (倍率 10 で 0.85 下げた量) になるよう倍率から決める
const float LAVA_SELF_BLOOM = 1.5;
const float LAVA_SELF_BLOOM_CUT = max(1.0 - LAVA_SELF_BLOOM / LAVA_BLOOM_GAIN, 0.0);
/*
 * 溶岩の面を淡くする量 (final)。LAVA_BRIGHTNESS が LAVA_PALE_FROM (溶岩のトーンマップの持ち上げが頭打ちになる所) を超えた分で、
 * 設定の上限 LAVA_PALE_TO で LAVA_PALE_MAX。0.4 で面の輝度が 0.65 前後 (色相はそのまま、彩度 0.3 前後) になり、照り返しに並ぶ
 * 白へ寄せると青も上がって桃色寄り (色相 14 度) になった。夜の溶岩湖の実写の明るく淡い所は (255, 196, 140) 前後
 * (色相 30-45 度、彩度 0.45 前後) なので、白ではなくその色 (LAVA_PALE_TINT、線形) へ寄せる
 */
const float LAVA_PALE_FROM = 1.0;
const float LAVA_PALE_TO = 5.0;
const float LAVA_PALE_MAX = 0.8;
const vec3 LAVA_PALE_TINT = vec3(1.0, 0.66, 0.36);
// 寄せる割合を決める、トーンマップ後の線形の緑 / 赤の範囲 (LAVA_BRIGHTNESS 5 で溶岩の画素の 1 割-9 割)。暗い所の割合
const vec2 LAVA_PALE_HOT = vec2(0.2, 0.42);
const float LAVA_PALE_COOL = 0.3;
const float LAVA_FACE_PALE = clamp((LAVA_BRIGHTNESS - LAVA_PALE_FROM) / (LAVA_PALE_TO - LAVA_PALE_FROM), 0.0, 1.0) * LAVA_PALE_MAX;

// レンズ (強さの割合はプリセット lib/post/lens_presets.glsl)
const float VIGNETTE_SCALE = 0.8;
// F 値の上限と、DOF_STRENGTH 0.5 (既定は 2.0) での F 値 (焦点距離 17mm / 絞り径 8mm)。収差の開放連動の基準
const float LENS_F_MAX = 22.0;
const float LENS_F_REFERENCE = 2.14;
/*
 * ゴースト: 物理量 (2 面の反射率の積と広がり) に掛ける倍率
 * Minecraft の太陽は照度と円盤の輝度が控えめで、現実の写真ほど眩しくないので少し盛る
 */
const float LENS_GHOST_GAIN = 10.0;
// 前玉の像が点に収束するゴーストの倍率の下限 (tools/gen_lens_ghosts.py の MIN_SCALE と揃える)
const float LENS_GHOST_MIN_SCALE = 0.03;
/*
 * 画面の明るい画素のゴーストの倍率 (反射率に掛ける。composite24 参照)、コートの反射色を残す割合、縮んだゴーストの集光の上限
 * 単層コートで手持ちのたいまつ・近くのランタンのゴーストが淡く見える程度 (400 / 集光 4 倍では橙の塊が浮いた)
 */
const float LENS_SCREEN_GHOST_GAIN = 150.0;
const float LENS_SCREEN_GHOST_SATURATION = 0.5;
const float LENS_SCREEN_GHOST_MAX_GATHER = 2.0;
// 画面ゴースト・ストリークの元にする明るさの閾値 (露出後, ぼかしたタイルの値)。これ以下 (空など) からは出さない
const float LENS_SCREEN_THRESHOLD = 0.3;
const float LENS_STREAK_THRESHOLD = 0.5;
// 画面ストリークの長さ (画面幅比) と強さ
const float LENS_STREAK_LENGTH = 0.35;
const float LENS_STREAK_GAIN = 0.08;
/*
 * スターバースト: テクスチャの 1 単位 (Airy 半径) の表示の大きさ (tan, F2.14 の時)
 * テクスチャは Airy 半径の 50 倍まで焼いてあるので、光条は約 0.3 (画面高さの 4 割) まで伸びる
 */
const float LENS_STAR_AIRY = 0.006;
const float LENS_STAR_GAIN = 1.0;
// 開放での光条の残り (割合) と、開放 F 値の何倍 + 1 まで絞ると羽根の形が出きるか
const float LENS_STAR_OPEN = 0.35;
const float LENS_STAR_STOPDOWN_RANGE = 1.5;
const float LENS_STAR_R_MIN = 0.25;
const float LENS_STAR_R_MAX = 50.0;
/*
 * 夜の月のフレアの倍率 (全体 / 光条だけ)。月の円盤は放射を物理より大きく下げてある
 * (constants.glsl の MOON_NIGHT_BRIGHTNESS) ので、照度どおりのフレアだと小さな円盤から昼の太陽並みの星形が伸びた
 */
const float LENS_MOON_FLARE = 0.35;
const float LENS_MOON_STARBURST = 0.12;
// ハロー: 画面中心からの半径 (tan, 縦) と幅
const float LENS_HALO_RADIUS = 0.42;
const float LENS_HALO_WIDTH = 0.025;
const float LENS_HALO_GAIN = 0.004;
// ベーリンググレア: 光源の周りの広い滲み (照度に対する割合, 広がり tan) と、画面全体のヘイズ (ブルーム最粗の混合率)
const float LENS_VEIL_SUN_GAIN = 0.004;
const float LENS_VEIL_SUN_SIGMA = 0.35;
const float LENS_VEIL_HAZE = 0.03;
/*
 * 点像の裾: 白飛び分 (colortex8) から周りへ配る割合 = 下限 + ベーリンググレアの強さ x 傾き (散乱の強いレンズほど大きい)
 * 4 段 (半径 約 2, 4, 8, 16 px) へ同じエネルギーずつ配るので裾は r^-2 になる。現代の単焦点で約 0.41
 * 白く飛ぶ大きさは配る割合の平方根で増えるので、明るい点やつながった塊ほど大きくにじむ (0.06 ではどの点も同じ大きさに見えた)
 * 水面のきらめきは数を絞って 1 つずつを明るくしているので、0.10 では 1-2 画素の小さな点に留まり、隣のきらめきや波の面と
 * にじみがつながらなかった
 */
// 設定 LENS_POINT_SPREAD_SIZE の段 (裾の割合, 芯の割合, 芯の sigma px)。段の大きさ: 小 1-2 px, 中 3-5 px, 大 4-8 px, 特大 7-10 px
#if LENS_POINT_SPREAD_SIZE == 0
const vec3 POINT_SPREAD_SHAPE = vec3(0.10, 0.22, 0.7);
#elif LENS_POINT_SPREAD_SIZE == 1
const vec3 POINT_SPREAD_SHAPE = vec3(0.22, 0.32, 0.9);
#elif LENS_POINT_SPREAD_SIZE == 2
const vec3 POINT_SPREAD_SHAPE = vec3(0.40, 0.40, 1.1);
#else
const vec3 POINT_SPREAD_SHAPE = vec3(0.60, 0.35, 1.3);
#endif
const float POINT_SPREAD_BASE = POINT_SPREAD_SHAPE.x;
const float POINT_SPREAD_PER_GLARE = 0.035;
const int POINT_SPREAD_LEVELS = 4;
// 最も粗い段の手前の段で近くに白飛び分が無い画素は 4 段の読みを省く
const int POINT_SPREAD_GATE_LEVEL = 5;
/*
 * DoF のボケ半径 (px) がこの値に達すると芯と裾を重ねない (ボケた点は玉ボケに任せる)。芯と裾は DoF の前の白飛び分を点の中心から引くので、
 * ボケて広がった点に掛けると中心が引かれて黒く抜け、鋭い芯が重なった輪の玉ボケになった
 */
const float POINT_SPREAD_COC_FADE = 2.0;
/*
 * 点像の芯: 回折・センサー・現像の滲みで、点のエネルギーの一部が半径 1-2 px に広がる。白を大きく超えた点ほど芯の周りまで
 * 白く飛び、明るい点ほど大きな光の塊に見える (裾の r^-2 だけでは隣の画素へ行く分が 1% 未満で、点が 1 画素の白い四角に見えた)
 * 白飛び分のうち POINT_CORE_SHARE をガウス (sigma POINT_CORE_SIGMA px) で配る。1 軸 5 回 (中心、1-2 px と 3-4 px をそれぞれ双線形で
 * 1 回) の読みを掛け合わせた 9 x 9 の重みにする。2 px で切ると (3 x 3 の読み)、白を大きく超えた点では 2 px の重み (中心の 2 割) でも
 * 白く飛び、3 px で 0 になるので、点や鎖の周りに縁の立った四角い光が出て、その外が黒い枠に見えた
 * 芯が大きいと、白をわずかに超えた暗い点まで 3-5 px の丸になり、明るさによらず同じ大きさの丸い粒が並んだ (水面のきらめきが
 * 多く暗かった時)。きらめきを少数の明るい点にした後は、芯も大きくして 1 つのきらめきを大きく光らせる
 */
const float POINT_CORE_SHARE = POINT_SPREAD_SHAPE.y;
const float POINT_CORE_SIGMA = POINT_SPREAD_SHAPE.z;
// x px 離れた重み (中心で 1)
#define POINT_CORE_G(x) exp(-0.5 * (x) * (x) / (POINT_CORE_SIGMA * POINT_CORE_SIGMA))
const float POINT_CORE_NORM = 1.0 / (1.0 + 2.0 * (POINT_CORE_G(1.0) + POINT_CORE_G(2.0) + POINT_CORE_G(3.0) + POINT_CORE_G(4.0)));
// 1 軸の読みの重み (中心、1-2 px、3-4 px) と位置 (px)。片側の 2 画素を、重みの比の位置の双線形の 1 回で読む
const vec3 POINT_CORE_TAP_W = vec3(1.0, POINT_CORE_G(1.0) + POINT_CORE_G(2.0), POINT_CORE_G(3.0) + POINT_CORE_G(4.0)) * POINT_CORE_NORM;
const vec3 POINT_CORE_TAP_X = vec3(0.0, (POINT_CORE_G(1.0) + 2.0 * POINT_CORE_G(2.0)) / (POINT_CORE_G(1.0) + POINT_CORE_G(2.0)),
    (3.0 * POINT_CORE_G(3.0) + 4.0 * POINT_CORE_G(4.0)) / (POINT_CORE_G(3.0) + POINT_CORE_G(4.0)));
// 汚れ: 光源の周りの散乱光 (照度に対する割合, 広がり tan) と、明るい画素の周りの散乱 (広いブルームに対する割合)
const float LENS_DIRT_SUN_GAIN = 0.006;
const float LENS_DIRT_SUN_SIGMA = 0.45;
const float LENS_DIRT_BLOOM_GAIN = 0.25;
// アナモルフィックの横ストリーク (太陽): 長さと太さ (tan), 照度に対する割合
const float LENS_STREAK_SUN_LENGTH = 0.5;
const float LENS_STREAK_SUN_WIDTH = 0.004;
const float LENS_STREAK_SUN_GAIN = 0.004;
// 倍率色収差: 画面の隅で波長 410 / 690nm がずれる量 (UV の倍率, LP_CA = 1 の時)
const float LENS_CA_SCALE = 0.004;
// 軸上色収差: ピント面での R/B のボケ半径 (ピクセル @1080p, LP_AXIAL_CA = 1, 既定の F 値の時)
const float LENS_AXIAL_CA_PX = 1.5;
// 球面収差: 狭いブルームへの混合率 (LP_SOFT_FOCUS = 1 の時)
const float LENS_SOFT_FOCUS_AMOUNT = 0.35;
// 処方の球面収差のハロー (LENS_SOFT_HALO_TABLE) の割合に掛ける倍率 (1 = 処方の点像のエネルギーどおり)
const float LENS_SOFT_HALO_GAIN = 1.0;
// ハレーション: 露出後の閾値と色 (フィルムベースで反射して赤い層だけが感光する)
const float LENS_HALATION_THRESHOLD = 0.8;
const vec3 LENS_HALATION_TINT = vec3(1.0, 0.28, 0.08);
const float LENS_HALATION_GAIN = 0.6;
// 非点収差 (ぐるぐるボケ): 画面の隅でのボケの接線方向の伸び (LP_SWIRL = 1 の時)
const float LENS_SWIRL_STRETCH = 0.6;
// 像面湾曲: 画面の隅でピント距離が縮む割合 (LP_FIELD_CURVATURE = 1 の時)
const float LENS_FIELD_CURVATURE_SCALE = 0.35;
// 負の像面湾曲 (周辺ほどピントが奥) で、ピント距離の割り算が 0 や負にならないための下限 (隅でピント距離 5 倍まで)
const float LENS_FIELD_CURVATURE_MIN = 0.2;
/*
 * 処方の像面の焦点ずれ (LP_FIELD_ZT / ZS, mm) をボケに足す時の基準: 135 判の対角の半分 (mm)。画面の隅をこれに合わせる
 * 1 軸あたりの上限 (画面の高さ比)。処方の設計画角の外 (Flektogon の隅) で像面が崩れた分を伸ばしすぎない
 * (0.025 では Flektogon の画面の外側 1/3 が流れて見えた。開放の Canon 50/1.2 の隅の非点収差もこの上限で止まる)
 */
const float LENS_FRAME_HALF_DIAGONAL_MM = 21.63;
const float LENS_FIELD_DEFOCUS_MAX = 0.01;
// 陣笠型の歪曲で、枠の外を読まない拡大率を決めるために端に沿って調べる点の数 (片側の端あたり)
const int LENS_DISTORTION_EDGE_STEPS = 8;
const float LENS_DISTORTION_NORM_MARGIN = 1e-4;
/*
 * 歪曲・魚眼を TAA の中で組み立てる (LENS_WARP_IN_TAA)
 * AUTO_AMOUNT: 自動で有効にする歪曲の大きさ (画面の倍率の変化の最大)。アナモルフィック (0.05) と処方どおりの
 *   Flektogon (0.023) は final のまま、Flektogon の強さ 3 (0.07) から TAA で組み立てる
 * SR_RAMP: 拡大率 1 から何倍分で超解像を効かせきるか (1 / RAMP 倍の拡大で全開)
 * KERNEL: 一番近い元の画素の中心が出力の画素の中心から d 画素 (出力) 離れた時の重み exp(-KERNEL d^2) (0.5 画素で 0.5)
 * SR_MOTION: 超解像を止める動きの速さ (出力の画素 / フレーム)。速い時は 1 フレームの補間に寄せて残像を出さない
 * MIN_BLEND: 今フレームの混合率の下限 (遠い元の画素しか来ないフレームが続いても履歴が固まらない)
 */
const float LENS_WARP_AUTO_AMOUNT = 0.06;
const float LENS_WARP_TAA_SR_RAMP = 2.0;
const float LENS_WARP_TAA_KERNEL = 2.77;
const float LENS_WARP_TAA_SR_MOTION = 2.0;
const float LENS_WARP_TAA_MIN_BLEND = 0.015;
// 魚眼の周辺光量・像面の表の rho = 1 に当たる半画角 (処方を解析した最大の画角)
const float LENS_FISHEYE_TABLE_ANGLE = 1.562070; // 89.5 度
// 口径食: 画面の隅での前玉の縁と絞りのずれ (開口半径比, LP_CATS_EYE = 1 の時)
const float LENS_CATS_EYE_SCALE = 1.0;
// トリウムガラスの黄変 (LP_YELLOWING = 1 の時の透過色)
const vec3 LENS_YELLOWING_TINT = vec3(1.0, 0.9, 0.68);
// 光源の可視判定 (composite25): 丸い円盤の何倍の範囲を見るか、平滑化の速さ (1/秒)、画面外の許容幅 (UV)
const float LENS_VIS_DISC_SCALE = 1.3;
/*
 * 光源の点が見えているかの明るさの判定: 空の平均の x 倍から見え始め、そこから 2^y 倍で見えきる
 * 丸い円盤は放射が空の数万倍ある。バニラのテクスチャは照度の 10 倍ほどの放射 (晴れた昼で空の平均の 100 倍前後) なので、
 * 円盤の閾値のままだと遮る物が無くても半分ほどしか見えないと数える
 */
#if SUN_MOON_STYLE == 0
const vec2 LENS_VIS_SKY_RATIO = vec2(2.0, 4.0);
#else
const vec2 LENS_VIS_SKY_RATIO = vec2(4.0, 10.0);
#endif
// バニラの四角を調べる格子の 1 辺の点の数 (16 x 16 = composite25 の 256 スレッド)
const uint LENS_VIS_SQUARE_GRID = 16u;
// 光源の四角の上での光条の滲みの広がり (Airy 半径の倍数)。四角で畳み込んだ明るさへ割り戻す点像の大きさ
const float LENS_STAR_SOURCE_SIGMA = 3.0;
const float LENS_VIS_SPEED = 12.0;
// 見え具合が下がる向きの速さ (1/秒)。遅いと、遮る物が急に来た時に光源の位置のグレア・ハロー・ゴーストが遮る物の上にじわっと残る
const float LENS_VIS_HIDE_SPEED = 60.0;
const float LENS_VIS_OFFSCREEN = 0.25;
// 画面の外の光源に目の位置の影マップの判定を掛け始める幅 (UV)。端をまたぐ時にフレアが跳ばないよう、この幅で混ぜる
const float LENS_VIS_EYE_FADE = 0.05;
// フィルムグレインの振幅 (sRGB) は設定 FILM_GRAIN。既定はデジカメのセンサーノイズ程度の微弱な値

// アナログ (ANALOG OFF の本文に残さない)
#ifdef ANALOG
// インターレースのフィールドのずれを、フレームの長さで割る時の下限 (秒)。止まった直後の極端に短いフレームで割り過ぎない
const float ANALOG_FRAME_TIME_MIN = 0.001;
// 1 フィールドのずれの上限 (出力の px)。視点の瞬間移動で読む位置が大きく飛ばない。見た目の調整値
const float ANALOG_INTERLACE_MAX_PX = 24.0;
// 解像のガウスの幅 (仮想の画素 / 走査線)。形式の 1 画素の開口に近い見た目の調整値。縦はケル係数で広げる
const float ANALOG_SOFT_SIGMA_X = 0.5;
const float ANALOG_SOFT_SIGMA_Y = 0.5;
// インターレースの縦の実効の解像 (ケル係数)
const float ANALOG_KELL = 0.7;
// 輪郭強調の強さ 1 の時の倍率と、強調しない細かい揺らぎ (コアリング) の幅 (表示値の Y')。見た目の調整値
const float ANALOG_SHARPEN_GAIN = 0.8;
const float ANALOG_SHARPEN_CORING = 0.01;
/*
 * スミアの露出連動: 暗い場面 (適用 EV が DARK 以下、シャッター 1/60 秒) を倍率 1 とし、晴天 (DAY 以上) で 2^AP_SMEAR_SHUTTER_STOPS 倍まで強める
 * Ray の適用 EV は補正を緩める曲線 (EXPOSURE_CURVE) を通るので、晴天でも上限 EXPOSURE_MAX_EV に届かない
 * (26.1.2 の実測で晴天 0.35〜0.5、夕日 0、洞窟 -1.2、夜の村 -2.6)。上限から測ると一度も効かないので実測の値で置く
 */
const float ANALOG_SMEAR_SHUTTER_EV_DARK = -2.0;
const float ANALOG_SMEAR_SHUTTER_EV_DAY = 0.0;
// シャッター速度が決まっている時 (カメラの露出かシャッター速度の反映) のスミア比の基準の蓄積時間 (秒)。これより長いと弱めない
const float ANALOG_SMEAR_SHUTTER_REFERENCE = 1.0 / 60.0;
/*
 * 露出がカメラの時のゲイン: ISO / BASE (BASE が 0 dB)。上限は置かず、ISO を上げるほどノイズが増え続ける
 * (5 段 = ISO 3200 で夜の村の空と壁が色ノイズで覆われる。DV の手動のゲインの最大は 18 dB = 3 段)
 */
const float ANALOG_ISO_BASE = 100.0;
// センサーのノイズの強さ 1 の時の線形の振幅 (表示値を Rec.709 の逆で線形へ戻した単位)。見た目の調整値
// 解像の 3x3 がノイズも平均するので、その後で 26.1.2 の夜の村の暗部の輝度のノイズがプリセット 1 で約 2/255 になるようにした
const float ANALOG_SHOT_NOISE_SCALE = 0.08;
const float ANALOG_DARK_NOISE_SCALE = 0.0066;
const float ANALOG_CHROMA_NOISE_SCALE = 0.021;
// 乱数の種類ごとの salt (hash3 の第 3 成分 = フィールドの番号 x ANALOG_SEED_COUNT + salt。種類どうしが同じ入力を共有しない)
const uint ANALOG_SEED_COUNT = 10u;
const uint ANALOG_SEED_SHOT_Y = 0u;
const uint ANALOG_SEED_SHOT_RGB = 1u;
const uint ANALOG_SEED_DARK = 2u;
const uint ANALOG_SEED_CHROMA = 3u;
const uint ANALOG_SEED_FPN_PIXEL = 4u;
const uint ANALOG_SEED_FPN_COLUMN = 5u;
const uint ANALOG_SEED_HOT = 6u;
const uint ANALOG_SEED_MOSQUITO = 7u;
const uint ANALOG_SEED_DROPOUT_EVENT = 8u;
const uint ANALOG_SEED_DROPOUT_BLOCK = 9u;
// 固定パターンノイズとホットピクセルの強さ 1 の時の線形の振幅。ゲインで増え、暗い場面でだけ見える大きさにした見た目の調整値
const float ANALOG_FPN_SCALE = 0.004;
const float ANALOG_HOT_PIXELS_SCALE = 0.03;
// DV の DCT のブロックの大きさ (仮想の輝度の画素)
const float ANALOG_BLOCK_SIZE = 8.0;
// ブロックの強さ 1 の時に捨てる細部の幅 (表示値の Y')。モスキートの強さ 1 の時の倍率。見た目の調整値
const float ANALOG_BLOCK_DEADZONE = 0.015;
const float ANALOG_MOSQUITO_GAIN = 0.5;
// 1 回のドロップアウトが続くフィールドの数 (見た目の調整値。1 フィールドでは視点を回していても見えない)
const uint ANALOG_DROPOUT_FIELDS = 4u;
// Rec.709 の OETF の係数 (V = 4.5 L (L < 0.018)、1.099 L^0.45 - 0.099)
const float ANALOG_REC709_SLOPE = 4.5;
const float ANALOG_REC709_SCALE = 1.099;
const float ANALOG_REC709_EXPONENT = 0.45;
const float ANALOG_REC709_BREAK = 0.018;
// ビデオの記録の上限 (109 %。ニーは AP_KNEE_RANGE 段分の明部をここまでに収める)
const float ANALOG_KNEE_CLIP = 1.09;
// 109 % の表示の扱い 0 = 109 % まで記録して表示は 100 % で切る (PC で DV を見た時の扱い) 1 = 109 % を表示の 1.0 に写す
// 既定は 0。1 は比較を撮り直す時のために残す (定数の #if で外れ、0 の本文には入らない)
#define ANALOG_KNEE_SUPERWHITE_MODE 0
// ブルーミングの片側のタップの数 (見た目の調整値。長さ 16 でも 4 本おきに読む)
const int ANALOG_BLOOMING_TAPS = 4;
#endif

#endif
