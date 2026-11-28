import errno
import json
import os
import time
from contextlib import AbstractContextManager, contextmanager
from pathlib import Path
from typing import Iterator

ACTIVE = {"queued", "running"}


@contextmanager
def file_lock(path: Path, *, wait: bool = True) -> Iterator[bool]:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a+b") as stream:
        if os.name == "nt":
            import msvcrt

            def acquire() -> None:
                msvcrt.locking(stream.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl

            def acquire() -> None:
                fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)

        while True:
            try:
                acquire()
            except OSError as error:
                if error.errno not in (errno.EACCES, errno.EAGAIN, errno.EDEADLK):
                    raise
                if not wait:
                    yield False
                    return
                time.sleep(0.05)
            else:
                yield True
                return


def locked(path: Path) -> bool:
    with file_lock(path, wait=False) as acquired:
        return not acquired


def write_bytes(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    tmp.write_bytes(data)
    # Windows では読み手が開いている瞬間だけ置き換えられないことがある
    for attempt in range(5):
        try:
            tmp.replace(path)
            return
        except PermissionError:
            if os.name != "nt" or attempt == 4:
                raise
            time.sleep(0.05)


def write_json(path: Path, data: dict) -> None:
    write_bytes(path, (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode())


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8-sig"))


class Store:
    def __init__(self, state: Path) -> None:
        self.state = state
        self.jobs_dir, self.locks = state / "jobs", state / "locks"

    def lock(self) -> AbstractContextManager[bool]:
        return file_lock(self.locks / "sched.lock")

    def job(self, job_id: str) -> dict:
        return read_json(self.jobs_dir / f"{job_id}.json")

    def jobs(self) -> list[dict]:
        return [read_json(path) for path in self.jobs_dir.glob("*.json")]

    def save(self, job: dict) -> None:
        write_json(self.jobs_dir / f"{job['id']}.json", job)

    def acknowledge(self, job: dict, now: float) -> None:
        if job["state"] in ACTIVE or job["fetched_at"]:
            return
        job["fetched_at"] = now
        self.save(job)
        for key in job["children"]:
            self.acknowledge(self.job(key), now)

    def out(self, job: dict) -> Path:
        return self.jobs_dir / job["id"]

    def game_state(self, game: str) -> dict:
        path = self.state / "games" / f"{game}.json"
        return read_json(path) if path.exists() else {"state": "free"}

    def set_game(self, game: str, state: str, **fields: object) -> None:
        write_json(self.state / "games" / f"{game}.json", {"state": state, **fields})

    def baseline(self, game: str) -> Path:
        return self.state / "baseline" / f"{game}.txt"
