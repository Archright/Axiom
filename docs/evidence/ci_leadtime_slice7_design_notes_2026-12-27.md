# Slice 7 design pre-approval notes: three candidate lead-time levers (2026-12-27)

Status: DESIGN ONLY, not approved, not implemented. Each section below is a
proposal for an independent Authority Preflight and a separate decision.
Nothing in this document changes a workflow, judge, threshold, ruleset,
required context, or cache writer. The numbers are the slice 7 measurements
(`docs/evidence/ci_leadtime_slice7_measurement_2026-12-27.md`) and are quoted
only to size the candidate; no saving is claimed.

## 1. ARM64 B-layer seed (ADR-0025 Amendment B amendment proposal)

### 1.1 Measured facts

- Pre-6A merge_group `gateway / candidate-build-arm` job wall p50 215.0 s,
  p95 225.2 s (n=37). Step 4 "Compile candidate (arm, once) + manifest" p50
  194.0 s, p95 204.0 s. Post-6A compile step 168 s and 169 s (n=2), job wall
  200 s and 186 s (n=2).
- `setup-axiom-toolchain` step in that job: p50 12.0 s (A-layer hit).
- The gateway node carries the whole candidate compile; its tail after
  `candidate-build-arm` is the 8-shard consumption, p50 92.0 s pre-6A, 95 s
  and 112 s post-6A.
- The admission-gate critical path (profiler v2, 45 merge_group attempts)
  has `gateway` on the exact critical path in 0 of 44 successful runs, float
  p50 18.0 s, p95 23.8 s. `attest` lane p50 211.0 s and the binding edge
  `anchor-resolve -> admission-check` 44/44 define the pole.
- Therefore the expected effect of an ARM64 seed is confined to the gateway
  lane and only materializes as admission-gate wall when the gateway lane
  becomes the pole; the likely next pole is `axiom-operational-slice` or the
  attest/mint chain.

### 1.2 Contract facts that block a seed today

- ADR-0025 Amendment B makes `ci-cache-publisher.yml` (trigger: completion of
  an `admission-gate` run, `workflow_run`) the sole B-cache writer and states
  that the publisher runs no build/test/judgment (re-publication only). The
  publisher computes keys from `keygen-only` on the gate tree: B key =
  `axiom-b-<b_identity>-<recipe_hash><a_fp>`, where `b_identity` is the
  compile-participating input-closure digest, `recipe_hash` covers `Makefile`,
  `config.nims`, `config/effects.nims`, `src/gate/config.nims`, and `a_fp`
  binds the A-layer key. The A-layer key binds `RUNNER_OS-RUNNER_ARCH-...`
  (the action fails closed on unknown `RUNNER_ARCH`), so an ARM64 B key is
  distinct from the x64 B key by construction.
- There is no ARM64 B-layer seed: only the x64 `admission-gate` run produces
  the B-layer artifacts the publisher republishes. `candidate-build-arm`
  compiles on every merge_group with the ARM build selected and restores
  only the A-layer (`cache-save-enabled: 'false'`, no B save).
- `restore-keys` are forbidden on both layers; only an exact key match is a
  hit.

### 1.3 Proposed amendment (for a separate ADR decision)

A new seeding path in `ci-cache-publisher.yml`, not a new writer:

1. Trigger remains `workflow_run` on `admission-gate` completion, conclusion
   success. No push@main event, no new workflow, no new required context.
2. For each successful `admission-gate` run that executed
   `gateway / candidate-build-arm`, the publisher derives the ARM64 B key
   with the same `keygen-only` formula while setting `RUNNER_ARCH=ARM64` and
   the same tree, recipe files, and A-layer fingerprint that the ARM job
   computed on its own restore. The key derivation must be byte-identical to
   the consumer key printed by the ARM job in its own log
   (`AXIOM_CACHE_KEYGEN: b-key=...`), which is recorded in the run log and
   compared before saving; a mismatch is a fail-closed skip.
3. The payload is the exact `candidate-arm64` artifact produced by that run,
   which already carries the complete product set and the producer manifest
   with binary SHA-256 values and `build_sha`. The set must be audited
   against the B-layer contract list (`bin/ax`, `bin/gate_hook`,
   `bin/precompile_gates`, `bin/install_ax_cas`, `bin/run_gate`,
   `bin/nimtry`, `build/git_wrapper`, `build/command_policy_gate`,
   `bin/hotspot_coverage_gate`, `bin/conflict_marker_gate`,
   `bin/golden_master_gate`, `bin/all_gateway_runner`,
   `bin/impact_closure_selector`, `bin/setup-hooks`, manifest) and the
   missing `ircheck` / `bin/ax` provenance relation must be resolved before a
   seed can be stored under the B key. If the payload is not the complete
   B-layer consumer path set, the seed must use a separate key namespace, or
   the consumer must verify only the product subset it consumes; either
   choice is a contract change, not an implementation detail.
4. Consumer change in `candidate-build-arm`: restore the ARM64 B key as the
   first step (exact key only), verify the manifest against the restored
   binaries (SHA-256), and run the build only on an exact verified hit would
   be zero compile. On a miss, today's compile path runs unchanged. The
   restored payload is read-only for the candidate; provenance and
   fail-closed checks must reject a partial or mismatched payload.
5. Identity binding to record in the ADR: source tree OID, toolchain version
   and A-key (arch included), compile recipe hash, the ARM runner image, and
   the exact artifact digest. Any divergence means MISS, never a partial
   reuse.

### 1.4 Authority and risk

