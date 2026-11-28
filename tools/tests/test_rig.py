import io
import json
import subprocess
import sys
from pathlib import Path

import pytest
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from lib.rig.config import Config
from lib.rig.controller import Rig, record
from lib.rig.jobspec import load_job, normalize
from lib.rig.sched import dependencies, plan
from lib.rig.snapshot import extract, freeze, git


@pytest.fixture
def repo(tmp_path: Path) -> Path:
    git(tmp_path, "init", "-q")
    (tmp_path / "shader.glsl").write_text("baseline", encoding="utf-8")
    (tmp_path / ".gitignore").write_text("/state/\n*.ignore\n", encoding="utf-8")
    git(tmp_path, "add", ".")
    git(tmp_path, "-c", "user.name=Test", "-c", "user.email=test@localhost", "commit", "-qm", "test")
    return tmp_path


@pytest.fixture
def config(repo: Path) -> Config:
    return Config(repo, repo / "config.toml", {"state_dir": "state", "host": {"slots": 3, "reserve_short": 1}})


def test_freeze(repo: Path) -> None:
    shader = repo / "shader.glsl"
    shader.write_text("stage", encoding="utf-8")
    git(repo, "add", "shader.glsl")
    shader.write_text("dirty", encoding="utf-8")
    (repo / "new.glsl").write_text("new", encoding="utf-8")
    (repo / "foo.ignore").touch()
    old_index = (repo / ".git/index").read_bytes()
    first = freeze(repo, None)
    second = freeze(repo, None)
    assert first["dirty"]
    assert first["tree"] == second["tree"]
    assert (repo / ".git/index").read_bytes() == old_index
    shader.write_text("after submission", encoding="utf-8")
    path = extract(first, repo / "state")
    assert extract(second, repo / "state") == path
    assert (path / "shader.glsl").read_text(encoding="utf-8") == "dirty"
    assert (path / "new.glsl").is_file()
    assert not (path / "foo.ignore").exists()


def job(key: str, *, game: list[str] | None = None, slots: int = 0, short: bool = False,
        task: str | None = None, now: int = 0) -> dict:
    return record({"task": task or key, "flow": "test"}, key, {},
                  {"game": game or [], "slots": slots, "short": short}, 30, now)


def allocated(queued: list[dict], running: list[dict], *, gates: bool = False, outside: int = 0) -> dict:
    games = {"g1": {"state": "busy"}, "g2": {"state": "free"}, "g3": {"state": "hold"}}
    return {job["id"]: alloc for job, alloc in plan(queued, running, games, 3, 1, outside, gates, 50, 30)}


def test_plan() -> None:
    front = job("a", game=["g1"])
    heavy = job("b", slots=2)
    long = job("c", slots=1, now=25)
    short = job("d", slots=1, short=True, now=26)
    either = job("e", game=["g1", "g2"], now=27)
    hold = job("f", game=["g3"], now=28)
    list_ = [front, long, short, heavy, either, hold]
    assert allocated(list_, []) == {"b": {"slots": 2}, "d": {"slots": 1}, "e": {"game": "g2", "slots": 0}}
    same_task = job("x", slots=1, short=True, task=long["task"])
    assert allocated([same_task, *list_], [long]) == {"d": {"slots": 1}, "e": {"game": "g2", "slots": 0}}
    assert allocated(list_, [], gates=True) == {"e": {"game": "g2", "slots": 0}}
    assert allocated([short], [], outside=3) == {}
    front["after"] = ["x"]
    assert dependencies(front, {"x": "running"}) == "pending"
    assert dependencies(front, {"x": "failed"}) == "failed"
    assert dependencies(front, {"x": "done"}) == "ready"


