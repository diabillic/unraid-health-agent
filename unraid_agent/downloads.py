"""Download folders: items left behind (failed or unimported downloads, finished torrents).

The data comes from the same SSH report as the User Scripts check (deploy/unraid/userscripts-report.php),
which lists the folders configured in downloads.conf on Unraid's flash drive.
"""

from __future__ import annotations

import re
from datetime import datetime
from typing import Any

from .findings import Finding
from .userscripts import _zone

PREFIX = "downloads:"


def _size(n: float) -> str:
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024:
            return f"{n:.0f} {unit}" if unit == "B" else f"{n:.1f} {unit}"
        n /= 1024
    return f"{n:.1f} TB"


def check(report: dict, cfg: Any) -> list[Finding]:
    """Findings for one report. cfg: the agent Config (downloads_* settings)."""
    if cfg.downloads_stale_days <= 0:
        return []
    now = float(report.get("now") or 0)
    tz = _zone(str(report.get("timezone") or "")) or _zone(cfg.timezone)
    ignore = [re.compile(p) for p in cfg.downloads_ignore]
    out: list[Finding] = []
    for folder in report.get("downloads") or []:
        root = str(folder.get("root") or "")
        if folder.get("error"):
            out.append(Finding(f"{PREFIX}{root}:error", f"Can't read the downloads folder {root}: {folder['error']}. "
                               "Fix downloads.conf with deploy/install-userscripts-access.sh (DOWNLOADS_DIRS)."))
            continue
        if folder.get("truncated"):
            out.append(Finding(f"{PREFIX}{root}:truncated", f"The downloads folder {root} holds too many items to read "
                               "in one report, so only part of it was checked for stale items.", "info", once=True))
        for item in folder.get("items") or []:
            rel = str(item.get("path") or "")
            if not rel or any(rx.search(rel) for rx in ignore):
                continue
            newest = float(item.get("newest") or now)
            days = (now - newest) / 86400
            if days < cfg.downloads_stale_days:
                continue
            files = int(item.get("files") or 0)
            what = f"{_size(float(item.get('bytes') or 0))}, {files} file{'s' if files != 1 else ''}" if files \
                else "empty"
            since = datetime.fromtimestamp(newest, tz).strftime("%b %d")
            out.append(Finding(
                f"{PREFIX}{root}/{rel}",
                f"Download `{rel}` has sat in {root} for {days:.0f} days ({what}, last change {since}): "
                "a failed or unimported download, or a finished torrent. Import or delete it, or add it to DOWNLOADS_IGNORE.",
                once=True,
                details={"root": root, "path": rel, "bytes": item.get("bytes"), "files": files,
                         "partial_scan": bool(item.get("partial"))},
            ))
    return out
