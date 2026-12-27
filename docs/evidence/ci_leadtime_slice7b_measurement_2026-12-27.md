# Slice 7b evidence: post-6A merge_group cycles, profiler v2 in all venues, and failure-rework classification (2026-12-27)

Nature: measurement evidence for slice 7 of the PR-to-main lead-time program,
second collection on 2026-12-27 between 15:25Z and 15:33Z. No workflow, judge,
threshold, ruleset, required context, Makefile, action.yml, cache writer, or
closure change is part of this pull request. The document records three
things that were incomplete in `ci_leadtime_slice7_measurement_2026-12-27.md`:
the post-6A merge_group cycle count (now seven cycles), the profiler v2 runs
for the pull_request and push_main venues (now collected), and the
classification of failed runs with their rework cost.

Percentiles use the same nearest-rank linear interpolation as slice 7 and a
p95 is printed only for a sample of at least 20 observations; smaller samples
are marked INCOMPLETE with their size. The cohorts stay separate and are never
pooled, and the rule that no further optimization pull request opens before a
stable post-6A distribution exists (at least 20 observations where a tail is
quoted) still stands.

## 1. Measurement frame refresh

The run and job JSON was recollected from the GitHub Actions API on
2026-12-27 after 15:00Z. The merge_group admission-gate history now holds 998
attempt-1 completed runs from 2026-11-22T07:07:39Z to 2026-12-27T14:42:20Z
(843 success, 155 failure). The merge_group publication-integrity and
operational-slice histories and the pull_request histories were recollected
the same way (pull_request frames: 391 admission-gate runs and 398
operational-slice runs, 2026-12-19T15:26:47Z to 2026-12-27T15:23:08Z). The
earlier slice 7 document quoted 45-run windows of these same series; the
numbers below replace those windows where the window differs and keep the
slice 7 rows where the sample did not change.

## 2. Post-6A merge_group cycles (cohort A)

A tree contains 6A when its merge commit is one of the seven trees `da3587c6f`,
`12458caf2`, `ad9b94127`, `152a7a9a8`, `208674ee0`, `097da6533`, and
`6aed4688d`. Seven merge_group admission-gate cycles exist for these trees;
five executed the ARM gateway build and two skipped it:

| run | created (UTC) | tree | ARM | wall s | candidate job s | compile step s | shard tail s |
|---|---:|---:|---:|---:|---:|---:|
| `52097217479` | 2026-12-27T10:48:31Z | `da3587c6f` | executed | 477 | 200 | 168 | 95 |
| `52101395439` | 2026-12-27T11:25:45Z | `12458caf2` | skipped | 307 | none | none | none |
| `52104362543` | 2026-12-27T11:52:12Z | `ad9b94127` | executed | 434 | 186 | 169 | 112 |
| `52111643329` | 2026-12-27T12:55:02Z | `152a7a9a8` | executed | 404 | 194 | 174 | 96 |
| `52113242031` | 2026-12-27T13:08:26Z | `208674ee0` | executed | 429 | 208 | 172 | 86 |
| `52117393199` | 2026-12-27T13:43:10Z | `097da6533` | skipped | 271 | none | none | none |
| `52124538815` | 2026-12-27T14:42:20Z | `6aed4688d` | executed | 363 | 132 | 114 | 97 |

The five executed cycles give a compile step p50 of 169 s (min 114 s, max
174 s), candidate job wall p50 194 s, and shard tail p50 96 s; the tail
stays inside its pre-6A range (p50 92.0 s, p95 109.2 s, n=33 for the 33
executed pre-6A runs in the latest 45-run window). Run `52124538815` compiled
in 114 s, far below the other four; the cause is not identified in this
collection and the row is reported as measured. The seven successful post-6A
walls are 271, 307, 363, 404, 429, 434, and 477 s. With seven successes no
post-6A p50 or p95 is claimed for the admission gate, and the gateway lane
still carries the whole ARM candidate compile.

## 3. Other cohorts after the refresh

- Cohort B (ARM-skipped path, 30 most recent publication-integrity runs,
  2026-12-26T22:44Z to 2026-12-27T14:42Z): license-scan-shards job walls
  across all 5 shards (n=150) p50 157.5 s, p95 218.2 s; shard 0 job wall
  (n=30) p50 195.5 s, p95 250.3 s; shard 0 scan step p50 162.5 s, p95
  211.6 s; checkout step p50 4.0 s, p95 6.0 s; aggregate
  publication-integrity job p50 20.0 s, p95 31.6 s. The two post-6A skipped
  cycles are `52101395103` and `52117392887`.