def test_verify(config: Config, monkeypatch: pytest.MonkeyPatch) -> None:
    job_spec = {"task": "test1", "flow": "verify", "tree": ".", "ref": "HEAD",
                "checks": [{"kind": "validate", "args": ["--full"]},
                           {"kind": "iris_print", "args": ["--profile=EXTREME"]}, {"kind": "gl"}]}
    entries, warnings = normalize(config, job_spec, dry=True)
    assert not warnings
    assert [(need["slots"], need["short"], limit) for _, need, limit in entries] == [(2, False, 180), (2, False, 180), (1, True, 20)]
    rig = Rig(config)
    monkeypatch.setattr(rig, "schedule", lambda: None)
    parent, _ = rig.submit(job_spec, dry=False)
    assert parent["children"] == [f"{parent['id']}.{i}" for i in (1, 2, 3)]
    assert [rig.store.job(key)["spec"]["kind"] for key in parent["children"]] == ["validate", "iris_print", "gl"]
    for check in ({"kind": "nonsense"}, {"kind": "custom", "cmd": ["example"]},
                  {"kind": "custom", "cmd": ["example"], "weight": 1}, {"kind": "gl", "args": ["--time"]},
                  {"kind": "validate", "args": ["--jobs=9"]}):
        with pytest.raises(ValueError):
            normalize(config, job_spec | {"checks": [check]}, dry=True)
    with pytest.raises(ValueError, match="重複"):
        load_job(io.StringIO('{"variants":{"a":{},"a":{}}}'))
    with pytest.raises(ValueError):
        normalize(config, job_spec | {"ref": "nonexistent"}, dry=True)


def test_suspend_child(tmp_path: Path) -> None:
    import time

    import psutil

    from lib.rig.process import resume, suspend, tree
    from lib.rig.store import file_lock, locked

    gate = tmp_path / "gate.lock"
    with subprocess.Popen([sys.executable, "-c", "while True: pass"]) as child:
        root = psutil.Process(child.pid)
        paused: set[psutil.Process] = set()
        try:
            time.sleep(0.3)
            workers = tree(root)
            with file_lock(gate):
                assert locked(gate)
                suspend(workers, paused)
                before = sum(proc.cpu_times().user for proc in paused)
                time.sleep(0.15)
                assert paused and sum(proc.cpu_times().user for proc in paused) == before
            assert not locked(gate)
            workers = list(paused)
            resume(paused)
            time.sleep(0.2)
            assert sum(proc.cpu_times().user for proc in workers) > before
        finally:
            from lib.rig.process import stop
            stop(root)


@pytest.fixture
def game_config(repo: Path) -> Config:
    entry = repo / "shaders/lib/settings.glsl"
    entry.parent.mkdir(parents=True)
    entry.write_text("#define TEST_MODE 0 // [0 1 2 3]\nconst float rayLoadNonce = 0.0;\n", encoding="utf-8")
    game1 = {"setup": [{"cmd": "setup"}], "teardown": [{"cmd": "teardown"}], "capture": [],
             "scenes": {"first": {"steps": [{"cmd": "first"}], "after": [{"cmd": "after"}]}}}
    for name, conf in (("g1", game1), ("g2", game1 | {"scenes": {}})):
        (repo / f"{name}.json").write_text(json.dumps(conf), encoding="utf-8")
    return Config(repo, repo / "project.toml", {"state_dir": "state", "host": {"slots": 3},
                  "games": {key: {"dir": key, "scenes": f"{key}.json", "perf": key == "g1"} for key in ("g1", "g2")}})


def game_job() -> dict:
    return {"task": "test1", "flow": "compare", "game": "any", "scenes": ["first"],
            "variants": {"A": {"tree": "."}, "B": {"tree": ".", "set": {"TEST_MODE": 2}}}}


def test_game_spec(game_config: Config) -> None:
    rig = Rig(game_config)
    options = rig.config.root / "sample.txt"
    options.write_text("# header\nTEST_MODE=1\nBASE=3\n", encoding="utf-8")
    spec, _ = normalize(game_config, game_job() | {"settings": "sample.txt", "set": {"TEST_MODE": 3}}, dry=True)
    game, need, _ = spec[0]
    assert need["game"] == ["g1"]
    assert game["variants"]["A"]["values"] == {"BASE": "3", "TEST_MODE": "3"}
    assert game["variants"]["B"]["values"] == {"BASE": "3", "TEST_MODE": "2"}
    assert {"screenshot": "rig_dry_first_A1"} in game["first_steps"]
    for bad in ({"game": "unknown"}, {"variants": {}}, {"scenes": ["unknown"]},
                {"extra": {"before": [{"fps": 2}]}},
                {"scenes": [{"name": "first", "steps": [{"shader_pack": "x"}]}]},
                {"scenes": [{"name": "first", "steps": [], "capture": [{"reload_shaders": True}]}]}):
        with pytest.raises(ValueError):
            normalize(game_config, game_job() | bad, dry=True)


