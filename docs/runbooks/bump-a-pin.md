# Runbook: updating a pinned action, base image or tool

Pins are only safe if they are refreshed. Dependabot opens the pull requests; this is what to check before merging one.

**An action** (`uses: owner/action@<sha> # vX.Y.Z`): read the release notes, confirm the SHA belongs to that tag
(`gh api repos/owner/action/git/ref/tags/vX.Y.Z`; if the object type is `tag`, follow it to the commit), merge when CI is green.

**The base image** (`FROM python:3.12-slim@sha256:...`): `docker pull python:3.12-slim`, copy the new digest
(`docker buildx imagetools inspect python:3.12-slim`), run `make image-gates`. A new digest usually clears CVEs; a failing scan means
the new base brought a new one: wait for the next digest or record an exception with an expiry (ADR 0003).

**A tool container** (`tools.env`): pull the new tag, copy the digest, run `make gates` and `make prove` (the second proves the new
version still catches every defect), then commit.

**Python dependencies**: regenerate `app/requirements.txt` (the command is in its header) so transitive packages stay pinned.
