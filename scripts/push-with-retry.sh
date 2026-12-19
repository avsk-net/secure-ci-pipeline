#!/usr/bin/env bash
# push-with-retry.sh <image-ref> <digest-file>
# Push a local image to a registry, retrying transient failures, and write the pushed digest to <digest-file>.
#
# Exit codes:
#   0   pushed; digest written
#   75  registry unavailable after all attempts (EX_TEMPFAIL). Nothing was published, so nothing may be signed.
#   77  permission denied (EX_NOPERM). Retrying cannot help, so it fails at once.
#   1   anything else
# Tunables (environment): PUSH_ATTEMPTS (default 4), PUSH_BACKOFF_SECONDS (default 5; doubles each attempt)
set -uo pipefail
REF="${1:?usage: push-with-retry.sh <image-ref> <digest-file>}"
OUT="${2:?usage: push-with-retry.sh <image-ref> <digest-file>}"
ATTEMPTS="${PUSH_ATTEMPTS:-4}"
WAIT="${PUSH_BACKOFF_SECONDS:-5}"

for ((i = 1; i <= ATTEMPTS; i++)); do
  log="$(mktemp)"
  if docker push "${REF}" >"${log}" 2>&1; then
    digest="$(sed -n 's/.*digest: \(sha256:[0-9a-f]\{64\}\).*/\1/p' "${log}" | tail -1)"
    rm -f "${log}"
    if [[ -z "${digest}" ]]; then echo "push succeeded but no digest was printed"; exit 1; fi
    echo "${digest}" > "${OUT}"
    echo "pushed ${REF} (${digest}) on attempt ${i}/${ATTEMPTS}"
    exit 0
  fi
  if grep -qiE 'denied|unauthorized|forbidden|authentication required' "${log}"; then
    cat "${log}"; rm -f "${log}"
    echo "PUSH REFUSED: the registry rejected our credentials or permissions. Retrying will not help." >&2
    exit 77
  fi
  echo "attempt ${i}/${ATTEMPTS} failed: $(tail -1 "${log}")"
  rm -f "${log}"
  if ((i < ATTEMPTS)); then echo "retrying in ${WAIT}s"; sleep "${WAIT}"; WAIT=$((WAIT * 2)); fi
done
echo "REGISTRY UNAVAILABLE: ${REF} could not be pushed after ${ATTEMPTS} attempts. Nothing was published and nothing was signed." >&2
exit 75
