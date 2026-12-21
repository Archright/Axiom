# ADR-0083: nimtry closure surface second batch repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0082 and PR #1441. The batch removes no rule
from the registry, changes no numeric policy threshold, adds no closure
member, and does not change any policy-lock entry. All edits are in existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area`
findings that remained after PR #1441. Because the changed paths are closure
members, the batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0082 baseline of 110 anchors / 106 identities
(95 warnings, 15 errors) and reduces the baseline to 105 anchors / 101
identities (90 warnings, 15 errors):

1. `src/cli/action_plan_cli.nim`: splits `axCommandHelpEntries` into private
   `axCommandHelpEntriesCore` and `axCommandHelpEntriesExtended` builders; the
   exported wrapper concatenates the same entries in the same order.
2. `src/cli/kani_lane_cli.nim`: `runKaniLaneCli` delegates raw-evidence
   assembly to private `func buildKaniRawEvidence`. The `raw.len > 0` SHA
   guard and evidence field order are preserved; reuse-context capture remains
   in the caller with the default fallback on `CatchableError`.
3. `src/core/translator/universal_mapper_part1.nim`: removes the export marker
   from internal-only `jsonInt`, `isNumericLiteral`, `buildLeanStateExpr`, and
   `buildLeanAssignmentExpr` (24 -> 20 exported functions, layer limit 20).
   Non-ASCII math symbols in the touched signature pragmas are written as Nim
   Nim Unicode escape sequences with identical runtime strings.
4. `src/core/type_system/liquid_inference.nim`: hoists nested
   `addLoopBoundsP` to module scope; `inferLiquidTypeEnvP` delegates Pass 3 to
   it without changing traversal or bounds calculation.
5. `src/verification/proof_synthesis_engine_part2.nim`: replaces the explicit
   diagnostic-token loop in `runSemanticProofReplay` with an equivalent
   `allIt` check.
6. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 110 to 105.

## Consequences

- Five closure `soc-surface-area` findings are resolved without changing public
  signatures or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; the changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers. Untracked build artifacts are
  not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/` before baseline update reports
  New 0 / Worsened 0 / Resolved 5 / Stable 101.
- `./bin/nimtry --update-baseline src/` reports 105 violations (101 identities,
  15 errors, 90 warnings).
- Probe compile covering all changed modules: PASS.
- Tests PASS: `tests/unit/kani_lane_contract_test.nim`,
  `tests/unit/kani_lane_runtime_test.nim`,
  `tests/unit/kani_enum_line_1375_runtime_test.nim`,
  `tests/unit/physically_impure_modules_test.nim`, and
  `tests/unit/test_cached_flag.nim`. The pre-existing
  `tests/cli/test_ax_help.nim` 31-vs-34 help/parser mismatch reproduces on the
  unchanged n7 base.
- `make nimtry-baseline-check`, `./bin/nimtry src/`,
  `./bin/nimtry --diff-baseline src/`, `./bin/quality_gate_runner --full-tree`
  (561 violations), `./bin/decision_binding_checker` (249 files / 643 reasons,
  baseline allows 252 / 673), `./bin/hermetic_build`, `make check-arch`,
  `make quality-ratchet` (105 / 105), `make sloc-verify`, and
  `make check-push-admissibility-integrity`: PASS.
- `src/generated/type_registry_metadata.json` includes the new private helper
  entries; machine-generated negative-constraint strings retain the
  generator's existing em dash template.
- Added non-ASCII lines in source diff: 0.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- Nim string escapes: https://nim-lang.org/docs/manual.html#string-literals
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
