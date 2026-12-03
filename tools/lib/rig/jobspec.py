import json
import math
import re
from pathlib import Path, PurePosixPath
from tempfile import TemporaryDirectory
from typing import TextIO

from lib.game.scenes import DROP_CLEAR, NO_TILE_DROPS, load_scenes, named_steps, scene_parts
from shader_options import load_defaults, option_warning, read_options

from .config import NAME, Config
from .snapshot import archive, freeze, git, resolve_ref
from .store import Store

JOB_ID = re.compile(r"[0-9]{4}-[0-9]{6}-[a-f0-9]{8}(?:\.[1-9][0-9]*)?", re.ASCII)
SCRIPTS = dict(validate="validate_shaders.py", gl="gl_compile_check.py", iris_print="gl_compile_check.py",
               link_time="gl_compile_check.py", check_slots="check_slots.py", equiv="equiv_check.py")
GL = {"gl", "iris_print", "link_time"}
GAME_FLOWS = {"compare", "abba", "reload_time"}
FORBIDDEN_STEPS = {"fps", "reload_shaders", "shader_pack"}
SHOT_KEYS = {"screenshot", "burst", "shot"}
LINK_PROGRAM_LIMIT = 4
ARG_PREFIXES = {"--filter": "--fi", "--full": "--fu", "--profile": "--pr", "--jobs": "--j",
                "--world": "--wo", "--section": "--se", "--base": "--ba", "--new": "--ne", "--reps": "--rep",
                "--all": "--a", "--intervals": "--in"}


def load_job(stream: TextIO) -> dict:
    def unique(pairs: list[tuple[str, object]]) -> dict:
        obj = dict(pairs)
        if len(obj) != len(pairs):
            raise ValueError("JSON の名前が重複")
        return obj

    job = json.load(stream, object_pairs_hook=unique)
    if not isinstance(job, dict):
        raise ValueError("ジョブは JSON オブジェクト")
    return job


def strings(value: object, field: str) -> list[str]:
    if not isinstance(value, list) or any(not isinstance(item, str) for item in value):
        raise ValueError(f"{field} は文字列の配列")
    return value


def positive(value: object, field: str, *, allow_zero: bool = False) -> float:
    if type(value) not in (int, float) or not math.isfinite(value) or value < 0 or (not allow_zero and value == 0):
        raise ValueError(f"{field} は{'非負' if allow_zero else '正'}の数")
    return value


def tree_spec(config: Config, spec: dict, dry: bool, warnings: list[str]) -> dict:
    path, ref = config.path(spec["tree"]), spec.get("ref")
    top = Path(git(path, "rev-parse", "--show-toplevel").decode("utf-8"))
    if top.resolve() != path:
        raise ValueError(f"tree は git の作業ツリーの直下を指定する: {path}")
    if path == config.root and ref is None:
        msg = "本体の worktree を ref なしで固めると、ほかの担当の未コミットも入る"
        if msg not in warnings:
            warnings.append(msg)
    if dry:
        return {"repo": str(path), "commit": resolve_ref(path, ref or "HEAD"), "dirty": ref is None,
                "git_dir": git(path, "rev-parse", "--path-format=absolute", "--git-common-dir").decode()}
    return freeze(path, ref)


def check_key(key: str) -> str:
    return next((name for name, prefix in ARG_PREFIXES.items() if key.startswith(prefix) and name.startswith(key)), key)


def flag(args: list[str], name: str) -> bool:
    return any(check_key(arg.partition("=")[0]) == name for arg in args)


def option_value(args: list[str], *names: str) -> str | None:
    for i in reversed(range(len(args))):
        arg = args[i]
        key, eq, value = arg.partition("=")
        if check_key(key) in names:
            if eq:
                return value
            if i + 1 >= len(args):
                raise ValueError(f"{arg} の値が無い")
            return args[i + 1]
        if "-j" in names and key.startswith("-j") and not key.startswith("--"):
            return key[2:]
    return None


