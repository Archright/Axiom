# ADR-0094: Provenance authenticity axis projection from an external anchor

## Status

**Accepted - 2026-12-22.** Implements the pure consumer-side
`provenanceAuthenticity` axis projection for #1174 (evidence capsule contract
sections 2.3, 5.1, and 5.2; observation envelope contract section 5.2,
following ADR-0082, ADR-0086, ADR-0087, ADR-0088, ADR-0089, ADR-0092, and
ADR-0093). It adds no network call, gate, verdict, CLI surface, or authority,
and changes no existing certificate, observation, or capsule wire.

## Context

The capsule contract defines `provenanceAuthenticity` as PASS only when the
capsule is bound to an external trusted GitHub admission run/artifact
identity, and fail-closed as UNKNOWN when the anchor is missing or expired and
FAIL when it resolves but differs. No helper compared an externally resolved
anchor record against the capsule manifest, claim `anchorRef`, mint jobs,
workflow pins, or merge identity.

## Decision

1. Add `provenanceAnchorProblem(anchor)` to
   `src/verification/cert_export.nim` validating the caller-supplied
   `axiom.external-anchor.v1` record shape: exact fields `repository{id,
   fullName}`, `run{id, attempt, path, headSha, referencedWorkflows[{path,
   sha}]}`, `artifact{id, digest, expired}`, `mergeIdentity{sha, parent1,
   parent2, tree}`, and `jobs{mintPrepare, mintPublish}`.
2. Add `provenanceAnchorAxisObservation(manifest, resolvedAnchor, anchorClaim =
   nil, expectedMintWorkflow = nil)` returning `{status, evidence}`. A passing
   result (`anchor-verified`, `mint-jobs-success`, `merge-identity-bound`) requires a
   valid manifest and anchor, a non-expired artifact, successful mint jobs,
   matching repository and subject commit/tree, a merge identity bound to the
   run head and subject tree, the optional expected mint workflow `{path, sha}`
   in `referencedWorkflows`, and (when supplied) a valid `anchorClaim` equal on
   every identity-bearing field. Missing/invalid/expired evidence is UNKNOWN;
   contradictions are FAIL. The helper performs no network resolution and a
   signature by itself never yields a passing verdict.
3. Keep the helpers in the existing closure member
   `src/verification/cert_export.nim` and extend the allowlisted
   `tests/unit/test_cert_writer_v3.nim` with coverage for the passing, missing, malformed,
   expired, job, repository, commit, tree, merge, workflow-pin, superset
   workflow, claim, and manifest controls. Five internal-only helpers in that
   module lose their export marker so the exported surface stays within the
   verification layer limit.

## Consequences

- A capsule can be assessed for `provenanceAuthenticity` against an externally
  resolved anchor with deterministic evidence tokens and fail-closed behavior.
- The helper still depends on the caller to resolve GitHub or a pinned policy;
  offline verification reports UNKNOWN rather than a passing status.
- Existing certificate, observation, and capsule wires, digests, and gates are
  unchanged; no producer emits anchor records yet.
- Ticket-shaped cross-function witness/replay adapter, Lean/solver/replay
  observation producers, and full Rust lane binding remain follow-up slices.
