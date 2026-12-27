# ADR-0125: Language-independent semantic contract layer with independent Nim and Lean implementations

## Status

**Accepted - 2026-12-27.** Establishes the semantic contract model and its
boundaries for Axiom's certified semantics (issue #1579). It adds no verdict,
gate, proof authority, certificate shape, or lane, and it does not expand the
certified Rust subset.

## Context

Axiom implements semantic transformations and primitive operations across
several components. As the certified subset expands, individual capabilities
accumulate as separately implemented special cases in the Nim executable
lowering and in the Lean reference extractor. The IEEE-754 binary64 (f64)
work under #984 is the concrete example: the Nim leg
(`src/verification/rust_extraction_agreement.nim`) and the independent Lean
leg (`proofs/IR/RustReferenceExtractor.lean`) each encode the same bit-level
semantic fragments (sign-bit tests, zero tests, sign clear/set, token
stepping) inline in several operations.

Three responsibilities must stay distinct:

- **Rust / rustc** is the authority for the semantics of the Rust subject
  (ADR-0030). Axiom consumes compiler-derived representations and does not
  reimplement Rust language semantics.
- **Nim** is the operational extraction and verification implementation.
- **Lean 4** is the independently written reference extraction and proof
  semantics; the Lean kernel is the sole proof-acceptance authority.

INV-4 depends on the structural independence of the Nim and Lean
implementations. Generating both from one source or one generator would
invalidate their independence as differential evidence. At the same time both
implementations must agree on the mathematical meaning of every admitted
operation.

## Decision

### 1. Normative semantic contracts

Each admitted semantic operation has one language-independent normative
contract. A contract records:

- a stable semantic operation identifier (the operation name used by the
  closed spec grammar, for example `f64.is_finite`, `f64.abs`,
  `f64.next_up`);
- input and output domains and types (for the f64 slice: width-64 unsigned
  bit-pattern tokens in `[0, 2^64-1]`, booleans, and the exact IEEE-754
  encoding split of sign bit 63, exponent bits 62..52, fraction bits 51..0);
- the mathematical denotation over that domain;
- preconditions and domain restrictions (the width-64 range precondition, the
  closed spec grammar sort rules);
- defined edge cases and exceptional values (`+0.0` / `-0.0`, subnormals,
  infinities, quiet and signaling NaNs with either sign);
- explicitly unsupported behavior (arithmetic, rounding, numeric conversion
  not separately admitted, any form outside the closed grammar);
- semantic versioning and evidence identity requirements (section 5).

The contracts are normative prose and tables in this ADR and in the spec
documents they reference. They define what an admitted operation means,
independently of its implementation language. They are not a code generator
and no tooling derives either implementation from them.

### 2. Normative definition versus executable implementation

The normative definition is the contract text. The executable implementations
are two independent realizations of it:

- the Nim leg provides executable semantic lowering and derivation; it reuses
  common primitives instead of re-encoding equivalent logic per operation, and
  preserves the existing Canonical IR and Wire contracts;
- the Lean leg provides an independently written reference semantics; it
  reconstructs the same mathematical meaning from the contract denotation
  without deriving its implementation from Nim source or a shared generator,
  and supports kernel-checked reasoning over the admitted semantics.

A disagreement between an implementation and the contract is resolved by
changing the implementation, never by redefining the contract to match the
code. A disagreement between the two implementations fails the differential
visibly (`eaMismatch` / `eaReferenceError`) and is never normalized into
agreement.

### 3. Existing semantic implementation inventory (f64 slice, issue #984)

The inventory covers the admitted f64 operations and the overlapping primitive
definitions that predate this slice. Each entry names the Nim leg function and
the Lean leg function, and the shared contract fragments the operation reuses.

- The finiteness predicate `is_finite` is implemented by the Nim function
  `rustF64IsFinitePredicate` and the Lean function `f64IsFinitePredicate`; it
  reuses the sign-bit-set fragment.
