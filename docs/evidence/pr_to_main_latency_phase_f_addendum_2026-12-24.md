# PR to main latency: Phase F addendum and follow-up measurements

Date: 2026-12-24 (UTC). Repository: Archright/Axiom. All numbers are taken from
GitHub Actions run, job and check-run records and pull request events (REST API),
not estimates. This record closes the Phase F open item (no merge_group run had
been created after the six-context ruleset PUT at the time of the Phase F record)
and measures three follow-up optimization changes: PR #1528 (docs/spec scoped
func-first fallback), PR #1529 (G7-full as a verify-contract fan-out lane) and
PR #1532 (CI gateway-binaries hermetic prebuild skip).

## 1. Six-context merge_group measurements after the PUT

Ruleset 27097366 was updated to six required contexts at 2026-12-23T21:23:16Z
(see the Phase F record). The four merge groups below are the first four merges
after that PUT. Every one produced exactly the six required contexts and all six
succeeded: admission-check from app 5795152 and from app 15368, plus
bsec-integrity, generation-acceptance, publication-integrity, readiness-verdict
and verify-trusted-writer-set from app 15368.

- PR #1526 (merge commit ff43bb5eb) was queued, got merge group created at
  22:51:27Z and merged at 23:02:32Z for a wall of 665 s (11m05s). The last
  required context was readiness-verdict at 23:02:05Z, 27 s before the merge,
  with the admission-check check-run from app 5795152 already green at 23:00:13Z.
  The admission-gate run 51457411549 finished at 23:00:08Z (521 s): closure
  deriver 29 s, gateway select 27 s, ci-bootstrap 50 s, candidate-build-arm
  278 s, shards max 76 s, identity gate 40 s, proof reconcile 33 s, mint publish
  21 s and the final admission-check 3 s. The func-first-oracle job ran 629 s
  (22:51:30Z to 23:01:59Z) in full-fallback mode triggered by
  non-compile-input-change:docs/spec/ci_admission_budget_contract.md, and it was
  the last required finisher. The AOS producer took 282 s and readiness-payload
  took 80 s.
- PR #1527 (merge commit b9d652856) got merge group created at 23:04:39Z and
  merged at 23:14:38Z for a wall of 599 s (9m59s). The last required context was
  admission-check from app 5795152 at 23:14:14Z, 24 s before the merge, while
  readiness-verdict had passed at 23:11:33Z. The admission-gate run 51459665371
  took 571 s: closure deriver 25 s, gateway select 32 s, ci-bootstrap 73 s,
  candidate-build-arm 293 s, shards max 78 s, identity gate 47 s, proof reconcile
  55 s, mint publish 26 s and the final admission-check 3 s. The
  func-first-oracle job was scoped and took 72 s. The AOS producer took 282 s
  (verify-contract 186 s before the fan-out change) and readiness-payload took
  104 s.
- PR #1528 (merge commit e553af494) got merge group created at 23:58:19Z and
  merged at 00:08:49Z for a wall of 630 s (10m30s). The func-first-oracle job ran
  603 s (23:58:22Z to 00:08:25Z) in full-fallback mode because the candidate
  changed the judge source tools/ci/func_first_gate.nim. The admission-gate run
  51468468889 took 341 s; its gateway jobs were skipped because the selector
  returned a recorded empty scope (gateway-empty-scope-na artifact) for the
  tools/ci and tests/unit change set. The AOS producer took 217 s,
  readiness-payload took 89 s and readiness-verdict completed at 00:08:36Z, 13 s
  before the merge.
- PR #1529 (merge commit 37d9a16e3) got merge group created at 00:18:25Z and
  merged at 00:35:56Z for a wall of 1051 s (17m31s). The func-first-oracle job
  ran 1015 s (00:18:28Z to 00:35:23Z) in full-fallback mode triggered by
  global-config-or-gate-change:.github/workflows/axiom-operational-slice.yml.
  The admission-gate run 51471700152 took 465 s: closure deriver 26 s, gateway
  select 31 s, ci-bootstrap 55 s, candidate-build-arm 209 s, shards max 83 s,
  identity gate 44 s, proof reconcile 40 s, mint publish 25 s and the final
  admission-check 3 s. The AOS producer took 213 s, readiness-payload took 102 s
  and readiness-verdict completed at 00:35:30Z, 26 s before the merge.

The six-context enforcement therefore behaves as the Phase F guard predicted:
readiness-verdict carries the producer result through needs and the positive
equality assertion, and every merge group above passed all six contexts. The
last required finisher was readiness-verdict on PR #1526, PR #1528 and PR #1529,
driven by the full-fallback oracle, and admission-check from the admission-gate
chain on PR #1527.

