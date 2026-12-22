# ADR-0096: nimtry rotation surface batch15 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0095. The batch removes no rule from the
registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry. All edited source files are existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to the closure-member `soc-surface-area`
exported-function finding for `src/core/parsers/pnode_nav.nim` that remained
after ADR-0095. Because the changed paths are closure members, the batch
re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0095 baseline of 64 anchors and 60 identities
(with 49 warnings and 15 errors) and reduces the baseline to 63 anchors and
59 identities (with 48 warnings and 15 errors). One identity is resolved
and no new or worsened finding is introduced:

1. The PNode navigation foundation helpers move from
   `src/core/parsers/pnode_nav.nim` to its existing closure-member
   dependency `src/core/parser_utils.nim`. The moved helpers include the
   `ProcDefKinds` and `DeclarationSectionKinds` constants, the recursive search
   and child-iteration functions (`findNodesP`, `findFirstNodeP`,
   `childElements`), the text projection helpers (`pNodeText`, `innerText`,
   `nodeText`), the line offset and source slice helpers (`lineStartOffsets`,
   `sourceSlice`), and the element-tag helpers (`isPNodeElement`, `pNodeTag`).
   Function bodies and result strings are unchanged; moved comment text was
   kept ASCII English.
2. The PNode discovery and collection helpers move from
   `src/core/parsers/pnode_nav.nim` to its existing closure-member dependency
   `src/core/ast_kernel.nim`. The moved block carries the `FunctionNodeIndex`
   and `FunctionDef` type declarations plus the function discovery, identifier
   collection, condition collection, and local-variable helpers
   (`findFunctionNode`, `findFunctionNodeP`, `indexFunctionNodesP`,
   `buildFunctionNodeIndexP`, `findIndexedFunctionNodeP`,
   `extractFunctionDefsFromAstP`, `collectCallIdentifiersP`,
   `collectDotExpressionsP`, `collectAssertConditionsP`, `collectIfConditionsP`,
   `assignmentLhsP`, and `collectLocalVariablesP`). Function bodies and result
   strings are unchanged; moved comment text was kept ASCII English.
3. `pnode_nav.nim` imports `parser_utils` and `ast_kernel` and re-exports the
   moved symbols and types explicitly, so every existing importer of
   `pnode_nav` keeps the same public API and type identities. The source module
   now exports 20 functions, `parser_utils.nim` exports 17 functions, and
   `ast_kernel.nim` exports 20 functions; all three remain at or below the
   core-layer ceiling of 20.
4. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 64 to 63.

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
  was New 0, Worsened 0, Resolved 1, Improved 0, Stable 59; after the baseline
  update the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 59.
- `./bin/nimtry --update-baseline src/` reports 63 violations with 59
  identities, 15 errors, and 48 warnings.
- Probe compile covering `pnode_nav`, `parser_utils`, `ast_kernel`, and the
  AST inspector interfaces: PASS.
- Tests PASS: `tests/unit/pnode_function_index_test.nim`,
  `tests/unit/test_ast_kernel_determinism.nim`,
  `tests/unit/wp15_pnode_canon_equiv_test.nim`,
  `tests/unit/test_effective_sloc_golden.nim`, and
  `tests/unit/complexity_index_test.nim`.
- `make nimtry-baseline-check`: OK (63 violations, 59 identities, version 3).
- `./bin/nimtry src/`: passed with 63 anchored violations, 59 identities,
  15 errors, and 48 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (558 violations, all at or
  below frozen baseline).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 250 files and
  646 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed, and the
  type registry metadata was regenerated and then remained unchanged on the
  idempotent rerun).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 63 and the cap is 63).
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
