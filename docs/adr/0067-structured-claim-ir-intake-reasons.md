# ADR-0067: Structured claim IR intake reason codes

## Status

**Accepted - 2026-12-20.** Extends ADR-0065 with the structured
`axiom-claim-ir-v1` claim-form schema and its specific incapable reasons.

## Context

`axiom-ir-v1` accepts a single canonical `IRExpr` string. A ticket-shaped
relational or multi-target claim needs an explicit target list and separate
pre/post clause arrays. Without a structured schema, such a claim receives the
generic `UNSUPPORTED_LOGIC` reason and cannot distinguish target-cardinality or
version boundaries.

## Decision

1. Recognize `logic = "axiom-claim-ir-v1"` with a closed JSON object schema:
   `version = 1`, a non-empty unique `targets` array, and optional `pre`/`post`
   arrays of canonical Bool `IRExpr` strings (at least one clause required).
2. Classify version, multi-target, target-mismatch, and each typed clause
   failure with specific machine-readable reasons. Unknown keys and malformed
   shapes map to `MALFORMED_CLAIM_IR`.
3. Keep every claim-form proposition `INCAPABLE` with no overlay, adoption, or
   verification; a schema-valid claim returns `CLAIM_LANE_NOT_EQUIPPED`.

## Consequences

- The ticket-shaped two-target claim now fails closed with
  `UNSUPPORTED_MULTI_TARGET` instead of generic `UNSUPPORTED_LOGIC`.
- This ADR does not implement relational lowering, SMT encoding, witness
  replay, or a certificate for claim-form input.
