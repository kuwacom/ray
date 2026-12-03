Iris 向け Minecraft シェーダーパック Ray のリポジトリ。人間向けの説明は [README.md](README.md)、設計は [docs/architecture.md](docs/architecture.md)

## 構成

- `shaders/`: パック本体
  - `lib/`: 共有コード。`light` (ブロックライト) / `sky` (大気・雲・フォグ) / `surface` (マテリアル・影・GI・反射・水) / `post` (カメラ・ポストプロセス) と、共通部の `common` / `buffers` / `ids`
  - `program/`: 各パスの本体。`light` / `sky` / `surface` / `post` のモジュールごとのフォルダに置く (`common/` は全画面の頂点シェーダー)。Iris のプログラム名との対応と、設定で止める `program.*.enabled` は `tools/gen_wrappers.py` の表
  - `world0/`, `world-1/`, `world1/`: ディメンションと本体のマクロを定義して本体を include するだけのラッパー。手で編集せず `uv run tools/gen_wrappers.py` で生成する (`shaders.properties` の `BEGIN GENERATED program enables` の間も同じ。プログラムを止める条件は `DISABLED` の表に足す)
  - `lib/settings.glsl`: 設定の入口。設定の定義は `lib/settings/` に lib のモジュールごとのファイルで書く。素の既定値は「高」(HIGH) プロファイルと一致させる。`lib/settings/bool_refs.glsl` は `uv run tools/gen_settings.py` で生成する
- `tools/`: 生成・検証・ゲーム内デバッグのスクリプト ([tools/README.md](tools/README.md))
- `docs/`: 設計資料

## 変更したら必ず検証する

Python は uv で管理している (`pyproject.toml`, `uv.lock`)。最初に `uv sync` を実行し、スクリプトは必ず `uv run` で起動する。グローバルの Python に pip で入れない

- 編集の途中: `validate_shaders.py --changed <基準>` と `gl_compile_check.py --changed <基準>`。必要に応じて変更した設定、`check_slots.py --intervals --changed <基準>`、`gl_compile_check.py --iris-print --cliff-only --changed <基準>` も見る
- 合流の前: 絞り込みなしで既定の構文・実機 GL を検証し、変更した設定・ディメンション・旧ローダーの経路も確かめる
- 長い検査: 設定や共有資源を変えたときや配布前は絞り込みなしの `--full`。大きなパスは極限++や実際の設定で `--iris-print --margin 32`、描画性能の採否は ABBA で確認する

```powershell
uv run tools/validate_shaders.py          # glslang でコンパイル + 静的チェック (既定値・world0)
uv run tools/validate_shaders.py --full   # 設定やプロファイルを変えたとき
uv run tools/gl_compile_check.py          # 実機のドライバで compile + link
uv run tools/validate_shaders.py --env 1.7.6   # ローダーを 1 つだけ (latest / mid / 1.7.6。既定は 3 つとも)
uv run tools/gl_compile_check.py --env 1.7.6   # 同じローダーの本文を実機のドライバで (既定は latest)
uv run tools/gen_capabilities.py --check  # 能力と機能の生成物が最新か (validate_shaders.py も見る)
uv run tools/check_slots.py --intervals --all  # colortex の論理名の区間の外の使用
uv run tools/gl_compile_check.py --iris-print --gpu "<描画の GPU>" --ray --margin 32   # GPU の指定例: 1070。大きなパスを変えたときに NVIDIA の最適化の打ち切りと余裕を確認する
```

glslang は `RAY_GLSLANG`、PATH、`tools/glslang/bin/glslang.exe` の順に探す

`validate_shaders.py --full` (約 2 万 3 千組) は、前処理の後の本文が同じ組を 1 回だけ glslang に掛け、1 回の起動に複数のファイルを渡す。並列数 (`--jobs`) の既定は物理コア数まで (最大 8)。キャッシュなしの最初の 1 回は jobs 1 で約 15 分、既定の並列で約 4 分で、前回と同じ本文はキャッシュ (`tools/.cache/`) で飛ばす

