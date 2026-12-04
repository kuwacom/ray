import ctypes
import hashlib
import json
import os
import time
from collections.abc import Iterator
from contextlib import contextmanager
from ctypes import wintypes
from pathlib import Path
from threading import Event, Thread

from .config import Game

SW_RESTORE = 9
SWP_NOMOVE = 0x0002
SWP_NOZORDER = 0x0004
SWP_NOACTIVATE = 0x0010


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
        self.user.GetWindowThreadProcessId.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.DWORD))
        self.user.GetWindowThreadProcessId.restype = wintypes.DWORD
        self.user.GetClientRect.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.RECT))
        self.user.GetWindowRect.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.RECT))
        self.user.SetWindowPos.argtypes = (wintypes.HWND, wintypes.HWND, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.UINT)
        for name in ("IsIconic", "SetForegroundWindow", "BringWindowToTop"):
            getattr(self.user, name).argtypes = (wintypes.HWND,)
        self.user.ShowWindowAsync.argtypes = (wintypes.HWND, ctypes.c_int)
        self.user.PeekMessageW.argtypes = (ctypes.POINTER(wintypes.MSG), wintypes.HWND, wintypes.UINT, wintypes.UINT, wintypes.UINT)
        self.user.AttachThreadInput.argtypes = (wintypes.DWORD, wintypes.DWORD, wintypes.BOOL)

    def state(self) -> tuple[bool, tuple[int, int]]:
        rect = wintypes.RECT()
        if not self.user.GetClientRect(self.hwnd, ctypes.byref(rect)):
            raise ctypes.WinError(ctypes.get_last_error())
        return self.user.GetForegroundWindow() == self.hwnd and not self.user.IsIconic(self.hwnd), (rect.right, rect.bottom)

    def resize(self, size: tuple[int, int]) -> None:
        _, (width, height) = self.state()
        if (width, height) == size:
            return
        outer = wintypes.RECT()
        if not self.user.GetWindowRect(self.hwnd, ctypes.byref(outer)):
            raise ctypes.WinError(ctypes.get_last_error())
        # 枠の幅を足してクライアント領域の寸法を指定する (位置・前面の順番は変えない)
        outer_width = outer.right - outer.left + size[0] - width
        outer_height = outer.bottom - outer.top + size[1] - height
        flags = SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE
        if not self.user.SetWindowPos(self.hwnd, None, 0, 0, outer_width, outer_height, flags):
            raise ctypes.WinError(ctypes.get_last_error())

    def focus(self) -> None:
        if self.user.IsIconic(self.hwnd):
            self.user.ShowWindowAsync(self.hwnd, SW_RESTORE)
        if self.state()[0]:
            return
        self.user.SetForegroundWindow(self.hwnd)
        if self.state()[0]:
            return
        foreground = self.user.GetForegroundWindow()
        thread = self.user.GetWindowThreadProcessId(foreground, None) if foreground else 0
        current = ctypes.windll.kernel32.GetCurrentThreadId()
        # Windows は現在の前面ウィンドウと入力キューを一時共有すると切り替えを許す場合がある
        self.user.PeekMessageW(ctypes.byref(wintypes.MSG()), None, 0, 0, 0)
        attached = thread and thread != current and self.user.AttachThreadInput(current, thread, True)
        try:
            self.user.BringWindowToTop(self.hwnd)
            self.user.SetForegroundWindow(self.hwnd)
        finally:
            if attached:
                self.user.AttachThreadInput(current, thread, False)
        # 前面への切り替えは相手スレッドで処理されるので、直後の状態だけで失敗にしない
        deadline = time.monotonic() + 1.0
        while not self.state()[0] and time.monotonic() < deadline:
            time.sleep(0.05)

    def verify(self) -> tuple[int, int]:
        focused, size = self.state()
        if not focused:
            raise ValueError("ゲームの窓が前面ではないため frame_ms を採用できない")
        if self.size is not None and size != self.size:
            raise ValueError(f"ゲームの窓の大きさが基準と異なる: {size} (基準 {self.size})")
        return size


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
def guard_frame_window(game: Game, pid: int | None, result: dict) -> Iterator[None]:
    expected = result.get("frame_options")
    if expected is None:
        expected = options_state(game.perf_reference or game.directory)
        result["frame_options"] = expected
    verify_options(game.directory, expected)
    if os.name != "nt":
        yield
        return
    if pid is None:
        raise ValueError("計測する Minecraft のプロセスを特定できない")
    windows = result.setdefault("frame_window", [])
    size = game.perf_size or (windows[0]["size"] if windows else None)
    window = PerfWindow(pid, size)
    window.focus()
    if game.perf_size is not None and window.state()[0]:
        window.resize(game.perf_size)
    size = window.verify()
    entry = {"size": size, "focused": True, "changed": False}
    windows.append(entry)
    stopped = Event()

    def monitor() -> None:
        while not stopped.wait(0.25):
            try:
                if window.state() == (True, size):
                    continue
            except OSError:
                pass
            entry["changed"] = True
            return

    watcher = Thread(target=monitor)
    watcher.start()
    try:
        yield
    finally:
        stopped.set()
        watcher.join()
    if entry["changed"] or window.state() != (True, size):
        raise ValueError("計測中にゲームのフォーカスまたは窓の大きさが変わった")
    verify_options(game.directory, expected)
