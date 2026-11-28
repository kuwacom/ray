import os
import subprocess
import time
from contextlib import ExitStack, contextmanager, nullcontext
from datetime import datetime
from pathlib import Path
from typing import Iterator

import psutil

from lib.paths import ROOT

from .controller import POLL_SEC, Rig, active_seconds
from .jobspec import SCRIPTS
from .process import identity, isolate_runner, resume, stop, suspend, tree
from .snapshot import extract
from .store import file_lock, locked

GATE_TIMEOUT = 15


class Stopped(Exception):
    def __init__(self, state: str) -> None:
        self.state = state


def log(message: str) -> None:
    print(f"{datetime.now().isoformat(timespec='seconds')} {message}", flush=True)


def check_stop(rig: Rig, job: dict) -> float:
    current = rig.store.job(job["id"])
    if current["cancel"]:
        raise Stopped("cancelled")
    remaining = job["limit_min"] * 60 - active_seconds(current, time.time())
    if remaining <= 0:
        raise Stopped("timeout")
    return remaining


@contextmanager
def measurement(rig: Rig, job: dict, key: str, result: dict) -> Iterator[None]:
    locks = rig.store.locks
    blocked = ["host"] if key != "host" else list(rig.config.games)
    mark_paused(rig, job, True)
    try:
        with ExitStack() as stack:
            while True:
                check_stop(rig, job)
                with file_lock(locks / "measurement.lock"), ExitStack() as attempt:
                    if (not any(locked(locks / f"gate-{name}.lock") for name in blocked)
                            and attempt.enter_context(file_lock(locks / f"gate-{key}.lock", wait=False))):
                        stack.enter_context(attempt.pop_all())
                        break
                time.sleep(0.25)
            if hook := rig.config.hook:
                stack.enter_context(hook.measurement(rig.config, key))
            log(f"gate {key}: closed")
            try:
                until = time.monotonic() + GATE_TIMEOUT
                while True:
                    check_stop(rig, job)
                    pending = [item["id"] for item in rig.store.jobs() if item["state"] == "running"
                               and item["id"] != job["id"] and item["need"]["slots"] and not item["paused"]
                               and item["runner_pid"] and item["runner_created"] is not None
                               and identity(item["runner_pid"], item["runner_created"])]
                    if not pending:
                        break
                    if time.monotonic() >= until:
                        log(f"gate {key}: 一時停止を確認できない: {', '.join(pending)}")
                        result.setdefault("gate_warnings", []).append({"gate": key, "unpaused": pending})
                        break
                    time.sleep(0.25)
                mark_paused(rig, job, False)
                yield
            finally:
                log(f"gate {key}: open")
    finally:
        mark_paused(rig, job, False)


def mark_paused(rig: Rig, job: dict, paused: bool) -> None:
    with rig.store.lock():
        current = rig.store.job(job["id"])
        if current["paused"] == paused:
            return
        now = time.time()
        if not paused:
            current["paused_sec"] += now - current["paused_at"]
        current.update(paused=paused, paused_at=now if paused else None)
        rig.store.save(current)
        where = "game" if job["alloc"].get("game") else "check"
        log(f"{where}: {'paused' if paused else 'resumed'}")


@contextmanager
def check_slots(rig: Rig, job: dict) -> Iterator[None]:
    hook = rig.config.hook
    while hook:
        check_stop(rig, job)
        if not rig.gate_closed():
            with hook.claim_slots(rig.config, job["need"]["slots"]) as slots:
                if slots:
                    with rig.store.lock():
                        current = rig.store.job(job["id"])
                        current["alloc"]["legacy_slots"] = slots
                        rig.store.save(current)
                    yield
                    return
        mark_paused(rig, job, rig.gate_closed())
        time.sleep(POLL_SEC)
    yield


