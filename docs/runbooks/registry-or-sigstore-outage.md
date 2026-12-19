# Runbook: the registry or Sigstore is down during publish

## Symptoms
- Step "Push" fails with `REGISTRY UNAVAILABLE: ... could not be pushed after 4 attempts. Nothing was published and nothing was signed.` (exit 75).
- Step "Push" fails with `PUSH REFUSED` (exit 77): credentials or permissions, not an outage.
- Step "Sign" fails after a successful push: Sigstore (Fulcio or Rekor) was unreachable.

## What is safe
- Exit 75: nothing was published and nothing was signed. Re-run the failed job; the retry rebuilds nothing, it reuses the saved image.
- Exit 77: do not retry. Check that the workflow has `packages: write` and that the package allows this repository to write.
- Sign failure: an image exists in the registry with no signature. Treat it as untrusted (anything that verifies signatures will refuse it).
  Re-run the `publish` job; pushing the same image again gives the same digest and signing then proceeds.

## Check the status first
- https://www.githubstatus.com/ and https://status.sigstore.dev/

## Tuning
`PUSH_ATTEMPTS` (default 4) and `PUSH_BACKOFF_SECONDS` (default 5, doubles each attempt: 5, 10, 20) are environment variables of
`scripts/push-with-retry.sh`. Reproduce the behaviour locally with `scripts/tests/push_retry_test.sh`.
