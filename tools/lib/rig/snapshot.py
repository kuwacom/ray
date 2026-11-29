import os
import shutil
import subprocess
import tarfile
from pathlib import Path
from tempfile import TemporaryDirectory

from .store import file_lock


def git(tree: Path, *args: str, env: dict | None = None, **kwargs) -> bytes:
    proc = subprocess.run(["git", "-C", str(tree), *args], env=env, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, **kwargs)
    if proc.returncode:
        raise ValueError(f"git ({tree}): {proc.stderr.decode('utf-8', errors='replace').strip()}")
    return proc.stdout.strip()


def resolve_ref(tree: Path, ref: str) -> str:
    return git(tree, "rev-parse", "--verify", "--end-of-options", f"{ref}^{{commit}}").decode()


def freeze(tree: Path, ref: str | None) -> dict:
    if ref is None:
        head = resolve_ref(tree, "HEAD")
        with TemporaryDirectory() as tmp:
            env = {**os.environ, "GIT_INDEX_FILE": str(Path(tmp) / "index")}
            git(tree, "read-tree", head, env=env)
            git(tree, "add", "-A", "--", ":/", env=env)
            body = git(tree, "write-tree", env=env).decode()
        if body == git(tree, "rev-parse", f"{head}^{{tree}}").decode():
            commit, dirty = head, False
        else:
            commit = git(tree, "-c", "user.name=Ray rig", "-c", "user.email=rig@localhost",
                         "commit-tree", body, "-p", head, "-m", "Ray rig snapshot").decode()
            dirty = True
    else:
        commit, dirty = resolve_ref(tree, ref), False
        body = git(tree, "rev-parse", f"{commit}^{{tree}}").decode()
    return {"repo": str(tree), "git_dir": git(tree, "rev-parse", "--path-format=absolute", "--git-common-dir").decode(),
            "commit": commit, "tree": body, "dirty": dirty}


def archive(snapshot: dict, path: Path, *files: str) -> None:
    # 一時の作業ツリーを外しても、共有の Git オブジェクトから復元できる
    with subprocess.Popen(["git", f"--git-dir={snapshot['git_dir']}", "archive", "--format=tar",
                           snapshot["commit"], *files], stdout=subprocess.PIPE) as proc:
        try:
            with tarfile.open(fileobj=proc.stdout, mode="r|") as tar:
                tar.extractall(path, **({"filter": "data"} if hasattr(tarfile, "data_filter") else {}))
        except tarfile.TarError as error:
            proc.stdout.close()
            raise ValueError(f"git archive を展開できない: {snapshot['commit']}: {error}") from error
        # tar は終端を見つけると読むのをやめるので、Git が残りをパイプに書けるようにする
        while proc.stdout.read(64 * 1024):
            pass
        if proc.wait():
            raise ValueError(f"git archive に失敗: {snapshot['commit']}")


def extract(snapshot: dict, state: Path) -> Path:
    path = state / "snap" / snapshot["tree"]
    with file_lock(state / "locks" / f"snap-{path.name}.lock"):
        marker = path / ".rig-extracted"
        if not marker.exists():
            if path.exists():
                shutil.rmtree(path)
            path.mkdir(parents=True)
            archive(snapshot, path)
            marker.touch()
    return path


def clean(state: Path, live: set[str]) -> None:
    for path in (state / "snap").glob("*"):
        if path.is_dir() and path.name not in live:
            shutil.rmtree(path)
