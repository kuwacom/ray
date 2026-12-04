import io
import json
import os
import subprocess
import sys
import time
from pathlib import Path

import pytest
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from lib.rig.config import Config
from lib.rig.controller import Rig, record
from lib.rig.jobspec import load_job, normalize
from lib.rig.reload_history import remember_reloads
from lib.rig.restart import Client
from lib.rig.sched import dependencies, plan
from lib.rig.snapshot import extract, freeze, git
from mc import shader_log_summary


def test_slow_reload_requires_same_input_and_game_session(tmp_path: Path) -> None:
    path = tmp_path / "reloads.json"
    client = Client(20, 100., "test")
    inputs = {"a": ("tree-a", {"QUALITY": "1"}), "alias": ("tree-a", {"QUALITY": "1"}),
              "other-settings": ("tree-a", {"QUALITY": "2"}), "b": ("tree-b", {"QUALITY": "1"})}

    def row(name: str, sec: float, dimension: str = "minecraft:overworld") -> dict:
        return dict(variant=name, ok=True, log_errors=[], not_applied=[], dimension=dimension, steps_sec={"iris": sec})

    assert remember_reloads(path, client, inputs, [row("a", 300.), row("a", 60.), row("other-settings", 340.),
                                                   row("a", 340., "minecraft:the_nether"), row("b", 340.)]) is None
    assert remember_reloads(path, client, inputs, [row("alias", 341.), row("a", 350.)]) == {
        "version": "tree-a", "previous_sec": 60., "sec": 341., "versions": 2}
    assert remember_reloads(path, Client(21, 200., "test"), inputs, [row("a", 350.)]) is None


def test_reload_dimension_survives_noisy_link_log(tmp_path: Path) -> None:
    log = tmp_path / "logs/latest.log"
    log.parent.mkdir()
    log.write_text("Creating pipeline for dimension minecraft:overworld\n" + "shader C7011 warning\n" * 30,
                   encoding="utf-8")
    tail, dimension = shader_log_summary(tmp_path, 0, 20)
    assert tail == ["shader C7011 warning"] * 20
    assert dimension == "minecraft:overworld"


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


def test_freeze_crlf(repo: Path) -> None:
    git(repo, "config", "core.autocrlf", "true")
    ignore = repo / ".gitignore"
    ignore.write_bytes(b"/state/\r\n*.ignore\r\n")
    assert not freeze(repo, None)["dirty"]


def job(key: str, *, game: list[str] | None = None, slots: int = 0, short: bool = False,
        task: str | None = None, now: int = 0) -> dict:
    return record({"task": task or key, "flow": "test"}, key, {},
                  {"game": game or [], "slots": slots, "short": short}, 30, now)


def allocated(queued: list[dict], running: list[dict], *, gates: bool = False) -> dict:
    games = {"g1": {"state": "busy"}, "g2": {"state": "free"}, "g3": {"state": "hold"}}
    return {job["id"]: alloc for job, alloc in plan(queued, running, games, 3, 1, gates, 50, 30)}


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
    assert allocated([heavy, job("light", slots=1, now=40)], [long]) == {}
    assert allocated([job("aged", game=["g1", "g2"], now=0), either], [], gates=True) == {"aged": {"game": "g2", "slots": 0}}
    games = {"g1": {"state": "busy"}, "g2": {"state": "free"}}
    assert plan([front, job("later", game=["g1", "g2"], now=30)], [], games, 3, 1, False, 50, 30)[0][1]["game"] == "g2"
    front["after"] = ["x"]
    assert dependencies(front, {"x": "running"}) == "pending"
    assert dependencies(front, {"x": "failed"}) == "failed"
    assert dependencies(front, {"x": "done"}) == "ready"


def test_priority_and_long_wait() -> None:
    running = job("current", slots=2)
    regular = job("regular", slots=2, now=31)
    urgent = job("urgent", slots=2, now=40) | {"priority": 2}
    aged = job("aged", slots=2, now=10) | {"priority": -2}
    short = job("short", slots=1, short=True, now=35)

    def order(queued: list[dict], active: list[dict]) -> list[str]:
        return [item["id"] for item, _ in plan(queued, active, {}, 5, 2, False, 50, 30)]

    assert order([regular, urgent], []) == ["urgent"]
    assert order([regular, urgent, short], [running]) == ["short"]
    assert order([regular, urgent, short, aged], [running]) == ["aged", "short"]
    assert order([regular, urgent, aged], []) == ["aged"]


