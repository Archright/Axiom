# PR to main latency: Phase F measurement log

Date: 2026-12-24 (UTC). Repository: Archright/Axiom. All numbers are taken from
GitHub Actions run/job/check-run records and pull-request events (REST API), not
estimates. This record covers the Phase F change set (duplicate required-context
consolidation, 7 -> 6 contexts) and closes the "Phase F consolidation pending"
gap left open at the end of `docs/evidence/pr_to_main_latency_phase_g_2026-12-23.md`.

## Landed changes covered by this record

| PR | Change | Merge commit | Merged (UTC) |
|----|--------|--------------|--------------|
| #1521 | `readiness-verdict` directly needs and asserts the `axiom-operational-slice` producer (guard prerequisite) | 1e6d40b9e | 2026-12-23 20:01:56 |
| #1522 | GPA L2 `OK:CONSOLIDATION_PENDING` single-context exception (fail-closed) | 3ba7e4710 | 2026-12-23 20:18:25 |
| #1524 | GPA L2 assertion pattern assembled at runtime (fix: workflow-expression expansion in the run script) | 4d8559ee5 | 2026-12-23 20:54:57 |
| #1523 | policy consolidation: `axiom-operational-slice` removed from the required set (7 -> 6), policy v1.29.0 | b94b3ed8b | 2026-12-23 21:23:03 |

Supporting merges in the same window: #1520 (`9daa82caf`, 19:50:41, hermetic build mode
inherited in readiness gate child compiles), #1519 (`4e3b1c9cd`, 20:35:26).
`#1525` (separate tail-lane experiment, `03685d2ba`) was closed unmerged at 20:35:50.

## 1. The gate that made the consolidation possible

### 1.1 Guard (#1521)

`readiness-verdict` now carries
`needs: [axiom-operational-slice, readiness-payload, static-gates, kani-c3-refutation, readiness-tests, func-first-oracle]`
and its first `run:` step asserts all six results by positive equality
(`a='${{ needs.axiom-operational-slice.result }}'`, ...; failure / cancelled / skipped all
fail closed). The producer was already an indirect dependency through
`readiness-payload: needs: [axiom-operational-slice]`, so the direct edge adds no wall time.
Evidence: `.github/workflows/axiom-operational-slice.yml` at 1e6d40b9e; job logs of the
`readiness-verdict` dependency step in every run below print
`dependency verdicts: axiom-operational-slice=success readiness-payload=success ...`.

### 1.2 GPA L2 exception (#1522) and its runtime-pattern fix (#1524)

`generation-acceptance` job `generation-acceptance` (GPA v1) recorded
`OK:CONSOLIDATION_PENDING` on both the PR-event and the merge_group run of #1523 and
reported `GPA verdict: ACCEPTED` (PR run 51436208865 at 20:56:43Z; merge_group run
51438521203 at 21:09:08Z). The L2 step log shows the three legs that must all hold:

- the unmodified live ruleset still has 7 contexts, so the normal monitor exits 1
  (`ruleset drift: 3/4 expectations hold`, `unexpected extra context(s): axiom-operational-slice`);
- the base-tree guard grep (`needs: [axiom-operational-slice, readiness-payload,` and the
  `a='${{ needs.axiom-operational-slice.result }}'` assertion) matches;
- the candidate policy/constants against the live ruleset minus that one entry exit 0
  (`constant mirror: 2/2 checks hold`, `ruleset drift: 4/4 expectations hold`).

The first run that exercised this exception (PR #1523 head `2fff4508b`, generation-acceptance
run 51429130981 at 20:19-20:20Z) failed with `GPA verdict: REJECTED:POLICY_RULESET_MISMATCH`
because the assertion grep pattern was a literal `${{ ... }}` token inside the workflow run
script and the Actions expression evaluator expanded it to the empty string
(`consolidated_monitor_rc=1`); #1524 assembles the pattern from parts at runtime
(`ASSERT_PATTERN="a='\$"` + `{` + `{ needs.axiom-operational-slice.result }}'`).
After #1524 the GPA job passed on the PR-event run of #1524 itself (normal 3-leg match: that
candidate still carried 7 contexts) and on both runs of #1523 (CONSOLIDATION_PENDING path).

### 1.3 Policy PR (#1523)

`config/policy/merge_admission.json` (v1.28.2 -> v1.29.0): `axiom-operational-slice` removed
from `requiredValidations` (6 -> 5 entries; 5 + `admission-check` verdict = 6 contexts).
`src/cli/merge_cli.nim`: `RequiredChecks` 7 -> 6, `RequiredWorkflowIds` 6 -> 5, with the
`.github/workflows/axiom-operational-slice.yml` workflow still bound through
`readiness-verdict`. `tests/cli/test_merge_cli.nim` expectations updated (5 bindings).
`config/trusted_checker_closure.json` reanchored for the `merge_cli.nim` blob change.
The PR landed through the normal PR -> required checks -> merge queue path with the GPA L2
exception in effect (the live ruleset still had 7 contexts during the run).

## 2. Required-context consolidation: before and after

