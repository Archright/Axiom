# Post-6A lead-time distribution at n>=20 and gating-chain attribution (2026-12-30)

Nature: diagnostic measurement slice. No workflow, tool, policy, config,
closure, ruleset, required context, App, judge, evaluator, or verdict change
is included. The slice uses the critical-path profiler with the section 2.5.2
gating chain (landed by PR #1720, merge `cc92aad52476b861e9897a02972edd554c313565`)
and the admission observer with the `--pr` resolution fix (landed by PR #1716,
merge `7289626ce4a0f4f8306711e5d228164a6c2677e9`). Measurement is GET-only
GitHub REST API readback. This slice opens no optimization pull request; the
decision requests remain those of
`docs/evidence/ci_leadtime_optimization_authority_preflight_2026-12-30.md`
(PR #1718, merge `cc8f2fed4f1be381693a8402cbf3792a9284577f`).

## 1. Purpose and measurement gate

- The post-6A distribution gate required at least 20 observations per cohort
  before a tail claim (`docs/spec/ci_critical_path_metric.md` section 1.2).
  This slice records two natural `merge_group` cohorts at or above that size:
  cohort A with 66 admission-gate runs for the per-workflow wall, critical
  path, gating chain, and queue-wait distributions, and cohort B with 20
  merged candidates for the cross-workflow `T_admission` phase partition and
  last-finisher counts.
- The two cohorts overlap (PRs 1699 through 1717 appear in both) but measure
  different objects: cohort A is the per-workflow admission-gate profiler
  (one workflow run attempt per sample); cohort B is the cross-workflow
  admission observer (one merge candidate per sample, six required contexts).
  The two are never pooled, and their values are not combined into one ratio.

## 2. Cohorts and commands

### 2.1 Cohort A: post-6A admission-gate census (n=66)

- Selection: natural `merge_group` admission-gate workflow runs created at or
  after `2026-12-27T10:59:51Z` (the slice 6A landing instant, PR #1651 merge
  `da3587c6f10f4fa41adfc4e9c4fe555c436aa23d`), with `run_attempt == 1` and
  `conclusion == success`. The readback used
  `gh api repos/Archright/Axiom/actions/workflows/admission-gate-v2.yml/runs?event=merge_group&per_page=100&page=1..3`
  and returned 66 runs: oldest `2026-12-27T11:25:45Z` (PR 1653) and newest
  `2026-12-30T07:24:35Z` (PR 1717). Every run was profiled; 66 of 66 are
  MEASURED, 66 of 66 are success, 0 UNKNOWN, 0 FAILED, and 0 lower-bound.
- Command: the profiler binary built from the PR #1720 branch commit
  `4a1a17c8fa251f739ff3e32bfaec9318663ea180` (the same code is canonical main
  `cc92aad5`) was run with
  `--repo Archright/Axiom --venue merge_group --workflow .github/workflows/admission-gate-v2.yml --run <66 comma-separated run ids> --out <dir>`.
- A collector snapshot taken with
  `ci_acceptance_collect --boundary da3587c6f10f4fa41adfc4e9c4fe555c436aa23d --window 60 --mode rolling`
  during PR #1718's merge_group returned 60 post-6A entries: 57 success, 1
  legitimate_policy (PR 1664), 1 external_dependency (PR 1677), and 1
  unclassified (PR 1718, still in flight at snapshot time). The 57 success
  entries are a subset of cohort A. The snapshot is recorded for the failure
  classes of the window; the in-flight entry is not a failure and is not
  counted as one.

### 2.2 Cohort B: cross-workflow observer (n=20)

- Selection: the 20 merged pull requests with consecutive numbers 1699
  through 1718 in the post-6A window (PR 1719 merged later and is not part of
  this cohort), resolved by the fixed `--pr` mode to each merged
  `merge_group` commit.
- Command:
  `ci_admission_observe --repo Archright/Axiom --pr 1699,1700,...,1718 --ruleset 27097366 --policy config/policy/merge_admission.json --out <dir>`.
  Result: cohort=20, observed=20, unknown=0. The observer's phase partition
  and `T_queue`/`T_verify` boundary are unchanged from slice 8B-4 (the App
  check-run `started_at` boundary; using the check-suite `created_at` shifts
  `T_queue` and `T_verify` by at most 1 second with unchanged medians).

## 3. Cohort A results (n=66)

- Wall distribution (`wallSeconds`, all MEASURED attempts): p50 421.0 s,
  p95 539.25 s, min 269 s, max 1092 s.
- Exact critical path (`criticalPathSeconds`, lower-bound false in 66 of 66):
  p50 419.0 s, p95 537.25 s, min 267 s, max 1090 s.
- Gating chain sum (`gatingChainSeconds`, section 2.5.2): p50 420.5 s,
  p95 539.25 s, min 269 s, max 1092 s. The residue (`wallSeconds` minus
  `gatingChainSeconds`) is 0 s in 65 of 66 runs and 5 s in run `52290000715`
  (PR 1681, skipped anchor-resolve signed weight -7 s); the residue is
  reported and never absorbed.
- The canonical section 2.5 critical path is `anchor-resolve > admission-check`
  in 66 of 66 runs. The saving cap is 0 s for every node except
  `admission-check`: p50 3 s, p95 5 s, min 2 s, max 6 s. The dominance rule
  requires a node on the canonical critical path in at least 9 of 10 exact
  successful attempts with a unique highest median saving cap of at least
  `max(5 s, 5% of the median exact-successful critical path)`; 5% of 419 s is
  20.95 s, so the status is NO_DOMINANCE.
- Gating chain (last-finisher) patterns: 48 runs
  `anchor-resolve > closure-deriver > gateway > mint-publish > admission-check`;
  16 runs `anchor-resolve > attest > mint-prepare > verdict > admission-check`;
  2 runs `anchor-resolve > attest > mint-prepare > mint-publish > admission-check`.
  The sink predecessor (the last-finishing need of the aggregate job) is
  `mint-publish` in 50 runs and `verdict` in 16 runs.
- Chain step queue wait (`created_at` to `started_at`) and signed weight, per
  job on the gating chain, one sample per run where the job is on the chain:
  - `closure-deriver` (n=48): queue p50 10 s, p95 38.65 s, max 134 s; weight
    p50 29 s, p95 36 s.
  - `gateway` (n=48): queue p50 2 s, p95 8.2 s, max 64 s; weight p50 351 s,
    p95 410.9 s, min 273 s, max 999 s.
  - `attest` (n=18): queue p50 18.5 s, max 49 s; weight p50 215 s, max 456 s
    (p95 withheld because n is below 20 for this step).
  - `mint-prepare` (n=18): queue p50 0.5 s; weight p50 21 s.
  - `mint-publish` (n=50): queue p50 0 s, p95 1 s; weight p50 26 s, p95 36 s.
  - `verdict` (n=16): queue p50 0 s, max 1 s; weight p50 36 s, max 242 s.
  - `admission-check` (n=66): queue p50 2 s, p95 2 s, max 3 s; weight p50
    3 s, p95 5 s, max 6 s.
- Gating family split: the mint-publish family (sink predecessor
  `mint-publish`) has n=50, wall p50 425 s, p95 520.5 s, min 280 s, max
  1092 s; the verdict family (sink predecessor `verdict`) has n=16, wall p50
  306.5 s, min 269 s, max 593 s (p95 withheld, n<20).
- Outliers: run `52331573551` (PR 1688) has wall 1092 s on the chain
  `closure-deriver > gateway > mint-publish` with gateway weight 999 s; the
  next largest walls are 605 s (run `52509659370`, PR 1704) and 593 s (run
  `52506485229`, PR 1703, verdict weight 242 s).

## 4. Cohort B results (n=20)

- The observer reports these phase values. Queue: p50 18.0 seconds, p90
  174.8 seconds, minimum 18 seconds, maximum 277 seconds.
- Verify: p50 325.5 seconds, p90 463.9 seconds, minimum 289 seconds, maximum
  654 seconds.
- Publication: p50 6.5 seconds, p90 149.2 seconds, minimum 0 seconds, maximum
  181 seconds.
- Merge: p50 19.5 seconds, p90 23.0 seconds, minimum 3 seconds, maximum 23
  seconds.
- Composite values: `T_ready` p50 396.0 seconds, p90 662.1 seconds, minimum
  307 seconds, maximum 836 seconds; `T_admission` p50 414.5 seconds, p90
  684.9 seconds, minimum 318 seconds, maximum 857 seconds.
- Last finisher counts (required contexts): `admission-check` 11 of 20,
  `readiness-verdict` 7 of 20, `publication-integrity` 2 of 20.
- Notable rows: PR 1704 (`0b97ee63`) queue 182 s, verify 654 s, `T_admission`
  857 s; PR 1716 (`7289626c`) queue 277 s, verify 349 s, `T_admission` 630 s;
  PR 1715 (`e06442de`) queue 174 s, verify 424 s, publication 119 s,
  `T_admission` 738 s; PR 1713 (`03d2bce8`) `T_admission` 318 s.

## 5. Findings and reading

- The post-6A distribution gate is met and recorded: admission-gate wall p50
  421.0 s and p95 539.25 s at n=66, and `T_admission` p50 414.5 s and p90
  684.9 s at n=20. These are observations over the stated windows, not SLOs
  and not a claim about a future cohort.
- The canonical section 2.5 critical path still collapses to the wait chain
  `anchor-resolve > admission-check` in 66 of 66 runs, with a saving cap of
  only 3 to 6 s. The section 2.5.2 gating chain resolves the actual gating
  branch: the mint-publish family in 50 of 66 runs (gateway dominates, weight
  p50 351 s) and the verdict family in 16 of 66 runs (attest dominates,
  weight p50 215 s). This confirms the slice 8B-4 finding at n=66 and shows
  why the section 2.5 labels must not be used as causal attribution.
- Queue wait is visible on the gating chain: closure-deriver p50 10 s and
  p95 38.65 s (max 134 s), gateway p95 8.2 s (max 64 s), attest max 49 s
  (n=18), and admission-check p95 2 s. The chain residue is 0 s in 65 of 66
  runs.
- Across the six required contexts at n=20, the last finisher is
  `admission-check` in 11, `readiness-verdict` in 7, and
  `publication-integrity` in 2. The readiness-verdict and publication-integrity
  tails are present at this sample size; the decision requests D2 (gateway and
  ARM64 B-layer), D4 (readiness chain), and D5 (PI-1) in the Authority
  Preflight remain the relevant next decisions, and D1 (attest and verdict
  callee epoch) covers the attest side of the verdict family.
- No optimization is implemented in this slice.

## 6. Reproduction

- Cohort A selection and profiler command are recorded in section 2.1; the
  profiler report JSON and Markdown are written by the tool to the `--out`
  directory.
- Cohort B observer command is recorded in section 2.2; the observer report
  JSON and Markdown are written to the `--out` directory.
- Local validation of this document: `python3 tools/ci/docs_text_preflight.py --base origin/main --strict`,
  `git diff --check`, ASCII check, and
  `./bin/pre_pr_preflight --base-ref origin/main --committed --nlid-vsi /tmp/vsi_nlid --nlid-root /tmp/nlid-local`.
