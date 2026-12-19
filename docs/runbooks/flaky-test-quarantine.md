# Runbook: a test is flaky

1. Do not re-run the pipeline until it goes green. Decide: fix it today, or quarantine it.
2. To quarantine, in the same pull request:
   - add `@pytest.mark.quarantine` to the test;
   - add an entry to `app/quarantine.yml` with `test`, `owner`, `reason`, `added` and `expires` (two to four weeks out);
   - open an issue for the real fix.
3. The gating run now excludes it; the `quarantine` job keeps running it and never fails the pipeline.
4. When `expires` passes, the `lint and policy` job fails with `EXPIRED <test>`. Fix the test and remove the marker and the entry,
   or delete the test. Extending the date needs a reviewer to agree, which is the point.
5. Check the policy locally: `./scripts/gates.sh quarantine`.
