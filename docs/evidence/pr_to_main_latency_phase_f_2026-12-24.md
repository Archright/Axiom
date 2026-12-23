# PR to main latency: Phase F measurement log

Date: 2026-12-24 (UTC). Repository: Archright/Axiom. All numbers are taken from
GitHub Actions run, job and check-run records and pull request events (REST API),
not estimates. This record covers the Phase F change set (duplicate required-context
consolidation, seven contexts to six) and closes the Phase F consolidation pending
gap left open at the end of docs/evidence/pr_to_main_latency_phase_g_2026-12-23.md.

## Landed changes covered by this record

- PR #1521 (merge commit 1e6d40b9e, merged 2026-12-23 20:01:56 UTC): the
  readiness-verdict job now directly needs and asserts the axiom-operational-slice
  producer job (guard prerequisite).
- PR #1522 (merge commit 3ba7e4710, merged 2026-12-23 20:18:25 UTC): add the GPA
  L2 OK:CONSOLIDATION_PENDING single-context exception with fail-closed conditions.
- PR #1524 (merge commit 4d8559ee5, merged 2026-12-23 20:54:57 UTC): assemble the
  GPA L2 assertion pattern at runtime (fix for workflow-expression expansion of the
  literal token inside the run script).
- PR #1523 (merge commit b94b3ed8b, merged 2026-12-23 21:23:03 UTC): policy
  consolidation removing axiom-operational-slice from the required context set
  (seven contexts to six), policy version 1.29.0.

Supporting merges in the same window were PR #1520 (merge commit 9daa82caf, merged
19:50:41 UTC, hermetic build mode inherited in readiness gate child compiles) and
PR #1519 (merge commit 4e3b1c9cd, merged 20:35:26 UTC). PR #1525 (separate tail-lane
experiment, head 03685d2ba) was closed unmerged at 20:35:50 UTC.

## 1. The gate that made the consolidation possible

### 1.1 Guard (PR #1521)

The readiness-verdict job now carries the dependency list
needs: [axiom-operational-slice, readiness-payload, static-gates, kani-c3-refutation,
readiness-tests, func-first-oracle] and its first run step asserts all six results by
positive equality (a='${{ needs.axiom-operational-slice.result }}' and the five
sibling values; failure, cancelled and skipped all fail closed). The producer was
already an indirect dependency through readiness-payload: needs:
[axiom-operational-slice], so the direct edge adds no wall time. Evidence: the
workflow file at merge commit 1e6d40b9e, and the dependency verdict line in the job
log of every readiness-verdict run below, which prints axiom-operational-slice=success
readiness-payload=success static-gates=success kani-c3-refutation=success
readiness-tests=success func-first-oracle=success.

### 1.2 GPA L2 exception (PR #1522) and its runtime-pattern fix (PR #1524)

The generation-acceptance job of GPA v1 recorded OK:CONSOLIDATION_PENDING on both the
PR-event run and the merge_group run of PR #1523, and reported GPA verdict ACCEPTED
(PR run 51436208865 at 20:56:43Z; merge_group run 51438521203 at 21:09:08Z). The L2
step log shows the three legs that must all hold. The unmodified live ruleset still
had seven contexts, so the normal monitor exits with failure (ruleset drift 3/4
expectations hold, unexpected extra context axiom-operational-slice). The base-tree
guard grep matches both the dependency list prefix and the assertion line. The
candidate policy and constants against the live ruleset minus that one entry exit
zero (constant mirror 2/2 checks hold, ruleset drift 4/4 expectations hold).

The first run that exercised this exception was PR #1523 head 2fff4508b in
generation-acceptance run 51429130981 at 20:19-20:20Z, and it failed with GPA verdict
REJECTED:POLICY_RULESET_MISMATCH because the assertion grep pattern was a literal
token inside the workflow run script and the Actions expression evaluator expanded it
to the empty string (consolidated monitor returned exit code 1). PR #1524 assembles
the pattern from parts at runtime. After PR #1524 the GPA job passed on the PR-event
run of PR #1524 itself (normal three-leg match, because that candidate still carried
seven contexts) and on both runs of PR #1523 (CONSOLIDATION_PENDING path).

