import json
import shutil
import sys
import time
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from pathlib import Path

from mc import send_job, wait_agent_idle
from shader_options import load_defaults, parse_options, read_options, write_options

from .pack_link import junction_target, restore_junction, same_path, set_junction
from .report import wait_files
from .scenes import DROP_CLEAR, RESTORE_TILE_DROPS, Step

Send = Callable[[Path, dict, float, int], tuple[dict, list[str]]]


@dataclass
class Restore:
    baseline: bytes | None
    home: Path | None
    reload: Callable[[], bool]
    extra_after: list[Step] = field(default_factory=list)
    pending: list[Step] = field(default_factory=list)


def same_value(a: str | None, b: str | None) -> bool:
    if a == b:
        return True
    try:
        return a is not None and b is not None and float(a) == float(b)
    except ValueError:
        return False


class GameSession:
    def __init__(self, game: Path, conf: dict, timeout: float, send: Send = send_job,
                 restore: Restore | None = None, *, standalone: bool = False) -> None:
        self.game, self.conf, self.timeout, self.send = game, conf, timeout, send
        self.ray_txt = game / "shaderpacks/Ray.txt"
        self.link = game / "shaderpacks/Ray"
        self.logs: list[str] = []
        self.last_logs: list[str] = []
        self.override_warnings: list[str] = []
        self.restore = restore
        self.standalone = standalone
        self.restored: dict = {}

    def __enter__(self) -> "GameSession":
        return self

    def __exit__(self, *_: object) -> None:
        try:
            self.restored = self.close()
        except (OSError, ValueError) as error:
            self.restored = dict(junction=str(self.restore.home), junction_ok=False, ray_txt_ok=False,
                                 reloaded=False, errors=[str(error)])

    def run(self, steps: list[Step], *, timeout: float | None = None, log_lines: int = 20) -> tuple[dict, float]:
        started = time.monotonic()
        status, hits = self.send(self.game, {"steps": steps}, self.timeout if timeout is None else timeout, log_lines)
        self.last_logs = hits
        self.logs.extend(h for h in hits if any(w in h.lower() for w in ("error", "exception", "fail")))
        return status, time.monotonic() - started

    def use(self, target: str | None, header: list[str], values: dict[str, str]) -> tuple[float, float]:
        started = time.monotonic()
        if not self.standalone and target:
            restore_junction(self.link, target)
        switched = time.monotonic()
        write_options(self.ray_txt, header, values)
        written = time.monotonic()
        if self.standalone and target and not same_path(junction_target(self.link), Path(target).resolve()):
            set_junction(self.link, target)
        return switched - started + (time.monotonic() - written), written - switched

    def check_applied(self, name: str, sets: dict[str, str], scene_name: str, defaults: dict) -> list[str]:
        warnings = []
        # Iris は再読み込みの後、パックが受け取った設定だけを Ray.txt に書き直す (既定と同じ値は書かない)
        _, actual = read_options(self.ray_txt)
        for k, v in sets.items():
            if not same_value(actual.get(k), v) and not same_value(defaults.get(k, (None,))[0], v):
                msg = f"警告: {scene_name} {name}: {k}={v} を Iris が受け取っていない (パックに無い設定か不正な値)"
                warnings.append(msg)
                print(msg, file=sys.stderr)
        self.override_warnings.extend(warnings)
        return warnings

    def collect_shots(self, prefix: str, out: Path) -> list[Path]:
        shots = sorted(p for p in (self.game / "screenshots").glob(f"{prefix}*.png") if p.is_file())
        if not shots:
            return []
        try:
            wait_files(shots)
        except SystemExit as error:
            raise ValueError(str(error)) from error
        out.mkdir(parents=True, exist_ok=True)
        return [Path(shutil.move(p, out / p.name)) for p in shots]

    def reload(self, frames: int, settle: float | None, timeout: float, tail: list[Step] | None = None) -> tuple[dict, float]:
        steps: list[Step] = [{"reload_shaders": True}, {"wait_frames": frames, "timeout": timeout}]
        if settle is not None:
            steps.append({"wait_frame_time": settle, "timeout": timeout})
        return self.run(steps + (tail or []), timeout=timeout)

    def fps(self, sec: int, timeout: float) -> tuple[dict, float]:
        return self.run([{"fps": sec, "unlimited": True}], timeout=timeout)

    def close(self) -> dict:
        restore = self.restore
        if restore is None:
            raise ValueError("戻し先を指定する")
        result = dict(junction=str(restore.home), junction_ok=True, ray_txt_ok=True, reloaded=False, errors=[])
        errors = result["errors"]
        # 既に受け取られた再読み込みの途中で、ジャンクションや Ray.txt を切り替えない
        if not self.standalone and not wait_agent_idle(self.game, self.timeout):
            errors.append("ray_agent が前のジョブを実行中")
            result.update(junction_ok=False, ray_txt_ok=False)
            return result
        cleanup = self.conf.get("teardown", []) + RESTORE_TILE_DROPS + DROP_CLEAR

        if not self.standalone:
            self.finish_steps(result, restore.pending + restore.extra_after + cleanup,
                              "場面の後片付けが失敗", min(30, self.timeout))
            cleanup = []
        # 単独 CLI は従来の順序で戻し、最後に再読み込みまでを 1 ジョブで送る
        assets = ("ray_txt", "junction") if self.standalone else ("junction", "ray_txt")
        for asset in assets:
            try:
                if asset == "junction" and restore.home:
                    restore_junction(self.link, str(restore.home))
                elif asset == "ray_txt" and restore.baseline is not None:
                    self.write_baseline(restore.baseline)
            except OSError as error:
                result[f"{asset}_ok"] = False
                message = f"{'Ray.txt' if asset == 'ray_txt' else 'ジャンクション'}を戻せない: {error}"
                if asset == "junction" and self.standalone:
                    message += f'。手で戻す: rmdir "{self.link}" してから mklink /J "{self.link}" "{restore.home}" '
                    message += f'("{self.link}.abscene" が残っていれば rmdir)'
                errors.append(message)
        if result["junction_ok"] and ((errors and not self.standalone) or restore.reload()):
            self.reload_home(result, cleanup)
        elif self.standalone:
            errors.append("最後の再読み込みはしていない (戻せていない)")
        return result

    def finish_steps(self, result: dict, steps: list[Step], message: str, timeout: float, *, reload: bool = False) -> None:
        before = len(self.logs)
        try:
            status, sec = self.run(steps, timeout=timeout, log_lines=0 if self.standalone else 20)
            if reload and not self.standalone:
                result["reload_sec"] = round(sec, 3)
                if items := status.get("results"):
                    result["iris_sec"] = items[-1].get("sec")
            if status.get("timeout") or not status.get("ok") or (reload and len(self.logs) != before):
                suffix = f": {json.dumps(status, ensure_ascii=False)[:500]}" if self.standalone else ""
                result["errors"].append(message + suffix)
        except Exception as error:
            result["errors"].append(f"{message}: {error}")

    def reload_home(self, result: dict, cleanup: Sequence[Step] = ()) -> None:
        # 後片付けで非フォーカス時の一時停止を戻した後なので、フレームは待たない
        self.finish_steps(result, [*cleanup, {"reload_shaders": True}], "最後の再読み込みが失敗", self.timeout, reload=True)
        result["reloaded"] = True
        restore = self.restore
        if not self.standalone and result["ray_txt_ok"] and restore.home and restore.baseline is not None:
            self.verify_baseline(restore.home, restore.baseline, result)

    def verify_baseline(self, home: Path, baseline: bytes, result: dict) -> None:
        defaults = load_defaults(home / "shaders")

        def overrides(values: dict[str, str]) -> dict[str, str]:
            return {key: value for key, value in values.items() if key in defaults and not same_value(value, defaults[key][0])}

        expected = parse_options(baseline.decode("utf-8"))[1]
        result["ray_txt_ok"] = overrides(read_options(self.ray_txt)[1]) == overrides(expected)
        if not result["ray_txt_ok"]:
            result["errors"].append("Ray.txt の設定が基準と一致しない")
        # Iris がファイルを書き直した後も、ユーザーのファイルは元のバイト列に戻す
        self.write_baseline(baseline)

    def write_baseline(self, data: bytes) -> None:
        tmp = self.ray_txt.with_suffix(".tmp")
        tmp.write_bytes(data)
        tmp.replace(self.ray_txt)
