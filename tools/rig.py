"""Ray の撮影と検査をジョブとして割り当てる"""

import argparse
import json
import statistics
import sys
import time
from pathlib import Path

from lib.game.report import frame_groups

from lib.rig.config import load_config
from lib.rig.controller import Rig, active_seconds
from lib.rig.games import baseline, recover_game, restore_game
from lib.rig.jobspec import JOB_ID, load_job
from lib.rig.notify import send_notices
from lib.rig.runner import run
from lib.rig.store import ACTIVE, read_json

WAIT_SEC = 10


def job_id(value: str) -> str:
    if not JOB_ID.fullmatch(value):
        raise argparse.ArgumentTypeError(f"ジョブ ID ではない: {value}")
    return value


def parser() -> argparse.ArgumentParser:
    cli = argparse.ArgumentParser(description=__doc__)
    sub = cli.add_subparsers(dest="action", required=True)
    submit = sub.add_parser("submit", help="ジョブの受け付け")
    submit.add_argument("job", type=Path)
    submit.add_argument("--dry-run", action="store_true")
    wait = sub.add_parser("wait", help="結果を受け取る")
    wait.add_argument("id", type=job_id)
    wait.add_argument("--timeout-min", "--timeout", metavar="MIN", type=float, help="待つ上限 (分、3 なら 180 秒)")
    status = sub.add_parser("status", help="待ち・実行中の一覧")
    status.add_argument("id", type=job_id, nargs="?")
    status.add_argument("--json", action="store_true")
    sub.add_parser("result", help="結果の JSON を読む").add_argument("id", type=job_id)
    sub.add_parser("cancel", help="ジョブの取り下げ").add_argument("id", type=job_id)
    sub.add_parser("tick", help="回収・割り当て・通知")
    sub.add_parser("baseline", help="空いているゲームの Ray.txt を保存").add_argument("game")
    sub.add_parser("restore", help="ゲームを基準の状態に戻す").add_argument("game")
    return cli


def show(value: object) -> None:
    print(json.dumps(value, indent=2, ensure_ascii=False))


def status(rig: Rig, args: argparse.Namespace) -> None:
    store = rig.store
    with store.lock():
        if args.id:
            job = store.job(args.id)
            store.acknowledge(job, time.time())
            show(job)
            return
        jobs = [job for job in store.jobs() if job["state"] in ACTIVE]
        running = [job for job in jobs if job["state"] == "running"]
        used = sum(job["need"]["slots"] for job in running)
        games, external = rig.external_usage(running, set(rig.config.games))
        for key, game in games.items():
            if game["state"] != "free":
                continue
            waiting = [job for job in jobs if job["state"] == "queued" and key in job["need"]["game"]]
            games[key] = {**game, "ready": [job["id"] for job in waiting if job["eligible_at"] is not None],
                          "blocked": [job["id"] for job in waiting if job["eligible_at"] is None]}
        if args.json:
            show({"jobs": jobs, "games": games, "slots": {"used": used, "external": external, "total": rig.config.slots}})
            return
        print(f"検査の枠: {used}/{rig.config.slots}" + (f" (外部使用 {external})" if external else ""))
        for key, game in games.items():
            detail = game.get("reason", game.get("job", ""))
            if game["state"] == "free":
                parts = [f"実行可能な待ち: {', '.join(game['ready'])}"] if game["ready"] else []
                if game["blocked"]:
                    parts.append(f"依存待ち: {', '.join(game['blocked'])}")
                detail = " / ".join(parts) or "対象ジョブなし"
            print(f"{key}: {game['state']} {detail}")
        now = time.time()
        for job in jobs:
            started = job["started_at"]
            need = job["need"]["game"] or job["need"]["slots"]
            elapsed = active_seconds(job, now) if started else 0
            paused = job["paused_sec"] + (now - job["paused_at"] if job["paused_at"] else 0)
            print(f"{job['id']} {job['task']} {job['flow']} {job['state']} {need} priority={job.get('priority', 0)} "
                  f"待ち {(started or now) - job['submitted_at']:.0f}s 実行 {elapsed:.0f}s 停止 {paused:.0f}s {job['note']}")


def wait(rig: Rig, args: argparse.Namespace) -> int:
    end = time.monotonic() + args.timeout_min * 60 if args.timeout_min is not None else float("inf")
    while True:
        job = rig.store.job(args.id)
        if job["state"] not in ACTIVE:
            with rig.store.lock():
                result = read_result(rig, args.id)
            print(f"{job['state']}: {job['result']}")
            if result.get("summary"):
                print(result["summary"][-1])
            for child in result.get("children", []):
                child_result = read_json(Path(child["result"]))
                summary = child_result.get("summary") or [child_result.get("reason", "")]
                print(f"{child['id']} {child['state']} {summary[-1]}")
            if result.get("reason"):
                print(result["reason"])
            for error in result.get("restore", {}).get("errors", []):
                print(f"復元: {error}")
            for (scene, variant), xs in frame_groups(result.get("frame_ms", [])).items():
                print(f"{scene} {variant}: {statistics.median(xs):.2f} ms (中央値)")
            if result.get("reloads"):
                print("再読み込み: " + "、".join(f"{row['variant']}{row['round']} {row['sec']:.2f}s" for row in result["reloads"]))
            return 0 if job["state"] == "done" else 1
        left = end - time.monotonic()
        if left <= 0:
            return 2
        time.sleep(min(left, WAIT_SEC))


def read_result(rig: Rig, key: str) -> dict:
    job = rig.store.job(key)
    if job["state"] in ACTIVE:
        raise ValueError(f"{key} はまだ終了していない")
    result = read_json(Path(job["result"]))
    rig.store.acknowledge(job, time.time())
    return result


def main() -> int:
    if len(sys.argv) == 3 and sys.argv[1] == "run":
        run(Rig(load_config()), job_id(sys.argv[2]))
        return 0
    args = parser().parse_args()
    try:
        rig = Rig(load_config())
        if args.action == "submit":
            with args.job.open(encoding="utf-8-sig") as stream:
                result, warnings = rig.submit(load_job(stream), dry=args.dry_run)
            for warning in warnings:
                print(f"警告: {warning}", file=sys.stderr)
            show(result)
        elif args.action == "status":
            status(rig, args)
        elif args.action == "wait":
            return wait(rig, args)
        elif args.action == "result":
            with rig.store.lock():
                show(read_result(rig, args.id))
        elif args.action == "cancel":
            rig.cancel(args.id)
        elif args.action == "tick":
            with rig.store.lock():
                recovery = rig.recover()
            for job, state, reason in recovery:
                recover_game(rig, job, state, reason)
            with rig.store.lock():
                rig.schedule()
                rig.clean_snapshots()
            send_notices(rig)
        elif args.action == "baseline":
            print(baseline(rig, args.game))
        elif args.action == "restore":
            result = restore_game(rig, args.game)
            show(result)
            return int(bool(result["errors"]))
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"rig: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
