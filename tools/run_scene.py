"""
# run_scene
tools/scenes.json の定点シーンを ray_agent 経由で再現して撮影する

### 使い方
- uv run tools/run_scene.py noon cave_torch            指定シーンを撮影
- uv run tools/run_scene.py --all --reload --tag v2    シェーダー再読み込み後に全シーンを撮影
- 撮影結果は <game>/screenshots/<tag>_<scene>.png
- 流れは setup -> (シーン -> capture -> after) x N -> teardown。詳細は tools/README.md
"""

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

from lib.game.scenes import (DROP_CLEAR, NO_TILE_DROPS, RESTORE_TILE_DROPS, after_steps, dimension_of,
                             load_scenes, named_steps, scene_parts)

ROOT = Path(__file__).resolve().parent


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("scenes", nargs="*")
    p.add_argument("--all", action="store_true")
    p.add_argument("--reload", action="store_true", help="撮影前に Iris のシェーダーを再読み込みする")
    p.add_argument("--tag", default="scene")
    # ネザー・エンドで設定を変えて再読み込みを繰り返す時に、最後のシーンの後もそのディメンションに留まる
    p.add_argument("--stay", action="store_true", help="最後のシーンの後もネザー・エンドに留まる")
    # シーン数が多いと再読み込み込みで数分かかるので余裕を持たせる
    p.add_argument("--timeout", type=float, default=600.0)
    args = p.parse_args()

    scenes_path = ROOT / "scenes.json"
    if not scenes_path.exists():
        raise SystemExit(
            "tools/scenes.json がない。tools/scenes.example.json を tools/scenes.json にコピーして、"
            "座標を自分のワールドのものに書き換える")
    conf = load_scenes(scenes_path)
    names = list(conf["scenes"]) if args.all else args.scenes
    unknown = [n for n in names if n not in conf["scenes"]]
    if not names or unknown:
        raise SystemExit(f"シーン名を指定する。候補: {', '.join(conf['scenes'])}")

    steps = list(conf["setup"]) + NO_TILE_DROPS
    if args.reload:
        # 再読み込み直後はコンパイルと履歴バッファの蓄積待ちが必要
        # パイプラインの作成が速い (ドライバのキャッシュあり) と壁時計の待ちが最初のフレームの詰まりと重なるので、
        # フレームを数えてから frameTimeCounter (再読み込みで 0) で待つ
        steps += [{"reload_shaders": True}, {"wait_frames": 10}, {"wait_frame_time": 6}]
    for i, name in enumerate(names):
        # シーンは steps の配列か、撮影後の後始末 (設置ブロックの撤去など) を持つ {"steps", "after"}
        scene = scene_parts(conf["scenes"][name])
        shot = f"{args.tag}_{name}"
        steps += named_steps(scene["steps"], shot)
        steps += DROP_CLEAR
        steps += named_steps(conf["capture"], shot)
        following = conf["scenes"][names[i + 1]] if i + 1 < len(names) else None
        steps += after_steps(scene, following, stay=args.stay and following is None)
    # HUD や FOV などプレイ用の設定を撮影前の状態に戻す
    steps += conf.get("teardown", [])
    steps += RESTORE_TILE_DROPS
    steps += DROP_CLEAR

    cmd = [sys.executable, str(ROOT / "mc.py"), json.dumps(steps, ensure_ascii=False),
           "--timeout", str(args.timeout), "--log-lines", "20"]
    sys.exit(subprocess.call(cmd, env=os.environ.copy()))


if __name__ == "__main__":
    main()
