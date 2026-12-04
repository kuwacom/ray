import os
import re
import subprocess
import tomllib
from dataclasses import dataclass
from pathlib import Path

from lib.paths import ROOT

NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9_-]*", re.ASCII)
LIMITS = dict(game=45, reload_time=60, validate=30, validate_heavy=180, gl=20,
              iris_print=60, iris_print_heavy=180, check_slots=30, link_time=60, equiv=60, equiv_heavy=180)


@dataclass(frozen=True)
class Game:
    directory: Path
    home_pack: Path
    scenes: Path
    perf: bool = False
    perf_size: tuple[int, int] | None = None
    perf_reference: Path | None = None


class Config:
    def __init__(self, root: Path, file: Path, data: dict) -> None:
        if "legacy_hook" in data:
            raise ValueError("legacy_hook は廃止。旧手順を止めてから設定より取り除く")
        self.root, self.file = root, file
        self.state = self.path(data.get("state_dir", "tools/.rig"))
        self.aging = data.get("aging_minutes", 30) * 60
        self.notify_after = data.get("notify_after_minutes", 30) * 60
        self.notify_command: list[str] = data.get("notify_command", [])
        self.alert_command: list[str] = data.get("alert_command", [])
        host = data["host"]
        self.slots, self.reserve = host["slots"], host.get("reserve_short", 0)
        self.check_jobs, self.check_gpu = host.get("check_jobs", 1), host.get("check_gpu", "")
        self.shared_validation_cache = host.get("shared_validation_cache", True)
        if not isinstance(self.shared_validation_cache, bool):
            raise ValueError("host.shared_validation_cache は真偽値")
        if not 0 <= self.reserve < self.slots or not 1 <= self.check_jobs <= 4:
            raise ValueError("host: slots > reserve_short >= 0、check_jobs は 1〜4")
        self.check_env: dict[str, str] = data.get("check_env", {})
        for key in ("RAY_GLSLANG", "RAY_MC_DIR", "RAY_IRIS_JAR", "RAY_JAVA_HOME", "JAVA_HOME"):
            if key in self.check_env:
                self.check_env[key] = str(self.path(self.check_env[key]))
        self.limits: dict[str, float] = LIMITS | data.get("limits", {})
        self.games: dict[str, Game] = {}
        for key, game in data.get("games", {}).items():
            perf = game.get("perf", False)
            if not isinstance(perf, bool):
                raise ValueError(f"games.{key}.perf は真偽値")
            size = game.get("perf_size")
            if size is not None and (not isinstance(size, list) or len(size) != 2 or any(type(n) is not int or n <= 0 for n in size)):
                raise ValueError(f"games.{key}.perf_size は幅・高さの正整数 2 個")
            reference = self.path(game["perf_reference"]) if "perf_reference" in game else None
            self.games[key] = Game(self.path(game["dir"]), self.path(game.get("home_pack", ".")), self.path(game["scenes"]),
                                   perf, (size[0], size[1]) if size is not None else None, reference)
        directories = {os.path.normcase(str(game.directory)) for game in self.games.values()}
        if (any(not NAME.fullmatch(key) or key in ("host", "any") for key in self.games)
                or len(directories) != len(self.games)):
            raise ValueError("games: ゲームの名前・実ディレクトリは重複不可 (host・any は予約名)")

    def path(self, path: str | Path) -> Path:
        return (self.root / path).resolve()


def load_config() -> Config:
    common = subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "--path-format=absolute",
                                      "--git-common-dir"], encoding="utf-8").strip()
    root = Path(common).parent
    file = Path(os.environ.get("RAY_RIG_CONFIG", root / "tools/rig.toml")).resolve()
    with file.open("rb") as stream:
        return Config(root, file, tomllib.load(stream))
