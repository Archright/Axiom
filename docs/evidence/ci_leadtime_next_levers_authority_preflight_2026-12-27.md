# Next lead-time levers: Authority Preflight notes for four candidates (2026-12-27)

Status: PREFLIGHT ONLY, not approved, not implemented. This note is the
Authority Preflight requested by the slice 7 design notes
(`docs/evidence/ci_leadtime_slice7_design_notes_2026-12-27.md`) for four
remaining candidates: A (ARM64 B-layer pre-seed), B (pull_request x64 `ax`
reuse), C (merge_group license scan reuse on the ARM-skipped path), and D
(external fetch and wait rework). It records what the current measurement
shows, what the present contracts allow or forbid, what would have to be
amended first, how the change would be measured, and what is explicitly not
proposed. It changes no workflow, judge, threshold, ruleset, required
context, `Makefile`, `action.yml`, closure, cache writer, or policy file.
The measurement gate from slice 7 stands: no optimization pull request opens
before a stable post-6A distribution exists (at least 20 observations per
cohort for any tail claim). The post-6A merge_group executed sample is 8
admission-gate cycles and 11 merge_group cycles in total, so no post-6A p50
or p95 is claimed here and none of the four candidates is approved for
implementation by this note.

## 1. Candidate A: ARM64 B-layer pre-seed in the single-writer publisher

### 1.1 What the measurement shows

Slice 7b and the slice 7c correction measured eight post-6A merge_group
cycles that executed `gateway / candidate-build-arm`. In every one of the
eight the job restored the A-layer `nim` scope on ARM64 as an exact hit and
its B-layer restore was a miss (`Cache not found for input keys`), so the
job compiled the candidate from scratch: compile step 168, 169, 174, 172,
114, 169, 171, and 179 s; candidate job wall 200, 186, 194, 208, 132, 193,
189, and 202 s. On the same trees the x64 lane restored its B-layer
(`ci-bootstrap` and `attest / build-base-artifacts` B hit on the same
b-identity), for example run `52141183512`. The ARM B restore therefore asks
for a key that no writer ever seeds.

The gateway lane was on the exact critical path in none of the 44 successful
profiled merge_group attempts (`mg_admission`), with float p50 4.0 s. In the
eight executed post-6A cycles the gateway lane still set the run end: the
aggregate `admission-check` job ends 3 to 4 s after `mint-publish / publish`
which starts after the last gateway job. In the three ARM-skipped cycles the
admission-gate wall was 307, 271, and 307 s against 485, 434, 404, 429,
363, 433, 427, and 426 s for executed cycles. Removing the ARM compile
could move an executed admission-gate run toward the ARM-skipped shape, but
the slice's `func-first-oracle` full-fallback path keeps the whole cycle
pole in 5 of 11 cycles, so the cycle-level benefit is unmeasured and only
the admission-gate lane effect would be attributable.

### 1.2 Why the current contract blocks a seed

1. ADR-0025 Amendment B makes `ci-cache-publisher.yml` the sole B-cache
   writer with "computation, judgment, and test 0" and "republication of
   acceleration output only". A second seeding path for ARM64 payloads
   needs an explicit Amendment B text change; today the amendment names only
   the x64 gate lane and the base lane.
2. The B key is computed by `setup-axiom-toolchain` in `keygen-only` mode
   from `b_identity`, `recipe_hash`, and `a_fp = sha256(a_key)[:32]`. The
   A key contains `RUNNER_OS-RUNNER_ARCH-<scope>-<nim version>-<gcc_fp>-<glibc_fp>-<script_hash>`
   where `gcc_fp` is `sha256(gcc --version)[:16]` and `glibc_fp` is
   `sha256(ldd --version line 1)[:16]`, both measured on the runner. A key
   example from the ARM job on run `52141183512`:
   `axiom-a-nim-Linux-ARM64-nim2.2.10-1b5fcb595b3871bd-125767a321d6b28f-31325e4fe021a1d72fcda780d0785b16039afbcd`
   with B key suffix `b17fa1d38dc7f5e3d36dfcff30e22799` =
   `sha256(ARM A-key)[:32]`; the x64 A key is
   `axiom-a-Linux-X64-8497f84b2b8334c4-f3590395c77ccf34-31325e4fe...` with
   B suffix `a35ab2312be69aa9df190d8824c94669`. Same tree, same
   `b_identity` (for example `aad8309c5e5b` or `0c9e0197c3fe`), same
   `recipe_hash` (`3a962a353b7bb6df86f3ee008587ba4e`) differ only by the
   A key. A publisher running on the x64 runner cannot recompute the ARM
   `gcc_fp` and `glibc_fp` without executing ARM binaries or reading them
   from the job log, and taking a runner-measured value from a log would
   make the publisher derive a key from an untrusted payload field instead
   of from a trusted computation.
