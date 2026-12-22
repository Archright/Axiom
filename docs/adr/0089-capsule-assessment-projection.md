# ADR-0089: Capsule projection from assessment records

## Status

**Accepted - 2026-12-21.** Implements the capsule projection leg from an
`axiom.assessment.v1` record into the existing capsule claim output wire for
#1174 (contract `docs/spec/observation_envelope_contract.md` section 5.4,
following ADR-0082, ADR-0086, ADR-0087, and ADR-0088). It adds no axis
computation, producer adapter, CLI surface, verdict, gate, or authority, and
changes no existing certificate, observation, assessment, or capsule manifest
wire.

## Context

`capsuleClaimAssessment` consumes verifier-recomputed axis observations, and
the observation/assessment validators and binding checks exist, but there was
no helper projecting an `axiom.assessment.v1` record into the capsule claim
output shape. A caller could pass an invalid assessment, an assessment about a
different proposition, or supporting evidence that does not resolve, and still
read axes as if they were verified.

## Decision

1. Add `capsuleObservedAxesFromAssessment(assessment)` to
   `src/verification/cert_export.nim`. It extracts the closed axis objects
   (`proofValidity`, `reproducibility`, `provenanceAuthenticity`) from a
   structurally valid assessment (`assessmentRecordProblem` empty); invalid
   records return an empty object so required axes stay `UNKNOWN`.
2. Add `capsuleClaimAssessmentFromAssessment(claim, assessment,
   manifestBinding = nil, observations = nil)`. It returns the existing
   `capsuleClaimAssessment` wire shape and passes projected `observedAxes`
   only when the assessment record is valid, the assessment claim's
   `propositionDigest` equals the claim proposition digest, and (when a
   non-nil `observations` array is supplied)
   `assessmentObservationBindingsProblem(assessment, observations)` is empty.
   Any failure passes empty `observedAxes` (fail-closed `UNKNOWN` axes); the
   existing `capsuleClaimAssessment` helper still recomputes the claim-kind
   axis floor, `modelBinding` resolution, and projected status.
3. Keep the helpers in the existing closure member
   `src/verification/cert_export.nim` so no new production module or closure
   path-set change is introduced. Tests extend the allowlisted
   `tests/unit/test_cert_writer_v3.nim` with projection, invalid-assessment,
   proposition-mismatch, unbound-evidence, and `adopted_model` floor controls.

## Consequences

- A capsule claim assessment cannot become `PASS` from an invalid assessment,
  an assessment for a different proposition, or non-binding supporting
  evidence; observation and assessment remain separate records.
- Existing certificate, observation, assessment, and capsule manifest wires,
  digests, and gates are unchanged; no producer emits observations yet.
- Observation producer adapters (Lean/solver), external GitHub anchor
  resolution, ticket-shaped witness/replay adapter, replay-unsupported
  plumbing, and full Rust lane binding remain follow-up slices.