def check_command(rig: Rig, job: dict, source: Path) -> tuple[list[str], dict[str, str]]:
    spec, out = job["spec"], rig.store.out(job)
    env = {**os.environ, **rig.config.check_env, "PYTHONUTF8": "1", "PYTHONUNBUFFERED": "1",
           "RAY_TOOLS_CACHE": str(rig.config.state / "cache" / job["task"])}
    kind = spec["kind"]
    if kind == "custom":
        return spec["cmd"], env
    args = spec["args"].copy()
    if "ray" in spec:
        ray = out / "Ray.txt"
        ray.write_bytes(bytes.fromhex(spec["ray"]))
        args.extend(["--ray", str(ray)])
    if "against" in spec:
        args.extend(["--compare-shaders", str(extract(spec["against"], rig.config.state) / "shaders")])
    if kind == "equiv":
        env["GIT_DIR"] = spec["source"]["git_dir"]
    return ["uv", "run", "--project", str(ROOT), "python", str(source / "tools" / SCRIPTS[kind]), *args], env


def monitor_check(rig: Rig, job: dict, child: subprocess.Popen, *, measuring: bool) -> int:
    root = identity(child.pid)
    paused: set[psutil.Process] = set()
    try:
        while child.poll() is None:
            check_stop(rig, job)
            gate = not measuring and rig.gate_closed()
            if gate and root:
                suspend(tree(root), paused)
            elif paused:
                resume(paused)
            mark_paused(rig, job, gate)
            try:
                return child.wait(timeout=POLL_SEC)
            except subprocess.TimeoutExpired:
                pass
        return child.returncode
    finally:
        if child.poll() is None and root:
            stop(root)
        mark_paused(rig, job, False)


def run_check(rig: Rig, job: dict, result: dict) -> str:
    check_stop(rig, job)
    with check_slots(rig, job):
        source = extract(job["spec"]["source"], rig.config.state)
        cmd, env = check_command(rig, job, source)
        result.update(command=cmd, source=job["spec"]["source"], exit_code=None, log="check.log")
        path = rig.store.out(job) / "check.log"
        measuring = job["spec"]["kind"] == "link_time"
        with path.open("wb") as stream:
            try:
                while rig.gate_closed():
                    check_stop(rig, job)
                    mark_paused(rig, job, True)
                    time.sleep(POLL_SEC)
                mark_paused(rig, job, False)
                priority = 0 if measuring else getattr(subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0)
                with measurement(rig, job, "host", result) if measuring else nullcontext():
                    child = subprocess.Popen(cmd, cwd=source, env=env, stdout=stream, stderr=subprocess.STDOUT,
                                             stdin=subprocess.DEVNULL, creationflags=priority)
                    result["exit_code"] = monitor_check(rig, job, child, measuring=measuring)
            finally:
                result["summary"] = path.read_text(encoding="utf-8", errors="replace").splitlines()[-15:]
    return "done" if result["exit_code"] == 0 else "failed"


def run(rig: Rig, key: str) -> None:
    isolate_runner()
    with rig.store.lock():
        job = rig.store.job(key)
        if job["state"] != "running":
            return
        job.update(runner_pid=os.getpid(), runner_created=psutil.Process().create_time())
        rig.store.save(job)
    log(f"started {key} ({job['flow']})")
    result: dict = {}
    game = job["alloc"].get("game")
    try:
        if game:
            from .games import run_game

            with file_lock(rig.store.locks / f"game-{game}.lock"):
                current = rig.store.job(key)
                if current["state"] != "running" or current["runner_pid"] != os.getpid():
                    return
                state = run_game(rig, job, result)
        else:
            state = run_check(rig, job, result)
    except Stopped as error:
        state = error.state
    except (OSError, ValueError) as error:
        state = "failed"
        result["reason"] = str(error)
    with rig.store.lock():
        current = rig.store.job(key)
        restore = result.get("restore", {})
        reason = ("ray_agent が応答しない" if state == "retry" else "; ".join(restore.get("errors", []))) or None
        rig.release_game(current, reason)
        if state == "retry" and not current["cancel"]:
            current.update(state="queued", alloc=None, runner_pid=None, runner_created=None, started_at=None)
            rig.store.save(current)
        else:
            rig.finish(current, "cancelled" if state == "retry" else state, result)
        rig.schedule()
        rig.clean_snapshots()
    log(f"ended {key}: {state}")