def validate_link_filters(args: list[str], filters: list[str], source: dict, dry: bool, *, comparison: bool = False) -> None:
    profile = option_value(args, "--profile") or ""
    world = option_value(args, "--world") or "world0"
    sections = tuple(filter(None, (option_value(args, "--section") or "").split(",")))
    if (not filters or any(not f.strip() for f in filters) or world not in {"world0", "world-1", "world1"}
            or "," in profile or flag(args, "--full")):
        raise ValueError("link_time は --filter または filters 必須。1 プロファイル・1 ディメンションに分ける")
    repo = Path(source["repo"])
    wrappers = f"shaders/{world}"
    if dry and source["dirty"]:
        files = [path.name for path in (repo / wrappers).glob("*")]
    else:
        files = git(repo, "ls-tree", "--name-only", source["commit"], f"{wrappers}/").decode().splitlines()
    stems = {(path.stem, path.suffix == ".csh") for file in files if (path := PurePosixPath(file)).suffix in
             {".vsh", ".gsh", ".fsh", ".csh"} and (not sections or path.stem.startswith(sections))}
    counts = [sum(flt in stem for stem, _ in stems) for flt in filters]
    if not comparison and 0 in counts:
        raise ValueError("link_time の --filter または filters に該当するプログラムがない")
    reps = integer(int(option_value(args, "--reps") or "1"), "--reps")
    total = sum(counts) * reps
    if total > LINK_PROGRAM_LIMIT:
        raise ValueError(f"link_time の --filter または filters を合計 {LINK_PROGRAM_LIMIT} 本以下に絞る (反復込み {total} 本)")


def check_spec(config: Config, source: dict, check: dict, dry: bool, warnings: list[str]) -> tuple[dict, dict, float]:
    kind = check.get("kind")
    if "filters" in check and kind != "link_time":
        raise ValueError("filters は link_time にだけ指定できる")
    spec = {"kind": kind, "source": source}
    if kind == "custom":
        cmd = strings(check.get("cmd"), "cmd")
        weight = check.get("weight")
        short = check.get("short", False)
        if not cmd or type(weight) is not int or weight not in (1, 2) or type(short) is not bool:
            raise ValueError("custom は cmd、weight (1 / 2)、short (真偽値、任意) を指定する")
        spec["cmd"] = cmd
        limit = positive(check.get("timeout_min"), "timeout_min")
    elif kind in SCRIPTS:
        args = strings(check.get("args", []), "args").copy()
        if any(arg.startswith("--") and len(arg) > 2 and any(
                blocked.startswith(arg.partition("=")[0]) for blocked in
                ("--shaders", "--compare-shaders", "--ray", "--time", "--iris-print")) for arg in args):
            raise ValueError("検査の版・Ray.txt・計測モードは args ではなく kind / tree / against / ray で指定する")
        if flag(args, "--changed"):
            if kind not in {"validate", "gl", "iris_print", "check_slots"}:
                raise ValueError("--changed は validate / gl / iris_print / check_slots に指定する")
            ref = option_value(args, "--changed")
            if not ref:
                raise ValueError("--changed は比較元の ref が必要")
            # 実行を待っている間にブランチの先端が動いても、提出時の版と比べる
            i = next(i for i in reversed(range(len(args))) if args[i].partition("=")[0] == "--changed")
            args[i:i + (1 if "=" in args[i] else 2)] = ["--changed", resolve_ref(Path(source["repo"]), ref)]
            spec["changed"] = True
        cliff_only = flag(args, "--cliff-only")
        if cliff_only and (kind != "iris_print" or flag(args, "--margin")):
            raise ValueError("--cliff-only は iris_print にだけ指定できる (--margin と併用不可)")
        full = flag(args, "--full")
        # 極限の段 (EXTREME・EXTREME_PLUS・EXTREME_PLUS2) は重い検査として枠を 2 つ取る
        extreme = any(name.startswith("EXTREME") for name in (option_value(args, "--profile") or "").upper().split(","))
        heavy = (kind in {"validate", "equiv", "iris_print"} and full) or (kind == "iris_print" and extreme)
        slots_all = kind == "check_slots" and flag(args, "--all") and (flag(args, "--intervals") or spec.get("changed"))
        weight = 2 if heavy else 1
        short = kind == "gl" or (kind == "check_slots" and not slots_all) or (kind == "validate" and not full)
        limit = config.limits[kind + ("_heavy" if heavy else "")]
        jobs = option_value(args, "-j", "--jobs")
        if jobs is None:
            args += ["--jobs", str(config.check_jobs)]
        elif not 1 <= int(jobs) <= 4:
            raise ValueError("検査の並列数は 1〜4")
        if (kind in GL or kind == "equiv") and config.check_gpu and not flag(args, "--gpu"):
            args += ["--gpu", config.check_gpu]
        if kind == "iris_print":
            args = ["--iris-print", *([] if cliff_only else ["--margin", "32"]), *args]
        elif kind == "link_time":
            if "filters" in check:
                if flag(args, "--filter"):
                    raise ValueError("link_time の filters と --filter は併用不可")
                filters = strings(check["filters"], "filters")
                if len(set(filters)) != len(filters):
                    raise ValueError("link_time の filters が重複")
                spec["filters"] = filters
            else:
                filters = [option_value(args, "--filter") or ""]
            validate_link_filters(args, filters, source, dry)
            args = ["--time", *args]
            if "against" in check:
                spec["against"] = tree_spec(config, check["against"], dry, warnings)
                validate_link_filters(args, filters, spec["against"], dry, comparison=True)
        elif kind == "equiv":
            repo = Path(source["repo"])
            base, new = option_value(args, "--base"), option_value(args, "--new")
            if not base and not source["dirty"]:
                raise ValueError("equiv は args に --base <比較元のコミット> を指定する")
            args += ["--base", resolve_ref(repo, base or "HEAD"),
                     "--new", resolve_ref(repo, new) if new else source["commit"]]
        if "ray" in check:
            if kind not in GL:
                raise ValueError("ray は gl / iris_print / link_time にだけ指定できる")
            ray = check["ray"]
            if ray.startswith("baseline:"):
                game = ray.split(":", 1)[1]
                if game not in config.games:
                    raise ValueError(f"知らないゲーム: {game}")
                path = Store(config.state).baseline(game)
            else:
                path = config.path(ray)
            spec["ray"] = path.read_bytes().hex()
        spec["args"] = args
    else:
        raise ValueError(f"知らない検査: {kind}")
    if weight > config.slots - (0 if short else config.reserve):
        raise ValueError(f"{kind} に必要な枠 ({weight}) が host 設定を超える")
    return spec, {"game": [], "slots": weight, "short": short}, limit


