import json
import sys
import time
from collections.abc import Callable
from contextlib import AbstractContextManager
from dataclasses import dataclass
from pathlib import Path
from typing import TypeVar
from uuid import uuid4

from shader_options import load_defaults, option_warning, read_options

from .report import write_report
from .pack_link import junction_target
from .scenes import DROP_CLEAR, NO_TILE_DROPS, Step, after_steps, named_steps, scene_parts
from .session import GameSession


T = TypeVar("T")
NONCE_FILE = "shaders/lib/settings.glsl"
NONCE_MARK = "const float rayLoadNonce = "


@dataclass(frozen=True)
class Context:
    gate: Callable[[], AbstractContextManager]
    remaining: Callable[[], float]
    log: Callable[[str], None]
    cleanup: Callable[[list[Step]], None]


@dataclass(frozen=True)
class Variant:
    pack: Path
    header: list[str]
    values: dict[str, str]
    overrides: dict[str, str]


class GameStepError(ValueError):
    def __init__(self, operation: str, status: dict) -> None:
        super().__init__(f"{operation}: ray_agent のジョブが失敗")
        self.not_picked_up = bool(status.get("not_picked_up"))
        self.timed_out = bool(status.get("timeout")) and not self.not_picked_up


def close_scene_steps(conf: dict) -> list[Step]:
    # 撮影の後始末は capture の撮影と待ち以外 (一人称に戻す・HUD・tag=ray の除去)
    return [step for step in conf["capture"] if not ({"screenshot", "burst", "wait", "turn"} & step.keys())]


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
    # 単独版では従来どおり撮影と待ちだけを除く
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
                tail = [{"screenshot": name}, *([{"fps": fps, "unlimited": True}] if fps else [])]
                st, sec = session.reload(settle_frames, settle, session.timeout, tail)
                timing["reload+settle+shot"] += sec
                require_ok("reload+settle+shot", st, standalone=True)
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


def require_ok(operation: str, status: dict, *, standalone: bool = False) -> None:
    if status.get("timeout") or not status.get("ok"):
        if standalone:
            raise SystemExit(f"ジョブが失敗した ({operation}): {json.dumps(status, ensure_ascii=False)[:1500]}")
        raise GameStepError(operation, status)


def set_nonce(pack: Path) -> None:
    path = pack / NONCE_FILE
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines(keepends=True)
    indices = [i for i, line in enumerate(lines) if line.startswith(NONCE_MARK)]
    if len(indices) != 1:
        raise ValueError(f"冷たい再読み込みのための行がない: {path} (cold=false か対応する版を指定する)")
    lines[indices[0]] = f"{NONCE_MARK}{uuid4().int % 10**15}.0;\n"
    path.write_text("".join(lines), encoding="utf-8", newline="\n")


def rig_steps(steps: list[Step], name: str, shoot: bool) -> list[Step]:
    expanded = named_steps(steps, name)
    if shoot:
        return expanded
    return [{key: value for key, value in step.items() if key != "shot"} for step in expanded
            if not ({"screenshot", "burst"} & step.keys())]


def run_flow(session: GameSession, context: Context, flow: str, spec: dict, tag: str,
             variants: dict[str, Variant], result: dict) -> dict[str, float]:
    reload_only, shoot = flow == "reload_time", flow == "compare"
    conf = session.conf
    timing = dict(prep=0., reload=0., shot=0., fps=0., cleanup=0.)
    defaults: dict[str, dict] = {}
    reloads, frame_ms = result["reloads"], result["frame_ms"]

    def run_steps(steps: list[Step], operation: str) -> None:
        if steps:
            status, sec = session.run(steps, timeout=context.remaining())
            timing[operation] += sec
            require_ok(operation, status)

    def prepare(scene_name: str, tag_for_steps: str, following: str | None) -> None:
        scene = conf["scenes"][scene_name]
        cleanup = close_scene_steps(conf) + after_steps(scene, conf["scenes"].get(following))
        context.cleanup(rig_steps(cleanup, tag_for_steps, shoot))
        run_steps(rig_steps(scene["steps"], tag_for_steps, shoot) + DROP_CLEAR, "prep")

    def after() -> None:
        run_steps(session.restore.pending, "cleanup")
        context.cleanup([])

    def reload(name: str, rnd: int, scene: str | None = None) -> None:
        variant = variants[name]
        context.remaining()
        if reload_only and spec["cold"]:
            set_nonce(variant.pack)
        session.use(str(variant.pack), variant.header, variant.values)
        before = len(session.logs)
        context.log(f"reload {name}{rnd}" + (f" ({scene})" if scene else ""))
        if reload_only:
            with context.gate():
                status, sec = session.reload(3, None, context.remaining())
        else:
            status, sec = session.reload(spec["settle_frames"], spec["settle"], context.remaining())
        timing["reload"] += sec
        reload_row = dict(variant=name, round=rnd, sec=round(sec, 3), ok=bool(status.get("ok")),
                          log_errors=session.logs[before:], not_applied=[])
        if scene:
            reload_row["scene"] = scene
        reloads.append(reload_row)
        require_ok("reload", status)
        if name not in defaults:
            defaults[name] = load_defaults(variant.pack / "shaders")
        reload_row["not_applied"] = session.check_applied(name, variant.overrides, scene or "reload", defaults[name])
        if reload_row["log_errors"]:
            raise ValueError("再読み込み中に latest.log のエラーが出た")

    def capture(scene: str, name: str, rnd: int) -> None:
        shot = f"{tag}_{scene}_{name}{rnd}"
        if shoot:
            run_steps(rig_steps(conf["scenes"][scene].get("capture", [{"screenshot": "{name}"}]), shot, True), "shot")
        if spec["fps"]:
            if spec["fps_wait"]:
                run_steps([{"wait": spec["fps_wait"]}], "prep")
            with context.gate():
                status, sec = session.fps(spec["fps"], context.remaining())
            timing["fps"] += sec
            require_ok("fps", status)
            ms = status["results"][0]["value"].get("frame_ms")
            if ms is None:
                raise ValueError("ray_agent が frame_ms を返さなかった")
            frame_ms.append(dict(scene=scene, variant=name, round=rnd, ms=ms))

    if not reload_only:
        run_steps(conf["setup"] + NO_TILE_DROPS, "prep")
    run_steps(rig_steps(spec["extra"].get("before", []), f"{tag}_extra", shoot), "prep")
    order = variant_order(list(variants), spec["reps"] if reload_only else spec["rounds"])
    scenes = list(conf["scenes"])
    following = dict(zip(scenes, [*scenes[1:], None]))
    if reload_only:
        for rnd, name in order:
            reload(name, rnd)
    elif spec["loop"] == "scene":
        for scene in scenes:
            prepare(scene, f"{tag}_{scene}", following[scene])
            for rnd, name in order:
                reload(name, rnd, scene)
                capture(scene, name, rnd)
            after()
    else:
        for rnd, name in order:
            reload(name, rnd)
            for scene in scenes:
                prepare(scene, f"{tag}_{scene}_{name}{rnd}_prep", following[scene])
                capture(scene, name, rnd)
                after()
    return timing
