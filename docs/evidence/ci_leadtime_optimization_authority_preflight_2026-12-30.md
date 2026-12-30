# PR-to-main lead-time optimization: Authority Preflight for the remaining candidates (2026-12-30)

Status: PREFLIGHT ONLY, not approved, not implemented. This note records the
ordered decisions requested after slices 8B-3 and 8B-4 (2026-12-30) for the
remaining lead-time items: admission-gate attest/verdict chain, gateway
mint-publish chain (ARM64 B-layer), job queue wait and runner capacity,
readiness-verdict chain, publication-integrity license-scan partition (PI-1),
and the Next-lever A/B/C/D plus 8D/8E candidates. It changes no workflow,
tool, action, policy, config, closure, ruleset, required context, App, judge,
evaluator, or verdict. Measurement is read-only: existing evidence documents,
GET-only GitHub REST API readback, and the repository files named below.

## 1. Authority baseline and measurement basis

- Ultimate purpose: shorten the PR-to-main lead time while preserving the full
  verification scope, B-owned judge and evaluator verdict authority, evidence
  and verdict identity, fail-closed semantics, and GitHub ruleset, merge queue,
  and native MERGE authority.
- Program invariants for every candidate below: `config/policy/**` unchanged;
  ruleset, required contexts, merge queue, and native MERGE unchanged; no new
  CI job or status context; no `--admin`, no bypass actor, no direct push to
  `main`, no rewrite of pushed history; evidence and verdict identity
  unchanged.
- Measurement basis: the natural `merge_group` cohort of slice 8B-3 and 8B-4
  (PRs 1703 through 1711, with PR 1712 recorded separately), the new readbacks
  on admission-gate run `52696713203` (PR 1716, synthetic head `7289626c`,
  verdict-last chain), admission-gate run `52509659370` (PR 1704, synthetic
  head `0b97ee63`, mint-publish-last chain), and axiom-operational-slice run
  `52696712907` (PR 1716), all fetched with GET-only `gh api` calls.
- Post-6A distribution gate: a readback of
  `repos/Archright/Axiom/actions/workflows/admission-gate-v2.yml/runs?event=merge_group`
  (pages 1 to 3) filtered to `run_attempt == 1`, `conclusion == success`, and
  `created_at >= 2026-12-27T10:59:51Z` (the slice 6A landing instant) returns
  66 runs, oldest `2026-12-27T11:25:45Z` and newest `2026-12-30T07:24:35Z`.
  The n>=20 observation gate for a post-6A tail claim is therefore satisfiable
  now; this preflight does not itself claim p50, p95, dominance, or an SLO. A
  separate diagnostic measurement slice records the n>=20 distribution and the
  gating-chain attribution.

## 2. Item 1: admission-gate attest to verdict chain

### 2.1 What the measurement shows

- Slice 8B-4 verdict-last rows (5 of 9): the gating chain is
  `anchor-resolve > attest > mint-prepare > verdict > admission-check`; attest
  p50 237 s (189 to 313), mint-prepare p50 22 s (19 to 26), verdict p50 40 s
  (23 to 49 typical), aggregate p50 3 s. Inside attest: build-base-artifacts
  42 to 66 s, go-critical-lane 100 to 145 s, admission-independents 68 to
  90 s (parallel), attest/admission-check 34 to 55 s. The PR 1703 verdict
  outlier (240 s job) is 172 s of B checkout plus 57 s of predicate; the other
  eight rows checkout in 3 to 7 s and evaluate the predicate in 13 to 21 s.
