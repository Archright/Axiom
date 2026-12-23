# ADR-0114: nimtry normal push-context SSOT repayment (2026-12-23)

## Status

Accepted. This record documents a normal (non-closure) nimtry
debt-repayment batch after ADR-0113. The batch removes no rule from the
registry, changes no numeric policy threshold, adds no closure member,
and does not change any policy-lock entry.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to the non-closure `ssot-type-duplication`
finding for `PushRef` shared by `src/gate/gate_contract.nim` and
`src/infrastructure/push_context.nim`.

## Measured population and changes

The batch starts from the batch27 baseline of 38 anchors and 35 identities
(28 warnings and 10 errors) and reduces the baseline to 37 anchors and 34
identities (27 warnings and 10 errors). One warning identity is resolved
without new or worsened findings:

1. `src/infrastructure/push_context.nim` stops declaring a second
   structurally identical `PushRef` object. It imports and re-exports
   `PushRef` from the canonical `gate/gate_contract.nim` definition, so the
   public type name, field names, field types, field order, and construction
   syntax remain unchanged. The module also corrects `parsePushContext` from
   `func` to `proc`: the declaration calls `std/json.parseJson`, which is a
   side-effecting proc, and the module's own comment already documents that
   the routine must be a `proc`. This makes the standalone module compile
   without changing its runtime behavior.
2. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 38 violations to 37 violations.

## Consequences

- Only the PRODUCT path `src/infrastructure/push_context.nim` changes in
  production source; `src/gate/gate_contract.nim` is a FROZEN closure member
  and is not modified.
- No closure membership, policy threshold, gate rule, or policy-lock entry
  changes.
- The duplicate `PushRef` definition is removed rather than suppressed.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update New 0,
  Worsened 0, Improved 0, Resolved 1, Stable 34; after the baseline update
  New 0, Worsened 0, Improved 0, Resolved 0, Stable 34.
- `./bin/nimtry src/`: PASS, 37 violations (debt anchored), 34 identities,
  10 errors, 27 warnings.
- `make nimtry-baseline-check`: OK for 37 violations, 34 identities, v3.
- `nim check src/infrastructure/push_context.nim`: PASS.
- `./bin/hermetic_build`: PASS (type registry metadata unchanged and
  idempotent; invariants and type registry validation OK).
- `./bin/quality_gate_runner --full-tree`: PASS (550 violations at or below
  frozen baseline).
- `make check-arch`, `./bin/core_purity_gate --check`, `make sloc-verify`,
  `./bin/decision_binding_checker`, `make check-push-admissibility-integrity`,
  `make doc-path-validator`, and `make check-nim-theater`: PASS.
- `./bin/derive_checker_closure --ref HEAD` matches the 878-member closure
  path set exactly and `./bin/reanchor_pin --ref HEAD` reports no drift.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