3. The publisher's only allowed inputs are the artifacts
   `ci-bootstrap-artifacts` (lane) and `admission-check-base-artifacts`
   (base), verified against a 5-file fingerprint manifest (`bin/ax`,
   `bin/gate_hook`, `bin/precompile_gates`, `bin/install_ax_cas`,
   `proofs/.lake/build/bin/ircheck`). `candidate-arm64` is not one of these
   artifacts: it carries 14 products plus `manifest.txt` (see
   `runner-pool-acceptance.yml` upload step) and has no `ircheck`, no
   `.axiom-b-fingerprint.json` manifest, no `build/nimcache`, no
   `.axiom/cache`, and no `proofs/.lake` or `proofs/build`. The
   `candidate-build-arm` job runs with `provision-scope: 'nim'` and
   `skip-nimble-install: 'true'`, so the Lean toolchain is absent and the
   job cannot build `ircheck` at all. The present B payload contract lists
   nine restore paths in `action.yml` (`build/nimcache`, `.axiom/cache`,
   `proofs/.lake`, `proofs/build`, `build/.axiom-b-fingerprint.json`,
   `bin/ax`, `bin/gate_hook`, `bin/precompile_gates`, `bin/install_ax_cas`)
   and the 5-file fingerprint manifest; the ARM candidate artifact is not
   that payload.
4. `setup-axiom-toolchain` is pinned in the publisher by `TOOLCHAIN_PIN`
   (`a890c15dc...`) and any formula change touches `action.yml` (keygen,
   restore path, or a new input), which is out of scope for the current
   plan (`action.yml` unchanged). The consumer side (`candidate-build-arm`)
   would also have to change: it would need a B restore before the compile
   step, a manifest and fingerprint verification, and a fail-closed skip on
   any mismatch, with `cache-save-enabled: 'false'` and no `restore-keys`
   kept intact.

### 1.3 What an amendment would have to state, for a separate decision

- Amend ADR-0025 Amendment B to add an ARM64 lane to the same single-writer
  publisher, still trigger `workflow_run` on `admission-gate` success, still
  one writer, still no new workflow or required context.
- Make the ARM key computable by the publisher from trusted inputs only:
  either the publisher runs `keygen-only` on an ARM runner with the same
  pinned action (a second runner class for the publisher job), or the key
  binds only `RUNNER_ARCH=ARM64`, the tree's `b_identity`, `recipe_hash`, and
  the ARM A fingerprint derived from a committed formula rather than from a
  runner measurement. Either choice changes the key contract and the
  `action.yml` keygen formula and is an ADR decision, not an implementation
  detail.
- Define the ARM B payload contract: either the `candidate-build-arm` job
  produces the complete 9-path payload plus `ircheck` and the 5-file
  fingerprint manifest (which means adding Lean provisioning to the ARM lane
  and undoing the `nim` scope choice), or the ARM consumer path is defined
  as a separate product-subset key namespace with its own manifest and
  fail-closed verification. Both are consumer contract changes.
- Keep the payload read-only for the candidate: restore is acceleration
  only, never evidence, and a hit must skip only the compile step whose
  output is fully verified (manifest SHA-256, `build_sha`, executable bits,
  `normalized` build identity), with a miss falling back to today's compile.
- Measurement gate: implement only after a stable post-6A distribution (at
  least 20 executed cycles), and then measure the ARM-skipped cohort shape
  against the executed cohort with the gateway float reported per run. The
  compile step saving (114 to 179 s observed) is not claimed as an
  admission-gate saving.

### 1.4 What is not proposed for candidate A

- No new CI job, status context, or workflow on push@main.
- No `restore-keys` on either layer, no second cache writer, no
  `action.yml` change inside this program without a separate ADR approval.
- No ARM compile parallelism increase (peak memory was not instrumented).

## 2. Candidate B: pull_request x64 `ax` candidate reuse

### 2.1 What the measurement shows

In the pull_request venue `gateway / ci-bootstrap` compiles the x64 `ax`
candidate on every run: step 8 plus step 9 wall p50 113.0 s, p95 146.6 s
(n=44). On the S5 supply-reuse hit path (18 of 44 by step-8 time at most
2 s), step 8 is skipped and step 9 still runs `make -f ci/checker.mk
ci-compile-ax` after removing `bin/ax` and the ax nimcache
(`route=ax_recompiled_after_reuse`, p50 102.5 s). The job wall p50 159.0 s,
p95 190.7 s. The PR admission-gate wall is 246 to 263 s in the four most
recent runs, and the `gateway` node is not on the exact critical path in any
of 27 profiled PR runs.

