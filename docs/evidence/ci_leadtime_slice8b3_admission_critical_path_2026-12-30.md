# Slice 8B-3 evidence: admission-wide critical path reconciliation

Nature: measurement-only slice of the PR-to-main lead-time program. No
workflow, tool, policy, config, ruleset, required-context, or verdict change is
included. The measurements use the existing read-only GitHub API reporters
`tools/ci/ci_acceptance_collect.nim`, `tools/ci/ci_admission_observe.nim`, and
`tools/ci/ci_critical_path_profile.nim`. The snapshot was generated on
2026-12-30 (UTC timestamps in the reports are from 2026-12-29 evening).

## 1. Cohort, authority, and commands

The cohort was built from naturally occurring `merge_group` runs only, using
the canonical collector with boundary `064051b0` (the PR #1702 merge commit)
and `--window 20 --mode rolling`. The collector selected 9 post-boundary
entries and excluded 9 pre-boundary entries. All 9 entries are classified
`success`; there are zero unclassified entries, zero internal defects, zero
external-dependency blocks, and zero observation gaps. The collector acceptance
status is `INCOMPLETE` only because the requested window of 20 has a shortfall
of 11 (9 observed); `observation_complete` is true and the entries are usable
as an n=9 decision-floor measurement cohort, not as an acceptance or SLO
sample. The collector canonical admission-gate wall latency over these 9
entries has p50 388.0 s, mean 407.2 s, min 277 s, max 605 s.

The 9 natural merge_group candidates are PR 1703 (head `69df46a1`), PR 1705
(head `279752d3`), PR 1704 (head `0b97ee63`), PR 1706 (head `8253e570`),
PR 1707 (head `2e174c73`), PR 1708 (head `710601ed`), PR 1709 (head
`6dd8e9f0`), PR 1710 (head `7dbd8d00`), and PR 1711 (head `8f49571b`). A
separate 6-entry check with boundary `0b97ee63` selected PR 1706 through
PR 1711 and gave the same last-finisher ranking; the five Batch 16
push/workflow_dispatch runs are not part of either natural merge_group cohort.

Purity was checked over all 54 workflow runs (9 candidates times 6 workflows):
all 54 are `merge_group`, attempt 1, conclusion `success`, with matching
workflow path and head SHA. The live ruleset 27097366 context set equals the
policy set exactly: `admission-check`, `bsec-integrity`,
`generation-acceptance`, `publication-integrity`, `readiness-verdict`, and
`verify-trusted-writer-set`. The live API also confirms the producer
integration IDs: App 5795152 for `admission-check` and App 15368 for the five
Actions contexts. The observer authority equality compares context names; the
integration IDs were verified separately through the live API readback.

Reproduction commands (run from the worktree root with `PATH` including the
GitHub CLI shim):

```bash
nim c -d:release --hints:off --warnings:off --path:src \
  --nimcache:build/nimcache/8b3_collect -o:/tmp/8b3bin/ci_acceptance_collect \
  tools/ci/ci_acceptance_collect.nim
nim c -d:release --hints:off --warnings:off --path:src \
  --nimcache:build/nimcache/8b3_observe -o:/tmp/8b3bin/ci_admission_observe \
  tools/ci/ci_admission_observe.nim
nim c -d:release --hints:off --warnings:off --path:src \
  --nimcache:build/nimcache/8b3_profile -o:/tmp/8b3bin/ci_critical_path_profile \
  tools/ci/ci_critical_path_profile.nim

/tmp/8b3bin/ci_acceptance_collect --repo Archright/Axiom \
  --boundary 064051b00772e6635cd10b9b5656ed0d5a4cb8b8 \
  --window 20 --mode rolling --out /tmp/8b3sub/collect

/tmp/8b3bin/ci_admission_observe --repo Archright/Axiom \
  --cohort-from /tmp/8b3sub/collect/ci_acceptance_report.json \
  --ruleset 27097366 --out /tmp/8b3sub/admission

/tmp/8b3bin/ci_critical_path_profile --repo Archright/Axiom \
  --venue merge_group --workflow <workflow path> \
  --run <comma-separated merge_group run ids> --out /tmp/8b3sub/profile_<name>
```

The profile runs were executed for all six required workflows. The
admission-gate-v2 merge_group run ids were `52506485229`, `52508768103`,
`52509659370`, `52519040374`, `52531323191`, `52588704605`, `52592727243`,
`52595343574`, and `52599856985`; the other five workflow run ids came from
the observer report.

## 2. Admission-wide measurements (n=9)

The observer exited 0 with 9 observed candidates and 0 unknown candidates.
All six required contexts were bound to attempt-exact records for every
candidate.

- Phase statistics over 9 candidates: `T_queue` p50 18.0 s (p90 81.2, mean
  40.7, min 18, max 182); `T_verify` p50 324.0 s (p90 490.0, mean 368.6,
  min 294, max 654); `T_publication` p50 22.0 s (p90 149.4, mean 59.1,
  min 0, max 151); `T_ready` p50 413.0 s (p90 692.0, mean 468.3, min 324,
  max 836); `T_merge` p50 21.0 s (p90 23.0, mean 18.8, min 5, max 23);
  `T_admission` p50 435.0 s (p90 714.6, mean 487.1, min 343, max 857).
- Last-finishing required context counts: `admission-check` 5 of 9,
  `readiness-verdict` 3 of 9, and `publication-integrity` 1 of 9. The
  App-published `admission-check` check-run spans the admission-gate
  workflow and completes when the Admission App publishes its verdict; it is
  not a short job of its own.
- Per-candidate last finisher and margin over the next-finishing context:
  PR 1703 ended with `admission-check` (151 s margin; phases queue/verify/
  publication/merge 56/449/151/23 s); PR 1705 ended with
  `readiness-verdict` (22 s margin; 18/306/0/19); PR 1704 ended with
  `readiness-verdict` (43 s margin; 182/654/0/21); PR 1706 ended with
  `admission-check` (101 s margin; 18/294/101/22); PR 1707 ended with
  `admission-check` (149 s margin; 18/299/149/20); PR 1708 ended with
  `publication-integrity` (1 s margin over `admission-check`; 18/324/0/15);
  PR 1709 ended with `admission-check` (22 s margin; 18/318/22/5); PR 1710
  ended with `admission-check` (109 s margin; 19/327/109/23); PR 1711 ended
  with `readiness-verdict` (53 s margin; 19/346/0/21).
- Derived last-minus-second-last completion margin across the 9 candidates:
  median 53 s, range 1 to 151 s. The App verdict context completed after the
  last Actions-produced general context in 5 of 9 candidates (by +22 to
  +151 s) and before it in 4 of 9 candidates (by -1 to -54 s). This margin
  is derived from the observer check-run timestamps; neither reporter emits a
  cross-context admission headroom field.
- `T_publication` is the App-verdict tail after the last Actions-produced
  required context, not the wall of the `publication-integrity` workflow. In
  PR 1708 it is 0 s because `publication-integrity` itself was the last
  general context, and its 1 s margin over `admission-check` is the entire
  admission headroom in that sample.

## 3. Per-workflow profiles (n=9)

All six profiles exited 0 with 9 attempts, 9 measured, 9 exact, 9 exact
successful, 0 failed, 0 unknown, and 0 lower-bound attempts. Because n=9 is
below the n=20 floor, p95 is `INCOMPLETE` for every workflow and dominance is
`INCOMPLETE`; no p95, dominance, or SLO claim is made.

- `admission-gate-v2.yml`: wall p50 388.0 s (min 277, max 605); exact
  critical path p50 386.0 s (min 275, max 603); first-batch queue p50 0.0 s
  (9 samples, max 0); handoff p50 73.5 s (162 samples over 9 runs, min 0,
  max 599). The canonical critical path is the wait chain `anchor-resolve ->
  admission-check` with edge wait p50 384.0 s (min 271, max 599) and 9/9
  binding. Node weights include `gateway` p50 331 s (min 44, max 458),
  `attest` p50 221 s, `verdict` p50 40 s, `closure-deriver` p50 25 s,
  `mint-prepare` and `mint-publish` p50 22 s, and `admission-check` p50 3 s.
  The only node saving cap above zero is `admission-check` at 3 s; `gateway`
  and `attest` carry float p50 19 s and 16 s respectively and their edges to
  `admission-check` are non-binding in 0/9 runs (slack p50 19 s and 16 s).
  The 6 runs with the negative `anchor-resolve` node span are the allowed
  skipped-record anomaly recorded by the metric erratum; the other 3 runs are
  in the plain `UNKNOWN` mode row because admission-gate has no
  func-first-oracle log to read a scope mode from.
- `publication-integrity.yml`: wall p50 290.0 s (min 243, max 446); exact
  critical path p50 288.0 s (min 242, max 444); first-batch queue p50 2.0 s
  (63 samples over 9 runs, min 1, max 105); handoff p50 239.5 s (72 samples
  over 9 runs, min 0, max 384). The heaviest job is `license-scan-shards`
  with weight p50 246 s (min 207, max 379), float p50 2 s, saving cap 0, and
  0/9 critical-path membership; the final `publication-integrity` job has
  weight p50 23 s and saving cap 23 s and is critical in 9/9 runs. Binding
  fan-in edges into the final job are led by `secret-scan` (8/9, wait p50
  243 s), `dependency-scan` and `nlid` (7/9 each, wait p50 249 s and 252 s),
  and `provenance`, `sbom`, `script-scan` (6/9 each); the
  `license-scan-shards -> license-scan` edge is 9/9 binding, while
  `license-scan -> publication-integrity` is 0/9 binding with slack p50 2 s.
- `axiom-operational-slice.yml`: wall p50 315.0 s (min 290, max 650); exact
  critical path p50 312.0 s (min 289, max 648); first-batch queue p50 2.0 s
  (45 samples, max 36); handoff p50 92.0 s (63 samples, max 451). Mode rows
  separate 7 scoped runs (wall p50 315.0 s, range 290 to 343; exact critical
  path p50 312.0 s) from 2 full-fallback runs (wall p50 476.5 s, range 303
  to 650; exact critical path p50 474.5 s). The 650 s full-fallback run is
  PR 1704 (a judge-changing PR before slice 8B-2), and the 303 s run is PR
  1708 (slice 8B-2 activation, full-fallback because the workflow changed).
  Node weights include `readiness-tests` p50 256 s, `static-gates` 227 s,
  `axiom-operational-slice` 177 s, `kani-c3-refutation` 161 s,
  `func-first-oracle` 157 s, `readiness-payload` 100 s, and
  `readiness-verdict` 8 s; the only saving cap above zero is
  `readiness-verdict` at 8 s (critical in 9/9 runs). Binding edges into
  `readiness-verdict` are `kani-c3-refutation` 7/9 (wait p50 133 s),
  `static-gates` 7/9 (wait p50 96 s), `axiom-operational-slice` 5/9,
  `func-first-oracle` 5/9, and `readiness-tests` 4/9;
  `readiness-payload` is critical in 0/9 runs with float p50 3 s.
- `bsec-integrity.yml`: wall p50 83.0 s (min 70, max 100); exact critical
  path p50 83.0 s; first-batch queue p50 2.0 s; no handoff edges.
- `generation-acceptance.yml`: wall p50 19.0 s (min 15, max 44); exact
  critical path p50 19.0 s; first-batch queue p50 2.0 s; no handoff edges.
- `trusted-writer-set.yml`: wall p50 21.0 s (min 16, max 27); exact critical
  path p50 21.0 s; first-batch queue p50 2.0 s; no handoff edges.

## 4. Publication-integrity shard spread check

The user's shard chart was checked against the merge_group run `52588703965`
(PR 1708). ScanCode's internal log timing (`scan:` line to summary) is
175.90 s, 153.88 s, 203.38 s, 118.56 s, and 215.04 s for shards 0 through 4;
the chart values 176.2, 154.1, 203.7, 118.7, and 215.3 s match those internal
timings within about 0.3 s. The GitHub step windows are 182 s, 159 s, 209 s,
124 s, and 221 s because they include about 5 to 6 s of staging and
self-check around ScanCode; the max-min spread is 96.5 s internal and 97 s
step-level.

At commit `710601ed`, the workflow's deterministic LPT partition produces
7,504 scannable files with shard file counts 1500, 1501, 1501, 1501, and
1501, raw byte totals 20,803,423, 20,787,039, 20,787,037, 20,787,037, and
20,787,038, and predicted weights (bytes plus the fixed 16 KiB per file)
45,379,423, 45,379,423, 45,379,421, 45,379,421, and 45,379,422. The predicted
weights differ by at most 2 bytes, while the actual ScanCode scan times vary
by about 96.5 s. This confirms that the current file-size-plus-fixed-cost
cost model does not predict per-shard ScanCode cost well; the fixed 16 KiB
term `C=16384` is already present in the workflow (landed by PR #612, commit
`f40b03f4`), so an "add a fixed cost" proposal is not a new change. Prior
design evidence for issue #600 estimated only about 0 to 30 s of tail gain
from further weighting and noted that host variance dominates the observed
spread; prior merge_group evidence also found publication-integrity was not
the cycle pole in 11 post-6A cycles (admission-gate 6, axiom-operational-slice
5) and finished before the landing-critical workflow in 20 of 20 measured
batches.

## 5. External documentation verification

Official GitHub, Git, and GNU documentation (checked through Context7 and the
public docs) supports the measurement method and records these caveats:

- GitHub REST check-runs: `GET /repos/{owner}/{repo}/commits/{ref}/check-runs`
  defaults to `filter=latest` and accepts `filter=all`; `per_page` is capped
  at 100 and results are limited to the 1,000 most recent check suites, so
  pagination and suite traversal matter at large scale. Only GitHub Apps
  create or update check runs; `started_at` and `completed_at` are nullable
  app-reported timestamps, and required checks match the context name plus an
  optional source integration ID. The observer requests `filter=all` and binds
  attempt-exact jobs through `check_run_url`; the live ruleset readback
  confirms the app IDs.
- GitHub Actions runs and jobs: `GET /actions/runs` supports `event`,
  `head_sha`, and `created` filters (with a 1,000-result cap per filtered
  search); `GET /actions/runs/{run_id}/attempts/{attempt_number}/jobs`
  returns attempt-exact jobs carrying `check_run_url`, `created_at`,
  `started_at`, `completed_at`, `head_sha`, and `run_attempt`. The parent run
  object's `run_attempt` is the current counter, but the job object's
  `run_attempt` is the job's own attempt; the observer uses the attempt-exact
  endpoint and check-run binding, not the parent counter. `merge_group` runs
  use the merge-group SHA and a `gh-readonly-queue` branch; all 54 cohort runs
  match that shape.
- GitHub Actions concurrency: official docs confirm at most one running and
  one pending run per concurrency group by default, and a newly queued run
  replaces an existing pending run unless the optional `queue` setting is
  used. This explains the single cancelled queued dispatch observed during the
  Batch 16 repeat-sample work and reinforces keeping workflow_dispatch out of
  the natural merge_group cohort.
- Rulesets and merge queue: `GET /repos/{owner}/{repo}/rulesets/{ruleset_id}`
  returns `required_status_checks` entries with `context` and optional
  `integration_id`; rulesets and branch protection can aggregate, so the
  Axiom policy/ruleset equality check is a repository authority check rather
  than a generic platform assumption. `merge_group` is a separate event that
  workflows must trigger for merge-queue required checks to be reported.
- Cache and artifacts: GitHub docs state cache contents are not signed or
  verified, caches can be evicted, and key matching falls back to prefix
  matches unless the exact key hits (the `cache-hit` output is true only for
  an exact match). Artifacts in upload-artifact v4+ are immutable and
  name-unique per run, with an explicit overwrite mode that creates a new
  artifact. These semantics support keeping the pip wheel cache separate from
  ScanCode results and never treating a scan-result cache as evidence.
- Git and Coreutils: `git ls-tree -r -l` emits mode, type, object, size, and
  path (the path may contain spaces and is quoted unless `-z` is used);
  descending-size LPT is deterministic only with explicit tie-breaking, which
  the workflow supplies through its sort order and lowest-shard-index rule.
  GNU `sort`, `comm`, and `uniq` are deterministic for fixed input when the
  locale is pinned (`LC_ALL=C`), as the workflow does.
- Repo-specific choices: the n>=5 decision floor, n>=20 SLO floor, natural
  merge_group cohort rule, and last-finisher target selector come from
  Axiom's `docs/spec/ci_critical_path_metric.md`, not from GitHub platform
  documentation. No official platform threshold or target selector exists.

## 6. Refutation corrections and authority notes

- The claim that publication-integrity is the likely recurring admission
  bottleneck is not supported by the natural merge_group cohort. In n=9,
  `admission-check` is the last finisher in 5 of 9 candidates,
  `readiness-verdict` in 3 of 9, and `publication-integrity` in only 1 of 9
  (by 1 s over `admission-check` and 4 s over the admission-gate workflow).
  The 6-entry subset from boundary `0b97ee63` gives the same ranking
  (admission-check 4, readiness-verdict 1, publication-integrity 1). In the
  one sample where publication-integrity was last, eliminating the entire
  97 s shard spread could move the admission wall by at most 1 s because
  `admission-check` still completed at 18:49:15Z, one second earlier.
- The single 2026-12-29 sample where AOS `readiness-verdict` finished before
  admission-gate and publication-integrity is real (PR 1708), but it is not
  the general case: readiness-verdict was last in 3 of 9 candidates and
  admission-check was last in 5 of 9.
- The five Batch 16 push/workflow_dispatch runs are a separate venue/cohort
  for oracle performance validation; they are not pooled into this natural
  merge_group admission cohort, and no venue pooling is performed.
- Tool limitation found without modifying code: `ci_admission_observe --pr`
  does not populate head SHAs and returns all-UNKNOWN with "cohort entry
  carries no head_sha"; this slice uses the supported `--cohort-from` path
  from `ci_acceptance_collect`. The profiler also excludes runs with
  `run_attempt != 1`, while the metric spec says terminal attempt; all 54
  runs in this cohort are attempt 1, so the measurements are unaffected, and
  the divergence is recorded for a separate tool correction.
- Authority and invariant check: `publication_report` remains the single
  verdict authority inside publication-integrity, with
  `publication_license_eval` as the license-dimension evaluator. The gate
  requires all scannable paths exactly once (cross-shard duplicates and
  missing paths fail closed); ScanCode results are never cached, only
  hash-pinned wheels are cached; the ScanCode version and lock remain pinned.
  The current normative spec pins exactly 5 shards, so changing the count
  would require coordinated matrix, LPT `n`, merge count assertion, spec, and
  test changes; it is not a security authority change, but it is not done in
  this measurement slice.
- Readiness E2E memo claims were verified: production workflow does not
  enable `AXIOM_READINESS_E2E_MEMO`; the memo identity hashes the E2E test
  source, the `bin/ax` binary, compile profile, and Nim version but not Lean
  or Z3 versions; the memo file is job-local and is not shared across jobs;
  only a PASS result with matching identity is reusable. The five stated
  prerequisites are accurate. Readiness is not selected as the next target
  by the current last-finisher observation.

## 7. Next-target decision

The metric spec selects the optimization target from last-finisher
observation, not from per-workflow critical path seconds. On this n=9
decision-floor natural merge_group cohort, the most frequent last finisher is
`admission-check` (5 of 9), which is the Admission App verdict check-run
covering the admission-gate workflow, followed by `readiness-verdict` (3 of
9); publication-integrity is last in only 1 of 9. The admission-gate workflow
also has the largest merge_group wall p50 (388.0 s) and exact critical path
p50 (386.0 s), ahead of axiom-operational-slice (315.0 s) and
publication-integrity (290.0 s).

Therefore the next investigation and optimization target is the
admission-gate / App `admission-check` path, with the readiness-verdict join
as the secondary target. PI-1 license-scan partition optimization is deferred
rather than started: the current last-finisher data do not support it as the
next admission-wall lever, `C=16384` is already implemented, and the
publication-integrity workflow has 5 to 364 s of slack (median 129 s) in 8 of
9 candidates; in the remaining one (PR 1708) it was last by only 1 s over
`admission-check`.
The readiness E2E memo/cache work remains a later candidate. Slice 8D, slice
8E, and the Next-lever B, C, and D items are not started. Any next
implementation slice requires its own Authority Preflight, and the natural
merge_group cohort should be expanded toward n>=20 before any SLO, p95, or
dominance claim.