- New readback, admission-gate run `52696713203` (PR 1716, synthetic head
  `7289626ce4a0f4f8306711e5d228164a6c2677e9`, attempt 1, success): gate wall
  326 s, verdict-last chain. Bucket weights: anchor-resolve -1 s, attest
  223 s, mint-prepare 17 s, verdict 33 s, admission-check 4 s.
  - attest / build-base-artifacts: 49 s job; queue wait 46 s; setup toolchain
    23 s; upload base artifacts 6 s; upload nimcache 4 s.
  - attest / go-critical-lane (lane 1): 111 s job; setup toolchain 30 s
    (A-layer restore 20.4 s for an 817 MB payload, B-layer restore 2.7 s,
    system deps 5.0 s, probes 0.6 s); evidenceId contract check 29 s;
    GO-critical admission tests 28 s; upload nimcache 4 s.
  - attest / go-critical-lane (lane 0): 86 s job; setup toolchain 23 s;
    evidenceId contract check 28 s; GO-critical admission tests 17 s.
  - attest / admission-independents: 75 s job; setup toolchain 23 s; core
    purity gate 3 s; root layout gate 23 s; re-derive admission identity 11 s.
  - attest / admission-check: 58 s job; setup toolchain 30 s (A-layer restore
    20.4 s); checkout B 5 s; checkout H 3 s; SL-20 repository surface
    admission 3 s; download base-built artifacts 5 s; download
    admission-independents evidence 2 s; witness-only 1 s; upload admission
    records 2 s.
  - mint-prepare / prepare: 15 s job. verdict / admission-check: 31 s job
    (checkout B 4 s, admission predicate 18 s). Aggregate admission-check:
    4 s job.
- The 8B-4 verdict outlier (PR 1703) is platform checkout latency on one row,
  not a code path; the other rows show 3 to 7 s checkout.

### 2.2 Why the current contract blocks a repository-only change

- The dominant serial cost is inside the pinned reusable workflow
  `.github/workflows/admission-check.yml@3c3093d87d59aa8d59302ac0f9621c913b6f5a89`.
  The blob at that pin equals the blob at current `main` and equals
  `config/trusted_writer_set.json` `trustedAdmissionWorkflowSha`
  (`5bd930f0a36c460f4aea683142acc2e281089b88`) and
  `config/policy/epoch_manifest.json` `productionExecutionPin`.
- Any edit to `admission-check.yml` changes its blob and requires an atomic
  epoch transaction: the new blob in `trustedAdmissionWorkflowSha`, the same
  value in `productionExecutionPin`, a `ciEpochId` advance, and caller pin
  rotation in `.github/workflows/admission-gate-v2.yml` (the two `attest` and
  `verdict` `uses:` lines).
- The App hard-fails the PR venue when `trustedAdmissionWorkflowSha` changes:
  the reason class is `tws_protected_field:trustedAdmissionWorkflowSha`
  (ADR-0054 section 4, ADR-0055 section 2.2). ADR-0054 section 3 and ADR-0055
  section 4.4 route that transaction through the audited break-glass lane:
  a point-in-time architect approval recorded before the merge command, a
  drained merge queue, ruleset snapshots for `27097366` and `27525972`,
  temporary bypass actors on both rulesets, one native merge with an explicit
  head match, and immediate restore with readback. The program invariants
  forbid bypass actors and ruleset mutation, so this slice does not open such
  a change.
- `.github/actions/setup-axiom-toolchain/action.yml` is one of the four TWS
  producer pins verified by the deployed App (`TWS_PINS`); changing the setup
  action or its provision-scope contract requires a human-root App pin
  rotation and redeploy (ADR-0054 section 5).
