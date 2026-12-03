import ctypes
import os
import re
import subprocess
from pathlib import Path

import psutil

# iris_print が起動する Java も、計測の門が閉じている間は停止する
COMPUTE = re.compile(r"^(python|glslang|java)", re.IGNORECASE)


def detached(script: Path, job_id: str, cwd: Path, env: dict[str, str], out: Path) -> subprocess.Popen:
    kwargs = {"cwd": cwd, "env": env, "stdin": subprocess.DEVNULL, "stderr": subprocess.STDOUT}
    cmd = ["uv", "run", "--project", str(cwd), "python", "-u", str(script), "run", job_id]
    with out.open("ab") as log:
        if os.name != "nt":
            return subprocess.Popen(cmd, stdout=log, start_new_session=True, **kwargs)
        # DETACHED_PROCESS だとコンソールが無く、子 (uv・python・glslang・pwsh) がそれぞれ新しいウィンドウを開いて前面に出る。
        # 見えないコンソールを 1 つ持たせ、子にはそれを引き継がせる
        flags = subprocess.CREATE_NO_WINDOW | subprocess.CREATE_NEW_PROCESS_GROUP
        try:
            return subprocess.Popen(cmd, stdout=log, creationflags=flags | subprocess.CREATE_BREAKAWAY_FROM_JOB, **kwargs)
        except PermissionError:
            return subprocess.Popen(cmd, stdout=log, creationflags=flags, **kwargs)


def isolate_runner() -> None:
    # 実行役が外から停止された時も、OS に子孫をまとめて止めさせる
    if os.name != "nt":
        return
    from ctypes import wintypes

    class JobLimits(ctypes.Structure):
        _fields_ = [("time", ctypes.c_longlong * 2), ("flags", wintypes.DWORD),
                    ("working_set_min", ctypes.c_size_t), ("working_set_max", ctypes.c_size_t),
                    ("active_limit", wintypes.DWORD), ("affinity", ctypes.c_size_t),
                    ("priority", wintypes.DWORD), ("scheduling", wintypes.DWORD)]

    class JobInfo(ctypes.Structure):
        _fields_ = [("limits", JobLimits), ("io", ctypes.c_ulonglong * 6),
                    ("memory", ctypes.c_size_t * 4)]

    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateJobObjectW.argtypes = (ctypes.c_void_p, wintypes.LPCWSTR)
    kernel.CreateJobObjectW.restype = wintypes.HANDLE
    kernel.GetCurrentProcess.restype = wintypes.HANDLE
    kernel.SetInformationJobObject.argtypes = (wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD)
    kernel.AssignProcessToJobObject.argtypes = (wintypes.HANDLE, wintypes.HANDLE)
    handle = kernel.CreateJobObjectW(None, None)
    info = JobInfo()
    # 次に割り当てる実行役だけは明示的な breakaway で外し、検査の子はこの Job Object に残す
    info.limits.flags = 0x2000 | 0x0800  # KILL_ON_JOB_CLOSE | BREAKAWAY_OK
    if (not handle or not kernel.SetInformationJobObject(handle, 9, ctypes.byref(info), ctypes.sizeof(info))
            or not kernel.AssignProcessToJobObject(handle, kernel.GetCurrentProcess())):
        raise ctypes.WinError(ctypes.get_last_error())
    # ハンドルは継承させず、実行役のプロセスが閉じるまで保持する


def identity(pid: int, created: float | None = None) -> psutil.Process | None:
    try:
        proc = psutil.Process(pid)
        if (created is None or proc.create_time() == created) and proc.status() != psutil.STATUS_ZOMBIE:
            return proc
    except psutil.NoSuchProcess:
        pass
    return None


def tree(root: psutil.Process) -> list[psutil.Process]:
    try:
        return [root, *root.children(recursive=True)]
    except psutil.NoSuchProcess:
        return []


def stop(root: psutil.Process) -> None:
    procs = tree(root)
    for proc in procs:
        try:
            proc.kill()
        except psutil.NoSuchProcess:
            pass
    psutil.wait_procs(procs, timeout=5)


def suspend(procs: list[psutil.Process], paused: set[psutil.Process]) -> None:
    for proc in procs:
        try:
            if proc not in paused and COMPUTE.match(proc.name()):
                proc.suspend()
                paused.add(proc)
        except psutil.NoSuchProcess:
            pass


def resume(paused: set[psutil.Process]) -> None:
    for proc in paused:
        try:
            proc.resume()
        except psutil.NoSuchProcess:
            pass
    paused.clear()
