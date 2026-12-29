# Slice 8B-1 evidence: shared-compiler probe batch feasibility (local, 4-CPU pinned)

Nature: local feasibility measurement for slice 8B-1 of the PR-to-main
lead-time program. This slice adds an opt-in, default-off batched probe
executor to `tools/ci/func_first_gate.nim` selected only by
`AXIOM_FUNC_FIRST_BATCH_COUNT=<n>` (n >= 2). Unset, empty, invalid or n < 2
keeps the unchanged standalone executor, which stays the default and
authoritative path. The slice does not change probe generation, candidate
enumeration, `ScopedFallbackExact`, the 14 failing probes, compiler version
or flags, the `discard_result_linter` import, judge verdict semantics,
baseline, evidence JSON schema, `.github/workflows/**`,
`config/policy/**`, ruleset, required contexts, merge queue, or any new CI
job/status context. CI wiring is explicitly out of scope for this slice.
All numbers below were measured locally on 2026-12-29 in WSL on a 16-core
host with every run pinned to 4 CPUs (`taskset -c 0-3`, `--jobs 4`), against
a fixture checkout of canonical main `3ccea70a8bbcc79fdd161bed05c0415294a88cce`
(1,323 modules under `src`, 14 standalone probe failures). Percentages and
ratios are computed from the named runs; no percentile is claimed beyond the
stated samples.

## 1. What the slice implements

- `tools/ci/func_first_gate.nim`:
  - `AXIOM_FUNC_FIRST_BATCH_COUNT=<n>` with n >= 2 selects
    `runProbesBatched`; any other value keeps `runProbesDetailed`
    (`batchCountEnabled`, `runProbesWithBatch`). Both the full-tree `run`
    and the two scoped probe calls (`scoped_base`, `scoped_cand`) go through
    the switch.
  - `classifyProbeResults` is the single judgment implementation shared by
    both executors (`runProbesDetailed` keeps its process loop and then
    calls it; the batched path calls it on accepted results), so both paths
    reach the verdict through the same code.
  - `batchGroups` is a deterministic contiguous partition of the probe jobs
    (no completion-order dependence).
  - Each batch is a generated root module that `import`s generated wrapper
    modules; each wrapper `static echo`s an
    `AXIOM_FUNC_FIRST_BATCH_BEGIN\t<boundary>` marker, then `import`s the
    unchanged standalone probe module (never `include`s it, so each probe
    keeps its own module namespace, `isMainModule` value, and compile-time
    behavior), then `static echo`s the closing
    `AXIOM_FUNC_FIRST_BATCH_END\t<boundary>` marker. `buildProbeSource` is
    unchanged; markers live only in the wrapper.
  - A batch process runs `nim check` with the identical `oracleFlags` set
    (same pinned Nim 2.2.10, same flags including `--errorMax:20` and
    `--import:core/lint/discard_result_linter`, same package paths), plus
    `--path:<probeRoot>` and `--path:<batchDir>`, with stdout/stderr
    redirected to a file (`batch.log`) rather than a pipe.
  - Acceptance is fail-closed and whole-batch: the process must exit 0, every
    expected slot must produce exactly one ordered BEGIN/END marker pair in
    that batch's output (`extractProbeSegments`), and every segment must pass
    the same `validateProbeOutput` integrity check a standalone probe passes.
    Any failure (nonzero exit, timeout, missing/duplicated/reordered marker,
    validation failure, output noise inside a segment) discards every partial
    row of that batch and restores that batch's jobs individually through the
    unchanged `runProbesDetailed` with the same timeout; a fallback timeout or
    any fallback indeterminate result propagates as indeterminate (fail-closed,
    exit 2). Untouched slots keep the sentinel `-999` until a batch is accepted,
    so a rejected batch can never contribute a row.
  - Jobs whose include closure contains a bare import resolvable only beside
    that module (the local-parent-path set, 29 modules on the measured tree)
    stay standalone, because a standalone probe adds the job module's parent
    directory to `--path` while a batch shares one `--path` set. Import
    resolution is therefore unchanged.
  - Batch timing is recorded only as non-authoritative `probe_calls` entries
    (`<tag>_batch`, `<tag>_fallback`) when `AXIOM_FUNC_FIRST_TIMING=1`; the
    `axiom.func-first-timing.v1` schema is unchanged and the judge remains
    silent without the env.
