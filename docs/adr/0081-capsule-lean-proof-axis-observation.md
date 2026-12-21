# ADR-0081: Capsule Lean proof-axis observation projection

## Status

**Accepted - 2026-12-21.** Implements the Lean `proofValidity` axis observation
projection for #1174 without changing the capsule manifest wire or the kernel
observation wire.

## Context

`capsuleClaimAssessment` consumes verifier-recomputed axis observations, and
`isPassingLeanObservation` decides whether a Lean observation is
certificate-grade, but no function projected a fresh `LeanObservation` plus
the capsule manifest toolchain pins into the `proofValidity` axis shape. The
evidence capsule contract requires the checker binary to be digest-pinned and
the observation to bind the resolved theorem target, so a projection that
ignored either could read as `PASS`.

## Decision

1. Add `capsuleLeanProofValidityObservation(observation, leanSource, manifest)`
   to `src/verification/cert_export.nim`, returning `{status, evidence}`:
   - `PASS` with evidence `kernel-accept`, `leanchecker-plain`, and
     `axioms-observation` only when the observation is self-consistent,
     observed, `krPassed`, and free of the `leanchecker:unavailable` marker;
     its `theoremName` equals the `leanObservationTarget` resolver result for
     `leanSource`; the manifest has exactly one `lean` toolchain entry whose
     version token matches the observation's Lean version line; and exactly
     one `leanchecker` entry whose `binarySha256` equals the checker SHA-256
     recorded in the observation `toolchainIdentity`.
   - `FAIL` for axiom violations, `sorry`, kernel rejection, invalid
     observations, theorem-target mismatch, malformed or ambiguous toolchain
     pins, Lean version mismatch, and checker digest mismatch.
   - `UNKNOWN` for unobserved runs, timeout, missing input, internal error,
     unavailable checker, missing checker digest, and missing toolchain pins.
2. Add `capsuleObservedAxesFromLean(observation, leanSource, manifest)` to
   return the `{"proofValidity": ...}` observedAxes subset for
   `capsuleClaimAssessment`; reproducibility and provenance axes remain
   separate inputs from their own producers.

## Consequences

- A capsule `proofValidity` axis cannot become `PASS` from a Lean observation
  alone: the manifest must carry matching Lean and leanchecker pins, and the
  plain checker replay must have run.
- The kernel observation wire and capsule manifest wire are unchanged.
- The observation does not yet carry the Lean binary digest or checker path,
  and the proposition type digest, reproducibility producer, and external
  anchor resolver remain follow-up work.
