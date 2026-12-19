# ADR 0001: One reusable workflow, versioned by commit SHA

## Status
Accepted

## Context
Forty repositories each carrying a 300-line copy of the same pipeline means forty places to patch when a tool changes or a
vulnerability appears in an action, and forty slightly different pipelines in practice.

## Decision
The pipeline is one reusable workflow (`.github/workflows/reusable-ci.yml`, `on: workflow_call`). An application repository
contains a short caller (`ci.yml`, about 25 lines): it passes the image name and chooses whether to publish.

- **Versioning.** Consumers reference the workflow by commit SHA, and pass the same SHA as `pipeline-ref` so the helper scripts
  and `tools.env` come from the same commit. A reusable workflow cannot read its own repository's files, so the pipeline checks
  itself out (second `actions/checkout` into `.pipeline/`). Pinning both to one SHA means a consumer never runs a mixed version.
- **One implementation of every gate.** Workflows only call `scripts/gates.sh <gate>`. The same script runs on a laptop
  (`make gates`), so a failing gate can be reproduced and debugged locally.
- **Tools are pinned containers** (`tools.env`, by digest), not installed from the internet on each run.
- **Pull requests never publish.** `publish` is true only for a push to `main`.

## How this scales to 40 repositories
1. Each consumer has Dependabot for `github-actions`; a new pipeline release arrives as a PR that updates the SHA in one file.
2. Roll out a new pipeline version to two or three canary repositories first, then the rest.
3. Breaking changes use a new major tag; the SHA pin keeps old consumers on the old behaviour until they choose to move.
4. An organisation ruleset can require this workflow on protected branches so a repository cannot quietly drop it.
5. Exceptions (an ignored CVE, a quarantined test) are data with an owner and an expiry date, not a code change to the pipeline.
6. Pipeline duration is measured on every run (the `duration` job) so a slow tool is noticed before 40 teams complain.

## Consequences
- The called workflow runs with the permissions the caller grants, so the caller must list `packages: write` and `id-token: write`
  even though only one job uses them. Inside the workflow every job declares its own minimal permissions.
- Updating a shared workflow touches every consumer, which is the point and the risk: changes need review (CODEOWNERS) and a canary.
- This demo keeps the pipeline and the sample app in one repository, so the caller references the workflow by path (`./`). The
  cross-repository form is shown in the comment at the top of `ci.yml`; it was not exercised here.
