# Slice 6 evidence: parallel ARM64 gateway mint, auto-merge arm timing, local pre-PR preflight (2026-12-27)

Nature: evidence for slice 6 of the PR-to-main lead-time program. Slice 6 has
three independent outcomes: 6A parallelizes the ARM64 gateway mint, 6B records
the auto-merge arm and queue reaction times, and 6C adds a local advisory
pre-PR preflight helper. The code landed through pull request 1651 (merge
commit `da3587c6f10f4fa41adfc4e9c4fe555c436aa23d`, 2026-12-27T10:59:51Z). This
document is read-only evidence. Every number below is copied from the GitHub
Actions API, the pull-request timeline, or the local WSL measurements recorded
during the work; nothing is estimated.

## 1. What landed

Pull request 1651 carried three commits on base `e7abeeb903`:

1. `c826f192d` (ci): `ci/checker.mk`, `config/trusted_checker_closure.json`
   value-only reanchor, and `.github/workflows/runner-pool-acceptance.yml`.
2. `07753faea` (ci pin): `.github/workflows/admission-gate-v2.yml` callee pin
   rotated to `c826f192d` in the same pull request.
3. `44f2c1152` (docs): `tools/ci/pre_pr_preflight.nim`,
   `tests/ci/test_pre_pr_preflight.nim`, `docs/agents/build_loop_guardrails.md`
   section 11.

No change was made to the root `Makefile`, `action.yml`,
`config/policy/**`, `config/trusted_writer_set.json`, the required contexts,
the ruleset, the merge queue, the slot budget, or the shard count.

## 2. 6A: parallel ARM64 gateway mint

### 2.1 Mechanism

The 8 plain-flag landing-lane compiles are now make-native phony targets
(`gateway-build-*`) in `ci/checker.mk`, each with its own
`--nimcache:build/nimcache/release/<product>`, behind one literal prerequisite
barrier `gateway-hermetic-precondition`. `gateway-binaries` depends on all 8
targets plus `bin/impact_closure_selector`, so `make -j$(nproc)` overlaps the 8
compiles through the GNU Make jobserver. A phony target has no timestamp check,
so a reused checkout (`clean: false`) still compiles every product. The compile
flags are unchanged. The local incremental file targets are unchanged.

`candidate-build-arm` runs `make gateway-binaries -j"$(nproc)"` and logs
`GATEWAY_BUILD_JOBS: nproc=<n> OMP_NUM_THREADS=<v> OMP_THREAD_LIMIT=<v>`.
GNU Make parallel execution is documented in the GNU Make manual, and `nproc`
is documented in the GNU Coreutils manual; both references are in the pull
request body.

### 2.2 Local measurement (WSL Nim 2.2.10, 16 vCPU, warm `make ci-compile`)

| Configuration | Wall time | Notes |
| --- | --- | --- |
| old recipe, serial | 61.29 s | working copy of the previous `gateway-binaries` recipe |
| `-j1` | 61.29 s | same as serial |
| `-j2` | 29.50 s | |
| `-j4` | 22.87 s | |
| `-j8` | 22.91 s | |
| `-j16` | 23.84 s | |

All 8 output binaries had identical SHA-256 values across `-j1`, `-j2`, `-j4`,
`-j8`, `-j16`, and the old serial recipe. With outputs already present, the
phony route executed all 8 `nim c` invocations, while the file-target route
skipped its recipes. With `AXIOM_HERMETIC_BUILDING=1` and a bogus
`VerifierBuildId`, the barrier failed with exit code 2 before any `nim c`
invocation. During a `-j4` run, at most 4 `nim c` processes were active at once.

### 2.3 Real ARM64 runner measurement (merge_group)

The baseline is pull request 1650, merged as `904985674` before slice 6, whose
merge_group admission-gate run `52088997122` ran the old serial recipe.
The parallel runs are the two merge_group admission-gate runs of pull request
1651, `52094637693` and `52097217479`.

The build window for each run was measured as follows. In the serial recipe
the `Building gateway execution binaries` echo is the first recipe line, so it
opens the window. In the phony recipe the echo is a recipe line of
`gateway-binaries` that runs after its prerequisites, so it appears at
10:53:46.5Z, near the end; the window is opened by the `GATEWAY_BUILD_JOBS`
line, which is printed just before `make gateway-binaries`.

- Run 52088997122 ran the old serial recipe, did not print a build-jobs line,
  started its mint echo at 09:39:58.108Z, printed the completion line at
  09:40:42.631Z, so the mint window was 44.52 seconds and the job took 220
  seconds.
