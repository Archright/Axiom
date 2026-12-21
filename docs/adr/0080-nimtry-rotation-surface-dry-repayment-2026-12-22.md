# ADR-0080: nimtry closure surface-dedup and dry-repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment
batch after ADR-0073, ADR-0074, ADR-0076, ADR-0077, ADR-0078, and PR #1434.
The batch removes no rule from the registry, changes no numeric policy
threshold, adds no closure member, and does not change any policy-lock entry.
All edits are in existing trusted-checker closure members; closure
membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area`
exported-function findings and `dry-duplicates` findings that remained after
PR #1434. Because the changed paths are closure members, the batch re-anchors
the closure value records in `config/trusted_checker_closure.json` (same
member set, blob values only).

## Measured population and changes

The batch was measured on base a1802d6ae (130 anchors / 125 identities) and
reduces the baseline to 113 anchors / 109 identities:

1. Removed the export marker from internal-only helper routines across 10
   closure-member modules (`merge_cli`, `z3_extraction`, `gate_cas`,
   `gateway_helpers`, `symbolic_types_expr`, `ast_to_ir`, `axiom_ir`,
   `ir_to_lean`, `certificate_types`, `cas_index`), resolving 10
   `soc-surface-area` exported-function findings.
2. Deduplicated six exact-AST duplicate findings: `ir_to_lean` uses a total
   enum-indexed Lean operator table; `pred.hasInfixOperator` delegates to
   `pnode_nav.hasInfixOperatorP`; `rust_replay_adapter.subjectInputsDigestFrom`
   delegates to `counterexample_replay`; `ir_to_smt` obtains the tree
   operations through the existing `ir_tree_ops` closure member with a thin
   closure-preserving wrapper module instead of an include fragment; and
   `gate_cas.reduceClosureHashes` uses a distinct countup loop shape.
3. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 130 to 113.

## Verification

- `./bin/nimtry src/`: PASS - 113 violations (109 identities, 15 errors,
  98 warnings); `--diff-baseline` reports 0 new / 0 worsened.
- `./bin/reanchor_pin --ref HEAD`: OK no-drift after the closure commit.
- `./bin/hermetic_build`: PASS; `./bin/decision_binding_checker`: PASS
  (249 files / 645 reasons); `./bin/quality_gate_runner --full-tree`: PASS
  (562 violations, all at or below frozen baseline).
- Probe compile covering all changed modules: PASS.
- Added non-ASCII lines in diff: 0.