- Cohort C (PR head stage, 44 successful `gateway / ci-bootstrap` jobs in the
  latest 45 pull_request admission-gate runs, 2026-12-26T16:29Z to
  2026-12-27T15:23Z): job wall p50 159.0 s, p95 190.7 s; toolchain setup
  p50 21.0 s, p95 29.0 s; checkout p50 4.0 s, p95 7.0 s; x64 compile (step 8
  plus step 9) p50 113.0 s, p95 146.6 s. Classifying a supply-reuse hit as
  step 8 at most 2 s gives 18 hits (step 8 plus step 9 total p50 102.5 s,
  p95 INCOMPLETE n=18, min 89 s, max 144 s) and 26 cold runs (step 8 p50
  114.5 s, p95 147.8 s) where step 9 verifies in at most 1 s. The
  `ci-bootstrap` job still compiles the x64 `ax` candidate on every run.
- Cohort D (created to merged, 35 most recently merged pull requests,
  2026-12-26T19:20Z to 2026-12-27T14:48Z merged): p50 842.0 s, p95 1887.2 s,
  min 678 s, max 3828 s. The 27 merged on 2026-12-27: p50 837.0 s, p95
  2256.8 s.
- Cohort E (merge wait, same 35 pull requests): last required check completed
  to merged p50 496.0 s, p95 1004.5 s; last required check to enqueue p50
  17.0 s, p95 106.2 s; enqueue to merged p50 479.0 s, p95 927.4 s.

## 4. Profiler v2: five venue and workflow pairs

The critical-path profiler was run read-only against five venue/workflow
pairs on 2026-12-27. Each run took the latest attempts of one venue and one
workflow and never pooled venues:

| tag | venue | workflow | attempts | measured | exact success | wall p50/p95 s | critical path p50/p95 s |
|---|---|---|---:|---:|---:|---|---|
| `mg_admission` | merge_group | admission-gate-v2.yml | 45 | 45 | 44 | 427.0 / 489.6 | 425.0 / 487.8 |
| `mg_slice` | merge_group | axiom-operational-slice.yml | 45 | 45 | 45 | 311.0 / 724.2 | 310.0 / 722.2 |
| `pr_admission` | pull_request | admission-gate-v2.yml | 30 | 28 | 27 | 260.0 / 287.9 | 258.5 / 285.9 |
| `pr_slice` | pull_request | axiom-operational-slice.yml | 30 | 29 | 28 | 322.0 / 703.6 | 320.0 / 701.6 |
| `push_slice` | push (main) | axiom-operational-slice.yml | 30 | 30 | 30 | 761.0 / 1023.6 | 759.0 / 1021.6 |

Every dominance verdict is NO_DOMINANCE. The per-run windows are
2026-12-26T13:01Z to 2026-12-27T14:42Z for the two merge_group pairs,
2026-12-26T23:13Z to 2026-12-27T14:36Z for the two pull_request pairs, and
2026-12-26T21:51Z to 2026-12-27T15:06Z for push.

- `mg_admission`: the binding edge `anchor-resolve` to `admission-check`
  binds 44 of 44 successful runs with wait p50 422.5 s, p95 479.6 s.
  Admission-check weight p50 3.0 s; attest p50 213.0 s, p95 257.2 s, not on
  the critical path (0/44); gateway p50 360.0 s, p95 395.8 s, float p50
  4.0 s, not on the critical path (0/44); closure-deriver p50 29.0 s;
  mint-prepare p50 20.0 s; mint-publish p50 26.0 s; verdict p50 35.0 s.
  Queue handoff n=792, p50 124.0 s, p95 416.4 s.
- `mg_slice`: static-gates weight p50 210.0 s, p95 259.0 s; readiness-tests
  p50 237.0 s, p95 277.2 s; axiom-operational-slice p50 185.0 s, p95
  220.6 s; func-first-oracle p50 175.0 s, p95 709.4 s; kani-c3-refutation
  p50 145.0 s, p95 165.8 s; readiness-payload p50 96.0 s. The scoped mode
  (41 runs) has wall p50 298.0 s, p95 342.0 s; the full-fallback mode (4
  runs) has p50 753.5 s with no p95. Four nodes bind `readiness-verdict` in
  26 to 36 of 45 runs, so no single upstream node dominates.