### 2.2 Why the current contract blocks reuse

1. The PR compile is bound to the run that produced it. `axiom/pr-x64-build/v1`
   evidence records `base`, `head`, `candidate`, `tree`, `run`, `attempt`,
   `arch`, `recipe`, `makefile`, `binary`, `nim`, `lean`, `aCacheHit`,
   `bCacheHit`, `reusedBootstrap`, and `route`. The admission-gate verdict
   strictly validates the schema: `.run == $run`, `.attempt == $attempt`,
   `.tree == $tree`, `.arch == "X64"`, `.provenance == "verified"`, and
   `route` must be `bootstrap_compile` with `reusedBootstrap == false` or
   `ax_recompiled_after_reuse` with `reusedBootstrap == true` and
   `bCacheHit == true`. An artifact produced by another run can never
   satisfy the `run`/`attempt` binding, so cross-run reuse is not merely
   unapproved, it is rejected by the schema today.
2. The PR venue is the candidate's own compile. The PR framing is that the
   candidate is the subject under test: the `ax` binary is compiled from the
   PR head tree with the PR's toolchain so that the verdict judges the PR's
   code, not a cached binary from another tree or another run.
3. `ci-bootstrap` does not upload `ci-bootstrap-artifacts` on pull_request
   runs (`if: github.event_name != 'pull_request' || ... mode == 'full'`),
   so no PR-side artifact exists for a later PR run to read, and the
   publisher only reacts to `admission-gate` completion and only publishes
   merge_group and base payloads.
4. Repetition that could make reuse matter is rare in the measured frame:
   in 391 pull_request admission-gate runs there are 2 repeated head SHAs
   (`f556268f2cce` and `b7853c9bc7d7`, both failure pairs within 10 minutes
   on 2026-12-22), and neither pair has a success; the base-tree B-layer is
   of the base, not the candidate.

### 2.3 What an amendment would have to state, for a separate decision

- A new evidence route value and schema revision (for example
  `ax_reused_verified_candidate`) with the source run, source attempt,
  source artifact id, and artifact digest recorded, plus a verdict-side
  check that the reused binary's SHA-256 equals the recorded candidate
  digest and that tree, toolchain, recipe, and Makefile identity match.
- A PR trust contract change: the PR venue would accept a candidate `ax`
  produced by an earlier run on the same synthetic merge tree and same
  toolchain identity. This is a material weakening of "candidate is built
  in the run under test" and needs explicit approval, not a schema tweak.
- A storage path for the candidate artifact: currently no PR artifact is
  uploaded and the publisher does not publish PR trees.
- Measurement gate: the observed hit rate is near zero (2 repeated head
  SHAs in 391 runs, no success); the candidate is not actionable until a
  repeated-tree rate above noise is measured, and even then the PR compile
  is the subject under test, recorded in slice 7 as residual 8.

### 2.4 What is not proposed for candidate B

- No cross-PR, cross-tree, or base-tree binary reuse for the candidate.
- No change to the `axiom/pr-x64-build/v1` schema in this program.

## 3. Candidate C: merge_group license scan reuse on the ARM-skipped path

### 3.1 What the measurement shows

`publication-integrity.yml` `license-scan-shards` runs on merge_group,
schedule, and workflow_dispatch events only, always with `SHARD_COUNT = 5`.
The shards partition `git ls-tree -r -l HEAD` files minus VCS-ignored names
into five parts and run ScanCode 32.5.0 pinned by
`tools/ci/requirements-scancode.txt`; the `license-scan` aggregate checks
`SHARD_COUNT -eq 5`, rejects duplicate paths, merges the shard reports
deterministically, checks that the merged path set equals the expected
scannable set, and then runs `publication_license_eval`.

Post-6A merge_group cycle data: `publication-integrity` walls were 299, 312,
258, 295, 283, 293, 268, 317, 288, 297, and 316 s across the 11 cycles (max
317 s), and in no cycle was it the cycle pole: the pole was
`admission-gate` in 6 cycles and `axiom-operational-slice` in 5. In the
ARM-skipped cycles the publication-integrity runs were 312, 293, and 297 s
against admission-gate runs of 307, 271, and 307 s; the whole cycle ended
later at 344, 328, and 308 s, so publication-integrity was never the cycle
pole. The earlier cohort B
numbers (30 most recent publication-integrity runs) give license-scan-shards
job wall p50 157.5 s, p95 218.2 s across all shards and shard 0 p50 195.5 s
with scan step p50 162.5 s.

