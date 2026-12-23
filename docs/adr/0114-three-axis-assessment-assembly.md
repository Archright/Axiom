# ADR-0114: Three-axis assessment assembly from evidence inputs

## Status

**Accepted - 2026-12-23.** Implements the consumer-side
`assessmentRecordFromEvidence` assembly over the existing proofValidity,
reproducibility, and provenanceAuthenticity projections for #1174
(observation envelope contract section 5, following ADR-0087, ADR-0089,
ADR-0092, ADR-0094, ADR-0097, ADR-0100, ADR-0101, ADR-0106, and ADR-0111). It
runs no process and adds no gate, verdict, CLI surface, or authority.

## Context

The three assessment axis projections and their evidence inputs exist as
separate pure helpers: `proofValidityAxisObservation` over a sealed Lean
observation envelope, `reproducibilityAxisObservation` and
`reproducibilityRecordFrom` over two fresh-process observation envelopes, and
`provenanceAnchorAxisObservation` over a resolved external anchor. A consumer
that wanted one `axiom.assessment.v1` record had to call each projection,
decide which observation digests to list under `supportingObservations`, check
claim-triple binding, and call `assessmentRecordFromAxes` in the right order.
Nothing enforced that all three axes and their supporting digests were
assembled consistently for one claim.

## Decision

1. Add `assessmentRecordFromEvidence(claim, manifest, leanEnvelope,
   reproducibilityRecord, anchor, expectedTheoremName = "")` to
   `src/verification/cert_export.nim`. It returns a valid
   `axiom.assessment.v1` record assembled from the three axis evidence inputs,
   or nil when the claim triple is malformed or the assembled record fails
   validation.
2. List a supporting observation digest for an axis only when the evidence
   input is structurally valid and binds the assessment claim triple. Missing,
   invalid, or claim-mismatched evidence leaves the axis UNKNOWN with
   `observation-missing`, `observation-invalid`, or `claim-mismatch` and is
   not listed.
3. Reuse the existing axis projections without duplicating their rules: Lean
   pins, theorem target, proposition digest, and axioms stay in
   `proofValidityAxisObservation`; record digest, distinct fresh-process runs,
   and the derived axis stay in `reproducibilityRecordProblem`; the manifest,
   job, repository, merge identity, and retention checks stay in
   `provenanceAnchorAxisObservation`.
4. Verify supporting observation binding for the assembled record through
   `assessmentObservationBindingsProblem` before returning it.
5. To stay within the verification layer exported-function ceiling of 40,
   unexport the internal-only `capsuleModelBindingDigest` helper; the
   full-binding digest stays enforced by `capsuleManifestProblem` and
   `capsuleResolveModelBinding`.
6. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with the
   deterministic all-PASS assembly (including capsule claim projection),
   missing and claim-mismatched evidence UNKNOWN controls, expired-anchor
   UNKNOWN controls, and FAIL controls for invalid evidence, manifest pins,
   theorem target mismatch, anchor contradiction, malformed manifest, and
   malformed claim.

## Consequences

- Consumers assemble one deterministic assessment record from the three axis
  evidence inputs through a single validated call instead of hand-gluing axis
  projections and digest lists.
- The assembler is pure data-model code: it runs no Lean or Z3 process, reads
  no filesystem, produces no verdict, and changes no existing wire bytes or
  digests.
- Wiring the assembly into the `ax prove` execution path and documenting the
  operator command sequence remain follow-up work.
