# tools

Ray のテクスチャや ID 表の生成、シェーダーのコンパイル検証、ゲーム内での撮影を自動化するためのスクリプトです  
シェーダーパックを遊ぶだけならこのフォルダは使いません

## 必要なもの

- [uv](https://docs.astral.sh/uv/): Python 本体と依存パッケージ (numpy, glfw, PyOpenGL, Pillow) はリポジトリ直下の `pyproject.toml` と `uv.lock` で管理しています
- glslang (Khronos) の `glslangValidator`: `validate_shaders.py` と `gl_compile_check.py` が前処理に使います。[Releases](https://github.com/KhronosGroup/glslang/releases) から取得して、PATH に置くか、環境変数 `RAY_GLSLANG` で場所を指定するか、`tools/glslang/bin/glslang.exe` に展開してください
- [Minescript](https://minescript.net/): ゲーム内デバッグを使うときだけ必要です

リポジトリ直下で一度 `uv sync` を実行すると、`.venv/` に Python 3.11 と依存パッケージが入ります。以降はどのスクリプトも `uv run tools/<スクリプト>.py` で実行します。グローバルの Python に pip でパッケージを入れる必要はありません

```powershell
uv sync
```

> [!NOTE]
> numpy は 2 未満に固定しています。numpy 2 では float32 の計算結果が変わり、同じシードでも雲のノイズテクスチャが同梱のものと一致しなくなるためです

## スクリプト一覧

### 生成

生成物はリポジトリに含めているので、元の表やパラメーターを変えたときだけ実行します

| スクリプト | 生成するもの |
|---|---|
| `gen_wrappers.py` | `shaders/world0`, `world-1`, `world1` のラッパー (ディメンションと本体のマクロを定義して、本体を直接 include するだけ) と、`shaders/shaders.properties` の `program.*.enabled` (`BEGIN GENERATED program enables` と `END GENERATED program enables` の間。ディメンションごとのフォルダ付きの名前で、ASCII のみ)。プログラムと本体の対応は `PROGRAMS` / `BODIES`、設定で止めるプログラムは `DISABLED` の表にあり、追加・削除・変更したときに実行します。`--check` で過不足と本文の一致、生成ブロックの古さ、表のプログラム名と条件の設定名の誤りの確認だけもできます (`validate_shaders.py` も確認します) |
| `gen_includes.py` | 本体 (`shaders/program/`) の `#include` を、本体と lib の `//@include` の宣言から生成します (本体の `BEGIN GENERATED includes` と `END GENERATED includes` の間)。lib を足したり依存を変えたりしたときに実行します。`--check` で生成が最新かの確認だけもできます |
| `gen_block_properties.py` | `shaders/block.properties`、`item.properties`、`entity.properties`、ID の定数 `shaders/lib/ids/{block,light,entity,reflector}_ids.glsl`、ブロックの平均の色の表 `block_albedo.glsl`、光源の表 `light_table_data.glsl`、光る面の表 `light_mask_data.glsl`、反射体の模様の表 `reflector_map_data.glsl`。光源・エンティティ・反射体・ID の定数は `id_tables.py`、光源でも反射体でもないブロックの表はこのスクリプトにあります。光源は `LIGHTS`、反射体は `REFLECTORS` に足します。表に無いブロックは `block_colors.json` の色ごとに 2000 番台の ID にまとめます。`--check` で生成物が最新かの確認だけもできます (`validate_shaders.py` も確認します) |
| `gen_settings.py` | `shaders/lib/settings/bool_refs.glsl` (Iris がブールの設定を認識するための参照) と、`shaders/shaders.properties` の `sliders` (`BEGIN GENERATED sliders` と `END GENERATED sliders` の間。値がすべて数値で 4 個以上の設定がスライダーになり、例外は `gen_settings.py` の `NOT_SLIDER` / `FORCE_SLIDER`)、プロファイルで値の変わる設定の表 (`docs/architecture.md` の `BEGIN GENERATED settings` と `END GENERATED settings` の間)、全設定の一覧 `docs/settings.md`。設定の解析は `validate_shaders.py` と `shader_options.py` もここを使います。設定を追加・削除したときに実行します。`--check` で生成物が最新かの確認だけもできます |
| `gen_capabilities.py` | `shaders/lib/settings/capabilities.glsl` (ローダーの能力 `CAP_*` と、本体が見る機能 `FX_*` の `#define`。使うファイルが `//@include` で宣言します) と、`shaders/shaders.properties` の `BEGIN GENERATED capabilities` と `END GENERATED capabilities` の間 (`FX_*` で決まる項目。式は展開して書きます)。表は `capabilities.py` にあり、検出は未定義のマクロでは「能力なし」になる式だけで書きます。`--check` で生成物が最新かの確認だけもできます (`validate_shaders.py` も確認します) |
| `gen_block_colors.py <client.jar>` | `tools/block_colors.json` (ブロックごとの平均の色) と `tools/light_masks.json` (光るブロックの面ごとの光る範囲の四角と 4x4 のマス。測るブロックは `id_tables.py` の `Light.mask`)。Minecraft のクライアント jar のブロックモデルとテクスチャを読むだけで、jar は変更しません (クライアント jar のパスを引数で渡します)。バージョンを上げたときに実行し、続けて `gen_block_properties.py` を実行します。リポジトリに入るのは数値だけです |
| `gen_reflector_maps.py <client.jar>` | `tools/reflector_maps.json`。`id_tables.py` の `REFLECTORS` が参照するテクスチャから、反射体の面の凹凸と透明な穴を採取します。テクスチャの追加や更新時に実行し、続けて `gen_block_properties.py` を実行します。jar は読み取りだけです |
| `gen_blue_noise.py` | `shaders/textures/blue_noise.png` |
| `gen_cloud_noise.py` | `shaders/textures/cloud_*.dat` |
| `gen_water_waves.py` | `shaders/textures/water_waves.dat` |
| `gen_milky_way_detail.py <写真>` | `uv run --group milky-way tools/gen_milky_way_detail.py <写真>` で `milky_way_detail_*.dat` を再生成します。入力は [ESO/S. Brunier の全天写真](https://cdn.eso.org/images/large/eso0932a.jpg) (6000x3000)。出典と加工内容は [CREDITS.md](../CREDITS.md) 参照 |
| `gen_deep_sky_detail.py <原画フォルダ>` | `uv run --group milky-way tools/gen_deep_sky_detail.py <原画フォルダ>` で `deep_sky_detail_*.dat` を再生成します。[CREDITS.md](../CREDITS.md) の「原画」から M42・M31・M45 の Wikimedia Commons オリジナルを順に `m42.png` (9900x6600)・`commons-scherer.jpg` (2500x1609)・`rahn.jpg` (4144x2822)、ESA/Hubble の Large JPEG を `heic0601a.jpg`・`heic2501a.jpg`・`opo0036a.jpg` として保存します。`star_catalog.dat` の成分から積分光量を合わせます |
| `gen_milky_way.py` | 天の川の空の表 `milky_way.dat` (2048x512) と `milky_way_stars.dat` (512x5x256) (並びは `tools/lib/milky_way_table.py`)。銀河の 3D の模型 (`tools/milky_way/model.toml`・`hii_regions.csv`、出典は `sources.csv`) と Edenhofer et al. (2024) の 3D の塵の地図を太陽から視線積分する。表は `shaders/textures/` に、入力の要約とシェーダーに写す値は `tools/milky_way/table.json` に書き、シェーダー (`lib/sky/milky_way.glsl`) の定数との一致を確かめる。地図の取得と縮めは初回だけ `uv run --group milky-way tools/gen_milky_way.py --fetch-map --fetch-map-2kpc --fetch-map-dharmawardena` (約 3.3 + 4.1 + 3.1 GB をキャッシュへ。後の 2 つは 1.25〜2.8 kpc を延ばす地図で、なければその距離は模型)。`--stats` で検証の数値、`--check` で入力との一致 |
| `milky_way_preview.py` | 天の川の表をゲームなしで描く (全天と主な向き、実露光 0.25 / 2 / 15 秒と肉眼風)。ESO/S. Brunier の全天 (CC BY 4.0、キャッシュに取得、リポジトリに入れない) と同じ写像で並べ、設計の合格条件の数値を出す。`uv run --group milky-way tools/milky_way_preview.py` |
| `gen_star_catalog.py` | `shaders/textures/star_catalog.dat` (`STAR_CATALOG` の実在の星と暗い背景星)。実在の星の元の表は `tools/star_catalog.csv` (出典は `CREDITS.md`) |
| `gen_planet_ephemeris.py` | `shaders/textures/planet_ephemeris.dat` (`STAR_CATALOG` の惑星と木星の衛星の暦)。近似のケプラー要素は `tools/planet_elements.csv`、2026-2050 年の補正は JPL Horizons から取得して当てはめる (応答は `tools/.cache/horizons/`) |
| `gen_star_overlay.py` | `shaders/textures/star_overlay.dat` と並びの定数 `shaders/lib/sky/star_overlay_data.glsl` (夜空の重ね表示 `STAR_OVERLAY_*` の星座線・明るい星・深天体を天球のセルごとに並べた表)。星座線は `tools/star_overlay_lines.csv` の端の星 (HIP の番号と星の表の名前) を `tools/star_catalog.csv` の向きにする |
| `gen_lens_textures.py` | `shaders/textures/lens_starburst.dat`, `lens_dirt.png` |
| `gen_lens_ghosts.py` | `shaders/lib/post/lens_ghosts.glsl` (レンズゴーストの定数表) |
| `gen_look_lut.py` | `shaders/textures/look/` のルックの LUT。`all` で恒等の `user_lut.png` と、`tools/look_luts/*.json` のパラメーターから焼いた同梱の 3D LUT (`split_tone.dat`, `film.dat`) を作り直します。ほかのサブコマンドは下の「ルックの LUT」 |

### 検証

| スクリプト | 内容 |
|---|---|
| `validate_shaders.py` | Iris の前処理 (include の展開、設定値の差し替え、Iris が注入するマクロ) を再現して glslang でコンパイルし、エラーを元ファイルの行番号で表示します。プロファイルの値、「高」プロファイルと既定値の一致、設定画面と lang の過不足、`*.properties` が ASCII だけか、`//@include` の宣言の漏れ・循環・ガード名と `gen_includes.py` の生成が最新か、も確認します。ローダー (`capabilities.py` の `ENVS`: 最新の Iris / Iris 1.8〜1.10.4 / Iris 1.7 と Oculus) ごとにマクロを変えてコンパイルし、`tools/loader_checks.py` で、そのローダーで読み込めない記述 (flag、`bufferObject` の添字、image の数と形式、`RENDERTARGETS` のカンマの後の空白)、colortex の上限を超える使用 (失敗。どのローダーでも colortex0〜15)、`MC_VERSION` / `IRIS_VERSION` / `MAX_COLOR_BUFFERS` の生成物の外での使用を調べます |
| `include_deps.py` | `shaders/lib` と `shaders/program` の各ファイルが使う記号 (関数・const・struct・uniform・SSBO・マクロ) の定義元を、そのファイルの `//@include` の宣言から辿れるかを調べます。lib に `#include` の行がないこと、本体の `#include` が生成ブロックの中にだけあることなど、宣言の書き方も確認します。`-v` でファイルごとの不足を表示します。validate_shaders.py からも呼ばれます |
| `check_slots.py` | `shaders/lib/buffers/slots.glsl` の colortex の論理名 (時間で分け合う枠と番号を移す枠) を調べます。区間の書式と重なり、名前の付いた枠を本体が `colortexN` と直接書いていないかを見ます (validate_shaders.py からも呼ばれます)。`--intervals` では glslang で各プログラムの読み書きを調べ、区間の外で使っていないかを見ます (`--all` で代表の設定の組と全プロファイル。既定値 x 3 ディメンションは `validate_shaders.py --full` も見ます) |
| `gl_compile_check.py` | 同じ前処理の結果を、見えないウィンドウの OpenGL 4.6 compatibility コンテキストで手元の GPU ドライバに compile + link させます。glslang では出ないドライバ固有のエラーと、image / sampler / SSBO / shared メモリの使用数が上限を超えていないかを調べます。ローダーは `--env` (`capabilities.py` の `ENVS` の名前。既定は最新) で選び、`equiv_check.py` も同じです |
| `equiv_check.py` | 2 つのコミット (または作業ツリー) のシェーダーをドライバにリンクさせ、バイナリが同じかを比べます。リファクタで計算が変わっていないかを、ゲームを使わずに確かめます |
| `pixdiff.py` | 2 枚の撮影の画素の差 (平均・p99・最大・4/255 を超える画素の割合・平均色の差) を出します |
| `pass_preview.py` | 全画面の fragment パスと compute パスを手元の GPU で 1 回ずつ実行して、出力を PNG と npy に保存します。下の「パスを 1 つだけ描く」 |
| `image_style.py` | 写真・参考画像のトーン・色・質感・構図を測って CSV と集計にし、コンタクトシートも作ります。下の「画像の画づくりを測る」 |

`tools/lib/` はスクリプト共通の部品です (リポジトリの場所 `paths.py`、sRGB の変換 `color.py`、PNG と .mcmeta の書き出し `textures.py`、生成物の書き込みと `--check` `generated.py`、shaders.properties の読み取りと `#if` の評価 `properties.py`、GLSL の `#if` の評価 `cpp.py`)。スクリプトを足すときは、同じ処理を書き直さずここを使ってください

`tools/lib/game/` は `run_scene.py`・`ab_scene.py`・`rig.py` が共有するゲーム操作と撮影の処理、`tools/lib/rig/` は `rig.py` のジョブの受け付け・割り当て・実行・復元です

### ゲーム内デバッグ

| スクリプト | 内容 |
|---|---|
| `minescript/ray_agent.py` | ゲーム内に常駐し、`<game>/minescript/ray/cmd.json` に書かれた手順を実行します |
| `minescript/ray_steps.py` | 手順の中身 (コマンド実行、視点、撮影、シェーダー再読み込みなど)。ジョブごとに読み直すので、編集しても常駐側を再起動する必要はありません |
| `mc.py` | ゲームの外から手順 (JSON 配列) を送り、結果と、その間に `latest.log` に出たシェーダー関連の行を表示します |
| `run_scene.py` | `scenes.json` に書いた定点シーンを再現して撮影します |
| `ab_scene.py` | 同じ場面に立ったまま、設定やパックのフォルダを替えて再読み込みと撮影を繰り返し、揺れの基準 (同じ版の 2 回の差)・前後の差・比較シートを出します |
| `shader_options.py` | Iris の設定ファイル `<game>/shaderpacks/Ray.txt` を読み書きします |
| `rig.py` | Windows で撮影・検査をジョブとして並べ、空いたゲームと検査の枠に割り当てます |

## コンパイルを検証する

```powershell
# PATH や tools/glslang/ に置いた場合は不要
$env:RAY_GLSLANG = "<glslang のパス>\bin\glslang.exe"

uv run tools/validate_shaders.py                    # 既定値・オーバーワールドだけ
uv run tools/validate_shaders.py --full             # 3 ディメンションと全プロファイル、検証用の組 (アナログ ON など)
uv run tools/validate_shaders.py --env 1.7.6 --colortex-report colortex.md   # 1 つのローダーだけ。colortex の上限を超える使用の一覧も書く
uv run tools/gl_compile_check.py                    # 手元のドライバで compile + link
uv run tools/gl_compile_check.py --env 1.7.6        # 古い Iris と Oculus 向けの本文で compile + link
uv run tools/gl_compile_check.py --full --limits --report
uv run tools/gen_capabilities.py --check            # 能力と機能の生成物が最新か
uv run tools/check_slots.py --intervals --all       # colortex の論理名の区間の外の使用
```

ローダーは `capabilities.py` の `ENVS` の名前で選びます。`latest` は colortex 32 枚に対応するローダーの代表で、Minecraft 26.1.2 / Iris 1.11.2 のマクロを使います。Minecraft 26.2 以降と Iris 1.11.4 以降を組み合わせた reversed-Z の分岐は、この組には含まれません。`mid` は Iris 1.8〜1.10.4、`1.7.6` は Iris 1.7.x と Oculus です。`validate_shaders.py` は `--env` を省くと 3 つとも検証し、`gl_compile_check.py` と `equiv_check.py` は省くと `latest` だけです

- 編集の途中: `validate_shaders.py`、`gl_compile_check.py`、`check_slots.py --intervals` に `--changed <基準>` を足すと、変更が届くプログラムだけ検証します。必要なら変更した設定で回し、打ち切りだけなら `--iris-print --cliff-only` を使います
- 合流の前: 絞り込みなしで既定の構文・実機 GL を検証し、変更した設定・ディメンション・旧ローダーも見ます
- 長い検査: 設定や共有資源を変えたときや配布前は絞り込みなしの `validate_shaders.py --full`。大きなパスは極限++や実際の設定で `--iris-print --margin 32`、性能の採否は ABBA で確かめます

`uv run tools/affected.py <基準>` で対象を表示します。旧版と検査する版の実際の include から影響を逆引きし、関連するステージをまとめてリンクします。fallback で同じ本文を使う ShaderKey は候補として表示します。ラッパーの追加・削除、生成元、properties、共有の入出力・資源・ID を変えた場合などは全体に広げます。`--changed` を付けても静的な全体の検証と、ローダー・ディメンション・設定の既定範囲は変わりません。`check_slots.py` は `--changed` を指定すると区間の検査も行います

`validate_shaders.py` と `gl_compile_check.py` は、前回成功したプログラムを前処理後の内容が変わっていなければ飛ばします。結果は `tools/.cache/` に保存され、`--no-cache` で全部やり直します

`validate_shaders.py` は、前処理の後の本文が同じ組を 1 回だけ glslang に掛けます。本文のキーは、コメントの外のどこからも参照されない `#define` (有効・無効・値の差) と、参照されない注入マクロの差を無視します。そのプログラムに効かない設定の差は、コンパイルの結果を変えないためです。glslang は起動に約 0.15〜0.2 秒かかるので、1 回の起動に最大 32 本のファイルを渡します (出力が読み切れないものは 1 本ずつやり直し、失敗の見え方は 1 本ずつと同じです)。ローダーの検査 (Python) は同じ本文なら 1 回にして、ラッパーごとに別のプロセスへ出し、問題が無かったものはキャッシュします。`--full` の `check_slots` の区間の検査も、本文が前回と同じなら `tools/.cache/slots.json` の結果を使います。検査のプロセスは numpy を読み込みますが、OpenBLAS が CPU 数に比例して領域をコミットする (24 スレッドで 1 プロセス約 750MB。並列にすると `MemoryError` の原因になった) ので、`validate_shaders.py` は読み込む前に `OPENBLAS_NUM_THREADS=1` にします

`check_slots.py --intervals` は前処理を最大 16 本ずつまとめ、同じステージ・同じ前処理結果のリンク後の木を使い回します。設定ごとの読み書きと区間の判定はそれぞれ行います

| オプション | 内容 |
|---|---|
| `--full` | 既定値を 3 ディメンションで、全プロファイルをオーバーワールドで検証します。`validate_shaders.py` ではアナログなどの検証用の組 (`VALIDATION_SETS`) もオーバーワールドで検証します |
| `--profile NAME` | プロファイルか検証用の組を選びます (`DEFAULT` で既定値)。`gl_compile_check.py` はカンマ区切りで複数指定できます |
| `--filter TEXT` | 名前に TEXT を含むものだけ検証します |
| `--changed REF` | 現在の版を Git の REF と比較し、追加・削除・未コミット・未追跡 (無視指定を除く) の変更から該当プログラムを選びます |
| `--no-cache` | キャッシュを使わずに全部検証します |
| `--jobs N` | `validate_shaders.py` は glslang の同時起動数とローダー検査のプロセス数 (既定は物理コア数まで、最大 8)。`check_slots.py` は glslang の同時起動数。`gl_compile_check.py` の通常の検査では、既定は glslang が CPU 数、ドライバが 4 スレッドです |
| `--shaders DIR` | `validate_shaders.py` と `gl_compile_check.py` で、このリポジトリの `shaders/` の代わりに DIR を検証します |
| `--env NAME` | ローダーを指定します (`validate_shaders.py` はカンマ区切りで複数、`gl_compile_check.py` は 1 つ) |

`gl_compile_check.py` だけにあるオプション

| オプション | 内容 |
|---|---|
| `--section LIST` | プログラム名の先頭一致で絞ります (例 `shadow,gbuffers`) |
| `--world LIST` | ディメンションを指定します (例 `world-1,world1`) |
| `--gpu NAME` | NVIDIA の GPU が複数あるとき、番号か名前の一部で選びます |
| `--limits` | ドライバの上限値を表示します |
| `--report` | プログラムごとの使用数を表示します |
| `--warnings` | ドライバの警告も表示します |
| `--all-programs` | `program.*.enabled` で無効になるプログラムも検証します (既定では Iris と同じく飛ばします) |
| `--time` | 検証の代わりに、プログラムごとのコールドのコンパイルとリンクを測ります。毎回違う `#define` を足し、`--reps N` で N 回の中央値を取ります。プロファイル・ディメンションごとに 1 回ずつの合計、`latest` では Iris の ShaderKey と Sodium の地形パスの回数を掛けた合計も出します。後者は全変種がキャッシュを外すときの見積もりで、Iris の変換や変種ごとの本文の違いは含みません |
| `--change KEY=VALUE` / `--compare-shaders <変更前の shaders>` | 設定または版の違いで、glslang の前処理後の GLSL 本文が変わるプログラムと、有効・無効が変わるプログラムを列挙します。`--time` や `--iris-print` を付けると、変更後に新たにリンクする分だけ測ります。コメントの指令や uniform の値だけの違いは本文の変更に数えません |
| `--asm` | リンク後の NV のアセンブリの行・一時変数・ループの数を表示します (`--time` なしならアセンブリだけ)。時間は他の負荷で揺れますが、行数は揺れないので、変更の前後の比較に向きます。`--all-stages` で頂点・ジオメトリも数えます |
| `--ray [PATH]` | 既定値の代わりに保存した設定 (`Ray.txt`) で検証・計測します。PATH を省くと `$RAY_MC_DIR/shaderpacks/Ray.txt` |
| `--iris-print` | Iris と同じく glsl-transformer で印字し直した本文 (浮動小数に `f`、未使用の関数を消す) で `--asm` を取り、NVIDIA の最適化の打ち切り (回数が定数のループがあるのに `REP.S {n}` が 0 個) を警告します。本文の定数のループが消える関数・枝の中にしか無いと手前でも 0 個になるので、その時は回数 64 のループを 1 本足して、それにも回数が付かない時だけ打ち切り側とします。`--margin N` で、手前のプログラムに無害な式を N 個まで足して越えるまでの余裕も出します。打ち切りが疑わしいプログラムでは、回数 64 のループを足した本文で余裕を測るので、境界の直前では足したループ自体で打ち切り側に動くことがあります。本文・ドライバ・検査条件が同じプログラムの判定を再利用し、`--no-cache` で再検査します。Iris の jar は `RAY_IRIS_JAR` か `$RAY_MC_DIR/mods/iris*.jar`、JDK (javac) は `RAY_JAVA_HOME` か `JAVA_HOME` か PATH から取ります |
| `--cliff-only` | 開発用。`--iris-print` で元の本文の打ち切りだけを調べ、検出時に失敗にします。余裕は測りません。`--margin` で測る場合も、同じ最終ステージ・追加式の数・GPU/ドライバ・検査の版なら個々の測定を再利用します |
| `--jobs N` | `--iris-print` ではキャッシュされていないプログラムを別々の GL コンテキストで検査します (直接実行の既定は 1、rig は `check_jobs`)。`--time` のコンパイルとリンクは逐次のままです |

## リファクタの前後を比べる

`equiv_check.py` は、基準のコミット (`--base`、既定 HEAD) を `git archive` で `tools/.cache/equiv/` に展開し、作業ツリー (または `--new` のコミット) と同じ前処理・同じ GL コンテキストでリンクして比べます。前処理後の本文が同じプログラムはリンクせずに SAME とします

```powershell
uv run tools/equiv_check.py --gpu 1070                # 既定値・オーバーワールド
uv run tools/equiv_check.py --gpu 1070 --full         # 3 ディメンションと全プロファイル
uv run tools/equiv_check.py --text                    # glslang -E 後の本文 (コメント・空行・#line を除く) を比べる
uv run tools/equiv_check.py --gpu 1070 --layout       # SSBO のメンバーのオフセットと間隔を比べる (片方だけが宣言するブロックは違いに数えない)
uv run tools/equiv_check.py --base HEAD~1 --new HEAD -v
```

- 結果はプログラムごとに `SAME` / `DIFF` / `ERROR` / `ONLY_BASE` / `ONLY_NEW` で、DIFF か ERROR があると終了コードが 1 になります。`-v` で SAME も表示します
- バイナリには本文のハッシュなど、意味が同じでも変わるバイトがあります。基準の本文に違うコメントを足してリンクし直し、変わった位置を比べる対象から外します。コメント・関数名・未使用の関数や定数だけの変更は SAME、式や定数の値の変更は DIFF になります
- 並べ替えなどで意味が同じでもバイナリが変わることがあります。DIFF になったら、撮影して `pixdiff.py` で比べます
- 比べるのは同じ GPU とドライバの中だけです。`--filter`、`--profile`、`--world` で絞れます

## パスを 1 つだけ描く

`pass_preview.py` は、シェーダーを変えた直後に、そのパスだけを手元で動かして確かめます。ゲームの撮影の代わりではありません。入力はダミー (灰色の画像、0 の SSBO、既定の uniform) なので、見たい入力は `--tex` と `--u` で渡します

```powershell
uv run tools/pass_preview.py composite22 --gpu 1070 --tex colortex0=shot.png --tex depthtex0=depth.npy
uv run tools/pass_preview.py setup1 setup2 prepare prepare1 --gpu 1070 --save skyViewImg --set CLOUDS=0
uv run tools/pass_preview.py my_pass.fsh --size 1920x1080 --u rainStrength=1 --frames 8 --out out/x
```

- パスは `composite22` のような world0 の名前、`world-1/final` のようなフォルダ付きの名前、または `.fsh` / `.csh` のファイルです。複数を渡すと順に実行し、出力 (`/* RENDERTARGETS */` の colortexN と image) を後のパスが読みます。shaders/ の外の試験用ファイルでも `#include "/lib/..."` を使えます
- `shaders.properties` の `image.*` と `customTexture.*` を現在の設定で読み、image の形式と大きさ、sampler 名、ノイズなどのテクスチャの実物をそのまま使います。compute の dispatch は `workGroups` / `workGroupsRender` と local size から決めます
- 渡していない入力 (灰色にしたテクスチャと、値を決めていない uniform) は実行後に一覧で表示します
- `--tex` は `.png` と、高さ x 幅 x チャンネルの `.npy` を受け付けます。`--frames N` は全パスを N 回繰り返して `frameCounter` を進めます。`--profile` と `--set NAME=VALUE` で設定を変えます
- 結果は `tools/.cache/pass_preview/<最後のパス>_<名前>.png` (線形の値を sRGB にしたもの。`--ev` で露出) と `.npy` (生の float) に保存し、最小・平均・最大を表示します。`--save` で保存するテクスチャを選びます
- gbuffers と shadow は頂点を与えないので描けません

## ルックの LUT

LUT は表示の色 (トーンマップと sRGB エンコードの後) から表示の色への写像で、final が CDL の前に掛けます。形式と設定の番号は [docs/guides/profiles.md の「LUT」](../docs/guides/profiles.md#lut)

```powershell
uv run tools/gen_look_lut.py all                                         # 同梱の LUT を作り直す
uv run tools/gen_look_lut.py bake tools/look_luts/split_tone.json --out x.dat   # パラメーターから焼く (.dat = 33^3 RGBA16, .png = 32^3 ストリップ)
uv run tools/gen_look_lut.py from-cube my.cube --out shaders/textures/look/user_lut.png
uv run tools/gen_look_lut.py from-strip graded.png --out x.cube          # 加工したストリップ PNG を .cube / .dat に
uv run tools/gen_look_lut.py to-cube shaders/textures/look/film.dat --out film.cube
uv run tools/gen_look_lut.py preview --lut x.dat --in shot.png --out out.png    # 撮影した画面に CPU で掛けて比べる
uv run tools/gen_look_lut.py check shaders/textures/look/*.dat           # 大きさ・恒等からのずれ・隅の色
uv run tools/gen_look_lut.py test-swap-rb --out shaders/textures/look/user_lut.png  # 赤と青を入れ替える LUT (向きの確認用。終わったら all で戻す)
```

- パラメーター (`tools/look_luts/*.json`) は、色の混ざり (3x3)、色温度の転び、コントラスト (中間グレーを軸にした log2) とチャンネルごとのコントラスト、輝度帯ごとの彩度、Oklab の色相帯ごとの色相の回転・彩度・明るさ、暗部と明部の色付け、出力の黒と白の位置です。意味は `gen_look_lut.py` の `BakeParams`
- 新しい同梱の LUT を足すときは、JSON を足して `BUNDLED` と shaders.properties の `#if LOOK_LUT` に後ろの番号で足し、lib/settings/look.glsl と lang の LOOK_LUT の値もそろえます
- `.dat` はリトルエンディアンの uint16 で、赤が最速・次に緑・青の順 (.cube と同じ)。PNG のストリップは上の行が緑 0 で、ゲームで恒等と赤青の入れ替えの LUT を使って向きを確かめてあります

## 画像の画づくりを測る

`image_style.py` は、写真やスクリーンショット (参考画像) のトーン・色・質感・構図を数値にします。ルックの目標を決めるとき、好きな写真や撮影した画面を同じ物差しで比べるために使います。追加のパッケージは numpy と pillow だけです

```powershell
# 1 枚 1 行の metrics.csv / metrics.json と、中央値・四分位の aggregate.csv / summary.md を出す (フォルダは再帰)
uv run tools/image_style.py measure <画像かフォルダ>... --out <出力フォルダ> [--jobs 8] [--size 640] [--labels labels.csv]

# 測り直さずに集計だけやり直す (labels.csv を足したときなど)
uv run tools/image_style.py aggregate <出力フォルダ>/metrics.csv --labels labels.csv

# コンタクトシート (画像入力で目視する用)。--from-csv なら指標で並べ替えや絞り込みができる
uv run tools/image_style.py sheet <画像かフォルダ>... --out <出力フォルダ> --cols 6 --rows 4 --thumb 256
uv run tools/image_style.py sheet --from-csv <出力フォルダ>/metrics.csv --sort y_p50 --where scene_auto=night --label-metric y_p50 --out <出力フォルダ>
```

- 測るのは縮小した sRGB 画像 (見た目) です。輝度は Rec.709 の重みで、`y_p1` `y_p99` が黒と白の点、`gamma_mid` が中間調の持ち上げ (1 より大きいと暗い側)、`dark_ch` が霞みと浮いた黒の目安です。色は Lab の彩度 `chroma_*`、HSV の彩度 `sat_*`、色相 `hue000`-`hue330` (30 度刻みの割合)、白に近い無彩色の色かぶり `neu_*`、輝度の下位 20% / 中位 / 上位 20% の色の偏り `sh_*` `mid_*` `hi_*` (スプリットトーン)、空 `sky_*`、緑 `green_*` です。構図は地平線の高さ `horizon_y`、主題の位置 `sal_*` と三分割の交点との距離、空の割合、余白 `flat_frac`、左右対称 `sym_lr` です
- EXIF があれば焦点距離・F 値・シャッター・ISO・撮影時刻 (`hour`) も入ります。粒子 `noise_native` は原寸の中央 512 px で測ります
- `scene_auto` は数値だけの粗い場面分け (night / sky_landscape / green_nature / urban_detail / flat_closeup / other) です。目視で直すときは `file,scene` の CSV を `--labels` に渡します (`file` は拡張子なしのファイル名か `フォルダ/ファイル名`)
- 空・地平線・主題の位置は簡易な推定で、夜空や白い壁は空として拾えません。値の意味と限界は `image_style.py` の関数の説明を見てください

## ゲーム内で撮影する

Minescript を使うと、ゲームの外から「設定を変える -> シェーダーを再読み込み -> 決まった場所で撮影 -> ログを確認」を繰り返せます

以下はゲームを単独で使うときの直接操作です。共有のゲームは [rig.py](#撮影と検査をジョブで回す) にジョブを出してください

1. Minescript を導入し、`tools/minescript/ray_agent.py` と `ray_steps.py` をゲームディレクトリの `minescript/` にコピーします
2. ワールドに入り、チャットで `\ray_agent` と打って常駐させます
3. 環境変数 `RAY_MC_DIR` にゲームディレクトリを設定します (`mc.py` は `--game-dir` でも指定できます)
4. `tools/scenes.example.json` を `tools/scenes.json` にコピーし、テレポート先などの座標を自分のワールドに合わせて書き換えます

```powershell
$env:RAY_MC_DIR = "<ゲームディレクトリ>"

# 手順を直接送る
uv run tools/mc.py '[{"cmd": "time set noon"}, {"reload_shaders": true}, {"wait_frames": 10}, {"wait_frame_time": 3}, {"screenshot": "t1"}]'

# scenes.json のシーンを撮る (<game>/screenshots/<tag>_<シーン名>.png に保存されます)
uv run tools/run_scene.py noon night
uv run tools/run_scene.py --all --reload --tag before

# 設定を書き換える (次の再読み込みで反映されます)
uv run tools/shader_options.py set GI_MODE=0 LIGHT_SHADOWS=false

# 常駐を終わらせる
uv run tools/mc.py --stop
```

`mc.py` の結果には、ステップごとにかかった秒 (`sec`) が入ります。常駐がジョブを 10 秒受け取らないときは、`--timeout` まで待たずに止まります

設定や版の違いを比べるときは `ab_scene.py` を使うと、場面の準備 (テレポート・召喚・待ち) が 1 回で済みます。版ごとに再読み込みして撮り、2 周目は逆の順 (A B B A) で撮ります

```powershell
# 始めの Ray.txt (base) と、雲を消したもの (c0) を noon と water_noon で比べる
uv run tools/ab_scene.py noon water_noon --variant base= --variant c0=CLOUDS=0 --tag cl --out ab_cl
# パックのフォルダ (shaderpacks/Ray のジャンクションの先) を替えて比べ、frame_ms も測る
uv run tools/ab_scene.py noon --variant old=dir:<フォルダ> --variant new=dir:<フォルダ> --fps 4 --out ab_ver
# 同じフォルダで設定だけ替える (区切りは ; と , のどちらでもよい。PowerShell では --variant の値を引用符で囲む)
uv run tools/ab_scene.py noon --variant "a=dir:<フォルダ>;GENERIC_LIGHT=false;DEBUG_VIEW=3" --variant "b=dir:<フォルダ>;GENERIC_LIGHT=true" --out ab_set
```

`ab_scene.py` は版ごとに Ray.txt を全部書き直し、再読み込みの後に Iris が書き直した Ray.txt を読んで、上書きが残っているかを確かめます (パックに無い設定や不正な値は警告と report.md に出ます)。ジャンクションの付け替えは、新しいものを別名で作ってから置き換えるので、失敗しても今の先が残ります。終わりに本体へ戻せなかったときは大きなエラーで止まり、手で戻す命令を表示します

再読み込みから撮影までの待ち (`--settle`) は既定 6 秒です (昼・夜とも、再読み込みの後は約 3 秒で画面の明るさが 1% 以内に落ち着きます)。待ちは壁時計ではなく、新しいフレームを `--settle-frames` 枚 (既定 10) 数えた後の Iris の `frameTimeCounter` (再読み込みで 0 に戻る) で測ります。壁時計で待つと、パイプラインの作成が速い版 (ドライバのキャッシュにある版) は作成の直後の詰まりと待ちが重なって最初のフレームを撮り、霧・葉・波の動きの位相も版ごとにずれて、版の差のように見えます。手順を直接送るときは `{"wait_frames": 10}` と `{"wait_frame_time": 6}` を使います。`--out` に、差の表と frame_ms と時間の report.md と、シーンごとの比較シート (版を並べ、差を 8 倍した画像を添える) を書きます。前後の差が揺れの基準と同じ程度なら、見た目は変わっていません

`run_scene.py` は、各シーンの撮影の直前と後片付けの後に、落ちたアイテムと経験値オーブを消します (`tag=ray` のものは残す)。後片付けの間はブロックのドロップを止めるので、壊したたいまつなどが光源として写り込みません

## 撮影と検査をジョブで回す

Windows で同じ PC を複数人・エージェントが使うときは、ゲームを直接操作せずに `rig.py` へ JSON を渡せます。`tools/rig.example.toml` を `tools/rig.toml` にコピーし、検査の枠と、使う場合だけゲームのフォルダ・場面を設定します。`shaders/` を含むパックへの `shaderpacks/Ray` ジャンクションと常駐の `ray_agent` が必要です。ゲームが空いていてユーザーの設定・パックが読み込まれているときに `rig baseline <ゲーム名>` を 1 回実行します

```powershell
uv sync
# 本体の直下で実行。別の worktree からは --project とスクリプトに本体のパスを指定
uv run --project . tools/rig.py baseline example
uv run --project . tools/rig.py submit job.json --dry-run  # 資源・制限時間・最初の手順を表示
uv run --project . tools/rig.py submit job.json           # ID を受け取ったら戻る
uv run --project . tools/rig.py wait <ID>                 # エージェントはバックグラウンドで待つ
uv run --project . tools/rig.py status                    # 待ち・実行中・空き。status <ID> で個別の記録
uv run --project . tools/rig.py result <ID>               # 完了結果の JSON を読む
uv run --project . tools/rig.py cancel <ID>               # 次の tick を待たず実行役を止める
```

検査の例 (`verify` の検査 1 つが子ジョブ 1 つ):

```json
{"task":"check1","flow":"verify","priority":1,"tree":".","ref":"main","checks":[
  {"kind":"validate"},{"kind":"gl","args":["--section","final"]}
]}
```

同じ場面の比較例 (`compare` は既定 2 周、A B B A の順):

```json
{"task":"shot1","flow":"compare","scenes":["noon"],"variants":{
  "A":{"tree":".","ref":"main"},"B":{"tree":"../ray-candidate","set":{"CLOUDS":0}}
}}
```

- `tree` や撮影設定の相対パスは本体の作業ツリーが基準です。`ref` はコミットまたは枝の名前で、省略すると受け付け時点の未コミット・未追跡 (無視指定を除く) も使います。別の担当の変更がある本体では `ref` を指定してください
- 撮影のみの `compare` (`fps` が省略か 0) は `game: "any"` が既定です。`any` は指定した場面がすべてあり、基準を保存済みのゲームから空いている方を選びます。ワールドを固定したいときはゲーム名を指定してください。ほかの撮影・計測フローは `game` を明示します。場面は `{"name":"name","steps":[...],"after":[...],"capture":[...]}` でも書けます。`extra.before` / `extra.after` は準備と片付けの手順 (配列または JSON ファイルのパス) です。版の切り替え・再読み込み・fps は手順に直接書けません
- スパイグラスや Zoom MOD の拡大は、キーを離すと戻ります。拡大を保ったまま撮るには、場面の `capture` に `{"key": "use", "sec": 3.0, "shot": "{name}"}` のように `shot` 付きのキーの手順を書きます。押したまま `sec` 秒待って撮り、それから離します。`key` (`use` など) と `key_bind` (`zoomify.key.zoom` などのキー割り当て名) を一緒に書くと両方を押したままにでき、スパイグラスの上に Zoom MOD の倍率を重ねられます。`tools/minescript/ray_steps.py` を変えたら、ゲーム側の `minescript/` にコピーします
- 撮影のみの `compare` の再提出に `"coalesce": true` を付けると、同じ依頼元・目的・版・条件・順番の待機ジョブがある場合に、そのジョブ ID が返ります。まだ実行していない撮影を一つにまとめたいときに使います
- `settings` は `baseline` (既定)、`default`、または Ray.txt のパス。ジョブの `set`、版の `set` の順で重ねます。`compare` は `fps` を足すと撮影後に計測し、`loop: "variant"` を指定すると版ごとにまとめて場面を回ります。`abba` は撮影せずに frame_ms を計測し、`reload_time` は再読み込みを計測します (`cold` の既定は `true`、専用行のある版が必要)
- 静止した同じワールドで候補を撮り直すときは、撮影のみの `compare` に `"reuse_shots": {"base": "<基準を撮影したジョブ ID>"}` を指定すると、`base` の各周の PNG を再利用できます。同じゲーム、版のスナップショット、設定、場面の手順、周回・待機条件、撮影のピクセル寸法が必要です。ゲーム環境の記録 (ログの世代、MOD・リソースパック・設定ファイル等) も照合します。連写・途中撮影や、ゲーム環境の記録がない古い結果は撮り直します。ワールド内の状態を同じ手順で揃えられる場面に使い、結果と比較表で再利用元を確認できます
- `abba` の `loop: "variant"` で `"reuse_pipeline": true` を指定すると、連続する同じ版の再読み込みを省きます。A B B A の順、場面の準備、`fps_wait`、計測の長さはそのままです。各サンプルで履歴を初期化して測る場合は既定の `false` を使います
- Windows のシングルプレイでは、同じゲームセッションで同じシェーダー・設定・ディメンションを再読み込みし、Iris の処理が 60 秒を超えた場合、ジョブ終了後にゲームを再起動します。通常約 3 秒、キャッシュが効かないと約 340 秒だった差を使う判定です。初めての組と `cold=true` は判定から外し、次のジョブは復元と `ray_agent` の起動が終わってから始めます
- 次のジョブが撮影・計測より先に自身のパックを読むときは、基準パックへの Iris の再読み込みを省いて同じゲームを渡します。場面の後片付けとディスク上の Ray.txt・パックのリンクは毎回戻します。次が割り当たらないときや、版を切り替える前に撮影や次元移動をするジョブの前、`rig restore` では基準パックを読み直します
- ゲームジョブの `result.json` には `timing` (展開・切り替え・設定・場面準備・撮影・計測・復元などの秒)、`reloads[].steps_sec` (Iris 呼び出し・フレーム待ち・安定待ちの秒) が入ります。基準パックへの再読み込みを省いた場合は `restore.handoff` に次のジョブ ID が入ります
- frame_ms の判定に使うゲームだけ `[games.<名前>]` に `perf = true` を設定します (既定 `false`)。`abba` と `fps > 0` の `compare` はこの設定のあるゲームに限ります。撮影のみの `compare` と `reload_time` は制限しません
- Windows の frame_ms 計測は、ゲームの窓の前後関係や大きさを変えません。計測中だけゲームのプロセスに掛かる実行速度の絞りを外し、優先度を通常より一段上 (ABOVE_NORMAL) にします。既にそれ以上なら優先度は維持し、計測後は元に戻します。最小化中や、計測中にフォーカス・最小化・窓の大きさが変わった場合、その計測は失敗です。`perf_size` で窓のクライアント領域の期待する幅・高さを指定できます。未指定なら最初の計測窓の寸法を使います。`perf_reference` には `options.txt`、`config/iris.properties`、`config/sodium-options.json` を保存したディレクトリを指定できます。未指定なら最初の計測窓の設定を基準にします。異なる設定は自動で上書きせず、揃えてから測り直します。採用した窓の FPS サンプルと上限は `result.json` の `frame_samples` に残ります
- Windows で rig がゲームを使用している間は、バックグラウンドの Minecraft のクライアント領域と一致するカーソルの制限を解除します。窓を前面にしたり、カーソルを移動したりはしません。解除回数は `result.json` の `cursor_clip.released` に残ります
- 検査の `kind` は `validate` / `gl` / `iris_print` / `check_slots` / `link_time` / `equiv` / `custom`。gl 系で Ray.txt を当てるには `ray` にパスか `baseline:<ゲーム名>` を指定します。`equiv` でコミットを比較するときは `args` に `--base <比較元>` を指定します。`custom` は信頼できるコマンドだけを `cmd` (引数の配列) に書き、`weight` (1 または 2)、`timeout_min`、必要なら `short` を指定します。`after` に先行ジョブの ID を並べると、その成功を待ちます
- `validate` と `check_slots` は担当をまたいで検証済みの本文を再利用します。`[host]` に `shared_validation_cache = false` を指定すると担当ごとのキャッシュに戻ります。同じ本文でも検証し直すときは `args` に `--no-cache` を指定します
- `validate` / `gl` / `iris_print` / `check_slots` では `"args": ["--changed", "<比較元>"]` で対象を絞れます。比較元は提出時にコミットへ固定します。`iris_print` は既定で余裕を 32 まで測り、開発用に `"args": ["--cliff-only"]` を指定すると打ち切りだけを調べます
- `priority` は -2〜2 の整数 (既定 0、高い方が先、`verify` の子にも適用)。同じ優先度なら実行可能になった順です。`aging_minutes` (既定 30 分) 以上待ったジョブは優先度にかかわらず先に並び、必要な資源を空けて待ちます。この時、重さ 2 の検査は、短い検査に使用中か空きの 1 枠を残せるなら `reserve_short` の未使用分も借りられます。既に走っているジョブは追い越しのために止めません
- `link_time` は `"args": ["--filter", "deferred10"]` のように、反復込みで 1〜4 本・1 プロファイル・1 ディメンションに分けます。GPU・版・ディメンション・設定が同じ少数のパスを一度の排他区間で測る場合は、`--filter` の代わりに検査へ `"filters": ["<名前の一部>", "<別の名前の一部>"]` を指定します。各版につき反復込みで合計 4 本までです。比較先は `against` に `tree` / `ref` を指定します。門の待ち時間はジョブの上限に含めません。停止を確認できなかった検査は `result.json` の `gate_warnings` に記録するので、計測結果を使う前に確認してください
- `check_slots --intervals --all` は通常の検査枠を使います
- `frame_ms`・再読み込み時間・リンク時間の計測中は、検査が起動した Java も含めて検査を一時停止します。撮影だけの時間は止めません。`wait` は成功 0、失敗 1、`--timeout-min <分>` (例: `--timeout-min 3` は 180 秒) を超えた時は 2 を返します。この上限は `wait` 自体にだけ適用されます。画像・比較シート・検査ログは `tools/.rig/jobs/<ID>/` に集まります
- `status` は空きゲームごとに、実行可能な待ちと依存待ちを区別して表示します。空いていても対象ジョブが無ければ異常ではありません。空きについての通知は送りません

本体の `tools/rig.py` を共通で使い、管理者は本体の直下で `uv run --project . tools/rig.py tick` をタスクスケジューラなどで 5 分ごとに実行します。消えた実行役を回収し、ゲームを戻せなければ `hold` にして次の操作を止めます。原因を取り除いたら `rig restore <ゲーム名>` で復元して確認します。設定ファイルは `RAY_RIG_CONFIG` で変更できます

実行中の撮影・計測を `cancel` すると、実行役をその場で止め、ゲームを復元します。ゲームがすでに受け取った操作は中断せず、終わってから設定を戻すため、復元には時間がかかることがあります

`session` と `notify_command` を設定すると、完了から既定 30 分 (`notify_after_minutes`) たっても受け取られていないジョブ ID を、tick 1 回につき担当セッションごとに 1 通で知らせます。完了後の `wait`・`status <ID>`・`result <ID>` は受け取り済みになり、親ジョブを受け取ると子も済みになります。結果ファイルを直接読む場合はファイルシステムが記録したアクセス時刻で判定します。アクセス時刻が無効・遅延する環境では `result <ID>` を使ってください

受け取り済みの古いジョブの成果物を整理するには、管理者がジョブの記録で終了と `fetched_at` を確認し、画像・比較シート・レポート・ログを ID ごとに別の保管先へ移します。待機・実行・復元中のジョブには触れず、依存先の確認や結果の参照に使う `jobs/<ID>.json` と `jobs/<ID>/result.json` は残してください

スクリプトのテストは、ゲームや GPU を使わず `uv run pytest tools/tests` で実行できます

## リポジトリに含めないもの

| パス | 理由 |
|---|---|
| `tools/glslang/` | 各自がダウンロードして置く外部ツールのため |
| `tools/.cache/` | 検証結果のキャッシュで、環境ごとに内容が変わるため |
| `tools/scenes.json` | 座標が自分のワールドに依存するため。雛形は `scenes.example.json` です |
| `tools/rig.toml`、`tools/.rig/` | ゲームの場所や通知先、ジョブの状態と結果。設定の雛形は `rig.example.toml` です |
