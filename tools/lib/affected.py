"""旧版と検査する版の include から、再検査する GL プログラムを選ぶ"""

import io
import os
import posixpath
import re
import subprocess
import tarfile
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path, PurePath, PurePosixPath

from lib.glsl_text import COMMENT_RE, INCLUDE_RE

STAGE_SUFFIXES = {".vsh", ".fsh", ".gsh", ".csh", ".tcs", ".tes"}
SOURCE_SUFFIXES = STAGE_SUFFIXES | {".glsl"}
WORLDS = {"world0", "world-1", "world1"}
SHARED_PREFIXES = ("lib/buffers/", "lib/ids/", "lib/settings/", "lib/common/")
# パス間の入出力の契約が変わると、include しない別のパスにも影響する
DIRECTIVE_RE = re.compile(
    r"/\*\s*(?:RENDERTARGETS|DRAWBUFFERS):[^*]*\*/"
    r"|^[ \t]*#[ \t]*(?:define|undef)[ \t]+(?:IMG_|SSBO_|TEX_|STORE_)\w+[^\n]*"
    r"|^[ \t]*const\s+\w+\s+(?:colortex|shadowcolor)\d+(?:Clear(?:Color)?|Format|MipmapEnabled)\s*=[^;]+;", re.M)
ABI_RE = re.compile(
    r"^[ \t]*(?:layout\([^\n]*\)\s*)?(?:(?:flat|noperspective|smooth|patch|coherent|restrict|readonly|writeonly)\s+)*"
    r"(?:uniform|buffer|struct|(?:in|out)\b)\s+[^;{]*(?:\{[^}]*\}[^;]*)?;", re.M)
INCLUDE_DIRECTIVE_RE = re.compile(r"^\s*#\s*include\b")


def add_argument(parser) -> None:
    parser.add_argument("--changed", metavar="REF", help="Git の REF から変更が届くプログラムを検査 (未コミット・未追跡も含む)")


def program_name(stage: PurePath) -> str:
    return stage.name if stage.suffix == ".csh" else stage.stem


def wrapper(path: str) -> PurePosixPath | None:
    stage = PurePosixPath(path)
    if len(stage.parts) == 2 and stage.parts[0] in WORLDS and stage.suffix in STAGE_SUFFIXES:
        return stage
    return None


@dataclass
class Impact:
    """変更ファイル、旧版・新版それぞれのステージと、それらをリンクするプログラムの和集合"""

    files: set[str]
    before: set[str]
    after: set[str]
    by_world: dict[str, set[str]]
    broad: str = ""

    def includes(self, world: str, program: str) -> bool:
        return bool(self.broad) or program in self.by_world.get(world, ())

    def report(self) -> None:
        if self.broad:
            print(f"[changed] 全プログラム: {self.broad}")
            return
        summary = ", ".join(f"{w} {len(ps)}" for w, ps in sorted(self.by_world.items())) or "なし"
        print(f"[changed] 影響するプログラム: {summary}")


def git(path: Path, *args: str) -> bytes:
    result = subprocess.run(["git", "-C", str(path), *args], capture_output=True)
    if result.returncode:
        raise SystemExit(f"--changed: {result.stderr.decode('utf-8', errors='replace').strip()}")
    return result.stdout


def previous_sources(root: Path, base: str) -> dict[str, str]:
    data = git(root, "archive", "--format=tar", base, "shaders")
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        return {path.name.removeprefix("shaders/"): io.TextIOWrapper(archive.extractfile(path), encoding="utf-8").read()
                for path in archive if path.isfile() and PurePosixPath(path.name).suffix in SOURCE_SUFFIXES}


def changed_files(root: Path, base: str, snapshot: str) -> dict[str, str]:
    raw = git(root, "diff", "--name-status", "--no-renames", "-z", base, *([snapshot] if snapshot else []), "--")
    fields = raw.decode("utf-8").split("\0")
    files = dict(zip(fields[1::2], fields[::2]))
    if not snapshot:
        # Git diff は staged/unstaged を含むが、新しく作った未追跡ファイルは含まない
        raw = git(root, "ls-files", "--others", "--exclude-standard", "-z")
        files.update({p: "A" for p in raw.decode("utf-8").split("\0") if p})
    return files


