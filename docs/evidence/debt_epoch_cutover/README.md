# Debt-Registry-Gate Epoch Cutover ??Review Package

Status: **review-only artifact**. Nothing in this directory has been applied,
committed, pushed, or sent to GitHub. The live ruleset is unchanged.

Base revision: `b811e7becdf4e7d887cd77dc3377bda9a52fb2c6` (`b811e7be`).
Date: 2026-12-03.
Related authority record: `docs/adr/0052-github-issues-debt-authority.md`
(do not confuse with `docs/adr/0051-rust-lane-scope-out-disposition.md`).

Worktree note: the shared worktree may contain untracked artifacts from parallel
workstreams (for example ADR-0052, `quality_ratchet_gate.nim`, and the debt-issue
migration files). They are not part of this package and were not modified here.

## 1. Outcome

Remove the `debt-registry-gate` required merge context ??live ruleset 7 -> 6 ??and retire the registry-gate toolchain while preserving the evidence-first debt
audit/observation modules.

This is an **epoch cutover**, not an ordinary PR:

- the policy base and the live ruleset must move in a controlled order;
- the App trust-surface manifest loses one path;
- the checker-closure path set loses one seed, which changes
  `pathSetDigest` and forces a coherent engine-pin rotation;
- all affected paths are FROZEN or trust-surface controlled under
  `config/repository_surface.json` (`policyVersion` 112).

The debt Issue Form (`.github/ISSUE_TEMPLATE/debt.yml`, patch 07) is added in
the same cutover so new theater/debt registrations carry the required fields,
labels, and `DEBT#NNN` anchor instead of relying on prose alone.

## 2. Package map

All patches are rooted at the repository root and apply with `git apply`.

| File | Kind | Purpose |
|---|---|---|
| `01-merge-admission-7-to-6.patch` | patch | Policy + `merge_cli` + `test_merge_cli`: 7 -> 6 total contexts (6 -> 5 policy validations, 6 -> 5 workflow ids). |
| `02-trust-surface-remove-debt-gate.patch` | patch | App trust-surface manifest 17 -> 16; update the fidelity-pin test 15 -> 14 divergences. |
| `03-remove-debt-workflow.patch` | patch | Delete `.github/workflows/debt-registry-gate.yml`. |
| `04-purge-debt-toolchain.patch` | patch | Delete the registry-gate/toolchain files; remove the compile-time `debt_sync_guard` include and the closure seed. |
| `05-epoch-cutover-runbook.md` | runbook | Operator sequence, break-glass window, ruleset PUT, verification, rollback. |
| `06-ratchet-split-notes.md` | notes | Preserve the nimtry/ratchet authority after `debt_engine` is removed. |
| `07-debt-issue-form.patch` | patch (new file) | Add `.github/ISSUE_TEMPLATE/debt.yml` so new debt/theater registrations carry the required fields and anchor. |
| `SHA256SUMS` | integrity | SHA-256 for every file in this package except itself. |

The constitutional amendment is a separate review artifact:
`docs/evidence/agents_debt_amendment_proposed.patch`. Apply it only inside the
same break-glass epoch; it is not in this directory's numbered patch series
because it targets `AGENTS.md`.

## 3. Exact state changes

### 3.1 Patch 01

`config/policy/merge_admission.json`:

- `requiredValidations`: 6 -> 5 (remove `debt-registry-gate`).
- `trustSurface`: 38 -> 37 (remove `.github/workflows/debt-registry-gate.yml`).
- `version`: `1.26.0` -> `1.27.0`.
- Description records the 7 -> 6 amendment.

`src/cli/merge_cli.nim`:

- `RequiredChecks`: 7 -> 6.
- `RequiredWorkflowIds`: 6 -> 5.
- Comments: ?�declared seven??-> ?�declared six?? ?�six contexts produced by
  integration_id 15368??-> ?�five?? ??th context??-> ??th??

`tests/cli/test_merge_cli.nim`:

- `RequiredWorkflowIds.len == 6` -> `== 5`.
- Expected job list drops `debt-registry-gate`.

Resulting GPA expectation: `5 requiredValidations + admission-check =
6`, matching the intended live ruleset.

