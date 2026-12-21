# ADR-0087: Assessment record validator and supporting observation binding

## Status

**Accepted - 2026-12-21.** Implements the `axiom.assessment.v1` structural
validator and supporting-observation binding check for #1174 (contract
`docs/spec/observation_envelope_contract.md` section 5, following ADR-0082 and
ADR-0086). It adds no producer adapter, axis computation, CLI surface, verdict,
gate, or authority, and changes no existing certificate or capsule wire.

## Context

ADR-0086 added the `axiom.observation.v1` canonical digest and validator, but
the consumer-side `axiom.assessment.v1` record had no compiled validator and
no helper to check the contract rule that every listed supporting observation
digest resolves to an envelope bound to the same claim. A malformed assessment
or a mismatched observation claim could otherwise be read as positive evidence.

## Decision

1. Add `AssessmentSchema = "axiom.assessment.v1"` and
   `assessmentRecordProblem(assessment)` to
   `src/verification/cert_export.nim`. The validator rejects unknown or missing
   top-level fields; checks the closed claim triple (`specIdentity` non-empty,
   `propositionDigest` and `subjectBindingDigest` sha256); checks
   `supportingObservations` axis keys and sha256 digest arrays; checks `axes`
   axis keys and exact `{status, evidence}` objects with the capsule
   `PASS`/`FAIL`/`UNKNOWN` vocabulary and non-empty evidence for `PASS`/`FAIL`;
   requires every emitted axis to have a matching `supportingObservations` key;
   and enforces status dominance (any axis `FAIL` requires status `FAIL`;
   status `PASS` requires a non-empty all-`PASS` axes object) while allowing
   `FAIL`/`UNKNOWN` with all-`PASS` axes for kind-specific contradictions or
   incomplete bindings.
2. Add `assessmentObservationBindingsProblem(assessment, observations)`. It
   validates the assessment and every supplied `axiom.observation.v1` envelope,
   indexes valid envelopes by recomputed `observationDigest`, and fails closed
   when a listed supporting digest is unresolved, resolves to an envelope whose
   claim triple differs from the assessment claim, or appears with a conflicting
   claim. A non-empty result directs the consumer to project the affected axis
   to `UNKNOWN`.
3. Keep both helpers in the existing closure member
   `src/verification/cert_export.nim` so no new production module or closure
   path-set change is introduced. Tests extend the allowlisted
   `tests/unit/test_cert_writer_v3.nim` with positive and negative shape, status
   dominance, resolution, claim-binding, and malformed-envelope controls.

## Consequences

- A consumer can reject malformed assessment records and non-binding supporting
  evidence before using axis statuses; observation and assessment stay
  separate and no observation self-authenticates.
- Existing certificate and capsule wires, digests, and gates are unchanged; no
  producer emits `axiom.assessment.v1` records yet.
- Axis computation, observation producer adapters, capsule projection, external
  anchor resolution, and replay-unsupported plumbing remain follow-up slices.
