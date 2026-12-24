# ADR-0118: Structured relation claim IR v2 (`axiom-claim-ir-v2`)

## Status

**Accepted - 2026-12-24.** Adds a claim-form structured claim IR v2 for
relational and cross-function properties (#1172): multi-target schemas,
non-recursive BV64/BOOL function definitions lowered to SMT-LIB2 `define-fun`
macros, pre/post clauses with an optional concrete fixture, deterministic
solver evaluation through the single claim authority, and a deterministic claim
output retaining claim id, spec digest, subject commit, and adoption
provenance. It adds no new verdict value, gate, required check, or authority.

## Context

`ax prove --proposals` accepted claim-form propositions but kept them
`INCAPABLE` in v1 (`axiom-ir-v1`, `axiom-claim-ir-v1`). The ticket case
(#1163) needs claims that relate several symbols and integer-width behavior
(for example a truncating signing input versus the declared width law, or an
admission relation over request key, ticket bytes, and admission state). The
existing lane catalog is single-target and subject-pinned; claim-form has no
accepted relational input form.

## Decision

1. Add `logic = "axiom-claim-ir-v2"` to `src/cli/proposition_intake.nim` as a
   new closed JSON schema (`version`, `targets`, `functions`, `pre`, `post`,
   `fixture`) without changing v1 classification. Multiple unique targets are
   allowed; targets are opaque labels and the proposition's scalar `target`
   must appear in `targets`.
2. Classify clauses and function bodies deterministically with specific
   machine-readable reason codes added to `PropositionCapabilityReason`:
   `UNSUPPORTED_CLAIM_SORT`, `UNSUPPORTED_CLAIM_FUNCTION`, and
   `CLAIM_TYPE_MISMATCH`, alongside the existing `MALFORMED_CLAIM_IR`,
   `UNSUPPORTED_QUANTIFIER`, `UNSUPPORTED_CLAIM_OPERATOR`,
   `NONCANONICAL_CLAIM_IR`, `CLAIM_NOT_BOOLEAN`,
   `UNSUPPORTED_CLAIM_VERSION`, and `UNSUPPORTED_TARGET_MISMATCH`.
   Non-recursive functions over `BV64`/`BOOL` parse as canonical `IRExpr`
   bodies with typed parameters and call arity/type checks; cycles and unknown
   calls map to `UNSUPPORTED_CLAIM_FUNCTION`.
3. Build one deterministic QF_BV SMT-LIB2 script from the existing
   `ir_to_smt` emitter: `(set-logic QF_BV)`, the pinned deterministic
   `:rlimit`, `declare-fun` for every free variable, `define-fun` for every
   function in dependency order, assertions for `pre` and `fixture`, the
   negated post conjunction, and `(check-sat)`. Evaluate the script only
   through `verification/solver_adapter.solve`.
4. Derive the claim through `deriveClaim` (the single claim authority):
   `sat` maps to `psCounterexample` (`clDisproved`), `unsat` maps to `psUnsat`
   (`clProved`), and every other solver state maps to `psUnknown` (`clUnknown`)
   with a specific `claimReason` (`CLAIM_SOLVER_UNKNOWN`,
   `CLAIM_SOLVER_TIMEOUT`, `CLAIM_SOLVER_RESOURCE_LIMIT`,
   `CLAIM_SOLVER_PARSE_ERROR`, `CLAIM_SOLVER_UNAVAILABLE`). A missing solver
   is fail-closed UNKNOWN; unsupported constructs remain `INCAPABLE` seeds and
   never reach a verdict.
5. Persist a deterministic `claim-output-v1` record per admitted v2 claim at
   the state/report root under `claimOutputs`: `claimId`, `specDigest`
   (`SpecificationArtifact.specIdentity` over canonical pre/post/functions/
   fixture with a role-aware typed-claim digest, origin `soCanonicalDerived`,
   ruleId `axiom-claim-ir-v2`, ruleVersion `v2`), `subjectCommit`,
   `subjectRepository`, explicit `adoptionProvenance` (not adopted:
   claim-form is never a proposition adoption path), `claimOutcome`,
   `solverStatus`, `claimReason`, `modelComplete`, sorted model bindings,
   `smtScript` and its digest, and `claimCertificate` (the `VerifiedClaim` v2
   projection plus `claimId`). No timing or path field enters the record.
6. Thread the claim outputs to the engine: `PropositionIntake.claimOutputs`
   carries them, `axiom_engine.renderPersist` accepts an optional
   `claimOutputs` node (appended with a default so existing positional callers
   are unchanged), and `appendDisplayAndPersist` persists it at the report and
   state root. The display rollup projects a v2 claim as `CAPABLE`,
   `attempted=true`, with `verdict` `DISPROVED` only when `claimOutcome` is
   `clDisproved` and `modelComplete` is true (`claimPropositionVerdictOf` in
   `src/cli/verdict_display.nim`); every other state stays `UNKNOWN` in the
   closed three-value verdict set.
7. Document the schema, supported/unsupported logic classes, and
   machine-readable reason codes in `docs/spec/byo_agent_proposition_contract.md`
   section 14.2.

## Consequences

- A ticket-shaped two-symbol integer-width claim and a relational claim over
  request key, ticket bytes, and admission state are admitted and evaluated
  through the same claim IR path; a disproved claim yields a
  machine-checkable model and the derived `clDisproved` claim identity, while
  a claim proved under its precondition yields `clProved`.
- A known-good control and a seeded negative control use the same path; claim
  output is byte-identical across clean reruns and retains claim id, spec
  digest, subject commit, and adoption provenance.
- Existing lane-form proposals and the `axiom-ir-v1` / `axiom-claim-ir-v1`
  classification remain unchanged.
- The Rust claim fixture uses the same language-neutral schema, verdict
  derivation, and certificate projection with no language-specific branch in
  the claim path. Solver-only `clProved` is not a Lean-kernel positive proof;
  the display rollup stays fail-closed `UNKNOWN` and no proposition authority
  is created.
- Non-goals remain full Nim semantics, arbitrary FFI/concurrency/macros,
  natural-language parsing, replacing the lane catalog, and automatic
  adoption or authority assignment.