def global_change(path: str, status: str) -> bool:
    if path.endswith(".md") or path.startswith("docs/"):
        return False
    if not path.startswith("shaders/"):
        return True
    rel = path.removeprefix("shaders/")
    if rel.startswith("lang/"):
        return False
    if wrapper(rel):
        return status != "M"
    if rel.startswith(("lib/", "program/")) and PurePosixPath(rel).suffix in SOURCE_SUFFIXES:
        return rel.startswith(SHARED_PREFIXES) or rel == "lib/settings.glsl" or status not in {"A", "D", "M"}
    return True


def reverse_includes(sources: dict[str, str]) -> dict[str, set[str]] | None:
    parents: dict[str, set[str]] = defaultdict(set)
    # 条件付きでも Iris が展開するため、#if や include ガードで絞らない
    for path, text in sources.items():
        for line in text.splitlines():
            if "include" not in line:
                continue
            if match := INCLUDE_RE.match(line):
                name = match[1]
                target = name.lstrip("/") if name.startswith("/") else posixpath.join(posixpath.dirname(path), name)
                target = posixpath.normpath(target)
                if "\\" in target or target not in sources:
                    return None
                parents[target].add(path)
            elif INCLUDE_DIRECTIVE_RE.match(line):
                return None
    return parents


def affected_stages(sources: dict[str, str], parents: dict[str, set[str]], changed: set[str]) -> set[str]:
    seen = set(changed)
    pending = list(changed)
    while pending:
        for parent in parents.get(pending.pop(), ()):
            if parent not in seen:
                seen.add(parent)
                pending.append(parent)
    return {p for p in seen if p in sources and wrapper(p)}


def abi(text: str) -> tuple[list[str], list[str]]:
    return DIRECTIVE_RE.findall(text), ABI_RE.findall(COMMENT_RE.sub("", text))


def select(shaders: Path, ref: str) -> Impact:
    """現在の作業ツリー、または rig が固定したスナップショットを ref と比較する"""
    snapshot = os.environ.get("RAY_CHECK_COMMIT", "")
    shaders = shaders.resolve()
    root = shaders.parent
    if shaders.name != "shaders" or (not snapshot and not (root / ".git").exists()):
        raise SystemExit("--changed は Git 作業ツリーの shaders/ か rig のスナップショットで使う")
    base = git(root, "rev-parse", "--verify", "--end-of-options", f"{ref}^{{commit}}").decode().strip()
    files = changed_files(root, base, snapshot)
    broad = sorted(path for path, status in files.items() if global_change(path, status))
    if broad:
        return Impact(set(files), set(), set(), {}, ", ".join(broad))
    changed = {p.removeprefix("shaders/") for p in files if p.startswith("shaders/")
               and PurePosixPath(p).suffix in SOURCE_SUFFIXES}
    if not changed:
        return Impact(set(files), set(), set(), {})
    before = previous_sources(root, base)
    after = {p.relative_to(shaders).as_posix(): p.read_text(encoding="utf-8")
             for p in shaders.rglob("*") if p.is_file() and p.suffix in SOURCE_SUFFIXES}
    broad = sorted(p for p in changed if abi(before.get(p, "")) != abi(after.get(p, "")))
    if broad:
        return Impact(set(files), set(), set(), {}, "入出力・資源宣言: " + ", ".join(broad))
    old_parents, new_parents = reverse_includes(before), reverse_includes(after)
    if old_parents is None or new_parents is None:
        return Impact(set(files), set(), set(), {}, "解決できない include")
    old, new = affected_stages(before, old_parents, changed), affected_stages(after, new_parents, changed)
    programs: dict[str, set[str]] = defaultdict(set)
    for path in old | new:
        stage = PurePosixPath(path)
        programs[stage.parent.name].add(program_name(stage))
    return Impact(set(files), old, new, dict(programs))


def requested(shaders: Path, ref: str | None) -> Impact | None:
    if ref is None:
        return None
    impact = select(shaders, ref)
    impact.report()
    return impact
