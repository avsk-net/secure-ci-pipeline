"""Tests for the pipeline's own guard scripts. They prove the guards fail when they should, not just pass when all is well."""
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
PINS = ROOT / "scripts" / "check-pins.sh"
QUAR = ROOT / "scripts" / "check_quarantine.py"
SHA = "a" * 40


def run(*args, cwd=None):
    return subprocess.run(list(map(str, args)), capture_output=True, text=True, cwd=cwd, check=False)


def workflow(tmp_path, uses_lines):
    d = tmp_path / ".github" / "workflows"
    d.mkdir(parents=True)
    body = "name: t\non: push\njobs:\n  j:\n    runs-on: ubuntu-24.04\n    steps:\n" + "".join(f"      - uses: {u}\n" for u in uses_lines)
    (d / "t.yml").write_text(body)
    return tmp_path


def test_pins_accepts_sha_and_local(tmp_path):
    root = workflow(tmp_path, [f"actions/checkout@{SHA}   # v7", "./.github/workflows/reusable-ci.yml"])
    r = run(PINS, root)
    assert r.returncode == 0, r.stdout


@pytest.mark.parametrize("ref", ["actions/checkout@v4", "actions/checkout@main", "actions/checkout@" + "a" * 39, "actions/checkout"])
def test_pins_rejects_movable_refs(tmp_path, ref):
    r = run(PINS, workflow(tmp_path, [ref]))
    assert r.returncode == 1
    assert "UNPINNED action" in r.stdout


def test_pins_rejects_unpinned_base_image(tmp_path):
    (tmp_path / "Dockerfile").write_text("FROM python:3.12-slim\n")
    r = run(PINS, tmp_path)
    assert r.returncode == 1 and "UNPINNED image" in r.stdout


def test_pins_accepts_digest_and_stage_names(tmp_path):
    (tmp_path / "Dockerfile").write_text(f"FROM python:3.12-slim@sha256:{'b' * 64} AS build\nFROM build\n")
    assert run(PINS, tmp_path).returncode == 0


def test_this_repository_is_pinned():
    r = run(PINS, ROOT)
    assert r.returncode == 0, r.stdout


def make_app(tmp_path, registry, tests):
    app = tmp_path / "app"
    (app / "tests").mkdir(parents=True)
    (app / "pytest.ini").write_text("[pytest]\npythonpath = .\nmarkers =\n    quarantine: x\n")
    (app / "tests" / "test_q.py").write_text("import pytest\n" + tests)
    if registry is not None:
        (app / "quarantine.yml").write_text(registry)
    return app


ENTRY = "- test: tests/test_q.py::test_a\n  owner: me\n  reason: r\n  added: 2026-12-01\n  expires: 2026-12-31\n"
MARKED = "@pytest.mark.quarantine\ndef test_a():\n    pass\n"


def test_quarantine_ok(tmp_path):
    r = run(sys.executable, QUAR, make_app(tmp_path, ENTRY, MARKED), "--today", "2026-12-15")
    assert r.returncode == 0, r.stdout


def test_quarantine_expired_entry_fails(tmp_path):
    r = run(sys.executable, QUAR, make_app(tmp_path, ENTRY, MARKED), "--today", "2027-01-01")
    assert r.returncode == 1 and "EXPIRED" in r.stdout


def test_quarantine_unregistered_test_fails(tmp_path):
    r = run(sys.executable, QUAR, make_app(tmp_path, "[]\n", MARKED), "--today", "2026-12-15")
    assert r.returncode == 1 and "UNREGISTERED" in r.stdout


def test_quarantine_stale_entry_fails(tmp_path):
    r = run(sys.executable, QUAR, make_app(tmp_path, ENTRY, "def test_a():\n    pass\n"), "--today", "2026-12-15")
    assert r.returncode == 1 and "STALE" in r.stdout


def test_quarantine_incomplete_entry_fails(tmp_path):
    r = run(sys.executable, QUAR, make_app(tmp_path, "- test: tests/test_q.py::test_a\n  owner: me\n", MARKED), "--today", "2026-12-15")
    assert r.returncode == 1 and "missing" in r.stdout


def test_repo_quarantine_registry_is_valid():
    assert run(sys.executable, QUAR, ROOT / "app", "--today", "2026-12-19").returncode == 0
