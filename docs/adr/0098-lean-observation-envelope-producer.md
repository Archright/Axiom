# ADR-98: Lean observation envelope producer

## Status

**Accepted - 2026-12-22.** Implements the pure data-model projection from an
existing fresh `LeanObservation` into the producer-side
`axiom.observation.v1` `lean_kernel` envelope for #1174
(`docs/spec/observation_envelope_contract.md` sections 3 and 4, following
ADR-0082, ADR-0086, ADR-0087, ADR-0088, ADR-0089, ADR-0092, ADR-0093,
ADR-0094, ADR-0095, ADR-0096, and ADR-0097). It runs no process and adds no
gate, verdict, CLI surface, or authority.

## Context

The repository already produces fresh Lean observations through
`reexecuteLeanObservedKernel` (`src/verification/kernel_reexecution.nim`), and
ADR-0092 landed the consumer-side `proofValidity` projection over
`axiom.observation.v1` envelopes. No helper projected an existing fresh
`LeanObservation` into that envelope wire, so a producer would hand-build the
checker input/probe digests, toolchain pins, unavailable reason, and output
digest fields and could drift from the validator and consumer.

## Decision

1. Add `leanObservationEnvelope(observation, leanSource, claim, toolchain,
   propositionDigest = "", evidenceRef = "")` to the existing closure member
   `src/verification/cert_export.nim`. It validates the source digest, claim,
   optional proposition digest and evidence path, exact toolchain entries with
   `lean` and `leanchecker`, and the parsed `toolchainIdentity` version and
   checker SHA-256 agreement, and returns nil on any inadmissible input.
2. Emit the `lean_kernel` envelope with producer `axiom-kernel-reexecution`
   (`lean-kernel-replay`, `fresh-process`), `leanchecker` `plain` checker,
   `checkerReplay` only for an observed `krPassed` run without the
   `leanchecker:unavailable` marker, the observed output digest, a closed
   `unavailableReason` for unobserved runs, and `input.probeInputDigest` only
   when the source lacks an explicit `#print axioms` target. Recompute
   `observationDigest` and validate with `observationEnvelopeProblem`.
3. To stay within the verification layer exported-function ceiling of 40,
   unexport the internal-only `capsuleCertificateSetBindingProblem` helper
   (used only by `capsuleDirectoryProblem` in the same module; previously
   documented in ADR-0083).
4. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with a fresh
   passing observation (envelope validity, probe digest, evidence ref, and
   `proofValidityAxisObservation` PASS), explicit print target and incomplete
   proposition UNKNOWN, unobserved and timeout fail-closed records, and
   inadmissible source/claim/toolchain/identity/axiom/output controls.

## Consequences

- A fresh Lean observation projects deterministically into the
  `axiom.observation.v1` wire accepted by `observationEnvelopeProblem` and the
  ADR-0092 `proofValidity` consumer.
- The projector runs no Lean process; process execution stays in
  `kernel_reexecution`, and proposition/type digest measurement remains the
  caller's input (an empty digest produces an incomplete observation that
  cannot pass `proofValidity`).
- Solver and replay observation envelope producers, the ticket-shaped
  cross-function adapter, the external GitHub anchor resolver, and full Rust
  lane binding remain follow-up slices.
