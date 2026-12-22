# ADR-0093: Replay witness observation binding and replay-unsupported recording

## Status

**Accepted - 2026-12-22.** Implements the `replay_witness` negative-evidence
binding legs of `docs/spec/observation_envelope_contract.md` sections 3.2,
7.2, and 7.3 for #1174 (following ADR-0082, ADR-0086, ADR-0087, ADR-0088,
ADR-0089, and ADR-0092). It adds no gate, verdict, CLI surface, producer
adapter, or authority, and changes no existing certificate, witness,
observation, or capsule wire.

## Context

The observation envelope validator accepted `replay_witness` records and the
existing `axiom.proposition-disproved.v1` payload validator covered replay
witness bytes, but no consumer helper bound a `replay_witness` observation
envelope to the referenced witness payload. Contract section 7.3 also requires
that a `DISPROVED` result without an observed replay-agreed witness carry an
explicit closed replay-unsupported reason rather than a silent or malformed
replay record.

## Decision

1. Add `replayWitnessBindingProblem(envelope, witnessPayload)` to
   `src/verification/cert_export.nim`. It returns the empty string only when
   the envelope is a structurally valid observed `replay_witness` record with
   `replayResult = agreed`, the referenced payload passes
   `propositionDisprovedPayloadProblem`, and the envelope binds the payload:
   `outcome.witnessDigest` equals `sha256:` plus SHA-256 of the payload lines
   joined by newline, `outcome.replayEnvDigest` equals `sha256:` plus the
   payload `replay.envDigest` value, and `outcome.stubStatus` /
   `outcome.assumptionStatus` equal the payload's `replay.stubStatus` /
   `replay.assumptionStatus` lines.
2. Add the internal replay-unsupported leg. It returns the empty string only
   when the envelope is a structurally valid unobserved `replay_witness` record with `replayResult = unavailable`, a closed
   `unsupportedReason` token, empty `witnessDigest` / `replayEnvDigest`, and a
   matching `replay:<reason>` entry in `skippedChecks`. This is an explicit
   replay-unsupported record and confirms nothing.
3. Add `disprovedReplayObservationProblem(envelope, witnessPayload = @[])` as
   the structural negative-result rule of contract section 7.3: a
   `DISPROVED`/`clDisproved` observation must be either an observed
   replay-agreed witness bound to its payload or an explicit
   replay-unsupported record. Disagreed, silent, invalid, or mismatched
   observations return a non-empty reason. An empty return for an unobserved
   record records replay-unsupported only.
4. Keep the helpers in the existing closure member
   `src/verification/cert_export.nim` and extend the allowlisted
   `tests/unit/test_cert_writer_v3.nim` with binding, tamper, disagreement,
   unsupported-reason, skip-marker, and missing-marker controls.

## Consequences

- A `DISPROVED` result can no longer be structurally accepted from a replay
  observation that is silent, disagreed, or unbound to its witness payload.
- An explicit replay-unsupported record is structurally attributable through
  its closed reason token and matching `replay:<reason>` skip marker, but it
  never counts as a replayed witness.
- Existing certificate, witness, observation, and capsule wires, digests, and
  gates are unchanged; no producer emits replay observations yet.
- Observation producer adapters (Lean/solver/replay), external GitHub anchor
  resolution, ticket-shaped cross-function witness adapter, and full Rust lane
  binding remain follow-up slices.