## 2. PR #1528: narrowed docs/spec fallback

PR #1528 (head f345350ec) narrowed the scoped func-first fallback for docs/spec
markdown files. Only docs/spec markdown files that are neither pinned compile
inputs nor named in the code text of any scanned module stay scoped; non-markdown
docs/spec inputs and referenced documents still fall back to the full-tree scan.
During the audit docs/spec/solver_infrastructure_spec.md was added to the pinned
exact list because the verifySpecification macro in
src/verification/fixedpoint_engine.nim reads it at compile time. The unit test
tests/unit/func_first_gate_test.nim covers the new guard.

Measured on its own runs: the PR head commit was pushed at 23:42:45Z and the
required checks went green at 23:57:48Z (903 s, 15m03s), with func-first-oracle
at 843 s in full-fallback because the judge source changed; the AOS producer took
239 s and readiness-payload 86 s. Its merge group is the 630 s run listed above.
The narrowed rule applies to later docs/spec-only candidates: the scoped oracle
baseline measured on PR #1527 is about 71 s, so such a candidate avoids roughly
9 to 16 minutes of full-tree scan.

## 3. PR #1529: G7-full as a verify-contract fan-out lane

PR #1529 (head cba266213) moved verify-contract-release-e2e-full into the
parallel fan-out of make verify-contract as the fourth lane (g2, g6g4, g1, g7).
The lane runs with AXIOM_VERIFY_CONTRACT_FANOUT=1 like the g2 and g6g4 lanes, and
verify-contract-release-e2e-consume still runs only after every lane status file
reads zero, so the prove still runs once per CI run and consumes the sealed
evidence from the same checkout.

The measurements below were taken on the PR #1529 runs.

- Pull request run 51469627051: the verify-contract step took 97 s (prebuild
  11 s, then lanes g2 86 s, g6g4 84 s, g1 84 s and g7 75 s, then consume under
  1 s). The pre-change pull request run 51466143594 for PR #1528 took 143 s for
  the same step.
- Merge group run 51471699629: verify-contract took 121 s (prebuild 14 s, then
  lanes g2 106 s, g6g4 101 s, g1 101 s and g7 85 s). The merge group run
  51459665078 for PR #1527 took 187 s (prebuild 17 s, lanes g2 108 s, g6g4
  104 s, g1 88 s, then G7-full 60 s serially).
- The AOS producer job took 213 s in merge group run 51471699629 against 282 s
  in merge group run 51459665078.

The pull request head also rotated the Makefile recipe hash, so its B-layer entry
was a miss and the producer paid a cold make ci-compile of 99 s (00:06:15Z to
00:07:54Z) before verify-contract. The producer tail after verify-contract was
28 s (determinism ratchet 15 s, fresh prove assertion 4 s, PR-E2 8 s).

## 4. Remaining latency gaps

- The full-fallback func-first oracle still ranges from 549 s to 1015 s across
  runs and was the merge-group last finisher on three of the four merge groups
  in this record. Narrowing helps only candidates whose changed files are not
  global compile inputs or gate files.
- The admission-gate chain is 341 s to 571 s when it runs. candidate-build-arm is
  209 s to 293 s of that chain (arm64 cold compile; the arm64 A-layer and B-layer
  cache entries are not published on this path), and the whole chain lives in
  reusable workflows pinned by commit SHA in admission-gate-v2.yml
  (runner-pool-acceptance.yml at af207fce, admission-check.yml at 3c3093d8,
  certificate-mint.yml at dfa44ff9). Shortening it needs a change to the pinned
  source plus a caller pin rotation.
- Pull request green for a non-fallback candidate is led by the AOS producer
  (about 190 s to 240 s without a cold compile, 281 s with one), followed by
  readiness-payload (71 s to 104 s) and readiness-verdict (4 s to 8 s).
  readiness-payload setup alone takes 24 s to 43 s, dominated by the A-layer
  restore that the readiness E2E still needs (nim and elan).
