# PR gateway rollout evidence for issue #1244

This record covers the x64 preflight amendment to [ADR-0032](../adr/0032-admission-venue-split.md).
The gateway changed where ARM runtime tests run, while the existing required
checks and the independent verifier kept the same authority. The approved
source was staged before the caller and its evidence contract were activated
together through the normal queue. No direct merge or rule bypass was used.

## Live results

| Observation | Evidence |
|---|---|
| Pre-cutover reference | `ci-frozen-pr-gateway-1244` resolves locally to `ae08ea5a880e243e409da6740816f91572cd9ebf`. The previous caller pin is `08939ba9470d016f8033a34b2bc9e9245928df96`. |
| Source activated | The caller used immutable reusable source `97cce756ed2d96e8a5b7332dec2b76ac2fcb925d`. |
| Activation preflight | [Run 49216604367, attempt 1](https://github.com/Archright/Axiom/actions/runs/49216604367) resolved the configured source. Its head was `58f9bea2d1efe8c1878c12aa84ad5bcbfed13475`, and the x64 job actually compiled the synthetic candidate `c633cc4e684f2069332d5e0d701439162746f597`. The compile ran after verified bootstrap supply reuse. The workload was `selected:EMPTY`; 13 jobs ran. |
| App and required checks | App `5795152` check [151408385804](https://github.com/Archright/Axiom/runs/151408385804) succeeded on the PR head. All seven expected producer and context pairs succeeded. Readiness was last at 05:11:22 UTC, 463 seconds after the PR admission run was created. |
| Normal admission | [Run 49217643806, attempt 1](https://github.com/Archright/Axiom/actions/runs/49217643806) and App check [151411682900](https://github.com/Archright/Axiom/runs/151411682900) succeeded on queue candidate `e0742dd13eeadd2048f3c04bd10c7a7c7d4e207b`. The existing B2 check verified the exact empty-scope execution set, and the App recorded one ledger entry bound to the base and head. |
| GitHub merge | [PR #1245](https://github.com/Archright/Axiom/pull/1245) entered the queue at 05:12:08 UTC and merged at 05:18:39 UTC on 2026-12-14. The queue reported removal reason `merged`, and the native merge commit equals the queue candidate above. Queue dwell was 391 seconds for this cycle. |
| Main product execution | [Run 49218430175, attempt 1](https://github.com/Archright/Axiom/actions/runs/49218430175) completed successfully on the actual merge SHA. The product proved `normalizeMaxWorkers` and replayed its same certificate through Lean: `lean=re-executed`, `z3=unsat`, `leanchecker=passed`. |
| Full ARM dispatch | The existing `force_full=true` [run 49223651118](https://github.com/Archright/Axiom/actions/runs/49223651118) used the merged tree. The ARM build, all eight shards, and runtime identity passed. This was a dispatch, not a release and not a queue landing. |

The actual rulesets were `27097366` and `27525972`, both active and without
bypass actors. The required checks, App integration, existing release workflow,
trusted writer protections, and production epoch pin were still in place.
The main rollout selected an empty ARM scope, so it does not attest to a
successful ARM-selected queue attempt.

### Main artifact integrity

Artifact [16719912947](https://github.com/Archright/Axiom/actions/runs/49218430175/artifacts/16719912947)
was uploaded by the successful main build/proof job. The manifest hash matched
`logs/run-manifest.sha256`. The binary and certificate bytes matched their
digests in the manifest, and the manifest identified the actual merge commit.
The certificate alias matched the identity of the certificate used for replay.
The proof, kernel replay, and report exits were zero; the target was `FRESH`
and `SATISFIED`, with both report verdicts `PASS`.

| Evidence bytes | SHA-256 |
|---|---|
| `logs/run-manifest.json` | `c13bba14e717122a4be8c9c2e4e6063130a229ae8b96e1d241ef46acb32f9ca8` |
| `bin/ax` | `0ee39a4cdfee9e457da30a2ef2a79fae4fa9addd23fc7d2aa6a00d67e0d23a08` |
| `logs/e2e_certificate.json` | `f41e190b267f63828c7aab9a27bbb0a9322a4ecfa0ef1a2c836c2daeb98c0d6a` |

## Failure controls

The local x64 compile control used the merged tree with Nim 2.2.10. In an
isolated checkout, `make -f ci/checker.mk ci-compile-ax` built the original CLI.
The same command returned 2 after an ordinary Nim type mismatch was added to
the CLI entry point, with the compiler reporting the mismatch and no new binary
produced. This is compiler evidence, not a hosted negative App check. A separate
attempt to commit the broken source was stopped by the local commit gate before
the CLI compile, and no broken branch was sent to GitHub.

[PR #1247](https://github.com/Archright/Axiom/pull/1247) carried only a failing
runtime assertion in the existing LG-013 gateway test. Its [PR execution](https://github.com/Archright/Axiom/actions/runs/49227208293)
selected ARM scope `ALL`, ran a real x64 compile, and passed the seven existing
required checks. It ran 13 admission jobs and none of the ARM jobs. Its
synthetic candidate and queue candidate both had tree
`39dd2a2af4fa5a3156e33485daf4d6d48cd97fe4`.

The [actual queue run](https://github.com/Archright/Axiom/actions/runs/49229336321)
for `d514770a4bb146939b10d5748f368fc409a1dd60` compiled ARM successfully and
started all eight shards. [Shard 2](https://github.com/Archright/Axiom/actions/runs/49229336321/job/151452010035)
reported `ir_to_smt_feature_test [run exit=1]`; this was a runtime comparison
failure, not a compile error. App check [151449295364](https://github.com/Archright/Axiom/runs/151449295364)
returned failure on that queue commit. At 06:54:52 UTC on 2026-12-14, GitHub
removed the entry with reason `failed_checks`. The PR was closed without
merging, and its remote branch was deleted. The `main` ref was still the
activation merge commit at that check.

## Measurement status

The five prior ARM-selected PR attempts were `49057982453`, `49055867992`,
`49053637135`, `49051350298`, and `49028134382`, including two failures. Each
ran 24 admission jobs. Their median was 1,569 runner-seconds and 577 seconds
from PR run creation to the last required check. Both activation PR attempts
had empty gateway scope; the first was blocked by the unchanged publication
check. The intentionally failing test candidate is a control. These are not a matched post-cutover
cohort. Keep issue #1244 open until comparable normal runs provide enough data
for the performance decision. PR response time, queue dwell, and ejection
rate must remain separate measurements. No SLO or queue speedup is claimed.
The evidence PR also tightens the existing gateway assertion to the exact
64-bit SMT-LIB2 sort already specified by `ir_to_smt.feature`. Its local gateway
test passed; record the actual queue result separately from this document.

## Reproduction

```bash
R=Archright/Axiom
M=e0742dd13eeadd2048f3c04bd10c7a7c7d4e207b
gh pr view 1245 -R "$R" --json state,mergedAt,mergeCommit
gh api "repos/$R/actions/runs/49217643806/attempts/1/jobs"
gh api "repos/$R/commits/$M/check-runs?filter=all&per_page=100"
gh run view 49218430175 -R "$R" --job 151414199083 --log
gh run download 49218430175 -R "$R" --name axiom-operational-slice-evidence
gh run view 49229336321 -R "$R" --job 151452010035 --log
gh pr view 1247 -R "$R" --json state,mergedAt,mergeCommit
```

## Hosted x64 compile-failure control (2026-12-15)

**Goal.** Close the observation gap recorded in Failure controls above: a
hosted x64 compile failure had never been observed because the local commit
gate blocked broken source before it reached GitHub. This control deliberately
pushes a broken candidate so the hosted PR venue itself is measured, with no
product, authority, ruleset, or queue-setting change.

**Procedure.** The throwaway branch `tmp/1244-x64-compile-failure-control` was
based on `origin/main` at `50f903fbe4feda70b9c2a6167a49d8dd38df3d8e`. Exactly
one line was added inside `runMain` in `src/cli/main.nim`:

`let controlMismatch: int = "x64 compile control"`

The commit was `2c17839978c10e88d9a71d3f3127535efd4a06e8` and was pushed on
2026-12-14 at 17:04:38 UTC as draft [PR #1264](https://github.com/Archright/Axiom/pull/1264).
This is intentional: the repository pre-commit gates are not installed in the
WSL worktree used for the control (repo-local `core.hooksPath` is unset), so
the earlier local block did not apply and the broken source could be pushed.
The hosted run itself confirmed the same condition, printing
`WARNING: Git hooks not installed (repo-local core.hooksPath is unset` during
the build. The draft PR received pull_request runs immediately; no
ready-for-review conversion was needed.

**Observations.**

| Observation | Evidence |
|---|---|
| Draft PR | [PR #1264](https://github.com/Archright/Axiom/pull/1264) was opened as draft at 17:05:02 UTC, head `2c17839978c10e88d9a71d3f3127535efd4a06e8`. |
| Admission run | [Run 49343104742, attempt 1](https://github.com/Archright/Axiom/actions/runs/49343104742) was event `pull_request`, created and started at 17:05:08 UTC, concluded failure at 17:08:52 UTC. |
| Failing job and step | Job 151844506688 `gateway / ci-bootstrap` failed (17:06:26 to 17:07:42 UTC) at step 8, `Compile bootstrap artifacts (gate_hook, precompile_gates, ax, install_ax_cas)`. |
| Compiler error | `src/cli/main.nim(85, 30) Error: type mismatch: got 'string' for '"x64 compile control"' but expected 'int'` followed by `make: *** [ci/checker.mk:654: ci-compile-ax] Error 1` and exit code 2. |
| Second failing workflow | [Run 49343104554](https://github.com/Archright/Axiom/actions/runs/49343104554) (axiom-operational-slice) concluded failure at 17:07:16 UTC; job 151843528621 step 6 `Build the release verifier (ci-compile authority)` failed, and job 151843529470 static-gates failed at the same step. |
| Downstream readiness | readiness-payload job 151844630574 failed at step 4 (evidence restore), and readiness-verdict job 151845128531 failed at step 2 (dependency verdict). |
| Required contexts | admission-check: failure. axiom-operational-slice: failure. readiness-verdict: failure. bsec-integrity: success. generation-acceptance: success. publication-integrity: success. verify-trusted-writer-set: success. See the per-context table below for check ids. |
| Merge state | `mergeStateStatus` was `BLOCKED` with `mergeable` MERGEABLE on the draft head. |
| Queue enqueue | One GraphQL `enqueuePullRequest` attempt at 17:10:07 UTC returned type `UNPROCESSABLE` with message `Pull request is in draft and Pull request 3 of 7 required status checks are failing. Required status check "admission-check" is failing.` No retry was made. |
| Timing summary | PR creation to failing x64 job completion was 160 seconds. PR creation to admission-gate conclusion was 230 seconds; measured from the run creation at 17:05:08 UTC it was 224 seconds. The App admission check finished at 17:08:58 UTC. |

The same check-runs readback gives the producer identity of every required context on the PR head. Each line below names one context, what it reported, which app produced it, and the check run id.

- The admission-check context concluded failure from two producers at once: the independent verifier app with id 5795152 produced check 151843555267, and the Actions verdict leg produced check 151846354237.
- The bsec-integrity context concluded success from the Actions app at check 151843529145.
- The generation-acceptance context concluded success from the Actions app at check 151843527338.
- The axiom-operational-slice context concluded failure from the Actions app at check 151843528621.
- The publication-integrity context concluded success from the Actions app at check 151843940296.
- The readiness-verdict context concluded failure from the Actions app at check 151845128531.
- The verify-trusted-writer-set context concluded success from the Actions app at check 151843528328.

**Cleanup.** PR #1264 was closed without merge at 17:10:40 UTC (mergedAt is
null), and the remote branch `tmp/1244-x64-compile-failure-control` was deleted.
`origin/main` was `50f903fbe4feda70b9c2a6167a49d8dd38df3d8e` before the control
and was the same value after cleanup. The rulesets, the seven required
contexts, the App integration, and the queue settings were not modified.

**Interpretation.** The hosted x64 compile failure was observed, and it
propagated to three of the seven required contexts: `admission-check` (both the
independent App producer and the Actions verdict leg), `axiom-operational-slice`
and `readiness-verdict`. The PR was `BLOCKED`, and the queue enqueue was
rejected with an UNPROCESSABLE response before any merge-group run could exist.
The observation gap recorded in Failure controls is closed by this control, and
the negative path is now measured end to end at the PR venue. This control does
not attempt to measure the merge-group venue for a failing candidate, because
the queue admitted nothing; that venue remains measured only by the PR #1247
runtime failure and its ejection.

**Reproduction.**

```bash
R=Archright/Axiom
gh pr view 1264 -R "$R" --json state,closedAt,mergedAt
gh run view 49343104742 -R "$R" --json status,conclusion,jobs
gh run view 49343104742 -R "$R" --job 151844506688 --log
gh api "repos/$R/commits/2c17839978c10e88d9a71d3f3127535efd4a06e8/check-runs?filter=all&per_page=100"
```
