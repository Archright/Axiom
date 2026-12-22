# ADR-97: Assessment record builder from axis observations

## Status

**Accepted - 2026-12-22.** Implements the pure consumer-side constructor for
the `axiom.assessment.v1` record for #1174
(`docs/spec/observation_envelope_contract.md` section 5.1, following ADR-0082,
ADR-0086, ADR-0087, ADR-0088, ADR-0089, ADR-0092, ADR-0093, ADR-0094,
ADR-0095, and ADR-0096). It computes no axis observation itself and adds no
gate, verdict, CLI surface, or authority.

## Context

ADR-0087 landed the assessment record validator and ADR-0089 the capsule
projection from assessments, but no helper assembled a valid consumer-side
assessment record from the per-axis observations and supporting observation
digests produced by the axis helpers.

## Decision

1. Add `assessmentRecordFromAxes(claim, supportingObservations, observedAxes)`
   to the existing closure member `src/verification/cert_export.nim`. It
   requires a structurally valid claim triple and a `supportingObservations`
   object with all three closed axes mapped to arrays of sha256 observation
   digests, and returns nil on any missing, unknown, or malformed part.
2. Project each axis with `capsuleAxisObservation` semantics so a missing,
   malformed, or non-positive observation becomes `UNKNOWN` with empty
   evidence. Project the top-level `status` as `FAIL` when any axis is `FAIL`,
   `PASS` only when all three axes are `PASS`, and `UNKNOWN` otherwise, then
   re-validate with `assessmentRecordProblem` and return nil on any structural
   failure.
3. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with all-PASS
   construction, missing/malformed axis and status controls, FAIL projection,
   and malformed claim/supporting-input controls.

## Consequences

- Consumers get one deterministic constructor whose output is accepted by
  `assessmentRecordProblem` and the ADR-0089 capsule projection.
- The builder performs no observation, computes no axes, and resolves no
  supporting observation digests; claim-to-observation binding remains the
  separate `assessmentObservationBindingsProblem` step.
- Observation producer adapters (Lean/solver/replay), the ticket-shaped
  cross-function adapter, the external GitHub anchor resolver, and Rust lane
  binding remain follow-up slices.
