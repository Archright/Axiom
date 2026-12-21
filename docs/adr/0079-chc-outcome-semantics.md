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

## Amendment A1: independent certificate validation and hard-only accounting (2026-12-22)

**Status:** Accepted. Second hardening slice for #985. No public verdict
authority, gate, or trust tier is added or changed.

### Decision

1. A CHC `(query error)` `unsat` is solver-safe only. It is promoted to an
   obligation-level (soft-truth) proof only when the pinned solver printed a
   certificate after the verdict AND the three plain-SMT obligations
   (initiation, consecution, safety) are independently discharged over the
   lowered model by `EvidenceValidator`.
2. `parseChcCertificate` (in the closure member `src/verification/solver_adapter.nim`)
   is narrow and fail-closed. It distinguishes `cckAbsent` from `cckRejected`
   and accepts only a bare `true` or a single `forall` defining the `state`
   relation as `(= (state args...) BODY)` / `(=> (state args...) BODY)` with a
   `:weight` annotation. Binder names are alpha-renamed positionally onto the
   lowered model state names. Nested `let`/quantifier/lambda bodies, multi-relation
   `and` certificates, proof terms, arity mismatch, and `(error ...)` streams
   are rejected. Absent and rejected certificates both fail closed to
   `rkEvidenceRejected`.
3. The two CHC branches request `:fp.print_certificate` for `(query ...)`
   scripts. The previous `chcInductiveProvedVerdict()` soft-truth authority is
   removed; a raw CHC verdict is never a proof by itself.
4. Model-fidelity gate: `loopTransitionFaithful` admits only a counted `for`
   loop with a single loop variable and non-nil step. `lowerLoopToTransition`
   projects only `loopVars[0] := loopStep` and never reads `loopBody`, so a
   `while` loop (no-op transition) or a body-assigned accumulator would
   validate a transition system the program does not have. Those shapes now
   return an honest non-failure skip (`rkNotEncodable`, `vpBmcSkipped`).
5. `EvidenceValidator` consecution uses the obligation's own transition index
   (`conc.transitionIndex`) rather than always `transitions[0]`, and `Proved`
   additionally requires a non-empty `state` invariant.
6. Hard-only accounting: `orchestrationInductiveValid` (soft truth) no longer
   counts as verified or completed in `proof_gate` (`countNodeStatuses`,
   `kernelScopeVerifiedCount`), the cumulative-VKD numerator, `closure_evaluation`,
   `request_completeness`, `wf_render` summary, or `run_accounting` summary.
   The success-rate denominators keep soft-truth units so removing them from
   the numerator cannot inflate the ratio. `computeVerified` keeps its default
   and callers opt out explicitly (`includeInductiveValid = false`).

### Known limitations (not fixed in this slice)

- The CHC encoder (`buildChcFromLoop`) uses unsigned BV comparisons while the
  obligation builder uses signed `bvslt`/`bvsge`. A certificate validated against
  the obligation model therefore does not prove the CHC encoder's signedness
  matches the kernel transition formula. `transition_formula_builder` and the
  golden test are unchanged.
- A trivial `true` certificate discharges initiation and consecution vacuously;
  only the exit-state obligation (PO3) is a real independent check for that
  certificate. It remains soft truth and never reaches kernel acceptance,
  `certGreen`, or the canonical VKD numerator.
- The pre-push gate in `src/cli/axiom_engine.nim` still calls
  `computeVerified(rawVerified, inductiveCount, vacuousCount)` with the default
  `includeInductiveValid = true`. It only records via `GateReporter` and does
  not affect process exit; left unchanged to keep gates invariant. Tracked as a
  residual reporting leak.
- Loop/recursion/error-propagation capability is out of scope; safety and
  termination proofs stay separate.

### Evidence

- Regression tests live in `tests/unit/test_chc_pipeline_preservation.nim`
  (allowlisted A18 companion): certificate normalization cases, absent vs
  rejected, model-fidelity gate, while-true skip, and the real-pipeline soft
  truth verdict with `summary.verified == 0`.
- Accounting regression cases live in `tests/gateway/proof_gate_cumulative_test.nim`,
  `tests/unit/closure_evaluation_test.nim`, `tests/unit/request_oracle_full_test.nim`,
  and `tests/unit/phase_x10_accounting_test.nim`.
