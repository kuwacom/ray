import subprocess
import sys
import time

from .controller import Rig
from .store import ACTIVE


def expand(command: list[str], **values: str) -> list[str]:
    result = command.copy()
    for key, value in values.items():
        result = [arg.replace("{" + key + "}", value) for arg in result]
    return result


def notices(rig: Rig) -> list[list[str]]:
    """同時に tick が動いても、知らせを 1 回だけ引き受ける"""
    now, store, config = time.time(), rig.store, rig.config
    commands = []
    with store.lock():
        if config.notify_command:
            for job in store.jobs():
                if (job["parent"] or job["state"] in ACTIVE or not job["session"] or job["fetched_at"]
                        or job["notified_at"] or now - job["ended_at"] < config.notify_after):
                    continue
                message = f"rig のジョブ {job['id']} ({job['flow']}) が {job['state']} で終わった。結果 {job['result']}"
                job["notified_at"] = now
                store.save(job)
                commands.append(expand(config.notify_command, session=job["session"], message=message, game="", reason=""))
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
