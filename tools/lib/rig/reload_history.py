import hashlib
import json
import subprocess
from pathlib import Path

from .restart import Client
from .store import read_json, write_json


# 同一版で確認した温かいロードは約 3 秒、キャッシュが効かないと約 340 秒
SLOW_RELOAD_SEC = 60


def shader_tree(source: dict) -> str:
    return subprocess.check_output(["git", f"--git-dir={source['git_dir']}", "rev-parse", "--verify",
                                    f"{source['tree']}:shaders"], encoding="utf-8").strip()


def remember_reloads(path: Path, client: Client, inputs: dict[str, tuple[str, dict[str, str]]], rows: list[dict]) -> dict | None:
    """同じゲームの排他中に観測し、再起動した JVM に旧セッションの記録を持ち越さない。"""
    identity = [client.pid, client.started, client.world]
    old = read_json(path) if path.is_file() else {}
    entries = old["reloads"] if old.get("session") == identity else {}
    event = None
    for row in rows:
        seconds = row.get("steps_sec", {}).get("iris")
        if not row["ok"] or row["log_errors"] or row["not_applied"] or seconds is None or not row.get("dimension"):
            continue
        tree, settings = inputs[row["variant"]]
        key = hashlib.sha256(json.dumps([tree, settings, row["dimension"]], sort_keys=True).encode()).hexdigest()
        if event is None and key in entries and seconds > SLOW_RELOAD_SEC:
            event = {"version": tree, "previous_sec": entries[key]["sec"], "sec": seconds,
                     "versions": len({item["version"] for item in entries.values()})}
        entries[key] = {"version": tree, "sec": seconds}
    write_json(path, {"session": identity, "reloads": entries})
    return event
