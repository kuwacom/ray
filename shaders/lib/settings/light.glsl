#ifndef SETTINGS_LIGHT_GLSL
#define SETTINGS_LIGHT_GLSL

// ブロックライト / ボクセル (light モジュール)
#define VOXEL_VOLUME 2 // [0 1 2 3 4] 0=128x64x128 1=192x96x192 2=256x128x256 3=384x128x384 4=256x256x256 (上下も横と同じ立方体)
#define VOXEL_LOD // ボクセルの LOD の総スイッチ。OFF は窓の外のボクセル (VOXEL_FAR_RANGE) とレイの距離 LOD (VOXEL_RAY_LOD_MODE) を両方 0 にする (lib/settings/internal.glsl)
#define VOXEL_FAR_RANGE 384 // [0 128 192 256 384 512 768 1024 1536 2048] 細かい窓の外を、カメラ中心の水平の正方形 x ワールドの高さの 1 ブロック 1 bit のボクセルで持つ半径 (ブロック、影の距離と描画距離が上限)。窓の外の設置光源の直接光と影、ボクセル GI のレイを辿る。0=なし。512 より上は 512 と同じ (lib/settings/internal.glsl)
#define VOXEL_FAR_RAY_SCALE 4 // [1 2 4] 細かい窓の外の着色点の、光源の影とボクセル GI のレイの本数をこの数で割る (1 で減らさない)。既定 4 は、上空から見下ろす昼で 2 より 1.7 ms 軽く、遠くの灯りの影の形は 1・2 と見分けがつかなかったため
#define VOXEL_RAY_LOD_MODE 1 // [0 1 2] ボクセルのレイ (光源の影・ボクセル GI) を遠くの着色点で減らして簡素にする 0=なし 1=フル (1 ブロックのまま判定を省く) 2=LOD (光源の影はフルと同じ。ボクセル GI は遠くを粗いセルで辿る)
#define VOXEL_RAY_LOD_NEAR 32 // [16 24 32 48 64 96] これより遠い着色点のレイの本数を減らし、光源の影はエンティティを省く (ブロック)
#define VOXEL_RAY_LOD_FAR 64 // [32 48 64 96 128 192 256 384 512] 2 段目の始まり (ブロック)。光源の影は形と色付けも省き、LOD の GI は 4 ブロックのセル (その先は 2 倍ごとに 1 段粗く)
#define VOXEL_RAY_LOD_LEVELS 2 // [1 2 3] LOD の粗いセルの段の数 1=2 ブロックだけ 2=4 ブロックまで 3=8 ブロックまで
#define VOXEL_RAY_LOD_RAY_SCALE 2 // [1 2 4] 遠い着色点の光源の影とボクセル GI のレイの本数を、段ごとにこの数で割る (1 で減らさない)
#define VOXEL_RAY_LOD_BAND 8 // [0 4 8 16 32] 段の境目を画素ごとにずらす幅 (ブロック)。0 で境目が線になる
#define VOXEL_RAY_LOD_GI_DISTANCE 32 // [32 48 64 96 128] VOXEL_RAY_LOD_MODE が 1 以上の時のボクセル GI のレイの長さ (ブロック、GI_MODE 3)。LOD は 32 より先を粗いセルで辿る
#define FLOODFILL // 色付き floodfill (間接光のベース)
#define TRANSLUCENT_BLOCK_CAUSTIC_MODE 0 // [0 1 2 3 4 5 6] ガラスと氷の透過光の模様
#define TRANSLUCENT_BLOCK_CAUSTIC_RESOLUTION 16 // [16 32 64 128 192 256 384 512 768 1024] ガラスと氷の透過光を受ける面の一辺の最大マス数
#define TRANSLUCENT_BLOCK_CAUSTIC_STRENGTH 1.0 // [0.25 0.5 0.75 1.0 1.25 1.5 2.0] 反射・透過で光の模様を作る面の傾きの倍率
#define TRANSLUCENT_BLOCK_CAUSTIC_LENS_FOCUS 3.0 // [1.5 2.0 2.5 3.0 4.0 5.0 6.0 8.0] レンズの焦点距離 (ブロック)
#define TRANSLUCENT_BLOCK_CAUSTIC_CLEAR // 透明なガラスと、詳細な屈折のときの氷を対象にする
#define GLASS_CAUSTIC_STAINED // 色付きガラスを対象にする
#define GLASS_CAUSTIC_PANES // 板ガラスも対象にする
#define LIGHT_VANILLA_BLOCKLIGHT // バニラのブロックライト (ライトマップの明るさ) を、ボクセル体積の外のフォールバックに使う。OFF は体積の外にブロックライトを置かない
#define FLOODFILL_STRENGTH 0.25 // [0.0 0.1 0.2 0.25 0.3 0.35 0.4 0.5 0.6 0.8 1.0 1.25 1.5 2.0] 光源シャドウ ON 時の間接光の強さ
#define BLOCKLIGHT_BOUNCE 0.5 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 1.0 1.25 1.5 2.0 3.0 4.0] floodfill の壁の照り返しの濃さ (壁の色が光に混ざる) 0=なし
#define BLOCKLIGHT_BRIGHTNESS 1.0 // [0.1 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0 5.0 6.0 8.0]
#define BLOCKLIGHT_WARMTH 0.6 // [0.0 0.25 0.4 0.5 0.6 0.7 0.75 1.0] 0=中性 1=バニラ寄りの暖色
#define LIGHT_FALLOFF_MODE 1 // [0 1] 光源の届く距離の決め方 0=光源レベルに比例 (窓で切る) 1=光の量 (明るさ x レベル) の平方根 (届く距離での減衰を引いて端で 0 にする)
#define LIGHT_RANGE_MAJOR_MAX 20.0 // [12.0 15.0 18.0 20.0 24.0 28.0 32.0] LIGHT_FALLOFF_MODE 1 で、主要な光源 (たいまつ・ランタン・光源ブロック) の明るさ 1・レベル 15 の時に届く距離 (ブロック)。上限も兼ねる
#define LIGHT_RANGE_MAJOR_MIN 12.0 // [4.0 5.0 6.0 7.0 8.0 10.0 12.0 14.0 16.0 20.0 24.0 32.0] LIGHT_FALLOFF_MODE 1 で、主要な光源が届く距離の下限 (ブロック)
#define LIGHT_RANGE_MINOR_MAX 15.0 // [12.0 15.0 18.0 20.0 24.0 28.0 32.0] LIGHT_FALLOFF_MODE 1 で、弱い・群生する光源 (鉱石・アメジスト・マグマ・ヒカリゴケ・溶岩など) の明るさ 1・レベル 15 の時に届く距離 (ブロック)。上限も兼ねる
#define LIGHT_RANGE_MINOR_MIN 12.0 // [4.0 5.0 6.0 7.0 8.0 10.0 12.0 14.0 16.0 20.0 24.0 32.0] LIGHT_FALLOFF_MODE 1 で、弱い・群生する光源が届く距離の下限 (ブロック)
#define LIGHT_FLICKER // 炎系光源の揺らぎ
#define DECORATIVE_BLOCK_LIGHTS 2 // [0 1 2] 光らない鉱物ブロック (ラピス・エメラルド・ダイヤ・金・レッドストーン・アメジスト) 0=そのまま 1=発光のみ 2=光源
#define DECOR_LAPIS // ラピスラズリブロックを発光させる (DECORATIVE_BLOCK_LIGHTS が 1 以上の時)
#define DECOR_EMERALD // エメラルドブロックを発光させる
//#define DECOR_DIAMOND // ダイヤモンドブロックを発光させる
//#define DECOR_GOLD // 金ブロックを発光させる
#define DECOR_REDSTONE // レッドストーンブロックを発光させる
#define DECOR_AMETHYST // アメジストブロック・芽生えたアメジストを発光させる
#define DECOR_BRIGHTNESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 2.5 3.0] 鉱物ブロックの発光と、周りを照らす光の強さ (0 で光らない)
#define DECOR_SATURATION 2.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 1.75 2.0] 鉱物ブロックの発光と光の色の濃さ (輝度をなるべく保つ) 0=白 1=鉱物の色 2=原色に近い色 (アメジストは紫を少し濃くする所まで)
#define GLOW_LICHEN_LIGHT // ヒカリゴケを光源にする (OFF では周りを照らさない)
#define GLOW_LICHEN_BRIGHTNESS 0.45 // [0.1 0.2 0.3 0.4 0.45 0.6 0.8 1.0 1.5] ヒカリゴケが周りを照らす光の強さ
#define FIREFLY_BUSH_BRIGHTNESS 0.25 // [0.05 0.1 0.15 0.2 0.25 0.3 0.4 0.5 0.75 1.0] ホタルの茂みが周りを照らす光の強さ
#define EYEBLOSSOM_BRIGHTNESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0] 開いたアイブロッサムの淡い橙の発光と、周りを照らす光の強さ (0 で光らない)
#define LIGHT_SHADOWS // 設置光源の光源シャドウ (直接光のレイトレース)
#define LIGHT_SHADOW_STRENGTH 1.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0] 設置光源 (ドロップ・燃焼・発光エンティティの光も) の影の濃さ 0=影なし 1=真っ暗な影
#define LIGHT_TRACE_COUNT 4 // [1 2 3 4 6 8 12 16] 1 ピクセルあたりトレースする光源数
//#define LIGHT_TRACE_SPLIT // 光の当たる光源が LIGHT_TRACE_COUNT より多いピクセルで、明るい光源だけを確定でトレースし、残りの本数を明るさに比例したくじに回す
#define LIGHT_TRACE_RES 4 // [1 2 4] トレース解像度の分母 (1=フル 2=半分 4=1/4)
#define LIGHT_SHAPE_TRACE // ハーフブロック等の形状で遮蔽判定
#define LIGHT_SOURCE_SIZE 0.5 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0] 光源サイズ (半影の柔らかさ)
#define LIGHT_EMISSION_MASK_MODE 0 // [0 1 2] 光るブロックの照り返しの面の光り方 0=面全体 1=光る範囲の四角 2=テクスチャのマスク
#define LIGHT_LANTERN_DIFFUSION_STRENGTH 0.3 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0] 設置したランタンの光の拡散 0.0=くっきり 1.0=柔らかく
//#define LIGHT_TORCH_FLAME // 設置したたいまつの光を炎の位置から出し、棒が炎の下側を遮る (壁掛けは傾いた棒の先端)
#define LIGHT_TRANSLUCENT_TINT // 色ガラス越しの光の色付け
#define LIGHT_TRANSLUCENT_TINT_SATURATION 1.5 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] 色付きガラスなど水以外の半透明を通るブロックライト (floodfill と光源の影) の色の濃さ (輝度を保つ) 0=色なし
#define LIGHT_SPECULAR // ブロックライトの鏡面反射
#define LIGHT_SPECULAR_OCCLUSION // 光源のつやの遮り: 金属などのつやのある面で、壁に隠れた光源の鏡面反射を光源ごとのトレースで消す
#define LIGHT_DENOISE 2 // [0 1 2] 0=なし 1=時間 2=時間+空間
#define LIGHT_ENTITY_OCCLUSION // エンティティがブロックライトを遮る
#define LIGHT_PLAYER_OCCLUSION // プレイヤーがブロックライトを遮る
#define LIGHT_OCCLUSION_MODE 1 // [0 1] エンティティ遮蔽の方式 0=ボクセル (0.5 ブロックの箱) 1=三角形 (形状どおり)
#define LIGHT_ENTITY_TRIANGLES 4096 // [2048 4096 8192 16384] 三角形方式で保持する三角形の上限
#define LIGHT_CONTACT_SHADOWS // スクリーンスペース接触影でボクセル外の細部を補う
#define LIGHT_CULL_MODE 2 // [0 1 2] 光源が上限を超えた時に残す光源の選び方 0=到着順 (毎フレーム入れ替わる) 1=近い順 2=明るさ x 近さ
#define LIGHT_MAX_COUNT 4096 // [1024 2048 4096 8192] 1 フレームに登録する光源の総数の上限
#define LIGHT_BIN_LIGHTS 48 // [16 24 32 48 64 96 128] ライトビン (8x8x8 ブロック) 1 つに入る光源数の上限
#define LIGHT_TRACE_STEPS 96 // [48 64 96 128 192] 光源の影のレイが辿るセル数の上限
#define LIGHT_SPECULAR_COUNT 2 // [1 2 4 6 8] 鏡面反射を付ける光源数 (照度の大きい順)
// 関数の引数の配列の大きさに使う。BBS や Iris Uniforms の置き換えの対象から外すため、#if で参照して定数のまま残す (surface.glsl の同じ注記)
#if defined LIGHT_SPECULAR_COUNT
#endif
#define LIGHT_CONTACT_SHADOW_COUNT 2 // [1 2 4 8 16] 接触影を付ける光源数 (寄与の大きい順)
#define HAND_LIGHT // 手持ち光源
#define HAND_LIGHT_RAYS // 手持ち光源のレイトレース影
#define HAND_LIGHT_SS_SHADOWS // 手持ち光源のスクリーンスペース影 (手・エンティティの遮蔽)
#define HAND_LIGHT_BRIGHTNESS 1.0 // [0.1 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0]
#define HAND_LIGHT_SHADOW_STRENGTH 0.6 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1.0] 手持ち光源の影の濃さ 0=影なし 0.6=直接光の影は真っ暗 (照り返しあり) 1=照り返しなし
#define ENTITY_LIGHTS // 動的エンティティ光源の総スイッチ
#define ITEM_LIGHTS // ドロップした光源アイテム
#define PROJECTILE_LIGHTS // 投擲物 (光る矢・火の玉等)
#define BURNING_ENTITY_LIGHTS // 燃えているエンティティ
#define GLOWING_ENTITY_LIGHTS // 発光エンティティ (ブレイズ・グロウイカ等)
#define CHARGED_CREEPER_LIGHT // 帯電したクリーパーとウィザーの防壁の電気の渦が周りを照らす
#define CHARGED_CREEPER_LIGHT_BRIGHTNESS 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0] 電気の渦が周りを照らす光の強さ (見た目の明るさは変わらない)
#define FIREWORK_LIGHT // 花火の爆発が空の見える地面・壁と、空気 (霧・煙) を色付きで照らし、水面・ガラス・濡れた地面に映る
#define FIREWORK_LIGHT_STRENGTH 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0] 花火の爆発が周りを照らす光の強さ
//#define FIREWORK_FAR_SHADOWS // 細かいボクセル窓の外で受ける花火の光にも影を付ける
#define GENERIC_LIGHT // MOD などの ID の無い発光ブロックを、発光レベルから光源にする
#define GENERIC_LIGHT_BRIGHTNESS 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0] ID の無い発光ブロックが周りを照らす光の強さ (0 で周りを照らさない)
#define GENERIC_LIGHT_COLOR 0 // [0 1 2] ID の無い発光ブロックの光の色 0=炎 1=白 2=青白
//#define GENERIC_LIGHT_TEST // 検証用: 登録済みの発光ブロック (溶岩を除く) を ID の無いブロックとして扱い、汎用の光源だけで光らせる

#endif
