import hashlib
import json
import shutil
import subprocess
import time
from contextlib import nullcontext
from dataclasses import asdict
from functools import cache, partial
from pathlib import Path

import psutil
from PIL import Image

from lib.game.flows import Context, GameStepError, Variant, require_ok, rig_steps, run_flow
from lib.game.pack_link import junction_target, same_path
from lib.game.report import wait_files, write_report
from lib.game.session import GameSession, Restore
from lib.game.scenes import load_scenes
from mc import send_job
from shader_options import parse_options

from .controller import Rig
from .cursor import guard_background_cursor
from .perf_process import BACKUP_NAME, recover_perf_process
from .reload_history import remember_reloads, shader_tree
from .restart import Client, cache_files, find_client, restart_client, restore_autorun
from .runner import Stopped, check_stop, log, measurement
from .shots import capture_environment, reuse_shots
from .snapshot import extract
from .store import file_lock, read_json, write_bytes, write_json
from .window import guard_frame_window

RESTORE_TIMEOUT = 600
PRELUDE_KEYS = {"cmd", "close_screen", "clear_hostiles", "fov", "hud", "pause_on_lost_focus", "perspective", "wait"}
PRELUDE_COMMANDS = {"effect", "fill", "gamemode", "gamerule", "kill", "setblock", "summon", "tick", "time", "weather"}


def baseline(rig: Rig, key: str) -> Path:
    game = rig.config.games[key]
    with rig.store.lock():
        if rig.store.game_state(key)["state"] != "free":
            raise ValueError(f"{key} が空いていない")
        if not same_path(junction_target(game.directory / "shaderpacks/Ray"), game.home_pack):
            raise ValueError(f"{key} の Ray ジャンクションを home_pack に戻してから基準を取る")
        path = rig.store.baseline(key)
        write_bytes(path, (game.directory / "shaderpacks/Ray.txt").read_bytes())
        return path


def handoff_successor(rig: Rig, job: dict, key: str) -> tuple[dict, dict] | None:
    successor = rig.game_successor(job, key)
    if successor is None:
        return None
    next_job, _ = successor
    spec = next_job["spec"]
    if spec.get("reuse_shots"):
        return None
    # 切り替え前の準備で撮影・次元移動・Iris のフレーム待ちをするジョブには、基準パックが要る
    game_scenes = spec["scenes"][key]
    prelude = game_scenes["setup"] + spec["extra"].get("before", [])
    if spec.get("loop") == "scene":
        prelude += next(iter(game_scenes["scenes"].values()))["steps"]
    for step in prelude:
        if step.keys() - PRELUDE_KEYS:
            return None
        if "cmd" in step:
            cmd = step["cmd"]
            if not isinstance(cmd, str) or cmd.removeprefix("/").partition(" ")[0] not in PRELUDE_COMMANDS:
                return None
    return successor


def reload_on_close(rig: Rig, job: dict, key: str) -> bool:
    with rig.store.lock():
        return handoff_successor(rig, job, key) is None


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
            rig.store.set_game(key, "hold", job=job_key, reason="手動で復元中")
        prior = rig.store.job(job_key) if job_key != "manual" else None
        result = restore_session(rig, key, prior)
        with rig.store.lock():
            rig.release_game(owner, "; ".join(result["errors"]) or None)
            rig.schedule()
            rig.clean_snapshots()
        return result


def restore_session(rig: Rig, key: str, job: dict | None, *, guard_cursor: bool = False) -> dict:
    try:
        directory = rig.config.games[key].directory
        if job:
            recover_perf_process(rig.store.out(job))
            restore_autorun(directory, rig.store.out(job))
            # 実行役の停止で残った未受領の撮影指示を、復元の後に実行させない
            (directory / "minescript/ray/cmd.json").unlink(missing_ok=True)
        with guard_background_cursor(directory) if guard_cursor else nullcontext():
            return get_session(rig, key, job, recovery=True).close()
    except (OSError, ValueError) as error:
        return {"errors": [str(error)], "junction_ok": False, "ray_txt_ok": False, "reloaded": False}


def recover_game(rig: Rig, job: dict, state: str, reason: str) -> None:
    key = job["alloc"]["game"]
    with file_lock(rig.store.locks / f"game-{key}.lock", wait=False) as acquired:
        if not acquired or rig.store.job(job["id"])["state"] != "running":
            return
        if rig.store.game_state(key).get("job") != job["id"]:
            # 既に次へ渡した直後に前の実行役が落ちても、次のジョブのゲームには触らない
            with rig.store.lock():
                rig.finish(job, state, {"reason": reason})
            return
        result = restore_session(rig, key, job, guard_cursor=True)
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


def restore_for_idle(rig: Rig, job: dict, key: str, result: dict) -> None:
    started = time.monotonic()
    restore = result.get("restore")
    if restore is None:
        result["restore"] = restore_session(rig, key, job, guard_cursor=True)
    else:
        try:
            with guard_background_cursor(rig.config.games[key].directory, stats=result.get("cursor_clip")):
                get_session(rig, key, job, recovery=True).reload_home(restore)
        except (OSError, ValueError) as error:
            restore["errors"].append(str(error))
    timing = result.setdefault("timing", {})
    timing["restore"] = timing.get("restore", 0.) + time.monotonic() - started