- Run 52094637693 ran the parallel recipe with build jobs `nproc=4` and unset
  OMP variables, started its build-jobs line at 10:36:29.892Z, printed the
  completion line at 10:36:53.271Z, so the mint window was 23.38 seconds and
  the job took 224 seconds.
- Run 52097217479 ran the parallel recipe with build jobs `nproc=4` and unset
  OMP variables, started its build-jobs line at 10:53:25.037Z, printed the
  completion line at 10:53:47.554Z, so the mint window was 22.52 seconds and
  the job took 200 seconds.

The runner reported `nproc=4` on `ubuntu-24.04-arm`, which matches the public
repository hosted runner specification (4 vCPU, 16 GiB). The 8 compile start
timestamps of run 52097217479 are 25.08, 25.09, 25.09, 28.21, 30.02, 31.21,
35.28, and 35.31 seconds past 10:53:00: 4 compiles began within 0.1 s of each
other and the remaining 4 began as the first ones finished, so the jobserver
kept up to 4 builds active. No job failed, was killed, or logged an
out-of-memory or allocation error in either parallel run; no OOM was observed.
Peak memory was not instrumented (no step-level process memory sampler was
added in this slice) and is recorded here as not measured.

Consumer shards received the producer artifact with zero recompiles. In run
52097217479, shard 0 logged
`CANDIDATE-CONSUME OK (aarch64) ... compile=0, 14 products sha256-bound to
producer manifest (build_sha=da3587c6f10f4fa41adfc4e9c4fe555c436aa23d)` and the
consume assertion reported 9 landing-lane products present and executable.

### 2.4 Merge-group wall comparison

- Run 52088997122, pull request 1650 on the serial recipe: the candidate job
  ended at 09:40:46Z, the tail shard ended at 09:42:19Z, the admission-check
  verdict job ended at 09:40:32Z, the mint-publish job ended at 09:43:10Z, the
  admission-gate workflow ended at 09:43:18Z, and the admission-gate wall time
  was 455 seconds.
- Run 52097217479, pull request 1651 on the parallel recipe: the candidate job
  ended at 10:53:55Z, the tail shard ended at 10:55:30Z, the admission-check
  verdict job ended at 10:53:20Z, the mint-publish job ended at 10:56:32Z, the
  admission-gate workflow ended at 10:56:36Z, and the admission-gate wall time
  was 485 seconds.

The candidate job was shorter in the parallel runs, and the mint window itself
fell from 44.52 s to 22.52 s and 23.38 s, an observed reduction of 22.0 s and
21.1 s on the ARM64 runner. The end-to-end merge_group wall of these two single
runs did not fall, because the second run started later after queue scheduling
(its job started later relative to the workflow start) and the critical path on
that run was the candidate job feeding the eight shards, whose tail shard ended
95 s after the candidate job. One serial and two parallel runs are not a
cohort; no p50 or p95 is claimed from them.

The first merge_group attempt of pull request 1651 (run 52094637693) failed for
two reasons unrelated to the build change: `gateway / select` could not reach
github.com for 133 s and failed, and `mint-publish / publish` then failed with
`MINT_PUB_TREE: FAIL ... expected exactly one 'tested-tree-digest' artifact,
found 0`. The pull request was re-armed and the second queue run succeeded in
full. The pull request was also pushed again once, because `static-gates`
failed on `check-nim-theater`: the helper had two `except CatchableError: discard`
sites without a best-effort annotation. Both sites were annotated with
`# axiom:best-effort(...)`, and the theater scan then passed on the helper.

## 3. 6B: auto-merge arm and reaction timing

The arm used `gh pr merge 1651 --repo Archright/Axiom --auto
--match-head-commit <head>` without a strategy flag and without `--admin`,
only after the App `admission-check` verdict was success. No hard-fail
trust-surface verdict was present.

Definition: `T_arm = AutoMergeEnabledEvent - PRCreated` and
`T_reaction = AddedToMergeQueueEvent - RequiredChecksCompleted`.