### 2.1 Ruleset 27097366 PUT

- Pre-PUT GET (captured immediately before the PUT): 7 contexts —
  `admission-check`, `bsec-integrity`, `generation-acceptance`, `axiom-operational-slice`,
  `publication-integrity`, `readiness-verdict`, `verify-trusted-writer-set`;
  `enforcement=active`, `bypass_actors=[]`.
- PUT at 2026-12-24T06:23:16+09:00 (2026-12-23T21:23:16Z, 13 s after the #1523 merge):
  removes only the `axiom-operational-slice` `required_status_checks` entry. All other
  rules (deletion, non_fast_forward, pull_request, merge_queue `MERGE`/`ALLGREEN`/max 1/120
  min) unchanged; bypass still 0.
- GET readback after PUT: 6 contexts —
  `admission-check` (app 5795152), `bsec-integrity`, `generation-acceptance`,
  `publication-integrity`, `readiness-verdict`, `verify-trusted-writer-set` (all app 15368);
  `enforcement=active`, `bypass_actors=[]`, `updated_at=2026-12-24T06:23:16.280+09:00`.
- Field-diff verification of the before/after readbacks: removed `['axiom-operational-slice']`,
  added `[]`; no other rule or field changed.

### 2.2 Independent drift confirmation

`admission-ssot-drift` workflow_dispatch run `51445050779` (observe_sha
`b94b3ed8b368f30b40a97d55592135af601885a3`, created 2026-12-23T21:43:14Z, completed
21:43:59Z, success):

- `constant mirror: 2/2 checks hold` (RequiredChecks == policy-derived set of 6; workflow id
  bindings 5 entries via `readiness-verdict`);
- `merge_ruleset_drift_monitor: live Archright/Axiom ruleset 27097366 (resolved by name "main")`
  -> `required_status_checks: exactly {admission-check, bsec-integrity, generation-acceptance,
  publication-integrity, readiness-verdict, verify-trusted-writer-set}`,
  `ruleset drift: 4/4 expectations hold`;
- `producer observation: 6/6 contexts observed` (admission-check app 5795152; the other five
  app 15368);
- final line: `admission-ssot-drift: OK — the policy SSOT, the compiled-in constants and the
  live platform agree on the required-check set.`

## 3. PR-event measurements

Push is the head commit's committer date (all PRs were single-commit or last-pushed head);
PR green is the completion of the last required context check-run on the PR head.

| PR | Head | Push -> PR green | Last context | func-first-oracle | Oracle scope | AOS producer | Payload | Verdict |
|----|------|------------------|--------------|-------------------|--------------|--------------|---------|---------|
| #1521 | cf1c2be21 | 15m57s (957 s) | readiness-verdict 19:38:11Z | 876 s (19:23:28->19:38:04) | full-fallback `global-config-or-gate-change:.github/workflows/axiom-operational-slice.yml` | 207 s | 120 s | PASS |
| #1522 | 9336f415c | 10m45s (645 s) | readiness-verdict 19:35:55Z | 570 s | full-fallback `non-compile-input-change:.github/workflows/generation-acceptance.yml` | 251 s | 106 s | PASS |
| #1524 | ef8e44306 | 17m17s (1037 s) | readiness-verdict 20:43:44Z | 1009 s | full-fallback `non-compile-input-change:.github/workflows/generation-acceptance.yml` | 246 s | 82 s | PASS |
| #1523 | 0c6146654 | 11m31s (691 s) | readiness-verdict 21:07:29Z | 638 s (20:56:40->21:07:18) | full-fallback `global-compile-input-change:config/policy/merge_admission.json` | 433 s | 82 s | PASS |

All four PR heads touched a global compile input or a workflow file, so every oracle ran the
full-tree B/G fallback (1322 affected modules) — this is the expected fail-closed path, not a
regression. The four oracle durations (570-1009 s) show the same runner-load variance already
recorded in Phase G (full-fallback 549-1016 s); on these runs the oracle was the PR green
critical path in every case. `readiness-verdict` itself stayed at 4-9 s after the oracle.

AOS producer detail (#1523 PR, 51436208962, 433 s): setup 21 s, `make ci-compile` 147 s
(cold compile — the config/policy change rotates the B-layer key), R3 11 s, verify-contract
193 s, determinism 22 s, PR-E2 12 s. The producer job is not a required context after
Phase F; it gates the PR only through the `readiness-verdict` join.

## 4. Merge-group measurements

MG created is the first workflow run creation of the merge group (all six required workflow
runs are created in the same second); MG merged is the PR `mergedAt`.

| PR | Merge commit | Queued -> MG created | MG created -> last required done | MG wall to merge | Last required context | admission-check | func-first-oracle | AOS producer | Payload | Verdict |
|----|--------------|----------------------|----------------------------------|------------------|-----------------------|-----------------|-------------------|--------------|---------|---------|
| #1521 | 1e6d40b9e | 705 s (waited behind the batch's earlier group) | 657 s (10m57s) | 671 s (11m11s) | readiness-verdict 20:01:42Z | 20:01:32Z | 618 s (19:51:10->20:01:28) | 285 s | 96 s | PASS |
| #1522 | 3ba7e4710 | 1379 s (waited behind #1521's group) | 958 s (15m58s) | 985 s (16m25s) | readiness-verdict 20:17:58Z | 20:09:15Z | 919 s (20:02:33->20:17:52) | 234 s | 71 s | PASS |
| #1524 | 4d8559ee5 | 19 s | 557 s (9m17s) | 584 s (9m44s) | readiness-verdict 20:54:30Z | 20:50:41Z | 549 s (20:45:15->20:54:24) | 278 s | 90 s | PASS |
| #1523 | b94b3ed8b | 19 s | 847 s (14m07s) | 871 s (14m31s) | readiness-verdict 21:22:39Z | 21:17:18Z | 835 s (21:08:35->21:22:30) | 253 s | 94 s | PASS |

Notes:

- #1521 and #1522 were queued together at 19:39:00-01Z while the preceding merge group
  (head `9daa82caf`, #1520) was still running; its AOS run finished at 19:50:20Z, which is
  why both PRs waited ~12-23 minutes before their own merge group was created. #1524 and
  #1523 were queued alone: queued -> MG created was 19 s in both.
- In all four merge groups the last required context was `readiness-verdict`, driven by the
  full-fallback `func-first-oracle`; the second-longest required context was
  `admission-check` (4-5 minutes earlier). `readiness-payload` is serial after the AOS
  producer and finishes well before the oracle on these candidates.
- The merge group of #1524 ran while the ruleset still had 7 contexts (AOS + readiness-verdict);
  the merge group of #1523 also ran with 7 contexts because the PUT happens only after the
  policy PR merges. Both passed all 7 required checks. The 6-context set is the live
  enforcement from the 21:23:16Z PUT onward (no merge_group run has been created after the
  PUT at the time of this record).
- #1523 MG critical chain (admission-gate run 51438521527, 26/26 jobs): closure-deriver 24 s,
  gateway/select 26 s, gateway/ci-bootstrap 55 s, candidate-build-arm 281 s (compile 238 s),
  shards max 86 s, gateway-identity-gate 41 s / proof-reconcile 49 s, executed-jobs 3 s,
  mint-publish 26 s, admission-check job 21:17:09->21:17:12Z (check-run completed
  21:17:18Z). The admission-gate workflow run finished at 21:17:13Z, 5m17s before the
  oracle job finished (21:22:30Z).

## 5. What Phase F changed in the latency budget

- Required contexts: 7 -> 6. `axiom-operational-slice` no longer produces a required check-run;
  its producer result still gates merge through the surviving `readiness-verdict` context
  (`needs` + positive-equality assertion, verified in every run above).
- The duplicate context removal does not shorten the wall by itself: `readiness-verdict`
  already waited for the producer indirectly through `readiness-payload`, and the last
  required finisher remains `readiness-verdict`. The gain is governance: one less required
  context to produce, observe, and reconcile (one fewer required workflow binding in
  `merge_cli` / policy: 5 bindings, 6 contexts), with no change to the fail-closed path.
- Phase G's open item "required context set still contains both `axiom-operational-slice` and
  the `readiness-verdict` join that already asserts it (Phase F consolidation pending)" is
  resolved by this record.

## 6. Remaining latency gaps (unchanged by Phase F)

- full-fallback `func-first-oracle` on workflow/config/global-input PRs: 9-17 minutes
  (measured 549-1009 s), dominating PR green and merge_group in every run of this record.
- `candidate-build-arm` compile in admission-gate: 238 s (281 s job) on arm64; gateway shards
  44-86 s; admission-check chain ~7-8 minutes from MG start.
- AOS producer `verify-contract` 124-193 s plus tail steps (determinism ~20 s, fresh 5-6 s,
  PR-E2 10-12 s) and `readiness-payload` setup ~30-45 s (elan cannot be dropped; readiness
  E2E runs `ax prove`).
- `#1525` measured that moving the three tail steps to a separate lane is not a net win
  (producer 197 s, lane 116 s with 54 s fixed overhead, join max(84, 116) = 116 s vs ~115 s
  serial); a follow-up would parallelize the three steps inside the producer instead.

## References

- `docs/evidence/pr_to_main_latency_phase_g_2026-12-23.md` (predecessor record)
- `docs/spec/ci_critical_path_metric.md` (erratum 2026-12-24)
- `docs/spec/ci_admission_budget_contract.md` (erratum 2026-12-24)
- `docs/spec/readiness_verdict_check.md` (erratum 2026-12-24)
- GitHub Actions runs: PR 51417935141 (#1521), 51418566811 (#1522), 51430577526 (#1524),
  51436208962 (#1523), 51430947032 (#1525); merge_group 51423498816 / 51423499384 (#1521),
  51425714203 / 51425714688 (#1522), 51434107915 / 51434108567 (#1524), 51438521017 /
  51438521527 (#1523); admission-ssot-drift 51445050779.
