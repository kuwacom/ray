# アーキテクチャ

独自 Minecraft シェーダーパック Ray の設計。`shaders/` のパイプライン・バッファ・ID・モジュール構成と、各手法の選定理由を説明する。

- 対象: Iris 1.7.x (Minecraft 1.20.1) 〜 Iris 1.11.x (Minecraft 26.x)、Oculus 1.8.0 (Forge 1.20.1)。OptiFine 非対応 (SSBO・カスタムイメージ・compute・`currentRenderedItemId` を前提)。Oculus はコンパイルとリンクの確認だけで、実機では読み込んでいない。1.20.1 は Iris 1.7.6 + Sodium 0.5.13 で実機確認済み
- ローダーの差は能力 (`CAP_*`) と機能 (`FX_*`) の表 (`tools/capabilities.py`、生成物は `lib/settings/capabilities.glsl`) で吸収し、本体は `FX_*` だけを見る。新しい Iris ではどの分岐もコンパイルで外れる
- GLSL: gbuffers / composite 系は `#version 460 compatibility`、compute は `#version 460`
- 画質優先 + 14 段階プリセット (MINIMAL / LITE / LITE_PLUS / MINIMAL_RT / LITE_RT / LITE_PLUS_RT / MEDIUM / MEDIUM_PLUS / HIGH / HIGH_PLUS / HIGH_PLUS2 / EXTREME / EXTREME_PLUS / EXTREME_PLUS2, 軽い順)。素の既定値 = HIGH

## 目次

