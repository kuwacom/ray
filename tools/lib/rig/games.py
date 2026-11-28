import hashlib
import shutil
import time
from functools import partial
from pathlib import Path

from lib.game.flows import Context, GameStepError, Variant, rig_steps, run_flow, variant_order
from lib.game.pack_link import junction_target, same_path
from lib.game.report import write_report
from lib.game.session import GameSession, Restore
from lib.game.scenes import load_scenes
from mc import send_job
from shader_options import parse_options

from .controller import Rig
from .runner import Stopped, check_stop, log, measurement
from .snapshot import extract
from .store import file_lock, read_json, write_bytes, write_json

RESTORE_TIMEOUT = 600


def baseline(rig: Rig, key: str) -> Path:
    game = rig.config.games[key]
    with rig.store.lock():
        hook = rig.config.hook
        if rig.store.game_state(key)["state"] != "free" or (hook and not hook.game_free(rig.config, key)):
            raise ValueError(f"{key} が空いていない")
        if not same_path(junction_target(game.directory / "shaderpacks/Ray"), game.home_pack):
            raise ValueError(f"{key} の Ray ジャンクションを home_pack に戻してから基準を取る")
        path = rig.store.baseline(key)
        write_bytes(path, (game.directory / "shaderpacks/Ray.txt").read_bytes())
        return path


def reload_on_close(rig: Rig, job: dict, key: str) -> bool:
    with rig.store.lock():
        return not any(item["id"] != job["id"] and item["state"] == "queued"
                       and item["eligible_at"] is not None and item["need"]["game"] == [key]
                       for item in rig.store.jobs())


def get_session(rig: Rig, key: str, job: dict | None, *, recovery: bool) -> GameSession:
    game = rig.config.games[key]
    conf = job["spec"].get("scenes", {}).get(key) if job else None
    if conf is None:
        conf = load_scenes(game.scenes)
    tag = f"rig_{job['id']}" if job else "rig_restore"
    extra = job["spec"].get("extra", {}).get("after", []) if job else []
    shoot = job is not None and job["flow"] == "compare"
    restore = Restore(rig.store.baseline(key).read_bytes(), game.home_pack,
                      (lambda: True) if recovery else (lambda: reload_on_close(rig, job, key)),
                      rig_steps(extra, f"{tag}_extra", shoot and not recovery))
    if recovery and job:
        path = rig.store.out(job) / "recovery.json"
        if path.is_file():
            restore.pending = rig_steps(read_json(path)["after"], tag, False)
    return GameSession(game.directory, conf, RESTORE_TIMEOUT, partial(send_job, cancel_unpicked=True), restore=restore)


def restore_game(rig: Rig, key: str) -> dict:
    rig.config.games[key]
    with file_lock(rig.store.locks / f"game-{key}.lock", wait=False) as acquired:
        if not acquired:
            raise ValueError(f"{key} が空いていない")
        with rig.store.lock():
            game_state = rig.store.game_state(key)
            if game_state["state"] == "busy":
                raise ValueError(f"{key} が空いていない")
            rig.store.baseline(key).stat()
            job_key = game_state.get("job", "manual")
            owner = {"id": job_key, "alloc": {"game": key}, "task": "restore"}
            if game_state["state"] == "free" and rig.config.hook and not rig.config.hook.claim_game(rig.config, key, owner):
                raise ValueError(f"{key} が外部で使用中")
            rig.store.set_game(key, "hold", job=job_key, reason="手動で復元中")
        prior = rig.store.job(job_key) if job_key != "manual" else None
        result = restore_session(rig, key, prior)
        with rig.store.lock():
            rig.release_game(owner, "; ".join(result["errors"]) or None)
            rig.schedule()
            rig.clean_snapshots()
        return result


def restore_session(rig: Rig, key: str, job: dict | None) -> dict:
    try:
        return get_session(rig, key, job, recovery=True).close()
    except (OSError, ValueError) as error:
        return {"errors": [str(error)], "junction_ok": False, "ray_txt_ok": False, "reloaded": False}


