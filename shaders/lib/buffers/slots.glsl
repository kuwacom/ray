/*
 * colortex と画面相対の image の論理名 (時間で分け合う枠と、番号を移す枠だけ)
 * 本体はここに名前のある枠を colortexN で直接読まず、論理名で読む。番号を変えるときはこの表と RENDERTARGETS の数字を一緒に直す
 * 名前の無い枠 (G バッファなど) は colortexN のまま使う
 *
 * 1 行に 1 つ、`#define TEX_<名前> <sampler> // <最初のパス> -> <最後のパス>` の形で書く (tools/check_slots.py が読む)
 * - パスは Iris のプログラム名 (gbuffers は G バッファの描画全体)。`/` で並べたときは最も後のものまで
 * - (永続) は前フレームの値を読む枠で、1 フレームの全体を占める
 * - 他の括弧の中は説明で、検査は読まない
 * - 値に別の TEX_* を書くと同じ中身の別名になり、区間の重なりを問わない
 * - colortex は deferred / composite の 1 つのパスで前の用途を読み次の用途を書いてよい (Iris は読む側と書く側を分ける)。
 *   その時は前の用途の最後と次の用途の最初に同じパスを書く (composite2 の TEX_WATER_REFR -> TEX_TRANSLUCENT_TRANSMISSION)
 */
#ifndef BUFFERS_SLOTS_GLSL
#define BUFFERS_SLOTS_GLSL

//@include "/lib/common/samplers.glsl"
//@include "/lib/buffers/images.glsl"
//@include "/lib/settings.glsl"

#if RAIN_PARTICLES_MODE == 1 || defined RAIN_SPLASH
#define RAIN_PARTICLE_LAYER
#endif

#define TEX_TRANSLUCENT   colortex4   // gbuffers -> composite2 (composite2_f が近くの水面の鏡面を足す)
#define TEX_GI            TEX_GI_HIST // deferred11 -> composite2 / final (今フレームの出力と次フレームの履歴は同じ値。final は DEBUG_VIEW=6)
#define TEX_GI_HIST       colortex9   // deferred11 (永続) (GI_DENOISE 3 以上は deferred12 / 13 が均して書き直す) -> deferred10 / composite
#define TEX_CLOUD_LOW     colortex14  // deferred20 -> deferred21
#define TEX_FAINT_STARS   colortex14  // deferred28 -> deferred30 (空の画素だけ。深天体・惑星・統計の星と天の川、P 倍。a は惑星が表の星を透かす割合)
#define TEX_BLOOM         colortex14  // composite23 -> final
#define TEX_GODRAYS       colortex4   // composite12 -> composite19 (左上 1/GODRAYS_RES、scale.composite12-14)
#define TEX_TAA_HISTORY    colortex13  // composite20 (永続) -> final
#define TEX_RAIN_LIT      TEX_TAA_HISTORY // deferred31 -> composite4 (TAA 履歴の反対側。写実の雨筋と跳ね、RGB は P 倍)
#define TEX_RAIN_RESOLVE  blockLightRawSampler  // composite4 -> composite22 (雪片と跳ねは背景の復元後、前景の合成前に重ねる。RGB は P 倍)
#define TEX_SPARKLE_HIST  colortex8   // composite20 (永続) -> final
#define TEX_FRAME_FREE_TERRAIN TEX_SPARKLE_HIST // deferred29 -> composite1_b / composite2_e (白飛びの履歴の反対側。ガラスの輪郭を除いた半透明の地形、絶対値)
#define TEX_VELOCITY      colortex15  // gbuffers -> final (速度と装備の環境鏡面。写実の雪では b に粒の輝度、写実の雨と DoF では空いた b に負の被覆加重逆深度)
#define TEX_WATER_GLINT_ALPHA TEX_SPARKLE_HIST // composite2_a -> composite2 (a のみ、白飛びの履歴 rgb は維持)
#define TEX_WATER_GLINT_GAIN  TEX_VELOCITY // composite2_a -> composite2 (水の画素の b のみ、速度と装備は維持。背景追跡時は負の雨の逆深度を速度が無効な水面の a に退避)
#define TEX_WATER_BEHIND  colortex14  // deferred30 -> composite2_c / composite2_e / composite2_f / composite2 (水より先に描かれた半透明の地形の色。deferred30 が 0 にし、gbuffers_water が colortex4 と同じブレンドで重ね、屈折した向きで読む。方式 D 以外は composite1 で屈折先に替え、composite2_f が経路長を読む)
#define TEX_WATER_REFR    TEX_WATER_BEHIND // composite1 -> composite2 (方式 D 以外。composite1 で奥の層から屈折先に切り替わる)
#define TEX_GLASS_MIRROR  TEX_WATER_REFR // composite1 -> composite2 (水の屈折と排他、P 倍)
#define TEX_BLOCKLIGHT_HIST colortex7 // deferred2 (永続) -> deferred30
#define TEX_WATER_REFR_SPLIT TEX_BLOCKLIGHT_HIST // composite1 -> composite2 (方式 D。履歴を読み直さず、同じ番号の反対側に書く。composite2 の後に元へ戻す)
#define TEX_TRANSLUCENT_TRANSMISSION colortex14 // composite2 -> composite20_a (rgb = 透過率、a = 通常の透過率。ガラスは a < 0。光芒・ビーコン・火花・フォグが読む)
#define TEX_GI_AUX        colortex10  // deferred11 (永続) -> deferred10 (GI_EXTRA_RAYS、前フレームの値)
#define TEX_RAIN_FOCUS    TEX_GI_AUX  // deferred31 -> composite22 (GI 履歴の反対側。筋ごとにぼかした雨、RGB は P 倍)
#define TEX_SURFACE_MIRROR giRawSampler         // composite1 -> composite2 (水か不透明面の鏡面 SSR、P 倍。image は TEX_GI_RAW と共用)
#define TEX_EARLY_MIRROR   blockLightAuxSampler // composite1 -> composite1 (compute から fragment へ。ガラスの鏡面 SSR と水面のビーコンの像、P 倍)
#define TEX_WATER_SUNVIS  blockLightRawSampler  // composite1 -> composite2 (rgb = 水・ガラスの太陽の可視率、a = 水の白飛びまたはガラスのコートの強さ/隣の ID。composite2_f が近くの水面の値を更新。image は TEX_BLOCKLIGHT_RAW と共用)
#define TEX_GI_RAW        giRawSampler          // deferred10 -> deferred11
#define TEX_BLOCKLIGHT_RAW blockLightRawSampler // deferred1 -> deferred2
#define TEX_BLOCKLIGHT_AUX blockLightAuxSampler // deferred1 -> deferred2
#define TEX_REFLECTOR_LIGHT blockLightRawSampler // deferred10_a -> deferred30 (反射光の芯の照度と向き、lib/surface/reflector_store.glsl。image は TEX_BLOCKLIGHT_RAW と共用)
#define TEX_CLEAR_GLASS_SPECULAR blockLightAuxSampler // composite2_b -> composite19 (ガラスの透明な画素の反射光、P 倍)
#define TEX_GLASS_TRACE TEX_CLEAR_GLASS_SPECULAR // composite2_b -> composite2 (左上の反射を除く 3 区画)
// 無印の compute と fragment は検査上同じ位置なので、間に入る _a を読み始めとして書く。書き手は composite22.csh
#define TEX_DOF_LAYER     colortex14  // composite22_a -> composite22 (compute から fragment へ。被写界深度の層の分け方。r = 前景の割合 x 前ボケの半径、g = 背景の割合 x 符号付きのボケ半径、b = 手は 1、背景追跡が有効なら植物の前景は前景の割合の負値、a = 前景の割合。ミップで読む)
#define TEX_DOF_NEAR      colortex4   // composite22 -> composite22 (compute から fragment へ。rgb = 前景の割合を掛けた色で P 倍、a = 前景の割合。背景追跡が有効なら a は手前のガラスの割合を正、奥のエンティティの割合を負で記録。ミップで読む)
#define TEX_DOF_TILES     giRawSampler // composite18 -> composite22 (左上のタイルごとの前ボケの届く半径。生の値の下に周りへ広げた値。image は TEX_GI_RAW と共用)
#define TEX_DOF_BACKGROUND blockLightAuxSampler // composite22_a -> composite22 (左上の半解像度。rgb = 隠れた背景色 × 信頼度、P 倍。a = 信頼度)

