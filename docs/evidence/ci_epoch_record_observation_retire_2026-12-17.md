# CI generation record: automatic manifest observer retirement (2026-12-17)

## Ultimate Purpose

Recover hosted CI capacity spent on automatic advisory observation without weakening mandatory merge enforcement or treating independent diagnostic evidence as a required verdict.

## Terminal Outcome

Canonical main runs the independent B-on-H diagnostic only on an explicit main dispatch, a subsequent normal PR lands through the unchanged merge queue with all seven correctly sourced checks, and neither its PR nor its merge-group event allocates an observer run or job.

## In Scope

Retire this observer's automatic PR and merge-group events and its ADR-0033 promotion streak. Preserve the B-built diagnostic on demand, stop the delegated live streak report, and re-freeze the observer path in the implementation merge. Use the GitHub-hosted runner and a separate, secretless environment restricted to the main branch for the manual job.

## Explicitly Out of Scope

Do not change the gate, required workflow DAG, rulesets, queue settings, required check identities, TrustedWriterSet, executor pins, App manifest, execution epoch, cache keys, other diagnostic jobs, or existing issues. Do not count a manual observation as admission or promotion evidence. Do not erase historical artifacts or change their retention.

## Authority and freeze

The Owner authorized this scoped cutover in session. GitHub owns runs, check conclusions, rules and merge. The independent App (5795152) publishes `admission-check`; Actions (15368) publishes the other six required contexts. The dispatch reads a fixed base from GitHub's run identity, uses Git objects for the candidate, invokes a base-built diagnostic judge, and publishes the diagnostic as a repository-readable Actions artifact for 30 days. There is no output edge from that diagnostic into admission. The maintainer uses native Git and GitHub CLI to submit checks and enter the existing queue; neither local tests nor the diagnostic have merge authority.

The pre-change commit is `0a8f28e12dcf4eba2b2de3bb73156a83a2ec562c`. Annotated tag `ci-frozen-2026-12-17-observer-retire-pre` was read back with tag object `e6b005ec5f060a476ec30c439e4a0a2a9253a3de` and that peeled target. The full commit ID is authoritative. The observer blob is `60451149501e8f700dab9d36a36441bbb71f28a8`; the judge source blob is `5a1db7c4f0d42d16c055ef4b77dc1a90391bf63b`. The App manifest blob is `aa3a226ad1cf837f7b662896a7661c04aaf3fa40`; the writer-set, executor-authority and epoch manifest blobs are `9ab25882cb41b1fc2e099a984de1b4bc23bba711`, `db0c09c265a47633ce6c6cb2fcbc3e346f2ed2ce` and `68606af5209e0f4e4932e3cda79601eab0bac77a` respectively.

Rulesets `27097366` and `27525972` were active with no bypass actors. The queue uses ALLGREEN and MERGE, builds and merges one entry at a time, and waits at most 120 minutes for checks. Required contexts: `admission-check` from 5795152; `bsec-integrity`, `generation-acceptance`, `axiom-operational-slice`, `publication-integrity`, `readiness-verdict`, and `verify-trusted-writer-set` from 15368.

## Baseline and tombstone

The original `observe` job compiled the judge from B and parsed H. The mandatory `static-gates` job compiles the same gate from the candidate tree and remains a prerequisite of `readiness-verdict`. These observations are not interchangeable. The cutover intentionally stops collecting the independent signal on every candidate; it does not remove mandatory enforcement or promote the manual signal.

For workflow `415675138`, the inclusive UTC window from 2026-12-14T20:30:53Z to 2026-12-16T18:04:58Z contained 43 pull-request and 31 merge-group attempts. Each had one assigned `observe` job; none was skipped, retried, or cancelled. Attempt-job timestamps sum to 3,060 seconds on PRs and 2,255 seconds on merge groups, or 5,315 assigned runner-seconds. The separate workflow elapsed sum is 5,625 seconds. Neither number is billed time or a prediction of merge latency. In one pre-change group the observer overlapped a peak of 20 jobs; other jobs can use a released slot, so a measured peak below 20 is not an acceptance condition.

