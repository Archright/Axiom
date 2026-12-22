# ADR-100: Provenance anchor resolver contract

## Status

**Accepted - 2026-12-22.** Implements the pure description and result
classifier for caller-side resolution of the external anchor used by
`provenanceAnchorAxisObservation` for #1174 (evidence capsule contract
sections 2.3, 5.1, and 5.2; following ADR-0082, ADR-0086, ADR-0087,
ADR-0088, ADR-0089, ADR-0092, ADR-0093, ADR-0094, ADR-0095, ADR-0096,
ADR-0097, ADR-0098, and ADR-0099). It performs no network call, file read, or
credential access and adds no gate, verdict, CLI surface, or authority.

## Context

ADR-0094 landed the consumer-side comparison of an externally resolved
`axiom.external-anchor.v1` record against the capsule manifest, but nothing
declared which external facts a caller must resolve or how a missing or
malformed resolution result should be classified. Without that contract, each
caller could invent its own endpoint list, retry budget, or offline behavior.

## Decision

1. Add the `ProvenanceAnchorResolverContract` type,
   `ProvenanceAnchorResolverEndpoints`, and the exported const
   `ProvenanceAnchorResolverContractV1` to the existing closure member
   `src/verification/cert_export.nim`, fixing schema
   `axiom.anchor-resolver-contract.v1`, resolved schema
   `axiom.external-anchor.v1`, the seven required endpoints (`github.run`,
   `github.run.attempt`, `github.referencedWorkflows`, `github.artifact`,
   `github.job.mintPrepare`, `github.job.mintPublish`, `git.mergeIdentity`),
   caller-side-only resolution, no offline acceptance, and a maximum of two
   attempts.
2. Add `provenanceAnchorResolutionProblem(contract, resolvedAnchor)` returning
   `resolver-contract-invalid`, `anchor-unavailable`, `anchor-invalid:
   <reason>`, or the empty string for a valid contract and anchor. The
   classifier does not decide authenticity; `provenanceAnchorAxisObservation`
   remains the only axis projection.
3. To stay within the verification layer exported-function ceiling of 40,
   keep the exported contract as a const so the module stays within the 40
   exported-function ceiling without changing existing exports.
4. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with the
   contract row assertions and valid, unavailable, invalid, and malformed
   contract controls.

## Consequences

- Callers (GitHub API client or pinned policy store) have one declared
  endpoint set and retry bound to consult when producing resolved anchor
  records.
- No network resolution is implemented here; an offline consumer still gets
  `UNKNOWN` from the axis projection, and the actual GitHub client remains a
  follow-up slice above an explicit policy decision about credentials and
  endpoints.
- Replay observation producer lanes, the ticket-shaped cross-function witness
  adapter, and full Rust lane binding remain follow-up slices.
