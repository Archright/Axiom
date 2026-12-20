# ADR-0069: Evidence capsule manifest digest wire

## Status

**Accepted - 2026-12-20.** Implements the structural manifest digest and
validation portion of `docs/spec/evidence_capsule_contract.md` for #1174.

## Context

The portable evidence capsule contract defines a domain-separated digest wire
(`capsule`, `certificate-set`, `model-binding`) and a fixed length-framed
encoding for the manifest, but no implementation existed. Without it a
capsule manifest could not be checked for structural validity or identity.

## Decision

1. Add pure functions to the existing closure-member module
   `src/verification/cert_export.nim`:
   `capsuleDomainDigest`, `capsuleDigestOfManifest`,
   `capsuleCertificateSetDigest`, `capsuleModelBindingDigest`,
   `capsulePathProblem`, and `capsuleManifestProblem`.
2. Encode the manifest fields in the contract's schema order with the fixed
   length-framed `enc` encoding; compute digests as SHA-256 over
   `domain || 0x00 || tag || 0x00 || payload` with lowercase hex.
3. Validate structural conditions fail-closed: schema version, field shape,
   inventory path normalization/order, evidenceRefs resolution, required-axis
   floors, certificate-set order/digest, modelBinding digest recompute and
   single-value mixing, replay/toolchain shapes, and capsuleDigest recompute.
4. Do not add a CLI surface, verdict, gate, or authority. Signature verification
   remains separate and a non-null signature is refused by this structural
   validator rather than ignored.

## Consequences

- Capsule manifests have one deterministic identity computation matching the
  contract reference (verified against an independent reference vector).
- Tampering any identity-bearing manifest field changes `capsuleDigest`;
  invalid paths, unsorted inventory/certificate sets, reduced required axes,
  unresolvable evidence references, and mixed model bindings fail closed.
- Capsule emission, per-axis claim assessment, external anchor resolution, and
  signature verification remain separate work.
