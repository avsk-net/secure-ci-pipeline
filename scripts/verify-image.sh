#!/usr/bin/env bash
# verify-image.sh <image@sha256:digest> [pipeline-repo] [ref]
# Verify, from any machine, that an image was built and signed by this pipeline's reusable workflow and carries an SBOM.
# Needs only Docker (cosign runs as a pinned container). Works for public images without credentials.
#
# The signer identity checked is exact: the reusable-ci.yml workflow of <pipeline-repo> at <ref>
# (defaults: avsk-net/secure-ci-pipeline at refs/heads/main). A signature from any other workflow or repository is refused.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
set -a
# shellcheck disable=SC1091
. "${HERE}/../tools.env"
set +a
REF="${1:?usage: verify-image.sh <image@sha256:digest> [pipeline-repo] [ref]}"
PIPELINE_REPO="${2:-avsk-net/secure-ci-pipeline}"
GIT_REF="${3:-refs/heads/main}"
[[ "${REF}" == *@sha256:* ]] || { echo "refusing a tag: a tag can be moved. Pass image@sha256:<digest>."; exit 2; }
IDENTITY="https://github.com/${PIPELINE_REPO}/.github/workflows/reusable-ci.yml@${GIT_REF}"
ISSUER="https://token.actions.githubusercontent.com"
c() { docker run --rm "${COSIGN_IMAGE}" "$@"; }
echo "expected signer: ${IDENTITY}"
echo "expected issuer: ${ISSUER}"
echo "== signature"
if c verify "${REF}" --certificate-identity "${IDENTITY}" --certificate-oidc-issuer "${ISSUER}" >/dev/null 2>&1; then
  echo "  verified: signed by that workflow identity (certificate issued by Sigstore, logged in the transparency log)"
else
  echo "  NOT VERIFIED: no valid signature from that identity. Do not run this image."; exit 1
fi
echo "== SBOM attestation"
if c verify-attestation "${REF}" --type cyclonedx --certificate-identity "${IDENTITY}" --certificate-oidc-issuer "${ISSUER}" >/dev/null 2>&1; then
  echo "  verified: CycloneDX SBOM attested by the same identity"
else
  echo "  NOT VERIFIED: SBOM attestation missing or from another identity."; exit 1
fi
