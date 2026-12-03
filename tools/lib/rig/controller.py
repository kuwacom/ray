import os
import time
from datetime import datetime
from uuid import uuid4

from .config import Config
from .jobspec import normalize
from .process import detached, identity, stop
from .sched import dependencies, plan
from .snapshot import clean
from .store import ACTIVE, Store, locked, write_json

POLL_SEC = 5
GRACE_SEC = 600


def active_seconds(job: dict, now: float) -> float:
    paused_at = job.get("paused_at")
    return (job["ended_at"] or paused_at or now) - job["started_at"] - job["paused_sec"]


def record(job: dict, job_id: str, spec: dict, need: dict, limit: float, now: float, parent: str | None = None) -> dict:
    return dict(id=job_id, task=job["task"], session=job.get("session"), flow=job["flow"], note=job.get("note", ""),
                priority=job.get("priority", 0),
                parent=parent, children=[], after=job.get("after", []), spec=spec, need=need, limit_min=limit,
                state="queued", submitted_at=now, eligible_at=None if job.get("after") else now,
                started_at=None, ended_at=None, paused_sec=0., paused=False, paused_at=None,
                alloc=None, runner_pid=None, runner_created=None, cancel=False,
                result=None, fetched_at=None, notified_at=None)


def same_capture(first: dict, second: dict) -> bool:
    """再提出をまとめる場合も、撮影の順序と依頼元を揃える"""
    if not all(first[key] == second[key] for key in ("flow", "task", "session", "note", "priority", "after", "need")):
        return False

    def ordered_spec(spec: dict) -> dict:
        variants = [(name, variant | {"source": variant["source"]["tree"]}) for name, variant in spec["variants"].items()]
        scenes = {key: conf | {"scenes": list(conf["scenes"].items())} for key, conf in spec["scenes"].items()}
        return spec | {"variants": variants, "scenes": scenes}

    return ordered_spec(first["spec"]) == ordered_spec(second["spec"])