共有の Windows 環境では、撮影・計測・重い検証を [rig.py](tools/README.md#撮影と検査をジョブで回す) にジョブとして出す。本体の `tools/rig.py` を使い、別の作業ツリーを調べるならジョブの `tree` と必要に応じて `ref` を指定する。単独で直接実行する場合も、ゲームの再読み込みと重い検証・計測 (`validate_shaders.py --full`、`gl_compile_check.py --time`、`equiv_check.py --full` など) を重ねない

## はまりやすい制約

- `*.properties` は ASCII のみ。Iris は ISO-8859-1 で読むので、日本語はコメントでも前処理を壊す
- image uniform は 1 ステージ 8 個まで (NVIDIA)。`lib/buffers/images.glsl` は opt-in なので、使う `IMG_*` だけを `common.glsl` の宣言の前に `#define` する
- SSBO 3 のコースティクスのタイルを読み書きする本体だけ `SSBO_LIGHT_BINS_TILES` を `#define` する。大きな配列の宣言を使わない本体に入れるとリンクが遅くなる
- `lib/` と `program/` のファイルは、使う記号の定義元を `//@include "/lib/..."` の行で宣言する (読む順番に頼らない)。lib のファイルには `#include` を書かない。コメントの中にも `#include` で始まる行を書かない (Iris は `#include` の行をコメントや `#if` の中でもガードを見ずに毎回差し込むので、lib 同士が include すると本文が数十倍に膨らみ、読み込みが遅くなる)。本体の `#include` は `uv run tools/gen_includes.py` が宣言から生成する (`BEGIN GENERATED includes` の間。手で編集しない)。lib の宣言はガードの直後にまとめ、本体の宣言は opt-in の `#define` の後にまとめる。ガード名はパスから決める (`lib/sky/fog.glsl` は `SKY_FOG_GLSL`)。宣言の漏れと生成の古さは `tools/include_deps.py` と validate_shaders.py が検出する
- compute の `workGroups` / `workGroupsRender` はリテラルで書く (式・マクロ不可)。`setup` は 1x1 の画面として dispatch されるので、絶対の `workGroups` を使う
- `/* RENDERTARGETS: 0,1,2 */` の `,` の後に空白を入れない (Iris が数として読めず失敗する)
- `iris_`・`irisMain`・`moj_import` で始まる識別子は使わない (Iris の内部用で、読み込みが失敗する)
- GLSL の予約語 (`packed`・`sample`・`input`・`filter`・`common` など) を変数名に使わない。glslang は通すが実機のドライバで読み込みが失敗する (一覧は docs/shader-guidelines.md の移植性)。`gl_compile_check.py` で確かめる
- 光の量を絶対の小さな値 (`1e-6` など) で割る・比べるときは `PHYSICAL_DARKEST` を掛ける。現実の光の比 (EXPOSURE_PHYSICAL_LIGHT) は光を 2^-8 以下にするので、固定の下限だと暗い夜に比が潰れる。暗い値を持つ所 (夜空・最低限の光・floodfill) は fp16 / r11f の非正規化数の刻みにも注意する (floodfill は `floodToStore` で範囲をそろえた)
- シーンの HDR の fp16 のバッファ (docs/architecture.md の表で「P 倍」) は pre-exposure で持つ (`lib/common/pre_exposure.glsl`)。書く所は `hdrToStore`、読む所は `hdrFromStore`、書くパスより前に読む (前のフレームの値) なら `hdrFromStorePrev`。読みの通し忘れは `tools/check_slots.py` (validate_shaders.py) が見つける。新しい書き手は現実の光の比 ON の夜で確かめる
- ローダーの版で分けるときは、`tools/capabilities.py` の表に能力 (`CAP_*`) と機能 (`FX_*`) を足して `uv run tools/gen_capabilities.py` で生成し、本体は `FX_*` だけを見る (`//@include "/lib/settings/capabilities.glsl"`)。`MC_VERSION` / `IRIS_VERSION` / `MAX_COLOR_BUFFERS` を生成物の外に書くと validate_shaders.py が落とす
- 古い Iris (1.7) と Oculus でも読めるように書く。新しく使う colortex は 0〜15、`bufferObject` の添字は 8 まで、image の pixel type は Iris 1.7 の列挙にあるもの。validate_shaders.py がローダーごとに検査する (colortex16 以上は失敗)。時間で分け合う colortex は lib/buffers/slots.glsl の論理名と区間で使う
- カスタム image (`image.*`) は Iris の上限 16 個をすべて使っている。足すときは既存のものを分け合うか、colortex か SSBO で代える
- 大きなパス (composite2 など) は NVIDIA のコンパイラの最適化の打ち切りの限度に近い。超えるとループの解析と定数の配列の畳み込みが全体で止まり、数 ms 遅くなる。Iris の印字し直しで結果が変わるので、素の本文の検査では見つからない。重い関数を呼ぶ所ごとに展開しない。確かめ方と避け方は docs/shader-guidelines.md の「最適化の打ち切り」、検査は `gl_compile_check.py --iris-print`
- 設定で決まる分岐は `#if` / `const` で書き、uniform で分岐しない (実行しない側もリンクされ、レジスタも両側の多いほうになる)
- グローバルの `const` を uniform で初期化しない。NVIDIA は通すが仕様では誤りで、他社のドライバでは落ちる
- 書き方の判断 (パスを分けるかまとめるか、表の置き場所、リンクの時間、資源の上限、エラーの行の調べ方) は [docs/shader-guidelines.md](docs/shader-guidelines.md)
- `block.properties` / `item.properties` / `entity.properties` と `lib/ids/{block,light,entity,reflector}_ids.glsl`、`lib/light/light_table_data.glsl` などは `tools/gen_block_properties.py` (表は `tools/id_tables.py`) から生成する。手で編集しない。光源の追加は `LIGHTS`、反射体の追加は `REFLECTORS` に 1 行。模様に使うテクスチャを足したら `tools/gen_reflector_maps.py` で先に凹凸と抜きを採取する
- 設定を足したら `lib/settings/` の該当モジュールのファイル (`gen_settings.py` も実行)、`shaders.properties` (画面と `profile.*`)、`lang/en_US.lang`、`lang/ja_JP.lang` をそろえる。漏れは validate_shaders.py が検出する
- 設定・関数・定数の名前は docs/architecture.md の「命名」に従う。保存済みの設定の名前と番号は変えない
- バッファ・ID の割り当てを変えたら docs/architecture.md の表も直す。設定の表 (architecture.md の設定とプリセット、docs/settings.md) は `gen_settings.py` が生成する

## コードの書き方

- コメントは日本語で、文末に「。」を付けない。何をしているかより、なぜそうしているかを書く
- マジックナンバーは定数にする。重い機能は `#ifdef` で丸ごと外し、パス単位では `program.*.enabled` で止める
- 他のシェーダーパックのコードは持ち込まない。手法を参考にしたら CREDITS.md に出典を書く

## コミット

- メッセージは「種類: 件名」 (feat / fix / update / refactor / docs / merge / ci など)。速く・軽くする変更も `refactor` (`perf` は使わない)。小さいものは件名だけ、大きめのものは本文に「何をしたか」を箇条書きで (diff で分かることは書かない)

## ゲーム内での確認

Minescript 経由で、設定変更・シェーダー再読み込み・撮影・ログ確認を CLI から回せる。手順は [tools/README.md](tools/README.md#ゲーム内で撮影する)

共有のゲームは [rig.py](tools/README.md#撮影と検査をジョブで回す) で操作する。次の直接操作は単独利用の場合だけ

```powershell
$env:RAY_MC_DIR = "<ゲームディレクトリ>"
uv run tools/shader_options.py set KEY=VALUE
uv run tools/run_scene.py <シーン名> --reload --tag <tag>   # <game>/screenshots/<tag>_<シーン名>.png
```

撮影結果を見るときは `latest.log` のシェーダーエラーも確認する (`mc.py` が該当行を表示する)

ゲームの `screenshots/` の中のユーザーのファイルは消さない・動かさない。ゲームのスクリーンショット (`2026-08-02_12.34.56.png` の形)、`full_` で始まるファイル、`full/` フォルダ (Fabrishot の高解像度) が該当する。後片付けで消してよいのは、自分の撮影で作ったと名前 (`--tag` など) で確かめられるファイルだけで、ワイルドカードや再帰で `screenshots/` を消さない。迷ったら消さずに聞く