- `tests/unit/func_first_gate_test.nim`: 7 new tests (59 OK total, 0
  failed) covering switch parsing, contiguous partition determinism and full
  coverage, segment extraction (missing, duplicate, reordered, foreign
  marker), batch == standalone equality with a failed-batch recovery and
  repeat determinism, forged-row fail-closed on both executors (no forged row
  reaches indeterminate output), failures at first/middle/last positions and
  multiple failing batches with import order reversed producing identical
  per-module verdicts, and `isMainModule` plus compile-time side-effect
  equality between executors.
- `docs/spec/func_first_oracle.md`: one paragraph documenting the opt-in
  batched executor and its fail-closed contract.

## 2. Executor invariants observed on every batch run

- The batch runs produced the exact same verdict output as the standalone
  run: the 795 lines other than the timing line (9 header/summary lines, 769
  `observed` violation lines, 17 negative-contract lines) were byte-identical
  between standalone and batch 4, 8 and 16, and the summary counters were
  identical for batch 32.
  Summary counters on every run: `Declaration coverage: judged
  10534/10772 (977 permille), poison contracts 17, unjudged 221 (anchored
  unjudged: 262)`; `Violations found: 769 (pure_proc_must_be_func=747
  oracle_unjudgeable=14 missing_raises_contract=8 no_side_effect_escape=0)`;
  `Negative compilation contracts observed: 17`; `PASS`.
- The 14 `oracle_unjudgeable` probes are the baseline allowlist entries
  observed by the standalone run (the allowlist has 15 entries; the fifteenth,
  `src/infrastructure/push_context.nim`, has a standalone probe that exits 0
  on this tree, so neither executor emits an `oracle_unjudgeable` row for it).
  Each batch run showed exactly the same 14 module files as the standalone
  run, so failed-batch recovery restored exactly the failing probes and never
  converted a failure into an accepted row.
- Accepted versus recovered slot counts add up to the 1,323 probes with the
  local-parent-path modules always in the standalone set:
  - batch 4: 4 batch launches, 3 nonzero exits, 999 standalone recovery
    launches (including the local-parent-path jobs) and 324 accepted probes.
  - batch 8: 8 launches, 4 nonzero, 677 recovery launches, 646 accepted.
  - batch 16: 16 launches, 6 nonzero, 515 recovery launches, 808 accepted.
  - batch 32: 32 launches, 9 nonzero, 393 recovery launches, 930 accepted.
  In every case the 14 failing probes sit inside the nonzero batches and all
  of their batches were rejected and re-run standalone.
- Repeat determinism: the standalone round-2 run reproduced the round-1
  verdict line set and the same summary counters; batch runs across rounds
  were compared line-for-line against the standalone baseline.

## 3. Measurements (4 CPUs pinned, --jobs 4, --timeout=180000)

Round 1 was one sequential pass per configuration in the order standalone,
4, 8, 16, 32. Round 2 repeated that order; its first two runs were clean and
its three batch runs were excluded after host-contended probe timeouts (see
section 4). Round 3 repeated the pass in reverse order (32, 16, 8, 4,
standalone) with a quiet gate, and round 4 repeated batch 8, 16, 32 forward;
section 5 gives the combined median and spread over the valid runs.

Round 1 (`AXIOM_FUNC_FIRST_TIMING=1`, `/usr/bin/time -v`):

- standalone: wall 729 s, `total_ms` 728769, `run_probes` 727556 ms,
  launches 1323, `workers_busy_ms` 2895530, CPU 395 percent, peak RSS
  1,010,176 KB, user 2555.20 s, system 325.01 s.
- batch 4: wall 506 s, `total_ms` 506071, `run_probes` 504801 ms, batch call
  wall 29563 ms / 4 launches / busy 81672 ms / 3 nonzero, fallback call wall
  475089 ms / 999 launches / busy 1887961 ms / 14 nonzero, CPU 389 percent,
  peak RSS 1,500,032 KB.
- batch 8: wall 334 s, `total_ms` 334174, `run_probes` 332974 ms, batch wall
  30511 ms / 8 launches / busy 106614 / 4 nonzero, fallback wall 302330 /
  677 launches / busy 1197477 / 14 nonzero, CPU 390 percent, peak RSS
  1,371,392 KB.
- batch 16: wall 300 s, `total_ms` 299635, `run_probes` 298430 ms, batch
  wall 40006 / 16 launches / busy 151618 / 6 nonzero, fallback wall 258288 /
  515 launches / busy 1021766 / 14 nonzero, CPU 392 percent, peak RSS
  1,266,304 KB.