- [全体方針](#全体方針)
- [ディレクトリ構成](#ディレクトリ構成)
- [レンダーパイプライン](#レンダーパイプライン)
- [バッファ設計](#バッファ設計)
- [ID 設計](#id-設計)
- [ボクセル化](#ボクセル化)
- [ブロックライト](#ブロックライト)
- [手法の選定](#手法の選定)
- [設定とプリセット](#設定とプリセット)
- [モジュール構成](#モジュール構成)
- [規約・単位・検証](#規約単位検証)
- [既知の制約と未決事項](#既知の制約と未決事項)

---

## 全体方針

| 方針 | 内容 |
|---|---|
| デファード | 不透明は G バッファ -> deferred でまとめて照明。半透明は前方シェーディングして composite で合成。Iris の標準構成で、光源計算 (ブロックライト・GI) を 1 回だけにできる |
| ボクセルが光の基盤 | shadow パスで地形 + エンティティをボクセル化し、floodfill・光源シャドウ・GI・反射の全部で共有 |
| 光は「間接 = floodfill、直接 = レイ」 | floodfill を色と広がり (間接光) に、上位 N 光源の DDA を影 (直接光) に使う二段構え |
| 計算する所と BRDF を掛ける所を分ける | 光源側 (light: ブロック/手持ち, sky: 太陽/空) は `LightSample` で照度と方向を返し、BRDF は surface だけが掛ける |
| 1 か所の本体 + 薄いラッパー | `shaders/program/<モジュール>/` に本体 1 セット、`world0/-1/1` は本体の include とマクロの定義だけ |
| 重い機能は丸ごと外せる | `#ifdef` + `program.<world>/<pass>.enabled` |
| ルック | AgX + 非対称自動露出 + 控えめブルーム (iterationT)、雲・フォグ・DoF は Nostalgia / Kappa、ブロックライトは中性色 |

---

## ディレクトリ構成

```
README.md / CREDITS.md / LICENSE / AGENTS.md / .gitignore
pyproject.toml / uv.lock / .python-version     tools 用の Python 環境 (uv)
docs/architecture.md
tools/
  gen_wrappers.py                           ディメンション別ラッパーと shaders.properties の program.*.enabled の生成 (プログラム一覧、プログラムごとの本体・マクロ、設定で止めるプログラムの正本)
  gen_block_properties.py, id_tables.py     ID の定数・block / item / entity.properties・光源と反射体の表の生成 (正本)
  gen_reflector_maps.py                     バニラのテクスチャから反射体の凹凸と抜きの表 (reflector_maps.json) を生成
  gen_blue_noise.py / gen_cloud_noise.py / gen_water_waves.py / gen_lens_textures.py
                                            shaders/textures/ のテクスチャの生成
  gen_lens_ghosts.py                        lib/post/lens_ghosts.glsl (レンズゴーストの定数表) の生成
  gen_look_lut.py, look_luts/*.json         ルックの LUT (textures/look/) の生成・.cube や PNG ストリップとの変換・確認
  validate_shaders.py                       Iris 前処理の簡易再現 + glslangValidator 検証 + 静的チェック
  gl_compile_check.py                       同じ前処理結果を実機の GL ドライバで compile + link、上限値との比較 (--env でローダーを選ぶ)
  capabilities.py, gen_capabilities.py      ローダーの能力 (CAP_*) と機能 (FX_*) の表・検証で使うローダー (ENVS) の一覧と、生成物 (lib/settings/capabilities.glsl、shaders.properties の生成区間) の書き出し
  loader_checks.py                          ローダーごとに読み込めない記述と colortex の上限超えを調べる (validate_shaders.py から呼ばれる)
  check_slots.py                            lib/buffers/slots.glsl の colortex の論理名の書式・直接書き・区間の外の使用を調べる
  pass_preview.py                           パス 1 つ (または順に複数) を実機で描いて・dispatch して画像と数値で保存する
  lib/                                      スクリプト共通の部品 (リポジトリの場所、sRGB、PNG の書き出し、生成物の書き込み・確認、shaders.properties の読み取り)
  mc.py / run_scene.py / shader_options.py  ゲーム内デバッグのクライアント・定点シーン撮影・Iris の設定の読み書き
  ab_scene.py / lib/game/                   同じ場面の比較撮影・ゲーム操作と撮影の共通部品
  rig.py / lib/rig/ / rig.example.toml      共有の Windows 環境で撮影・計測・検査をジョブとして割り当てる実行役と設定例
  minescript/ray_agent.py, ray_steps.py     ゲーム内に常駐して手順を実行する Minescript スクリプト
  scenes.example.json                       定点シーンの雛形
shaders/
  shaders.properties  block.properties  item.properties  entity.properties  dimension.properties
  lang/en_US.lang  lang/ja_JP.lang
  textures/                                 blue_noise.png, lens_dirt.png, moon_phases.png (SUN_MOON_STYLE=2 の月の写真、満ち欠け 8 段のアトラス), cloud_*.dat, lens_starburst.dat, water_waves.dat (+ .mcmeta), star_catalog.dat (STAR_CATALOG の実在の星と背景星、末尾に代表の深天体、tools/gen_star_catalog.py), planet_ephemeris.dat (STAR_CATALOG の惑星の暦、tools/gen_planet_ephemeris.py), milky_way.dat・milky_way_stars.dat (+ .mcmeta、STAR_CATALOG の天の川の面の光と統計の星の帯の件数・光量、銀河座標、tools/gen_milky_way.py), star_overlay.dat (STAR_OVERLAY_* の星座線と印の表、tools/gen_star_overlay.py)
  textures/look/                            user_lut.png (ユーザーの LUT、恒等), split_tone.dat, film.dat, portra.dat, ektar.dat, vision3_500t.dat, velvia.dat, provia.dat, eterna.dat (同梱の LUT) (+ .mcmeta)
  lib/settings.glsl                         設定の入口 (lib/settings/ のファイルを宣言する)
  lib/settings/*                            全設定の定義 (look / light / surface / sky / post のモジュールごと)、導出値 (internal)、ブールの参照 (bool_refs、gen_settings.py が生成)、ローダーの能力と機能 (capabilities、gen_capabilities.py が生成)
  lib/common/*   lib/buffers/*   lib/ids/*  共通基盤 (lib/buffers/slots.glsl は時間で分け合う colortex の論理名)
  lib/light/*                               light モジュール
  lib/sky/*                                 sky モジュール
  lib/surface/*                             surface モジュール
  lib/post/*                                post モジュール
  program/common/fullscreen.vsh             全画面クアッドの頂点シェーダー (composite / deferred / final が共有)
  program/light/*  sky/*  surface/*  post/*   各パスの本体 (モジュールごと。ファイル名は役割名で、プログラム名との対応は tools/gen_wrappers.py の BODIES)
  program/surface/gbuffers_*.vsh|fsh        gbuffers_* が共有する本体 (GBUF_* マクロで分岐)
  world0/  world-1/  world1/                gen_wrappers.py が生成するラッパー (WORLD_* と本体のマクロを定義して本体を include)
```

`lib/settings.glsl` (`lib/settings/`) と共通基盤 (`lib/common`, `lib/buffers`, `lib/ids`) はパイプライン全体から参照される。変更すると全プログラムに影響するので、関数シグネチャを変えるときは呼び出し側もすべて直し、docs/architecture.md の表も更新する。

---

## レンダーパイプライン

Iris の実行順 (setup -> begin -> shadow -> shadowcomp -> prepare -> gbuffers 不透明 -> deferred -> gbuffers 半透明 -> composite -> final)。

リアルのガラスでは、影の頂点が見つけたスプライトのアトラス座標を、`prepare4.csh` が種類ごとに一度だけベイクする。16×16 の高さを共有メモリで使い回し、SSBO 3 の 1 語に傾き・高さ・霜をまとめる。面は該当する 1 語を読み、光子は同じ表の中心値を補間する。`GLASS_REAL_HIGHLIGHTS` が OFF のとき、バニラの内側の筋に位置とアルファが一致するマスを、勾配と霜を求める前に周りの高さへ戻す。
番号はモジュールごとに帯を分けてある (deferred: light 0-9 / surface 10-19 / sky 20-29 / surface 30, composite: surface 0-9 / sky 10-19 / post 20-39)。VL の compute は使う所の直前に置くため composite1_a (sky)、反射光の光芒はその前の composite_b (sky)。空き番号は将来の追加用。

| # | プログラム | モジュール | 役割 | 主な入力 | 主な出力 | dispatch / 解像度 | 有効条件 |
|---|---|---|---|---|---|---|---|
| 1 | setup.csh | light | 光源・形状・透過色・ブロックの平均の色・発光面・反射体の凹凸の表を SSBO に構築し、FrameData とライトビンを初期化 | `lib/light/light_table.glsl`, `light_table_data.glsl`, `light_mask_data.glsl`, `reflector_map_data.glsl` | SSBO0–3 | local 256, groups (1,1,1) | 常時 |
| 2 | setup1.csh | sky | 大気の透過率 LUT (Hillaire 2020) | - | skyTransmittanceImg 256x64 | local 8x8, (32,8,1) | ATMOSPHERE_MODE=1, world0 |
| 3 | setup2.csh | sky | 多重散乱 LUT | skyTransmittance | skyMultiScatterImg 32x32 | local 8x8, (4,4,1) | 同上 |
| 4 | begin.csh | light | 光源リストとライトビン (前フレームに使った枠) とエンティティ光源の蓄積表とビーコンの光線の表 (FrameData) のクリア。光の屈折 2 では今フレームの水面の高さ表もクリア | - | SSBO2 カウンタ, SSBO3 binCount/binLights/entityAcc/reflectorNearBits/causticList/causticTiles/waterColumn* | local 256, (160,1,1)、窓の外のビンありでは (281,1,1) | 常時 |
| 5 | shadow_solid / shadow_cutout / shadow_water .vsh/fsh | light | 地形の太陽影マップ + 地形ボクセル化 (頂点シェーダーで imageStore、面の色は imageAtomicMax)。本体は 3 つとも `shadow_terrain` (shadow_solid は PROGRAM_SHADOW_SOLID でアルファテストを外す)。光の屈折 2 では水面の高さを記録し、前フレームの表で水中の地形の影を曲げる | mc_Entity, at_midBlock, mc_midTexCoord | shadowtex0/1, shadowcolor0/1, voxelBlockImg, SSBO3 waterColumn* | shadowMapResolution | 常時 |
| 6 | shadow.vsh/gsh/fsh | light | 専用のプログラムが無いジオメトリの受け皿 (本体共通, `PROGRAM_SHADOW_FALLBACK`)。地形用の処理は地形だけ。shadow_entities の無い Iris (1.8 未満、Oculus) では全ジオメトリが来るので、GS で renderStage を見て 7・8 と同じ処理をする (`FX_SHADOW_NON_TERRAIN`)。新しい Iris ではリードなどだけが来て、GS は素通し。地形が来ない Iris 1.11 以降は地形用の処理も外す (`FX_SHADOW_FALLBACK_TERRAIN` なし) | renderStage | 5・7・8 と同じ | 同上 | 常時 |
| 7 | shadow_entities.vsh/gsh/fsh | light | エンティティのボクセル化 (GS で表面サンプル)・エンティティ光源登録・影マップ | entityId, currentRenderedItemId | voxelEntityImg, voxelEmitImg, SSBO2, 影マップ | 同上 | shadowEntities |
| 8 | shadow_block.vsh/gsh/fsh | light | ブロックエンティティ版 (本体共通, `PROGRAM_SHADOW_BLOCK`) | blockEntityId | voxelEntityImg, 影マップ | 同上 | shadowBlockEntities |
| 9 | prepare.csh | sky | SkyView LUT | transmittance, multiScatter | skyViewImg 192x108 | local 8x4, (24,27,1) | ATMOSPHERE_MODE=1, world0 |
| 10 | prepare1.csh | sky | 太陽・月の直達照度、空の SH (全モジュールが使う光の色)、遠景フォグ用のカメラ周囲の開け具合。SH は同じフレームの SkyView LUT から (前のフレームの LUT を読むと pre-exposure の P が変わるフレームで 1 段跳ぶ)。STAR_CATALOG では惑星と木星の衛星の暦 | skyView / 解析式、voxelBlockImg、planetEphemerisTex | SSBO0 sun/moon/shadowLight/skySH/skyParams、planet* / jupiter* | (1,1,1)、world0 は local 16 | 常時 |
| 11 | prepare2.csh | sky | 雲の天気マップ (バニラの形は柱の表) と雲影マップ、カメラの位置の雲の中の霧と雨の空の置き換え (FrameData) | - | cloudWeatherImg, cloudShadowImg 512² | local 16², (32,32,1) | CLOUDS>=2, world0 |
| 11a | prepare3.csh | surface | cutout と半透明の描画より先にガラスの反射とガラスの奥に隠れる水の記録をクリア | - | SSBO8 の一時領域 | local 8², 画面 | RAY_BLOCK_REFLECTIONS>=2 または RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE 無効 |
| 11b | prepare4.csh | light | リアルのガラスや氷のスプライトから高さ・傾き・すりガラスの強さをベイク (`program/light/glass_sprite_bake.csh`) | アトラス, SSBO3 のスプライト座標 | SSBO3 のスプライト表 | local 16², (21,1,1) | TRANSLUCENT_BLOCK_MATERIAL=2 |
| 12 | gbuffers_* (不透明) | surface (空/雲は sky) | G バッファ書き込み、TAA ジッター、エンティティ光源登録 (light の関数)。能力の無いローダーでは gbuffers が次も扱う: MC 26.1 未満の花火の火花 (不透明のパーティクルで来るので発光と花火の光をここで足す、`FX_SPARKS_IN_PARTICLES`)、Oculus の雷 (`FX_LIGHTNING_IN_ENTITIES`)、Iris 1.8 未満の自分の判定 (`FX_SELF_BY_DISTANCE`) | アトラス | colortex1,2,3,15 (手・エンティティ・ブロックエンティティ・パーティクルは深度テストを通った画素で colortex4,5 を空にして、先に描かれた半透明 (額縁の地図など) を消す。エンティティとブロックエンティティは a = 1 で消し (ブロックエンティティは renderStage がブロックエンティティの描画だけ。ピストンで動く半透明ブロックは消さない)、電気の渦の層 (deferred の後に描かれる帯電したクリーパー・ウィザーの防壁。テクスチャ行列が単位行列でないことで見分ける) だけ a = 0 で colortex4 へ加算する) / voxelEmitImg, SSBO2 | 画面 | 常時 |
| 13 | deferred.csh | light | floodfill 1 ステップ伝搬 + ブロック光源・エンティティ光源をグローバルリストへ | voxelBlock/Emit, flood(前) | flood(今), SSBO2 | local 8³, VOXEL_SIZE/8 | 常時 |
| 14 | deferred_a.csh | light | 光源をワールド空間ライトビン (8³ ブロック) に重要度の降順で振り分け (LIGHT_CULL_MODE)、次フレームの間引き距離を更新 | SSBO2 | SSBO3, SSBO2 cullDistance | local 64, (LIGHT_MAX_COUNT/64,1,1) | 常時 |
| 14a | deferred_b.csh | light | 空のレイの先を受ける列の高さ場 (`lib/light/sky_height.glsl`) を窓の外のボクセルと細かい窓から作る | voxelFar, voxelBlock | SSBO3 (窓の外のビンの後ろ) | local 16², (2 x VOXEL_FAR_RANGE / 16)² | GI_SKY_HEIGHT (GI_SKY_HEIGHTFIELD、GI_RAY_SKY、VOXEL_FAR_RANGE > 0)、world0 |
| 14b | deferred_c.csh | surface | 反射光のコースティクス: floodfill の一覧を近い距離帯から選び、光の当たる面ごとに天体は `REFLECTOR_CAUSTIC_PHOTONS`² 本、セルから見て明るい `REFLECTOR_CAUSTIC_LIGHTS` 個 (ビンの先頭 8 個から) の設置光源と手持ち光源は一辺を区画単位で半分にした光子を面の局所法線で反射させ、受ける面のタイルに照度 x 露出で積む (`program/surface/reflector_caustic.csh`、`lib/surface/reflector_caustic.glsl`) | voxel, shadowtex1, SSBO1 (金属・鉱物の凹凸), SSBO3 (一覧、ガラスの凹凸) | SSBO3 causticTiles, causticList の有効範囲 | local 16², (16 / 64 / 256,3,64) | REFLECTOR_CAUSTIC (金属・鉱物のリアルな模様またはガラスの反射模様、天体または点光源)。ネザーは点光源だけ |
| 15 | deferred1.csh | light | LIGHT_TRACE_COUNT 光源 (上位 N-1 個 + 残りから確率的に 1 個。動くエンティティは確率的な 1 個の代わりに残りで一番明るい 1 個) の DDA トレース (直接光) | SSBO3, voxel*, G バッファ | blockLightRawImg (影あり S), blockLightAuxImg (影なし U) (左上 1/RES) | local 8², workGroupsRender = 1/LIGHT_TRACE_RES | LIGHT_SHADOWS |
| 16 | deferred2.vsh/fsh | light | 可視率 S/U の時空間デノイズ + フル解像度の影なし照度に掛ける。可視率の fp16 履歴は確率的に丸める | blockLightRaw/Aux, colortex7 | colortex6, colortex7 | 画面 | LIGHT_SHADOWS |
| 16e | deferred7.csh | surface | 影パスが記録した露天の上面から、光を返せる水たまりと光源を距離帯ごとに選ぶ (`program/surface/puddle_reflect_candidates.csh`) | voxel, SSBO3 (上面の印・光源のビン) | SSBO3 (水たまりの一覧) | local 32, (432,1,1) | PUDDLE_CAUSTICS、RAIN_PUDDLES、波、天体または点光源の反射光、GI または AO、world0 |
| 16f | deferred7_a.csh | surface | 波の法線で光を反射し、フルブロックの受け面に光子を積む (`program/surface/puddle_reflect.csh`)。水面の反射・透過と一緒にするとリンク時間が伸びるため別のパスで実行する | voxel, shadowtex1, waterWaveTex, SSBO3 (水たまりの一覧・光源のビン) | SSBO3 causticTiles | local 16², (1,1,24) | 同上 |
| 16a | deferred8.csh | surface | ガラス透過のコースティクス: 曲げた光と直進光の受け面照度の差を積む。屈折 ON では材質ごとの屈折率と凹凸から入口・出口の光を曲げ、離れた受け面では天体の円盤の幅で模様がぼける。天体光は影マップとエンティティの遮りを使い、点光源は入口から光源へレイを辿る。板は接続した実形状を使い、段差のある面にも積む。平面の光子はガラス8²、氷4²。模様を指定した場合は近くの解析モードで 32²、遠方で 16²、テクスチャは一辺が 2 倍。点光源ごとに天体の 1/4 | voxel, shadowtex1, SSBO2/3 (光源、一覧、ガラスの凹凸) | SSBO3 (符号付き受光タイル) | 平面は local 8², (1,3,64)、他は 16², (4,3,64)、テクスチャは (16,3,64) | 天体光 (world0 / world1) は TRANSLUCENT_BLOCK_REFRACTION_MODE 1 以上でガラス、2 以上で氷にも有効。TRANSLUCENT_BLOCK_CAUSTIC_MODE 1 以上で従来の模様と点光源も有効 |
| 16b | deferred9.csh | surface | 光源のビンが完成してから、受け面に光を返せる水面のセルだけを距離帯ごとに選ぶ。沖の水面は出射の予算を消費しない | voxel, SSBO3 (光源のビン・水面のグループの印) | SSBO3 (水面の一覧) | local 8², (1152,1,1) | 波と反射・出水のいずれかのコースティクス |
| 16c | deferred9_a.csh | surface | 波の局所法線で天体と点光源の光を反射し、光子を受け面の共有タイルに積む。点光源は面から見た上位と手持ちを選び、光子ごとに入射方向を求める | voxel, shadowtex1, waterWaveTex, SSBO3 (水面の一覧・光源のビン) | SSBO3 causticTiles | local 16², (1 / 4,1,64) | WATER_REFLECT_LIGHT、波と天体または点光源の反射光。ネザーは点光源だけ |
| 16d | deferred9_b.csh | surface | 屈折用の水面一覧から、波ありと平面の屈折光の差を透過タイルに積む。トレースと積み込みはリンクが長くならないよう反射のパスと分ける | voxel, waterWaveTex, SSBO3 (屈折用の水面一覧・光源のビン・水の列) | SSBO3 causticTiles | local 8² / 16², (1,1,64) | WATER_LAMP_CAUSTICS、水面の波と反射体の点光源 |
| 17 | deferred10.csh | surface | GI / AO の生値 (RSM / SSGI / ボクセル RT)。多重反射は画面に映るヒット点の前フレームの GI、追加レイは前フレームの履歴情報を参照 | G バッファ, shadowcolor, voxel, flood, colortex9/10 | giRawImg | local 8², 1/GI_RES | GI_MODE>0 or AO_MODE>0 |
| 17a | deferred10_a.csh | surface | 平面の反射光 (鏡映した太陽・月・ブロックライトと平面の再反射) を芯として書き、拡散の照り返しを GI の生値に足す (`program/surface/reflector_gi.csh`)。deferred10 と同じ画素・乱数・作業グループ。GI と 1 本にするとリンクが超線形に伸びるので分けた | G バッファ, voxel, SSBO3 (ビン・反射体の印・コースティクス), giRawImg | blockLightRawImg, giRawImg | 同上 | REFLECTOR_LIGHT かつ deferred10 が動く時 |
| 17b | deferred10_b.csh | surface | 水の画面外の屈折先の空の光と 1 回の照り返しを、前のフレームで要求されたブロックの面ごとに更新する。テクスチャを読む単位面に使う。面のスカイライトがほぼ無ければ、屋根の設置後に古い光を足さないよう従来の照明を使う | SSBO6 の要求, voxel, 影つき直接光 | SSBO6 の照度と要求欄 | (64,1,1)、local 64 | WATER_OFFSCREEN_GI かつ GI_MODE 3・屈折方式 D |
| 18 | deferred11.vsh/fsh | surface | GI / AO のデノイズ。履歴の fp16 の書き込みは確率的な丸め (NVIDIA は 0 へ切り捨てるので、1/n の履歴が n x 0.5 ULP 暗く釣り合った。lib/common/temporal.glsl ditherHalfStore) | giRaw, colortex9, colortex10 | colortex9, colortex10 | 画面 | 同上 |
| 18a | deferred12.vsh/fsh | surface | GI の時間蓄積後の空間フィルタ (`program/surface/gi_filter.fsh`)。回転した 3x3 の格子を 2 x GI_RES 画素おきに引き、中心の面からの距離と、蓄積後の揺れ (付属の標準偏差 / sqrt(2n - 1)) に対する輝度差で重みを落とす。まれな当たりは中心とタップのどちらからも除く。出力を次の履歴に戻す。AO は均さない | colortex9, colortex10, G バッファ | colortex9 | 画面 | GI_DENOISE 3 以上、GI_MODE > 0 |
| 18b | deferred13.vsh/fsh | surface | 18a の 2 段目 (同じ本体、`GI_FILTER_WIDE` で 4 x GI_RES 画素おきの十字 4 タップ) | 同上 | colortex9 | 画面 | GI_DENOISE 4、GI_MODE > 0 |
| 18c | deferred14.csh | surface | 面の間接光の周囲 3x3 を共有指数つきの 3 行にまとめる。屈折の画素ごとに隣接面のキーを探さず、必要な 2 行から 4 面を補間する | SSBO6 の面の照度 | SSBO6 の補間用の行 | (64,1,1)、local 64 | deferred10_b が動き、WATER_OFFSCREEN_GI_QUALITY 1 の時 |
| 19 | deferred20.vsh/fsh | sky | 体積雲レイマーチ (低解像度 + チェッカーボード。CLOUD_RES 1 の CLOUD_CHECKERBOARD はチェッカーの片方を横に詰めて描き、deferred21 が 3x3 の描いた画素で埋める) | weather, skyView | colortex14 (左上 1/CLOUD_RES) | 画面 (範囲外は早期終了) | CLOUDS>=2, world0 |
| 20 | deferred21.vsh/fsh | sky | 雲の時間アップスケール (CLOUD_MOTION 1 は、カメラの平行移動で履歴がずれる画素ほど今フレームの重みを上げ、履歴は Catmull-Rom で読む。詳しくは雲の行) | colortex14, 履歴 | colortex11 | 画面 | 同上 |
| 20a | deferred27.csh | sky | 強く拡大した時だけ、15.5 等より暗い星の候補を 16×16 画素の区画ごとに天球の格子から選ぶ | milky_way_stars.dat, SSBO0 (露出) | SSBO5 の後半 (候補の投影座標・等級・色) | local 8²、画面の 1/16。広角では最初に抜ける | STAR_CATALOG・STARS・STAR_FAINT・SKY_ZOOM_DETAIL > 0、world0 |
| 20b | deferred28.vsh/fsh | sky | 表の星を除く夜空の天体 (深天体・惑星・統計で置く暗い星 (STAR_FAINT) と天の川) を空の画素に描く (`program/sky/faint_stars.fsh`)。星の候補の探索・天の川の模様・惑星の円盤は、最適化の打ち切りの限度に近く、コードがあるだけで重くなる deferred30 から外した。肉眼風は銀河面の星の雲と暗黒帯を現像する。拡大時は M42・M31・すばるの各 3 段の合成タイルに、画素角で解像する小さな塵と星の集団を重ね、区画で共有した暗い星の候補を読む | depthtex0, star_catalog.dat, milky_way.dat, milky_way_stars.dat, SSBO0 (露出・惑星の暦)。拡大解像度が有効なら深天体・天の川の細部の表と SSBO5 | colortex14 (TEX_FAINT_STARS、空の画素だけ、P 倍。a は惑星が表の星を透かす割合) | 画面 (空でない画素は捨てる) | STAR_CATALOG・STARS、world0 (STAR_FAINT が OFF でも点を外した面の光を描く) |
| 20c | deferred29.vsh/fsh | surface | 半透明の地形のうち輪郭を除いた色を持つ面を初期化。不透明のシェーダーの出力を増やさないよう分ける | - | colortex8 (履歴の反対側) | 画面 | ガラスの輪郭 (2/3) と屈折、ボクセルが有効 |
| 21 | deferred30.vsh/fsh | surface | 不透明シェーディング (平面の反射光・光子のコースティクス・水底の詳細なコースティクスを含む) + 空の描画 | G バッファ, colortex6/9/11, SSBO0, SSBO3 (コースティクス), blockLightRawImg | colortex0, colortex14 (TEX_WATER_BEHIND の初期化) | 画面 | 常時 |
| 21a | deferred31.vsh/fsh | sky | 雨粒を重ねる前に TAA 履歴と写実の雨の DoF 用に GI 補助履歴の反対側を透明に戻す (雨のない次元は裏表を替えるだけ) | 雨量 | TEX_RAIN_LIT, TEX_RAIN_FOCUS | 雨の間だけ画面大 | 写実の雨または RAIN_SPLASH |
| 22 | gbuffers_water / hand_water / particles_translucent / weather / clouds | surface (weather・clouds は sky) | 半透明の前方シェーディング (clouds は CLOUDS=1 のバニラの雲。deferred の後に描かれるので前方で色を決め、colortex4 だけに書く) | アトラス, 影, flood | colortex4 (乗算済み), colortex5, colortex14 (gbuffers_water のガラスなど水以外の層だけ。colortex4 と同じブレンド)、colortex15.b (雨が標準のときの写実の雪片の輝度、加算)、TEX_RAIN_LIT (写実の雨筋と同時に有効な写実の雪片、RGB は P 倍) | 画面 | 常時 |
| 23 | composite.csh | surface | 水面とブロックの映り込み (SSR / ラフ / ボクセル補完 / ボクセルのみ) | colortex0/2–5, depthtex0/1, voxel | reflectionImg | local 8², 0.5 | REFLECTIONS>0 または RAY_BLOCK_REFLECTIONS>0 |
| 23a | composite_a.csh | surface | 粗い不透明面の反射を同じ平面・ローブの近傍で空間にぼかす (時間蓄積の後、明るさの重み c/(1+L))。鏡面・半透明はそのまま写す | reflectionImg (上の半分), depthtex0/1, colortex2/5 | reflectionImg (下の半分) | 同上 |
| 23b | composite_b.csh | sky | 反射光の光芒 (視線の上の 1 点、経路 1 つ、`program/sky/reflector_fog.csh`)。このフレームに composite1_a が書く VL の枠 (偶数フレームは colorimg12、奇数は fogHistoryImg の左上) に置き、composite1_a が時間蓄積の前に足す。fog_march と 1 本にするとリンクが伸びるので分けた | 深度, voxel, SSBO3, 影マップ | colorimg12 / fogHistoryImg (左上 1/VL_RES) | local 8², 1/VL_RES | VL かつ REFLECTOR_FOG / REFLECTOR_WATER_FOG |
| 24 | composite1.csh | surface | 不透明・ガラスのフル解像度の鏡面 SSR (近い光源を映す水たまりの発光を補正)、水面・鏡面に映るビーコンの芯、ガラス・不透明の鏡面に映る花火の火花。屈折・影と同じシェーダーで展開すると最適化が打ち切られるため分ける。Iris は無効な接尾辞の先を読まないので、VL より前の接尾辞なしに置く | colortex0/2–5, depthtex0/1, SSBO0/5/8 | giRawImg (不透明面), blockLightAuxImg (ガラスと水面) | local 8², 画面 | 常時 (水面とブロックが両方空のみなら空の 1 グループ) |
| 24a | composite1_a.csh | sky | VL / 高さフォグのレイマーチ (影マップ空間 + floodfill + 雲影)。反射光の光芒は composite_b の値を足す。VL_RES 2 以上は今フレームの値をワークグループの中の 3x3 のテント (奥行きの近いテクセル) で均してから、Catmull-Rom で読んだ履歴と混ぜる | 影マップ, flood, cloudShadow, colorimg12 / fogHistoryImg (composite_b) | colorimg12 (左上 1/VL_RES), fogHistoryImg | local 8², 1/VL_RES | VL |
| 24b | composite1_b.csh | surface | ガラス越しの輪郭はラスタのままだと奥の景色とずれるため、光路とガラス面の交点で求め直す。雨やパーティクルと水越しの合成が使う層は保つ | depthtex0/1, colortex4/5/8/14, voxel | colortex4 (屈折したガラスの輪郭) | local 8², 1.0 | ガラスの輪郭 (2/3) と屈折、ボクセルが有効。光路追跡時は composite2_e |
| 25 | composite1.vsh/fsh | surface | 水面の光線を辿る部分: 屈折先の色と水の中の経路長 (画面、側面の水の厚み)、水・ガラスの太陽の可視率 (PCSS + 雲影)、凪の水面のフル解像度の SSR。水の奥の半透明の層 (colortex14 の TEX_WATER_BEHIND) を屈折した位置から読み直して colortex4 を書き直す (他の画素は写すだけ)。方式 D で画面の端・外を指した画素は屈折の枠に印を書き、光線を辿る処理を分ける | colortex0/2–5/14, depthtex0/1, voxel, 影マップ, blockLightAuxImg | colortex14 / 7 (水の屈折かガラスの鏡面), colortex4, blockLightRawImg (太陽の可視率), giRawImg (水面の鏡面) | 画面 | 常時 |
| 25a | composite2.csh | surface | 滝の側面を抜けた先の海面で、太陽と空の反射および水底への透過を屈折色に合成する。通常の水面のレイトレースとは分け、リンク時に展開を重ねない | colortex5/7/14, depthtex0/1, voxel, 影マップ, blockLightRawImg | colortex7 / 14 (屈折先、rgb P 倍、a 経路長), blockLightRawImg (白飛び分) | local 8², 1.0 | world0 (ほかは空の1グループ) |
| 26 | composite2_a.csh | surface | Iris が compute の後に出す glMemoryBarrier で、composite1 の fragment の imageStore を composite2 の sampler の読みより前に終わらせる。ガラスの反射コートありでは、水のきらめきを半透明の合成と分けてリンク時間を抑える | きらめきあり: depthtex0/1, colortex5/8/15 | きらめきあり: colortex8.a, colortex15.b (水の画素だけ) | ふだん (1,1,1)、きらめきは local 8², 1.0 | 常時 |
| 26a | composite2_b.csh | surface | ガラスの透明な画素の映り込み (`program/surface/clear_glass_reflection.csh`)。`gbuffers_terrain` / `gbuffers_water` は透明な画素の色と深度を捨てる前に反射専用の面を SSBO8 に記録する。実際に描いた面より手前の窓だけを辿るため、水の屈折と DoF が読む深度は変わらない。光路追跡は 2×2 画素に 1 本のレイで、ガラス・氷・水の界面や接続した板の実形状を辿り、交点・透過率・水の経路長を渡す。ガラスから出た光路の空気中の区間では、地形ボクセルに含まれないエンティティも不透明深度と材質から拾う | SSBO6/8, depthtex0/1, colortex0–2/4/5, voxel | blockLightAuxImg (左上: 反射、残り: 光路追跡) | local 8², 0.5 | RAY_BLOCK_REFLECTIONS>=2 または水の屈折 ON かつ方式 D (光路追跡は実効設定が ON の時だけ) |
| 26b | composite2_c.csh | surface | 印のある水の画素だけ屈折先をボクセルで辿って照らす。自分の三角形・奥の半透明の層・外れた場合の画面への戻りも同じ画素で解決する。ガラスの光路が画面の端や外で当たった面も、2×2 の代表画素だけ同じ照明で着色する | colortex0/4/5/7/14, depthtex0/1, voxel, SSBO4/6, 影マップ, blockLightAuxImg | colortex7 (屈折先、rgb P 倍、a 経路長), colortex4 (奥の半透明), blockLightRawImg (白飛び分), blockLightAuxImg (ガラスの交点の色、P 倍) | local 8², 1.0 | 水の屈折 ON、方式 D |
| 26c | composite2_d.csh | surface | 水の画面外の屈折先に魚やボートなどを補う。奥の地形より手前の三角形を 2×2 画素に 1 本のレイで選ぶ (`program/surface/water_entity_refraction.csh`) | colortex0/5/7, depthtex0/1, SSBO4 の三角形と占有 | colortex7 (屈折先、rgb P 倍、a 経路長), blockLightRawImg (白飛び分) | local 8², 0.5、SSBO4 の間接 dispatch | 水の屈折 ON、方式 D、WATER_REFRACTION_ENTITIES、エンティティ遮蔽が三角形方式 |
| 26d | composite2_e.csh | surface | 光路追跡が有効なガラスの輪郭。composite2_b の代表光線が輪郭の近くを通らず、手前の面が同じ画素では交点の探索を省く | depthtex0/1, colortex4/5/8/14, blockLightAuxImg, voxel | colortex4 (屈折したガラスの輪郭) | local 8², 1.0 | ガラスの輪郭 (2/3) と光路追跡が有効 (DEBUG_VIEW 16 を除く) |
| 26e | composite2_f.csh | surface | 近くの水の照り返しをワールドの径を持つ点に置き換える。半透明の合成に渡す可視率を減らし、その分の内散乱・波頭・泡の日向を戻す | colortex4/5/7/14, depthtex0/1, blockLightRawImg, 波テクスチャ | colortex4 (鏡面と日向の補償), blockLightRawImg (可視率と白飛び分) | local 8², 1.0 | world0、WATER_WAVES かつ WATER_NEAR_GLINT |
| 27 | composite2.vsh/fsh | surface | 半透明合成 (水中吸収・反射・太陽の鏡面・泡、ガラスの透過、奥の水面との合成) | colortex0/4/5/7/14, blockLightRawImg, blockLightAuxImg, giRawImg, reflectionImg | colortex0, colortex14 (半透明の透過率、光芒・ビーコン・火花・フォグが読む) | 画面 | 常時 |
| 27a | composite3.csh | sky | 雨の跳ね (`program/sky/rain_splash.csh`)。近くの雨の当たる上向きの地面と水面に、世界のセルと着水時刻から種を決めた短い飛沫の滴を描き足す。屋根と風上の壁は着水点からボクセルを辿って確かめ、照明と霧の減衰は飛沫の位置で求める | depthtex0/1, colortex2/5, voxel, flood, SSBO3 (光源のビン) | TEX_RAIN_LIT (RGB は P 倍、跳ねの画素だけ) | local 8², 1.0 | RAIN_SPLASH, world0 |
| 27b | composite3_a.csh | sky | 雨の中の設置光源を 32・64 ブロックで分けた 3 距離帯から各最大 10 個選び、光が届く球と光量を渡す | SSBO2, voxel | SSBO6 の先頭 | (1,1,1)、local 64 | 写実の雨かつ RAIN_FAR_LAMPS, world0 |
| 27c | composite4.csh | sky | 降水層の転送 (`program/sky/rain_resolve.csh`)。降水のないフレームは転送を省く。雪は速度の異なる 2 組。見上げでは各 2 層で手前の塊と奥の粉雪を補う。足元は各 3 層、粒ごとに交代時刻と奥行きをずらし、タイル内で探索候補を共有する。雪片を照らす設置光は距離 3〜4.5 m で薄くする。雨は上下と風上の消失点を水平 3 層、遠くの灯りの周りを垂直 1〜3 層で補う。ガラスの奥の粒は透過率を掛ける | TEX_RAIN_LIT, TEX_TRANSLUCENT_TRANSMISSION, depthtex0/1, voxel, flood, SSBO2/3, SSBO6 の先頭 (遠くの灯り) | TEX_RAIN_RESOLVE (RGB は P 倍) | local 8², 1.0 | 写実の雨または RAIN_SPLASH, world0 |
| 28 | composite12.vsh/fsh | sky | 画面空間の光芒 1/3: 空のマスク (深度 x 雲とガラスの透過率 x 光源からの角度) をタップごとに求め、光源へ向かう最短のスパンでぼかす | depthtex2, colortex11/14 | colortex4 (左上) | 画面 (1/GODRAYS_RES、\scale.*\) | GODRAYS, world0 |
| 29 | composite13.vsh/fsh | sky | 同 2/3: 中のスパン | colortex4 | colortex4 | 同上 | 同上 |
| 30 | composite14.vsh/fsh | sky | 同 3/3: 全長のスパン | colortex4 | colortex4 | 同上 | 同上 |
| 31 | composite19.vsh/fsh | sky | ガラスの透明な画素の反射の加算、フォグ / VL の適用 (バイラテラルアップサンプル)、水中フォグ、画面空間の光芒の加算 (カメラの位置の霧の濃さで強さを決める)、カメラが雲より上のときの手前の雲 (高さフォグと光芒の後に重ねる。半透明が手前の画素は `cloudFrontPart` でカメラから半透明までの分に割り引く)、ビーコンの光線 (FrameData の表から視線ごとに積分し、光線の点までの雲・フォグ・半透明を掛けて足す) | colortex0/4/12/14, blockLightAuxImg, SSBO8 | colortex0 | 画面 | 常時 |
| 30a | composite18.csh | post | DoF の前ボケが届く半径の 16 px のタイルごとの最大 (`program/post/dof_tiles.csh`)。composite22.csh が周りへ広げる前に Iris のバリアが要るので別のパスにする | depthtex0/1/2, colortex1/5, SSBO0 focus | giRawImg (左上のタイル) | local 16², 画面 | DOF |
| 31a | composite20_a.csh | surface | 火花をその奥行きまでのフォグと手前の面の透過色で合成し、読み終えた画素の火花層を空にする | SSBO5 (間接 dispatch), SSBO8, 深度, colortex5/14 | SSBO8 の火花層, colortex0 (P 倍、対象画素だけ) | local 8², 画面または 0 | FIREWORK_GLOW |
| 32 | composite20.vsh/fsh | post | TAA (LENS_WARP_TAA の時は歪曲・魚眼の組み立ても)。写実の雨筋・雪片と跳ねは安定した背景に後から重ねる | colortex0/8/13/15、TEX_RAIN_RESOLVE (composite4 が TEX_RAIN_LIT を転送) | colortex0, colortex13, colortex8 | 画面 | TAA |
| 33 | composite21_a.csh | post | シャッター速度の反映の長時間露光の状態をフレームに 1 回進める (溜める重みと印、`postParams[7]`)。1 枚ずつは溜め直しの後、自動露出が落ち着くまで (1〜10 秒) 最初の露光を待つ | - | SSBO 0 | 1x1 | SHUTTER |
| 34 | composite21.vsh/fsh | post | モーションブラー。SHUTTER の時はぶれの長さをシャッター速度にし、ぶれの後の色を SSBO 7 (1 枚ずつは 8 も) に溜めて溜めた絵を書く | colortex0/15, SSBO 7/8 | colortex0, SSBO 7/8 | 画面 | MOTION_BLUR か SHUTTER |
| 34a | composite22.csh | post | DoF の層分け (`program/post/dof_near.csh`): 画素ごとの前景の層の割合と層ごとのボケ半径、前景の割合を掛けた色。タイルの前ボケの半径を、届く周りのタイルへ広げる | colortex0, depthtex0/1/2, colortex1/5, giRawImg, SSBO0 focus | colortex4 (前景の色), colortex14 (層), giRawImg (広げたタイル) | local 16², 画面 | DOF |
| 35 | composite22.vsh/fsh | post | DoF (MIP-Bokeh, colortex0 と層のミップ)。背景を集めてから筋ごとにぼかした雨を重ね、前景の円板の被覆率で隠す。前景より近い雨だけ前景にも重ねる | colortex0/4/14 (ミップ), depthtex0/1/2, colortex1/5, TEX_RAIN_FOCUS, TEX_VELOCITY.b, giRawImg, SSBO0 focus | colortex0 | 画面 | DOF |
| 36 | composite23.vsh/fsh | post | ブルーム縮小タイル、局所トーンマップと DR の log2 輝度のタイル | colortex0 ミップ | colortex14 | 画面 | BLOOM または LOCAL_TONEMAP > 0 または DR 補正 |
| 37 | composite24.vsh/fsh | post | タイルのぼかし。BLOOM の時は画面フレアのタイルも生成 (1/4、P 倍) | colortex14 | colortex14 | 画面 | BLOOM または LOCAL_TONEMAP > 0 または DR 補正 |
| 38 | composite25.csh | post | 自動露出 (ヒストグラム。屋外の夜の持ち上げは画面の暗い側の計測で決める)。ガラスを除く設定ではオートフォーカスも行う | colortex0, centerDepthSmooth | SSBO0 exposure/focus/histogram/ゴーストの表 | local 16², (1,1,1) | 常時 |
| 38a | composite25_a.csh | post | ガラスを対象にするオートフォーカス。透過画素のボクセル探索と露出のリンクを分ける | depthtex0/2, colortex5, voxel | SSBO0 focus | local 1, (1,1,1) | DOF_FOCUS_GLASS |
| 39 | composite26.csh | post | アナログの縦スミア: colortex0 (露出前の線形、DoF・MB の後) の列ごとの平均 (1 列を 1 グループで閉じて求める) | colortex0 | SSBO6 columns | local 8x32, (1024,1,1) | ANALOG かつ ANALOG_SMEAR |
| 40 | composite27.vsh/fsh | post | アナログの現像: final の本体 (`post/final.fsh` + `FINAL_DEVELOP_PASS`) の現像まで (ブルーミング (縦のタップで colortex0 を読む) と縦スミアの加算、ニーが ON ならトーンマップの代わりのニーを含む) を表示値で書く。グレイン・デバッグ表示・ディザはしない | colortex0/8/13/14, SSBO0, SSBO6 | colortex0 (表示値) | 画面 | ANALOG |
| 41 | final.vsh/fsh | post | 歪曲と魚眼の再投影・ブルーム合成・点像の芯と裾・フレア・露出・局所トーンマップ・AgX・色調整・CAS・ディザ・デバッグ表示。ANALOG の時は記録の段 (インターレース (速度で 1 フィールド前の位置を読む) -> センサーのノイズ (ショット・暗部・FPN・ホットピクセル、タップごと、自動ゲインは適用 EV から) -> 解像 -> 輪郭強調 -> ブロックとモスキート (8x8 の仮想の画素、区画の平均はミップ) -> 色差の間引きと色ノイズ。ドロップアウトで隠したブロックは速度で 1 フレーム前の位置を読む。colortex0 のミップ) -> グレイン (センサーのノイズが OFF の時だけ) -> デバッグ表示 -> ディザだけ (本体は composite27) | colortex0/8/13/14/15, depthtex0, SSBO0 | 画面 | 画面 | 常時 |

補足
- shadowcomp は使わない。floodfill を deferred に置くのは、gbuffers_entities (deferred より前) が登録した画面内のエンティティ光源を同じフレームで取り込むため (voxelEmitImg は毎フレームクリアされる)
- Iris は同じパスの compute (composite1_a) を fragment (composite1) の前に走らせる。VL の有効条件は `program.<world>/composite1_a.enabled` で、composite1 の fragment (水の光線を辿る処理) は止まらない
- 雨粒の跳ね・遠方の灯りの選別・転送は `begin` が決めた間接 dispatch で動く。`frameData` のバイト 0 は画面分、16 は灯りの選別用。間接 dispatch の前にコマンドのメモリバリアを発行する Iris 1.11.2 以降で使い、古いローダーでは起動後に降水の有無を見て終了する。雨層の初期化は後の雨のブレンドと同じ描画の順序で行うため、晴れでは頂点を画面外へ出す
- `RAY_BLOCK_REFLECTIONS` はブロックの映り込み (`BLOCK_REFLECTIONS`) の実効値。「水と同じ」なら `REFLECTIONS` を使う
- 方式 D では composite1 の fragment が画面外の屈折先の候補に印を付け、composite2_c が光路を辿って SSBO6 から面のテクスチャとスカイライトを補う。水中から見上げる画素では、屈折した向きで空を読み、`WATER_DISPERSION` が有効なら窓の縁を色ごとにずらす
- ネザー・エンドは大気 LUT と雲のパスを外す (shaders.properties)。shadow パスはボクセル化のため全ディメンションで回す
- End の平行光は太陽・月と同じ反射光の模様、ガラス透過、水面の反射・屈折を使う。ネザーには天体の平行光がないので、設置・手持ち・エンティティの点光源だけを扱う。ネザーの水の効果はコマンドや MOD で水が存在する場合に適用する
- `particles.ordering = mixed`: 不透明パーティクルは G バッファ (gbuffers_particles)、半透明は前方 (gbuffers_particles_translucent)。MC 26.1 未満の Iris は花火の火花を不透明側に回すので、発光と花火の光の登録は gbuffers_particles でも行う (`FX_SPARKS_IN_PARTICLES`、不透明の粒は画素を間引き TAA で均す。頂点色が真っ白の粒は炎・溶岩の粒と区別できず光らない)
- `gbuffers_line` は Iris のコア変換に線の幅を任せず、頂点で画面上の幅を作る。deferred の後に来る当たり判定・ブロック選択枠は半透明の色 (`colortex4`) にも書く。釣り糸など deferred より前の線は G バッファで照明する
- DH (Distant Horizons) は未対応 (dh_* プログラムなし)。DH の水 (dh_water) を足す時の入口は `lib/common/water_lod.glsl` の `waterLod`: DH の深度から求めた距離と視線の cos を渡し (1 画素の角度は dhProjection も同じ画角なので `waterPixelAngle()` のまま)、返った `WaterLod` で `getWaterNormal` と合成 (composite2) の粗さ・フレネル・鏡の重みを決める。描画距離の先も遠い層 (`farAmp`) が残るので鏡にはならない。遠景を軽くする段 (層を読まない・視差なし・鏡の SSR を辿らない) とその移り変わりも、waterLod に足して決める。層 0-4 を読まない段でも遠い層 (`WaterLod.farAmp`) は残す (止めると鏡に戻る。読むのは遠い層の 2 本、移り変わりで 3 本だけ)。波頭・泡・WATER_GLITTER のむらの高さの読みは `heights` を 0 にすると止まる

---

## バッファ設計

### colortex (16 枚。正本は `lib/buffers/formats.glsl`)

| buf | フォーマット | 内容 | 書く | 読む | クリア |
|---|---|---|---|---|---|
| 0 | RGBA16F | シーン HDR (P 倍。deferred30 から後)。空テクスチャ (skybasic/skytextured) -> deferred30 -> composite* -> final。ANALOG の時は composite27 が表示値 (0-1) で書き、final がミップで読む | sky(空), surface, sky, post | 全 | 毎フレーム |
| 1 | RGBA8 | G: rgb アルベド (sRGB エンコード), a マテリアル ID | surface (gbuffers) | 全 | 毎フレーム |
| 2 | RGBA16 | G: rg テクスチャ法線 (oct), b 幾何法線 (oct 8+8), a ライトマップ (8+8) | surface | 全 | 毎フレーム |
| 3 | RGBA16 | G: r smoothness+f0, g sss+emission, b ao+wetness, a 予備 | surface | 全 | 毎フレーム |
| 4 | RGBA16F | 半透明の色 (乗算済みアルファ, 既定ブレンドで自然にそうなる)。composite2 の後は sky: 画面空間の光芒 (rgb、左上 1/GODRAYS_RES を `scale.composite12`〜`14` の viewport で使う)。composite12 -> 13 -> 14 でピンポンして読み書きし、composite19 が足す (読みは低解像度の範囲の端に clamp)。post: DoF の前景の層 (composite22 の compute -> fragment。rgb = 前景の割合を掛けた色で P 倍、a = 前景の割合。背景追跡が有効なら a は手前のガラスの割合を正、奥のエンティティの割合を負で記録で、全前景の割合は colortex14.a。ミップで読む) | surface, sky(雨), sky, post | surface (composite2), sky, post | 毎フレーム |
| 5 | RGBA16 | 半透明のデータ: rg 法線 (写実の雨と背景復元が有効なガラスは r の最下位ビットに、奥の雨の遮蔽を前景の被覆率で決める印), b ライトマップ, a マテリアル ID + 予備 8bit (下位 6bit はガラスの透過色の index、0x40 はリアルのすりガラス・霜、0x80 は DoF・TAA・空中のフォグで奥の深度を使う透過部分の印。DoF はすりガラス・霜の模様を面の深度でぼかす。テクスチャモードでは色付きガラスの DoF のみ。金属の防具は滑らかさ) | surface | surface, sky, post | 毎フレーム |
| 6 | RGBA16F | light: ブロックライト直接光 (拡散照度, デノイズ済み) | light (deferred2) | surface (light の関数経由) | 毎フレーム |
| 7 | RGBA16F | light: ブロックライト履歴。方式 D のとき、履歴の反対側に composite1 が水の屈折先とガラスの鏡面 (rgb P 倍) を置き、水の画素を composite2 の compute で更新する。composite2 後に履歴の側へ切り替える | light, surface | light, surface | 履歴のみ永続 |
| 8 | RGBA16F | post: 鏡面の白飛び分の履歴 (rgb = 露出前の線形)。SPECULAR_SPARKLE の時だけ composite20 が読み書きし、final がミップで読んで点像の芯と裾を作る (LENS_POINT_SPREAD_STRENGTH)。a は水面のきらめきの一時値にも使う | post, surface | post, surface | 履歴のみ永続 |
| 9 | RGBA16F | surface: rgb 間接光照度 (P 倍), a AO。deferred11 の出力 (GI_DENOISE 3 以上は deferred12 / 13 が均して書き直したもの) が次のフレームの GI の履歴を兼ねる | surface (deferred11 / 12 / 13) | surface, post(debug) | 永続 |
| 10 | RGBA16F | surface: GI 履歴の付属。r = 履歴の長さ (フレーム、0 = 無効), g = 視線距離 (再投影の遮蔽判定), b / a = 速い履歴の輝度の平均・標準偏差 (P 倍。変化の検出、deferred12 の明るさの許容、deferred10 の GI_EXTRA_RAYS の選び方。分散のままだと暗所で fp16 の 0 に潰れた)。GI_DENOISE >= 1 の時だけ | surface (deferred11) | surface | 永続 |
| 11 | RGBA16F | sky: 雲 (フル解像度, 時間蓄積。rgb は P 倍) | sky | surface (sky の関数経由), sky | 永続 |
| 12 | RGBA16F | sky: VL / フォグ (低解像度) rgb 内散乱 (P 倍), a 透過率 | sky | sky | 永続 |
| 13 | RGBA16F | post: TAA 履歴 (rgb は P 倍)。反対側に deferred31 -> composite4 の写実の雨と跳ね (散乱 RGB は P 倍) | post, sky | post, sky | 履歴のみ永続 |
| 14 | RGBA16F | sky: 雲 (低解像度、deferred20 -> 21) rgb 散乱 (P 倍), a 透過率。sky: 統計の星と天の川 (deferred28 -> 30、空の画素だけ、P 倍)。surface: 水の奥の半透明の層 (deferred30 が 0 にし、gbuffers_water がガラスなどを colortex4 と同じブレンドで重ね、composite1 が屈折した位置で読む。colortex4 と同じ絶対値。colortex4 だけでは水より先に描かれた奥の層と後の雨・パーティクルを分けられず、奥のガラスが屈折しなかった。確かめ方: 水の中の色付きガラスを波のある水面越しに見て、水底と同じだけ揺れるか。読む位置は屈折した光線をボクセルで辿って最初に入る半透明のブロックの点で決め、水底の屈折先では読まない (深い海では水底の屈折先が遠く、水面のすぐ下の氷の沈んだ所が消えた。確かめ方: 深い海に半分浸かった氷を斜めに見下ろす))。surface: 水の屈折先の色 (rgb、吸収の前、P 倍) + 水の中の経路長 (a) (composite1 -> 2。水の画素だけ書き、composite2 も水の画素だけ読む)。surface: 半透明の透過率 (rgb、composite2 -> composite20_a。a は通常の透過率、ガラスは負値。光芒・ビーコンの光線・火花・フォグが読む)。post: DoF の層分け (composite22 の compute -> fragment。r = 前景の割合 x 前ボケの半径、g = 背景の割合 x 符号付きのボケ半径、b = 手、a = 前景の割合。ミップで読む)。post: ブルームタイル (composite23 -> final、P 倍) (と画面のフレア (P 倍)、LOCAL_TONEMAP > 0 の時は局所トーンマップの 1/32 タイル) | sky, surface, post | sky, surface, post | 毎フレーム |
| 15 | RGBA16F | 速度: rg = 前フレーム UV - 今の UV, a = 1 なら有効 (エンティティ・手)。背景追跡時は速度が無効な水面の a に雨の負の被覆加重逆深度を退避。a = 0 の金属の防具の画素だけ rgb = 環境光の鏡面の重み x 1e-4 (gbuffers_entities_translucent -> composite2。双線形で読まれても速度がずれないよう小さくする) | surface (gbuffers, post の関数) | post | 毎フレーム |

- gbuffers では colortex0-3 を読めない (Iris の仕様)
- pre-exposure (`lib/common/pre_exposure.glsl`、現実の光の比 ON の時だけ): 表で「P 倍」と書いた rgb は露出に近い 2 の冪 P を掛けて持つ。colortex0 (deferred30 から後。空テクスチャの gbuffers が書く値は絶対のまま)、9 (GI)、11 (雲)、12 と fogHistoryImg (VL)、13 (TAA 履歴)、14 の低解像度の雲・ブルームタイル・画面のフレア、水の屈折先とガラスの鏡面 (方式 D では 7、ほかは 14)、一時 image の GI・鏡面 SSR・ガラスの光路の色、skyViewImg、シャッターの撮れた絵 (SSBO8) に使う。読む所は `hdrFromStore`、書く所は `hdrToStore`、書くパスより前に読む前フレームの値は `hdrFromStorePrev` を通す。読みの通し忘れは `tools/check_slots.py` が見つける。ブロックライト照度とその履歴、`reflectionImg` の反射、半透明の色 (colortex4)、白飛び分 (colortex8)、局所トーンマップの log2 輝度とアナログ現像後の表示値は絶対値のまま
- 4, 8〜10, 14 は `lib/buffers/slots.glsl` の論理名 (`TEX_*`、用途ごとの区間付き) で読む。番号を変えるときは slots.glsl と RENDERTARGETS の数字を一緒に直す (`tools/check_slots.py` が直接書きと区間の外の読み書きを調べる。区間は validate_shaders.py --full でも見る)。Iris 1.10.4 以前と Oculus は 16 枚までなので colortex16 以上は使わない (validate_shaders.py がローダーごとに落とす。最新の Iris は 32 枚)
`slots.glsl` の論理名 (正本は slots.glsl。区間は Iris のプログラム名で、永続は前フレームの値を読む)

| 名前 | 枠 | 区間 |
|---|---|---|
| TEX_TRANSLUCENT | colortex4 | gbuffers -> composite2 (composite2_f が近くの水面の鏡面を足す) |
| TEX_GODRAYS | colortex4 | composite12 -> composite19 (左上 1/GODRAYS_RES、`scale.composite12`〜`14`) |
| TEX_TAA_HISTORY | colortex13 | composite20 (永続) -> final |
| TEX_RAIN_LIT | colortex13 | deferred31 -> composite4 (TAA 履歴の反対側を借り、composite19 の後に戻す) |
| TEX_RAIN_RESOLVE | blockLightRawSampler | composite4 -> composite22 (背景の復元時は雪と跳ねを前景合成の直前まで保持。雨と雪の色と透過を背景の TAA から分ける。RGB は P 倍、a は背景の減衰率) |
| TEX_RAIN_FOCUS | colortex10 | deferred31 -> composite22 (写実の雨と DoF の併用時だけ GI 補助履歴の反対側を借りる。weather の板と composite4 の水平層・遠灯の層で筋の中心までの距離から錯乱円を求め、広げた面積に合わせて被覆を減らす。合焦面は描画時に遮蔽し、前ボケに入る大きな円板だけ元の輪郭を通して composite22 の前景の被覆で隠す。RGB は P 倍、a は背景の減衰率) |
| TEX_GI / TEX_GI_HIST | colortex9 | deferred11、設定により deferred12 / 13 で上書き (永続) -> composite2 / final (TEX_GI は今フレームの出力で、deferred10 / 11 が読む次フレームの履歴 TEX_GI_HIST と同じ値) |
| TEX_GI_AUX | colortex10 | deferred11 (永続) -> deferred10 (前フレームの値、GI_EXTRA_RAYS) / deferred12 / 13 |
| TEX_SPARKLE_HIST | colortex8 | composite20 (永続) -> final |
| TEX_FRAME_FREE_TERRAIN | colortex8 | deferred29 -> composite1_b / composite2_e (ガラスの輪郭を除いた半透明の地形。履歴の反対側を借り、各枠の解決後に履歴の面へ戻す) |
| TEX_VELOCITY | colortex15 | gbuffers -> final (速度 rg/a、半透明の装備の鏡面 rgb。雨が標準で SNOW_PARTICLES_MODE 1 のときは weather が雪片の乗算済みの輝度を b へ加算し、composite2 が読む。写実の雨と DoF では雪と装備が使わない b に板の雨の被覆を掛けた逆深度を負で加算し、composite22 で前景との前後を近似する。背景追跡時に水のきらめきで b を上書きする場合は速度が無効な画素の a に負のまま退避し、正値を除外してから補間する) |
| TEX_WATER_GLINT_ALPHA / TEX_WATER_GLINT_GAIN | colortex8.a / colortex15.b | composite2_a -> composite2 (水の画素だけ。白飛びの履歴・速度・装備の鏡面を保つ) |
| TEX_CLOUD_LOW | colortex14 | deferred20 -> deferred21 |
| TEX_FAINT_STARS | colortex14 | deferred28 -> deferred30 (空の画素だけ。統計の星と天の川、P 倍) |
| TEX_WATER_BEHIND | colortex14 | deferred30 -> composite2_c / composite2_e / composite2_f / composite2。標準のガラスの枠は、屈折先がエンティティならその画素の半透明の地形を使う。元の画素の枠を使うと、エンティティより奥の枠が像に被る。方式 D 以外は composite1 で屈折先に替え、composite2_f が経路長を読む |
| TEX_WATER_REFR / TEX_GLASS_MIRROR / STORE_WATER_REFR_UNSPLIT | colortex14 | composite1 -> composite2 (方式 D 以外。P 倍) |
| TEX_WATER_REFR_SPLIT / STORE_WATER_REFR | colortex7 | composite1 -> composite2 (方式 D。履歴の反対側。水の屈折とガラスの鏡面 SSR は画素ごとに排他。P 倍) |
| TEX_TRANSLUCENT_TRANSMISSION | colortex14 | composite2 -> composite20_a |
| TEX_DOF_LAYER / STORE_DOF_LAYER | colortex14 | composite22 -> composite22 (compute から fragment へ) |
| TEX_DOF_NEAR / STORE_DOF_NEAR | colortex4 | composite22 -> composite22 (compute から fragment へ、P 倍) |
| TEX_DOF_TILES / STORE_DOF_TILES | giRawImg | composite18 -> composite22 (左上のタイルの前ボケの届く半径、その下に周りへ広げた値) |
| TEX_BLOOM | colortex14 | composite23 -> final |
| TEX_GI_RAW / STORE_GI_RAW | giRawImg | deferred10 -> deferred11 |
| TEX_BLOCKLIGHT_RAW / STORE_BLOCKLIGHT_RAW | blockLightRawImg | deferred1 -> deferred2 |
| TEX_BLOCKLIGHT_AUX / STORE_BLOCKLIGHT_AUX | blockLightAuxImg | deferred1 -> deferred2 |
| TEX_SURFACE_MIRROR / STORE_SURFACE_MIRROR | giRawImg | composite1 -> composite2 (水面か不透明面の鏡面) |
| TEX_EARLY_MIRROR / STORE_EARLY_MIRROR | blockLightAuxImg | composite1 の compute -> fragment (ガラスの鏡面か水面のビーコンの像) |
| TEX_REFLECTOR_LIGHT / STORE_REFLECTOR_LIGHT | blockLightRawImg | deferred10_a -> deferred30 |
| TEX_WATER_SUNVIS / STORE_WATER_SUNVIS (水・ガラスの太陽の可視率) | blockLightRawImg | composite1 -> composite2 (composite2_f が近くの水面の可視率と白飛び分を更新) |
| TEX_CLEAR_GLASS_SPECULAR / STORE_CLEAR_GLASS_SPECULAR | blockLightAuxImg | composite2_b -> composite19 |
| TEX_GLASS_TRACE / STORE_GLASS_TRACE | blockLightAuxImg | composite2_b -> composite2 (光路の交点・透過・水の距離、左上を除く 3 区画。composite2_c が交点を着色) |
- 画面相対の image は deferred と composite で分け合うので、読みは slots.glsl の TEX_*、書きは STORE_* で書く。deferred の側は毎フレーム、読む範囲を全部書き直してから読むので、鏡面や太陽の可視率の値は次のフレームに残らない
- `shadowcolor0` RGBA8: 最も太陽側の面の色 (半透明は透過色 + a 不透明度、不透明は a=1)。`shadowcolor1` RGBA16: rg 法線 (oct), b スカイライト, a 種別 (0 不透明 / 0.5 半透明 / 0.625 計算済みのガラス透過 / 1 水)。計算済みのガラスには両界面とセルの吸収を含むので、読み手では彩度を掛け直さない。RSM (surface) と色付き影 (surface) と色付き光芒 (sky) が読む

### カスタムイメージ (16 枚すべて使用。正本は `lib/buffers/images.glsl` + shaders.properties。GLSL の宣言は下の「opt-in」を参照)

| イメージ / サンプラー | フォーマット | サイズ | クリア | モジュール | 内容 |
|---|---|---|---|---|---|
| voxelBlockImg / voxelBlockSampler | R32UI | VOXEL_SIZE | 毎フレーム | light | bits 0-11 ブロック ID (0 空気, 1 未登録固体), 12-15 発光レベル (1 の発光 2 以上は GENERIC_LIGHT の光源), 16-31 面のテクスチャの色 (GI_BOUNCE_TEXTURE。bit 31 上向きの面、30-16 sRGB 5:5:5、0 は色なし。`lib/light/voxel_color.glsl`)。発光は 4 bit で切って読む (`unpackVoxelEmission`)。方式 D の非発光地形 ID (100-999、水を除く) では bit 15 が水面の記録。空きセルの水 ID には従来どおり流れる水の印を持つ |
| voxelEntityImg / voxelEntitySampler | R32UI | VOXEL_SIZE | 毎フレーム | light | bits 0-7 エンティティ占有 (2x2x2 サブセル), 8-15 自分の占有, 16-23 レイの距離 LOD の印 (VOXEL_RAY_LOD_MODE と GI_MODE 3 の空のレイの粗い区間、揃えたセルの texel だけ。`lib/light/voxel_lod.glsl`), 24-31 GI だけを遮る額縁の占有 |
| voxelEmitImg / voxelEmitSampler | R32UI | VOXEL_SIZE | 毎フレーム | light | エンティティ光源キー `(level<<8)|lightIndex` を atomicMax |
| floodImgA / B (floodSamplerA / B) | R11F_G11F_B10F | VOXEL_SIZE | 永続 | light | floodfill ピンポン (偶数フレームは A に書く) |
| skyTransmittanceImg | RGBA16F | 256x64 | 永続 | sky | 透過率 LUT |
| skyMultiScatterImg | RGBA16F | 32x32 | 永続 | sky | 多重散乱 LUT |
| skyViewImg | RGBA16F | 192x108 | 永続 | sky | SkyView LUT (毎フレーム更新、P 倍) |
| cloudShadowImg | R16F | 512x512 | 永続 | sky | 雲影マップ |
| cloudWeatherImg | RGBA8 | 512x512 | 永続 | sky | 天気マップ (r 低層の被覆, g 低層の雲種, b 中層の被覆, a 上層の被覆。被覆は 1/1.4 倍して格納)。バニラの形 (CLOUD_VANILLA_SHAPE) のときは天気図を使わず、バニラの雲のマス (clouds.png の 1 画素) ごとの柱の表 (r 柱の頭の高さ (ブロック。0 は雲のないマス), a 4x4 マスの区画に雲があるか) |
| blockLightRawImg | RGBA16F | 画面 1.0 | 永続 | light, surface | deferred1 -> 2: トレース生値: rgb 影あり照度 S, a 視線方向の距離 (左上 1/LIGHT_TRACE_RES を使用)。deferred10_a -> 30: 反射光の芯 (REFLECTOR_LIGHT。左上 1/GI_RES): rgb 受け面に入る照度 (P 倍), a 鏡面用の代表方向の番号。composite1 -> 2: 水の画素だけ、上向きの水面の太陽の可視率 (影の PCSS + 雲影、rgb。内散乱・泡・波頭の透過光と太陽の照り返しに使う), a = 水の屈折先の白飛び分の輝度 (屈折先の deferred30 の a から) |
| blockLightAuxImg | RGBA16F | 画面 1.0 | 永続 | light, surface | deferred1 -> 2: rgb 同じ光源選択での影なし照度 U, a 寄与最大の光源インデックス (鏡面用)。composite1 の compute -> fragment: ガラスの鏡面 SSR または水面のビーコンの像 (rgb、P 倍)。composite2_b -> 19: 左上にガラスの透明な画素の反射光 (rgb、P 倍)。composite2_b -> 2: 右上に空色 (P 倍) または交点の位置差と印 (composite2_c が交点色で上書き)、左下に透過率と水の距離、右下に画面のずれ・反射の重み・面の向き・着色する画素の印 |
| giRawImg | RGBA16F | 画面 1.0 | 永続 | surface | deferred10 -> 11: GI / AO 生値 (rgb は P 倍)。composite1 -> composite2: 水面・不透明面のフル解像度の鏡面 SSR (rgb = 当たりの色 x 画面端の重み + 光線の像、P 倍、a = 重み)、REFLECTIONS > 0。水面の奥の不透明面は別に求めない。composite18 -> composite22: DoF の前ボケの届く半径のタイル (左上、r) |
| reflectionImg | RGBA16F | 画面 1.0 | 永続 | surface | 反射。上の半分は半分の解像度の 2 面 (偶奇のフレームで交互、時間蓄積の履歴)、下の半分の左は空間でぼかした結果 |
| fogHistoryImg | RGBA16F | 画面 1.0 | 永続 | sky | VL の時間蓄積 (rgb は P 倍) |
| debugImg | RGBA16F | 画面 1.0 | 毎フレーム | 全員 | デバッグ出力。IMG_DEBUG を定義したプログラムが書き、DEBUG_VIEW=12 で表示 (deferred1 が光源の影のレイの歩数を書く)。VOXEL_FAR_RANGE > 0 の時は同じ枠を voxelFarImg (R32UI 3D、R/2 x 192 x R/2、毎フレームクリア) に替える: 細かい窓の外のボクセル (`lib/light/voxel_far.glsl`。1 texel = 4x2x4 ブロック、xz はカメラからの相対 + カメラのブロックの 4 の剰余 (texel の区切りがワールドの格子にそろう。範囲の最後の texel は最初の texel に巻き戻す)、y はワールドの高さ (下端から 384 ブロック)) |

VOXEL_SIZE = VOXEL_VOLUME に応じて 128x64x128 / 192x96x192 / 256x128x256 / 384x128x384 / 256x256x256 (4、立方体)。
メモリ目安 (256x128x256): voxel 16MB + 32MB x2、flood 32MB x2 = 約 144MB。

#### image の宣言は opt-in (プログラムごとに 8 個まで)

NVIDIA は 1 ステージで宣言できる image uniform が 8 個まで (`GL_MAX_*_IMAGE_UNIFORMS` = 8、未使用でも宣言数で数えて `C7624` でリンク失敗)。
Iris も 1 プログラムに割り当てる image unit が `GL_MAX_IMAGE_UNITS` (= 8) まで。そのため `lib/buffers/images.glsl` は image を `#ifdef IMG_*` で囲み、
各プログラムが `common.glsl` を宣言 (`//@include`) する前に書く image だけを `#define` する (sampler 側は `#ifdef` で囲まず常に宣言している)。
image を使うライブラリ関数も同じマクロで囲む (`voxelizeTerrainVertex` = IMG_VOXEL_BLOCK, `voxelizeEntityTriangle` = IMG_VOXEL_ENTITY, `injectEntityLight` = IMG_VOXEL_EMIT)。

| マクロ | image | 定義しているプログラム |
|---|---|---|
| IMG_VOXEL_BLOCK | voxelBlockImg | shadow.vsh, deferred.csh |
| IMG_VOXEL_ENTITY | voxelEntityImg | shadow_entities.gsh / shadow_block.gsh, floodfill.csh (deferred、レイの LOD の印) |
| IMG_VOXEL_EMIT | voxelEmitImg | shadow_entities.gsh / shadow_block.gsh, surface/gbuffers_solid.vsh (GBUF_ENTITIES), deferred.csh |
| IMG_FLOOD | floodImgA + floodImgB | deferred.csh |
| IMG_SKY_TRANSMITTANCE / IMG_SKY_MULTISCATTER / IMG_SKY_VIEW | 大気 LUT | setup1 / setup2 / prepare |
| IMG_CLOUD_SHADOW + IMG_CLOUD_WEATHER | 雲 | prepare2 |
| IMG_BLOCKLIGHT_RAW + IMG_BLOCKLIGHT_AUX | ブロックライト | deferred1 |
| IMG_GI_RAW / IMG_REFLECTION | GI / 反射 | deferred10 / composite.csh |
| IMG_GI_RAW + IMG_BLOCKLIGHT_RAW | 鏡面 SSR と太陽の可視率 (image を借りる) | composite1.fsh |
| IMG_GI_RAW + IMG_BLOCKLIGHT_AUX | 不透明・ガラスの鏡面 SSR と水面のビーコンの像 (image を借りる) | composite1.csh |
| IMG_BLOCKLIGHT_AUX | 透明な画素の反射とガラスの光路 (image を借りる) | composite2_b.csh、光路の色は composite2_c.csh も書く |
| IMG_BLOCKLIGHT_RAW | 水の屈折先の白飛び分 (image を借りる) | composite2.csh / composite2_c.csh / composite2_d.csh |
| IMG_COLORIMG12 + IMG_FOG_HISTORY | VL | composite1_a.csh |
| IMG_DEBUG, IMG_COLORIMG0/6 | デバッグ / colortex への compute 書き込み (分け合う 8・10・14 は置かない) | 使うモジュールが追加する |

`tools/gl_compile_check.py` がプログラムごとの宣言数・アクティブ数を実機の上限と比べる。

### SSBO (正本は `lib/buffers/` の binding ごとのファイル)

- 1 binding = 1 ファイルで、ファイル名はアクセサ名 (`frame_data.glsl`, `block_data.glsl`, `global_lights.glsl`, `light_bins.glsl`, `entity_tris.glsl`)。使うファイルだけが宣言し、使わないプログラムは宣言しない (NVIDIA は使っていない宣言もリンクで扱うので、宣言が減るとコンパイルが速くなる)。レイアウトは宣言するプログラムの間で同じでなければならない (Iris の仕様)。`tools/equiv_check.py --layout` で前後のオフセットを比べられる
- 既定は `readonly`。書くプログラムは最初の宣言の前に `SSBO_<名前>_WRITE` を定義する (下の表の「書く」)。書く関数 (`entityAccAdd`・`injectEntityLight`・`storeEntityTriangle` など) は同じマクロで囲み、書かないプログラムには入らない。`readonly` のブロックに書くとコンパイルエラーになるので、定義の漏れは検証で見つかる

- 各ブロックの最後の配列は大きさなし (`[]`) で宣言し、確保量は shaders.properties の `bufferObject.N` で決める。NVIDIA のリンクは、使っていなくても宣言された固定長の配列の要素数に比例して時間がかかり (`binLights` が 266 万要素あった時は main が空のプログラムでも vs+fs で 7-10 秒)、全プログラムに入るので読み込み全体が数倍になる
- 大きさなしの配列の要素数は宣言の行の注記 `// 要素数: <定数>` に書き、添字の上限もその定数で見る (`.length()` は使わない)。`tools/gl_compile_check.py` が注記を読み、配列の先頭 + 要素の間隔 x 要素数が `bufferObject.N` に収まるかをプログラムごとに確かめる
- 画面の大きさに比例する確保は `bufferObject.N = <1 画素のバイト数> true <横の倍率> <縦の倍率>` (Iris 1.7 と Oculus も読める。画面の大きさが変わると 0 で作り直す)。配列の注記は `// 要素数: 画面の画素数` にし、添字の上限は `int(viewWidth) * int(viewHeight)` で見る。`tools/gl_compile_check.py` は想定の画面 (3840x2160) の確保量で `GL_MAX_SHADER_STORAGE_BLOCK_SIZE` と配列の大きさを比べる
- `lib/buffers/` には設定の値を入れない (宣言を読む全プログラムで、設定の値が前処理後の本文に残ると、その設定を変えるたびにドライバのキャッシュが外れる)。設定で変わる大きさ (`GLOBAL_LIGHTS_MAX`, `LIGHT_BIN_CAPACITY` / `STRIDE` / `STRIDE_ALLOC` / `GRID`, `LIGHT_BIN_KEYS_ALLOC`) は `lib/light/light_bins.glsl` に置き、`lib/light/light.glsl` を宣言するプログラム (world0 で 23 個) だけが読む。LIGHT_BIN_LIGHTS・LIGHT_MAX_COUNT・LIGHT_CULL_MODE を変えた時に作り直すのはこの 23 個 (前は 53 個全部)。VOXEL_VOLUME は `lib/common/voxel_space.glsl` の `VOXEL_SIZE` が全プログラムに入るので、まだ全部作り直しになる
- 例外: `analog_smear.glsl` は設定を `defined ANALOG && defined ANALOG_SMEAR` だけで見て宣言を入れるかを決める (値は本文に残さない)。ANALOG が OFF の final に SSBO 6 の宣言を入れず、本文を変えないため
- ブロックの途中の配列 (`albedo`, `lights`, `binCount`, `entityAcc`, `groupBounds`, `clusterBounds`) は固定長のまま。合わせても 1 プログラム 0.4 秒程度で、並べ替えるとレイアウトが変わるので動かしていない
- 大きな途中の配列は、使うプログラムだけが宣言し、ほかのプログラムは `layout(offset)` で後ろのメンバーを同じ番地に置く。Mesa は大きさなしの配列に `offset` を付けると拒否するので、隙間がある場合は直前の 4 バイトに `offset` 付きの `uint` 1 要素を置く
- SSBO 3 の `causticTiles` (TILES 1024 で約 400 万要素) は本体の先頭で `SSBO_LIGHT_BINS_TILES` を定義したプログラムだけが、同じ binding 3 の別のブロック (`lightBinsTiles`) の大きさなしの配列として宣言する (固定長の配列を読むプログラムは、宣言だけの時よりさらにリンクが重い。小さな compute で 0.14 秒 -> 1.3 秒。別のブロックにしても NV の asm は SSBO の番号以外同じ)。番地は宣言しない側も `lib/buffers/light_bins.glsl` の `LIGHT_BINS_*_OFFSET` の式で同じになる (`equiv_check.py --layout`)。固定長の配列は使わなくても要素数に比例してリンクが伸び (GTX 1070 の小さな compute で 400 万要素の宣言 1 つ 0.14 秒、Ray の gbuffers・影では 1 本 2〜7 秒)、`layout(offset)` で飛ばすと消える。大きさなしの `binLights[]` の後ろへ移す形は、タイルを使う重い 3 本のリンクが数十倍になったので採らない
- SSBO 0 の `reflectorShapeFlags` / `reflectorInnerSlices[3]` は begin で空にし、deferred が内部に反射面を持つ形と位置を記録する。鏡像のレイの軸に沿い、セル座標を 32 で折り返した bit がある所だけ内部面を引く。折り返しで同じ bit を共有しても、余分に調べるだけで反射は欠けない
- SSBO 0 の `screenState.z` は雨粒の跡で露天が覆われる進み具合 (0〜1)、`w` は乾ききるまでの最大値。begin がフレームの秒数で進め、地形が読む。画面サイズが変わっても維持する
- `rainDrift` は降水中の風下への移動距離 (m)。begin が風速を積分し、composite4 が水平層の粒に使う。`entityReflectionBits` の直後の空きを使う

| binding | 名前 (アクセサ) | ファイル | サイズ | 内容 | 書くプログラム (`SSBO_<名前>_WRITE`) |
|---|---|---|---|---|---|
| 0 | FrameDataBuffer (`frameData`) | `frame_data.glsl` | 10816 (STAR_CATALOG では 11328) | post: exposure, exposureTarget, averageLuminance, focusDistance / 画面: screenState (xy = 画面の大きさ。変わったフレームだけ負。begin が書き、`screenHistoryValid` が読む。画面の大きさの履歴を読む所 (TAA・GI・反射・光源の影のデノイズ・雲・VL・シャッターの溜め) はすべてこれを見る。z = 濡れの進み具合 (0–1)、w = 乾ききるまでの最大値) / 降水: rainDrift (風下への移動距離、begin が書き composite4 が読む) / post: histogram[256], ghostRect・ghostBounds[24] (ゴースト全体の矩形と光路ごとの外接円)、ghostOptics・ghostWeight (各 24 光路 x 7 波長。近軸係数と色の重み)、postParams[] (13 個。`[8]` = カメラの自動露出 (P・A・S) が決めた SS (秒)・F 値・ISO・限界の印 (composite25 が書き、シャッター・DoF・ぶれ・アナログが前フレームの値を読む)、`[9]` `[10].xy` = その表示の文字 (EXPOSURE_INFO_MODE。1 文字 6 ビットを 4 文字ずつ float に、final が引く)、`[10].z` = 文字数、`[0]` = 順応 EV・今の測光 EV・初期化の印・適用 EV、`[1]` = フォーカスの目標・暗い側の測光 EV、`[5]` = ハイライト重点の上限 EV・夜の白飛びを抑える EV・灯りに照らされた所の割合・DR の補正で暗く撮った EV、`[6]` = 古い方式の自動露出の状態 (絞りの EV・絞りの速さ・ゲイン・検波した測光 EV)、`[7]` = シャッター速度の反映の状態 (溜める重み・1 枚ずつの今の露光で溜めた秒 (負は溜め直しの後の待ち)・0・印。composite21_a が書く)、`[4]` = フレアのループの回数 (ゴースト・波長・画面の光条の線・画面のゴースト)。定数の回数だと AMD のコンパイラが全展開して機械語が数倍になるので、composite25 が書いた値を final と bloom_blur が読む) / sky: sunIrradiance, moonIrradiance, shadowLightIrradiance, skySH[9], skyParams[8] (`[1]` = (worldTime, 履歴のフレーム数)。`[3]` = 目の位置の太陽の見え方: x 今フレーム (フレア用)、y 平滑化済み (影マップより遠いフォグ用)、z 太陽が影マップの範囲より遠い地形に隠れている割合 (post が書く)、w 一人称の手の太陽の見え方 (x を短く平滑化)。`[4]` = (カメラの位置の雲の中の太陽の光 rgb, 雲の濃さ。0 なら雲の外)、`[5]` = (雲の中の空の光 rgb, 雲の中の霧の消散係数 1/ブロック)。体積の層では `[4].a` だけを書き、`[4].rgb` `[5]` `[7]` はバニラの形の時だけ、`[6]` = (雨の日の雲の向こうの空を置き換える灰色の放射輝度 rgb, 置き換える割合)、`[7]` = (カメラのいる板の上面までの高さ, 下面までの高さ。0 なら板の外) (`[4]` `[5]` `[6]` `[7]` は prepare2 が書く)) / light: lightStats、handLights[6] (手持ち光源の画素によらない値。手 h (0 = 利き手、1 = オフハンド) ごとに `[3h]` = (光源の位置 xyz (player 空間、固体ブロックの中なら目へ戻した位置), 届く距離)、`[3h+1]` = (放射 rgb (HAND_LIGHT_BRIGHTNESS と揺らぎの前), 揺らぎの倍率)、`[3h+2]` = (戻す前の手の位置 xyz, 光源の半径)。宣言の並びは surfaceParams の後) / surface: ビーコンの光線の表 beaconBeamKey / YMin / YMax / Color / Cell [BEACON_BEAM_MAX = 32] (handLights の後。key = 柱と色のハッシュ (0 = 空き、前から詰める)、YMin / YMax = 区間の高さ (ワールドの y)、Color = 線形色 (packUnorm4x8)、Cell = 柱のブロックの xz。gbuffers_beaconbeam の頂点が書き、begin が空にする) / surface: surfaceParams[6] (`[0..2]` = 開けた水面 (スカイライトが風の当たる上限以上) の海の状態。層の傾き 5・表面張力波の傾き 2・風速・高さの RMS。prepare が毎フレーム書く。`[3]` = WATER_GLITTER の点の寿命に使うフレームの長さ (x 平滑化した frameTime, y 半オクターブの段に丸めた長さ (秒), z 段の番号)。WATER_GLITTER の時だけ prepare が書く。`[4]` = (水の吸収 rgb, 波頭の尖り)、`[5]` = (水の散乱 rgb, 映り込みの散らしの割合)。海・湖・川の設定をカメラのバイオームの重みで混ぜた値で、prepare が毎フレーム書く。prepare より前の shadow パスは 1 フレーム前の値を読む) / sky (STAR_CATALOG の時だけ。reflectorInnerSlices の後): planetDir[7] (地心の向き J2000, 視半径)、planetSun[7] (惑星から太陽への向き, V 等級 0 に対する照度の比)、planetColor[7] (色, Lommel-Seeliger の割合)、jupiterSaturn (木星の自転角, 土星の環の照度の比, 環を配る倍率)、jupiterMoons[4] (木星中心の位置 (木星の赤道半径), 照度の比)。prepare1 が書き deferred30 の夜空と final の重ね表示 (STAR_OVERLAY_*) が読む (`lib/sky/planet_ephemeris.glsl`) | `FRAME_DATA`: setup (初期値), begin・deferred_a (lightStats)、begin (ビーコンの光線の表のクリア)・gbuffers_beaconbeam の vsh (登録)、deferred_a (handLights), prepare (sky、surfaceParams[0..5]), prepare2 (skyParams[4..7]), composite21_a (postParams[7]), composite25 (post) |
| 1 | BlockDataBuffer (`blockData`)、GlassAtlasBuffer (`glassAtlas`)、RainRoofBuffer (`rainRoof`) | `block_data.glsl`, `glass_atlas.glsl`, `rain_roof.glsl` | 98304 (テクスチャ色では 98368、雨の届く範囲が上のブロックでは 360512) | `LightDef lightDefs[256]`, `uvec4 shapes[200]`, `vec4 tints[128]` (0〜99 は透過色、100〜117 の x はガラスの反射コートの強さ), `uint shapeFaces[200]` (形が面全体をふさぐ向き), `uint albedo[4096]` (ブロックの平均の色), `uint albedoUp[4096]` (上向きの面の色), `uvec4 lightMasks[]` (光るブロックの面の光り方、128 光源 x 上・下・側面・前面の 512 個。後ろに反射体の面の凹凸・抜き、テクスチャごとに 57 個)。テクスチャ色ではレイアウトの末尾に別ブロックの `uint candidate[16]`。RAIN_WET_EXPOSURE_MODE 2 では 98368 から別ブロックの `uint columns[65536]` (カメラのブロック中心の 256² 列の、雨を遮るいちばん高いブロックの相対 y + 32768。0 は記録なし。雨の間だけ使う)。風を使うときは屋根の下から風上へボクセルをたどる | `BLOCK_DATA`: setup、テクスチャ色では begin が透過率を更新。`GLASS_ATLAS`: setup と shadow の頂点 (色の候補)。`RAIN_ROOF`: begin (クリア)、shadow_terrain の vsh (1 ブロックを覆う上向きの面を atomicMax)、gbuffers_terrain・水面・水たまりと水面の反射光が読む |
| 2 | GlobalLightsBuffer (`globalLights`) | `global_lights.glsl` | 295200 | `count/blockCount/entityCount/overflow`, `cullDistance/culled` + `cullHist[64]` (間引き距離と距離の分布), `LightInstance lights[8192]` (posRadius: ボクセル空間位置 + 到達半径, colorSize: 放射 + 光源半径), `lightPower[]` (揺らぎ前の放射の輝度、8192 個)。使うのは LIGHT_MAX_COUNT 個まで | `GLOBAL_LIGHTS`: setup, begin, deferred, deferred_a |
| 3 | LightBinsBuffer (`lightBins`) / LightBinsTilesBuffer (`lightBinsTiles`) / LightBinsGlassBuffer (`lightBinsGlass`) | `light_bins.glsl` | 既定 63460672 B。設定別の確保量は `shaders.properties` の `bufferObject.3` | `binCount[40960]`、`entityAcc[32768]` (エンティティ光源の蓄積表)、`reflectorNearBits[8192]` (8³ のビンの反射体・補間範囲の印)、`causticList` (セル数、容量超過、有効範囲、距離帯ごとの一覧)、別ブロックの `causticTiles[]` と `glassSprite[]` (リアルでは 21 枚の 16×16 の傾き・高さ・霜と、ベイク状態)、水面反射・出射の一覧、水の列、`binLights[]` の順。ビンは 8³ ブロック、1 ビン LIGHT_BIN_LIGHTS + 1 枠。キーは重要度 19 bit + 光源インデックス 13 bit。窓の外が有効なら `binLights[]` の後ろに光源表 (16384 組の key, data)、16³ / 32³ の 2 段のビン (各 33³ 個)、空のレイの高さ場を置く | `LIGHT_BINS`: setup, begin, deferred (反射体の印と一覧), deferred_a / deferred_b, deferred_c / deferred7 / deferred7_a / deferred8 / deferred9 / deferred9_a / deferred9_b (コースティクス), shadow_terrain の vsh (ガラスのスプライト、水たまりの上面、水の列), prepare4 (スプライトのベイク), gbuffers_water (ガラスの面), shadow_entities・shadow_block の gsh と gbuffers_entities・gbuffers_entities_translucent の vsh (蓄積表) |
| 4 | EntityTriangleBuffer (`entityTris`) | `entity_tris.glsl` | 889952 | `counts[4]`, `groupBounds`, `clusterBounds`, `giEntityColumns` (三角形・占有サブセルが近くにある受け面の 8³ 格子の印), 屈折専用の `refractDispatch` (バイト 70672), `refractBounds` と `refractColumns` (近傍・遠方の AABB と 2×4×2 ブロック単位の占有) + `EntityTriangle tris[]` (バイト 103520、屈折が無効でも同じ位置。16384 個。ボクセル空間の三角形 v0/e1/e2 + アルファマスク + テクスチャ x 頂点色の平均の色。色の bit 31 は GI 専用の遮蔽物) | `ENTITY_TRIS`: begin (クリア), shadow_entities・shadow_block の gsh, prepare1 (屈折用の dispatch・AABB・占有) |
| 5 | FireworkLightBuffer (`fireworkLight`) | `firework_light.glsl` | 80 | `posRadius` (花火の光の player 空間の位置, 広がりの半径。0 = 光っていない), `intensity` (放射強度), `acc[]` (光る粒の固定小数点の和 8 個: 数, 重み, 位置 x 重み, 色 x 重み), `sparkDraw` (バイト 64、xyz は火花の合成の間接 dispatch、w は前フレームに粒があったか) | `FIREWORK_LIGHT`: begin (光を決めて acc を空にする)、gbuffers_particles_translucent / 旧版の gbuffers_particles の vsh (acc に足す)。`FIREWORK_GLOW`: begin (引数をリセット)、gbuffers_particles_translucent の vsh (粒が来たら X を設定) |
| 5 | ZoomStarTiles (`zoomStarTiles`) | `zoom_star_tiles.glsl` | 6,553,680 (花火の 80 バイトを含む) | バイト 80 から、最大 256×256 区画。1 区画は件数 1 語と星 12 件の投影位置・対数の色付きの光 (1 件 2 語) | `deferred27` が書き、`deferred28` が拡大時だけ読む |
| 6 | AnalogSmearBuffer (`analogSmear`) | `analog_smear.glsl` | 131072 (ANALOG かつ ANALOG_SMEAR の時だけ確保) | `vec4 columns[]` (8192 列。rgb = colortex0 の列の平均 (露出前の線形。空でない画素は露出の後の明るさがしきい値を超えた分を灯りの倍率で増やしてから足す)、a 予備)。宣言は opt-in: 読むプログラム (composite27 の現像) は `SSBO_ANALOG_SMEAR_USE` を定義し、ANALOG と ANALOG_SMEAR の時だけブロックが入る | `ANALOG_SMEAR`: composite26 |
| 6 | RainFarBuffer (`rainFar`) | `rain_far.glsl` | 雨単独で 1024 | 半透明の合成が終わってから面の表の先頭を共用。灯りが届く球、光源の配列添字、光量を最大 30 件 (976 B)。面の表の後にある前フレームからの間接光には書かない | composite3_a が書き、composite4 が読む |
| 6 | WaterVoxelFaceBuffer (`waterVoxelFace`) | `surface_scratch.glsl` | 655360 (屈折 ON かつ方式 D)。ボクセルの反射のテクスチャ (`REFLECTION_VOXEL_TEXTURE` R、反射 3 以上) では 2R x R x 2R セル x 6 面 (R 16 で 1572864、32 で 12582912)。反射のテクスチャなしでガラスの光路追跡が有効な場合は R 16 と同サイズ | `uvec4 faces[]`。方式 D 単独ではカメラの下の 32 x 8 x 32 セル (上面・四側面)、反射またはガラスの光路追跡ではカメラを中心とした窓に、3 頂点のアトラス UV と色・スカイライトを持つ (各語の最上位 bit は頂点色の無い四角形の印。草ブロックの側面の地と色を掛ける重ねのうち地を選ぶ)。`begin` でクリアし、`shadow` の不透明地形 (反射またはガラスの光路追跡では切り抜きも) で記録、`composite2_c` で水とガラスの屈折先のテクスチャを読む。反射のテクスチャでは水中にいると窓を R/4 下げる (サイズ不変)。`composite` / `composite2_b` が画面外のボクセルの当たりの模様を読む (窓の外・単位面でない面は面の平均の色)。残りのパスでは不要なので CCD の縦スミアと共用 | `begin`, `shadow` |
| 6 | 面の間接光 (`waterVoxelFace` の末尾) | `lib/surface/offscreen_gi.glsl` | 面の表の直後に有効時だけ追加。軽量 294912、標準 98304 | 4096 バケツ。世界座標・面の向き・更新の進み具合とフレーム・既存の環境光からの線形照度差 (符号付き RGB と共通指数、露出倍率なし) を 1 件 16 B、次の更新要求と 16 回分を集める途中の平均を各 4 B で持つ。軽量だけその後にバケツあたり 3 行 48 B の補間用の値を置く。UV の表のクリアと CCD の書き込みの範囲外 | `composite2_c` が要求・読取、`deferred10_b` が消費・更新、`deferred14` が補間用の行を更新 |
| 7 | ShutterAccumBuffer (`shutterAccum`) | `shutter.glsl` | 画面比 16 バイト/画素 (`16 true 1.0 1.0`、1080p で 33.2 MB。SHUTTER の時だけ確保) | `vec4 accum[]` (画素ごと、添字 y x int(viewWidth) + x。rgb = 溜めた平均の色 (露出前の線形、fp32)、a = colortex0.a の平均)。宣言は opt-in (`SSBO_SHUTTER_USE`) | `SHUTTER`: composite21 |
| 8 | ShutterShownBuffer (`shutterShown`) / SurfaceLayersBuffer (`surfaceLayers`) | `shutter.glsl` / `surface_layers.glsl` | 画面比 8 バイト/画素 (SHUTTER かつ SHUTTER_MODE=1) + 4 バイト/画素 (RAY_BLOCK_REFLECTIONS>=2) + 4 バイト/画素 (FIREWORK_GLOW) + 4 バイト/画素 (RAY_TRANSLUCENT_BLOCK_REFRACTION_TRACE 無効) | 露光完了画像、透明な窓の深度・軸法線・ライトマップ、火花の深度・発光 RGB、ガラスの奥に隠れる水の深度・法線・スカイライトの順。設定で無効な領域は詰める。Iris 1.7 と Oculus の `bufferObject` の添字は 8 まで (最新の Iris は 12 まで) | composite21 (露光)、prepare3 / gbuffers_terrain / gbuffers_water (窓)、gbuffers_particles_translucent / composite20_a (火花)、prepare3 / gbuffers_water / composite1 / composite2_c / composite2 (水) |

方式 D の影パスは同じ面の枠を使い、海草・コンブ・サンゴ・シーピクルスではセルあたり 1 枠に UV 矩形と色・スカイライト、ハーフ・階段では向きごとに 1 枠に面内の頂点位置と UV を記録する。部分形状でも完全に塞ぐ面は単位面の形式のまま保持する。追加した形式は単位面の読者が無視するので、既存の枠数・確保量・クリア範囲は同じ。


SSBO 0 の `handReflection[2]` は `deferred_a` が手のアイテムの像の中心と光源 ID を置く。向きは `handReflectionBasis[2]` に先に組み立てる。`entityReflection` は `deferred` が登録できた近くの発光エンティティの重心と光源 ID を最大 24 個持ち、光源一覧と対応する印 (`entityReflectionBits`) を立てる。像に渡すのは印のある光源の鏡面だけ。`begin` が件数と印を消す。像の線形色と発光倍率は、それぞれ `handReflectionColor` と `entityReflectionColor` へ登録時に書き、反射レイの中で光源表を展開しない

方式 2 の水面の高さは SSBO3 に最大 4 MiB + 8 B を予約し、影パスと受け手が前フレームの同じ表を参照する。影マップの読む位置を足すときは、受け手を waterShadowPoint で影パスと同じ空間に移す
SSBO 3 の反射光は、824 語/面の基礎タイル (見出しと 16×16 / 4×4 の RGB。既定 512 面で 1.61 MiB) に加え、細かい段用に 4096 枚の 16×16 RGB ページとキーを確保する (+12,599,296 B、解像度を上げても同じ)。ページは受け面の枠・段・ページの座標で引く。細かい段の使われたページだけ次の begin で消す。枠不足ならその光子を同じ面の 16×16 へ積む。受け面の枠 `REFLECTOR_CAUSTIC_TILES` は独立で、増やしてもページ数は増えない

水面の反射光は同じ受け面の枠を使い、新たに取る枠の上限は半分。`waterReflectList` には水面の一覧と 8³ ブロックごとの印を別に持つ (最大 136,724 B)。`begin` で一覧と印を消し、`deferred` で水面のある範囲を記録し、`deferred9` でビンから光源を選んで水面の一覧を書く。フルブロックに届く近景・遠景を従来どおり先に選び、部分形状・葉にだけ届く水面は残りのセル予算を使う。二つの候補は距離帯ごとに同じ配列の両端に入れ、重なればフルブロック向けを残す。部分形状の受光キーはセル・面の向き・1/8 ブロック刻みの位置で区別し、フルブロックには追加分を積まない。凪の度合いはセルと近傍 4 列の屋根の有無で近似し、同じ波テクスチャを使って反射方向を毎フレーム求める。反射体と水面の距離 LOD は高精細の範囲、2 倍、4 倍の位置で段を下げ、境目の 4 ブロックは面積で正規化した二つの光子格子を混ぜる。受光枠もページも増やさない

水たまりの出射面の印 (4 bit/セル、0 はなし、ほかは材質の種類 + 1) と距離帯一覧 (合わせて 8,116 B) は `binLights[]` の細かいビン末尾の未使用領域を使う。`begin` で消し、影パスで上面を記録して `deferred7` で選ぶ。距離帯一覧の各要素の bit 21〜23 にその面の材質の種類を残す。`deferred7_a` は水面と同じ受光タイルと枠の上限を使い、水たまりの光子は粗い段と 16×16 の段に積む

`WATER_LAMP_CAUSTICS` は近景の水面だけに適用し、水の列の高さ・スカイライトを参照する。流水は隣の列との高低差から水面の傾きを求める。水中の点光源から、水面の波で屈折する光を足し、平らな水面で屈折する光を同じ符号付きタイルから引く。水面の反射と屈折は距離帯ごとのセル予算を別に持つ。屈折の一覧は水面の座標・手持ちフラグと、ビンから選んだ光源の枠を各 1 語に持つ (最大 49,252 B)。受光キーと点光源 RGB の 16×16 / 4×4 段はガラスの透過で使う枠と共用する。キーの上位 2 bit は積み込み済みの段で、受光側は空の段を読まない。水だけの構成では天体用 RGB を持たず、キー 1024 語と RGB 1024×816 語を使う。補正は不透明なブロックの面の拡散光に適用する

`WATER_LAMP_IN_CAUSTICS` は水の外から来る直接光だけに適用する。灯りの平面屈折の交点の周囲で波の傾きを 3 回読み、光束の面積変化を一次まで求める。設置・エンティティの光は `deferred1`、手持ちは `deferred30` の不透明面で評価する。手持ちは全画素で評価するため、曲率の小さい長い波の帯を省く。光子タイルは使わない。水の列は屈折・水中への集光・水中からの出射が共用し、どれかが有効なときに作る。灯りの屈折が無効なら、直進光の向き・吸収・遮蔽はそのままで波による強弱だけを掛ける

ガラスの反射光 (`REFLECTOR_GLASS_CAUSTIC_MODE`) は既定の 0 なら平面。ほかのモードでは透過と同じ高さの勾配から反射法線を求め、金属・鉱物と同じ一覧・光子パス・受け面に合流する。テクスチャの模様は透過と共通の表を使う。リアルでは `prepare4` がベイクする 21 枚分 (21,588 B)、ほかでは影の頂点が採取する 17 枚分 (17,476 B)。表がまだない材質、遮光ガラス、光子の範囲外は平面を保つ。板は柱・接続する腕の実形状の縦面を使う。透過の `TRANSLUCENT_BLOCK_CAUSTIC_MODE` とモードは独立で、凹凸の倍率・レンズの曲率は共通

ガラス透過の点光源も、対象セルから見て明るい `REFLECTOR_CAUSTIC_LIGHTS` 個の設置光源と、別枠の両手の光源を使う。天体と点光源は受け面のキーを共有するが、可視率と露出込みの符号付き面照度は別の RGB に積む (点光源の RGB に最大 +835,584 B)。点光源の補正は不透明面の拡散光に加え、近距離でも元の直接光と同じ減衰になるよう光子格子の投影の広がりを補正する。`REFLECTOR_CAUSTIC_LIGHTS=0` または `TRANSLUCENT_BLOCK_CAUSTIC_MODE=0` では点光源用の集光を省く。平面の天体光は `TRANSLUCENT_BLOCK_REFRACTION_MODE` が 1 以上ならガラスで、2 以上なら氷でも曲がる

ガラス・氷の透過の `TRANSLUCENT_BLOCK_CAUSTIC_RESOLUTION` は、受ける面 1 ブロックの一辺の最大マス数。16 は既存の 16×16 と 4×4 のタイルを使う。16 より上は足跡を 6 マス以内で積める段を選び、SSBO 3 の末尾に追加した 16×16 の符号付きページ (2048 枚、両光源用 RGB と面ごとの段の印を合わせて 12,595,200 B) を使う。ページ不足時は面内の足跡全体を既存の 16×16 タイルに積む。近くの平面の氷は 32 以上で光子が 4² から 8²、ガラスは 64 以上で 8² から 16² になる。円盤の角度と受光時の双一次補間はそのまま。水面を透過する点光源は既存のタイルへ積む

ガラスの反射コート (`GLASS_REFLECTANCE_PRESET`) は、入射面だけのフレネルを `k + (1 - k) F` に替える。`k` は直角の反射率から素のガラスの 4% を除いた強さで、ガラスと同色の板ガラスで共有する。`composite1` がガラスの `k` を `TEX_WATER_SUNVIS.a` に置き、合成側の表引きを減らす。灯りや GI の透過レイはセルを通過するたびに `1 - k` を掛ける。この倍率は透過色の a に区別できる負値で保持し、レイの中で別の表を読まない。合成パスの鏡面用のレイでは鏡だけを遮蔽物として加える。バニラのライトマップで補う光には効かない。100% の面は屈折と透過の光子を省き、反射だけを残す

SSBO の宣言は `//@include` の依存と設定で決まる。花火は照明を切っても火花の合成が有効なら SSBO 5 の間接 dispatch 引数を使う。SSBO 8 の火花層は照明ではなく `FIREWORK_GLOW` で確保する

```glsl
struct LightDef {
    vec4 color;   // rgb = 線形色 (最大成分 1), a = 明るさ倍率
    vec4 shape;   // xyz = ブロック内の発光中心, w = 光源半径 (半影用)
    vec4 params;  // x = レベル 15 時の到達半径 (LIGHT_FALLOFF_MODE 1 は明るさ 1 の時), y = フリッカー量, z = 既定レベル, w = 到達半径の下限 (方式 1)
    uvec4 info;   // x = LIGHT_FLAG_*, y = 遮蔽形状, zw = 予備
};
struct LightInstance {
    vec4 posRadius;  // xyz = ボクセル空間位置 (今フレーム), w = 到達半径
    vec4 colorSize;  // rgb = 放射 (色 x 明るさ x レベル/15 x BLOCKLIGHT_ILLUMINANCE x BLOCKLIGHT_BRIGHTNESS), a = 光源半径
};
```

---

## ID 設計

### block.properties (`mc_Entity.x` / `blockEntityId`)

| 帯 | 意味 | 例 |
|---|---|---|
| (未登録 = -1) | ボクセルでは 1 (完全な固体) として扱う | 石・土 |
| 10-19 | マテリアルのヒント付き固体 | 10 金属, 11 光沢石, 12 雪 |
| 20-35 | 彩釉テラコッタ (質感・遮蔽は 11 と同じ。反射率の設定 `ALBEDO_TERRACOTTA_STRENGTH` を掛けるために分けたもの。テラコッタは画素ごとではなく、ボクセルの色の表の平均の色から決めた倍率をブロック全体に掛け、余りを彩度で足す (`applyPatternAlbedo`。平均の最大成分は反射率の設定が有効な時だけ表の a に入る)) | 色の順は 210-225 と同じ。11 のボクセルの色は分ける前と同じく、これらを含めた平均 |
| 36-99 | 材質を分けた固体 | 黒曜石、氷塊・青氷、ネザライト、銅の格子・消灯した電球、反射光を出さない金床 |
| 100-129 | 光を遮らない植物・小物 | 100 草花, 101/102 背の高い植物の下/上, 103 葉, 104 つる, 105 作物, 106 小物 (レール・ボタン・看板・開いたドア…), 107 クモの巣, 108 スイレンの葉, 109 サトウキビ, 110 海草, 111 コンブ |
| 130-178 | 染めた小物 (質感・遮蔽・揺れは 106 と同じ。反射率の設定 `ALBEDO_*_STRENGTH` を種類ごとに掛けるために分けたもの) | 130-145 カーペット, 146-161 旗・壁の旗, 162 火の付いていないロウソク, 163-178 火の付いていない色付きのロウソク (色の順は 210-225 と同じ)。106 のボクセルの色は分ける前と同じく、これらを含めた平均 |
| 180-185 | 遮蔽しないサンゴの小面 | 180 十字のサンゴ、181 床のファン、182-185 壁のファン (北・東・南・西)。サンゴブロックは色の付いた固体のまま |
| 200-299 | 半透明 (透過色 index = id - 200) | 200 水, 201 氷, 202 ガラス, 203 ガラス板, 204 スライム, 205 ハチミツ, 206 遮光ガラス, 207 流れる水 (level 1-7。頂点で 200 に戻し、ボクセルの発光の欄に印 `VOXEL_WATER_FLOWING` だけ残す), 210-225 色付きガラス, 230-245 色付きガラス板 |
| 300-399 | 部分形状 (形状 index = id - 300) | 300/301 ハーフ下/上, 302-305 開いたドア・トラップドア (板の側 北・東・南・西), 307 背の低いブロック, 308/310-316 雪の層, 320-335 階段 (向き 4 x 外角 4 の形 x 下/上), 336-351 フェンス (閉じたフェンスゲートを含む) / 352-367 塀 / 368-383 鉄格子 (接続した向き 北 1 東 2 南 4 西 8 の和で 16 通り。柱 + 軸ごとの腕), 384-391 階段の内角 (下/上 x 欠けた象限), 392-395 閉じたドア (板の側) / 396-397 閉じたトラップドア (下/上)。形は 1 ブロックの 1/16 刻みの箱 4 個まで。面全体をふさぐ向きは floodfill が見る (shapeFaces) |
| 400-432 | 染めたブロックエンティティ (地形の面が無く、`blockEntityId` でだけ来る。Iris 1.7 / Oculus もブロックエンティティの ID は block.properties から引く。反射率の設定 `ALBEDO_*_STRENGTH` を掛けるために分けたもの。G バッファ (gbuffers_block) と RSM に掛ける。RSM は shadow_entities.fsh、shadow_entities の無い Iris 1.7 / Oculus では shadow_terrain.vsh (PROGRAM_SHADOW_FALLBACK) がブロックエンティティの間だけ対象の ID を blockId に渡し shadow_terrain.fsh で掛ける。1.21.1 と 26.1.2 のモデルは面を持たない (particle だけ) ので地形・ボクセルには来ない) | 400-415 ベッド (`ALBEDO_WOOL_STRENGTH`), 416 シュルカーボックス, 417-432 色付きのシュルカーボックス (`ALBEDO_DYED_STRENGTH`)。色の順は 210-225 と同じ |
| 433 | 水たまりを溜めない小物の描画用 ID | 木・石の感圧板、床置きのボタン、レバー、レッドストーンの粉、リピーター、コンパレーター、トリップワイヤーとフック。遮蔽と平均色は 106 を使う |
| 436-439 | 開いた木のトラップドアの描画用 ID | 板の側 北・東・南・西。遮蔽と平均色は 302-305 を使う |
| 440-499 | 反射する部分形状 (鉄格子は既存の 368-383 を使う) | 鉄・銅のドアとトラップドアは向き・開閉・半分などを状態に応じて分け、既存の遮蔽形状を参照。重量感圧板は押下状態を分ける |
| 1001-1255 | 光源 (光源インデックス = id - 1000) | 1001 たいまつ … 1062 トライアルスポナー |
| 1257-1895 | 光源の東・南・西と吊りランタン (id - 1000 の下位 8 bit が光源インデックス。吊りランタンは東向きの帯の未使用枠を使う) | かまど・燻製器・溶鉱炉 (点灯) 1305 / 1561 / 1817、ジャック・オ・ランタン 1267 / 1523 / 1779、吊りランタン 1261-1263 |
| 1900-1921 | 映り込みとたいまつの炎の位置に使う光源のモデルの向き (照明と平均色は元の光源番号) | エンドロッド 1900-1904、壁掛けのたいまつ・魂・レッドストーン・銅 1906-1921 (4 向きずつ) |
| 2000-4095 | 色の付いた固体 (遮蔽・マテリアルは未登録の固体と同じ)。上の帯に無いブロックを平均の色ごとにまとめたもの。ID ごとの種類 (コンクリート・羊毛・テラコッタ・その他) を `lib/ids/block_ids.glsl` の `blockColorKind` に持つ (反射率の設定用) | 羊毛・コンクリート・石・板材 (使用中は 2000-2351) |
| 元の ID + 4096 x 判定の番号 (1-5) | 一部だけ金属のブロック。下位 12bit が元の ID (ボクセル・光源・形はそのまま)、上が金属の画素を選ぶ判定 (`METAL_GATE_*`)。Iris の頂点の ID は符号付き 16bit なので 32767 以下 | 1 全体 (銅の鉄格子・鎖・ドア・避雷針・鉄のドア・鎖・鉄格子・感圧板), 2 灰色 (ホッパー・大釜), 3 青みの暗い画素 (ランタンの枠), 4 線路 (レール 4 種。灰色+明るい金、滑らかさ 0.7 (粗さ 0.3) で一定、F0 を持ち上げ、自動法線なし。雨では水たまりを溜めず、金属と枕木を濡らすだけ), 5 金 (鐘) |

- ボクセルには下位 12bit しか入らないので 4095 を超える ID は作らない
- ブロックの平均の色は `tools/gen_block_colors.py` がクライアント jar のテクスチャから `tools/block_colors.json` に書き (面積と不透明度で重み付けした線形の平均。草・葉・水は平原の色で代表)、`gen_block_properties.py` が 2000 番台の ID と `lib/ids/block_albedo.glsl` (ID ごとの色の定数表) を作る。setup.csh が SSBO1 `blockData.albedo[4096]` に展開し、実行時は `getBlockAlbedo(voxelId)` で引く (floodfill の照り返し、ボクセル RT の画面外の当たり)。上面の色が全体の平均と違うブロック (草ブロック・原木など) は json の `top` に上面だけの平均を持ち、`blockData.albedoUp[4096]` に展開してレイの当たりで `getBlockAlbedo(voxelId, faceNormal)` が上向きの面に使う (草ブロックの全面の平均は側面の土で茶色)。2000 番台以外の ID はその ID に載せたブロックの平均、未登録 (1) は線形 0.3 の灰色
- 表はバニラのテクスチャから作るので、リソースパックの色は反映されない。GI_BOUNCE_TEXTURE (既定 ON) では影パスの地形の頂点 (`voxelizeTerrainVertex`) が面のスプライトを 4x4 のマスのミップで読んだ平均 (アルファで重み付け、頂点色のバイオームの色、ALBEDO_*_STRENGTH を掛ける) を voxelBlockImg の上位 16 bit に書き、照り返しの色を引く所 (ボクセル RT の画面外の当たり、水の屈折先の当たり、floodfill の壁の照り返しと伝搬、発光ブロックの面の色、反射体の金属・鉱物の色) は `readVoxelAlbedo(voxelData, voxelId, faceNormal)` で読む。色の無いセル (OFF、透明な面、ボクセルの範囲外、セルの ID が違う) は表に戻す。1 セル 1 面なので、不透明の段は imageAtomicMax で上向きの面 (bit 31) を優先して面の描く順によらず同じ値にし (imageStore では面がフレームごとに入れ替わってちらつく)、違う向きの面は表の上面と側面の比で移す。半透明の段 (水・ガラス) は従来どおり上書き。反射体の模様の表 (`reflector_maps`) はテクスチャの画素ごとの凹凸が要り、アトラスは gbuffers と影パスでしか読めないのでバニラのまま。G バッファのテラコッタの倍率の基準 (`colorBlockMeanMax`) も表のまま
- ブロックの状態 (`lit=true`, `berries=true`, `waterlogged=true` 等) で光る状態だけを光源 ID に入れる。光らない状態は 106 等へ
- 正本は `tools/id_tables.py` (光源・エンティティ・反射体・ID の定数) と `tools/gen_block_properties.py` (光源・反射体以外のブロックの表)。block / item / entity.properties と、GLSL 側の定数 `lib/ids/{block,light,entity,reflector}_ids.glsl` を同じ表から生成する
- 反射体は `REFLECTORS` の行で材質・形・模様に使うテクスチャを指定する。新しいテクスチャは `gen_reflector_maps.py <client.jar>` で凹凸と抜きを採取する。平面探しと光子で同じ面の位置・幅・アルファを使い、光源ブロックは既存の発光 ID を変えない
- ランタンの枠・鎖・大釜・ホッパー・金床は、箱として扱うと誤った反射光が出るので反射体から外す。見た目のマテリアル分類と、周囲を照らす反射体の分類は別
- 状態フィルタは 1 プロパティ 1 値の完全一致 (Iris `BlockMaterialMapping.checkState`)。`charges=1,2,3,4` のようなカンマ区切りは何にも一致しないので、値ごとに別エントリに展開する (`state_values()`)
- `*.properties` は ASCII だけで書く。Iris は ISO-8859-1 で読み、Java の `\R` (U+0085 を含む) で行分割してから C プリプロセッサに通すため、UTF-8 の日本語はコメント行でも途中で割れて `Bad token` になり、そのファイルの前処理全体が失敗する (shaders.properties なら設定・イメージ・SSBO がすべて無視される)

### 光源インデックスと光源テーブル

| 帯 | 種類 | 対応する ID |
|---|---|---|
| 0 | 光らない | - |
| 1-127 | ブロック光源 | block / item の 1000 + index |
| 128-191 | アイテム専用光源 (溶岩バケツ・グロウストーンダスト・ブレイズロッド…) | item の 1000 + index |
| 192-255 | エンティティ光源 | entity の 5100 + (index - 192) |

データの流れ:

```
lib/light/light_table_data.glsl  lightDefStatic(index)   (tools/id_tables.py から生成, sRGB で記述)
lib/light/light_table.glsl       shapeStatic(i) / tintStatic(i)   (正本)
        | setup.csh が起動時に評価
        v
SSBO1 blockData.lightDefs[256] / shapes[128] / tints[128] / shapeFaces[128] / albedo[4096] / albedoUp[4096] (lib/ids/block_albedo.glsl から)
        / lightMasks[384] (lib/light/light_mask_data.glsl から。データのある光源に LIGHT_FLAG_EMISSION_MASK を立てる)
        | 実行時 (lib/light/block_data.glsl)
        v
getLightDef(index) -> lightEmission(d, level), lightRange(d, level), lightFalloff(dist, range)
```

- 色・明るさ・到達半径・光源サイズ・発光中心・フリッカー・フラグを 1 行で定義 (`tools/id_tables.py` の `LIGHTS`。`makeLight(...)` は `lib/light/light_def.glsl`)
- 実際の光源レベルは `at_midBlock.w` (Iris 1.7+, 状態込みの発光レベル: ロウソク本数・シーピクルス数・リスポーンアンカーの充填等) を優先し、0 ならテーブルの既定レベル
- 炎系の色は `BLOCKLIGHT_WARMTH` で中性 (sRGB 1.0, 0.86, 0.72) からバニラ寄りの暖色まで動かす。既定 0.6 (黒体で約 3100K。AgX が明るい面の彩度を落とすので見た目は 3500-4000K。0.5 以下ではたいまつの洞窟が中性すぎて炎の色に見えない)
- 新しい光源の追加 = `tools/id_tables.py` の `LIGHTS` に 1 行足して `uv run tools/gen_block_properties.py` (index の定数、ID、光源の表が生成される)
- 届く距離 (到達半径) の種類は `Light.reach` (`major` = 主要な光源、`minor` = 弱い・群生する光源。フラグ `LIGHT_FLAG_RANGE_MINOR`)。LIGHT_FALLOFF_MODE 1 では `makeLight` が種類ごとの上限 `LIGHT_RANGE_*_MAX` と下限 `LIGHT_RANGE_*_MIN` を `params.x` / `params.w` に入れ、`lightRange` = clamp(上限 x max(レベル/15, sqrt(明るさ x レベル/15)), 下限, 上限)、`lightFalloff` は 1 次 + 2 次の減衰 g から半径での値 g(R) を (距離/半径)^2 の重みで引き、(g - 引く量)^2 / g で半径で傾きごと 0 にする (窓を掛けない)。方式 0 はレベルに比例する半径と Karis の窓
- 画面に見える発光の明るさを種類ごとに設定で変える分類は、`Light.kind` (たいまつ・炎・ランタン・ビーコン。フラグ `LIGHT_FLAG_KIND_*`) と、ブロック全体が光る光源 (`LIGHT_FLAG_OCCLUDES`) = 光源ブロック。deferred30 (`opaque_shading.fsh`) が発光の画素の位置のボクセルから光源の表を引いて `EMISSION_*_BRIGHTNESS` を掛ける。ビームはマテリアル、手持ちは持っているアイテムの光源で分ける。溶岩は `LAVA_BRIGHTNESS`。`EMISSION_GLARE` が ON のときは発光の倍率を点の光源 4・面の光源 1.5 にして、白を超えた分を鏡面の白飛び分と同じ経路で TAA の外へ渡す

### item.properties (`heldItemId` / `heldItemId2` / `currentRenderedItemId`)

- 光るアイテムだけを登録: ブロックアイテム (たいまつ等) は block と同じ 1000 + index、アイテム専用は 1128-1137
- 手持ち: `heldItemId` -> `getItemLightIndex()` -> 光源テーブル。強さは `heldBlockLightValue` (0-15)。テーブルに無い発光アイテム (MOD) は中性の炎色
- ドロップ: アイテムエンティティ (entity 5003) を描く時の `currentRenderedItemId` で同じ表を引く
- 一部だけ金属のアイテム (道具・防具・インゴット・バケツ・ランタンなど): ID = 4096 x 金属の判定の番号 (4096 全体, 8192 灰色, 20480 金, 24576 銅, 28672 ネザライト, 32768 宝石)。ランタンのように光るアイテムは光源の ID + 4096 x 判定の番号で、`getItemLightIndex()` が判定の分を外して光源を引く。手に持つ・落ちた・額縁・アーマースタンドやモブが身に着けた防具は `currentRenderedItemId` が同じ表を引く
- ブロックのアイテム (鉄ブロック・ランタンなど) は、Iris が item.properties を見ずに block.properties の ID (既定の状態) を `currentRenderedItemId` に渡す。質感の推定は `itemEstimateMaterial()` がその ID から金属・光沢のブロックを選び、それ以外はブロックと同じ推定にする (落ちた・額縁のアイテム、手持ち、ブロックエンティティ)
- 表に無いアイテム・ブロックエンティティの ID は、エンティティの頂点属性では金属の判定の番号が範囲外になる大きな値で来る。`metalGateOfId()` は範囲外を 0 (金属なし) にする

### entity.properties (`entityId`)

| ID | エンティティ | 用途 |
|---|---|---|
| 5001 | minecraft:current_player (Iris 固定。Iris 1.8 未満と Oculus には無く、自分も 5002 の player で来る。`FX_SELF_BY_DISTANCE` が、player の ID と目の位置からの距離で自分を見分ける) | 手持ち光源の二重発光防止、自分専用の遮蔽ビット |
| 5002 | player | 他プレイヤー |
| 5003 | item | ドロップアイテム (光源化) |
| 5004 | item_frame, glow_item_frame | 中身を光源化しない |
| 5005-5007 | entity_shadow / name_tag / end_crystal_beam (Iris 固定) | 遮蔽・影から外す |
| 5008 | wither | 防壁の電気の渦を帯電クリーパーと同じ明るさで光らせる |
| 5009 | creaking | 目の層 (gbuffers_spidereyes。半透明の順で deferred の後に描かれる) を colortex4 へ加算して橙〜赤に光らせる。`CREAKING_EYE_BRIGHTNESS`。周りは照らさない |
| 5010-5012 | 肌 / 毛・羽 / 鱗・外皮 | モブの表面下散乱の強さを選ぶ。登録する種類は `tools/id_tables.py` |
| 5100-5115 | blaze, magma_cube, glow_squid, allay, end_crystal, experience_orb, spectral_arrow, fireball+small_fireball, dragon_fireball, tnt, creeper, firework_rocket, lightning_bolt, entity_flame (Iris 固定), shulker_bullet, tnt_minecart | 光源エンティティ |
| 5201-5208 | 金属の判定の番号 (1-8) + 5200 | 一部だけ金属のエンティティ (トロッコ・銅のゴーレム) |

光源エンティティの分類フラグ (LightDef.info.x) で個別スイッチを判定する:
`LIGHT_FLAG_CAT_ITEM` (ITEM_LIGHTS) / `CAT_PROJECTILE` (PROJECTILE_LIGHTS) / `CAT_BURNING` (BURNING_ENTITY_LIGHTS) / `CAT_GLOWING` (GLOWING_ENTITY_LIGHTS)。
TNT・クリーパーは `LIGHT_FLAG_ENTITY_FLASH` で `entityColor.a` (点滅) が強い時だけ光る。
208 `LIGHT_ENTITY_SWIRL` (帯電したクリーパー・ウィザーの防壁の電気の渦) はエンティティ ID を持たない (`Light.shader_only`)。ID では帯電が分からないので、shadow_entities がテクスチャ行列で渦の層を見分け、クリーパーかウィザーの三角形だけを登録する (`CHARGED_CREEPER_LIGHT`)。画面の渦の層は deferred の後に描かれ、登録に間に合わない。`LIGHT_FLAG_FLOOD_ONLY` なので floodfill の種だけになり、光源リスト (直接光の影のレイ) には入らない。

### マテリアル ID (G バッファ 8bit, `lib/ids/material_ids.glsl`)

0 空 / 1 地形 / 2 植物 / 3 葉 / 4 発光ブロック / 5 金属 / 6 光沢 / 7 雪 / 8 溶岩 / 9 水中植物 / 10 水 / 11 ガラス / 12 色付きガラス / 13 氷 / 14 スライム・ハチミツ / 15 ネザーポータル / 16 その他半透明 / 20 エンティティ / 21 プレイヤー / 22 ドロップアイテム / 23 発光エンティティ / 24 ブロックエンティティ / 25 ビーコンの光線 (予約。光線は composite19 が描くので G バッファには書かない) / 26 雷 / 27 金属・宝石の防具 (colortex5 だけ) / 28 表面下散乱を持つモブ / 30 手 / 31 光る物を持ったメインハンド / 32 光る物を持ったオフハンド / 40 パーティクル / 41 天候 / 42 バニラの雲 (予約。前方シェーディングなので G バッファには書かない) / 43 線など。
gbuffers で `blockIdToMaterial()` / `entityIdToMaterial()` (lib/ids/id_decode.glsl) により変換し、deferred 以降はマテリアル ID だけを見る。
植物の帯 (100-129) のうち 106 の小物 (ドア・トラップドア・看板・ボタン・線路など) は 1 地形 (面の法線と自動法線)。104 のつるは、軸に沿った面 (壁のツタ・スカルクの脈) だけ 3 葉にし、十字のつるは 2 植物 (法線を真上) のまま。ブロックエンティティ (24) は自動法線を付け、質感はブロックと同じ推定。

エンティティの表面下散乱 (`ENTITY_SSS`) はプレイヤーと登録したモブに掛ける。太陽の影マップは中心の 1 点から厚みを求め、アルベドと厚みに応じた色で減衰させる。設置光源は floodfill の表裏差で近似する。三人称のプレイヤーなど deferred の後に描くものにも同じ散乱を前方で足す。

一部だけ金属のもの (`AUTO_METAL_PARTS`): ID (ブロック・アイテム・エンティティ) に載せた判定の番号で、gbuffers が画素ごとにテクスチャの色から金属かを決める (`metalGatePixel`, lib/surface/material.glsl)。金属の画素は 5 金属ブロックと同じ質感 (アルベドを F0 に使い、明るい所ほど滑らか。置いたブロックの金属の部分 (金床・ランタン・鎖など) は鈍い面として滑らかさ 0.35-0.45、道具などのアイテムは 0.55-0.65)、宝石は光沢のある誘電体 (F0 0.17)。labPBR の `_s` があるテクスチャはその値が優先で、判定は `_s` が無い (推定の) ときだけ。暗い金属は F0 の輝度を持ち上げる (`metalReflectance`。暗いほど強く、ネザライトの赤紫は弱める)。装備 (防具・道具) は、地の色が明るい画素の F0 を鉄・金ブロックの反射率まで更に持ち上げる (`gearMetalReflectance`。暗い画素は持ち上げず模様の明暗に残す)。ブロックの金属は同名のアイテム (手持ち・ドロップ・額縁) にも同じ判定を付ける (`gen_block_properties.py` が `metal_blocks()` から item.properties を出す)。防具・馬鎧は半透明の前方シェーディング経路 (gbuffers_entities_translucent) で描かれ、G バッファの金属が使えないので、同じ判定で太陽 (金属ブロックと同じ円盤の上限と強さ)・手持ち光源・設置光源の鏡面を前方で足し、拡散はほとんど残さない (周りの照度をそのまま映す項は足さない。夜の装備が拡散の白い面になるため)。環境の映り込みは水・ガラスと同じ半透明の表面として受ける: colortex5 にマテリアル 27 と滑らかさ、colortex15 の rgb に重み (方向アルベド x 補償) を書き、composite.csh が反射 (SSR・ボクセル・空) を辿り、composite2 が 反射 x 重み を前方の色に足す。全体が金属の防具の滑らかさは金属ブロックと同じ範囲で、自動法線 (`lib/surface/generated_normal.glsl`、ブロックの半分の強さ) を付ける。

---

## ボクセル化

| 項目 | 方式 |
|---|---|
| 範囲 | カメラ追従の直方体。VOXEL_VOLUME 0-4 = 128x64x128 / 192x96x192 / 256x128x256 / 384x128x384 / 256x256x256 (立方体) ブロック。原点セル = `floor(camera) - VOXEL_HALF` (`lib/common/voxel_space.glsl`) |
| 解像度 | 地形: 1 ブロック = 1 セル (部分形状は形状テーブルの AABB で精度を補う, Shrimple 方式)。エンティティ: 1 セルを 2x2x2 サブセル (0.5 ブロック) のビットマスクで表す |
| 地形の更新 | shadow パスの頂点シェーダーで、`at_midBlock` からブロック中心を求めて `imageStore` (Photon / Shrimple 方式)。毎フレーム全量 (voxel イメージは毎フレームクリア)。`shadow.culling = reversed` + `voxelDistance` (= 水平半径) でカメラ周辺をカリングさせない |
| エンティティ | Iris 1.8 の `shadow_entities` / `shadow_block` のジオメトリシェーダーで三角形をサブセル間隔でサンプルし `imageAtomicOr` (閉じた箱は表面を埋めれば十分)。地形には GS を使わないので重くならない (shadow_entities の無い Iris では shadow.gsh で同じ処理をし、地形も GS を通る)。RV の「ラスタライザ流用」より単純で、エンティティ限定なのでコストが小さい |
| 自分 | `minecraft:current_player` は別ビット (8-15) にも書く。一人称の手持ち光源のレイは自分を無視し、設置光源のレイは自分で遮る。current_player が無い Iris 1.8 未満と Oculus では、player のうち、目の 0.8 ブロック下 (`SELF_BODY_CENTER_DROP`) から 1.6 ブロック以内 (`SELF_BODY_RADIUS`) のものを自分とする (近くの他のプレイヤーも自分に数える) |
| 揺れ | ボクセルは揺れ適用前の位置で書く (影マップは揺れ適用後) |
| 発光 | 地形の発光は voxelBlockImg の ID + 発光レベル。エンティティ光源は voxelEmitImg (atomicMax で重複排除) |
| ON/OFF | プレイヤー: LIGHT_PLAYER_OCCLUSION、他エンティティ・ブロックエンティティ: LIGHT_ENTITY_OCCLUSION。shadowEntities / shadowBlockEntities は shaders.properties で必要な時だけ ON |
| 前フレームとの対応 | セル c の前フレーム値は `c + getVoxelFrameOffset()` (floodfill・履歴の再投影に使う) |
| 窓の外のボクセル | VOXEL_LOD ON の時の VOXEL_FAR_RANGE 128〜2048 (`lib/light/voxel_far.glsl`)。細かい窓の外を、カメラ中心の水平の正方形 (半径 R) x ワールドの高さ (384) の 1 ブロック 1 bit で持つ (メモリ 128 / 192 / 256 / 384 / 512 で 3 / 6.75 / 12 / 27 / 48 MiB)。影パスの地形は描画距離 (最大 512) までしか来ないので、512 より上は 512 に丸める (`lib/settings/internal.glsl`、shaders.properties の大きさも同じ)。VOXEL_LOD OFF は R と VOXEL_RAY_LOD_MODE を 0 にする。bit は光を遮るブロック (`isVoxelLodOccluder`)。窓の外は地形の頂点が四角形に 1 回 `imageAtomicOr`、窓の中は細かい窓をそのまま読む。影パスの全周は voxelDistance = R (`lib/settings/internal.glsl`)。外の立方体 (shadowDistance) と描画距離より外は来ないので、届くのは 3 つの小さいほう。窓の外の設置光源の直接光と影 (光源の一覧とビンはブロックライトの節)、ボクセル GI (窓を出たレイ、窓の外の着色点) に使う。窓の外の floodfill は無く、間接光はバニラのライトマップ x FLOODFILL_STRENGTH。空のレイの粗い区間 (`traceVoxelSkyCoarse`) は 0 でない texel の中の bit を 1 ブロックのレイで辿る (texel 丸ごとで遮ると谷の底が 11% 暗かった)。その粗いセルの区切りは、窓の外の texel も細かい窓の LOD の印もワールドの格子にそろえ、歩いても遮る所が動かない (印は floodfill.csh が各軸 1 グループ多く dispatch して作り、窓の縁で印の texel が窓の外になる粗いセルは空) |
| 空のレイの先の高さ場 | `GI_SKY_HEIGHTFIELD` (`GI_SKY_HEIGHT`、`lib/light/sky_height.glsl`)。GI_RAY_SKY で VOXEL_FAR_RANGE > 0 の時、空のレイ (細かい・粗い区間) が GI_SKY_RAY_DISTANCE まで何にも当たらなければ、その先を列の高さ場で届く範囲の端まで 2D に辿り、列の上面より下を通れば空を遮る (ボクセル RT は a = 2 と同じで照り返しは返さない)。列は一番上の遮るブロックの上面で、その下は固体として扱う (張り出し・洞窟は暗い側)。deferred_b (`program/light/sky_height.csh`) が毎フレーム、窓の外のボクセルの texel (列ごとの一番上の bit) と細かい窓の列から作る。列の番号は窓の外の texel と同じくワールドの格子にそろえて巻き戻す。置き場所は SSBO 3 の窓の外のビンの後ろ (段 0〜3 は 16 bit x 2、段 4 は 1 uint、R 512 で 2.7 MiB)。段 1〜4 (2〜16 列の最大) は飛ばしだけに使い、遮りは段 0 で決める |
| レイの距離 LOD | VOXEL_RAY_LOD_MODE (`lib/light/voxel_lod.glsl`)。着色点のカメラからの距離の段 (NEAR / FAR) で、deferred1 の光源の影と gi_raw のボクセル GI だけを簡素にする。近い段は main と同じ関数をそのまま通す。遠い段はレイの本数を段ごとに VOXEL_RAY_LOD_RAY_SCALE で割り (追わない光源は追った光源の可視率で近似)、接触影を外す。1 = フル: 光源の影は同じ 1 ブロックの DDA をフラグだけ外して呼び、中の段 (NEAR〜FAR) はエンティティ、遠い段は形・色付けも見ない (2 つ目の DDA を inline するとレイの経路のレジスタが増えた)。ボクセル GI は本数だけ減らす。2 = LOD: 光源の影はフルと同じ (粗いセルでは窓を出た所で見える扱いになり、光源の届く距離より短いレイでは省ける歩数も小さい)。ボクセル GI だけ段 l (2^l ブロック) の子 8 個の「光を遮る」の印で粗く辿り、セルの段はレイの点のカメラからの距離で選ぶ。印は deferred (floodfill.csh) が細かい窓から作り、voxelEntityImg の bit 16-23 に書く。反射・水の屈折・鏡面の遮り・半透明の光は細かいまま |

レイの LOD と粗い段で守ること: 粗いセルは「子が 1 つでも遮れば遮る」(平均の被覆で遮ると 1 ブロックの壁から漏れる)。粗いセルではレイの両端 (最も粗いセル 1.5 個分) を段 1 で辿り、段 1 では両端のセルの bit を消す (粗いと着色点の床や光源の付いた壁で自分を遮る)。印や粗い段を影パスの頂点で毎回 atomic で書くと、それだけで極限が 2〜5 ms 重くなった (書く前に読んで立っている bit を省いても同じ)。窓の中は compute で作業グループごとに束ねて書く。voxelEntityImg の生の値を読む所は下位 16 bit をマスクする (`entityOccupancyForFlags`、final のデバッグ表示)。近い段の経路に 2 つ目の DDA を足すとレイの経路全体のレジスタが増えるので、遠い段は着色点ごとの分岐で別の関数かフラグの違いにする。窓の外のボクセルは 2・4 ブロックの粗いセルにしない (床をかすめて光源へ向かうレイが床の入ったセルを通り続けて暗くなる。1 bit の 1 ブロックなら細かい窓の 1/144)

---

## ブロックライト

### 全体の流れ

```
[begin]   SSBO2 カウンタ / SSBO3 ビンを 0 に
[shadow]  地形 -> voxelBlockImg (ID + 発光レベル + 面の色)
          エンティティ -> voxelEntityImg (占有), 光源エンティティ -> voxelEmitImg + SSBO2 (画面外も含む)
[gbuffers_entities.vsh]  画面内のエンティティ光源 -> voxelEmitImg + SSBO2 (同じセルは重複しない)
[deferred.csh]   floodfill 1 ステップ (6 近傍平均 x 減衰, 固体で止まる, 半透明で色付け)
                 発光ボクセル -> SSBO2 へ追加 (ブロック光源)
                 VOXEL_FAR_RANGE: 影パスの地形の頂点が窓の外の光源のブロックを位置の表 (SSBO3) に入れ、ここで同じ式で SSBO2 へ追加
[deferred_a.csh] SSBO2 の各光源 -> 到達球が重なるライトビン (8³, ワールド格子) へ重要度の降順で (atomicMax の鎖)
                 VOXEL_FAR_RANGE: 窓の外のビン (16³ と 32³ の段) にも。窓の外の着色点はそのビンを引き、影のレイは窓の外のボクセルで辿る
[deferred1.csh]  ピクセル (1/LIGHT_TRACE_RES) ごとに: 所属ビンの光源を重み (影なし照度の輝度 = 放射 x 減衰 x NdotL) で評価 ->
                 上位 LIGHT_TRACE_COUNT - 1 個を確定で、残りからリザーバサンプリングで選んだ 1 個を 1/確率 倍で DDA トレース
                 (LIGHT_TRACE_SPLIT: 光源が LIGHT_TRACE_COUNT より多いピクセルは、全体の 1/本数 以上の光源だけを確定で、残りの本数をくじで)
                 -> blockLightRawImg (影あり S) / blockLightAuxImg (影なし U)
[deferred2.fsh]  可視率 S/U を空間 (法線/深度エッジ停止) + 時間 (再投影 + 分散クリップ) でデノイズし、
                 フル解像度で求めたビン内全光源の影なし照度に掛ける -> colortex6
                 (GI_HIT_REUSE: colortex6.a に、近距離の放射を除いた照度の輝度の比。画面に映る GI の当たりが光源を数え直さずに使う)
[deferred30.fsh] gatherSurfaceLights で、直接光 colortex6 + floodfill x FLOODFILL_STRENGTH (+ 手持ち光源 + 鏡面) を集めて合成
```

### floodfill (間接光のベース)

- 手法: LPV 系の 6 近傍反復伝搬、ピンポン、1 フレーム 1 ステップ。カメラ移動はセルオフセットで追従
- 値は照度単位 (BLOCKLIGHT_ILLUMINANCE 倍済み)。R11F_G11F_B10F に直接格納 (HSV 圧縮は不要な精度)
- LIGHT_SHADOWS が OFF なら floodfill が全光量、ON なら間接光 (x FLOODFILL_STRENGTH)
- 壁の照り返し (BLOCKLIGHT_BOUNCE): 伝搬で隣の不透明セルを 0 の代わりに「自分の照度 x min(壁の平均の色 x BLOCKLIGHT_BOUNCE, 0.9)」として数える (1 面の反射率 < 1 なので発散しない。壁の向こうへは渡さない)。暗いセル (照度 1e-4 未満) は省く。LIGHT_SHADOWS ON では floodfill が控えめな重みで壁の色が見えないので、deferred30 の受け取り側でも法線に垂直な 4 方向 2 ブロック以内の壁の色 x 近さ x 形態係数 0.5 を着色点の照度に掛けて足す (`localWallBounce`)
- ボクセル体積の外は `voxelEdgeFade` でバニラのライトマップへ滑らかに戻す
- 改善の余地: 固体セルを避けた手動トリリニア (漏れ対策, Shrimple `LPV_VOXEL_TEST`)、部分形状の方向別透過

### 光源シャドウ (直接光)

- 光源総数の上限で遠い灯りが外れる場合は `floorCulledBlockLight` (`lib/light/blocklight.glsl`) が不透明面の照度をバニラのライトマップで補う。窓の外のボクセルと `LIGHT_SHADOWS`、`LIGHT_VANILLA_BLOCKLIGHT` が有効で、距離を使う間引き方式の時だけ。残る色付きの光と二重に数えないよう、間引きの境から不足分だけ足す
- 光源の選別: ワールド空間ライトビン (Shrimple の bin) + ピクセルごとの重み (影なし照度の輝度) による選択。RV のタイル別リスト + ビットニックソートより単純で、GI・VL・反射からも同じビンを引ける
- 上限を超えた時 (LIGHT_CULL_MODE 1/2, deferred_a.csh / deferred.csh): ビンの枠を「atomicMax で大きい方を残し小さい方を次の枠へ運ぶ」鎖にして、到着順に関係なく重要度 (2 = 揺らぎ前の放射 x ビンの箱までの距離減衰、1 = 近さ) の上位 LIGHT_BIN_LIGHTS 個を残す。最後の 1 枠に外れたうち最大のキーを持ち、重要度がその 1.15 倍までの光源を弱める。ビンはワールドの 8 ブロック格子にそろえる。総数 LIGHT_MAX_COUNT は前フレームの距離の分布から間引き距離を決め (2 = 光の届く球の縁までの距離)、1 フレームに 0.5 ブロック広げ / 2 ブロック縮める速さで動かし、手前 8 ブロックで弱める。0 は到着順 (atomicAdd の先着。毎フレーム入れ替わってちらつく)
- 選び方 (N = LIGHT_TRACE_COUNT, deferred1.csh): 上位 N-1 個は確定でトレースし、残り全部からリザーバサンプリングで 1 個を重みに比例して選び、1/確率 倍してトレースする。選ばれなかった光源も影付きで不偏に寄与する。N = 1 の時は上位 1 個だけをトレースし、残りの光源の照度にはその可視率 (輝度) を掛けて近似する。動くエンティティの着色点はくじを引かず、残りで一番明るい 1 個を決まった光源としてトレースし、それ以外はトレースした光源の可視率 (照度の輝度で重み付け) で近似する (エンティティは自分の速度を持たず、デノイズの履歴が体の別の場所の値になるので、くじの光源が毎フレーム変わると色の比が振れたまま混ざって斑点になる)
- 比の推定 (Heitz et al. 2018, `lib/light/light_select.glsl`): deferred1 が同じ光源選択で影あり S と影なし U を低解像度で求め、deferred2 が可視率 S/U だけを時空間フィルタして、フル解像度で求めたビン内全光源の影なし照度に掛ける。減衰・法線の細部はフル解像度のまま残り、ノイズのある可視率だけがぼける
- 遮蔽判定: Amanatides & Woo DDA (自前実装) で voxelBlock を辿り、部分形状は AABB テスト (LIGHT_SHAPE_TRACE)、半透明は透過色を乗算 (LIGHT_TRANSLUCENT_TINT)、エンティティはサブセルのビット (LIGHT_ENTITY_OCCLUSION / LIGHT_PLAYER_OCCLUSION)。光源側・着色点側のセルは判定しない
- 近距離の面の放射 (`lightBoxNearField`): ブロック全体が光る光源 (グロウストーン・シーランタンなど) の、見える面ごとの形態係数を足す。形態係数には箱からの距離の係数 (`lightBoxGain`。根元で弱く、離れるほど強く、1.75〜3.5 ブロックで 0 に戻る) を掛け、根元の分 (箱から 1.25 ブロックまで) は deferred2 が影なしで足し、離れた所の広がり (GI の多重反射の分。0.25〜1.25 ブロックで影なしから移る) は光源の影 (中心へのトレースとデノイズの可視率) を掛ける側 (deferred2 の `full`、`evalLightIrradiance`) に入れるので、壁の裏へは漏れない。飾りの鉱物ブロック (ラピスラズリ・エメラルド・ダイヤモンド・金・レッドストーン・アメジスト。`DECORATIVE_BLOCK_LIGHTS` が発光の方式で、`DECOR_*` が種類ごとの ON/OFF。既定はダイヤモンドと金が OFF。発光 (gbuffers_solid) と光源 (`getBlockLightIndex`) は同じ `isDecorGlowBlock` に従う) の光源は、根元ではブロック自身の色の明るさで光らせ、離れるほど光源の表の明るさへ戻す。deferred2 は根元の分と同じ形態係数から求め、トレースの重みと反射・エンティティは箱からの距離だけの簡易式で求める (光源ごとに形態係数を求めるとトレースのパスが重くなる)。`LIGHT_EMISSION_MASK_MODE` は面の光り方を選ぶ。0 は面全体が一様、1 は面ごとの光る範囲の四角 (テクスチャの暗い縁は光らず、接地面の境目が暗くなる)、2 は四角を 4x4 のマスに分けて内側の模様も反映する (箱から 0.75 ブロックまで。遠くは四角。向きのある光源は火が炉の口の奥にあるので四角のまま)。点灯したかまど・燻製器・溶鉱炉とジャック・オ・ランタンは前面だけが光り (光源が見えるのは炉の口と顔だけ。向きはブロック ID の向き `blockLightFacing`)、どのモードでも前面の面だけを、光る範囲の四角 (かまどは炉の火の部分) で数える。色は光源の表の色 (かまどは火の橙)。ブロックそのものの発光 (gbuffers_solid) も同じで、前面の火の部分 (彩度の高い画素と芯の白熱) だけが光る。ジャック・オ・ランタンの前面以外は、皮が中の火で透ける分だけ一様に淡く光る (`JACK_O_LANTERN_SHELL_EMISSION`)。floodfill も前面の面からだけ出す (前面以外の面は形のあるブロックの `shapeFaces` と同じにふさぐ。`lightCoveredFaces`)。光源のセルから 6 方向へ広げると、光源自身の横・上・裏の面が口の前と同じに照らされ、発光を前面だけにしても全体が光って見えた。確かめるときは 1 つだけ置いた光源の横・上の面を、`FLOODFILL_STRENGTH=0` の時と比べる。点灯したかまどの直接光 (影・鏡面・GI の当たり・水中の散乱) も片面の光源で、炉の口の面の中心のすぐ内側に置き、口の前の半空間だけを口の面の法線とのコサインで照らす (`lightEmissionGate`。印は光源の半径 `colorSize.a` の符号で、半径は `lightSourceSize` で読む)。ジャック・オ・ランタンの直接光は中心から全方向のまま (皮から淡く出る扱い)。光り方は SSBO1 `lightMasks` (光源 x 上・下・側面・前面) で、バニラのテクスチャの発光 (gbuffers_solid の `estimateEmission` と同じ式) から `tools/gen_block_colors.py` が `tools/light_masks.json` に測る。割合は光源の最も明るい面の光る部分を 1 とするので、縁の多い光源は全体の光も減る
- ランタン (通常・魂・銅) の光は、炎を側面へ投影して `lightMasks` の窓の範囲に入る分だけ数える (`lightEmissionGate`)。光源のセルは DDA の遮蔽判定から外れるので、蓋・台座と四隅の枠による遮りはここで扱う。近距離の放射と通常の距離減衰の両方に掛かり、`LIGHT_EMISSION_MASK_MODE` によらない。floodfill の種は側面から渡し、上下へ回り込む間接光は残す
- `LIGHT_LANTERN_DIFFUSION_STRENGTH` は設置したランタンの直射を 0.0（窓の形を投影）から 1.0（枠の影と蓋・台座の境目をぼかす）まで調整する。係数を二乗で変えるので低い値では影が残る。蓋・台座の真裏に直接光は出ない。既定 0.3、刻み 0.1。光線の本数や floodfill は変えない
- `LIGHT_TORCH_FLAME` (高+ 以上で ON) は設置したたいまつ (通常・魂・レッドストーン・銅) の光源を棒の先端の炎へ移す (床置きは真上、壁掛けは壁際の根元から 22.5 度傾いた棒の先。`torchFlamePosition`)。棒は光源のセルの中で DDA から外れるので、受光点から見た炎の円盤のうち棒に隠れる割合を `lightEmissionGate` で掛ける (棒の根元の近くは本影、離れると棒の幅と炎の比の半影)。印は負の半径 (`TORCH_SOURCE_RADIUS_MAX` 以下) で、壁掛けの傾きは炎の位置の壁の側への寄りから戻す。floodfill は変えない
- 光源フラグ `LIGHT_FLAG_FLOOD_ONLY` (ホタルの茂み): 光源リストに登録せず (点光源も影もなし)、floodfill の種だけにする。明るさは `FIREFLY_BUSH_BRIGHTNESS` で決める。ヒカリゴケは `GLOW_LICHEN_LIGHT` で光源にするか、`GLOW_LICHEN_BRIGHTNESS` で明るさを決める
- ID の無い発光ブロック (`GENERIC_LIGHT`、MOD など): ボクセルが BLOCK_SOLID (1) で発光 4bit が `GENERIC_LIGHT_MIN_LEVEL` (2) 以上のセルを、floodfill.csh の `lightIndex == LIGHT_NONE` の分岐が光源にする (`isGenericLightVoxel`)。表には載せず、`genericLightDef` が色 (`GENERIC_LIGHT_COLOR`)・明るさ (`GENERIC_LIGHT_BRIGHTNESS`)・点光源 (半径 0.3) の定義を組み、`lightEmission` / `lightRange` / `registerLight` をそのまま使う。レベル 10 以上は主要な光源、未満は弱い・群生する光源の届く距離。表にある ID (> 1) は上書きしない。見た目の発光は gbuffers_solid の頂点が同じ条件を `genericGlow` で渡し、MAT_EMISSIVE_BLOCK として明るい画素を光らせる (面全体が光る光源と同じ倍率)。登録済みの光源と同じく、GI の 2 次ヒットの発光には足さない (`isGenericLightVoxel`。直接光と floodfill が数えている)。検証用の `GENERIC_LIGHT_TEST` は shadow_terrain で登録済みの発光ブロック (溶岩を除く) を ID 1 としてボクセルに書く。デバッグ表示 10 (ボクセル断面) は汎用の光源を橙で出す
- 開いたアイブロッサム (光源 69) も floodfill の種だけ。発光テクスチャの橙の画素は全力、花びらは淡い橙に染めて弱く光らせ (gbuffers_solid)、光の強さと発光の明るさは `EYEBLOSSOM_BRIGHTNESS` (種類フラグ `LIGHT_FLAG_KIND_EYEBLOSSOM`)。閉じた花は植物のまま。開いた花は光源の ID だが揺れは植物と同じ。植木鉢の開いた花は光源 70 (揺らさず、鉢の高さより上の画素だけ光らせる)
- 半影: 光源半径 (LightDef.shape.w x LIGHT_SOURCE_SIZE) 内でターゲット点を時間的に揺らし (ブルーノイズ)、デノイズと TAA で均す。RV の SDF コーントレースは SDF 構築コストが大きいので採らない
- 接触影 (LIGHT_CONTACT_SHADOWS): ボクセルに入らない細部 (手・小さいエンティティ・草) を深度バッファのレイマーチで補う
- 低解像度 (LIGHT_TRACE_RES) + 時空間デノイズ (再投影 + 近傍の平均・分散によるクリップ + エッジ停止の空間フィルタ)。LIGHT_DENOISE=0 で最寄りの 1 サンプルのみ (フィルタなし)、1 で 2x2 + 時間、2 で 4x4 + 時間。動くエンティティは再投影が体の動きに追従しないので、履歴の混ぜる割合を上げ (0.35)、クリップの幅を狭める
- 鏡面 (LIGHT_SPECULAR): `getBlockLightSpecular()` が着色点のビンから照度の大きい順に最大 4 光源を `LightSample` の配列で surface に渡す (可視率は deferred2 の比を共通に掛ける。水・ガラスは光源ごとにトレースする)。代表 1 光源だと 2 光源の拡散が釣り合う線で照り返しが切れた。共通の比は光源全体の 1 つの値なので、それだけを光源ごとの照り返しに掛けると、見える光源がある所で壁の陰の光源も金属に映る (エメラルドが緑の四角で映った)。LIGHT_SPECULAR_OCCLUSION (既定 ON) では、金属・つやのある面 (知覚的ラフネス 0.4 まで、0.55 で 0。推定の地形は 0.68 以上で照り返しが暗く広いので対象外)・水たまりで、`getBlockLightSpecularOccluded()` が光源ごとにトレースして隠れた光源を消し、見える光源には比を掛けたままにする。比 0.9〜0.98 でトレースの結果を共通の比だけの結果へ混ぜて戻し、0.98 以上はトレースしない。本数は最大 LIGHT_SPECULAR_COUNT、歩数は光源までの距離 (LIGHT_TRACE_STEPS で止まる)。光源の中心へ 1 本で揺らさないので、見える / 隠れるの境は硬い影になる。一人称の手 (手持ちのブロック) も同じ経路で対象にする。手を外していた時は、手に持った鉄・金のブロックに壁の裏の光源が映った (手は体のボクセルの中だが、この遮りは自分 (TRACE_PLAYER) を使わないので辿れる。手・エンティティ・ドロップ・額縁は同じ deferred30 の `specOcclusion` で、植物だけ外す)。確かめ方は、金属の上から角の先の発光ブロックが直接見えない配置で映り込みが消えるか、壁の裏に光源ブロックのある部屋で手に鉄・金のブロックを持って光源の方を向き映らないか

### 手持ち光源

- 両手独立 (`oldHandLight = false`)。強さ = `heldBlockLightValue(2)`、色 = `heldItemId(2)` -> 光源テーブル
- 位置: 一人称は view 空間の固定オフセット (利き手で左右反転)、三人称は `playerBodyVector` / `relativeEyePosition` から構築 (Shrimple basic_hand 相当)
- 画素によらない値 (光源の定義から求める届く距離・放射・半径、揺らぎ、位置と壁の中なら目へ戻した位置) は deferred_a が毎フレーム 1 回求めて FrameData.handLights に置き、画素ごとの関数は `handLightAt` で読むだけ (呼ぶ所ごとに数百行の展開になっていたため)。今フレームのボクセルを読むので shadow の後の deferred_a で書き、読むのは deferred10 以降
- 影: HAND_LIGHT_RAYS = DDA (自分のビットは無視)、HAND_LIGHT_SS_SHADOWS = 深度バッファの短いレイ (手・武器・近くのモブ)。両方掛けると「壁 + エンティティ」の両方が遮る
- ピクセルごとの直接計算で floodfill には注入しない (二重加算防止)。フォグへの寄与は composite19.fsh が戻す前の手の位置 (`handLightAt` の handPos) から点光源の内散乱を視線に沿って解析積分して足す (影は無視。水中は水の吸収と散乱で弱まるので、角度を等分した数値積分にする)
- 受け渡し: `getHandLights(playerPos, geoNormal, dither, out mainHand, out offHand)` が `LightSample` を返す。設置光源のトレース (前方シェーディングの不透明物・半透明の面の鏡面) は surface の `gatherBlockTracedLights` (`lib/surface/surface_lights.glsl`) が、光源ごとの鏡面と前方シェーディングのビンの光源を 1 本のループで回し、ボクセルのトレースを 1 か所で呼ぶ (NVIDIA は関数を全部展開するので、トレースを呼ぶ所の数だけリンクが延びる)。手持ち光源は別 (`getHandLights`): フラグがエンティティの遮蔽を含むので同じループに混ぜると、設置光源のトレースの 1 ステップごとにエンティティの判定が実行時に残り、半透明のエンティティなどが遅くなった

### ドロップ・投擲・燃焼・発光エンティティ

- 判定: `resolveEntityLight(entityId, currentRenderedItemId, entityColor, out level)` (lib/light/entity_light.glsl)。自分と額縁は除外、個別スイッチはここで反映
- 登録: `injectEntityLight(playerPos, ...)` -> voxelEmitImg に `atomicMax` -> 最初の登録だけ SSBO2 へ追加。呼び出し元は gbuffers_entities.vsh (画面内, 4 頂点に 1 回) と shadow_entities.gsh (画面外, 三角形ごと)
- 以後はブロック光源と同じ経路 (floodfill へ注入 + ビン + トレース) なので、遮蔽も影も同じ品質で付く
- 燃えるエンティティは Iris の `entity_flame` が別ドローで来るのでそれを光源化
- ブロックエンティティの光源 (エンダーチェスト・コンジット・エンドゲートウェイ) は `blockEntityId` -> `getBlockLightIndex` で shadow_block.gsh と shadow_entities.gsh から登録する (Iris 1.11 は影のパスで shadow_block に回すのがエンドポータル・エンドゲートウェイだけで、チェスト型などは shadow_entities で描く)。shadow_entities では `blockEntityId` (0 / 1 以外) でブロックエンティティを見分け、影は `BLOCK_ENTITY_SHADOWS`、遮蔽は `LIGHT_ENTITY_OCCLUSION` に従わせる

### 花火 (光るパーティクル)

- 判定: バニラが自己発光の粒 (花火の火花と尾・エンドロッド・トーテム・発光イカの粒など) をライトマップ最大 (空と光源とも 240) で描くことを使う。粒の ID は無いので種類は分けない
- 見た目 (FIREWORK_GLOW、`lib/surface/particle_glow.glsl`): gbuffers_particles_translucent で照明の代わりに HDR の発光にする。四角を画面で 1.5 画素広げて明るさを面積の比で割り (遠くの粒が TAA で潰れない)、数画素の粒は丸い点で描く。遠いほど距離の平方根で明るくする。白を超えた分は composite2 が鏡面の白飛びと同じく TAA の外へ渡す。開いた瞬間の閃光 (ライトマップが周りのままの大きな粒) は 2.5 ブロックより大きい半透明の粒として見分けて柔らかく光らせる
- 光 (FIREWORK_LIGHT、`lib/light/firework_light.glsl`): 粒の頂点 (4 頂点に 1 回) が SSBO5 に位置と色を足し、次のフレームの begin が平均の位置・色と粒の数から点光源を 1 つ決める。deferred30 が空の見える面 (スカイライトで近似) の拡散に、composite19 が霧と煙の内散乱 (手持ち光源と同じ解析積分) に足す。到達距離が 100 ブロック近くあるので光源リスト・ビンには入れない
- 火花の透過と反射: 不透明な深度 (depthtex1) までの自己発光する半透明の粒を別の画面層に残す。鏡面は火花の画面層を読む (colortex4 のガラス・雨などと区別する)。直接見える火花は `composite20_a` が同じ層を読み、粒までのフォグとガラスより奥の粒だけに透過色・フレネルを掛ける。火花の層のクリアと合成は間接 dispatch で、粒のないフレームは実行しない。Minecraft がカリングした画面外の火花はシェーダーでは取得できない
- 追加効果: `FIREWORK_FAR_SHADOWS` は光源シャドウが有効なとき、細かい窓の外の受け面にも影を付ける。`CLOUD_FIREWORK_LIGHT` は deferred20 で雲の層ごとに散乱を近似する。両方とも全プリセットで既定 OFF

---

## 手法の選定

| 項目 | 方式 | モジュール |
|---|---|---|
| 太陽 / 月の影 | 歪み付き単一影マップ (`lib/common/shadow_space.glsl`) + PCSS (ブロッカー探索と PCF 分離) + スクリーンスペース接触影 + 色付き影 (shadowcolor0)。SHADOW_FILTER=0 でハード。歪みは SHADOW_DISTORT_MODE=1 で対数 (テクセルが中心からの距離に比例し、中心は同じ影の距離と解像度の 0.85 の歪みと同じ。`SHADOW_LOD` の時は影マップの真ん中の `SHADOW_LOD_MAP_SCALE` の幅だけを使い、その外 (影の正方形の角が描く細い輪を除く) は描かないので影パスのフラグメントが減る)、0 で 0.85 の歪み。`SHADOW_BACK_FACE_LOD` (既定 OFF) は影パスで光から見て裏を向いた不透明の面を描かない (Iris は影パスの裏面カリングを外していて、表の面が描かれない所の穴を裏の面が塞ぐ)。テクセルが 0.25 ブロック (`SHADOW_LOD_TEXEL`) を越える遠い画素は探索をやめ、PCF を 1/4 の点 (`SHADOW_LOD_SAMPLE_DIV`、`SHADOW_LOD` で切れる) にする。テクセルが 0.5 ブロック (`SHADOW_PROP_TEXEL`) を越える所の草・花・作物は影パスで描かない (`SHADOW_PROP_LOD`、shadow_terrain.vsh)。深さの範囲は 2 x 影の距離 + 512 まで広げる (384 までは 1280)。光芒が影マップを読むのは 512 まで | surface |
| 雲影 | prepare2 で 512² の雲影マップを作り `getCloudShadow()` で地形・VL に渡す。マップは雲の下面の面の座標に固定した環状のタイル (面上のテクセル番号を 512 で割った余りがテクセルの位置) で、カメラが動いても同じ点は同じテクセルに残るので履歴をそのまま積み重ねられ、窓の端で新しく窓に入る列だけが入れ替わる (カメラに合わせて窓ごと動かすと、歩くたびに影の縁が 1 テクセルずつ引きずられてちらつく)。読み取りは 4 点の手動補間 (`cloudShadowFetch`)。光源の大きさは、毎フレーム光源の形 (丸い円盤 / バニラの四角、`lib/common/celestial_shape.glsl`) の中の 1 つの向き (R4 列、全テクセル共通) で雲を辿り、その向きの光が雲影を受ける面から雲の下面を通る点まで面の上でずらして積み重ねる。受ける面の高さはテクセルごとに影マップの深度から取る (影マップは光の向きの正射影なので、面上の点から光の向きに下ろした線の上で最初に光を受ける面が 1 回の読みで分かる。影マップの外と何も無い所は海面の高さで、カメラがそれより低ければカメラの高さ)。カメラの高さで代えると、雲の下面より上から見下ろした地面ではずらしが 0 になり、太陽が見えていても影になる。履歴の混合で、光源の面積のうち雲に隠れていない割合になる (夕日の大きな四角の一部が見えていれば、その割合だけ日が当たる)。読む側の重さは変わらない | sky |
| 雲の中 (体積の層) | 体積の層 (低層・中層) の中では霧を掛けず、雲のマーチがカメラの手前を細かく歩く (`cloudStepsSetup`)。区間が 0 から始まる視線は、手前 `CLOUD_NEAR_LENGTH` (雲の品質で 128〜256 ブロック) を、歩数の `CLOUD_NEAR_SHARE` (品質で 0.15〜0.3) 以上 (手前の区間が視線に占める割合まで) で距離の平方根に沿って歩き、残りを等間隔で歩く。中の見通しも外から見た雲と同じ密度と光の積分で決まり、縁で薄く、芯で濃く、隙間は見通せる。`CLOUD_INTERIOR_VISIBILITY` は既定の 64 で倍率 1 で、小さいほど手前の雲の消散を 64 / 視程 倍にする (`cloudNearBoost`。カメラの周りの濃さで入れ、手前の区間の奥で 1 に戻す)。見通しは雲の濃さ (`CLOUD_LOW_DENSITY`) にも比例する。雲の履歴は、層の中では手前の区間の中ほどの距離で再投影する。prepare2 はカメラの周り 19 点 (中心・上下・水平の 2 つの輪。外側の輪の半径 12 ブロック) の平均の濃さを `skyParams[4].a` に書き、手前の消散の倍率と、画面の外の光源の見え具合 (フレア・光芒) に使う。ガラスの向こうの地形には、ガラスから奥の分の雲 (`cloudBackPart`) を translucent_composite が掛ける | sky |
| 雲の中の霧 (バニラの形) | バニラの形の板の中は一様な霧として fog_apply で掛ける (`CLOUD_INTERIOR_FOG`、`CLOUD_INTERIOR_VISIBILITY`、既定 64 ブロック、0 で無効)。霧の消散係数は 3 / 視程 x 濃さ / 0.25 (既定の濃さでその距離で 5% まで霞む) で、距離に比例して濃くなる。prepare2 の 1 スレッドが濃さ・雲のマーチと同じ光 (`cloudInscatter`) を求めて `skyParams[4]` `[5]` に書く。濃さは半径 8 ブロックの円盤 48 点 (`cloudInteriorSlabCover`) の平均の濃さ (縁の外 4 ブロックで 0.14、縁で 0.44、縁を 3 ブロック越えて 0.66、8 ブロック越えて 1) を、0.12〜0.8 の間で 2 乗して立ち上げる (頭・底の面から 3 ブロックまで滑らかに立ち上がる)。fog_apply は `exp(-濃さ x min(距離, 霧の長さ) x 消散係数)` (`cloudInteriorFog`)。霧の長さは板の上面・下面を抜けるまでの距離 (prepare2 が `skyParams[7]` に書くカメラから上面・下面までの高さ。真横に近い視線は視程の 2 倍で打ち切る)。雲のマーチが描く壁の消散を同じ円盤の濃さが 0.14〜0.55 の間 (縁の外 4 ブロックから縁を 1.5 ブロック越えるまで) に指数で弱め (倍率は prepare2 が `skyParams[7].z` に書く)、面から 3 ブロック内側では 0 にして、霧が視程どおりの消散を全部持つ。壁は縁の手前から透けて中の霧へつながり、縁で画面が白く閉じない。半透明 (ガラス) の向こうの背景には、ガラスから奥の面までの分を translucent_composite が先に掛け、ガラスまでの分は fog_apply が全体に掛ける。空の光は彩度を落として白灰にし、光源の光は `cloudInteriorPhase` で向きによる差を付ける。手の深度には掛けない | sky |
| AO | GTAO (AO_MODE=2), 軽量は SSAO | surface |
| GI | MINIMAL: なし、LITE〜MINIMAL_RT: RSM (shadowcolor0/1)、LITE_RT から上: ボクセル RT (SSGI はどのプリセットでも使わず、設定で選べる。light の `traceVoxelRay` + floodfill でヒット点を照らす。ボクセル体積の端では GI と空の環境光の置き換えを `GI_VOXEL_FADE` ブロックの幅で外の空の環境光へ `voxelEdgeFade` で溶かす) + SVGF 系デノイズ | surface |
| GI のエンティティ遮蔽 | `GI_ENTITY_OCCLUSION` は RSM の面光源・SSGI の画面の当たり・ボクセル RT の地形の当たり、空、反射光の拡散の照り返しのレイの最初の 4 ブロックを遮る。`LIGHT_ENTITY_OCCLUSION` / `LIGHT_PLAYER_OCCLUSION` と `LIGHT_OCCLUSION_MODE` に従う。近くのエンティティがない受け面は、影パスが SSBO 4 に付けた 8³ 格子の印 1 回の読みで省く。遮られたレイは地面や空の代用光を返さない。額縁は GI のレイだけで遮る。floodfill の伝搬、平面反射光の可視性、鏡面の映り込みはこの設定では変えない | surface / light |
| 空 / 大気 | Hillaire 2020 の 3 LUT (透過率・多重散乱・SkyView)。照度と空の SH を FrameData に書いて全パスで共有。薄明は SkyView を太陽が ±10 度の間 48 歩にし、成層圏のエアロゾル (20 km) で紫の光を出す。TWILIGHT_STRETCH は空の LUT と夜の度合いに使う太陽の高さだけ地平線より下を縮める (`atmoSkySunMu`)。ATMOSPHERE_MODE=0 は解析近似 | sky |
| 雲 | 3D 体積雲: Kappa の天気マップ事前計算 + 指数ライトマーチ + Nostalgia の 1 マーチ多重散乱近似 (位相の OD 依存非対称性) + チェッカーボード時間アップスケール。動き・雲の中の履歴 (CLOUD_MOTION、0 = 従来 / 1 = 自動 (既定) / 2 = 常に弱める): 雲は距離が 1 つに決まらず、履歴は単一の距離 D (層の入口から 3 割、層の中は手前の歩く長さの半分) で前フレームへ戻すので、カメラが動くと本当の距離 s との食い違いで 1 フレームあたり f_px x |移動の垂直成分| x |1/D - 1/s| 画素ずれ (`parallaxPx`)、重み w で混ぜ続けた履歴の平均のずれは eps (1 - w) / w 画素になる (雲の中は s が視程の 1/3 ほどで、歩きでも数画素)。1 は画素ごとに eps を求め、今フレームの重みの下限を eps / (G + eps) (G = 許す遅れの画素数、CLOUD_RES 1 は 1.5・2 は 3.0・4 は 4.0。近傍クランプが遅れを頭打ちにするので粗いほど多め。CLOUD_RES 2 以上は、補間の値の重みは巡回の実効の重みが eps / (G + eps) になるよう解き (`cloudBlend`)、近くのサンプルの重みは eps / (G + eps) を下限にする) に上げる (deferred21 の `cloudHistoryTrust`)。CLOUD_RES 2 以上は、今フレームの低解像度のサンプルを画素からの距離 d (画素) の重み 2^-d^2 で集め、CLOUD_BLEND_SAMPLE (0.25) x 重みの和で履歴に入れる (フル解像度の 3x3 のテントを時間に分けて積む形。計算した画素だけを 0.6 で入れ替えていた時は、画素ごとに 1 サンプルの値が巡回の間残り、静止していても画素単位の粒になった)。止まっている時は eps = 0 で従来と同じ。CLOUD_RES 2 以上は、層の中と層の入口が手前の歩く区間 (CLOUD_NEAR_LENGTH) の中の視線では上げない (雲の中は一様で従来でも残像が見えず、上げると低解像度のノイズが粒立つだけ)。CLOUD_RES 1 は上げる。近い雲までの距離は prepare2 が skyParams[1].zw に書く (z = 層までの高さ、w = 層の中の見積もり距離 (層の外は CLOUD_NEAR_LENGTH)。`cloudLayerGap`)。履歴は双線形でなく Catmull-Rom (`sampleCatmullRom4`。双線形は動くたびに分散 d (1 - d) のぼけが溜まる)。TAA は雲を無限遠で戻すので、雲の被覆 (colortex11.a) の画素の今フレームの重みを、同じ式 (D = 無限遠) で上限 TAA_CLOUD_ALPHA_MAX まで上げる (`taaCloudAlpha`、許す遅れは CLOUD_RES 1 が 1.0・2 が 3.0・4 が 4.0)。2 は履歴を使わず、TAA の重みを上限にする。0 は新しいコードがすべて外れる。2D 押し出し (CLOUDS=2) は平面の被覆を縦に伸ばし、断面を角の丸い箱にする (`cloud2dShoulder`)。既定は被覆 1.1・スケール 3.0。見上げた体積雲の底 (バニラの形の段は対象外): 地面の照り返しの日向分は光源方向の厚みの透過率で遮り (`groundSunShare`、雲の真下の地面は自分の影の中)、底の暗さは `CLOUD_BASE_SHADE_GAIN` 倍、底のちぎれの振れ幅は `CLOUD_BASE_RAGGED_GAIN` 倍、近い雲 (`cloudDetailLod` の細かい側) の縁の浸食には周期 `CLOUD_DETAIL_PERIOD / 9` のオクターブを `CLOUD_DETAIL_FINEST` の振れ幅で足す | sky |
| フォグ / VL | Chocapic13 の指数分布ステップ + 影マップ空間マーチ + 区間解析積分。景色の成分 (上端のある混合層のもや + 空中遠近) は内散乱を空の色から作り (遠景は同じ方位の地平線の空に収束、影の中は太陽の単散乱を引いて光芒)、描画距離 R の端で光学的深さが FOG_EDGE_DEPTH になる距離の写像 d (1 + (d / D)^2) で縮める。局所の成分 (霧の層・山の霧・地表の板) は縮めない。地表の板は地表の霧 (FOG_MIST) と雲海 (FOG_SEA) の 2 枚で、同じ関数 (`FogSheet`、`fogSheet*`) に値だけ違う束を渡す: 塊の被覆 (2D の値ノイズ、上端も塊ごとに上下) x 谷底ほど濃い高さの重み x 3D ノイズの浸食 (浸食のノイズは 1 歩に 1 回だけ読み、板で共有)。板の値は `fogMedium()` が時刻・天候・日替わり・バイオーム・設定から作り、`*_MODE` 1 (常に) は塊の芯の視程 V から σ = 3.912 / V。霧の層と山の霧 (雲底の少し下の帯) は同じ塊のノイズを雲量だけ変えて使う。板が 0 の時間帯 (晴れた昼) は歩ごとの仕事が増えない。霧の直射は太陽の方向へ霧を抜けるまでの光学的深さ (自己遮蔽、板の和) で減らし、空の光も上端までの深さで減らす (exp(-1.66 (1 - g) τ))。カメラの手前 FOG_NEAR_CLEAR ブロックは抜く (無いと朝夕に近い物が太陽の色の霧で覆われた)。霧の中で散らばる光は多重散乱のオクターブ近似 (FOG_MULTISCATTER 項、色は直達より白に寄せる)。霧と雲の中の露出の持ち上げ (FOG_INSIDE_EXPOSURE) は composite25 が露出の補正に足す。水面などの反射に映る景色には、反射面から映る先までの空中遠近と高さフォグも掛ける (反射の経路 `reflectionFogTerms`。全画素の composite2 は `REFLECTION_FOG_SKY_ONLY` で空中遠近ともやだけの軽い版 `reflectionFogTermsSky`。不透明の鏡面の映り込みには掛けない: composite2 で展開が花火の遮りのレイと重なるとローカルメモリが 56 -> 320 に増え全画素が遅くなる)。高さは FOG_HEIGHT_PRESET (`lib/sky/fog_template.glsl`)、成分の形と比は FOG_STYLE (`lib/sky/fog_styles.glsl`。全体の濃さは LOOK_FOG_DENSITY)、湿地・ジャングル・川辺は `fogSwamp` / `fogJungle` / `waterRiver` (カスタム uniform の smooth 9, 10, 8)、倍率は FOG_BIOME_*、日替わりは `lib/sky/climate.glsl` (湿度と快晴は雲と同じ種、雲海の日は別の種)。地平線の下の虚空は同じ式で仮想の地面まで積み、太陽から 30 度以上の方位では地平線の空の 1.05 倍まで。仮想の地面までの距離が描画距離を超えるほど地面の色 (雪原の白など) を捨てて、見下ろした角度の分だけ上の空 (海は水面の映り) へ溶かし (SKY_VOID_AERIAL_LENGTH)、高所から見下ろした虚空が空の青に溶ける。端 (距離 = 描画距離) では 0 で、地平線のすぐ下は地平線の空とほぼ同じなので地上の見え方は変わらない。DH 対応時は `fogRenderDistance()` を DH の描画距離にし、縮めずに景色の成分の濃さを FOG_EDGE_DEPTH / R まで下げる (下限は晴天 1.5e-4)、虚空は DH の描画距離の外だけ、VL の解析区間と画面空間の光芒は DH の深度も見る。floodfill を VL マーチで読んで光源周りのフォグを照らす (FOG_BLOCKLIGHT)。洞窟の光漏れ防止 (スカイライトに加え、prepare が影マップで求める目の位置の太陽の見え方を、影マップの範囲より遠い光芒と画面の外の太陽のフレアに掛ける。さらに、上のチャンクのメッシュが描かれず影マップに穴が空いても洞窟に太陽が射さないよう、面の太陽の可視率はスカイライト 0〜2 段、範囲内の光芒は目と視線の先の面のスカイライトの大きいほう 0〜3 段で上限をかける)。影マップに写らない遠い壁・山の裏では、画面空間の光芒 (VL_FAR) が画面の外へ出た点も端の画素の深度で判定して範囲内の点にも掛け、VL_FAR の無い構成 (VL なし・LOW) は composite25 が太陽の円盤の深度から求める「範囲より遠い地形に隠れている割合」を霧の太陽方向の光に掛ける。全面のブルーミーフォグは弱く。画面空間の光芒 (GODRAYS、`lib/sky/godrays.glsl`) は VL とは別に、空の画素 (深度 1、手を含まない) x 雲の透過率 x 光源からの角度の重みのマスクを、光源の画面の位置へ向かう放射状のぼかし (3 パスの入れ子で 1 パス N タップ、実効 N^3 タップ。colortex4 の左上の低解像度) でのばし、フォグの適用 (composite19) で光源の照度 x カメラの位置の霧の濃さの係数を掛けて足す。半透明は遮蔽にしない。画面の外のタップは 0、光源が画面の外へ出るほど弱め、外にある分には目の位置の太陽の見え方を掛ける。水中・溶岩・粉雪の中・ネザー・エンドでは足さない | sky |
| ビーコンの光線 | gbuffers_beaconbeam (`program/surface/beacon_beam.vsh`) はジオメトリを描かず (クリップ空間の外へ置く)、頂点ごとに光線の区間 (柱のブロックの xz、色、高さの最小・最大) を FrameData の表 (BEACON_BEAM_MAX 個、柱と色のハッシュを atomicCompSwap で前から詰める) に登録する。begin が毎フレーム空にする。composite19 (`lib/sky/beacon_beam.glsl`) が空気中と水中の視線ごとに、縦のガウスの円柱 (芯の半径 0.12、にじみの半径 1.5 ブロック) を視線の区間 (光線の高さの範囲 x 奥の不透明面まで) で erf の閉形式で積分して足す。遠くの芯は 1 画素の 0.75 倍まで光の量を保って太らせ、視線は TAA のジッターの分ずらす。明るさは (空気の散乱 + 光線の点のもや・霧・雨の消散係数) x 位相 (もやは fogPhaseHaze、霧と雨は fogPhaseDroplet。光は上へ進むので cos = -視線の y。見下ろした根元が白い塊にならないよう、横から見た値に対する位相の比は 4 倍、通る長さの 1 / sin は 10 倍まで) で、もや・霧・雨の分 (上限 4) はにじみ (EMISSION_BEACON_SCATTER_STRENGTH) にもなる。深度を書かないので、光線の見える点 (視線が軸に最も近づく点) までの雲 (`cloudFrontPart`)・空中遠近・高さフォグ (透過率を距離の比の冪)・手前の半透明 (colortex14 の `TEX_TRANSLUCENT_TRANSMISSION`) を光線だけに掛ける。水中では雲と空気のフォグの代わりに水の中の区間の吸収を掛ける。`composite1.csh` と `composite2_b` は反射面からの方向に光線の芯を積分する。光線自体は周囲を照らさない。カメラが軸から 0.4 ブロック以内 (光線の中) では芯を 0.05 倍まで弱め、画面全体が白くかすまない。露出の -0.85 乗で、昼は空に対して淡く、夜ははっきり見える。TAA は芯の写る画素を光線の見える点で再投影する (`lib/sky/beacon_beam_shape.glsl`。奥の面で読むと動いた時に履歴がずれて暗くちらつく)。区間が無いフレームは表の先頭を読むだけ。EMISSION_BEACON_SCATTER が OFF とネザー・エンドは一定の明るさの芯だけ | sky |
| 水 | 前方シェーディング + 波 (FFT の波テクスチャを大きさの違う層で重ねる。層は帯の中心の波長が画面で 3.8 画素から 1.5 画素になる間で薄めて粗さへ回し、遠景も画素に近い細かさまで波の列の明暗を描く。落とした後の法線の傾きが 5 層の傾きの RMS の WATER_FAR_SLOPE_KEEP 倍を下回る遠くでは、足りない分をその距離で描ける最も細かい層の振幅に足し (足した分は粗さから引く)、傾きの多くが短い層にある湖・川も遠くまで波の帯で映り込みが揺れる。いちばん長い層も画素より細かくなる先は、層 0 のタイルを 2.9 倍ずつ大きくした遠い層 (5 本、振幅は床の分だけ、層 0 の周期で動かす) が床を受け持ち、描ける最も細かい遠い層の 4 割を 1 つ長い層へ回して縮尺と向きの違う 2 本を重ねる (同じ模様が並ばない)。距離の判断 (層の振幅・粗さ・画素の中の傾きの揺れ・フレネルと空の均し・視差の段・鏡の映り込みの重み) は `waterLod` (`lib/common/water_lod.glsl`) の 1 か所で、水面の 1 画素の大きさから決める。法線で描く最短の層はワールドで固定 (最小の層、波長 0.32 ブロック) し、表面張力波の 2 層はどの距離でも粗さ (WATER_GLITTER では点) にする (その波が画素より大きい近くでは、粗さへ回す分散を 2 割に抑える)。WATER_GLITTER では太陽 (月) の照り返しの粗さに、長い波と短い波の高さと風の息の値ノイズから作る場所ごとのさざ波の強さのむら (対数正規、平均 1) を掛け、凪いだ所は波の面のまま白く光り、粗い所に点が集まる (波の形が画素より細かい中景は凪に下限を付ける)。点は理論の数のうち明るい側の一部だけを置いて置かない点の光を寄せ (総量は同じ)、1 つの点を、点を生んだ面の波の稜線 (鎖より長い波だけの高さの等高線。勾配の小さい所は画面の横) に沿って 2〜7 個並ぶ子と、子の間をつなぐ細い光の鎖にする (かすめ角では奥行きが縮むので画面の横に寝て、波を横から見た所だけ縦寄りの短い列になる。子の明るさ・大きさ・間隔・向き・光る時刻はばらつかせ、特に明るい点は 1 つのまま。点の量・鎖の長さ・1 つのままの割合は設定 WATER_GLITTER_DENSITY / WATER_GLITTER_LENGTH / WATER_GLITTER_SINGLE。月が光源の夜は点の量に WATER_GLITTER_NIGHT_DENSITY を掛け、暗い月の道を少ない明るい点に集める)。波の形が見える近くは点の詰まった所を波の形の白い面に、中景は点のまま残す。近づいても波の形は遠目のまま拡大されるだけで、近景は 3 次の補間で滑らかに引く。層はどれも同じ波テクスチャなので、2 つ隔てて向きの近い層が同じ形で入れ子にならないよう間の 2 層を鏡映する) + 視差。上面の太陽・灯りの照り返しは傾きの分布をガウス (Beckmann) にし、WATER_GLITTER の点と同じ分布にする (GGX の長い裾は遠くの水面一面に薄い光を残す)。上向きの水面の映り込み (物と空) は、画素より細かい波の傾きの分 (海は WATER_REFLECT_SCATTER 倍で既定 0.3。湖・川は WATER_LAKE_REFLECT_SCATTER / WATER_RIVER_REFLECT_SCATTER で既定 0 の鏡) だけ粗い反射の経路 (半分の解像度の VNDF の 1 本と時間の蓄積) で散らし、かすめ角では縦に伸ばす。散らしの小さい水面 (凪・近く) は composite1 のフル解像度の鏡のまま (境は重みで混ぜる)。波頭の透過光は太陽の側を低く見た時だけ。composite1 (`water_trace.fsh`) で屈折 (SS / レイトレース)・上向きの水面の太陽の可視率 (PCSS)・凪の水面の鏡面のフル解像度の SSR を求め、composite2 で吸収 (Jerlov 風)・反射・合成 (風・波の高さ・波頭の尖り・映り込みの散らし・水の色・吸収・濁りは海・湖・川ごとの設定で、カメラのバイオームの重み distantOcean / waterRiver で混ぜる。波のスペクトルは種類ごとに足し、ほかの値は prepare が混ぜて FrameData に置く)、コースティクスは影マップ参照。水の上から見た内散乱は、深さで弱まる水面の照度を屈折した視線に沿って解析積分する。水中の VL は指数分布のステップで、floodfill の照度にライトビンの光源の向きから求めた前方散乱の位相関数を掛ける (光源の周りのにじみ) | surface |
| 反射 | SSR (階層なし線形 + 二分探索。不透明の深度 depthtex1 に加え、deferred の後に colortex4 へ描かれる層 (旗の模様・看板の文字・プレイヤー・着た防具・ガラスなど半透明のブロック) にも depthtex0 で当て、その色を a で重ねる (`traceReflectionScreenRay`)。色付きガラスは透過色の表を奥に掛ける。水面は色を composite2 で決めるので層にしない。不透明だけを辿ると旗は白い下地だけ、マネキン・防具・ポータルの面は映らなかった。確かめ方: 水たまりの前に模様の旗・マネキン・防具立て・色付きガラスを並べ、低い視点で撮る) + ラフ反射 (時間蓄積)、SSR 失敗時はボクセル補完 (REFLECTIONS=3, light の `traceVoxelRay`。画面外の当たりは、カメラの周りの `REFLECTION_VOXEL_TEXTURE` の窓の単位面なら影パスが SSBO 6 に記録したアトラスの UV で模様を読み、その面のスカイライトで照らす。窓の外は面の平均の色。この設定が 0 の時だけ、面に沿ってずらした同じブロックの画面の色を借りる (両方を入れると composite.csh が最適化の打ち切りを越える))、最後は空 (`getSkyRadiance`)。`GI_RAY_SKY` の体積内では、映り込みを辿らない粗い誘電体の空の近似を、同じ面に届く GI の照度から換算した放射輝度で上限づける (`opaqueEnvSpecular`) | surface |
| ライトマップなしの空の光 | `GI_VANILLA_SKYLIGHT` OFF (`GI_RAY_SKY`、オーバーワールドで deferred10 が動く時)。環境光・空の遮り・GI の重み・洞窟の光漏れ防止からバニラのスカイライトを外し、空の光をボクセルのレイだけで決める (角を回り込む光が無い)。ボクセル RT は GI のレイが運ぶ空を GI_STRENGTH と別の合計にし、当たりの距離を `GI_SKY_RAY_DISTANCE` (既定 48) まで伸ばして照り返しが届く距離 (32) より遠い当たりは空を遮るだけにする (a = 2)。その先の区間は細かく辿らず、細かい窓は LOD の段 2 の印の 4 ブロックの立方体 (遮るものがあれば 2 ブロックの子まで)、窓の外は `voxelFarImg` の 1 texel (4x2x4) の「中に遮るブロックがある」で遮る (`traceVoxelSkyCoarse`、`GI_SKY_COARSE` が ON の時の `GI_SKY_RAY_COARSE`。OFF は細かく辿る。印は LOD でなくても floodfill.csh が段 2 だけ作る)。RSM・SSGI・GI なし (AO だけ) は空だけを見るボクセルのレイ (`voxelSkyIrradiance`、GI_SAMPLES の半分 (最低 1)、`traceVoxelSkyRay` で `VOXEL_FAR_RANGE` の窓の外も辿り、窓の外の着色点は `VOXEL_FAR_RAY_SCALE` で割る) を deferred10 に足し、見える割合を RSM と SSGI の絞りに使う。その重み (`giSkyVoxelWeight`) は、窓の外が無い時は縦の溶かす幅を 8 に縮める (空のレイは上へ抜けると本当に空が見えていることが多い)。deferred30 は体積の中で空の SH をレイの結果に置き換える (`L.giSky`)。体積の端と外、影マップの外の日向 (影の距離の外はボクセルも届かない)、手と前方シェーディング (水・ガラス・パーティクル)・反射の空・水の風の遮蔽・雨の判定は lm のまま。`LIGHT_VANILLA_BLOCKLIGHT` OFF は `blockLightmapFallback` を 0 にする (体積の外のブロックライトが無くなる)。方式の説明は `lib/surface/gi.glsl` の GI_RAY_SKY のコメント。ネザー・エンド、GI と AO が両方 0 の時は効かない。既定は OFF で、プロファイルは LOW だけ ON (LOW は GI と AO が 0 で効かず、OFF の空のレイが意味を持つのは deferred10 が動く MEDIUM 以上) | surface / light |
| 平面の反射光 | ガラス・氷とブロックライトの反射は平面の虚像。`deferred10_a` が受ける点から軸方向の鏡面 (ガラス板は中央から厚さの半分だけずれた縦面) へ辿り、太陽・月の向きまたは設置光源の位置を鏡映する。色付きガラス・部分形状・エンティティ (`REFLECTOR_ENTITY_SHADOWS`) の出射側の遮りは `traceVisibilityNear`。受ける点のビンに近くの反射体の印がなければ面を探さない。ブロックライトはビンの先頭 16 候補から選び、1 光源につき 6 方向・各最大 12 面を探す。`TEX_REFLECTOR_LIGHT` の拡散照度は受け面の余弦を経路ごとに掛けて足し、代表方向 (八面体 45x45) は `deferred30` の鏡面だけに使う。半解像度の芯は同じ受け面の標本を補間する。`REFLECTOR_REREFLECT` は天体が 2 枚の鏡面 (側面・上面) に当たる平面経路の最大寄与だけを足す | surface |
| 反射光のコースティクス | `REFLECTOR_PATTERN_MODE=1` の金属・鉱物と、`REFLECTOR_GLASS_CAUSTIC_MODE` が 0 でないガラスでは、太陽・月・End の平行光と、反射体のセルから見て明るい `REFLECTOR_CAUSTIC_LIGHTS` 個の設置光源 (ビンの先頭 8 個から選ぶ)・手持ち光源から光を積む (`deferred_c`)。点光源は光子ごとに入る向きを変え、面の中央と 4 隅から光源へのトレースで遮り (割れた面だけ光子ごと)、着いた所で平面の鏡像の距離の減衰にそろえる。平面の経路は光子が受け持つ光源と鏡の組だけを下げる。カメラから `REFLECTOR_CAUSTIC_RANGE` を越えた所では、距離 LOD で光子の密度と受光解像度を下げる。光路長はカメラ距離と独立した `REFLECTOR_DISTANCE`。近景と遠景は別々に `REFLECTOR_CAUSTIC_CELLS` に収まる距離帯を近い方から採用し、有効範囲と光路長の末端 4 ブロックは平面側と重みを分ける。基礎タイルの容量超過が起きた時だけフレーム全体を平面に戻す (`REFLECTOR_CAUSTIC_TILES` で調整)。個別の模様 OFF、対象外の面にも平面を残す。面ごとの光子を局所法線で反射させ、色付きの透過率とエンティティの遮りを着地と同じ DDA で調べる。受け面はフルブロックの軸面だけ。金属・鉱物に当たった光子は再反射 ON で上面も含めて平面として 1 回返す。隣の光子との広がりと天体の円盤幅 (`REFLECTOR_CAUSTIC_SUN_BLUR`) で光子の足跡を決め、面積で正規化して積む。広い足跡は 4x4 または 16x16、細いものは `REFLECTOR_CAUSTIC_RESOLUTION` までのページを使う。同一平面の露出した隣の面にも積める。`deferred30` はその場の面照度をフル解像度で拡散に使い、鏡面方向も隣のタイルと補間する。光子は固定した格子なので時間蓄積は不要。光芒は `composite_b` の平面の近似で、模様は連動しない | surface |
| 反射光の模様と照り返し | `tools/gen_reflector_maps.py` はバニラのテクスチャからラプラシアンのミップ (モード 0 の濃淡) と 16x16 の局所の傾き・明るさ (モード 1) を作り、`setup` が SSBO1 に展開する。鉄・銅は同じ表 (外周は丸く反り、内側は横縞)、鉱物と金は明るさの勾配で傾きを作る。拡散の照り返し (`REFLECTOR_BOUNCE`、既定 OFF) は `deferred10_a` の余弦分布のレイが当たった面のアルベドを掛け、GI の生値へ足す。平面の候補は光の強さと cos で選び、コースティクスは当たりの面のタイルを引く。細い帯にまれに当たる点のノイズを GI の履歴で平均する。照り返しと平面の再反射の上限は `REFLECTOR_BOUNCES`。GI と AO が両方 0 なら反射光は無効 | surface |
| 反射光の診断 | `DEBUG_VIEW=15` の不透明面は、反射体が緑ならリアル、橙なら距離やセル上限による平面 (中間色は混合)、青なら材質か設定が対象外、紫ならタイル容量超過。受け面では緑がコースティクス、赤が平面から来た反射光。反射体が緑でも、受け面までの光路、面の向き、遮蔽によって光子が届かないことはある。左上は候補セル数・有効範囲・タイル超過の順 | surface / post |
| 反射体のキラキラ | 金属 (MAT_METAL) と磨いた石・宝石 (MAT_GLOSSY) の面を 1/16 ブロックのセル (ワールドの整数座標の乱数) に分け、セルごとに法線を傾けてローブを狭める (`lib/surface/reflector_glint.glsl`、REFLECTOR_GLINT)。deferred30 の太陽・灯りの鏡面だけを差し替え、照り返しの平均は保つ。歩くとハーフベクトルが動き、光るセルが入れ替わる。セルが画素より細かい所 (0.5 -> 1.5 画素) では消す | surface |
| TAA | Halton(2,3) 16 フレームのジッター (`lib/common/jitter.glsl`) + YCoCg 近傍クランプ + Catmull-Rom 履歴 + トーンマップ空間での混合 (HDR フリッカー対策。鏡面の白飛び分 (SPECULAR_SPARKLE、`colortex0.a` = 1 + 割合で deferred30 / composite2 から渡る) だけは箱と本体の履歴から外し、ジッターを外した位置で双線形に集めて、線形のまま専用の短い履歴 colortex8 (混合率 静止 0.4 / 動き 0.7、箱の切り詰めなし。上だけ今フレームの 3x3 の白飛び分の最大で抑え、消えた照り返しの点を尾で残さない) で時間方向に積分してから足し、ブルームとレンズへ HDR のまま届ける。雨が標準なら写実の雪片も composite2 がこの割合に足す。写実の雨筋・跳ねと、写実の雨と併用する雪片は、背景の色と減衰に引きずられないよう `TEX_RAIN_RESOLVE` の独立した色と透過率で履歴を作った後に重ねる。TAA の後の `colortex0.a` は正 = 白飛び分の割合、負 = 溶岩の発光の割合) + 速度は colortex15 か深度再投影 (ビーコンの光線の芯は光線の見える点)。雲の画素は深度も速度も持たず無限遠で戻るので、CLOUD_MOTION の時は雲の被覆の分だけ混合率を上げる (`taaCloudAlpha`) | post |
| DoF | MIP-Bokeh (サンプル点で CoC を取り直す, 基本 30/50/75 点)、物理カメラ (FOV から焦点距離)、オートフォーカス (速め)、手の深度域では材質で手だけを除外、HDR 空間で実行。「ボケの量」で絞る時は、合焦面から離れた至近の前ボケを最大 3 倍 (半径は画面高の 21% まで) に広げる。大きな前ボケが届く所は輪郭の内外で同じ円盤を使い、64/96/144 点を上限にミップを粗くする。軸上色収差は鏡面の白飛び分 (TAA の後の `colortex0.a`) には掛けず、緑のボケ半径で集める (明るい点の中心が緑・周りが紫に割れない。final の倍率色収差も同じ)。縁の明るいボケ (LP_BOKEH_RIM / LP_SA_RIM) はボケ半径 1.5-4 px で効かせ始める (数 px の玉ボケが中心の暗い輪にならない) | post |
| モーションブラー | 速度ベクトルに沿ったサンプル。既定 ON | post |
| ブルーム | colortex0 のミップからタイル縮小 -> ぼかし -> final で合成。既定 0.5 (控えめ) | post |
| 露出 | ヒストグラム (FrameData.histogram) + 非対称の順応速度 (明るい方へ 3 倍速) + 範囲制限。屋外の夜の持ち上げは、月が照らす夜 (満ち欠け x 晴れ x 夜、水中でも同じ) の度合い `moonLit` で、傾き 0.4 -> 0.5 に強め、持ち上げに使う計測を平均 (35..92%) から画面の暗い側 (5..50%) へ寄せる。上限は月夜も 1.3 EV のまま (上げると月の照る暗い草原が灰色に浮いて霧っぽくなる)。新月・雨の夜は `moonLit` が 0 で、前と同じ平均・傾きのまま暗さを残す。EXPOSURE_MODE 1 (平均) は暗い側の計測が無く平均のままだが、傾きは `moonLit` で変わる。MODE 0 (マニュアル) は掛からない。持ち上げの量全体には `EXPOSURE_NIGHT_LIFT_STRENGTH` (既定 1、0 で持ち上げなし) を掛ける。灯りに照らされた所 (暗い側の測光より 5 EV 明るく、ライトマップのブロックライトが 0.5 以上の所。月の照り返しは数えない) の重みの割合が 0.2〜1.2% で、持ち上げを下支え (0.4 EV) まで外す (全測光)。測光の重み EXPOSURE_METERING_MODE: 評価 (既定。中央から緩やかに下げる重み + 夜の屋外で白を超える所を重みの 2% までに抑える、最大 1 EV) / 中央重点 (幅 1/3 の円の外を 1/20) / スポット (幅 1/9 の円) / 平均 / ハイライト重点 (上位 3〜0.5% が露出後 1.0 を超えない)。DR の補正 EXPOSURE_DR (既定 OFF): 上位 2% が 1.0 を超える分だけ最大 1 EV 暗く撮り、final が HDR モードと同じ局所の明るさのタイルで中間と暗い所を戻し、暗部を最大 1.5 EV 持ち上げる。EXPOSURE_RESPONSE_MODE 1 (VHS) / 2 (DV): 外れ値を除かない測光 (中央重点 / 平均) を曲線 0.7 で目標にし、絞り (開放 -1.5 EV) とゲイン (12 / 18 dB) で追う。VHS は 2 次の遅れのサーボ (ω 1.8 rad/s、減衰比 0.25)、DV は 1 次の遅れ。夜の持ち上げ・屋内の減光・測光の選択・DR は使わない。自動かどうかは `EXPOSURE_AUTO` (post_constants.glsl、MODE 1 か 2) だけで判定する。カメラのモード (`EXPOSURE_CAMERA`、MODE 3〜6) は F 値・SS・ISO から EV100 = log2(N^2/t) - log2(ISO/100) - 13 (EXPOSURE_CAMERA_EV_OFFSET) を出す。3 = M は設定のまま (EXPOSURE_ISO_AUTO_M で ISO だけ自動、ISO = 100 x 2^(設定の EV - 場面の EV') で露出補正が ISO に効く)。4 = P (Nikon D850 の線図: 折れ点 max(4 + 4 log2(N0/1.4), log2(N0^2 x 8)) までは開放、その先は SS と絞りに 1/2 段ずつ、f/32・1/8000〜30 秒で止める)、5 = A (F は設定、SS を自動)、6 = S (SS は設定、F を自動)。ISO オート (EXPOSURE_ISO_AUTO、既定 ON) は P・A では SS が低速限界 (自動 = 1/35mm 判換算の焦点距離) より遅くなる所から、S では絞りが開放に着いた所から ISO を上げる (下限 EXPOSURE_ISO、上限 EXPOSURE_ISO_AUTO_MAX)。P・A・S と M + ISO オートは `EXPOSURE_CAMERA_AE` で、測った明るさを中間グレーへ完全補正する (曲線・夜の持ち上げ・屋内の減光・VHS / DV・DR・MIN/MAX_EV は掛けない)。ただし現実の光の比の時は、場面のカメラ EV100 が 3 より暗い分の 0.3 倍だけ暗く撮り (ハイライト重点は除く)、ゲーム向けの曲線と同じく夜の野原や夜景を暗いまま残す。測光の重みは同じ選択 (評価は 35..92% の対数平均でカメラ EV 16 1/3 で止める、5 = 部分は幅 0.22 の円)、ヒストグラムの下限は -28 (現実の光の比の月夜も測る)、追従は EXPOSURE_CAMERA_SPEED_BRIGHT / DARK。決めた SS・F・ISO と限界の印は postParams[8] に置き、DoF・シャッター・ぶれ・アナログは前フレームの値を読む。EXPOSURE_INFO_MODE で上の中央に SS・F・ISO を出し、限界の値を点滅させる。レンズの前のフィルター (`CAMERA_FILTER_STOPS`): カメラのモードでは ND の段 + PL の 1.5 段を測光の入力から引き、写す EV へ足す (M は暗く写り、P・A・S は SS・F・ISO で打ち消す)。マニュアル (MODE 0) は PL の理想の 1 段だけ足す。PL の偏光の比は空 (`renderSky`) と誘電体の鏡面が `lib/common/polarizer.glsl` で掛ける | post |
| トーンマップ | AgX (多項式近似, 公知) を既定、AgX Punchy / ACES / Reinhard-Jodie / AgX Golden / PBR Neutral を選択式 (TONEMAP 0-5)。その前に HDR モード (LOCAL_TONEMAP、0〜20 の段で強さは段 x 0.05、既定 0 = OFF。0 か否かだけを #if で分け、強さは uniform の optLocalTonemapStrength、`lib/post/local_tonemap.glsl`): composite23 が colortex14 のフレアのタイルの右に 1/32 のタイル (rg = log2 輝度の平均と 2 乗の平均) を書き、composite24 がぼかす。final は画素自身をガイドにしたガイデッドフィルタで局所の明るさを求め (窓の分散が小さければ窓の平均、境目の大きな分散なら画素自身。境目の向こうを拾わないので縁に輪が出にくい)、画面の平均輝度へ 強さの割合で寄せる (上げは 2 EV、下げは 3 EV まで)。後段で彩度・コントラスト・ホワイトバランス・CAS・ビネット・8bit ディザ | post |
| レンズフレア | 太陽・月のレンズフレア。既定 ON (品質プロファイルでは変更しない)。光源の形は `lib/common/celestial_shape.glsl` の影を落とす天体の形 (丸い円盤の半径、SUN_MOON_STYLE=0 はバニラのテクスチャの明るい 8x8 の四角: 太陽の半幅 0.075、月 0.05、板は日周運動の回転軸に沿う) を tan 座標の 2 軸に写して使う。見え具合 (composite25) は形の中の 256 点 (バニラは四角の 16x16 の格子)。バニラの四角が一部だけ遮られている時は、見えている点の格子位置のモーメント (`postParams[3]`) から見えている部分の中心と広がりを求め、光源の位置と四角の大きさをその部分に合わせる (遮る物の上に四角全体の形のフレアを残さない)。ゴーストは composite25 が画素に依らない外接円と波長ごとの係数を求め、final は全体の矩形内でだけ光路を調べる。ゴーストの縁は縁の向きの光源の幅 (支持関数) でぼかし、バニラの四角ではグレア・汚れを四角で畳み込んだ式 (長方形の立体角の閉じた式)、光条は四角の一番近い点から引いて四角で畳み込んだ明るさへ割り戻す。バニラのテクスチャは明るい四角だけを光源にし、周りの淡い光 (ゲームの描き方の暈) は放射にしない (`sun_moon.fsh`) | post |
| 点像の芯と裾 | 白を超えた鏡面の点 (1 画素ほど) をレンズの点光源に見せる。芯: final が colortex8 (白飛び分、DoF の前の線形) の一部 (`POINT_CORE_SHARE`) をガウス (`POINT_CORE_SIGMA` px) で配る (双線形 5x5 の読みで 9x9 の重み。2 px で切ると明るい点の周りに縁の立った四角い光が出る)。芯と裾の大きさは LENS_POINT_SPREAD_SIZE の 4 段 (小・中・大・特大。既定は大で、芯 40% / sigma 1.1 px、裾 0.40)。白をわずかに超えた点は 1-2 px のまま、白を大きく超えた点ほど芯の周りまで白く飛び、裾も合わせて明るい点ほど大きな光の塊になる。裾: ミップ 1〜4 段を B スプラインで読み、同じエネルギーずつ芯から周りへ配る (裾は r^-2、総量は変えない)。配る割合は `POINT_SPREAD_BASE + POINT_SPREAD_PER_GLARE x LP_VEILING_GLARE` (散乱の強いレンズほど大きい) に LENS_POINT_SPREAD_STRENGTH (既定 1.5) を掛ける。配る割合の和は 1 まで (強さで先に裾を増やし、芯は残り)。球面収差・ブルーム・ヘイズの mix の前に掛ける。DoF・モーションブラー・色収差の後の像には同じだけの白飛び分が残らないことがあるので、中心から引くのは TAA の出した白飛び分の外の色 (colortex13) を超えて残っている分まで (引きすぎると点の中心が黒・緑・紫に抜ける)。芯と裾は DoF のボケ半径 2 px で消える (ボケた点は玉ボケに任せる)。ミップは final の `colortex8MipmapEnabled` で作る。近くに白飛び分が無い画素は最粗に近い段 1 回で打ち切る。光条は別 (ブルームの帯域) | post |
| レンズプリセット | LENS_PRESET 0 はカスタム (LENS_C_*)、1 は現代の単焦点 (既定)、2-6 は推定値の味付け、7-18 は特許の処方から計算した値 (ゴースト表 `tools/gen_lens_ghosts.py`、歪曲 K1-K3、魚眼の写像、周辺光量と像面の焦点ずれの 9 点の表、STF のアポダイゼーション `LENS_APODIZATION_BETA` (composite22 のボケのサンプルに瞳の透過率を掛ける)、FA 28 Soft と Canon 50/0.95 の球面収差のハロー `LENS_SOFT_HALO_TABLE` (final で F 値ごとの半径に合うブルームのタイルを混ぜる))。新しいレンズは後ろに足し、既存の番号は変えない。歪曲と魚眼は TAA・DoF・ブルームの後、final の最初で出力 -> 元画像へ再投影し (`lensProjectUv`)、魚眼と歪曲の強い時 (LENS_WARP_IN_TAA の自動) は TAA (composite20) の中で出力の画面を組み立ててジッターで中央の細かさを戻す (以降の colortex0・colortex13・ブルームは出力の座標になり、深度・G バッファ・速度だけ `postSourceUv` で元画像の位置を読む)。太陽・月のフレアは光源を出力側へ写して (`lensForwardUv`) 出力の座標で描く。直線写像で歪曲 0 のプリセットでは再投影は定数畳み込みで消える | post |
| ルックのプリセット | LOOK_PRESET 0 はカスタム (LOOK_C_*)、1 はナチュラル (明部の伸びだけ 1.1 で、ほかの基準値は掛ける値が 1・足す値が 0)、2 はビビッド (既定)、3 デイライト、4 夏の青空、5 ゴールデンアワー、6 ティール & オレンジ、7 ブリーチバイパス、8 クロスプロセス、9 ゲーム。3 以降は色と階調の多くをグレーディングの基準 LKG_* で作る。`lib/common/look_presets.glsl` の `#if` で基準値 LK_* を差し替え (Iris の profile は品質のプロファイルの 1 組しか持てないため)、既存の設定 (SATURATION, CONTRAST, EXPOSURE_BIAS, BLOOM_STRENGTH, BLOOM_FOG, GI_SKY_OCCLUSION, SKY_AMBIENT_SATURATION, FOG_DENSITY) は LK_* に掛ける (露出は足す)。効く所: 空の環境光の強さ (SH 全体。霧・粗い反射・フレアの判定では戻す)、日向の暖かさ (prepare の太陽の直達光だけ)、照り返しの強さと彩度 (GI のレイが当たった面だけ、`giBounceGrade`。多重反射の履歴は強さで割る)、明部の伸び (final、中間グレーより上の log2 の傾き)、暗部の持ち上げ (AgX の出力の復号を 2.2 乗から sRGB の曲線へ)、ブルームの広がりと晴れのブルーミーフォグ | 全モジュール |
| 雲の形のプリセット | CLOUD_STYLE 0 はカスタム (CLOUD_S_*)、1 は Ray (既定)、2 Bliss 風、3 バニラの形、4 現実に忠実、5 綿あめ、6 入道雲、7 まばらな晴天積雲、8 層積雲の曇り。`lib/sky/cloud_styles.glsl` の `#if` で基準値 CS_* (晴天の層ごとの雲量、低層の大きさ・背丈・対流・雲種・晴れ間・こぶ・浸食・雲底・断片雲・もや・縁・濃さ・芯、こぶの陰・銀の縁・powder・日光・多重散乱・空の光・雲底の暗さ) を差し替え、既存の CLOUD_* の設定は CS_* に掛ける。雲量・濃さ・光の値は雨天度で Ray の値へ戻り、雨は全天の雨雲へ移る (雨雲・雷雨はバニラの形を除いてどのスタイルもほぼ同じ。大きさ・こぶなど形の定数は雨雲にも効く)。バニラの形は雨雲へ作り替えず、板の形のまま、雨の強さ (`cloudRainAmount`) に応じて模様の外のマスをマスごとのハッシュの順に埋め、空をほとんど覆う (マクロ CLOUD_RAIN_KEEPS_SHAPE、`VANILLA_CLOUD_RAIN_COVER` 0.95。雷雨も雨と同じ)。この雨天度は、雲の光 (曇天の色・拡散・直達光の減衰) と濃さの倍率、雲の向こうの空を雨雲の層の灰色にする置き換え (雲の隙間から青空や太陽が見えない。カメラが雲の層の上端より上にいる間は掛けず、空の曇天も外して普通の空にする (`cloudRainBelowDeck`)。水面などの反射の空も同じ灰色にそろえ、太陽の円盤の鏡像は隠す。空中遠近で雲の上に戻す色も同じ灰色にして、描く距離の端で天井が向こうの空へ継ぎ目なく溶ける)、雲影マップ全域の太陽の遮りに効かせる。視線の濃さを上げたスタイルは、光源・真上方向の光学的深さを芯の実測の消散係数で頭打ちにする (CLOUD_STYLE_LIGHT_SIGMA_RATIO)。バニラの形 (CLOUD_STYLE=3 と、カスタムの形がバニラの形のとき。マクロ CLOUD_VANILLA_SHAPE) は、バニラの雲のテクスチャ (clouds.png。リソースパックのものに従う) を customTexture の vanillaCloudTex で読み、Iris の `cloudHeight` (下面の高さ) と `cloudTime` (流れ) でバニラと同じ高さ・模様・流れの向きで、バニラの 12 ブロックの 2 倍 (`VANILLA_CLOUD_CELL_SCALE`、24 ブロック) の格子に置く、板の体積雲 (`lib/sky/cloud_vanilla.glsl`、マーチは `cloudMarchVanilla`)。雲は模様のマスごとの同じ厚みの柱 (板雲) で、面はすべて軸に平行 (曲面・形のノイズを持たず、辺と角だけ `VANILLA_CLOUD_CORNER_RADIUS` (3 ブロック) で丸める。0 で四角いまま)。厚みは `CLOUD_VANILLA_THICKNESS` (既定 16 ブロック。格子を大きくしても絶対値のまま) でどのマスも同じ。柱の表 (`cloudWeatherImg`) は prepare2 が毎フレーム作る (マスの有無と空の区画の印。雨の埋まり方も入る)。表に出ている面 (隣のマスが雲でない側面・頭・底) から 2 ブロック (底は 1.8 ブロック) だけ密度を下げて縁を透かし (形は変えない。柔らかさは画素の大きさの 1.5 倍より細かくせず、側面は遠くほど画素の 4.5 倍まで広げる)、視線の消散は `VANILLA_CLOUD_OPACITY` 倍にする。マーチは表の 4x4 マスの区画が空なら区画の箱を、空のマスや頭より上ならマスの箱を DDA で飛ばし、柱の近くだけ細かく歩く。光源方向は光の向きへ表のマスを 1 つずつ渡り、柱の頭より下を通る長さを `VANILLA_CLOUD_LIGHT_REACH` ブロックまで足し (直方体なので長さは厳密。点で読むと影の境目がぎざぎざになる)、真上は柱の頭までの長さの解析値。日向の光には柱の頭の近くだけ緩いむら (`VANILLA_CLOUD_TOP_MOTTLE`) をかけ、上から見た上面に柔らかい明暗を付ける。カメラが柱の縁に近づく間 (縁の外 4 ブロックから) と中にいるときは、視線の消散を `skyParams[7].z` の倍率へ弱める (面から内側へ `VANILLA_CLOUD_INSIDE_DEPTH` (3 ブロック) 入るまでに 0。中の見通しは雲の中の霧が決めるので、縁で壁の消散が白く閉じない。どの段でも同じ)。陰と内散乱の濃さは既定の濃さで頭打ちにする (濃さを上げても底が暗くならない)。底は空の光の青みを抜いた灰白色にして (`VANILLA_CLOUD_SKY_SATURATION`・`VANILLA_CLOUD_BASE_SHADE`)、底は一様な厚みの板の底。雨雲の層の中 (`cloudRainBelowDeck` が 1) では板と雲の中の霧の光を曇天の暗さへ寄せ (`VANILLA_CLOUD_RAIN_SUN` `VANILLA_CLOUD_RAIN_AMBIENT`)、底の暗さを無くして (`VANILLA_CLOUD_RAIN_BASE`。層の中から見下ろす底が霧や地形より暗い影にならないように)、柱の明るさには雲の向こうの曇天の灰色の一定の割合を下限にし (`VANILLA_CLOUD_RAIN_FLOOR` 0.9。雨で空を覆う板が、隙間の曇天の灰色と同じ明るさになる。雷雨も雨と同じ曇天の暗さにする)、散乱の向きを横から見た値へ寄せ (`VANILLA_CLOUD_RAIN_DIFFUSE`)、雲の上に戻す空の色は太陽の暈の無い空の光にして (`VANILLA_CLOUD_RAIN_SKY`。暈が雲の上だけ茶色く浮かない)、雨粒 (weather.fsh) は層の上端より上で薄くして消す。写実の雲 (積雲・中層・上層・積乱雲・雨脚) は一切描かずバニラの形の段だけを描き (雨の日は板を濃くして底を暗くする)、雲影マップにも掛かる。下段の上に、同じ模様を回転・ずらし・間引き・引き伸ばしで別の雲に見せた上の段を重ねる (CLOUD_VANILLA_TIER_COUNT。中段は 8 ブロックの薄い直方体 (格子 36 ブロック、模様を 90 度回して間引く)、上段は 3 ブロックで横に 4 倍引き伸ばした細長いマス。段ごとに流れる向きと速さが違い、高さは下段の底から CLOUD_VANILLA_TIER_HEIGHT の案 (約 190 / 410 ブロック上、または約 70 / 120 ブロック上)。段の列は表を使わず模様から直接求める (vanillaTier)。視線は全段を 1 つの cloudMarchVanilla で入口の近い順に重ね、上の段は雨雲の層の下からは見えない。夜は上の段を暗く薄くし (VANILLA_TIER_NIGHT_GAIN と VANILLA_TIER_NIGHT_THIN。太陽が地平線の十分下で、月明かりの分だけ見えて星空より目立たない)、上段は間引きを 3 マスの塊ごとに決め、側面を広く柔らかくして斜めの辺の階段を薄い縁にぼかし、光のむらは掛けない (薄い板にまだらが出ない)。下段の最初の密度のある点で上の段の影を 1 回だけ求めて、その視線の残りに使う)。積乱雲 (塔と金床) は立てない (CLOUD_CUMULONIMBUS はほかのスタイルの設定)。板の高さにある雲の有無は、prepare2 が毎フレーム作る柱の表 (cloudWeatherImg。テクスチャが 512 より大きいリソースパックでは表を使わず、模様を直接読む) から読む | sky |
| ルックの LUT | LOOK_LUT 1 はユーザーの PNG ストリップ (`textures/look/user_lut.png`, 32^3, 1024x32, 上の行が緑 0)、2 以降は同梱の 3D LUT (`.dat`, 33^3 RGBA16)。shaders.properties の `#if LOOK_LUT` で `customTexture` を切り替え、final がトーンマップと sRGB エンコードの後、CDL の前に掛ける (sampler は final で 1 個)。作成・変換は `tools/gen_look_lut.py` | post |
| カラーグレーディング | `lib/post/color_grade.glsl` (final だけ)。Resolve のノードの考え方で、シーンの値 (露出後・トーンマップ前, EV) の段と表示値 (sRGB エンコード後) の段に分ける。シーン: WHITE_BALANCE -> ティント -> オフセット (チャンネルごとの EV) -> CONTRAST とピボット -> 明部の伸び (LK_HIGHLIGHT) -> ゾーン (中間グレーからの EV の境目と柔らかさで分けたシャドー・ミッド・ハイライトの RGB・輝度・コントラスト) -> ハイライトの圧縮・シャドーの持ち上げ (境目の外の EV の差 a を a / sqrt(1 + k a)) -> SATURATION -> ゾーンの彩度・バイブランス・色相ごと 8 色 (Oklab の色相で隣の中心の間を smoothstep で補間、a,b / L で色の薄い所を外す) -> トーンマップ。表示: リフト・ガンマ・ゲイン -> 7 点のトーンカーブ (Fritsch-Butland の単調 3 次エルミート) -> スプリットトーン (Oklab の a,b に L に比例して足す) -> LOOK_LUT -> CDL。設定 GRADE_* とルックのプリセットの基準 LKG_* は和 / 積で重ねる。段ごとの const bool で既定値の段を定数畳み込みで消すので、既定値では前の式と同じ画素 (GPU の格子で全一致を確認)。追加の sampler・パスなし | post |
| アナログ (CCD ビデオカメラ) | ANALOG (既定 OFF) で 3 段にする。composite26 (compute) が列ごとの平均を SSBO 6 に書き、composite27 (`post/final.fsh` + `FINAL_DEVELOP_PASS`) が final の本体の現像までを表示値で colortex0 に書く。現像の中で、ブルーミング (縦のタップ) と縦スミア (列の平均 x スミア比) を露出の前に足し、ニー (ANALOG_KNEE) が ON ならトーンマップと sRGB の代わりにチャンネルごとの Rec.709 のニーで 109 % まで記録し 100 % で切る。final は記録の段で、colortex0 のミップを読んでインターレース・センサーのノイズ・解像・輪郭強調・ブロックとモスキート・色差の間引きを仮想の形式の画素 (DV は 720 x 480) で掛ける。機材は ANALOG_PRESET (1〜6、0 はカスタム ANALOG_C_*) で `lib/post/analog_presets.glsl` の AP_* を差し替える (LENS_PRESET の型。常に効く値は ANALOG_NOISE_STRENGTH・ANALOG_SMEAR_LIGHT_STRENGTH・ANALOG_INTERLACE_MODE)。値 0 の効果は定数の比較で外れる。プロファイルに載せないので、glslang の検証は validate_shaders.py の検証用の組で行う。使い方は [アナログ](guides/analog.md) | post |

---

地形に掛ける遠景フォグでは、真上のスカイライトだけで屋外かを決めない。`prepare1` はカメラから斜め上 16 方向にボクセルのレイを飛ばし、平滑化した開け具合を `skyParams[2].a` に書く。縦穴や峡谷でも周囲が壁なら、空中遠近・高さフォグを距離の写像なしの淡い無彩色の霧へ切り替える。開口部越しの空そのものは変えず、明るい高所へ抜ける視線には屋外の遠景フォグを戻す

水底の天体光の網目の詳しい版 (`waterCausticsDetailed`) は deferred30 だけが使う。浅い所は細かく、深い所は大きい鋭い網目にし、遠くは平らな光に溶かす。`WATER_DISPERSION` が有効なら 5 つの屈折率を 1 本のループで計算し、線の縁に色を付ける。光芒や反射の当たりは安い版 (`waterCaustics`) を使う。水中の VL は天体光と空の散乱に向きを持たせ、`WATER_SHAFTS` では波で集めた光を加える。水中の自動露出は `EXPOSURE_UNDERWATER_DIM` (0.4 EV) を使い、月夜の持ち上げも掛ける

GI の時間蓄積では、暗部で fp16 の精度が落ちないよう速い履歴の標準偏差を P 倍で保存する。光の変化は今の入力を混ぜる前の分散を使って判定する。`GI_HISTORY_STRETCH` は揺れの大きい画素だけ上限を伸ばし、`GI_EXTRA_RAYS` は前フレームの履歴がないか短い画素と、ボクセル GI で当たりがまれな画素の本数を増やす

## 設定とプリセット

以下の表はプロファイルで値の変わる設定を載せる。全設定の既定値と候補は [settings.md](settings.md)、定義は `lib/settings/` と shaders.properties (設定画面と `profile.*`) にある。

- 全設定は `lib/settings/` の `#define` / `const`。プロファイルは shaders.properties の `profile.*` (MINIMAL と HIGH は全部の設定を書き、MINIMAL から MEDIUM_PLUS と、HIGH から EXTREME_PLUS2 は、1 つ下の段 + 差分の継承)。Iris は設定の数でプロファイルを並べ替えてから巡回するので、宣言順 (軽い順) で巡回させるために全プロファイルが同じ設定の組を持つ (新しいプロファイルは全部入りのプロファイルを継承して値だけ上書きする)
- 段の並び: どの設定も 1 つ下の段より軽い・粗い・簡素な値にしない (GI の方式も なし < RSM < ボクセル RT の順)。RT の名の段 (MINIMAL_RT から) はブロックライトのレイの影、LITE_RT からボクセル RT の GI。水面の反射光とコースティクス・反射体は HIGH から、光と影の水面の屈折「すべて」と灯りのコースティクスは EXTREME から。レンズの見た目はプロファイルに含めない (LENS_QUALITY だけ)
- EXTREME_PLUS2 はスクリーンショット向け (光源トレース 16 本・GI 8 サンプル・雲と VL のフル解像度)。EXTREME_PLUS とほとんど同じ見た目で 2 倍以上重い
- 素の既定値 = HIGH (iterationT 方式。`tools/validate_shaders.py` が不一致を検出する)
- BBS と Iris Uniforms は、読み込み前のソースで `#define 名前 数値 // [候補]` のスライダーの参照を `bbs_名前` の uniform に置き換え、依存する `const` も外す (`#if` / `#elif` の行に名前が出る設定は対象から外れる)。SSBO の配列の大きさや `layout(offset)` に連鎖する設定は定数式でなくなり、NVIDIA が `non constant expression for array size` で落とす。該当する設定 (REFLECTOR_CAUSTIC_RANGE・REFLECTOR_CAUSTIC_CELLS・REFLECTOR_CAUSTIC_LOD_DISTANCE・WATER_REFLECT_RANGE・LIGHT_SPECULAR_COUNT) は `lib/settings/` で `#if defined` に出して置き換えから外す。配列の大きさや layout の番地に使う設定を足したら同じ行を足す
- 個別スイッチ (プロファイルと独立に ON/OFF 可): LIGHT_SHADOWS (光源シャドウ) / LIGHT_ENTITY_OCCLUSION / LIGHT_PLAYER_OCCLUSION (エンティティ遮蔽) / HAND_LIGHT・HAND_LIGHT_RAYS・HAND_LIGHT_SS_SHADOWS (手持ちレイ) / ENTITY_LIGHTS と ITEM_LIGHTS・PROJECTILE_LIGHTS・BURNING_ENTITY_LIGHTS・GLOWING_ENTITY_LIGHTS (ドロップ等の光源)
- shadowDistance は常にボクセル半径 (voxelDistance) 以上 (reversed culling の制約)
- 雲の形は LITE 以上で同じ。CLOUD_QUALITY は視線方向の歩数だけを変え (光源方向・真上方向の歩数は品質 0 でも 1 と同じ)、中層は全品質で描く。CLOUD_MULTISCATTER は 1 で光源からの直達だけ、2〜4 では残りのオクターブの寄与 (等比の和) を最後のオクターブにまとめる。8 はすべての項を個別に計算する

太字は既定値 (= HIGH) と異なる値。

#### ルック (プロファイルに含めない)

| 設定 | 既定 | 内容 |
|---|---|---|
| LOOK_PRESET | 2 | 0 = カスタム、1 = ナチュラル、2 = ビビッド、3 = デイライト、4 = 夏の青空、5 = ゴールデンアワー、6 = ティール & オレンジ、7 = ブリーチバイパス、8 = クロスプロセス、9 = ゲーム (値は docs/guides/profiles.md と `lib/common/look_presets.glsl`) |
| LOOK_LUT | 0 | 0 = なし、1 = ユーザーの LUT、2 = 日向と日陰の色の割れ、3 = フィルム、4 = Portra 風、5 = Ektar 風、6 = Vision3 500T 風、7 = Velvia 風、8 = Provia 風、9 = Eterna 風 (`tools/look_luts/*.json` から焼く) |
| LOOK_LUT_STRENGTH | 1.0 | LUT と元の色の混ぜ具合 |
| LOOK_C_* | ナチュラルの値 | カスタムの時だけ使う (空の環境光の強さ・空の色の彩度・日向の暖かさ・照り返しの強さと彩度・明部の伸び・暗部の持ち上げ・ブルームの広がり・晴れのブルーミーフォグ) |
| GRADING / GRADE_* | 有効 / 恒等 | カラーグレーディング (`lib/post/color_grade.glsl`)。既定値ではどの段も何もしない。画面は「ポストプロセス」>「色」>「カラーグレーディング」の下の入れ子 (基本・シャドー・ミッド・ハイライト・リフト・ガンマ・ゲイン・色相ごと・トーンカーブ・スプリットトーン・CDL) |

#### 雲の形 (プロファイルに含めない)

| 設定 | 既定 | 内容 |
|---|---|---|
| CLOUD_STYLE | 1 | 0 = カスタム、1 = Ray、2 = Bliss 風、3 = バニラの形、4 = 現実に忠実、5 = 綿あめ、6 = 入道雲、7 = まばらな晴天積雲、8 = 層積雲の曇り (値は `lib/sky/cloud_styles.glsl`) |
| CLOUD_S_* | Ray の値 | カスタムの時だけ使う (形 (積雲 / 板)・積雲の背丈・対流・雲種のずらし・雲の間隔・こぶの段・雲底のちぎれ・こぶの陰・多重散乱) |

<!-- BEGIN GENERATED settings (tools/gen_settings.py) -->
#### light (`lib/settings/light.glsl`)

| 設定 | 既定 | MINIMAL | LITE | LITE_PLUS | MINIMAL_RT | LITE_RT | LITE_PLUS_RT | MEDIUM | MEDIUM_PLUS | HIGH | HIGH_PLUS | HIGH_PLUS2 | EXTREME | EXTREME_PLUS | EXTREME_PLUS2 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| VOXEL_VOLUME | 2 | **0** | **0** | **0** | **1** | **1** | **1** | **1** | **1** | 2 | 2 | 2 | 2 | **4** | **4** |
| VOXEL_LOD | ON | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| VOXEL_FAR_RANGE | 384 | **0** | **0** | **0** | **128** | **128** | **128** | **128** | **128** | 384 | 384 | **512** | **1024** | **1024** | **1024** |
| VOXEL_RAY_LOD_MODE | 1 | **0** | **0** | **0** | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| FLOODFILL | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| TRANSLUCENT_BLOCK_CAUSTIC_MODE | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| TRANSLUCENT_BLOCK_CAUSTIC_RESOLUTION | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | **32** | **32** | **64** | **128** |
| TRANSLUCENT_BLOCK_CAUSTIC_STRENGTH | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |
| TRANSLUCENT_BLOCK_CAUSTIC_LENS_FOCUS | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 | 3.0 |
| TRANSLUCENT_BLOCK_CAUSTIC_CLEAR | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| GLASS_CAUSTIC_STAINED | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| GLASS_CAUSTIC_PANES | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| LIGHT_RANGE_MAJOR_MIN | 12.0 | **7.0** | **7.0** | **7.0** | **7.0** | **7.0** | **7.0** | **7.0** | **7.0** | 12.0 | 12.0 | 12.0 | 12.0 | 12.0 | 12.0 |
| LIGHT_RANGE_MINOR_MIN | 12.0 | **7.0** | **7.0** | **7.0** | **7.0** | **7.0** | **7.0** | **7.0** | **7.0** | 12.0 | 12.0 | 12.0 | 12.0 | 12.0 | 12.0 |
| LIGHT_SHADOWS | ON | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| LIGHT_TRACE_COUNT | 4 | **1** | **1** | **1** | **1** | **1** | **2** | **2** | **2** | 4 | 4 | 4 | 4 | 4 | **16** |
| LIGHT_TRACE_SPLIT | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** | **ON** |
| LIGHT_TRACE_RES | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | **2** | **1** | **1** | **1** | **1** |
| LIGHT_SHAPE_TRACE | ON | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| LIGHT_EMISSION_MASK_MODE | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | **1** | **2** | **2** | **2** |
| LIGHT_LANTERN_DIFFUSION_STRENGTH | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 | 0.3 |
| LIGHT_TORCH_FLAME | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** | **ON** | **ON** |
| LIGHT_TRANSLUCENT_TINT | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| LIGHT_SPECULAR | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| LIGHT_SPECULAR_OCCLUSION | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| LIGHT_DENOISE | 2 | **1** | **1** | **1** | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| LIGHT_ENTITY_OCCLUSION | ON | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| LIGHT_PLAYER_OCCLUSION | ON | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| LIGHT_OCCLUSION_MODE | 1 | **0** | **0** | **0** | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| LIGHT_ENTITY_TRIANGLES | 4096 | **2048** | **2048** | **2048** | **2048** | **2048** | **2048** | **2048** | 4096 | 4096 | **8192** | **8192** | **8192** | **16384** | **16384** |
| LIGHT_CONTACT_SHADOWS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| LIGHT_MAX_COUNT | 4096 | **2048** | **2048** | 4096 | 4096 | 4096 | 4096 | 4096 | 4096 | 4096 | 4096 | 4096 | 4096 | **8192** | **8192** |
| LIGHT_BIN_LIGHTS | 48 | **24** | **24** | 48 | 48 | 48 | 48 | 48 | 48 | 48 | **64** | **64** | **64** | **64** | **96** |
| LIGHT_TRACE_STEPS | 96 | **64** | **64** | 96 | 96 | 96 | 96 | 96 | 96 | 96 | 96 | 96 | 96 | **128** | **128** |
| LIGHT_SPECULAR_COUNT | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | **4** | **4** | **4** | **4** | **4** |
| LIGHT_CONTACT_SHADOW_COUNT | 2 | **1** | **1** | 2 | 2 | 2 | 2 | 2 | 2 | 2 | **4** | **4** | **4** | **4** | **4** |
| HAND_LIGHT | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| HAND_LIGHT_RAYS | ON | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| HAND_LIGHT_SS_SHADOWS | ON | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| ENTITY_LIGHTS | ON | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| FIREWORK_FAR_SHADOWS | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF |

#### surface (`lib/settings/surface.glsl`)

| 設定 | 既定 | MINIMAL | LITE | LITE_PLUS | MINIMAL_RT | LITE_RT | LITE_PLUS_RT | MEDIUM | MEDIUM_PLUS | HIGH | HIGH_PLUS | HIGH_PLUS2 | EXTREME | EXTREME_PLUS | EXTREME_PLUS2 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| shadowMapResolution | 4096 | **1024** | **1024** | **2048** | **2048** | **2048** | **2048** | **2048** | 4096 | 4096 | 4096 | **6144** | **6144** | **8192** | **8192** |
| shadowDistance | 384.0 | **96.0** | **96.0** | **128.0** | **128.0** | **128.0** | **128.0** | **128.0** | **192.0** | 384.0 | 384.0 | **512.0** | **512.0** | **512.0** | **512.0** |
| SHADOW_FILTER | 2 | **1** | **1** | **1** | **1** | **1** | **1** | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| SHADOW_SAMPLES | 12 | **4** | **4** | **8** | **8** | **8** | **8** | **8** | 12 | 12 | **24** | **24** | **24** | **32** | **32** |
| SHADOW_COLORED | ON | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| TRANSLUCENT_BLOCK_MATERIAL | 2 | **0** | **0** | **0** | **0** | **0** | **0** | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| TRANSLUCENT_BLOCK_DETAIL_QUALITY | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | **1** | **1** | **1** | **1** |
| GLASS_REAL_HIGHLIGHTS | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF |
| TRANSLUCENT_BLOCK_REFRACTION_MODE | 1 | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | 1 | 1 | 1 | **2** | **2** | **2** |
| TRANSLUCENT_BLOCK_REFRACTION_TRACE | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| GLASS_SMOOTH_FRAME | false | false | false | false | false | false | false | false | false | false | false | false | false | false | false |
| GLASS_STAINED_DENSITY | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 | 0.67 |
| GLASS_STAINED_COLOR_SOURCE | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| ENTITY_SHADOWS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| BLOCK_ENTITY_SHADOWS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| SCREEN_SPACE_SHADOWS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| AO_MODE | 2 | **0** | **1** | **1** | **1** | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| GI_MODE | 3 | **0** | **1** | **1** | **1** | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 |
| WATER_OFFSCREEN_GI | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| WATER_OFFSCREEN_GI_QUALITY | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | **2** | **2** | **2** | **2** | **2** |
| GI_ENTITY_OCCLUSION | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** |
| GI_SAMPLES | 2 | **1** | **1** | **1** | **1** | **1** | **1** | **1** | **1** | 2 | 2 | **4** | **4** | **4** | **8** |
| GI_VANILLA_SKYLIGHT | OFF | **ON** | **ON** | **ON** | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF |
| GI_SKY_RAY_DISTANCE | 48 | 48 | 48 | 48 | 48 | 48 | 48 | 48 | 48 | 48 | **64** | **96** | **96** | **128** | **128** |
| GI_RES | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | **1** |
| GI_DENOISE | 3 | **2** | **2** | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | **4** | **4** | **4** | **4** |
| GI_HISTORY_STRETCH | 4 | **1** | **1** | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 |
| GI_EXTRA_RAYS | 2 | **1** | **1** | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| GI_HIT_REUSE | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** | **ON** |
| GI_HIT_LIGHTS | 16 | **8** | **8** | **8** | **8** | **8** | **8** | **8** | **8** | 16 | 16 | 16 | 16 | 16 | 16 |
| REFLECTOR_LIGHT | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| REFLECTOR_SUN | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| REFLECTOR_BLOCKLIGHT | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| REFLECTOR_SUN_STRENGTH | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |
| REFLECTOR_BLOCKLIGHT_STRENGTH | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 | 2.5 |
| REFLECTOR_GEM_PATTERN | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| REFLECTOR_GEM_PATTERN_BLUR | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 |
| REFLECTOR_METAL_PATTERN | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| REFLECTOR_METAL_PATTERN_BLUR | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 |
| REFLECTOR_CAUSTIC_STRENGTH | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 |
| REFLECTOR_CAUSTIC_RANGE | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 24 |
| REFLECTOR_CAUSTIC_CELLS | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 |
| REFLECTOR_CAUSTIC_PHOTONS | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 |
| REFLECTOR_CAUSTIC_RESOLUTION | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 |
| REFLECTOR_CAUSTIC_LOD_LEVELS | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 |
| REFLECTOR_CAUSTIC_LOD_DISTANCE | 80 | 80 | 80 | 80 | 80 | 80 | 80 | 80 | 80 | 80 | 80 | 80 | 80 | 80 | 80 |
| REFLECTOR_CAUSTIC_LOD_REDUCTION | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| REFLECTOR_GLASS_CAUSTIC_MODE | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| REFLECTOR_CAUSTIC_TILES | 512 | 512 | 512 | 512 | 512 | 512 | 512 | 512 | 512 | 512 | 512 | 512 | 512 | 512 | 512 |
| REFLECTOR_CAUSTIC_SUN_BLUR | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 | 0.65 |
| WATER_REFLECT_LIGHT | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| WATER_REFLECT_LIGHT_STRENGTH | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |
| WATER_REFLECT_PHOTONS | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | **32** | **32** | **32** |
| WATER_REFLECT_CELLS | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | **256** | **256** | **256** | **256** | **256** |
| WATER_REFLECT_RANGE | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | **24** | **24** | **24** |
| WATER_REFLECT_DISTANCE | 8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 |
| REFLECTOR_DISTANCE | 32 | **16** | **16** | **16** | **16** | **16** | **16** | **16** | **16** | 32 | 32 | 32 | **48** | **48** | **48** |
| REFLECTOR_BOUNCE | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF |
| REFLECTOR_BLOCKLIGHT_COUNT | 2 | **1** | **1** | **1** | **1** | **1** | **1** | **1** | **1** | 2 | 2 | 2 | 2 | 2 | 2 |
| REFLECTOR_GLINT | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF |
| GENERATED_NORMALS | ON | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| POM | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** | **ON** |
| SSS | ON | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| ENTITY_SSS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| ENTITY_SSS_STRENGTH | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |
| RAIN_PUDDLES | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| PUDDLE_CAUSTICS | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** |
| PUDDLE_SIZE | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 | 0.75 |
| RAIN_WET_MODE | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| RAIN_WET_DETAIL_MODE | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| RAIN_WET_EXPOSURE_MODE | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| RAIN_WET_WIND | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| RAIN_WET_EDGE_MODE | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| RAIN_WET_GLINT_STRENGTH | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 |
| RAIN_WET_GLOSS_MIN | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 |
| RAIN_WET_GLOSS_MAX | 95 | 95 | 95 | 95 | 95 | 95 | 95 | 95 | 95 | 95 | 95 | 95 | 95 | 95 | 95 |
| PUDDLE_RIPPLE_MODE | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| PUDDLE_RIPPLE_COUNT | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| PUDDLE_RIPPLE_REACH | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |
| PUDDLE_SHARD_AMOUNT | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| PUDDLE_EDGE_MODE | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| WATER_RAIN_RIPPLE_COUNT | 2 | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | 2 | 2 | 2 | 2 | 2 | 2 |
| WATER_GLITTER | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| WATER_NEAR_GLINT | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON |
| WATER_PARALLAX | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| WATER_REFRACTION | 1 | **0** | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | **2** | **2** | **2** | **2** | **2** |
| WATER_REFRACTION_MODE | 2 | **0** | **0** | **0** | **0** | **0** | **0** | **0** | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| WATER_REFRACTION_ENTITIES | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| WATER_CAUSTICS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| WATER_CAUSTICS_STRENGTH | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 |
| WATER_DISPERSION | 100 | **0** | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 |
| WATER_CHROMATIC_ABERRATION | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| WATER_CHROMATIC_ABERRATION_STRENGTH | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 |
| WATER_LIGHT_REFRACTION_MODE | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | **2** | **2** | **2** |
| WATER_LIGHT_REFRACTION_RANGE | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | **128** | **128** | **256** | **256** | **256** |
| WATER_LIGHT_REFRACTION_LAMPS | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** |
| WATER_LAMP_CAUSTICS | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** |
| WATER_LAMP_IN_CAUSTICS | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** |
| WATER_SHAFTS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON |
| WATER_SHAFTS_STRENGTH | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 | 100 |
| REFLECTIONS | 2 | **0** | **1** | **1** | **1** | **1** | **1** | 2 | 2 | 2 | 2 | 2 | **3** | **3** | **3** |
| BLOCK_REFLECTIONS | -1 | -1 | -1 | -1 | -1 | -1 | -1 | -1 | -1 | -1 | -1 | -1 | -1 | -1 | -1 |
| REFLECTION_VOXEL_TEXTURE | 32 | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | 32 | 32 | 32 | 32 | 32 | 32 |
| SSR_STEPS | 24 | **8** | **12** | **12** | **12** | **12** | **12** | **16** | **16** | 24 | **32** | **32** | **32** | **48** | **48** |
| EMISSIVE_REFLECTION_IMAGE_ONLY | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** | **ON** |
| EMISSIVE_REFLECTION_STRENGTH | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |

#### sky (`lib/settings/sky.glsl`)

| 設定 | 既定 | MINIMAL | LITE | LITE_PLUS | MINIMAL_RT | LITE_RT | LITE_PLUS_RT | MEDIUM | MEDIUM_PLUS | HIGH | HIGH_PLUS | HIGH_PLUS2 | EXTREME | EXTREME_PLUS | EXTREME_PLUS2 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| ATMOSPHERE_MODE | 1 | **0** | **0** | **0** | **0** | **0** | **0** | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| MILKY_WAY_EYE_BRIGHTNESS | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 | 1.5 |
| MILKY_WAY_EYE_SATURATION | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |
| SKY_ZOOM_DETAIL | 2 | **0** | **0** | **0** | **0** | **0** | **0** | **1** | **1** | 2 | 2 | 2 | **3** | **3** | **3** |
| STAR_TURBULENCE | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| CLOUDS | 3 | **0** | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 |
| CLOUD_QUALITY | 1 | **0** | **0** | **0** | **0** | **0** | **0** | 1 | 1 | 1 | 1 | **2** | **2** | **3** | **3** |
| CLOUD_RES | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | 4 | **2** | **2** | **2** | **2** | **1** |
| CLOUD_TEMPORAL | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| CLOUD_MOTION | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| CLOUD_MULTISCATTER | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | **2** | **2** | **3** | **4** | **4** |
| CLOUD_CIRRUS | ON | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| CLOUD_SHADOWS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| CLOUD_FIREWORK_LIGHT | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF |
| FOG_LAYER | ON | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| FOG_MOUNTAIN | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF |
| FOG_WEATHER | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| FOG_MIST | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| FOG_SEA | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| FOG_MULTISCATTER | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | **2** | **2** | **3** | **4** | **4** |
| VL | ON | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| VL_SAMPLES | 8 | **4** | **4** | **6** | **6** | **6** | **6** | **6** | **6** | 8 | 8 | **12** | **12** | **16** | **16** |
| VL_RES | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | **1** |
| VL_COLORED_SHADOWS | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** | **ON** |
| FOG_BLOCKLIGHT | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| FOG_CLOUD_SHADOWS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| VL_FAR | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| GODRAYS | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| GODRAYS_RES | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| GODRAYS_SAMPLES | 8 | **6** | **6** | **6** | **6** | **6** | **6** | **6** | **6** | 8 | 8 | **12** | **12** | **16** | **16** |
| RAIN_PARTICLES_MODE | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| RAIN_PARTICLES_QUALITY | 1 | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | 1 | **2** | **2** | **2** | **2** | **2** |
| RAIN_ZENITH_DROPS | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| RAIN_FAR_LAMPS | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| RAIN_FAR_PLANES | 3 | **1** | **1** | **1** | **1** | **1** | **1** | **2** | **2** | 3 | 3 | 3 | 3 | 3 | 3 |
| RAIN_FAR_LAMP_DISTANCE | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 | 64 |
| RAIN_WIND_OCCLUSION | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| SNOW_PARTICLES_MODE | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| RAIN_BANDS | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| RAIN_BANDS_SCALE | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 | 2 |
| RAIN_SPLASH | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |

#### post (`lib/settings/post.glsl`)

| 設定 | 既定 | MINIMAL | LITE | LITE_PLUS | MINIMAL_RT | LITE_RT | LITE_PLUS_RT | MEDIUM | MEDIUM_PLUS | HIGH | HIGH_PLUS | HIGH_PLUS2 | EXTREME | EXTREME_PLUS | EXTREME_PLUS2 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| TAA | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| DOF | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| DOF_BACKGROUND_TRACE | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | OFF | **ON** | **ON** | **ON** | **ON** | **ON** |
| DOF_QUALITY | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | **1** | **2** | **2** |
| MOTION_BLUR | ON | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | **OFF** | ON | ON | ON | ON | ON | ON | ON |
| LENS_QUALITY | 2 | **0** | **1** | **1** | **1** | **1** | **1** | **1** | **1** | 2 | 2 | 2 | 2 | **3** | **3** |
| LENS_SCREEN_GHOSTS | ON | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
| LENS_STARBURST_LENGTH | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |
| BLOOM | ON | **OFF** | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON | ON |
<!-- END GENERATED settings -->

DEBUG_VIEW の値 (0-12) と表示内容の対応は `shaders/lang/ja_JP.lang` / `en_US.lang` の `value.DEBUG_VIEW.*` にあり、表示の実装は `shaders/program/post/final.fsh` の `#if DEBUG_VIEW == N` の分岐。

---

## モジュール構成

### モジュールと範囲

| モジュール | 範囲 | ファイル |
|---|---|---|
| light (ボクセル・ブロックライト) | ボクセル化、floodfill、光源リスト・ビン、光源シャドウ (DDA)、デノイズ、手持ち光源、エンティティ光源、`traceVoxelRay` (surface の GI / 反射が使う) | `lib/light/*`, `program/light/*` (setup, begin, shadow, shadow_entities / shadow_block, deferred, deferred_a, deferred1, deferred2) |
| sky (空・大気・雲・フォグ・VL) | 大気 LUT、太陽/月の照度と空の SH、空の描画、星、雲 (体積・2D・影)、高さフォグ、VL、水中フォグ、雨と雪 (粒・風に流れる濃淡・跳ね) | `lib/sky/*`, `program/sky/*` (setup1, setup2, prepare, prepare1, prepare2, gbuffers_skybasic / skytextured / clouds / weather, deferred20, deferred21, composite1_a, composite3, composite12-14, composite19) |
| surface (太陽影・GI・マテリアル・水・反射) | gbuffers (不透明/半透明/オーバーレイ)、マテリアル (labPBR・自動法線・POM・揺れ)、BRDF、太陽影、AO・GI、不透明シェーディング (deferred30)、水、反射、半透明合成 | `lib/surface/*`, `lib/common/water.glsl`, `program/surface/*` (gbuffers_* が共有する solid / translucent / overlay、反射光の deferred_c / 8 / 9、GI の deferred10–13、deferred30、composite–2、火花の composite20_a) |
| post (ポストプロセス) | 速度ベクトルの関数、TAA、モーションブラー、DoF、ブルーム、露出、オートフォーカス、トーンマップ、色調整、CAS、レンズフレア、アナログ (CCD ビデオカメラ風)、デバッグ表示 | `lib/post/*`, `program/post/*` (composite20-24, composite25, composite26, composite27, final) |

- shadow パスの出力 (shadowcolor の内容) は surface (RSM・色付き影) と sky (色付き光芒) も使う。内容を変える時は「colortex」の節の定義を守り、docs/architecture.md も更新する
- 表面の光 (light / sky の関数) は surface の `gatherSurfaceLights` が呼ぶ。deferred30・半透明・composite2・二次ヒットは light / sky の照度の関数を直接呼ばない
- `program/surface/gbuffers_solid.vsh` から `injectEntityLight`、`program/surface/gbuffers_*` から `encodeVelocity` を呼び出す (関数本体は light / post モジュール)
- 本体のファイル名は役割名で、Iris のプログラム名との対応は `tools/gen_wrappers.py` の `BODIES` にある (例: composite2 は `program/surface/translucent_composite.fsh`)
- 大きな処理は 600 行以下を目安にファイルを分ける。体積雲は `lib/sky/cloud_volume.glsl` が `cloud_constants` / `cloud_weather` / `cloud_density` / `cloud_lighting` / `cloud_march` を読む。半透明の合成の水と鏡面は `lib/surface/water_shading.glsl` と `composite_specular.glsl`。水面の `lib/common/water.glsl` は `water_waves` / `water_glitter` (画素より細かい波が光源を映す点、WATER_GLITTER) / `water_lod` (距離の判断) / `water_normal`、鏡面の白飛び分は `lib/common/specular_sparkle.glsl`、レンズの `lib/post/lens.glsl` は `lens_optics` / `lens_flare` を読む。`lib/post/lens_presets.glsl` はレンズごとの値を 1 つの `#if` の連なりで持つ表なので分けない
- 各モジュールの補助ファイルはそのモジュールのディレクトリに置く (例: DDA は `lib/light/trace.glsl`)

### モジュール間インターフェース

共通型 (`lib/common/shading_types.glsl`):

```glsl
struct LightSample {
    vec3 direction;    // 着色点 -> 光源 (player 空間, 単位)
    vec3 irradiance;   // 光源方向に垂直な面での照度 (減衰・遮蔽込み)。NdotL と BRDF は受け取り側
    float angularSize; // 光源の見かけの半径 (rad)
};
LightSample noLight();
```

light モジュールが提供 (`//@include "/lib/light/light.glsl"`):

| 関数 | 呼ぶ側 | 内容 |
|---|---|---|
| `void voxelizeTerrainVertex(vec3 playerPos, vec3 midOffset, int blockId, float emissionLevel)` | shadow.vsh | 地形の頂点をボクセルへ |
| `void voxelizeEntityTriangle(vec3 p0, vec3 p1, vec3 p2, bool isCurrentPlayer)` | shadow_entities.gsh | エンティティの三角形をサブセル占有へ |
| `int resolveEntityLight(int entId, int itemId, vec4 entColor, out float level)` | light 内部 (entity_light.glsl) | 光源インデックス (個別スイッチ反映済み) |
| `void injectEntityLight(vec3 playerPos, int entId, int itemId, vec4 entColor)` | surface/gbuffers_solid.vsh (GBUF_ENTITIES), shadow_entities.gsh | エンティティ光源の登録 |
| `vec3 getBlockLightOpaque(ivec2 texel, vec3 playerPos, vec3 geoNormal, vec3 normal, float lm)` | surface (`gatherSurfaceLights`) | 不透明面のブロックライト照度 (直接 + 間接 + 体積外フォールバック) |
| `vec3 getBlockLightForward(vec3 playerPos, vec3 normal, float lm)` | surface (`gatherSurfaceLights`)、パーティクル・雨 | トレースなし版 |
| `int getBlockLightSpecular(ivec2 texel, vec3 playerPos, vec3 geoNormal, out LightSample s[BLOCKLIGHT_SPECULAR_LIGHTS])` | surface (`gatherSurfaceLights`) | 不透明面のブロックライトの鏡面用の光 (個数を返す。可視率は colortex7) |
| `selectBlockSpecularLights` / `blockSpecularSample` / `forwardEntityLightUnshadowed` / `forwardEntityBlockLight` | surface (`gatherBlockTracedLights`) | 光源ごとにトレースする鏡面 (半透明の面) と、前方シェーディングのビンの光源の部品。トレースは呼ぶ側の 1 か所 |
| `void getHandLights(vec3 playerPos, vec3 geoNormal, float dither, out LightSample mainHand, out LightSample offHand)` | surface (`gatherSurfaceLights`) | 両手の光 |
| `HandLight handLightAt(bool mainHand)` | surface (lighting の 2 次ヒット)、sky (composite19 の手持ち光源のフォグ) | 手持ち光源の画素によらない値 (位置・届く距離・放射・揺らぎ・戻す前の手の位置・半径)。frameData.handLights を読むだけ |
| `vec3 getHandLightPosition(bool mainHand)` / `getHandLightPositionSafe` | light 内部 (deferred_a の `handLightsStore`) | 手持ち光源の player 空間位置 (Safe は固体ブロックの中なら目へ戻す) |
| `vec3 sampleFloodfill(vec3 playerPos, vec3 normal)` / `vec3 sampleFloodfillVolume(vec3 playerPos)` / `float floodCoverage(vec3 playerPos)` | surface (GI), sky | floodfill 照度 |
| `vec3 sampleBlockLightVolume(vec3 playerPos)` | sky (FOG_BLOCKLIGHT) | 体積内の点のブロックライト |
| `vec3 traceVisibility(vec3 fromVoxel, vec3 toVoxel, uint flags, float dither, float entSkipStart, float entSkipEnd)` | light 内部, surface (lighting の最強の光源) | 2 点間の色付き透過率。flags = TRACE_ENTITIES / TRACE_PLAYER / TRACE_TINT / TRACE_SHAPES |
| `bool traceVoxelRay(vec3 originVoxel, vec3 dir, float maxDist, out vec3 hitVoxel, out vec3 hitNormal, out int hitBlockId)` | surface (GI_MODE=3, REFLECTIONS=3) | 最初に当たる固体ボクセル |
| `LightDef getLightDef(int index)` ほか `block_data.glsl` の関数 | 全員 (読み取り) | 光源テーブル |

sky モジュールが提供 (`//@include "/lib/sky/sky.glsl"`):

| 関数 | 呼ぶ側 | 内容 |
|---|---|---|
| `vec3 getSunIrradiance()` / `vec3 getMoonIrradiance()` | 全員 | 地表での直達照度 (FrameData) |
| `LightSample getCelestialLight()` | surface (`gatherSurfaceLights`), sky (VL) | 影を落とす天体の光 (昼は太陽, 夜は月) |
| `float celestialDiscScale()` / `celestialSpecularStrength()` | surface (`composite_specular.glsl`, `opaque_shading.fsh`) | 天体の鏡面の上限に掛ける円盤の明るさの倍率 (夜の月は空に描く円盤 (`MOON_DISK_NIGHT_GAIN` を掛けた後) に合わせ、周縁減光の無い月には太陽用の `SPECULAR_DISC_PEAK` を掛けない。WATER_GLITTER の点は点に集めた分だけ実物の円盤まで上げ、円盤を超える点 (像が画素より大きい点) は SPECULAR_POINT_SPREAD_MAX 倍まで上限を上げてエネルギーを捨てない。1 より大きい強さで割り、強さを掛けても鏡のような面の鏡像は見えている円盤を超えない) と、設定 SPECULAR_SUN_STRENGTH / SPECULAR_MOON_STRENGTH |
| `vec3 getSkyIrradiance(vec3 n)` | surface (`gatherSurfaceLights`, 反射のフォールバック) | 空からの拡散照度 (SH) |
| `vec3 getSkyRadiance(vec3 dir)` | surface (反射のフォールバック), post | 方向の空の放射 (太陽円盤なし) |
| `vec3 renderSky(vec3 dir, vec3 vanillaSky)` | surface (deferred30 の空ピクセル) | 背景の空 (太陽月・星込み) |
| `vec4 getCloudLayer(ivec2 texel)` | surface (deferred30) | rgb 雲の散乱光, a 透過率 |
| `float getCloudShadow(vec3 playerPos)` | surface | 雲影の透過率 (光源の面積のうち雲に隠れていない割合) |
| `CelestialShape shadowLightShape()` / `celestialShapePoint` / `celestialShapeDir` (`lib/common/celestial_shape.glsl`) | sky (雲影マップ), post (フレアの見え具合と形) | 影を落とす天体の見かけの形 (向き・板の 2 軸・半径か半幅) と、形の中の一様な点。円盤の半径 SUN_ANGULAR_RADIUS / MOON_ANGULAR_RADIUS / MOON_DISK_SCALE もここにある |
| `float getBorderFog(vec3 playerPos)` / `vec3 applyForwardFog(vec3 color, vec3 playerPos)` | 前方シェーディング (パーティクル等) | composite19 と同じモデルのフォグ |
| `vec3 shEvalIrradiance(vec3 n)` | (内部) | SH 評価 |

surface モジュールが提供 (`//@include "/lib/surface/surface.glsl"`):

| 関数 | 呼ぶ側 | 内容 |
|---|---|---|
| `Material decodeMaterial(GBufferData g)` | surface, light (鏡面の重み付け) | labPBR -> シェーディング値 |
| `vec3 evalDirectLight(Material m, vec3 N, vec3 V, LightSample L, float discScale, out vec3 spec)` | surface | 直接光 1 つの拡散の出射放射 (spec に鏡面) |
| `vec3 evalDiffuseIrradiance(Material m, vec3 irradiance)` | surface | 方向のない照度の出射放射 |
| `SurfaceLights gatherSurfaceLights(SurfacePoint p, int sunMode, int blockMode, uint terms)` (`lib/surface/surface_lights.glsl`) | deferred30, 半透明, composite2, 二次ヒット (`lib/surface/lighting.glsl`) | 表面の光 (太陽の影・空・ブロックライト・手持ち光源・GI) を、取り方 (`SL_SUN_*` / `SL_BLOCK_*`) と足す項 (`SL_*`) を指定して集める。返すのは照度と `LightSample` だけで、BRDF・AO・溶岩・水たまり・SSS の厚みの減衰は呼ぶ側が掛ける |
| `vec3 getSunShadow(vec3 playerPos, vec3 geoNormal, float dither)` | surface (`gatherSurfaceLights`), light (GI 的な用途) | 太陽影 (色付き透過率) |
| `vec3 sampleShadowVolume(vec3 playerPos)` (`lib/common/shadow_volume.glsl`) | sky (VL), light (floodfill のスカイライト等) | 1 タップの色付き影 |
| `vec4 getIndirectLight(ivec2 texel)` | surface | rgb 間接光, a AO |
| `vec3 applyWaving(vec3 playerPos, int blockId, bool isTopVertex, float skyLight)` | gbuffers, shadow.vsh (light) | 植物の揺れ (影と一致させる) |
| `WaterLod waterLod(WaterSea sea, float dist, float NoV[, float pixelAngle])` (`lib/common/water_lod.glsl`) | surface (gbuffers_water・composite1・composite2・反射) | 水面の距離の判断: 層ごとの法線の振幅 (層 0 より長い遠い層を含む)・波の高さを読むか・粗さへ回す傾き・画素の中の傾きの揺れ・フレネルと空の均し・視差の段・鏡の映り込みの重み |
| `vec3 getWaterNormal(WaterLod lod, vec3 worldPos, vec3 geoNormal, vec2 flow)` (`lib/common/water_normal.glsl`) | surface | 水面の法線 |

表面の光の集め方 (`gatherSurfaceLights`)。呼ぶ側は使う取り方と項を const で書き、省く項をコメントに残す:

| 項 | deferred30 (不透明) | 半透明の前方シェーディング | composite2 (水・ガラス) | 二次ヒット (GI・反射・屈折先) |
|---|---|---|---|---|
| 太陽の影 | PCSS。影マップの外はスカイライトで近似、一人称の手はスカイライトと目の位置の影マップの小さいほう (`SL_SUN_SHADOW_MAP_FALLBACK`) | PCSS。外は 1 (`SL_SUN_SHADOW_MAP`) | PCSS。外は 1 (影の距離より遠い地下の水・ガラスは日向になる)。水の側面は雲影とスカイライトで近似、水中は 0 | ボクセル体積の 1 タップ (`SL_SUN_VOLUME`) |
| 接触影・POM の自己影 | ○ | - | - | - |
| 空 (SH x スカイライト) | ○ (GI が運ぶ分を引く) | ○ | 内散乱・泡 | ○ |
| GI・AO | ○ | - | - | 前フレームの GI を多重反射に使う |
| ブロックライト | `SL_BLOCK_OPAQUE` | `SL_BLOCK_FORWARD` (エンティティは `SL_BLOCK_FORWARD_ENTITY`) | 泡・内散乱 `SL_BLOCK_FORWARD` | floodfill (`SL_BLOCK_HIT_FLOOD`) + 直接光 (`secondaryHitBlockLight`) |
| 手持ち光源 | 拡散・鏡面・SSS (`SSS_STRENGTH` を掛ける) | 拡散 | 鏡面・内散乱・泡 | `secondaryHitBlockLight` が影なしで足す |
| 手持ち光源の照り返し | ○ | ○ | - | GI が受け持つ |
| ブロックライトの鏡面 | ○ (`SL_BLOCK_SPECULAR`) | - | ○ (光源ごとにトレース `SL_BLOCK_SPECULAR_TRACED`) | - |
| 最低限の環境光と暗視 (`minAmbientIrradiance`) | ○ | ○ | - | ○ |
| 発光 | ○ | ネザーポータル・発光エンティティ | - | GI のレイが拾う。登録した光源は直接光が数えるので除き、登録していない発光 (溶岩・テクスチャの発光) を足す |

post モジュールが提供 (`//@include "/lib/post/post.glsl"`):

| 関数 | 呼ぶ側 | 内容 |
|---|---|---|
| `vec4 encodeVelocity(vec3 viewPos)` (カメラの動きのみ。Iris 26.1 に at_velocity は無い) / `vec4 encodeHandVelocity()` | gbuffers (surface) | colortex15 へ書く値 |
| `vec2 getPreviousUv(vec2 uv, float depth)` | light / sky / surface の時間蓄積 | 前フレームの UV (速度 or 深度再投影) |
| `vec3 tonemap(vec3 x)` | post, デバッグ表示 | トーンマップ |
| `float getExposure()` (`lib/common/exposure.glsl`) | 全員 | FrameData.exposure |

共通基盤: `lib/common/*` (座標変換・ボクセル空間・影空間・ノイズ・ブルーノイズ・色空間・数学・G バッファ pack/unpack・ジッター・水面 (`water.glsl`)・影マップの 1 点の読み取り (`shadow_volume.glsl`)・露出 (`exposure.glsl`)・PL フィルターが通す光の比 (`polarizer.glsl`、空と鏡面が使う)・時間方向の蓄積の共通部 (`temporal.glsl`)・深度/法線の重み (`joint_bilateral.glsl`)・低解像度のジッターの並び (`frame_offset.glsl`)), `lib/buffers/*`, `lib/ids/*`。`common.glsl` 自体は核 (settings・dimension・constants・uniforms・samplers・math・shading_types) だけを読み、ほかは使うファイルが自分で宣言する (SSBO と images も)。

### バッファの読み書き権

| リソース | light | sky | surface | post |
|---|---|---|---|---|
| voxelBlock / Entity / Emit | 書く | 読む | 読む | 読む (debug) |
| floodImgA/B | 書く | 読む (関数経由) | 読む (関数経由) | 読む (debug) |
| SSBO1 BlockData, SSBO2, SSBO3, SSBO4 | 書く | 読む | 読む | 読む |
| SSBO5 FireworkLight | 書く (begin) | 読む (雲・フォグ) | acc と sparkDraw に書く (gbuffers_particles_translucent)、読む (照明・映り込み)、composite20_a の間接 dispatch | - |
| SSBO0 FrameData | lightStats と handLights (手持ち光源)、screenState (画面サイズ・濡れ・その最大値) と rainDrift を書く | rainDrift を読む。sun/moon/SH/skyParams[0..3] と surfaceParams[0..5] (開けた水面の海の状態、きらめきのフレームの長さ、海・湖・川を混ぜた水の性質、`[2].zw` に天体の鏡面の上限) を書く (prepare2 が skyParams[4..7] を書く) | screenState.zw と surfaceParams[0..5] を読む | exposure/focus/histogram/postParams・ゴーストの表と skyParams[3].z を書く |
| shadowtex / shadowcolor | 書く (shadow パス) | 読む | 読む | - |
| colortex1/2/3/15 | 読む | 読む | 書く | 読む |
| colortex4/5 | - | colortex4 に雨を書く | 書く | - |
| colortex6/7, blockLightRaw/Aux | 書く | 読む (6) | 読む (6, 関数経由) | 読む (debug) |
| colortex9/10, colortex14 (composite1-19), giRaw, blockLightRaw (composite1/2), reflection | 読む (9) | 読む | 書く | 読む (debug) |
| colortex11/12, colortex4 (composite12-19), colortex14 (deferred), sky LUT, cloud*, fogHistory | 読む | 書く | 読む (11, 関数経由) | 読む (debug) |
| colortex0 | - | 空テクスチャ (gbuffers), composite19 で書く | deferred30 / composite2 で書く | composite20 以降で書く |
| colortex8/13/14 | - | - | - | 書く |
| debugImg | 書ける (IMG_DEBUG) | 書ける (IMG_DEBUG) | 書ける (IMG_DEBUG) | 表示 (DEBUG_VIEW=12) |

---

## 規約・単位・検証

### 座標と単位

- 座標: screen (UV + 深度), view, player (カメラ原点のワールド軸, 法線もこの空間), world, voxel (`lib/common/transforms.glsl`, `voxel_space.glsl`)
- 手の深度は `fixHandDepth()` で戻してから再構成する
- 光の量は線形 HDR の相対値。基準は `lib/common/constants.glsl` の `SUN_ILLUMINANCE` (6.0) / `MOON_ILLUMINANCE` / `SKY_ILLUMINANCE` / `BLOCKLIGHT_ILLUMINANCE` (レベル 15 の光源から 1 ブロック) / `EMISSION_LUMINANCE` / `MIN_AMBIENT`。各モジュールが独自のスケールを作らない。最終的な明るさは自動露出が吸収する
- 太陽と月の円盤: 実寸 (`SUN_MOON_STYLE=2`、既定) は視直径約 0.53°。太陽は周縁減光、月は位相ごとの画像と地球照を使う。月だけ `MOON_SIZE` で拡大でき、鏡面ローブ・雲影・PCSS の月の半影にも同じ倍率を掛ける。月面の放射は円盤の面積で割り、地上の月光の照度は変えない。実寸の月は夜の露出で模様が白飛びしないよう放射を抑え、昼は月光と太陽光の比を現実の比に合わせる。丸 (`SUN_MOON_STYLE=1`) は円盤を拡大し、月の放射には `MOON_NIGHT_BRIGHTNESS` x `MOON_DISK_NIGHT_GAIN`、地球照には `MOON_NIGHT_BRIGHTNESS` だけを掛ける
- 夜の月: 地面の拡散と照り返しのローブは照度 `MOON_ILLUMINANCE` (太陽の 1/500、現実の光の比を掛ける前) と、照明用の角半径を使う。鏡像の上限は空の円盤の放射を基準にするが、写真の月を映す水面では月面の模様を残す減光を掛けず、実寸のときの照明用の角半径を基準にする。`MOON_SIZE` でローブを広げても、水面では円盤ときらめきの上限を面積比で補正して放射輝度の上限を保つ。地上の不透明で金属でない面 (草・葉・土・石) だけは見た目のため照り返しのローブを `MOON_DIELECTRIC_SPECULAR_GAIN` 8 倍にし (上限は同じ倍率で割る)、月の方を見た草の先を白く光らせる。フレアの強さは `MOON_NIGHT_BRIGHTNESS` を基準にする
- アルベドは G バッファでは sRGB エンコード、シェーディングは線形

### コーディング規約

- マジックナンバーは定数化
- 設定は `lib/settings/` にしかない
- 重い機能は `#ifdef` で丸ごと外す。プログラム単位は shaders.properties の `program.<world>/<pass>.enabled` (`tools/gen_wrappers.py` の `DISABLED` の表から生成する。止める条件は表に 1 行足す)
- compute の `workGroups` / `workGroupsRender` はリテラルで書く (式・マクロは不可。`#if` で分岐)。validate_shaders.py が検査する
- 他のシェーダーパックのコードは持ち込まない。手法を参考にした場合は CREDITS.md に出典を書く

### 命名

保存した設定 (設定の名前・値・プリセットの番号) は変えない。次の規約は新しく足す名前に使う

- 設定の接頭辞は機能のまとまり (`LIGHT_`、`CLOUD_`、`FOG_`、`LENS_`、`GRADE_`、`LOOK_` など)。既にあるまとまりはその接頭辞を使う
- プリセットは `<まとまり>_PRESET`。0 = カスタム、1 = 既定、新しいプリセットは末尾に足し、番号は並べ替えない
- カスタムの値は `<プリセットの名前から _PRESET を除いたもの>_C_<名前>`。プリセットが 0 の時だけ読み、既定値はプリセット 1 の値にそろえる。画面は `<まとまり>_CUSTOM`
- ブールは機能の名前だけ (`_ENABLED` などを付けない)。強さは `X_STRENGTH`、方式の選択は `_MODE`、品質の段は `_QUALITY`、解像度の分母は `_RES`、数は `_COUNT` / `_SAMPLES` / `_STEPS`
- 関数は lowerCamelCase。モジュールの内部の関数は機能の接頭辞 + 名詞 (`cloudLowDensity`)。動詞は `fetch` (texelFetch)、`sample` (補間あり)、`read` (符号化したデータの復号)、`eval` (光や BRDF の式)、`apply` (色を変えて返す)、`trace` (レイを辿る)、`is` / `has` (bool)、`aToB` (座標空間の変換)。前フレームは `Previous`。`get` は新しい関数に付けない
- 型は PascalCase。ファイルスコープの定数は UPPER_SNAKE で、接頭辞は同じ機能の関数・ファイルと同じ語。確保量は `_ALLOC`、上限は `_MAX`
- ファイルは snake_case。include ガードはパスから決める。lib は依存を `//@include` の宣言だけで書き、本体の `#include` は `tools/gen_includes.py` が宣言の閉包を依存が先の順に 1 回ずつ並べて生成する (Iris は `#include` をガードを見ずに毎回差し込むので、lib 同士の include は本文を膨らませる)
- 設定画面は入れ子を浅くする。カメラ (露出・ボケ・シャッターとぶれ・測光と自動露出) とレンズ (フレアとゴースト・にじみ・収差と周辺) は小画面にせず 1 つの画面に並べ、カテゴリの間に `<empty>` 2 つ (空の 1 行) を置く。Iris に見出しの要素は無い。列は `screen.<名前>.columns = 2` で決める (指定しないと 18 個を超える画面は 3 列になる。空のマスは `<empty>` だけで、`<blank>` などほかの文字は警告が出る。1 つのマスで 2 列にまたがる・行ごとに列数を変えることはできない)。入れ子にするのはカスタムレンズ・現実の光の比・アナログのように、一部の設定でだけ効く塊

保存した設定との互換のため、次の名前は規約に合わないまま使う

| 名前 | 規約との違い |
|---|---|
| `CLOUD_S_*` / `CLOUD_C_*` / `FOG_C_*` | `CLOUD_STYLE` / `CLOUD_REGION_PRESET` / `FOG_STYLE` と `FOG_HEIGHT_PRESET` のカスタムの値 |
| `CLOUD_ALTITUDE` などの雲の高さ、`FOG_MIST_ALTITUDE`、`DOF_APERTURE_BLADES` | カスタムの時だけ使う値で `_C_` なし |
| `FOG_STYLE`、`CLOUD_HEIGHT_PRESET`、`FOG_HEIGHT_PRESET`、`CLOUD_REGION_PRESET` | カスタムの番号が末尾 (3 / 3 / 3 / 5) で、`FOG_HEIGHT_PRESET` の既定は 4 |
| `CLOUD_STYLE`、`FOG_STYLE`、`SUN_MOON_STYLE` | `_STYLE` のプリセット・方式 |
| `PBR_FORMAT`、`CLOUD_S_SHAPE`、`LENS_FISHEYE_FIT`、`LENS_C_PROJECTION`、`CLOUDS`、`REFLECTIONS`、`WATER_REFRACTION` | 方式の選択で `_MODE` なし |
| `LIGHT_BIN_LIGHTS`、`LIGHT_ENTITY_TRIANGLES`、`CLOUD_MULTISCATTER` | 数で `_COUNT` なし |
| `GRADE_*_SAT` | `_SATURATION` の略 |
| `VIGNETTE`、`FILM_GRAIN`、`BLOOM_FOG` | 強さで接尾辞なし |
| 画面の名前 (`*_SCREEN`、`*_OPTIONS`) | 混在 |
| `ANALOG_C_*` | カスタムの値を 1 枚の `ANALOG_CUSTOM` にまとめず、効果のまとまりの画面 (`ANALOG_SENSOR` など) に効果と並べて置く (数が多く、1 枚では効果との対応が分からないため) |
| `LP_*`・`AP_*`・`AF_*` | レンズ・アナログのプリセットとアナログの記録の形式の表の定数。機能の語でなく短い接頭辞 |

### 検証

```powershell
# glslangValidator (glslang.exe) の場所を指定
$env:RAY_GLSLANG = "<glslang のパス>\bin\glslang.exe"
uv run tools/validate_shaders.py             # 既定値・world0、前回成功から変わったものだけ
uv run tools/validate_shaders.py --full      # 既定値 x 3 ディメンション + 全プロファイル
uv run tools/gl_compile_check.py             # 実機ドライバで compile + link
uv run tools/gl_compile_check.py --full      # 同上を既定値 x 3 ディメンション + 全プロファイル
# キャッシュ (tools/.cache/) を無視するのは --no-cache
uv run tools/gen_wrappers.py --check         # プログラム本体とラッパー、program.*.enabled の生成の対応
uv run tools/gen_capabilities.py --check     # ローダーの能力と機能の生成物が最新か
uv run tools/validate_shaders.py --env 1.7.6 # ローダーを 1 つだけ (latest / mid / 1.7.6。指定しないと 3 つとも検証する)
uv run tools/gl_compile_check.py --env 1.7.6 # 同じ本文を実機のドライバで (既定は latest)
uv run tools/check_slots.py --intervals --all # colortex の論理名の区間の外の読み書き (validate_shaders.py --full は既定値 x 3 ディメンションを見る)
```

validate_shaders.py は include 展開・設定差し替え・Iris マクロ注入をしてからコンパイルし、エラーを元ファイルの行番号で表示する。
静的チェック: プロファイルの値の妥当性、HIGH = 既定値、screen と lang の網羅、workGroups のリテラル性、`*.properties` が ASCII だけか、block/item の状態値にカンマ区切りが無いか、ラッパーと `program.*.enabled` の生成が最新か、能力と機能の生成物 (`gen_capabilities.py`) が最新か。
ローダーごとの検査: `tools/capabilities.py` の `ENVS` (latest = Iris 1.10.5 以降 / mid = Iris 1.8〜1.10.4 / 1.7.6 = Iris 1.7.x と Oculus) ごとにマクロを変えてコンパイルし、`tools/loader_checks.py` が、そのローダーで読み込めない記述 (flag、`bufferObject` の添字 (latest 12、mid と 1.7.6 は 8)、image の数と pixel type・format、`RENDERTARGETS` のカンマの後の空白)、colortex の上限を超える使用 (mid と 1.7.6 は 16 枚、latest は 32 枚。実際はどのローダーでも colortex0〜15 だけを使い、16 以上は失敗)、`MC_VERSION` / `IRIS_VERSION` / `MAX_COLOR_BUFFERS` の生成物の外での使用を調べる。

gl_compile_check.py は同じ前処理結果を不可視ウィンドウの OpenGL 4.6 compatibility コンテキストで実際にコンパイル・リンクする (glfw + PyOpenGL)。
glslang が通しても実ドライバで落ちるもの (NVIDIA の image uniform 8 個制限 `C7624`、予約語 `packed` 等) を検出し、info log を元ファイルの行番号で表示する。
shaders.properties の `#if` を評価して `program.*.enabled = false` のプログラムは Iris と同じく飛ばす。
実機の上限値 (`--limits`) と比べる項目: ステージごとの image / SSBO の宣言数、プログラムのアクティブ image 数 (GL_MAX_IMAGE_UNITS)、アクティブ sampler 数 (GL_MAX_TEXTURE_IMAGE_UNITS - Iris の予約ユニット)、SSBO ブロックの大きさと bufferObject.N、compute の local size・workGroups・shared メモリ、カスタムイメージの寸法と枚数 (Iris は 16 枚まで)。

参考: RTX 2080 Ti / ドライバ 581.57 の実測値は image uniform 8 (各ステージ) / image unit 8 / combined image 48、texture unit 32 (各ステージ) / combined 192、SSBO 16 (各ステージ) / binding 96、compute shared 48KB / invocations 1024、3D テクスチャ 16384。

---

## 既知の制約と未決事項

- 光源: ReSTIR 的な時間再利用はない。1 ビンに 64 光源を超えるとちらつく可能性がある。半透明面は floodfill のみで暗め。一人称の手の光源位置は固定
- 空・雲: aerial perspective は SkyView の地平線色で近似。フォグの透過率は灰色 1ch。雨粒は深度を書かない。上層雲は 160 km まで描くので、地平線際が単調になりうる
- 影・GI・反射: 水の後ろのガラスが手前に見える。半透明越しの環境反射は空のみ。RSM は面光源との間の地形の可視性を見ない。F82 は未実装。自動法線は地形とエンティティと手持ち (植物は対象外)
- ポスト: TAAU は見送り (Iris では gbuffers の解像度を下げられない)
- アナログ (ANALOG)
  - Iris 1.7 と Oculus ではゲームの中で確かめていない (コンパイルとリンクだけ)。composite27 が書いた colortex0 のミップを final が今フレームの値で読めるかが未確認で、読めなければ広いタップのぼけが足りず、細かい模様がちらつくおそれがある
  - 歪曲を final で掛けるプリセットでは、スミアの列の筋が歪曲に沿って曲がる (列の平均は再投影の前の画面で取る)
  - インターレースの櫛は視点の動きだけで出る (速度はカメラの動きだけで、物体自身の動きは入らない)
  - ON の間は、ニー (既定 ON) が TONEMAP の選択と溶岩のトーンマップの代わりになり、センサーのノイズ (既定 ON) の間はフィルムグレインを掛けない
- エンティティのボクセル化は `shadow_entities` / `shadow_block` (Iris 1.8 未満と Oculus では shadow.gsh) で行う。影パスの距離 (`entityShadowDistanceMul`) とフラスタムの外のエンティティは遮蔽物にならない
- 古い Iris (1.7.x、MC 26.1 未満、Oculus) の違い。新しい Iris ではどれもコンパイルで外れる。Oculus はコンパイルとリンクの確認だけで、実機では読み込んでいない
  - 影のパスにエンティティが来る (専用の影のパスが無い、Iris 1.8 未満と Oculus): 地形も shadow.gsh を通る (`FX_SHADOW_NON_TERRAIN`)。重さは測っていない
  - 花火の火花が不透明の粒で来る (MC 26.1 未満): 画素の間引きと TAA で光らせる (`FX_SPARKS_IN_PARTICLES`)。頂点色が真っ白の花火 (コマンドで成分 1.0 の色にしたもの) は炎・溶岩の粒と区別できず光らない。染料の白の花火は光る
  - 自分の判定 (current_player が無い、Iris 1.8 未満と Oculus): 目の位置からの距離で見分け (`FX_SELF_BY_DISTANCE`)、1.6 ブロック以内の他のプレイヤーも自分に数える
  - 雷 (gbuffers_lightning が読まれない Oculus): gbuffers_entities で光らせる (`FX_LIGHTNING_IN_ENTITIES`)
- `bufferObject` の添字は Iris 1.7 と Oculus で 8 まで、colortex は Iris 1.10.4 以前と Oculus で 16 枚まで、image の pixel type は Iris 1.7 の列挙にあるものだけ。足すときは `tools/capabilities.py` の `ENVS` の上限に収める
- 階段は向き・上下・外角・内角を ID に持つ。直線と外角はハーフと段の箱 2 個、内角はハーフと段を分けた箱 3 個で遮る
- `minecraft:light` (ライトブロック) の実際のレベルは `at_midBlock.w` が 0 で来る可能性があり、その場合は既定 15 になる (未対処)
- MOD ブロックは未登録 = 完全な固体扱い (形・遮蔽・色は 1 つの固体。反射の色は灰色)。光る MOD ブロックは `GENERIC_LIGHT` で、`at_midBlock.w` の発光レベルが 2 以上なら光源になる (光の色は設定の 1 色、ブロックごとの色は出ない)。`at_midBlock.w` が来ない環境 (古い Iris など) では何も光らない。ブロックエンティティ・エンティティ・ドロップ品・パーティクルは発光量が渡らないので登録が要る
- エンダーチェスト等ブロックエンティティの光源はボクセル地形に乗らない (shadow_block から登録する必要がある。「ドロップ・投擲・燃焼・発光エンティティ」参照)
- DH / Voxy / Photonics 連携は未対応。DH を入れていると Iris は「DH シェーダーなし」として扱う (LOD の見た目は保証しない)
- Iris 26.1 は半透明エンティティ (プレイヤーのスキン・マネキン・文字・旗の模様等) を deferred の後 (`renderTranslucentFeatures`) に gbuffers_entities_translucent / gbuffers_block_translucent で描く。G バッファ経路のフォールバック (gbuffers_entities) だと deferred30 で照明されず消えるので、両者は半透明の前方シェーディング (`program/surface/gbuffers_translucent.*`) で用意した。速度は書かず深度再投影に任せる (並べ替えで at_velocity が使えないため)。画面空間の影 (手持ち光源の SS 影等) には写らないので、三人称の自分の影は手持ち光源のボクセル DDA で落とす。この層は水より先に描かれ、水の合成が水の中の自分を水面の上に重ねるので、カメラが水の上の時は、水面より下の自分の画素を捨て、composite1 (`water_trace.fsh`) が屈折した視線を自分の三角形 (光源シャドウ用に影のパスで持っている) に当てて、三角形ごとの平均の色を当たった点で照らして描く (屈折・波の揺れ・水の吸収が付く。一人称は体を描かないので当てない)。三角形を持たない設定 (LIGHT_OCCLUSION_MODE 0 か LIGHT_PLAYER_OCCLUSION OFF か屈折なし) では、捨てずに水の吸収と内散乱だけを掛ける (`lib/surface/water_self.glsl`。水面の高さはボクセルの水のブロックから)。上に水のある水のセルは面が描かれずボクセルに空気として残るので、空気は上に水がある限り水とみなして水面まで辿る。足のあるセルだけは水の入ったハーフブロック・階段などでも上の水を探す。三角形の当たりは捨てる判定と同じ関数で確かめ、捨てた所だけ描く (水面のすぐ下の帯などで二重にならない)。乗り物に乗っている間 (`isRiding`) は捨てない (ボートの中は水を描かず、捨てた脚が消える)。一番上の水が流れる水 (上面が水源より低い) の時も捨てない (高さが分からず、水面より上の体を捨てると欠ける。屈折は付かない)。カメラが水の中の時は逆に、水面より上の自分の画素を捨てる (この層に残すと水面の手前に貼り付き、水の中の色と霧が掛かり、スネルの窓の外でも見える)。composite1 が水面の上へ屈折した視線を三角形に当てて水面越しに描き、全反射の画素は反射した視線を水の中の体に当てて鏡面の映り込み (TEX_WATER_MIRROR、giRawImg を composite1 -> 2 の間だけ借りる) に重ねる (自分は画面の像に無く SSR では映らない。SSR の当たりが体より手前ならそちら。REFLECTIONS 0 では映らない)。高さは真下へ空気のセルを辿った最初の水のセルの水面からで、流れる水・足場のブロックの上・乗り物の中は対象外。ガラス・氷・ほかの半透明の物越しに見た水の中の自分は欠ける (一番手前の半透明が水でない画素は composite1 が三角形を当てず、水の画素も無い。直すには半透明の層の下の水にも三角形を当てる必要があり重い)
- gbuffers_item は未用意 (gbuffers_entities にフォールバック)
- macOS (compute 非対応) は動かない
