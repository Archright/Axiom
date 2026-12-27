# Critical-path profiler slice 5A: cohort integrity and join attribution (2026-12-27)

Nature: follow-up evidence for the review findings on the diagnostic
critical-path profiler `tools/ci/ci_critical_path_profile.nim` (schema
`axiom.ci_critical_path_profile.v2`). Slice 5 landed in pull requests 1623,
1625, 1626 and 1628. This slice changes the cohort populations, the queue and
edge sample unit, the pull_request YAML authority, and adds mode rows and a
baseline parity guard. Every number below is copied from the profiler JSON
reports built from this branch and from the GitHub Actions API through its
GET-only `gh api` path. Nothing is estimated.

## 1. Defects confirmed before the fix

The review findings were confirmed against the code at `e77b9d927` and against
live runs.

1. The dominance numerator `NodeStat.criticalN` counted every exact measured
   attempt, success or tool failure, while the denominator `exactSuccessN`
   counted only exact successful attempts. A failed attempt with a MEASURED DAG
   could push a node across the nine of ten threshold.
2. The critical-path distribution `criticalPath` received every MEASURED
   attempt including lower-bound attempts whose edge weights were partly
   unknown, so an exact p95 could rest on lower-bound values.
3. The queue distributions `firstBatch` and `handoff` pooled every edge sample
   into one array and the p95 floor counted samples, not runs. One run with 25
   handoff edges would satisfy the floor of 20 by itself.
4. The pull_request fallback stopped scanning closed pull requests at the
   first match, so uniqueness was never proven, and the YAML rule trusted the
   PR `base.sha`, which moves when a PR merges and does not prove the merge-ref
   file of a past run.
5. The auxiliary baseline DP in `profileAttempt` was never compared with the
   canonical `measureWorkflowDag` result, so a divergence would have produced
   slack and saving cap values from a different graph reading.
6. Scoped and full-fallback oracle runs, which differ by an order of magnitude
   in wall time, were pooled into one cohort with no way to separate them from
   evidence rather than file-path guesses.

## 2. What changed

The dominance test now uses `successCriticalN` for the numerator and
`exactSuccessN` for the denominator. The all-exact count stays as a separate
descriptive field. The cohort keeps `wall` over every MEASURED attempt, an
exact critical-path distribution over MEASURED attempts with no unknown edge
weight, and a separate lower-bound distribution that is never pooled with the
exact one. The dominance materiality floor uses the median of the exact
successful critical path.

Queue and edge distributions now use exact successful measured attempts as
their population with one sample per run. The p95 floor counts distinct runs,
so one run with many edges is not twenty samples. The report adds one cohort
row per declared dependency edge with its sample run count, binding count,
binding ratio over exact successes, wait p50 and p95, and join slack p50 and
p95. It adds one first-batch row per batch-0 job with its own sample run count
and wait percentiles. First-batch and handoff remain separate and are never
summed.

The pull_request authority is fail closed in two steps. PR identity comes from
the run check suite, or from a single complete `commits/{head}/pulls` page, or
from a single complete `pulls?head=owner:branch&state=all` page restricted to
PRs targeting main whose head or single-page commit list contains the run head.
A full page of 100 rows, an unreadable list, zero matches, or more than one
distinct PR gives UNKNOWN. The YAML proof compares the workflow blob at the run
head with the blob at the newest main commit touching that workflow at or
before `run.created_at`; the authority marker is
`PR_TIME_SCOPED_MAIN_BLOB_EQUAL`. The post-merge PR base sha is no longer used.

`scope_mode` is read from the attempt's `func-first-oracle` job log, using the
job id from the same attempt-exact job listing that produced the DAG records.
The last `scope_mode=` token on the log is used; an absent job or unreadable
log gives UNKNOWN and is never inferred from file paths. Cohort mode rows
group by scope mode and the presence of a negative node weight, and rows are
never merged.

`profileAttempt` now compares its auxiliary baseline DP with the canonical
observer result: max distance, critical path, and lower-bound flag must all be
equal. Any mismatch is a fail-closed UNKNOWN with no nodes or edges emitted.

The schema version is `axiom.ci_critical_path_profile.v2`, and
`docs/spec/ci_critical_path_metric.md` carries a second erratum dated
2026-12-27 that records these populations; no formula in the spec changed.

## 3. After-fix profiles from canonical main

The profiler was built from this branch and run with GET-only `gh api` calls
against the latest 30 completed attempt-1 runs of each workflow in each venue.
Reports are separate per venue and no venue is pooled with another. All five
cohorts had 30 measured attempts, 0 failed, 0 unknown, 30 exact and 30 exact
successful, with 0 lower-bound attempts.

For the merge_group venue of admission-gate-v2.yml, wall p50 was 426.0 s and
p95 486.6 s; exact critical path p50 was 424.0 s and p95 485.0 s; dominance
was NO_DOMINANCE. Handoff was 540 samples over 30 runs with p50 133.0 s and
p95 420.0 s, and first-batch was one batch-0 job, anchor-resolve, at p50 0.0 s
and p95 0.0 s. The edge anchor-resolve to admission-check bound in 30 of 30
runs with wait p50 421.0 s and p95 482.5 s. The edge verdict to admission-check
bound in 28 of 30 runs with wait p50 135.0 s, and mint-prepare to
admission-check bound in 21 of 30 runs with wait p50 169.5 s. Six non-binding
edges carry positive join slack, for example attest to admission-check with
slack p50 18.0 s and p95 25.2 s.