- The caller workflow `admission-gate-v2.yml` is a plain App trust-surface
  manifest path (mismatch-only auto-admit, precedent PR #1169), but a caller
  change alone cannot remove work inside the pinned callee, and a pin change
  without the epoch transaction fails closed.

### 2.3 Candidate levers examined

- Provision-scope narrowing (full to nim or runtime) in the attest aggregate
  job and the go-critical-lane jobs: rejected as unsafe. The witness-only step
  runs `bin/ax cert attest --witness-only`, which invokes `attestChain`; its
  stage (c) `attestKernelStage` in `src/verification/attestation_orchestrator.nim`
  executes `reexecuteLeanObservedKernel` and `reexecuteZ3Observed`, so Lean and
  Z3 are required. The `nim` scope drops `~/.elan` (the dominant share of the
  payload) and `runtime` drops the toolchain; both would break stage (c)
  fail-closed. The admission-independents job runs only Nim compiles and
  B-built judges, but it is a parallel branch that finishes before
  go-critical-lane and is not on the gating chain.
- Removing the evidenceId contract self-check (28 to 29 s per go-critical
  lane) or trimming go-critical tests: these are B-owned judge inputs and a
  verification-scope change, not an optimization; not proposed.
- Avoiding the duplicate A-layer restore across jobs: the restore is executed
  by the TWS-pinned setup action in each job's isolated runner; sharing the
  toolchain across jobs would require a new job-level artifact contract and a
  trust-surface change.
- The verdict job B checkout and predicate are B-owned judge execution; the
  PR 1703 172 s checkout is a platform outlier.

### 2.4 What a decision would have to state

- Whether to authorize an epoch transaction that changes `admission-check.yml`
  for performance-neutral work elimination only (no change to judge inputs,
  verification scope, thresholds, fail-closed predicates, or the verdict
  schema), with the exact diff, the new blob, the four-value epoch update
  (`trustedAdmissionWorkflowSha`, `productionExecutionPin`, `ciEpochId`, caller
  pins), the expected App reason class, the break-glass approval record, and
  the before/after measurement gate over n>=20 natural merge_group cycles.
- Alternatively, reject the transaction and keep the attest chain as is.

### 2.5 What is not proposed

- No judge, evaluator, threshold, verdict-schema, or verification-scope
  change; no skip of the evidenceId self-check or the witness stages; no new
  job or status context; no `action.yml` change; no bypass.

## 3. Item 2: gateway to mint-publish chain (ARM64 B-layer)

### 3.1 What the measurement shows

- Slice 8B-4 mint-publish-last rows (4 of 9): the gating chain is
  `anchor-resolve > closure-deriver > gateway > mint-publish > admission-check`;
  closure-deriver 24 to 35 s, gateway 331 to 458 s (p50 351.5), mint-publish
  20 to 39 s, aggregate 2 to 5 s. Inside gateway: select 20 to 28 s,
  ci-bootstrap 42 to 58 s, candidate-build-arm 198 to 213 s (p50 205.5),
  gateway-shard max 70 to 177 s (p50 82.5), identity-gate 17 to 32 s,
  proof-reconcile 10 to 17 s, executed-jobs 2 to 5 s.
- New readback, admission-gate run `52509659370` (PR 1704, synthetic head
  `0b97ee63`, attempt 1, success): gateway bucket 458 s.
  - gateway / select: 25 s job, queue wait 21 s, compile selector 9 s.
  - gateway / ci-bootstrap: 46 s job, setup toolchain 24 s, upload 7 s.
  - gateway / candidate-build-arm: 213 s job; checkout 3 s; setup toolchain
    19 s; compile candidate (arm, once) plus manifest 183 s.
  - gateway / gateway-shard matrix (8 shards): shards complete 29 to 177 s;
    the slowest shard (shard 2) spends 131 s in checkout (network outlier) and
    16 s in the shard run; the next slowest (shard 1) is 107 s with 49 s
    setup and 35 s shard run; typical shards are 29 to 62 s.
  - gateway / gateway-identity-gate 21 s; proof-reconcile 14 s;
    executed-jobs 2 s. mint-publish / publish 37 s (checkout B 7 s, B supply
    restore 14 s, ledger step 4 s). Aggregate admission-check 4 s.
- Slice 6A already parallelized the eight gateway binaries
  (`make gateway-binaries -j"$(nproc)"`, 44.5 s to 22.5 s on the 4-core ARM
  runner). The remaining 183 s is the candidate compile itself, performed from
  scratch because the ARM64 B-layer restore misses.

### 3.2 Why the current contract blocks a repository-only change

- ADR-0025 Amendment B makes `ci-cache-publisher.yml` the sole B-cache writer
  with computation, judgment, and test 0, republishing only acceleration
  output; the amendment names the x64 gate lane and the base lane, and no
  ARM64 seeding path exists.
- The B key is computed by `setup-axiom-toolchain` from `b_identity`,
  `recipe_hash`, and the A fingerprint; the A key embeds runner-measured gcc
  and glibc fingerprints and the architecture. The x64 publisher cannot
  derive the ARM A key from trusted inputs without executing ARM binaries or
  reading runner output from a log.
- The `candidate-arm64` artifact is not the nine-path B payload: it has no
  `ircheck`, no `.axiom-b-fingerprint.json` manifest, no `build/nimcache`, no
  `.axiom/cache`, and no `proofs/.lake`; the ARM job runs with
  `provision-scope: 'nim'` and `skip-nimble-install: 'true'`.
- `runner-pool-acceptance.yml` is a plain App trust-surface manifest path
  (mismatch-only auto-admit), pinned in `admission-gate-v2.yml` at
  `c826f192d6baca831f6d379dc5a95d16ce5b946a`; changing the callee requires a
  caller pin rotation in the same logical change. The setup action remains a
  TWS producer pin.

### 3.3 What a decision would have to state

- An ADR-0025 Amendment B text change adding an ARM64 lane to the same
  single-writer publisher, still triggered on `admission-gate` success, still
  one writer, still no new workflow or required context.
- The ARM key contract computed from trusted inputs only: either a publisher
  job on an ARM runner that runs the same pinned `keygen-only` action, or a
  committed formula binding `RUNNER_ARCH=ARM64`, `b_identity`, `recipe_hash`,
  and the ARM A fingerprint without runner-measured gcc/glibc values; either
  choice changes the key contract and `action.yml` and is an ADR decision.
- The ARM B payload contract: either the ARM job produces the complete
  nine-path payload plus `ircheck` and the five-file fingerprint manifest
  (which requires Lean provisioning in the ARM lane), or a separate
  product-subset key namespace with its own manifest and fail-closed
  verification; both change the consumer contract in
  `runner-pool-acceptance.yml`.
- The read-only-for-candidate rule: restore is acceleration only, never
  evidence; a hit skips only the compile step whose output is fully verified
  (manifest SHA-256, build SHA, executable bits, normalized build identity);
  a miss falls back to today's compile.
- The measurement gate: implement only after the n>=20 post-6A distribution,
  and measure the ARM-skipped cohort shape against the executed cohort with
  the gateway float reported per run.

### 3.4 What is not proposed

- No second cache writer, no `restore-keys`, no `action.yml` change inside this
  program without a separate ADR approval, no new CI job or status context, no
  compile-parallelism increase without peak-memory instrumentation.

## 4. Item 3: job queue wait and runner capacity

### 4.1 What the measurement shows

- Repository variable readback (`gh api repos/Archright/Axiom/actions/variables`):
  `CI_RUNNER_MAP` is `{"x64":"ubuntu-24.04","slim":"ubuntu-slim","arm64":"ubuntu-24.04-arm"}`.
  The repository has zero self-hosted runners
  (`gh api repos/Archright/Axiom/actions/runners` returns `total_count: 0`).
  Every merge_group job therefore runs on a GitHub-hosted standard runner.
- Job queue wait (`created_at` to `started_at`): slice 8B-4 records PR 1703
  attest go-critical-lane and admission-independents created 11:02:46Z and
  started 11:04:47Z and 11:04:52Z (121 to 126 s), gateway select and sl09-scope
  created 11:02:42Z and started 11:04:25Z and 11:04:30Z (103 to 108 s), and
  build-base-artifacts 12 s; PR 1704 closure-deriver 48 s, build-base-artifacts
  83 s, select 21 s, candidate-build-arm 6 s. Run `52696713203` has
  build-base-artifacts queue 46 s, closure-deriver 31 s, select 17 s. Other
  rows show top waits of 15 to 23 s, mostly on the first job.
- The REST API does not split `created_at` to `started_at` into concurrency
  queue wait versus runner assignment and provisioning (spec section 2.3,
  Q18); the gap is reported as queue wait only.

### 4.2 Why the current contract blocks a repository-only change

- Runner label, runner size, and account concurrency are GitHub platform and
  billing settings, not repository files. Changing `vars.CI_RUNNER_MAP` is an
  operator action outside repository PR authority and changes cost.
- Reimplementing a scheduler or queue is forbidden by the program invariants;
  reducing job fan-out would change the workflow DAG or verification scope;
  merge queue concurrency and batch settings are ruleset authority.
- A queue-wait measurement is only meaningful per job and per venue; the
  post-6A distribution over n>=20 cycles is required before any capacity
  claim.

### 4.3 What a decision would have to state

- Whether to evaluate larger GitHub-hosted runner labels or higher account
  concurrency against cost, using a measured n>=20 distribution of job queue
  wait per job and the concurrency overlap of the six merge_group workflows.
- Any accepted change must keep the same job DAG, required contexts, and
  verification scope, and must be observed in the post-change natural
  merge_group cohort.

### 4.4 What is not proposed

- No scheduler or queue reimplementation, no merge queue concurrency or batch
  change, no workflow fan-out reduction, no runner variable change in this
  slice.

## 5. Item 4: readiness-verdict and axiom-operational-slice chain

### 5.1 What the measurement shows

- Slice 8B-4: `readiness-verdict` is the last finisher in 3 of 9 cycles
  (PR 1705 22 s, PR 1704 43 s, PR 1711 54 s after the App check completion).
- New readback, axiom-operational-slice run `52696712907` (PR 1716, synthetic
  head `7289626c`, attempt 1, success): producer job
  axiom-operational-slice 220 s (contract preservation `make verify-contract`
  161 s, setup toolchain 17 s, release verifier 9 s, relocation measurement
  10 s, fresh prove 6 s); static-gates 234 s; readiness-tests 208 s;
  kani-c3-refutation 171 s; func-first-oracle 109 s (batch 16 active); then
  readiness-payload 93 s (setup toolchain 21 s: A-layer restore 12.2 s,
  B-layer restore 1.1 s, system deps 5.6 s; collect R1 to R8 16 s; readiness
  gate 40 s) and readiness-verdict 6 s. The serial tail is 220 + 93 + 6 =
  319 s; readiness-verdict completed at 06:47:33Z, 21 s after admission-check
  at 06:47:12Z.

### 5.2 Why the current contract blocks a repository-only change

- Residual slice 4 already closed the toolchain-scope narrowing: the readiness
  collector records `toolchain.lean` from `lean --version`, the gate records
  the Lean identity, and the gateway E2E runs `bin/ax prove`, which needs
  `lake build` and `~/.elan`. `provision-scope: 'nim'` would break the
  readiness identity fail-closed.
- The readiness E2E memo (`AXIOM_READINESS_E2E_MEMO`) exists only as an
  opt-in test switch (slice 4) and is absent in every workflow. Its identity
  binds the E2E source sha256, the `ax` binary sha256, the compile profile,
  and the Nim version; it does not bind Lean or Z3 versions or the evidence
  snapshot. Using it for the CI gate judgment would require a new identity
  contract and fail-closed invalidation rules.
- `config/readiness_policy.json`, `src/gate/runners/readiness_start_gate.nim`,
  `tools/readiness_evaluator.nim`, and `tools/ci/readiness_collect_ci.nim` are
  in the local advisory `trustSurface` list and are contract inputs; changes
  need a contract decision, not a workflow-only cache.
- `.github/workflows/axiom-operational-slice.yml` itself is a plain App
  trust-surface manifest path (mismatch-only auto-admit, precedents PR #1586,
  #1596, #1708), so a workflow-only change can land through the normal queue,
  but no such change has been shown to be safe and effective without the
  readiness contract change.

### 5.3 What a decision would have to state

- Whether to define a cross-run readiness E2E memo contract whose identity
  binds Lean and Z3 versions, the evidence inputs, and the exact E2E source,
  with a single writer, exact-key restore, and fail-closed invalidation; or to
  keep the chain as is.
- Whether the `make verify-contract` producer cost is a protection surface
  that stays unchanged (the slice 3 and residual notes treat the declared gate
  set as the protection surface, not a compression target).

### 5.4 What is not proposed

- No gate skip, no workflow-only cache without an identity contract, no
  change to readiness thresholds, policy, or the required context.

## 6. Item 5: publication-integrity license-scan partition (PI-1)

### 6.1 What the measurement shows

- Slice 8B-4: publication-integrity is the last finisher in 1 of 9 cycles
  (PR 1708, 1 s gap), and has 5 to 364 s of slack in the other 8 cycles.
- Slice 8B-3: publication-integrity wall p50 290 s; license-scan-shards weight
  p50 246 s, float 2 s, saving cap 0, critical in 0 of 9; measured shard scan
  steps 118.56, 153.88, 175.90, 203.38, and 215.04 s (spread about 96.5 s)
  against an LPT partition within 2 bytes; `C=16384` was already implemented
  by PR #612; prior #600 expected 0 to 30 s.
- `SHARD_COUNT=5` is pinned in three places in
  `.github/workflows/publication-integrity.yml` (matrix length, the awk
  `-v n=` value, and the `SHARD_COUNT -eq 5` assertion) and in
  `tests/ci/test_publication_shard_merge.nim` (static coupling test and
  mutation fixture). Residual slice 5 closed the candidate: the merge_group
  slot budget is already 20 of 20, the partition is within 0.1 percent by
  bytes, the tail is scan compute and runner scheduling, and adding shards
  would break the pinned contract.

### 6.2 Decision requested

- Keep PI-1 closed unless the n>=20 post-6A distribution shows
  publication-integrity as the cycle pole. No contract amendment is justified
  by the measured distribution.

### 6.3 What is not proposed

- No `SHARD_COUNT` change, no partition algorithm change, no scanner pin
  change, no spec or workflow edit for this item.

## 7. Item 6: Next-lever A/B/C/D and 8D/8E

- Candidate A (ARM64 B-layer pre-seed in the single-writer publisher) is
  item 2 above; it requires the ADR-0025 Amendment B amendment.
- Candidate B (pull_request x64 `ax` candidate reuse): blocked by the
  `axiom/pr-x64-build/v1` schema, which binds `run`, `attempt`, `tree`, and
  `binary` and admits only the two existing route values; the PR venue
  compiles the candidate `ax` as the subject under test. Measured repetition
  is 2 repeated head SHAs in 391 pull_request admission-gate runs with no
  success, so it is not actionable.
- Candidate C (merge_group license-scan reuse on the ARM-skipped path):
  repeated tree rate is 2 of 80 merge_group admission-gate runs, zero in the
  other measured frames, and the cycle pole count is 0 of 11; a reused scan
  report is a verdict input for a required publication surface and would need
  a single-writer trust contract; not justified.
- Candidate D (external fetch and wait rework): after PR #1592, #1594, and
  #1600 the residual merge_group admission-gate failure rate is 1 of 62
  runs; the sigstore transparency log HTTP 500 class (4 runs) belongs to the
  attestation producer and any retry in a trusted producer or action is an
  authority change; not justified.
- 8D (ARM64 pre-seed) equals candidate A and item 2.
- 8E (dependency-closure refinement): pinned Nim 2.2.10 lacks the
  compiler-authoritative IC dependency sidecars (`.deps.nif`, `.s.deps.nif`,
  slurped files exist only in `devel`), `nim genDepend` does not record
  `staticRead` or compile-time reads, and global inputs (`axiom.nimble`,
  `Makefile`, `config.nims`, linter) affect the whole probe universe, so a
  dependency model would still full-scan for the measured triggers; no change
  is justified.
- Decision requested: keep B, C, D, and 8E closed; A and 8D proceed only
  through the item 2 ADR amendment.

## 8. Decision summary and sequencing

- D1 (item 1): authorize or reject the epoch transaction for a
  performance-neutral change to `admission-check.yml`; until decided, no
  change to the pinned callee or the setup action is opened.
- D2 (item 2 and 8D): authorize or reject an ADR-0025 Amendment B amendment
  for an ARM64 single-writer lane and its key and payload contract.
- D3 (item 3): authorize or reject a platform runner and capacity evaluation
  against cost, using the n>=20 queue-wait distribution.
- D4 (item 4): authorize or reject a readiness E2E memo identity contract that
  binds Lean, Z3, and the evidence inputs.
- D5 (item 5): keep PI-1 closed unless the n>=20 distribution changes the
  cycle-pole observation.
- D6 (item 6): keep B, C, D, and 8E closed; A and 8D follow D2.
- Until a decision, no optimization pull request opens. Two diagnostic slices
  proceed independently of these decisions: the profiler gating-chain
  attribution fix (last-finisher chain, section 2.5.2 of the metric spec) and
  the n>=20 post-6A distribution measurement.
