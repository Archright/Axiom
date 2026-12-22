# ADR-0106: Portable evidence-capsule manifest emission builder

## Status

**Accepted - 2026-12-23.** Adds a pure, deterministic data-model builder for
the `axiom.evidence-capsule.v1` manifest for #1174 (following ADR-0069,
ADR-0071, ADR-0072, ADR-0075, ADR-0077, ADR-0083, and the pure observation
producer slices through ADR-0105; `evidence_capsule_contract.md` sections
3.1, 3.2, 4, and 8). It performs no filesystem write, changes no capsule
writer or verifier, and adds no verdict, gate, CLI surface, or authority.

## Context

The capsule digest wire, manifest structural validation, signature
verification, directory verification, per-claim axis assessment, and the
observation/assessment producers are implemented as pure helpers in
`src/verification/cert_export.nim`, but no helper assembled a complete
manifest from caller-supplied parts. Producers had to hand-assemble the
`manifest.json` object, sort `certificateSet`, and recompute
`certificateSetDigest` and `capsuleDigest` themselves, so field-order and
sorting mistakes surfaced only at verification time.

## Decision

1. Add `capsuleManifestFrom(subject, claims, certificateSet, inventory,
   policyScope, toolchainIdentity, replayInputs, modelBinding, nonClaims)` to
   `src/verification/cert_export.nim`. It returns a complete
   `axiom.evidence-capsule.v1` manifest in the contract section 3.2 field
   order with `signature: null`, or nil on malformed input.
2. Normalize only `certificateSet`: entries are sorted ascending by the raw
   bytes of `identityDigest` (section 8.3), duplicate identity digests are
   rejected rather than deduplicated, and `certificateSetDigest` is
   recomputed through the existing `capsuleCertificateSetDigest` wire.
   `inventory` is never reordered or repaired; callers must supply entries
   already strictly sorted by unique path, and an unsorted or duplicate
   inventory fails closed through `capsuleManifestProblem`.
3. Recompute `capsuleDigest` through the existing `capsuleDigestOfManifest`
   encoding and validate the assembled manifest with `capsuleManifestProblem`.
   Any validation failure returns nil, so the builder never emits a manifest
   that the structural verifier would reject.
4. To stay within the verification layer exported-function ceiling of 40,
   unexport the internal-only `certCasKey` helper; its single test caller in
   `tests/unit/test_cert_export.nim` uses a local test-side mirror. The
   export count stays at 40.
5. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with valid
   direct-proof and adopted-model emission (validity, recomputed digests,
   canonical JSON determinism), certificate-set sort and duplicate controls,
   unsorted-inventory and tampered-part controls, and nil/wrong-kind/
   reference-only `modelBinding` controls.

## Consequences

- Producers get one deterministic, fail-closed manifest assembly path whose
  output is accepted by `capsuleManifestProblem` and binds the existing digest
  wire without re-implementing it.
- The builder is pure data-model emission only: it writes no files, reads no
  filesystem, verifies no on-disk capsule, produces no verdict, and changes no
  existing helper bytes or digests.
- A filesystem capsule writer, capsule directory emission pipeline, and
  end-to-end capsule verification remain follow-up work.
