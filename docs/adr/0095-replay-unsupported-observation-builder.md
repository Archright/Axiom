# ADR-95: Replay-unsupported observation builder

## Status

**Accepted - 2026-12-22.** Implements the pure producer-side builder for
explicit replay-unsupported `axiom.observation.v1` records for #1174
(`docs/spec/observation_envelope_contract.md` sections 3.1, 3.2, 7.2, and
7.3, following ADR-0082, ADR-0086, ADR-0087, ADR-0088, ADR-0089, ADR-0092,
ADR-0093, and ADR-0094). It adds no replay execution, gate, verdict, CLI
surface, or authority, and changes no existing wire.

## Context

ADR-0093 landed the consumer-side validation of replay-unsupported records
(closed reason, matching skip marker, empty digests) but no producer helper
constructed such a record. A lane that cannot replay a confirmed disproof had
to hand-build the envelope and could drift on the closed tokens, checker mode,
or unavailable reason.

## Decision

1. Add `replayUnsupportedObservation(claim, input, toolchain,
   unsupportedReason)` to the existing closure member
   `src/verification/cert_export.nim`. It accepts only a closed
   `unsupportedReason` token and a single-entry toolchain whose entry name
   becomes the `fresh`-mode checker name, emits a sealed unobserved
   `replay_witness` envelope binding the supplied claim and input with the
   matching `replay:<reason>` skip marker and empty digests, recomputes
   `observationDigest`, and validates the result with
   `observationEnvelopeProblem`.
2. Return nil on an open reason, a missing or multi-entry toolchain, or any
   malformed claim/input, so an inadmissible record is never produced.
3. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with all seven
   closed reasons, open-reason and malformed-part controls, and tampered skip
   marker and digest controls.

## Consequences

- Lanes get one deterministic producer for the explicit replay-unsupported
  leg consumed by `disprovedReplayObservationProblem`.
- The builder performs no replay and cannot confirm a disproof; it only makes
  the honest unavailable record structurally valid.
- The ticket-shaped cross-function witness/replay adapter, Lean/solver
  observation producers, external GitHub anchor resolver, and replay
  adapter lane plumbing remain follow-up slices.
