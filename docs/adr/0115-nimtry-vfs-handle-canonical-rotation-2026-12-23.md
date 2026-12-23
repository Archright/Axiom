# ADR-0115: nimtry VfsHandle canonical rotation (2026-12-23)

## Status

Accepted. This record documents the closure-side precursor of the
owner-approved nimtry debt-repayment batch29. It removes no rule from the
registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry.

## Basis and approval

On 2026-12-23 the owner approved all remaining 37 nimtry anchors and the
required policy and approval steps to reach zero active violations. The
`ssot-type-duplication` finding for `VfsHandle` reports identical
definitions in `src/core/gate/flat_vfs.nim`,
`src/gate/gate_run_context.nim`, and `src/gate/utils/gate_macros.nim`.
Resolving it through one canonical definition requires choosing a module
that both core and gate layers may import without a new closure member.

## Changes

- `src/core/gate/merkle_vfs.nim` gains the canonical
  `VfsHandle* = distinct pointer` declaration. It already belongs to the
  trusted-checker closure and is already imported by
  `src/gate/gate_run_context.nim`, so no new closure member or import edge
  is introduced.
- `src/gate/gate_run_context.nim` removes its local `VfsHandle`
  declaration and re-exports the canonical type imported from
  `core/gate/merkle_vfs`. Field layout, runtime representation, constructors,
  and public API names are unchanged.
- `config/trusted_checker_closure.json` is re-anchored with the canonical
  writer; closure membership is unchanged.

The remaining duplicate declarations in the two non-closure modules
(`src/core/gate/flat_vfs.nim` and `src/gate/utils/gate_macros.nim`) are
switched to the canonical import in the follow-up normal repayment PR, which
also lowers the baseline once the duplication identity is resolved.

## Consequences

- Both changed source files are existing closure members; no new closure
  member is added.
- The `VfsHandle` identity remains anchored at the same count until the
  companion normal PR removes the last two duplicate definitions, so the
  baseline stays at 37 anchors / 34 identities here.
- No numeric threshold, rule, gate, or baseline cap is weakened.

## Verification

- `nim check src/core/gate/merkle_vfs.nim` and
  `nim check src/gate/gate_run_context.nim`: PASS.
- `./bin/nimtry src/ --diff-baseline`: New 0, Worsened 0, Improved 0,
  Resolved 0, Stable 34.
- `./bin/derive_checker_closure --ref HEAD` membership matches the existing
  878-member closure path set; `./bin/reanchor_pin --ref HEAD` reports no
  drift after the closure document commit.
- `git diff --check`: clean; added lines are ASCII English.

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-23. Basis: the owner's in-session instruction approving all
remaining 37 nimtry anchors and the required policy and approval steps to
reach zero active violations. This approval covers only the changes
enumerated in this ADR.
