# Slice 8A evidence: func-first-oracle full-fallback execution attribution (2026-12-28)

Nature: observation evidence for slice 8A of the PR-to-main lead-time program.
This slice adds an opt-in, non-authoritative timing line to the B-owned
`func-first` judge (`tools/ci/func_first_gate.nim`) and passes
`AXIOM_FUNC_FIRST_TIMING=1` to the judge container in
`.github/workflows/axiom-operational-slice.yml`. No change to verification
scope, judge verdict semantics, baseline, evidence JSON schema, required
contexts, ruleset, merge queue, `config/policy/**`, closure, or any new CI
job/status context is part of this slice. Every number below is copied from
the GitHub Actions API, the PR timeline API, or the `func-first-oracle-evidence`
artifact of the named runs, collected on 2026-12-28 between 14:20Z and
15:20Z. Percentiles are nearest-rank over the stated sample; no p95 is
claimed for the single-run phase breakdown below.

## 1. What landed

- Pull request 1684 (`feat(ci): observe func-first-oracle phase and probe
  timing (slice 8A)`), head `f9b965f0c4`, based on `2ca48e2a7b`, merged as
  `c65b42995c9bb1c81dba716a9d4ac21e08bd534c` at 2026-12-28T14:52:36Z through
  the merge queue (native MERGE). PR lead time, creation to merge:
  1858 s (30.97 min).
- Files: `tools/ci/func_first_gate.nim` (timing recorder and emission),
  `tests/unit/func_first_gate_test.nim` (three new timing tests plus the
  scoped end-to-end recorder assertion), `docs/spec/func_first_oracle.md`
  (observation line contract), and one line in
  `.github/workflows/axiom-operational-slice.yml` (`--env
  AXIOM_FUNC_FIRST_TIMING=1` on the judge container).
- The scoring path is unchanged: recording adds read-only `std/monotimes`
  reads around the existing code paths, the default is off, and emission is
  wrapped in a best-effort swallow. The evidence JSON schema
  `axiom.func-first-oracle-evidence.v1` is unchanged.

## 2. Venue timeline of the landing PR

The three venue runs of PR 1684 and their measured spans are listed below;
each entry gives the venue, the run id, the full workflow wall time, the
`func-first-oracle` job span, the judge step span inside that job, and the
outcome.

- pull_request venue (old B judge): run `52314152744`, workflow wall 1021 s,
  oracle job 1003 s, judge step 973 s, outcome success with full-fallback
  because the workflow file changed.
- merge_group venue (old B judge): run `52317247697`, workflow wall 785 s,
  oracle job 775 s, judge step 724 s, outcome success with full-fallback.
- push to main venue (new B judge): run `52319619410`, workflow wall 636 s,
  oracle job 624 s, judge step 584 s, outcome success with full-fallback
  because the diff is empty.

- PR created 14:21:38Z, auto-merge armed 14:22:04Z, merge queue entry
  14:38:46Z, merge_group run created 14:39:04Z, merge_group run completed
  14:52:09Z, merge commit 14:52:36Z. Queue entry to merge: 830 s, of which
  merge_group wall 785 s (18 s dispatch delay, 27 s from run completion to
  the merge commit).
- The push run on the merge commit `c65b42995c` (run `52319619410`) started
  14:52:37Z and completed 15:03:13Z. `landing_observe.sh --main
  c65b42995c9bb1c81dba716a9d4ac21e08bd534c` returned `VERDICT:
  OBSERVED_SUCCESS` (bound push run `52319619410`, attempt 1, artifact
  `18061625184`, manifest gitHead `c65b42995c9bb1c81dba716a9d4ac21e08bd534c`,
  verdict PASS).

## 3. First canonical-main timing observation (push run 52319619410)

`func-first-oracle.log` in artifact `func-first-oracle-evidence` (artifact
id 18060786833) has 12 lines: the 10 verdict lines, the
`AXIOM_FUNC_FIRST_SCOPE` line, the final PASS line, and one
`AXIOM_FUNC_FIRST_TIMING` line (schema `axiom.func-first-timing.v1`). The
merge_group artifact of the same PR (run `52317247697`) has the old 11-line
log with zero timing lines, confirming that the instrumentation first runs
on the canonical main push run, as expected.

Run-level values from the timing line:

