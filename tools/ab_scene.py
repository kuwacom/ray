"""
# ab_scene
設定や版の違いを、同じ場面に立ったまま撮り比べる。場面の準備 (tp・召喚・待ち) を 1 回にし、
版ごとに再読み込みだけをして撮る。揺れの基準 (同じ版の 2 回の差)、前後の差、比較シートを 1 回で出す

### 使い方
- uv run tools/ab_scene.py noon cave_torch --variant base= --variant gi0=GI_MODE=0 --tag gi --out <dir>
- uv run tools/ab_scene.py noon --variant old=dir:<パックのフォルダ> --variant new=dir:<フォルダ> --fps 4
- --variant 名前=指定。指定は空 (始めの Ray.txt のまま)、KEY=V,KEY=V (始めの Ray.txt に上書き)、
  dir:<フォルダ> (shaderpacks/Ray のジャンクションの先を替える。終わったら戻す)、dir:<フォルダ>;KEY=V,KEY=V の組み合わせ
  (区切りの ; と , はどちらでもよい。フォルダに ; と , は使えない。PowerShell では --variant の値を引用符で囲む)
- 版ごとに Ray.txt を全部書き直し、再読み込みの後に Iris が書き直した Ray.txt を読んで、上書きが残っているか確かめる
  (残っていなければ警告。パックに無い設定か不正な値)
- 順番は 1 周目が並べた順、2 周目が逆順 (A B B A)。時間とともに変わるもの (温度・フレームの時間) の偏りを打ち消す
- 撮影は <game>/screenshots/<tag>_<シーン>_<版><周>.png。--out に report.md (差の表・frame_ms・時間) と sheet_<シーン>.jpg

### 揺れの基準
- 版ごとに 2 周の差 (再読み込みをはさんだ同じ設定の差) を出す。前後の差がこれと同じ程度なら見た目は同じ
"""

import argparse
import os
import re
import sys
import time
import traceback
from contextlib import nullcontext
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parent))
from lib.game.flows import Context, Variant, run_flow  # noqa: E402
from lib.game.pack_link import junction_target, restore_junction, same_path, set_junction  # noqa: E402,F401
from lib.game.report import wait_files, write_report  # noqa: E402,F401
from lib.game.scenes import load_scenes  # noqa: E402
from lib.game.session import GameSession, Restore, same_value  # noqa: E402,F401
from mc import send_job  # noqa: E402
from shader_options import load_defaults, option_warning, read_options  # noqa: E402

ROOT = Path(__file__).resolve().parent

# 設定の区切りは ; と , のどちらでも受ける。dir:<フォルダ>;A=1;B=2 の ; 以降を 1 つの KEY=V として読むと
# 値が 1;B=2 になって Ray.txt に書かれ、Iris は不正な値を黙って捨てるので上書きが全部効かなかった
SET_SEPARATOR = re.compile(r"[;,]")
SET_ITEM = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)=([^\s=]+)")


def parse_variant(text: str) -> tuple[str, str | None, dict]:
    if "=" not in text:
        raise SystemExit(f"--variant は 名前=指定: {text}")
    name, spec = text.split("=", 1)
    items = SET_SEPARATOR.split(spec)
    folder = None
    if spec.startswith("dir:"):
        folder, items = items[0][4:], items[1:]
        if not (Path(folder) / "shaders").is_dir():
            raise SystemExit(f"dir: のフォルダに shaders/ が無い ({name}): {folder}")
    sets = {}
    for item in filter(None, (s.strip() for s in items)):
        m = SET_ITEM.fullmatch(item)
        if not m:
            raise SystemExit(f"設定は KEY=V ({name}): {item}")
        sets[m[1]] = m[2]
    return name, folder, sets