- The amendment edits ADR-0025 Amendment B (a decision document) and the
  `ci-cache-publisher.yml` contract, and it touches `action.yml` only if the
  key formula or restore path needs an input; `action.yml` is out of scope
  for the current plan. The publisher must stay a re-publisher with zero
  computation; deriving an ARM key is keygen-only work, but the ADR wording
  "publisher computes zero" must be amended explicitly.
- Security: the ARM64 payload is a native binary set produced by the same
  trusted workflow on the same tree; restoring it must not skip any
  verification that current `candidate-build-arm` performs on its own
  output (manifest SHA-256, `build_sha`, executable bits).
- Measurement gate: with only 4 post-6A merge_group cycles at the time of
  this note (7 cycles including the PR #1658 cycle, see
  `docs/evidence/ci_leadtime_slice7b_measurement_2026-12-27.md`), the benefit
  on admission-gate wall is unmeasured. The design should not be
  implemented before a stable post-6A distribution exists (at least 20
  observations per the slice 7 rule), and then only as its own measured
  slice.

## 2. PR x64 `ax` candidate compile reuse

### 2.1 Measured facts

- `gateway / ci-bootstrap` at pull_request venue: job wall p50 158.5 s,
  p95 190.7 s (n=44). Step 8 "Compile bootstrap artifacts" plus step 9
  "Verify and record the x64 PR candidate compilation": p50 113.0 s, p95
  146.6 s.
- On the S5 supply-reuse hit path (15 of 44 runs), step 8 is skipped and
  step 9 still compiles the candidate `ax` (p50 102.0 s, min 89 s, max
  144 s). On the cold path (29 runs), step 8 compiles `ax` (p50 115.0 s,
  p95 147.6 s) and step 9 verifies in at most 1 s.
- Step 4 toolchain setup p50 21.5 s, p95 29.0 s; checkout p50 4.0 s.

### 2.2 Why a naive reuse is not allowed

- The PR venue compiles the candidate `ax` because the candidate is the
  subject under test; the plan records this as residual 8 ("authoritative,
  not a bottleneck to remove"). The candidate must be built from the PR head
  tree under the PR's toolchain, not inherited from the base B-layer or from
  another PR.
- The base-tree B-layer (`admission-gate` run on base) is an x64 build of
  the base tree; it cannot stand in for a candidate that changes `src/`.

### 2.3 Candidate design (for a separate decision)

1. Reuse scope limited to identical source and toolchain identity: if a
   previous successful run on the same tree OID, same toolchain A-key, same
   compile recipe hash, and same compile flags produced a candidate `ax`,
   restore that output and verify its SHA-256 against the recorded manifest.
   Any difference in tree, toolchain, recipe, or flags is a miss and the
   current compile runs.
2. Within the same PR run, consumers that need the candidate `ax` may reuse
   the artifact from this run instead of rebuilding; this preserves the
   candidate identity because the artifact was produced by the same run and
   tree.
3. Contract change: the PR trust contract currently says the PR venue must
   compile the candidate. A verified reuse of an artifact that is bound to
   the same tree and toolchain is a change to that wording and needs an
   explicit decision; the judge's evidence binding (subjectId, tree digest,
   build_sha) must remain the same.
4. Risk: a wrong hit would hand verification an `ax` that was not built
   from the PR tree. Fail-closed verification (manifest digest and tree
   identity) is mandatory; any uncertainty means compile.

## 3. Merge_group license scan reuse on the ARM-skipped path

### 3.1 Measured facts

- `license-scan-shards` job walls across 5 shards (150 observations): p50
  154.0 s, p95 215.6 s. Shard 0 (30 observations): p50 201.0 s, p95 250.3 s.
  Scan step of shard 0: p50 168.5 s, p95 211.6 s. Checkout p50 4.0 s.
  Tool install step 14 s to 23 s.
- `publication-integrity` aggregate job wall: p50 22.0 s.
- Merge_group cycles where the ARM build was skipped (docs-only trees such
  as `12458caf2`, run `52101395439`) still run the full license scan; the
  scan reads the HEAD tree blobs and a policy, not the compiled artifacts.

### 3.2 Candidate design (for a separate decision)

1. Reuse only when every input is identical: HEAD tree OID (or the exact
   scannable file set with per-file blob IDs), `compliance/policy/`
   license policy bytes, provenance/attribution files, scanner version and
   dependency lock, and the shard partition algorithm. Any difference is a
   miss and the full scan runs.
2. Reuse mechanism: a cache keyed by the exact tuple above, restored as a
   read-only input to the `license-scan` adjudicator; the adjudicator must
   recompute the merged file-set equality and the evaluator verdict from the
   restored per-shard reports, or reuse only the raw scancode JSON and still
   run the evaluator. The decision of what is reused (raw detections vs
   adjudicated verdict) is part of the contract change.
3. Security: a stale or poisoned scan report must never pass. The publisher
   or the cache writer must be the same single-writer authority as the
   B-layer, or the scan reports must be stored as a run artifact with an
   explicit key bound to the tree and policy. The fail-closed completeness
   check (`SHARD_COUNT == 5`, merged set == expected scannable set) stays.
4. Expected effect: only on trees whose scan inputs repeat across cycles
   (for example docs-only merges where the scannable set changes minimally,
   or a re-run on the same tree). In the sampled period the single-tree hit
   rate is unknown; measure before implementing.

## 4. What is not proposed

- No merge queue concurrency or batch change.
- No additional gateway parallelism beyond the measured `nproc=4` (peak
  memory was not instrumented).
- No auto-merge reaction optimization (17 s saving was not established).
- No workflow compression for its own sake and no further local preflight
  beyond the slice 6C helper plus the slice 7 `check-nim-theater` check.
- No external GitHub API retry wrapper in this slice; the external wait and
  failure rework remains a measurement candidate only.
