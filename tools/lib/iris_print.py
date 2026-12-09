"""
Iris の glsl-transformer で本文を印字し直す (gl_compile_check.py --iris-print)

Iris は前処理の後の本文を glsl-transformer で解析し直して印字する (浮動小数に f が付く、未使用の関数が消える)。
NVIDIA のコンパイラは本文が大きすぎると最適化の一部をプログラム全体で止めるので、その限度の際のプログラムは
この印字の有無で結果が変わり、オフラインの検査とゲームが食い違う。ここではゲームの Iris の jar の中の
glsl-transformer をそのまま使い、ゲームと同じ形の本文を作る

Iris の jar: RAY_IRIS_JAR (jar のパス)、無ければ $RAY_MC_DIR/mods の iris*.jar の版の新しいもの
Java: RAY_JAVA_HOME、JAVA_HOME、PATH の javac の順に探す (javac が要る。JDK 17 以上)
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import sqlite3
import subprocess
import tempfile
import zipfile
from pathlib import Path

from lib.paths import CACHE as TOOLS_CACHE

CACHE = TOOLS_CACHE / "iris_print"
JAVA_SRC = Path(__file__).resolve().parent / "IrisPrint.java"
NESTED_JARS = ("glsl-transformer", "antlr4-runtime")
CheckResult = tuple[str, str, str | None, bool]

# NV のアセンブリのループ。回数が分かったループは `REP.S {n, 0, 0, 0};`、分からないものは `REP.S ;`
REP_RE = re.compile(r"^\s*REP(?:\.\w+)?\s*(?:\{\s*(\d+))?", re.M)
# loop_source が足すループの回数。打ち切りの手前なら asm に `REP.S {64, ...}` として残る
LOOP_PROBE_COUNT = 64
# 回数が定数のループ (前処理の後)。打ち切り側では回数の解析が全部外れ、これがあっても REP.S {n} が 0 個になる
CONST_LOOP_RE = re.compile(r"\bfor\s*\(\s*(?:int|uint)\s+\w+\s*=\s*[-\w.]+\s*;\s*\w+\s*<=?\s*([A-Za-z_]\w*|\d+)u?\s*;")


def find_iris_jar() -> Path:
    env = os.environ.get("RAY_IRIS_JAR")
    if env:
        p = Path(env)
        if not p.is_file():
            raise SystemExit(f"RAY_IRIS_JAR {env} が無い")
        return p
    mc = os.environ.get("RAY_MC_DIR")
    if not mc:
        raise SystemExit("--iris-print には RAY_IRIS_JAR (Iris の jar) か RAY_MC_DIR (mods/iris*.jar を探す) が要る")
    jars = sorted((Path(mc) / "mods").glob("iris*.jar"),
                  key=lambda p: [int(x) for x in re.findall(r"\d+", p.name.split("+")[0])])
    if not jars:
        raise SystemExit(f"{Path(mc) / 'mods'} に iris*.jar が無い")
    return jars[-1]


def find_java_bin() -> Path:
    for var in ("RAY_JAVA_HOME", "JAVA_HOME"):
        home = os.environ.get(var)
        if home and any((Path(home) / "bin" / n).exists() for n in ("javac", "javac.exe")):
            return Path(home) / "bin"
    javac = shutil.which("javac")
    if javac:
        return Path(javac).resolve().parent
    raise SystemExit("javac が見つからない (RAY_JAVA_HOME か JAVA_HOME に JDK を指定する)")


class IrisPrinter:
    """
    # IrisPrinter
    Iris の jar から glsl-transformer を取り出して IrisPrint.java を組み、本文をまとめて印字する

    ### 特徴
    - 取り出した jar と組んだ class は tools/.cache/iris_print/<jar のハッシュ>/ に置いて使い回す
    """

    def __init__(self) -> None:
        self.jar = find_iris_jar()
        self.bin = find_java_bin()
        self.digest = hashlib.sha256(self.jar.read_bytes() + JAVA_SRC.read_bytes()).hexdigest()
        self.dir = CACHE / self.digest[:16]
        if not (self.dir / "IrisPrint.class").exists():
            self._prepare()
        self.cp = os.pathsep.join([str(self.dir)] + [str(p) for p in sorted(self.dir.glob("*.jar"))])

    def _prepare(self) -> None:
        self.dir.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(self.jar) as z:
            for name in z.namelist():
                base = name.rsplit("/", 1)[-1]
                if name.startswith("META-INF/jars/") and base.startswith(NESTED_JARS):
                    (self.dir / base).write_bytes(z.read(name))
        jars = sorted(self.dir.glob("*.jar"))
        if len(jars) < len(NESTED_JARS):
            raise SystemExit(f"{self.jar} の中に glsl-transformer / antlr4-runtime の jar が無い")
        cp = os.pathsep.join(str(p) for p in jars)
        p = subprocess.run([str(self.bin / "javac"), "-cp", cp, "-d", str(self.dir), str(JAVA_SRC)],
                           capture_output=True, text=True)
        if p.returncode:
            raise SystemExit(f"IrisPrint.java を組めない:\n{p.stderr[-3000:]}")

    def print_sources(self, sources: list[str]) -> list[str]:
        """glslang -E の後の本文を、Iris の印字の後の本文にする (#line は Iris の入力に無いので落とす)"""
        tmp = Path(tempfile.mkdtemp(prefix="ray_irisprint_"))
        try:
            pairs = []
            for i, s in enumerate(sources):
                src = tmp / f"{i}.in"
                src.write_text("\n".join(ln for ln in s.splitlines() if not ln.startswith("#line")) + "\n", encoding="utf-8")
                pairs.append(f"{src}\t{tmp / f'{i}.out'}")
            (tmp / "list.txt").write_text("\n".join(pairs) + "\n", encoding="utf-8")
            p = subprocess.run([str(self.bin / "java"), "-cp", self.cp, "IrisPrint", str(tmp / "list.txt")],
                               capture_output=True, text=True)
            if p.returncode:
                raise SystemExit(f"glsl-transformer の印字が失敗した:\n{p.stderr[-3000:]}")
            return [(tmp / f"{i}.out").read_text(encoding="utf-8") for i in range(len(sources))]
        finally:
            shutil.rmtree(tmp, ignore_errors=True)


class CheckCache:
    """
    # CheckCache
    印字済みの本文に対応するアセンブリと余裕の判定を保存する
    rig の別ジョブでも再利用できるよう、結果単位で更新する
    """

    def __init__(self) -> None:
        root = Path(os.environ.get("RAY_IRIS_PRINT_CACHE", TOOLS_CACHE))
        root.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(root / "iris_checks.sqlite3")
        self.db.execute("CREATE TABLE IF NOT EXISTS checks (key TEXT PRIMARY KEY, result TEXT NOT NULL)")
        self.db.execute("CREATE TABLE IF NOT EXISTS asm_probes (key TEXT PRIMARY KEY, stats TEXT NOT NULL)")

    def get(self, key: str) -> CheckResult | None:
        row = self.db.execute("SELECT result FROM checks WHERE key = ?", (key,)).fetchone()
        if row is None:
            return None
        asm, note, warn, short = json.loads(row[0])
        return asm, note, warn, short

    def put(self, keys: list[str], result: CheckResult) -> None:
        value = json.dumps(result, ensure_ascii=False)
        with self.db:
            self.db.executemany("INSERT OR REPLACE INTO checks VALUES (?, ?)", ((key, value) for key in keys))

    def get_asm(self, key: str) -> str | None:
        row = self.db.execute("SELECT stats FROM asm_probes WHERE key = ?", (key,)).fetchone()
        return row[0] if row else None

    def put_asm(self, key: str, stats: str) -> None:
        with self.db:
            self.db.execute("INSERT OR REPLACE INTO asm_probes VALUES (?, ?)", (key, stats))

    def close(self) -> None:
        self.db.close()


MAIN_RE = re.compile(r"\bvoid\s+main\s*\(\s*(?:void)?\s*\)\s*\{")


def pad_source(src: str, stage: str, k: int) -> str | None:
    """
    ### pad_source
    main の先頭に無害な式を k 個足す (最適化の打ち切りまでの余裕を測る)。値は画素・スレッドごとに違い、
    結果を早い return の条件に使うので、畳まれず消されない

    @returns 足した本文。main が見つからなければ None
    """
    m = MAIN_RE.search(src)
    if not m:
        return None
    pos = "vec2(gl_GlobalInvocationID.xy)" if stage == "comp" else "gl_FragCoord.xy"
    body = "float rayPadSum = 0.0f;\n" + "".join(
        f"rayPadSum += sin({pos}.x * {1.0 + i * 0.013:.4f}f) * {pos}.y;\n" for i in range(k))
    body += "if (rayPadSum > 1.0E30f) return;\n"
    return src[:m.end()] + "\n" + body + src[m.end():]


def loop_source(src: str, stage: str) -> str | None:
    """
    ### loop_source
    main の先頭に回数が定数のループを 1 本足す。打ち切りの手前なら REP.S {n} が 1 つ増え、打ち切り側なら回数が付かない
    (本文の定数のループが消える関数・枝の中にしか無いプログラムを、打ち切り側と見分ける)

    @returns 足した本文。main が見つからなければ None
    """
    m = MAIN_RE.search(src)
    if not m:
        return None
    pos = "vec2(gl_GlobalInvocationID.xy)" if stage == "comp" else "gl_FragCoord.xy"
    # 展開されないよう回数を大きくし、前の回の値に依存させる
    body = (f"float rayLoopSum = 0.0f;\nfor (int rayLoopI = 0; rayLoopI < {LOOP_PROBE_COUNT}; rayLoopI++) {{\n"
            f"rayLoopSum += sin({pos}.x * float(rayLoopI) + rayLoopSum) * {pos}.y;\n}}\n"
            "if (rayLoopSum > 1.0E30f) return;\n")
    return src[:m.end()] + "\n" + body + src[m.end():]


def loop_marks(asm: str) -> tuple[int, int, int]:
    """NV のアセンブリのループの数と、そのうち回数が分かったものの数、回数が LOOP_PROBE_COUNT のものの数"""
    reps = REP_RE.findall(asm)
    return len(reps), sum(1 for r in reps if r), sum(1 for r in reps if r == str(LOOP_PROBE_COUNT))


def const_loops(pre: str) -> int:
    """前処理の後の本文の、回数が定数 (数かグローバルの名前) の for の数"""
    return len(CONST_LOOP_RE.findall(pre))
