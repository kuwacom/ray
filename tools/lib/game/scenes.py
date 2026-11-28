import json
from pathlib import Path

Step = dict[str, object]
Scene = dict[str, list[Step]] | list[Step]

# 撮影用の空間を壊すと、支えを失ったたいまつなどが落ちて光源として写り込み、画素の差分が当てにならなくなる
# プレイヤーの持ち物には影響しないのでワールド全体で消す。シーンが光らせるために summon したアイテムは tag=ray で残す
DROP_CLEAR = [{"cmd": "kill @e[type=item,tag=!ray]"}, {"cmd": "kill @e[type=experience_orb,tag=!ray]"}]

# 後片付けでブロックを壊した時にアイテムが落ちないようにする。元の値を読まないので最後に true に戻す
NO_TILE_DROPS = [{"cmd": "gamerule block_drops false"}]
RESTORE_TILE_DROPS = [{"cmd": "gamerule block_drops true"}]


def dimension_of(scene: Scene) -> str | None:
    """シーンの最初の `execute in minecraft:<dim>` からディメンションを返す (無ければ None)"""
    steps = scene if isinstance(scene, list) else scene["steps"]
    for s in steps:
        cmd = s.get("cmd", "")
        if cmd.startswith("execute in minecraft:"):
            return cmd.split()[2].split(":")[1]
    return None


def load_scenes(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def scene_parts(scene: Scene) -> dict[str, list[Step]]:
    return {"steps": scene} if isinstance(scene, list) else scene


def named_steps(steps: list[Step], name: str) -> list[Step]:
    # シーン内の途中撮影 (turn の shot など) もタグ付きの名前にできるよう {name} を置き換える
    return [json.loads(json.dumps(step).replace("{name}", name)) for step in steps]


def after_steps(scene: Scene, following: Scene | None = None, *, stay: bool = False) -> list[Step]:
    after = scene_parts(scene).get("after", [])
    dim = dimension_of(scene)
    # 同じディメンションのシーンが続く時はオーバーワールドへ戻らない (ディメンション移動はパイプラインを作り直しメモリを食う)
    if dim not in (None, "overworld") and (stay or (following is not None and dimension_of(following) == dim)):
        return [step for step in after if "in minecraft:overworld" not in step.get("cmd", "") and "wait" not in step]
    return after
