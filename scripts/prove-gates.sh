#!/usr/bin/env bash
# prove-gates.sh  -  show that every gate fails on the defect it exists to catch, and passes on clean code.
# For each defect: copy the repository to a temp dir, inject ONE flaw, run the matching gate, require a non-zero exit.
# This is the "deliberately vulnerable PR must fail" requirement, runnable on a laptop in a few minutes.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "${HERE}/.." && pwd)"
PY="${PYTHON:-python3}"
export PYTHON="${PY}"
results=()
fails=0

fresh() {  # fresh <name>: a clean copy with its own git history
  W="$(mktemp -d)"; rsync -a --exclude .git --exclude .venv --exclude __pycache__ --exclude .pytest_cache --exclude .ruff_cache "${SRC}/" "${W}/"
  ( cd "${W}" && git init -q -b main && git add -A && git -c user.name=t -c user.email=t@example.com commit -q -m base )
}
# expect <fail|pass> <label> <description> <reason-regex> -- <command...>
# A defect only counts as caught if the gate fails AND its output names the right finding. Without the second condition a
# gate that crashes (no Docker, no network) would "catch" everything.
expect() {
  local want="$1" label="$2" desc="$3" reason="$4"; shift 5
  local out rc=0; out="$( cd "${W}" && "$@" 2>&1 )" || rc=$?
  if [[ "${want}" == pass && "${rc}" -eq 0 ]]; then
    results+=("PASS  ${label}: ${desc} -> exit 0")
  elif [[ "${want}" == fail && "${rc}" -ne 0 ]] && grep -qE "${reason}" <<<"${out}"; then
    results+=("PASS  ${label}: ${desc} -> exit ${rc}, output matches /${reason}/")
  else
    results+=("FAIL  ${label}: ${desc} -> exit ${rc}, wanted ${want} with /${reason}/"); fails=1; echo "${out}" | tail -15
  fi
  rm -rf "${W}"
}
G="${SRC}/scripts/gates.sh"

echo "== clean code must pass"
fresh; expect pass clean "lint, sast, pins, quarantine, tests" "" -- bash -c "'${G}' lint && '${G}' sast && '${G}' quarantine && '${SRC}/scripts/check-pins.sh' . && ( cd app && '${PY}' -m pytest -q -m 'not quarantine' )"

echo "== injected defects must fail"
fresh; cat >> "${W}/app/src/notes/main.py" <<'PYEOF'


import subprocess


@app.get("/run")
def run(cmd: str):
    return {"out": subprocess.run(cmd, shell=True, capture_output=True, text=True).stdout}  # command injection
PYEOF
expect fail sast "shell=True with user input (command injection)" "B602|shell=True" -- "${G}" sast

fresh; tok="ghp_$(head -c 200 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 36)"
( cd "${W}" && printf 'GITHUB_TOKEN=%s\n' "${tok}" > app/settings.env && git add -A && git -c user.name=t -c user.email=t@example.com commit -q -m "add settings" )
expect fail secrets "a GitHub token committed to history" "leaks found: [1-9]|github-pat" -- "${G}" secrets

fresh; sed -i 's/^starlette==.*/starlette==0.41.3/' "${W}/app/requirements.txt"
expect fail deps "a dependency pinned to a version with known HIGH CVEs (starlette 0.41.3)" "CVE-20[0-9]{2}-[0-9]+.*starlette|starlette.*CVE-" -- "${G}" deps

fresh; sed -i 's#^FROM .*#FROM python:latest#' "${W}/app/Dockerfile"
expect fail dockerfile "base image :latest (hadolint DL3007)" "DL3007" -- "${G}" dockerfile
fresh; sed -i 's#^FROM .*#FROM python:latest#' "${W}/app/Dockerfile"
expect fail pins "base image without a digest" "UNPINNED image" -- "${SRC}/scripts/check-pins.sh" .

fresh; sed -i '/^USER /d' "${W}/app/Dockerfile"
expect fail config "container runs as root (trivy DS002)" "DS-0002|DS002|non-root|root user" -- "${G}" config

fresh; sed -i 's#actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 .*#actions/checkout@v4#' "${W}/.github/workflows/ci.yml" "${W}/.github/workflows/reusable-ci.yml"
expect fail pins "an action referenced by a movable tag" "UNPINNED action" -- "${SRC}/scripts/check-pins.sh" .

fresh; sed -i 's/== "ba7816bf/== "00000000/' "${W}/app/tests/test_api.py"
expect fail tests "a failing test" "1 failed|FAILED" -- bash -c "cd app && '${PY}' -m pytest -q -m 'not quarantine'"

fresh; sed -i 's/expires: .*/expires: 2026-01-01/' "${W}/app/quarantine.yml"
expect fail quarantine "a quarantined test past its expiry date" "EXPIRED" -- "${G}" quarantine

fresh; printf '\n\n@pytest.mark.quarantine\ndef test_hidden_flaky():\n    assert True\n' >> "${W}/app/tests/test_flaky_demo.py"
expect fail quarantine "a quarantined test nobody registered" "UNREGISTERED" -- "${G}" quarantine

echo
printf '%s\n' "${results[@]}"
exit "${fails}"
