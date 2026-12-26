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
`anchor-resolve`) to zero. Spec section 2.5 defines the node weight as the
signed bucket interval and clamps only edge weights; the clamp broke the
telescoping invariant and turned measurable attempts into the hard error
`criticalPathSeconds > wallSeconds` (section 8 item 6). Measured on 166
admission-gate merge_group cycles from 2026-12-20 to 2026-12-26: 90 cycles
carry a negative node span, the clamped implementation reported 148 MEASURED
and 18 FAILED, and the signed weight reports 166 MEASURED with 0 FAILED. Wall
p50 was 451.0 s and p95 638.2 s; the signed critical path p50 was 448.5 s and
p95 634.5 s; the clamped critical path including the 18 failed values p50 was
449.0 s and p95 636.5 s. The spec erratum of 2026-12-27 records the
correction; no formula changed.

Pull request 1625 excluded re-run attempts from the profiler's live cohort: an
attempt-2 run whose jobs were re-run after a partial failure carries the rerun
time in `created_at` and the pre-rerun `started_at` and `completed_at` on the
jobs that did not re-execute (observed on run 51907997098), so its intervals
span the rerun gap. Pull request 1626 added the PR-association fallback for
superseded pull_request heads: after a PR merges, `commits/{head}/pulls`
returns the PR only for the final head, and a pull_request run's own
`pull_requests` field is empty.

No workflow, `action.yml`, policy, ruleset, required context, slot budget or
trust-surface path changed. The profiler is not wired into any workflow or
Makefile; it is a local diagnostic, like the observer and comparator.

## 2. Canonical main landing

All three merges are native two-parent MERGE commits through the merge queue
under ruleset 27097366, and each main push run completed success on attempt 1.

- Pull request 1623 landed as merge commit `4137e1761abc898b60d989bbe97926f9b1cae9fc`
  (change commit `f318390ae62c`); its main push run is 51994902412 and
  `landing_observe.sh --main` returned `VERDICT: OBSERVED_SUCCESS`.
- Pull request 1625 landed as merge commit `504c7dc7487819d1629b05a6262d4af8ece8952b`
  (change commit `ba23212e07`); its main push run is 52000510376 and the
  landing observer returned `VERDICT: OBSERVED_SUCCESS`.
- Pull request 1626 landed as merge commit `15edd20ccdea755b66146a93d3d70f486315a876`
  (change commit `fb81c7a6e2`); its main push run is 52003523783 and the
  landing observer returned `VERDICT: OBSERVED_SUCCESS`.

Each landing observation was bound to the push run above, and its manifest
reported a passing verdict of PASS with tier dual-verified.

Local validation before the merges ran under WSL Nim 2.2.10 with
`AXIOM_HERMETIC_BUILDING=1` and the include paths `src` and `tools/ci`. The
observer test file passed 90 cases, including the two new negative-node-weight
regressions. The comparator test file passed 102 cases unchanged. The new
profiler test file passed 44 cases. The docs preflight check was OK with zero
warnings and `git diff --check` was clean.

## 3. First profiles from canonical main

The profiler was built from commit `15edd20cc` and run with GET-only `gh api`
calls against the latest 30 completed attempt-1 runs of each workflow in each
venue. Reports are separate per venue and no venue is pooled with another.
`first_batch` and `handoff` are the two queue aggregates of the canonical
observer in seconds; the handoff sample count is per edge.

For the merge_group venue of admission-gate-v2.yml, the cohort had 30
attempts, all 30 measured with 0 failed and 0 unknown, and all 30 exact and
successful. The workflow wall p50 was 429.0 s and p95 501.4 s. The critical
path p50 was 427.0 s and p95 499.9 s. The queue first-batch p50 was 0.0 s and
the handoff p50 was 135.5 s. The dominance observation was `NO_DOMINANCE`.

For the merge_group venue of axiom-operational-slice.yml, the cohort had 30
attempts, all 30 measured with 0 failed and 0 unknown, and all 30 exact and
successful. The workflow wall p50 was 321.0 s and p95 899.7 s. The critical
path p50 was 319.5 s and p95 898.2 s. The queue first-batch p50 was 2.0 s and
the handoff p50 was 83.0 s. The dominance observation was `NO_DOMINANCE`.

For the pull_request venue of admission-gate-v2.yml, the cohort had 30
attempts: 28 measured, 0 failed and 2 unknown, with 27 exact and successful.
The workflow wall p50 was 256.0 s and p95 314.6 s. The critical path p50 was
254.0 s and p95 304.7 s. The queue first-batch p50 was 2.0 s and the handoff
p50 was 73.0 s. The dominance observation was `NO_DOMINANCE`.

