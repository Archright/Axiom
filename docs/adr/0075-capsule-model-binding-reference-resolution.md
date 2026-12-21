# ADR-0075: Evidence capsule modelBinding reference resolution

## Status

**Accepted - 2026-12-21.** Implements the `modelBinding` reference rule from
`docs/spec/evidence_capsule_contract.md` section 3.3 for #1174.

## Context

The capsule contract allows a claim-level `modelBinding` to be either the full
binding object or the reference object `{"modelBindingDigest": "sha256:..."}`
that resolves to the manifest-level `modelBinding`. The manifest digest wire
(ADR-0069) validates the shape and recompute of both forms, and the claim
assessment projection (ADR-0072) requires a complete `modelBinding` for
`adopted_model` and `replay_observation` claims, but no code resolved a
reference against the manifest-level binding. A reference was therefore
treated as complete without checking that it resolves.

## Decision

1. Add a pure `capsuleResolveModelBinding(claimBinding, manifestBinding)`
   helper to `src/verification/cert_export.nim`. It returns a resolved full
   binding, `unresolvable` (null/malformed claim binding, or a reference whose
   manifest-level binding is null, not a full object, or does not recompute),
   or `mismatch` (reference digest differs from the recomputed manifest-level
   binding digest).
2. Add an optional `manifestBinding` parameter (default `nil`) to
   `capsuleClaimAssessment`. For `adopted_model` and `replay_observation`
   claims, a reference mismatch projects claim status `FAIL` and an
   unresolvable reference projects `UNKNOWN` (it cannot PASS). `direct_proof`
   behavior is unchanged: any non-null `modelBinding` stays a contradiction.
3. Do not add a CLI surface, verdict, gate, or authority. Observation
   production, capsule emission, and structural manifest validation are
   unchanged.

## Consequences

- The section 3.3 reference states are now computed and pinned by tests
  (`tests/unit/test_cert_writer_v3.nim`).
- Callers that omit the optional `manifestBinding` argument fail closed to
  `UNKNOWN` for a reference-only adopted-model or replay claim, never `PASS`.
- A full binding object remains self-contained; no new capsule input is
  required for claims that already carry the full binding.