Tree repeat rate: in the 80 most recent merge_group admission-gate runs, the
tested trees have 78 distinct tree OIDs and 2 trees that repeat, both on
2026-12-25 within one hour and both failure pairs: `6daa7c4f3c09`
(`51823316822` and `51821989039`, both failure) and `dfe1f4e532cc`
(`51820166439` success and `51818859899` failure). In the 40 most recent
merge_group publication-integrity runs, the 60 most recent merge_group
operational-slice runs, the 60 most recent pull_request admission-gate runs,
and the 60 most recent pull_request operational-slice runs there are zero
repeated tree OIDs. The merge_group head SHA itself is unique in all 998
runs. The scan inputs do change between cycles: the scan reads the HEAD
tree blobs, so every merge that changes any path changes the set, and the
slice 7c tree comparison shows consecutive commit trees differ by 1 to 9
paths in most of the 11 post-6A cycles (the queue trees are synthetic merge
commits and are not a chain of the landed main commits).

### 3.2 Why the current contract makes this weak

1. The key would be bound to the HEAD tree OID plus policy bytes, scanner
   version, lock, and partition algorithm. With 2 repeated trees in 80
   runs (2.5 percent of runs, 2 of 78 distinct trees) and zero repeats in
   the other frames, the hit rate is at the noise floor and the scan is not
   the cycle pole in any of the 11 cycles.
2. A reused scan report is not acceleration like a compile cache: it is a
   verdict input for a required publication surface. Reusing an adjudicated
   verdict would need the same single-writer trust as the B-layer and an
   explicit statement that the cached report is bound to the exact tree and
   policy bytes; reusing only raw ScanCode JSON still requires the aggregate
   to re-run the completeness checks and `publication_license_eval`. Either
   path needs a policy or contract amendment, and the aggregate's set
   equality check and `SHARD_COUNT = 5` must stay.
3. No cache writer exists for this venue: publication-integrity runs inside
   merge_group, and the only default-branch cache writer is the B-layer
   publisher. Adding a new writer namespace is a new authority decision.

### 3.3 What an amendment would have to state, for a separate decision

- Input identity: HEAD tree OID, full scannable path set with blob IDs,
  `compliance/policy/**` license policy bytes, provenance/attribution
  files, ScanCode version and lock digest, and the shard partition
  algorithm, all byte-identical, otherwise a miss.
- What is reused: raw per-shard ScanCode JSON only, with the aggregate
  re-evaluating `SHARD_COUNT`, uniqueness, set equality, and
  `publication_license_eval`; an adjudicated verdict is never reused.
- Writer and storage authority: explicit single-writer rule, fail-closed
  on any mismatch or partial report, no `restore-keys`.
- Measurement gate: implement only if a repeated-tree rate above the noise
  floor is measured over at least 20 post-6A cycles and publication-integrity
  is shown to be a cycle pole; today it is 0 of 11.

### 3.4 What is not proposed for candidate C

- No change to `SHARD_COUNT = 5`, shard partition, ScanCode pin, or
  `publication_license_eval`.
- The license scan does not run on the pull_request venue at all, so this preflight proposes no reuse there and the pull_request venue stays on its current path.

## 4. Candidate D: external fetch and wait rework

### 4.1 Re-count from the earliest failing job

The slice 7b taxonomy labelled 8 merge_group failures as a choosenim
`init.sh` content change and grouped external wait loosely. The slice 7c
re-classification by the earliest failing job gives, in the 68 logged rows
(2026-12-09T09:47Z to 2026-12-27T10:25Z):

- GitHub platform network and artifact storage: 2 runs. `52094637693`
  (github.com connect timeout of about 133 s on three git attempts at
  `gateway / select`) and `51818859899` (artifact download ECONNRESET at
  `gateway / proof-reconcile`).
- Third-party upstream or external service: 12 runs. sigstore transparency
  log HTTP 500 (4), `nim-lang.org` HTTP 522 (2), `nim-lang.org` archive
  download timeout curl 28 (2), Lean elan reinstall leaving Lake unusable
  (2), GitHub release asset HTTP 403 for the pinned libpcre3 package in
  `mint-prepare` (1) and for the pinned toolchain archive (1).
