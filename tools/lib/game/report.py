import statistics
import time
from collections.abc import Callable
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from pixdiff import VISIBLE_STEP, diff_stats

# 差の画像は小さな差も見えるよう増幅する
DIFF_GAIN = 8
PANEL_WIDTH = 640


def frame_groups(rows: list[dict]) -> dict[tuple[str, str], list[float]]:
    grouped: dict[tuple[str, str], list[float]] = {}
    for row in rows:
        grouped.setdefault((row["scene"], row["variant"]), []).append(row["ms"])
    return grouped


def wait_files(paths: list[Path], timeout: float = 30.0) -> None:
    # 撮影はゲームの側で非同期に書かれるので、大きさが止まるまで待つ
    deadline = time.time() + timeout
    pending = dict.fromkeys(paths, -1)
    while pending and time.time() < deadline:
        for p, last in list(pending.items()):
            size = p.stat().st_size if p.exists() else -1
            if size > 0 and size == last:
                del pending[p]
            else:
                pending[p] = size
        if pending:
            time.sleep(0.3)
    if pending:
        raise SystemExit(f"撮影が見つからない: {next(iter(pending))}")


def panel(path: Path, crop: tuple | None, scale: int) -> Image.Image:
    im = Image.open(path).convert("RGB")
    if crop:
        im = im.crop(crop)
        return im.resize((im.width * scale, im.height * scale), Image.NEAREST) if scale != 1 else im
    return im.resize((PANEL_WIDTH, round(im.height * PANEL_WIDTH / im.width)), Image.LANCZOS)


def diff_panel(a: Image.Image, b: Image.Image) -> Image.Image:
    d = np.abs(np.asarray(a, dtype=np.int16) - np.asarray(b, dtype=np.int16)).max(axis=-1)
    return Image.fromarray(np.clip(d * DIFF_GAIN, 0, 255).astype(np.uint8)).convert("RGB")


def make_sheet(out: Path, scene: str, names: list[str], shots: dict, crop, scale) -> None:
    base = panel(shots[names[0]], crop, scale)
    cells = [(f"{names[0]}", base)]
    for n in names[1:]:
        im = panel(shots[n], crop, scale)
        cells.append((n, im))
    for n, im in cells[1:]:
        cells.append((f"|{n} - {names[0]}| x{DIFF_GAIN}", diff_panel(im, base)))
    w, h = base.size
    sheet = Image.new("RGB", (len(cells) * (w + 6) - 6, h + 14), (30, 30, 30))
    draw = ImageDraw.Draw(sheet)
    for k, (label, im) in enumerate(cells):
        sheet.paste(im, (k * (w + 6), 14))
        draw.text((k * (w + 6) + 4, 1), f"{label} {scene}", fill=(255, 255, 255))
    sheet.save(out, quality=92)


def write_report(out: Path, tag: str, spec: dict, names: list[str], expected: dict[str, dict[str, list[str]]],
                 resolve_shot: Callable[[str], Path | None], frames: list[dict], total: float, timing: dict[str, float],
                 logs: list[str], override_warnings: list[str], *, title: str = "ab_scene", labels: list[str] | None = None,
                 reused_shots: dict[str, str] | None = None) -> str:
    lines = [f"# {title} {tag}", "", f"版: {', '.join(labels or names)}。周 {spec['rounds']}、settle {spec['settle']} 秒"]
    if reused_shots:
        lines.append("再利用した撮影: " + "、".join(f"{name} ({key})" for name, key in reused_shots.items()))
    lines += ["",
             f"| シーン | 組 | mean | p99 | max | >{VISIBLE_STEP}/255 % | 平均色 |", "|---|---|---|---|---|---|---|"]
    for scene_name, per_variant in expected.items():
        per = {n: [path for stem in per_variant.get(n, []) if (path := resolve_shot(stem)) is not None] for n in names}
        if not all(per.values()):
            continue
        wait_files([p for ps in per.values() for p in ps])
        rows = []
        for n in names:
            if len(per[n]) >= 2:
                rows.append((f"揺れ {n}1/{n}2", per[n][0], per[n][1]))
        for n in names[1:]:
            for r in range(min(len(per[n]), len(per[names[0]]))):
                rows.append((f"{names[0]}{r + 1}/{n}{r + 1}", per[names[0]][r], per[n][r]))
        for label, a, b in rows:
            s = diff_stats(a, b)
            lines.append(f"| {scene_name} | {label} | {s['mean']:.2f} | {s['p99']:.1f} | {s['max']:.0f} | {s['over']:.2f} | {s['mean_color']:.2f} |")
        make_sheet(out / f"sheet_{scene_name}.jpg", scene_name, names, {n: per[n][0] for n in names}, spec["crop"], spec["scale"])
    if spec["fps"]:
        lines += ["", "| シーン | 版 | frame_ms (撮った順) | 中央値 |", "|---|---|---|---|"]
        for (scene_name, n), xs in frame_groups(frames).items():
            lines.append(f"| {scene_name} | {n} | {' '.join(f'{x:.2f}' for x in xs)} | {statistics.median(xs):.2f} |")
    lines += ["", f"時間 {total:.0f} 秒: " + "、".join(f"{k} {v:.0f}" for k, v in timing.items()),
              "", "latest.log のエラー: " + (f"{len(logs)} 行" if logs else "なし")]
    lines += [f"- {h[:300]}" for h in logs[:10]]
    if override_warnings:
        lines += ["", "上書きが効いていない版 (Iris が受け取っていない):", *[f"- {w}" for w in override_warnings]]
    (out / "report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return "\n".join(lines)
