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