- batch 32: wall 260 s, `total_ms` 259531, `run_probes` 258342 ms, batch
  wall 61425 / 32 launches / busy 230727 / 9 nonzero, fallback wall 196772 /
  393 launches / busy 775605 / 14 nonzero, CPU 388 percent, peak RSS
  1,194,752 KB. This round-1 batch-32 run omitted `--verbose`, so its detail
  lines are absent and its verdict equality is established by the summary
  counters only; the round-3 and round-4 batch-32 runs include `--verbose`
  and match the standalone verdict lines byte for byte.

## 4. Round 2: fail-closed observation under host contention

Round 2 was started as the second sequential pass (standalone, 4, 8, 16, 32)
without a quiet gate. Its first two runs were clean, but the three batch runs
overlapped with unrelated workloads from other sessions on the same shared
host (observed in WSL: `lean` proof processes and probe scripts, host load
average about 10 on 16 CPUs). The judge's CPU share fell from about 390
percent to 206 to 249 percent, and individual probes that normally finish in
0.8 to 15 s exceeded the 180000 ms per-probe timeout inside the standalone
recovery path (`full_fallback`). All three runs therefore ended with exit 2
and `[func_first] INDETERMINATE: compiler probe timed out after 180000 ms:
<module>`; no PASS line and no verdict were emitted.

- `r2_base`: wall 678 s, `total_ms` 678121, `run_probes` 676868, 1323
  launches, 14 nonzero, CPU 396 percent, peak RSS 1,010,176 KB, PASS,
  verdict byte-identical to round 1 standalone.
- `r2_b4`: wall 526 s, `total_ms` 525732, `run_probes` 524462, batch wall
  28475 / 4 launches / 3 nonzero, fallback wall 495842 / 999 launches / 14
  nonzero, CPU 390 percent, peak RSS 1,500,032 KB, PASS, verdict
  byte-identical.
- `r2_b8` (excluded from timing statistics): wall 558 s, `total_ms` 558376,
  `run_probes` 557259, batch wall 32435 / 8 launches / 4 nonzero, fallback
  wall 524688 / 677 launches with 17 nonzero = the 14 expected failures plus
  3 timeouts in the recovery probes (cert_export.nim,
  counterexample_replay.nim, kernel_reexecution.nim, each exit -2 at
  180000 ms), CPU 249 percent, peak RSS 1,371,392 KB, exit 2, INDETERMINATE
  naming `src/verification/cert_export.nim`.
- `r2_b16` (excluded): wall 616 s, `total_ms` 616047, `run_probes` 614840,
  batch wall 46011 / 16 launches / 6 nonzero, fallback wall 568681 / 515
  launches with 19 nonzero = 14 expected failures plus 5 timeouts in the
  recovery probes (base.nim, external_ir_materializer.nim, cert_export.nim,
  counterexample_replay.nim, kernel_reexecution.nim), CPU 206 percent, peak
  RSS 1,266,304 KB, exit 2, INDETERMINATE naming
  `src/gate/predicates/base.nim`.
- `r2_b32` (excluded): wall 527 s, `total_ms` 526857, `run_probes` 525613,
  batch wall 72384 / 32 launches / 9 nonzero, fallback wall 453061 / 393
  launches with 17 nonzero = 14 expected failures plus 3 timeouts in the
  recovery probes (base.nim, external_ir_materializer.nim, cert_export.nim),
  CPU 211 percent, peak RSS 1,194,496 KB, exit 2, INDETERMINATE naming
  `src/gate/predicates/base.nim`.

These three runs are excluded from the timing statistics below, and they
confirm the fail-closed requirement in practice: every batch phase completed
with only the expected nonzero batches and normal batch wall times (32 to
72 s); the timeouts happened only in the unchanged standalone recovery
executor; and a recovery timeout propagated as an indeterminate verdict
(exit 2) with no accepted partial rows and no verdict output. The batch
executor did not accept or leak any row from a failed or timed-out batch.

## 5. Valid rounds, paired statistics, and determinism

Valid runs after excluding the three contended round-2 batch runs:

- Round 1 (sequential standalone, 4, 8, 16, 32; no quiet gate; CPU 388 to
  395 percent): all five runs completed with the passing verdict line.
- Round 2 valid runs: standalone and batch 4 (CPU 390 to 396 percent).
- Round 3 (reverse order 32, 16, 8, 4, standalone; quiet gate before each
  run; CPU 387 to 397 percent): all five runs completed with the passing
  verdict line.
- Round 4 (forward order 8, 16, 32; quiet gate; CPU 390 to 392 percent):
  all three runs completed with the passing verdict line.

