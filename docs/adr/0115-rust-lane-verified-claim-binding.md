# ADR-0115: Rust lane kernel-accepted verifiedClaim binding

## Status

**Accepted - 2026-12-23.** Adds the Rust lane `rustKernelClaim` derivation and
passes the derived `VerifiedClaim` into `writeCertificateFromUapResult` for
issue #1174 (following ADR-0098, ADR-0105, ADR-0110, and ADR-0114). It adds
no new certificate field, gate, verdict, or authority.

## Context

`writeCertificateFromUapResult` callers in the batch UAP paths already pass a
`verifiedClaim` (`deriveKernelClaim`, `derivePipelineClaim`, and the
disproof/promotion paths), and the certificate writer projects it into the
claim-bound `claim-v1` identity. The Rust subject issuance lane still wrote
certificates with only the extraction-bounded `rustBoundedClaim` gate and no
`verifiedClaim`, so kernel-accepted Rust certificates carried no claim
identity even though the lane produces a KAA and a sealed
`CanonicalLeanEvidence`.

## Decision

1. Add `rustKernelClaim(canonical, specPost)` to
   `src/verification/rust_obligation_render.nim`. It builds the
   `SpecificationArtifact` from the same precondition set the renderer emits
   (`buildWidthPreconditions` over the inlined derivation body) plus the
   caller's spec postcondition, and captures the evidence bundle through
   `captureEvidence`.
2. Derive the claim through `deriveClaim` with proof signal
   `psKernelAccepted` (kernelChecking=true, never psUnsat) and
   `soCanonicalDerived` specification authority. Return none when the
   postcondition is nil, the canonical fails validation, the derivation
   fails, or the function has no parameters.
3. Change `rustCanonicalToIrFuncDef` from proc to func so the derivation stays
   compiler-proven pure.
4. Pass the derived claim as `verifiedClaim` with its `semanticProfileId` in
   `rustSubjectIssuance` (`src/verification/rust_rust_pipeline.nim`). The
   extraction-bounded `rustBoundedClaim` gate is kept; a kernel-accepted Rust
   certificate now carries the claim-v1 identity and the evidence-corrected
   `certLeanVerified` status with reason `claim-derived-evidence-corrected`.
5. Extend `tests/unit/test_rust_obligation_render.nim` with the pure
   kernel-claim derivation test (clProved, kernelChecking, deterministic
   claimId, 64-hex specificationId, none controls) using the committed guard
   probe fixture. Update the Lean-bearing gateway issuance tests to assert
   the claim-v1 fields and corrected reason.

## Consequences

- Kernel-accepted Rust certificates bind the same claim-v1 identity as the
  other engine callers while retaining the Lean-only `certLeanVerified` status
  (no overclaimed dual status).
- The derivation is pure and deterministic; inadmissible canonicals fail
  closed to none and leave the certificate legacy-unbound.
- Rust replay/disproof claim binding and the full Rust lane claim-form
  surface remain follow-up work.
