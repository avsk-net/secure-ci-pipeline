#!/usr/bin/env bash
# verify-image.sh <image@sha256:digest> [owner]
# Verify, from any machine, that an image was built and signed by this repository's pipeline and carries an SBOM.
# Needs only Docker (cosign runs as a pinned container). Works for images in public registries without credentials.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
set -a
# shellcheck disable=SC1091
. "${HERE}/../tools.env"
set +a
REF="${1:?usage: verify-image.sh <image@sha256:digest> [owner]}"
OWNER="${2:-avsk-net}"
[[ "${REF}" == *@sha256:* ]] || { echo "refusing a tag: a tag can be moved. Pass image@sha256:<digest>."; exit 2; }
ID="^https://github.com/${OWNER}/"; ISS="https://token.actions.githubusercontent.com"
c() { docker run --rm "${COSIGN_IMAGE}" "$@"; }
echo "== signature"
c verify "${REF}" --certificate-identity-regexp "${ID}" --certificate-oidc-issuer "${ISS}" 2>/dev/null | python3 -c '
import json, sys
for sig in json.load(sys.stdin):
    cert = sig["optional"]
    print("  signed by:", cert.get("Subject"), "\n  issuer:   ", cert.get("Issuer"), "\n  workflow: ", cert.get("githubWorkflowRef") or cert.get("Build Signer URI"))'
echo "== SBOM attestation"
c verify-attestation "${REF}" --type cyclonedx --certificate-identity-regexp "${ID}" --certificate-oidc-issuer "${ISS}" >/dev/null 2>&1 \
  && echo "  verified: CycloneDX SBOM signed by the same identity"
