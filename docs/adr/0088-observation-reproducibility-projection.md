# ADR-0088: Observation reproducibility projection and axis

## Status

**Accepted - 2026-12-21.** Implements the reproducibility projection and axis
comparison for `axiom.observation.v1` records for #1174 (contract
`docs/spec/observation_envelope_contract.md` sections 5.2 and 6, following
ADR-0082, ADR-0086, and ADR-0087). It adds no producer adapter, capsule
projection, CLI surface, verdict, gate, or authority, and changes no existing
certificate or capsule wire.

## Context

The observation envelope validator and assessment record binding check exist,
but the reproducibility axis had no compiled projection or comparison helper.
A consumer could compare the wrong fields, accept a single copied observation
twice, treat an unobserved or in-process run as reproducible, or promote a
projection divergence to UNKNOWN instead of FAIL.

## Decision

1. Add `observationReproducibilityProjection(envelope)` to
   `src/verification/cert_export.nim`. It validates the envelope and returns
   the identity-bearing projection object containing exactly `schemaVersion`,
   `kind`, `claim`, `input`, `toolchain`, `checker`, `outcome`, and
   `skippedChecks`; it excludes `observationDigest`, `producer`,
   `outputDigest`, `unavailableReason`, and `nonClaims`. Invalid envelopes
   return nil.
2. Add `observationReproducibilityDigest(envelope)` returning `sha256:` plus
   the SHA-256 of the canonical JSON of the projection, or the empty string
   when the envelope is invalid.
3. Add `reproducibilityAxisObservation(first, second, firstRef, secondRef)`
   returning the axis observation shape `{status, evidence}`. PASS requires
   two valid observed fresh-process runs without `skippedChecks`, non-empty
   distinct evidence references, the same claim triple, and equal projection
   digests (`fresh-runs-equal`). A projection divergence with the same claim
   is FAIL (`deterministic-divergence`). Missing, invalid, unobserved,
   non-fresh, skipped, or indistinct evidence is UNKNOWN. PASS never implies
   `proofValidity`.
4. Keep the helpers in the existing closure member
   `src/verification/cert_export.nim` so no new production module or closure
   path-set change is introduced. Tests extend the allowlisted
   `tests/unit/test_cert_writer_v3.nim` with projection membership, digest
   invariance, and PASS/FAIL/UNKNOWN controls.

## Consequences

- Reproducibility consumes only the identity-bearing projection and fails
  closed on indistinct, unobserved, non-fresh, or skipped evidence.
- Existing certificate and capsule wires, digests, and gates are unchanged; no
  producer emits observations or assessments yet.
- Proof-axis projection, observation producer adapters, capsule projection,
  external anchor resolution, and replay-unsupported plumbing remain follow-up
  slices.