### 3.2 Patch 02

`config/policy/trust_surface_manifest.json`:

- Paths: 17 -> 16 (remove `.github/workflows/debt-registry-gate.yml`).

`tests/unit/test_trust_surface_divergence.nim`:

- Manifest paths: 17 -> 16.
- Divergences: 15 -> 14 (13 CONTROLLED + 1 default-PRODUCT).
- Fidelity-pin and mutation counters updated accordingly.

### 3.3 Patch 03

Delete only `.github/workflows/debt-registry-gate.yml` (86 lines).

### 3.4 Patch 04

Deletes 15 files:

- `src/gate/runners/debt_integrity_gate.nim`
- `src/gate/runners/debt_scan_gate.nim`
- `src/gate/manifest.d/debt-integrity-gate.json`
- `src/generated/debt_constants.nim`
- `src/generated/debt_sync_guard.nim`
- `src/core/debt/debt_integrity.nim`
- `src/core/debt/debt_registry_projection.nim`
- `tools/debt_engine.nim`
- `tools/check_debt_sync.nim`
- `tests/unit/test_debt_integrity.nim`
- `tests/unit/test_debt_projection_determinism.nim`
- `tests/unit/test_debt_engine_sync_budget.nim`
- `tests/unit/test_nimtry_sidecar_consistency.nim`
- `tests/unit/test_debt_status_vocabulary.nim`
- `tests/gateway/debt_scan_gate_feature_test.nim`

Edits two files:

- `config/integrity.nims`: remove the compile-time `debt_sync_guard` include
  (3 lines).
- `tools/ci/derive_checker_closure.nim`: remove the
  `src/gate/runners/debt_integrity_gate.nim` seed.

Derived closure effect: 892 -> 891 paths. The closure JSON is **not** edited in
this patch; it must be regenerated by the deriver. Changing the path set changes
`pathSetDigest`, so patch 04 is an epoch-transaction component, not a standalone
deletion.

## 4. Landing order (short form)

1. Freeze and authorize: tag the base, confirm ADR-0052, pre-stage both PRs and
   the ruleset payload.
2. Activate break-glass bypass.
3. Land patch 01 + patch 02 together (policy base becomes 6). GPA L2 will fail
   closed by design until step 4.
4. Operator PUT the live ruleset to 6; read back exactly 6 contexts.
5. Land patch 03 + patch 04 with the required companion edits, regenerated
   closure, `pathSetDigest`, and coherent epoch pin rotation.
6. Verify 6 required checks + merge queue; restore/deactivate bypass.
7. Final readback: 6 contexts, `bypass_actors` empty, merge queue active.

The full sequence, including rollback and fail-closed gates, is in
`05-epoch-cutover-runbook.md`.

## 5. Why break-glass is mandatory

- `config/policy/**`, `.github/**`, `src/gate/**`, `AGENTS.md`, and
  `config/repository_surface.json` are FROZEN under
  `config/repository_surface.json` (`policyVersion` 112).
- `config/policy/merge_admission.json` and
  `config/policy/trust_surface_manifest.json` are `app-trust-mirror` controlled
  carve-outs; they are still trust-surface changes.
- `config/repository_surface.json` itself still lists
  `.github/workflows/debt-registry-gate.yml` at lines 311 and 531. This package
  intentionally does **not** edit it; the architect/break-glass lane must update
  it together with the purge.
- `AGENTS.md` is immutable without explicit human-architect approval; there is
  no self-amendment escape for this change.
- Removing the closure seed changes the checker path set. The epoch transaction
  gate requires the closure/path-set move to co-move with the engine pin
  (`admission-check.yml` blob, `trustedAdmissionWorkflowSha`,
  `productionExecutionPin`, `ciEpochId`). A partial move is
  `EPOCH_TRANSACTION_INCOMPLETE`.

## 6. Not included

This package deliberately does not contain:

- a regenerated `config/trusted_checker_closure.json`;
- a new `pathSetDigest` in `config/trusted_writer_set.json`;
- an `epoch_manifest.json` pin/`ciEpochId` bump;
- an `admission-check.yml` rotation;
- an update to `config/repository_surface.json`;
- Makefile / `ci/checker.mk` / proof-gate / hotspot / budget companion edits;
- any live GitHub mutation.

