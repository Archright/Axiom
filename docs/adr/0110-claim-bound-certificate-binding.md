# ADR-0110: Claim-bound certificate binding on the sequential batch UAP path

## Status

**Accepted - 2026-12-23.** Wires the IR pipeline's `VerifiedClaim` through the
sequential batch UAP proof stages into `writeCertificateFromUapResult` so a
kernel-proved certificate is emitted with the existing claim-v1 identity
fields. It changes no verdict vocabulary, no claim derivation, no writer rule,
no gate, and no authority.

## Context

The IR pipeline already derives a `VerifiedClaim` for canonical kernel
successes and the writer already accepts `verifiedClaim` and
`semanticProfileId`, enforcing an S2 consistency gate (a `clProved` claim
requires canonical evidence) and binding the claim fields into the v3
identity digest. The sequential batch UAP loop nevertheless discarded the
claim at `stage2Budget` and persisted every proven certificate as a legacy
unbound certificate, so claim-bound certificates were reachable only through
direct writer tests and CLI paths.

## Decision

1. Add `verifiedClaim: Option[VerifiedClaim] = none(VerifiedClaim)` to
   `FinalReportCertInput` in `stages.nim` and to `BudgetedPayload` in
   `loop_driver.nim`, and add the optional `verifiedClaim` parameter to
   `buildFinalNodeReport`, which forwards it into the certificate input.
2. In `stage2Budget` attach the claim only through the private pure guard
   `attachableCertificateClaim(claim, evidence)`: attach when evidence is
   present, the claim outcome is `clProved`, its assurance has
   `kernelChecking`, and `claimId`, `specificationId`, and `policyId` are all
   non-empty. Solver-only pipeline claims (non-kernel `clProved` with no
   evidence), `clUnknown` claims, and non-proved claims stay unbound.
3. `stage3Proof` passes the carried claim into `buildFinalNodeReport`, and
   `persistProvenCertificate` forwards `verifiedClaim` and the claim's
   `semanticProfileId` to `writeCertificateFromUapResult`.
4. `writeParallelCertificate` in `loop_depth_scheduler.nim` forwards
   `FinalReportCertInput.verifiedClaim` and `semanticProfileId`; the parallel
   scheduler does not consume IR evidence today and builds its report with no
   claim, so parallel certificates remain unbound for now.
5. Extend the allowlisted `tests/unit/test_chc_pipeline_preservation.nim`
   with a real Lean kernel evidence fixture: a `clProved` claim built through
   `deriveClaim` with `psKernelAccepted` travels `stage2Budget` to
   `stage3Proof`, reaches the writer, and is persisted as a claim-v1
   certificate whose status, `claimId`, `specificationId`, `policyId`,
   empty `subjectCommit`, schema version, semantic profile, recomputed
   `identityDigest`, attestation, and closure verification are asserted. A
   second test asserts that a solver-style `clProved` claim without canonical
   evidence is withheld.

## Consequences

- A canonical kernel success in the sequential loop now persists a
  claim-bound v3 certificate instead of a legacy unbound certificate. The
  writer's existing P0 correction records
  `reason=claim-derived-evidence-corrected` while the final status and tier
  remain the legacy projection for the same evidence (`certGreen` with
  `dual-verified` for dual evidence).
- Claim binding is fail-closed: the guard is pure, matches the writer's S2
  gate preconditions, and withholds every claim that could not be backed by
  this result's own evidence.
- Parallel-path claim binding and negative (disproved) claim-v1 certificate
  emission remain follow-up work; this ADR adds no new verdict, authority,
  gate, or CLI surface.
