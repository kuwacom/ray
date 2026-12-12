import json
from collections.abc import Callable
from contextlib import AbstractContextManager, nullcontext
from dataclasses import dataclass
from pathlib import Path
from typing import TypeVar
from uuid import uuid4

from shader_options import load_defaults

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
    perf_guard: Callable[[], AbstractContextManager] = nullcontext


@dataclass(frozen=True)
class Variant:
    pack: Path | None
    header: list[str]
    values: dict[str, str]
    overrides: dict[str, str]


class GameStepError(ValueError):
    def __init__(self, operation: str, status: dict) -> None:
        super().__init__(f"{operation}: ray_agent のジョブが失敗")
        self.not_picked_up = bool(status.get("not_picked_up"))
        self.timed_out = bool(status.get("timeout")) and not self.not_picked_up


def variant_order(variants: list[T], rounds: int) -> list[tuple[int, T]]:
    return [(r + 1, variant) for r in range(rounds) for variant in (variants if r % 2 == 0 else variants[::-1])]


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
             variants: dict[str, Variant], result: dict, *, reuse_shots: Callable[[], frozenset[str]] = frozenset
             ) -> tuple[dict[str, float], dict[str, dict[str, list[str]]]]:
    reload_only, shoot = flow == "reload_time", flow == "compare"
    conf = session.conf
    standalone = session.standalone
    # 単独 CLI の fps は reload+settle+shot のジョブの秒の内数
    reload_key = "reload+settle+shot" if standalone else "reload"
    timing = dict(prep=0.) | {reload_key: 0.} | ({} if standalone else {"shot": 0.}) | dict(fps=0., cleanup=0.)
    if not standalone:
        timing.update(switch=0., settings=0., setup=0., fps_wait=0.)
        result["timing"] = timing
        result["prep_steps_sec"] = {"move": 0., "cmd": 0., "wait": 0., "other": 0.}
    shots: dict[str, dict[str, list[str]]] = {}
    defaults: dict[str, dict] = {}
    reloads, frame_ms = result["reloads"], result["frame_ms"]

    def run_steps(steps: list[Step], operation: str) -> None:
        if steps or standalone:
            status, sec = session.run(steps, timeout=context.remaining())
            timing[operation] += sec
            require_ok(operation, status, standalone=standalone)
            if not standalone and operation == "prep":
                for step, item in zip(steps, status.get("results", [])):
                    if "cmd" in step:
                        cmd = step["cmd"].removeprefix("/")
                        moves = cmd.startswith(("tp ", "teleport ")) or (
                            cmd.startswith("execute in ") and " run tp " in cmd
                        )
                        kind = "move" if moves else "cmd"
                    else:
                        kind = "wait" if {"wait", "wait_frames", "wait_frame_time"} & step.keys() else "other"
                    result["prep_steps_sec"][kind] += item.get("sec", 0.)

    def prepare(scene_name: str, tag_for_steps: str, following: str | None, *, first: bool = False) -> None:
        scene = scene_parts(conf["scenes"][scene_name])
        # 撮影の後始末は capture の撮影と待ち以外 (一人称に戻す・HUD・tag=ray の除去)
        excluded = {"screenshot", "shot", "wait"} if standalone else {"screenshot", "shot", "burst", "wait", "turn"}
        cleanup = [s for s in conf["capture"] if not excluded & s.keys()] + after_steps(scene, conf["scenes"].get(following))
        set_pending(cleanup if standalone else rig_steps(cleanup, tag_for_steps, shoot))
        setup = list(conf["setup"]) + NO_TILE_DROPS if first and standalone else []
        run_steps(setup + rig_steps(scene["steps"], tag_for_steps, shoot) + DROP_CLEAR, "prep")

    def set_pending(steps: list[Step]) -> None:
        session.restore.pending = steps
        context.cleanup(steps)

    def after() -> None:
        run_steps(session.restore.pending, "cleanup")
        set_pending([])

    def shot_steps(scene: str, name: str, rnd: int) -> list[Step]:
        stem = f"{tag}_{scene}_{name}{rnd}"
        shots.setdefault(scene, {}).setdefault(name, []).append(stem)
        steps = [{"screenshot": "{name}"}]
        if not standalone:
            steps = conf["scenes"][scene].get("capture", steps)
        return named_steps(steps, stem)

    def save_fps(scene: str, name: str, rnd: int, item: dict, sec: float) -> None:
        timing["fps"] += sec
        ms = item["value"].get("frame_ms")
        if standalone and not ms:
            return
        if ms is None:
            raise ValueError("ray_agent が frame_ms を返さなかった")
        frame_ms.append(dict(scene=scene, variant=name, round=rnd, ms=ms))
        if not standalone:
            result.setdefault("frame_samples", []).append(dict(scene=scene, variant=name, round=rnd, **item["value"]))

    def reload(name: str, rnd: int, scene: str | None = None) -> None:
        variant = variants[name]
        context.remaining()
        if reload_only and spec["cold"]:
            set_nonce(variant.pack)
        switch_sec, settings_sec = session.use(str(variant.pack) if variant.pack else None, variant.header, variant.values)
        if not standalone:
            timing["switch"] += switch_sec
            timing["settings"] += settings_sec
        before = len(session.logs)
        context.log(f"reload {name}{rnd}" + (f" ({scene})" if scene else ""))
        if reload_only:
            with context.gate():
                status, sec = session.reload(3, None, context.remaining())
        else:
            tail = shot_steps(scene, name, rnd) if standalone else []
            if standalone and spec["fps"]:
                tail.append({"fps": spec["fps"], "unlimited": True})
            status, sec = session.reload(spec["settle_frames"], spec["settle"], context.remaining(), tail)
        timing[reload_key] += sec
        reload_row = dict(variant=name, round=rnd, sec=round(sec, 3), ok=bool(status.get("ok")),
                          log_errors=session.logs[before:], not_applied=[])
        if not standalone:
            reload_row["dimension"] = status.get("pipeline_dimension")
            steps = ("iris", "frames", "settle")
            reload_row["steps_sec"] = {
                phase: item["sec"] for phase, item in zip(steps, status.get("results", [])) if "sec" in item
            }
        if scene:
            reload_row["scene"] = scene
        reloads.append(reload_row)
        require_ok(reload_key, status, standalone=standalone)
        if name not in defaults:
            defaults[name] = load_defaults() if standalone else load_defaults(variant.pack / "shaders")
        reload_row["not_applied"] = session.check_applied(name, variant.overrides, scene or "reload", defaults[name])
        if standalone and spec["fps"]:
            item = status["results"][-1]
            save_fps(scene, name, rnd, item, item.get("sec", 0.))
        if not standalone and reload_row["log_errors"]:
            raise ValueError("再読み込み中に latest.log のエラーが出た")

    def capture(scene: str, name: str, rnd: int) -> None:
        if shoot:
            run_steps(shot_steps(scene, name, rnd), "shot")
        if spec["fps"]:
            if spec["fps_wait"]:
                run_steps([{"wait": spec["fps_wait"]}], "fps_wait")
            with context.gate(), context.perf_guard():
                status, sec = session.fps(spec["fps"], context.remaining())
            require_ok("fps", status)
            save_fps(scene, name, rnd, status["results"][0], sec)

    if not reload_only and not standalone:
        run_steps(conf["setup"] + NO_TILE_DROPS, "setup")
    if not standalone:
        run_steps(rig_steps(spec["extra"].get("before", []), f"{tag}_extra", shoot), "setup")
    reused_shots = reuse_shots()
    order = variant_order(list(variants), spec["reps"] if reload_only else spec["rounds"])
    scenes = spec.get("scene_order", list(conf["scenes"]))
    scene_order = list(zip(scenes, [*scenes[1:], None]))
    if reload_only:
        for rnd, name in order:
            reload(name, rnd)
    elif spec["loop"] == "scene":
        for i, (scene, following) in enumerate(scene_order):
            shots.pop(scene, None)
            prepare(scene, f"{tag}_{scene}", following, first=i == 0)
            for rnd, name in order:
                if name in reused_shots:
                    shot_steps(scene, name, rnd)
                else:
                    reload(name, rnd, scene)
                    if not standalone:
                        capture(scene, name, rnd)
            after()
    else:
        previous = None
        for rnd, name in order:
            if name in reused_shots:
                for scene in scenes:
                    shot_steps(scene, name, rnd)
                continue
            if spec.get("reuse_pipeline") and name == previous:
                result.setdefault("reused_pipeline", []).append({"variant": name, "round": rnd})
                context.log(f"reuse pipeline {name}{rnd}")
            else:
                reload(name, rnd)
            previous = name
            for scene, following in scene_order:
                prepare(scene, f"{tag}_{scene}_{name}{rnd}_prep", following)
                capture(scene, name, rnd)
                after()
    return timing, shots