- `mode` full-fallback, `fallback_reason` empty-diff-full-tree.
- `scan_roots` `["src"]`, `modules_scanned` 1323, `roots_probed` 1323,
  `fragments` 0, `zero_candidate_roots` 213, `jobs_max` 4, `total_ms`
  561263.

Phase breakdown in milliseconds from `phases_ms`: the compiler version
lookup took 1 ms, module collection took 2 ms, baseline loading took 0 ms,
the diff and claim check took 998 ms, the scope decision took 0 ms, reading
sources and digesting took 67 ms, planning the probes took 171 ms, running
all probes took 559870 ms, and the total measured just before emission was
561263 ms.

The phase marks excluding `total_before_emit` sum to 561109 ms, 154 ms
below `total_ms`; that difference is unmeasured inter-phase time (between
the end mark of one phase and the start mark of the next). The dominant
fact is that 559870 ms of 561263 ms (99.75 percent) is inside `run_probes`;
every other measured phase together is 1239 ms (0.22 percent), and the
154 ms remainder brings the total to 561263 ms. The fallback decision and
the source reads are negligible.

Probe call `full` (the single `runProbesDetailed` call on the full tree):

- `wall_ms` 559852, `launches` 1323, `max_running` 4, `jobs_max` 4,
  `workers_busy_ms` 2234853, `samples_truncated` false, 1323 samples
  (one per probe job).
- Each sample has `idx`, `module`, `start_offset_ms`, `duration_ms`,
  `exit_code`. Exit codes: 1309 zero, 14 nonzero (the 14 are the expected
  unjudgeable/indeterminate probe outcomes already counted in the verdict;
  their total duration is 19964 ms).
- Probe duration distribution (ms): min 520, p50 1135, p75 1494, p90 4501,
  p95 6084, p99 8902, max 16217; mean 1689; sum 2234853.
- Wall efficiency: `workers_busy_ms / (wall_ms * 4)` = 2234853 / 2239408 =
  99.80 percent of the four-worker capacity was busy during the probe batch;
  the queue never had a worker idle except at the tail, and the observed
  `max_running` is 4 (equal to `jobs_max`).
- Long tail: the 25 longest probes take 257714 ms of worker time (11.53
  percent of the total). The top single probe is `src/cli/action_interpreter_cli.nim`
  at 16217 ms, followed by `src/bin/ax.nim` at 16168 ms and
  `src/cli/main.nim` at 15307 ms.
- Threshold shares: probes of 1000 ms or more are 927 of 1323 and 1986058 ms
  (88.87 percent of worker time); 2000 ms or more are 200 probes and
  1060015 ms (47.43 percent); 5000 ms or more are 121 probes and 840162 ms
  (37.59 percent); 10000 ms or more are 7 probes and 101090 ms (4.52
  percent).

## 4. Critical-path join (job span vs code work)

The push-run `func-first-oracle` job spans 14:52:40Z to 15:03:04Z (624 s):

| job segment | s |
|---|---:|
| checkout | 7 |
| identity/archive | 1 |
| toolchain setup | 26 |
| build/selftest/judge step | 584 |
| evidence upload | 2 |
| other (setup, post, complete) | 4 |

Inside the 584 s step, the timing line measures the judge process from start
through the end of probe emission at 561.263 s. The step log shows the
toolchain echo at 14:53:15.4Z and `claimed changed files: 0` at 14:53:32.7Z,
so the B-owned judge build and selftest took about 17 s; the remaining few
seconds of the step are the container image pull/start and teardown. The
judge's `run_probes` phase (559.870 s) is therefore 89.7 percent of the 624 s
job wall and 95.9 percent of the 584 s judged step. The non-probe work in
the job outside the judge process (checkout, identity, toolchain setup,
build, selftest, container start, upload) is about 63 s.

Join to the merge_group cycle: in the merge_group run `52317247697` the
`func-first-oracle` job is the cycle pole (775 s of a 785 s merge_group wall,
with every other job complete by 14:44:48Z). That run used the old B judge
and therefore has no timing line; its job span is the same order as the
push-run job minus the main-push environment differences. The PR-venue run
`52314152744` had the same shape (oracle 1003 s of a 1021 s wall). So the
oracle job is the critical path of both the pull_request venue and the
merge_group cycle for this PR, and within the oracle job the probe phase is
the cost; a future execution change (slice 8B) must target the probe batch
itself, not module collection, baseline loading, scope decision, or source
reads, which together account for 0.25 percent of the judge's measured time.