/*
 * 上の image の書き側の名前。宣言の opt-in は今までどおり IMG_GI_RAW / IMG_BLOCKLIGHT_RAW (lib/buffers/images.glsl) で、
 * IMG_* はその印の名前なので書き側は STORE_* にする
 * 鏡面と太陽の可視率は composite1 の fragment が imageStore で書き、composite2 が sampler で読む。間のバリアは
 * composite2_a (program/surface/water_barrier.csh、空の compute) の後に Iris が出す glMemoryBarrier
 * deferred の側は毎フレーム、読む範囲 (左上 1/RES) を全部書き直してから読むので、水の値は次のフレームに残らない
 */
#define STORE_SURFACE_MIRROR giRawImg
#define STORE_TRANSLUCENT    colorimg4
#define STORE_WATER_GLINT_ALPHA colorimg8
#define STORE_WATER_GLINT_GAIN  colorimg15
#define STORE_WATER_REFR     colorimg7
#define STORE_WATER_REFR_UNSPLIT colorimg14
#define STORE_EARLY_MIRROR   blockLightAuxImg
#define STORE_WATER_SUNVIS   blockLightRawImg
#define STORE_GI_RAW         giRawImg
#define STORE_BLOCKLIGHT_RAW blockLightRawImg
#define STORE_BLOCKLIGHT_AUX blockLightAuxImg
#define STORE_RAIN_LIT    colorimg13
#define STORE_RAIN_FOCUS  colorimg10
#define STORE_RAIN_RESOLVE blockLightRawImg
#define STORE_REFLECTOR_LIGHT blockLightRawImg
#define STORE_CLEAR_GLASS_SPECULAR blockLightAuxImg
#define STORE_GLASS_TRACE blockLightAuxImg
#define STORE_DOF_LAYER   colorimg14
#define STORE_DOF_NEAR    colorimg4
#define STORE_DOF_TILES   giRawImg
#define STORE_DOF_BACKGROUND blockLightAuxImg

#endif