def integer(value: object, field: str, minimum: int = 1) -> int:
    if type(value) is not int or value < minimum:
        raise ValueError(f"{field} は {minimum} 以上の整数")
    return value


def steps(value: object, field: str) -> list[dict]:
    if not isinstance(value, list) or any(not isinstance(step, dict) or not step for step in value):
        raise ValueError(f"{field} は steps の配列")
    result = []
    for step in value:
        if FORBIDDEN_STEPS & step.keys():
            raise ValueError(f"{field}: fps / reload_shaders / shader_pack は操作手順に書かない")
        step = step.copy()
        for key in SHOT_KEYS & step.keys():
            name = step[key]
            if not isinstance(name, str) or not NAME.fullmatch(name.replace("{name}", "name")):
                raise ValueError(f"{field}: 撮影名は英数字・_- と {{name}} を使う")
            if not name.startswith("{name}"):
                step[key] = f"{{name}}_{name}"
        result.append(step)
    return result


def set_values(value: object) -> dict[str, str]:
    if not isinstance(value, dict):
        raise ValueError("set は設定名と値のオブジェクト")
    result = {}
    for key, entry in value.items():
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", key) or type(entry) not in (str, bool, int, float):
            raise ValueError(f"set の設定名・値が不正: {key}")
        text = str(entry).lower() if isinstance(entry, bool) else str(entry)
        if not re.fullmatch(r"[^\s=]+", text):
            raise ValueError(f"set の値が不正: {key}")
        result[key] = text
    return result


def resolve_settings(config: Config, base: str) -> tuple[bool, list[str], dict[str, str]]:
    if base in ("baseline", "default"):
        return base == "baseline", [], {}
    path = config.path(base)
    if not path.is_file():
        raise ValueError(f"Ray.txt が無い: {path}")
    header, values = read_options(path)
    return False, header, values


