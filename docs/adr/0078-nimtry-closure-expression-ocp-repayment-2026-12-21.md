# ADR-0078: nimtry closure expression-dispatch OCP repayment (2026-12-21)

## Status

Accepted. This record documents a second rotation-classified nimtry
debt-repayment batch after ADR-0073, ADR-0074, ADR-0076, and ADR-0077. The
batch removes no rule from the registry, changes no numeric policy threshold,
adds no closure member, and does not change any policy-lock entry. Every
finding is resolved by changing production source structure in existing
trusted-checker closure members.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to the remaining closure-member `solid-ocp`
findings after PR #1424, PR #1428, and PR #1429. Because the changed paths are
closure members, the batch also re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch was measured on main at 790df6815 (175 anchors / 170 identities)
and resolves 45 anchors (to 130 anchors / 125 identities; errors unchanged at
22):

1. `solid-ocp` runtime `case` chains in statement, expression, and nested
   positions (enum, tag string, and JSON kind dispatch) are replaced by
   ordered `if`/`elif` chains and set or membership guards in 45
   closure-member modules across `src/cli`, `src/core`, `src/engine`,
   `src/gate`, and `src/verification`.
2. `config/trusted_checker_closure.json` is re-anchored for the 45 changed
   closure members (same member set; value records only).
3. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 175 to 130 violations.

## Verification

- `./bin/nimtry src/` passes with 130 violations (130 anchors, 125 identities,
  22 errors) and `--diff-baseline` reports 0 new / 0 worsened.
- `./bin/reanchor_pin --ref HEAD --repo <worktree>` reports OK no-drift after
  the closure document commit.
- `make nimtry-baseline-check`, `check-quality-gate`, `quality-ratchet`,
  `check-nim-theater`, `check-arch`, `doc-path-validator`,
  `check-docs-text`, and `func_first_gate --check` pass.
