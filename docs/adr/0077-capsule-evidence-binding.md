# ADR-0077: Capsule evidence binding and fail-closed theorem resolution

## Status

**Accepted - 2026-12-21.** Implements the first P0 evidence-binding slice for
#1174 without changing the capsule manifest wire or introducing a new observation
schema.

## Context

The capsule contract already separates manifest claim declarations from
verifier-computed assessment axes, and the certificate path already binds a
fresh `KernelObservation` to a recorded one. Three gaps remained in the capsule
tier: (1) a claim `proposition.digest` was shape-checked only and never compared
to the certificate proposition or the resolved `modelBinding.propositionDigest`;
(2) `capsuleClaimAssessment` projected a modelBinding mismatch or unresolved
binding only into the convenience `status`, leaving the authoritative
`axes.proofValidity` able to read `PASS`; (3) the export projection's
`theoremIdentityOf` used a first-declaration heuristic that the capsule contract
forbids, and there was no Lean-only passing predicate for capsule
`proofValidity` observations.

## Decision

1. Add `capsuleCertificatePropositionProblem(claim, cert)` to
   `src/verification/cert_export.nim`: require a non-empty `leanProposition`, a
   recomputing `propositionHash` when present, and
   `claim.proposition.digest == "sha256:" & sha256Hex(leanProposition)`.
2. Extend `capsuleClaimAssessment` so a claim proposition digest that does not
   match the resolved `modelBinding.propositionDigest` sets
   `proofValidity = FAIL` (when required), and a missing binding or digest sets
   `proofValidity = UNKNOWN`; the claim `status` projection follows.
3. Replace `theoremIdentityOf`'s first-declaration heuristic with the existing
   fail-closed `leanObservationTarget` resolver.
4. Extract `leanObservationValidationError` and add
   `isPassingLeanObservation(observation, leanSource)` beside
   `isPassingKernelObservation` in `src/verification/kernel_reexecution.nim`, so
   capsule `proofValidity` can require a fresh observed, allowlisted,
   digest-bound, plain-`leanchecker`-replayed Lean result without requiring a
   Z3 observation.

## Consequences

- A capsule claim whose proposition digest matches neither the binding nor the
  certificate proposition cannot produce a passing axis or claim status.
- The authoritative `axes` map and projected `status` agree on binding failure.
- The manifest wire, digest tags, and claim schema are unchanged; a full
  observation envelope and external anchor resolution remain follow-up work.
- Both modified source files are closure members and require the standard
  separate reanchor commit.
