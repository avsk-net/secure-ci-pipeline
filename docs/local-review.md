# Review this project locally, step by step

About 15 minutes. You need Docker, Python 3.10+, `make` and `rsync`. Everything runs from the repository root. The CI-only parts
(keyless signing, pushing to GHCR) are marked; they are proven by the pipeline runs on GitHub.

## 0. Set up
```bash
git clone https://github.com/avsk-net/secure-ci-pipeline && cd secure-ci-pipeline
make venv                      # virtualenv with ruff, bandit, pytest
docker ps >/dev/null && echo "docker ok"
```

## 1. Run every gate on the real code (about 2 minutes)
```bash
make gates
```
Expect `gate lint: ok`, `dockerfile`, `workflows`, `quarantine`, `sast`, `secrets`, `deps`, `config`, then the tests. The first run
downloads the pinned tool containers and the vulnerability database.

## 2. Prove the gates catch what they claim to (the "vulnerable change must fail" test, about 5 seconds to 2 minutes)
```bash
make prove
```
It copies the repository once per flaw (ten of them) and injects one flaw each time, and requires the matching gate to fail **with the right message**
(not just any failure): command injection, a committed token, a vulnerable dependency, `:latest` base image, root container, an action
referenced by a tag, a failing test, an expired quarantine entry, an unregistered quarantined test. Read `scripts/prove-gates.sh` to see
the injected flaws.

## 3. Build, scan the image, make the SBOM
```bash
make image-gates
python3 -c "import json; d=json.load(open('sbom.cdx.json')); print(d['bomFormat'], len(d['components']), 'components')"
```

## 4. The pipeline's own tests, including a registry outage and signing
```bash
make selftest
```
`push_retry_test.sh` starts a throw-away registry and shows: success, a clear exit 75 when the registry stays down, success on a later
attempt when it comes back, and exit 77 without retries on a permission error. `sign_verify_test.sh` signs by digest with a throw-away
key, rejects a foreign key and an unsigned image, and verifies the SBOM attestation.

## 5. Read in this order
1. `.github/workflows/ci.yml` (the caller) then `reusable-ci.yml` (the pipeline): note the `permissions` blocks and the SHA pins.
2. `scripts/gates.sh` (one implementation of every gate), `scripts/push-with-retry.sh`, `scripts/check_quarantine.py`.
3. `docs/threat-model.md`, then the three ADRs.

## 6. See it on GitHub (CI only)
- The `ci` workflow on `main`: `publish` pushes the image by digest, signs it keylessly and verifies it. Its summary shows the digest.
- Pull request #6 is a deliberately vulnerable change, left unmerged; open its checks to see the security job fail with all three findings.
- Verify a published image from your laptop: `make verify IMAGE=ghcr.io/avsk-net/checksum-api@sha256:<digest>`.

## Clean up
```bash
make clean
docker rmi ci-lab/checksum-api:local
```
