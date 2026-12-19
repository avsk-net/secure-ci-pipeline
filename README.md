# secure-ci-pipeline

[![ci](https://github.com/avsk-net/secure-ci-pipeline/actions/workflows/ci.yml/badge.svg)](https://github.com/avsk-net/secure-ci-pipeline/actions/workflows/ci.yml)
[![self-test](https://github.com/avsk-net/secure-ci-pipeline/actions/workflows/self-test.yml/badge.svg)](https://github.com/avsk-net/secure-ci-pipeline/actions/workflows/self-test.yml)

A reusable GitHub Actions pipeline that takes a container app from commit to a **signed image with an SBOM, pushed by digest**, and
refuses to do so when something is wrong. A small FastAPI service is the demo workload; the pipeline is the project.

```
pull request / push
   |
   +-- lint and policy      ruff, hadolint, actionlint, pin check, quarantine policy
   +-- test                 matrix (Python 3.11, 3.12), coverage >= 80%, quarantined tests excluded
   +-- quarantined tests    run every time, never block
   +-- security             bandit (SAST), gitleaks (full history), Trivy (dependencies, Dockerfile)
   |
   v   (all of the above must pass)
 build and scan             one build, Trivy image scan, CycloneDX SBOM, image saved with its ID
   |
   v   (push to main only)
 publish                    verify image ID == scanned ID, push with retry, sign by digest (keyless OIDC),
                            attach the SBOM as a signed attestation, verify both
```

## What it proves, and how you can check it

| Requirement | How it is met | How to see it |
|---|---|---|
| lint, test (matrix), SAST, build, scan, SBOM, sign, push by digest | the stages above | `.github/workflows/reusable-ci.yml` |
| **A deliberately vulnerable change must fail** | `scripts/prove-gates.sh` injects ten separate flaws and requires the matching gate to fail **with the right message**; a real vulnerable pull request is linked below (PR #6) | `make prove` |
| Actions pinned by SHA, tools pinned by digest | `check-pins.sh` fails on any movable reference; tools run as containers pinned in `tools.env` | `make gates` |
| Least-privilege permissions, OIDC only | `permissions: {}` by default; only `publish` can write packages or mint an OIDC token; no secrets anywhere | `docs/adr/0002-identity-and-signing.md` |
| Registry outage: retry, then fail clearly | `push-with-retry.sh`: backoff, exit 75 when down, no retry on permission errors | `scripts/tests/push_retry_test.sh` |
| Flaky test quarantine | marker plus a registry with owner and expiry; expiry fails the pipeline | `docs/runbooks/flaky-test-quarantine.md` |
| Scale to 40 repositories | one versioned reusable workflow, one implementation of each gate, exceptions as data | `docs/adr/0001-reusable-workflow-and-scaling.md` |
| Supply-chain threats | threat table with the control and the evidence for each | `docs/threat-model.md` |

## Quick start (about 15 minutes, needs Docker, Python 3.10+, make, rsync)

```bash
make venv && make gates       # every gate on the real code
make prove                    # inject one defect at a time; each must be caught for the right reason
make image-gates              # build, scan the image, write sbom.cdx.json
make selftest                 # the pipeline's own tests: registry outage, signing mechanics
```
Step-by-step guide: [docs/local-review.md](docs/local-review.md).

## Measured on GitHub Actions

| | Result |
|---|---|
| Push to `main` (all stages, publish, sign, verify) | 173 s and 187 s wall-clock in two runs, against an 8-minute (480 s) budget |
| Slowest stages (second run) | publish, sign and verify 95 s; image build, scan and SBOM 39 s; security scans 35 s; lint 21 s; tests 14 s each |
| First published image | `ghcr.io/avsk-net/checksum-api@sha256:41a80d599c5b1c02cc0f6319f3456c168acb61651606a7a0cf52ba0166ab95df`, signed keylessly by `reusable-ci.yml` on `refs/heads/main`, SBOM attached as a signed attestation |
| Check it yourself, anonymously | `make verify IMAGE=ghcr.io/avsk-net/checksum-api@sha256:41a80d599c5b1c02cc0f6319f3456c168acb61651606a7a0cf52ba0166ab95df` (a signature from any other repository is refused; I checked that too) |
| Deliberately vulnerable pull request | [#6](https://github.com/avsk-net/secure-ci-pipeline/pull/6), left unmerged: fails the SAST, dependency (urllib3 CVE-2021-33503) and Dockerfile (DS-0002 root user) gates in one run; lint and tests pass; build and publish are skipped |

These times are for a tiny app with warm caches, so they show the pipeline's own overhead (scanners, signing), not what a large
build would cost. The red "quarantined tests" job on some runs is the deliberately flaky test failing; it is allowed to fail and
never blocks.

## What the first run found

The pipeline was run against its own demo app before anything was published, and it failed, correctly:

- The image scan reported three HIGH CVEs in `starlette`, a dependency of FastAPI that `requirements.txt` did not list, so the
  dependency scan had not seen it. The fix is a fully pinned lock of direct and transitive packages.
- It also reported HIGH CVEs in Debian packages, because the base-image digest pin was stale. The fix was a newer digest. This is the
  cost of digest pinning: without a refresh process (Dependabot, weekly) a pin freezes you on a vulnerable base.
- Proving the guards: the first version of the signing test passed its negative cases while its positive case failed, so those passes
  meant nothing. Each negative test now sits next to a positive control, and each defect in `prove-gates.sh` must produce the expected
  message, not just a non-zero exit.

## Design decisions (details in `docs/adr/`)

- One implementation of every gate (`scripts/gates.sh`), run identically on a laptop and in CI, using tool containers pinned by digest.
- The scanned image is the published image: `publish` loads the saved image and aborts unless its ID equals the scanned one.
- Signing is keyless (the workflow's OIDC identity) and by digest. There are no stored keys or tokens.
- Pull requests never publish, push or sign, including from forks.

## Honest limits

- **Keyless signing and the push to GHCR can only be proven on GitHub.** Locally I proved the mechanics with a throw-away key against a
  local registry (sign by digest, reject a foreign key, reject an unsigned image, verify the SBOM statement). The OIDC exchange is proven by
  the `publish` job.
- **No SLSA provenance attestation, no admission control, no runner network hardening, single architecture.** See `docs/threat-model.md`.
- **Verification identity:** `verify-image.sh` pins the exact signer (`reusable-ci.yml` of this repository on `refs/heads/main`); the in-pipeline verify step pins the repository and workflow file but accepts any ref.
- **The pipeline and the demo app share one repository.** The caller references the reusable workflow by path; the cross-repository form
  (`uses: owner/repo/.github/workflows/...@<sha>` plus `pipeline-ref`) is documented but was not exercised.
- Local timings are from a warm cache on one laptop and say nothing about CI duration.

## Layout

```
.github/workflows/   reusable-ci.yml (the pipeline), ci.yml (the caller), self-test.yml
app/                 demo FastAPI service, Dockerfile, locked requirements, tests, quarantine registry
scripts/             gates.sh, check-pins.sh, check_quarantine.py, push-with-retry.sh, verify-image.sh, prove-gates.sh, tests/
docs/                ADRs, threat model, runbooks, local review guide
tools.env            every tool container, pinned by digest
```