def game_scenes(config: Config, key: str, requested: list, *, reload_only: bool) -> dict | None:
    conf = load_scenes(config.games[key].scenes)
    if any(isinstance(scene, str) and scene not in conf["scenes"] for scene in requested):
        return None
    result = {name: steps(conf.get(name, []), name) for name in ("setup", "capture", "teardown")}
    result["scenes"] = {}
    for scene in requested:
        name = scene if isinstance(scene, str) else scene.get("name")
        if not isinstance(name, str) or not NAME.fullmatch(name) or name in result["scenes"]:
            raise ValueError(f"場面の名前が不正か重複: {name}")
        data = scene_parts(conf["scenes"][name] if isinstance(scene, str) else scene)
        item = {"steps": steps(data["steps"], name), "after": steps(data.get("after", []), f"{name}.after")}
        if "capture" in data:
            item["capture"] = steps(data["capture"], f"{name}.capture")
        result["scenes"][name] = item
    if reload_only:
        result["setup"] = []
    return result


def game_spec(config: Config, job: dict, dry: bool, warnings: list[str]) -> tuple[dict, dict, float]:
    flow = job["flow"]
    reload_only = flow == "reload_time"
    fps = 0 if reload_only else integer(job.get("fps", 8 if flow == "abba" else 0), "fps", 1 if flow == "abba" else 0)
    game = job.get("game", "any" if flow == "compare" and not fps else None)
    if game is None:
        raise ValueError("game にゲーム名か any を指定する")
    if game != "any" and game not in config.games:
        raise ValueError(f"知らないゲーム: {game}")
    variants = job.get("variants")
    if not isinstance(variants, dict) or not variants:
        raise ValueError("variants は空でないオブジェクト")
    requested = [] if reload_only else job.get("scenes")
    if not isinstance(requested, list) or (not reload_only and not requested) or any(not isinstance(s, (str, dict)) for s in requested):
        raise ValueError("scenes は空でない場面名・場面定義の配列")
    all_games = list(config.games) if game == "any" else [game]
    if fps:
        all_games = [key for key in all_games if config.games[key].perf]
        if not all_games:
            raise ValueError("frame_ms の計測は perf = true のゲームを指定する")
    scenes = {key: scene for key in all_games if (scene := game_scenes(config, key, requested, reload_only=reload_only)) is not None}
    if not scenes:
        raise ValueError("指定の場面を全部持つゲームがない")
    if not dry:
        store = Store(config.state)
        scenes = {key: scene for key, scene in scenes.items() if store.baseline(key).is_file()}
        if not scenes:
            raise ValueError("使うゲームは先に rig baseline で Ray.txt を保存する")
    extra: dict = job.get("extra", {})
    if not isinstance(extra, dict) or set(extra) - {"before", "after"}:
        raise ValueError("extra は before / after のオブジェクト")
    extras = {}
    for name, value in extra.items():
        data = json.loads(config.path(value).read_text(encoding="utf-8-sig")) if isinstance(value, str) else value
        extras[name] = steps(data, f"extra.{name}")
    spec = {"variants": {}, "scenes": scenes, "extra": extras}
    common = set_values(job.get("set", {}))
    for name, variant in variants.items():
        if not NAME.fullmatch(name) or not isinstance(variant, dict):
            raise ValueError(f"版の名前・定義が不正: {name}")
        source = tree_spec(config, variant, dry, warnings)
        baseline, header, values = resolve_settings(config, variant.get("settings", job.get("settings", "baseline")))
        overrides = common | set_values(variant.get("set", {}))
        spec["variants"][name] = dict(source=source, baseline=baseline, header=header, values=values | overrides, set=overrides)
        if overrides:
            if dry and "ref" not in variant:
                defaults = load_defaults(Path(source["repo"]) / "shaders")
            else:
                with TemporaryDirectory() as temp:
                    archive(source, Path(temp), "shaders/lib/settings*")
                    defaults = load_defaults(Path(temp) / "shaders")
            for key, value in overrides.items():
                if warning := option_warning(defaults, key, value):
                    warnings.append(f"{warning} ({name})")
    if reload_only:
        cold = job.get("cold", True)
        if type(cold) is not bool:
            raise ValueError("cold は真偽値")
        spec.update(reps=integer(job.get("reps", 1), "reps"), cold=cold)
    else:
        loop = job.get("loop", "variant" if flow == "abba" else "scene")
        if loop not in ("scene", "variant"):
            raise ValueError("loop は scene / variant")
        reuse_pipeline = job.get("reuse_pipeline", False)
        if type(reuse_pipeline) is not bool or (reuse_pipeline and (flow != "abba" or loop != "variant")):
            raise ValueError("reuse_pipeline は loop: variant の abba で使える真偽値")
        reuse_shots = job.get("reuse_shots", {})
        if not isinstance(reuse_shots, dict) or any(
            name not in variants or not isinstance(key, str) or not JOB_ID.fullmatch(key)
            for name, key in reuse_shots.items()
        ) or (reuse_shots and (flow != "compare" or fps)):
            raise ValueError("reuse_shots は撮影のみの compare で、版の名前と撮影済みのジョブ ID を指定する")
        crop, scale = None, 1
        if raw := job.get("crop"):
            box, _, zoom = raw.partition(":")
            crop, scale = [int(v) for v in box.split(",")], integer(int(zoom or 1), "crop の倍率")
            if len(crop) != 4 or crop[2] <= crop[0] or crop[3] <= crop[1]:
                raise ValueError("crop は x0,y0,x1,y1[:倍率]")
        spec.update(loop=loop, reuse_pipeline=reuse_pipeline, reuse_shots=reuse_shots,
                    rounds=integer(job.get("rounds", 2), "rounds"),
                    settle=positive(job.get("settle", 6), "settle", allow_zero=True),
                    settle_frames=integer(job.get("settle_frames", 10), "settle_frames", 0),
                    fps=fps,
                    fps_wait=positive(job.get("fps_wait", 4 if flow == "abba" else 0), "fps_wait", allow_zero=True),
                    crop=crop, scale=scale)
    if dry:
        scene = next(iter(scenes.values()))
        prep = [] if reload_only else scene["setup"] + NO_TILE_DROPS
        spec["first_steps"] = prep + named_steps(extras.get("before", []), "rig_dry_extra")
        reload = [{"reload_shaders": True}, {"wait_frames": 3 if reload_only else spec["settle_frames"]}]
        if not reload_only:
            reload.append({"wait_frame_time": spec["settle"]})
            scene_name, item = next(iter(scene["scenes"].items()))
            name = f"rig_dry_{scene_name}_{next(iter(variants))}1"
            scene_steps = named_steps(item["steps"], name) + DROP_CLEAR
            spec["first_steps"] += (scene_steps + reload) if loop == "scene" else (reload + scene_steps)
            if flow == "compare":
                spec["first_steps"] += named_steps(item.get("capture", [{"screenshot": "{name}"}]), name)
            if spec["fps"]:
                if spec["fps_wait"]:
                    spec["first_steps"].append({"wait": spec["fps_wait"]})
                spec["first_steps"].append({"fps": spec["fps"], "unlimited": True})
        else:
            spec["first_steps"] += reload
    return spec, {"game": list(scenes), "slots": 0, "short": False}, config.limits["reload_time" if reload_only else "game"]


