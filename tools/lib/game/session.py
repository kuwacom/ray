import json
import os
import sys
import time
import traceback
from collections.abc import Callable
from pathlib import Path

from mc import send_job
from shader_options import read_options, write_options

from .pack_link import junction_target, restore_junction, same_path, set_junction
from .scenes import DROP_CLEAR, RESTORE_TILE_DROPS, Step

Send = Callable[[Path, dict, float, int], tuple[dict, list[str]]]


def same_value(a: str | None, b: str | None) -> bool:
    if a == b:
        return True
    try:
        return a is not None and b is not None and float(a) == float(b)
    except ValueError:
        return False


class GameSession:
    def __init__(self, game: Path, conf: dict, timeout: float, send: Send = send_job) -> None:
        self.game, self.conf, self.timeout, self.send = game, conf, timeout, send
        self.ray_txt = game / "shaderpacks/Ray.txt"
        self.link = game / "shaderpacks/Ray"
        self.logs: list[str] = []
        self.override_warnings: list[str] = []

    def run(self, steps: list[Step], *, timeout: float | None = None, log_lines: int = 20) -> tuple[dict, float]:
        started = time.time()
        status, hits = self.send(self.game, {"steps": steps}, self.timeout if timeout is None else timeout, log_lines)
        self.logs.extend(h for h in hits if any(w in h.lower() for w in ("error", "exception", "fail")))
        return status, time.time() - started

    def use(self, target: str | None, header: list[str], values: dict[str, str]) -> None:
        write_options(self.ray_txt, header, values)
        if target and not same_path(junction_target(self.link), Path(target).resolve()):
            set_junction(self.link, target)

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

    def close_standalone(self, original_text: str | None, original_target: str | None) -> None:
        ray_txt, link = self.ray_txt, self.link
        # 始めの Ray.txt とパックに戻して読み直す (撮影の前の状態)。どこかが失敗しても残りは続け、最後にまとめて大きくエラーにする
        problems: list[str] = []
        if original_text is not None:
            try:
                tmp = ray_txt.with_suffix(".tmp")
                tmp.write_text(original_text, encoding="utf-8")
                os.replace(tmp, ray_txt)
            except OSError as e:
                problems.append(f"Ray.txt を戻せない: {e}")
        junction_ok = True
        if original_target:
            try:
                restore_junction(link, original_target)
            except OSError as e:
                junction_ok = False
                problems.append(f"{e}。手で戻す: rmdir \"{link}\" してから mklink /J \"{link}\" \"{original_target}\" "
                                f"(\"{link}.abscene\" が残っていれば rmdir)")
        if junction_ok:
            try:
                status, _ = self.send(self.game, {"steps": self.conf.get("teardown", []) + RESTORE_TILE_DROPS + DROP_CLEAR + [{"reload_shaders": True}]},
                                     self.timeout, 0)
                if status.get("timeout") or not status.get("ok"):
                    problems.append(f"最後の再読み込みのジョブが失敗した: {json.dumps(status, ensure_ascii=False)[:500]}")
            except Exception as e:
                problems.append(f"最後の再読み込みのジョブを送れない: {e}")
        else:
            problems.append("最後の再読み込みはしていない (戻せていない)")
        if problems:
            # SystemExit が途中の例外を隠さないよう、先に出す
            if sys.exc_info()[1] is not None:
                traceback.print_exception(sys.exc_info()[1])
            banner = "!" * 70
            print("\n".join(["", banner, "ab_scene: 後始末に失敗した。ゲームの状態を確かめる", *problems, banner]), file=sys.stderr)
            raise SystemExit(1)
