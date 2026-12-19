# ADR 0003: What blocks a merge, and how exceptions work

## Status
Accepted

## Decisions
| Gate | Blocks on | Why this threshold |
|---|---|---|
| ruff, hadolint | any finding at warning or above | cheap, deterministic, no judgement needed |
| tests | any failure, coverage under 80% | the contract |
| bandit (SAST) | medium severity and above | low-severity noise teaches people to ignore the gate |
| gitleaks | any secret in the full git history | a secret in history is already leaked, deleting the file does not undo it |
| trivy dependencies and image | HIGH or CRITICAL **with a fix available** | you cannot act on a CVE with no fix; they are visible in the report but do not block |
| trivy Dockerfile config | HIGH or CRITICAL | for example running as root |
| pin check | any action not on a 40-character SHA, any base image without a digest | a movable reference can change under you |
| quarantine policy | an unregistered or expired quarantined test | quarantine must not become a graveyard |

## Flaky tests
A test known to be unreliable is marked `@pytest.mark.quarantine`, registered in `app/quarantine.yml` with an owner, a reason and an
expiry date, and excluded from the gating run. The `quarantine` job still runs them every time (it cannot fail the pipeline), so the
failure rate stays visible. When the date passes, the pipeline fails until someone fixes the test or deletes it.

## Exceptions for vulnerabilities
Accepted-risk CVEs go in `.trivyignore.yaml`, which Trivy supports with a per-entry `expired_at` date and statement. The gate script
passes the file when it exists. No exception is currently needed, so the file is absent. An exception without an expiry date is not allowed.

## What the first run found
The image scan of the first version failed twice, correctly:
1. a transitive dependency (`starlette`) with three HIGH CVEs, invisible to the dependency scan because `requirements.txt` only listed
   direct dependencies. Fix: a fully pinned lock of direct and transitive dependencies.
2. HIGH CVEs in Debian packages of the base image, because the digest pin had gone stale. Fix: a newer digest. This is the cost of
   digest pinning: it needs a refresh process (Dependabot, weekly) or it quietly freezes you on an old, vulnerable base.