def restart_after_reload(rig: Rig, job: dict, key: str, result: dict) -> None:
    event, restore = result.get("restart"), result.get("restore")
    if not event or not restore or restore["errors"] or not restore["junction_ok"] or not restore["ray_txt_ok"]:
        return
    game = rig.config.games[key]
    client = Client(**event["client"])
    started = time.monotonic()
    try:
        event.update(session_sec=round(time.time() - client.started, 1), cache_files=cache_files(client.pid))
        log(f"{key}: 既読のシェーダーのリンクが遅いため再起動 {json.dumps(event, ensure_ascii=False)}")
        event["new_pid"] = restart_client(game.directory, client, rig.store.out(job))
        session = get_session(rig, key, job, recovery=True)
        session.verify_baseline(game.home_pack, session.restore.baseline, restore)
        restore["reloaded"] = True
    except (OSError, ValueError, psutil.Error, subprocess.SubprocessError) as error:
        restore["errors"].append(f"ゲームの再起動が失敗: {error}")
    finally:
        event["restart_sec"] = round(time.monotonic() - started, 3)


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
    client = None if spec.get("cold") else find_client(session.game)
    inputs = {}
    trees = {}
    started = time.monotonic()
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
        if client:
            if source["tree"] not in trees:
                trees[source["tree"]] = shader_tree(source)
            inputs[name] = (trees[source["tree"]], variants[name].values)
        result["variants"][name] = {field: source[field] for field in ("commit", "tree", "dirty")}
    archive_sec = time.monotonic() - started
    cached_paths, used = [], {}
    reuse_sec = 0.

    @cache
    def viewport() -> tuple[int, int]:
        # Minescript の版によらず、実際に PNG になるピクセル寸法を使う
        name = f"{tag}-probe"
        path = session.game / "screenshots" / f"{name}.png"
        status, _ = session.run([{"screenshot": name}], timeout=check_stop(rig, job))
        require_ok("viewport", status)
        try:
            wait_files([path])
            with Image.open(path) as image:
                return image.size
        except SystemExit as error:
            raise ValueError(str(error)) from error
        finally:
            path.unlink(missing_ok=True)

    def cache_shots() -> frozenset[str]:
        nonlocal cached_paths, used, reuse_sec
        if action == "compare" and not spec["fps"]:
            result["capture_environment"] = capture_environment(session.game)
        if spec.get("reuse_shots"):
            start = time.monotonic()
            cached_paths, used = reuse_shots(rig.store, job, key, result["baseline_sha"], result["capture_environment"], viewport)
            if used:
                result["reused_shots"] = used
            reuse_sec = time.monotonic() - start
        return frozenset(used)

    def pending(steps: list[dict]) -> None:
        write_json(out / "recovery.json", {"after": steps})

    context = Context(lambda: measurement(rig, job, key, result), lambda: check_stop(rig, job), log, pending,
                      lambda: guard_frame_window(rig.config.games[key], client, result, out))
    try:
        with session:
            try:
                _, expected = run_flow(session, context, action, spec, tag, variants, result, reuse_shots=cache_shots)
            finally:
                flow_ended = time.monotonic()
                if client and result["reloads"] and find_client(session.game) == client:
                    history = rig.config.state / "reloads" / f"{key}.json"
                    event = remember_reloads(history, client, inputs, result["reloads"])
                    if event:
                        result["restart"] = event | {"client": asdict(client)}
                        # ファイルのみ元に戻し、パックの再ロードは新しい JVM に任せる
                        session.restore.reload = lambda: False
        state = "done"
    except GameStepError as error:
        state = "retry" if error.not_picked_up else "timeout" if error.timed_out else "failed"
        result["reason"] = str(error)
    except Stopped as error:
        state = error.state
    except (OSError, ValueError) as error:
        state = "failed"
        result["reason"] = str(error)
    timing = result.setdefault("timing", {})
    timing.update(archive=archive_sec, restore=time.monotonic() - flow_ended)
    if spec.get("reuse_shots"):
        timing["reuse_shots"] = reuse_sec
    result["restore"] = session.restored
    if (out / BACKUP_NAME).is_file():
        session.restored["errors"].append("フレーム計測のプロセス設定を復元できない")
    if session.restored.get("errors") and state == "done":
        state = "failed"
    if action == "compare":
        collect_started = time.monotonic()
        paths = sorted(cached_paths + session.collect_shots(f"{tag}_", out / "shots"))
        timing["collect"] = time.monotonic() - collect_started
        result["shots"] = [f"shots/{path.name}" for path in paths]
    else:
        paths = []
    if state == "done" and action == "compare":
        stems = {p.stem for p in paths}
        if not paths or (used and any(stem not in stems for rounds in expected.values()
                                      for names in rounds.values() for stem in names)):
            result["reason"] = "撮影が見つからない"
            state = "failed"
    if state == "done" and action != "reload_time":
        # 連写ではフローの撮影名に通し番号が付くので、比較シートには先頭を使う
        def resolve_shot(stem: str) -> Path | None:
            return next((p for p in paths if p.stem == stem or p.stem.startswith(f"{stem}_")), None)

        report_started = time.monotonic()
        try:
            write_report(out, job["id"], spec, list(variants), expected, resolve_shot, result["frame_ms"],
                         report_started - started, timing, session.logs, session.override_warnings,
                         title=f"rig {action}", reused_shots=used)
        except SystemExit as error:
            result["reason"] = str(error)
            return "failed"
        timing["report"] = time.monotonic() - report_started
        result["report"] = "report.md"
    return state
