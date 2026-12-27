# Slice 7 evidence: lead-time cohorts after the 6A parallel ARM64 gateway mint (2026-12-27)

Nature: measurement evidence for slice 7 of the PR-to-main lead-time program.
No workflow, judge, threshold, ruleset, or required-context change is part of
this slice. Every number below is copied from the GitHub Actions API, the
pull-request timeline API, or the critical-path profiler report collected on
2026-12-27 between 11:52Z and 12:50Z. Percentiles are nearest-rank linear
interpolation over the stated sample; a p95 is reported only when the sample
has at least 20 observations, and otherwise the cell says INCOMPLETE with the
sample size. The five cohorts requested for this slice are kept separate and
are never pooled into one wall time.

## 1. Measurement frame

The 6A parallel ARM64 gateway mint landed in pull request 1651 (merge commit
`da3587c6f10f4fa41adfc4e9c4fe555c436aa23d`, 2026-12-27T10:59:51Z). Three
merge_group cycles exist for trees that contain 6A:

- `52097217479` on tree `da3587c6f`, ARM gateway build executed, admission
  gate wall 477 s, critical path 475 s, gateway node weight 362 s with 51 s
  of float.
- `52101395439` on tree `12458caf2`, a docs-only evidence tree, ARM gateway
  build skipped, admission gate wall 306 s, critical path 304 s, gateway
  node weight 54 s.
- `52104362543` on tree `ad9b94127`, ARM gateway build executed, admission
  gate wall 434 s, critical path 432 s, gateway node weight 360 s with 17 s
  of float.

Only two of those cycles execute the ARM build, so no post-6A p50 or p95 is
claimed for any cohort. The rule that no further optimization pull request is
opened before a stable post-6A distribution exists (at least 20 observations
where a tail is quoted) stands. The pre-6A rows below are the reference
distribution, not a post-6A result.

## 2. Cohort A: merge_group ARM gateway execution

Source: jobs of the 45 most recent attempt-1 completed merge_group
admission-gate runs, filtered to runs where `gateway / candidate-build-arm`
ran (not skipped). The pre-6A group has 37 runs from 2026-12-26T05:49Z to
2026-12-27T10:40Z. The post-6A group has 2 runs as listed above.

- Pre-6A `candidate-build-arm` job wall: p50 215.0 s, p95 225.2 s, min
  151 s, max 230 s.
- Pre-6A step 4 "Compile candidate (arm, once) + manifest": p50 194.0 s,
  p95 204.0 s, min 131 s, max 204 s. Step 3 toolchain setup: p50 12.0 s,
  p95 18.0 s.
- Pre-6A tail from candidate-build-arm completion to the last
  `gateway / gateway-shard` completion: p50 92.0 s, p95 111.4 s, min 70 s,
  max 113 s. The 8 shard job walls together (296 observations): p50 40.0 s,
  p95 92.2 s.
- Post-6A rows: run `52097217479` candidate job 200 s, compile step 168 s,
  tail 95 s; run `52104362543` candidate job 186 s, compile step 169 s,
  tail 112 s. The run `52101395439` tree skipped the ARM build, so it is
  excluded from this cohort.

The post-6A compile step is 168 s and 169 s against a pre-6A median of
194 s. With two observations this is consistent with the local 22 s saving
recorded in slice 6A and nothing stronger; the job wall and the shard tail
show no clear change. The gateway node was not on the exact critical path in
either post-6A run (float 51 s and 17 s).

## 3. Cohort B: merge_group ARM-skipped path (publication integrity, license scan, checkout)

Source: jobs of the 30 most recent attempt-1 completed merge_group
`publication-integrity` runs (2026-12-19T13:40Z to 2026-12-27T11:52Z).

- `license-scan-shards` job walls across all 5 shards (150 observations):
  p50 154.0 s, p95 215.6 s, min 103 s, max 238 s.
- Shard 0 job wall (30 observations): p50 201.0 s, p95 250.3 s, min 154 s,
  max 255 s. The scan step of shard 0: p50 168.5 s, p95 211.6 s, min 129 s,
  max 216 s. The checkout step of shard 0: p50 4.0 s, p95 6.0 s, min 3 s,
  max 7 s. The tool setup step is 14 s to 23 s across the inspected runs.
- The aggregate `publication-integrity` job wall: p50 22.0 s, p95 31.6 s,
  min 13 s, max 34 s.
- The three post-6A cycles: run `52104362110` shard 0 wall 175 s, scan
  141 s, checkout 6 s; run `52101395103` shard 0 wall 196 s, scan 163 s,
  checkout 4 s; run `52097217134` shard 0 wall 195 s, scan 161 s, checkout
  5 s.