def normalize(config: Config, job: dict, *, dry: bool) -> tuple[list[tuple[dict, dict, float]], list[str]]:
    task, session = job.get("task", ""), job.get("session")
    if not isinstance(task, str) or not re.fullmatch(r"[a-z0-9]+", task):
        raise ValueError("task は英小文字と数字")
    if session is not None and (not isinstance(session, str) or not re.fullmatch(r"ses_[A-Za-z0-9]+", session)):
        raise ValueError("session は ses_ で始まる OpenCode セッション ID")
    if any(not JOB_ID.fullmatch(key) for key in strings(job.get("after", []), "after")):
        raise ValueError("after はジョブ ID の配列")
    priority = job.get("priority", 0)
    if type(priority) is not int or not -2 <= priority <= 2:
        raise ValueError("priority は -2〜2 の整数")
    coalesce = job.get("coalesce", False)
    if type(coalesce) is not bool or (coalesce and (job.get("flow") != "compare" or job.get("fps", 0) != 0)):
        raise ValueError("coalesce は撮影のみの compare で使える真偽値")
    warnings: list[str] = []
    if job.get("flow") in GAME_FLOWS:
        return [game_spec(config, job, dry, warnings)], warnings
    if job.get("flow") != "verify":
        raise ValueError(f"知らないフロー: {job.get('flow')}")
    checks = job.get("checks")
    if not isinstance(checks, list) or not checks or any(not isinstance(check, dict) for check in checks):
        raise ValueError("verify の checks は空でない検査の配列")
    source = tree_spec(config, job, dry, warnings)
    return [check_spec(config, source, check, dry, warnings) for check in checks], warnings
