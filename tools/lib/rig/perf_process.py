import ctypes
import sys
from collections.abc import Iterator
from contextlib import contextmanager
from ctypes import wintypes
from pathlib import Path

from .process import identity
from .store import read_json, write_json

PROCESS_POWER_THROTTLING = 4
NT_PROCESS_POWER_THROTTLING = 77
WINDOWS_11_BUILD = 22000
EXECUTION_SPEED = 0x1
IGNORE_TIMER_RESOLUTION = 0x4
PROCESS_SET_INFORMATION = 0x0200
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
ABOVE_NORMAL_PRIORITY = 0x8000
HIGH_PRIORITY = 0x80
REALTIME_PRIORITY = 0x100
BACKUP_NAME = "frame-process-before.json"


class PowerThrottling(ctypes.Structure):
    _fields_ = [("version", wintypes.ULONG), ("control", wintypes.ULONG), ("state", wintypes.ULONG)]


@contextmanager
def process_handle(pid: int) -> Iterator[tuple[object, int]]:
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    kernel.OpenProcess.restype = wintypes.HANDLE
    kernel.CloseHandle.argtypes = (wintypes.HANDLE,)
    kernel.GetPriorityClass.argtypes = (wintypes.HANDLE,)
    kernel.GetPriorityClass.restype = wintypes.DWORD
    kernel.SetPriorityClass.argtypes = (wintypes.HANDLE, wintypes.DWORD)
    signature = (wintypes.HANDLE, ctypes.c_int, ctypes.POINTER(PowerThrottling), wintypes.DWORD)
    kernel.GetProcessInformation.argtypes = signature
    kernel.SetProcessInformation.argtypes = signature
    handle = kernel.OpenProcess(PROCESS_SET_INFORMATION | PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
    if not handle:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        yield kernel, handle
    finally:
        kernel.CloseHandle(handle)


def set_power(kernel, handle: int, state: PowerThrottling) -> None:
    if not kernel.SetProcessInformation(handle, PROCESS_POWER_THROTTLING, ctypes.byref(state), ctypes.sizeof(state)):
        raise ctypes.WinError(ctypes.get_last_error())


def set_priority(kernel, handle: int, priority: int) -> None:
    if not kernel.SetPriorityClass(handle, priority):
        raise ctypes.WinError(ctypes.get_last_error())


def read_power(kernel, handle: int) -> PowerThrottling:
    power = PowerThrottling(1, 0, 0)
    if sys.getwindowsversion().build >= WINDOWS_11_BUILD:
        if not kernel.GetProcessInformation(handle, PROCESS_POWER_THROTTLING, ctypes.byref(power), ctypes.sizeof(power)):
            raise ctypes.WinError(ctypes.get_last_error())
    else:
        # Windows 10 では Win32 の設定 API は使えるが、取得は NT の API が必要
        native = ctypes.WinDLL("ntdll")
        native.NtQueryInformationProcess.argtypes = (wintypes.HANDLE, wintypes.ULONG, ctypes.POINTER(PowerThrottling),
                                                    wintypes.ULONG, ctypes.POINTER(wintypes.ULONG))
        native.RtlNtStatusToDosError.argtypes = (ctypes.c_long,)
        status = native.NtQueryInformationProcess(handle, NT_PROCESS_POWER_THROTTLING, ctypes.byref(power), ctypes.sizeof(power), None)
        if status < 0:
            raise ctypes.WinError(native.RtlNtStatusToDosError(status))
    return power


def restore(kernel, handle: int, original: dict) -> None:
    try:
        set_power(kernel, handle, PowerThrottling(1, original["control"], original["state"]))
    finally:
        set_priority(kernel, handle, original["priority"])


def recover_perf_process(output: Path) -> None:
    backup = output / BACKUP_NAME
    if not backup.is_file():
        return
    original = read_json(backup)
    if identity(original["pid"], original["started"]):
        with process_handle(original["pid"]) as (kernel, handle):
            restore(kernel, handle, original)
    backup.unlink()


@contextmanager
def perf_process(pid: int, started: float, output: Path) -> Iterator[dict[str, int]]:
    backup = output / BACKUP_NAME
    with process_handle(pid) as (kernel, handle):
        power = read_power(kernel, handle)
        priority = kernel.GetPriorityClass(handle)
        if not priority:
            raise ctypes.WinError(ctypes.get_last_error())
        original = dict(pid=pid, started=started, control=power.control, state=power.state & power.control, priority=priority)
        # cancel は実行役を止めるので、同じ JVM に対する復元情報を先に残す
        write_json(backup, original)
        control = EXECUTION_SPEED
        if sys.getwindowsversion().build >= WINDOWS_11_BUILD:
            control |= IGNORE_TIMER_RESOLUTION
        target = priority if priority in (ABOVE_NORMAL_PRIORITY, HIGH_PRIORITY, REALTIME_PRIORITY) else ABOVE_NORMAL_PRIORITY
        try:
            set_power(kernel, handle, PowerThrottling(1, power.control | control, original["state"] & ~control))
            if target != priority:
                set_priority(kernel, handle, target)
            yield {"control": control, "priority": target, "previous_control": power.control, "previous_state": power.state}
        finally:
            restore(kernel, handle, original)
            backup.unlink()
