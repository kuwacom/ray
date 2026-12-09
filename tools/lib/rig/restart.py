import ctypes
import os
import subprocess
import sys
import time
from ctypes import wintypes
from dataclasses import dataclass
from pathlib import Path

import psutil

from .store import read_json, write_bytes

AUTORUN_BACKUP = "minescript-config.before-restart"
RESTART_TIMEOUT = 600


@dataclass(frozen=True)
class Client:
    pid: int
    started: float
    world: str


def world_in_use(lock: Path) -> bool:
    # Minecraft は session.lock の全体を排他でロックするので、開いているワールドの分は読めない
    # 試しにロックを取ると、同時に調べる別のスレッドや実行役には空きのワールドも使用中に見える
    try:
        with lock.open("rb") as stream:
            stream.read(1)
    except PermissionError:
        return True
    return False


def find_client(directory: Path) -> Client | None:
    if os.name != "nt":
        return None
    saves = directory / "saves"
    for process in psutil.process_iter(["name"]):
        if (process.info["name"] or "").lower() not in ("javaw.exe", "java.exe"):
            continue
        try:
            args = process.cmdline()
            if "--gameDir" not in args or Path(args[args.index("--gameDir") + 1]).resolve() != directory:
                continue
            # 表示名や前回のワールドでなく、今この JVM がロックしているセーブを開き直す
            # psutil の open_files はゲームの JVM で GIL を持ったまま戻らないことがあり、sched.lock を持つ実行役ごと止まった (#769)
            # ゲームのフォルダは JVM ごとに別なので、そのセーブの session.lock が読めないかで見る
            worlds = {lock.parent.name for lock in saves.glob("*/session.lock") if world_in_use(lock)}
            if len(worlds) == 1:
                return Client(process.pid, process.create_time(), worlds.pop())
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue
    return None


def cache_files(pid: int) -> dict[str, int]:
    files = {}
    try:
        opened = psutil.Process(pid).open_files()
    except (psutil.NoSuchProcess, psutil.AccessDenied):
        return files
    for file in opened:
        path = Path(file.path)
        if path.suffix in (".bin", ".toc") and "glcache" in (part.lower() for part in path.parts):
            try:
                files[str(path)] = path.stat().st_size
            except FileNotFoundError:
                continue
    return files


def request_close(pid: int) -> None:
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    callback = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    user32.EnumWindows.argtypes = (callback, wintypes.LPARAM)
    user32.GetWindowThreadProcessId.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.DWORD))
    user32.GetPropW.argtypes = (wintypes.HWND, wintypes.LPCWSTR)
    user32.GetPropW.restype = wintypes.HANDLE
    user32.PostMessageW.argtypes = (wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM)
    windows = []

    @callback
    def find(hwnd, _):
        owner = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and user32.GetPropW(hwnd, "GLFW"):
            windows.append(hwnd)
        return True

    user32.EnumWindows(find, 0)
    if len(windows) != 1 or not user32.PostMessageW(windows[0], 0x0010, 0, 0):
        raise ValueError("再起動するゲームの窓に通常終了を送れない")


def restore_autorun(directory: Path, output: Path) -> None:
    backup = output / AUTORUN_BACKUP
    if backup.is_file():
        write_bytes(directory / "minescript/config.txt", backup.read_bytes())
        backup.unlink()


def restart_client(directory: Path, client: Client, output: Path) -> int:
    """ゲームの排他中にだけ呼ぶ。元の JVM の引数はログやファイルへ出さない。"""
    if find_client(directory) != client:
        raise ValueError("計測したゲームのセッションまたはワールドが変わった")
    old = psutil.Process(client.pid)
    args = old.cmdline()
    for option in ("--quickPlayPath", "--quickPlaySingleplayer", "--quickPlayMultiplayer", "--quickPlayRealms"):
        if option in args:
            index = args.index(option)
            del args[index:index + 2]
    args += ["--quickPlayPath", str(output / "quickplay.json"), "--quickPlaySingleplayer", client.world]
    prefixes = ("OGL_", "__GL_", "JAVA_TOOL_OPTIONS", "JDK_JAVA_OPTIONS")
    environment = {name: value for name, value in os.environ.items() if not name.startswith(prefixes)}
    environment.update({name: value for name, value in old.environ().items() if name.startswith(prefixes)})
    flags = subprocess.CREATE_BREAKAWAY_FROM_JOB | subprocess.CREATE_NEW_PROCESS_GROUP
    options = dict(creationflags=flags, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    # rig の子に残ると runner 終了時にゲームが止まるため、終了前に別の Job Object に出せることを確かめる
    subprocess.run([sys.executable, "-c", "pass"], check=True, **options)
    config = directory / "minescript/config.txt"
    original = config.read_bytes()
    backup = output / AUTORUN_BACKUP
    write_bytes(backup, original)
    try:
        autorun_keys = (b"autorun[*]", f"autorun[{client.world}]".encode())
        has_agent = any(key.strip() in autorun_keys and value.strip().strip(b'"').removeprefix(b"\\") == b"ray_agent"
                        for key, _, value in (line.partition(b"=") for line in original.splitlines()))
        if not has_agent:
            write_bytes(config, original.rstrip(b"\r\n") + b"\nautorun[*]=ray_agent\n")
        deadline = time.monotonic() + RESTART_TIMEOUT
        request_close(client.pid)
        old.wait(120)
        began = time.time()
        process = subprocess.Popen(args, cwd=directory, env=environment, **options)
        del args
        status = directory / "minescript/ray/status.json"
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise ValueError(f"再起動後のゲームが終了: exit={process.returncode}")
            if status.is_file() and status.stat().st_mtime >= began and read_json(status).get("state") == "ready":
                return process.pid
            time.sleep(1)
        raise ValueError("再起動後の ray_agent が応答するまでの上限を超えた")
    finally:
        restore_autorun(directory, output)
