import json
import sys
import time
from pathlib import Path
from typing import TypeVar

from shader_options import load_defaults, option_warning, read_options

from .report import write_report
from .pack_link import junction_target
from .scenes import DROP_CLEAR, NO_TILE_DROPS, after_steps, named_steps, scene_parts
from .session import GameSession


T = TypeVar("T")


def variant_order(variants: list[T], rounds: int) -> list[tuple[int, T]]:
    return [(r + 1, variant) for r in range(rounds) for variant in (variants if r % 2 == 0 else variants[::-1])]


def compare(session: GameSession, scene_names: list[str], variants: list[tuple[str, str | None, dict]],
            labels: list[str], tag: str, rounds: int, settle: float, settle_frames: int,
            fps: int, out: Path, crop: tuple | None, scale: int) -> str:
    game, conf = session.game, session.conf
    ray_txt, link = session.ray_txt, session.link
    names = [variant[0] for variant in variants]
    header, values0 = read_options(ray_txt)
    original_text = ray_txt.read_text(encoding="utf-8") if ray_txt.exists() else None
    defaults = load_defaults()
    for name, _, sets in variants:
        for k, v in sets.items():
            warning = option_warning(defaults, k, v)
            if warning:
                print(f"{warning} ({name})", file=sys.stderr)
    original_target = None
    if any(v[1] for v in variants):
        try:
            original_target = junction_target(link)
        except OSError as e:
            raise SystemExit(f"{link} がジャンクションでない (前の中断で消えた?): {e}。本体へ手で戻す: mklink /J <link> <本体>")
    # 撮影の後始末は capture の撮影と待ち以外 (一人称に戻す・HUD・tag=ray の除去)
    cleanup = [s for s in conf["capture"] if "screenshot" not in s and "wait" not in s]

    # fps は reload+settle+shot のジョブの中の秒 (内数)
    timing: dict[str, float] = {"prep": 0.0, "reload+settle+shot": 0.0, "fps": 0.0, "cleanup": 0.0}
    frame_ms: dict[tuple[str, str], list[float]] = {}
    shots: dict[str, dict[str, list[Path]]] = {}
    t_start = time.time()

    def run(steps: list, key: str) -> dict:
        status, sec = session.run(steps)
        timing[key] += sec
        if status.get("timeout") or not status.get("ok"):
            raise SystemExit(f"ジョブが失敗した ({key}): {json.dumps(status, ensure_ascii=False)[:1500]}")
        return status

    try:
        order = variant_order(variants, rounds)
        for i, scene_name in enumerate(scene_names):
            scene = scene_parts(conf["scenes"][scene_name])
            shot_base = f"{tag}_{scene_name}"
            steps = (list(conf["setup"]) + NO_TILE_DROPS) if i == 0 else []
            steps += named_steps(scene["steps"], shot_base)
            steps += DROP_CLEAR
            run(steps, "prep")
            shots[scene_name] = {n: [] for n in names}
            for rnd, v in order:
                session.use(v[1] or original_target, header, {**values0, **v[2]})
                name = f"{shot_base}_{v[0]}{rnd}"
                steps = [{"reload_shaders": True}, {"wait_frames": settle_frames, "timeout": session.timeout},
                         {"wait_frame_time": settle, "timeout": session.timeout}, {"screenshot": name}]
                if fps:
                    steps.append({"fps": fps, "unlimited": True})
                st = run(steps, "reload+settle+shot")
                session.check_applied(v[0], v[2], scene_name, defaults)
                shots[scene_name][v[0]].append(game / "screenshots" / f"{name}.png")
                if fps:
                    timing["fps"] += st["results"][4].get("sec", 0.0)
                    ms = st["results"][4]["value"].get("frame_ms")
                    if ms:
                        frame_ms.setdefault((scene_name, v[0]), []).append(ms)
            following = conf["scenes"][scene_names[i + 1]] if i + 1 < len(scene_names) else None
            run(cleanup + after_steps(scene, following), "cleanup")
    finally:
        session.close_standalone(original_text, original_target)
    return write_report(out, tag, labels, rounds, settle, names, shots, crop, scale, fps, frame_ms,
                        time.time() - t_start, timing, session.logs, session.override_warnings)