The license scan compute dominates this path (scan step p50 168.5 s of the
201.0 s shard job wall), and neither the 6A change nor the skipped-ARM
selector touches it. A reuse of this result would require matching source
tree, license policy, scanner and version, configuration, and the exact input
file set; that is a separate design question and is not changed here.

## 4. Cohort C: pull-request head stage

Source: jobs of the 45 most recent attempt-1 completed pull_request runs of
`axiom-operational-slice.yml` and `admission-gate-v2.yml`, collected for the
last merged pull requests.

- `readiness-verdict` job wall in the operational slice workflow (43
  observations): p50 6.0 s, p95 9.0 s, min 3 s, max 10 s. From
  `readiness-verdict` start to the run `updated_at`: p50 6.0 s, p95 10.0 s.
- `gateway / ci-bootstrap` job wall in the admission gate workflow (44
  observations, all successful): p50 158.5 s, p95 190.7 s, min 122 s,
  max 198 s. Toolchain setup step: p50 21.5 s, p95 29.0 s. Checkout step:
  p50 4.0 s, p95 7.0 s.
- The x64 `ax` compile work inside `ci-bootstrap` (step 8 "Compile bootstrap
  artifacts" plus step 9 "Verify and record the x64 PR candidate
  compilation"): p50 113.0 s, p95 146.6 s, min 89 s, max 153 s over 44
  observations.
- Split by the S5 supply-reuse outcome: on 15 runs step 8 was skipped (at
  most 2 s) and step 9 compiled the candidate `ax` in p50 102.0 s, min 89 s,
  max 144 s (p95 INCOMPLETE, n=15). On 29 runs step 8 compiled `ax` in
  p50 115.0 s, p95 147.6 s, min 93 s, max 153 s, and step 9 verified it in
  at most 1 s. Example: run `52103771644` (head `464a016af`) took step 8
  0 s and step 9 139 s; run `52094200637` (head `93c40c618`) took step 8
  146 s and step 9 1 s.

The candidate `ax` compile runs on every pull request on both paths: reuse
skips the base recompile but the job deletes the reused binary and compiles
the candidate identity again. That matches the authoritative PR
candidate-compilation contract recorded as residual 8 in the plan.

## 5. Cohort D: whole pull request, created to merged

Source: `pulls?state=closed` for the 35 most recently merged pull requests
(2026-12-26T17:29Z to 2026-12-27T11:59Z); the pull-request `created_at` is
the creation time.

- Created to merged, last 35 merged pull requests: n=35, p50 850.0 s,
  p95 1887.2 s, min 678 s, max 3828 s. The maximum is pull request 1651,
  which includes a static-gates failure and amendment, one failed
  merge_group run, and a re-entry of the queue.
- Merged since 2026-12-27T00:00Z: n=23, p50 842.0 s, p95 2441.6 s.
- Merged before 2026-12-27T00:00Z within the sample: n=12, p50 879.5 s
  (p95 INCOMPLETE, n=12).

## 6. Cohort E: merge wait

Source: the same 35 merged pull requests, the issue timeline events
`added_to_merge_queue` and `merged`, and the check-runs of the merged head.
The "last required check" is the latest completion among `readiness-verdict`,
`publication-integrity`, `bsec-integrity`, `generation-acceptance`,
`verify-trusted-writer-set`, and the App `admission-check`.

- Last required check completed to merged: n=35, p50 503.0 s,
  p95 1004.5 s, min 330 s, max 2143 s.
- Last required check completed to `added_to_merge_queue`: n=35, p50 16.0 s,
  p95 73.5 s, min 4 s, max 148 s.
- Enqueue to merged (queue wait, merge_group cycle, and the native MERGE):
  n=35, p50 485.0 s, p95 927.4 s, min 308 s, max 2083 s.

The wait after the queue entry is the larger part of the merge wait. It is
the sum of the GitHub queue scheduling, the merge_group workflows, and the
merge; this cohort does not separate those three terms.

## 7. Profiler cohorts (read-only GET, profiler v2)

The critical-path profiler was run against two merge_group workflows with a
limit of 45 attempt-1 completed runs each, on 2026-12-27 from WSL.

- `admission-gate-v2.yml`, merge_group venue: 45 attempts, 45 measured,
  44 exact successful critical paths, 1 failed run (`52094637693`, wall
  854 s). Wall p50 433.0 s, p95 489.6 s, min 256 s, max 854 s. Exact
  critical path p50 431.0 s, p95 487.8 s. `queue_first_batch` n=44,
  p50 0.0 s, p95 0.0 s (single-entry batches). `queue_handoff` n=792,
  p50 134.0 s, p95 419.45 s. Dominance status NO_DOMINANCE.
- Node weights in that cohort: admission-check p50 3.0 s; attest p50
  211.0 s, p95 257.2 s, critical-path count 0, saving cap 0; gateway
  p50 362.0 s, p95 397.6 s, critical-path count 0, saving cap 0, float
  p50 18.0 s, p95 23.8 s; closure-deriver p50 28.0 s, p95 36.0 s;
  mint-prepare p50 20.0 s, p95 34.0 s, binding edge 32/44; mint-publish
  p50 26.0 s, p95 38.4 s, binding edge 27/44; verdict p50 36.0 s, p95
  52.2 s, binding edge 42/44.
- Binding edges: `anchor-resolve` to `admission-check` binds 44 of 44
  successful runs with wait p50 423.5 s, p95 479.55 s; the `gateway` node
  binds to `admission-check` in 0 of 44 runs with join slack p50 4.0 s,
  p95 47.1 s. This means the gateway lane tail is within float of the
  longest lane and is not the pole in the sampled distribution.
- `axiom-operational-slice.yml`, merge_group venue: 45 attempts, 45 exact
  successful, wall p50 312.0 s, p95 724.2 s, min 241 s, max 776 s.
  `queue_first_batch` n=225, p50 2.0 s, p95 20.6 s. `queue_handoff` n=315,
  p50 77.0 s, p95 444.7 s. Dominance status NO_DOMINANCE.

The pull_request venue profiler run did not complete within the session
because the WSL `gh` shim stalled on a paginated request; the pull-request
cohorts in sections 4 to 6 come from the Actions jobs and timeline APIs on
Windows instead. A push_main profile was not collected in this slice.
Follow-up: `docs/evidence/ci_leadtime_slice7b_measurement_2026-12-27.md`
records the completed pull_request and push_main profiler runs, the seven
post-6A merge_group cycles, and the failure-rework classification; where a
window differs, the slice 7b numbers supersede the rows above.

## 8. Reading of the numbers

- The merge_group ARM gateway compile is shorter on the two post-6A runs
  (168 s, 169 s against a 194 s pre-6A median) and remains inside the
  gateway node, which is off the exact critical path in both runs.
- The largest measured block in a typical merge_group admission-gate cycle
  remains the attest lane (p50 211 s) and the anchor-to-admission wait; the
  gateway node is not the pole of the admission gate.
- The PR head stage is dominated by `ci-bootstrap` (p50 158.5 s) and its
  x64 `ax` candidate compile (p50 113.0 s), which runs on every pull request.
- The merge wait after the queue entry (p50 485.0 s) is close to the whole
  merge_group critical path, so shortening the merge_group cycle is the most
  direct lever on the merge wait, but the merge_group cohort currently has
  only three post-6A cycles.
- The license scan of the ARM-skipped path is the second large block
  (shard job wall p50 201.0 s, scan step p50 168.5 s).

These are observations for the design work (ARM64 B-layer seed under
ADR-0025 Amendment B, PR x64 `ax` reuse, publication-integrity license scan
reuse); none of them is implemented in this pull request.

## 9. Slice 7 supplement: check-nim-theater in the pre-PR preflight

The first pull request run of slice 6C failed in the `static-gates` job
because the local helper did not run the theater scan. This slice adds
`check-nim-theater` as a required check of `tools/ci/pre_pr_preflight.nim`.

- The helper runs `check_nim_theater --allowlist
  tools/ci/nim_theater_allowlist.json src/ tests/ tools/`, the same
  invocation as the CI Makefile target. It uses `bin/check_nim_theater`
  when present, otherwise it compiles `tools/ci/check_nim_theater.nim` with
  the `nim` on `PATH` into a private temporary directory and removes it.
- A missing binary, allowlist, or compiler is a required-check FAIL, never a
  skip. Exit code 1 or any finding line is FAIL; exit code 0 with zero
  finding lines is PASS; any other exit is UNKNOWN.
- `tests/ci/test_pre_pr_preflight.nim` has 9 passing cases (7 before; two
  new cases pin finding-line extraction and the verdict mapping).
- On the committed branch in WSL with Nim 2.2.10, the helper reported all
  required checks PASS (whitespace, forbidden-extension, closure-anchor,
  callee-pin, check-nim-theater, docs-text, nlid) and
  `PASS_WITH_OPTIONAL_SKIP` overall because `reanchor_pin` and
  `preflight_script_scan` were not built. On the helper commit alone the nlid
  check returned `publication_script_eval: PASS (dimension=nlid, units=3,
  nonEnglish=0, unknown=0)`; on the two-commit branch it returned
  `publication_script_eval: PASS (dimension=nlid, units=30, nonEnglish=0,
  unknown=1)`.
- The helper stays local and advisory. It is not wired into CI, is not a
  required check, and holds no admission authority; a passing helper run is
  not CI evidence and does not replace `static-gates`, the App verdict, or
  the merge queue.
