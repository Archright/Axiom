# ADR-0077: nimtry closure runtime-dispatch OCP repayment (2026-12-21)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment
batch after ADR-0073, ADR-0074, and ADR-0076. The batch removes no rule from
the registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry. Every finding is resolved by changing
production source structure in existing trusted-checker closure members.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `solid-ocp` findings that
remained after PR #1424 and PR #1428. Because the changed paths are closure
members, the batch also re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch was measured on main at 7679fb3e0 (234 anchors / 229 identities)
and resolves 59 anchors (to 175 anchors / 170 identities; errors unchanged at
22):

1. `solid-ocp` runtime `case` chains on closed enums, command-line flags,
   status strings, and JSON node kinds are replaced by ordered `if`/`elif`
   chains and set guards in 59 closure-member modules across `src/cli`,
   `src/core`, `src/engine`, `src/gate`, `src/sieve`, and `src/verification`.
2. `config/trusted_checker_closure.json` is re-anchored for the 59 changed
   closure members (changed=59, missing-from-pin=0, pin-only=0).
3. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 234 to 175 violations.

## Verification

- `./bin/nimtry src/` passes with 175 violations (175 anchors, 170 identities,
  22 errors) and `--diff-baseline` reports 0 new / 0 worsened.
- `./bin/reanchor_pin --ref HEAD --repo <worktree>` reports OK no-drift after
  the closure document commit.
- `make nimtry-baseline-check`, `check-quality-gate`, `quality-ratchet`,
  `check-nim-theater`, `check-arch`, `sloc-verify`, `doc-path-validator`,
  `check-docs-text`, and `func_first_gate --check` pass.
