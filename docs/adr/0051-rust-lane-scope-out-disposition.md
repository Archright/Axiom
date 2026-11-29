# ADR-0051: Rust-lane capability gaps are v1 scope-out, not agent-fixable defects (#224, #226, #228, #492, #494)

## Status

**Accepted — record the scope-out disposition (2026-11-30).**

- **Authority**: the repository's sole Architect (`wintrover`, sole member of
  `@Archright/architect`) authorized this disposition in the session of 2026-11-30
  as part of the "close the neglected open issues" work order. This record does not
  claim a signature, a second reviewer, or a committee (AGENTS.md §0.9
  honest-executor; recording precedent `docs/evidence/breakglass_trust_surface_landing_2026-11-19.md:21`).
- **What this decision does**: it records that five open Rust-lane issues describe
  limits already bound by the declared Rust scope (`docs/spec/rust_certified_subset.md`),
  so their disposition is **scope-out** and their resolution path is a product-contract
  amendment (AGENTS.md §0.12), not an agent-owned bug fix.
- **What this decision does NOT do**:

  1. It does not implement, widen, or remove any subset row. `docs/spec/rust_certified_subset.md`
     §1 stays the scope SSOT; this ADR only adds the §1.5 reverse-link table.
  2. It does not assert that the gaps are permanently impossible — every one is a
     representable future extension (see below). It states they are out of the *v1*
     contract.
  3. It does not touch any trust-surface, closure, or pin. This change adds one ADR
     file (PRODUCT lane under `docs/adr/**`, allowlisted by `RotationAdrGlob`) and one
     documentation section. No required check, ruleset, or workflow changes.

## 1. Query

Are the five open Rust-lane issues (#224, #226, #228, #492, #494) defects the agent
may fix directly, or limits already declared by the v1 product contract?

## 2. Facts

The v1 product contract scopes Rust support to the **declared certified subset**, and
explicitly excludes "broad AI-code verification guarantee" and "whole-crate"
completeness from the v1 promise (`docs/spec/productization_contract.md` §1;
`docs/spec/rust_certified_subset.md`). AGENTS.md §0.12 makes the contract precede the
implementation: a capability beyond the committed contract is a **contract amendment**,
not opportunistic work ("no opportunistic refactoring", AGENTS.md §2.2).

| Issue | Actual limitation | Bounding clause |
|---|---|---|
| #224 | Trust-boundary rows are `exists:false` (recorded, not trusted); the Rust→IR refinement is a declared trust assumption | `rust_certified_subset.md` §2 status update; `src/core/trusted/trust_boundary.nim:73-90` |
| #226 | No batch mode; `--target` = exactly one; multi-candidate cannot carry §6c identity | §2 scope lock (`vks_rust`); `productization_contract.md:317` |
| #228 | Narrow declared-subset coverage of a real crate (1/2,134); the closed subset is the scope | §1 subset table; §3 `semanticCaveats` |
| #492 | Inter-declaration propositions are unrepresentable in the closed per-symbol spec grammar | §1/§2 (one target ↔ one spec) |
| #494 | Non-default-feature symbols are outside the pinned extraction set → `NotFound or Ambiguous` | §2 extraction set is fixed |

None of these is a mid-run surprise or a regression: each is the *designed* boundary
of v1, and each fails closed and observably (a distinct rejection/limit reason).

## 3. Decision

1. **Disposition = scope-out (v1).** The five issues close as `not planned` against
   the v1 contract, with the reverse link recorded in `rust_certified_subset.md` §1.5.
   Closing them is honest because the limit is declared and the issue is answered by
   the scope declaration — not because the gap was fixed.
2. **Resolution path = contract amendment.** Widening any of the five (batch/whole-crate
   mode, inter-declaration propositions, extraction-feature selection, trust-boundary
   promotion) requires a written amendment to `productization_contract.md` /
   `rust_certified_subset.md` first, then implementation. That sequence is §0.12's.
3. **Reverse link is mandatory.** The §1.5 table names all five issue numbers so the
   in-tree SSOT is traceable from the GitHub issue and back (AGENTS.md §5 SSOT
   discipline). A future reader must be able to go from "issue #492" to the clause that
   bounds it without leaving the repository.

## 4. Consequences

- The five issues no longer sit open as if they were unattended agent work.
- Any of the five can be reopened as a *contract-amendment* work item; the reopening
  condition is a committed amendment, not a passing mention.
- The declared-scope document gains one reverse-link section; no code path changes.
