from unittest import mock

from unraid_agent import downloads as d
from unraid_agent import userscripts
from unraid_agent.checks import Checks
from unraid_agent.config import Config

DAY = 86400
NOW = 1_800_000_000
ROOT = "/mnt/cache/appdata/downloads"


def cfg(**kw):
    c = Config(mcp_url="https://unraid:9876/mcp", mcp_api_key="k", timezone="America/New_York")
    for k, v in kw.items():
        setattr(c, k, v)
    return c


def item(path, age_days, files=1, size=2 << 30):
    return {"path": path, "dir": files != 1, "bytes": size, "files": files, "newest": NOW - age_days * DAY,
            "partial": False}


def report(*items, error=None, truncated=False):
    return {"now": NOW, "timezone": "America/New_York", "scripts": [], "schedule": [],
            "downloads": [{"root": ROOT, "depth": 2, "items": list(items), "truncated": truncated, "error": error}]}


def test_stale_items_reported_once_each():
    out = d.check(report(item("tv/Show.S01", 8, files=11), item("torrents/game.nup", 1), item("anime/Ep1", 29)), cfg())
    assert {f.key for f in out} == {f"{d.PREFIX}{ROOT}/tv/Show.S01", f"{d.PREFIX}{ROOT}/anime/Ep1"}
    assert all(f.once and f.severity == "warning" for f in out)
    tv = next(f for f in out if "Show" in f.key)
    assert "8 days" in tv.summary and "2.0 GB" in tv.summary and "11 files" in tv.summary


def test_threshold_ignore_and_off():
    r = report(item("torrents/game.nup", 12), item("tv/Show", 3))
    assert [f.key for f in d.check(r, cfg(downloads_ignore=["^torrents/"]))] == []
    assert len(d.check(r, cfg(downloads_stale_days=2))) == 2
    assert d.check(r, cfg(downloads_stale_days=0)) == []


def test_empty_item_and_old_reports():
    out = d.check(report(item("tv/Empty.Folder", 10, files=0, size=0)), cfg())
    assert "empty" in out[0].summary
    assert d.check({"now": NOW, "scripts": []}, cfg()) == []  # reporter without the downloads section


def test_folder_errors():
    out = d.check(report(error="not a directory"), cfg())
    assert [f.key for f in out] == [f"{d.PREFIX}{ROOT}:error"]
    out = d.check(report(truncated=True), cfg())
    assert out[0].key == f"{d.PREFIX}{ROOT}:truncated" and out[0].once


def test_unreachable_report_keeps_download_findings_open():
    checks = Checks.__new__(Checks)
    checks.cfg = cfg(userscripts_host="unraid", userscripts_host_key="ssh-ed25519 AAAA")
    checks.unchecked = []
    with mock.patch.object(userscripts, "ensure_ssh"), \
            mock.patch.object(userscripts, "fetch_report", side_effect=userscripts.ReportError("timed out")):
        out = checks.user_scripts()
    assert [f.key for f in out] == ["userscripts:unreachable"]
    assert d.PREFIX in checks.unchecked and userscripts.PREFIX in checks.unchecked


def test_user_scripts_check_includes_downloads():
    checks = Checks.__new__(Checks)
    checks.cfg = cfg(userscripts_host="unraid", userscripts_host_key="ssh-ed25519 AAAA")
    checks.unchecked = []
    with mock.patch.object(userscripts, "ensure_ssh"), \
            mock.patch.object(userscripts, "fetch_report", return_value=report(item("tv/Old", 30))):
        out = checks.user_scripts()
    assert [f.key for f in out] == [f"{d.PREFIX}{ROOT}/tv/Old"]
