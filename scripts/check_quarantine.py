#!/usr/bin/env python3
"""Quarantine policy check.

A quarantined (known-unreliable) test must not block merges, but it must not be forgotten either:
  1. every test carrying @pytest.mark.quarantine must be listed in the registry with an owner and an expiry date
  2. no registry entry may be past its expiry date (fix the test or delete it)
  3. every registry entry must point at a test that still exists

usage: check_quarantine.py <app_dir> [--today YYYY-MM-DD]   exit 0 = ok, 1 = policy violation
"""
from __future__ import annotations

import argparse
import datetime as dt
import re
import subprocess
import sys
from pathlib import Path

import yaml

REQUIRED = ("test", "owner", "reason", "added", "expires")


def collect_marked(app_dir: Path) -> set[str]:
    out = subprocess.run(
        [sys.executable, "-m", "pytest", "--collect-only", "-q", "-m", "quarantine"],
        cwd=app_dir, capture_output=True, text=True, check=False,
    ).stdout
    return {line.strip() for line in out.splitlines() if re.match(r"^[\w/.\-]+\.py::", line.strip())}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("app_dir")
    ap.add_argument("--today", default=dt.date.today().isoformat())
    args = ap.parse_args()
    app_dir, today = Path(args.app_dir), dt.date.fromisoformat(args.today)

    registry_file = app_dir / "quarantine.yml"
    entries = yaml.safe_load(registry_file.read_text()) if registry_file.exists() else []
    entries = entries or []
    problems: list[str] = []

    for e in entries:
        missing = [k for k in REQUIRED if not e.get(k)]
        if missing:
            problems.append(f"registry entry {e.get('test', '?')} is missing {', '.join(missing)}")
            continue
        expires = e["expires"] if isinstance(e["expires"], dt.date) else dt.date.fromisoformat(str(e["expires"]))
        if expires < today:
            problems.append(f"EXPIRED {e['test']} (owner {e['owner']}, expired {expires}): fix the test or delete it")

    marked = collect_marked(app_dir)
    listed = {e["test"] for e in entries if "test" in e}
    for t in sorted(marked - listed):
        problems.append(f"UNREGISTERED quarantined test {t}: add it to quarantine.yml with an owner and expiry")
    for t in sorted(listed - marked):
        problems.append(f"STALE registry entry {t}: the test no longer exists or is not marked quarantine")

    for p in problems:
        print(p)
    if not problems:
        print(f"quarantine ok: {len(entries)} entr{'y' if len(entries) == 1 else 'ies'}, none expired")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
