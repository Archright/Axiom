# ADR-0117: Rust lane replay-confirmed disproof claim binding

## Status

**Accepted - 2026-12-24.** Derives a `clDisproved` VerifiedClaim for a
replay-confirmed Rust kernel refusal and persists the claim-bound negative
(`certRed`, `claim-v1`) certificate through the existing writer for issue
#1174 (following ADR-0115). It adds no new certificate field, gate, verdict,
or authority.

## Context

ADR-0115 bound kernel-accepted Rust certificates to their derived
`VerifiedClaim`. The other half of the Rust lane stayed unbound: when the
Lean kernel declined a falsified declared spec and the Z3 model was replayed
on the real rustc harness (`confirmRustKernelCounterexample`), the lane
recorded `counterexampleConfirmed` and the PROPOSITION_DISPROVED payload in
the issuance record but persisted no certificate at all. The batch UAP lane
already has the matching claim path (`derivePipelineClaim` with
`psCounterexample`, `attachableDisproofClaim`, and
`writeDisprovedCertificate`), and the shared v3 writer plus closure verifier
already support claim-bound negative certificates
(`negativeCertificateProblem`, `claimBindingProblem`).

## Decision

1. Add `rustDisproofClaim(canonical, specPost)` to
   `src/verification/rust_obligation_render.nim` and share the claim
   construction with `rustKernelClaim` through a private helper. The claim
   uses the same `SpecificationArtifact` as the kernel claim (same
   precondition set and postcondition, hence the same `specificationId`) and
   proof signal `psCounterexample`, which derives `clDisproved` with
   `assurance.solverEvidence=true`, `kernelChecking=false`, and
   `replayability=false`. The derivation fails closed to none unless the
   derived outcome is `clDisproved`.
2. Return the Z3 script from `confirmRustKernelCounterexample` alongside the
   confirmed payload, and add additive `disproofCertPath` and
   `disproofCertProblem` fields to `RustIssuanceRecord`.
3. Add a private `writeRustDisproofCertificate` helper to
   `src/verification/rust_rust_pipeline.nim` that mirrors
   `batch_uap/stages.writeDisprovedCertificate` (kept private so the pipeline
   does not pull the batch_uap transitive closure): the witness target line
   selects the certificate module and symbol so the closure verifier's target
   binding holds, the subject source is read from the subject root when
   present, `irHash` is `sha256(module & symbol & source)`, and the existing
   `writeCertificateFromUapResult` is called with
   `solverStatus="sat"`, the confirmed SMT script, the derived disproof
   claim, and the confirmed witness payload.
4. In `rustSubjectIssuance`, when a kernel decline is replay-confirmed,
   derive the disproof claim and call the helper before the existing
   `blockHere("kernel", ...)`. A written certificate sets
   `disproofCertPath`; a writer refusal is recorded in `disproofCertProblem`
   without changing the blocking stage, reason, status, or exit code.
5. Surface the negative certificate in the Rust lane report: non-issued
   entries carry `disproofCertPath` when present (and `disproofCertProblem`
   on writer refusal), and the lane log records a persisted disproof
   certificate line.
6. Extend the pure claim-derivation unit test and the two z3-gated
   confirmation gateway tests to assert the negative certificate fields
   (`certRed`, `claim-derived`, `claim-v1`, witness target binding,
   `subjectCommit`, equality with the confirmed payload) and journal-free
   closure verification. Update the CLI acceptance counts and the
   cross-run replay projection (the replay payload's command digest embeds
   the run-local state path).

## Consequences

- A replay-confirmed Rust kernel refusal now produces the same claim-bound
  negative certificate shape as the batch UAP disproof path, and that
  certificate passes independent closure verification.
- The confirmed claim carries the same `specificationId` as the kernel claim
  for the same obligation while remaining a distinct `clDisproved` claim with
  its own `claimId`.
- The lane's blocking classification and exit contract are unchanged: a
  confirmed disproof still records `blockStage="kernel"` and status
  `failed`, and no manifest row is added for the negative certificate.
- Witness target paths keep the existing shared `witnessModulePath`
  behavior (repo-relative under the subject root, basename fallback for
  absolute paths), so negative certificates minted from the product CLI name
  the module basename and are verified against the subject's source
  directory.