For the pull_request venue of axiom-operational-slice.yml, the cohort had 30
attempts: 28 measured, 0 failed and 2 unknown, with 28 exact and successful.
The workflow wall p50 was 354.0 s and p95 860.6 s. The critical path p50 was
352.0 s and p95 858.6 s. The queue first-batch p50 was 2.0 s and the handoff
p50 was 94.5 s. The dominance observation was `NO_DOMINANCE`.

For the push_main venue of axiom-operational-slice.yml, the cohort had 30
attempts, all 30 measured with 0 failed and 0 unknown, and all 30 exact and
successful. The workflow wall p50 was 743.0 s and p95 1023.5 s. The critical
path p50 was 741.0 s and p95 1021.5 s. The queue first-batch p50 was 2.0 s and
the handoff p50 was 438.0 s. The dominance observation was `NO_DOMINANCE`.

The merge_group and push_main venues use YAML read at the run's `head_sha` with
the recorded blob sha equal to the git blob sha of the fetched text, marked
`EXACT_HEAD_SHA`. The pull_request venue uses the PR head and base blob
equality rule, marked `PR_HEAD_BASE_BLOB_EQUAL`. The two unknown attempts in
each pull_request report are runs 51877489360 and 51876698566 for
admission-gate and runs 51877488897 and 51876698210 for
axiom-operational-slice, all at heads of pull request 1590, which edited the
workflow: the blob at the head differs from the blob at the base, so the
executed merge-ref YAML is not proven identical and the attempt is refused,
never substituted.

The merge_group admission-gate report has 17 attempts with a negative weight
for the skipped `anchor-resolve` record. All of them stay MEASURED with the
anomaly recorded. For example, run 52002795091 has wall 278 s and critical
path 276 s through `anchor-resolve` and `admission-check`, with an
`anchor-resolve` weight of minus 1 s.

## 4. Per-bucket statistics

The following lists give, per venue and workflow, each bucket's count of
attempts where it sits on the canonical critical path, then the p50 and p95 of
its weight, its total float and its structural saving cap in seconds.

For merge_group admission-gate-v2.yml with 30 exact attempts:

- admission-check was on the critical path in all 30 attempts; weight was 3.0 s p50 and 5.0 s p95, float 0.0 s p50 and 0.0 s p95, saving cap 3.0 s p50 and 5.0 s p95.
- anchor-resolve was on the critical path in all 30 attempts; weight was -1.0 s p50 and 0.0 s p95, float 0.0 s at both percentiles, saving cap 0.0 s at both.
- attest was on the critical path in 0 attempts; weight was 207.5 s p50 and 252.1 s p95, float 18.0 s p50 and 28.6 s p95, saving cap 0.0 s at both.
- closure-deriver was on the critical path in 0 attempts; weight was 26.0 s p50 and 36.0 s p95, float 2.0 s p50 and 49.6 s p95, saving cap 0.0 s at both.
- gateway was on the critical path in 0 attempts; weight was 364.5 s p50 and 389.6 s p95, float 4.0 s p50 and 54.5 s p95, saving cap 0.0 s at both.
- mint-prepare was on the critical path in 20 attempts; weight was 20.5 s p50 and 32.6 s p95, float 0.0 s p50 and 1.0 s p95, saving cap 0.0 s at both.
- mint-publish was on the critical path in 18 attempts; weight was 25.5 s p50 and 35.0 s p95, float 0.0 s p50 and 1.0 s p95, saving cap 0.0 s at both.
- verdict was on the critical path in 28 attempts; weight was 32.0 s p50 and 49.5 s p95, float 0.0 s p50 and 0.5 s p95, saving cap 0.0 s at both.

For merge_group axiom-operational-slice.yml with 30 exact attempts:

- axiom-operational-slice was on the critical path in 17 attempts; weight was 196.5 s p50 and 266.8 s p95, float 0.0 s p50 and 19.0 s p95, saving cap 0.0 s at both.
- func-first-oracle was on the critical path in 19 attempts; weight was 217.5 s p50 and 891.6 s p95, float 0.0 s p50 and 22.3 s p95, saving cap 0.0 s at both.
- kani-c3-refutation was on the critical path in 19 attempts; weight was 139.5 s p50 and 164.1 s p95, float 0.0 s p50 and 16.1 s p95, saving cap 0.0 s p50 and 8.2 s p95.
- readiness-payload was on the critical path in 0 attempts; weight was 97.5 s p50 and 112.7 s p95, float 2.0 s p50 and 21.0 s p95, saving cap 0.0 s at both.
- readiness-tests was on the critical path in 18 attempts; weight was 244.0 s p50 and 303.8 s p95, float 0.0 s p50 and 18.1 s p95, saving cap 0.0 s at both.
- readiness-verdict was on the critical path in all 30 attempts; weight was 5.5 s p50 and 10.0 s p95, float 0.0 s at both, saving cap 5.5 s p50 and 10.0 s p95.
- static-gates was on the critical path in 22 attempts; weight was 226.5 s p50 and 261.6 s p95, float 0.0 s p50 and 16.0 s p95, saving cap 0.0 s p50 and 1.0 s p95.

