# ADR-0095: nimtry rotation surface batch14 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0094. The batch removes no rule from the
registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry. All edited source files are existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to the closure-member `soc-surface-area`
exported-function finding for `src/core/trusted/smt_sort.nim` that remained
after ADR-0094. Because the changed paths are closure members, the batch
re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0094 baseline of 65 anchors and 61 identities
(with 50 warnings and 15 errors) and reduces the baseline to 64 anchors and
60 identities (with 49 warnings and 15 errors). One identity is resolved
and no new or worsened finding is introduced:

1. The typed SMT expression block moves from `src/core/trusted/smt_sort.nim`
   to the existing closure member `src/core/trusted/private/ir_state_sort.nim`,
   which already owns SMT sort resolution. The moved block carries the
   `BoolSort`, `Bv64Sort`, and `SmtExpr[T]` type declarations plus twelve
   pure operator functions (`boolLit`, `smtAnd`, `smtOr`, `smtNot`,
   `smtImplies`, `smtConjunction`, `smtDisjunction`, `smtBvEq`,
   `smtBvDistinct`, `smtBvLt`, `smtBvLe`, `smtBvGt`, and `smtBvGe`).
   `smt_sort.nim` imports `ir_state_sort` and re-exports it with
   `export ir_state_sort`, so every existing importer of `smt_sort` keeps the
   same symbols and type identities. Function bodies and result strings are
   unchanged; moved comment text was kept ASCII English. The source module
   now exports 19 functions and the receiving module exports 19 functions,
   both at or below the core-layer ceiling of 20.
2. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 65 to 64.

## Consequences

- One closure `soc-surface-area` exported-function finding is resolved
  without changing any public symbol or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; both changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the moved declarations. No new comments or prose are
  added, and untracked build artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report
  was New 0, Worsened 0, Resolved 1, Improved 0, Stable 60; after the baseline
  update the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 60.
- `./bin/nimtry --update-baseline src/` reports 64 violations with 60
  identities, 15 errors, and 49 warnings.
- Probe compile covering `smt_sort`, `ir_state_sort`, and `ir_loop_to_horn`:
  PASS.
- Tests PASS: `tests/unit/smt_sort_test.nim`,
  `tests/unit/test_chc_emission_determinism.nim`,
  `tests/unit/test_chc_obligation_invariant.nim`,
  `tests/unit/test_chc_pipeline_preservation.nim`, and
  `tests/unit/test_obligation_adapters.nim`. The pre-existing
  `tests/unit/test_solver_seed_pinning.nim` environment failure reproduces
  unchanged on the ADR-0094 base and is unrelated to this batch.
- `make nimtry-baseline-check`: OK (64 violations, 60 identities, version 3).
- `./bin/nimtry src/`: passed with 64 anchored violations, 60 identities,
  15 errors, and 49 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (561 violations, all at or
  below frozen baseline).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 250 files and
  646 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed; the
  type registry metadata was regenerated and then remained unchanged on the
  idempotent rerun).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 64 and the cap is 64).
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