- `pr_admission`: gateway weight p50 190.0 s, p95 222.5 s (0/27 on the
  critical path); attest p50 122.0 s, p95 144.7 s; closure-deriver p50
  28.5 s; verdict p50 39.0 s; mint-publish p50 15.0 s; mint-prepare p50
  17.5 s. `anchor-resolve` to `admission-check` binds 27 of 27 runs with wait
  p50 250.0 s, p95 278.8 s. Two attempts are UNKNOWN: one has a workflow
  blob at the PR head that differs from the time-scoped main blob, one has no
  pull request associated with its head. One failed attempt (`52070532804`)
  is measured in the wall sample.
- `pr_slice`: readiness-tests p50 267.0 s, p95 316.4 s; static-gates p50
  230.0 s, p95 310.0 s; axiom-operational-slice p50 207.0 s, p95 284.6 s;
  func-first-oracle p50 140.0 s, p95 695.0 s; kani-c3-refutation p50
  139.0 s, p95 162.4 s; readiness-payload p50 98.0 s. Scoped mode (26 runs)
  wall p50 319.5 s, p95 394.0 s; full-fallback (3 runs) p50 760.0 s. One
  attempt is UNKNOWN (no pull request associated with the head). Two failed
  attempts are in the sample: `52070532502` (full-fallback, 760 s) and
  `52091248129` (UNKNOWN).
- `push_slice` (new in this collection): all 30 attempts are full-fallback
  and exact. Wall p50 761.0 s, p95 1023.6 s; func-first-oracle p50 753.0 s,
  p95 1016.0 s, on the critical path in 15 of 30 runs with float p50 0.5 s;
  kani-c3-refutation p50 144.0 s; static-gates p50 211.5 s; readiness-tests
  p50 229.5 s; axiom-operational-slice p50 184.5 s; readiness-payload p50
  101.5 s; readiness-verdict p50 5.0 s. Queue handoff n=210, p50 462.5 s,
  p95 845.2 s. The push_main venue is not a merge-wait term, but it is the
  only venue where func-first-oracle still takes the full-tree path on every
  run.

## 5. Merge_group admission-gate failure rate and rework

The 998-run merge_group admission-gate frame (attempt 1, completed) holds 155
failures: 15.5 percent overall; 73 of 514 runs (14.2 percent) from
2026-12-09Z; 22 of 260 (8.5 percent) from 2026-12-21Z; 9 of 81 (11.1 percent)
from 2026-12-25T12:00Z; and 1 of 59 (1.7 percent) from 2026-12-26Z. The
single failure since 2026-12-26Z is `52094637693` at 2026-12-27T10:25:26Z
(github.com connect timeout). Failed runs take longer than successful ones:
failed wall p50 567 s, p95 1442 s (n=155) against success wall p50 438 s, p95
708 s (n=843).

A taxonomy of 68 failures from 2026-12-09Z to 2026-12-27T10:25Z was built
from the failing job logs, taking the verdict reason code or the first
explicit failing check:

| cause | n | next-success rework gap p50 |
|---|---:|---:|
| verdict `ROT_ALLOWLIST` | 28 | 7205 s (n=24) |
| verdict `NO_CERT` | 21 | 4976 s (n=12) |
| choosenim upstream `init.sh` content change | 8 | 3935 s (n=7) |
| `E_BASE_UNRESOLVED` shrink history cap | 3 | 1337 s (n=3) |
| oracle-evidence reconciliation mismatch (proof-reconcile) | 3 | 2758 s (n=3) |
| gateway shard test failure | 2 | 4027 s (n=2) |
| github.com connect timeout (`52094637693`) | 1 | 1870 s (n=1) |
| artifact download ECONNRESET | 1 | 944 s (n=1) |
| FF-CAS ledger duplicate subject (mint-publish) | 1 | 3300 s (n=1) |

Five further failures on 2026-12-09T05:25Z to 09:08Z lie just before the
logged log collection and were not classified in the table; four show
`gateway / proof-reconcile` and `mint-publish / publish` failing and one
shows `verdict / admission-check` failing.