- The NaN predicate `is_nan` is implemented by the Nim function
  `rustF64IsNanPredicate` and the Lean function `f64IsNanPredicate`; it reuses
  the sign-bit-clear fragment.
- The infinity predicate `is_infinite` is implemented by the Nim function
  `rustF64IsInfinitePredicate` and the Lean function `f64IsInfinitePredicate`;
  it is operation-specific and reuses no shared fragment.
- The negative-sign predicate `is_sign_negative` is implemented by the Nim
  function `rustF64IsSignNegativePredicate` and the Lean function
  `f64IsSignNegativePredicate`; it reuses the sign-bit-set fragment.
- The positive-sign predicate `is_sign_positive` is implemented by the Nim
  function `rustF64IsSignPositivePredicate` and the Lean function
  `f64IsSignPositivePredicate`; it reuses the sign-bit-clear fragment.
- The subnormal predicate `is_subnormal` is implemented by the Nim function
  `rustF64IsSubnormalPredicate` and the Lean function
  `f64IsSubnormalPredicate`; it reuses the sign-bit-set fragment.
- The normal predicate `is_normal` is implemented by the Nim function
  `rustF64IsNormalPredicate` and the Lean function `f64IsNormalPredicate`; it
  reuses the sign-bit-set fragment and the finiteness predicate.
- The absolute value operation `abs` is implemented by the Nim function
  `rustF64AbsExpr` and the Lean function `f64AbsExpr`; it reuses the
  clear-sign fragment.
- The copy-sign operation `copysign` is implemented by the Nim function
  `rustF64CopySignExpr` and the Lean function `f64CopySignExpr`; it reuses the
  sign-bit-clear, clear-sign and set-sign fragments.
- The signum operation `signum` is implemented by the Nim function
  `rustF64SignumExpr` and the Lean function `f64SignumExpr`; it reuses the NaN
  predicate and the copy-sign operation.
- The negation operation `neg` is implemented by the Nim function
  `rustF64NegExpr` and the Lean function `f64NegExpr`; it reuses the
  sign-bit-clear, clear-sign and set-sign fragments.
- The equality predicate `eq` is implemented by the Nim function
  `rustF64EqPredicate` and the Lean function `f64EqPredicate`; it reuses the
  zero fragment and the NaN predicate.
- The less-than predicate `lt` is implemented by the Nim function
  `rustF64LtPredicate` and the Lean function `f64LtPredicate`; it reuses the
  sign-bit-clear, sign-bit-set, zero and NaN fragments.
- The less-or-equal predicate `le` is implemented by the Nim function
  `rustF64LePredicate` and the Lean function `f64LePredicate`; it reuses the
  less-than predicate and the equality predicate.
- The maximum operation `max` is implemented by the Nim function
  `rustF64MaxExpr` and the Lean function `f64MaxExpr`; it reuses the NaN
  predicate and the less-than predicate.
- The minimum operation `min` is implemented by the Nim function
  `rustF64MinExpr` and the Lean function `f64MinExpr`; it reuses the NaN
  predicate and the less-than predicate.
- The clamp operation `clamp` is implemented by the Nim function
  `rustF64ClampExpr` and the Lean function `f64ClampExpr`; it reuses the
  less-than predicate.
- The next-up operation `next_up` is implemented by the Nim function
  `rustF64NextUpExpr` and the Lean function `f64NextUpExpr`; it reuses the NaN
  predicate, the sign-bit-clear fragment, the zero fragment and both token step
  fragments.
- The next-down operation `next_down` is implemented by the Nim function
  `rustF64NextDownExpr` and the Lean function `f64NextDownExpr`; it reuses the
  NaN predicate, the sign-bit-clear fragment, the zero fragment and both token
  step fragments.

Before this slice the overlapping primitives were encoded inline in every
operation that needed them. The duplicated definitions were:

- the sign-bit clear test `x < 0x8000000000000000` appeared inline in
  `is_finite`, `is_nan`, `is_sign_negative`, `is_sign_positive`,
  `is_subnormal`, `abs`, `copysign` (magnitude and sign operand), `neg`,
  `is_normal`, `eq` (both operands), `lt` (both operands), `next_up` and
  `next_down` (12 distinct inline nodes in the Nim leg);