## 5. Caveats

- At the time of the section 3 measurement (push run `52319619410`) one
  canonical-main observation existed. Two further canonical-main push runs
  are recorded in section 7; the phase breakdown in section 3 is a single
  measurement, and three observations still do not justify a p50 or p95
  claim for any phase.
- `samples` covers 1323 probe jobs on this run and was not truncated
  (`samples_truncated` false; the cap is 4096 per probe call).
- The timing line is non-authoritative: it is not read by the verdict, the
  evidence JSON, the readiness gate, or the merge authority. The verdict,
  exit code, and evidence schema of run `52319619410` are identical in shape
  to the old-judge runs; the new selftest suite passed inside the same step
  (`timing observation (non-authoritative)` three tests OK, visible in
  `func-first-selftest.log`), and the evidence JSON has the same keys as the
  merge_group evidence.
- The merged PR itself ran full-fallback in all three venues because it
  changed the oracle workflow file, which is pinned in `ScopedFallbackExact`.
  That is the expected fail-closed behavior, not a measurement artifact.
- The next evidence commit (this document) is a docs-only change, so its
  pull_request and merge_group oracle runs exercise the scoped path and emit
  a `mode` scoped timing line; those observations are recorded in section 7.

## 6. What is not changed

- No workflow job, status context, required check, ruleset, merge queue,
  `config/policy/**`, closure, `action.yml`, `SHARD_COUNT`, or slot budget
  change beyond the single `--env AXIOM_FUNC_FIRST_TIMING=1` line on the
  judge container.
- `ScopedFallbackExact`, the scope decision, fallback reasons, baseline, and
  verdict semantics are untouched. Slice 8B (execution optimization), 8C
  (FF-CAS/rerun forensics), 8D (ARM64 B-layer pre-seed), and 8E
  (dependency-closure refinement) remain out of scope for this evidence.

## 7. Follow-up observations (same day, after the evidence PR merged)

Two more canonical-main push runs executed the new judge in full-fallback
after `52319619410`:

- push run `52325131283` on main `41f906eca2`: `total_ms` 558612,
  `run_probes` 557254 ms (99.76 percent), 1323 probes, `wall_ms` 557231,
  `workers_busy_ms` 2224162, efficiency 99.79 percent, probe p50 1102 ms,
  p95 6168 ms, max 15189 ms; oracle job 620 s of a 632 s push run.
- push run `52326309448` on main `90628b248e` (the evidence PR merge
  commit): `total_ms` 599103, `run_probes` 597588 ms (99.75 percent), 1323
  probes, `wall_ms` 597569, `workers_busy_ms` 2383127, efficiency 99.70
  percent, probe p50 1210 ms, p95 6545 ms, max 16775 ms; oracle job 656 s
  of a 667 s push run.

Across the three full-fallback observations the judge total ranges 558612 to
599103 ms, the `run_probes` share stays in 99.75 to 99.76 percent, worker
efficiency stays in 99.70 to 99.80 percent of the four-worker capacity, and
the probe count is 1323 on every run. The landing observation for merge
commit `90628b248eafbc2cbb7aa3dc6638a95e35de93b6` returned `VERDICT:
OBSERVED_SUCCESS` (bound push run `52326309448`, attempt 1).

Scoped-path observations from the evidence PR itself (docs-only change, B
judge from new main, `mode` scoped, `fallback_reason` empty, affected
modules 0, launches 0):

- pull_request venue run `52324087430` (head `4f44c2dd`): timing line
  `total_ms` 2516, with diff_and_claim 1003 ms, scope_decision 407 ms,
  scoped_post_probe_verify 1013 ms and the remaining phases under 100 ms;
  oracle job 61 s, step 27 s, whole PR run 362 s whose pole was
  readiness-tests (269 s).
- merge_group venue run `52325248932` (queue head `90628b248e`): timing
  line `total_ms` 2981, with diff_and_claim 1151 ms, scope_decision 535 ms,
  scoped_post_probe_verify 1150 ms and the remaining phases under 50 ms;
  oracle job 70 s, merge_group wall 328 s whose pole was readiness-tests
  (279 s).

These scoped runs confirm that the timing line is emitted in both venue
types, that a docs-only change narrows to zero probes, and that the oracle
job ceases to be the cycle pole when the scope is narrowed.