def main() -> None:
    p = argparse.ArgumentParser(description="同じ場面に立ったまま、版・設定を替えて撮り比べる")
    p.add_argument("scenes", nargs="+")
    p.add_argument("--variant", action="append", required=True, help="名前=指定 (2 つ以上)")
    p.add_argument("--tag", default="ab")
    p.add_argument("--rounds", type=int, default=2, help="周の数。2 以上で揺れの基準が出る")
    # 再読み込みの後、自動露出と TAA の履歴がそろうまでの待ち。run_scene の再読み込みの後の待ち (6 秒) と同じ
    # 壁時計で待つと、パイプラインの作成が速い版 (ドライバのキャッシュあり) は作成の後の最初のフレームの詰まりと待ちが重なり、
    # 履歴・露出が溜まる前の 1〜数フレーム目を撮る。また霧・葉・波は frameTimeCounter で動くので、版ごとに位相がずれる (mv-s2dbg)
    # 新しいフレームを数えた後、Iris の frameTimeCounter (再読み込みで 0) が settle 秒になった所で撮る
    p.add_argument("--settle", type=float, default=6.0, help="再読み込みから撮影までの frameTimeCounter の秒")
    p.add_argument("--settle-frames", type=int, default=10, help="再読み込みの後、settle の前に待つ新しいフレームの数")
    p.add_argument("--fps", type=int, default=0, help="撮影の後に fps ステップを N 回 (frame_ms を版ごとに比べる)")
    p.add_argument("--crop", help="シートの切り出し x0,y0,x1,y1[:倍率] (既定は縮小した全体)")
    p.add_argument("--out", type=Path, help="report.md とシートの置き場 (既定 ./ab_<tag>)")
    p.add_argument("--timeout", type=float, default=900.0, help="1 ジョブの上限秒 (cold の再読み込みを含む)")
    args = p.parse_args()

    if not os.environ.get("RAY_MC_DIR"):
        raise SystemExit("RAY_MC_DIR を指定する")
    game = Path(os.environ["RAY_MC_DIR"])
    variants = [parse_variant(v) for v in args.variant]
    names = [v[0] for v in variants]
    if len(variants) < 2 or len(set(names)) != len(names):
        raise SystemExit("--variant は名前の違うものを 2 つ以上")
    conf = load_scenes(ROOT / "scenes.json")
    unknown = [s for s in args.scenes if s not in conf["scenes"]]
    if unknown:
        raise SystemExit(f"scenes.json に無い: {unknown}")
    out = args.out or Path(f"ab_{args.tag}")
    out.mkdir(parents=True, exist_ok=True)
    crop, scale = None, 1
    if args.crop:
        box, _, s = args.crop.partition(":")
        crop, scale = tuple(int(v) for v in box.split(",")), int(s or 1)

    session = GameSession(game, conf, args.timeout, send_job, standalone=True)
    header, original = read_options(session.ray_txt)
    baseline = (session.ray_txt.read_text(encoding="utf-8").replace("\n", os.linesep).encode()
                if session.ray_txt.exists() else None)
    defaults = load_defaults()
    for name, _, values in variants:
        for key, value in values.items():
            if warning := option_warning(defaults, key, value):
                print(f"{warning} ({name})", file=sys.stderr)
    home = None
    if any(folder for _, folder, _ in variants):
        try:
            home = Path(junction_target(session.link))
        except OSError as error:
            raise SystemExit(f"{session.link} がジャンクションでない (前の中断で消えた?): {error}。本体へ手で戻す: mklink /J <link> <本体>")
    session.restore = Restore(baseline, home, lambda: True)
    packs = {name: Variant(Path(folder) if folder else home, header, original | values, values)
             for name, folder, values in variants}
    spec = vars(args) | {"scene_order": args.scenes, "loop": "scene", "crop": crop, "scale": scale}
    context = Context(nullcontext, lambda: args.timeout, lambda _: None, lambda _: None)
    result = {"reloads": [], "frame_ms": []}
    started = time.time()
    try:
        with session:
            timing, expected = run_flow(session, context, "compare", spec, args.tag, packs, result)
    finally:
        if problems := session.restored.get("errors"):
            # SystemExit が途中の例外を隠さないよう、先に出す
            if sys.exc_info()[1] is not None:
                traceback.print_exception(sys.exc_info()[1])
            banner = "!" * 70
            print("\n".join(["", banner, "ab_scene: 後始末に失敗した。ゲームの状態を確かめる", *problems, banner]), file=sys.stderr)
            raise SystemExit(1)
    print(write_report(out, args.tag, spec, names, expected, lambda stem: game / "screenshots" / f"{stem}.png",
                       result["frame_ms"], time.time() - started, timing, session.logs, session.override_warnings, labels=args.variant))


if __name__ == "__main__":
    main()
