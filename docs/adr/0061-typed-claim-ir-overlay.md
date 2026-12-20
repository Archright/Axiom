# ADR-0061: Typed claim IR overlay ingestion

## Status

**Accepted - 2026-12-19.** Implements the T2 typed-claim foundation for #1172
without breaking legacy string overlays.

## Context

`SpecificationArtifact.canonicalSpecIR` is a sequence of untyped strings.
`explicitSpecFromOverlay` checked only non-empty strings, so a claim had no
machine-checked expression identity and `rawPreConditions`/`rawPostConditions`
stayed empty on the explicit-overlay path. `replayWitnessValid` now binds the
replay predicate to the adopted canonical clause, but a free-form string has no
typed semantics to lower.

## Decision

1. An overlay may carry `typedClaims`: an array of objects with `role`
   (`"pre"` or `"post"`) and `ir` (one canonical `serializeIRExpr` string).
2. `explicitSpecFromOverlay` parses each `ir` with the existing `parseIRExpr`
   under complete-consumption validation (no trailing tokens), calls
   `recomputeTyp`, requires a Bool-typed condition, requires canonical
   serialization equality, and rejects `boUnsupported`. Quantifier syntax is
   rejected explicitly because `axiom_ir` has no quantifier node.
3. Parsed expressions populate `rawPreConditions` and `rawPostConditions`;
   `canonicalSpecIR` is their serialized list. When both `typedClaims` and
   `canonicalSpecIR` are present they must match exactly (single source).
4. `SpecificationArtifact.typedClaimRoleDigest` is the SHA-256 of the sorted
   `role:canonical` lines and is appended to the `specIdentity` preimage only
   when non-empty. Legacy overlays keep byte-identical identities.
5. Typed claims are still adopted only through the explicit `soExplicit`
   overlay path; claim-form propositions remain intake capabilities until a
   contract amendment admits them.

## Consequences

- New overlays can state preconditions and postconditions as typed IRExpr with
  a machine-checked identity that distinguishes pre from post.
- Existing untyped overlays and pinned SpecIDs are unchanged.
- Unsupported or malformed typed claims fail closed at overlay load.