### 1.3 Policy PR (PR #1523)

The policy file config/policy/merge_admission.json moved from version 1.28.2 to
1.29.0 and dropped axiom-operational-slice from requiredValidations (six entries to
five; five plus the admission-check verdict gives six contexts). In
src/cli/merge_cli.nim RequiredChecks moved from seven to six and RequiredWorkflowIds
from six to five, while the axiom-operational-slice workflow file stays bound through
readiness-verdict. The expectations in tests/cli/test_merge_cli.nim were updated to
five bindings, and config/trusted_checker_closure.json was reanchored for the
merge_cli.nim blob change. The PR landed through the normal PR, required checks,
merge queue path with the GPA L2 exception in effect, while the live ruleset still
had seven contexts during the run.

## 2. Required-context consolidation: before and after

### 2.1 Ruleset 27097366 PUT

- The pre-PUT GET captured immediately before the PUT showed seven contexts:
  admission-check, bsec-integrity, generation-acceptance, axiom-operational-slice,
  publication-integrity, readiness-verdict and verify-trusted-writer-set, with
  enforcement active and an empty bypass list.
- The PUT at 2026-12-24T06:23:16+09:00 (2026-12-23T21:23:16Z, thirteen seconds after
  the PR #1523 merge) removes only the axiom-operational-slice required status check
  entry. All other rules (deletion, non fast forward, pull request, and merge queue
  with MERGE, ALLGREEN, max one entry and 120 minute timeout) are unchanged, and
  bypass actors remain empty.
- The GET readback after the PUT shows six contexts: admission-check from app
  5795152, plus bsec-integrity, generation-acceptance, publication-integrity,
  readiness-verdict and verify-trusted-writer-set from app 15368, with enforcement
  active, bypass actors empty, and updated_at 2026-12-24T06:23:16.280+09:00.
- The field diff of the before and after readbacks shows removed
  axiom-operational-slice and added nothing, with no other rule or field changed.

### 2.2 Independent drift confirmation

The admission-ssot-drift workflow dispatch run 51445050779 (observe_sha
b94b3ed8b368f30b40a97d55592135af601885a3, created 2026-12-23T21:43:14Z, completed
21:43:59Z, success) reported the following lines. The constant mirror check holds
two of two checks (RequiredChecks equals the policy-derived set of six contexts, and
the workflow id bindings have five entries via readiness-verdict). The merge ruleset
drift monitor resolved the live Archright/Axiom ruleset 27097366 by the name main and
confirmed the required status checks are exactly admission-check, bsec-integrity,
generation-acceptance, publication-integrity, readiness-verdict and
verify-trusted-writer-set, with ruleset drift 4/4 expectations hold. Producer
observation saw 6/6 contexts (admission-check from app 5795152; the other five from
app 15368). The final line says admission-ssot-drift is OK: the policy SSOT, the
compiled-in constants and the live platform agree on the required check set.

## 3. PR-event measurements

Push is the head commit committer date and PR green is the completion of the last
required context check-run on the PR head. All four PR heads touched a global compile
input or a workflow file, so every oracle ran the full-tree B/G fallback (1322
affected modules), which is the expected fail-closed path and not a regression.

- PR #1521 (head cf1c2be21): push to PR green took 15m57s (957 s), ending with
  readiness-verdict at 19:38:11Z. The func-first-oracle job ran 876 s
  (19:23:28 to 19:38:04) with full-fallback scope
  global-config-or-gate-change:.github/workflows/axiom-operational-slice.yml. The AOS
  producer took 207 s and readiness-payload took 120 s; the verdict context passed.
- PR #1522 (head 9336f415c): push to PR green took 10m45s (645 s), ending with
  readiness-verdict at 19:35:55Z. The func-first-oracle job ran 570 s with
  full-fallback scope non-compile-input-change:.github/workflows/generation-acceptance.yml.
  The AOS producer took 251 s and readiness-payload took 106 s; the verdict passed.
- PR #1524 (head ef8e44306): push to PR green took 17m17s (1037 s), ending with
  readiness-verdict at 20:43:44Z. The func-first-oracle job ran 1009 s with the same
  non-compile-input-change fallback scope. The AOS producer took 246 s and
  readiness-payload took 82 s; the verdict passed.
- PR #1523 (head 0c6146654): push to PR green took 11m31s (691 s), ending with
  readiness-verdict at 21:07:29Z. The func-first-oracle job ran 638 s
  (20:56:40 to 21:07:18) with full-fallback scope
  global-compile-input-change:config/policy/merge_admission.json. The AOS producer
  took 433 s and readiness-payload took 82 s; the verdict passed.

The four oracle durations (570 to 1009 s) show the same runner-load variance already
recorded in Phase G (full-fallback 549 to 1016 s); on these runs the oracle was the
PR green critical path in every case, and readiness-verdict itself stayed at four to
nine seconds after the oracle.

The AOS producer breakdown for PR #1523 (run 51436208962, 433 s total) was: setup
21 s, make ci-compile 147 s (cold compile because the config/policy change rotates
the B-layer key), R3 relocation measurement 11 s, verify-contract 193 s, determinism
ratchet 22 s and PR-E2 12 s. The producer job is not a required context after Phase
F; it gates the PR only through the readiness-verdict join.

## 4. Merge-group measurements

Merge group created is the first workflow run creation of the merge group (all
required workflow runs are created in the same second), and merged is the PR mergedAt.

- PR #1521 (merge commit 1e6d40b9e): queued at 19:39:00Z, merge group created at
  19:50:45Z after waiting 705 s behind the preceding merge group (head 9daa82caf from
  PR #1520 was still running). The last required context was readiness-verdict at
  20:01:42Z, 657 s (10m57s) after creation, and the merge landed at 20:01:56Z for a
  wall of 671 s (11m11s). The func-first-oracle job ran 618 s (19:51:10 to 20:01:28),
  the admission-check context completed at 20:01:32Z, the AOS producer took 285 s and
  readiness-payload took 96 s.
- PR #1522 (merge commit 3ba7e4710): queued at 19:39:01Z, merge group created at
  20:02:00Z after waiting 1379 s behind the PR #1521 group. The last required context
  was readiness-verdict at 20:17:58Z, 958 s (15m58s) after creation, and the merge
  landed at 20:18:25Z for a wall of 985 s (16m25s). The func-first-oracle job ran
  919 s (20:02:33 to 20:17:52), admission-check completed at 20:09:15Z, the AOS
  producer took 234 s and readiness-payload took 71 s.
- PR #1524 (merge commit 4d8559ee5): queued at 20:44:54Z and merge group created at
  20:45:13Z (19 s). The last required context was readiness-verdict at 20:54:30Z,
  557 s (9m17s) after creation, and the merge landed at 20:54:57Z for a wall of 584 s
  (9m44s). The func-first-oracle job ran 549 s (20:45:15 to 20:54:24), admission-check
  completed at 20:50:41Z, the AOS producer took 278 s and readiness-payload took 90 s.
- PR #1523 (merge commit b94b3ed8b): queued at 21:08:13Z and merge group created at
  21:08:32Z (19 s). The last required context was readiness-verdict at 21:22:39Z,
  847 s (14m07s) after creation, and the merge landed at 21:23:03Z for a wall of 871 s
  (14m31s). The func-first-oracle job ran 835 s (21:08:35 to 21:22:30), admission-check
  completed at 21:17:18Z, the AOS producer took 253 s and readiness-payload took 94 s.

In all four merge groups the last required context was readiness-verdict, driven by
the full-fallback func-first-oracle job; the second longest required context was
admission-check, four to five minutes earlier. readiness-payload runs serially after
the AOS producer and finishes well before the oracle on these candidates.

The merge groups of PR #1524 and PR #1523 both ran while the ruleset still had seven
contexts, because the PUT happens only after the policy PR merges. Both passed all
seven required checks. The six-context set is the live enforcement from the
21:23:16Z PUT onward, and no merge_group run had been created after the PUT at the
time of this record.

The critical chain of the PR #1523 admission-gate run 51438521527 (26 of 26 jobs):
closure-deriver 24 s, gateway select 26 s, gateway ci-bootstrap 55 s,
candidate-build-arm 281 s (compile 238 s), shards max 86 s, gateway identity gate
41 s and proof reconcile 49 s, executed jobs 3 s, mint publish 26 s, and the final
admission-check job from 21:17:09Z to 21:17:12Z (the check run completed at
21:17:18Z). The admission-gate workflow run finished at 21:17:13Z, 5m17s before the
oracle job finished at 21:22:30Z.

## 5. What Phase F changed in the latency budget

- Required contexts dropped from seven to six. The axiom-operational-slice job no
  longer produces a required check run; its producer result still gates merge through
  the surviving readiness-verdict context by needs plus the positive-equality
  assertion verified in every run above.
- The duplicate context removal does not shorten the wall by itself, because
  readiness-verdict already waited for the producer indirectly through
  readiness-payload and the last required finisher remains readiness-verdict. The
  gain is governance: one less required context to produce, observe and reconcile
  (one fewer required workflow binding in merge_cli and policy, five bindings and six
  contexts), with no change to the fail-closed path.
- The Phase G open item saying the required context set still contained both
  axiom-operational-slice and the readiness-verdict join that already asserts it is
  resolved by this record.

## 6. Remaining latency gaps (unchanged by Phase F)

- Full-fallback func-first-oracle on workflow, config and global-input PRs takes 9 to
  17 minutes (measured 549 to 1009 s) and dominated PR green and merge group in every
  run of this record.
- The candidate-build-arm compile in admission-gate is 238 s (281 s job) on arm64;
  gateway shards take 44 to 86 s; the admission-check chain takes about 7 to 8
  minutes from merge group start.
- The AOS producer verify-contract step takes 124 to 193 s plus tail steps
  (determinism about 20 s, fresh 5 to 6 s, PR-E2 10 to 12 s), and readiness-payload
  setup takes about 30 to 45 s (elan cannot be dropped because the readiness E2E runs
  ax prove).
- PR #1525 measured that moving the three tail steps to a separate lane is not a net
  win: the producer took 197 s, the lane took 116 s with 54 s fixed overhead, and the
  join waited max(84, 116) = 116 s against about 115 s serial. A follow-up would
  parallelize the three steps inside the producer instead.

## References

- docs/evidence/pr_to_main_latency_phase_g_2026-12-23.md (predecessor record)
- docs/spec/ci_critical_path_metric.md (erratum 2026-12-24)
- docs/spec/ci_admission_budget_contract.md (erratum 2026-12-24)
- docs/spec/readiness_verdict_check.md (erratum 2026-12-24)
- GitHub Actions PR runs 51417935141 for PR #1521, 51418566811 for PR #1522,
  51430577526 for PR #1524, 51436208962 for PR #1523, and 51430947032 for PR #1525.
- GitHub Actions merge_group runs 51423498816 and 51423499384 for PR #1521,
  51425714203 and 51425714688 for PR #1522, 51434107915 and 51434108567 for PR #1524,
  and 51438521017 and 51438521527 for PR #1523.
- GitHub Actions admission-ssot-drift workflow dispatch run 51445050779.
