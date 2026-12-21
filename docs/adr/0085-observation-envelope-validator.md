# ADR-0085: Observation envelope canonical digest and validator

## Status

**Accepted - 2026-12-21.** Implements the observation envelope type, canonical
digest, and structural validator for #1174 (contract
`docs/spec/observation_envelope_contract.md` sections 3 and 7, ADR-0082). It
adds no producer adapter, assessment projection, CLI surface, verdict, gate, or
authority, and changes no existing certificate or capsule wire.

## Context

ADR-0082 defined `axiom.observation.v1` but no compiled implementation
validated its closed shape or computed its canonical digest. A consumer could
not reject unknown fields, assessment fields embedded in an observation,
malformed tokens, mismatched kind and input kind, missing checker pins,
inconsistent observed and unavailable state, or a non-recomputing
`observationDigest`. The repository already contains the canonical JSON helper
and capsule digest patterns in `src/verification/cert_export.nim`.

## Decision

1. Add `ObservationEnvelopeSchema` and `ObservationDigestDomain` constants and
   `observationEnvelopeDigest(envelope)` to
   `src/verification/cert_export.nim`. The digest is `sha256:` plus SHA-256 of
   `"axiom.observation.v1\n"` followed by `canonicalJsonString` of the envelope
   without `observationDigest`; a non-object returns the empty string.
2. Add `observationEnvelopeProblem(envelope)` returning the empty string only
   when structurally valid. It rejects unknown or missing top-level fields and
   forbidden assessment fields; enforces exact closed key sets for producer,
   claim, input, toolchain entries, checker, and each kind-specific outcome;
   enforces closed tokens for `kind`, `producer.mode`, `inputKind` (matching
   `kind`), `checker.mode`, `unavailableReason`, `queryForm`,
   `rawSolverAnswer`, `replayResult`, and `unsupportedReason`; requires
   `sha256:` digests on identity-bearing fields; rejects duplicate toolchain
   names; requires `checker.name` to match exactly one toolchain entry, requires
   `lean_kernel` to pin both `lean` and `leanchecker` with a `plain` or `fresh`
   checker mode, and requires `solver_query` to pin `z3` with mode `solver`;
   validates sorted deduplicated `axiomSet`, `skippedChecks` namespaces,
   `nonClaims`, `outputDigest`, observed and unavailable consistency, and
   replay-skip token agreement; and recomputes `observationDigest` fail-closed.
3. Keep the implementation inside existing closure member
   `src/verification/cert_export.nim` so no new production module or closure
   path-set change is introduced. Tests extend the existing allowlisted
   `tests/unit/test_cert_writer_v3.nim` with independent reference digests for
   `lean_kernel`, `solver_query`, and `replay_witness` plus negative controls.

## Consequences

- A consumer can reject malformed `axiom.observation.v1` records before reading
  raw facts; observations remain separate from assessment and authority.
- Existing certificate and capsule wires, digests, and gates are unchanged; no
  producer emits envelopes yet.
- Lean and solver producer adapters, consumer projection into
  `axiom.assessment.v1` and capsule assessment, external anchor resolution,
  and replay-unsupported plumbing remain follow-up slices.
