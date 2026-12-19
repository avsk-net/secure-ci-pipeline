# ADR 0002: Keyless signing with the workflow's own identity, and least-privilege jobs

## Status
Accepted

## Context
A signing key stored as a repository secret is a long-lived credential: anyone who can read it, or a workflow that leaks it,
can sign anything forever. Registry passwords are the same problem.

## Decision
- **No stored credentials.** The registry login uses the job's `GITHUB_TOKEN` (valid for the run only). Signing is keyless:
  the job asks GitHub for an OIDC token, Sigstore's Fulcio exchanges it for a short-lived certificate that names the workflow,
  the signature is recorded in the Rekor transparency log, and the certificate expires minutes later.
- **Sign the digest, not the tag.** `cosign sign image@sha256:...`. A tag can be re-pointed at different content; a digest cannot.
- **Verify by identity.** Consumers check who signed (the certificate identity and the GitHub OIDC issuer), not merely that a
  signature exists. `scripts/verify-image.sh` does this from any machine with Docker.
- **The SBOM is a signed attestation** (`cosign attest --type cyclonedx`), bound to the image digest.
- **Permissions.** The workflow default is `permissions: {}`. `lint`, `test`, `security` and `build-scan` get `contents: read`.
  Only `publish` gets `packages: write` and `id-token: write`, and it runs only on the default branch. A pull request, including
  one from a fork, can never push or sign.
- **The scanned image is the published image.** `build-scan` saves the image and records its image ID; `publish` loads the file
  and refuses to continue unless the ID is identical. Nothing is rebuilt between scan and push.

## Consequences
- Signing needs Sigstore to be reachable. If it is not, `publish` fails after the push: an unsigned image exists in the registry
  and nothing should trust it (runbook: `registry-or-sigstore-outage.md`).
- The signer identity is the reusable workflow itself: `https://github.com/avsk-net/secure-ci-pipeline/.github/workflows/reusable-ci.yml@refs/heads/main`
  (confirmed from a real run). `verify-image.sh` checks that exact string. The in-pipeline verify step matches the repository and the
  workflow file but accepts any ref, because a consumer that pins the workflow by SHA is signed as `...@<sha>`.
- No SLSA provenance attestation is produced (`provenance: false`); it is the next addition, see the threat model.
- Keyless signing cannot be run on a laptop. `scripts/tests/sign_verify_test.sh` proves the mechanics with a throw-away key against a
  local registry (sign by digest, reject a foreign key, reject an unsigned image, verify the SBOM statement); the OIDC part is
  proven by the `publish` job in CI.