- the sign-bit set test `not (x < 0x8000000000000000)` appeared inline in
  `is_finite`, `is_sign_negative`, `is_subnormal` and `is_normal`
  (4 sites);
- the zero test covering `{+0.0, -0.0}` appeared inline in `eq` (both
  operands), `lt` (both operands), `next_up` and `next_down` (6 sites);
- the clear-sign conditional appeared inline in `abs`, `copysign` and `neg`
  (3 sites);
- the subtraction-only set-sign conditional appeared inline in `copysign`
  and `neg` (2 sites);
- the subtraction-only `+1` token step appeared inline in `next_up` and
  `next_down` (2 sites);
- the `-1` token step appeared inline in `next_up` and `next_down`
  (2 sites);
- the constants `0x7FF0000000000000`, `0x8000000000000000`, `0xFFF0000000000000`,
  `0x7FF0000000000001`, `0xFFF0000000000001`, `0x8000000000000001`,
  `0x0010000000000000`, `0x8010000000000000` and `0xFFFFFFFFFFFFFFFF` were
  re-declared as local constants in several operation bodies (`0x8000000000000000`
  and `0xFFFFFFFFFFFFFFFF` each as a local `maxU64Bits`-style constant in
  `copysign`, `neg`, `next_up` and `next_down`).

Operations whose semantics are genuinely operation-specific and not shared
are `is_infinite` (two single-point intervals), the NaN classification
intervals, the `max` / `min` NaN tie rules, and the `clamp` branch order; they
consume the shared fragments but add no new primitive of their own.

### 4. Minimal f64 vertical slice: reusable contract fragments

This slice refactors seven contract fragments into reusable primitives in
both legs. The fragments are the contract-level meaning; each leg implements
them independently over the width-64 bit-pattern token.

- The SIGN_BIT_CLEAR fragment is true iff the token satisfies `x < 2^63`; the
  Nim primitive is `rustF64SignBitClearExpr` and the Lean primitive is
  `f64SignBitClear`.
- The SIGN_BIT_SET fragment is the logical negation of the sign-bit-clear
  test; the Nim primitive is `rustF64SignBitSetExpr` and the Lean primitive is
  `f64SignBitSet`.
- The IS_ZERO fragment is true iff the token is below one or (the sign bit is
  set and the token is below `2^63 + 1`); the Nim primitive is
  `rustF64IsZeroExpr` and the Lean primitive is `f64IsZero`.
- The CLEAR_SIGN fragment yields the token itself when the sign bit is clear
  and otherwise subtracts `2^63`; the Nim primitive is `rustF64ClearSignExpr`
  and the Lean primitive is `f64ClearSign`.
- The SET_SIGN fragment yields the token itself when the sign bit is set and
  otherwise computes `MAX - ((MAX - x) - 2^63)` with `MAX = 2^64 - 1`,
  subtraction only; the Nim primitive is `rustF64SetSignExpr` and the Lean
  primitive is `f64SetSign`.
- The STEP_PLUS_ONE fragment advances the token by one using subtraction only
  as `MAX - ((MAX - x) - 1)`; the Nim primitive is `rustF64StepPlusOneExpr`
  and the Lean primitive is `f64StepPlusOne`.
- The STEP_MINUS_ONE fragment decrements the token by one as `x - 1`; the Nim
  primitive is `rustF64StepMinusOneExpr` and the Lean primitive is
  `f64StepMinusOne`.

The refactor is meaning-preserving by construction: every operation emits the
same IR expression tree it emitted before the slice, so the Canonical IR
digest, the Wire encoding, the rendered Lean obligation, and every existing
kernel proof are byte-identical. The 19 operation digests are pinned in
`tests/unit/test_rust_f64_is_finite.nim` and must not move.

### 5. Independence (INV-4) and Rust compiler authority (ADR-0030)

