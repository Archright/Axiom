# Critical-path and slack profiler landing and first venue-separated profiles (2026-12-27)

Nature: landing record for pull request 1623 (merged commit
`4137e1761abc898b60d989bbe97926f9b1cae9fc`, change commit `f318390ae62c`),
its two follow-ups (pull request 1625, merged `504c7dc7487819d1629b05a6262d4af8ece8952b`;
pull request 1626, merged `15edd20ccdea755b66146a93d3d70f486315a876`), and the
first diagnostic profiles produced from canonical main. Every run id, duration
and sha below is read from the GitHub Actions runs, attempts and jobs API of
this repository through the GET-only `gh api` path of the profiler; nothing is
estimated.

## 1. What landed

Pull request 1623 added `tools/ci/ci_critical_path_profile.nim`, a reporter-only
diagnostic tool that prints, per workflow attempt and per declared job bucket
of the canonical `needs:` DAG: the signed node weight `w(n)` from
`docs/spec/ci_critical_path_metric.md` section 2.5, total float, saving cap (the
critical path with that one node weight set to zero and every edge held
fixed), the canonical binding predecessor, per-edge join slack, and the member
record spans of multi-record buckets (internal diagnosis only). It reuses the
observer's canonical functions (`parseWorkflowJobs`, `measureWorkflowDag`,
`queueReport`, `r7Percentile`, `epochOf`, `secsBetween`, `attributeRecord`).
Venues `pull_request`, `merge_group` and `push_main` are selected and rendered
separately and are never pooled. p95 is withheld below 20 measurements
(`INCOMPLETE`); the dominance observation is `INCOMPLETE` below 20 exact
successful measurements, `NO_DOMINANCE` unless one job is on the canonical
critical path in at least 9 of 10 exact successful attempts with a unique
highest median saving cap of at least max(5 s, 5% of the median critical
path), and never names a target: the report states that target selection
authority remains section 6 of the spec (last-finisher observation). Queue
`first_batch` and `handoff` are reported separately and never summed.

