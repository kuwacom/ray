import ctypes
import os
import time
from collections.abc import Iterator
from contextlib import contextmanager
from ctypes import wintypes
from pathlib import Path
from threading import Event, Thread

from .restart import find_client
from .window import game_window

SM_XVIRTUALSCREEN = 76
SM_YVIRTUALSCREEN = 77
SM_CXVIRTUALSCREEN = 78
SM_CYVIRTUALSCREEN = 79
CLIP_CHECK_INTERVAL = 0.05


class CursorClip:
    def __init__(self) -> None:
        self.user = ctypes.WinDLL("user32", use_last_error=True)
        self.user.GetForegroundWindow.restype = wintypes.HWND
        self.user.GetClipCursor.argtypes = (ctypes.POINTER(wintypes.RECT),)
        self.user.ClipCursor.argtypes = (ctypes.POINTER(wintypes.RECT),)
        self.user.GetClientRect.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.RECT))
        self.user.ClientToScreen.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.POINT))
        self.user.IsWindow.argtypes = (wintypes.HWND,)

    def bounds(self, hwnd: int) -> tuple[int, int, int, int] | None:
        client = wintypes.RECT()
        origin = wintypes.POINT()
        if self.user.GetClientRect(hwnd, ctypes.byref(client)) and self.user.ClientToScreen(hwnd, ctypes.byref(origin)):
            return origin.x, origin.y, origin.x + client.right, origin.y + client.bottom
        return None

    def release_background(self, hwnd: int) -> bool:
        foreground = self.user.GetForegroundWindow()
        if foreground == hwnd:
            return False
        clip = wintypes.RECT()
        if not self.user.GetClipCursor(ctypes.byref(clip)):
            raise ctypes.WinError(ctypes.get_last_error())
        current = (clip.left, clip.top, clip.right, clip.bottom)
        if current != self.bounds(hwnd) or (foreground and current == self.bounds(foreground)):
            return False
        left = self.user.GetSystemMetrics(SM_XVIRTUALSCREEN)
        top = self.user.GetSystemMetrics(SM_YVIRTUALSCREEN)
        width = self.user.GetSystemMetrics(SM_CXVIRTUALSCREEN)
        height = self.user.GetSystemMetrics(SM_CYVIRTUALSCREEN)
        if current == (left, top, left + width, top + height) or foreground != self.user.GetForegroundWindow():
            return False
        # 背景の Minecraft のクライアント領域と一致する制限だけを解除し、カーソルは移動しない
        if not self.user.ClipCursor(None):
            raise ctypes.WinError(ctypes.get_last_error())
        return True


@contextmanager
def guard_background_cursor(directory: Path, *, stats: dict[str, int] | None = None) -> Iterator[dict[str, int]]:
    if stats is None:
        stats = {"released": 0}
    if os.name != "nt":
        yield stats
        return
    cursor = CursorClip()
    stopped = Event()
    errors = []
    hwnd = None
    next_lookup = 0.

    def release() -> None:
        nonlocal hwnd, next_lookup
        if not hwnd or not cursor.user.IsWindow(hwnd):
            now = time.monotonic()
            if now < next_lookup:
                return
            next_lookup = now + 1
            client = find_client(directory)
            hwnd = game_window(client.pid) if client else None
        if hwnd and cursor.release_background(hwnd):
            stats["released"] += 1

    def monitor() -> None:
        try:
            while not stopped.is_set():
                release()
                stopped.wait(CLIP_CHECK_INTERVAL)
            release()
        except (OSError, ValueError) as error:
            errors.append(error)

    watcher = Thread(target=monitor)
    watcher.start()
    try:
        yield stats
    finally:
        stopped.set()
        watcher.join()
    if errors:
        raise errors[0]