@pytest.mark.parametrize("flow", ["compare", "abba"])
def test_game_flow(game_config: Config, monkeypatch: pytest.MonkeyPatch, flow: str) -> None:
    from contextlib import contextmanager

    from lib.game import session as game_session
    from lib.rig import games
    from lib.rig.store import write_bytes

    rig = Rig(game_config)
    game = rig.config.games["g1"].directory
    home = str(rig.config.root)
    ray = game / "shaderpacks/Ray.txt"
    screens = game / "screenshots"
    screens.mkdir(parents=True)
    for file in ("full_keep.png", "2026-08-02_12.34.56.png"):
        (screens / file).touch()
    (screens / "full").mkdir()
    original = b"# baseline\r\nTEST_MODE=1\r\n"
    write_bytes(ray, original)
    write_bytes(rig.store.baseline("g1"), original)
    source = game_job() | {"flow": flow, "fps": 1, "extra": {"before": [{"cmd": "build"}], "after": [{"cmd": "tear"}]}}
    normalized, _ = normalize(game_config, source, dry=False)
    current = record(source, "1128-000000-f0000000", *normalized[0], 0)
    current["alloc"] = {"game": "g1"}
    rig.store.out(current).mkdir(parents=True)
    target = home
    gated = False
    events = []

    def restore(_link: Path, path: str) -> None:
        nonlocal target
        target = path

    @contextmanager
    def gate(*_: object):
        nonlocal gated
        gated = True
        try:
            yield
        finally:
            gated = False

    def fake_send(_game: Path, req: dict, _timeout: float, _lines: int) -> tuple[dict, list[str]]:
        events.append(req["steps"])
        for step in req["steps"]:
            assert ("fps" in step) == gated
            if "fps" in step:
                assert len(req["steps"]) == 1
            if shot := step.get("screenshot"):
                Image.new("RGB", (2, 2)).save(screens / f"{shot}.png")
        if target == home and "reload_shaders" in req["steps"][0]:
            ray.write_text("# written by Iris\nTEST_MODE=1\n", encoding="utf-8")
        return {"ok": True, "results": [{"value": {"frame_ms": 16.0}}] * len(req["steps"])}, []

    monkeypatch.setattr(game_session, "restore_junction", restore)
    monkeypatch.setattr(games, "measurement", gate)
    monkeypatch.setattr(games, "check_stop", lambda *_: 60)
    original_session = game_session.GameSession
    monkeypatch.setattr(games, "GameSession", lambda game, conf, timeout, _send, **kwargs:
                        original_session(game, conf, timeout, fake_send, **kwargs))
    result = {}
    assert games.run_game(rig, current, result) == "done"
    assert [row["variant"] for row in result["frame_ms"]] == list("ABBA")
    assert len(result["shots"]) == (4 if flow == "compare" else 0)
    assert (rig.store.out(current) / "report.md").is_file()
    assert ray.read_bytes() == original and target == home
    assert {"cmd": "tear"} in events[-2]
    assert {p.name for p in screens.iterdir()} == {"full", "full_keep.png", "2026-08-02_12.34.56.png"}


def test_session_restores_after_error(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    from lib.game import session

    ray = tmp_path / "shaderpacks/Ray.txt"
    ray.parent.mkdir()
    ray.write_bytes(b"TEST_MODE=2\n")

    def junction(_link: Path, _path: str) -> None:
        raise OSError("ジャンクションの先が違う")

    def send(*_: object) -> tuple[dict, list[str]]:
        return {"ok": True}, []

    monkeypatch.setattr(session, "restore_junction", junction)
    restored = session.GameSession(tmp_path, {}, 1, send, session.Restore(b"TEST_MODE=1\n", tmp_path, lambda: False))
    with pytest.raises(RuntimeError, match="test"):
        with restored:
            raise RuntimeError("test")
    assert not restored.restored["junction_ok"]
    assert ray.read_bytes() == b"TEST_MODE=1\n"


def test_unpicked_command_is_not_left_for_agent(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    import mc

    monkeypatch.setattr(mc, "PICKUP_SEC", 0.01)
    status, logs = mc.send_job(tmp_path, {"steps": [{"info": True}]}, 1, cancel_unpicked=True)
    assert status["not_picked_up"] and not logs
    assert not (tmp_path / "minescript/ray/cmd.json").exists()
