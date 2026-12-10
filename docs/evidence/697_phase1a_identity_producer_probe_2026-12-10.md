# #697 Phase 1a — identity producer probe and fold decision (2026-12-10)

**Status**: This document reports observations only and does not modify any contract.

**Base**: `origin/main = caf128e302547db5692ee209a2b0caeb9d666649`
(`workstream/697-phase1a-identity-producers`).

## Question

Can the four CAS identity producers be added without taking on a trusted-closure
membership rotation (and therefore an epoch/App-17 break-glass transition)?

## Probe

A disposable repository seeded from `git archive origin/main` was used. The pin
was re-derived with `bin/derive_checker_closure`, then `bin/reanchor_pin` was
run in dry-run and `--write` modes; `bin/epoch_transaction_gate --diff` was run
where a commit was required.

| Variant | Closure members | `reanchor_pin` | Notes |
|---|---:|---|---|
| Baseline `origin/main` | 877 | exit 0 | no drift |
| New module imported only by non-member `canonical_cache.nim` | 877 | exit 0 | membership unchanged |
| New module imported by closure member `accounting/execution_context.nim` | 878 | exit 3 | new membership path; epoch triple + human membership authorization + `pathSetDigest` change; App-17 break-glass |
| `canonical_cache.nim` imported by a closure member | 879 | exit 3 | adds `canonical_cache.nim` and `engine/atomic_ops.nim` |
| Existing closure member edited (value only) | 877 | dry exit 1; `--write` exit 0 | `epoch_transaction_gate --diff` exit 0 with NOTE |
| Path-set-only member move | 877 | exit 1 | path-set change is not value-only |

## Decision

Fold the producer layer into existing trusted-closure members:

- pure types/validation and the typed contract accessor → `src/verification/obligation/identity.nim`
- canonical formula/composition and the I/O producers → `src/verification/accounting/execution_context.nim`
- `src/verification/canonical_cache.nim` re-exports the type and delegates the
  string-form wrapper to the canonical formula.

No new module is added. No epoch rotation, membership authorization, or
break-glass is required; the closure pin is re-anchored value-only.

## Implementation evidence

- `identity.nim`: `SourceClosureDigest`, `ToolchainDigest`, `ContractDigest`,
  `ExecutionConfigDigest`, `WorkUnitFingerprint`, `WorkUnitIdentity`,
  `isCanonicalSha256Hex`, the four strict constructors, and `contractDigestOf`.
- `execution_context.nim`: `canonicalToolchainDigest`,
  `computeWorkUnitFingerprint`, `workUnitFingerprint`,
  `makeWorkUnitIdentity`, `computeExecutionConfigDigest`,
  `captureHeadTreeOid`, `captureSourceClosureDigest`,
  `captureToolchainDigest`, `captureContractDigest`,
  `captureExecutionConfigDigest`, `captureWorkUnitIdentity`. Each producer
  returns `Result` and fails closed; `captureWorkUnitIdentity` returns no
  identity unless all four inputs exist.
- `canonical_cache.nim`: one formula, `WorkUnitFingerprint` re-export,
  `computeWorkUnitFingerprint` compatibility wrapper.

## Verification observed

- `tests/unit/work_unit_identity_test.nim`: **25 passed, 0 failed**.
- `tests/unit/canonical_cache_test.nim`: **30 passed, 0 failed** (including
  existing input-vector sensitivity).
- `tests/unit/stage3_workunit_binding_test.nim`: all assertions pass.
- `tests/unit/stage3_schema_identity_test.nim`: all assertions pass.
- `tests/unit/stage3_evidence_test.nim`: all assertions pass.
- Closure re-anchor dry-run: `changed=2 missing-from-pin=0 pin-only=0` for
  `execution_context.nim` and `identity.nim`; `--write` updated only those two
  value lines.
- Type registry projection regenerated explicitly with
  `AXIOM_ALLOW_TYPE_REGISTRY_WRITE=1 bin/hermetic_build`; the new exported
  producers were added and the removed `canonical_cache.hexToBytes` record was
  dropped.
- `bin/decision_binding_checker` ratchet: PASS after annotating the new
  `Result`/multi-return functions with `axiomDecision`.
- `make check-imports`: PASS (no import boundary violations).
- `make check-arch`: PASS (no architecture violations; the identity module's
  cohesion stays below the 0.6 LCOM threshold after the formula group moved to
  the measurement site).

## Deferred (not evidence of completion)

- Reuse-path wiring and `ReuseRecord` production (Phase 1b/PR-B).
- `ax report --json` subject binding.
- Full-scope `--fresh` repair.
- `ax vkd recover`, cold-state projection, visible workflow observation, and
  landed `origin/main` acceptance (PR-C–PR-E).