For the merge_group venue of axiom-operational-slice.yml, wall p50 was 311.5 s
and p95 363.8 s, and exact critical path p50 was 310.5 s and p95 361.8 s. The
mode rows split the cohort into 29 scoped runs, wall p50 311.0 s and p95
337.6 s, and one full-fallback run at 776.0 s with p95 INCOMPLETE. The binding
edge mix shows the join at readiness-verdict: kani-c3-refutation bound in 23
of 30 runs, static-gates 23 of 30, the producer and readiness-tests 19 of 30
each, and readiness-payload bound in 0 of 30 with slack p50 2.0 s. No node is
on the canonical critical path in 9 of 10 runs, so dominance is NO_DOMINANCE.

For the pull_request venue of admission-gate-v2.yml, all 30 attempts are
MEASURED under `PR_TIME_SCOPED_MAIN_BLOB_EQUAL`, wall p50 253.5 s and p95
283.3 s, exact critical path p50 251.5 s and p95 281.8 s, NO_DOMINANCE. The
two runs that Slice 5 refused, 51877489360 and 51876698566 at heads of pull
request 1590, are refused by this rule as well when selected explicitly: the
head workflow blob is 3b42c42470 and the time-scoped main blob is d8e4597d9f
at main commit eda29d596a.

For the pull_request venue of axiom-operational-slice.yml, all 30 attempts are
MEASURED under the same authority, wall p50 341.0 s and p95 400.5 s, exact
critical path p50 339.0 s and p95 398.5 s. Mode rows give 29 scoped runs with
wall p50 339.0 s and p95 394.6 s, and one full-fallback run at 1013.0 s.

For the push_main venue of axiom-operational-slice.yml, wall p50 750.0 s and
p95 1023.5 s, exact critical path p50 748.0 s and p95 1021.5 s, and all 30 runs
are mode full-fallback, consistent with the push venue running the full tree.
The edge static-gates to readiness-verdict bound in 24 of 30 runs with wait p50
521.0 s and p95 831.3 s, and func-first-oracle to readiness-verdict bound in 21
of 30 runs.

Comparing with the Slice 5 profile built from commit `15edd20cc` on the same
selection window: every venue kept the same 30 measured runs, while the
pull_request reports moved from 28 measured and 2 unknown in the Slice 5
window to 30 measured in the later window, where the stale runs at heads of
pull request 1590 have slid out. Small shifts in p50 and p95 values, around one
second on admission-gate, come from the later runs now in the latest-30 window;
they are not a change of formula.

## 4. Why NO_DOMINANCE is not an absence of optimization

For merge_group and pull_request axiom-operational-slice, `NO_DOMINANCE`
records that no single job is on the canonical critical path in nine of ten
runs. It does not mean nothing can be improved. The join at readiness-verdict
is where five branches meet, and the binding edge rotates between
func-first-oracle, readiness-tests, static-gates, kani-c3-refutation and the
producer. The right next question is therefore the join structure, which branch
finishes last in each run, and how much of the endpoint wait is handoff. The
profiler now exposes that directly through the per-edge binding ratio and join
slack rows. The admission-gate profile shows the complement: a single wait
chain from anchor-resolve to admission-check binds in every run, and the large
work buckets have zero saving cap because a competing branch or the join wait
absorbs them.

The mode rows separate scoped from full-fallback runs using evidence from the
oracle job log, not file paths. In both axiom-operational-slice venues the
single full-fallback run sits about 700 s above the scoped median; pooling it
with scoped runs would move the p95 without the p50 moving. Target selection
authority remains section 6 of the spec (last-finisher observation), never this
tool.

## 4.1 Landing record

Pull request 1642 landed the slice as a native two-parent MERGE commit
`c40882d78a746d2b021df250d5c41864a9e6ba4f` (change commit
`20f21cd366b06e8368ff3d0cb56945464f8107e1`) through the merge queue. Its main
push run is `52059153933`, attempt 1, completed success. On that run
`landing_observe.sh --main c40882d78a746d2b021df250d5c41864a9e6ba4f` returned
`VERDICT: OBSERVED_SUCCESS` with manifest verdict PASS and tier dual-verified.

## 5. Validation and reproduction

Local validation ran under WSL Nim 2.2.10 with `AXIOM_HERMETIC_BUILDING=1` and
the include paths `src` and `tools/ci`. The observer test file passed 90 cases,
the comparator test file passed 102 cases, and the profiler test file passed 59
cases, up from 44 before this slice. The 15 new cases cover the six review
findings: the dominance numerator over exact success only, lower-bound
exclusion from the exact distribution, the run-count p95 floor for queue and
edge rows, per-edge and per-job rows without pooling, mode stratification,
baseline DP parity refusal, and the fail-closed PR association and time-scoped
YAML helpers. The docs preflight check was OK with zero warnings and
`git diff --check` was clean.

The full profiler JSON and Markdown reports for this slice were produced with
the same build command as Slice 5 and the same per-venue `--limit 30` runs. The
explicit PR 1590 checks used `--run 51877489360,51876698566` and
`--run 51877488897,51876698210` for the two workflows; both returned UNKNOWN
with the head and main blob shas in the reason text.