| Event | Timestamp (UTC) |
| --- | --- |
| pull request created | 09:56:03Z |
| App `admission-check` completed success | 10:00:50Z |
| `AutoMergeEnabledEvent` (first arm, head `139aee97b`) | 10:01:59Z |
| head force-pushed after the theater fix | 10:13:43Z |
| `AutoMergeDisabledEvent` (disarm before pushing the fix) | 10:14:37Z |
| required checks completed on head `44f2c1152` | 10:24:08Z |
| `AddedToMergeQueueEvent` (second arm) | 10:25:08Z |
| `RemovedFromMergeQueueEvent` (first queue run failed) | 10:40:07Z |
| `AddedToMergeQueueEvent` (third arm) | 10:41:22Z |
| `MergedEvent` | 10:59:51Z |

- `T_arm` for the first arm is 356 s. This is not a pure GitHub latency: it
  includes the time the operator spent waiting for the pull-request checks
  before running the arm command.
- The baseline from pull request 1650 (normal queue path, no auto-merge arm):
  `readiness-verdict` completed at 09:35:07Z and `AddedToMergeQueueEvent`
  followed at 09:35:24Z, a reaction of 17 s.
- In pull request 1651 the operator ran the arm command at 10:25:07Z, after
  the required checks had already completed, and the queue entry appeared at
  10:25:08Z (1 s later). The third arm at 10:41:20Z produced the queue entry
  at 10:41:22Z (2 s later). These two values measure GitHub processing after
  the arm call, not the full reaction from check completion.
- The full lead time from pull request creation to merge was 3828 s for pull
  request 1651, against 842 s for pull request 1650. The difference is not
  attributed to auto-merge: it includes one static-gates failure and amendment,
  one failed merge_group run with a network outage and a re-arm, queue
  scheduling delay, and a re-entry of the queue caused by the fix.

The 17 s baseline reaction was not observed again in a comparable
already-armed state in this run, so no overall saving of 17 s is claimed. The
separate quantities are recorded as defined above.

## 4. 6C: local advisory pre-PR preflight helper

`tools/ci/pre_pr_preflight.nim` is a local advisory helper. It is not wired
into CI, is not a required check, and holds no admission authority. Its checks
are: `whitespace`, `forbidden-extension`, `closure-anchor`, `callee-pin`,
`docs-text`, `nlid`, and the optional `reanchor-pin`, `workflow-shell`,
`workflow-poison-jq`, and `script-scan`.

Local validation (WSL Nim 2.2.10):

- `tests/ci/test_pre_pr_preflight.nim`: 7 cases passed (synthetic cache key,
  long hex next to a key word, nlid low-prose heuristic, Language Ban
  allowlist, callee pin parsing, closure drift, overall verdict and exit
  mapping).
- On the committed branch, the helper reported
  `PRE_PR_PREFLIGHT: PASS_WITH_OPTIONAL_SKIP (advisory only; GitHub merge
  queue + required contexts remain the authority)`, reaching the
  `PASS_WITH_OPTIONAL_SKIP` state, with `reanchor-pin` and `script-scan`
  skipped as optional because those binaries were not built. The `nlid` check
  passed on eleven units with zero non-English findings.
- Intentional error fixtures: a new `.sh` file produced `forbidden-extension`
  FAIL; a corrupted closure sha produced `closure-anchor` FAIL; French prose
  produced `nlid` FAIL (`NON-ENGLISH: docs/agents/build_loop_guardrails.md:256
  fra`); a missing NLID runtime produced required `nlid` FAIL; a stale callee
  pin produced `callee-pin` FAIL.

The helper did not include the `check-nim-theater` scan, and the first pull
request run failed exactly there. That is recorded as a limitation of the
helper, not hidden: the helper shortens verification-only rework, it does not
replace the full local static gate set.

## 5. Canonical main observation

The push run on `main` for merge commit
`da3587c6f10f4fa41adfc4e9c4fe555c436aa23d` is run `52098426819` (attempt 1,
event push, axiom-operational-slice, conclusion success, 639 s from 10:59:53Z
to 11:10:32Z). `landing_observe.sh --main da3587c6f10f4fa41adfc4e9c4fe555c436aa23d`
returned `VERDICT: OBSERVED_SUCCESS`.

## 6. Out of scope and residuals

- Peak process memory on the ARM64 runner was not instrumented. The job
  success and the absence of any allocation or kill message are recorded; a
  step-level memory sampler would need a separate measurement slice.
- The local helper does not run `check-nim-theater`; a contributor still runs
  the declared static gate set before merge.
- The arm64 B-layer seed remains out of scope (ADR-0025 Amendment B); this
  slice only shortens the mint that runs after `make ci-compile`.
- No formula, threshold, required context, ruleset, queue rule, or judge change
  is part of this evidence.
