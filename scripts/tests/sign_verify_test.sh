#!/usr/bin/env bash
# Signing mechanics with a throw-away KEY pair against a throw-away local registry (needs Docker). CI signs keyless with
# GitHub's OIDC identity instead, which only exists on GitHub; this proves everything around it:
#   1. an image signed by digest verifies with the right key
#   2. verification fails with a different key (a signature from someone else is not accepted)
#   3. a tag re-pointed at different content is not trusted: the signature belongs to the digest, not the tag
#   4. the SBOM attestation verifies and contains the components list
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
set -a
# shellcheck disable=SC1091
. "${HERE}/../../tools.env"
set +a
PORT=55056; NAME=ci-lab-sign-registry
SRCIMG="${SRC_IMAGE:-ci-lab/checksum-api:local}"
WORK="$(mktemp -d)"; fails=0
ok()  { echo "  PASS $*"; }
bad() { echo "  FAIL $*"; fails=1; }
# shellcheck disable=SC2329  # invoked through the EXIT trap
cleanup() { docker rm -f "${NAME}" >/dev/null 2>&1 || true; rm -rf "${WORK}"; }
trap cleanup EXIT
cosign() { docker run --rm --network host --user "$(id -u):$(id -g)" -e COSIGN_PASSWORD="" -v "${WORK}:/w" -w /w "${COSIGN_IMAGE}" "$@"; }

docker rm -f "${NAME}" >/dev/null 2>&1 || true
docker run -d --rm --name "${NAME}" -p "127.0.0.1:${PORT}:5000" registry:2 >/dev/null
for _ in $(seq 1 20); do curl -fsS "http://127.0.0.1:${PORT}/v2/" >/dev/null 2>&1 && break; sleep 0.5; done
REF="localhost:${PORT}/lab/app:v1"
docker tag "${SRCIMG}" "${REF}"
DIGEST="$(docker push "${REF}" 2>&1 | sed -n 's/.*digest: \(sha256:[0-9a-f]\{64\}\).*/\1/p' | tail -1)"
[[ -n "${DIGEST}" ]] || { echo "push failed"; exit 1; }
PINNED="localhost:${PORT}/lab/app@${DIGEST}"
cosign generate-key-pair >/dev/null 2>&1
mkdir -p "${WORK}/other"
docker run --rm --user "$(id -u):$(id -g)" -e COSIGN_PASSWORD="" -v "${WORK}/other:/w" -w /w "${COSIGN_IMAGE}" generate-key-pair >/dev/null 2>&1
[[ -s "${WORK}/cosign.key" && -s "${WORK}/other/cosign.pub" ]] || { echo "key generation failed"; exit 1; }
FLAGS=(--allow-insecure-registry --use-signing-config=false --tlog-upload=false)

echo "1. sign by digest, verify with the right key"
cosign sign --yes --key cosign.key "${FLAGS[@]}" "${PINNED}" >/dev/null 2>&1
if cosign verify --key cosign.pub --insecure-ignore-tlog --allow-insecure-registry "${PINNED}" >/dev/null 2>&1; then ok "signature verifies"; else bad "verify failed"; fi

echo "2. verify with a different key must fail"
if cosign verify --key other/cosign.pub --insecure-ignore-tlog --allow-insecure-registry "${PINNED}" >/dev/null 2>&1; then bad "accepted a foreign key"; else ok "rejected: not signed by that key"; fi

echo "3. an unsigned image (different digest) must fail"
docker tag alpine:3.20 "localhost:${PORT}/lab/other:v1" 2>/dev/null || docker pull -q alpine:3.20 >/dev/null
docker tag alpine:3.20 "localhost:${PORT}/lab/other:v1"
D2="$(docker push "localhost:${PORT}/lab/other:v1" 2>&1 | sed -n 's/.*digest: \(sha256:[0-9a-f]\{64\}\).*/\1/p' | tail -1)"
if cosign verify --key cosign.pub --insecure-ignore-tlog --allow-insecure-registry "localhost:${PORT}/lab/other@${D2}" >/dev/null 2>&1; then bad "unsigned image accepted"; else ok "unsigned image rejected"; fi

echo "4. SBOM attestation"
SBOM="${SBOM_FILE:-/tmp/sbom.cdx.json}"
cp "${SBOM}" "${WORK}/sbom.cdx.json"
cosign attest --yes --key cosign.key --type cyclonedx --predicate sbom.cdx.json "${FLAGS[@]}" "${PINNED}" >/dev/null 2>&1
out="$(cosign verify-attestation --key cosign.pub --type cyclonedx --insecure-ignore-tlog --allow-insecure-registry "${PINNED}" 2>/dev/null | grep '^{' | head -1)"
info="$(python3 -c '
import base64, json, sys
env = json.loads(sys.stdin.read())
stmt = json.loads(base64.b64decode(env["payload"]))
print(stmt["predicateType"], len(stmt["predicate"].get("components", [])), stmt["subject"][0]["digest"]["sha256"][:12])
' <<<"${out}" 2>/dev/null)"
want="https://cyclonedx.org/bom $(python3 -c 'import json; print(len(json.load(open("'"${WORK}"'/sbom.cdx.json"))["components"]))') ${DIGEST#sha256:}"
if [[ "${info%% *}" == "https://cyclonedx.org/bom" && "${info}" == "${want:0:${#info}}" ]]; then
  ok "attestation verifies; signed statement is a CycloneDX BOM with ${info#* } (components, subject digest prefix) bound to the image digest"
else
  bad "attestation check: got '${info}', wanted '${want}'"
fi
exit "${fails}"