Median and range per configuration (three valid runs each, `total_ms` from
the timing line; wall is the `/usr/bin/time -v` elapsed wall clock):

- standalone: `total_ms` 728769, 678121, 788002; median 728769 ms; range
  678121 to 788002 ms; wall median 728 s (678 to 788 s); 1323 launches, 14
  nonzero; CPU 395 to 397 percent; peak RSS 1,010,176 KB.
- batch 4: `total_ms` 506071, 525732, 601521; median 525732 ms; range 506071
  to 601521 ms; wall median 525 s (506 to 601 s); batch call wall 28006 to
  29563 ms / 4 launches / 3 nonzero; fallback call wall 475089 to 571749 ms
  / 999 launches / 14 nonzero; CPU 389 to 390 percent; peak RSS 1,500,032 KB.
- batch 8: `total_ms` 334174, 353875, 365247; median 353875 ms; range 334174
  to 365247 ms; wall median 353 s (334 to 365 s); batch call wall 30511 to
  33559 ms / 8 launches / 4 nonzero; fallback call wall 302330 to 331020 ms
  / 677 launches / 14 nonzero; CPU 390 to 391 percent; peak RSS 1,371,392 KB.
- batch 16: `total_ms` 299635, 315442, 314500; median 314500 ms; range
  299635 to 315442 ms; wall median 314 s (299 to 315 s); batch call wall
  40006 to 44010 ms / 16 launches / 6 nonzero; fallback call wall 258288 to
  271148 ms / 515 launches / 14 nonzero; CPU 392 percent; peak RSS
  1,266,304 KB.
- batch 32: `total_ms` 259531, 263340, 366304; median 263340 ms; range
  259531 to 366304 ms; wall median 263 s (259 to 366 s); batch call wall
  61425 to 69603 ms / 32 launches / 9 nonzero; fallback call wall 196772 to
  295181 ms / 393 launches / 14 nonzero; CPU 387 to 390 percent; peak RSS
  1,194,752 KB (one run 1,194,496 KB).

Paired within-round ratios (`total_ms` of batch divided by `total_ms` of the
standalone run in the same round): round 1 batch 4 = 0.694, batch 8 = 0.459,
batch 16 = 0.411, batch 32 = 0.356; round 2 batch 4 = 0.775; round 3 batch 4
= 0.763, batch 8 = 0.449, batch 16 = 0.400, batch 32 = 0.334. Median of the
three valid runs divided by the median standalone `total_ms` 728769:
batch 4 = 0.721 (1.39x faster), batch 8 = 0.486 (2.06x), batch 16 = 0.432
(2.32x), batch 32 = 0.361 (2.77x). Every batch configuration is faster than
standalone in every valid run, including the worst batch run against the
fastest standalone run: batch 4 worst 601521 ms, batch 8 worst 365247 ms,
batch 16 worst 315442 ms, batch 32 worst 366304 ms, all below the fastest
standalone run 678121 ms. Host-level variance is visible in the spread (for
example, the third batch-32 run consumed about 1429 CPU-seconds versus about
1008 and 1021 in the other two runs, and the third batch-4 and standalone
runs ran during higher host load at 601 and 788 s); the median, not a single
best run, is used for the comparison.

Determinism: all 14 valid verbose runs (round 1 standalone, 4, 8, 16; round
2 standalone, 4; round 3 all five; round 4 all three) produced the identical
795 non-timing verdict lines, byte for byte, including the 769 `observed`
violation lines and 17 `negative-contract` lines. The round-1 batch-32 run
(no `--verbose`) produced the identical 9 summary lines (coverage, violation
counts, negative-contract count, PASS). The 14 `oracle_unjudgeable` modules
in every run are the same 14 files as the standalone run; the 17 negative
contracts and the coverage line (`judged 10534/10772 (977 permille), poison
contracts 17, unjudged 221`) are identical in every run.

## 6. Peak memory and runner limit

The CI judge container runs with `--memory 6g` (6,291,456 KB). Peak
single-process RSS from `/usr/bin/time -v` was 1,500,032 KB for batch 4
(1,010,176 KB standalone, 1,371,392 KB batch 8, 1,266,304 KB batch 16,
1,194,752 KB batch 32), all far below the 6 GB container limit. Because
`/usr/bin/time -v` reports the largest single process rather than the sum of
the four concurrent workers, the process-tree aggregate RSS was also sampled
every 250 ms during a full batch-4 run and a full batch-32 run:

- batch 4 aggregate tree RSS: peak 2,737,024 KB (2.61 GiB), 2091 samples
  over 525 s, peak 3 processes (judge 45,312 KB plus two `nim check`
  processes at 1,331,584 KB and 1,360,128 KB); run PASS with verdict
  byte-identical to standalone.
- batch 32 aggregate tree RSS: peak 3,237,888 KB (3.09 GiB), 1142 samples
  over 287 s, peak 5 processes (judge 45,312 KB plus four `nim check`
  processes at 1,009,792 KB, 969,472 KB, 963,456 KB and 249,856 KB); run
  PASS with verdict byte-identical to standalone.

Both aggregate peaks stay below the 6 GB container limit (6,291,456 KB) with
the same 4 workers and the same compiler flags, leaving at least 3.0 GB of
headroom in the worst measured case (batch 32 at 51.5 percent of the limit).

## 7. Feasibility verdict and recommendation

All four candidate batch counts satisfy the slice acceptance criteria on the
fixed 4-CPU environment: complete 1,323-probe coverage, identical 14 failing
probes and identical verdict/evidence output, fail-closed whole-batch
rejection with individual standalone recovery and indeterminate propagation,
deterministic repeat output, peak memory within the runner limit, and faster
than the existing 4-worker standalone executor in every valid run. Batch 32
has the lowest median (263340 ms, 2.77x faster than the standalone median)
and the lowest peak RSS among batch configurations; batch 16 has a similar
median (314500 ms) with a narrower range (299635 to 315442 ms). The opt-in
switch stays default off in this slice; wiring the chosen count into CI is a
separate reviewed change. The observed recovery cost (failed batches re-run
their whole batch standalone: 393 to 999 recovery launches) is accepted for
this feasibility slice and is a candidate for a later optimization (for
example recovering only the failed probes), outside this slice's scope.

## 8. Landing and canonical-main observation (2026-12-29)

- Pull request 1699 (`feat(ci): opt-in batched probe executor feasibility
  with local 4-CPU evidence (slice 8B-1)`), head
  `c37c82b33b78d74e74f3330f6d33f7635db99975`, was created 09:17:06Z on
  2026-12-29, auto-merge armed 09:17:27Z, entered the merge queue 09:27:44Z,
  and merged 09:38:16Z as
  `63d7a1d293eb6228f452dc38166b680c2c508737` (native MERGE). PR lead time,
  creation to merge, was 1270 s (21.2 min). All PR-venue checks passed before
  queueing; the merge_group `axiom-operational-slice` run `52491224067`
  (created 09:28:02Z, updated 09:38:01Z) concluded success.
- Canonical-main push run `52492905528` (created 09:38:18Z, updated
  09:49:00Z) concluded success for merge commit `63d7a1d2`. Its
  `func-first-oracle` job ran 09:38:21Z to 09:48:52Z (631 s) and the judge
  step 09:38:57Z to 09:48:50Z (593 s). The B selftest log in artifact
  `func-first-oracle-evidence` (`18133656058`) shows 59 OK and 0 failed,
  including the 7 new batched-executor tests. The oracle log has 12 lines:
  the B-owned judge from merge commit `63d7a1d2` ran the default standalone
  path, because the workflow has zero occurrences of the opt-in variable
  `AXIOM_FUNC_FIRST_BATCH_COUNT`; the judge reported the passing verdict
  with 769 violations (747 R1, 14 R2, 8 R3, 0 R4), coverage judged
  10555/10793 (977 permille), 17 negative contracts, and one
  non-authoritative timing line with mode
  full-fallback: `total_ms` 556303, `run_probes` 554934 (99.75 percent),
  1323 launches, max running 4, 14 nonzero exits. The judge source blob in
  the artifact (`judge_src_blob_B`) is
  `389ba9dbe1ce9a4db10c24dfdec88d6966e53f05`, matching the slice's
  `tools/ci/func_first_gate.nim` at merge commit. The 10555/10793 coverage
  difference from the local fixture (10534/10772) reflects the two Rust
  fixture PRs (#1697, #1698) merged into main between the fixture commit and
  the merge commit, not the executor.
- `landing_observe.sh --main 63d7a1d293eb6228f452dc38166b680c2c508737`
  returned `VERDICT: OBSERVED_SUCCESS` (bound push run `52492905528`,
  attempt 1, artifact `18131279176`, manifest gitHead `63d7a1d2`, verdict
  PASS).
- CI wiring of `AXIOM_FUNC_FIRST_BATCH_COUNT` remains out of scope for this
  slice and was not added; choosing a batch count and wiring it into the
  judge container is a separate reviewed change informed by section 7.