class Rig:
    def __init__(self, config: Config) -> None:
        self.config = config
        self.store = Store(config.state)

    def submit(self, job: dict, *, dry: bool) -> tuple[dict, list[str]]:
        entries, warnings = normalize(self.config, job, dry=dry)
        if dry:
            for dep in job.get("after", []):
                self.store.job(dep)
            return {"priority": job.get("priority", 0),
                    "jobs": [{"spec": spec, "need": need, "limit_min": limit} for spec, need, limit in entries]}, warnings
        with self.store.lock():
            for dep in job.get("after", []):
                self.store.job(dep)
            now = time.time()
            job_id = f"{datetime.fromtimestamp(now):%m%d-%H%M%S}-{uuid4().hex[:8]}"
            if job["flow"] == "verify":
                children = [record(job, f"{job_id}.{i}", spec, need, limit, now, job_id)
                            for i, (spec, need, limit) in enumerate(entries, start=1)]
                parent = record(job, job_id, {}, {"game": [], "slots": 0, "short": False}, 0, now)
                parent["children"] = [child["id"] for child in children]
                for child in children:
                    self.store.save(child)
            else:
                parent = record(job, job_id, *entries[0], now)
                if job.get("coalesce"):
                    for waiting in self.store.jobs():
                        if waiting["state"] == "queued" and same_capture(waiting, parent):
                            self.schedule()
                            return {"id": waiting["id"], "children": [], "coalesced": True}, warnings
            self.store.save(parent)
            self.schedule()
            return {"id": job_id, "children": parent["children"]}, warnings

    def gate_closed(self) -> bool:
        return any(locked(self.store.locks / f"gate-{key}.lock") for key in ["host", *self.config.games])

    def schedule(self) -> None:
        jobs = self.store.jobs()
        self.update_parents(jobs)
        states = {job["id"]: job["state"] for job in jobs}
        now = time.time()
        for job in jobs:
            if job["state"] != "queued" or job["children"]:
                continue
            deps = dependencies(job, states)
            if deps == "failed":
                self.finish(job, "failed", {"reason": "依存が失敗"})
                states[job["id"]] = "failed"
            elif deps == "ready" and job["eligible_at"] is None:
                job["eligible_at"] = now
                self.store.save(job)
        self.update_parents(jobs)
        queued = [job for job in jobs if job["state"] == "queued"]
        running = [job for job in jobs if job["state"] == "running" and not job["children"]]
        candidates = {name for job in queued for name in job["need"]["game"]}
        games = {name: self.store.game_state(name) for name in candidates}
        for job, alloc in plan(queued, running, games, self.config.slots, self.config.reserve,
                                self.gate_closed(), now, self.config.aging):
            self.start(job, alloc)
        self.update_parents(jobs)

    def start(self, job: dict, alloc: dict) -> bool:
        key = alloc.get("game")
        job.update(state="running", started_at=time.time(), alloc=alloc)
        if key:
            self.store.set_game(key, "busy", job=job["id"])
        out = self.store.out(job)
        try:
            out.mkdir(parents=True, exist_ok=True)
            project = self.config.root
            if not (project / "tools/rig.py").is_file():
                raise FileNotFoundError(f"本体に tools/rig.py が無い: {project}")
            worker = detached(project / "tools/rig.py", job["id"], project,
                              {**os.environ, "RAY_RIG_CONFIG": str(self.config.file)}, out / "run.log")
            proc = identity(worker.pid)
            job.update(runner_pid=worker.pid, runner_created=proc.create_time() if proc else None)
            self.store.save(job)
            return True
        except OSError as error:
            self.release_game(job)
            self.finish(job, "failed", {"reason": str(error)})
            return False

    def game_successor(self, owner: dict, key: str) -> tuple[dict, dict] | None:
        """現在のジョブが完了した直後の、待ち順を保った割り当てを求める (sched.lock 内)"""
        jobs = self.store.jobs()
        states = {job["id"]: job["state"] for job in jobs}
        states[owner["id"]] = "done"
        now = time.time()
        queued = [job | {"eligible_at": now if job["eligible_at"] is None else job["eligible_at"]} for job in jobs
                  if job["state"] == "queued" and not job["children"] and job["need"]["game"]
                  and dependencies(job, states) == "ready"]
        running = [job for job in jobs if job["state"] == "running" and not job["children"] and job["id"] != owner["id"]]
        games = {name: self.store.game_state(name) for name in self.config.games}
        games[key] = {"state": "free"}
        return next(((job, alloc) for job, alloc in plan(queued, running, games, self.config.slots, self.config.reserve,
                                                        False, now, self.config.aging) if alloc.get("game") == key), None)

    def release_game(self, job: dict, reason: str | None = None) -> None:
        game = (job["alloc"] or {}).get("game")
        if game:
            self.store.set_game(game, "hold", reason=reason, job=job["id"]) if reason else self.store.set_game(game, "free")

    def finish(self, job: dict, state: str, result: dict) -> None:
        now = time.time()
        if job["paused_at"] is not None:
            job["paused_sec"] += now - job["paused_at"]
            job.update(paused=False, paused_at=None)
        job.update(state=state, ended_at=now)
        started = job["started_at"]
        result.update(ok=state == "done", wait_sec=(started or now) - job["submitted_at"],
                      run_sec=active_seconds(job, now) if started else 0, paused_sec=job["paused_sec"])
        path = self.store.out(job) / "result.json"
        write_json(path, result)
        job["result"] = str(path)
        self.store.save(job)

    def update_parents(self, jobs: list[dict]) -> None:
        by_id = {job["id"]: job for job in jobs}
        for parent in jobs:
            if not parent["children"] or parent["state"] not in ACTIVE:
                continue
            kids = [by_id[key] for key in parent["children"]]
            states = {job["state"] for job in kids}
            if not states & ACTIVE:
                state = "done" if states == {"done"} else "cancelled" if parent["cancel"] else "failed"
                self.finish(parent, state, {"children": [{"id": job["id"], "ok": job["state"] == "done",
                                                         "state": job["state"], "result": job["result"]} for job in kids]})
            elif parent["started_at"] is None and any(job["started_at"] is not None for job in kids):
                parent.update(state="running", started_at=min(job["started_at"] for job in kids if job["started_at"] is not None))
                self.store.save(parent)

    def cancel(self, key: str) -> None:
        from .games import recover_game

        with self.store.lock():
            job = self.store.job(key)
            running = set()
            if job["children"] and job["state"] in ACTIVE:
                job["cancel"] = True
                self.store.save(job)
            for item in ([self.store.job(k) for k in job["children"]] if job["children"] else [job]):
                if item["state"] == "queued":
                    self.finish(item, "cancelled", {})
                elif item["state"] == "running":
                    item["cancel"] = True
                    self.store.save(item)
                    running.add(item["id"])
            recovery = self.recover(running) if running else []
        for job, state, reason in recovery:
            recover_game(self, job, state, reason)
        with self.store.lock():
            self.schedule()
            self.clean_snapshots()

    def clean_snapshots(self) -> None:
        held = {state["job"] for key in self.config.games if (state := self.store.game_state(key))["state"] == "hold"}
        jobs = self.store.jobs()
        held.update(job["alloc"]["handoff"] for job in jobs if job["state"] == "running" and "handoff" in (job["alloc"] or {}))
        live = set()
        for job in jobs:
            if job["state"] not in ACTIVE and job["id"] not in held:
                continue
            spec = job["spec"]
            variants = spec.get("variants", {})
            live.update(snap["tree"] for snap in [spec.get("source"), spec.get("against"),
                                                 *[v["source"] for v in variants.values()]] if snap)
            if spec.get("cold"):
                live.update(f"{job['id']}-{name}" for name in variants)
        clean(self.store.state, live)

    def recover(self, only: set[str] | None = None) -> list[tuple[dict, str, str]]:
        now = time.time()
        recovered = []
        for job in self.store.jobs():
            if job["state"] != "running" or job["children"] or (only is not None and job["id"] not in only):
                continue
            elapsed = active_seconds(job, now)
            over = elapsed >= job["limit_min"] * 60
            pid = job["runner_pid"]
            proc = identity(pid, job["runner_created"]) if pid and job["runner_created"] is not None else None
            cancelled = job["cancel"]
            if proc and not cancelled and elapsed < job["limit_min"] * 60 + GRACE_SEC:
                continue
            if proc:
                stop(proc)
            state = "cancelled" if cancelled else "timeout" if over else "lost"
            reason = "取り下げ" if cancelled else "実行役の強制回収" if proc else "実行役が終了"
            if job["alloc"].get("game"):
                recovered.append((job, state, reason))
            else:
                self.finish(job, state, {"reason": reason})
        return recovered
