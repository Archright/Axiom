# ADR-96: Replay witness observation builder

## Status

**Accepted - 2026-12-22.** Implements the pure producer-side projector of an
observed replay-agreed `axiom.observation.v1` record from an existing
`axiom.proposition-disproved.v1` witness payload for #1174
(`docs/spec/observation_envelope_contract.md` sections 3.1, 3.2, and 7.3,
following ADR-0082, ADR-0086, ADR-0087, ADR-0088, ADR-0089, ADR-0092,
ADR-0093, ADR-0094, and ADR-0095). It performs no replay and adds no gate,
verdict, CLI surface, or authority, and changes no existing wire.

## Context

ADR-0093 landed consumer-side binding of an observed replay-agreed envelope to
its witness payload, and ADR-0095 landed the explicit replay-unsupported
builder. No helper projected an existing replay-agreed witness payload into
the observation envelope wire, so a lane had to hand-build the digest,
environment, stub/assumption status, and output fields and could drift from
the consumer validator.

## Decision

1. Add `replayWitnessObservation(claim, input, toolchain, witnessPayload)` to
   the existing closure member `src/verification/cert_export.nim`. It accepts
   a valid claim/input, a single-entry toolchain whose entry name becomes the
   fresh-mode checker name, and a non-empty `axiom.proposition-disproved.v1`
   payload passing `propositionDisprovedPayloadProblem` with a 64-hex
   `replay.envDigest`, non-empty `replay.stubStatus` and
   `replay.assumptionStatus`, and a 64-hex `replay.outputDigest`.
2. Emit a sealed observed `replay_witness` envelope with `replayResult =
   agreed`, the payload-derived witness digest, environment digest, stub and
   assumption status, output digest, empty unsupported reason and skips, and
   the standard nonClaims; recompute `observationDigest` and validate with
   `observationEnvelopeProblem`. Return nil on any inadmissible payload or
   part.
3. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with a valid
   payload projection, invalid payload and malformed-part controls, and
   tampered-binding and stale-digest controls.

## Consequences

- A replay-agreed witness payload projects deterministically into the
  observation envelope wire accepted by the ADR-0093 consumer leg.
- The projector performs no replay; replay execution and producer adapters
  (Lean/solver/replay), the ticket-shaped cross-function adapter, the external
  GitHub anchor resolver, and Rust lane binding remain follow-up slices.
