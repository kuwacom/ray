import subprocess
import sys
import time

from .controller import Rig
from .store import ACTIVE, Store


def expand(command: list[str], **values: str) -> list[str]:
    result = command.copy()
    for key, value in values.items():
        result = [arg.replace("{" + key + "}", value) for arg in result]
    return result


def result_accessed(store: Store, job: dict) -> bool:
    out = store.out(job)
    paths = [out / name for name in ("result.json", "report.md", "check.log")]
    paths.extend(out.glob("sheet_*.jpg"))
    paths.extend((out / "shots").glob("*.png"))
    for path in paths:
        try:
            stat = path.stat()
        except FileNotFoundError:
            continue
        # 作成・実行中の読み込みを除き、ファイルシステムに残った完了後のアクセスだけを見る
        if stat.st_atime > max(job["ended_at"], stat.st_mtime):
            return True
    return False


def notices(rig: Rig) -> list[list[str]]:
    """同時に tick が動いても、知らせを 1 回だけ引き受ける"""
    now, store, config = time.time(), rig.store, rig.config
    commands = []
    with store.lock():
        if config.notify_command:
            grouped: dict[str, list[str]] = {}
            for job in store.jobs():
                if (job["parent"] or job["state"] in ACTIVE or not job["session"] or job["fetched_at"]
                        or job["notified_at"] or now - job["ended_at"] < config.notify_after):
                    continue
                if result_accessed(store, job):
                    store.acknowledge(job, now)
                    continue
                grouped.setdefault(job["session"], []).append(job["id"])
                job["notified_at"] = now
                store.save(job)
            for session, ids in grouped.items():
                message = f"rig の未受け取り {len(ids)} 件: {', '.join(sorted(ids))} (メインへの転送不要)"
                commands.append(expand(config.notify_command, session=session, message=message, game="", reason=""))
        if config.alert_command:
            for game in config.games:
                state = store.game_state(game)
                if state["state"] != "hold" or state.get("alerted_at"):
                    continue
                reason = state["reason"]
                store.set_game(game, "hold", **({k: v for k, v in state.items() if k != "state"} | {"alerted_at": now}))
                commands.append(expand(config.alert_command, game=game, reason=reason, session="",
                                       message=f"rig の {game} は使用を停止した: {reason}"))
    return commands


def send_notices(rig: Rig) -> None:
    for command in notices(rig):
        try:
            proc = subprocess.run(command, cwd=rig.config.root, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, timeout=60)
            if proc.returncode:
                print(f"rig: 通知コマンドが失敗 ({proc.returncode})", file=sys.stderr)
        except (OSError, subprocess.TimeoutExpired) as error:
            print(f"rig: 通知コマンドを実行できない ({error.__class__.__name__})", file=sys.stderr)