def test_verify(config: Config, monkeypatch: pytest.MonkeyPatch) -> None:
    job_spec = {"task": "test1", "flow": "verify", "priority": 2, "tree": ".", "ref": "HEAD",
                "checks": [{"kind": "validate", "args": ["--full"]},
                           {"kind": "iris_print", "args": ["--profile=HIGH,EXTREME"]}, {"kind": "gl"}]}
    entries, warnings = normalize(config, job_spec, dry=True)
    assert not warnings
    assert [(need["slots"], need["short"], limit) for _, need, limit in entries] == [(2, False, 180), (2, False, 180), (1, True, 20)]
    rig = Rig(config)
    monkeypatch.setattr(rig, "schedule", lambda: None)
    parent, _ = rig.submit(job_spec, dry=False)
    assert parent["children"] == [f"{parent['id']}.{i}" for i in (1, 2, 3)]
    assert [rig.store.job(key)["spec"]["kind"] for key in parent["children"]] == ["validate", "iris_print", "gl"]
    assert all(rig.store.job(key)["priority"] == 2 for key in [parent["id"], *parent["children"]])
    for priority in (True, 3, -3, 1.5):
        with pytest.raises(ValueError, match="priority"):
            normalize(config, job_spec | {"priority": priority}, dry=True)
    for check in ({"kind": "nonsense"}, {"kind": "custom", "cmd": ["example"]},
                  {"kind": "custom", "cmd": ["example"], "weight": 1}, {"kind": "gl", "args": ["--time"]},
                  {"kind": "validate", "args": ["--jobs=9"]}):
        with pytest.raises(ValueError):
            normalize(config, job_spec | {"checks": [check]}, dry=True)
    with pytest.raises(ValueError, match="重複"):
        load_job(io.StringIO('{"variants":{"a":{},"a":{}}}'))
    with pytest.raises(ValueError):
        normalize(config, job_spec | {"ref": "nonexistent"}, dry=True)


def test_equiv_and_link_time(config: Config) -> None:
    spec = {"task": "test1", "flow": "verify", "tree": ".", "ref": "HEAD"}
    with pytest.raises(ValueError, match="--base"):
        normalize(config, spec | {"checks": [{"kind": "equiv"}]}, dry=False)
    spec.pop("ref")
    world = config.root / "shaders/world0"
    world.mkdir(parents=True)
    for i in range(5):
        (world / f"composite{i}.csh").touch()
    [(check, _, _)], _ = normalize(config, spec | {"checks": [{"kind": "equiv"}]}, dry=False)
    assert check["args"][-1] == check["source"]["commit"] != check["args"][-3]
    for args in ([], ["--filter", "composite"], ["--filter", "composite1", "--full"],
                 ["--filter", "composite1", "--reps=5"], ["--filter", "composite1", "--fil=composite"]):
        with pytest.raises(ValueError, match="--filter"):
            normalize(config, spec | {"checks": [{"kind": "link_time", "args": args}]}, dry=True)
    [(check, _, _)], _ = normalize(config, spec | {"checks": [{"kind": "link_time", "args": ["--filter=composite1"]}]}, dry=False)
    assert check["args"][0] == "--time"


def test_recover(config: Config, monkeypatch: pytest.MonkeyPatch) -> None:
    from lib.rig import controller

    rig, now = Rig(config), time.time()
    missing, over = (job(key, slots=1, now=int(now - 700)) for key in ("missing", "over"))
    for item, started in ((missing, now), (over, now - 661)):
        item.update(state="running", started_at=started, limit_min=1, alloc={"game": None})
    over.update(runner_pid=123, runner_created=42)
    stopped = []
    monkeypatch.setattr(controller, "identity", lambda _pid, _created: "runner")
    monkeypatch.setattr(controller, "stop", stopped.append)
    rig.store.save(missing)
    rig.store.save(over)
    assert rig.recover() == [] and stopped == ["runner"]
    assert [rig.store.job(key)["state"] for key in ("missing", "over")] == ["lost", "timeout"]


@pytest.mark.parametrize(("child_state", "parent_state"), [("done", "done"), ("failed", "failed"), ("cancelled", "cancelled")])
def test_cancel_and_parent(config: Config, child_state: str, parent_state: str) -> None:
    import psutil

    rig = Rig(config)
    parent, queued, running = (job(key, slots=1) for key in ("parent", "parent.1", "parent.2"))
    parent.update(children=[queued["id"], running["id"]])
    running.update(state="running", started_at=time.time(), alloc={"slots": 1})
    for item in (parent, queued, running):
        rig.store.save(item)
    if child_state == "cancelled":
        with subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"]) as worker:
            try:
                running.update(runner_pid=worker.pid, runner_created=psutil.Process(worker.pid).create_time())
                rig.store.save(running)
                rig.cancel("parent")
                assert worker.poll() is not None
            finally:
                if worker.poll() is None:
                    worker.kill()
        assert rig.store.job(queued["id"])["state"] == "cancelled"
        assert rig.store.job(running["id"])["state"] == "cancelled"
    else:
        rig.finish(queued, "done", {})
        rig.finish(running, child_state, {})
    rig.update_parents(rig.store.jobs())
    assert rig.store.job(parent["id"])["state"] == parent_state


