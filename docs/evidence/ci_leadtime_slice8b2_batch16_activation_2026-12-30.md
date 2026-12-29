# Slice 8B-2 evidence: production batched oracle activation at batch 16

## 1. What the slice changes

This slice of the PR-to-main lead-time program activates the opt-in batched
probe executor, already verified in slice 8B-1 (PR #1699) and improved with
bisection recovery (PR #1704), inside the production CI judge container. The
entire change is one added line in
`.github/workflows/axiom-operational-slice.yml`:

`            --env AXIOM_FUNC_FIRST_BATCH_COUNT=16 \`

It is placed directly after `--env AXIOM_FUNC_FIRST_TIMING=1 \` inside the
existing `timeout 1700 docker run --rm ...` judge invocation, before the image
name. Nothing else changes: no judge code, probe generation, candidate
enumeration, `ScopedFallbackExact`, baseline, 14 failing modules, compiler
flags, verdict semantics, evidence JSON schema, `readiness-verdict`, workflow
DAG, job names, required contexts, ruleset, merge queue, App policy, pins, or
closure. The rollback is removing that single env line in a follow-up change.

Authority follows the existing model. GitHub Actions executes the workflow
from the event commit; the B-owned judge built from trusted base B produces
the verdict while candidate G is read-only data; the Axiom Admission App
admits under ADR-0054 where this workflow is an exact CONTROLLED path in the
trust-surface manifest and a plain-path mismatch auto-admits when no hard-fail
reason exists; the GitHub ruleset and merge queue remain the merge authority.
No blob pin, callee pin, trust-surface config, or closure entry points at
this workflow, so no rotation or config edit was needed.

## 2. Refutation checks against official documentation

- Bash pipeline semantics: the GNU Bash manual defines the `pipefail`
  pipeline status as the rightmost non-zero status and documents that a fatal
  signal yields `128+N`, so SIGPIPE (13) yields 141. The GNU grep manual
  documents that `-q` exits immediately on the first match and warns that an
  upstream writer can fail under `set -e -o pipefail`. The manual also notes
  `set -e` does not exit for the test of an `if`, so a SIGPIPE failure turns
  the pipeline condition silently false. The pipeline-free newline-delimited
  `[[ ... == *...* ]]` comparison avoids the pipeline entirely.
- Docker flags: the Docker `docker run` reference confirms `--env
  NAME=value` sets the variable only for the container process (and must
  appear before the image), `--memory 6g` is a hard container memory limit,
  `--cpus 4` is a CFS quota rather than CPU pinning, and `--read-only` makes
  the root filesystem read-only while tmpfs and bind mounts behave as
  configured. Docker's tmpfs documentation confirms tmpfs usage counts
  against the container memory limit.
- cgroup v2 `memory.peak`: the Linux kernel cgroup v2 documentation and the
  kernel commit that added the file show `memory.peak` exists since Linux
  5.19 on non-root cgroups, and the runner image uses kernel 7.0.0 on Ubuntu
  24.04 with cgroup v2. The estimate that it is readable inside the container
  was partially corrected: it must be read inside the container before the
  main process exits, because `--rm` removes the container cgroup at exit,
  and it reports cgroup memory charge including page cache and tmpfs rather
  than process RSS. Observing it would require a judge or wrapper change that
  is out of scope here, so this slice does not claim a CI `memory.peak`
  value.
- GitHub Actions workflow version: GitHub documentation confirms a
  `pull_request` run uses the workflow from the PR merge commit, a
  `merge_group` run uses the merge-group commit, and a `push` run uses the
  pushed tip commit. An env line changes no job id or name, and required
  status checks match the job name, so no required context changes.
- Pagination and label limits: GitHub REST documentation confirms `per_page`
  has a maximum of 100 and the `gh api --paginate` manual confirms all pages
  are fetched. GitHub CLI source shows `gh pr view --json labels` requests
  `labels(first:100)` without pagination, and platform behavior caps labels
  per issue or PR at 100 with short names, so the serialized label list for
  `merge-queue-rearm.yml` stays around 5 KiB, far below the 64 KiB pipe
  buffer. The `LABELS` SIGPIPE path is not realistically reachable, which
  refutes the claim that it is the top defect to fix now.

## 3. Post-bisection Batch 16 versus Batch 32 local measurement

The judge `judge8b_8b2` was built from main `2e174c73` (which contains the
batch executor and bisection recovery) and run on the canonical fixture
`/tmp/b8tree` (1,323 modules, 14 failing probes) with every run pinned to four
CPUs (`taskset -c 0-3`, `--jobs 4`, `--timeout=180000`, `--verbose`,
`AXIOM_FUNC_FIRST_TIMING=1`) and a process-tree RSS sampler. A quiet gate of
three consecutive one-second busy samples below 12 percent preceded each run.
All ten runs exited 0 with no OOM, timeout, or indeterminate, and every run
produced a 795-line verdict log byte-identical to the standalone baseline
after stripping timing lines.

- Batch 16 clean runs (r3 to r5, three samples): `total_ms` median 202,419
  with range 201,927 to 209,401; batch call wall median 182,139 ms with 144
  launches and 77 nonzero exits; fallback call wall median 18,792 ms with 42
  launches and 14 nonzero exits; CPU (user plus sys) median 775 s;
  single-process RSS median 1,266,304 KB; tree aggregate RSS peak median
  2,654,720 KB, about 2.53 GiB (range 2,621,184 to 2,669,184 KB).
- Batch 32 clean runs (r2 to r5, four samples): `total_ms` median 206,460
  with range 205,121 to 207,105; batch call wall median 186,236 ms with 156
  launches and 75 nonzero exits; fallback call wall median 18,819 ms with 42
  launches and 14 nonzero exits; CPU (user plus sys) median 794 s;
  single-process RSS median 1,194,688 KB; tree aggregate RSS peak median
  3,252,480 KB, about 3.10 GiB (range 3,238,912 to 3,274,368 KB).
- Two runs were excluded from timing statistics: r1_b16 was contaminated by
  an unrelated `nim c` compilation driving host busy to 73 to 99.9 percent
  for about 60 s, and r1_b32 saw mild background load. Both still produced
  identical verdicts and exited 0.
- Decision: the pre-bisection Batch 32 advantage is refuted after bisection.
  Bisection already reduced the standalone fallback to about 19 s with 42
  launches in both configurations, so Batch 16 is marginally faster on quiet
  hosts (about 2 percent, winning each quiet pairing by 2 to 5 s), uses about
  23 s less worker-busy CPU, and has about 0.58 GiB lower aggregate RSS. The
  only Batch 32 advantages are lower single-process RSS and a tighter clean
  spread, which do not outweigh the aggregate memory and wall-time results.
  Production CI therefore activates Batch 16.

## 4. CI activation acceptance across venues

All three venue runs executed the added env line and reported the timing
schema `axiom.func-first-timing.v1` with the new tags `full_batch` and
`full_fallback`; the pre-activation main run used only the standalone `full`
tag. Verdict, coverage, negative contracts, and selftest results were
identical across the before run and all three after runs.

- Pull request 1708 (head `a7c6b6ba`): created 2026-12-29T18:38:12Z,
  auto-merge armed 18:38:21Z, entered the merge queue 18:43:34Z, merged
  18:49:31Z as `710601ed6ce158b68fc599388653fb0641c679d9` (native MERGE), PR
  lead time 679 s. The `axiom-operational-slice` workflow run `52587695806`
  ran 18:38:16Z to 18:43:31Z (315 s) and concluded success; oracle job
  `162720755570` ran 18:38:19Z to 18:42:23Z (244 s) and its judge step ran
  18:38:53Z to 18:42:20Z (207 s). Timing: `total_ms` 151,362, `full_batch`
  wall 137,119 ms with 144 launches and 77 nonzero, `full_fallback` wall
  12,705 ms with 42 launches and 14 nonzero. Scope was `full-fallback` with
  reason `global-config-or-gate-change:.github/workflows/axiom-operational-slice.yml`,
  judge from base `2e174c73`, and the executed workflow blob `9e058ae4`
  differed from the base workflow blob `623614ce` as expected.
- Merge queue run `52588704115` on merge-group commit `710601ed`: ran
  18:43:53Z to 18:48:59Z (306 s) and concluded success; oracle job
  `162724246771` ran 18:43:55Z to 18:48:53Z (298 s). Timing: `total_ms`
  191,514, `full_batch` wall 172,512 ms with 144 launches and 77 nonzero,
  `full_fallback` wall 17,285 ms with 42 launches and 14 nonzero. The
  slower value relative to the PR run is attributed to runner variance and
  is recorded rather than hidden.
- Canonical-main push run `52589719017` on merge commit `710601ed`: ran
  18:49:33Z to 18:54:20Z (287 s) and concluded success; oracle job
  `162727761429` ran 18:49:35Z to 18:53:38Z (243 s) and its judge step ran
  18:50:07Z to 18:53:34Z (207 s). Timing: `total_ms` 153,610, `full_batch`
  wall 138,182 ms with 144 launches and 77 nonzero, `full_fallback` wall
  13,904 ms with 42 launches and 14 nonzero. Scope was `full-fallback` with
  reason `empty-diff-full-tree`, and base and executed workflow blobs were
  both `9e058ae4`. The artifact `func-first-oracle-evidence` is
  `18172234110`.
- Pre-activation comparison run `52511483802` on main `0b97ee63`: ran
  11:32:05Z to 11:42:57Z (652 s) and concluded success; oracle job
  `162458091522` ran 11:32:07Z to 11:42:50Z (643 s) and its judge step ran
  11:32:38Z to 11:42:47Z (609 s). Timing: `total_ms` 554,243 with a single
  `full` tag of 1323 launches and 14 nonzero. Against that single
  pre-activation sample, the main push oracle job fell from 643 s to 243 s
  (about 62 percent lower), the judge step from 609 s to 207 s, and the
  timing `total_ms` from 554,243 to 153,610 (about 72 percent lower). These
  are single samples on different runner instances and are reported as
  observed values, not as a median.
- Verdict identity in every after run: modules scanned 1323; declaration
  coverage judged 10555/10793 (977 permille), poison contracts 17; violations
  769 (pure_proc_must_be_func 747, oracle_unjudgeable 14,
  missing_raises_contract 8, no_side_effect_escape 0); negative compilation
  contracts 17 (anchored 17 fingerprints); tree digest
  `28f58fcbcb50b4c0c4998351abf9db0466a67ec632d8ece2624c4979a1d7b789`;
  verdict PASS with `oracle_exit_code` 0. The B selftest log shows 62 OK in
  the before run and in all three after runs, run on the host without the
  batch env so the default standalone path stays covered.
- The judge logs of the three after runs contained no `INDETERMINATE`, no
  compiler-probe timeout, no OOM kill, and no exit code 124 or 137; the
  oracle exit code was 0 in every run and the in-container 6 GB limit was
  unchanged.

## 5. Canonical-main observation and follow-up

The canonical-main landing observation script
`landing_observe.sh --main 710601ed6ce158b68fc599388653fb0641c679d9` returned
an observed success verdict for bound push run `52589719017` (attempt 1)
with artifact `axiom-operational-slice-evidence` `18175020033`, manifest
gitHead `710601ed`, and passing verdict.

Residual SIGPIPE audit items are recorded for a separate follow-up and are not
part of this slice: `closure-watcher.yml` and `drift-signal.yml` pipe issue
comment bodies into `grep -q`, where an oversized comment list could miss
comment deduplication and post a duplicate non-authoritative comment;
`release-ship.yml` and `admission-gate-v2.yml` checks have tiny inputs and
fail closed; `merge-queue-rearm.yml` label and parent checks are either
practically unreachable or fail safe. Slice 8D, slice 8E, and the Next-lever
B, C, and D items were not started because they still lack independent
contract or authority evidence.
