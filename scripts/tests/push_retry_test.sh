#!/usr/bin/env bash
# Registry-outage tests for push-with-retry.sh against a throw-away local registry (needs Docker).
#   1. registry up                      -> push succeeds, digest written, exit 0
#   2. registry down                    -> retries, then exits 75 with a clear message
#   3. registry down, back after ~6 s   -> a retry succeeds, exit 0
#   4. wrong credentials (auth registry) are not covered here: exit 77 is exercised by faking the push output
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PUSH="${HERE}/../push-with-retry.sh"
PORT=55055
NAME=ci-lab-registry
IMG="localhost:${PORT}/lab/hello:t1"
fails=0
ok()   { echo "  PASS $*"; }
bad()  { echo "  FAIL $*"; fails=1; }

docker rm -f "${NAME}" >/dev/null 2>&1 || true
docker pull -q alpine:3.20 >/dev/null 2>&1 || true
docker tag alpine:3.20 "${IMG}" 2>/dev/null || { echo "need an alpine image"; exit 2; }
start_registry() { docker run -d --rm --name "${NAME}" -p "127.0.0.1:${PORT}:5000" registry:2 >/dev/null; for _ in $(seq 1 20); do curl -fsS "http://127.0.0.1:${PORT}/v2/" >/dev/null 2>&1 && return 0; sleep 0.5; done; return 1; }
# shellcheck disable=SC2329  # invoked through the EXIT trap
cleanup() { docker rm -f "${NAME}" >/dev/null 2>&1 || true; docker rmi "${IMG}" >/dev/null 2>&1 || true; rm -f "${DIGEST:-}"; }
trap cleanup EXIT
DIGEST="$(mktemp)"

echo "1. registry up"
start_registry
PUSH_ATTEMPTS=3 PUSH_BACKOFF_SECONDS=1 "${PUSH}" "${IMG}" "${DIGEST}" >/tmp/push1.log 2>&1; rc=$?
if [[ "${rc}" -eq 0 && "$(cat "${DIGEST}")" =~ ^sha256:[0-9a-f]{64}$ ]]; then ok "pushed, digest $(cat "${DIGEST}" | cut -c1-19)..."; else bad "rc=${rc}"; cat /tmp/push1.log; fi

echo "2. registry down for the whole run"
docker rm -f "${NAME}" >/dev/null; : > "${DIGEST}"
PUSH_ATTEMPTS=3 PUSH_BACKOFF_SECONDS=1 "${PUSH}" "${IMG}" "${DIGEST}" >/tmp/push2.log 2>&1; rc=$?
if [[ "${rc}" -eq 75 ]] && grep -q 'REGISTRY UNAVAILABLE' /tmp/push2.log && [[ ! -s "${DIGEST}" ]]; then
  ok "exit 75, three attempts, clear message, no digest written"; grep -c 'attempt .* failed' /tmp/push2.log | sed 's/^/       attempts logged: /'
else bad "rc=${rc}"; cat /tmp/push2.log; fi

echo "3. registry comes back during the retries"
( sleep 5; docker run -d --rm --name "${NAME}" -p "127.0.0.1:${PORT}:5000" registry:2 >/dev/null ) &
PUSH_ATTEMPTS=5 PUSH_BACKOFF_SECONDS=2 "${PUSH}" "${IMG}" "${DIGEST}" >/tmp/push3.log 2>&1; rc=$?
wait
if [[ "${rc}" -eq 0 && -s "${DIGEST}" ]] && grep -q 'retrying' /tmp/push3.log; then ok "a later attempt succeeded: $(grep -o 'on attempt [0-9/]*' /tmp/push3.log)"; else bad "rc=${rc}"; cat /tmp/push3.log; fi

echo "4. permission denied is not retried"
shim="$(mktemp -d)"; cat > "${shim}/docker" <<'SH'
#!/usr/bin/env bash
echo "denied: requested access to the resource is denied" >&2; exit 1
SH
chmod +x "${shim}/docker"
PATH="${shim}:${PATH}" PUSH_ATTEMPTS=3 PUSH_BACKOFF_SECONDS=1 "${PUSH}" "${IMG}" "${DIGEST}" >/tmp/push4.log 2>&1; rc=$?
if [[ "${rc}" -eq 77 ]] && [[ "$(grep -c 'attempt' /tmp/push4.log)" -eq 0 ]]; then ok "exit 77 immediately, no retries"; else bad "rc=${rc}"; cat /tmp/push4.log; fi
rm -rf "${shim}"

exit "${fails}"