def test_notices(config: Config) -> None:
    from lib.rig.notify import notices

    rig = Rig(config)
    assert config.notify_after == 30 * 60
    config.notify_command = ["send", "{session}", "{message}"]
    now = time.time()
    for key, session in (("a", "ses_one"), ("b", "ses_one"), ("c", "ses_two"), ("fresh", "ses_one"),
                         ("read", "ses_one"), ("nobody", None)):
        item = job(key)
        item["session"] = session
        rig.finish(item, "done", {})
        if key != "fresh":
            item["ended_at"] = now - 31 * 60
            rig.store.save(item)
            if key == "read":
                os.utime(item["result"], (now - 1, item["ended_at"]))
    commands = notices(rig)
    assert len(commands) == 2
    messages = {session: message for _, session, message in commands}
    assert messages == {"ses_one": "rig の未受け取り 2 件: a, b (メインへの転送不要)",
                        "ses_two": "rig の未受け取り 1 件: c (メインへの転送不要)"}
    assert rig.store.job("read")["fetched_at"]
    assert not rig.store.job("fresh")["notified_at"]
    assert notices(rig) == []


def test_status_and_result_acknowledge(config: Config) -> None:
    from argparse import Namespace
    from rig import read_result, status, wait

    rig = Rig(config)
    item, other = job("item"), job("other")
    rig.store.save(item)
    args = Namespace(id=item["id"], timeout_min=0)
    assert wait(rig, args) == 2 and rig.store.job(item["id"])["fetched_at"] is None
    rig.finish(item, "done", {})
    status(rig, args)
    assert rig.store.job(item["id"])["fetched_at"]
    rig.finish(other, "done", {"answer": 42})
    with rig.store.lock():
        assert read_result(rig, other["id"])["answer"] == 42
    assert rig.store.job(other["id"])["fetched_at"]


def test_wait_acknowledges_verify_children(config: Config) -> None:
    from argparse import Namespace
    from rig import wait

    rig = Rig(config)
    parent, child = job("parent"), job("parent.1")
    child["parent"], parent["children"] = parent["id"], [child["id"]]
    rig.finish(child, "done", {})
    rig.store.save(parent)
    rig.update_parents(rig.store.jobs())
    assert wait(rig, Namespace(id=parent["id"], timeout_min=0)) == 0
    assert rig.store.job(parent["id"])["fetched_at"] == rig.store.job(child["id"])["fetched_at"] is not None


def test_gate_wait(config: Config, monkeypatch: pytest.MonkeyPatch) -> None:
    from contextlib import ExitStack
    from lib.rig import runner
    from lib.rig.store import file_lock

    rig = Rig(config)
    clock = [time.time()]
    game = job("game", game=["g"], now=int(clock[0]))
    game.update(state="running", started_at=clock[0], alloc={"game": "g"}, limit_min=45)
    rig.store.save(game)
    for key, pid in (("alive", 10), ("lost", 20)):
        check = job(key, slots=1)
        check.update(state="running", runner_pid=pid, runner_created=1)
        rig.store.save(check)
    with ExitStack() as blocked:
        assert blocked.enter_context(file_lock(rig.store.locks / "gate-host.lock"))

        def advance(_seconds: float) -> None:
            clock[0] += 46 * 60
            blocked.close()

        monkeypatch.setattr(runner.time, "sleep", advance)
        monkeypatch.setattr(runner.time, "time", lambda: clock[0])
        monkeypatch.setattr(runner, "identity", lambda pid, _: pid == 10)
        monkeypatch.setattr(runner, "GATE_TIMEOUT", 0)
        result = {}
        with runner.measurement(rig, game, "g", result):
            assert runner.check_stop(rig, game) == 45 * 60
    assert result["gate_warnings"] == [{"gate": "g", "unpaused": ["alive"]}]


def test_suspend_child(tmp_path: Path) -> None:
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
    entry.write_text("#define TEST_MODE 0 // [0 1 2 3]\n#define DEFAULT_MODE 0 // [0 1]\nconst float rayLoadNonce = 0.0;\n", encoding="utf-8")
    game1 = {"setup": [{"cmd": "setup"}], "teardown": [{"cmd": "teardown"}], "capture": [],
             "scenes": {"first": {"steps": [{"cmd": "first"}], "after": [{"cmd": "after"}]}}}
    for name, conf in (("g1", game1), ("g2", game1 | {"scenes": {}})):
        (repo / f"{name}.json").write_text(json.dumps(conf), encoding="utf-8")
    return Config(repo, repo / "project.toml", {"state_dir": "state", "host": {"slots": 3},
                  "games": {key: {"dir": key, "scenes": f"{key}.json", "perf": key == "g1"} for key in ("g1", "g2")}})


