import ctypes
import hashlib
import json
import os
from collections.abc import Iterator
from contextlib import contextmanager
from ctypes import wintypes
from pathlib import Path
from threading import Event, Thread

from .config import Game
from .perf_process import perf_process
from .restart import Client

def game_window(pid: int) -> int:
    user = ctypes.WinDLL("user32", use_last_error=True)
    callback = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    user.EnumWindows.argtypes = (callback, wintypes.LPARAM)
    user.GetWindowThreadProcessId.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.DWORD))
    user.GetPropW.argtypes = (wintypes.HWND, wintypes.LPCWSTR)
    user.GetPropW.restype = wintypes.HANDLE
    windows = []

    @callback
    def find(hwnd, _):
        owner = wintypes.DWORD()
        user.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and user.GetPropW(hwnd, "GLFW"):
            windows.append(hwnd)
        return True

    user.EnumWindows(find, 0)
    if len(windows) != 1:
        raise ValueError("Minecraft の窓を特定できない")
    return windows[0]


class PerfWindow:
    def __init__(self, pid: int, size: tuple[int, int] | None) -> None:
        self.hwnd = game_window(pid)
        self.size = size
        self.user = ctypes.WinDLL("user32", use_last_error=True)
        self.user.GetForegroundWindow.restype = wintypes.HWND
        self.user.GetClientRect.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.RECT))
        self.user.IsIconic.argtypes = (wintypes.HWND,)

    def state(self) -> tuple[bool, bool, tuple[int, int]]:
        rect = wintypes.RECT()
        if not self.user.GetClientRect(self.hwnd, ctypes.byref(rect)):
            raise ctypes.WinError(ctypes.get_last_error())
        return self.user.GetForegroundWindow() == self.hwnd, bool(self.user.IsIconic(self.hwnd)), (rect.right, rect.bottom)

    def verify(self) -> tuple[bool, tuple[int, int]]:
        focused, minimized, size = self.state()
        if minimized:
            raise ValueError("ゲームの窓が最小化されているため frame_ms を採用できない")
        if self.size is not None and size != self.size:
            raise ValueError(f"ゲームの窓の大きさが基準と異なる: {size} (基準 {self.size})")
        return focused, size


PERF_FILES = ("options.txt", "config/iris.properties", "config/sodium-options.json")


def options_state(directory: Path) -> dict[str, str]:
    def digest(path: Path) -> str:
        text = path.read_text(encoding="utf-8")
        if path.suffix == ".json":
            content = json.dumps(json.loads(text), sort_keys=True)
        else:
            content = "\n".join(sorted(line for line in text.splitlines() if line.strip() and not line.startswith("#")))
        return hashlib.sha256(content.encode("utf-8")).hexdigest()

    return {name: digest(directory / name) for name in PERF_FILES}


def verify_options(game: Path, expected: dict[str, str]) -> None:
    for name, value in options_state(game).items():
        if value != expected[name]:
            raise ValueError(f"{name} が計測の基準と異なる。基準に戻してから再提出する")


@contextmanager
def guard_frame_window(game: Game, client: Client | None, result: dict, output: Path) -> Iterator[None]:
    expected = result.get("frame_options")
    if expected is None:
        expected = options_state(game.perf_reference or game.directory)
        result["frame_options"] = expected
    verify_options(game.directory, expected)
    if os.name != "nt":
        yield
        return
    if client is None:
        raise ValueError("計測する Minecraft のプロセスを特定できない")
    windows = result.setdefault("frame_window", [])
    size = game.perf_size or (windows[0]["size"] if windows else None)
    window = PerfWindow(client.pid, size)
    focused, size = window.verify()
    entry = {"size": size, "focused": focused, "changed": False}
    windows.append(entry)
    stopped = Event()

    def monitor() -> None:
        while not stopped.wait(0.25):
            try:
                if window.state() == (focused, False, size):
                    continue
            except OSError:
                pass
            entry["changed"] = True
            return

    watcher = Thread(target=monitor)
    watcher.start()
    try:
        with perf_process(client.pid, client.started, output) as applied:
            entry["process"] = applied
            yield
    finally:
        stopped.set()
        watcher.join()
    if entry["changed"] or window.state() != (focused, False, size):
        raise ValueError("計測中にゲームのフォーカスまたは窓の大きさが変わった")
    verify_options(game.directory, expected)