- Toolchain cache state: 4 runs, the missing `checksums` package family
  (DEBT#509).
- Local run state: 3 runs, two `E_BASE_UNRESOLVED` shallow-history cap and
  one admission evaluation that hit GitHub API HTTP 503 for the pull
  request request and ended without a verdict JSON (`49320531828`).
- Judge and verdict: 46 runs. Product: 2 runs.

In the 73-row window (adding the 5 early 2026-12-09 rows) the same classes
are 2, 12, 4, 3, 50, and 2.

### 4.2 What is already landed and what is not a lever

The three large classes already have their fixes landed on main:

- `nim-lang.org` archive download: pull request 1592 (`01337b984`,
  2026-12-25T16:14:32Z) pinned the release archive in the runner-pool select
  job and admission-gate pin; pull request 1594 (`cd46ae1ed`,
  2026-12-25T18:15:37Z) moved `setup-axiom-toolchain` for both architectures
  to the pinned GitHub release archive with SHA-256 check and curl
  `--retry 4 --retry-all-errors --retry-delay 2 --retry-max-time 60
  --connect-timeout 10 --max-time 180`. The current action body no longer
  downloads a choosenim installer script.
- DEBT#509 missing checksums: pull request 1600 (`9f839e8ef`,
  2026-12-25T22:12:50Z) pre-seeds the nimble official package list on the
  full-scope gateway shard.
- Since those fixes the merge_group admission-gate failure rate is 1 of 62
  runs (1.6 percent) after pull request 1600; the one failure
  (`52094637693`) is the github.com connect timeout and it sits before a
  later success with gap 1870 s.

The `verdict ROT_ALLOWLIST` class (28 runs) is the verdict outcome of judge
checks, not an external wait; it is not reduced by a retry or timeout on
network calls. The sigstore transparency log HTTP 500 failures (4 runs, no
later success on the same PR) belong to the attestation publisher; a
retry in the attest step is a change to a trusted producer and needs its
own decision.

### 4.3 What a separate decision would have to state

- Scope is only the upstream fetches and timeouts that remain after the
  landed pins: GitHub release asset fetch (`curl` in the mint and toolchain
  paths), the sigstore tlog call, and the Lean elan install step. It is not
  a generic GitHub API retry wrapper: the GitHub API appears once as HTTP
  503 for a pull request read (`49320531828`) and once as a git connect
  timeout (`52094637693`), 2 runs of 68.
- Bounded retry only on idempotent reads, with a hard timeout, no change to
  fail-closed semantics: a fetch that still fails fails the job as today; a
  retry never returns a different verdict and never caches a partial
  payload.
- Any retry inside `setup-axiom-toolchain` or the attest producer touches
  a trusted action or producer and interacts with `TOOLCHAIN_PIN` and
  `config/executor_authority.json`; it is an authority change, not a CI
  wrapper.
- Measurement gate: the residual frequency after the landed fixes is 1
  merge_group failure in 62 runs (both GitHub platform and third-party
  classes together), below the noise floor for a change with its own cold
  and pin-rotation cost. Measure over at least 20 post-6A cycles before any
  implementation, and separate the 3 classes per venue.

### 4.4 What is not proposed for candidate D

- No generic GitHub API retry wrapper, no auto-merge or queue retry.
- No change to the judge, verdict, or fail-closed checks.
- No rework of the `verdict ROT_ALLOWLIST` or `NO_CERT` classes here.

## 5. Explicit non-proposals

- No wider gateway parallelism (peak memory was not instrumented).
- No auto-merge queue reaction optimization (the 17 s saving was not
  established; slice 6A claims only the 22 s compile step saving).
- No merge queue concurrency or batch change, no ruleset or required
  context change, no bypass.
- No PR workflow compression for its own sake and no further local
  preflight beyond the slice 6C helper and the slice 7 `check-nim-theater`
  check.
- No new CI job, status context, `restore-keys`, `Makefile` change, or
  `action.yml` change as part of this note.

## 6. Reading

All four candidates are preflight notes, not approvals. A and B are blocked
by present contracts (Amendment B and the PR evidence schema) and need an
ADR or contract amendment first; C and D are not justified by the measured
frequency (C: 2 repeated trees in 80 merge_group runs, never a cycle pole;
D: residual 1 of 62 merge_group failures after the landed pins). None is
opened as an implementation pull request. The next action for this program
is to keep collecting post-6A merge_group cycles (8 executed, 11 total) and
re-run the per-cohort distribution once at least 20 observations exist; the
slice 7c correction and this preflight note are the last documentation
deliverables of the slice 7 series.