For 54 of the 68 logged failures a later successful merge_group run exists
for the same PR branch. The gap from the failed run creation to that next
success has p50 4500 s, p95 29979 s, total 8090 minutes, min 793 s, max
46705 s. The 14 failures with no later success on the same PR are 9
`NO_CERT`, 4 `ROT_ALLOWLIST`, and 1 choosenim change; these PRs were closed,
replaced, or merged on another attempt and the rework cost is not observable
from the merge_group series. These gaps include human rework time and are
not a CI wall measurement; they size the rework tax that the failure
taxonomy causes.

The two causes that dominate both count and gap are judge verdicts
(`ROT_ALLOWLIST` and `NO_CERT`, 49 of 68), followed by the external
choosenim `init.sh` content change (8). External GitHub network failures
(github.com connect timeout, artifact download ECONNRESET) account for 2 of
68 in this window; the verdict and environment causes are not removable by a
retry wrapper, and the per-cause fix belongs to the judge and toolchain
owners, not to this measurement slice.

## 6. Pull_request venue failures

The pull_request frames (391 admission-gate runs and 398 operational-slice
runs, 2026-12-19T15:26Z to 2026-12-27T15:23Z) contain 57 non-success
admission-gate runs (14.6 percent; 54 failure, 3 cancelled) and 47 non-success
operational-slice runs (35 failure, 12 cancelled). The earlier slice 7
collection classified 40 admission-gate and 29 operational-slice rows from
2026-12-21Z; the full-log classification below covers those rows and is
updated with the newly visible rows where the log is available.

Admission-gate (40 classified rows, all failure): 21 stale synthetic merge
commit whose parents no longer match the PR event (base or head moved during
the run), 6 stale PR head.sha not equal to H from the SL-20 or mint identity
check, 4 PR base.ref not equal to main (`ADM_IDENTITY`), 4 PR head.sha not
equal to H (`ADM_IDENTITY`), 4 choosenim upstream `init.sh` content change,
and 1 rotation-pin H2 contrast fail. The synthetic-commit and head/base
identity rows (35 of 40) are stale-event races: the PR moved between the
event and the job read of the PR head. The run fails closed as designed and
is re-triggered by the next event.

Operational-slice (29 classified rows, 23 failure and 6 cancelled with zero
jobs started): 15 func-first-oracle verdict failures (13 `pure_proc_must_be_func`
regressions with 1 to 6 regression(s) each and coverage regression, plus 2
where a candidate compile error made the probe `oracle_unjudgeable` and 8 to
10 regressions were reported), 3 `static-gates` `check-nim-theater`, 2
hermetic pre-build `type_registry_metadata.json` stale with debt-markers, 2
`static-gates` quality-ratchet-gate `nimtry_active_violations` increases, and
1 `static-gates` decision-binding ratchet judgment fail. The six cancelled
rows have zero jobs in the API; they were superseded by a later run on the
same PR.

## 7. Reading and what is not changed

- The post-6A merge_group sample is now seven successful cycles; it is still
  below 20, so no post-6A tail is claimed and no optimization pull request
  is opened on this evidence.
- The gateway lane stays inside the admission-gate cycle but is not on the
  exact critical path in any of the 44 successful profiled attempts
  (`mg_admission`), and its float is small (p50 4.0 s). Shortening the ARM
  compile (the ARM64 B-layer seed design) therefore remains a gateway-lane
  lever whose admission-gate wall effect is unmeasured.
- The PR venue profile shows the same shape as the job tables:
  `ci-bootstrap` gateway weight p50 190 s in admission-gate and readiness
  tests, static-gates, and the operational slice between 207 and 267 s in the
  operational-slice run. The x64 `ax` compile inside `ci-bootstrap` remains
  p50 113 s on every PR.
- The push_main profile has not been part of the merge-wait cohorts and is
  recorded only as a separate venue; its full-fallback func-first-oracle
  weight (p50 753 s) dominates that venue's own critical path and is not a
  candidate for this program's merge-wait work.
- Failure rework is measured, not changed: no retry wrapper, timeout, or
  judge change is added. The external GitHub or upstream access wait (8
  choosenim upstream `init.sh` fetch changes, 1 github.com connect timeout,
  1 artifact download ECONNRESET) is 10 of the 68 logged merge_group
  failures; the 1 `E_BASE_UNRESOLVED` history cap is local shallow-history
  state. These are recorded as candidate D for a separate Authority
  Preflight.
