# ADR-102: Replay lane observation producer

## Status

**Accepted - 2026-12-22.** Implements the pure language-neutral bridge from a
replay lane attempt result to the producer-side `axiom.observation.v1`
`replay_witness` observation envelope for #1174 (observation envelope
contract sections 3.1, 3.2, and 7.3; following ADR-0082, ADR-0086, ADR-0087,
ADR-0088, ADR-0089, ADR-0092, ADR-0093, ADR-0094, ADR-0095, ADR-0096,
ADR-0097, ADR-0098, ADR-0099, ADR-0100, and ADR-0101). It performs no replay
and adds no gate, verdict, CLI surface, or authority.

## Context

ADR-0095 and ADR-0096 landed the pure builders for explicit
replay-unsupported and observed replay-agreed `replay_witness` envelopes, and
the Nim and Rust replay lanes return agreed, payload, and diagnostics from
`replayConfirmedDisproof` and `replayConfirmedRustDisproof`. No helper mapped
a lane attempt result onto the envelope: callers had to interpret lane
diagnostic strings themselves before choosing a builder, and the closed
replay-unsupported taxonomy was not connected to those diagnostics.

## Decision

1. Add `replayLaneObservation(claim, input, toolchain, agreed, witnessPayload,
   diagnostics)` to the existing closure member
   `src/verification/cert_export.nim`. An agreed attempt requires empty
   diagnostics and is projected through `replayWitnessObservation`; a
   non-agreed attempt requires an empty witness payload, classifies its
   diagnostics into the closed replay-unsupported taxonomy, and is built
   through `replayUnsupportedObservation`.
2. Classify diagnostics deterministically over substrings emitted by the Nim
   and Rust replay lanes: model binding and arity diagnostics map to
   `model-incomplete`, d2-agent shape and harness compile diagnostics to
   `unsupported-call-shape`, literal, evaluability, and harness render
   diagnostics to `unsupported-type`, toolchain absence and pin diagnostics to
   `unsupported-toolchain`, missing harness output and dependency resolution
   diagnostics to `fixture-missing`, and subject identity, availability,
   drift, and invocation mismatch diagnostics to `subject-unavailable`.
3. Disagreed attempts (`rvDisagree:`), empty diagnostics, unclassified
   diagnostics, and inconsistent attempt inputs return nil. A contradicted
   model is never mislabeled as unsupported, and an unrecognized failure
   produces no record.
4. To stay within the verification layer exported-function ceiling of 40, the
   test-only `capsuleObservedAxesFromLean` helper was unexported; the
   `proofValidity` axis projection remains available through
   `capsuleLeanProofValidityObservation`.
5. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with lane
   agreed, classified unsupported-token table, disagreed, unclassified, and
   inconsistent-attempt controls.

## Consequences

- Replay lanes get one deterministic producer that maps their attempt result
  onto the replay_witness envelope without per-call classification code.
- The producer emits no record for disagreed or unrecognized failures; those
  stay fail-closed and a caller that needs an explicit record passes a closed
  reason to `replayUnsupportedObservation` directly.
- A ticket-shaped cross-function witness/replay adapter and full Rust lane
  binding remain follow-up slices.
