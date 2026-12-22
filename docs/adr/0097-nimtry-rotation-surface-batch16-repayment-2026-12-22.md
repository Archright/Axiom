# ADR-0097: nimtry rotation surface batch16 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0096. The batch removes no rule from the
registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry. All edited source files are existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to the closure-member `soc-surface-area`
exported-function finding for `src/core/trusted/axiom_ir_helpers.nim` that
remained after ADR-0096. Because the changed paths are closure members, the
batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0096 baseline of 63 anchors and 59 identities
(with 48 warnings and 15 errors) and reduces the baseline to 62 anchors and
58 identities (with 47 warnings and 15 errors). One identity is resolved
and no new or worsened finding is introduced:

1. The IR expression constructors move from
   `src/core/trusted/axiom_ir_helpers.nim` to its existing closure-member
   dependencies `src/core/trusted/ir_tree_ops.nim` and
   `src/core/solver/expr_serialize.nim`. The first receiving module owns the
   tree and expression constructors (`irLit`, `irLitU64`, `irFloatLit`,
   `irVar`, `irLet`, `irIf`, `irBinOp`, `irUnaryOp`, `irCall`, `irRecCall`,
   `irCase`, `irLoop`, `irAdd`, `irSub`, and `irMul`). The second receiving
   module owns the remaining operator constructors (`irDiv`, `irRem`,
   `irRemU`, `irLt`, `irLe`, `irGt`, `irGe`, `irEq`, `irAnd`, `irOr`,
   `irNot`, `irBvNot`, `irBvNeg`, and `irCast`) plus `irFuncDef`. Function
   bodies and result strings are unchanged; moved comment text was kept
   ASCII English.
2. `axiom_ir_helpers.nim` imports `ir_tree_ops` and `expr_serialize` and
   re-exports every moved symbol explicitly, so existing importers keep the
   same public API. Enum field names from `axiom_ir` (for example `irLit`
   and `irVar`) force module-qualified re-export syntax in the facade, and
   the moved constructors call `ir_tree_ops.irBinOp` explicitly to avoid the
   same enum-field shadowing in `expr_serialize.nim`.
3. `axiom_ir_helpers.nim` now exports 7 functions, `ir_tree_ops.nim` exports
   20 functions, and `expr_serialize.nim` exports 20 functions; all three are
   at or below the core-layer ceiling of 20.
4. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 63 to 62.

## Consequences

- One closure `soc-surface-area` exported-function finding is resolved
  without changing any public symbol or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all three changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the moved declarations. No new comments or prose are
  added, and untracked build artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report
  was New 0, Worsened 0, Resolved 1, Improved 0, Stable 58; after the baseline
  update the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 58.
- `./bin/nimtry --update-baseline src/` reports 62 violations with 58
  identities, 15 errors, and 47 warnings.
- Probe compile covering `axiom_ir_helpers`, `ir_tree_ops`, `expr_serialize`,
  `ir_to_smt`, `ir_to_lean`, `bmc_lower`, `ir_elaborate_sorts`, and the
  obligation IR interfaces: PASS.
- Tests PASS: `tests/gateway/axiom_ir_helpers_feature_test.nim`,
  `tests/gateway/ir_to_lean_feature_test.nim`,
  `tests/gateway/ir_to_smt_feature_test.nim`,
  `tests/unit/ir_to_lean_test.nim`, `tests/unit/axiom_ir_test.nim`,
  `tests/unit/external_ir_materializer_test.nim`,
  `tests/unit/test_backend_capability.nim`,
  `tests/unit/test_transition_formula_golden.nim`, and
  `tests/unit/solver_smtlib_emitter_test.nim`.
- `make nimtry-baseline-check`: OK (62 violations, 58 identities, version 3).
- `./bin/nimtry src/`: passed with 62 anchored violations, 58 identities,
  15 errors, and 47 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (557 violations, all at or
  below frozen baseline).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 250 files and
  646 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed, and the
  type registry metadata was regenerated and then remained unchanged on the
  idempotent rerun).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 62 and the cap is 62).
- `make sloc-verify`: PASS (all SLOC verification checks passed).
- `make check-push-admissibility-integrity`: PASS (the declared gate set equals
  the executed gate set at 9 of 9, and universe membership is OK).

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
