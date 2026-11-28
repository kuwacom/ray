import json
import sys
from pathlib import Path
from unittest.mock import patch

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ab_scene
import run_scene
from lib.game import flows, report, session

FIXTURE = Path(__file__).with_name("scene_steps.json")
SCENES = {
    "setup": [{"cmd": "setup"}], "teardown": [{"cmd": "teardown"}],
    "capture": [{"screenshot": "{name}"}, {"wait": 1}, {"cmd": "clean"}],
    "scenes": {
        name: {"steps": [{"cmd": "execute in minecraft:the_nether run tp @s 0 64 0"},
                         {"cmd": "position {name}"}],
               "after": [{"cmd": "after"}, {"cmd": "execute in minecraft:overworld run tp @s 0 64 0"}, {"wait": 3}]}
        for name in ("n1", "n2")
    },
}


def record(tmp: Path) -> dict:
    (tmp / "scenes.json").write_text(json.dumps(SCENES), encoding="utf-8")
    game = tmp / "game"
    pack = game / "shaderpacks"
    pack.mkdir(parents=True)
    ray = pack / "Ray.txt"
    original = "# baseline\nCLOUDS=1\n"
    home, other = tmp / "home", tmp / "other"
    (other / "shaders").mkdir(parents=True)
    records = {}
    for fps in (False, True):
        ray.write_text(original, encoding="utf-8")
        target = str(home)
        events = []

        def junction(_link: Path, dest: str) -> None:
            nonlocal target
            events.append(["switch", Path(dest).name, ray.read_text(encoding="utf-8")])
            target = dest

        def send(_game: Path, job: dict, timeout: float, log_lines: int) -> tuple[dict, list]:
            events.append([job["steps"], timeout, log_lines, Path(target).name, ray.read_text(encoding="utf-8")])
            return {"ok": True, "results": [{"value": {"frame_ms": 12}, "sec": 4}] * len(job["steps"])}, []

        argv = ["ab_scene", "n1", "n2", "--variant", "A=", "--variant",
                f"B=dir:{other};CLOUDS=0" if fps else "B=CLOUDS=0", "--out", str(tmp)]
        if fps:
            argv += ["--fps", "4"]
        with (patch.object(sys, "argv", argv), patch.dict("os.environ", {"RAY_MC_DIR": str(game)}),
              patch.object(ab_scene, "ROOT", tmp), patch.object(ab_scene, "send_job", send),
              patch.object(flows, "junction_target", lambda _: target), patch.object(session, "junction_target", lambda _: target),
              patch.object(session, "set_junction", junction), patch.object(session, "restore_junction", junction),
              patch.object(report, "wait_files"), patch.object(report, "make_sheet"),
              patch.object(report, "diff_stats", return_value=dict.fromkeys(("mean", "p99", "max", "over", "mean_color"), 0))):
            ab_scene.main()
        assert ray.read_text(encoding="utf-8") == original
        assert target == str(home)
        records[f"ab_fps_{fps}"] = events

    def mc_cli(cmd: list[str], env: dict) -> int:
        records["run_scene"] = [json.loads(cmd[2]), cmd[3:]]
        return 0

    with (patch.object(sys, "argv", ["run_scene", "--all", "--reload", "--stay", "--tag", "record"]),
          patch.object(run_scene, "ROOT", tmp), patch.object(run_scene.subprocess, "call", mc_cli),
          pytest.raises(SystemExit, match="^0$")):
        run_scene.main()
    return records


def test_scene_steps(tmp_path: Path) -> None:
    assert record(tmp_path) == json.loads(FIXTURE.read_text(encoding="utf-8"))
