# ADR-0079: CHC outcome vocabulary and nullary error relation

## Status

**Accepted - 2026-12-21.** First hardening slice for the CHC/Spacer area
tracked by #985. No capability, gate, verdict authority, or trust tier is
added.

## Context

A Z3 4.13.3 Spacer experiment on 2026-12-21 confirmed two defects in the
legacy fixedpoint helper:

1. `emitHornClauses` emitted the nullary error relation as `(error)` in the
   property rule. Z3 rejects this as an invalid nullary application, drops the
   property rule, and answers `(query error)` with `unsat` vacuously. The other
   CHC encoders emit the bare symbol `error`.
2. `FixedpointResult.sat: bool` cannot distinguish `unknown`, a timeout, and a
   rejected script from a genuine safe (`unsat`) result. `parseFixedpointOutput`
   stored unknown and error responses as `sat = false`.

The experiment also showed that `(query error)` `unsat` proves safety (the
error relation is unreachable) and not termination: a non-terminating loop
whose exit guard is dead also returns `unsat`. Two encoders in the repository
use opposite `sat` polarities: `(query error)` has `sat = error reachable`,
while the assert-false `(check-sat)` form has `sat = inductive model exists`.

## Decision

1. Add `ChcOutcome` to `src/verification/solver/fixedpoint_types.nim`:
   `coUnknown` (default, fail-closed), `coSafe`, `coUnsafe`, `coInvalid`.
   `FixedpointResult` carries `outcome`; `sat` remains as a legacy derived
   view (`true` iff `outcome == coUnsafe`).
2. `emitHornClauses` emits the bare `error` relation symbol in the property
   rule, matching `ir_loop_to_horn` and `canonical_chc_compiler`.
3. `parseFixedpointOutput` is exported and classifies the first top-level
   status line (`sat`, `unsat`, `unknown`) explicitly. Any `(error ...)`
   response is never safe; it is `coInvalid` unless the status is `unknown`,
   which is `coUnknown`. Unrecognized output is `coUnknown`.
4. `solveFixedpoint` and `proveWithFixedpoint` input errors return `coInvalid`
   with `sat = false`.
5. `runPdrEngine` dispatches on `outcome`; only `coSafe` with a non-empty
   invariant is reported converged, only `coUnsafe` is a counterexample, and
   `coUnknown`/`coInvalid` are never converged.

## Scope and non-claims

- This does not prove termination. Termination requires a separate ranking or
  variant obligation and a separate result; safety `unsat` is partial
  correctness only.
- This does not add independent invariant validation, certificate printing, or
  a Spacer query-form translation helper. Those remain #985 work.
- The legacy `sat` field is retained for source compatibility and must not be
  used as a safe verdict for unknown/invalid results.

## Evidence

- Minimal Spacer experiment: a safe loop returns `unsat`; an unsafe mutant
  returns `sat`; a non-terminating loop and an impossible postcondition both
  return `unsat` because the exit branch is dead; `(error "query failed")`
  followed by `unknown` is inconclusive; a rejected script returns
  `(error ...)` followed by `unsat`.
- Regression tests live in `tests/unit/test_chc_pipeline_preservation.nim`
  (allowlisted A18 companion): bare `error` emission, four-outcome parsing,
  and fail-closed legacy cache handling.
