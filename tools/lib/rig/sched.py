def job_order(job: dict, now: float, aging: float) -> tuple:
    parent, _, child = job["id"].partition(".")
    aged = now - job["eligible_at"] >= aging
    return not aged, 0 if aged else -job.get("priority", 0), job["eligible_at"], job["submitted_at"], parent, int(child or 0)


def dependencies(job: dict, states: dict[str, str]) -> str:
    values = [states[key] for key in job["after"]]
    if any(state not in ("queued", "running", "done") for state in values):
        return "failed"
    return "ready" if all(state == "done" for state in values) else "pending"


def plan(queued: list[dict], running: list[dict], games: dict[str, dict], slots: int, reserve_short: int,
         external: int, gates_closed: bool, now: float, aging: float) -> list[tuple[dict, dict]]:
    """開始可能なジョブだけを渡し、待ちの長い先行ジョブには必要な資源を残す"""
    checks = [job for job in running if job["need"]["slots"]]
    tasks = {job["task"] for job in checks}
    free = slots - external - sum(job["need"]["slots"] for job in checks)
    short_used = sum(job["need"]["slots"] for job in checks if job["need"]["short"])
    long_free = slots - reserve_short - sum(job["need"]["slots"] for job in checks if not job["need"]["short"])
    used_games = {job["alloc"]["game"] for job in running if job["alloc"] and job["alloc"].get("game")}
    free_games = {name for name, state in games.items() if state["state"] == "free"} - used_games
    reserved_games: set[str] = set()
    reserved_short = reserved_long = 0
    result = []
    for job in sorted((job for job in queued if job["eligible_at"] is not None), key=lambda job: job_order(job, now, aging)):
        need = job["need"]
        aged = now - job["eligible_at"] >= aging
        if need["game"]:
            candidates = [game for game in need["game"] if game in free_games - reserved_games]
            if candidates:
                game = candidates[0]
                result.append((job, {"game": game, "slots": 0}))
                free_games.remove(game)
            elif aged:
                reserved_games.update(need["game"])
        elif need["slots"] and not gates_closed and job["task"] not in tasks:
            weight, short = need["slots"], need["short"]
            total = free - reserved_short - reserved_long
            if short:
                total = max(total, min(free, reserve_short - short_used) - reserved_short)
            # 短い検査の経路を 1 枠残し、余る取り置きは長く待った重い検査に貸す
            short_headroom = int(reserve_short > 0 and short_used == 0)
            borrow = aged and weight > 1 and free - weight >= short_headroom
            if weight <= total and (short or borrow or weight <= long_free - reserved_long):
                result.append((job, {"slots": weight}))
                free -= weight
                if short:
                    short_used += weight
                else:
                    long_free -= weight
                tasks.add(job["task"])
            elif aged:
                if short:
                    reserved_short += weight
                else:
                    reserved_long += weight
    return result
