# ADR-0065: Claim-form typed IR capability reasons

## Status

**Accepted - 2026-12-20.** Implements the specific-reason-code intake slice for
#1172 without adopting or verifying claim-form input.

## Context

All claim-form propositions currently receive the generic `UNSUPPORTED_LOGIC`
capability seed, including a claim expressed in the canonical `IRExpr` syntax
already used by explicit typed overlays (ADR-0061). That conceals whether the
logic is unknown, the expression is malformed, the theory is unsupported, or
the dispatch lane is simply unequipped.

## Decision

1. Recognize `logic = "axiom-ir-v1"` as the canonical serialized `IRExpr`
   syntax for claim-form capability classification only. Use the existing
   `parseIRExpr`, `recomputeTyp`, and `serializeIRExpr` functions.
2. Emit machine-readable `UNSUPPORTED_QUANTIFIER`,
   `UNSUPPORTED_CLAIM_OPERATOR`, `MALFORMED_CLAIM_IR`, `CLAIM_NOT_BOOLEAN`,
   `NONCANONICAL_CLAIM_IR`, or `CLAIM_LANE_NOT_EQUIPPED` as appropriate.
   Unknown logic names retain `UNSUPPORTED_LOGIC`.
3. Every claim-form proposition stays `INCAPABLE`, `attempted=false`, with no
   overlay and no implicit `soExplicit` adoption. Lane-form behavior is
   unchanged.

## Consequences

- A caller can distinguish the exact supported/unsupported boundary without
  interpreting a generic error string.
- This is not a relational/multi-target claim lane, a proof, a witness, or a
  certificate. Those remain separate work under #1172 and #1174.
