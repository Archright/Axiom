# ADR-0076: nimtry normal-path surface-area and OCP repayment (2026-12-21)

## Status

Accepted. This record documents a normal (non-closure) nimtry debt-repayment
batch after ADR-0073, ADR-0074, and ADR-0075. The batch removes no rule from
the registry, changes no numeric policy threshold, adds no closure member,
and does not change any policy-lock entry. Every finding is resolved by
changing production source structure.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to non-closure, non-FROZEN
`solid-ocp` and `soc-surface-area` findings that remain after PR #1424.

## Measured population and changes

The batch was measured on main at 6080b0052 (257 anchors / 252 identities)
and resolves 23 anchors (to 234 anchors / 229 identities; errors unchanged
at 22):

1. `soc-surface-area` exported-function limits:
   - `src/core/fsm/proof_typestate.nim` collapses per-state overloads into
     typed generic `func`s and keeps `transitionName` internal.
   - `src/core/schema/git_schema.nim` and `src/core/schema/task_schema.nim`
     move test-only fixtures and named JSON codecs into their schema test
     modules; the product modules keep only the schema types and the minimal
     accessors used by production code.
   - `src/core/testing/pbt_engine.nim` un-exports unused helper generators.
   - `src/core/types/debt_types.nim` merges the typed identity operators into
     generic `func`s over `DebtTypedId` / `Digest[T]` and moves identity
     validators and manifest canonicalization to
     `src/core/debt/debt_identity_digest.nim`.

2. The batch also splits seven long functions into smaller helper functions to clear the `soc-surface-area` SLOC limit.
   - `src/core/trusted/import_parser.nim` (`parseImports`)
   - `src/core/utils/skreport_comparison.nim` (`compareSkReports`, split along
     its identity/structure/reason axes)
   - `src/verification/analyzer/stage_02_fingerprint.nim`
     (`hydrateCertificate`)
   - `src/verification/analyzer/stage_05_lean_bridge.nim`
     (`runSymbolicAnalysis`)
   - `src/verification/evidence_bundle/bundle_export.nim`
     (`exportEvidenceBundle`)
   - `src/verification/orchestrator/healing_orchestrator.nim`
     (`runSelfTest`)
   - `src/infrastructure/gate_signing/smtlib2_parser.nim` (`parseSmtLib2`) is rewritten as a handler registry indexed by parser state, which also clears its OCP finding.

3. Remaining product `solid-ocp` case chains:
   - `src/cli/evidence_bundle_cli.nim`, `src/cli/gate_admin.nim`,
     `src/core/profiles/bitcoin_script_profile.nim`,
     `src/core/schema/schema_utils.nim`,
     `src/core/schema/schema_utils_macro.nim`, `src/engine/dag_executor.nim`,
     `src/ui/ax_tui_reporter_part1.nim`,
     `src/ui/ax_tui_reporter_part2.nim`,
     `src/verification/evidence_bundle/bundle_verify.nim`, and
     `src/verification/evidence_bundle/strict_json.nim`: runtime `case`
     dispatch on strings, flags, and node kinds is replaced by constant lookup
     arrays, set guards, and ordered `if`/`elif` chains.
   - `src/core/gates/gate_types.nim` is intentionally left unchanged because
     it contains the secret-scan canary marker.

## Verification

- `./bin/nimtry src/` passes with 234 violations (234 anchors, 229
  identities, 22 errors) and `--diff-baseline` reports 0 new / 0 worsened.
- `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
  lowered to 234 violations.
- `make check-quality-gate`, `quality-ratchet`, `sloc-verify`, schema/proof/
  parser/bundle tests pass.