The retained sample is [run 49865008444, attempt 1](https://github.com/Archright/Axiom/actions/runs/49865008444), artifact `17032280466`. The `payload.json` bytes have SHA-256 `b5db40b68971cafcc1c7d7dc6013f331e0cc81e27d0bed9cfa0da66b09d2d8b5`. This is historical evidence, not a promotion case.

```json
{"schemaVersion":1,"event":"merge_group","B":"34951a24b257d683a5aad0c86ddcc4d80b9fdda8","H":"0a8f28e12dcf4eba2b2de3bb73156a83a2ec562c","verdict":"PASS","violations":[],"judgmentKey":"manifest-consistency|34951a24b257d683a5aad0c86ddcc4d80b9fdda8|0a8f28e12dcf4eba2b2de3bb73156a83a2ec562c","fault_cause":"","gateSourceBlobOid":"5a1db7c4f0d42d16c055ef4b77dc1a90391bf63b","workflowBlobAtH":"60451149501e8f700dab9d36a36441bbb71f28a8","workflowBlobAtB":"60451149501e8f700dab9d36a36441bbb71f28a8","identityOk":true,"aCacheHit":"true","rc":0,"runAttempt":1}
```

## Transition and rollback

The preparatory policy change authorizes only the existing observer path under base policy. It has no execution effect. The implementation merges the dispatch-only workflow and re-freezes the exact path in the same landing. If the body cannot land, close the temporary exception with a policy-only amendment that increases the version. After re-freeze, first open the exact path with a newer narrow policy amendment, then restore the frozen bytes and close the exception together. Both operations use the normal queue. Remove the dedicated manual environment, if appropriate, only after no live workflow depends on it.

## Landings and manual production observation

[Policy PR 1311](https://github.com/Archright/Axiom/pull/1311) landed at `65470620819817983a2c89faf1674571872400e1`. [Implementation PR 1312](https://github.com/Archright/Axiom/pull/1312) landed at `904bcd3ce6fdc9631336882562bd900679b7b305` with tree `86dc168a3fb5168d35ceedaafce2b95396b50f44`. GitHub recorded a native merge for each. Both the PR and merge-group attempts passed all seven required checks from the expected App IDs. The logs show the [required manifest gate executing on the implementation merge group](https://github.com/Archright/Axiom/actions/runs/49973161601/job/154036089269). The temporary v119 exception is absent in v120.

The [production dispatch](https://github.com/Archright/Axiom/actions/runs/49974556738) ran on `refs/heads/main`, attempt 1, with implementation merge `904bcd3ce6fdc9631336882562bd900679b7b305` as B and frozen commit `0a8f28e12dcf4eba2b2de3bb73156a83a2ec562c` as H. The [assigned job](https://github.com/Archright/Axiom/actions/runs/49974556738/job/154040697768) ran for 88 seconds and returned `PASS`, exit 0, no violations, and `promotionEligible: false`. This is on-demand work, not an automatic-run saving.

The downloaded artifact `17080016784` contained one file, `payload.json`. We verified the archive against GitHub's SHA-256 `011f5bb2cf38c607aa713568f34e13d9b0a5424da0474cbea68252d167770321`; the payload itself hashed to `06962e7991d9561e99e8fd074277b8b4352f5fcbbf396cf384a4fcf309905462`. The payload's B and H trees matched Git: `86dc168a3fb5168d35ceedaafce2b95396b50f44` and `f0a50c2c4d703e4c07a353ca32c038a594763f25`. Its workflow blob `5b066e50bfc19792c2d74cd1dd3e340b393173e2` and gate source blob `5a1db7c4f0d42d16c055ef4b77dc1a90391bf63b` matched the corresponding paths at B. The environment readback allowed exactly the branch `main`, no tags, no administrator bypass and no secrets. It protects this diagnostic job; it does not prohibit the platform from receiving dispatch requests for other refs.

In the implementation PR and merge group, native event records exist but automatic observer runs, jobs, checks and artifacts were all absent. The merge group still peaked at 20 assigned jobs, just as the policy predecessor did. The observer's slot was not occupied by the observer; this does not imply a lower overall peak or a faster merge. The documentation-only PR recording this observation is a subsequent normal queue witness: its own PR, group and landing must be read back separately, not inferred from this text.

## Completion Evidence

| Command or query | Acceptance predicate |
|---|---|
| Base-built `surface_guard --policy <base> --head-policy <head> --diff <name-status>` | Both intended policy transitions pass with the policy amendment recorded; a body change against the original or re-frozen policy is forbidden. |
| `make check-workflow-shell-syntax` and the pinned observer verdict controls | Workflow syntax passes. The isolated judge yields the expected verdict and exit tuple; invalid inputs cannot emit a pass. |
| `gh pr view <pr> --json state,mergeCommit` and `gh api repos/Archright/Axiom/branches/main` | Both cutover changes pass and merge through the native queue; the implementation is in canonical main. |
| `gh workflow run observation.yml --ref main -f candidate_sha=<full-commit>` and run/attempt artifact readback | The manual job executes on main; its payload binds the event base, candidate and workflow revision; no merge result is written. |
| `gh api repos/Archright/Axiom/actions/workflows/415675138/runs` filtered by event and SHA, plus Actions jobs and commit check runs | For a confirmed post-cut PR and merge group, required checks actually execute and the PR lands. There is no automatic observer run or assigned job. Compare assigned seconds, not workflow elapsed. |
| `gh api repos/Archright/Axiom/rules/branches/main` and both rule lookups; `git diff` of authority bindings | The seven required context and source pairs, rules, queue, pins and manifest are identical; the required manifest check is still exercised. |

Reference: [GitHub dispatch events](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#workflow_dispatch), [environment branch rules](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments#deployment-branches-and-tags), [merge queues](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue), and [attempt jobs](https://docs.github.com/en/rest/actions/workflow-jobs#list-jobs-for-a-workflow-run-attempt).
