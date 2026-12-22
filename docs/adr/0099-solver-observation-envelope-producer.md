# ADR-99: Solver observation envelope producer

## Status

**Accepted - 2026-12-22.** Implements the pure data-model projection from an
existing fresh `Z3Observation` into the producer-side `axiom.observation.v1`
`solver_query` envelope for #1174
(`docs/spec/observation_envelope_contract.md` sections 3 and 4, following
ADR-0082, ADR-0086, ADR-0087, ADR-0088, ADR-0089, ADR-0092, ADR-0093,
ADR-0094, ADR-0095, ADR-0096, ADR-0097, and ADR-0098). It runs no process and
adds no gate, verdict, CLI surface, or authority.

## Context

Fresh Z3 observations exist in `kernel_reexecution.nim` (`Z3Observation`), and
ADR-0086 defines the closed `solver_query` outcome shape, but no helper
projected an existing `Z3Observation` into the `axiom.observation.v1` wire. A
producer would hand-build the query-form and raw-answer fields, query and
output digests, binary pin, and unavailable reason, and could drift from the
validator.

## Decision

1. Add `solverObservationEnvelope(o, smtlib2Query, claim, toolchain,
   queryForm, rawSolverAnswer, evidenceRef = "")` to the existing closure
   member `src/verification/cert_export.nim`. It validates the query bytes
   against `o.queryDigest`, the claim triple, optional evidence path, closed
   `queryForm` and `rawSolverAnswer` tokens (observed `error` rejected;
   unobserved answers limited to `unknown` or `error`), the `z3` toolchain
   entry against the measured `binaryDigest`, and observed
   digests, returning nil on any inadmissible input.
2. Emit the `solver_query` envelope with producer `axiom-z3-query`
   (`solver-query`, `fresh-process`), `z3` in `solver` mode,
   `input.inputKind = smtlib2_query`, the measured query form and raw answer
   carried unchanged (never interpreted into a global polarity), the observed
   output digest, and a closed unavailable reason for unobserved runs. Recompute
   `observationDigest` and validate with `observationEnvelopeProblem`.
3. To stay within the verification layer exported-function ceiling of 40,
   unexport the internal-only `capsuleDomainDigest` helper (used only inside
   the same module; previously documented in ADR-0069).
4. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with observed
   `query-error`/`check-sat` and unknown-answer projections, unobserved
   timeout/input-missing/checker-unavailable records, and inadmissible
   query/answer/toolchain/claim/identity controls.

## Consequences

- A fresh Z3 observation projects deterministically into the
  `axiom.observation.v1` wire accepted by `observationEnvelopeProblem`.
- The projector runs no solver and adds no assessment axis; solver-query results
  are not proofValidity evidence, and the query-form polarity rule stays a
  consumer responsibility.
- Replay observation producer lanes, the ticket-shaped cross-function witness
  adapter, the external GitHub anchor resolver, and full Rust lane binding
  remain follow-up slices.
