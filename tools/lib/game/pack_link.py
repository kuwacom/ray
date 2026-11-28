import os
import time
from pathlib import Path


def junction_target(link: Path) -> str:
    return os.readlink(link).removeprefix("\\\\?\\")


def same_path(a: str | Path, b: str | Path) -> bool:
    return os.path.normcase(os.path.normpath(a)) == os.path.normcase(os.path.normpath(b))


def set_junction(link: Path, target: str) -> None:
    # 中身は消さず、ジャンクションだけを付け替える。先に別名で作り、できてから古いものと置き換える
    # (消した後に作成が失敗する、mklink を起動できない (WinError 1455 など)、先が無い、でジャンクションを失わない)
    import _winapi  # Windows 専用。cmd/mklink の子プロセスを起動しない

    dest = Path(target).resolve()
    if not dest.is_dir():
        raise FileNotFoundError(f"ジャンクションの先が無い: {dest}")
    tmp = link.with_name(link.name + ".abscene")
    if os.path.lexists(tmp):
        os.rmdir(tmp)
    _winapi.CreateJunction(str(dest), str(tmp))
    try:
        if os.path.lexists(link):
            os.rmdir(link)
        os.rename(tmp, link)
    except OSError:
        # 古いものが残っているなら一時のものだけ消す。消えた後なら一時のものを残し、restore_junction のやり直しに任せる
        if os.path.lexists(link):
            os.rmdir(tmp)
        raise


def restore_junction(link: Path, target: str, tries: int = 3) -> None:
    # 付け替えが途中で失敗しても本体へ戻す。一時的な失敗 (掴まれている) に備えてやり直し、戻せなければ OSError
    last: Exception | None = None
    for _ in range(tries):
        try:
            if not (os.path.lexists(link) and same_path(junction_target(link), target)):
                set_junction(link, target)
            if same_path(junction_target(link), target):
                return
            last = OSError(f"付け替えた後も先が違う: {junction_target(link)}")
        except OSError as e:
            last = e
        time.sleep(1.0)
    raise OSError(f"{link} を {target} へ戻せない: {last}")