Those are operator/architect acts or must be a separate reviewed epoch commit.
Landing patch 04 without them is expected to fail the epoch transaction and/or
the build; that is the fail-closed design, not an oversight.

## 7. Verification performed

- Every patch passes `git apply --check` against a synthetic repository whose
  base tree is extracted from `b811e7be`.
- After application, the synthetic tree is byte-identical to the intended
  patched tree (with `core.autocrlf=false`; the repository?�s CRLF normalization
  is a checkout concern, not a content change).
- Patched JSON parses:
  `requiredValidations=5`, `trustSurface=37`, `version=1.27.0`,
  manifest `paths=16`.
- The four patches do not touch the four pre-existing dirty experiment TOMLs.
- No Nim build and no GitHub API call were performed in this review package.

## 8. Companion edits

These are required before the purge can be considered build-complete. They are
not in patch 04 so the review boundary stays explicit.

Build/tooling:

- `Makefile`: `DEBT_AUDIT_SRCS`, `bin/debt_engine`, `check-debt`,
  `audit-dir-doc`, `GATE_LIVENESS_BINS`, and related references.
- `ci/checker.mk`: debt targets.
- `tools/hermetic_build.nim`: `bin/debt_engine --codegen` step.
- `tools/ci/proof_unit_consistency_gate.nim`: `debt_constants.nim` /
  `tools/debt_engine.nim` role expectations.
- `tools/ci/impact_closure_selector.nim`: semantic entries naming
  `tools/debt_engine.nim`.

Gate/registry wiring:

- `src/gate/topology_spec.nim:149`
- `src/generated/gate_registry.nim:17`
- `src/generated/manifest_registry.nim:13`
- `src/gate/bootstrap_verifier.nim` (special case for
  `src/generated/debt_sync_guard.nim`)
- `src/cli/merge_cli.nim` rotation allowlist string for
  `src/generated/debt_constants.nim`

Consumers that import deleted modules:

- `tools/hotspot_ranker.nim` imports `core/debt/debt_registry_projection`.
- `tests/unit/test_hotspot_ranker.nim` imports the same module.

Required-context mirrors:

- `tools/ci/publication_attestor.nim:49-56` hardcodes the old six-check list.
- `tools/ci/ci_cost_observe.py:152-155` hardcodes the old required contexts.
- `tests/ci/test_ci_admission_observe.nim:59-61` and its fixtures encode the old
  seven-context set.
- `tools/merge_ruleset_drift_monitor.nim:62-64` has a stale doc comment only;
  the functional expected set is policy-derived.

Data/ratchet:

- `data/debt_budgets.json` is read by `src/cli/budget_cli.nim` and
  `tools/sync_budget.nim`; deleting it breaks compilation.
- `data/debt_reduction_baseline.json` and `data/nimtry_baseline.json` are
  ratchet baselines; see `06-ratchet-split-notes.md`.

## 9. Risk register

| Risk | Control |
|---|---|
| GPA sees base 6 / live 7 after PR A | Break-glass window is pre-authorized and minimized; PUT immediately after merge. Expected `REJECTED:RULESET_UNAVAILABLE`, not a silent pass. |
| PUT removes the wrong context or leaves 0 checks | Read back exactly six contexts; `admission-check` must remain on App `5795152`; 0 checks = UNKNOWN/NOT READY. |
| Closure/path-set half-migrated | Regenerate closure, update `pathSetDigest`, rotate pins, bump `ciEpochId` in one coherent commit; `bin/reanchor_pin --ref HEAD` must report no drift. |
| Purge PR is build-broken | Do not merge until Makefile/proof-gate/hotspot companions are updated; patch 04 is not build-complete alone. |
| `repository_surface.json` still names the deleted workflow | Architect/break-glass updates it with the purge; do not silently patch a FROZEN file. |
| Ratchet becomes theater | Successor must fail closed on missing/unmeasured data; see `06-ratchet-split-notes.md`. |
