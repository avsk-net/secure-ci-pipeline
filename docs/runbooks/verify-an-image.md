# Runbook: is this image really from our pipeline?

```bash
make verify IMAGE=ghcr.io/avsk-net/checksum-api@sha256:<digest>
```
It prints who signed the image (the workflow identity and the GitHub OIDC issuer) and confirms the CycloneDX SBOM attestation. It
refuses a tag on purpose. Find the digest in the `publish` job summary, or with `docker buildx imagetools inspect <image>:<sha>`.

Read the SBOM:
```bash
docker run --rm gcr.io/projectsigstore/cosign:v3.1.6 download attestation <image@digest> | python3 -c 'import sys,json,base64; print(json.dumps(json.loads(base64.b64decode(json.loads(sys.stdin.readline())["payload"]))["predicate"]["components"][:5], indent=1))'
```

Failure means one of: the image was not built by this pipeline, it was changed after signing, or the signature is missing because
signing failed (see the outage runbook). Do not run it.
