# ADR-0087: nimtry rotation surface batch6 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0086 and PR #1444. The batch removes no rule
from the registry, changes no numeric policy threshold, adds no closure
member, and does not change any policy-lock entry. All edited source files
are existing trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area`
effective-SLOC findings that remained after PR #1444. Because the changed
paths are closure members, the batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0086 baseline of 93 anchors / 89 identities
(78 warnings, 15 errors) and reduces the baseline to 88 anchors / 84
identities (73 warnings, 15 errors):

1. `src/verification/tested_tree_closure.nim`: `deriveTestedTreeClosure`
   delegates tree indexing to private `buildTreeIndex`, lock-package loading
   to private `loadLockPackages`, fixture digest computation to private
   `fixtureDigest`, and pin-identity assembly to private pure
   `pinIdentityValue`; failure modes and closure records are unchanged.
2. `src/core/trusted/axiom_ir.nim`: `parseIRExpr` delegates the CASE and LOOP
   branches to private pure `parseCaseExpr` and `parseLoopExpr`; grammar,
   abort behavior, and returned IR nodes are unchanged.
3. `src/core/trusted/private/obligation_smt_lowering.nim`:
   `lowerObligationToSmt` delegates free-variable declaration collection to
   private pure `collectDeclaredFreeVars` and the body-binding planning block
   to private pure `planImplBodyBinding`; guard messages, impl planning, and
   variable handling are unchanged.
4. `src/verification/pipeline_lean_spec_inference_part3.nim`:
   `inferLeanSpec` delegates the source preamble to private pure
   `buildSpecPreamble` and the solver replay section to private pure
   `buildSolverReplaySection`; emitted Lean lines and ordering are unchanged.
5. `src/verification/cert_export.nim`: `exportToDir` delegates scope
   resolution to private pure `resolveExportScope` and per-entry projection
   to private pure `projectExportEntry`; inventory checks, projection fields,
   digest inputs, and refusal messages are unchanged.
6. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 93 to 88.

## Consequences

- Five closure `soc-surface-area` findings are resolved without changing public
  signatures or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers. The generator's existing em dash
  template in negative-constraint strings is retained; untracked build
  artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before baseline update New 0 / Worsened 0
  / Resolved 4 / Improved 1 / Stable 84, then after the fixture-digest helper
  Resolved 1 / Stable 84; after baseline update New 0 / Worsened 0 /
  Improved 0 / Resolved 0 / Stable 84.
- `./bin/nimtry --update-baseline src/` reports 88 violations (84 identities,
  15 errors, 73 warnings).
- Probe compile covering the five changed modules: PASS.
- Tests PASS: `tests/unit/axiom_ir_test.nim`,
  `tests/unit/axiom_ir_roundtrip_escaping_test.nim`,
  `tests/unit/obligation_subject_binding_test.nim`,
  `tests/unit/pipeline_lean_spec_inference_test.nim`, and
  `tests/unit/test_cert_export.nim`. The pre-existing
  `tests/unit/obligation_lowering_smt_let_test.nim` unsupported-binop
  failures and `tests/unit/test_judgment_cas.nim` fixture failures reproduce
  on the unchanged n11 base in this local environment.
- `./bin/quality_gate_runner --full-tree`: PASS (562 violations, all at or
  below frozen baseline).
- Final nimtry/decision-binding/hermetic/arch/ratchet/sloc/push-integrity
  gates are recorded before landing.
- Added non-ASCII lines in source diff: 0. Generated metadata retains the
  generator's existing em dash template.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
