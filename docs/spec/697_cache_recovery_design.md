# #697 / DEBT#548 — Cache Invalidation Recovery and Reuse-Identity Completeness (Design)

**Status**: ACCEPTED (2026-12-12) — PR-E1 acceptance scope is `normalizeMaxWorkers`; `safeSpeedupRatioCore` is reachable but STALE in the reference vault (#1208) and may be attempted without becoming an exit-0 acceptance claim; `proximityScore` is `UNREACHABLE`/out-of-scope; PR-E2 is a separate CI epoch cutover. D1–D5 ratified by ADR-0058. This document changes no code, gate, contract, or trust surface.
**Date**: 2026-12-06; scope ratification 2026-12-12.
**Base**: analysis snapshot `origin/main = fee4330d8c57b63a220cee957d5bc5bd529959dd`; rebased onto `origin/main = 378b28d37dff9e55cf88b32ce7caae003961153a`
**Issue**: #697 (`DEBT#548`, `PRODUCT_TRUTH`, `high`, source `vs_perf_attr_2026-11-16`)
**Related SSOT**: `docs/spec/strict_completeness_binding.md` §5.2a; `docs/spec/workunit_fingerprint_cas_contract.md` §6.1; `docs/spec/productization_contract.md` §6b and the v1 CLI Exit-State Contract; `docs/spec/verification_density.md`; `docs/evidence/vs_vkd1_current_engine_recovery_campaign_2026-11-13.md` §1.2/§4; `src/cli/cli_types.nim:182`; `src/cli/vkd_sync_cli.nim`; `.github/workflows/axiom-operational-slice.yml`; `Makefile:1437-1536`.

> **Live-denominator note (2026-12-11)**: the live `data/verification_scope.lock`
> is 18 VKS (`vksTotal=18`), not the historical 23 used throughout this
> 2026-12-06 snapshot. Under the ratified PR-E1 acceptance scope the current
> arithmetic is 2 reachable + 16 unreachable: `normalizeMaxWorkers` is the only
> re-provable exit-0 target; `safeSpeedupRatioCore` is reachable but STALE in the
> reference vault (#1208) and is classified STALE, not UNREACHABLE;
> `calcDynamicTimeoutCore` remains non-promotable (`certZ3Candidate`) and is
> recorded UNREACHABLE with that truthful reason; `proximityScore` is
> UNREACHABLE/out-of-scope by the owner decision of 2026-12-12. Treat every `23`
> below as the historical 2026-11-16 measurement, not the live denominator. The
> live authority is `18` in `data/verification_scope.lock`,
> `data/baseline.json`, and `config/readiness_policy.json`.

---

## 0. Decision requested

| ID | Decision | Recommendation |
|---|---|---|
| D1 | Identity scope: keep the commit-bound `sourceIdentity` (strict v1) or replace it with a content-scoped v2 | **Keep commit-bound; recover by re-measurement.** Do not weaken the strict binding in this slice. |
| D2 | Recovery surface: extend the existing `ax vkd` lifecycle (`ax vkd recover`) or add `ax evidence recover` / `ax prove --recover` | **`ax vkd recover`** — `ax vkd sync` (`src/cli/vkd_sync_cli.nim`) already owns prove→orphan-check→baseline; `recover` reuses its prove step with classification/ledger and does **not** move the baseline by default. `ax evidence` is the evidence-CAS ledger, not an orchestration surface; `ax prove` keeps its 5-state exit contract. |
| D3 | Cold-start semantics: is VKD `0/23` on a fresh tree a failure? | **No** — VKD is target-only (R7 non-critical). The scoped `axiom-operational-slice` target (FRESH, exit 0) is acceptance; cold VKD is recorded `UNMEASURED`, not red. |
| D4 | Fingerprint producers: three of the four CAS inputs have no wired producer — `sourceClosureDigest` (the CAS closure derivation), `toolchainDigest` (`canonicalExecutionBundleFingerprint` is defined but uncalled; `computeBundleDigest` is a different measured toolchain digest), and `executionConfigDigest` (no per-run config producer). The context's `executionConfigDigest` is actually the execution-**contract** digest. | **Define the three producers canonically before wiring any reuse path**; never pass the contract digest as the config digest; fail closed where a producer is absent. |
| D5 | Schema: keep `completeness-binding-v1` or add v2 | **Keep v1 under D1.** If D1 is later changed to content-scoped, add v2 + a one-way cutover; never change v1 silently. |

**Bottom line**: the issue is not fixed by loosening identity. It is fixed by (1) making every reuse path consume the full work-unit identity, and (2) adding a deterministic, bounded recovery path that re-measures/re-proves/re-admits after invalidation. The strict commit-bound identity and the human-gated CAS promotion stay intact.

---

## 1. Problem (measured, not inferred)

The issue records a 2026-11-16 measurement: CI-scope `ax prove` exit 0 is a warm-runtime-cache outcome. A single source (or HEAD) change invalidates the runtime state, the EA re-measure fails, and there is no self-recovery path back to exit 0. The documented recovery is the manual 2026-11-13 campaign (`AXIOM_HERMETIC_BUILDING` rebuild + full re-prove).

The measured A/B (same binary) is recorded in `docs/evidence/vs_vkd1_current_engine_recovery_campaign_2026-11-13.md` §4:

- `HEAD=107ef8a` → VKD `2/23`;
- `HEAD=ec09197` (docs-only; module bytes and tree merkle unchanged) → VKD `0/23`.

Cause: the strict binding's `sourceIdentity` includes `measureSubjectGitRef` (`git rev-parse HEAD`) — `docs/spec/strict_completeness_binding.md` §5.2a. VKD is a runtime measurement over the local TrustCommit journal + binding cache; it is not carried by git. A new clone/CI starts at `0/23` until the campaign is re-run.

The issue's remediation direction is explicit: *automated re-measure/re-prove/re-admit on invalidation, or a declared degradation path.* It does not authorize weakening the strict binding.

---

## 2. Verified facts

### F1 — `--fresh` bypasses four reuse paths, not three

`src/cli/cli_types.nim:182`:

> `--fresh` — no prior verification result may satisfy a unit: **vault verified-set hydration**, **vault spec priming**, **certificate hydration** and the **summary cache** are all bypassed; every frontier candidate is executed in this invocation.

The issue names three paths (spec priming, certificate hydration, stage-1 summary cache). The fourth is **vault verified-set hydration** (`hydrateRunVault`). The issue's three-path list is historical; the current `--fresh` contract and code are authoritative, and the remediation must cover all four.

### F2 — Vault verified-set hydration

`src/cli/axiom_engine.nim:6661-6681` (`hydrateRunVault`):

- `fresh=true` → `prepared.verifiedSet = initVerifiedSet(...)` and the vault verified-set hydration is bypassed.
- `fresh=false` → `hydrateVerifiedSetFromProofVault(certDir, internSnapshot, analysis, contentResolver, kernelScope)` populates the verified set before the frontier is computed.

### F3 — Vault spec priming

`src/core/orchestrator/orchestrator_vault.nim:184-202` (`hydrateVaultRecord`):

- `cacheKey = sorterNodeIdString(node.id)` (node identity only);
- `loadAxiomSpecFile(result.vaultPath, resolveProofFingerprint(request))`;
- `valid = true` when both the request and loaded spec are substantive SMT formulas.

No toolchain, execution-contract, execution-config, or engine-build component enters this cache key.

### F4 — Certificate hydration pre-pass

`src/verification/batch_uap/certificate_hydration_runner.nim:26-129`:

- scans `src/verification/certificates`;
- `findHydratableCertificate(certs, nodeIdStr, matchingReq, currentTf)` uses `isCertificateHydratable` (`src/verification/certificate_hydration.nim:182-231`): status `certGreen`/`certVerifiedAxiom`, non-empty winning strategy, `leanCompilerVerified`, and transitive fingerprint (or legacy source hash) equality;
- the runner additionally requires the certificate's `trustCommitId` to exist in the active journal (`:108-112`);
- then emits `status = orchestrationVerified`, `cacheHit = true` and increments `cacheHitCount` (`:113-121`).

No toolchain, execution-contract, execution-config, or engine-build component is checked before the verified status is emitted.

### F5 — Stage-1 summary cache

- Sequential: `src/verification/batch_uap/loop_driver.nim:361-369` — when `cached.checksum == nodeTf`, returns `CachedPayload(..., cacheHit: true, verified: true, ...)`.
- Parallel: `src/verification/batch_uap/loop_depth_scheduler.nim:174-195` — a summary-cache hit returns `status = orchestrationProofFailed`, `cacheHit = true` (fail-closed at the status level; the comment says reuse is never kernel acceptance).

`nodeTf` is the transitive **source** fingerprint; `cached.checksum` is source-only. `FunctionVerificationSummary` (`src/core/types/function_verification_summary.nim:15-29`) has no work-unit identity field, and the cache key is `(modulePath, functionName)`.

### F6 — `WorkUnitFingerprint` is defined but has no production caller

`src/verification/canonical_cache.nim:96-110` defines:

```
WorkUnitFingerprint = SHA256(sourceClosureDigest ∥ toolchainDigest ∥ contractDigest ∥ executionConfigDigest)
```

Each input is decoded by `hexToBytes` (32 raw bytes each). A repository-wide search finds the function only in `tests/unit/canonical_cache_test.nim`; no `src/` module calls it. The CAS load/promote paths are wired, but the fingerprint producer is not.

### F7 — The reuse record has consumers but no producer

- `verifyReuseRecord` (`src/verification/accounting/run_accounting.nim:305-348`) enforces the five conditions: (a) subject fingerprint, (b) execution-bundle fingerprint, (c) execution-config digest, (d) artifact reference/content digest/`artifactVerified`, (e) toolchain identity/recorded status/`leanCompilerVerified`/validation epoch.
- `verifyReuseArtifacts` (`src/cli/axiom_engine.nim:1066-1091`) re-reads the artifact and sets `artifactVerified`.
- No `src/` producer writes a `reuseRecord` into a cache-hit nodeReport. The cache-hit rows from F2–F5 do not carry one, so the reducer fail-closes them to PENDING. The **pipeline-level** verification status (`verified: true`, `orchestrationVerified`) can still be emitted without a record.

### F8 — The source fingerprint is 64-hex SHA-256, but not the CAS closure digest

The "FNV-1a" language in `src/core/proof/source_fingerprint.nim:5-17` is a stale deprecation note. The current implementation (`computeStableSourceFingerprint` → `computeSourceFingerprint` at `src/core/vault/vault_manager_spec.nim:68-69` → `axiom_identity.computeAxiomFingerprint` at `src/core/identity/axiom_identity.nim:45-50`) is **SHA-256 hex over whitespace/comment-normalized source** (`hashNormalizedPayload` = `sha256Hex`, `:36-37`). It is 64-hex, so `hexToBytes` decodes it.

However, the CAS `sourceClosureDigest` is defined as "SHA-256 of the closure of source files that the work unit reads", determined by the dependency-closure algorithm in the P2 contract (deleted anchor; ADR-0017 is the reference copy) — `docs/spec/workunit_fingerprint_cas_contract.md:50`. The transitive fingerprint (`collectTransitiveSourceHashes`, `src/verification/certificate_hydration.nim:99-167`) is a normalized-source hash over sorted dependency hashes joined with `|` and re-hashed — 64-hex, but **not** the contract-defined closure digest, and it normalizes away comments/whitespace. Phase 1 must establish the ADR-0017 closure digest (or formally amend the contract); do not silently substitute `nodeTf`.

### F9 — Three of the four fingerprint inputs have no wired producer

`src/verification/canonical_cache.nim:96-110` requires four 64-hex digests. The production landscape:

| Fingerprint input name | Contract-defined producer function | Production status on main |
|---|---|---|
| `sourceClosureDigest` | ADR-0017 / P2 closure (CAS contract §2.1) | **No producer** for a work unit. `nodeTf` is a normalized-source transitive fingerprint, not the closure digest (F8). The v5 judgment CAS has a tree-derived test-source closure (`src/verification/tested_tree_closure.nim` ①/③; `semantic_set_derivation.nim` ⑤) — a proven pattern, but test-specific. |
| `toolchainDigest` | `canonicalExecutionBundleFingerprint` (`src/verification/obligation/identity.nim:218`) | **Defined but no caller.** The existing `ctx.executionBundleFingerprint` is `lean_kernel_boundary.computeBundleDigest` (`lean_kernel_boundary.nim:285`), a measured Lean/Lake/Z3/Nim toolchain composition — a different value from the canonical bundle fingerprint. |
| `contractDigest` | `executionContractDigest` (`identity.nim:171`) | Exists, but is stored in the misleadingly named `ctx.executionConfigDigest` (`execution_context.nim:85`). |
| `executionConfigDigest` | CAS contract §2.1: per-work-unit execution parameters **outside** the `ExecutionContract` (timeout, resource limits, workdir assertion, invocation parameters) | **No producer.** The field of that name currently holds the contract digest. The v5 test-judgment contract's component ⑨ (`docs/spec/test_judgment_cas_contract.md` §4) is the analogous config digest for tests, not for `ax prove`. |

`captureReuseVerificationContext` (`execution_context.nim:73-94`) therefore cannot fill the CAS fingerprint as-is. The CAS contract's line anchors are also stale (`identity.nim:141/188` vs actual `171/218`); the semantics are unchanged. Wiring the fingerprint requires three canonical producers and an explicit contract→`contractDigest` mapping; nothing may pass the contract digest as the config digest.

### F10 — The strict `sourceIdentity` is commit-bound

`src/core/trusted/completeness_binding.nim:124-135`:

```
sourceIdentity = sha256("completeness-source-identity-v1|" & gitRef & "|" &
                        treeMerkleRoot & "|" & moduleSha256)
```

`measureStrictCompletenessContext` (`src/verification/cert_reconcile.nim:912-951`) measures the current `gitRef`, tree merkle root (module + one-hop first-party import closure) and module sha. The loader compares `sourceIdentity`, `subjectModuleSha256`, `semanticProfileId` and `toolchainFingerprint` (`docs/spec/strict_completeness_binding.md:265-269`). §5.2a states that any commit, including a docs-only commit that leaves module bytes and the tree merkle unchanged, changes `sourceIdentity` and unloads every strict binding.

### F11 — VKD is target-only; the scoped e2e is the acceptance surface

- `docs/spec/productization_contract.md` §6b: `VKD = |VKS ∩ certGreen| / |VKS|`; **VKD and VKS-fully-green are targets ('should'), not product-acceptance requirements ('must')**; R7 is non-critical; only coverage overclaim is a hard failure.
- `config/readiness_policy.json:514-521`: `vksSize: 23`, `numeratorAllowed: ["isVkdAdmissible"]`, `valueIsTargetOnly: true`.
- `axiom-operational-slice.yml:173-217` runs `make verify-contract-release-e2e-full` (the real prove + certificate + kernel verify + provenance assertion) on every pull request / merge group / main push.
- `Makefile:1437-1492` (G7-full): `AXIOM_CI=1 bin/ax prove --target normalizeMaxWorkers` must produce canonical `PASS`/`PASS`, exit 0, a current certificate, and a `runAccounting` unit with `verificationOutcome=="SATISFIED"` and `satisfactionSource=="FRESH"`.
- `Makefile:1493-1534` (R5 negative control): a fresh `AXIOM_STATE_DIR` + `ax prove --fresh` must exit 1 (verification-failure), with a non-PASS verdict — the failure path is actuated.
- `.github/workflows/fresh-prove-observation.yml:82-103` already runs `ax prove --fresh` full-scope as a non-authoritative observation.

### F12 — The existing recovery surface is `ax vkd sync`, but it is manual and ratchet-coupled

`src/cli/vkd_sync_cli.nim:28-123` implements `ax vkd sync`: regenerate the scope lock → `runAxiomEngineCli(["--limit","25"], updateLock=true)` → non-destructive orphan check → `cmdBaselineUpdate()` (monotonic VKD ratchet, ADR-0011; the baseline is rolled back on failure). It is a **manual** command (not CI/invalidation-triggered), it moves the lock and baseline (a ratchet side effect), and it has no `ADMITTED/STALE/MISSING/UNREACHABLE` classification or deterministic ledger. The documented 2026-11-13 campaign additionally rebuilds (`AXIOM_HERMETIC_BUILDING=1`) and re-proves all 23. So a partial recovery surface exists, but not an invalidation-driven, side-effect-free, bounded recovery contract.

### F13 — The current-engine reachable ceiling is 2/23

`vs_vkd1...md` §2.2: 21 of 23 VKS symbols are deterministically excluded before proof generation by four code-contract barriers (frontier exclusion; `elNoObligation`; `semantic.unresolved-fact`; UAP post-entry no-promotion / `EA_UNSUPPORTED`). A recovery path must classify these as `UNREACHABLE` with a reason, not loop forever trying to prove them.

---

## 3. Root causes

| ID | Root cause | Consequence |
|---|---|---|
| RC1 | **Identity scope**: the strict `sourceIdentity` includes the whole-repo git ref, so any commit (including docs-only) invalidates every binding. | VKD `2/23` → `0/23` on a docs-only commit with the same binary. |
| RC2 | **No recovery**: invalidation has a manual 23-symbol campaign as its only path back. | No self-healing; CI/new clone stays at `0/23`. |
| RC3 | **Reuse-path incompleteness**: the four paths check source/journal only; no full work-unit identity, no `reuseRecord`, and `WorkUnitFingerprint` has no producer. | A stale cache can satisfy pipeline-level verification without the full identity; safety depends on the accounting reducer's fail-closed PENDING, not on the reuse decision. |
| RC4 | **Implicit cold start**: `0/23` is not declared as a cold-state measurement (only as a target metric). | A deterministic cold state is indistinguishable from a failure unless the reader knows the target-only rule. |
| RC5 | **Unwired fingerprint producers**: three of the four inputs (source closure, canonical toolchain, execution config) lack producers; the context's `executionConfigDigest` is the contract digest. | `computeWorkUnitFingerprint` has no production caller; naive wiring would duplicate the contract digest or use a non-contract source digest. |

---

## 4. Invariants (the terminal outcome)

| ID | Invariant |
|---|---|
| I1 | **No reuse without full identity**: every reuse decision is a pure function of the full `WorkUnitFingerprint` (source closure, toolchain, contract, execution config), the content digest, the promotion status, and the five-condition `reuseRecord`. Any missing/mismatched input → cache miss → re-execution. |
| I2 | **Commit-bound identity is preserved**: the strict `sourceIdentity` (v1) remains commit-bound unless the architect explicitly decides D1 to content-scope it. Invalidation is handled by recovery, never by silently dropping a component. |
| I3 | **Self-recovery**: after a real invalidation (module/toolchain/contract/config change), one documented command re-measures/re-proves/re-admits the affected in-scope symbols and returns the scoped surface to exit 0. No manual campaign. |
| I4 | **Cold start is explicit**: a fresh tree/CI is either recovered automatically or reports `UNMEASURED/STALE` with a reason; it never reports a false green or an unexplained red. `0/23` is the honest cold VKD, not a failure (R7 is target-only). |
| I5 | **Determinism**: same inputs → same fingerprints, same evidence, same ledger (sorted), same exit. No timestamps, runner IDs, or absolute paths in identity keys. |
| I6 | **No new authority**: the TrustCommit journal remains the evidence authority; CAS promotion remains human-gated; `ax prove` keeps the 5-state exit contract; no auto-promotion and no "green with warning" for the scoped check. |

---

## 5. Options and decision

### Option A — Content-scoped `sourceIdentity` v2

Remove the git ref from the identity comparison and bind to the subject tree merkle (module + first-party import closure) + module sha + semantic profile + toolchain fingerprint. Record the git ref as provenance only.

- **Pro**: fixes the docs-only A/B directly; narrower invalidation; no re-campaign for unrelated docs.
- **Con**: it is a trust-surface contract amendment (`completeness-binding-v2` + one-way cutover); it weakens the "evidence is valid only for the exact commit" guarantee; it requires an epoch rotation and architect approval; it does not by itself provide self-recovery for real module/toolchain changes.
- **Precedent**: the house pattern for precise invalidation already exists in the test-judgment CAS v1.0.5 (`docs/spec/test_judgment_cas_contract.md` §4): the 9-component key is derived from the tested tree, commit/tree OIDs are provenance only, and an N-class exclusion table keeps non-normative docs from moving the key. `docs/spec/head_binding_semantics.md` §2.1a explicitly keeps the certificate `|git=` subject identity separate and unamended. A v2 strict binding would follow that pattern — it is a product decision, not a cache tweak.
- **Verdict**: **defer/reject for #697**. It may be a separate product decision if docs-only commits must not invalidate.

### Option B — Keep commit-bound identity + automated bounded recovery (recommended)

Preserve strict v1. Add a deterministic recovery that re-measures/re-proves/re-admits after invalidation.

- **Pro**: preserves the strict guarantee; matches the issue's remediation direction; no trust-surface weakening; the recovery is bounded by the VKS (23 symbols, 2 reachable today).
- **Con**: a real toolchain/module change still invalidates and requires re-proof; recovery cost must be bounded; the recovery must distinguish the 21 code-contract-unreachable symbols.
- **Verdict**: **recommended** with D2/D3.

### Option C — Declared degradation path

Declare cold/stale state as `UNMEASURED` (not green, not a failure) and rely on the scoped e2e for acceptance.

- **Pro**: honest, cheap; aligns with the target-only VKD contract.
- **Con**: does not restore exit 0 after invalidation; a degradation path alone does not satisfy "self-recovery"; risk of theater if `UNMEASURED` is ever counted as green.
- **Verdict**: **include as the cold-state declaration (D3)**, not as the only fix.

### Recommendation

**B + C + the RC3 fix (cache-key completeness).** Concretely:

1. Keep the strict commit-bound `sourceIdentity` (D1 = keep).
2. Make the four reuse paths consume the full work-unit identity and the five-condition record (RC3).
3. Add `ax vkd recover` (D2) that reuses the `vkd sync` prove step, re-proves the reachable symbols, records the 21 code-contract barriers, and does not move the baseline by default.
4. Declare cold VKD `0/23` as `UNMEASURED` (D3), with the scoped `FRESH`/exit-0 e2e as acceptance.
5. Do not change the binding schema, the 5-state exit contract, or the human-gated promotion.

---

## 6. Implementation plan

### Phase 0 — Reproduce the A/B on current main (measurement only)

Deliverable: a new evidence record under `docs/evidence/` (the filename is assigned when the measurement is committed; no product change).

Commands (seeded state; same binary):

1. Build/verify `bin/ax` provenance.
2. Seed `data/verification_scope.lock` + `data/baseline.json` into a state root; run `AXIOM_CI=1 bin/ax prove --target normalizeMaxWorkers`; `bin/ax report --json` → capture `metrics.vkd`.
3. Create a docs-only commit (or a temp state-only change) without touching `src/`/`config.nims`/`axiom.nimble`/`axiom.lock`; re-run the same prove/report; capture VKD.
4. Run `make verify-contract-release-e2e-full` and record the target's `satisfactionSource` and the certificate identity.
5. Record both observations verbatim. If the issue no longer reproduces on the current main HEAD, record the new dominant axis; do not proceed on the old premise.

**Completion evidence**: the evidence doc contains the commands, the two VKD values, the e2e result, and the exact HEAD/tree/binary digests.

### Phase 1 — Reuse-identity completeness (RC3/RC5)

Proposed files:

- **New** module under `src/verification/` (proposed name: work_unit_identity, fixed at implementation): the four input producers and the typed fingerprint constructor; `tested_tree_closure.nim` is the closure-walk precedent.
- `src/verification/obligation/identity.nim`: wire `canonicalExecutionBundleFingerprint` (the canonical `toolchainDigest`); `lean_kernel_boundary.computeBundleDigest` supplies the measured bundle inputs.
- `src/verification/canonical_cache.nim`: keep `computeWorkUnitFingerprint` pure; add the typed `ReuseRecord`/`decideReuse` seam (or place it in the new module).
- `src/verification/accounting/execution_context.nim`: the single context measurement site (F9) — add the typed contract/config accessors; keep it the only measurement point.
- `src/verification/batch_uap/certificate_hydration_runner.nim`, `src/verification/certificate_hydration.nim`: produce/require the record before `orchestrationVerified`.
- `src/verification/batch_uap/loop_driver.nim`, `loop_depth_scheduler.nim`: extend `FunctionVerificationSummary` (or a sidecar) with the full fingerprint; compare the full fingerprint, not `checksum == nodeTf`.
- `src/core/orchestrator/orchestrator_vault.nim`: bind the vault spec record to the full fingerprint (or skip priming when it cannot be established).
- `src/cli/axiom_engine.nim`: `hydrateRunVault` must bind the hydrated verified set to the journal claim's identity; `verifyReuseArtifacts` remains the per-read content verifier.

Required semantics:

1. **Input producers** (D4) — establish these before touching any reuse path:
   - `sourceClosureDigest`: the ADR-0017/P2 closure digest for the work unit. Use the established tree-derived pattern (`tested_tree_closure.nim` derives ①/③ from the tested tree; `semantic_set_derivation.nim` derives ⑤) as the design reference and extract/reuse the closure walker where appropriate. `nodeTf` (normalized-source transitive fingerprint) is not a substitute.
   - `toolchainDigest`: `canonicalExecutionBundleFingerprint` over the measured bundle inputs; decide whether `computeBundleDigest`'s measured composition is the canonical source of those inputs (it is the trust-boundary measurement). The existing `ctx.executionBundleFingerprint` must not be passed under this name without proof that it is the canonical value.
   - `contractDigest`: `executionContractDigest` (the current `ctx.executionConfigDigest` value); add a typed accessor/rename so it cannot be confused with the CAS config digest.
   - `executionConfigDigest`: a canonical per-work-unit config digest (timeout, resource limits, workdir assertion, invocation parameters) per CAS §2.1. If no producer is justified for `ax prove`, fail closed (no reuse) rather than duplicating the contract digest.
   - The `engineBuild`/`toolchainIdentity` pin remains a separate admission gate; reuse requires both.
2. **Reuse decision**: a pure function that returns `reusable` or `miss(reasons)`. It checks the full fingerprint equality, the content digest, the promotion status, and the five-condition record. A hit with any missing condition is a miss.
3. **Producer discipline**: each of the four paths emits a `reuseRecord` only when it can fill all five conditions; otherwise it does not emit a cache hit. The accounting reducer's JSON shape is unchanged.
4. **`--fresh`**: remains a full bypass of all four paths; no new bypass and no additional cache authority.

Tests:

- One unit test per path, per fingerprint input: same inputs + valid record → hit; source/toolchain/contract/config change → miss and re-execution; `--fresh` → no hit.
- A test for the input producers: absent/non-canonical input → no reuse; 64-hex closure input accepted; the fingerprint is deterministic and path-independent; the typed API prevents the contract digest from being passed as the config digest.
- A test that a summary/cert without a full fingerprint is a miss (migration-safe).
- A test that a stale/hydrated certificate with a different `engineBuild` is not reused.

**Completion evidence**: new tests pass; `tests/unit/canonical_cache_test.nim`, `tests/unit/phase_x10_accounting_test.nim`, `tests/verification/test_kernel_reexecution.nim`, `tests/cli/test_evidence_bundle_v2.nim` pass; no accounting regression.

### Phase 2 — Bounded recovery (D2)

Proposed surface: `ax vkd recover [--max-targets N] [--timeout N] [--json]` (a new subcommand of the existing `ax vkd`; `ax vkd sync` remains the ratchet-moving lifecycle).

Behavior:

1. Read `data/verification_scope.lock` (VKS 23) and the current context (`captureReuseVerificationContext`).
2. For each symbol, classify against the journal/claim:
   - `ADMITTED` — strict binding + toolchain pin + engineBuild + certificate current;
   - `STALE` — identity mismatch (source/toolchain/contract/config/commit) → needs re-proof;
   - `MISSING` — no evidence;
   - `UNREACHABLE` — one of the four code-contract barriers from `vs_vkd1...md` §2.2, with the reason recorded.
3. Re-prove `STALE`/`MISSING` reachable symbols through the same engine path as `ax vkd sync` (`runAxiomEngineCli`), bounded by `--max-targets`/`--timeout`; the scoped e2e uses one target.
4. Re-mint/re-admit through the existing writer/admission paths. **No auto-promotion. No baseline update by default** — `--update-baseline` is explicit and uses `cmdBaselineUpdate` with the same rollback discipline as `vkd sync`.
5. Write a deterministic ledger (`schemaVersion` + sorted entries + summary; `generatedAt` is metadata, excluded from the identity digest).
6. Exit using the existing 5-state contract: 0 when every in-scope symbol is `ADMITTED` or `UNREACHABLE` (with a reason); 1 if any reachable symbol is unresolved; 3 invalid input; 2 internal error.

Tests:

- A fixture stale state (remove/alter a binding in a temp `AXIOM_STATE_DIR`) → `recover` re-proves the scoped target and exits 0; the ledger records `recovered`; `baseline.json` bytes are unchanged.
- A fixture with the 21 unreachable symbols → they are classified `UNREACHABLE` with reasons; no infinite loop.
- Idempotence: a second `recover` produces the same ledger entries and exits 0.
- Determinism: same input → same sorted ledger digest (excluding `generatedAt`).
- `--update-baseline` is rejected in the CI-scoped invocation (or requires explicit `AXIOM_CI` opt-in); the ratchet is never an implicit side effect.

**Completion evidence**: the recovery tests pass; `ax vkd sync` still passes its existing test; the scoped e2e target is restored to `FRESH`/exit 0; the ledger is attached as evidence.

### Phase 3 — Cold start and scoped gate (D3)

- Declare cold VKD `0/23` as `UNMEASURED` in the evidence/report projection; do not change the 5-state exit contract.
- Extend `axiom-operational-slice` with a deterministic check that:
  1. uses a fresh `AXIOM_STATE_DIR` (scope lock + baseline only);
  2. asserts the scoped target is `FRESH`/`SATISFIED` and exit 0 (the existing assertion);
  3. simulates a stale binding in the temp state, runs `ax vkd recover --max-targets 1`, and asserts the target returns to `FRESH`/exit 0 and the baseline bytes are unchanged;
  4. never uses the runner's warm cache as authority.
- The new step is an execution-boundary change: land it as one coherent generation transition (§2.5), with the check identity unchanged unless the epoch rotation is explicitly handled.

**Completion evidence**: `axiom-operational-slice` passes on the PR and merge group; the new step is deterministic and the log shows the stale→recovered transition.

### Phase 4 — Docs, ADR, issue closure

- `docs/spec/workunit_fingerprint_cas_contract.md`: record the implementation status and the canonical input producers (Phase 1); fix the stale line anchors (`identity.nim:141/188` → `171/218`).
- `docs/spec/verification_density.md`: record the cold-start `UNMEASURED` semantics and the target-only rule (no new numbers in AGENTS.md).
- `docs/spec/strict_completeness_binding.md`: no identity change under D1; add the recovery reference (if D1 = keep).
- a new ADR under `docs/adr/` (proposed ADR-0053; number/title fixed at landing): record D1–D5 and the rejected Option A, with the reopen conditions.
- Update #697 with the evidence and close it only after Phase 3 passes (per the debt issue registry contract; no premature closure).

---

## 7. Acceptance criteria (machine-verifiable)

| ID | Command | Expected |
|---|---|---|
| AC1 | `make test-fast-one T=tests/unit/canonical_cache_test.nim` | input-vector sensitivity passes (existing) |
| AC2 | `make test-fast-one T=tests/unit/phase_x10_accounting_test.nim` | REUSED rejection / fresh acceptance passes |
| AC3 | new reuse-identity tests (per path, per input) | miss → re-execution; hit only with full identity + 5-condition record |
| AC4 | new input-producer test | absent/non-canonical input → no reuse; 64-hex closure accepted; contract/config confusion rejected by type; deterministic |
| AC5 | `make verify-contract-release-e2e-full` | scoped target canonical PASS, exit 0, `satisfactionSource=FRESH`, cert kernel verify PASS |
| AC6 | new recovery test / scoped gate | stale state → `recover` restores FRESH/exit 0; ledger deterministic |
| AC7 | `make test-fast-one T=tests/verification/test_kernel_reexecution.nim` and `T=tests/cli/test_evidence_bundle_v2.nim` | no regression |
| AC8 | `axiom-operational-slice` on PR/merge group | required check passes; the stale→recovered step is deterministic |

### 7.1 Closure evidence checklist (mechanical)

Before #697 closes, record the evidence in `docs/evidence/697_vkd_recovery_acceptance_<YYYY-MM-DD>.md` and link it from a #697 closure comment. Common fields: landed commit/tree, observed `origin/main`, clean worktree, `bin/ax` sha256, engine build/source hash, and `data/verification_scope.lock`/`data/baseline.json` hashes.

| AC | Observation source | Required evidence |
|---|---|---|
| AC5 | `make verify-contract-release-e2e-full` at the landed post-#1229 commit; clean clone/CI; no pre-seeded `AXIOM_STATE_DIR` | product exit 0; report `status=PASS`; `satisfactionSource=FRESH`; `verified>0`; `failed=timeout=0`; dual-verified target; kernel `Verify: PASS`; certGreen. Record the R5 `prove`/`report` exit 1 result separately; it is not an AC5 failure. |
| AC6 | `make test-fast-one T=tests/cli/test_vkd_recover.nim`; manual stale-fixture `bin/ax vkd recover --max-targets 1 --timeout 120000 --json` | exit 0; ledger `RECOVERED`; `unresolved=0`; baseline unchanged; identical ledger digest on a second run. The scoped CI stale→recovered route is PR-E2, not PR-E1. |
| AC7 | `make test-fast-one T=tests/verification/test_kernel_reexecution.nim` and `T=tests/cli/test_evidence_bundle_v2.nim` | 0 skipped; kernel bundle leg passes; record Nim/Lean/z3 versions. |
| AC8 | `axiom-operational-slice` on `pull_request`, `merge_group`, and `push(main)` at the landed commit; PR-E2 stale→recovered step | all required contexts pass; PR-E2 step deterministically records stale→recovered. Until PR-E2 exists and `merge_group` is observed, AC8 is **incomplete** and #697 stays open. |

Closure rule: if any row lacks a linked artifact/observation, #697 remains open. Do not substitute a PR-E1 `pull_request` run for AC8 `merge_group` evidence.

Placement note (2026-12-25): the PR-E2 stale->recovered step runs in the
`static-gates` sibling lane of the same `axiom-operational-slice` workflow,
still on pull_request, merge_group, and push(main), and the required
`readiness-verdict` context asserts that lane by positive equality. The step
and its assertions are unchanged; its records upload as the
`axiom-operational-slice-pr-e2-evidence` artifact. AC8's observations are
unchanged.

---

## 8. Landing class, authority, and sequencing

- **Phase 0** is an evidence-only change (`docs/evidence/`); no product authority.
- **Phase 1** touches `src/verification/**` and possibly `src/core/trusted/**`; the trusted-closure membership must be measured (`bin/derive_checker_closure --ref HEAD`, `tools/ci/trust_surface_divergence.nim`) before editing. If a file is in the trusted closure, the change is a trust-surface rotation, not a normal PR.
- **Phase 2** touches `src/cli/**` (possibly trusted) and the evidence paths; same measurement before editing.
- **Phase 3** touches `.github/workflows/axiom-operational-slice.yml` (execution boundary). Per §2.5, it must land as a coherent generation transition; do not partially modify the live boundary.
- **No changes** to `AGENTS.md` or `src/gate/runners/import_encapsulation_gate.nim` (§-1).
- Each phase is a separate workstream/PR with its own completion evidence; Phase 1 precedes Phase 2 (recovery must not reuse stale evidence).

---

## 9. Risks and open questions

1. **D1 (identity scope)**: if the architect decides that docs-only commits must not invalidate, Option A (v2 content-scoped identity) is required, including a schema cutover and an epoch rotation. This plan deliberately does not take that decision.
2. **D4 (producers)**: `sourceClosureDigest`, `toolchainDigest`, and `executionConfigDigest` have no wired producers today; three of the four CAS inputs are unimplemented. Decide the canonical producer for each, or fail closed on reuse until it exists. Do not substitute `nodeTf`, the measured Lean bundle, or the contract digest.
3. **Recovery cost and ratchet**: a full 23-symbol campaign is ~102s and the 21 unreachable symbols are code-contract exclusions. The recovery must be bounded and must not turn the scoped gate into a full campaign. It must also not move the monotonic baseline/lock as an implicit side effect — `ax vkd sync` does, which is exactly why it is not the recovery surface.
4. **Fingerprint migration**: `WorkUnitFingerprint` has never been used in production, so no persisted CAS keys exist under it; there is no migration. The four paths must not silently fall back to the old source-only checksum.
5. **Cold-start observation**: if the scoped e2e is run on a warm runner cache, the FRESH assertion already guards the target; the new gate must not rely on the runner's cache for the recovery step.
6. **Issue closure**: #697 stays open until AC5–AC8 are observed on the landed commit; a plan alone does not close a `PRODUCT_TRUTH` debt.

---

## 10. Non-goals

- Not raising VKD to a specific value; the 21 unreachable symbols require separate obligation-authoring / wire-set slices.
- Not changing the 5-state exit contract, the strict binding schema, or the human-gated CAS promotion.
- Not auto-promoting CAS entries or minting evidence without the existing authorities.
- Not widening the product claim beyond the scoped `normalizeMaxWorkers` surface.
- Not modifying `AGENTS.md` or the import-encapsulation gate.

---

## 11. References

- `docs/spec/strict_completeness_binding.md` §2.3, §5.1, §5.2a.
- `docs/spec/workunit_fingerprint_cas_contract.md` §2, §6.1.
- `docs/spec/test_judgment_cas_contract.md` §4 defines the v1.0.5 nine-component closure identity and the N-class exclusion table.
- `docs/spec/head_binding_semantics.md` §2.1a describes the `|git=` subject identity; the certificate key stays separate.
- `docs/spec/productization_contract.md` §6b and the v1 CLI Exit-State Contract define the product claim.
- `docs/spec/verification_density.md`.
- `docs/evidence/vs_vkd1_current_engine_recovery_campaign_2026-11-13.md` §1.2, §2.2, §4.
- `.github/workflows/axiom-operational-slice.yml:173-217`; `Makefile:1437-1536`.
- `.github/workflows/fresh-prove-observation.yml:15,82-103`.
- `src/cli/cli_types.nim:182`; `src/cli/axiom_engine.nim:1066-1091,6661-6681`.
- `src/cli/vkd_sync_cli.nim:28-123`; `src/cli/evidence_cli.nim:1-20` (the `ax evidence` namespace is the CAS ledger — why D2 does not use it).
- `src/verification/canonical_cache.nim:96-110`; `src/verification/accounting/execution_context.nim:73-94`.
- `src/verification/batch_uap/certificate_hydration_runner.nim:26-129`; `src/verification/certificate_hydration.nim:182-231`.
- `src/verification/batch_uap/loop_driver.nim:361-369`; `src/verification/batch_uap/loop_depth_scheduler.nim:174-195`.
- `src/core/types/function_verification_summary.nim:15-29`; `src/core/proof/source_fingerprint.nim:5-17`; `src/core/identity/axiom_identity.nim:36-50`.
- `src/verification/obligation/identity.nim:171,218`; `src/verification/obligation/lean_kernel_boundary.nim:285`.
- `src/verification/tested_tree_closure.nim`; `src/verification/semantic_set_derivation.nim`.
- `src/core/trusted/completeness_binding.nim:124-135`; `src/verification/cert_reconcile.nim:912-951`.