- No shared executable code and no shared generator exist between the Nim and
  Lean legs. Each primitive is hand-written in its own language from the
  contract table above; neither leg is copy-derived from the other's source.
- The existing differential boundary is unchanged: `runRustExtractionAgreement`
  runs both legs on the same canonical subject and reports `eaAgree` only on
  byte-equal IR digests, otherwise `eaMismatch` or `eaReferenceError`.
- Rust compiler authority (ADR-0030) is unchanged. Rust is not a third
  implementation of the semantic library; rustc remains the authority for
  Rust subject semantics within the declared scope, and measured compiler
  behavior is not presented as an independent semantic proof.
- Lean kernel acceptance remains the sole proof-acceptance authority;
  positive and negative semantic controls are checked against the real kernel.

### 6. Evidence identity binding and versioning

The evaluation implementation identity
(`evaluationImplementationDigest` in `src/verification/obligation/identity.nim`)
is the evidence-facing identity of the code that gives a subject its verified
semantics. This ADR extends `EvaluationImplementationDigests` with the two
semantic-contract legs:

- `rustExtractionAgreement` - content digest of
  `src/verification/rust_extraction_agreement.nim` (Nim semantic lowering);
- `rustReferenceExtractorLean` - content digest of
  `proofs/IR/RustReferenceExtractor.lean` (Lean reference semantics).

The preimage version tag moves from `evaluation-implementation-v1` to
`evaluation-implementation-v2` because the preimage shape changed. Every
field is a measured sha256 hex digest or the empty string; an unmeasured or
missing file contributes the empty string and can never equal a measured one.
Because the digest is folded into the bound bundle fingerprint
(`computeSemanticBundleFingerprintBound`, `computeBundleDigest`, and the
canonical toolchain capture), any edit to either semantic implementation
changes the execution identity and prevents stale evidence produced under the
old semantics from being reused. A semantic contract change that alters an
operation's meaning requires a new version of the affected contract entry and
new evidence; a meaning-preserving refactor changes the identity as well, so
evidence is re-issued rather than silently carried over.

### 7. Unsupported behavior stays fail-closed

No new operation, spec grammar form, wire tag, or arithmetic is admitted by
this slice. Unsupported spec forms continue to fail closed in
`parseClosedSpecPost` and in the extraction, and no existing assurance claim
is strengthened: the slice claims only that the seven fragments are shared
reusable primitives in both legs with unchanged denotation.

## Consequences

- Adding a new admitted operation that needs an existing fragment consumes the
  shared primitive instead of re-encoding the logic, in both legs.
- The two legs remain structurally independent; agreement stays meaningful
  differential evidence.
- Semantic implementation edits rotate the evaluation implementation identity;
  cached evidence produced before the edit no longer binds.
- The contract tables in this ADR are the normative reference for future f64
  capability work; extending them is a contract change, not a refactor.
- No verdict, gate, certificate, or authority changes.

## Non-goals

- Sharing executable code between Nim and Lean.
- Generating the Lean reference implementation from Nim or vice versa.
- Reimplementing rustc type inference, borrow checking, const evaluation, or
  other Rust language semantics.
- Introducing a universal semantic framework before reusable primitives are
  identified.
- Implementing full IEEE-754 arithmetic or rounding in this change.
- Expanding the certified subset without separate capability evidence.

## References

- Issue #1579 - language-independent semantic contract layer.
- Issue #984 - IEEE-754 f64 semantics.
- `docs/adr/0030-rust-subject-semantic-authority.md` - Rust subject semantic
  authority.
- `docs/spec/obligation_semantics.md` - obligation identity and evaluation
  implementation binding.
- `docs/spec/workunit_fingerprint_cas_contract.md` - work unit fingerprint
  composition.
- `docs/spec/rust_certified_subset.md` - Rust certified subset declaration.
- `src/verification/rust_extraction_agreement.nim` - Nim semantic lowering
  and the INV-4 differential driver.
- `proofs/IR/RustReferenceExtractor.lean` - independent Lean reference
  extractor.
