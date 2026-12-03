import hashlib
import shutil
from collections.abc import Callable
from pathlib import Path

from PIL import Image

from .jobspec import SHOT_KEYS
from .runner import log
from .store import Store, read_json


def capture_environment(game: Path) -> str | None:
    """ゲームや有効な素材が変わったとき、以前の撮影を使わないための記録"""
    latest = game / "logs/latest.log"
    try:
        log_stat = latest.stat()
    except FileNotFoundError:
        return None
    files = (sorted(game.glob("mods/*.jar")) + sorted(game.glob("resourcepacks/**/*"))
             + sorted(game.glob("saves/*/session.lock"))
             + [game / name for name in ("options.txt", "config/iris.properties", "config/sodium-options.json")])
    digest = hashlib.sha256(f"{log_stat.st_dev}:{log_stat.st_ino}".encode())
    for path in files:
        if path.is_file():
            try:
                stat = path.stat()
            except FileNotFoundError:
                return None
            digest.update(f"\0{path.relative_to(game)}\0{stat.st_size}\0{stat.st_mtime_ns}".encode())
    return digest.hexdigest()


def plain_capture(scene: dict) -> bool:
    capture = scene.get("capture", [{"screenshot": "{name}"}])
    if len(capture) != 1:
        return False
    shot = capture[0]
    return (shot.get("screenshot") == "{name}" and not shot.keys() - {"screenshot", "delay"}
            and not any(SHOT_KEYS & step.keys() for step in scene["steps"] + scene["after"]))


def reusable(current: dict, previous: dict, game: str, name: str) -> bool:
    before, after = previous["scenes"].get(game), current["scenes"][game]
    if before != after or list(before["scenes"]) != list(after["scenes"]):
        return False
    if any(previous.get(key) != current[key] for key in ("loop", "rounds", "settle", "settle_frames", "extra", "fps")):
        return False
    old = previous["variants"].get(name)
    new = current["variants"][name]
    return (old is not None and old["source"]["tree"] == new["source"]["tree"]
            and all(old[key] == new[key] for key in ("baseline", "values", "set")))


def reuse_shots(store: Store, job: dict, game: str, baseline_sha: str, environment: str | None,
                viewport: Callable[[], tuple[int, int]]) -> tuple[list[Path], dict[str, str]]:
    """版ごとに全場面・全周の撮影が揃った場合だけ、新しい結果に取り込む"""
    spec = job["spec"]
    scenes = spec["scenes"][game]["scenes"]
    can_reuse = environment is not None and all(map(plain_capture, scenes.values())) and not any(
        SHOT_KEYS & step.keys() for steps in spec["extra"].values() for step in steps
    )
    used, paths = {}, []
    for name, key in spec.get("reuse_shots", {}).items():
        try:
            reused = copy_shots(store, job, game, name, key, baseline_sha, environment, viewport) if can_reuse else []
        except FileNotFoundError:
            reused = []
        if reused:
            paths.extend(reused)
            used[name] = key
            log(f"reuse shots {name}: {key}")
        else:
            log(f"reuse shots {name}: 同条件の撮影が揃わないため撮り直す ({key})")
    return paths, used


def copy_shots(store: Store, job: dict, game: str, name: str, key: str, baseline_sha: str, environment: str | None,
               viewport: Callable[[], tuple[int, int]]) -> list[Path]:
    prior = store.job(key)
    spec = job["spec"]
    if prior["state"] != "done" or prior["flow"] != "compare" or not reusable(spec, prior["spec"], game, name):
        return []
    result = read_json(Path(prior["result"]))
    rows = [row for row in result["reloads"] if row["variant"] == name]
    if (result["game"] != game or result["baseline_sha"] != baseline_sha
            or result.get("capture_environment") != environment or not rows
            or any(row["not_applied"] or row["log_errors"] for row in rows)):
        return []

    source, target = store.out(prior) / "shots", store.out(job) / "shots"
    filenames = [f"{scene}_{name}{rnd}.png" for scene in spec["scenes"][game]["scenes"]
                 for rnd in range(1, spec["rounds"] + 1)]
    pairs = [(source / f"rig_{key}_{file}", target / f"rig_{job['id']}_{file}") for file in filenames]
    if not all(p.is_file() for p, _ in pairs):
        return []
    size = viewport()
    for path, _ in pairs:
        with Image.open(path) as image:
            if image.size != size:
                log(f"reuse shots {name}: 画像の大きさが変わった ({image.size} -> {size})")
                return []
    target.mkdir(exist_ok=True)
    copied = []
    try:
        for path, dest in pairs:
            shutil.copyfile(path, dest)
            copied.append(dest)
    except FileNotFoundError:
        for path in copied:
            path.unlink()
        raise
    return copied
