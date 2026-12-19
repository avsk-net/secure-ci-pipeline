#!/usr/bin/env bash
# gates.sh <gate> [args]   One implementation of every quality gate. CI calls it, and so does `make gates`, so
# "works on my laptop" and "works in CI" are the same code and the same pinned tool containers.
#
#   lint              ruff check + format check
#   dockerfile        hadolint
#   workflows         actionlint + pin check
#   quarantine        quarantine registry policy
#   sast              bandit on the source (medium severity and above fails)
#   secrets           gitleaks over the full git history
#   deps              trivy: known vulnerabilities in pinned dependencies (HIGH/CRITICAL with a fix fails)
#   config            trivy: Dockerfile misconfiguration
#   scan-image <ref>  trivy: vulnerabilities in the built image
#   sbom <ref> <out>  CycloneDX SBOM of the built image
#
# Environment: APP_DIR (default app), TRIVY_CACHE (default ~/.cache/trivy)
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PIPE="$(cd "${HERE}/.." && pwd)"
set -a; . "${PIPE}/tools.env"; set +a
APP_DIR="${APP_DIR:-app}"
TRIVY_CACHE="${TRIVY_CACHE:-${HOME}/.cache/trivy}"
mkdir -p "${TRIVY_CACHE}"
PY="${PYTHON:-python3}"
trivy() {  # trivy <args>   (container, DB cached on the host so repeated runs do not re-download it)
  docker run --rm -v "${TRIVY_CACHE}:/root/.cache/trivy" -v "${PWD}:/work" -w /work \
    -v /var/run/docker.sock:/var/run/docker.sock "${TRIVY_IMAGE}" "$@"
}
SEVERITY="HIGH,CRITICAL"
IGNOREFILE=()
[[ -f .trivyignore.yaml ]] && IGNOREFILE=(--ignorefile .trivyignore.yaml)

gate="${1:?usage: gates.sh <gate> [args]}"; shift || true
case "${gate}" in
  lint)
    "${PY}" -m ruff check "${APP_DIR}"
    "${PY}" -m ruff format --check "${APP_DIR}" ;;
  dockerfile)
    docker run --rm -i "${HADOLINT_IMAGE}" hadolint --failure-threshold warning - < "${APP_DIR}/Dockerfile" ;;
  workflows)
    docker run --rm -v "${PWD}:/repo" -w /repo "${ACTIONLINT_IMAGE}" -color
    "${PIPE}/scripts/check-pins.sh" "${PWD}" ;;
  quarantine)
    "${PY}" "${PIPE}/scripts/check_quarantine.py" "${APP_DIR}" ;;
  sast)
    "${PY}" -m bandit -q -r "${APP_DIR}/src" -ll ;;
  secrets)
    docker run --rm -v "${PWD}:/repo" -e GIT_CONFIG_COUNT=1 -e GIT_CONFIG_KEY_0=safe.directory -e GIT_CONFIG_VALUE_0=/repo \
      "${GITLEAKS_IMAGE}" detect --source /repo --redact --no-banner --exit-code 1 ;;
  deps)
    trivy fs --scanners vuln --severity "${SEVERITY}" --ignore-unfixed --exit-code 1 "${IGNOREFILE[@]}" --skip-dirs tests "${APP_DIR}" ;;
  config)
    trivy config --severity "${SEVERITY}" --exit-code 1 "${APP_DIR}" ;;
  scan-image)
    ref="${1:?image ref}"
    trivy image --scanners vuln --severity "${SEVERITY}" --ignore-unfixed --exit-code 1 "${IGNOREFILE[@]}" "${ref}" ;;
  sbom)
    ref="${1:?image ref}"; out="${2:?output file}"
    trivy image --format cyclonedx --output "$(basename "${out}")" "${ref}"
    if [[ "$(realpath "$(basename "${out}")")" != "$(realpath -m "${out}")" ]]; then mv "$(basename "${out}")" "${out}"; fi
    echo "SBOM: ${out} ($("${PY}" -c "import json,sys; print(len(json.load(open(sys.argv[1]))['components']))" "${out}") components)" ;;
  *) echo "unknown gate: ${gate}" >&2; exit 2 ;;
esac
echo "gate ${gate}: ok"