- The producer tail inside the AOS job is 28 s to 33 s: determinism ratchet
  15 s to 19 s, fresh prove assertion 4 s to 6 s and PR-E2 8 s to 12 s. The
  Phase F record noted that a separate lane did not win (PR #1525); parallelizing
  these three steps inside the producer job is the next unstarted follow-up.

## 5. PR #1532: skipping the CI hermetic prebuild inside gateway-binaries

PR #1532 (head 2a77d23d5, merge d5bb0a3c3, merged at 01:47:55Z) changed only
the root Makefile. Under `ifeq ($(IS_CI),true)` it sets a target-specific
`export AXIOM_HERMETIC_BUILDING := 1` for gateway-binaries and adds the
fail-closed prerequisite ci-gateway-hermetic-precondition, which asserts a
64-hex VerifierBuildId in src/generated/build_env.nim before any compile. The
only CI caller of `make gateway-binaries` is the candidate-build-arm job of the
pinned runner-pool-acceptance workflow, and that step runs `make ci-compile -j4`
immediately before, which executes ci-compile-hermetic-measure and materializes
build_env.nim. Local and non-CI invocations keep the full hermetic pre-build
hook. Because Makefile is a ScopedFallbackExact input and is part of the
B-layer recipe hash, the PR's own runs paid the full-fallback oracle and a cold
B-layer build as expected.

Measured on its own runs:

- Pull request run 51481236665: func-first-oracle ran 756 s (01:19:05Z to
  01:31:41Z, fallback reason global-config-or-gate-change:Makefile). The commit
  2a77d23d5 was created at 01:18:16Z and the required checks went green at
  01:31:54Z (818 s, 13m38s). The AOS producer took 299 s, including a cold
  make ci-compile of 102 s from the rotated recipe hash; verify-contract took
  100 s (artifacts prebuild 11 s, lanes g2 88 s, g6g4 85 s, g1 84 s, g7 77 s,
  consume under 1 s); determinism 15 s, fresh prove 4 s and PR-E2 8 s.
  readiness-payload took 101 s and readiness-verdict completed at 01:31:54Z.
  The admission-gate run 51481237102 completed at 01:23:46Z (283 s).
- Merge group admission-gate run 51483344160 and AOS run 51483343739: the merge
  commit d5bb0a3c3 was created in the queue at 01:32:44Z, 18 s after enqueue at
  01:32:26Z, and merged at 01:47:55Z for a wall of 911 s (15m11s). The
  full-fallback func-first-oracle took 877 s (01:32:46Z to 01:47:23Z) and was
  the last required finisher (readiness-verdict at 01:47:31Z). The
  admission-gate run completed at 01:41:12Z (508 s): closure deriver 24 s,
  gateway select 35 s, ci-bootstrap 49 s, candidate-build-arm 251 s, shards max
  84 s, proof reconcile 53 s, identity gate 63 s, mint publish 23 s and the
  final admission-check 4 s. The AOS producer took 174 s and readiness-payload
  77 s.

The arm candidate build phase comparison below comes from the candidate-build-arm job logs:

- Baseline merge group run 51471700152 (PR #1529): gateway-binaries started at
  00:22:11.865Z and reached CANDIDATE BUILD OK at 00:23:12.379Z (60.5 s), with
  26 hermetic prebuild marker lines inside that window (one MISS on the first
  nim c and seven HIT cycles). The first compile (bin/run_gate) took 15.7 s.
- PR #1532 merge group run 51483344160: gateway-binaries started at
  01:37:07.615Z and reached CANDIDATE BUILD OK at 01:37:55.071Z (47.5 s,
  13.0 s shorter), with zero hermetic prebuild marker lines inside that
  window. The first compile took 3.7 s (11.9 s shorter). The remaining seven
  compiles no longer run env-hash, sync_topology and decision-binding checks;
  the per-compile saving was 0.6 s to 1.3 s, partly masked by runner variance
  (bin/nimtry compile itself was 3.6 s slower than the baseline run).
- The whole candidate-build-arm job was 251 s in run 51483344160 against 209 s
  in run 51471700152 because the arm runner was slower overall: the ci-compile
  phase took 150 s against 102 s in the baseline. The phase-level reduction of
  the gateway-binaries window is 13.0 s, or about 15-17 s on a comparable
  runner.

## References

- docs/evidence/pr_to_main_latency_phase_f_2026-12-24.md (predecessor record)
- docs/evidence/pr_to_main_latency_phase_g_2026-12-23.md
- Pull requests #1526, #1527, #1528, #1529 and #1532
- GitHub Actions pull request runs 51455629051 for PR #1526, 51458370373 for
  PR #1527, 51466143594 for PR #1528 and 51469627051 for PR #1529.
- GitHub Actions merge_group runs 51457411549 and 51457410783 for PR #1526,
  51459665371 and 51459665078 for PR #1527, 51468468889 and 51468468251 for
  PR #1528, 51471700152 and 51471699629 for PR #1529, and 51483344160 and
  51483343739 for PR #1532.
- GitHub Actions pull request runs 51481237102 and 51481236665 for PR #1532.