def test_idle_game_status(game_config: Config, capsys: pytest.CaptureFixture) -> None:
    from argparse import Namespace
    from rig import status

    rig = Rig(game_config)
    rig.store.save(job("ready", game=["g1"]))
    rig.store.save(job("blocked", game=["g1"]) | {"eligible_at": None})
    status(rig, Namespace(id=None, json=True))
    assert json.loads(capsys.readouterr().out)["games"] == {
        "g1": {"state": "free", "ready": ["ready"], "blocked": ["blocked"]},
        "g2": {"state": "free", "ready": [], "blocked": []},
    }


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
    inline = game_job() | {"scenes": [{"name": "inline", "steps": []}]}
    for changes, keys in (({}, ["g1", "g2"]), ({"fps": 2}, ["g1"]), ({"flow": "abba"}, ["g1"]),
                          ({"flow": "reload_time"}, ["g1", "g2"])):
        assert normalize(game_config, inline | changes, dry=True)[0][0][1]["game"] == keys
    inline.pop("game")
    assert normalize(game_config, inline, dry=True)[0][0][1]["game"] == ["g1", "g2"]
    assert normalize(game_config, inline | {"game": "g1"}, dry=True)[0][0][1]["game"] == ["g1"]
    with pytest.raises(ValueError, match="game"):
        normalize(game_config, inline | {"fps": 2}, dry=True)
    with pytest.raises(ValueError, match="baseline"):
        normalize(game_config, inline, dry=False)
    baseline = rig.store.baseline("g2")
    baseline.parent.mkdir(parents=True)
    baseline.touch()
    assert normalize(game_config, inline, dry=False)[0][0][1]["game"] == ["g2"]
    with pytest.raises(ValueError, match="perf"):
        normalize(game_config, inline | {"game": "g2", "fps": 2}, dry=True)
    for bad in ({"game": "unknown"}, {"variants": {}}, {"scenes": ["unknown"]},
                {"extra": {"before": [{"fps": 2}]}},
                {"scenes": [{"name": "first", "steps": [{"shader_pack": "x"}]}]},
                {"scenes": [{"name": "first", "steps": [], "capture": [{"reload_shaders": True}]}]}):
        with pytest.raises(ValueError):
            normalize(game_config, game_job() | bad, dry=True)


@pytest.mark.parametrize("flow", ["compare", "abba", "retry", "minimized"])
def test_game_flow(game_config: Config, monkeypatch: pytest.MonkeyPatch, flow: str) -> None:
    from contextlib import contextmanager, nullcontext

    from lib.game import session as game_session
    from lib.rig import games, runner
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
    original = b"# baseline\r\nTEST_MODE=1\r\nDEFAULT_MODE=0\r\nREMOVED=1\r\n"
    write_bytes(ray, original)
    write_bytes(rig.store.baseline("g1"), original)
    source = game_job() | {"flow": "compare" if flow in ("compare", "retry") else "abba", "fps": 1,
                           "extra": {"before": [{"cmd": "build"}], "after": [{"cmd": "tear"}]}}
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
        if flow == "retry" and {"cmd": "setup"} in req["steps"]:
            return {"timeout": True, "not_picked_up": True}, []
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
    def guard(*_: object):
        if flow == "minimized":
            raise ValueError("ゲームの窓が最小化されている")
        return nullcontext()

    monkeypatch.setattr(games, "guard_frame_window", guard)
    monkeypatch.setattr(games, "check_stop", lambda *_: 60)
    original_session = game_session.GameSession
    monkeypatch.setattr(games, "GameSession", lambda game, conf, timeout, _send, **kwargs:
                        original_session(game, conf, timeout, fake_send, **kwargs))
    if flow == "retry":
        current.update(state="running", started_at=time.time())
        rig.store.save(current)
        monkeypatch.setattr(runner, "isolate_runner", lambda: None)
        runner.run(rig, current["id"])
        assert rig.store.job(current["id"])["state"] == "queued"
        assert rig.store.game_state("g1")["state"] == "hold"
        assert ray.read_bytes() == original and target == home
        return
    result = {}
    if flow == "minimized":
        assert games.run_game(rig, current, result) == "failed"
        assert result["reason"] == "ゲームの窓が最小化されている"
        assert result["frame_ms"] == []
        assert not any("fps" in step for request in events for step in request)
        assert ray.read_bytes() == original and target == home
        return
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
