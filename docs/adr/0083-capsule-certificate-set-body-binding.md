# ADR-0083: Capsule certificate-set body binding

## Status

**Accepted - 2026-12-21.** Implements the certificate-body leg of the evidence
binding chain for #1174, extending ADR-0070 and ADR-0077 without changing the
capsule manifest wire.

## Context

`capsuleManifestProblem` validates `certificateSet` structure and
`certificateSetDigest`, and `capsuleDirectoryProblem` validates exact inventory
and file hashes. Neither check required a `certificateSet` entry's
`bodySha256` to resolve to an inventoried certificate body, nor that the body's
stored `identityDigest` recompute to the manifest entry's `identityDigest`. A
manifest could therefore name a digest string that no capsule bytes supported,
or carry a certificate whose identity fields disagreed with its declared
identity.

## Decision

1. Add `capsuleCertificateSetBindingProblem(capsuleRoot, manifest)` to
   `src/verification/cert_export.nim`. For every `certificateSet` entry it
   requires `sha256:`-prefixed `bodySha256` and `identityDigest`, and at least
   one inventory entry whose recorded `sha256` equals `bodySha256`.
2. For each matching inventory file, require regular-file presence under a
   valid capsule-relative path, bytes that recompute `bodySha256`, valid JSON
   object content, and a stored `identityDigest` equal to both
   `v3IdentityFromJson(cert)` and the manifest entry's `identityDigest`.
3. Call the check from `capsuleDirectoryProblem` after inventory size and
   SHA-256 verification, so directory verification fails closed on unmatched,
   malformed, or non-recomputing certificate bodies.

## Consequences

- A `certificateSet` digest string cannot be accepted without a matching
  inventoried certificate body whose identity recomputes.
- The manifest wire, `certificateSetDigest`, and signature rules are unchanged.
- Full certificate semantic verification, observation production, and external
  anchor resolution remain separate work.
