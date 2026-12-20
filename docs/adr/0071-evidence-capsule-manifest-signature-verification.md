# ADR-0071: Evidence capsule manifest signature verification

## Status

**Accepted - 2026-12-20.** Implements the optional manifest signature check
from `docs/spec/evidence_capsule_contract.md` section 5.5.

## Context

The capsule contract permits an integrity-only manifest signature covering the
domain-separated message `axiom.evidence-capsule.v1 || 0x00 || capsuleDigest`.
The structural manifest validator previously refused non-null signatures rather
than accepting them unverified.

## Decision

1. Add `signAttestationMessage` and `verifyAttestationMessage` to the
   existing closure-member module `src/infrastructure/certificate_attestation.nim`
   using the pinned Axiom attestation key and the same public-seed honesty
   boundary as certificate attestations.
2. Add `capsuleSignatureMessage` and `capsuleSignatureProblem` to
   `src/verification/cert_export.nim`; `capsuleManifestProblem` verifies a
   present signature object (`algorithm`, `publicKeyId`, `signature`) against
   the exact domain-separated `capsuleDigest` message and fails closed on any
   mismatch. Missing or null signatures remain valid.
3. A valid signature is integrity evidence only and never turns
   `provenanceAuthenticity` into `PASS`.

## Consequences

- A tampered signature, wrong key id, wrong algorithm, or malformed signature
  shape fails structural validation.
- Capsule emission with signatures and per-axis claim assessment remain
  separate work.