The same change fixed the canonical observer node weight. `bucketRecords` in
`tools/ci/ci_admission_observe.nim` had clamped a negative node span (a
`skipped` record whose `completed_at` precedes its `started_at`, observed on
`anchor-resolve`) to zero. Spec section 2.5 defines the node weight as the signed
bucket interval and clamps only edge weights; the clamp broke the telescoping
invariant and turned measurable attempts into the hard error
`criticalPathSeconds > wallSeconds` (section 8 #6). Measured on 166 admission-gate
merge_group cycles (2026-12-20 to 2026-12-26): 90 cycles carry a negative node
span, the clamped implementation reported 148 MEASURED and 18 FAILED, and the
signed weight reports 166 MEASURED with 0 FAILED. Wall p50 451.0 s / p95
638.2 s; signed critical path p50 448.5 s / p95 634.5 s; clamped critical path
(including the 18 failed values) p50 449.0 s / p95 636.5 s. The spec erratum
of 2026-12-27 records the correction; no formula changed.

Pull request 1625 excluded re-run attempts from the profiler's live cohort: an
attempt-2 run whose jobs were re-run after a partial failure carries the rerun
time in `created_at` and the pre-rerun `started_at` / `completed_at` on the
jobs that did not re-execute (observed on run 51907997098), so its intervals
span the rerun gap. Pull request 1626 added the PR-association fallback for
superseded pull_request heads: after a PR merges, `commits/{head}/pulls`
returns the PR only for the final head, and a pull_request run's own
`pull_requests` field is empty.

No workflow, `action.yml`, policy, ruleset, required context, slot budget or
trust-surface path changed. The profiler is not wired into any workflow or
Makefile; it is a local diagnostic, like the observer and comparator.

## 2. Canonical main landing

| item | value |
|---|---|
| PR 1623 merge commit | `4137e1761abc898b60d989bbe97926f9b1cae9fc` (change `f318390ae62c`) |
| PR 1623 main push run | 51994902412, attempt 1, success, `OBSERVED_SUCCESS` |
| PR 1625 merge commit | `504c7dc7487819d1629b05a6262d4af8ece8952b` (change `ba23212e07`) |
| PR 1625 main push run | 52000510376, attempt 1, success, `OBSERVED_SUCCESS` |
| PR 1626 merge commit | `15edd20ccdea755b66146a93d3d70f486315a876` (change `fb81c7a6e2`) |
| PR 1626 main push run | 52003523783, attempt 1, success, `OBSERVED_SUCCESS` |

All three merges are native two-parent MERGE commits through the merge queue
under ruleset 27097366. Each `landing_observe.sh --main <sha>` call returned
`VERDICT: OBSERVED_SUCCESS` bound to the push run above with manifest verdict
PASS and tier dual-verified.

Local validation before the merges (WSL Nim 2.2.10, `AXIOM_HERMETIC_BUILDING=1`
and `--path:src --path:tools/ci`):

- `tests/ci/test_ci_admission_observe.nim`: 90 cases, including the two new
  negative-node-weight regressions.
- `tests/ci/test_ci_admission_compare.nim`: 102 cases, unchanged.
- `tests/ci/test_ci_critical_path_profile.nim`: 44 cases.
- `python tools/ci/docs_text_preflight.py --base origin/main --strict`: OK;
  `git diff --check` clean.

## 3. First profiles from canonical main (one venue per report)

Collected with the tool built from `15edd20cc`, 30 completed attempt-1 runs per
venue and workflow, newest first. Reports are separate per venue; no venue is
pooled with another. `first_batch` and `handoff` are the queue decomposition
of the canonical observer (seconds; the handoff sample count is per edge).

| venue | workflow | attempts | measured / failed / unknown | exact success | wall p50 / p95 (s) | critical path p50 / p95 (s) | first-batch p50 | handoff p50 |
|---|---|---:|---|---:|---|---|---:|---:|
| merge_group | admission-gate-v2.yml | 30 | 30 / 0 / 0 | 30 | 429.0 / 501.4 | 427.0 / 499.9 | 0.0 | 135.5 |
| merge_group | axiom-operational-slice.yml | 30 | 30 / 0 / 0 | 30 | 321.0 / 899.7 | 319.5 / 898.2 | 2.0 | 83.0 |
| pull_request | admission-gate-v2.yml | 30 | 28 / 0 / 2 | 27 | 256.0 / 314.6 | 254.0 / 304.7 | 2.0 | 73.0 |
| pull_request | axiom-operational-slice.yml | 30 | 28 / 0 / 2 | 28 | 354.0 / 860.6 | 352.0 / 858.6 | 2.0 | 94.5 |
| push_main | axiom-operational-slice.yml | 30 | 30 / 0 / 0 | 30 | 743.0 / 1023.5 | 741.0 / 1021.5 | 2.0 | 438.0 |

- merge_group and push_main use YAML at the run's `head_sha` with the recorded
  blob sha equal to the git blob sha of the fetched text (`EXACT_HEAD_SHA`).
- pull_request uses the PR head/base blob equality rule
  (`PR_HEAD_BASE_BLOB_EQUAL`). The two UNKNOWN attempts in each pull_request
  report are runs 51877489360 and 51876698566 (admission-gate) and 51877488897
  and 51876698210 (axiom-operational-slice), all at heads of PR 1590, which
  edited the workflow: blob at head differs from blob at base, so the executed
  merge-ref YAML is not proven identical and the attempt is refused, never
  substituted.
- The merge_group admission-gate report has 17 attempts with a negative
  `anchor-resolve` weight (skipped record); all stay MEASURED with the anomaly
  recorded. Example run 52002795091: wall 278 s, critical path 276 s via
  `anchor-resolve -> admission-check`, `anchor-resolve` weight -1 s.
- The dominance observation is `NO_DOMINANCE` on all five reports, with the
  stated reason. No job is on the canonical critical path in at least 9 of 10
  exact successful attempts with a material saving cap.

### 3.1 Per-bucket statistics (p50 unless marked p95)

merge_group admission-gate-v2.yml (`exact_n` 30):

| job id | critical count | weight p50 / p95 | float p50 / p95 | saving cap p50 / p95 |
|---|---:|---|---|---|
| admission-check | 30/30 | 3.0 / 5.0 | 0.0 / 0.0 | 3.0 / 5.0 |
| anchor-resolve | 30/30 | -1.0 / 0.0 | 0.0 / 0.0 | 0.0 / 0.0 |
| attest | 0/30 | 207.5 / 252.1 | 18.0 / 28.6 | 0.0 / 0.0 |
| closure-deriver | 0/30 | 26.0 / 36.0 | 2.0 / 49.6 | 0.0 / 0.0 |
| gateway | 0/30 | 364.5 / 389.6 | 4.0 / 54.5 | 0.0 / 0.0 |
| mint-prepare | 20/30 | 20.5 / 32.6 | 0.0 / 1.0 | 0.0 / 0.0 |
| mint-publish | 18/30 | 25.5 / 35.0 | 0.0 / 1.0 | 0.0 / 0.0 |
| verdict | 28/30 | 32.0 / 49.5 | 0.0 / 0.5 | 0.0 / 0.0 |

merge_group axiom-operational-slice.yml (`exact_n` 30):

| job id | critical count | weight p50 / p95 | float p50 / p95 | saving cap p50 / p95 |
|---|---:|---|---|---|
| axiom-operational-slice | 17/30 | 196.5 / 266.8 | 0.0 / 19.0 | 0.0 / 0.0 |
| func-first-oracle | 19/30 | 217.5 / 891.6 | 0.0 / 22.3 | 0.0 / 0.0 |
| kani-c3-refutation | 19/30 | 139.5 / 164.1 | 0.0 / 16.1 | 0.0 / 8.2 |
| readiness-payload | 0/30 | 97.5 / 112.7 | 2.0 / 21.0 | 0.0 / 0.0 |
| readiness-tests | 18/30 | 244.0 / 303.8 | 0.0 / 18.1 | 0.0 / 0.0 |
| readiness-verdict | 30/30 | 5.5 / 10.0 | 0.0 / 0.0 | 5.5 / 10.0 |
| static-gates | 22/30 | 226.5 / 261.6 | 0.0 / 16.0 | 0.0 / 1.0 |

push_main axiom-operational-slice.yml (`exact_n` 30):

| job id | critical count | weight p50 / p95 | float p50 / p95 | saving cap p50 / p95 |
|---|---:|---|---|---|
| func-first-oracle | 20/30 | 735.0 / 1016.9 | 0.0 / 1.0 | 0.0 / 0.0 |
| readiness-tests | 21/30 | 213.5 / 266.1 | 0.0 / 1.0 | 0.0 / 0.0 |
| static-gates | 25/30 | 215.0 / 258.9 | 0.0 / 1.0 | 0.0 / 1.0 |
| axiom-operational-slice | 18/30 | 173.0 / 216.1 | 0.0 / 1.0 | 0.0 / 0.0 |
| kani-c3-refutation | 19/30 | 139.0 / 162.1 | 0.0 / 1.0 | 0.0 / 0.0 |
| readiness-payload | 0/30 | 98.5 / 112.3 | 2.0 / 3.0 | 0.0 / 0.0 |
| readiness-verdict | 30/30 | 6.0 / 9.5 | 0.0 / 0.0 | 6.0 / 9.5 |

pull_request admission-gate-v2.yml (`exact_n` 27; saving cap p50 3.0 s
admission-check, 4.0 s anchor-resolve, 0.0 s others; wall p50 256.0 s) and
pull_request axiom-operational-slice.yml (`exact_n` 28; saving cap p50 6.0 s
readiness-verdict, 0.0 s others; wall p50 354.0 s) follow the same pattern:
the structural saving cap of a bucket that sits on the critical path is
carried by the small tail buckets, while the large work buckets have zero cap
because a competing branch or join wait absorbs their weight.

## 4. Reading the profiles (what they do and do not say)

- The saving cap is a structural bound with every edge observation held fixed.
  It says how much the canonical critical path could fall if that one bucket's
  weight became zero while the other buckets and all edge waits stayed as
  observed. It is not a forecast and not an optimization target.
- The critical path in admission-gate is the wait chain
  `anchor-resolve -> admission-check` (anchor-resolve finished early, the
  gather job starts after the last predecessor). Its length is set by the
  slowest predecessor branch plus the handoff, so the large buckets (`gateway`,
  `attest`) show zero saving cap and non-zero float; shrinking them further is
  absorbed by the join wait (spec section 2.5 wait-chain reading).
- In merge_group axiom-operational-slice the critical path alternates between
  `func-first-oracle`, `readiness-tests`, `static-gates`, `kani-c3-refutation`
  and the producer; no single bucket is on the path in 9 of 10 attempts, which
  is what `NO_DOMINANCE` records. Its p95 (about 900 s) is set by the
  workflow-editing full-fallback oracle runs visible in the p95 weight
  (func-first-oracle 891.6 s).
- On push_main the full-tree `func-first-oracle` (735.0 s p50) dominates the
  wall, matching the previously recorded 610 to 868 s range; the wall p50
  743.0 s and p95 1023.5 s.
- Queue `first_batch` p50 is 0 to 2 s in every venue; the dependency handoff
  p50 is 73 to 438 s. The two are different phenomena and are never added.
- These reports do not select an optimization target. Target selection remains
  the last-finisher observation of `docs/spec/ci_critical_path_metric.md` section 6.

## 5. Reproduction

WSL Nim 2.2.10 at the canonical main commit, GET-only `gh api`:

```
nim c --hints:off --path:src --path:tools/ci -o:/tmp/prof_main tools/ci/ci_critical_path_profile.nim
/tmp/prof_main --venue merge_group --workflow .github/workflows/admission-gate-v2.yml --limit 30 --out /tmp/prof_out
/tmp/prof_main --venue pull_request --workflow .github/workflows/admission-gate-v2.yml --limit 30 --out /tmp/prof_out_pr
/tmp/prof_main --venue push_main --workflow .github/workflows/axiom-operational-slice.yml --limit 30 --out /tmp/prof_out_push
```

`--json` prints the report to stdout; `--out DIR` writes
`ci_critical_path_profile_report.json` and `.md`. Offline `--input bundle.json`
reads a recorded snapshot and refuses any attempt whose recorded blob sha is
not the git blob sha of the supplied YAML.