def recover_game(rig: Rig, job: dict, state: str, reason: str) -> None:
    key = job["alloc"]["game"]
    with file_lock(rig.store.locks / f"game-{key}.lock", wait=False) as acquired:
        if not acquired or rig.store.job(job["id"])["state"] != "running":
            return
        result = restore_session(rig, key, job)
        shots_dir = rig.store.out(job) / "shots"
        details = {"reason": reason, "restore": result}
        try:
            GameSession(rig.config.games[key].directory, {}, RESTORE_TIMEOUT).collect_shots(f"rig_{job['id']}_", shots_dir)
        except (OSError, ValueError) as error:
            details["shots_error"] = str(error)
        details["shots"] = [f"shots/{path.name}" for path in sorted(shots_dir.glob("*.png"))]
        with rig.store.lock():
            rig.release_game(job, "; ".join(result["errors"]) or None)
            rig.finish(job, state, details)


def run_game(rig: Rig, job: dict, result: dict) -> str:
    spec = job["spec"]
    key = job["alloc"]["game"]
    action, tag = job["flow"], f"rig_{job['id']}"
    out = rig.store.out(job)
    check_stop(rig, job)
    session = get_session(rig, key, job, recovery=False)
    baseline_bytes = session.restore.baseline
    result.update(game=key, baseline_sha=hashlib.sha256(baseline_bytes).hexdigest(), variants={},
                  reloads=[], frame_ms=[], shots=[], report=None)
    variants = {}
    for name, variant_spec in spec["variants"].items():
        source = variant_spec["source"]
        pack = extract(source, rig.config.state)
        if spec.get("cold"):
            copy = pack.with_name(f"{job['id']}-{name}")
            if copy.exists():
                shutil.rmtree(copy)
            shutil.copytree(pack, copy)
            pack = copy
        header, base_values = parse_options(baseline_bytes.decode("utf-8")) if variant_spec["baseline"] else (variant_spec["header"], {})
        variants[name] = Variant(pack, header, base_values | variant_spec["values"], variant_spec["set"])
        result["variants"][name] = {field: source[field] for field in ("commit", "tree", "dirty")}

    def pending(steps: list[dict]) -> None:
        session.restore.pending = steps
        write_json(out / "recovery.json", {"after": steps})

    context = Context(lambda: measurement(rig, job, key, result), lambda: check_stop(rig, job), log, pending)
    started = time.monotonic()
    try:
        with session:
            timing = run_flow(session, context, action, spec, tag, variants, result)
        state = "done"
    except GameStepError as error:
        state = "retry" if error.not_picked_up else "timeout" if error.timed_out else "failed"
        result["reason"] = str(error)
    except Stopped as error:
        state = error.state
    except (OSError, ValueError) as error:
        state = "failed"
        result["reason"] = str(error)
    result["restore"] = session.restored
    if session.restored.get("errors") and state == "done":
        state = "failed"
    if action == "compare":
        paths = session.collect_shots(f"{tag}_", out / "shots")
        result["shots"] = [f"shots/{path.name}" for path in paths]
        if state == "done" and not paths:
            result["reason"] = "撮影が見つからない"
            state = "failed"
    else:
        paths = []
    if state == "done" and action != "reload_time":
        report(rig, job, result, paths, time.monotonic() - started, timing, session)
    return state


def report(rig: Rig, job: dict, result: dict, paths: list[Path], sec: float, timing: dict, session: GameSession) -> None:
    spec, key = job["spec"], job["id"]
    names = list(spec["variants"])
    by_scene: dict[str, dict[str, list[Path]]] = {}
    for scene in session.conf["scenes"]:
        per_name: dict[str, list[Path]] = {name: [] for name in names}
        for rnd, name in variant_order(names, spec["rounds"]):
            stem = f"rig_{key}_{scene}_{name}{rnd}"
            match = next((p for p in paths if p.stem == stem or p.stem.startswith(f"{stem}_")), None)
            if match:
                per_name[name].append(match)
        if all(per_name.values()):
            by_scene[scene] = per_name
    frame: dict[tuple[str, str], list[float]] = {}
    for row in result["frame_ms"]:
        frame.setdefault((row["scene"], row["variant"]), []).append(row["ms"])
    write_report(rig.store.out(job), key, names, spec["rounds"], spec["settle"], names,
                 by_scene, spec["crop"], spec["scale"], spec["fps"], frame, sec, timing,
                 session.logs, session.override_warnings, title=f"rig {job['flow']}")
    result["report"] = "report.md"
