# Supply-chain threat model

What can go wrong between a developer's commit and a running container, what stops it here, and where the evidence is.
"Local" means I ran it on a laptop (`make prove`, `make selftest`); "CI" means it runs in the GitHub Actions workflows.

| # | Threat | Control | Evidence |
|---|---|---|---|
| 1 | A third-party action is compromised and its tag moved to malicious code | Every `uses:` is a 40-character commit SHA; `check-pins.sh` fails otherwise; Dependabot proposes updates | local: `prove` ("an action referenced by a movable tag" is caught) |
| 2 | A base image tag is re-pointed | `FROM image@sha256:...`; `check-pins.sh` fails on a missing digest | local: `prove` |
| 3 | A malicious or vulnerable dependency | Fully pinned lock (direct and transitive); Trivy on dependencies and on the built image; SBOM published with the image | local: the first image scan caught `starlette` 0.41.3 and stale Debian packages (ADR 0003) |
| 4 | A secret committed | gitleaks over the full history | local: `prove` ("a GitHub token committed to history") |
| 5 | Dangerous code patterns | bandit (SAST) | local: `prove` ("shell=True with user input") |
| 6 | The image that is published differs from the one that was scanned | One build; image saved as an artifact with its ID; `publish` loads it and aborts unless the ID matches | CI: `publish` job, step "Load and prove it is the image that was scanned" |
| 7 | A tag in the registry is changed after publishing | Signing and verification use the digest; `verify-image.sh` refuses a tag | local: `sign_verify_test.sh` (unsigned image rejected); CI: `verify` step |
| 8 | Someone else's signature is accepted | Verification checks the signer identity and the GitHub OIDC issuer, not just that a signature exists | local: `sign_verify_test.sh` (foreign key rejected); CI: `cosign verify` with an identity pattern |
| 9 | A long-lived credential leaks | None exist: `GITHUB_TOKEN` is per-run, signing is keyless, certificates live minutes | CI: no secrets referenced anywhere in the workflows |
| 10 | A job has more power than it needs | `permissions: {}` by default; only `publish` has `packages: write` and `id-token: write`; pull requests never publish | CI: workflow files; `actionlint` passes |
| 11 | A fork pull request abuses the pipeline | PRs build, scan and test only; `persist-credentials: false` on every checkout; no secrets are used | CI: workflow files |
| 12 | The registry is down | Push retries with exponential backoff, then fails with a clear message and exit 75; nothing is signed that was not published; a permission error is not retried | local: `push_retry_test.sh` |
| 13 | Sigstore is down | Signing fails the job; an unsigned image may exist in the registry and must not be trusted | runbook; not simulated |
| 14 | A flaky test blocks everyone, or hides forever | Quarantine marker, registry with owner and expiry, non-blocking separate run, expiry fails the pipeline | local: `prove` (expired and unregistered cases) |

## What is not covered (and would be next)
- **Build provenance.** No SLSA provenance attestation is generated. `actions/attest-build-provenance` would add one.
- **Admission control.** Nothing in a cluster refuses an unsigned image. In a Kubernetes setup that is a Kyverno or Sigstore policy-controller rule.
- **Runner hardening.** The workflow does not restrict outbound network access of the runner (for example with a harden-runner step).
- **Single architecture.** The image is built for the runner's architecture only; multi-arch would need a build and sign per platform or an index.
- **The in-pipeline verify step accepts any ref of the workflow.** `verify-image.sh` pins `refs/heads/main`; a consumer should pin the ref it expects.
- **Keyless signing in CI is untested until the first push to `main`.** The mechanics are proven locally with a key; the OIDC exchange is not.