For push_main axiom-operational-slice.yml with 30 exact attempts:

- func-first-oracle was on the critical path in 20 attempts; weight was 735.0 s p50 and 1016.9 s p95, float 0.0 s p50 and 1.0 s p95, saving cap 0.0 s at both.
- readiness-tests was on the critical path in 21 attempts; weight was 213.5 s p50 and 266.1 s p95, float 0.0 s p50 and 1.0 s p95, saving cap 0.0 s at both.
- static-gates was on the critical path in 25 attempts; weight was 215.0 s p50 and 258.9 s p95, float 0.0 s p50 and 1.0 s p95, saving cap 0.0 s p50 and 1.0 s p95.
- axiom-operational-slice was on the critical path in 18 attempts; weight was 173.0 s p50 and 216.1 s p95, float 0.0 s p50 and 1.0 s p95, saving cap 0.0 s at both.
- kani-c3-refutation was on the critical path in 19 attempts; weight was 139.0 s p50 and 162.1 s p95, float 0.0 s p50 and 1.0 s p95, saving cap 0.0 s at both.
- readiness-payload was on the critical path in 0 attempts; weight was 98.5 s p50 and 112.3 s p95, float 2.0 s p50 and 3.0 s p95, saving cap 0.0 s at both.
- readiness-verdict was on the critical path in all 30 attempts; weight was 6.0 s p50 and 9.5 s p95, float 0.0 s at both, saving cap 6.0 s p50 and 9.5 s p95.

For the pull_request venue of admission-gate-v2.yml with 27 exact attempts,
the saving cap p50 was 3.0 s for admission-check and 4.0 s for anchor-resolve,
and 0.0 s for the other six buckets; the wall p50 was 256.0 s. For the
pull_request venue of axiom-operational-slice.yml with 28 exact attempts, the
saving cap p50 was 6.0 s for readiness-verdict and 0.0 s for the other six
buckets; the wall p50 was 354.0 s. Both follow the same pattern: the structural
saving cap of a bucket on the critical path is carried by the small tail
buckets, while the large work buckets have zero cap because a competing branch
or a join wait absorbs their weight.

## 5. Reading the profiles (what they do and do not say)

The saving cap is a structural bound with every edge observation held fixed.
It states how much the canonical critical path could fall if that one bucket's
weight became zero while the other buckets and all edge waits stayed as
observed. It is not a forecast and not an optimization target.

The critical path in admission-gate is the wait chain from `anchor-resolve` to
`admission-check`: anchor-resolve finished early and the gather job starts
after the last predecessor. Its length is set by the slowest predecessor branch
plus the handoff, so the large buckets (`gateway` and `attest`) show zero
saving cap and non-zero float; shrinking them further is absorbed by the join
wait, as the spec section 2.5 wait-chain reading describes.

In merge_group axiom-operational-slice the critical path alternates between
`func-first-oracle`, `readiness-tests`, `static-gates`, `kani-c3-refutation`
and the producer job, and no single bucket is on the path in 9 of 10 attempts;
that is what `NO_DOMINANCE` records. Its p95, about 900 s, is set by the
workflow-editing full-fallback oracle runs visible in the p95 weight of
func-first-oracle at 891.6 s.

On push_main the full-tree `func-first-oracle` at 735.0 s p50 dominates the
wall, matching the previously recorded 610 to 868 s range, with wall p50 at
743.0 s and p95 at 1023.5 s.

Queue first-batch p50 is between 0 and 2 s in every venue, and the dependency
handoff p50 is between 73 and 438 s. The two are different phenomena and are
never added.

These reports do not select an optimization target. Target selection remains
the last-finisher observation of `docs/spec/ci_critical_path_metric.md` section 6.

## 6. Reproduction

From WSL with Nim 2.2.10 at the canonical main commit and GET-only `gh api`
credentials, the profiler is built and run per venue as follows:

```
nim c --hints:off --path:src --path:tools/ci -o:/tmp/prof_main tools/ci/ci_critical_path_profile.nim
/tmp/prof_main --venue merge_group --workflow .github/workflows/admission-gate-v2.yml --limit 30 --out /tmp/prof_out
/tmp/prof_main --venue pull_request --workflow .github/workflows/admission-gate-v2.yml --limit 30 --out /tmp/prof_out_pr
/tmp/prof_main --venue push_main --workflow .github/workflows/axiom-operational-slice.yml --limit 30 --out /tmp/prof_out_push
```

The `--json` flag prints the report to stdout, and `--out DIR` writes
`ci_critical_path_profile_report.json` and `ci_critical_path_profile_report.md`.
Offline `--input bundle.json` reads a recorded snapshot and refuses any attempt
whose recorded blob sha is not the git blob sha of the supplied YAML.
