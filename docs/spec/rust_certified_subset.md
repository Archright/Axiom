# Rust Certified Subset — v1 scope declaration

- **Status**: binding scope declaration for the Rust subject workstream
  (`feat/rust-subject-v1`; §4 adds the `feat/rust-guard-obligation-attempts`
  NON-CERTIFYING guard-obligation attempts — a reporting discipline, not a scope
  extension; `chore/rust-lane-hardening-2026-10-19` adds the §3/§4 replay-confirmed
  observation class — evidence-precise `unknown` reasons, no verdict-space change;
  **v1.4** (`feat/rust-escape-slice`) adds the §1 bool-expression subset — `bool`
  parameters/returns, `Eq`/`Lt`/`And`/`Or`, the measured `Switch` collapse, Bool as
  the Int 0/1 embed `ite(prop,1,0)`, and `rust_ast_wire` version 3;
  **v1.5** (`feat/serde-json-stage2b-grammar`) adds the §1 enum-tag row — anonymous
  shared `&self` erased to an opaque `u64` tag, the measured `Deref`+`Field 0`+
  `Discriminant` read, non-negative integer `Switch` discriminants, and the measured
  `Borrowck`+`UndefinedBehavior` fallback totalized to the continuation;
  **v1.6** (`workstream/980-is-u64-ub-refinement`) refines that UB totalization at
  the bool boundary — a UB fallback with the bool `true` continuation totalizes to
  bool `false` — and folds `ite(c,false,false) → false`, adding no new grammar).
  Referenced as the Rust scope SSOT by
  `docs/spec/productization_contract.md:11,:15` (§1) and
  `docs/spec/provenance_contract_v3.md:164` (`subjectLanguage: "rust"`).
- **Authority**: rustc (ADR-0030 D1 — `docs/adr/0030-rust-subject-semantic-authority.md`).
  Axiom is a consumer; it does not reimplement Rust semantics.
- **Claim discipline**: this document declares a SCOPE. It is not a capability claim, and it
  does not assert Rust support beyond the rows below.

## 1. v1 subset

| Operation | v1 policy |
|---|---|
| opaque Ref/ADT handles (**v1.7** - issue #977) | ADMITTED through the signature gate as width-64 opaque handles: `Ref` with `Mut` mutability becomes `rtyRef` tagged `&mut <T>` (the referent type is required; `T` is a closed scalar/ADT tag); an `Adt` type payload becomes `rtyAdt` tagged with its structural nominal name (Ident path with recursive type arguments; builtin Tuple; lifetime/const generics and depth > 6 rejected). `Usize` scalars are admitted as width-64 unsigned on the pinned x86_64 target. Both opaque kinds map to the single Int token sort with a type-derived width-64 range precondition, admit only copy/move/return and identity equality (`==` and its complement `!=`) in specs, and reject constants, arithmetic, ordering, and cross-tag comparison; they carry NO dereference, field/payload, variant, mutation, or aliasing semantics. The v1.5 `Ref Shared -> u64` tag erasure stays unchanged. Measured: `serde_json::error::parse_line_col` passes signature admission and fails closed at the body `Ref` rvalue (its `Call`/`Loop`/String body remains #983/#985/#986); synthetic `Option<(usize, usize)>` and `&mut String` identities reach rendering. Detail below |
| typed shared references (**issue #977**) | ADMITTED: a `Ref` with `Shared` mutability whose referent type is present and decodable by the closed type-tag grammar becomes the opaque `rtyRef` handle tagged `&<T>` (the domain SSOT `rustRefTypeTag`; referent shapes scalar / ADT / nested reference only, every other referent fails closed). The anonymous null-referent `&self` shape keeps the legacy v1.5 u64 tag erasure byte-identical. The collapsed-tree equality rule and the closed spec grammar admit the typed handle compared against a scalar integer discriminant literal (the enum-tag read, literal only, never an integer variable) and two handles of the same kind and tag; every other non-scalar pairing fails closed. The value stays the opaque discriminant token, never an address; no dereference, payload, aliasing, mutation or borrow semantics. Detail below |
| signature-stage declared-spec decode attempt (**v1.93** - issue #977) | ADMITTED as an OUTCOME RECORD, never a proof attempt: when a declared target's LLBC signature preamble is admitted (signature shape, monomorphic generics, Structured body, locals, signature types: `LlbcToCanonicalResult.sigAdmitted`) but its BODY fails closed with `rceUnsupportedGrammar`, the lane runs the closed spec-post decoder (`parseClosedSpecPost`) against the admitted signature environment (parameter names/types plus `result` of the return type) and records the exact decode outcome in the target's `unknown` reason. The status stays `unknown`, no certificate is minted and no Lean obligation is rendered; the body rejection reason stays verbatim in the same reason. A function whose signature gate or identity failed never reaches this stage. Measured on serde_json v1.0.154: `serde_json::error::parse_line_col` records `signature admitted (1 param[s], return adt core::option::Option<(usize, usize)>)` and the decoder's named refusal of the prose sidecar post; synthetic fixture `tests/fixtures/rust/synth_parse_line_col.synthetic.json`. Detail below |
| feature-pair comparison outcome record (**v1.94** - issue #982) | ADMITTED as an OUTCOME RECORD, never a proof: the already landed Cargo feature dimension (`features` in the scope lock, `claim.cargoFeatures` in the section 6c v3 identity, and the marker-conditional `featureScopeContract: "cargofeatures-v1"` plus sorted `cargoFeatures` in the v3 certificate identity) is exercised as three feature-pair comparisons of serde_json v1.0.154. C3 (`serde_json::number::Number::is_f64`, default vs arbitrary_precision) verifies under default (exit 0, one feature-scoped certificate, `cargoFeatures: []`) and stays `unknown` under arbitrary_precision (exit 1, empty vault, signature-stage `Ref` refusal). C4 (`serde_json::de::Deserializer::f64_from_parts`, default vs float_roundtrip) and C8 (`serde_json::de::Deserializer::parse_any_number`, default vs arbitrary_precision) state their feature-pair predicates in prose and both configurations stay `unknown` at the named lifetime parameter refusal (exit 1, empty vault). Every pair is compared with `compareSkReports` (`axiom.skreport-comparison.v3`): `not_equal` on identity and structure and `equal` on reason, with both runtime witness outcomes recorded. This is not a proof of C3 / C4 / C8 and not a capability row; C4 formal semantics stay tracked by #984. Experiments: `experiments/serde-json-feature-pair-2026-12-28/`. Detail below |
| trait impl method admission, generic monomorphization, interprocedural calls (**v1.95** - issue #983) | ADMITTED: (a) a monomorphic Self-only trait impl method is addressable by the structured name `<owner>::<trait>::<method>` and extracts to a closed canonical (the measured `Marker::tag(&self) -> u8` returns 7; fixture `tests/fixtures/rust/axiom_generic_probe/`); (b) a generic function is admitted through Charon `--monomorphize` extraction: the measured `Instantiated` name-path element (`kind: Other`, empty params, a non-empty closed `skip_binder.types`) makes the instantiated decl addressable as `<module>::<fn>::<T1, T2>` (measured `axiom_generic_probe::id::<u8>`) and its canonical extracts with an empty generics table; the default non-monomorphized extraction of the generic fn keeps the named rejection `generic parameter 'types' outside the closed v1 grammar (monomorphic only)`; (c) a straight-line wrapper that calls a certified free inner function is admitted as the canonical `rrvCall` rvalue (additive wire tag `0x53`, callee key `<module>::<fn>` or `<module>::<fn>::<T>`, place arguments, return sort), lowered on both INV-4 legs to the uninterpreted `irCall` application, and verified compositionally: the renderer emits the callee contract theorem (private, folded Lean name) plus the wrapper theorem discharged by `exact <callee>_post <args> <hyps>` in the sixth closed template skeleton; the lane resolves the callee contract from the same prepared document's declared target. Exact rejection reasons for the rest are in the Detail below (non-final/repeated/combined `Instantiated`, non-`Other` kind, non-empty params or non-type skip_binder arguments, unsupported type argument, Call with non-empty generics, non-free callee, argument/return sort mismatch, missing or wrong callee contract, nested wrapper callee). Detail below |
| heap-handle shared references (**v1.83** - issue #986) | ADMITTED: the shared-reference handles of the builtin `str` (`&str`), `alloc::string::String`, `alloc::vec::Vec<...>`, `alloc::collections::btree::map::BTreeMap<...>` and `indexmap::map::IndexMap<...>` admit the inherent `len(&self)` and `is_empty(&self)` methods. A new canonical rvalue `rrvHeapLen` / `rrvHeapIsEmpty` over the PARENT handle place (additive wire tags `0x51` / `0x52`) lowers on both INV-4 legs to the uninterpreted `heapLen` / `heapIsEmpty` symbols; the closed spec grammar admits `len(<handle>)` (sort u64) and `is_empty(<handle>)` (bool Prop). Honest limits: `&mut` handles, mutation, reborrow chains, content projections and every other method stay fail closed; the handle is an opaque width-64 token with NO dereference, buffer, content, borrow, aliasing, interior-mutability or concurrency model; the exact admitted operations and the Map order contract (C6: BTreeMap sorted key order vs IndexMap insertion order by distinct type identity, never modeled as iteration) are detailed below |
| f64 bit-pattern token (**v1.8** - issue #984) | ADMITTED at the signature gate as the width-64 opaque bit-pattern token `rtyFloat` (LLBC `{"Scalar":{"Float":"F64"}}`; `F32`/`F16`/`F128` fail closed). It maps to the single Int token sort with the width-64 range precondition, admits copy/move/return, equality in specs (bitwise identity in v1.8; v1.12 supersedes f64 equality with the IEEE-754 semantics below) and (v1.15 below) IEEE-754 ordering in specs, (v1.17 below) IEEE-754 ordering in the body, (v1.21 below) exactly representable finite decimal float literals, (v1.22 below) exact f64 spec literals, (v1.23 below) the `copysign` intrinsic, (v1.24 below) the named f64 associated constants, (v1.25 below) the `signum` intrinsic, (v1.26 below) the float negation `-x`, (v1.27 below) the `max` / `min` intrinsics, (v1.28 below) the `next_up` / `next_down` intrinsics, (v1.29 below) the `core::f64::consts` module constants, (v1.30 below) the `clamp` intrinsic, the v1.31 `abs`/`copysign`/`max`/`min`/`clamp`/`next_up`/`next_down` spec term calls (v1.31 below), (v1.32 below) the body f64 inequality `BinaryOp(Ne)`, (v1.33 below) exact f64 constant arguments of the `copysign` / `max` / `min` / `clamp` intrinsic calls, (v1.34 below) the straight-line boolean negation `UnaryOp Not` on a bool operand, (v1.35 below) the `neg(x)` spec term call, (v1.36 below) the exact f64 constant argument of the `signum` intrinsic, (v1.37 below) the exact f64 constant argument of the seven bool-returning predicate intrinsics, (v1.38 below) the exact constant argument of `to_bits` / `from_bits`, (v1.39 below) the exact f64 constant argument of `next_up` / `next_down`, (v1.40 below) the exact u32/u64 constant integer-to-f64 cast, (v1.41 below) the exact f64 constant float-to-u32/u64 cast, (v1.42 below) the straight-line `Borrowck` `FakeRead` placeholder statement, (v1.43 below) the exact f64 constant argument of the `abs` intrinsic, (v1.44 below) the `Neg` trait-method intrinsic `neg` (both a place and an exact f64 constant operand), (v1.45 below) the `to_bits(x)` / `from_bits(x)` spec conversion term calls, (v1.46 below) the f64 `Lt` ordering inside a collapsed expression tree, (v1.47 below) the f64 `Le`/`Gt`/`Ge`/`Ne` ordering and inequality inside a collapsed expression tree, (v1.48 below) the collapsed-tree boolean negation `UnaryOp Not`, (v1.49 below) the collapsed-tree f64 `is_finite` intrinsic, (v1.50 below) the correctly rounded decimal f64 literal conversion (round to nearest, ties to even), (v1.51 below) the sidecar spec closure of the last two admitted f64 fixture subjects (`copysign_inf_const_f` and `abs_const_recv_f`), (v1.52 below) the collapsed-tree f64 `is_nan` intrinsic, (v1.53 below) the collapsed-tree f64 `is_infinite` intrinsic, (v1.54 below) the collapsed-tree f64 `is_sign_negative` intrinsic, (v1.55 below) the collapsed-tree f64 `is_sign_positive` intrinsic, (v1.56 below) the collapsed-tree f64 `is_normal` intrinsic, (v1.57 below) the collapsed-tree f64 `is_subnormal` intrinsic, (v1.58 below) the collapsed-tree f64 negation `-x`, (v1.59 below) the collapsed-tree f64 `abs` intrinsic returning into the return place, (v1.60 below) the collapsed-tree f64 `next_up` intrinsic returning into the return place, (v1.61 below) the collapsed-tree f64 `next_down` intrinsic returning into the return place, (v1.62 below) the collapsed-tree f64 `signum` intrinsic returning into the return place, (v1.63 below) the collapsed-tree `Neg` trait-method intrinsic `neg` returning into the return place, (v1.64 below) the collapsed-tree f64 `copysign` intrinsic returning into the return place (place magnitude plus exact f64 constant sign), (v1.65 below) the collapsed-tree f64 `max` intrinsic returning into the return place (place lhs plus exact f64 constant rhs), (v1.66 below) the collapsed-tree f64 `min` intrinsic returning into the return place (place lhs plus exact f64 constant rhs), (v1.67 below) the collapsed-tree f64 `clamp` intrinsic returning into the return place (place value plus two exact f64 constant bounds), (v1.68 below) the collapsed-tree f64 `max` intrinsic returning into the return place with two f64 places, (v1.69 below) the collapsed-tree f64 `min` intrinsic returning into the return place with two f64 places, (v1.70 below) the collapsed-tree f64 `copysign` intrinsic returning into the return place with two f64 places, (v1.71 below) the collapsed-tree f64 `clamp` intrinsic returning into the return place with three f64 places, (v1.72 below) the collapsed-tree nested f64 Call whose unary intrinsic binds a fresh non-return f64 place consumed by an outer collapsed Call, (v1.73 below) the collapsed-tree nested f64 Call whose outer unary intrinsic consumes a fresh non-return f64 place bound by an inner collapsed Call, (v1.74 below) the collapsed-tree three-step chain of nested f64 Calls binding fresh non-return f64 places consumed by the next admitted Call, (v1.75 below) the collapsed-tree f64 `max` / `min` Call with an exact f64 constant lhs, (v1.76 below) the collapsed-tree nested f64 `abs` Call whose result feeds an outer `min` Call with an exact f64 constant rhs, (v1.77 below) the collapsed-tree nested f64 `abs` Call whose result feeds an outer `clamp` Call with exact f64 constant bounds, (v1.78 below) the collapsed-tree nested f64 `copysign` Call with an exact f64 constant sign feeding an outer `neg` Call, (v1.79 below) the collapsed-tree nested f64 `min` Call with two f64 places feeding an outer `abs` Call, (v1.80 below) the collapsed-tree nested f64 `clamp` Call with three f64 places feeding an outer `abs` Call, (v1.81 below) the collapsed-tree nested f64 `abs` Call feeding an outer `copysign` Call with an exact f64 constant sign, (v1.82 below) the collapsed-tree f64 `max` Call with the named f64 constant `core::f64::consts::PI` as one operand, (v1.83 below) the collapsed-tree nested f64 `copysign` Call with an exact f64 constant sign feeding an outer `abs` Call, (v1.84 below) the collapsed-tree nested f64 `Neg` trait-method `neg` Call feeding an outer `abs` Call, (v1.85 below) the collapsed three-step chain of nested f64 `neg` / `abs` / `neg` Calls binding fresh non-return f64 places, (v1.86 below) the collapsed three-step chain of nested f64 `abs` / `neg` / `abs` Calls binding fresh non-return f64 places, (v1.87 below) the collapsed four-step chain of nested f64 `neg` / `abs` / `neg` / `abs` Calls binding fresh non-return f64 places, (v1.88 below) the collapsed three-step chain of nested f64 `abs` / `abs` / `neg` Calls binding fresh non-return f64 places, (v1.89 below) the collapsed three-step chain of nested f64 `neg` / `neg` / `abs` Calls binding fresh non-return f64 places, (v1.90 below) the collapsed three-step chain of nested f64 `neg` / `neg` / `neg` Calls binding fresh non-return f64 places, (v1.91 below) the collapsed three-step chain of nested f64 `abs` / `neg` / `neg` Calls binding fresh non-return f64 places, (v1.92 below) the collapsed three-step chain of nested f64 `neg` / `abs` / `abs` Calls binding fresh non-return f64 places, (v1.93 below) the collapsed four-step chain of nested f64 `abs` / `neg` / `abs` / `neg` Calls binding fresh non-return f64 places, (v1.94 below) the collapsed four-step chain of nested f64 `abs` / `neg` / `abs` / `abs` Calls binding fresh non-return f64 places, (v1.95 below) the collapsed four-step chain of nested f64 `neg` / `abs` / `abs` / `abs` Calls binding fresh non-return f64 places, (v1.96 below) the collapsed four-step chain of nested f64 `abs` / `abs` / `abs` / `neg` Calls binding fresh non-return f64 places, (v1.97 below) the collapsed four-step chain of nested f64 `neg` / `neg` / `abs` / `abs` Calls binding fresh non-return f64 places, (v1.98 below) the collapsed four-step chain of nested f64 `neg` / `neg` / `neg` / `abs` Calls binding fresh non-return f64 places, (v1.99 below) the collapsed four-step chain of nested f64 `neg` / `abs` / `neg` / `neg` Calls binding fresh non-return f64 places, (v2.00 below) the collapsed four-step chain of nested f64 `abs` / `abs` / `neg` / `abs` Calls binding fresh non-return f64 places, (v2.01 below) the collapsed four-step chain of nested f64 `abs` / `neg` / `neg` / `abs` Calls binding fresh non-return f64 places, (v2.02 below) the collapsed four-step chain of nested f64 `abs` / `abs` / `abs` / `abs` Calls binding fresh non-return f64 places, (v2.03 below) the collapsed four-step chain of nested f64 `abs` / `abs` / `neg` / `neg` Calls binding fresh non-return f64 places, (v2.04 below) the collapsed four-step chain of nested f64 `neg` / `neg` / `abs` / `neg` Calls binding fresh non-return f64 places, (v2.05 below) the collapsed four-step chain of nested f64 `neg` / `neg` / `neg` / `neg` Calls binding fresh non-return f64 places, (v2.06 below) the collapsed five-step chain of nested f64 `neg` / `abs` / `neg` / `abs` / `neg` Calls binding fresh non-return f64 places, (v2.07 below) the collapsed four-step chain of nested f64 `neg` / `abs` / `abs` / `neg` Calls binding fresh non-return f64 places, (v2.09 below) the deterministic generative verification coverage harness over the admitted collapsed-tree unary f64 intrinsic grammar (`abs`, `neg` at depth 1..3; `next_up` / `next_down` at depth 1..2) with no new capability, (v2.10 below) the serde_json `Number` f64 contract model (`from_f64` finite guard, `as_f64` Float bit identity, finite round-trip) with bit-exact specs, and rejects every other float constant, arithmetic, NaN/Inf predicates other than the v1.9 `is_finite(...)`, v1.10 `is_nan(...)`, v1.11 `is_infinite(...)`, v1.13 `is_sign_negative(...)`, v1.16 `is_sign_positive(...)`, v1.18 `is_normal(...)`/`is_subnormal(...)`, the v1.17 body ordering forms, the v1.19 `abs(...)` intrinsic, the v1.20 `to_bits`/`from_bits` bit-pattern reinterpretations, the v1.23 `copysign` copy-sign intrinsic, the v1.24 named f64 associated constants, the v1.25 `signum` intrinsic, the v1.26 float negation `-x`, the v1.27 `max` / `min` intrinsics, the v1.28 `next_up` / `next_down` intrinsics, the v1.29 `core::f64::consts` module constants, and the v1.30 `clamp` intrinsic, the v1.31 spec term calls, the v1.32 body f64 inequality, the v1.33 exact f64 constant arguments of the `copysign` / `max` / `min` / `clamp` intrinsic calls, the v1.34 straight-line boolean negation `UnaryOp Not` on a bool operand, the v1.35 `neg(x)` spec term call, the v1.36 exact f64 constant argument of the `signum` intrinsic, the v1.37 exact f64 constant argument of the seven bool-returning predicate intrinsics, the v1.38 exact constant argument of `to_bits` / `from_bits`, the v1.39 exact f64 constant argument of `next_up` / `next_down`, the v1.40 exact u32/u64 constant integer-to-f64 cast, the v1.41 exact f64 constant float-to-u32/u64 cast, the v1.42 straight-line `Borrowck` `FakeRead` placeholder statement, the v1.43 exact f64 constant argument of the `abs` intrinsic, the v1.44 `Neg` trait-method intrinsic, the v1.45 `to_bits(x)` / `from_bits(x)` spec conversion term calls and the v1.46 collapsed-tree f64 `Lt` and the v1.47 collapsed-tree f64 `Le`/`Gt`/`Ge`/`Ne` the v1.48 collapsed-tree boolean negation `UnaryOp Not`, the v1.49 collapsed-tree f64 `is_finite` intrinsic, the v1.50 correctly rounded decimal f64 literal conversion, the v1.51 sidecar spec closure of the last two admitted f64 fixture subjects and the v1.52 collapsed-tree f64 `is_nan` intrinsic and the v1.53 collapsed-tree f64 `is_infinite` intrinsic and the v1.54 collapsed-tree f64 `is_sign_negative` intrinsic and the v1.55 collapsed-tree f64 `is_sign_positive` intrinsic and the v1.56 collapsed-tree f64 `is_normal` intrinsic and the v1.57 collapsed-tree f64 `is_subnormal` intrinsic the v1.58 collapsed-tree f64 negation and the v1.59 collapsed-tree f64 `abs` intrinsic returning into the return place and the v1.60 collapsed-tree f64 `next_up` intrinsic returning into the return place and the v1.61 collapsed-tree f64 `next_down` intrinsic returning into the return place the v1.62 collapsed-tree f64 `signum` intrinsic returning into the return place the v1.63 collapsed-tree `Neg` trait-method intrinsic `neg` returning into the return place the v1.64 collapsed-tree f64 `copysign` intrinsic returning into the return place the v1.65 collapsed-tree f64 `max` intrinsic returning into the return place the v1.66 collapsed-tree f64 `min` intrinsic returning into the return place the v1.67 collapsed-tree f64 `clamp` intrinsic returning into the return place the v1.68 collapsed-tree f64 `max` intrinsic returning into the return place with two f64 places the v1.69 collapsed-tree f64 `min` intrinsic returning into the return place with two f64 places the v1.70 collapsed-tree f64 `copysign` intrinsic returning into the return place with two f64 places the v1.71 collapsed-tree f64 `clamp` intrinsic returning into the return place with three f64 places the v1.72 collapsed-tree nested f64 Call whose unary intrinsic binds a fresh non-return f64 place consumed by an outer collapsed Call the v1.73 collapsed-tree nested f64 Call whose outer unary intrinsic consumes a fresh non-return f64 place bound by an inner collapsed Call the v1.74 collapsed-tree three-step chain of nested f64 Calls binding fresh non-return f64 places consumed by the next admitted Call the v1.75 collapsed-tree f64 `max` / `min` Call with an exact f64 constant lhs the v1.76 collapsed-tree nested f64 `abs` Call feeding an outer `min` Call the v1.77 collapsed-tree nested f64 `abs` Call feeding an outer `clamp` Call the v1.78 collapsed-tree nested f64 `copysign` Call feeding an outer `neg` Call the v1.79 collapsed-tree nested f64 `min` Call feeding an outer `abs` Call the v1.80 collapsed-tree nested f64 `clamp` Call feeding an outer `abs` Call the v1.81 collapsed-tree nested f64 `abs` Call feeding an outer `copysign` Call the v1.82 collapsed-tree f64 `max` Call with the named constant `PI` and the v1.83 collapsed-tree nested f64 `copysign` Call feeding an outer `abs` Call and the v1.84 collapsed-tree nested f64 `neg` Call feeding an outer `abs` Call the v1.85 collapsed three-step f64 `neg` / `abs` / `neg` chain the v1.86 collapsed three-step f64 `abs` / `neg` / `abs` chain the v1.87 collapsed four-step f64 `neg` / `abs` / `neg` / `abs` chain the v1.88 collapsed three-step f64 `abs` / `abs` / `neg` chain and the v1.89 collapsed three-step f64 `neg` / `neg` / `abs` chain the v1.90 collapsed three-step f64 `neg` / `neg` / `neg` chain the v1.91 collapsed three-step f64 `abs` / `neg` / `neg` chain the v1.92 collapsed three-step f64 `neg` / `abs` / `abs` chain the v1.93 collapsed four-step f64 `abs` / `neg` / `abs` / `neg` chain the v1.94 collapsed four-step f64 `abs` / `neg` / `abs` / `abs` chain the v1.95 collapsed four-step f64 `neg` / `abs` / `abs` / `abs` chain the v1.96 collapsed four-step f64 `abs` / `abs` / `abs` / `neg` chain the v1.97 collapsed four-step f64 `neg` / `neg` / `abs` / `abs` chain the v1.98 collapsed four-step f64 `neg` / `neg` / `neg` / `abs` chain the v1.99 collapsed four-step f64 `neg` / `abs` / `neg` / `neg` chain the v2.00 collapsed four-step f64 `abs` / `abs` / `neg` / `abs` chain the v2.01 collapsed four-step f64 `abs` / `neg` / `neg` / `abs` chain the v2.02 collapsed four-step f64 `abs` / `abs` / `abs` / `abs` chain the v2.03 collapsed four-step f64 `abs` / `abs` / `neg` / `neg` chain and the v2.04 collapsed four-step f64 `neg` / `neg` / `abs` / `neg` chain, the v2.05 collapsed four-step f64 `neg` / `neg` / `neg` / `neg` chain, the v2.06 collapsed five-step f64 `neg` / `abs` / `neg` / `abs` / `neg` chain, the v2.07 collapsed four-step f64 `neg` / `abs` / `abs` / `neg` chain (see the v1.9/v1.10/v1.11/v1.13/v1.15/v1.16/v1.17/v1.18/v1.19/v1.20/v1.21/v1.22/v1.23/v1.24/v1.25/v1.26/v1.27/v1.28/v1.29/v1.30/v1.31/v1.32/v1.33/v1.34/v1.35/v1.36/v1.37/v1.38/v1.39/v1.40/v1.41/v1.42/v1.43/v1.44/v1.45/v1.46/v1.47/v1.48/v1.49/v1.50/v1.51/v1.52/v1.53/v1.54/v1.55/v1.56/v1.57/v1.58/v1.59/v1.60/v1.61/v1.62/v1.63/v1.64/v1.65/v1.66/v1.67/v1.68/v1.69/v1.70/v1.71/v1.72/v1.73/v1.74/v1.75/v1.76/v1.77/v1.78/v1.79/v1.80/v1.81/v1.82/v1.83/v1.84/v1.85/v1.86/v1.87/v1.88/v1.89/v1.90/v1.91/v1.92/v1.93/v1.94/v1.95/v1.96/v1.97/v1.98/v1.99/v2.00/v2.01/v2.02/v2.03/v2.04/v2.05/v2.06/v2.07 paragraphs below), and rounding semantics. Honest limit: the certificate is a token-model claim over the 64-bit pattern (bitwise equality in v1.8, so two NaN patterns compared by bits and never IEEE comparison semantics; v1.12 supersedes f64 equality with the IEEE-754 predicate below); no floating-point arithmetic or rounding is modeled. Detail below |
| f64 `is_nan` predicate (**v1.10** - issue #984) | ADMITTED as the measured `f64::is_nan` intrinsic `Call` shape, lowered to canonical `rrvIsNan` and additive wire tag `0x29`; both INV-4 legs lower it to the same exact unsigned bit-pattern NaN test (exponent bits 52..62 all ones and a non-zero fraction); the closed spec grammar admits `is_nan(<f64 term>)` on an `rtyFloat` operand only. Honest limits: bit-pattern predicate claim only; arithmetic, body ordering, conversions, and float literals stay fail-closed (spec ordering is admitted in v1.15 below). Detail below |
| f64 `is_infinite` predicate (**v1.11** - issue #984) | ADMITTED as the measured `f64::is_infinite` intrinsic `Call` shape, lowered to canonical `rrvIsInfinite` and additive wire tag `0x2A`; both INV-4 legs lower it to the same exact unsigned bit-pattern infinity test (the two patterns `0x7FF0000000000000` and `0xFFF0000000000000`: exponent bits 52..62 all ones and a zero fraction); the closed spec grammar admits `is_infinite(<f64 term>)` on an `rtyFloat` operand only. Honest limits: bit-pattern predicate claim only; arithmetic, body ordering, conversions, and float literals stay fail-closed (spec ordering is admitted in v1.15 below). Detail below |
| f64 equality (**v1.12** - issue #984) | ADMITTED with IEEE-754 binary64 semantics: `BinaryOp(Eq)` on two `f64` operands (straight-line and Switch-collapse expression) and the closed spec grammar `==`/`!=` between two `f64` terms lower to the exact equality predicate `rustF64EqPredicate` / `f64EqPredicate` (neither operand NaN and bit-identical patterns or both zeros, so `NaN == NaN` is false including a NaN compared with itself and `+0.0 == -0.0` is true; `!=` is its complement). Only unsigned less-than and boolean connectives are used (closed omega template family). Honest limits: equality of bit-pattern tokens, never IEEE-754 ordering/arithmetic/rounding; float constants, conversions, body `!=`/`UnaryOp Not`, and `is_sign_negative` (admitted later as a v1.13 predicate) stay fail-closed in the equality slice; the body `!=` form and the straight-line boolean negation `UnaryOp Not` were admitted later in v1.32 and v1.34 below; opaque handle equality remains bitwise identity. Detail below |
| f64 `is_sign_negative` predicate (**v1.13** - issue #984) | ADMITTED as the measured `f64::is_sign_negative` intrinsic `Call` shape, lowered to canonical `rrvIsSignNegative` and additive wire tag `0x2B`; both INV-4 legs lower it to the same exact unsigned sign-bit test (the token is at least `0x8000000000000000`: bit 63 set, covering `-0.0`, negative finite values, `-infinity` and negative NaN payloads); the closed spec grammar admits `is_sign_negative(<f64 term>)` on an `rtyFloat` operand only. Honest limits: bit-pattern sign-bit claim only; arithmetic, body ordering, conversions, and float literals stay fail-closed (spec ordering is admitted in v1.15 below). Detail below |
| f64-returning identity proof attempt (**v1.14** - issue #984) | ADMITTED: the measured fixture function `id_f(x: f64) -> f64 { x }` reaches a real Lean kernel-accepted proof attempt through the closed-template renderer. The honest postcondition `is_nan(result) || result == x` is proved by the Lean kernel (NaN inputs satisfy the `is_nan` disjunct; every non-NaN input satisfies IEEE-754 equality with itself), and the semantic negative controls `result == x` and `!is_nan(result)` are REFUSED (NaN is a counterexample). No canonical/wire/parser change: straight-line `Use` return of an `rtyFloat` place was already admitted; this slice pins the returning-f64 acceptance criterion with measured evidence. Honest limits: token identity only; no arithmetic, conversions, or float literals. Detail below |
| f64 spec ordering (**v1.15** - issue #984) | ADMITTED in the closed spec grammar: `<`, `<=`, `>`, `>=` between two `f64` terms lower to the exact IEEE-754 binary64 predicates `rustF64LtPredicate` / `rustF64LePredicate` (neither operand NaN; `-0.0` and `+0.0` compare equal; `-infinity < finite < +infinity`; negative magnitudes order reversed by unsigned pattern; `a <= b` is `a < b` or `a == b`), using only unsigned less-than, boolean connectives and linear integer arithmetic (closed omega template family). Non-f64/mixed-sort ordering and all other float operators stay fail-closed; body `BinaryOp` ordering was admitted later in v1.17 below. Honest limits: bit-pattern comparison claim only, never arithmetic or rounding; no float constants or conversions. Detail below |
| f64 `is_sign_positive` predicate (**v1.16** - issue #984) | ADMITTED as the measured `f64::is_sign_positive` intrinsic `Call` shape, lowered to canonical `rrvIsSignPositive` and additive wire tag `0x2C`; both INV-4 legs lower it to the same exact unsigned sign-bit test (the token is below `0x8000000000000000`: bit 63 clear, covering `+0.0`, positive finite values, `+infinity` and positive NaN payloads); the closed spec grammar admits `is_sign_positive(<f64 term>)` on an `rtyFloat` operand only. Honest limits: bit-pattern sign-bit claim only; arithmetic, body ordering, conversions, and float literals stay fail-closed. Detail below |
| f64 body ordering (**v1.17** - issue #984) | ADMITTED as the measured body `BinaryOp` Lt/Le/Gt/Ge on two `f64` operands with a bool destination, lowered to canonical `rrvBinaryOp` forms `rboLt`/`rboLe`/`rboGt`/`rboGe` and additive wire form codes `5`/`6`/`7` (version 3 unchanged; older readers fail closed on the unknown form code); both INV-4 legs lower it to the exact IEEE-754 predicates `rustF64LtPredicate` / `rustF64LePredicate` (`Gt`/`Ge` swap the operands; NaN operands false, `-0.0 == +0.0`, `-infinity < finite < +infinity`). Honest limits: straight-line `BinaryOp` rvalue only; collapsed `Expr`-tree ordering is admitted later on two f64 operands by v1.46 (`Lt`) and v1.47 (`Le`/`Gt`/`Ge`), while arithmetic, rounding, conversions, and float literals stay fail-closed. Detail below |
| f64 `is_normal` / `is_subnormal` predicates (**v1.18** - issue #984) | ADMITTED as the measured `f64::is_normal` and `f64::is_subnormal` intrinsic `Call` shapes, lowered to canonical `rrvIsNormal` / `rrvIsSubnormal` and additive wire tags `0x2D` / `0x2E`; both INV-4 legs lower them to the exact unsigned bit-pattern exponent tests `rustF64IsNormalPredicate` (finite and exponent bits not all zero: excludes zero, subnormals, infinity and NaN) and `rustF64IsSubnormalPredicate` (exponent bits all zero and fraction non-zero: `0 < x < 0x0010000000000000` or `0x8000000000000001 <= x < 0x8010000000000000`); the closed spec grammar admits `is_normal(<f64 term>)` and `is_subnormal(<f64 term>)` on an `rtyFloat` operand only. Honest limits: bit-pattern predicate claim only; arithmetic, rounding, conversions, and float literals stay fail-closed. Detail below |
| f64 `abs` absolute value (**v1.19** - issue #984) | ADMITTED as the measured `f64::abs` intrinsic `Call` shape (f64 result), lowered to canonical `rrvF64Abs` and additive wire tag `0x2F`; both INV-4 legs lower it to the same IR tree `ite(x < 0x8000000000000000, x, x - 0x8000000000000000)` (sign bit 63 cleared: the identity on the non-negative half, the 2^63-pattern subtraction on the negative half; `-0.0 -> +0.0`, `-1.0 -> +1.0`, `-infinity -> +infinity`, negative NaN payloads keep their payload with the sign bit clear), using unsigned less-than, subtraction and if-then-else only (closed `omega` template family). This is the first f64-returning intrinsic rvalue; the spec grammar has no `abs(...)` term call (spec `is_sign_positive(result)` and `is_nan(result) || result == x || is_sign_negative(result)` state the postconditions). Honest limits: sign-bit clearing only, never IEEE-754 arithmetic or rounding; float literals and conversions stay fail-closed. Detail below |
| f64 `to_bits` / `from_bits` bit-pattern reinterpretation (**v1.20** - issue #984) | ADMITTED as the measured `f64::to_bits` (f64 -> u64) and `f64::from_bits` (u64 -> f64) intrinsic `Call` shapes, lowered to canonical `rrvF64ToBits` / `rrvF64FromBits` and additive wire tags `0x30` / `0x34`; since the canonical/IR representation of an f64 token IS its width-64 bit pattern, both INV-4 legs lower each to the operand expression itself (the identity on the token value: `to_bits` exposes the pattern as a u64, `from_bits` injects a u64 pattern as an f64, exact inverses on every one of the 2^64 tokens, no NaN canonicalization). Honest limits: bit-pattern reinterpretation only, never IEEE-754 arithmetic, rounding or numeric conversion; float literals stay fail-closed; the closed spec grammar gains no conversion term at this slice (the `to_bits(x)` / `from_bits(x)` spec term calls are admitted later by v1.45 below). Detail below |
| exact f64 literal constants (**v1.21** - issue #984) | ADMITTED as the measured LLBC float constant kind `{"Float": {"value": "<decimal string>", "ty": "F64"}}`, lowered to canonical `ropConstant` with `rtyFloat` and additive-free wire encoding (operand tag `0x33` with the existing domain code; no tag or version change). At this slice the decimal string is converted EXACTLY to its width-64 binary64 bit pattern by integer arithmetic only: a literal that would need IEEE-754 rounding (for example `0.1`, `1e308`) failed closed with `rceUnsupportedGrammar` and the named reason `float literal not exactly representable as binary64 (rounding is outside the closed v1.21 grammar)` (v1.50 below replaces this with the correctly rounded conversion, round to nearest, ties to even). The bit pattern rides the existing two-part literal form (`value` for patterns below 2^63, `valueU64` for patterns at or above 2^63); both INV-4 legs emit the same IR literal token and the closed spec grammar is unchanged. Honest limits: exact literals only at this slice, never rounding; non-finite literals (NaN, infinity) and string literals that are not finite decimal numbers stay fail-closed; arithmetic and conversions stay fail-closed. Detail below |
| exact f64 spec literals (**v1.22** - issue #984) | ADMITTED in the closed spec grammar at this slice: a decimal float literal token (digits with a decimal point or an exponent, optionally signed with `-`) lowers to its binary64 bit pattern in the two-part literal form and has sort `f64` (exact at this slice; the correctly rounded conversion is admitted by v1.50 below). The conversion is the producer's one shared integer conversion: at this slice a literal whose exact value does not fit the binary64 grid (`0.1`, `1e308`) fails closed at spec decode with the named rounding reason, and `-` is admitted only as the sign of a decimal float literal (negative integer literals stay outside the grammar). Both the spec literal and the producer float constant carry the same bit pattern, so a spec postcondition can state a literal claim such as `result == 0.5` and the Lean kernel accepts or refuses it honestly. Honest limits: exact literals only at this slice, never rounding; spec arithmetic, conversions and non-finite literals stay fail-closed; the producer/spec/wire grammars are otherwise unchanged. Detail below |
| f64 `copysign` (**v1.23** - issue #984) | ADMITTED as the measured `f64::copysign(x, y)` intrinsic `Call` shape (opaque `core::f64::<impl f64>::copysign`, two f64 arguments, f64 result), lowered to canonical `rrvF64CopySign` and additive wire tag `0x35` (two operands: magnitude x then sign y); both INV-4 legs lower it to the same IR tree that keeps the magnitude bits of `x` and takes the sign bit of `y` (unsigned less-than, linear subtraction and if-then-else only, closed `omega` template family). Honest limits: bit-pattern copy-sign only, never IEEE-754 arithmetic or rounding; the closed spec grammar gains no `copysign(...)` term call (the spec states the sign concordance over `result` and `y`). Detail below |
| named f64 associated constants (**v1.24** - issue #984) | ADMITTED as the measured `Copy` of a `Global` operand that names one of seven opaque zero-argument Rust associated constants under `core::f64::<impl f64>` (charon 0.1.281: `translated.global_decls` entry of kind `NamedConst`, `src` `Normal`, `item_meta.name` `[core, f64, Impl f64, NAME]`, `ty` f64, `value` a zero-argument `Call` to the opaque `core::f64::<impl f64>::NAME` function; operand `Copy{kind: Global{id, empty generics}, ty: f64}`). The seven names and their EXACT binary64 bit patterns are `INFINITY` `0x7FF0000000000000`, `NEG_INFINITY` `0xFFF0000000000000`, `NAN` `0x7FF8000000000000`, `MAX` `0x7FEFFFFFFFFFFFFF`, `MIN` `0xFFEFFFFFFFFFFFFF`, `MIN_POSITIVE` `0x0010000000000000` and `EPSILON` `0x3CB0000000000000`, each lowered to the same canonical `ropConstant` f64 operand and additive-free wire encoding the v1.21 float literal uses. The closed spec grammar, canonical rvalue set and wire tags are unchanged; every other `Global` shape (unknown name, non-`NamedConst` kind, non-`Normal` src, arguments, generics, a non-opaque or mismatched initializer, non-f64 type, `Move` of a `Global`) fails closed with the named `named f64 constant operand outside the closed v1.24 grammar` prefix. Honest limits: the seven named constants only, never user statics, mutable globals or arbitrary `Call` initializers; arithmetic, rounding and conversions stay fail-closed. Detail below |
| f64 `signum` (**v1.25** - issue #984) | ADMITTED as the measured `f64::signum(x)` intrinsic `Call` shape (opaque `core::f64::<impl f64>::signum`, safe Rust ABI, non-variadic, one f64 argument, f64 result), lowered to canonical `rrvF64Signum` and additive wire tag `0x36` (one operand); both INV-4 legs lower it to the same IR tree: `if is_nan(x) then 0x7FF8000000000000 else copysign(1.0, x)` (NaN yields the canonical quiet NaN; every other token yields `+1.0` or `-1.0` from the sign bit of `x`, measured against the compiler's own `f64::signum` for `+0.0`, `-0.0`, `+/-1.0`, `+/-infinity` and NaN/sNaN payloads; unsigned less-than, linear subtraction and if-then-else only, closed `omega` template family). Honest limits: bit-pattern signum only, never IEEE-754 arithmetic or rounding; the closed spec grammar gains no `signum(...)` term call (the spec states `(is_nan(x) && is_nan(result)) || (result == 1.0 || result == -1.0)` or the existing sign predicates over `result`; such a term stays outside the closed grammar because its lowering does not close under the `omega` template in a proposition). v1.36 below admits an EXACT f64 constant argument of this intrinsic. Detail below |
| f64 negation `-x` (**v1.26** - issue #984) | ADMITTED as the measured float negation `UnaryOp Neg(Wrap)` on one f64 operand with an f64 destination (charon 0.1.281: `Assign(dest: f64, UnaryOp: [{"Neg": "Wrap"}, {"Move"/"Copy": f64 place}])`), lowered to canonical `rrvF64Neg` and additive wire tag `0x37` (one operand); both INV-4 legs lower it to the same IR tree `if x < 0x8000000000000000 then MAX - ((MAX - x) - 0x8000000000000000) else if x < 0x8000000000000000 then x else x - 0x8000000000000000` (MAX = `2^64 - 1`), i.e. the sign bit (bit 63) flipped with every other bit preserved: `-0.0` maps to `+0.0` and back, `+/-infinity` swap signs, and NaN payloads keep their bits with the sign flipped (measured against the compiler's own unary `-` for `+0.0`, `-0.0`, `+/-1.0`, `+/-infinity`, a quiet NaN payload and a signalling NaN payload; unsigned less-than, linear subtraction and if-then-else only, closed `omega` template family). Honest limits: bit-pattern sign flip only, never IEEE-754 arithmetic or rounding; the closed spec grammar is unchanged at this slice (the honest postcondition is `(is_nan(x) && is_nan(result)) || ((is_sign_negative(result) && is_sign_positive(x)) || (is_sign_positive(result) && is_sign_negative(x)))`; the `neg(x)` term call is admitted later in v1.35 below). Detail below |
| f64 `max` / `min` (**v1.27** - issue #984) | ADMITTED as the measured `f64::max(x, y)` / `f64::min(x, y)` intrinsic `Call` shapes (opaque `core::f64::<impl f64>::max` / `min`, safe Rust ABI, non-variadic, two f64 arguments, f64 result), lowered to canonical `rrvF64Max` / `rrvF64Min` and additive wire tags `0x38` / `0x39` (two operands each); both INV-4 legs lower them to the same IR trees `if is_nan(y) then x else if is_nan(x) then y else if y < x then x else y` (max) and `if is_nan(y) then x else if is_nan(x) then y else if x < y then x else y` (min), reusing the v1.10 NaN predicate and the v1.17 less-than predicate: a NaN operand yields the other operand, both NaN yield the first, an ordered tie yields the second (the measured compiler behaviour over all 81 operand pairs of the nine representative tokens, `+0.0`, `-0.0`, `+/-1.0`, `+/-infinity`, quiet/signalling NaN payloads); unsigned less-than, boolean connectives, linear arithmetic and if-then-else only, closed `omega` template family. Honest limits: bit-pattern max/min only, never IEEE-754 arithmetic or rounding; the compiler documents the `+0.0`/`-0.0` tie as non-deterministic, so the certified claim only says the result equals one of the operands or is NaN (`is_nan(result) || result == x || result == y`) and never picks a tie sign. Detail below |
| f64 `next_up` / `next_down` (**v1.28** - issue #984) | ADMITTED as the measured `f64::next_up(x)` / `f64::next_down(x)` intrinsic `Call` shapes (opaque `core::f64::<impl f64>::next_up` / `next_down`, safe Rust ABI, non-variadic, one f64 argument, f64 result), lowered to canonical `rrvF64NextUp` / `rrvF64NextDown` and additive wire tags `0x3A` / `0x3B` (one operand each); both INV-4 legs lower them to the same IR trees: a NaN operand or +infinity (next_up) / -infinity (next_down) yields `x` itself, both zero tokens yield the smallest positive subnormal `0x0000000000000001` (next_up) or negative subnormal `0x8000000000000001` (next_down), and every other token steps by one in the unsigned bit-pattern order toward the sign of `x` (`x - 1` on the negative half, `MAX - ((MAX - x) - 1)` on the positive half); measured against the compiler's own `next_up` / `next_down` for +0.0, -0.0, the smallest and largest subnormals, +/-1.0, max finite +/- and both infinities, a quiet NaN payload and a signalling NaN payload; unsigned less-than, linear subtraction and if-then-else only, closed `omega` template family. Honest limits: bit-pattern nextUp/nextDown only, never IEEE-754 arithmetic or rounding; the closed spec grammar is unchanged (the honest postcondition is `is_nan(x) || x <= result` for next_up and `is_nan(x) || result <= x` for next_down). v1.39 below admits an EXACT f64 constant argument of these two intrinsics. Detail below |
| `core::f64::consts` module constants (**v1.29** - issue #984) | ADMITTED as the measured `Copy` of a `Global` operand that names one of the nineteen `core::f64::consts::<NAME>` module constants (charon 0.1.281: `translated.global_decls` entry of kind `NamedConst`, `src` `Normal`, `item_meta.name` `[core, f64, consts, NAME]`, `ty` f64, `value` a zero-argument `Call` to the opaque `core::f64::consts::NAME` function; operand `Copy{kind: Global{id, empty generics}, ty: f64}`). The nineteen names and their exact binary64 bit patterns (each verified by a Rust `to_bits()` printout): `PI` `0x400921FB54442D18`, `TAU` `0x401921FB54442D18`, `E` `0x4005BF0A8B145769`, `SQRT_2` `0x3FF6A09E667F3BCD`, `FRAC_PI_2` `0x3FF921FB54442D18`, `FRAC_PI_3` `0x3FF0C152382D7366`, `FRAC_PI_4` `0x3FE921FB54442D18`, `FRAC_PI_6` `0x3FE0C152382D7366`, `FRAC_PI_8` `0x3FD921FB54442D18`, `FRAC_1_PI` `0x3FD45F306DC9C883`, `FRAC_2_PI` `0x3FE45F306DC9C883`, `FRAC_2_SQRT_PI` `0x3FF20DD750429B6D`, `FRAC_1_SQRT_2` `0x3FE6A09E667F3BCD`, `LN_2` `0x3FE62E42FEFA39EF`, `LN_10` `0x40026BB1BBB55516`, `LOG2_E` `0x3FF71547652B82FE`, `LOG2_10` `0x400A934F0979A371`, `LOG10_E` `0x3FDBCB7B1526E50E`, `LOG10_2` `0x3FD34413509F79FF`; each lowers to the same canonical `ropConstant` f64 operand the v1.21 float literal uses. The closed spec grammar, canonical rvalue set and wire tags are unchanged; every other `Global` shape (unknown name, non-`NamedConst` kind, non-`Normal` src, arguments, generics, a non-opaque or mismatched initializer, non-f64 type, `Move` of a `Global`) fails closed with the named `named f64 constant operand outside the closed v1.24 grammar` prefix. Honest limits: the nineteen module constants only, never user statics, mutable globals or arbitrary `Call` initializers; arithmetic, rounding and conversions stay fail-closed. Detail below |
| f64 `clamp` (**v1.30** - issue #984) | ADMITTED as the measured `f64::clamp(x, lo, hi)` intrinsic `Call` shape (opaque `core::f64::<impl f64>::clamp`, safe Rust ABI, non-variadic, `inputs=[F64, F64, F64]`, `output=F64`, three f64-typed arguments, f64 destination), lowered to canonical `rrvF64Clamp` and the additive wire tag `0x3C` (three operands x, lo, hi); both INV-4 legs lower it to the same IR tree `if x < lo then lo else if hi < x then hi else x` over the v1.17 IEEE-754 less-than predicate (a NaN operand `x` yields `x` itself, both comparisons false); the `min <= max` panic precondition is the caller's separate obligation, the certified slice models the `if x < min { min } else if x > max { max } else { x }` body the compiler lowers; unsigned less-than, boolean connectives, linear arithmetic and if-then-else only, closed `omega` template family. Honest limits: bit-pattern token order only, never IEEE-754 arithmetic or rounding; the closed spec grammar is unchanged (the honest postcondition is `is_nan(x) || result == lo || result == hi || (!(result < lo) && !(hi < result))`). Detail below |
| f64 spec term calls (**v1.31** - issue #984) | ADMITTED in the closed spec grammar: the f64 term-call forms `abs(x)`, `copysign(x, y)`, `max(x, y)`, `min(x, y)`, `clamp(x, lo, hi)`, `next_up(x)` and `next_down(x)` (each argument a closed spec term of sort f64) parse with sort f64 and lower to the SAME `rustF64AbsExpr` / `rustF64CopySignExpr` / `rustF64MaxExpr` / `rustF64MinExpr` / `rustF64ClampExpr` / `rustF64NextUpExpr` / `rustF64NextDownExpr` trees the body derivation uses, so a postcondition can state `is_nan(x) || result == abs(x) || result == x` or `is_nan(x) || is_nan(y) || result == max(x, y)` directly. The lean kernel accepts those honest obligations and refuses the unguarded forms (NaN operands make the equality false). Wrong arity, non-f64 arguments, a term-call name without a call and unknown call names fail closed; the producer, canonical, wire and INV-4 legs are unchanged. Honest limits: the seven closed term names only, never user function calls; the terms compose with the existing equality, ordering and predicates only. Detail below |
| `neg(x)` spec term call (**v1.35** - issue #984) | ADMITTED in the closed spec grammar: the one-argument f64 term-call form `neg(x)` (the argument is a closed spec term of sort f64) parses with sort f64 and lowers to the SAME `rustF64NegExpr` tree the v1.26 float negation body derivation uses, so a postcondition can state `is_nan(x) || result == neg(x)` directly in addition to the earlier predicate forms. Wrong arity, non-f64 arguments, a term-call name without a call and unknown call names fail closed; the producer, canonical, wire and INV-4 legs are unchanged (this slice only widens the spec-post grammar). Honest limits: this closed term name only, never user function calls; the term composes with the existing equality, ordering and predicates only, and the `signum(x)` term remains outside the closed grammar because its lowering does not close under the `omega` template in a proposition. Detail below |
| f64 body inequality `!=` (**v1.32** - issue #984) | ADMITTED as the measured straight-line `BinaryOp(Ne)` on two f64 operands with a bool destination, lowered to canonical `rrvBinaryOp` form `rboNe` and the additive wire form code `8` on wire version 3 (older readers fail closed on the unknown form code); both INV-4 legs lower it to the same IR tree `not(eqIEEE(x, y))` (the v1.12 IEEE-754 equality predicate negated: a NaN operand pair is unequal, `+0.0 != -0.0` is false, bit-identical non-NaN patterns are equal); unsigned less-than and boolean negation only, closed `omega` template family. The closed spec grammar is unchanged (`result == (x != y)` and `result == !(x == y)` render and are kernel-accepted; `result == (x == y)`, `result == true` and `result == false` are refused). Honest limits: straight-line `BinaryOp(Ne)` only at this slice (the collapsed-tree f64 `Ne` is admitted later by v1.47 below), never arithmetic; `rboNe` on non-f64 or mixed operands fails closed in both derivations. Detail below |
| f64 constant arguments of `copysign` / `max` / `min` / `clamp` (**v1.33** - issue #984) | ADMITTED as the measured `Const` operand of the two- and three-argument f64 intrinsic `Call` shapes (charon 0.1.281: `Const{Value: [id, [{Float: {value: "0.5", ty: "F64"}}, {Deduplicated: 0}]]}` or the interned `Const{Deduplicated: id}` form) on `copysign`, `max`, `min` and `clamp`: an EXACT binary64 constant argument lowers to the same canonical `ropConstant` f64 bit-pattern operand the v1.21 float literal uses, in any argument position (receiver or argument, e.g. `0.5_f64.max(x)`); canonical validation admits exact f64 constants in the operand positions of those four rvalues and still refuses a non-f64 constant (the 1-argument intrinsics `abs` / `signum` / `neg` / `next_up` / `next_down` keep refusing constant operands), so the tree, wire tags and INV-4 legs are unchanged. The closed spec grammar is unchanged (the term calls and exact f64 literals compose, e.g. `is_nan(result) || result == clamp(x, 0.0, 1.0)` and `result == max(x, 0.5)`). Honest limits: exact binary64 constants only (never a rounded literal), the four two/three-argument intrinsics only, never arithmetic. Detail below |
| straight-line boolean negation `UnaryOp Not` (**v1.34** - issue #984) | ADMITTED as the measured straight-line `UnaryOp` shape `Assign(dest: <bool place>, UnaryOp: ["Not", <Move/Copy of a typed bool place>])` (charon 0.1.281: the operator is the JSON string `"Not"`), lowered to canonical `rrvBoolNot` and additive wire tag `0x3D` (one operand); both INV-4 legs lower it to the VALUE complement `1 - operand` over the Int 0/1 bool value (subtraction only, closed `omega` template family; over the bool domain `{0, 1}` it is the boolean negation, and its Prop view is the existing coercion `e = 1` applied to the complement, so the unary `!` renders as `not ((1 - operand) = 1)`). Only a Move/Copy bool operand with a bool destination is admitted; a non-bool operand or destination, a constant operand, a non-place operand and any other UnaryOp shape stay fail-closed. The closed spec grammar is unchanged (`result == !is_finite(x)`, `result == !(x == y)`, `result == !(x < y)` and `result == !b` render and are kernel-accepted; `result == is_finite(x)`, `result == (x == y)`, `result == (x < y)` and `result == b` are refused). Honest limits: straight-line `UnaryOp Not` on a bool place only, never a `Switch` collapse at this slice (the collapsed-tree boolean negation `UnaryOp Not` is admitted later by v1.48 below) or a `Borrowck` shape, and never float arithmetic or rounding. Detail below |
| exact f64 constant argument of `signum` (**v1.36** - issue #984) | ADMITTED as the measured `Const` operand of the one-argument `f64::signum(x)` intrinsic `Call` shape (charon 0.1.281: `Const{Deduplicated: id}` resolving to the f64 `Float 1.5` constant): the producer takes the operand type from the decoded constant and admits it only for `signum` when the constant type is f64 (an exact f64 constant argument of `abs`, `neg`, `next_up` or `next_down` still fails closed; the v1.33 fail-closed control `abs_const_recv_f` is unchanged). The operand is the same canonical `ropConstant` f64 bit-pattern operand the v1.21 float literal uses, so the tree, wire tag `0x36` and both INV-4 legs are unchanged. Honest limits: exact binary64 constants only (never a rounded literal), the `signum` intrinsic only, never arithmetic or rounding. Detail below |
| exact f64 constant argument of the seven predicate intrinsics (**v1.37** - issue #984) | ADMITTED as the measured `Const` operand of the one-argument bool-returning predicate intrinsic `Call` shapes (`is_finite`, `is_nan`, `is_infinite`, `is_sign_negative`, `is_sign_positive`, `is_normal`, `is_subnormal`; charon 0.1.281: `Const{Deduplicated: id}` resolving to the f64 `Float 1.5` / `Float -1.5` / `Float 0.5` constants): the producer takes the operand type from the decoded constant for those seven shapes and admits it only when the constant type is f64 (the one-argument f64-returning `abs`, `neg`, `next_up` and `next_down` intrinsics still fail closed with `Call argument without a type annotation`). Canonical validation admits a `ropConstant` operand in the operand position of the seven predicate rvalues only when the constant type is f64. The operand is the same `ropConstant` f64 bit-pattern operand the v1.21 float literal uses, so the tree, the wire tags `0x28`-`0x2E`, the closed spec grammar and both INV-4 legs are unchanged. Honest limits: exact binary64 constants only (never a rounded literal), the seven predicate intrinsics only, never arithmetic or rounding. Detail below |
| exact constant argument of `to_bits` / `from_bits` (**v1.38** - issue #984) | ADMITTED as the measured `Const` operand of the one-argument `f64::to_bits` (f64 constant -> u64) and `f64::from_bits` (u64 constant -> f64) intrinsic `Call` shapes (charon 0.1.281: `Call` with `args: [{"Const": {"Deduplicated": id}}]` resolving to the f64 `Float 1` constant for `to_bits`, and `args: [{"Const": {"Value": [id, [{"Integer": {"Unsigned": ["U64", "4607182418800017408"]}}, ty]]}}]` for `from_bits`): the producer takes the operand type from the decoded constant for those two shapes and admits it only when the constant type is f64 (`to_bits`) or u64 (`from_bits`). Canonical validation admits a `ropConstant` operand in the `rrvF64ToBits` operand position only when the constant type is f64 and in the `rrvF64FromBits` operand position only when the constant type is u64 (width 64). The operand is the same two-part literal token value the earlier slices use, so the tree, the wire tags `0x30` / `0x34`, the closed spec grammar and both INV-4 legs are unchanged. Honest limits: exact binary64 and exact u64 constants only (never a rounded literal), the `to_bits` / `from_bits` intrinsics only, never arithmetic or rounding. Detail below |
| exact f64 constant argument of `next_up` / `next_down` (**v1.39** - issue #984) | ADMITTED as the measured `Const` operand of the one-argument `f64::next_up` / `f64::next_down` intrinsic `Call` shapes (charon 0.1.281: `Call` with `args: [{"Const": {"Deduplicated": id}}]` resolving to the f64 `Float 1` constant): the producer takes the operand type from the decoded constant for those two shapes and admits it only when the constant type is f64 (the one-argument f64-returning `abs` and `neg` intrinsics still fail closed with `Call argument without a type annotation`). Canonical validation admits a `ropConstant` operand in the `rrvF64NextUp` / `rrvF64NextDown` operand positions only when the constant type is f64. The operand is the same `ropConstant` f64 bit-pattern operand the v1.21 float literal uses, so the tree, the wire tags `0x3A` / `0x3B`, the closed spec grammar and both INV-4 legs are unchanged. Honest limits: exact binary64 constants only (never a rounded literal), the `next_up` / `next_down` intrinsics only, never arithmetic or rounding. Detail below |
| exact u32/u64 constant integer-to-f64 cast (**v1.40** - issue #984) | ADMITTED as the measured `UnaryOp` cast shape `Assign(dest: <f64 place>, UnaryOp: [{"Cast": {"Scalar": [{"Integer": {"Unsigned": "U32" | "U64"}}, {"Float": "F64"}]}}, {"Const": ...}])` (charon 0.1.281) when the operand is an EXACT unsigned integer constant whose value is exactly representable in binary64 (at most 53 significant bits). `f64ExactBitsFromUnsigned` maps the constant to its exact binary64 bit pattern and the assignment lowers to the canonical f64 literal operand (`rrvUse` with a `ropConstant` f64 token), so the tree, the wire encoding and both INV-4 legs are the v1.21 literal path (no new wire tag). A non-constant operand, a rounded integer (for example `2^53 + 1`), a signed source, a non-f64 destination and every other `Cast` stay fail-closed. Honest limits: exact constants only, never rounding or parameter conversions (a parameter `u64 as f64` cast remains fail-closed), never arithmetic. Detail below |
| exact f64 constant float-to-u32/u64 cast (**v1.41** - issue #984) | ADMITTED as the measured `UnaryOp` cast shape `Assign(dest: <u32|u64 place>, UnaryOp: [{"Cast": {"Scalar": [{"Float": "F64"}, {"Integer": {"Unsigned": "U32" | "U64"}}]}}, {"Const": ...}])` (charon 0.1.281) when the operand is an EXACT non-negative integral f64 constant in the destination range (zero of either sign maps to 0). `f64BitsToExactUnsigned` maps the binary64 bit pattern to the exact integer and the assignment lowers to the canonical integer literal operand (`rrvUse` with a `ropConstant` u32/u64 token), so the tree, the wire encoding and both INV-4 legs are the existing integer literal path (no new wire tag). A place operand, a fractional, negative, NaN, infinite or out-of-range constant and every other `Cast` stay fail-closed. Honest limits: exact constants only, never Rust `as` truncation or saturation, never parameter conversions or arithmetic. Detail below |
| straight-line `Borrowck` `FakeRead` placeholder (**v1.42** - issue #984) | ADMITTED as the measured straight-line statement shape `{"Borrowck": {"FakeRead": {"kind": {"Local": <n>}, "ty": <type ref>}}}` (charon 0.1.281). It is a compiler-inserted borrow-checker placeholder with no runtime effect: the producer validates the place (a known local whose interned type is in the closed v1 set) and emits NO canonical statement, so the canonical body, the wire encoding and both INV-4 legs are unchanged (no new wire tag, no new canonical kind). A projection place, a missing type annotation, an unknown local, an unsupported type and any other `Borrowck` shape stay fail-closed with the named `statement kind 'Borrowck' outside the closed v1 grammar` prefix. Honest limits: straight-line only (never inside a Switch collapse), the measured `FakeRead` local shape only, never a semantics-bearing statement. Detail below |
| exact f64 constant argument of `abs` (**v1.43** - issue #984) | ADMITTED as the measured `Const` operand of the one-argument `f64::abs(x)` intrinsic `Call` shape (charon 0.1.281: `Const{Deduplicated: id}` resolving to an exact binary64 `Float` constant). `oneArgConstSortOk` admits the constant for `abs` and the canonical `rrvF64Abs` operand rule now accepts an exact f64 constant (a non-f64 constant is refused with the named argument sort prefix); the tree, the wire tag `0x2F` and both INV-4 legs are the existing v1.19 `rrvF64Abs` path (no new wire tag). The one-argument `neg` intrinsic still fails closed on a constant with `Call argument without a type annotation` (admitted later by v1.44 below). Honest limits: exact binary64 constants only (never a rounded literal), the `abs` intrinsic only, never rounding or arithmetic. Detail below |
| the `Neg` trait-method intrinsic `neg` (**v1.44** - issue #984) | ADMITTED as the measured `f64::neg` trait-method `Call` shape (charon 0.1.281): the opaque `core::ops::arith::<impl Neg for f64>::neg` (the five-element name path with the pinned `trait_impls` entry, the nominal trait path `core::ops::arith::Neg` and the Self-only trait reference whose Self type decodes to f64) with ONE f64-typed argument (a place or an EXACT f64 constant) and an f64 destination, lowered to the canonical `rrvF64Neg` rvalue and the existing additive wire tag `0x37`. `oneArgConstSortOk` admits the exact f64 constant for `neg` and the canonical `rrvF64Neg` operand rule now accepts an exact f64 constant (a non-f64 constant is refused); the tree, the wire tag and both INV-4 legs are the existing v1.26 `rrvF64Neg` path (no new wire tag). A non-neg trait method, a different trait path, a non-f64 Self type, a non-f64 argument and every other Call shape stay fail-closed. Honest limits: the one measured `Neg` trait method only, exact binary64 constants only (never a rounded literal), never rounding or arithmetic. Detail below |
| `to_bits(x)` / `from_bits(x)` spec conversion term calls (**v1.45** - issue #984) | ADMITTED in the closed spec grammar: the bit-pattern conversion term-call forms `to_bits(<f64 term>)` (sort u64) and `from_bits(<u64 term>)` (sort f64) parse as closed spec terms with `isProp` false and lower to the SAME identity-on-the-token expression the v1.20 body derivation uses (the canonical/IR representation of an f64 token IS its width-64 bit pattern, so the conversions are exact inverses on every one of the 2^64 tokens with no NaN canonicalization); the terms compose with the existing equality, ordering and predicates, so a postcondition can state `result == to_bits(x)` or `is_nan(result) || result == from_bits(x)`. The lean kernel accepts those honest obligations and refuses the unguarded or shifted forms. A wrong-sort argument, a wrong arity, a missing `)` and a bare conversion name fail closed; the producer, canonical, wire and INV-4 legs are unchanged. Honest limits: the two closed conversion names only, never user function calls, never arithmetic or rounding. Detail below |
| f64 `Lt` ordering inside a collapsed expression tree (**v1.46** - issue #984) | ADMITTED as the measured f64 `BinaryOp(Lt)` inside the boolean `Switch` collapse expression tree (charon 0.1.281, the measured `if x < 0.5 { 0.5 } else { 1.5 }` shape): the collapsed `rexBinaryOp` `rboLt` on two f64 operands lowers on BOTH INV-4 legs to the same exact IEEE-754 binary64 less-than predicate `rustF64LtPredicate` the v1.15/v1.17 spec and body ordering use (NaN operands false, `-0.0 == +0.0`, `-infinity < finite < +infinity`). The tree, the wire tag `0x26` with form code `2` and both INV-4 legs are the existing v1.3/v1.17 path (no new wire tag or form code); the producer, canonical and wire layers are unchanged. Collapsed-tree `Le`/`Gt`/`Ge`/`Ne` are admitted later by v1.47 below; scalar tree comparison on non-scalar non-f64 handles, arithmetic, rounding and float literal rounding stay fail-closed. Honest limits: the collapsed f64 `Lt` only at this slice, never rounding or arithmetic. Detail below |
| bounded loop and structural recursion (**v1.91** - issue #985) | ADMITTED as the two measured control-flow shapes (charon 0.1.281, fixture `tests/fixtures/rust/axiom_loop_probe/`): (a) a measured bounded `while` `Loop` whose single carried local state `[i]` (or `[i, acc]`) is initialized before the loop, transitions by pure expressions, and is guarded by a boolean `Switch` collapse, lowered to canonical `rexLoop` (loopGuard, loopVars, loopVarTys, loopInits, loopNext, loopResultIdx) and additive wire tag `0x60`; the intermediate checked add/sub tuple (`AddChecked` / `SubChecked` with its overflow `Assert`) lowers to the additive `rboAdd` / `rboSub` forms (wire form codes `9` / `10`); (b) a structural self-recursive `Call` whose unique measure argument is `p - k` for a declared parameter, lowered to canonical `rexRecCall` (recArgExprs, recMeasureParam) and additive wire tag `0x61`. Both INV-4 legs agree byte-equal (`irLoop lkWhile` / `irRecCall` on the Nim leg; `RExpr.loop_` / `RExpr.recCall_` on the Lean leg). The closed-template rendered family gains a fifth skeleton (`goDef;goEq;goEq;def;fun;thm;prop;intro;unfold;haveGo;introK;induction;zero;intro;simpGo;grind;succ;intro;simpGo;grind;exactGo`): a `_go` helper on structural fuel `k : Nat`, a wrapper `def`, and a `theorem <f>_post` proved by `induction k` in the Lean 4 kernel. The ENGINE is Lean 4 kernel induction on `k` (no SMT/CHC solver result is trusted; CHC polarity is not involved). TERMINATION is justified by the sidecar `loop` contract (`{invariant, fuel}`, closed spec expressions over parameters and loop-carried state; the fuel rank `k = fuel` decreases under the guard) for loops, and by the structural measure parameter for recursion. Honest limits: integer-valued bodies only (a bool-returning loop or recursion subject fails closed with a named reason); the loop state is the measured single/two-local shape only (re-assigning a parameter inside a `Loop`, nested loops, and loops without a boolean guard `Switch` fail closed with named reasons listed in the detail below); the canonical carries no termination claim, so the sidecar loop contract is REQUIRED for a loop function (its absence fails closed). Detail below |
| serde_json acceptance matrix and feature-scoped certification (**v2.11** - issue #980) | ACCEPTANCE RECORD over already-admitted grammar (no new capability): the declared 11-target serde_json set is run across 7 feature configurations (default, alloc, preserve_order, float_roundtrip, arbitrary_precision, raw_value, unbounded_depth) and 4 child-issue fixture sets through the official v0.10.0 release bundle `ax` binary; per-target certificates and `coverage_report.json` are emitted by `experiments/serde-json-acceptance-2026-12-30/harness.sh`. Feature-scoped identity is certificate-bound (`cargoFeatures`): `is_escape`, `Number::is_f64`, `Number::is_u64` verify in six configurations; under `arbitrary_precision` only `is_escape` verifies (the `cfg`-split `is_f64` / `is_u64` bodies fail closed at `Ref` rvalues). The remaining eight targets stay fail-closed UNKNOWN with exact machine reasons (named lifetime parameter `'de`, `Aggregate` rvalue, `Projection` place, unaddressable trait-impl `serialize_f64`, spec grammar refusal). Detail below |
| workspace-aware subject root (**v2.12** - issue #1731) | ADMITTED as a SUBJECT-RESOLUTION path, not a new body grammar: a clean cargo workspace checkout (root `Cargo.toml` with a `[workspace]` table and the only `Cargo.lock`) or one of its member directories can be verified with no subject edits. `discoverRustWorkspace` measures the enclosing workspace from `cargo metadata --no-deps --format-version 1` (workspace root, member directories, package names, lib targets); `selectRustWorkspacePackage` selects ONE workspace package for the extraction from the declared `rust_targets` module paths (longest member prefix) or the symbol crate prefix, with a single `--target` disambiguating a multi-package lock; the lane then runs `charon cargo ... -- -p <package> --lib` at the workspace root and binds the input contract, `Cargo.lock`/`Cargo.toml` identity, D1 source fingerprint and §6c module path against the workspace root. `specRef` also resolves under `$AXIOM_STATE_DIR/data/` next to the scope lock so a clean subject needs no spec sidecar file. A non-workspace subject keeps the legacy single-crate command byte-identically. Honest limits: one package per extraction run (multi-package batch fails closed; split the lock or pass `--target`); the selected package must declare a lib target; `--mut`/aliasing/body grammar is unchanged by this row. Detail below |
| zero-parameter / const target rendering family (**v2.13** - issue #1731) | ADMITTED: a zero-parameter subject (the measured rustls `const` items `rustls::x509::DER_SEQUENCE_TAG`, `rustls::x509::DER_BIT_STRING_TAG`, `rustls::conn::receive::ALLOWED_CONSECUTIVE_EMPTY_FRAGMENTS_MAX` and `rustls::conn::receive::TrafficTemperCounters::MAX_CONSECUTIVE_HANDSHAKE_MESSAGES` — LLBC `Structured` body assigning a literal to the return place and returning) renders the closed straight-line omega template with a zero-parameter def (`def <f> : Int :=` followed by the lowered body line), no `∀` parameter binder and no `intro` line (an `intro` line is emitted only when a zero-parameter precondition is present), the proposition `result` bound to the bare def name `<f>` (the existing zero-parameter form of `lowerPostconditionToLean`), and the new allowlisted skeletons `def;zeroBody;thm;prop;unfold;omega`, `def;zeroBody;thm;prop;omega`, `def;zeroBody;thm;prop;intro;unfold;omega` and `def;zeroBody;thm;prop;intro;omega`. Const value semantics is the literal body: the kernel accepts `result == 48` for `DER_SEQUENCE_TAG` and declines `result == 0` (fail-closed; no certificate), and `rustKernelClaim` admits zero-parameter canonicals. Honest limits: the body must still pass the closed producer grammar (literals and admitted expression forms only); non-literal const expressions are not folded, zero-parameter heap-binding subjects are refused (fail-closed), and no new body grammar is added. Detail below |
| named lifetime erasure in signatures and Adt type tags (**v2.14** - issue #1731) | ADMITTED as a signature/type-resolution path, not a new body grammar: a function `generics.regions` entry with a named lifetime (`name: "'a"`, e.g. the measured rustls `Reader::left` / `Reader::any_left`) and `regions_outlive` constraints are erased exactly like the anonymous `&self` region; an `Adt` type's `generics.regions` arguments (`{"Var": {"Bound": [a, b]}}`, `{"Body": n}`, `"Erased"`, `"Static"`) are erased from the structural type tag (nominal name plus type arguments only). No lifetime, borrow, aliasing or dereference semantics is modeled: references stay opaque tokens. Still refused fail-closed: non-region function generics (`types`, `const_generics`, `trait_clauses`, `types_outlive`, `trait_type_constraints`), trait impl blocks with named lifetimes (`named lifetime parameter on a trait impl block`), and any other Adt region shape (`Adt type with non-empty 'regions' outside the closed signature type tag grammar`). Measured on the clean rustls checkout: `Reader::left` and `Reader::any_left` now pass the signature stage (`signature admitted (1 param[s], return u64)` / `return bool`) and fail closed at the body grammar (`Ref rvalue outside the closed v1.83 heap receiver shape ... base place 'Projection'`). Detail below |
| measured rustls 17-target census and remaining refused classes (**v2.15** - issue #1731) | MEASUREMENT RECORD over the clean `rustls/rustls@8f38b3d3af9c68af3edef58678f1d9086b597594` workspace (`ax prove --project <checkout>`, no subject edits): coverage `total=6263 addressable=17 verified=4 unknown=13 error=0`; addressability `named=2362 skipped=3901 (no-name-path=325, non-ident-element=541, impl-not-penultimate=1562, impl-owner-unaddressable=1450, impl-owner-malformed=23)`. Verified (4): `rustls::x509::DER_SEQUENCE_TAG`, `rustls::x509::DER_BIT_STRING_TAG`, `rustls::conn::receive::ALLOWED_CONSECUTIVE_EMPTY_FRAGMENTS_MAX`, `rustls::conn::receive::TrafficTemperCounters::MAX_CONSECUTIVE_HANDSHAKE_MESSAGES` (v2.13 family). Still refused fail-closed (13), by class: (a) projection place — `Deframer::processed`, `DecryptionState::read_seq`, `DecryptionState::has_decrypted`, `CommonState::is_handshaking`, `IoState::peer_has_closed`: `place kind 'Projection' outside the closed v1 grammar (plain locals only outside the checked-add pattern)`; (b) shared-ref receiver content projection — `Deframer::is_active`, `RootCertStore::len`, `RootCertStore::is_empty`: `Ref rvalue outside the closed v1.83 heap receiver shape (shared reborrow of one admitted heap handle only): projection 'Field' (Deref only; content reads fail closed)`, and for `RootCertStore::is_empty` `receiver type tag '&rustls::webpki::anchors::RootCertStore' is not an admitted heap handle shared reference`; (c) array field projection — `FragmentSpan::is_complete`: `tag projection field array outside the closed v1 grammar (Field 0 only)`; (d) named-lifetime signatures admitted at the signature stage but refused at the same shared-ref receiver body shape — `Reader::left`, `Reader::any_left` (v2.14); (e) unit return / aggregate — `TrafficTemperCounters::received_app_data`: `spec 'post' equality compares incompatible sorts - outside the closed grammar` and `rvalue kind 'Aggregate' outside the closed v1 grammar (Use/BinaryOp/Discriminant only)`; (f) cast in the boolean switch collapse — `rustls::server::tls13::client_hello::max_early_data_size`: `UnaryOp operator 'Cast' outside the boolean Switch collapse (Not or Neg(Wrap) only)`. These classes remain outside the closed grammar; no certificate is issued for them. Detail below |
| widening unsigned integer cast in the boolean Switch collapse (**v2.16** - issue #1731) | ADMITTED as an expression-tree erasure, not a new canonical form: inside the collapsed boolean/switch expression tree (`collapseRvalueToExpr`), a `UnaryOp Cast` whose payload is a `Scalar` pair of unsigned integer types (`U8`/`U32`/`U64`/`Usize`) with destination width >= source width (the measured rustls `configured as usize`, `U32 -> Usize`) is the identity on the operand expression — the closed Int domain represents every unsigned width as Int, so widening never changes the value. The operand must be a typed `Copy`/`Move` place whose decoded type matches the cast source type. Still refused fail-closed with named reasons: narrowing casts (`UnaryOp Cast <src> -> <dst> outside the boolean Switch collapse (widening unsigned integer casts only)`), signed/bool/float casts (`scalar type ... outside the closed v1 set`), non-Scalar cast payloads, and operand-type mismatches (`operand type does not match the cast source type`). Measured on the clean rustls checkout: `rustls::server::tls13::client_hello::max_early_data_size` (`if configured != 0 { configured as usize } else { 16384 }`) renders `fun configured => (if ¬ (configured = 0) then configured else 16384)` and is kernel-verified against the declared contract `result == configured || result == 16384` (cert `6adb3de20c7ab33b1f80cf6d7e56cbb5dddd770c6f18bfc6004dcb3b431a86bb`), taking the clean 17-target census to `verified=5 unknown=12 error=0` with that declared postcondition. Detail below |
| scalar comparison BinaryOps in straight-line bodies (**v2.17** - issue #1735) | ADMITTED: straight-line `BinaryOp` comparison forms `Eq`/`Ne`/`Lt`/`Le`/`Gt`/`Ge` on two same-sort/same-width closed unsigned integer operands (`u8`/`u32`/`u64`/`usize`) and `Eq`/`Ne` on two `bool` operands, with a bool-typed destination. `Ne` lowers to `irNot(boEq)`; integer ordering lowers to `boLt`/`boLe`/`boGt`/`boGe` on both INV-4 legs and to `bvslt`/`bvsle`/`bvsgt`/`bvsge` in the obligation SMT lowering. f64 pairs keep the exact IEEE-754 predicates (v1.12/v1.17/v1.32); opaque handles keep same-sort `Eq` only. Bool ordering, mixed sorts, mixed widths and non-bool destinations fail closed with named reasons (`scalar comparison form '<Form>' is not admitted: ...`). Detail below |
| user/associated scalar const operands (**v2.18** - issue #1736) | ADMITTED: a `Copy` of a `Global` `NamedConst` in a body resolves by its declared type: closed scalar integers (`u8`/`u32`/`u64`/`usize`) and `bool` resolve through the measured charon 0.1.281 `global_decls` shape to the typed literal operand (`ropConstant`) when the initializer function body is the closed shape (a `Const` literal, a const alias to another closed scalar const, or a lossless unsigned widening cast of a closed scalar const; alias chain depth bounded at 8). Module const paths (`[Ident..., Ident]`) and inherent-associated const paths (`[Ident..., Impl{Ty InherentImplBlock}, Ident]`) are admitted; `Static` globals, computed initializers, narrowing/signed casts, type mismatches and malformed paths fail closed under `integer/bool constant operand outside the closed scalar-const grammar: ...`. Existing f64 named-constant resolution (v1.24/v1.29) and diagnostics are unchanged. Detail below |
| measured rust-decimal 20-target census and remaining refused classes (**v2.19** - issue #1737) | MEASUREMENT RECORD over the clean `paupino/rust-decimal@e50f9eada3f43994a829b44b6ab81aa2db5c2f57` checkout (`AXIOM_STATE_DIR=<fresh state>` carrying `data/verification_scope.lock` (20 `rust_targets`) + `data/axiom.specs.json` (20 sidecar posts); `bin/ax prove --project <clean checkout> --fresh`, no subject edits): coverage `total=1086 addressable=20 guardAttempted=0 verified=2 unknown=18 error=0`, addressability `named=373 skipped=713 (no-name-path=338, non-ident-element=8, impl-not-penultimate=49, impl-owner-unaddressable=318)`, `done: verified=2/20 failed=0 unknown=18 error=0`, exit `1`, `runOutcome.verdict=INCONCLUSIVE`. Verified (2): `rust_decimal::constants::MAX_SCALE` (cert `ca6fedd20a9613c5345386559db4aabe7e25fef50263906069f8d80d550a61cd`), `rust_decimal::constants::SIGN_MASK` (cert `9e29bc23381b31a755a29e07290983760e59d01fa3b0249fffb63825fd2df144`) through the v2.13 zero-parameter const target family. Still refused fail-closed (18), by class: (a) computed const initializer — `rust_decimal::str::overflow_64`: `integer/bool constant operand outside the closed scalar-const grammar: const initializer outside the closed grammar (literal, const alias, or widening integer cast only)` (its v2.17 `Ge` comparison is now admitted; the blocker is the computed `WILL_OVERFLOW_U64` initializer `u64::MAX / 10 - u8::MAX as u64`); (b) 128-bit scalar — `rust_decimal::str::overflow_128`, `rust_decimal::ops::cmp::exceeds_96_bits`: `integer type 'U128' outside the closed v1 set (u8/u32/u64/usize only)`; (c) `Call` statement — `rust_decimal::ops::array::mul_part`, `rust_decimal::ops::array::sub_part`, `rust_decimal::decimal::Decimal::from_parts`: `statement kind 'Call' outside the closed v1 grammar (never silently dropped)`; (d) standalone `Assert` — `rust_decimal::decimal::flags`, `rust_decimal::constants::WILL_OVERFLOW_U64`: `Assert outside the checked-add pattern (the closed v1 grammar has no standalone assert)` (for `flags` the v2.18 const operands `SCALE_SHIFT`/`SIGN_SHIFT` now resolve and the remaining blocker is the shift `Assert`, replacing the old `named f64 constant operand` misdiagnosis); (e) projection place / aggregate — `rust_decimal::decimal::Decimal::scale`, `rust_decimal::decimal::Decimal::is_zero`: `place kind 'Projection' outside the closed v1 grammar (plain locals only outside the checked-add pattern)`; `rust_decimal::decimal::Decimal::serialize`: `return type: type shape 'Array' outside the closed v1 set (scalars and opaque ref/adt only)`; (f) `Ref` rvalue in the Switch collapse — `rust_decimal::decimal::Decimal::is_integer`: `rvalue kind 'Ref' outside the boolean Switch collapse (Use/BinaryOp/Discriminant/UnaryOp)`; (g) signed scalar — `rust_decimal::ops::cmp::rescale`: `integer scalar 'Signed' outside the closed v1 set (unsigned u8/u32/u64/usize only)`; (h) slice-typed parameter — `rust_decimal::ops::array::shl1_internal` (`bits`), `rust_decimal::str::write_digit_pair` (`buffer`): `type shape 'Slice' outside the closed signature type tag grammar` (the v1.37 named reason; the old `unresolved interned type id 90/35` intern error is gone); (i) const generics — `rust_decimal::ops::array::is_all_zero`: `generic parameter 'const_generics' outside the closed v1 grammar (monomorphic only)`; (j) feature-gated (`maths`) targets absent from the default extraction — `rust_decimal::ops::wide::upper_word_6`, `rust_decimal::ops::wide::cmp_data`: `function '...' not found in fun_decls` (not a capability gap). Negative controls: the lossless local clone of the lock-less upstream tree (no `Cargo.lock`) is refused before extraction (exit `3`, `rust lane preflight (fail-closed): subject input contract: Cargo.lock absent — v1 requires a Cargo crate (fail-closed)`) and no `Cargo.lock` is created in the subject; the measured checkout shows no tracked mutation and no `axiom.specs.json` write (`git status --porcelain --ignored` lists only the prepopulated ignored `!! Cargo.lock`). Detail below |
| typed read-only field projection over a shared reference (**v2.20** - issue #1731) | ADMITTED: a typed read-only field projection of one named field of a shared reference `&Owner` - the measured `Assign d <- Use(Copy Projection(Projection(Local self, Deref), Field [null, k]))` - lowers to the new canonical rvalue `rrvFieldRead(fieldReadOperand, fieldReadOwner, fieldReadName, fieldReadIndex, fieldReadRetType)` (additive wire tag `0x54`). The typed identity is derived from the real LLBC type tables, never from source text: the receiver local type must resolve to a `Ref` `Shared` of an `Adt` whose `type_decls` entry is a monomorphic named `Struct` (empty `types`/`const_generics` generics, every field named `is_positional: false`), the `Field [null, k]` index must be within `0..63` and within the struct field count, the field's LLBC `name` is the field identifier, the field's declared type must decode to a closed scalar (`u8`/`u32`/`u64`/`bool`), and the place's result type must equal that field type. The selector key `fieldSel|<owner nominal path>|<field identifier>` is the deterministic spelling owned by `rustFieldSelectorKey` / `rustFieldSelectorOwnerSupported` / `rustFieldSelectorFieldSupported` / `rustFieldSelectorKeySupported` in `src/core/trusted/rust_canonical.nim`. Both INV-4 legs lower the read to the same typed selector application `fieldSel|<owner>|<field>(receiver)`: the Nim leg (`fieldReadRvalueArm` in `src/verification/rust_extraction_agreement.nim`) requires the receiver place's declared tag to equal `&<owner>` and the Lean leg (`proofs/IR/RustReferenceExtractor.lean`, wire tag `0x54` + `.fieldRead` arm) reads the independent grammar. The closed spec grammar gains the typed term `field(<param>, <field>)`: the first argument must be a declared parameter of sort shared `&Owner`, the second a bare Rust field identifier; the term lowers through the same key function to the same IR call. The renderer binds each distinct `(owner, field)` selector key as an independent `(fieldSel_<mangled owner>_<field> : Int -> Int)` function parameter of the def and of the theorem (`fieldSel_rustls__msgs__deframer__Deframer_processed` for the measured rustls target; the `_<i>` suffix only on a mangling collision); the four straight-line skeleton hashes, the template allowlist and the family count are unchanged. Measured on the clean rustls checkout: `rustls::msgs::deframer::Deframer::processed` renders `def processed : (Int -> Int) -> Int -> Int := fun fieldSel_rustls__msgs__deframer__Deframer_processed self => (fieldSel_rustls__msgs__deframer__Deframer_processed self)` and is kernel-verified against the declared postcondition `result == field(self, processed)` (cert `...3d702faf5`, leanProposition `forall (fieldSel_... : Int -> Int) (self : Int), (0 <= self and self <= u64-max) -> ((processed fieldSel_... self) = (fieldSel_... self))`); the negative control `result == 0` renders the same template and is declined by the real Lean kernel (`omega could not prove the goal`, fail-closed `unknown`, no certificate). Honest limits: the read is an uninterpreted function of the receiver handle token in a record model - no address, aliasing, mutation or `UnsafeCell` semantics is claimed; the proof content is that the body reads exactly the declared field identity of the declared owner type and that distinct fields of the same owner are distinct functions (the wrong-field and constant specs do not verify); single-step named struct fields only - nested field chains, `&mut` receivers, variant downcast `Field [Some(v), k]`, `Index` and other projections, generic/positional/tuple/enum owners, field writes (projection destinations), index > 63, result type mismatch and non-scalar field sorts all fail closed with named reasons. Detail below |
| Cargo metadata authority, lock consistency proof and zero-footprint subject guard (**v2.21** - issue #1737) | HARDENING: the Rust lane's Cargo delegation is authoritative and output-neutral. Workspace discovery runs only `cargo metadata --no-deps --format-version 1 --locked --offline --manifest-path <root>/Cargo.toml`; the result must contain `"resolve": null` (a missing or non-null resolve key fails closed), `workspace_root` equal to the discovered root, duplicate-free `workspace_members`, a duplicate-free `workspace_default_members` subset of the members (decoded to member package names for diagnostics only; selection stays driven by the declared `rust_targets`), and `packages` exactly equal to the workspace members with unique package id/name/manifest_path and valid target-kind arrays. Physical paths stay runtime-only (never hashed into an identity projection). Cargo.lock consistency is delegated to `cargo update --workspace --locked --offline --manifest-path <root>/Cargo.toml` at preflight: exit 0 means consistent; a stale/out-of-sync lock (or a lock that would be created) is refused with INVALID_INPUT exit 3 and a named reason; timeout/unspawnable, a lock format newer than the cargo in use, a malformed manifest/lock and an offline-unavailable registry cache are separate named fail-closed reasons. The probe must leave Cargo.lock and Cargo.toml byte-identical (self-check). A cargo executable absent from PATH stays advisory per the productization contract (the lane's extraction gate owns the unknown-only exit 1; no certificate can be issued without cargo). Before/after subject footprint snapshots (Cargo.lock presence+sha256, Cargo.toml sha256, full tree status: git status --porcelain --untracked-files=all --ignored plus git diff HEAD, or a walkDirRec content digest for non-git roots) are captured before preflight, after preflight, after extraction and after the sweep; any drift fails closed with INVALID_INPUT exit 3 and a named reason, no report and zero minted certificates (pre-issuance guard plus vault rollback on post-sweep drift). Honest limits: the offline registry cache must contain external dependencies; cargo >= 1.71 (workspace_default_members) and a lock-format-compatible cargo (v4 lock: modern cargo) are required; the preflight advisory for absent cargo means a stale lock is then caught by charon cargo --locked at extraction (unknown-only exit 1). Detail below |
| certificate vault key binding for same-body targets (**v2.22** - issue #1731) | FIX (vault/manifest namespace, not a new capability): two rustls const targets `ALLOWED_CONSECUTIVE_EMPTY_FRAGMENTS_MAX` and `TrafficTemperCounters::MAX_CONSECUTIVE_HANDSHAKE_MESSAGES` have identical canonical body literal `32`, so they share `irHash` and the pre-fix vault file `<irHash>.json` plus the manifest row keyed by `irHash` collapsed to one entry (the last write overwrote the first; the runtime manifest kept two rows pointing at the overwritten body). The certificate vault filename and manifest row key are now the composite vault key `sha256Hex(irHash & modulePath & functionName)`, stamped as `certificateVaultContract: "certvault-v1"` + `certificateVaultKey` after `identityDigest` is computed (13-field identity projection unchanged; both fields are covered by the Ed25519 attestation). `irHash` is not redefined. Dual-read: a pre-fix body (no marker) under `<irHash>.json` still verifies and exports; a marker body under `<irHash>.json` fails closed. Measured on the two-target subset run: two vault files (keys `857982fd...`, `1d67b6dc...`), two manifest rows, two distinct `identityDigest` values; a copy of target A's body under target B's filename fails `ax cert verify`; the pre-fix single-file vault still verifies and exports. Detail below |
| typed read-only field projection correction (**v2.23** - issue #1731) | CORRECTION over the v2.20 row (admission grammar and limits unchanged): the canonical rvalue now carries the structured typed identity `RustFieldReadIdentity` derived from the Charon LLBC type tables rather than a source-spelled tuple. `rrvFieldRead(fieldReadOperand, fieldReadIdentity, fieldReadRetType)` where `fieldReadIdentity` holds `ownerType` (rtyAdt owner referent), `receiverType` (the shared rtyRef `&<owner>`), `ownerAdtId` (the LLBC `type_decls` index / `Adt.id`, bounded by `rustFieldSelectorMaxOwnerDeclId`), `fieldName` (LLBC Struct field identifier at the path), `fieldPath` (closed single-step layout path `[k]`, depth `rustFieldSelectorMaxFieldPathDepth = 1`, index <= 63) and `fieldType` (declared LLBC field sort decoded from `type_decls`, closed scalar u8/u32/u64/bool); `fieldReadRetType` must equal `fieldType` exactly. Canonical validation re-checks every component and re-checks the receiver parameter declared type is a shared reference whose type tag equals `receiverType.typeTag`, and the extraction agreement (Nim and Lean legs) re-checks the same identity independently. The wire is additive on wire version 3 as the NEW tag `0x55` (payload operand + type ownerType + type receiverType + u64 ownerAdtId + str fieldName + u64 pathLen + u64 step* + type fieldType + type retType); the legacy v2.20 tag `0x54` is reserved and rejected by the v2.23 decoder (fail-closed). The closed spec grammar adds the dotted selector `<receiver>.<field>` / `<receiver>.<a>.<b>` (at most two segments, `self.processed` for the measured target): the receiver must be a declared shared reference `&Owner` parameter, at most one field step matches the body-read path cap, and the selector must match one admitted body-read identity collected from the canonical body (receiver place, receiver tag, owner tag, field name, single-step path within the index cap, owner type_decls id cap and declared scalar sort; zero or conflicting matches fail closed). The legacy term `field(<param>, <field>)` is retained but now requires the same admitted identity match. Parse-time rejection when no admitted body-read identity matches (a wrong field name, a different owner tag, a `&mut` receiver or a value receiver fail closed with named reasons) and kernel decline for the parseable constant claim. Measured on the clean rustls checkout with the built `bin/ax` and the declared postcondition `result == self.processed`: `rustls::msgs::deframer::Deframer::processed` is kernel-verified and issues a fresh certificate (cert sha256 `5cd0...` vault file / `...d702faf5` irHash, LLBC `type_decls[154]` `Deframer` field 3 `processed`); the wrong-field controls `result == self.head` and `result == self.read_seq` fail at spec decode (`error`, no certificate) and the constant control `result == 0` is declined by the real Lean kernel (`omega could not prove the goal`, `unknown`, no certificate). Honest scope: the certificate proves the body reads the declared typed field identity of the declared owner type and that distinct fields of the same owner are distinct uninterpreted functions in the record model; a pure getter proof is definitional by nature (it is not a substantive computation proof), and no address, aliasing, mutation, borrow or `UnsafeCell` semantics is claimed. Detail below |
| fixed-size array parameter type admission (**v2.24** - issue #1784) | ADMITTED at the SIGNATURE GATE as an opaque fixed-array value handle: the measured charon 0.1.281 `TyKind::Array(elem, len, sized)` payload (a three-element array `[elemTy, constLen, sizedTrait]`) decodes when elemTy is one closed scalar (`u8`/`u32`/`u64`/`bool`), constLen is an integer constant of a closed unsigned type decoding to an exact element count in `1..rustArrayMaxLen` (1024), and sizedTrait is `null` or an exact two-key `{kind, trait_decl_ref}` payload resolving to the builtin `Sized` trait (`BuiltinOrAuto` `"Sized"`). The declaration path, `has_errors == false`, empty regions, and the single element-type generic are checked; the parent `MetaSized` ref and its measured vtable shape are checked independently. The structural identity rides the new canonical kind `rtyArray` whose `typeTag` carries the closed SSOT spelling `[<elem>;<count>]` (`rustArrayTypeTag` / `rustArrayTagParse` in `src/core/trusted/rust_canonical.nim`); the wire is additive on wire version 3 as type kind code `5` (standard width/signedness triple plus the str typeTag, exactly like the rtyRef/rtyAdt kind payloads), read independently by the Lean leg (`RType.arrayT` + `arrayTagSupported` in `proofs/IR/RustReferenceExtractor.lean`). An array-typed parameter is an OPAQUE width-64 token with a full-range precondition (the rtyRef/rtyAdt/rtyFloat discipline): identity-only, NO element semantics, no dereference, no aliasing, no mutation. Still refused fail-closed with named reasons: every other element kind (f64, signed, ADT, Ref, nested Array), a non-integer or out-of-range length constant, a non-Sized trait bound, a malformed payload, and arrays nested as `Ref` referents or ADT type arguments (the type-tag grammar admits Scalar/Adt/Ref only). Body element reads (`Index` place projections), array locals/returns, aggregates and calls are NOT admitted by this row - they land in the element-reads slice of issue #1784. Detail below |
| `u8`, `u32`, `bool` | allowed **subject to width representation** (Axiom IR is `irtBitVec64` only — see `src/core/trusted/axiom_ir_types.nim:17`; use width-uniform Int-domain specs with range preconditions) |
| `bool` expressions (**v1.4** — `feat/rust-escape-slice`) | `bool` parameters/returns ADMITTED; binary forms `Eq`, `Lt`, `And`, `Or` (`rwcBinOpEq=1`/`Lt=2`/`And=3`/`Or=4` — `src/verification/rust_ast_wire.nim:128-131`); `if`/`&&`/`||` ADMITTED only through the measured `Switch` collapse (`src/verification/llbc_to_canonical.nim:1066-1100,:1410`); Bool has no IR sort of its own — it is embedded as the Int value `ite(prop,1,0)` (`proofs/IR/RustReferenceExtractor.lean:450-452,:603-610`; `src/cli/rust_lane_cli.nim:177-195`); `rust_ast_wire` version 3 adds tags `rwExpr=0x24`/`rwExprOperand=0x25`/`rwExprBinaryOp=0x26`/`rwExprIte=0x27` (`src/verification/rust_ast_wire.nim:112-116`, version `3` at `:95`). Honest limit: ONLY the measured `Switch` shapes collapse; every other `Switch`/control-flow shape still fails closed (detail below) |
| enum tag via anonymous `&self` (**v1.5** — `feat/serde-json-stage2b-grammar`) | ADMITTED only as an opaque discriminant read: an anonymous shared-reference parameter (`Ref` with `Shared` mutability; the measured `&self`) is erased to `u64`; the sole admitted projection is `Deref` then `Field 0` (the measured `self.n`), whose value is `Discriminant(self)` and canonicalizes to a copy of the base local. `PlaceMention`/`Borrowck(FakeRead)` validate the same tag place and emit no value. A non-negative integer `Switch` discriminant (`Isize`/`I8`/`I16`/`I32`/`I64`) collapses to equality conditions grouped per target and nested `ite`; the measured `Borrowck`+`UndefinedBehavior` fallback is bottom and totalized to the continuation (sound refinement; v1.6: a bool `true` continuation totalizes to bool `false`). Honest limits: no payload, pointer/aliasing, `&mut`, named-lifetime, signed/negative-discriminant, or general memory semantics; the certificate claims only the tag/discriminant property, never the reference address. Bool one-pattern `Switch` keeps the v1.4 `and`/`or`/bare-cond shape. Detail below |
| `u64` (usize on the pinned x86_64 target) | **v1.2 — boundary + discharged-obligation `+`** (`work/u64-add-2026-11-02`): params/returns/constant values of width 64 are ADMITTED over the FULL domain `[0, 2^64−1]` — the IR literal representation is an explicit TWO-PART form: `IRExpr.litVal: int64` keeps the signed domain `[−2^63, 2^63−1]` (canonical signed reading — `src/core/trusted/axiom_ir.nim:90`) and the `irLit` node gains a separate u64-domain representation for `[2^63, 2^64−1]`; a value ≥ 2^63 lives ONLY in the u64-domain representation, never reinterpreted into `litVal`. Wire: the IR binary codec adds tag `0x0F` = `irLitU64` (8 bytes little-endian, direct) and invalidates the legacy `0x01` tag whenever the value's high bit would be set; `rust_ast_wire` moves version 1→2 with an 8-byte domain code (0=signed, 1=unsigned) — old decoders fail closed on both the Nim and the Lean sides. plain `+` on width-64 operands is ADMITTED where the no-overflow obligation is discharged — stated in the equivalent form `lhs+rhs ≤ 18446744073709551615` (≡ `lhs+rhs < 2^64`), discharged through the same obligation channel as u8/u32 and encoded soundly as the 65-bit zero-extend + unsigned `bvule` comparison of the §4 note (admission clause on the plain `+` row below). The discharge's extraction witness (`AddChecked` + `Assert{Overflow}`) holds under the DEFAULT charon flags and the default dev build profile (`charon cargo` builds like `cargo build` — overflow-checks on); release-profile `+` and `wrapping_*` share the `Add(Wrap)` encoding and are INDISTINGUISHABLE, so neither is admitted (rows below). Overflow-REACHABLE inputs remain out-of-subset per §3 (build-profile discretion — unchanged by this row) |
| plain `+` | allowed only where the overflow obligation is discharged (`spOverflowObligationDischarged` — see `docs/spec/semantic_profile_verified_semantics.md:54-56`). On width-64 operands ADMITTED under the same discharge requirement (v1.2 — `work/u64-add-2026-11-02`; u8/u32 policy unchanged): the obligation is stated in the equivalent form `lhs+rhs ≤ 18446744073709551615` (≡ `lhs+rhs < 2^64`) and encoded soundly as a 65-bit zero-extend + unsigned `bvule` comparison against width-accurate constants (`src/core/trusted/private/ir_to_smt_chunk3.nim` — §4 note). The honest limit is unchanged — NO sound BV64-native substitute exists (a wrapped `boAdd` cannot witness the mathematical overflow; `boLe(boAdd(l,r),2^64−1)` passes on wrapped sums — unsound); the 65-bit zero-extend encoding IS the sound substitute. Wraparound/checked semantics for u64 (the `boRem` path per below) remain the declared follow-up — IR literal-domain widening has landed in v1.2, removing the int64-domain wall; the producer's named width-64 wall rejection reason (`src/verification/llbc_to_canonical.nim` — "…unrepresentable in the IR literal domain (int64)…") is PRESERVED in the source for regression tracking, but the width-64 path no longer emits it |
| `wrapping_add` | EXCLUDED from v1 — exclusion reason (v1.2, `work/u64-add-2026-11-02`) is ENCODING INDISTINGUISHABILITY + scope choice, NOT implementability: the extraction witness for checked `+` is `AddChecked` under the DEFAULT charon flags (default dev build profile — overflow-checks on), while release-profile `+` and `wrapping_*` share the `Add(Wrap)` encoding and are INDISTINGUISHABLE — therefore neither is admitted. The `boRem` wraparound path remains feasible (see below — scope choice, not an open impossibility) |
| `checked_add` | EXCLUDED until Result/Option return semantics are modeled (Lean `Certified` has no variant — `proofs/IR/Denotation.lean:124-141`) |
| unsupported arithmetic/flow | UNKNOWN / fail-closed |

**v1.4 collapse rules and honest limit (`feat/rust-escape-slice`).** The
measured `Switch` shape admits exactly ONE bool pattern per `Switch` (the
fallback is the other side) and normalizes `ite(cond,true,e) → or(cond,e)`,
`ite(cond,e,false) → and(cond,e)`, `ite(cond,true,false) → cond`
(`iteNormalize` — `src/verification/llbc_to_canonical.nim:1308-1321`). The
`not`-needing shape `ite(cond,false,true)`, integer patterns outside the v1.5
non-negative discriminant set, `Panic` or any other statement kind inside a
collapsed branch, a `Switch` after a return-place assignment, and a return
place assigned before a non-nil continuation all fail closed
(`src/verification/llbc_to_canonical.nim:1078-1098,:1303-1394`). Measured real
subject (serde_json v1.0.154, charon 0.1.281): `serde_json::read::is_escape`
verified — canonical `or(eq(ch,34), or(eq(ch,92), and(inc, lt(ch,32))))`, IR
`ite(or(...),1,0)`, wire 776 B, INV-4 `eaAgree` digest
`39dacdaedb5f19cd96fdcd989256bb00878bf6f5ba3eb25d5e78f136ebdb0f7c` (recorded as
`irHash` — `experiments/serde-json-escape-slice-2026-11/runs/run1/cert_is_escape.json`);
`is_zero` = `and(eq(a,0), eq(b,0))`, digest
`7a911fce690198b5e0d9522d310bcd30a128ba45b34001ddc9c6f74ae2267013`. The
spec-side grammar (`||`, `&&`, `<`, `==`, `+`, parentheses, `true`/`false`,
non-negative integer literals) types bool explicitly (`sort` + `isProp`), so
`result == (bool expr)` lowers to `irEq(result, ite(prop,1,0))` — the same
embed the body derivation uses (`src/cli/rust_lane_cli.nim:177-195,:373-380`).
The issued certificate's `leanProposition` carries the Bool-as-Int result
directly: `∀ (ch : Int) (including_control_characters : Int), ((0 ≤ ch) ∧ (ch < 256)) →
((0 ≤ including_control_characters) ∧ (including_control_characters < 2)) →
((is_escape ch including_control_characters) = (if (((ch = 34) ∨ (ch = 92)) ∨
((including_control_characters = 1) ∧ (ch < 32))) then 1 else 0))`
(`cert_is_escape.json`).

**Certificate scope for this measured subject (issue #1126).** The `verified`
status above is the Lean-only `certLeanVerified` tier: the proposition is a
theorem about the rendered canonical model, the Rust → LLBC → canonical
translation is assumed (declared trust boundary), no Z3/CHC/CEGAR/k-induction
ran, and Lean-only evidence is not VKD-admissible
(`docs/spec/evidence_calculus.md` I3). It is not dual assurance and not a
whole-function Rust correctness claim; the experiment records the exact scope
(`experiments/serde-json-operational-slice-2026-12/ACCEPTANCE.md` §3.1).

**v1.5 enum-tag rules and honest limit (`feat/serde-json-stage2b-grammar`).**
The producer admits an anonymous shared `&self` only as a tag value:
`requireMonomorphic` accepts a `regions` entry whose `name` is null and rejects
named lifetimes; `decodeTypePayload` erases a `Ref` with `Shared` mutability and
a NULL referent to `u64` (the anonymous `&self` shape; a `Ref Shared T` with a
typed referent is an opaque `rtyRef` handle since the issue #977 typed shared
reference row, and v1.7 admits `&mut` as an opaque typed handle; other
mutabilities fail closed); and
`decodeTagPlace` admits exactly `Projection(Projection(Local, "Deref"),
Field 0)` — the measured `self.n`. `Discriminant` of that place canonicalizes to
a copy of the base local, so the canonical carries no pointer, payload, or
aliasing state. `PlaceMention` and `Borrowck(FakeRead)` validate the same tag
place and emit no value; any other `PlaceMention`/`Borrowck` is rejected.
`UndefinedBehavior` is bottom; a non-nil continuation totalizes the measured
enum fallback because any value refines UB. A non-negative integer `Switch`
pattern (`Isize`/`I8`/`I16`/`I32`/`I64`, parsed through the full u64 domain)
becomes an equality condition, patterns sharing a target are grouped with
`or`, and distinct targets become nested `ite`s. Negative/non-integer patterns,
`SwitchInt`, `Call`, `Loop`, `Assert`, and `Panic` in a collapsed branch remain
out-of-subset. The one-bool-pattern collapse keeps the v1.4
`or`/`and`/bare-cond normalization; the v1.5 integer path does not change it.

This row claims ONLY the discriminant/tag property, never reference identity,
aliasing, payload layout, or memory access. A certificate for an `&self` method
is sound for a postcondition over the erased tag; it is not a whole-object
semantics claim. Measured real subject (serde_json v1.0.154, charon 0.1.281,
default features): `serde_json::number::Number::is_f64` — source variant read
`N::Float` at tag 2 and `N::PosInt | N::NegInt` at tags 0/1; canonical body
`ite(or(eq(self,0), eq(self,1)), false, eq(self,2))` (the Prop else-branch
lowers to `ite(eq(self,2), 1, 0)` in the Bool-as-Int IR);
certificate `leanProposition`:
`∀ (self : Int), ((0 ≤ self) ∧ (self ≤ 18446744073709551615)) →
((is_f64 self) = (if (self = 2) then 1 else 0))`; `irHash`
`10de965fc10678a31e22b765dc27739f50f4b88acf7de649ae512ba531428039`;
`propositionHash`
`3e732ab7aea46a54a520e68d5daa3684936c0379ed885bc64df9f4adcc959a5f`
(`experiments/serde-json-stage2b-2026-12/runs/default/cert_is_f64.json`).

**v1.6 UB fallback bool refinement and the measured `is_u64`
(`workstream/980-is-u64-ub-refinement`).** The v1.5 collapse totalizes a measured
`Borrowck`+`UndefinedBehavior` fallback to the continuation. v1.6 fixes the bool
boundary of that totalization: when the fallback is UB and the continuation is
the bool constant `true`, the collapsed accumulator is the bool constant
`false`; any value refines UB, so this is a sound refinement, not an extra
semantic claim. `iteNormalize` also folds an all-false ite to `false`; the
`not`-needing `ite(c,false,true)` shape remains out-of-subset and fails closed
(`src/verification/llbc_to_canonical.nim`
— `iteNormalize` at `:1308`, `evalCollapseSwitch` UB fallback at `:1631`).
Measured real subject (same identity): `serde_json::number::Number::is_u64` —
source `N::PosInt(_) => true`, `N::NegInt(_) | N::Float(_) => false`; canonical
bool body `eq(self,0)` (Bool is the Int embed `ite(eq(self,0),1,0)`); the
certificate's `leanProposition` is the implication from
`∀ (self : Int), ((0 ≤ self) ∧ (self ≤ 18446744073709551615))` to
`((is_u64 self) = (if (self = 0) then 1 else 0))`; `irHash`
`a00f077bedac3a4f936b2826dd2e2b44cd280d01e735f4053172cc561037ac49`;
`propositionHash`
`07ad771a82ad3e9e5abd22bf48b88e33cc98604f8ac81f900f72c8eea09dc5a9`
(`experiments/serde-json-ub-bool-refinement-2026-12/runs/default/cert_is_u64.json`).

**v1.7 opaque Ref/ADT signature handles and `usize` (issue #977).** The
canonical type grammar adds two opaque kinds: `rtyRef` for a mutable reference
(`Ref` with `Mut` mutability and a required referent type; the canonical tag is
`&mut <referent tag>`) and `rtyAdt` for an ADT value (the canonical tag is the
structural nominal spelling from `type_decls`, e.g.
`core::option::Option<(usize, usize)>`; Ident paths recurse through type
arguments, tuple builtins use `(A, B)`, lifetime and const generics must be
empty, and nesting is capped at depth 6 with a 512-char tag cap). `Usize`
scalars decode to the width-64 unsigned type on the pinned x86_64 target, and
`Usize` integer constants are accepted at width 64. Both opaque kinds map to
the single IR Int token sort (`irtBitVec64`) with the width-64 type-derived
range precondition `0 <= p <= 2^64 - 1`, and the spec grammar admits ONLY
identity `==` and its complement `!=` between two opaque handles of the same
kind and tag. Constants
of opaque types, arithmetic, `<`, cross-tag comparison, dereference, field or
payload projection, variant construction/match, mutation, and aliasing remain
fail-closed (the lean template family, `rust_ast_wire` kind codes 2/3, and the
Lean reference extractor are extended in lockstep; old wire readers reject the
new kind codes). The `Ref Shared` tag erasure to `u64` for the anonymous
null-referent `&self` shape is byte-identical to v1.5, including its Stage 2B
certificates; a `Ref Shared T` with a typed referent is now the opaque `rtyRef`
handle `&<T>` (the typed shared reference row above). Honest limits: an opaque handle
certificate is a token-model claim (identity/copy/move/return and independent
properties), never a claim about the reference address, pointee contents, ADT
payload, or alias state. Measured on serde_json v1.0.154: the typed
`parse_line_col(&mut String) -> Option<(usize, usize)>` signature is now
admitted and the target fails closed at the body `Ref` rvalue rather than at
signature decoding; the body still needs the `Call`/`Loop`/String work tracked
by #983/#985/#986. Synthetic fixtures in
`tests/unit/test_llbc_to_canonical.nim` prove an opaque `Option<(usize, usize)>`
identity and a `&mut String` signature through canonical, wire round-trip,
spec decoding, and the closed-template renderer.

**v1.8 f64 bit-pattern token (issue #984).** The producer admits exactly the
LLBC scalar `{"Scalar":{"Float":"F64"}}` as `rtyFloat` (width 64, unsigned,
empty `typeTag`); every other float width (`F16`/`F32`/`F128`) fails closed
with a named `rceUnsupportedGrammar` reason. `rtyFloat` maps to the single
IR Int token sort (`irtBitVec64`) with the type-derived width-64 range
precondition `0 <= p <= 2^64 - 1`, mirroring the v1.7 opaque handles; the
wire codec adds additive type kind code 4 (no tag string, version 3 and the
kind 0/1/2/3 encodings unchanged), the Lean reference extractor decodes the
same kind, and `rust_obligation_render` / `rust_extraction_agreement` carry
the same range precondition. The spec grammar admits equality `==` and its
complement `!=` between two `f64` values (bitwise identity in v1.8; v1.12
supersedes f64 equality with the IEEE-754 equality semantics below; v1.9 adds
the `is_finite(...)` predicate, v1.10 adds the `is_nan(...)` predicate, and
v1.11 adds `is_infinite(...)`, v1.13 adds `is_sign_negative(...)`, v1.15
admits IEEE-754 ordering (`<`, `<=`, `>`, `>=`) in specs, v1.16 adds
`is_sign_positive(...)`, v1.18 adds the `is_normal(...)` and `is_subnormal(...)`
predicates, v1.19 adds the f64-returning `abs` intrinsic, v1.20 adds the
bit-pattern reinterpretations `to_bits` / `from_bits`, v1.21 admits exactly
representable finite decimal float literals without any rounding step, v1.22
admits exact decimal float literals on the spec side (the one shared exact
conversion), v1.23 adds the `copysign(x, y)` intrinsic, v1.50 admits correctly
rounded decimal f64 literals on both the producer and the spec side (round to
nearest, ties to even; overflow and underflow-to-zero fail closed), v1.51
closes the sidecar spec coverage of the last two admitted f64 fixture
subjects, v1.52 adds the collapsed expression-tree f64 `is_nan` intrinsic
(`rexIsNan`, wire tag `0x40`), v1.53 adds the collapsed expression-tree f64
`is_infinite` intrinsic (`rexIsInfinite`, wire tag `0x42`), v1.54 adds the
collapsed expression-tree f64 `is_sign_negative` intrinsic
(`rexIsSignNegative`, wire tag `0x43`), v1.55 adds the
collapsed expression-tree f64 `is_sign_positive` intrinsic
(`rexIsSignPositive`, wire tag `0x44`), v1.56 adds the
collapsed expression-tree f64 `is_normal` intrinsic
(`rexIsNormal`, wire tag `0x45`), v1.57 adds the
collapsed expression-tree f64 `is_subnormal` intrinsic
(`rexIsSubnormal`, wire tag `0x46`), and v1.17
admits IEEE-754 body ordering in the body, below);
overflowing or underflowing float constants (for example `1e309` or `1e-400`),
string literals that are not finite decimal numbers, `+`, mixed
`f64`/integer comparisons, and bool combinators over `f64`
remain fail-closed (`rceUnsupportedGrammar` or a spec-decode failure, never a
vacuous proof). Honest limits: this is an opaque bit-pattern token
model, not an IEEE-754 arithmetic or rounding semantics; in v1.8 two
bit-identical NaN payloads compared equal and every other pattern inequality
was bitwise (v1.12 replaces f64 equality with the IEEE-754 predicate below).
`as_f64`/`from_f64` bodies and `float_roundtrip` (C4) remain follow-up work
requiring real floating-point operations and #986/#985 body support. Synthetic
fixtures in `tests/unit/test_llbc_to_canonical.nim` prove `f64` identity and
constant-bool signatures through canonical, wire round-trip, spec decoding,
the closed-template renderer, and the Nim/Lean INV-4 byte-equal IR differential
(environment-gated on the built `proofs/.lake` library).

**v1.9 IEEE-754 `f64::is_finite` (issue #984, first capability slice).** The
producer admits exactly ONE `Call` statement shape - the measured intrinsic
call `x.is_finite()` (charon 0.1.281): a `Regular{kind: {Fun: i}}` target whose
`fun_decls[i]` is the opaque `core::f64::<impl f64>::is_finite` (name path
`[Ident core, Ident f64, Impl{Ty InherentImplBlock skip_binder=F64}, Ident
is_finite]`, body `"Opaque"`, signature safe/Rust/non-variadic with
`inputs=[F64]` and `output=Bool`), one f64-typed argument, a bool-typed
destination, `safety: Inherit`, and an `on_unwind` of `UnwindResume`-only
statements. It lowers to the new canonical rvalue `rrvIsFinite(operand)`
(the operand must be an f64 place; a constant operand is rejected at
canonical validation and a non-f64 place fails closed in both IR derivations;
float constants remain rejected at this slice; v1.37 below later admits an
exact f64 constant argument). Every other `Call` - any other callee, arity, generic arguments,
safety, unwind shape - fails closed with the historical
`statement kind 'Call' outside the closed v1 grammar (never silently dropped)`
reason text; the `is_nan` intrinsic was NOT admitted in v1.9 (v1.10 admits
it below). The wire
codec adds additive rvalue tag `0x28` (one operand; version 3 and every
existing tag encoding byte-identical; older readers reject the unknown tag
with `rweUnsupportedKind`). Both INV-4 legs lower `rrvIsFinite` to the SAME
IR tree - the exact IEEE-754 binary64 finiteness predicate over the width-64
bit-pattern token: TRUE iff exponent bits 52..62 are NOT all ones (the sign
bit and the fraction are irrelevant). Over the token domain `[0, 2^64-1]`
the finite patterns are exactly `x < 0x7FF0000000000000` or
`0x8000000000000000 <= x < 0xFFF0000000000000`, stated with UNSIGNED
less-than (`boLtU` / `bvult`) so the SMT lowering is the bit-pattern test,
never a signed reading; `0x8000000000000000 <= x` is
`not (x < 0x8000000000000000)`. Only linear integer arithmetic and boolean
connectives are used, so the rendered obligation stays inside the closed
`omega` template family and the SMT path (`irExprToSmt` -> `bvult`/`and`/`or`/
`not`) agrees with the Lean lowering (`<`, `and`, `or`, `not` over `Int` on the
range-restricted domain). The closed spec grammar gains the single predicate
call `is_finite(<f64 term>)` (operand sort must be `rtyFloat`; `is_finite` on
an integer/bool/constant operand fails closed), composing with `==`, `!=`,
`!`, `&&`, `||` and parentheses. Honest limits: the predicate is admitted in
a straight-line body; the call's result cannot be consumed by any admitted
control-flow form, and a `Switch` whose collapsed arms carry a FLOAT LITERAL is
still rejected by the v1.8 float-constant rule at this slice even when its
scrutinee is the admitted call (measured: `is_finite_then_id`, `if
x.is_finite() { x } else { 0.0 }`, fails closed on `0.0`; admitted later by
v1.49 below). `is_nan` and `is_infinite` were NOT
admitted in v1.9 (v1.10/v1.11/v1.13 admit them below and v1.15 admits spec
ordering below); every other float operator (including body ordering),
arithmetic, rounding, and float literal remain fail-closed; the
certificate is a bit-pattern predicate claim, never an IEEE-754 arithmetic or
rounding claim. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281) drives
`is_finite_f` through producer -> canonical -> wire -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance, with the SMT
semantics of the predicate proven against z3 for 0, -0, subnormals, max
finite, +-infinity and NaN patterns (finite/Inf/NaN controls) plus a
not-vacuous negative control (a wrong expected value is SAT). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.10 IEEE-754 `f64::is_nan` (issue #984, second capability slice).** The
producer admits exactly ONE additional `Call` statement shape - the measured
intrinsic call `x.is_nan()` (charon 0.1.281) - alongside the v1.9
`is_finite` shape. The callee check is the same closed predicate with the
final name segment `is_nan`: a `Regular{kind: {Fun: i}}` target resolving
through `fun_decls[i]` to the opaque `core::f64::<impl f64>::is_nan` (name
path `[Ident core, Ident f64, Impl{Ty InherentImplBlock skip_binder=F64},
Ident is_nan]`, body `"Opaque"`, signature safe/Rust/non-variadic with
`inputs=[F64]` and `output=Bool`), one f64-typed argument, a bool-typed
destination, `safety: Inherit`, and an `on_unwind` of `UnwindResume`-only
statements. It lowers to the new canonical rvalue `rrvIsNan(operand)` (the
operand must be an f64 place; a constant operand is rejected at canonical
validation and a non-f64 place fails closed in both IR derivations; float
constants remain rejected at this slice; v1.37 below later admits an exact
f64 constant argument). Every other `Call` - any other callee (for
example `is_sign_negative`), arity, generic arguments, safety, unwind shape -
still fails closed with the historical
`statement kind 'Call' outside the closed v1 grammar (never silently dropped)`
reason text. The wire codec adds additive rvalue tag `0x29` (one operand;
version 3 and every existing tag encoding byte-identical; older readers reject
the unknown tag with `rweUnsupportedKind`). Both INV-4 legs lower `rrvIsNan`
to the SAME IR tree - the exact IEEE-754 binary64 NaN predicate over the
width-64 bit-pattern token: TRUE iff exponent bits 52..62 are all ones AND
fraction bits 51..0 are non-zero (the sign bit is irrelevant). Over the token
domain `[0, 2^64-1]` the NaN patterns are exactly
`0x7FF0000000000001 <= x < 0x8000000000000000` or `0xFFF0000000000001 <= x`,
stated with UNSIGNED less-than (`boLtU` / `bvult`) so the SMT lowering is the
bit-pattern test, never a signed reading; both lower bounds are
`not (x < lo)` so `+-infinity` stays excluded. Only linear integer arithmetic
and boolean connectives are used, so the rendered obligation stays inside the
closed `omega` template family and the SMT path (`irExprToSmt` ->
`bvult`/`and`/`or`/`not`) agrees with the Lean lowering (`<`, `and`, `or`,
`not` over `Int` on the range-restricted domain). The closed spec grammar
gains the single predicate call `is_nan(<f64 term>)` (operand sort must be
`rtyFloat`; `is_nan` on an integer/bool/constant operand fails closed),
composing with `==`, `!=`, `!`, `&&`, `||` and parentheses (and with
`is_finite(...)`). Honest limits: the predicate is admitted in a straight-line
body; the call's result cannot be consumed by any admitted control-flow form,
and a `Switch` whose collapsed arms carry a FLOAT LITERAL stays rejected by the
v1.8 float-constant rule at this slice (measured: `is_finite_then_id` fails
closed on `0.0`; admitted later by v1.49 below). v1.11 admits `is_infinite`
and v1.13 admits `is_sign_negative` below;
every other float operator (including body ordering), arithmetic, rounding,
and float literal remain fail-closed (spec ordering is admitted by v1.15
below);
the certificate is a bit-pattern predicate claim, never an IEEE-754 arithmetic
or rounding claim. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281) drives `is_nan_f`
through producer -> canonical `rrvIsNan` -> wire `0x29` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance, with the SMT
semantics of the predicate proven against z3 for quiet/signaling positive and
negative NaN, `+-infinity`, `+-0`, subnormals, max finite, and the NaN
transition patterns plus a not-vacuous negative control (a wrong expected
value is SAT). Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.11 IEEE-754 `f64::is_infinite` (issue #984, third capability slice).**
The producer admits exactly ONE additional `Call` statement shape - the
measured intrinsic call `x.is_infinite()` (charon 0.1.281) - alongside the
v1.9 `is_finite` and v1.10 `is_nan` shapes. The callee check is the same
closed predicate with the final name segment `is_infinite`: a
`Regular{kind: {Fun: i}}` target resolving through `fun_decls[i]` to the
opaque `core::f64::<impl f64>::is_infinite` (name path `[Ident core, Ident
f64, Impl{Ty InherentImplBlock skip_binder=F64}, Ident is_infinite]`, body
`"Opaque"`, signature safe/Rust/non-variadic with `inputs=[F64]` and
`output=Bool`), one f64-typed argument, a bool-typed destination, `safety:
Inherit`, and an `on_unwind` of `UnwindResume`-only statements. It lowers to
the new canonical rvalue `rrvIsInfinite(operand)` (the operand must be an f64
place; a constant operand is rejected at canonical validation and a non-f64
place fails closed in both IR derivations; float constants remain rejected at
this slice; v1.37 below later admits an exact f64 constant argument).
Every other `Call` - any other callee, arity, generic arguments, safety, unwind
shape - still fails closed with the historical `statement kind 'Call' outside
the closed v1 grammar (never silently dropped)` reason text (v1.13 admits one
more measured callee, `is_sign_negative`, below). The wire codec adds additive
rvalue tag `0x2A`
(one operand; version 3 and every existing tag encoding byte-identical; older
readers reject the unknown tag with `rweUnsupportedKind`). Both INV-4 legs
lower `rrvIsInfinite` to the SAME IR tree - the exact IEEE-754 binary64
infinity predicate over the width-64 bit-pattern token: TRUE iff exponent
bits 52..62 are all ones AND fraction bits 51..0 are zero (the sign bit is
irrelevant), i.e. the two patterns `0x7FF0000000000000` (+infinity) and
`0xFFF0000000000000` (-infinity). Over the token domain `[0, 2^64-1]` each
pattern is the single-point interval `not (x < lo) and (x < lo + 1)` with
`lo + 1` the lowest NaN pattern of that sign, stated with UNSIGNED less-than
(`boLtU` / `bvult`) so the SMT lowering is the bit-pattern test, never a
signed reading and never including a NaN pattern. Only linear integer
arithmetic and boolean connectives are used, so the rendered obligation stays
inside the closed `omega` template family and the SMT path (`irExprToSmt` ->
`bvult`/`and`/`or`/`not`) agrees with the Lean lowering (`<`, `and`, `or`,
`not` over `Int` on the range-restricted domain). The closed spec grammar
gains the single predicate call `is_infinite(<f64 term>)` (operand sort must
be `rtyFloat`; `is_infinite` on an integer/bool/constant operand fails
closed), composing with `==`, `!=`, `!`, `&&`, `||` and parentheses (and with
`is_finite(...)`/`is_nan(...)`). Honest limits: the predicate is admitted in a
straight-line body; the call's result cannot be consumed by any admitted
control-flow form, and a `Switch` whose collapsed arms carry a FLOAT LITERAL
stays rejected by the v1.8 float-constant rule at this slice (measured:
`is_finite_then_id` fails closed on `0.0`; admitted later by v1.49 below).
v1.13 admits `is_sign_negative` and v1.15 admits spec
ordering below; every other float operator (including body ordering),
arithmetic, rounding, and float literal remain fail-closed; the certificate
is a bit-pattern predicate claim, never an IEEE-754 arithmetic or rounding
claim. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281) drives `is_infinite_f`
through producer -> canonical `rrvIsInfinite` -> wire `0x2A` -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance, with the
SMT semantics of the predicate proven against z3 for `+infinity`,
`-infinity`, `+-0`, subnormals, max finite, quiet/signaling NaN patterns, and
the transition patterns around both infinities plus a not-vacuous negative
control (a wrong expected value is SAT). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.12 IEEE-754 binary64 equality (issue #984, fourth capability slice).**
The f64 equality semantics become IEEE-754 binary64 equality instead of the
v1.8 bitwise identity: `x == y` is TRUE iff neither operand is NaN and the
values are equal, i.e. the bit patterns are identical OR both operands are
zeros (`+0.0 == -0.0`). This applies to the straight-line body
`BinaryOp(Eq)` on two `f64` operands (`rvalueExpr` in
`src/verification/rust_extraction_agreement.nim` and the Lean reference
extractor), the Switch-collapse expression path (`combineBinaryOp` /
`exprToIR`), and the closed spec grammar `==` on two `f64` terms
(`specEquality` in `src/cli/rust_lane_cli.nim`); `!=` in the spec grammar is
its `irNot` complement (IEEE inequality). No wire change is needed:
`rrvBinaryOp` with form `rboEq` and two `f64` operands already serializes
byte-identically. Both INV-4 legs lower f64 equality to the SAME IR tree over
the width-64 bit-pattern tokens `a` and `b` (unsigned token domain
`[0, 2^64-1]`):
- `sameBits(a, b) = not (a < b) and not (b < a)` (unsigned `boLtU` / `bvult`);
- `isZero(z) = z < 1 or (not (z < 0x8000000000000000) and z < 0x8000000000000001)`
  (exactly the patterns `+0.0` and `-0.0`);
- `eqIEEE(a, b) = notNaN(a) and notNaN(b) and (sameBits(a, b) or (isZero(a)
  and isZero(b)))`, where `notNaN(z)` is `not rustF64IsNanPredicate(z)`.
NaN patterns compare UNEQUAL even to themselves (a NaN compared with the same
NaN pattern is false); `+0.0` and `-0.0` compare EQUAL; `+infinity` and
`-infinity` compare equal to themselves and unequal to each other; every other
pair compares by its bits. Only unsigned less-than and boolean connectives
(linear integer arithmetic) are used, so the SMT path (`irExprToSmt` ->
`bvult`/`and`/`or`/`not`) is the exact bit-pattern test and the rendered
obligation stays inside the closed `omega` template family. Honest limits: the
certificate is an equality-of-bit-pattern claim, never an IEEE-754 arithmetic,
rounding, or conversion claim (ordering is the separate v1.15 slice below);
float constants, conversions,
body `BinaryOp(Ne)` and `UnaryOp Not` stay fail-closed in the equality slice
(admitted later as the v1.32 body inequality and the v1.34 straight-line
boolean negation below); opaque handle equality
(`rtyRef`/`rtyAdt`) remains bitwise identity. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281) drives `eq_f`
(`x == y`) through producer -> canonical `rrvBinaryOp` `rboEq` -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance (with a
false-spec refusal control), and the Z3 semantics of the predicate are proven
for `+-0.0`, equal and unequal finite patterns, subnormals, `+-infinity`, and
quiet/signaling NaN patterns including a NaN compared with itself, plus a
not-vacuous negative control (a wrong expected value is SAT). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.13 IEEE-754 `f64::is_sign_negative` (issue #984, fifth capability
slice).** The producer admits exactly ONE additional `Call` statement shape -
the measured intrinsic call `x.is_sign_negative()` (charon 0.1.281) - alongside
the v1.9 `is_finite`, v1.10 `is_nan`, and v1.11 `is_infinite` shapes. The
callee check is the same closed predicate with the final name segment
`is_sign_negative`: a `Regular{kind: {Fun: i}}` target resolving through
`fun_decls[i]` to the opaque `core::f64::<impl f64>::is_sign_negative` (name
path `[Ident core, Ident f64, Impl{Ty InherentImplBlock skip_binder=F64},
Ident is_sign_negative]`, body `"Opaque"`, signature safe/Rust/non-variadic
with `inputs=[F64]` and `output=Bool`), one f64-typed argument, a bool-typed
destination, `safety: Inherit`, and an `on_unwind` of `UnwindResume`-only
statements. It lowers to the new canonical rvalue `rrvIsSignNegative(operand)`
(the operand must be an f64 place; a constant operand is rejected at canonical
validation and a non-f64 place fails closed in both IR derivations; float
constants remain rejected at this slice; v1.37 below later admits an exact f64
constant argument). Every other `Call` - any other callee, arity,
generic arguments, safety, unwind shape - still fails closed with the
historical `statement kind 'Call' outside the closed v1 grammar (never
silently dropped)` reason text. The wire codec adds additive rvalue tag `0x2B`
(one operand; version 3 and every existing tag encoding byte-identical; older
readers reject the unknown tag with `rweUnsupportedKind`). Both INV-4 legs
lower `rrvIsSignNegative` to the SAME IR tree - the exact IEEE-754 binary64
sign-bit test over the width-64 bit-pattern token: TRUE iff bit 63 is set,
i.e. the token is at least `0x8000000000000000`. Over the unsigned token
domain `[0, 2^64-1]` the predicate is `not (x < 0x8000000000000000)` stated
with UNSIGNED less-than (`boLtU` / `bvult`) and boolean negation only, so the
SMT lowering is the bit-pattern test (`bvult`/`not`), never a signed reading:
`-0.0`, negative finite values, `-infinity` and negative NaN payloads are
negative; `+0.0`, positive finite values, `+infinity` and positive NaN
payloads are not. Only linear integer arithmetic is used, so the rendered
obligation stays inside the closed `omega` template family and the SMT path
agrees with the Lean lowering (`<`, `not` over `Int` on the range-restricted
domain). The closed spec grammar gains the single predicate call
`is_sign_negative(<f64 term>)` (operand sort must be `rtyFloat`;
`is_sign_negative` on an integer/bool/constant operand fails closed),
composing with `==`, `!=`, `!`, `&&`, `||` and parentheses (and with
`is_finite(...)`/`is_nan(...)`/`is_infinite(...)`). Honest limits: the
predicate is admitted in a straight-line body; the call's result cannot be
consumed by any admitted control-flow form, and a `Switch` whose collapsed
arms carry a FLOAT LITERAL stays rejected by the v1.8 float-constant rule at
this slice (measured: `is_finite_then_id` fails closed on `0.0`; admitted
later by v1.49 below). Every other float
operator (including body ordering), arithmetic, rounding, and float literal
remain fail-closed (spec ordering is admitted by v1.15 below); the
certificate is a bit-pattern sign-bit claim, never an
IEEE-754 arithmetic or rounding claim. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281) drives
`is_sign_negative_f` through producer -> canonical `rrvIsSignNegative` -> wire
`0x2B` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance, with the SMT semantics of the predicate proven against z3 for
`+0.0`, `-0.0`, subnormals, max finite, `+-infinity`, quiet/signaling NaN
patterns of both signs, and the sign-bit transition boundary patterns plus a
not-vacuous negative control (a wrong expected value is SAT). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.14 f64-returning identity proof attempt (issue #984).** The measured
fixture function `id_f(x: f64) -> f64 { x }` (charon 0.1.281) is admitted
through the existing straight-line producer path (the `Use` of the `rtyFloat`
place becomes `rrvUse`, wire round-trip unchanged, INV-4 `eaAgree`), and its
honest postcondition `is_nan(result) || result == x` reaches a real Lean
kernel-accepted proof through the closed-template renderer: the lowered body
is the token `x`, the postcondition expands `is_nan(result)` to the exact
NaN bit-pattern predicate and `result == x` to the v1.12 IEEE-754 equality
predicate, and after `unfold id_f` the goal is Presburger arithmetic over the
token domain that `omega` closes. Semantically: for a NaN input the first
disjunct holds; for every non-NaN input the compared values are bit-identical,
so IEEE-754 equality is reflexive. The kernel REFUSES the negative control
`result == x` (IEEE-754 equality is not reflexive on NaN; the omega
counterexample lies in the NaN pattern range) and refuses `!is_nan(result)`
(the identity preserves a NaN input). Honest limits: this is a token-identity
claim only; float constants, arithmetic, body orderings, conversions, and
`is_finite_then_id` (the float-literal Switch negative control) remain
fail-closed at this slice (admitted later by v1.49 below; spec ordering is
admitted by v1.15 below). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.15 IEEE-754 f64 ordering in specs (issue #984).** The closed spec
grammar admits `<`, `<=`, `>`, and `>=` between two `rtyFloat` terms (spec
grammar only: the body `BinaryOp(Lt)` and every other body ordering form stay
fail-closed). `rustF64LtPredicate` and `rustF64LePredicate` in
`src/verification/rust_extraction_agreement.nim` lower the comparison to the
exact bit-pattern predicate over the width-64 tokens `a` and `b`:
- `sign(z) = not (z < 0x8000000000000000)` (bit 63 set);
- `zero(z) = z < 1 or (sign(z) and z < 0x8000000000000001)`;
- `ltIEEE(a, b) = notNaN(a) and notNaN(b) and not bothZero and
  ((sign(a) and not sign(b)) or (sign(a) and sign(b) and bits(b) < bits(a))
  or (not sign(a) and not sign(b) and bits(a) < bits(b)))`;
- `leIEEE(a, b) = ltIEEE(a, b) or eqIEEE(a, b)`;
`a > b` is `rustF64LtPredicate(b, a)` and `a >= b` is
`rustF64LePredicate(b, a)`. So NaN operands make every ordering comparison
false; `-0.0` and `+0.0` compare equal (neither is less, both `<=` and `>=`);
`-infinity` and `+infinity` order as expected; negative magnitudes compare in
reverse unsigned pattern order (`-2.0 < -1.0` despite `0xC... > 0xB...`);
positive magnitudes compare in unsigned pattern order; equality and ordering
agree (`a <= b` iff `a < b` or `a == b`). Only unsigned less-than, boolean
connectives and linear integer arithmetic are used, so the SMT path
(`irExprToSmt` -> `bvult`/`and`/`or`/`not`) is the exact bit-pattern test and
the rendered obligation stays in the closed `omega` template family. Honest
limits: ordering of bit-pattern tokens, never arithmetic, rounding, or
conversion semantics; mixed `f64`/integer comparisons, integer-literal
ordering operands, bool/opaque ordering, float constants, and body ordering
stay fail-closed. Tests: `tests/unit/test_rust_f64_is_finite.nim`
(Z3 semantics over zero/finite/subnormal/infinity/NaN pairs and the negative
controls, spec grammar positive/negative controls, closed-template rendering,
and real Lean kernel acceptance of `!(result < x)` on the measured `id_f`
fixture plus refusal of `result <= x` and `result < x` on the NaN
counterexample).

**v1.16 IEEE-754 `f64::is_sign_positive` (issue #984, seventh capability
slice).** The producer admits exactly ONE additional `Call` statement shape -
the measured intrinsic call `x.is_sign_positive()` (charon 0.1.281) - alongside
the v1.9 `is_finite`, v1.10 `is_nan`, v1.11 `is_infinite`, and v1.13
`is_sign_negative` shapes. The callee check is the same closed predicate with
the final name segment `is_sign_positive`: a `Regular{kind: {Fun: i}}` target
resolving through `fun_decls[i]` to the opaque
`core::f64::<impl f64>::is_sign_positive` (name path `[Ident core, Ident f64,
Impl{Ty InherentImplBlock skip_binder=F64}, Ident is_sign_positive]`, body
`"Opaque"`, signature safe/Rust/non-variadic with `inputs=[F64]` and
`output=Bool`), one f64-typed argument, a bool-typed destination, `safety:
Inherit`, and an `on_unwind` of `UnwindResume`-only statements. It lowers to
the new canonical rvalue `rrvIsSignPositive(operand)` (the operand must be an
f64 place; a constant operand is rejected at canonical validation and a
non-f64 place fails closed in both IR derivations; float constants remain
rejected at this slice; v1.37 below later admits an exact f64 constant
argument). Every other `Call` - any other callee, arity, generic arguments,
safety, unwind shape - still fails closed with the historical `statement kind
'Call' outside the closed v1 grammar (never silently dropped)` reason text.
The wire codec adds additive rvalue tag `0x2C` (one operand; version 3 and
every existing tag encoding byte-identical; older readers reject the unknown
tag with `rweUnsupportedKind`). Both INV-4 legs lower `rrvIsSignPositive` to
the SAME IR tree - the exact IEEE-754 binary64 sign-bit-clear test over the
width-64 bit-pattern token: TRUE iff bit 63 is clear, i.e. the token is below
`0x8000000000000000`, stated as the single unsigned less-than
`x < 0x8000000000000000` (`boLtU` / `bvult`): `+0.0`, positive finite values,
`+infinity` and positive NaN payloads are sign-positive; `-0.0`, negative
finite values, `-infinity` and negative NaN payloads are not (the exact
complement of v1.13 `is_sign_negative` on every token). Only linear integer
arithmetic is used, so the rendered obligation stays inside the closed `omega`
template family and the SMT path agrees with the Lean lowering (`<` over
`Int` on the range-restricted domain). The closed spec grammar gains the
single predicate call `is_sign_positive(<f64 term>)` (operand sort must be
`rtyFloat`; `is_sign_positive` on an integer/bool/constant operand fails
closed), composing with `==`, `!=`, ordering, `!`, `&&`, `||` and parentheses
(and with the other f64 predicates). Honest limits: the predicate is admitted
in a straight-line body; the call's result cannot be consumed by any admitted
control-flow form, and a `Switch` whose collapsed arms carry a FLOAT LITERAL
stays rejected by the v1.8 float-constant rule at this slice (measured:
`is_finite_then_id` fails closed on `0.0`; admitted later by v1.49 below).
Every other float operator, arithmetic, rounding, and
float literal remain fail-closed (spec ordering is admitted by v1.15 and body
ordering by v1.17 below); the certificate is a bit-pattern sign-bit claim,
never an IEEE-754 arithmetic or rounding claim. Measured evidence: the
committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281) drives
`is_sign_positive_f` through producer -> canonical `rrvIsSignPositive` ->
wire `0x2C` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance, with the SMT semantics of the predicate proven against z3 for
`+0.0`, `-0.0`, subnormals, max finite, `+-infinity`, quiet/signaling NaN
patterns of both signs, and the sign-bit boundary patterns plus a not-vacuous
negative control (a wrong expected value is SAT). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.17 IEEE-754 f64 ordering in straight-line bodies (issue #984, eighth
capability slice).** The producer admits the four measured ordering forms of
the `BinaryOp` rvalue - `Lt`, `Le`, `Gt`, `Ge` (charon 0.1.281: measured
forms for `x < y`, `x <= y`, `x > y`, `x >= y`) - beside the existing
`AddChecked` and `Eq` forms. Both operands must be the measured typed
`Copy`/`Move` payloads whose type annotation resolves to F64, and the
destination must be bool-typed; any other operand kind, non-f64 operand
type, or non-bool destination fails closed with the historical
`BinaryOp form '<Form>' outside the closed v1 grammar` reason prefix, and
every unmeasured form keeps the exact historical reason text (the
AddChecked/Eq-only wording).

The producer lowers the admitted forms to the canonical straight-line
rvalue `rrvBinaryOp` with the operation-form tags `rboLt`, `rboLe`, `rboGt`,
`rboGe` (the `rboLt` tag existed since v1.3 but was never produced as a
straight-line rvalue); `rrvAddChecked` is unchanged. The wire codec adds
additive form codes `rwcBinOpLe = 5`, `rwcBinOpGt = 6`, `rwcBinOpGe = 7` on
wire version 3: every existing form encoding stays byte-identical and older
readers reject the unknown form code with `rweUnsupportedKind`. Both INV-4
legs lower two f64 operands on these forms to the SAME IR tree as the v1.15
spec ordering predicates: `rboLt` -> `rustF64LtPredicate(l, r)`, `rboLe` ->
`rustF64LePredicate(l, r)`, `rboGt` -> `rustF64LtPredicate(r, l)`, `rboGe`
-> `rustF64LePredicate(r, l)` (NaN operands false, `-0.0` and `+0.0`
compare equal, `-infinity < finite < +infinity`, negative magnitudes ordered
by reversed unsigned pattern). Only unsigned less-than, boolean connectives
and linear integer arithmetic are used, so the rendered obligation stays
inside the closed `omega` template family and the SMT path agrees with the
Lean lowering. Honest limits: at this slice f64 ordering is admitted only as
the measured straight-line `BinaryOp` rvalue shape; ordering forms inside a
collapsed expression tree (`rrvExpr`) stay fail-closed on both legs at this
slice (the collapsed-tree f64 ordering is admitted later on two f64 operands
by v1.46 `Lt` and v1.47 `Le`/`Gt`/`Ge` below), scalar `Lt` keeps its
historical `boLt` lowering, and scalar `Le`/`Gt`/`Ge` fail closed.
Arithmetic, rounding, conversions
and float literals remain fail-closed, and the certificate is a
bit-pattern comparison claim, never an IEEE-754 arithmetic or rounding
claim. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, twelve functions)
drives `lt_f`, `le_f`, `gt_f` and `ge_f` through producer -> canonical
`rrvBinaryOp` (`rboLt`/`rboLe`/`rboGt`/`rboGe`) -> wire form codes
`5`/`6`/`7` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance and refusal of the crossed ordering specs (`lt_f`
against `x <= y`, `le_f` against `x < y`). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.18 IEEE-754 f64 `is_normal` / `is_subnormal` (issue #984, ninth
capability slice).** The producer admits exactly TWO additional `Call`
statement shapes - the measured intrinsic calls `x.is_normal()` and
`x.is_subnormal()` (charon 0.1.281) - beside the v1.9-v1.16 intrinsics
through the same `isCoreF64IntrinsicCallee` closed predicate. Both lower to
new canonical rvalues, `rrvIsNormal(operand)` and `rrvIsSubnormal(operand)`
(f64 place only; constant operands rejected at canonical validation and
non-f64 places fail closed in both IR derivations at this slice; v1.37 below
later admits an exact f64 constant argument). Every other `Call`
keeps the historical `statement kind 'Call' outside the closed v1 grammar
(never silently dropped)` reason text. The wire codec adds additive rvalue
tags `0x2D` and `0x2E` on wire version 3; existing tag encodings stay
byte-identical and older readers reject the unknown tags with
`rweUnsupportedKind`. Both INV-4 legs lower the new rvalues to the SAME IR
trees over the width-64 bit-pattern token:
`is_subnormal(x)` = exponent bits 52..62 all zero and fraction non-zero,
stated as `(x < 0x0010000000000000 and not (x < 1))` or
`(not (x < 0x8000000000000000) and x < 0x8010000000000000 and
not (x < 0x8000000000000001))`, so the two signed zeroes, every normal,
infinity and NaN are false;
`is_normal(x)` = `is_finite(x)` and NOT (x < 0x0010000000000000 or
(not (x < 0x8000000000000000) and x < 0x8010000000000000)), i.e. exponent
bits neither all zeros nor all ones, so zeroes, subnormals, infinity and
NaN are false. Only unsigned less-than and boolean connectives are used
(linear integer arithmetic), so rendered obligations stay inside the closed
`omega` template family and the SMT path agrees with the Lean lowering.
The closed spec grammar gains the predicate calls `is_normal(<f64 term>)`
and `is_subnormal(<f64 term>)` (operand sort must be `rtyFloat`; non-f64
and constant operands fail closed). Honest limits: bit-pattern exponent
claim only; the predicates are admitted in straight-line bodies and cannot
be consumed by any admitted control-flow form; arithmetic, rounding,
conversions and float literals remain fail-closed. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
fourteen functions) drives `is_normal_f` and `is_subnormal_f` through
producer -> canonical `rrvIsNormal` / `rrvIsSubnormal` -> wire `0x2D` /
`0x2E` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance, with the SMT semantics proven against z3 over a 20-pattern
class partition (normals, subnormals of both signs, signed zeroes,
infinities, NaN payloads) plus non-vacuous negative controls. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.19 IEEE-754 f64 `abs` (issue #984, tenth capability slice).** The
producer admits exactly ONE additional `Call` statement shape - the measured
intrinsic call `x.abs()` (charon 0.1.281) - through a separate closed
predicate `isCoreF64AbsCallee` (same opaque
`core::f64::<impl f64>::abs` name path, body `Opaque`, safe Rust ABI,
non-variadic, `inputs=[F64]`, but the measured output type is F64 rather
than Bool). It lowers to the new canonical rvalue `rrvF64Abs(operand)`
(the operand must be an f64 place; a constant operand is rejected at
canonical validation and a non-f64 place fails closed in both IR
derivations) with an f64-typed destination; a bool destination fails
closed. Every other `Call` keeps the historical `statement kind 'Call'
outside the closed v1 grammar (never silently dropped)` reason text. The
wire codec adds additive rvalue tag `0x2F` on wire version 3; existing tag
encodings stay byte-identical and older readers reject the unknown tag
with `rweUnsupportedKind`. Both INV-4 legs lower `rrvF64Abs` to the SAME
IR tree over the width-64 bit-pattern token: clear bit 63, stated as
`ite(x < 0x8000000000000000, x, x - 0x8000000000000000)` (unsigned
less-than, linear subtraction, if-then-else). This is the first
f64-returning intrinsic rvalue (`rrvUse` and `id_f` were the only
f64-returning rvalues before): the two branches are width-64 tokens, so
the closed `omega` template family and the SMT lowering agree with the
measured hardware bit semantics on every one of the 2^64 tokens - the
identity on the non-negative half (`+0.0`, positive finite values,
`+infinity`, positive NaN payloads) and the 2^63-pattern subtraction on
the negative half (`-0.0 -> +0.0`, `-1.0 -> +1.0`, `-infinity ->
+infinity`, negative NaN payloads keep their payload with the sign bit
clear). Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, fifteen functions)
drives `abs_f` through producer -> canonical `rrvF64Abs` -> wire `0x2F` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance
of `is_sign_positive(result)` and of the value-preserving disjunction
`is_nan(x) || result == x || is_sign_negative(x)`, plus kernel refusal of
`is_sign_negative(result)` and `result == x`, with the SMT semantics of
`rustF64AbsExpr` proven against z3 over measured sign/magnitude/NaN
patterns and non-vacuous negative controls. Honest limits: the slice is a
bit-pattern sign-bit-clear claim, never an IEEE-754 arithmetic or rounding
claim; the spec grammar gains no `abs(...)` term call (the postcondition
is stated over `result` with the existing predicates and equality); float
literals, conversions and every other float operation remain
fail-closed. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.20 IEEE-754 f64 `to_bits` / `from_bits` (issue #984, eleventh
capability slice).** The producer admits exactly TWO additional `Call`
statement shapes - the measured intrinsic calls `x.to_bits()` and
`f64::from_bits(x)` (charon 0.1.281) - through dedicated closed predicates
`isCoreF64ToBitsCallee` (opaque `core::f64::<impl f64>::to_bits`, body
`Opaque`, safe Rust ABI, non-variadic, `inputs=[F64]`, `output=U64`) and
`isCoreF64FromBitsCallee` (opaque `core::f64::<impl f64>::from_bits`,
`inputs=[U64]`, `output=F64`). They lower to the new canonical rvalues
`rrvF64ToBits(operand)` (an f64 place; u64 destination) and
`rrvF64FromBits(operand)` (a u64 place; f64 destination); a constant
operand is rejected at canonical validation at this slice (v1.38 below later
admits an exact constant of the operand's own sort), a wrong-sort place fails
closed in both IR derivations, and a wrong destination type fails closed
in the producer. Every other `Call` keeps the historical `statement kind
'Call' outside the closed v1 grammar (never silently dropped)` reason
text. The wire codec adds additive rvalue tags `0x30` and `0x34` on wire
version 3; existing tag encodings stay byte-identical and older readers
reject the unknown tags with `rweUnsupportedKind`. Both INV-4 legs lower
the new rvalues to the operand expression itself: the canonical/IR
representation of the f64 bit-pattern token IS the width-64 bit pattern,
so `to_bits(x)` is the identity on the token value with result sort u64
and `from_bits(x)` is the identity with result sort f64 - exact inverses
on every one of the 2^64 tokens (no NaN canonicalization, which the
measured intrinsic does not perform). The closed spec grammar is
unchanged at this slice (no conversion term is added; the `to_bits(x)` /
`from_bits(x)` terms are admitted later by v1.45 below): honest
postconditions are stated over `result` with the existing predicates and
ordering (measured:
`to_bits_f` with `result >= 0` and `from_bits_f` with
`is_sign_positive(result) || is_sign_negative(result)`). Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/`
(charon 0.1.281, seventeen functions) drives `to_bits_f` and `from_bits_f`
through producer -> canonical `rrvF64ToBits` / `rrvF64FromBits` -> wire
`0x30` / `0x34` -> INV-4 `eaAgree` -> closed-template renderer -> real
Lean kernel acceptance of both obligations and refusal of the wrong
claims (`to_bits_f` against `result == 0`, `from_bits_f` against
`is_sign_positive(result)` alone). Honest limits: the slice is a
bit-pattern reinterpretation claim, never an IEEE-754 arithmetic or
numeric-conversion claim; float arithmetic remains fail-closed, and float
literals are admitted later by v1.21 below when and only when the decimal text
is exactly representable in binary64. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.21 exact IEEE-754 f64 literal constants (issue #984, twelfth capability
slice).** The producer admits the measured LLBC float constant kind
`{"Float": {"value": "<decimal string>", "ty": "F64"}}` (charon 0.1.281
renders the decimal text of the literal, for example `"0.5"`, `"-1.5"`, `"-0"`,
`"0.10000000000000001"` for 0.1, `"4.9406564584124654E-324"` for the smallest
subnormal and `"1.0E+308"`). The decimal text is parsed into an exact integer
significand and a power of ten, and that value is converted to its width-64
IEEE-754 binary64 bit pattern with INTEGER ARITHMETIC ONLY (powers of two are
stripped, the factor 5^exp10 is multiplied or divided out exactly, and the
result must land on the binary64 grid as a normal with at most 53 significant
bits or as a subnormal integer fraction). No rounding is ever performed at
this slice: a literal whose exact value does not fit the binary64 grid (for
example `0.1`, whose shortest decimal form would round to `0x3FB999999999999A`,
or `1e308`) is rejected fail-closed with `rceUnsupportedGrammar` and the named
reason `float literal not exactly representable as binary64 (rounding is
outside the closed v1.21 grammar)` (the correctly rounded conversion is
admitted later by v1.50 below). A string literal that is not a finite decimal
number (for
example `"NaN"` or `"inf"`) fails closed at parse (malformed); a float constant
whose declared type is not `F64` (for example `F32`) fails closed as outside
the closed v1 set, and so does a float constant whose interned type is not the
`rtyFloat` bit-pattern token. The exact bit pattern is carried by the existing
canonical `ropConstant` operand with `rtyFloat` and the existing two-part
literal form (`value` when the pattern is below 2^63, `valueU64` when the
pattern is at or above 2^63); the wire codec is UNCHANGED (operand tag `0x33`
with domain code 0 or 1 and the `rtyFloat` type kind 4 already carry it, and
older readers see the same shape). Both INV-4 legs lower the constant to the
same IR literal token (`irLit` / `irLitU64`), so the token comparison is
byte-identical, and the operand is admitted wherever an f64 operand was
already admitted (straight-line `Use` return, both the true and false arm of the
v1.4 Switch collapse, and either side of the v1.17 body ordering `BinaryOp`).
`isBoolConstExpr` now checks the constant's type so that the `+0.0` pattern is
never mistaken for bool false. The closed spec grammar admitted integer
literals only in v1.21 and is extended by v1.22 below (exact decimal float
literals). Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
twenty-five functions at this slice, twenty-six since v1.23, thirty-five since v1.24, thirty-six since v1.25, thirty-seven since v1.26, thirty-nine since v1.27, forty-one since v1.28, forty-nine since v1.29, fifty since v1.30, fifty-one since v1.32, fifty-seven since v1.33, sixty-three since v1.34, sixty-four since v1.36, sixty-seven since v1.37, sixty-nine since v1.38, seventy-one since v1.39, seventy-three since v1.40 and seventy-six since v1.41 and seventy-seven since v1.43, seventy-nine since v1.44, eighty since v1.46, eighty-four since v1.47, eighty-five since v1.52, eighty-six since v1.53, eighty-seven since v1.54, eighty-eight since v1.55, eighty-nine since v1.56, ninety since v1.57, ninety-one since v1.58, ninety-two since v1.59, ninety-three since v1.60, ninety-four since v1.61, ninety-five since v1.62, ninety-six since v1.63, ninety-seven since v1.64, ninety-eight since v1.65, ninety-nine since v1.66, one hundred since v1.67, one hundred and one since v1.68, one hundred and two since v1.69, one hundred and three since v1.70, one hundred and four since v1.71, one hundred and five since v1.72, one hundred and six since v1.73, one hundred and seven since v1.74, one hundred and eight since v1.75, one hundred and nine since v1.76, one hundred and ten since v1.77, one hundred and eleven since v1.78, one hundred and twelve since v1.79, one hundred and thirteen since v1.80, one hundred and fourteen since v1.81, one hundred and fifteen since v1.82, one hundred and sixteen since v1.83, one hundred and seventeen since v1.84, one hundred and eighteen since v1.85, one hundred and nineteen since v1.86, one hundred and twenty since v1.87, one hundred and twenty-one since v1.88 and one hundred and twenty-two since v1.89 and one hundred and twenty-three since v1.90 and one hundred and twenty-four since v1.91 and one hundred and twenty-five since v1.92, one hundred and twenty-six since v1.93 and one hundred and twenty-seven since v1.94, one hundred and twenty-eight since v1.95, one hundred and twenty-nine since v1.96, one hundred and thirty since v1.97, one hundred and thirty-one since v1.98, one hundred and thirty-two since v1.99, one hundred and thirty-three since v2.00, one hundred and thirty-four since v2.01, one hundred and thirty-five since v2.02, one hundred and thirty-six since v2.03, one hundred and thirty-seven since v2.04, one hundred and thirty-eight since v2.05, one hundred and thirty-nine since v2.06 and one hundred and forty since v2.07) drives `half_f` (`0x3FE0000000000000`), `neg_one_half_f`
(`0xBFF8000000000000`), `neg_zero_f` (`0x8000000000000000`), `lt_half_f`,
`eq_half_f` and `pick_half_f` through producer -> canonical -> wire -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of the
honest obligations (`is_sign_positive(result)` for `half_f`,
`is_sign_negative(result)` for `neg_one_half_f` and `neg_zero_f`,
`is_finite(result)` for `pick_half_f`) and refusal of the wrong claims
(`is_sign_negative(result)` for `half_f`, `is_sign_positive(result)` for
`neg_zero_f`), while `tenth_f` and `big_f` stay fail-closed with the named
rounding reason at this slice (admitted later by v1.50 below). Honest limits:
exact literals only at this slice, never IEEE-754 rounding; non-finite
literals (NaN, infinity), float arithmetic, numeric conversions and the
spec-side float literal surface stay fail-closed. Tests:
`tests/unit/test_rust_f64_is_finite.nim` and
`tests/unit/test_llbc_to_canonical.nim`.

**v1.22 exact f64 spec literals (issue #984, thirteenth capability slice).**
The closed spec-post grammar admits decimal float literal tokens: a digit run
containing a decimal point or an exponent marker (optionally signed with a
leading `-` before the digits) is parsed by `specFloatLiteral` in
`src/cli/rust_lane_cli.nim` and converted with the ONE shared exact conversion
`convertF64LiteralText` (exported to the spec parser as `rustF64LiteralBits`)
in `src/verification/llbc_to_canonical.nim` - the same integer-arithmetic
conversion the v1.21 producer float constant decoder uses, so the two surfaces
cannot drift. No rounding is ever performed at this slice: `0.1`, `1e308`,
`1e309` and other texts whose exact value does not fit the binary64 grid fail
closed at spec decode with the named rounding reason (the correctly rounded
conversion is admitted later by v1.50 below), a malformed text (`0.5e`, `.5`, a
trailing character) fails closed at spec decode, and `-` is admitted ONLY as
the sign of a decimal float literal (negative integer literals such as `-1`
stay outside the closed grammar). A plain digit run without a decimal point or
exponent still lowers to the non-negative integer literal exactly as before,
so every existing integer spec is unchanged. The literal lowers to its
width-64 bit pattern in the existing two-part literal form (`irLit` below
2^63, `irLitU64` at or above 2^63) with sort `f64`, so it composes with the
v1.12 spec equality, the v1.15 spec ordering and every v1.9-v1.18 predicate
over `f64` terms. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, twenty-five functions
at this slice, twenty-six since v1.23, thirty-five since v1.24, thirty-six since v1.25, thirty-seven since v1.26, thirty-nine since v1.27, forty-one since v1.28, forty-nine since v1.29, fifty since v1.30, fifty-one since v1.32, fifty-seven since v1.33, sixty-three since v1.34, sixty-four since v1.36, sixty-seven since v1.37, sixty-nine since v1.38, seventy-one since v1.39, seventy-three since v1.40 and seventy-six since v1.41 and seventy-seven since v1.43, seventy-nine since v1.44, eighty since v1.46, eighty-four since v1.47, eighty-five since v1.52, eighty-six since v1.53, eighty-seven since v1.54, eighty-eight since v1.55, eighty-nine since v1.56, ninety since v1.57, ninety-one since v1.58, ninety-two since v1.59, ninety-three since v1.60, ninety-four since v1.61, ninety-five since v1.62, ninety-six since v1.63, ninety-seven since v1.64, ninety-eight since v1.65, ninety-nine since v1.66, one hundred since v1.67, one hundred and one since v1.68, one hundred and two since v1.69, one hundred and three since v1.70, one hundred and four since v1.71, one hundred and five since v1.72, one hundred and six since v1.73, one hundred and seven since v1.74, one hundred and eight since v1.75, one hundred and nine since v1.76, one hundred and ten since v1.77, one hundred and eleven since v1.78, one hundred and twelve since v1.79, one hundred and thirteen since v1.80, one hundred and fourteen since v1.81, one hundred and fifteen since v1.82, one hundred and sixteen since v1.83, one hundred and seventeen since v1.84, one hundred and eighteen since v1.85, one hundred and nineteen since v1.86, one hundred and twenty since v1.87, one hundred and twenty-one since v1.88 and one hundred and twenty-two since v1.89 and one hundred and twenty-three since v1.90 and one hundred and twenty-four since v1.91 and one hundred and twenty-five since v1.92, one hundred and twenty-six since v1.93 and one hundred and twenty-seven since v1.94, one hundred and twenty-eight since v1.95, one hundred and twenty-nine since v1.96, one hundred and thirty since v1.97, one hundred and thirty-one since v1.98, one hundred and thirty-two since v1.99, one hundred and thirty-three since v2.00, one hundred and thirty-four since v2.01, one hundred and thirty-five since v2.02, one hundred and thirty-six since v2.03, one hundred and thirty-seven since v2.04, one hundred and thirty-eight since v2.05, one hundred and thirty-nine since v2.06 and one hundred and forty since v2.07) declares the honest sidecar postconditions `result == 0.5` (`half_f`),
`result == -1.5` (`neg_one_half_f`), `result == -0.0` (`neg_zero_f`),
`result == (x < 0.5)` (`lt_half_f`), `result == (x == 0.5)` (`eq_half_f`) and
`result == 0.5 || result == 1.5` (`pick_half_f`); the closed-template renderer
accepts each and the real Lean kernel accepts each honest obligation while
refusing the wrong claims (`result == 1.5` for `half_f`, `result == 0.5` for
`pick_half_f`, `result == -0.5` for `neg_one_half_f`, `result < 0.5` for
`half_f`, `result == 1.5` for `neg_zero_f`). Honest limits: exact literals
only at this slice, never IEEE-754 rounding; spec arithmetic, conversions and
non-finite literals (NaN, infinity) stay fail-closed; the producer, canonical,
wire and Lean extractor grammars are unchanged by this slice. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.23 IEEE-754 f64 `copysign` (issue #984, fourteenth capability slice).**
The producer admits the measured `f64::copysign(x, y)` intrinsic `Call` shape
(charon 0.1.281): opaque `core::f64::<impl f64>::copysign`, safe Rust ABI,
non-variadic, `inputs=[F64, F64]`, `output=F64`, two f64-typed arguments
(magnitude `x` then sign `y`), f64 destination, `safety: Inherit`, and an
`on_unwind` of `UnwindResume`-only statements. It lowers to the new canonical
rvalue `rrvF64CopySign(magnitude, sign)`; a constant operand is rejected at
canonical validation (v1.33 below admits an exact f64 constant operand in
this and the `max` / `min` / `clamp` operand positions), a wrong-sort operand
fails closed in both IR derivations, and a wrong destination type fails closed
in the producer. Every other `Call`
keeps the historical `statement kind 'Call' outside the closed v1 grammar
(never silently dropped)` reason text. The wire codec adds the additive rvalue
tag `0x35` (two operands: magnitude then sign) on wire version 3; existing tag
encodings stay byte-identical and older readers reject the unknown tag with
`rweUnsupportedKind`. Both INV-4 legs lower the new rvalue to the SAME IR tree:
with `signClear(s) = s < 0x8000000000000000`, `clearSign(x) = if signClear(x)
then x else x - 0x8000000000000000`, `setSign(x) = if signClear(x) then MAX -
((MAX - x) - 0x8000000000000000) else x` (MAX = 2^64 - 1; subtraction only so
the renderer never enters the integer overflow precondition channel), and
`copysign(x, y) = if signClear(y) then clearSign(x) else setSign(x)`. The tree
keeps the magnitude bits (fraction and exponent) of `x` and takes the sign bit
of `y`, matching the measured hardware `copysign` bit semantics on every one of
the 2^64 tokens; unsigned less-than, linear subtraction and if-then-else only,
so the rendered obligation stays inside the closed `omega` template family. The
closed spec grammar is unchanged (no `copysign(...)` term call is added):
honest postconditions are stated over `result` with the existing sign
predicates. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, twenty-six functions
this slice, thirty-five since v1.24, thirty-six since v1.25,
thirty-seven since v1.26, thirty-nine since v1.27, forty-one since v1.28,
forty-nine since v1.29, fifty since v1.30, fifty-one since v1.32,
fifty-seven since v1.33, sixty-three since v1.34, sixty-four since v1.36, sixty-seven since v1.37, sixty-nine since v1.38, seventy-one since v1.39, seventy-three since v1.40 and seventy-six since v1.41 and seventy-seven since v1.43, seventy-nine since v1.44, eighty since v1.46, eighty-four since v1.47, eighty-five since v1.52, eighty-six since v1.53, eighty-seven since v1.54, eighty-eight since v1.55, eighty-nine since v1.56, ninety since v1.57, ninety-one since v1.58, ninety-two since v1.59, ninety-three since v1.60, ninety-four since v1.61, ninety-five since v1.62, ninety-six since v1.63, ninety-seven since v1.64, ninety-eight since v1.65, ninety-nine since v1.66, one hundred since v1.67, one hundred and one since v1.68, one hundred and two since v1.69, one hundred and three since v1.70, one hundred and four since v1.71, one hundred and five since v1.72, one hundred and six since v1.73, one hundred and seven since v1.74, one hundred and eight since v1.75, one hundred and nine since v1.76, one hundred and ten since v1.77, one hundred and eleven since v1.78, one hundred and twelve since v1.79, one hundred and thirteen since v1.80, one hundred and fourteen since v1.81, one hundred and fifteen since v1.82, one hundred and sixteen since v1.83, one hundred and seventeen since v1.84, one hundred and eighteen since v1.85, one hundred and nineteen since v1.86, one hundred and twenty since v1.87, one hundred and twenty-one since v1.88 and one hundred and twenty-two since v1.89 and one hundred and twenty-three since v1.90 and one hundred and twenty-four since v1.91 and one hundred and twenty-five since v1.92, one hundred and twenty-six since v1.93 and one hundred and twenty-seven since v1.94, one hundred and twenty-eight since v1.95, one hundred and twenty-nine since v1.96, one hundred and thirty since v1.97, one hundred and thirty-one since v1.98, one hundred and thirty-two since v1.99, one hundred and thirty-three since v2.00, one hundred and thirty-four since v2.01, one hundred and thirty-five since v2.02, one hundred and thirty-six since v2.03, one hundred and thirty-seven since v2.04, one hundred and thirty-eight since v2.05, one hundred and thirty-nine since v2.06 and one hundred and forty since v2.07) declares the sidecar
postcondition `(is_sign_positive(y) &&
is_sign_positive(result)) || (is_sign_negative(y) && is_sign_negative(result))`
(sign concordance with `y`); the producer -> canonical `rrvF64CopySign` -> wire
`0x35` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of that obligation and refusal of the wrong claims
(`is_sign_positive(result) == is_sign_positive(y)`, the sign-flip claim, and
`is_sign_positive(result) == is_sign_positive(x)`) are pinned by tests. Honest
limits: bit-pattern copy-sign only, never an IEEE-754 arithmetic or rounding
claim; float arithmetic, numeric conversions and non-finite literals stay
fail-closed. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.24 named f64 associated constants (issue #984, fifteenth capability
slice).** The producer admits the measured `Copy` of a `Global` operand that
names one of seven opaque zero-argument Rust associated constants under
`core::f64::<impl f64>` (charon 0.1.281). The measured LLBC shape is: operand
`Copy{kind: {Global: {id, generics: {empty}}}, ty: f64}`; a
`translated.global_decls` entry whose `def_id` is `id`, `global_kind` is
`NamedConst`, `src` is `Normal`, `item_meta.name` is
`[core, f64, Impl f64, NAME]`, `ty` is f64, and `value` is a zero-argument
`Call` to the opaque zero-argument `core::f64::<impl f64>::NAME` function
(safe Rust ABI, non-variadic, `inputs=[]`, `output=F64`). The seven admitted
names and their exact binary64 bit patterns (verified by the fixture crate's
own `to_bits()` printout) are: `INFINITY` `0x7FF0000000000000`, `NEG_INFINITY`
`0xFFF0000000000000`, `NAN` `0x7FF8000000000000`, `MAX` `0x7FEFFFFFFFFFFFFF`,
`MIN` `0xFFEFFFFFFFFFFFFF`, `MIN_POSITIVE` `0x0010000000000000`, and `EPSILON`
`0x3CB0000000000000`. Each lowers to the same canonical `ropConstant` f64
operand the v1.21 exact float literal lowers to (the one two-part
`value`/`valueU64` form; patterns at or above 2^63 ride `valueU64`), so the
canonical rvalue set, the wire tags and both INV-4 legs are unchanged by this
slice (the named constant is an additive producer-side admission only). A
named constant composes with the existing grammar as any other constant:
straight-line return (`rrvUse`), the f64 equality ordering operands
(`BinaryOp Eq`), and the collapsed expression tree. Every other `Global` shape
fails closed with the named prefix `named f64 constant operand outside the
closed v1.24 grammar`: an unknown name, a non-`NamedConst` global kind, a
non-`Normal` src, non-empty operand or initializer generics, a non-`Call`
initializer, an initializer with arguments, a non-opaque or mismatched
initializer function, a non-f64 global or operand type, a `Global` id outside
`translated.global_decls`, and `Move` of a `Global` (only the measured `Copy`
spelling is admitted). Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, thirty-five functions)
adds the eight subjects `inf_const_f`, `neg_inf_const_f`, `nan_const_f`,
`max_const_f`, `min_const_f`, `min_pos_const_f`, `eps_const_f` and
`eq_inf_const_f`, and the fail-closed negative control `copysign_inf_const_f`
(a named constant as a `copysign` argument is a constant operand refused at
canonical validation at this slice; the v1.33 slice below later admits exact
f64 constant arguments of `copysign`, `max`, `min` and `clamp`, and v1.51
below declares its closed sidecar postcondition). The sidecar
states the honest postconditions:
`is_infinite(result) && is_sign_positive(result)` for `INFINITY`,
`is_infinite(result) && is_sign_negative(result)` for `NEG_INFINITY`,
`is_nan(result)` for `NAN`, `is_finite(result) && is_normal(result) &&
is_sign_positive(result)` for `MAX`, `is_finite(result) && is_normal(result)
&& is_sign_negative(result)` for `MIN`, `is_normal(result) &&
is_finite(result) && is_sign_positive(result)` for `MIN_POSITIVE`,
`is_normal(result) && is_sign_positive(result)` for `EPSILON`, and
`result == (is_infinite(x) && is_sign_positive(x))` for `eq_inf_const_f`. The
producer -> canonical constant -> wire -> INV-4 `eaAgree` -> closed-template
renderer -> real Lean kernel acceptance of each honest obligation and refusal
of the wrong claims (`is_finite(result)` and `is_nan(result)` for `INFINITY`,
`is_sign_positive(result)` for `NEG_INFINITY`, `result == result` for `NAN`,
`is_infinite(result)` for `MAX`, `result == 0.0` for `MIN_POSITIVE`, and
`result == is_infinite(x)` for `eq_inf_const_f`) are pinned by tests. Honest
limits: the seven named constants only, never user statics, mutable globals or
arbitrary `Call` initializers; float arithmetic, rounding and numeric
conversions stay fail-closed. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.25 IEEE-754 f64 `signum` (issue #984, sixteenth capability slice).**
The producer admits the measured `f64::signum(x)` intrinsic `Call` shape
(charon 0.1.281): opaque `core::f64::<impl f64>::signum`, safe Rust ABI,
non-variadic, `inputs=[F64]`, `output=F64`, one f64-typed argument, f64
destination, `safety: Inherit`, and an `on_unwind` of `UnwindResume`-only
statements. It lowers to the new canonical rvalue `rrvF64Signum(operand)`; a
constant operand is rejected at canonical validation at this slice (v1.36
below later admits an exact f64 constant argument), a wrong-sort operand
fails closed in both IR derivations, and a wrong destination type fails
closed in the producer. Every other `Call` keeps the historical reason text.
The wire codec adds the additive rvalue tag `0x36` (one operand) on wire
version 3; existing tag encodings stay byte-identical and older readers
reject the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower the
new rvalue to the SAME IR tree:
`if is_nan(x) then 0x7FF8000000000000 else copysign(1.0, x)` where
`copysign` is the v1.23 `rustF64CopySignExpr` / `f64CopySignExpr` tree and
`is_nan` is the v1.9 `rustF64IsNanPredicate` / `f64IsNanPredicate`
predicate. A NaN operand yields the canonical quiet NaN
`0x7FF8000000000000`; every other token yields `+1.0`
(`0x3FF0000000000000`) when the sign bit of `x` is clear and `-1.0`
(`0xBFF0000000000000`) when it is set, which matches the compiler's own
`f64::signum` measured for `+0.0`, `-0.0`, `+1.0`, `-1.0`, `+infinity`,
`-infinity`, a quiet NaN payload and a signalling NaN payload. Unsigned
less-than, linear subtraction and if-then-else only, so the rendered
obligation stays inside the closed `omega` template family. The closed spec
grammar is unchanged at this slice (a `signum(...)` term call stays outside
the closed grammar, because its lowering does not close under the `omega`
template in a proposition). Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/`
(charon 0.1.281, thirty-six functions) adds `signum_f` and the sidecar
declares the honest postcondition `(is_nan(x) && is_nan(result)) ||
(result == 1.0 || result == -1.0)`; the producer -> canonical `rrvF64Signum`
-> wire `0x36` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of that obligation (and of the equivalent forms
`is_nan(x) || is_infinite(result) || is_normal(result)` and
`is_nan(x) || (result == 1.0 || result == -1.0)`) and refusal of the wrong
claims (`result == 1.0`, `result == -1.0`, `result == 1.0 || result == -1.0`,
`(is_nan(x) && is_nan(result)) || (result == 1.0 || result == 2.0)`, and
`is_infinite(result) || is_normal(result)`) are pinned by tests. Honest
limits: bit-pattern signum only, never an IEEE-754 arithmetic or rounding
claim; float arithmetic, numeric conversions and non-finite literals stay
fail-closed. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.26 IEEE-754 f64 negation `-x` (issue #984, seventeenth capability slice).**
The producer admits the measured float negation `UnaryOp` shape (charon
0.1.281): `Assign(dest: <f64 place>, UnaryOp: [{"Neg": "Wrap"}, {"Move" or
"Copy": <f64-typed place>}])`. `decodeUnaryOpAssign` lowers it to the new
canonical rvalue `rrvF64Neg(operand)`; a constant operand is rejected at
canonical validation, a wrong-sort operand fails closed in both IR
derivations, and a wrong destination type fails closed in the producer. Only
`Neg` with the measured `Wrap` form and a typed f64 place operand is
admitted; every other `UnaryOp` shape and every other rvalue kind stays
fail-closed with the historical reason text. The wire codec adds the additive
rvalue tag `0x37` (one operand) on wire version 3; existing tag encodings
stay byte-identical and older readers reject the unknown tag with
`rweUnsupportedKind`. Both INV-4 legs lower the new rvalue to the SAME IR
tree: with `MAX = 2^64 - 1`, `signClear(x) = x < 0x8000000000000000`,
`clearSign(x) = if signClear(x) then x else x - 0x8000000000000000` and
`setSign(x) = if signClear(x) then MAX - ((MAX - x) - 0x8000000000000000)
else x`, `neg(x) = if signClear(x) then setSign(x) else clearSign(x)`. That
flips the sign bit (bit 63) and keeps every other bit: `-0.0` maps to `+0.0`
and back, `+/-infinity` swap signs, and NaN payloads keep their bits with the
sign flipped, which matches the compiler's own unary `-` measured for `+0.0`,
`-0.0`, `+1.0`, `-1.0`, `+infinity`, `-infinity`, a quiet NaN payload and a
signalling NaN payload. The set-sign arm is subtraction-only
(`MAX - ((MAX - x) - 2^63) = x + 2^63` for `x < 2^63`), so a float-only body
carries no `+` node and the renderer never enters the integer overflow
precondition channel. Unsigned less-than, linear subtraction and if-then-else
only, so the rendered obligation stays inside the closed `omega` template
family. The closed spec grammar is unchanged at this slice (the `neg(x)`
term call is admitted later in v1.35 below).
Measured evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/`
(charon 0.1.281, thirty-seven functions) adds `neg_float_f(x: f64) -> f64 { -x }`
and the sidecar declares the honest postcondition
`(is_nan(x) && is_nan(result)) || ((is_sign_negative(result) &&
is_sign_positive(x)) || (is_sign_positive(result) && is_sign_negative(x)))`;
the producer -> canonical `rrvF64Neg` -> wire `0x37` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of that obligation
(and of the equivalent forms `is_nan(x) || (is_sign_negative(result) ||
is_sign_positive(result))` and `is_nan(x) || (is_infinite(result) ||
is_normal(result) || is_subnormal(result) || result == 0.0)`) and refusal of
the wrong claims (the sign-preserving form, the correlated
`is_sign_negative(result) == is_sign_positive(x)` claim, always-negative,
always-positive, NaN-blind, identity and `result == 0.0` claims) are pinned
by tests. Honest limits: bit-pattern sign flip only, never an IEEE-754
arithmetic or rounding claim; float arithmetic, numeric conversions and
non-finite literals stay fail-closed. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.27 IEEE-754 f64 `max` / `min` (issue #984, eighteenth capability slice).**
The producer admits the measured `f64::max(x, y)` and `f64::min(x, y)`
intrinsic `Call` shapes (charon 0.1.281): opaque
`core::f64::<impl f64>::max` / `core::f64::<impl f64>::min`, safe Rust ABI,
non-variadic, `inputs=[F64, F64]`, `output=F64`, two f64-typed arguments, f64
destination, `safety: Inherit`, and an `on_unwind` of `UnwindResume`-only
statements. `isCoreF64MaxCallee` / `isCoreF64MinCallee` plus the new `"max"` /
`"min"` entries in `f64CallIntrinsic` route to the shared two-f64-argument
decoder (the v1.23 `f64::copysign` shape generalised), which lowers `max` to
`rrvF64Max(lhs, rhs)` and `min` to `rrvF64Min(lhs, rhs)`. Wrong argument or
destination sorts fail closed; every other `Call` keeps the historical reason
text (the admitted-intrinsics prefix now names `max` and `min`). A constant
operand is rejected at canonical validation (v1.33 below admits an exact f64
constant operand in this and the `copysign` / `clamp` operand positions), a
wrong-sort operand fails closed in both IR derivations, and a wrong
destination type fails closed in the producer. The wire codec adds the additive rvalue tags `0x38` / `0x39` (two
operands each) on wire version 3; existing tag encodings stay byte-identical
and older readers reject the unknown tag with `rweUnsupportedKind`. Both INV-4
legs lower the new rvalues to the SAME IR trees: with `is_nan` the v1.10
`rustF64IsNanPredicate` / `f64IsNanPredicate` predicate and `<` the v1.17
`rustF64LtPredicate` / `f64LtPredicate` predicate,
`max(x, y) = if is_nan(y) then x else if is_nan(x) then y else if y < x then
x else y` and `min(x, y) = if is_nan(y) then x else if is_nan(x) then y else
if x < y then x else y`. That is the measured compiler behaviour over all 81
operand pairs of the nine representative tokens (`+0.0`, `-0.0`, `+1.0`,
`-1.0`, `+infinity`, `-infinity`, a quiet NaN payload, a negative quiet NaN
payload and a signalling NaN payload): one NaN operand yields the other
operand, both NaN operands yield the first, and an ordered tie yields the
second operand (so `max(+0.0, -0.0)` is `-0.0`, which the compiler documents as
non-deterministic for signed zeros). Unsigned less-than, boolean connectives,
linear arithmetic and if-then-else only, so the rendered obligation stays
inside the closed `omega` template family. The closed spec grammar is
unchanged. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, thirty-nine functions)
adds `max_f(x, y)` and `min_f(x, y)` and the sidecar declares the honest
postcondition `is_nan(result) || result == x || result == y` for both; the
producer -> canonical `rrvF64Max` / `rrvF64Min` -> wire `0x38` / `0x39` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
that obligation (and of the equivalent forms `is_nan(x) || is_nan(y) || result
== x || result == y`, `is_nan(x) || is_nan(y) || ((x <= result) && (y <=
result))` for max, `is_nan(x) || is_nan(y) || ((result <= x) && (result <= y))`
for min, and `is_nan(result) || is_infinite(result) || is_normal(result) ||
is_subnormal(result) || result == 0.0`) and refusal of the wrong claims
(`result == x || result == y`, the opposite-direction bounds, the NaN-guarded
one-operand forms, `result == x`, `result == y` and the NaN-only claim) are
pinned by tests, and concrete IR evaluation of both bodies matches the
compiler-measured 81-pair matrix with zero mismatches. Honest limits:
bit-pattern max/min only, never an IEEE-754 arithmetic or rounding claim; the
signed-zero tie is documented non-deterministic by the compiler, so no tie
sign is claimed; float arithmetic, numeric conversions and non-finite literals
stay fail-closed. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.28 IEEE-754 f64 `next_up` / `next_down` (issue #984, nineteenth capability
slice).** The producer admits the measured `f64::next_up(x)` and
`f64::next_down(x)` intrinsic `Call` shapes (charon 0.1.281): opaque
`core::f64::<impl f64>::next_up` / `core::f64::<impl f64>::next_down`, safe
Rust ABI, non-variadic, `inputs=[F64]`, `output=F64`, one f64-typed argument,
f64 destination, `safety: Inherit`, and an `on_unwind` of `UnwindResume`-only
statements. `isCoreF64NextUpCallee` / `isCoreF64NextDownCallee` plus the new
`"next_up"` / `"next_down"` entries in `f64CallIntrinsic` lower them to the
new canonical rvalues `rrvF64NextUp(operand)` / `rrvF64NextDown(operand)`.
Wrong argument or destination sorts fail closed; every other `Call` keeps the
historical reason text (the admitted-intrinsics prefix now names `next_up` and
`next_down`). A constant operand is rejected at canonical validation at this
slice (v1.39 below later admits an exact f64 constant argument), a
wrong-sort operand fails closed in both IR derivations, and a wrong
destination type fails closed in the producer. The wire codec adds the
additive rvalue tags `0x3A` / `0x3B` (one operand each) on wire version 3;
existing tag encodings stay byte-identical and older readers reject the
unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower the new rvalues
to the SAME IR trees: with `is_nan` the v1.10 `rustF64IsNanPredicate` /
`f64IsNanPredicate` predicate, `next_up(x)` yields `x` when `x` is NaN or
`+infinity` (`0x7FF0000000000000`), yields the smallest positive subnormal
`0x0000000000000001` for either zero token, and otherwise steps one in the
unsigned bit-pattern order toward the sign of `x` (`x - 1` when the sign bit
is set, `MAX - ((MAX - x) - 1)` when it is clear); `next_down(x)` yields `x`
when `x` is NaN or `-infinity` (`0xFFF0000000000000`), yields the smallest
negative subnormal `0x8000000000000001` for either zero token, and otherwise
steps the other way (`x - 1` when the sign bit is clear, `MAX - ((MAX - x) -
1)` when it is set). That matches the compiler's own `next_up` / `next_down`
measured over `+0.0`, `-0.0`, the smallest and largest positive/negative
subnormals, `+1.0`, `-1.0`, the max finite patterns, both infinities, a quiet
NaN payload and a signalling NaN payload. The positive/negative step uses the
subtraction-only set-sign form, so a float-only body carries no `+` node and
the renderer never enters the integer overflow precondition channel. Unsigned
less-than, linear subtraction and if-then-else only, so the rendered
obligation stays inside the closed `omega` template family. The closed spec
grammar is unchanged. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, forty-one functions)
adds `next_up_f(x)` and `next_down_f(x)` and the sidecar declares the honest
postconditions `is_nan(x) || x <= result` (next_up) and `is_nan(x) || result
<= x` (next_down); the producer -> canonical `rrvF64NextUp` / `rrvF64NextDown`
-> wire `0x3A` / `0x3B` -> INV-4 `eaAgree` -> closed-template renderer ->
real Lean kernel acceptance of those obligations (and of the equivalent forms
`is_nan(x) || !(result < x)` / `is_nan(x) || !(x < result)` and the
value-class disjunction `is_nan(x) || is_infinite(result) || is_normal(result)
|| is_subnormal(result) || result == 0.0`) and refusal of the wrong claims
(the reversed ordering, the identity `result == x`, the NaN-only claim,
`is_nan(result)` and `result == 1.0`) are pinned by tests, and concrete IR
evaluation of both bodies matches the compiler-measured 14-token matrix with
zero mismatches. Honest limits: bit-pattern nextUp/nextDown only, never an
IEEE-754 arithmetic or rounding claim; float arithmetic, numeric conversions
and non-finite literals stay fail-closed. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.29 `core::f64::consts` module constants (issue #984, twentieth capability
slice).** The producer admits the measured `Copy{kind: {Global: {id, generics:
{empty}}}, ty: f64}` operand when `translated.global_decls[id]` is a
`NamedConst` / `src: Normal` entry named `[core, f64, consts, NAME]` with an
f64 type and a zero-argument `Call` value to the opaque zero-argument
`core::f64::consts::NAME` function (safe Rust ABI, non-variadic, `inputs=[]`,
`output=F64`). This is the v1.24 named-constant admission extended to the
`core::f64::consts` module path (the v1.24 slice covered the seven
`core::f64::<impl f64>::*` associated constants; the module path is the third
name-path element `Ident consts` instead of the inherent impl block). The
`f64ConstsNamedBits` table maps each of the nineteen module constants to its
exact binary64 bit pattern (each verified by a Rust `to_bits()` printout):
`PI` `0x400921FB54442D18`, `TAU` `0x401921FB54442D18`, `E`
`0x4005BF0A8B145769`, `SQRT_2` `0x3FF6A09E667F3BCD`, `FRAC_PI_2`
`0x3FF921FB54442D18`, `FRAC_PI_3` `0x3FF0C152382D7366`, `FRAC_PI_4`
`0x3FE921FB54442D18`, `FRAC_PI_6` `0x3FE0C152382D7366`, `FRAC_PI_8`
`0x3FD921FB54442D18`, `FRAC_1_PI` `0x3FD45F306DC9C883`, `FRAC_2_PI`
`0x3FE45F306DC9C883`, `FRAC_2_SQRT_PI` `0x3FF20DD750429B6D`, `FRAC_1_SQRT_2`
`0x3FE6A09E667F3BCD`, `LN_2` `0x3FE62E42FEFA39EF`, `LN_10`
`0x40026BB1BBB55516`, `LOG2_E` `0x3FF71547652B82FE`, `LOG2_10`
`0x400A934F0979A371`, `LOG10_E` `0x3FDBCB7B1526E50E`, `LOG10_2`
`0x3FD34413509F79FF`. Each lowers to the same canonical `ropConstant` f64
operand the v1.21 exact float literal lowers to (the one two-part
`value`/`valueU64` form), so canonical, wire, INV-4 and the closed spec
grammar are unchanged (no new rvalue, wire tag, or Lean variant). Fail-closed
surface: every other `Global` shape (unknown name, non-`NamedConst` kind,
non-`Normal` src, arguments, non-empty generics, non-`Call` initializer,
non-opaque or mismatched initializer function, non-f64 type, out-of-range
Global id, `Move` of a `Global`) fails closed with the named `named f64
constant operand outside the closed v1.24 grammar` prefix (the v1.24 reason
text is kept byte-for-byte; a consts-path unknown name says `consts constant
'<NAME>' outside the closed v1.29 set (the 19 core::f64::consts f64 constants
only)`). Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, forty-nine functions)
adds `pi_const_f`, `tau_const_f`, `e_const_f`, `sqrt2_const_f`,
`frac_pi_2_const_f`, `ln2_const_f`, `log2_e_const_f` and `log10_2_const_f`
(each `(x: f64) -> f64 { let _ = x; core::f64::consts::NAME }`) and the
sidecar declares the honest postcondition `is_normal(result) &&
is_sign_positive(result)` for all eight; the producer -> canonical constant
-> wire -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of that obligation (and of `is_finite(result) && is_normal(result)
&& is_sign_positive(result)`) and refusal of the wrong claims
(`is_sign_negative(result)`, `is_infinite(result)`, `is_nan(result)`,
`is_subnormal(result)`, `result == 0.0`, `result == 1.0`) are pinned by
tests. Honest limits: the nineteen module constants only, never user statics,
mutable globals or arbitrary `Call` initializers; float arithmetic, rounding
and numeric conversions stay fail-closed. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.30 IEEE-754 f64 `clamp` (issue #984, twenty-first capability slice).** The
producer admits the measured `f64::clamp(x, lo, hi)` intrinsic `Call` shape
(charon 0.1.281): opaque `core::f64::<impl f64>::clamp`, safe Rust ABI,
non-variadic, `inputs=[F64, F64, F64]`, `output=F64`, three f64-typed
arguments (x then lo then hi), f64 destination, `safety: Inherit`, and an
`on_unwind` of `UnwindResume`-only statements. `isCoreF64ClampCallee` plus the
new `"clamp"` entry in `f64CallIntrinsic` routes to `decodeClampCall`, which
lowers the call to the new canonical rvalue `rrvF64Clamp(x, lo, hi)`. Wrong
argument count, non-f64 argument sorts, a non-f64 destination and a non-
`Inherit` safety fail closed; every other `Call` keeps the historical reason
text (the admitted-intrinsics prefix now names `clamp`). A constant operand is
rejected at canonical validation (v1.33 below admits an exact f64 constant
operand in this and the `copysign` / `max` / `min` operand positions), a
wrong-sort operand fails closed in both IR derivations, and a wrong
destination type fails closed in the producer. The
wire codec adds the additive rvalue tag `0x3C` (three operands: lhs, lo, hi)
on wire version 3; existing tag encodings stay byte-identical and older
readers reject the unknown tag with `rweUnsupportedKind`. A shared
`deserializeOneOperandRvalue` helper (used by `abs`, `to_bits`, `from_bits`,
`signum`, `neg`, `next_up`, `next_down`) keeps `deserializeRvalueWire` within
the 150 effective-SLOC limit. Both INV-4 legs lower the new rvalue to the SAME
IR tree: `clamp(x, lo, hi) = if x < lo then lo else if hi < x then hi else x`
using the v1.17 less-than predicate, so a NaN `x` yields `x` itself (both
comparisons false). That matches the compiler's own clamp measured over
`+0.0`, `-0.0`, `+1.0`, `-1.0`, both infinities and a NaN payload with the
range `[-1.0, 1.0]`. The body the compiler lowers is `if x < min { min } else
if x > max { max } else { x }` (the `min <= max` panic precondition is a
separate caller obligation and is not part of this slice). Unsigned less-than,
boolean connectives, linear arithmetic and if-then-else only, so the rendered
obligation stays inside the closed `omega` template family. The closed spec
grammar is unchanged. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, fifty functions) adds
`clamp_f(x, lo, hi) = x.clamp(lo, hi)` and the sidecar declares the honest
postcondition `is_nan(x) || result == lo || result == hi || (!(result < lo) &&
!(hi < result))`; the producer -> canonical `rrvF64Clamp` -> wire `0x3C` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
that obligation (and of the equivalent forms `is_nan(x) || !(result < lo) ||
result == hi`, `is_nan(x) || result == lo || !(hi < result)`,
`is_nan(x) || (!(result < lo) || !(hi < result))` and the value-class
disjunction `is_nan(x) || is_infinite(result) || is_normal(result) ||
is_subnormal(result) || result == 0.0`) and refusal of the wrong claims
(`result == lo || result == hi`, `is_nan(x) || result == x`,
`is_nan(x) || is_nan(result)`, `is_nan(x) || (lo <= result && result <= hi)`,
`is_nan(x) || result <= hi` and `result == 1.0`) are pinned by tests, and
concrete IR evaluation of the body matches the compiler-measured 7-token
matrix with zero mismatches. Honest limits: bit-pattern token order only,
never an IEEE-754 arithmetic or rounding claim; float arithmetic, numeric
conversions and non-finite literals stay fail-closed. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.31 f64 spec term calls (issue #984, twenty-second capability slice).** The
closed spec grammar admits the seven f64 TERM-CALL forms `abs(x)`,
`next_up(x)`, `next_down(x)` (one argument), `copysign(x, y)`, `max(x, y)`,
`min(x, y)` (two arguments) and `clamp(x, lo, hi)` (three arguments). The
parser (`specF64TermCall` in `src/cli/rust_lane_cli.nim`) requires every
argument to be a closed spec term of sort f64, returns sort f64 with
`isProp` false, and lowers the call to the SAME `rustF64*Expr` tree the body
derivation uses (`rustF64AbsExpr`, `rustF64CopySignExpr`, `rustF64MaxExpr`,
`rustF64MinExpr`, `rustF64ClampExpr`, `rustF64NextUpExpr`,
`rustF64NextDownExpr`), so a spec postcondition can name the operation
directly, for example `is_nan(x) || result == abs(x) || result == x` for `abs_f`,
`is_nan(x) || result == copysign(x, y)` for `copysign_f`,
`is_nan(x) || is_nan(y) || result == max(x, y)` / `min(x, y)` for the
`max_f` / `min_f` fixtures, `is_nan(result) || result == clamp(x, lo, hi)`
for `clamp_f`, and `is_nan(x) || result == next_up(x)` / `next_down(x)` for
the `next_up_f` / `next_down_f` fixtures. The terms compose with the existing
equality, ordering and predicates, so forms such as `abs(result) == abs(x)`,
`abs(x) <= abs(y)`, `is_sign_positive(abs(x))` and `!(abs(x) < 0.0)` parse
and render inside the closed `omega` template family. The producer, canonical,
wire and INV-4 legs are unchanged: the slice only widens the spec-post
grammar's f64 term vocabulary. Measured evidence: `specF64TermCall`'s parse
and tree expectations for all seven forms, the composition forms, and the
fail-closed controls (wrong arity, non-f64 arguments, a term-call name
without a call, unknown call names) are pinned in
`tests/unit/test_rust_f64_is_finite.nim`; the rendered obligations for the
seven fixture subjects are kernel-accepted (honest guarded forms) and refused
when the guard is dropped (unguarded equality on NaN), and the committed
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` states the
seven term-call postconditions. Honest limits: the seven closed term names
only, never user function calls; the closed set, the template family and the
producer stay fail-closed. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.32 IEEE-754 f64 body inequality `!=` (issue #984, twenty-third capability
slice).** The producer admits the measured straight-line `BinaryOp(Ne)` on two
f64 operands with a bool destination (charon 0.1.281: the same measured
operand/type-annotation shape the v1.17 ordering branch accepts, now also for
the `Ne` form). The producer's ordering branch maps `Ne` to the new canonical
`RustBinOpForm.rboNe`, and the wire codec adds the additive form code `8`
(`rwcBinOpNe`) on wire version 3: existing form encodings stay byte-identical
and older readers fail closed on the unknown form code. Both INV-4 legs lower
`rboNe` to the SAME IR tree: `not(rustF64EqPredicate(x, y))`, the v1.12
IEEE-754 equality predicate negated (so a NaN operand pair is unequal,
`+0.0 != -0.0` is false, bit-identical non-NaN patterns are equal, and the
predicate uses only unsigned less-than and boolean negation, keeping the
rendered obligation inside the closed `omega` template family). The
collapsed-expression-tree form stays fail-closed at this slice: `rboNe`
inside an `rrvExpr` tree is refused on both legs with the collapse reason
(the collapsed-tree f64 `Ne` is admitted later by v1.47 below, on two f64
operands only), and `rboNe` on non-f64 or mixed-sort operands fails closed in
both derivations; a wrong destination type fails closed in the producer. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, fifty-one functions)
adds `ne_f(x, y) = x != y` and the sidecar declares the honest postcondition
`result == (x != y)`; the producer -> canonical `rrvBinaryOp rboNe` -> wire
form code `8` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of `result == (x != y)` and the equivalent
`result == !(x == y)` and `is_nan(x) || is_nan(y) || result == (x != y)`, and
refusal of `result == (x == y)`, `result == true`, `result == false`,
`is_nan(x) || is_nan(y) || result == true` and `(x == y) || result == false`,
are pinned by tests. Honest limits: the straight-line `BinaryOp(Ne)` form
only, never a collapsed `Expr`-tree form, arithmetic or rounding; the closed
spec grammar is unchanged. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.33 f64 constant arguments of `copysign` / `max` / `min` / `clamp` (issue #984,
twenty-fourth capability slice).** The producer admits the measured `Const`
argument operand of the two- and three-argument f64 intrinsic `Call` shapes
(charon 0.1.281: the `Const` payload `Value: [id, [Float 0.5 F64, ty]]` or
the interned `Const{Deduplicated: id}` form) on `copysign`, `max`, `min` and
`clamp`. `decodeTwoF64Call` and `decodeClampCall`
take the operand type from the decoded constant itself (the constant's own
interned f64 type) instead of requiring a `ty` annotation on the argument node;
the decoded operand is the same canonical `ropConstant` f64 bit-pattern operand
the v1.21 float literal uses, in any argument position (receiver or argument,
for example `0.5_f64.max(x)`), and every other argument sort still fails closed
with the `argument type is not f64` prefix. Canonical validation admits exact
f64 constants in the operand positions of `rrvF64CopySign`, `rrvF64Max`,
`rrvF64Min` and `rrvF64Clamp` and still refuses a non-f64 constant (the
1-argument intrinsics `abs` / `signum` / `neg` / `next_up` / `next_down` keep
refusing constant operands at this slice, and an exact constant in a
1-argument call stays fail-closed in the producer with `Call argument without
a type annotation`; v1.36 below later admits an exact f64 constant argument
of `signum` only).
The tree, wire tags and both INV-4 legs are unchanged (the constant is an
ordinary `ropConstant` operand; `operandExpr` already lowers it to the literal
bit-pattern token on both legs). The closed spec grammar is unchanged: the
v1.31 term calls and the v1.22 exact f64 literals compose, for example
`is_nan(result) || result == clamp(x, 0.0, 1.0)` for `clamp_range_f`,
`result == max(x, 0.5)` and `result == min(x, 0.5)` for `max_half_f` /
`min_half_f`, `is_nan(x) || result == copysign(x, -1.0)` for `copysign_neg_f`
and `result == max(0.5, x)` for `max_half_lhs_f`. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
fifty-seven functions) adds the five subjects `clamp_range_f`, `max_half_f`,
`min_half_f`, `copysign_neg_f` and `max_half_lhs_f`, plus the fail-closed
negative control `abs_const_recv_f` (a constant argument of the 1-argument
`abs` intrinsic, admitted later by v1.43 below; its closed sidecar
postcondition is declared later by v1.51 below); the sidecar declares the five honest postconditions and the
producer -> canonical constant operand -> wire -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of each honest
obligation is pinned by tests, with kernel refusal of the wrong claims
(`result == clamp(x, 0.0, 1.0)` unguarded, `result == clamp(x, 0.0, 2.0)`,
`result == x`, `result == max(x, 1.0)`, `result == 0.5`, `result == max(x, 0.5)`
for `min_half_f`, `result == copysign(x, -1.0)` unguarded, and the positive
sign and swapped constant claims `result == copysign(x, 1.0)` and
`result == max(0.5, 1.0)`). Honest limits: exact binary64
constants only (never a rounded literal), the four two/three-argument
intrinsics only, never arithmetic, rounding or conversions. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.34 straight-line boolean negation `UnaryOp Not` (issue #984, twenty-fifth
capability slice).** The producer admits the measured straight-line boolean
negation shape (charon 0.1.281): `Assign(dest: <bool place>, UnaryOp: ["Not",
{"Move" or "Copy": <bool-typed place>}])`. The operator is the JSON string
`Not` and the payload is handled by `decodeUnaryOpNotAssign`; the existing
float negation branch (`{"Neg": "Wrap"}` on an f64 operand) is unchanged. It
lowers to the new canonical rvalue `rrvBoolNot(operand)`; canonical validation
rejects a constant operand, both IR derivations require an `rtyBool` operand
and the producer requires a bool destination and a typed bool place operand,
so a non-bool operand or destination and a non-place operand fail closed with
the named `UnaryOp Not outside the closed v1 grammar` prefix. Every other
`UnaryOp` shape stays fail-closed. The wire codec adds the additive rvalue tag
`0x3D` (one operand) on wire version 3; existing tag encodings stay
byte-identical and older readers reject the unknown tag with
`rweUnsupportedKind`. Both INV-4 legs lower the new rvalue to the SAME IR
tree: the VALUE complement `1 - operand` over the Int 0/1 bool value
(subtraction only, so the rendered obligation stays inside the closed `omega`
template family; over the bool domain `{0, 1}` it is the boolean negation, and
its Prop view is the existing coercion `e = 1` applied to the complement, so
the unary `!` renders as `not ((1 - operand) = 1)`). A
non-return bool destination bound to a Prop-valued rvalue is embedded as
`ite(prop, 1, 0)` on both legs (the same embedding the bool return uses), so
a later bool operand reads a well-sorted Int value. The closed spec grammar is
unchanged: the existing unary `!` already lowers a bool value operand to
`e = 1` and negates the Prop, so `result == !is_finite(x)`, `result == !(x ==
y)`, `result == !(x < y)` and `result == !b` render and are kernel-accepted,
while `result == is_finite(x)`, `result == (x == y)`, `result == (x < y)` and
`result == b` are refused. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, sixty-three functions)
adds the four subjects `not_bool_f`, `not_eq_f`, `not_lt_f` and `not_param_f`,
plus two negative controls at this slice: `not_local_f` reads the predicate
result from a local binding and lowers through a `Borrowck` statement outside
the straight-line grammar (admitted later by v1.42 below), and
`not_and_param_f` negates a short-circuit `&&` expression and lowers through a
`Switch` collapse that has no `Not` rvalue at this slice (admitted later by
v1.48 below).
The sidecar declares the four honest postconditions and the producer ->
canonical `rrvBoolNot` -> wire `0x3D` -> INV-4 `eaAgree` -> closed-template
renderer -> real Lean kernel acceptance of each honest obligation is pinned by
tests, with kernel refusal of the wrong claims. Honest limits: the
straight-line `UnaryOp Not` on a bool place only, never a collapsed `Expr`
tree, a `Switch` collapse at this slice (the collapsed-tree boolean negation
`UnaryOp Not` is admitted later by v1.48 below), a `Borrowck` shape (see v1.42
below), float arithmetic or rounding. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.35 `neg(x)` spec term call (issue #984, twenty-sixth capability slice).**
The closed spec grammar admits one more one-argument f64 TERM-CALL form:
`neg(x)`. The parser (`specF64TermCall` in `src/cli/rust_lane_cli.nim`)
requires the argument to be a closed spec term of sort f64, returns sort f64
with `isProp` false, and lowers the call to the SAME `rustF64NegExpr` tree
the v1.26 float negation body derivation uses, so a postcondition can name
the operation directly: `is_nan(x) || result == neg(x)` for `neg_float_f`.
The term composes with the existing equality, ordering and predicates, so
forms such as `neg(neg(x)) == x` (under the NaN guard),
`is_sign_negative(neg(x))` and `is_nan(x) || neg(x) == neg(neg(neg(x)))`
parse and render inside the closed `omega` template family. The producer,
canonical, wire and INV-4 legs are unchanged: the slice only widens the
spec-post grammar's f64 term vocabulary. Measured evidence:
`specF64TermCall`'s parse and tree expectations for the form, the
composition forms, and the fail-closed controls (wrong arity, non-f64
arguments, a term-call name without a call, unknown call names) are pinned
in `tests/unit/test_rust_f64_is_finite.nim`; the rendered obligation for the
fixture subject is kernel-accepted and refused when the guard is dropped
(unguarded equality on NaN), and the committed sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` states the term-call
postcondition. Honest limits: this closed term name only, never user
function calls; a `signum(x)` term call stays outside the closed grammar
because the signum tree carries a nested ground `if` that does not close
under `omega` in a proposition; the closed set, the template family and the
producer stay fail-closed. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.36 exact f64 constant argument of `signum` (issue #984, twenty-seventh
capability slice).** The producer admits the measured `Const` argument
operand of the one-argument `f64::signum(x)` intrinsic `Call` shape (charon
0.1.281: `Call` with `args: [{"Const": {"Deduplicated": id}}]` resolving to
the f64 `Float 1.5` constant). `decodeCallStmt` takes the operand type from
the decoded constant for this one shape (an exact binary64 constant, never a
rounded literal; a non-f64 constant fails closed with the named argument
sort prefix) and admits it only for `signum`; an exact constant argument of
`abs`, `neg`, `next_up` or `next_down` still fails closed in the producer
with `Call argument without a type annotation` (`abs` is admitted later by
v1.43 below and the `neg` trait method by v1.44 below), and the v1.33
fail-closed control `abs_const_recv_f` is unchanged at this slice (admitted
later by v1.43 below). Canonical validation admits a
`ropConstant` operand in the `rrvF64Signum` operand position only when the
constant type is f64 (a non-f64 constant is refused with
`rceUnsupportedGrammar`), and the other one-argument rvalues keep refusing
constant operands. The operand is the same `ropConstant` f64 bit-pattern
operand the v1.21 float literal uses, so the tree, the wire tag `0x36` and
both INV-4 legs are unchanged. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, sixty-four functions)
adds the subject `signum_const_f(x: f64) -> f64` (body `1.5_f64.signum()`),
whose LLBC `Const{Deduplicated: 5}` resolves to the f64 constant `1.5`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `result == 1.0`, and the producer -> canonical
`rrvF64Signum` with a constant operand -> wire -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of `result == 1.0`
and the guard form `is_nan(result) || result == 1.0` is pinned by tests,
with kernel refusal of `result == -1.0`, `result == x`,
`is_sign_negative(result)` and `result < 0.0`. Honest limits: exact binary64
constants only, the `signum` intrinsic only, never arithmetic, rounding or
conversions; the closed spec grammar and the template family are unchanged.
Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.37 exact f64 constant argument of the seven predicate intrinsics (issue #984,
twenty-eighth capability slice).** The producer admits the measured `Const`
argument operand of the one-argument bool-returning predicate intrinsic `Call`
shapes (`is_finite`, `is_nan`, `is_infinite`, `is_sign_negative`,
`is_sign_positive`, `is_normal`, `is_subnormal`; charon 0.1.281: `Call` with
`args: [{"Const": {"Deduplicated": id}}]` resolving to the f64 `Float 1.5`,
`Float -1.5` and `Float 0.5` constants). `decodeCallStmt` takes the operand
type from the decoded constant for those seven shapes and admits it only when
the constant type is f64 (a non-f64 constant fails closed with the named
argument sort prefix); the one-argument f64-returning `abs`, `neg`, `next_up`
and `next_down` intrinsics still fail closed with `Call argument without a
type annotation`, and the v1.33 fail-closed control `abs_const_recv_f` is
unchanged at this slice (admitted later by v1.43 below). Canonical validation admits a `ropConstant` operand in the operand
position of the seven predicate rvalues (`rrvIsFinite`, `rrvIsNan`,
`rrvIsInfinite`, `rrvIsSignNegative`, `rrvIsSignPositive`, `rrvIsNormal`,
`rrvIsSubnormal`) only when the constant type is f64; a non-f64 constant is
refused with `rceUnsupportedGrammar`. The operand is the same `ropConstant`
f64 bit-pattern operand the v1.21 float literal uses, so the tree, the wire
tags `0x28`-`0x2E`, the closed spec grammar and both INV-4 legs are
unchanged. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, sixty-seven functions)
adds the subjects `is_finite_const_f(x: f64) -> bool` (body
`1.5_f64.is_finite()`), `is_sign_negative_const_f(x: f64) -> bool` (body
`(-1.5_f64).is_sign_negative()`) and `is_normal_const_f(x: f64) -> bool` (body
`0.5_f64.is_normal()`), whose LLBC `Const{Deduplicated: 5}`, `{3}` and `{2}`
resolve to the f64 constants `1.5`, `-1.5` and `0.5`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postconditions `result == is_finite(1.5)`,
`result == is_sign_negative(-1.5)` and `result == is_normal(0.5)`, and the
producer -> canonical predicate rvalue with a constant operand -> wire ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
the three honest postconditions is pinned by tests, with kernel refusal of
the negated, parameter, opposite-sign, subnormal and parameter claims. Honest
limits: exact binary64 constants only, the seven predicate intrinsics only,
never arithmetic, rounding or conversions; the closed spec grammar and the
template family are unchanged. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.38 exact constant argument of `to_bits` / `from_bits` (issue #984,
twenty-ninth capability slice).** The producer admits the measured `Const`
argument operand of the one-argument `f64::to_bits` (f64 -> u64) and
`f64::from_bits` (u64 -> f64) intrinsic `Call` shapes (charon 0.1.281:
`Call` with `args: [{"Const": {"Deduplicated": id}}]` resolving to the f64
`Float 1` constant for `to_bits`, and
`args: [{"Const": {"Value": [id, [{"Integer": {"Unsigned": ["U64", "4607182418800017408"]}}, ty]]}}]`
for `from_bits`). `decodeCallStmt` takes the operand type from the decoded
constant for those two shapes and admits it only when the constant type is
f64 (`to_bits`) or u64 (`from_bits`); a wrong-sort constant fails closed with
the named argument sort prefix. Canonical validation admits a `ropConstant`
operand in the `rrvF64ToBits` operand position only when the constant type is
f64 and in the `rrvF64FromBits` operand position only when the constant type
is u64 (width 64); a wrong-sort constant is refused with
`rceUnsupportedGrammar`. The operand is the same two-part literal token value
the earlier slices use, so the tree, the wire tags `0x30` / `0x34`, the
closed spec grammar and both INV-4 legs are unchanged. Measured evidence:
the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
sixty-nine functions) adds the subjects `from_bits_const_f(x: f64) -> f64`
(body `f64::from_bits(0x3FF0000000000000)`, which `from_bits` receives as
the u64 `Const` value `4607182418800017408`) and `to_bits_const_f(x: f64) ->
u64` (body `1.0_f64.to_bits()`), whose LLBC `Const{Deduplicated: 8}` and
`Const{Value: [10, ...]}` resolve to the f64 constant `1` and the u64
constant `4607182418800017408`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postconditions `result == 1.0` for `from_bits_const_f` and
`result == 4607182418800017408` for `to_bits_const_f`, and the producer ->
canonical reinterpretation rvalue with a constant operand -> wire -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of both
honest postconditions is pinned by tests, with kernel refusal of the wrong
values (`result == 0.5` for `from_bits_const_f`, `result == 0` for
`to_bits_const_f`). Honest limits: exact binary64 and exact u64 constants
only, the `to_bits` / `from_bits` intrinsics only, never arithmetic, rounding
or numeric conversions; the closed spec grammar and the template family are
unchanged. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.39 exact f64 constant argument of `next_up` / `next_down` (issue #984,
thirtieth capability slice).** The producer admits the measured `Const`
argument operand of the one-argument `f64::next_up` and `f64::next_down`
intrinsic `Call` shapes (charon 0.1.281: `Call` with
`args: [{"Const": {"Deduplicated": id}}]` resolving to the f64 `Float 1`
constant). `decodeCallStmt` takes the operand type from the decoded constant
for those two shapes and admits it only when the constant type is f64; the
one-argument f64-returning `abs` and `neg` intrinsics still fail closed with
`Call argument without a type annotation` (`abs` is admitted later by v1.43 below and the `neg` trait
method by v1.44 below), and the v1.33 fail-closed control `abs_const_recv_f`
is unchanged at this slice. Canonical validation admits a `ropConstant`
operand in the `rrvF64NextUp` / `rrvF64NextDown` operand positions only when
the constant type is f64; a non-f64 constant is refused with
`rceUnsupportedGrammar`. The operand is the same `ropConstant` f64
bit-pattern operand the v1.21 float literal uses, so the tree, the wire tags
`0x3A` / `0x3B`, the closed spec grammar and both INV-4 legs are unchanged.
Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, seventy-one
functions) adds the subjects `next_up_const_f(x: f64) -> f64` (body
`1.0_f64.next_up()`) and `next_down_const_f(x: f64) -> f64` (body
`1.0_f64.next_down()`), whose LLBC `Const{Deduplicated: 8}` resolves to the
f64 constant `1`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postconditions `is_nan(result) || !(result < 1.0)` for `next_up_const_f` and
`is_nan(result) || !(1.0 < result)` for `next_down_const_f` (an exact decimal
literal for `next_up(1.0)` / `next_down(1.0)` is not representable in
binary64, so the order forms are stated), and the producer -> canonical
`rrvF64NextUp` / `rrvF64NextDown` with a constant operand -> wire -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of both
honest postconditions (and the alternative order forms `is_nan(result) ||
(1.0 < result)` and `is_nan(result) || (result < 1.0)`) is pinned by tests,
with kernel refusal of `result == 1.0` and the unguarded order claims
`!(1.0 < result)` and `!(result < 1.0)`. Honest limits: exact binary64
constants only, the `next_up` / `next_down` intrinsics only, never
arithmetic, rounding or conversions; the closed spec grammar and the
template family are unchanged. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.40 exact u32/u64 constant integer-to-f64 cast (issue #984, thirty-first
capability slice).** The producer admits the measured integer-to-float cast
`UnaryOp` shape (charon 0.1.281): `Assign(dest: <f64 place>, UnaryOp:
[{"Cast": {"Scalar": [{"Integer": {"Unsigned": "U32" | "U64"}}, {"Float":
"F64"}]}}, {"Const": {"Value": [id, [{"Integer": {"Unsigned": [ty,
"<decimal>"]}}, tyref]]}}])`. Only an EXACT unsigned integer constant whose
value is exactly representable in binary64 (at most 53 significant bits) is
admitted: `f64ExactBitsFromUnsigned` maps the integer to its exact binary64
bit pattern (zero maps to `+0.0`) and the assignment lowers to the canonical
f64 literal operand (`rrvUse` with a `ropConstant` f64 token), so the tree,
the wire encoding and both INV-4 legs are the v1.21 literal path and no new
wire tag is added. A non-constant operand, a rounded integer (for example
`2^53 + 1`), a signed integer source, a non-f64 destination and every other
`Cast` stay fail-closed with the named `UnaryOp Cast outside the closed v1
grammar` prefix. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, seventy-three
functions) adds the subjects `u64_to_f64_const_f(x: u64) -> f64` (body
`7_u64 as f64`, lowered to the f64 literal `7.0` = `0x401C000000000000`) and
`u32_to_f64_const_f(x: u64) -> f64` (body `4294967295_u32 as f64`, lowered
to the f64 literal `4294967295.0` = `0x41EFFFFFFFE00000`), whose LLBC
`Const{Value: [11, ...]}` and `Const{Value: [12, ...]}` carry the integer
constants `7` and `4294967295`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postconditions `result == 7.0` and `result == 4294967295.0`, and the producer
-> canonical f64 literal -> wire -> INV-4 `eaAgree` -> closed-template
renderer -> real Lean kernel acceptance of both honest postconditions is
pinned by tests, with kernel refusal of the wrong values (`result == 8.0`,
`result == 4294967294.0`, `result == 0.0`) and producer refusal of the
non-constant, rounded, signed-source and non-f64-destination controls. Honest
limits: exact constants only, never rounding (a parameter `u64 as f64` cast
remains fail-closed), never arithmetic or other conversions; the closed spec
grammar and the template family are unchanged. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.41 exact f64 constant float-to-u32/u64 cast (issue #984, thirty-second
capability slice).** The producer admits the measured float-to-integer cast
`UnaryOp` shape (charon 0.1.281): `Assign(dest: <u32|u64 place>, UnaryOp:
[{"Cast": {"Scalar": [{"Float": "F64"}, {"Integer": {"Unsigned": "U32" |
"U64"}}]}}, {"Const": {"Value": [id, [{"Float": {"value": "<decimal>",
"ty": "F64"}}, tyref]]}}])`. It is the mirror of the v1.40 integer-to-f64
cast. Only an EXACT non-negative integral f64 constant in the destination
range is admitted: `f64BitsToExactUnsigned` maps the binary64 bit pattern to
the exact integer (zero of either sign maps to 0) and the assignment lowers to
the canonical integer literal operand (`rrvUse` with a `ropConstant` u32/u64
token), so the tree, the wire encoding and both INV-4 legs are the existing
integer literal path and no new wire tag is added. A place operand (for
example the parameter cast `x as u32`), a fractional constant (`1.5`), a
negative constant, a NaN, an infinity, a constant at or above `2^width` (Rust
`as` truncation and saturation are outside the closed grammar) and every other
`Cast` stay fail-closed with the named `UnaryOp Cast outside the closed v1
grammar` prefix. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, seventy-six functions)
adds the subjects `f64_to_u32_const_f(x: f64) -> u32` (body `7.0_f64 as u32`,
lowered to the u32 literal `7`) and `f64_to_u64_const_f(x: f64) -> u64` (body
`4294967295.0_f64 as u64`, lowered to the u64 literal `4294967295`), whose
LLBC `Const{Value: [13, ...]}` and `Const{Value: [14, ...]}` carry the float
constants `7` and `4294967295`; the fixture also carries the fail-closed
parameter cast control `f64_to_u32_param_f(x: f64) -> u32` (body `x as u32`);
the sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postconditions `result == 7` and `result == 4294967295`, and the
producer -> canonical integer literal -> wire -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of both honest
postconditions is pinned by tests, with kernel refusal of the wrong values
(`result == 8`, `result == 4294967294`, `result == 0`) and producer refusal of
the parameter operand, fractional, negative, non-finite and out-of-range
controls. Honest limits: exact constants only, never truncation, saturation or
rounding, never parameter conversions; the closed spec grammar and the
template family are unchanged. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.42 straight-line `Borrowck` `FakeRead` placeholder (issue #984,
thirty-third capability slice).** The producer admits the measured LLBC
straight-line borrow-checker placeholder (charon 0.1.281):
`{"Borrowck": {"FakeRead": {"kind": {"Local": <n>}, "ty": <type ref>}}}`
handled by `decodeBorrowckFakeRead`. The statement is a compiler-inserted
placeholder read with no runtime effect, so the producer validates the place
(a known local whose interned type is in the closed v1 set) and emits NO
canonical statement; the canonical body, the wire encoding and both INV-4
legs are unchanged and no new wire tag or canonical kind is added. A
projection place, a missing type annotation, an unknown local, a type outside
the closed v1 set and any other `Borrowck` shape stay fail-closed with the
named `statement kind 'Borrowck' outside the closed v1 grammar (measured
FakeRead of a typed local place only)` prefix; the existing Switch-collapse
`FakeRead` rule is unchanged. This promotes the v1.34 fixture control
`not_local_f` (body `let b = x.is_finite(); !b`) to an admitted subject: no
new fixture function is added (the measured fixture stays at seventy-six
functions), the sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json`
now declares its honest postcondition `result == !is_finite(x)` (sixty-nine
specs), and the producer -> canonical `rrvBoolNot` -> wire -> INV-4 `eaAgree`
-> closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result ==
is_finite(x)` and producer refusal of mutated Borrowck controls (a
projection place, a `Borrowck` variant other than `FakeRead`, a missing type
annotation and an unsupported place type). Honest limits: the straight-line
`FakeRead` local shape only, never a Switch collapse, never a
semantics-bearing statement; the closed spec grammar and the template family
are unchanged. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.43 exact f64 constant argument of `abs` (issue #984, thirty-fourth
capability slice).** The producer admits the measured `Const` operand of the
one-argument `f64::abs(x)` intrinsic `Call` shape (charon 0.1.281:
`args: [{"Const": {"Deduplicated": id}}]` resolving to an exact binary64
`Float` constant): `oneArgConstSortOk` admits the constant for `abs` (a
non-f64 constant fails closed with the named argument sort prefix) and the
canonical `rrvF64Abs` operand rule now accepts an exact f64 constant
(`validateF64ConstOperand`; a non-f64 constant is refused). The tree, the
wire tag `0x2F` and both INV-4 legs are the existing v1.19 `rrvF64Abs` path
and no new wire tag is added. The one-argument `neg` intrinsic still fails
closed on a constant with `Call argument without a type annotation`, and the
v1.39 canonical boundary for `rrvF64Neg` is unchanged. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
seventy-seven functions) promotes the v1.33 control `abs_const_recv_f` (body
`-1.5_f64.abs()`, the constant `1.5` argument to `abs` followed by the float
negation; its closed sidecar postcondition is declared later by v1.51 below)
and adds the new subject `abs_neg_const_f(x: f64) -> f64` (body
`(-1.5_f64).abs()`, the constant `-1.5` argument to `abs`); the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `result == 1.5` for `abs_neg_const_f` (seventy specs), and the
producer -> canonical `rrvF64Abs` with a constant operand -> wire -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of the
honest obligation (and the guarded `is_nan(result) || result == 1.5` form) is
pinned by tests, with kernel refusal of `result == -1.5` and `result == 0.5`
and producer refusal of a non-f64 constant argument. Honest limits: exact
binary64 constants only (never a rounded literal), the `abs` intrinsic only,
never rounding or arithmetic; the closed spec grammar and the template family
are unchanged. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.44 the `Neg` trait-method intrinsic `neg` (issue #984, thirty-fifth
capability slice).** The producer admits the measured `f64::neg()` trait
method `Call` shape (charon 0.1.281, `x.neg()` / `0.5_f64.neg()`): the
opaque callee `core::ops::arith::<impl Neg for f64>::neg` whose
`item_meta.name` is the five-element path `[Ident core, Ident ops, Ident
arith, Impl{Trait: ti}, Ident neg]`. `isCoreF64NegTraitCallee` requires the
pinned trait impl entry (`def_id` pinned to the array index, not negative,
`src` `Normal`), the trait decl pinned to the nominal trait path
`core::ops::arith::Neg`, a Self-only trait reference whose Self type decodes
to `F64`, and the safe Rust opaque signature `inputs=[F64]`, `output=F64`.
The call lowers to the canonical `rrvF64Neg` rvalue (one f64-typed argument,
place or EXACT f64 constant, and an f64 destination) on the existing
additive wire tag `0x37`; `oneArgConstSortOk` admits the exact f64 constant
for `neg` and the canonical `rrvF64Neg` operand rule accepts an exact f64
constant (`validateF64ConstOperand`; a non-f64 constant is refused), so the
tree, the wire encoding and both INV-4 legs are the existing v1.26
`rrvF64Neg` path and no new wire tag is added. A non-neg trait method, a
different trait path, a non-f64 Self type, a non-f64 argument and every
other Call shape stay fail-closed. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, seventy-nine
functions) adds the subjects `neg_call_f(x: f64) -> f64` (body `x.neg()`,
the `Neg` trait method on the argument place) and `neg_call_const_f(x: f64)
-> f64` (body `0.5_f64.neg()`, the constant `0.5` argument); the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postconditions `is_nan(x) || result == neg(x)` for `neg_call_f` and
`result == -0.5` for `neg_call_const_f` (seventy-two specs), and the producer
-> canonical `rrvF64Neg` -> wire -> INV-4 `eaAgree` -> closed-template
renderer -> real Lean kernel acceptance of both honest postconditions is
pinned by tests, with kernel refusal of `result == x` for `neg_call_f` and
`result == 0.5` for `neg_call_const_f`. Honest limits: the one measured `Neg`
trait method only, exact binary64 constants only (never a rounded literal),
never rounding or arithmetic; the closed spec grammar and the template family
are unchanged. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.45 `to_bits(x)` / `from_bits(x)` spec conversion term calls (issue #984,
thirty-sixth capability slice).** The closed spec grammar admits two
bit-pattern conversion TERM-CALL forms: `to_bits(<f64 term>)` (result sort
u64) and `from_bits(<u64 term>)` (result sort f64), the spec-side twins of
the v1.20 body intrinsics. The parser (`specBitsTermCall` in
`src/cli/rust_lane_cli.nim`) requires the argument to be a closed spec term
of the matching sort (an f64 term for `to_bits`, a width-64 integer term for
`from_bits`), returns the target sort with `isProp` false, and lowers the
call to the SAME identity-on-the-token expression the v1.20 body derivation
uses (the canonical/IR representation of an f64 token IS its width-64 bit
pattern, so the two conversions are exact inverses on every one of the 2^64
tokens, with no NaN canonicalization). The terms compose with the existing
equality, ordering and predicates, so forms such as `result == to_bits(x)`,
`to_bits(result) == x`, `is_nan(x) || from_bits(result) == x` and
`is_nan(from_bits(to_bits(x)))` parse and render inside the closed `omega`
template family. The producer, canonical, wire and INV-4 legs are unchanged:
the slice only widens the spec-post grammar's conversion vocabulary. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/`
(charon 0.1.281, seventy-nine functions) now declares the conversion
postconditions `result == to_bits(x)` for `to_bits_f` and
`is_nan(result) || result == from_bits(x)` for `from_bits_f` (seventy-two
specs); the parser suites pin the parse, sort and identity-token tree
expectations, the composition forms and the fail-closed controls (wrong
arity, wrong-sort arguments, a sort-mismatched equality, a missing `)` and a
bare conversion name); the sidecar posts render in the closed template
family, and the real Lean kernel accepts both honest obligations and the
composed forms while refusing `result == to_bits(x) + 1`, `result == 0`,
the unguarded `from_bits(result) == x`, `to_bits(result) == 0` and the
unguarded IEEE comparison `result == from_bits(x)`. Honest limits: the two
closed conversion term names only, never user function calls, never
arithmetic or rounding; the closed set, the template family and the producer
stay fail-closed. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.46 f64 `Lt` inside a collapsed expression tree (issue #984, thirty-seventh
capability slice).** Both INV-4 derivations (`combineBinaryOp` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`) now admit the collapsed `rexBinaryOp`
form `rboLt` on two f64 operands inside a boolean `Switch` collapse expression
tree (`rrvExpr`), lowering it to the SAME exact IEEE-754 binary64 less-than
predicate `rustF64LtPredicate` / `f64LtPredicate` the v1.15 spec ordering and
the v1.17 straight-line body ordering use (neither operand NaN, `-0.0 ==
+0.0`, `-infinity < finite < +infinity`, negative magnitudes ordered by
reversed unsigned pattern). The producer, canonical validation, the wire
encoding (tree tag `0x26` with binary form code `2` for `rboLt` on wire
version 3) and the template family are unchanged; no new wire tag or form code
is added. At this slice the collapsed-tree `rboLe`/`rboGt`/`rboGe`/`rboNe`
forms stay fail-closed on both legs with the existing collapse reason (the
collapsed-tree f64 `Le`/`Gt`/`Ge`/`Ne` are admitted later by v1.47 below, on
two f64 operands only), scalar tree comparison on non-scalar non-f64 handles
stays fail-closed, and scalar `Lt`/`Eq` keep their historical `boLt`/`boEq`
lowering. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
eighty functions) adds the subject `pick_lt_half_f(x: f64) -> f64` (body
`if x < 0.5 { 0.5 } else { 1.5 }`, the collapsed-tree f64 `Lt` control that
was fail-closed at the derivation boundary until this slice); the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `result == 0.5 || result == 1.5` (seventy-three specs),
the producer -> canonical `rrvExpr` -> wire -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition and the branch forms is pinned by tests, with kernel refusal of
`result == 0.5`, `result == 1.5` and the crossed branch claim. Honest limits:
the collapsed f64 `Lt` only at this slice, never `Le`/`Gt`/`Ge`/`Ne` in a
tree at this slice, never rounding or arithmetic. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.47 the f64 ordering and inequality forms `Le`, `Gt`, `Ge` and `Ne` inside
a collapsed expression tree (issue #984, thirty-eighth capability slice).**
Both INV-4 derivations
(`combineBinaryOp` in `src/verification/rust_extraction_agreement.nim` and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`) now admit the remaining
collapsed `rexBinaryOp` forms `rboLe`/`rboGt`/`rboGe`/`rboNe` on two f64
operands inside a boolean `Switch` collapse expression tree (`rrvExpr`),
lowering them to the SAME exact IEEE-754 binary64 predicates the v1.17
straight-line ordering and v1.32 straight-line inequality use (`Le` ->
`rustF64LePredicate(l, r)`, `Gt` -> `rustF64LtPredicate(r, l)`, `Ge` ->
`rustF64LePredicate(r, l)`, `Ne` -> `not(rustF64EqPredicate(l, r))`). The
producer (`src/verification/llbc_to_canonical.nim`) admits the four form names
in the Switch collapse gate, and the wire encoding is the existing tree tag
`0x26` with form codes `5`/`6`/`7`/`8` (`rwcBinOpLe`/`Gt`/`Ge`/`Ne` on wire
version 3, the v1.17/v1.32 codes); no new wire tag or form code is added. The
canonical validation and the template family are unchanged. Non-f64 operands
inside a collapsed tree stay fail-closed on both legs with the existing
collapse reason, the `Eq`/`Lt`/`And`/`Or` collapsed-tree forms keep their
v1.12/v1.46 lowering, and the form names outside the eight-form set
(`AddChecked`, `Sub`, ...) stay fail-closed in the producer. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/`
(charon 0.1.281, eighty-four functions) adds the subjects
`pick_le_half_f`, `pick_gt_half_f`, `pick_ge_half_f` and `pick_ne_half_f`
(bodies `if x <= 0.5 { 0.5 } else { 1.5 }`, `if x > 0.5 { 0.5 } else { 1.5 }`,
`if x >= 0.5 { 0.5 } else { 1.5 }` and `if x != 0.5 { 0.5 } else { 1.5 }`); the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `result == 0.5 || result == 1.5` (seventy-seven specs),
and the producer -> canonical `rrvExpr` -> wire -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition and the guarded branch forms is pinned by tests, with kernel
refusal of `result == 0.5`, `result == 1.5` and the crossed branch claims.
Honest limits: the collapsed-tree f64 `Le`/`Gt`/`Ge`/`Ne` only, never
rounding or arithmetic. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.48 the boolean negation `UnaryOp Not` inside a collapsed expression tree
(issue #984, thirty-ninth capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
short-circuit `&&` lowering with a negated result (charon 0.1.281, the
measured `!(a && b)` shape): a boolean `Switch` whose branch blocks each bind
one fresh non-return bool local and fall through is evaluated as a conditional
local binding (the normalised merged value is bound to that local by
`evalCollapseSwitchBind`), and a later `UnaryOp Not` on that bool place is
decoded by the new `UnaryOp` arm of `decodeCollapseRvalue` into the additive
canonical expression node `rexNot(operand tree)`. The destination of a
`rexNot` assignment must be bool typed and the operand must be a typed bool
place; every other `UnaryOp` operator or operand shape inside the collapse
stays fail-closed. The canonical tree validation, the wire codec and the
template family gain the matching additive node: `rexNot` serialises as the
new expression-tree tag `0x3E` (`rwExprNot`, one recursive expression) on wire
version 3, every existing tag encoding stays byte-identical and older readers
reject the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexNot` to the same bool negation (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): a Prop-valued operand lowers to the
Prop negation `not (operand)` and a bool VALUE operand lowers to the v1.34
VALUE complement `1 - operand`, so the bool return embedding yields the same
`ite(prop, 1, 0)` value the closed spec postcondition `!(a && b)` lowers to.
Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, eighty-four functions)
promotes the v1.34 negative control `not_and_param_f` (body `!(a && b)`, the
short-circuit conjunction over two bool parameters negated) to an admitted
subject; the sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json`
declares the honest postcondition `result == !(a && b)` (seventy-eight specs),
and the producer -> canonical `rexNot` -> wire `0x3E` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of the un-negated claim
`result == (a && b)` and the always-true claim `result == true`. Honest
limits: the collapsed-tree boolean negation on a bool place after the
short-circuit Switch collapse only, never arithmetic, rounding or a non-bool
operand. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.49 the f64 `is_finite` intrinsic inside a collapsed expression tree
(issue #984, fortieth capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
`if x.is_finite() { x } else { 0.0 }` body (charon 0.1.281, the earlier v1.14
negative control `is_finite_then_id`): a `Call` statement in a collapsed body
whose callee is the opaque `core::f64::<impl f64>::is_finite`, with one
f64-typed Move/Copy place argument, a fresh non-return bool destination,
safety `Inherit` and the measured `UnwindResume` handler, is decoded by the
new `evalCollapseCall` and the destination local is bound to the additive
canonical expression node `rexIsFinite(operand tree)`. Every other `Call`
shape inside the collapse (another intrinsic, a non-f64 argument, a non-bool
or return-place destination, another safety, another arity) stays
fail-closed. The canonical tree validation, the wire codec and the template
family gain the matching additive node: `rexIsFinite` serialises as the new
expression-tree tag `0x3F` (`rwExprIsFinite`, one recursive expression) on
wire version 3, every existing tag encoding stays byte-identical and older
readers reject the unknown tag with `rweUnsupportedKind`. Both INV-4 legs
lower `rexIsFinite` to the same Prop-valued bool predicate (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.9 `rustF64IsFinitePredicate` / `f64IsFinitePredicate`,
so the collapsed `ite` lowers to the same `if is_finite(x) then x else 0.0`
token expression the closed-template renderer accepts. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
eighty-four functions) promotes the v1.14 negative control `is_finite_then_id`
to an admitted subject; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition
`(is_finite(x) && result == x) || (!is_finite(x) && result == 0.0)`
(seventy-nine specs), and the producer -> canonical `rexIsFinite` -> wire
`0x3F` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `result == 0.0`, `is_nan(result)` and the crossed
branch claim. Honest limits: the collapsed-tree f64 `is_finite` call on one
f64 place only, never arithmetic, rounding or a non-f64 operand. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.50 correctly rounded decimal f64 literals (issue #984, forty-first
capability slice).** The decimal-to-binary64 literal conversion shared by the
producer float constant decoder (`decodeFloatConst` in
`src/verification/llbc_to_canonical.nim`) and the closed spec grammar
(`specFloatLiteral` in `src/cli/rust_lane_cli.nim`) is now CORRECTLY ROUNDED
with IEEE-754 round-to-nearest, ties to even, replacing the v1.21/v1.22
exact-only rule. The conversion still uses integer arithmetic only: a small
big unsigned integer (base-2^32 limbs, `F64BigUInt`) holds the exact rational
value sig * 10^exp10 as (num / den) * 2^shift with num = sig * 5^exp10 and
den = 1 (exp10 >= 0) or num = sig and den = 5^(-exp10) (exp10 < 0); a
big-integer comparison locates the binary exponent, the 53-bit significand
(or the 2^-1074 subnormal quantum) is divided out exactly, and the exact
remainder decides the rounding (ties go to the even significand). A literal
whose correctly rounded value overflows to infinity (for example `1e309` or
`1.7976931348623159e308`) fails closed with `rceUnsupportedGrammar` and the
named reason `float literal rounds outside the finite binary64 range
(overflow is outside the closed v1.50 grammar)`; a nonzero literal that
rounds to zero (for example `1e-400`) fails closed with the named reason
`float literal rounds to zero in binary64 (underflow is outside the closed
v1.50 grammar)`; a significand longer than 768 significant digits fails
closed as outside the closed v1.50 grammar. Zero literals of either sign
still decode to the signed zero pattern. The resulting bit pattern rides the
existing canonical `ropConstant` f64 operand, the existing wire encoding and
the existing INV-4 literal token, so the canonical, wire and Lean layers are
unchanged and no new wire tag is added. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, eighty-four
functions) promotes the v1.21 negative controls `tenth_f` (body `0.1`, LLBC
decimal text `0.10000000000000001`, bits `0x3FB999999999999A`) and `big_f`
(body `1e308`, LLBC decimal text `1.0E+308`, bits `0x7FE1CCF385EBC8A0`) to
admitted subjects; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postconditions `result == 0.1` and `result == 1e308` (seventy-nine to
eighty-one specs), and the producer -> canonical f64 literal -> wire -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of both
honest postconditions is pinned by tests, with kernel refusal of
`result == 0.2`, `result == 1e307`, `result == 0.0` and the remaining wrong
claims. Honest limits: literal decoding only, never runtime IEEE-754
arithmetic or rounding; overflow, underflow-to-zero, non-finite literal
strings and significands longer than 768 digits stay fail-closed; the spec
side shares the same conversion so the two surfaces cannot drift. Tests:
`tests/unit/test_rust_f64_is_finite.nim` and
`tests/unit/test_llbc_to_canonical.nim`.

**v1.51 sidecar spec closure for the last two admitted f64 subjects (issue
#984, forty-second capability slice).** The two remaining admitted fixture
functions that had no entry in the subject-owned sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` now declare closed
postconditions inside the existing grammar; the producer, canonical, wire and
Lean layers are unchanged and no new wire tag is added.
`copysign_inf_const_f` (body `x.copysign(f64::INFINITY)`, the v1.24 negative
control admitted by the v1.33 exact-constant argument slice at the producer
level, seventy-nine/eighty-one specs before this slice) states
`is_nan(x) || result == copysign(x, 1.0)`: the infinite sign argument has a
clear sign bit, so for every non-NaN input the result is the magnitude of `x`
with sign bit clear, exactly `copysign(x, 1.0)`; on NaN inputs the guard
`is_nan(x)` holds. `abs_const_recv_f` (body `-1.5_f64.abs()`, the v1.33
negative control admitted by v1.43, which lowers to `rrvF64Abs(1.5)` then
`rrvF64Neg`) states `is_finite(result)`: an exact finite constant stays
finite under `abs` and the float negation. The sidecar moves from eighty-one
to eighty-three specs, covering all eighty-three admitted functions at that
slice of the then eighty-four-function measured fixture (charon 0.1.281); the
only function without a spec at that slice is the fail-closed producer control
`f64_to_u32_param_f`
(parameter `UnaryOp Cast` stays `rceUnsupportedGrammar`). Measured evidence:
the closed-template renderer accepts both sidecar posts inside the family and
the real Lean kernel accepts `is_nan(x) || result == copysign(x, 1.0)` for
`copysign_inf_const_f` (and the equivalent guarded `is_nan(x) || result ==
abs(x)` form) while refusing `is_nan(x) || result == x`, `is_nan(x) || result
== neg(x)`, the unguarded `result == copysign(x, 1.0)`, `is_nan(x) || result
== copysign(x, -1.0)` and `is_nan(result)`; for `abs_const_recv_f` the kernel
accepts `is_finite(result)` and `!is_nan(result) && !is_infinite(result)`
while refusing `is_sign_negative(result)`, `is_normal(result)`,
`is_normal(result) && is_sign_negative(result)`, `result == 0.0`,
`result == 1.5` and `is_infinite(result)`. Both subjects also agree on the
INV-4 differential and render inside the closed template family. Honest
limits: the
`abs_const_recv_f` obligation states finiteness only; the exact token value
claim is outside the closed `omega` template family for the nested constant
expression, so no equality claim is declared there. Sidecar closure only,
never runtime arithmetic, conversions or a non-finite literal. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.52 the f64 `is_nan` intrinsic inside a collapsed expression tree
(issue #984, forty-third capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
`if x.is_nan() { 0.0 } else { x }` body (charon 0.1.281, a new measured
subject): a `Call` statement in a collapsed body whose callee is the opaque
`core::f64::<impl f64>::is_nan`, with one f64-typed Move/Copy place argument,
a fresh non-return bool destination, safety `Inherit` and the measured
`UnwindResume` handler, is decoded by the v1.49 `evalCollapseCall` and the
destination local is bound to the additive canonical expression node
`rexIsNan(operand tree)`. Every other `Call` shape inside the collapse
(another intrinsic, a non-f64 argument, a non-bool or return-place
destination, another safety, another arity) stays fail-closed. The canonical
tree validation, the wire codec and the template family gain the matching
additive node: `rexIsNan` serialises as the new expression-tree tag `0x40`
(`rwExprIsNan`, one recursive expression) on wire version 3, every existing
tag encoding stays byte-identical and older readers reject the unknown tag
with `rweUnsupportedKind`. Both INV-4 legs lower `rexIsNan` to the same
Prop-valued bool predicate (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.10 `rustF64IsNanPredicate` / `f64IsNanPredicate`, so
the collapsed `ite` lowers to the same `if is_nan(x) then 0.0 else x` token
expression the closed-template renderer accepts. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
eighty-five functions at that slice) adds the subject `nan_else_id`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `(is_nan(x) && result == 0.0) || (!is_nan(x) && result == x)`
(eighty-four specs at that slice), and the producer -> canonical `rexIsNan` -> wire `0x40`
-> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `result == 0.0`, `is_finite(result)` and the
crossed branch claim. Honest limits: the collapsed-tree f64 `is_nan` call on
one f64 place only, never arithmetic, rounding or a non-f64 operand. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.53 the f64 `is_infinite` intrinsic inside a collapsed expression tree
(issue #984, forty-fourth capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
`if x.is_infinite() { 0.0 } else { x }` body (charon 0.1.281, a new measured
subject): a `Call` statement in a collapsed body whose callee is the opaque
`core::f64::<impl f64>::is_infinite`, with one f64-typed Move/Copy place
argument, a fresh non-return bool destination, safety `Inherit` and the
measured `UnwindResume` handler, is decoded by the v1.49 `evalCollapseCall`
and the destination local is bound to the additive canonical expression node
`rexIsInfinite(operand tree)`. Every other `Call` shape inside the collapse
(another intrinsic, a non-f64 argument, a non-bool or return-place
destination, another safety, another arity) stays fail-closed. The canonical
tree validation, the wire codec and the template family gain the matching
additive node: `rexIsInfinite` serialises as the new expression-tree tag
`0x42` (`rwExprIsInfinite`, one recursive expression) on wire version 3,
every existing tag encoding stays byte-identical and older readers reject
the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexIsInfinite` to the same Prop-valued bool predicate (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.11 `rustF64IsInfinitePredicate` /
`f64IsInfinitePredicate`, so the collapsed `ite` lowers to the same
`if is_infinite(x) then 0.0 else x` token expression the closed-template
renderer accepts. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, eighty-six functions at that slice)
adds the subject `inf_else_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `(is_infinite(x) && result == 0.0) || (is_nan(x) &&
is_nan(result)) || (!is_infinite(x) && !is_nan(x) && result == x)`
(eighty-five specs), and the producer -> canonical
`rexIsInfinite` -> wire `0x42` -> INV-4 `eaAgree` -> closed-template renderer
-> real Lean kernel acceptance of the honest postcondition is pinned by
tests, with kernel refusal of `result == x`, `result == 0.0`,
`is_finite(result)` and the crossed branch claim. Honest limits: the
collapsed-tree f64 `is_infinite` call on one f64 place only, never
arithmetic, rounding or a non-f64 operand; the else branch returns the
input token unchanged, so a NaN input passes through and the sidecar
states the three-way obligation with the `is_nan(x) && is_nan(result)`
disjunct. Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.54 the f64 `is_sign_negative` intrinsic inside a collapsed expression tree
(issue #984, forty-fifth capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
`if x.is_sign_negative() { 0.0 } else { x }` body (charon 0.1.281, a new
measured subject): a `Call` statement in a collapsed body whose callee is the
opaque `core::f64::<impl f64>::is_sign_negative`, with one f64-typed Move/Copy
place argument, a fresh non-return bool destination, safety `Inherit` and the
measured `UnwindResume` handler, is decoded by the v1.49 `evalCollapseCall`
and the destination local is bound to the additive canonical expression node
`rexIsSignNegative(operand tree)`. Every other `Call` shape inside the
collapse (another intrinsic, a non-f64 argument, a non-bool or return-place
destination, another safety, another arity) stays fail-closed. The canonical
tree validation, the wire codec and the template family gain the matching
additive node: `rexIsSignNegative` serialises as the new expression-tree tag
`0x43` (`rwExprIsSignNegative`, one recursive expression) on wire version 3,
every existing tag encoding stays byte-identical and older readers reject
the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexIsSignNegative` to the same Prop-valued bool predicate (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.13 `rustF64IsSignNegativePredicate` /
`f64IsSignNegativePredicate`, so the collapsed `ite` lowers to the same
`if is_sign_negative(x) then 0.0 else x` token expression the closed-template
renderer accepts. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, eighty-seven
functions at that slice) adds the subject `signbit_else_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `(is_sign_negative(x) && result == 0.0) || (is_nan(x) &&
is_nan(result)) || (!is_sign_negative(x) && !is_nan(x) && result == x)`
(eighty-six specs), and the producer -> canonical `rexIsSignNegative` -> wire
`0x43` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `result == 0.0`, `is_finite(result)` and the
crossed branch claim. Honest limits: the collapsed-tree f64
`is_sign_negative` call on one f64 place only, never arithmetic, rounding or
a non-f64 operand; the else branch returns the input token unchanged, so a
positive-sign NaN input passes through and the sidecar states the three-way
obligation with the `is_nan(x) && is_nan(result)` disjunct. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.55 the f64 `is_sign_positive` intrinsic inside a collapsed expression tree
(issue #984, forty-sixth capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
`if x.is_sign_positive() { 0.0 } else { x }` body (charon 0.1.281, a new
measured subject): a `Call` statement in a collapsed body whose callee is the
opaque `core::f64::<impl f64>::is_sign_positive`, with one f64-typed Move/Copy
place argument, a fresh non-return bool destination, safety `Inherit` and the
measured `UnwindResume` handler, is decoded by the v1.49 `evalCollapseCall`
and the destination local is bound to the additive canonical expression node
`rexIsSignPositive(operand tree)`. Every other `Call` shape inside the collapse
(another intrinsic, a non-f64 argument, a non-bool or return-place
destination, another safety, another arity) stays fail-closed. The canonical
tree validation, the wire codec and the template family gain the matching
additive node: `rexIsSignPositive` serialises as the new expression-tree tag
`0x44` (`rwExprIsSignPositive`, one recursive expression) on wire version 3,
every existing tag encoding stays byte-identical and older readers reject
the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexIsSignPositive` to the same Prop-valued bool predicate (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.16 `rustF64IsSignPositivePredicate` /
`f64IsSignPositivePredicate`, so the collapsed `ite` lowers to the same
`if is_sign_positive(x) then 0.0 else x` token expression the closed-template
renderer accepts. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, eighty-eight
functions at that slice) adds the subject `posbit_else_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `(is_sign_positive(x) && result == 0.0) || (is_nan(x) &&
is_nan(result)) || (!is_sign_positive(x) && !is_nan(x) && result == x)`
(eighty-seven specs), and the producer -> canonical `rexIsSignPositive` ->
wire `0x44` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `result == 0.0`, `is_finite(result)` and the
crossed branch claim. Honest limits: the collapsed-tree f64
`is_sign_positive` call on one f64 place only, never arithmetic, rounding or
a non-f64 operand; the else branch returns the input token unchanged, so a
negative-sign NaN input passes through and the sidecar states the three-way
obligation with the `is_nan(x) && is_nan(result)` disjunct. Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.56 the f64 `is_normal` intrinsic inside a collapsed expression tree
(issue #984, forty-seventh capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
`if x.is_normal() { 0.0 } else { x }` body (charon 0.1.281, a new
measured subject): a `Call` statement in a collapsed body whose callee is the
opaque `core::f64::<impl f64>::is_normal`, with one f64-typed Move/Copy
place argument, a fresh non-return bool destination, safety `Inherit` and the
measured `UnwindResume` handler, is decoded by the v1.49 `evalCollapseCall`
and the destination local is bound to the additive canonical expression node
`rexIsNormal(operand tree)`. Every other `Call` shape inside the collapse
(another intrinsic, a non-f64 argument, a non-bool or return-place
destination, another safety, another arity) stays fail-closed. The canonical
tree validation, the wire codec and the template family gain the matching
additive node: `rexIsNormal` serialises as the new expression-tree tag
`0x45` (`rwExprIsNormal`, one recursive expression) on wire version 3,
every existing tag encoding stays byte-identical and older readers reject
the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexIsNormal` to the same Prop-valued bool predicate (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.18 `rustF64IsNormalPredicate` / `f64IsNormalPredicate`,
so the collapsed `ite` lowers to the same `if is_normal(x) then 0.0 else x`
token expression the closed-template renderer accepts. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
eighty-nine functions at that slice) adds the subject `normal_else_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `(is_normal(x) && result == 0.0) || (is_nan(x) &&
is_nan(result)) || (!is_normal(x) && !is_nan(x) && result == x)`
(eighty-eight specs), and the producer -> canonical `rexIsNormal` ->
wire `0x45` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `result == 0.0`, `is_finite(result)` and the
crossed branch claim. Honest limits: the collapsed-tree f64
`is_normal` call on one f64 place only, never arithmetic, rounding or
a non-f64 operand; the else branch returns the input token unchanged, so a
NaN or subnormal input passes through and the sidecar states the three-way
obligation with the `is_nan(x) && is_nan(result)` disjunct (subnormal inputs
are finite and non-NaN, and the v1.18 `is_normal` predicate is false for
them, so they fall in the `!is_normal(x) && !is_nan(x) && result == x`
disjunct). Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.57 the f64 `is_subnormal` intrinsic inside a collapsed expression tree
(issue #984, forty-eighth capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
`if x.is_subnormal() { 0.0 } else { x }` body (charon 0.1.281, a new
measured subject): a `Call` statement in a collapsed body whose callee is the
opaque `core::f64::<impl f64>::is_subnormal`, with one f64-typed Move/Copy
place argument, a fresh non-return bool destination, safety `Inherit` and the
measured `UnwindResume` handler, is decoded by the v1.49 `evalCollapseCall`
and the destination local is bound to the additive canonical expression node
`rexIsSubnormal(operand tree)`. Every other `Call` shape inside the collapse
(another intrinsic, a non-f64 argument, a non-bool or return-place
destination, another safety, another arity) stays fail-closed. The canonical
tree validation, the wire codec and the template family gain the matching
additive node: `rexIsSubnormal` serialises as the new expression-tree tag
`0x46` (`rwExprIsSubnormal`, one recursive expression) on wire version 3,
every existing tag encoding stays byte-identical and older readers reject
the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexIsSubnormal` to the same Prop-valued bool predicate (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.18 `rustF64IsSubnormalPredicate` /
`f64IsSubnormalPredicate`, so the collapsed `ite` lowers to the same
`if is_subnormal(x) then 0.0 else x` token expression the closed-template
renderer accepts. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, ninety functions at that slice)
adds the subject `subnorm_else_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `(is_subnormal(x) && result == 0.0) || (is_nan(x) &&
is_nan(result)) || (!is_subnormal(x) && !is_nan(x) && result == x)`
(eighty-nine specs), and the producer -> canonical `rexIsSubnormal` ->
wire `0x46` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `result == 0.0`, `is_finite(result)` and the
crossed branch claim. Honest limits: the collapsed-tree f64
`is_subnormal` call on one f64 place only, never arithmetic, rounding or
a non-f64 operand; the else branch returns the input token unchanged, so a
NaN or normal input passes through and the sidecar states the three-way
obligation with the `is_nan(x) && is_nan(result)` disjunct (normal inputs are
finite and non-NaN, and the v1.18 `is_subnormal` predicate is false for them,
so they fall in the `!is_subnormal(x) && !is_nan(x) && result == x`
disjunct). Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.58 the f64 negation `-x` inside a collapsed expression tree (issue #984,
forty-ninth capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
`if x.is_finite() { -x } else { x }` body (charon 0.1.281, a new measured
subject): a `UnaryOp Neg(Wrap)` inside a collapsed branch block on one
f64-typed place is decoded by the collapse evaluator and bound to the
additive canonical expression node `rexF64Neg(operand tree)`. The `UnaryOp
Not` v1.48 shape is unchanged; any other `UnaryOp` operator, a non-f64
operand or a non-f64 destination stays fail-closed. The canonical tree
validation, the wire codec and the template family gain the matching additive
node: `rexF64Neg` serialises as the new expression-tree tag `0x47`
(`rwExprF64Neg`, one recursive expression) on wire version 3, every existing
tag encoding stays byte-identical and older readers reject the unknown tag
with `rweUnsupportedKind`. Both INV-4 legs lower `rexF64Neg` to the same f64
sign-flip predicate (`exprToIr` in `src/verification/rust_extraction_agreement.nim`
and `exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the operand must
be f64-typed and the result is the v1.26 `rustF64NegExpr` / `f64NegExpr`.
Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, ninety-one functions at that slice)
adds the subject `neg_else_id_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == neg(x)` (ninety specs), and the
producer -> canonical `rexF64Neg` -> wire `0x47` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x` and
`result == 0.0`. Honest limits: the collapsed-tree f64 negation on one f64
place only, never arithmetic, rounding or a non-f64 operand; the else branch
returns the input token unchanged, so a non-finite input passes through
unconstrained and the sidecar states the `!is_finite(x) || result == neg(x)`
obligation (the exact `(is_finite(x) && result == neg(x)) || (!is_finite(x)
&& result == x)` form is refused by the real Lean kernel because `omega`
does not case-split on `is_finite`). Tests: `tests/unit/test_rust_f64_is_finite.nim`.

**v1.59 the f64 `abs` intrinsic returning into the return place inside a
collapsed expression tree (issue #984, fiftieth capability slice).** The
producer collapse evaluator (`src/verification/llbc_to_canonical.nim`) now
admits the measured `if x.is_finite() { x.abs() } else { x }` body (charon
0.1.281, a new measured subject): an opaque `core::f64::<impl f64>::abs`
`Call` inside a collapsed branch block whose destination is the return place,
with one f64-typed argument and safety `Inherit`, is decoded by the collapse
`Call` evaluator and bound to the additive canonical expression node
`rexF64Abs(operand tree)`. Every other `Call` shape inside the collapse (a
non-return destination, another intrinsic, a non-f64 argument) stays
fail-closed. The canonical tree validation, the wire codec and the template
family gain the matching additive node: `rexF64Abs` serialises as the new
expression-tree tag `0x48` (`rwExprF64Abs`, one recursive expression) on wire
version 3, every existing tag encoding stays byte-identical and older readers
reject the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexF64Abs` to the same Prop-valued f64 absolute value (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.19 `rustF64AbsExpr` / `f64AbsExpr`. Measured evidence:
the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
ninety-two functions at that slice) adds the subject `abs_else_id_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `is_nan(x) || result == abs(x) || result == x` (ninety-one specs), and the
producer -> canonical `rexF64Abs` -> wire `0x48` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x` and
`result == 0.0`. Honest limits: the
collapsed-tree f64 `abs` call returning into the return place only, never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states
the `is_nan(x) || result == abs(x) || result == x` obligation (the two-way
form `is_nan(x) || result == abs(x)` is refused by the real Lean kernel
because `omega` does not case-split on `is_finite`). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.60 the f64 `next_up` intrinsic returning into the return place inside a
collapsed expression tree (issue #984, fifty-first capability slice).** The
producer collapse evaluator (`src/verification/llbc_to_canonical.nim`) now
admits the measured `if x.is_finite() { x.next_up() } else { x }` body (charon
0.1.281, a new measured subject): an opaque `core::f64::<impl f64>::next_up`
`Call` inside a collapsed branch block whose destination is the return place,
with one f64-typed argument and safety `Inherit`, is decoded by the collapse
`Call` evaluator and bound to the additive canonical expression node
`rexF64NextUp(operand tree)`. The shared one-f64-argument adapter of the
collapsed `Call` evaluator is extracted into its own helper procedure
(`collapseCallOneF64Arg`) so the evaluator stays inside the effective-SLOC
budget; the admitted intrinsics are the seven boolean predicates (fresh bool
destination), `abs` and `next_up` (return-place f64 destination). Every other
`Call` shape inside the collapse (a non-return destination, another intrinsic,
a non-f64 argument) stays fail-closed. The canonical tree validation, the wire
codec and the template family gain the matching additive node: `rexF64NextUp`
serialises as the new expression-tree tag `0x49` (`rwExprF64NextUp`, one
recursive expression) on wire version 3, every existing tag encoding stays
byte-identical and older readers reject the unknown tag with
`rweUnsupportedKind`. Both INV-4 legs lower `rexF64NextUp` to the same f64
nextUp expression (`exprToIr` in `src/verification/rust_extraction_agreement.nim`
and `exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the operand must
be f64-typed and the result is the v1.28 `rustF64NextUpExpr` / `f64NextUpExpr`.
Measured evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/`
(charon 0.1.281, ninety-three functions at that slice) adds the subject `next_up_else_id_f`;
the sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == next_up(x)` (ninety-two specs),
and the producer -> canonical `rexF64NextUp` -> wire `0x49` -> INV-4 `eaAgree`
-> closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == 0.0` and `is_finite(result)`. Honest limits: the collapsed-tree
f64 `next_up` call returning into the return place only, never arithmetic,
rounding or a non-f64 operand; the else branch returns the input token
unchanged, so a non-finite input passes through and the sidecar states the
`!is_finite(x) || result == next_up(x)` obligation (the branch is only entered
for a finite operand, where `next_up` keeps the sign and steps the token; the
two-way `is_nan(x) || result == next_up(x)` form is refused by the real Lean
kernel because `omega` does not case-split on `is_finite`). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.61 the f64 `next_down` intrinsic returning into the return place inside
a collapsed expression tree (issue #984, fifty-second capability slice).** The
producer collapse evaluator (`src/verification/llbc_to_canonical.nim`) now
admits the measured `if x.is_finite() { x.next_down() } else { x }` body
(charon 0.1.281, a new measured subject): an opaque
`core::f64::<impl f64>::next_down` `Call` inside a collapsed branch block whose
destination is the return place, with one f64-typed argument and safety
`Inherit`, is decoded by the collapse `Call` evaluator (the shared one-argument
adapter `collapseCallOneF64Arg` introduced in v1.60 is reused unchanged) and
bound to the additive canonical expression node `rexF64NextDown(operand tree)`.
The admitted intrinsics of the collapse `Call` evaluator are the seven
boolean predicates (fresh bool destination), `abs`, `next_up` and `next_down`
(return-place f64 destination). Every other `Call` shape inside the collapse
(a non-return destination, another intrinsic, a non-f64 argument) stays
fail-closed. The canonical tree validation, the wire codec and the template
family gain the matching additive node: `rexF64NextDown` serialises as the new
expression-tree tag `0x4A` (`rwExprF64NextDown`, one recursive expression) on
wire version 3, every existing tag encoding stays byte-identical and older
readers reject the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexF64NextDown` to the same f64 nextDown expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.28 `rustF64NextDownExpr` / `f64NextDownExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, ninety-four functions at that slice) adds the subject `next_down_else_id_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == next_down(x)` (ninety-three
specs), and the producer -> canonical `rexF64NextDown` -> wire `0x4A` -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of the
honest postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == 0.0` and `is_finite(result)`. Honest limits: the collapsed-tree f64
`next_down` call returning into the return place only, never arithmetic,
rounding or a non-f64 operand; the else branch returns the input token
unchanged, so a non-finite input passes through and the sidecar states the
`!is_finite(x) || result == next_down(x)` obligation (the branch is only
entered for a finite operand, where `next_down` keeps the sign and steps the
token; the two-way `is_nan(x) || result == next_down(x)` form is refused by the
real Lean kernel because `omega` does not case-split on `is_finite`). Tests:
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.62 the f64 `signum` intrinsic returning into the return place inside a
collapsed expression tree (issue #984, fifty-third capability slice).** The
producer collapse evaluator (`src/verification/llbc_to_canonical.nim`) now
admits the measured `if x.is_finite() { x.signum() } else { x }` body (charon
0.1.281, a new measured subject): an opaque `core::f64::<impl f64>::signum`
`Call` inside a collapsed branch block whose destination is the return place,
with one f64-typed argument and safety `Inherit`, is decoded by the collapse
`Call` evaluator (the shared one-argument adapter `collapseCallOneF64Arg`
introduced in v1.60 is reused unchanged) and bound to the additive canonical
expression node `rexF64Signum(operand tree)`. The admitted intrinsics of the
collapse `Call` evaluator are the seven boolean predicates (fresh bool
destination), `abs`, `next_up`, `next_down` and `signum` (return-place f64
destination). Every other `Call` shape inside the collapse (a non-return
destination, another intrinsic, a non-f64 argument) stays fail-closed. The
canonical tree validation, the wire codec and the template family gain the
matching additive node: `rexF64Signum` serialises as the new expression-tree
tag `0x4B` (`rwExprF64Signum`, one recursive expression) on wire version 3,
every existing tag encoding stays byte-identical and older readers reject the
unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower `rexF64Signum` to
the same f64 signum expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.25 `rustF64SignumExpr` / `f64SignumExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, ninety-five functions at that slice) adds the subject `signum_else_id_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == 1.0 || result == -1.0` (ninety-four
specs), and the producer -> canonical `rexF64Signum` -> wire `0x4B` -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of the
honest postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == 0.0` and `is_finite(result)`. Honest limits: the collapsed-tree f64
`signum` call returning into the return place only, never arithmetic, rounding
or a non-f64 operand; the else branch returns the input token unchanged, so a
non-finite input passes through and the sidecar states the `!is_finite(x) ||
result == 1.0 || result == -1.0` obligation (the branch is only entered for a finite
operand, where `signum` returns 1.0 or -1.0 by the sign of the token; the
closed spec grammar has no `signum(x)` term call (the v1.31 term calls are
`abs`, `copysign`, `max`, `min`, `clamp`, `next_up` and `next_down`, plus the
v1.35 `neg`), so the post spells the two result values out; the unguarded
`result == 1.0 || result == -1.0` form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.63 the `Neg` trait-method intrinsic `neg` returning into the return place
inside a collapsed expression tree (issue #984, fifty-fourth capability
slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now admits the measured
`if x.is_finite() { x.neg() } else { x }` body (charon 0.1.281, a new measured
subject): an opaque `core::ops::arith::<impl Neg for f64>::neg` `Call` inside a
collapsed branch block whose destination is the return place, with one
f64-typed argument and safety `Inherit`, is decoded by the collapse `Call`
evaluator (the shared one-argument adapter `collapseCallOneF64Arg` introduced
in v1.60 is reused unchanged) and bound to the additive canonical expression
node `rexF64NegCall(operand tree)`. The admitted intrinsics of the collapse
`Call` evaluator are the seven boolean predicates (fresh bool destination),
`abs`, `next_up`, `next_down`, `signum` and the `Neg` trait method `neg`
(return-place f64 destination). Every other `Call` shape inside the collapse
(a non-return destination, another intrinsic, a non-f64 argument) stays
fail-closed. The canonical tree validation, the wire codec and the template
family gain the matching additive node: `rexF64NegCall` serialises as the new
expression-tree tag `0x4C` (`rwExprF64NegCall`, one recursive expression) on
wire version 3, every existing tag encoding stays byte-identical and older
readers reject the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexF64NegCall` to the same f64 sign-flip expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the operand must be f64-typed and
the result is the v1.26 `rustF64NegExpr` / `f64NegExpr`. Measured evidence:
the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
ninety-six functions at that slice) adds the subject `neg_call_else_id_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == neg(x)` (ninety-five specs), and the
producer -> canonical `rexF64NegCall` -> wire `0x4C` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x` and
`result == 0.0`. Honest limits: the collapsed-tree `Neg` trait-method call
returning into the return place only, never arithmetic, rounding or a non-f64
operand; the else branch returns the input token unchanged, so a non-finite
input passes through and the sidecar states the `!is_finite(x) || result ==
neg(x)` obligation (the branch is only entered for a finite operand, where the
trait method flips the sign bit; the unguarded `result == neg(x)` form is
refused by the real Lean kernel on a non-finite pass-through). The tests
pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.64 the f64 `copysign` intrinsic returning into the return place inside a
collapsed expression tree (issue #984, fifty-fifth capability slice).** The
producer collapse evaluator (`src/verification/llbc_to_canonical.nim`) now
admits the measured `if x.is_finite() { x.copysign(1.0) } else { x }` body
(charon 0.1.281, a new measured subject): an opaque `core::f64::<impl f64>::copysign`
`Call` inside a collapsed branch block whose destination is the return place,
with an f64-typed place magnitude, an EXACT f64 constant sign and safety
`Inherit`, is decoded by the collapse `Call` evaluator through the dedicated
`collapseCopySignCall` adapter and bound to the additive canonical expression
node `rexF64CopySign(magnitude tree, sign tree)`. The admitted intrinsics of
the collapse `Call` evaluator are the seven boolean predicates (fresh bool
destination), `abs`, `next_up`, `next_down`, `signum`, the `Neg` trait method
`neg` (return-place f64 destination) and `copysign` in the place-plus-constant
return-place shape. Every other `Call` shape inside the collapse (a non-return
destination, another intrinsic, a non-f64 argument, a place or non-constant
sign, a constant magnitude) stays fail-closed. The canonical tree validation,
the wire codec and the template family gain the matching additive node:
`rexF64CopySign` serialises as the new expression-tree tag `0x4D`
(`rwExprF64CopySign`, two recursive expressions: magnitude then sign) on wire
version 3, every existing tag encoding stays byte-identical and older readers
reject the unknown tag with `rweUnsupportedKind`. Both INV-4 legs lower
`rexF64CopySign` to the same f64 copysign expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): both operands must be f64-typed and
the result is the v1.23 `rustF64CopySignExpr` / `f64CopySignExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, ninety-seven functions at that slice) adds the subject `copysign_else_const_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == copysign(x, 1.0)`
(ninety-six specs), and the producer -> canonical `rexF64CopySign` -> wire
`0x4D` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel refusal
of `result == x` and `result == 0.0`. Honest limits: the collapsed-tree f64
`copysign` call returning into the return place with a place magnitude and an
exact f64 constant sign only, never arithmetic, rounding or a non-f64 operand;
the else branch returns the input token unchanged, so a non-finite input passes
through and the sidecar states the `!is_finite(x) || result == copysign(x,
1.0)` obligation (the branch is only entered for a finite operand, where
copysign keeps the magnitude and takes the sign of the constant; the unguarded
`result == copysign(x, 1.0)` form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.65 the f64 `max` intrinsic returning into the return place inside a
collapsed expression tree (issue #984, fifty-sixth capability slice).** The
producer collapse evaluator (`src/verification/llbc_to_canonical.nim`) now
admits the measured `if x.is_finite() { x.max(0.5) } else { x }` body (charon
0.1.281, a new measured subject): an opaque `core::f64::<impl f64>::max`
`Call` inside a collapsed branch block whose destination is the return place,
with an f64-typed place lhs, an EXACT f64 constant rhs and safety `Inherit`,
is decoded by the collapse `Call` evaluator through the dedicated
`collapseMaxCall` adapter and bound to the additive canonical expression node
`rexF64Max(lhs tree, rhs tree)`. The admitted intrinsics of the collapse
`Call` evaluator are the seven boolean predicates (fresh bool destination),
`abs`, `next_up`, `next_down`, `signum`, the `Neg` trait method `neg`
(return-place f64 destination) and `copysign` / `max` in the
place-plus-constant return-place shape. Every other `Call` shape inside the
collapse (a non-return destination, another intrinsic, a non-f64 argument, a
place or non-constant rhs, a constant lhs) stays fail-closed. The canonical
tree validation, the wire codec and the template family gain the matching
additive node: `rexF64Max` serialises as the new expression-tree tag `0x4E`
(`rwExprF64Max`, two recursive expressions: lhs then rhs) on wire version 3,
every existing tag encoding stays byte-identical and older readers reject the
unknown tag with `rweUnsupportedKind`. The shared two-expression wire reader
(`deserializeTwoExprWire`) keeps the decoder inside the effective-SLOC budget.
Both INV-4 legs lower `rexF64Max` to the same f64 maximum expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` and `exprToIR`
in `proofs/IR/RustReferenceExtractor.lean`): both operands must be f64-typed
and the result is the v1.27 `rustF64MaxExpr` / `f64MaxExpr`. Measured evidence:
the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
ninety-eight functions at that slice) adds the subject `max_else_half_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == max(x, 0.5)` (ninety-seven specs),
and the producer -> canonical `rexF64Max` -> wire `0x4E` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x` and
`result == 0.0`. Honest limits: the collapsed-tree f64 `max` call returning
into the return place with a place lhs and an exact f64 constant rhs only,
never arithmetic, rounding or a non-f64 operand; the else branch returns the
input token unchanged, so a non-finite input passes through and the sidecar
states the `!is_finite(x) || result == max(x, 0.5)` obligation (the branch is
only entered for a finite operand; the unguarded `result == max(x, 0.5)` form
is refused by the real Lean kernel on a non-finite pass-through). The tests
pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.66 the f64 `min` intrinsic returning into the return place inside a
collapsed expression tree (issue #984, fifty-seventh capability slice).** The
producer collapse evaluator (`src/verification/llbc_to_canonical.nim`) now
admits the measured `if x.is_finite() { x.min(0.5) } else { x }` body (charon
0.1.281, a new measured subject): an opaque `core::f64::<impl f64>::min`
`Call` inside a collapsed branch block whose destination is the return place,
with an f64-typed place lhs, an EXACT f64 constant rhs and safety `Inherit`,
is decoded by the collapse `Call` evaluator through the dedicated
`collapseMinCall` adapter and bound to the additive canonical expression node
`rexF64Min(lhs tree, rhs tree)`. The admitted intrinsics of the collapse
`Call` evaluator are the seven boolean predicates (fresh bool destination),
`abs`, `next_up`, `next_down`, `signum`, the `Neg` trait method `neg`
(return-place f64 destination) and `copysign` / `max` / `min` in the
place-plus-constant return-place shape. Every other `Call` shape inside the
collapse (a non-return destination, another intrinsic, a non-f64 argument, a
place or non-constant rhs, a constant lhs) stays fail-closed. The canonical
tree validation, the wire codec and the template family gain the matching
additive node: `rexF64Min` serialises as the new expression-tree tag `0x4F`
(`rwExprF64Min`, two recursive expressions: lhs then rhs) on wire version 3,
every existing tag encoding stays byte-identical and older readers reject the
unknown tag with `rweUnsupportedKind`. The shared two-expression wire reader
(`deserializeTwoExprWire`) and the shared max/min decode arm
(`deserializeMinMaxExprWire`) keep the decoder inside the effective-SLOC
budget. Both INV-4 legs lower `rexF64Min` to the same f64 minimum expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through the
shared max/min arm `collapsedF64MinMaxArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): both operands must be f64-typed and
the result is the v1.27 `rustF64MinExpr` / `f64MinExpr`. Measured evidence:
the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
ninety-nine functions at that slice) adds the subject `min_else_half_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == min(x, 0.5)` (ninety-eight specs),
and the producer -> canonical `rexF64Min` -> wire `0x4F` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x` and
`result == 0.0`. Honest limits: the collapsed-tree f64 `min` call returning
into the return place with a place lhs and an exact f64 constant rhs only,
never arithmetic, rounding or a non-f64 operand; the else branch returns the
input token unchanged, so a non-finite input passes through and the sidecar
states the `!is_finite(x) || result == min(x, 0.5)` obligation (the branch is
only entered for a finite operand; the unguarded `result == min(x, 0.5)` form
is refused by the real Lean kernel on a non-finite pass-through). The tests
pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.67 the f64 `clamp` intrinsic returning into the return place inside a
collapsed expression tree (issue #984, fifty-eighth capability slice).** The
producer collapse evaluator (`src/verification/llbc_to_canonical.nim`) now
admits the measured `if x.is_finite() { x.clamp(0.0, 1.0) } else { x }` body
(charon 0.1.281, a new measured subject): an opaque
`core::f64::<impl f64>::clamp` `Call` inside a collapsed branch block whose
destination is the return place, with an f64-typed place value, two EXACT f64
constant bounds (lo then hi) and safety `Inherit`, is decoded by the collapse
`Call` evaluator through the dedicated `collapseClampCall` adapter and bound
to the additive canonical expression node `rexF64Clamp(x tree, lo tree, hi
tree)`. The admitted intrinsics of the collapse `Call` evaluator are the seven
boolean predicates (fresh bool destination), `abs`, `next_up`, `next_down`,
`signum`, the `Neg` trait method `neg` (return-place f64 destination),
`copysign` / `max` / `min` in the place-plus-constant return-place shape and
`clamp` in the place-plus-two-constants return-place shape. Every other `Call`
shape inside the collapse (a non-return destination, another intrinsic, a
non-f64 argument, a place or non-constant bound, a constant value) stays
fail-closed. The canonical tree validation, the wire codec and the template
family gain the matching additive node: `rexF64Clamp` serialises as the new
expression-tree tag `0x50` (`rwExprF64Clamp`, three recursive expressions:
value then lo then hi) on wire version 3, every existing tag encoding stays
byte-identical and older readers reject the unknown tag with
`rweUnsupportedKind`. The shared three-expression clamp decode arm
(`deserializeClampExprWire`) keeps the decoder inside the effective-SLOC
budget. Both INV-4 legs lower `rexF64Clamp` to the same f64 clamp expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through the
shared collapsed Call arm `collapsedF64CallArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): all three operands must be f64-typed
and the result is the v1.30 `rustF64ClampExpr` / `f64ClampExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, one hundred functions at that slice) adds the subject `clamp_else_const_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == clamp(x, 0.0, 1.0)`
(ninety-nine specs), and the producer -> canonical `rexF64Clamp` -> wire `0x50`
-> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance
of the honest postcondition is pinned by tests, with kernel refusal of
`result == x` and `result == 0.0`. Honest limits: the collapsed-tree f64
`clamp` call returning into the return place with a place value and two exact
f64 constant bounds only, never arithmetic, rounding or a non-f64 operand; the
else branch returns the input token unchanged, so a non-finite input passes
through and the sidecar states the `!is_finite(x) || result == clamp(x, 0.0,
1.0)` obligation (the branch is only entered for a finite operand; the
unguarded `result == clamp(x, 0.0, 1.0)` form is refused by the real Lean
kernel on a non-finite pass-through). The tests pinning this slice live in the
file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.68 the f64 `max` intrinsic with two f64 places returning into the return
place inside a collapsed expression tree (issue #984, fifty-ninth capability
slice).** The producer collapse evaluator (`src/verification/llbc_to_canonical.nim`)
now also admits the measured `if x.is_finite() { x.max(x) } else { x }` body
(charon 0.1.281, a new measured subject): an opaque
`core::f64::<impl f64>::max` `Call` inside a collapsed branch block whose
destination is the return place, with an f64-typed place lhs AND an f64-typed
place rhs (typed Move/Copy argument whose type annotation is f64, bound in the
collapse environment) and safety `Inherit`, is decoded by the existing
`collapseMaxCall` adapter (its rhs now accepts an exact f64 constant OR an
f64 place; the lhs stays a place) and binds the return-place destination to
the existing additive canonical expression node `rexF64Max(lhs tree, rhs
tree)`. No canonical node, wire tag or INV-4 arm is added (the wire tag
`0x4E` and both `exprToIr` / `exprToIR` derivations are unchanged). The
admitted intrinsics of the collapse `Call` evaluator are the seven boolean
predicates (fresh bool destination), `abs`, `next_up`, `next_down`, `signum`,
the `Neg` trait method `neg` (return-place f64 destination), `copysign` /
`min` in the place-plus-constant return-place shape, `max` in the
place-plus-constant or place-plus-place return-place shape and `clamp` in the
place-plus-two-constants return-place shape. Every other `Call` shape inside
the collapse (a non-return destination, another intrinsic, a non-f64 argument,
a non-f64 place rhs, a constant lhs, a place bound of `min`/`copysign`) stays
fail-closed. Both INV-4 legs lower the two-place `rexF64Max` to the same f64
maximum expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through the shared
`collapsedF64MinMaxArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): both operands must be f64-typed and
the result is the v1.27 `rustF64MaxExpr` / `f64MaxExpr`. Measured evidence:
the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
one hundred and one functions at that slice) adds the subject `max_else_place_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == max(x, x)` (one hundred
specs), and the producer -> canonical `rexF64Max` -> wire `0x4E` -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of the
honest postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == 0.0` and `result == max(x, 0.5)`. Honest limits: the collapsed-tree
f64 `max` call returning into the return place with two f64 places only (the
place-plus-constant shape of v1.65 is unchanged), never arithmetic, rounding
or a non-f64 operand; the else branch returns the input token unchanged, so a
non-finite input passes through and the sidecar states the `!is_finite(x) ||
result == max(x, x)` obligation (the branch is only entered for a finite
operand; the unguarded `result == max(x, x)` form is refused by the real Lean
kernel on a non-finite pass-through). The tests pinning this slice live in the
file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.69 the f64 `min` intrinsic with two f64 places returning into the return
place inside a collapsed expression tree (issue #984, sixtieth capability
slice).** The producer collapse evaluator (`src/verification/llbc_to_canonical.nim`)
now also admits the measured `if x.is_finite() { x.min(x) } else { x }` body
(charon 0.1.281, a new measured subject): an opaque
`core::f64::<impl f64>::min` `Call` inside a collapsed branch block whose
destination is the return place, with an f64-typed place lhs AND an f64-typed
place rhs (typed Move/Copy argument whose type annotation is f64, bound in the
collapse environment) and safety `Inherit`, is decoded by the existing
`collapseMinCall` adapter (its rhs now accepts an exact f64 constant OR an
f64 place; the lhs stays a place) and binds the return-place destination to
the existing additive canonical expression node `rexF64Min(lhs tree, rhs
tree)`. No canonical node, wire tag or INV-4 arm is added (the wire tag
`0x4F` and both `exprToIr` / `exprToIR` derivations are unchanged). The
admitted intrinsics of the collapse `Call` evaluator are the seven boolean
predicates (fresh bool destination), `abs`, `next_up`, `next_down`, `signum`,
the `Neg` trait method `neg` (return-place f64 destination), `copysign` in the
place-plus-constant return-place shape, `max` and `min` in the
place-plus-constant or place-plus-place return-place shape and `clamp` in the
place-plus-two-constants return-place shape. Every other `Call` shape inside
the collapse (a non-return destination, another intrinsic, a non-f64 argument,
a non-f64 place rhs, a constant lhs, a place bound of `copysign`) stays
fail-closed. Both INV-4 legs lower the two-place `rexF64Min` to the same f64
minimum expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through the shared
`collapsedF64MinMaxArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): both operands must be f64-typed and
the result is the v1.27 `rustF64MinExpr` / `f64MinExpr`. Measured evidence:
the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
one hundred and two functions at that slice) adds the subject `min_else_place_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == min(x, x)` (one hundred and
one specs), and the producer -> canonical `rexF64Min` -> wire `0x4F` -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of the
honest postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == 0.0` and `result == min(x, 0.5)`. Honest limits: the collapsed-tree
f64 `min` call returning into the return place with two f64 places only (the
place-plus-constant shape of v1.66 is unchanged), never arithmetic, rounding
or a non-f64 operand; the else branch returns the input token unchanged, so a
non-finite input passes through and the sidecar states the `!is_finite(x) ||
result == min(x, x)` obligation (the branch is only entered for a finite
operand; the unguarded `result == min(x, x)` form is refused by the real Lean
kernel on a non-finite pass-through). The tests pinning this slice live in the
file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.70 the f64 `copysign` intrinsic with two f64 places returning into the
return place inside a collapsed expression tree (issue #984, sixty-first
capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now also admits the measured `if
x.is_finite() { x.copysign(x) } else { x }` body (charon 0.1.281, a new
measured subject): an opaque `core::f64::<impl f64>::copysign` `Call` inside a
collapsed branch block whose destination is the return place, with an
f64-typed place magnitude AND an f64-typed place sign (typed Move/Copy
argument whose type annotation is f64, bound in the collapse environment) and
safety `Inherit`, is decoded by the existing `collapseCopySignCall` adapter
(its sign now accepts an exact f64 constant OR an f64 place; the magnitude
stays a place) and binds the return-place destination to the existing additive
canonical expression node `rexF64CopySign(magnitude tree, sign tree)`. No
canonical node, wire tag or INV-4 arm is added (the wire tag `0x4D` and both
`exprToIr` / `exprToIR` derivations are unchanged). The admitted intrinsics of
the collapse `Call` evaluator are the seven boolean predicates (fresh bool
destination), `abs`, `next_up`, `next_down`, `signum`, the `Neg` trait method
`neg` (return-place f64 destination), `copysign` / `max` / `min` in the
place-plus-constant or place-plus-place return-place shape and `clamp` in the
place-plus-two-constants return-place shape. Every other `Call` shape inside
the collapse (a non-return destination, another intrinsic, a non-f64 argument,
a non-f64 place sign, a constant magnitude) stays fail-closed. Both INV-4 legs
lower the two-place `rexF64CopySign` to the same f64 copysign expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through
`collapsedF64CopySignArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): both operands must be f64-typed and
the result is the v1.23 `rustF64CopySignExpr` / `f64CopySignExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, one hundred and three functions at that slice) adds the subject
`copysign_else_place_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == copysign(x, x)` (one hundred and two
specs), and the producer -> canonical `rexF64CopySign` -> wire `0x4D` -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of the
honest postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == 0.0` and `result == copysign(x, 1.0)`. Honest limits: the
collapsed-tree f64 `copysign` call returning into the return place with two f64
places only (the place-plus-constant shape of v1.64 is unchanged), never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states
the `!is_finite(x) || result == copysign(x, x)` obligation (the branch is only
entered for a finite operand; the unguarded `result == copysign(x, x)` form is
refused by the real Lean kernel on a non-finite pass-through). The tests
pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.71 the f64 `clamp` intrinsic with three f64 places returning into the
return place inside a collapsed expression tree (issue #984, sixty-second
capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now also admits the measured `if
x.is_finite() { x.clamp(x, x) } else { x }` body (charon 0.1.281, a new
measured subject): an opaque `core::f64::<impl f64>::clamp` `Call` inside a
collapsed branch block whose destination is the return place, with an
f64-typed place value AND two f64-typed place bounds (typed Move/Copy
arguments whose type annotations are f64, bound in the collapse environment)
and safety `Inherit`, is decoded by the existing `collapseClampCall` adapter
(its lo and hi bounds now each accept an exact f64 constant OR an f64 place;
the value stays a place) and binds the return-place destination to the
existing additive canonical expression node `rexF64Clamp(x tree, lo tree, hi
tree)`. No canonical node, wire tag or INV-4 arm is added (the wire tag `0x50`
and both `exprToIr` / `exprToIR` derivations are unchanged). The admitted
intrinsics of the collapse `Call` evaluator are the seven boolean predicates
(fresh bool destination), `abs`, `next_up`, `next_down`, `signum`, the `Neg`
trait method `neg` (return-place f64 destination), `copysign` / `max` / `min`
in the place-plus-constant or place-plus-place return-place shape and `clamp`
in the place-plus-two-constants or three-place return-place shape. Every other
`Call` shape inside the collapse (a non-return destination, another intrinsic,
a non-f64 argument, a non-f64 place bound, a constant value) stays
fail-closed. Both INV-4 legs lower the three-place `rexF64Clamp` to the same
f64 clamp expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through the shared collapsed
Call arm `collapsedF64CallArm` and `collapsedF64ClampArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): all three operands must be f64-typed
and the result is the v1.30 `rustF64ClampExpr` / `f64ClampExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, one hundred and four functions at that slice) adds the subject
`clamp_else_place_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == clamp(x, x, x)` (one hundred and
three specs), and the producer -> canonical `rexF64Clamp` -> wire `0x50` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
the honest postcondition is pinned by tests, with kernel refusal of `result ==
x`, `result == 0.0` and `result == clamp(x, 0.0, 1.0)`. Honest limits: the
collapsed-tree f64 `clamp` call returning into the return place with three f64
places only (the place-plus-two-constants shape of v1.67 is unchanged), never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states
the `!is_finite(x) || result == clamp(x, x, x)` obligation (the branch is only
entered for a finite operand; the unguarded `result == clamp(x, x, x)` form is
refused by the real Lean kernel on a non-finite pass-through). The tests
pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.72 the collapsed-tree nested f64 Call whose unary intrinsic binds a
fresh non-return f64 place consumed by an outer collapsed Call (issue #984,
sixty-third capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now also admits the measured `if
x.is_finite() { x.abs().max(1.0) } else { x }` body (charon 0.1.281, a new
measured subject): the collapse `Call` evaluator admits a nested collapsed
tree where an opaque unary f64 intrinsic (`abs`, `next_up`, `next_down`,
`signum` or the `Neg` trait method `neg`, one f64-typed place argument and
safety `Inherit`) binds a FRESH non-return f64 local place instead of the
return place, and a later collapsed `Call` consumes that bound place as its
f64 place argument (in the measured body the outer `core::f64::<impl
f64>::max` Call takes the `abs` result as lhs and the exact f64 constant
`1.0` as rhs, with the return-place destination), so the destination of the
five unary f64 intrinsics may now be the return place OR a fresh non-return
f64 place; the local is bound in the collapse environment to the same
`rexF64Abs` / `rexF64NextUp` / `rexF64NextDown` / `rexF64Signum` /
`rexF64NegCall` expression node as before and the outer adapter resolves the
place through the environment, so the return place is bound to the existing
nested canonical expression node `rexF64Max(rexF64Abs(x tree), 1.0)`. No
canonical node, wire tag or INV-4 arm is added (the wire tags `0x48` and
`0x4E` and both `exprToIr` / `exprToIR` derivations are unchanged). A
re-assigned destination place, a non-f64 destination type, a non-return destination of the outer
`copysign` / `max` / `min` / `clamp` adapters, a non-f64 argument, another
intrinsic and every other `Call` shape inside the collapse stay fail-closed.
The fresh place is resolvable by any later collapsed Call in one of its f64
place positions (the unary intrinsics, both `copysign` / `max` / `min` places
and the `clamp` value and bounds). Both INV-4 legs lower the nested tree to the same
f64 expression (`exprToIr` in `src/verification/rust_extraction_agreement.nim`
through `collapsedF64MinMaxArm` and `collapsedF64AbsArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the inner `abs` operand must be
f64-typed and the outer `max` operands must be f64-typed, and the result is
the v1.27 `rustF64MaxExpr` / `f64MaxExpr` over the v1.19 `rustF64AbsExpr` /
`f64AbsExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and five
functions at that slice) adds the subject `abs_then_max_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == max(abs(x), 1.0)` (one hundred and
four specs), and the producer -> canonical nested `rexF64Max(rexF64Abs(x),
1.0)` -> wire `0x4E` / `0x48` -> INV-4 `eaAgree` -> closed-template renderer ->
real Lean kernel acceptance of the honest postcondition is pinned by tests,
with kernel refusal of `result == x`, `result == 0.0`, `result == abs(x)` and
`result == max(x, 1.0)`. Honest limits: the nested shape is admitted only for
the five unary f64 intrinsics binding a fresh non-return f64 place that a
later collapsed Call consumes in one of its f64 place positions, never
arithmetic, rounding or a non-f64 operand; the else branch
returns the input token unchanged, so a non-finite input passes through and
the sidecar states the `!is_finite(x) || result == max(abs(x), 1.0)`
obligation (the branch is only entered for a finite operand; the unguarded
`result == max(abs(x), 1.0)` form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.73 the collapsed-tree nested f64 Call whose outer unary intrinsic
consumes a fresh non-return f64 place bound by an inner collapsed Call (issue
#984, sixty-fourth capability slice).** The producer collapse evaluator
(`src/verification/llbc_to_canonical.nim`) now also admits the measured `if
x.is_finite() { x.max(x).abs() } else { x }` body (charon 0.1.281, a new
measured subject): an inner collapsed Call of the four adapters (`copysign`,
`max`, `min` or `clamp`, in the same argument shapes as v1.64-v1.72) may bind
a FRESH non-return f64 local place instead of the return place, and a later
outer unary f64 intrinsic (`abs`, `next_up`, `next_down`, `signum` or the
`Neg` trait method `neg`) consumes that bound place as its f64 place argument
with the return-place destination (the mirror of the v1.72 nesting, where the
inner unary intrinsic binds the fresh place and the outer two- or three-place
adapter consumes it). In the measured body the opaque two-place `max` Call
binds `Local4` and the outer opaque `abs` Call resolves `Local4` through the
collapse environment, so the return place is bound to the existing nested
canonical expression node `rexF64Abs(rexF64Max(x, x))`. The destination of the
four adapters may now be the return place OR a fresh non-return f64 place; a
re-assigned destination place, a non-f64 destination type, a non-f64
argument, another intrinsic and every other `Call` shape inside the collapse
stay fail-closed. No canonical node, wire tag or INV-4 arm is added (the wire
tags `0x48` and `0x4E` and both `exprToIr` / `exprToIR` derivations are
unchanged). Both INV-4 legs lower the nested tree to the same f64 expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through
`collapsedF64AbsArm` and `collapsedF64MinMaxArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the outer `abs` operand must be
f64-typed and the inner `max` operands must be f64-typed, and the result is
the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.27 `rustF64MaxExpr` /
`f64MaxExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and six
functions at that slice) adds the subject `max_place_then_abs_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == abs(max(x, x))` (one hundred and
five specs), and the producer -> canonical nested `rexF64Abs(rexF64Max(x,
x))` -> wire `0x48` / `0x4E` -> INV-4 `eaAgree` -> closed-template renderer ->
real Lean kernel acceptance of the honest postcondition is pinned by tests,
with kernel refusal of `result == x`, `result == abs(x)`, `result == max(x,
x)`. Honest limits: the nested shape is admitted only where an outer
collapsed Call consumes a fresh non-return f64 place bound by an inner
collapsed `copysign` / `max` / `min` / `clamp` Call, never arithmetic,
rounding or a non-f64 operand; the else branch returns the input token
unchanged, so a non-finite input passes through and the sidecar states the
`!is_finite(x) || result == abs(max(x, x))` obligation (the branch is only
entered for a finite operand; the unguarded `result == abs(max(x, x))` form
is refused by the real Lean kernel on a non-finite pass-through). The tests
pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.74 the collapsed-tree three-step chain of nested f64 Calls binding fresh
non-return places consumed by the next admitted Call (issue #984, sixty-fifth
capability slice).** No producer, canonical, wire or Lean source change is
needed for this slice: the v1.72/v1.73 collapse evaluator already admits any
chain in which each inner collapsed Call binds a FRESH non-return f64 place
consumed by the next admitted Call in one of its f64 place arguments (and the
existing re-assignment and destination-type checks stay fail-closed). The new
measured subject is `max_place_then_abs_then_neg_f(x: f64) -> f64` (body
`if x.is_finite() { x.max(x).abs().neg() } else { x }`, charon 0.1.281): the
opaque two-place `max` Call binds the fresh local `Local5`, the opaque `abs`
Call binds the fresh local `Local4` from that place, and the outer opaque
`Neg` trait-method `neg` Call (return-place destination) consumes `Local4`,
so the return place is bound to the existing three-level nested canonical
expression node `rexF64NegCall(rexF64Abs(rexF64Max(x, x)))` (wire tags `0x4C`,
`0x48` and `0x4E`, unchanged). Both INV-4 legs lower the nested tree to the
same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through
`collapsedF64NegCallArm`, `collapsedF64AbsArm` and `collapsedF64MinMaxArm`,
and `exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): each inner operand
must be f64-typed, and the result is the v1.63 collapsed negation
`rustF64NegExpr` / `f64NegExpr` over the v1.19 `rustF64AbsExpr` /
`f64AbsExpr` over the v1.27 `rustF64MaxExpr` / `f64MaxExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, one hundred and seven functions at that slice) adds the subject
`max_place_then_abs_then_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == neg(abs(max(x, x)))` (one hundred
and six specs at that slice), and the producer -> canonical nested
`rexF64NegCall(rexF64Abs(rexF64Max(x, x)))` -> wire `0x4C` / `0x48` / `0x4E`
-> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance
of the honest postcondition is pinned by tests, with kernel acceptance of the
equivalent guarded form `!is_finite(x) || result == neg(abs(x))` and kernel
refusal of `result == x`, `result == abs(max(x, x))`, `result == neg(max(x,
x))`, `result == max(x, x)`, the unguarded `result == neg(abs(max(x, x)))`
form and the wrong guard `is_finite(x) || result == neg(abs(max(x, x)))`.
Honest limits: the chain shape is admitted only where each inner collapsed
Call binds a fresh non-return f64 place consumed by the next admitted Call,
never arithmetic, rounding or a non-f64 operand; the else branch returns the
input token unchanged, so a non-finite input passes through and the sidecar
states the `!is_finite(x) || result == neg(abs(max(x, x)))` obligation (the
branch is only entered for a finite operand; the unguarded form is refused by
the real Lean kernel on a non-finite pass-through). The tests pinning this
slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.75 the collapsed-tree f64 `max` / `min` Call with an exact f64 constant
lhs (issue #984, sixty-sixth capability slice).** The producer collapse
evaluator (`src/verification/llbc_to_canonical.nim`) now also admits the
measured `if x.is_finite() { 1.0_f64.max(x) } else { x }` and `if
x.is_finite() { 1.0_f64.min(x) } else { x }` bodies (charon 0.1.281, two new
measured subjects): the lhs of the collapsed `max` / `min` adapter
(`collapseMaxCall` / `collapseMinCall`) may be an EXACT f64 constant literal
as well as a re-used f64 place, while the rhs keeps its v1.65 / v1.66 / v1.68
/ v1.69 shapes and the destination keeps its return-place or fresh non-return
f64 place shapes (the v1.72/v1.73 relaxation). In the measured bodies the
opaque `max` / `min` Call takes the exact f64 constant `1.0` as its lhs and
the f64 parameter place `x` as its rhs, so the return place is bound to the
existing canonical nodes `rexF64Max(1.0, x)` / `rexF64Min(1.0, x)` (wire tags
`0x4E` / `0x4F`, unchanged); no canonical node, wire tag or INV-4 arm is
added, and both INV-4 legs lower the two-place max / min to the same
`rustF64MaxExpr` / `rustF64MinExpr` and `f64MaxExpr` / `f64MinExpr`. A non-f64
constant lhs, a non-f64 lhs place, a non-f64 rhs, a re-assigned or non-f64
destination and every other `Call` shape inside the collapse stay
fail-closed. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and nine
functions at that slice) adds the subjects `max_const_lhs_f` and `min_const_lhs_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postconditions `!is_finite(x) || result == max(1.0, x)` and
`!is_finite(x) || result == min(1.0, x)` (one hundred and eight specs at that
slice), and the producer -> canonical `rexF64Max(1.0, x)` / `rexF64Min(1.0, x)` -> wire
`0x4E` / `0x4F` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postconditions is pinned by tests, with
kernel acceptance of the commuted `max(x, 1.0)` / `min(x, 1.0)` guarded forms
and kernel refusal of `result == 1.0`, the opposite operator, the zero
constant form, the wrong guard `is_finite(x) || ...` and the unguarded
branch claim. Honest limits: the constant-lhs shape is admitted only for the
measured collapsed `max` / `min` Calls, never arithmetic, rounding or a non-f64
operand; the else branch returns the input token unchanged, so a non-finite
input passes through and the sidecar states the `!is_finite(x) || result ==
max(1.0, x)` / `min(1.0, x)` obligation (the unguarded form is refused by the
real Lean kernel on a non-finite pass-through). The tests pinning this slice
live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.76 the collapsed-tree nested f64 `abs` Call feeding an outer `min` Call
(issue #984, sixty-seventh capability slice).** No producer, canonical, wire or
Lean source change is needed for this slice: the v1.72/v1.73 collapse
evaluator already admits the nested collapsed-tree Call whose unary f64
intrinsic (`abs`) binds a fresh non-return f64 place that an outer two-place
`min` adapter consumes with an exact f64 constant rhs. The new measured
subject is `abs_then_min_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().min(1.0) } else { x }`, charon 0.1.281, the min counterpart of the
v1.72 `abs_then_max_f` subject): the opaque `abs` Call binds the fresh
non-return f64 local `Local4` and the outer opaque `min` Call (`Local4` lhs,
exact f64 constant `1.0` rhs) binds the return place, so the return place is
bound to the existing nested canonical expression node `rexF64Min(rexF64Abs(x),
1.0)` (wire tags `0x48` and `0x4F`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`
and `collapsedF64MinMaxArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the outer `min` operands must be
f64-typed, and the result is the v1.19 `rustF64AbsExpr` / `f64AbsExpr` under
the v1.27 `rustF64MinExpr` / `f64MinExpr`. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred
and ten functions at that slice) adds the subject `abs_then_min_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == min(abs(x), 1.0)` (one hundred and
nine specs at that slice), and the producer -> canonical nested `rexF64Min(rexF64Abs(x),
1.0)` -> wire `0x48` / `0x4F` -> INV-4 `eaAgree` -> closed-template renderer
-> real Lean kernel acceptance of the honest postcondition is pinned by tests,
with kernel refusal of `result == x`, `result == abs(x)`, `result == max(abs(x),
1.0)`, `result == min(x, 1.0)`, `result == min(abs(x), 0.5)`, the unguarded
branch claim and the wrong guard `is_finite(x) || result == min(abs(x), 1.0)`.
Honest limits: the nested shape is admitted only where an outer collapsed Call
consumes a fresh non-return f64 place bound by an inner collapsed `copysign` /
`max` / `min` / `clamp` Call, never arithmetic, rounding or a non-f64 operand;
the else branch returns the input token unchanged, so a non-finite input
passes through and the sidecar states the `!is_finite(x) || result ==
min(abs(x), 1.0)` obligation (the branch is only entered for a finite operand;
the unguarded `result == min(abs(x), 1.0)` form is refused by the real Lean
kernel on a non-finite pass-through). The tests pinning this slice live in the
file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.77 the collapsed-tree nested f64 `abs` Call feeding an outer `clamp` Call
(issue #984, sixty-eighth capability slice).** No producer, canonical, wire or
Lean source change is needed for this slice: the v1.72/v1.73 collapse
evaluator already admits the nested collapsed-tree Call whose unary f64
intrinsic (`abs`) binds a fresh non-return f64 place that an outer three-place
`clamp` adapter consumes with two exact f64 constant bounds. The new measured
subject is `abs_then_clamp_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().clamp(0.0, 1.0) } else { x }`, charon 0.1.281, the clamp counterpart of
the v1.72 `abs_then_max_f` and v1.76 `abs_then_min_f` subjects): the opaque
`abs` Call binds the fresh non-return f64 local `Local4` and the outer opaque
`clamp` Call (f64 place value `Local4`, exact f64 constant bounds `0.0` and
`1.0`) binds the return place, so the return place is bound to the existing
nested canonical expression node `rexF64Clamp(rexF64Abs(x), 0.0, 1.0)` (wire
tags `0x48` and `0x50`, unchanged). Both INV-4 legs lower the nested tree to
the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`
and `collapsedF64ClampArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the outer `clamp` operands must be
f64-typed, and the result is the v1.19 `rustF64AbsExpr` / `f64AbsExpr` under
the v1.30 `rustF64ClampExpr` / `f64ClampExpr`. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one
hundred and eleven functions at that slice) adds the subject `abs_then_clamp_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == clamp(abs(x), 0.0, 1.0)` (one
hundred and ten specs at that slice), and the producer -> canonical nested
`rexF64Clamp(rexF64Abs(x), 0.0, 1.0)` -> wire `0x48` / `0x50` -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of the
honest postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == abs(x)`, `result == clamp(abs(x), 0.0, 2.0)`, `result == clamp(x,
0.0, 1.0)`, `result == clamp(abs(x), 0.5, 1.0)`, the unguarded branch claim
and the wrong guard `is_finite(x) || result == clamp(abs(x), 0.0, 1.0)`, and
acceptance of the equivalent guarded form `!is_finite(x) || result ==
min(abs(x), 1.0)`. Honest limits: the nested shape is admitted only
where an outer collapsed Call consumes a fresh non-return f64 place bound by an
inner collapsed `abs` / `copysign` / `max` / `min` / `clamp` Call, never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states
the `!is_finite(x) || result == clamp(abs(x), 0.0, 1.0)` obligation (the
unguarded form is refused by the real Lean kernel on a non-finite
pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.78 the collapsed-tree nested f64 `copysign` Call feeding an outer `neg`
Call (issue #984, sixty-ninth capability slice).** No producer, canonical, wire
or Lean source change is needed for this slice: the v1.72/v1.73 collapse
evaluator already admits the nested collapsed-tree Call whose binary f64
intrinsic (`copysign`) binds a fresh non-return f64 place that an outer unary
`neg` adapter consumes. The new measured subject is
`copysign_const_then_neg_f(x: f64) -> f64` (body `if x.is_finite() {
x.copysign(1.0).neg() } else { x }`, charon 0.1.281): the opaque binary
`copysign` Call (f64 place magnitude `Local5`, exact f64 constant sign `1.0`)
binds the fresh non-return f64 local `Local4`, and the outer opaque `Neg`
trait-method `neg` Call (return-place destination) consumes `Local4`, so the
return place is bound to the existing nested canonical expression node
`rexF64NegCall(rexF64CopySign(x, 1.0))` (wire tags `0x4C` and `0x4D`,
unchanged). Both INV-4 legs lower the nested tree to the same f64 expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through
`collapsedF64CopySignArm` and `collapsedF64NegCallArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the outer `neg` operand must be
f64-typed, and the result is the v1.64 `rustF64CopySignExpr` / `f64CopySignExpr`
under the v1.26 `rustF64NegExpr` / `f64NegExpr`. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one
hundred and twelve functions at that slice) adds the subject `copysign_const_then_neg_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == neg(copysign(x, 1.0))` (one
hundred and eleven specs at that slice), and the producer -> canonical nested
`rexF64NegCall(rexF64CopySign(x, 1.0))` -> wire `0x4C` / `0x4D` -> INV-4
`eaAgree` -> closed-template renderer -> real Lean kernel acceptance of the
honest postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == neg(x)`, `result == copysign(x, 1.0)`, `result == abs(copysign(x,
1.0))`, the unguarded branch claim and the wrong guard `is_finite(x) || result
== neg(copysign(x, 1.0))`. Honest limits: the nested shape is admitted only
where an outer collapsed Call consumes a fresh non-return f64 place bound by an
inner collapsed `abs` / `copysign` / `max` / `min` / `clamp` Call, never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states
the `!is_finite(x) || result == neg(copysign(x, 1.0))` obligation (the
unguarded form is refused by the real Lean kernel on a non-finite
pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.79 the collapsed-tree nested f64 `min` Call feeding an outer `abs` Call
(issue #984, seventieth capability slice).** No producer, canonical, wire or
Lean source change is needed for this slice: the v1.72/v1.73 collapse
evaluator already admits the nested collapsed-tree Call whose binary f64
intrinsic (`min`) binds a fresh non-return f64 place that an outer unary `abs`
adapter consumes. The new measured subject is
`min_place_then_abs_f(x: f64) -> f64` (body `if x.is_finite() { x.min(x).abs()
} else { x }`, charon 0.1.281): the opaque binary `min` Call (both operands the
f64 place `x`) binds the fresh non-return f64 local `Local4`, and the outer
opaque `abs` Call (return-place destination) consumes `Local4`, so the return
place is bound to the existing nested canonical expression node
`rexF64Abs(rexF64Min(x, x))` (wire tags `0x48` and `0x4F`, unchanged). Both
INV-4 legs lower the nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`
and `collapsedF64MinMaxArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the outer `abs` operand must be
f64-typed, and the result is the v1.27 `rustF64MinExpr` / `f64MinExpr` under
the v1.19 `rustF64AbsExpr` / `f64AbsExpr`. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred
and thirteen functions at that slice) adds the subject `min_place_then_abs_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == abs(min(x, x))` (one hundred and
twelve specs at that slice), and the producer -> canonical nested `rexF64Abs(rexF64Min(x,
x))` -> wire `0x48` / `0x4F` -> INV-4 `eaAgree` -> closed-template renderer ->
real Lean kernel acceptance of the honest postcondition is pinned by tests,
with kernel refusal of `result == x`, `result == min(x, x)`, `result ==
abs(min(x, 1.0))`, the unguarded branch claim and the wrong guard
`is_finite(x) || result == abs(min(x, x))`, and acceptance of the equivalent
guarded form `!is_finite(x) || result == abs(x)`. Honest limits: the nested
shape is admitted only where an outer collapsed Call consumes a fresh
non-return f64 place bound by an inner collapsed `abs` / `copysign` / `max` /
`min` / `clamp` Call, never arithmetic, rounding or a non-f64 operand; the
else branch returns the input token unchanged, so a non-finite input passes
through and the sidecar states the `!is_finite(x) || result == abs(min(x, x))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.80 the collapsed-tree nested f64 `clamp` Call feeding an outer `abs` Call
(issue #984, seventy-first capability slice).** No producer, canonical, wire or
Lean source change is needed for this slice: the v1.72/v1.73 collapse
evaluator already admits the nested collapsed-tree Call whose three-place f64
intrinsic (`clamp`) binds a fresh non-return f64 place that an outer unary
`abs` adapter consumes. The new measured subject is
`clamp_place_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.clamp(x, x).abs() } else { x }`, charon 0.1.281): the opaque three-place
`clamp` Call (all three operands the f64 place `x`) binds the fresh non-return
f64 local `Local4`, and the outer opaque `abs` Call (return-place destination)
consumes `Local4`, so the return place is bound to the existing nested
canonical expression node `rexF64Abs(rexF64Clamp(x, x, x))` (wire tags `0x48`
and `0x50`, unchanged). Both INV-4 legs lower the nested tree to the same f64
expression (`exprToIr` in `src/verification/rust_extraction_agreement.nim`
through `collapsedF64AbsArm` and `collapsedF64ClampArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the outer `abs` operand must be
f64-typed, and the result is the v1.30 `rustF64ClampExpr` / `f64ClampExpr`
under the v1.19 `rustF64AbsExpr` / `f64AbsExpr`. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one
hundred and fourteen functions at that slice) adds the subject `clamp_place_then_abs_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == abs(clamp(x, x, x))` (one
hundred and thirteen specs at that slice), and the producer -> canonical nested
`rexF64Abs(rexF64Clamp(x, x, x))` -> wire `0x48` / `0x50` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == clamp(x, x, x)`, `result == abs(clamp(x, 0.0, 1.0))`, `result ==
abs(clamp(x, x, 1.0))`, the unguarded branch claim and the wrong guard
`is_finite(x) || result == abs(clamp(x, x, x))`, and acceptance of the
equivalent guarded forms `!is_finite(x) || result == abs(x)` and
`!is_finite(x) || result == abs(min(x, x))`. Honest limits: the nested shape
is admitted only where an outer collapsed Call consumes a fresh non-return f64
place bound by an inner collapsed `abs` / `copysign` / `max` / `min` / `clamp`
Call, never arithmetic, rounding or a non-f64 operand; the else branch returns
the input token unchanged, so a non-finite input passes through and the sidecar
states the `!is_finite(x) || result == abs(clamp(x, x, x))` obligation (the
unguarded form is refused by the real Lean kernel on a non-finite
pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.81 the collapsed-tree nested f64 `abs` Call feeding an outer `copysign`
Call (issue #984, seventy-second capability slice).** No producer, canonical,
wire or Lean source change is needed for this slice: the v1.72/v1.73 collapse
evaluator already admits the nested collapsed-tree Call whose unary f64
intrinsic (`abs`) binds a fresh non-return f64 place that an outer two-place
`copysign` adapter consumes with an exact f64 constant sign. The new measured
subject is `abs_then_copysign_const_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().copysign(1.0) } else { x }`, charon 0.1.281): the opaque unary `abs`
Call binds the fresh non-return f64 local `Local4`, and the outer opaque
`copysign` Call (f64 place magnitude `Local4`, exact f64 constant sign `1.0`)
binds the return place, so the return place is bound to the existing nested
canonical expression node `rexF64CopySign(rexF64Abs(x), 1.0)` (wire tags `0x4D`
and `0x48`, unchanged). Both INV-4 legs lower the nested tree to the same f64
expression (`exprToIr` in `src/verification/rust_extraction_agreement.nim`
through `collapsedF64AbsArm` and `collapsedF64CopySignArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the outer `copysign` operands must be
f64-typed, and the result is the v1.19 `rustF64AbsExpr` / `f64AbsExpr` under
the v1.64 `rustF64CopySignExpr` / `f64CopySignExpr`. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one
hundred and fifteen functions at that slice) adds the subject `abs_then_copysign_const_f`;
the sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == copysign(abs(x), 1.0)` (one
hundred and fourteen specs at that slice), and the producer -> canonical nested
`rexF64CopySign(rexF64Abs(x), 1.0)` -> wire `0x4D` / `0x48` -> INV-4 `eaAgree`
-> closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == copysign(abs(x), -1.0)`, the unguarded branch claim and the wrong
guard `is_finite(x) || result == copysign(abs(x), 1.0)`, and acceptance of the
equivalent guarded forms `!is_finite(x) || result == copysign(x, 1.0)` and
`!is_finite(x) || result == abs(x)`. Honest limits: the nested shape is
admitted only where an outer collapsed Call consumes a fresh non-return f64
place bound by an inner collapsed `abs` / `copysign` / `max` / `min` / `clamp`
Call, never arithmetic, rounding or a non-f64 operand; the else branch returns
the input token unchanged, so a non-finite input passes through and the sidecar
states the `!is_finite(x) || result == copysign(abs(x), 1.0)` obligation (the
unguarded form is refused by the real Lean kernel on a non-finite
pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.82 the collapsed-tree f64 `max` Call with the named constant `PI`**
**(issue #984, seventy-third capability slice).** No producer, canonical, wire
or Lean source change is needed for this slice: the v1.24 named-constant
decoder already resolves a `Copy` of a Global f64 constant (`core::f64::consts`
named constants) to its exact bit pattern, and the v1.65-v1.75 collapse
evaluator already admits the two-place `max` Call with an exact f64 constant
operand. The new measured subjects are `pi_max_f(x: f64) -> f64` (body `if
x.is_finite() { core::f64::consts::PI.max(x) } else { x }`) and `max_pi_f(x:
f64) -> f64` (body `if x.is_finite() { x.max(core::f64::consts::PI) } else { x
}`, charon 0.1.281): the opaque `max` Call (named constant `PI` lhs or rhs, f64
place `x` the other operand) binds the return place to the existing canonical
expression node `rexF64Max(3.141592653589793, x)` / `rexF64Max(x,
3.141592653589793)` (wire tag `0x4E`, unchanged). Both INV-4 legs lower the
tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through
`collapsedF64MinMaxArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the result is the v1.27
`rustF64MaxExpr` / `f64MaxExpr` over the exact `PI` constant token and the
place `x`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
seventeen functions at that slice) adds the subjects `pi_max_f` and `max_pi_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postconditions `!is_finite(x) || result == max(3.141592653589793, x)` and
`!is_finite(x) || result == max(x, 3.141592653589793)` (one hundred and sixteen
specs at that slice), and the producer -> canonical `rexF64Max(3.141592653589793, x)` /
`rexF64Max(x, 3.141592653589793)` -> wire `0x4E` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postconditions is pinned by tests, with kernel refusal of `result == x`,
`result == max(1.0, x)`, `result == min(3.141592653589793, x)`, `result ==
3.141592653589793`, the unguarded branch claim and the wrong guard, and
acceptance of the commuted guarded form. Honest limits: only the measured
`core::f64::consts::PI` named constant is admitted (an exact f64 constant
operand in the same `max` shape); never arithmetic, rounding or a non-f64
operand; the else branch returns the input token unchanged, so a non-finite
input passes through and the sidecar states the guarded obligation (the
unguarded form is refused by the real Lean kernel on a non-finite
pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.83 heap-handle shared references (issue #986).** The subset admits the
inherent `len(&self)` and `is_empty(&self)` methods on the shared-reference
handles of five heap referents: the Rust builtin `str` (`&str`, the
canonical referent tag `str` from the `str` builtin type name), `alloc::string::String`,
`alloc::vec::Vec<...>` (measured `Vec<u8, alloc::alloc::Global>`),
`alloc::collections::btree::map::BTreeMap<...>` and
`indexmap::map::IndexMap<...>`. The canonical domain SSOT
(`rustHeapHandleReferent` / `rustHeapHandleSupported` in
`src/core/trusted/rust_canonical.nim`) owns the closed set; the mutable
`&mut` handles and every other referent fail closed. The producer
(`src/verification/llbc_to_canonical.nim`) admits the measured compiler
receiver reborrow shape `Assign(temp = Ref{place: Projection(Local parent,
Deref), kind: Shared, ptr_metadata: Copy{PtrMetadata} | Const})` WITHOUT
emitting a canonical statement: the temp is recorded and consumed exactly once
by the inherent method `Call` (callee owner path resolved structurally from
the inherent impl, matching the parent handle referent base; destination type
usize for `len`, bool for `is_empty`; `Inherit` safety; one `Move` argument).
The Call lowers to the new canonical rvalues `rrvHeapLen` and
`rrvHeapIsEmpty` over the PARENT handle place, encoded with the additive wire
tags `0x51` / `0x52` (one operand, wire version 3 unchanged). A `usize`
result type measures as a layout-only scalar intern; the producer keeps the
layout id space separate from the type table and consults it only as a
fallback hint when the type table has no definition for that id (the type
table always wins). Both INV-4 legs derive the same IR bytes (eaAgree): the
uninterpreted `heapLen : Int -> Int` call and the `heapIsEmpty` Prop
comparison `heapIsEmpty(h) = 1`; the closed-template renderer binds both
symbols as explicit `Int -> Int` function parameters of the def and the
theorem (no new template family: the four-skeleton family is unchanged) and
refuses the guard-obligation renderer for heap symbols. The closed spec
grammar admits the term calls `len(<handle term>)` (sort u64) and
`is_empty(<handle term>)` (bool Prop) over an admitted shared handle only.

Heap model (honest limits): a heap handle is an opaque width-64 token. No
dereference, buffer or content read, field or payload access, variant,
indexing, slicing, push/insert/remove, length-empty link, capacity, allocation
or reallocation is modeled. `heapLen` and `heapIsEmpty` are uninterpreted
function symbols: a theorem that mentions them is conservative - it holds
for every interpretation - so `result == len(s)` is proved after unfolding
the def by term identity, while a claim linking length to emptiness (for
example `result == (len(s) == 0)` for `is_empty`) or a false constant claim
is refused by the real Lean kernel. `&mut` handles, mutation calls, shared
reborrow chains, content projections (`Deref` followed by a field or index
projection), non-`Shared` reference kinds, a receiver temp not consumed by an
admitted call, and every other callee stay fail closed with named reasons.

Aliasing model for `&str` (explicit scope exclusion): a shared reference
handle is the opaque discriminant token, never an address. Axiom has NO
borrow, reborrow, alias, interior-mutability or concurrency model. The
ADMITTED premise is that the shared handle stays valid and unaliased for the
length/emptiness observation only; the measured compiler-inserted receiver
reborrow is accepted solely as the syntactic proof of that single shared
reborrow and carries no semantic content. Treating a `&mut` handle, a
mutation, a second writer or a data race as in-subset is outside the claim;
such cases fail closed at the producer.

Exact admitted collection operations: the only admitted operations are the
inherent `len(&self)` and `is_empty(&self)` methods of the five handles
listed above, reached through a shared reference parameter and returning
`usize` or `bool`. The fixture `tests/fixtures/rust/axiom_heap_probe/`
(charon 0.1.281, sixteen functions: twelve admitted subjects `str_len`,
`str_is_empty`, `str_len_eq`, `string_len`, `string_is_empty`, `vec_len`,
`vec_is_empty`, `map_len`, `map_is_empty`, `idx_len`, `idx_is_empty`,
`btree_len`; four negative controls `mut_vec_len`, `mut_string_push`,
`mut_vec_push`, `str_tail`) drives the slice end to end through INV-4
`eaAgree`, the closed-template renderer and the real Lean kernel, and the
tests pinning it live in `tests/unit/test_rust_string_vec_map.nim`.

Map order contract (C6): `BTreeMap` (sorted key order) and `IndexMap`
(insertion order) are kept as DISTINCT canonical handle tags (`&alloc::collections::btree::map::BTreeMap<...>`
vs `&indexmap::map::IndexMap<...>`), and therefore distinct handle sorts:
the measured fixture carries both a `BTreeMap` subject and an `IndexMap`
subject whose canonical wires differ, and a spec equality between the two
map handles fails closed because their sorts differ. The iteration order
itself is NOT modeled (no loop, iteration or ordering primitive is admitted);
the C6 contract is stated by the distinct type identity so a later slice can
attach an order statement without widening the handle grammar.

**v1.83 the collapsed-tree nested f64 `copysign` Call feeding an outer `abs`
Call (issue #984, seventy-fourth capability slice).** No producer, canonical,
wire or Lean source change is needed for this slice: the v1.72/v1.73 collapse
evaluator already admits the nested collapsed-tree Call whose binary f64
intrinsic (`copysign`) binds a fresh non-return f64 place that an outer unary
`abs` adapter consumes. The new measured subject is
`copysign_const_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.copysign(1.0).abs() } else { x }`, charon 0.1.281): the opaque binary
`copysign` Call (f64 place magnitude `Local5`, exact f64 constant sign `1.0`)
binds the fresh non-return f64 local `Local4`, and the outer opaque `abs` Call
(return-place destination) consumes `Local4`, so the return place is bound to
the existing nested canonical expression node `rexF64Abs(rexF64CopySign(x,
1.0))` (wire tags `0x48` and `0x4D`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through
`collapsedF64CopySignArm` and `collapsedF64AbsArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the outer `abs` operand must be
f64-typed, and the result is the v1.64 `rustF64CopySignExpr` /
`f64CopySignExpr` under the v1.19 `rustF64AbsExpr` / `f64AbsExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, one hundred and eighteen functions at that slice) adds the subject
`copysign_const_then_abs_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == abs(copysign(x, 1.0))` (one hundred
and seventeen specs at that slice), and the producer -> canonical nested
`rexF64Abs(rexF64CopySign(x, 1.0))` -> wire `0x48` / `0x4D` -> INV-4 `eaAgree`
-> closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == neg(abs(x))`, `result == neg(copysign(x, 1.0))`, the unguarded
branch claim and the wrong guard `is_finite(x) || result == abs(copysign(x,
1.0))`, and acceptance of the equivalent guarded forms `!is_finite(x) ||
result == abs(copysign(x, -1.0))` and `!is_finite(x) || result == abs(x)`.
Honest limits: the nested shape is admitted only where an outer collapsed Call
consumes a fresh non-return f64 place bound by an inner collapsed `abs` /
`copysign` / `max` / `min` / `clamp` Call, never arithmetic, rounding or a
non-f64 operand; the else branch returns the input token unchanged, so a
non-finite input passes through and the sidecar states the `!is_finite(x) ||
result == abs(copysign(x, 1.0))` obligation (the unguarded form is refused by
the real Lean kernel on a non-finite pass-through). The tests pinning this
slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.84 the collapsed-tree nested f64 `Neg` trait-method `neg` Call feeding an
outer `abs` Call (issue #984, seventy-fifth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73 collapse evaluator already admits the nested collapsed-tree Call
whose unary `neg` intrinsic binds a fresh non-return f64 place that an outer
unary `abs` adapter consumes. The new measured subject is
`neg_then_abs_f(x: f64) -> f64` (body `if x.is_finite() { x.neg().abs() }
else { x }`, charon 0.1.281): the opaque `Neg` trait-method `neg` Call binds
the fresh non-return f64 local, and the outer opaque `abs` Call (return-place
destination) consumes it, so the return place is bound to the existing nested
canonical expression node `rexF64Abs(rexF64NegCall(x))` (wire tags `0x48` and
`0x4C`, unchanged). Both INV-4 legs lower the nested tree to the same f64
expression (`exprToIr` in `src/verification/rust_extraction_agreement.nim`
through `collapsedF64NegCallArm` and `collapsedF64AbsArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the outer `abs` operand must be
f64-typed, and the result is the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` under the v1.19 `rustF64AbsExpr` / `f64AbsExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, one hundred and nineteen functions at that slice) adds the subject
`neg_then_abs_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == abs(neg(x))` (one hundred and
eighteen specs at that slice), and the producer -> canonical nested
`rexF64Abs(rexF64NegCall(x))` -> wire `0x48` / `0x4C` -> INV-4 `eaAgree` ->
closed-template renderer -> real Lean kernel acceptance of the honest
postcondition is pinned by tests, with kernel refusal of `result == x`,
`result == neg(x)`, `result == abs(neg(x))`, `result == neg(abs(x))`, the
unguarded branch claim, the wrong guard `is_finite(x) || result == abs(neg(x))`
and the over-strong claim `!is_finite(x) || result == abs(neg(x)) && result ==
1.0`, and acceptance of the equivalent guarded form `!is_finite(x) || result
== abs(x)`. Honest limits: the nested shape is admitted only where an outer
collapsed Call consumes a fresh non-return f64 place bound by an inner
collapsed `abs` / `copysign` / `max` / `min` / `clamp` / `neg` Call, never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states
the `!is_finite(x) || result == abs(neg(x))` obligation (the unguarded form is
refused by the real Lean kernel on a non-finite pass-through). The tests
pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.85 the collapsed three-step chain of nested f64 `neg` / `abs` / `neg`
Calls (issue #984, seventy-sixth capability slice).** No producer, canonical,
wire or Lean source change is needed for this slice: the v1.72/v1.73/v1.74
collapse evaluator already admits a three-step chain in which each inner
collapsed Call binds a fresh non-return f64 place consumed by the next admitted
Call. The new measured subject is `neg_then_abs_then_neg_f(x: f64) -> f64`
(body `if x.is_finite() { x.neg().abs().neg() } else { x }`, charon 0.1.281):
the inner `Neg` trait-method `neg` Call binds a fresh non-return f64 local, the
middle `abs` Call binds a second fresh non-return f64 local from it, and the
outer `neg` Call (return-place destination) consumes the second local, so the
return place is bound to the existing nested canonical expression node
`rexF64NegCall(rexF64Abs(rexF64NegCall(x)))` (wire tags `0x4C`, `0x48`, `0x4C`,
unchanged). Both INV-4 legs lower the nested tree to the same f64 expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through
`collapsedF64NegCallArm` and `collapsedF64AbsArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the middle `abs` operand must be
f64-typed, and the result is the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr`
over the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr`. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
twenty functions at that slice) adds the subject `neg_then_abs_then_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == neg(abs(neg(x)))` (one hundred and
nineteen specs at that slice), and the producer -> canonical nested
`rexF64NegCall(rexF64Abs(rexF64NegCall(x)))` -> wire `0x4C` / `0x48` / `0x4C` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
the honest postcondition is pinned by tests, with kernel refusal of `result ==
x`, `result == abs(neg(x))`, `result == neg(neg(x))`, `result == abs(x)`,
`result == neg(x)`, the unguarded branch claim and the wrong guard. Honest
limits: the chain shape is admitted only where each inner collapsed Call binds
a fresh non-return f64 place consumed by the next admitted Call, never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states
the `!is_finite(x) || result == neg(abs(neg(x)))` obligation (the unguarded
form is refused by the real Lean kernel on a non-finite pass-through). The
tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.86 the collapsed three-step chain of nested f64 `abs` / `neg` / `abs`
Calls (issue #984, seventy-seventh capability slice).** No producer, canonical,
wire or Lean source change is needed for this slice: the v1.72/v1.73/v1.74
collapse evaluator already admits a three-step chain in which each inner
collapsed Call binds a fresh non-return f64 place consumed by the next admitted
Call. The new measured subject is `abs_then_neg_then_abs_f(x: f64) -> f64`
(body `if x.is_finite() { x.abs().neg().abs() } else { x }`, charon 0.1.281):
the inner `abs` Call binds a fresh non-return f64 local, the middle `Neg`
trait-method `neg` Call binds a second fresh non-return f64 local from it, and
the outer `abs` Call (return-place destination) consumes the second local, so
the return place is bound to the existing nested canonical expression node
`rexF64Abs(rexF64NegCall(rexF64Abs(x)))` (wire tags `0x48`, `0x4C`, `0x48`,
unchanged). Both INV-4 legs lower the nested tree to the same f64 expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through
`collapsedF64AbsArm` and `collapsedF64NegCallArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the middle `neg` operand must be
f64-typed, and the result is the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over
the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr` over the v1.19
`rustF64AbsExpr` / `f64AbsExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
twenty-one functions at that slice) adds the subject `abs_then_neg_then_abs_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == abs(neg(abs(x)))` (one hundred and
twenty specs at that slice), and the producer -> canonical nested
`rexF64Abs(rexF64NegCall(rexF64Abs(x)))` -> wire `0x48` / `0x4C` / `0x48` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
the honest postcondition is pinned by tests, with kernel refusal of `result ==
x`, `result == neg(abs(x))`, the unguarded branch claim, the wrong guard
`is_finite(x) || result == abs(neg(abs(x)))` and the over-strong claim, and
acceptance of the equivalent guarded forms `!is_finite(x) || result == abs(x)`
and `!is_finite(x) || result == abs(neg(x))`. Honest limits: the chain shape is
admitted only where each inner collapsed Call binds a fresh non-return f64
place consumed by the next admitted Call, never arithmetic, rounding or a
non-f64 operand; the else branch returns the input token unchanged, so a
non-finite input passes through and the sidecar states the `!is_finite(x) ||
result == abs(neg(abs(x)))` obligation (the unguarded form is refused by the
real Lean kernel on a non-finite pass-through). The tests pinning this slice
live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.87 the collapsed four-step chain of nested f64 `neg` / `abs` / `neg` /
`abs` Calls (issue #984, seventy-eighth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`neg_then_abs_then_neg_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.neg().abs().neg().abs() } else { x }`, charon 0.1.281): the inner `neg`, then
`abs`, then `neg` Calls bind fresh non-return f64 locals, and the outer `abs`
Call (return-place destination) consumes the third local, so the return place
is bound to the existing nested canonical expression node
`rexF64Abs(rexF64NegCall(rexF64Abs(rexF64NegCall(x))))` (wire tags `0x48`,
`0x4C`, `0x48`, `0x4C`, unchanged). Both INV-4 legs lower the nested tree to
the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`
and `collapsedF64NegCallArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the result is the v1.19
`rustF64AbsExpr` / `f64AbsExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr`. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
twenty-two functions at that slice) adds the subject `neg_then_abs_then_neg_then_abs_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == abs(neg(abs(neg(x))))` (one
hundred and twenty-one specs at that slice), and the producer -> canonical nested
`rexF64Abs(rexF64NegCall(rexF64Abs(rexF64NegCall(x))))` -> wire `0x48` / `0x4C`
/ `0x48` / `0x4C` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `result == neg(abs(neg(x)))`, the unguarded branch
claim, the wrong guard and the over-strong claim, and acceptance of the
equivalent guarded forms `!is_finite(x) || result == abs(neg(abs(x)))`,
`!is_finite(x) || result == abs(neg(x))` and `!is_finite(x) || result ==
abs(x)`. Honest limits: the chain shape is admitted only where each inner
collapsed Call binds a fresh non-return f64 place consumed by the next admitted
Call, never arithmetic, rounding or a non-f64 operand; the else branch returns
the input token unchanged, so a non-finite input passes through and the sidecar
states the `!is_finite(x) || result == abs(neg(abs(neg(x))))` obligation (the
unguarded form is refused by the real Lean kernel on a non-finite
pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.88 the collapsed three-step chain of nested f64 `abs` / `abs` / `neg`
Calls (issue #984, seventy-ninth capability slice).** No producer, canonical,
wire or Lean source change is needed for this slice: the v1.72/v1.73/v1.74
collapse evaluator already admits a three-step chain in which each inner
collapsed Call binds a fresh non-return f64 place consumed by the next admitted
Call. The new measured subject is `abs_then_abs_then_neg_f(x: f64) -> f64`
(body `if x.is_finite() { x.abs().abs().neg() } else { x }`, charon 0.1.281):
the inner `abs` Call binds a fresh non-return f64 local, the middle `abs` Call
binds a second fresh non-return f64 local from it, and the outer `Neg`
trait-method `neg` Call (return-place destination) consumes the second local,
so the return place is bound to the existing nested canonical expression node
`rexF64NegCall(rexF64Abs(rexF64Abs(x)))` (wire tags `0x4C`, `0x48`, `0x48`,
unchanged). Both INV-4 legs lower the nested tree to the same f64 expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through
`collapsedF64NegCallArm` and `collapsedF64AbsArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the result is the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.19 `rustF64AbsExpr` /
`f64AbsExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr`. Measured evidence:
the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281,
one hundred and twenty-three functions at that slice) adds the subject
`abs_then_abs_then_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == neg(abs(abs(x)))` (one hundred and
twenty-two specs at that slice), and the producer -> canonical nested
`rexF64NegCall(rexF64Abs(rexF64Abs(x)))` -> wire `0x4C` / `0x48` / `0x48` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
the honest postcondition is pinned by tests, with kernel refusal of `result ==
x`, `result == abs(abs(x))`, `result == neg(x)`, `result == abs(x)`, the
unguarded branch claim, the wrong guard and the over-strong claim, and
acceptance of the equivalent guarded form `!is_finite(x) || result ==
neg(abs(x))`. Honest limits: the chain shape is admitted only where each inner
collapsed Call binds a fresh non-return f64 place consumed by the next admitted
Call, never arithmetic, rounding or a non-f64 operand; the else branch returns
the input token unchanged, so a non-finite input passes through and the sidecar
states the `!is_finite(x) || result == neg(abs(abs(x)))` obligation (the
unguarded form is refused by the real Lean kernel on a non-finite
pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.89 the collapsed three-step chain of nested f64 `neg` / `neg` / `abs`
Calls (issue #984, eightieth capability slice).** No producer, canonical, wire
or Lean source change is needed for this slice: the v1.72/v1.73/v1.74 collapse
evaluator already admits a three-step chain in which each inner collapsed Call
binds a fresh non-return f64 place consumed by the next admitted Call. The new
measured subject is `neg_then_neg_then_abs_f(x: f64) -> f64` (body `if
x.is_finite() { x.neg().neg().abs() } else { x }`, charon 0.1.281): the inner
`Neg` trait-method `neg` Call binds a fresh non-return f64 local, the middle
`neg` Call binds a second fresh non-return f64 local from it, and the outer
`abs` Call (return-place destination) consumes the second local, so the return
place is bound to the existing nested canonical expression node
`rexF64Abs(rexF64NegCall(rexF64NegCall(x)))` (wire tags `0x48`, `0x4C`, `0x4C`,
unchanged). Both INV-4 legs lower the nested tree to the same f64 expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through
`collapsedF64AbsArm` and `collapsedF64NegCallArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the result is the v1.19
`rustF64AbsExpr` / `f64AbsExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr`.
Measured evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/`
(charon 0.1.281, one hundred and twenty-four functions at that slice) adds the
subject `neg_then_neg_then_abs_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == abs(neg(neg(x)))` (one hundred and
twenty-three specs at that slice), and the producer -> canonical nested
`rexF64Abs(rexF64NegCall(rexF64NegCall(x)))` -> wire `0x48` / `0x4C` / `0x4C` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
the honest postcondition is pinned by tests, with kernel refusal of `result ==
x`, `result == abs(neg(x))`, `result == neg(neg(x))`, `result == abs(x)`, the
unguarded branch claim, the wrong guard and the over-strong claim, and
acceptance of the equivalent guarded forms `!is_finite(x) || result ==
abs(neg(x))` and `!is_finite(x) || result == abs(x)`. Honest limits: the chain
shape is admitted only where each inner collapsed Call binds a fresh
non-return f64 place consumed by the next admitted Call, never arithmetic,
rounding or a non-f64 operand; the else branch returns the input token
unchanged, so a non-finite input passes through and the sidecar states the
`!is_finite(x) || result == abs(neg(neg(x)))` obligation (the unguarded form is
refused by the real Lean kernel on a non-finite pass-through). The tests
pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.90 the collapsed three-step chain of nested f64 `neg` / `neg` / `neg`
Calls (issue #984, eighty-first capability slice).** No producer, canonical,
wire or Lean source change is needed for this slice: the v1.72/v1.73/v1.74
collapse evaluator already admits a three-step chain in which each inner
collapsed Call binds a fresh non-return f64 place consumed by the next admitted
Call. The new measured subject is `neg_then_neg_then_neg_f(x: f64) -> f64`
(body `if x.is_finite() { x.neg().neg().neg() } else { x }`, charon 0.1.281):
the inner `Neg` trait-method `neg` Call binds a fresh non-return f64 local, the
middle `neg` Call binds a second fresh non-return f64 local from it, and the
outer `neg` Call (return-place destination) consumes the second local, so the
return place is bound to the existing nested canonical expression node
`rexF64NegCall(rexF64NegCall(rexF64NegCall(x)))` (wire tags `0x4C`, `0x4C`,
`0x4C`, unchanged). Both INV-4 legs lower the nested tree to the same f64
expression (`exprToIr` in `src/verification/rust_extraction_agreement.nim`
through `collapsedF64NegCallArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the result is the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr`.
Measured evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/`
(charon 0.1.281, one hundred and twenty-five functions at that slice) adds the
subject `neg_then_neg_then_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == neg(neg(neg(x)))` (one hundred and
twenty-four specs at that slice), and the producer -> canonical nested
`rexF64NegCall(rexF64NegCall(rexF64NegCall(x)))` -> wire `0x4C` / `0x4C` /
`0x4C` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel refusal
of `result == x`, `!is_finite(x) || result == x`, `!is_finite(x) || result ==
abs(x)`, `result == neg(x)`, the wrong guard and the over-strong claim, and
acceptance of the equivalent guarded form `!is_finite(x) || result == neg(x)`.
Honest limits: the chain shape is admitted only where each inner collapsed Call
binds a fresh non-return f64 place consumed by the next admitted Call, never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states
the `!is_finite(x) || result == neg(neg(neg(x)))` obligation (the unguarded
form is refused by the real Lean kernel on a non-finite pass-through). The
tests pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.91 the collapsed three-step chain of nested f64 `abs` / `neg` / `neg`
Calls (issue #984, eighty-second capability slice).** No producer, canonical,
wire or Lean source change is needed for this slice: the v1.72/v1.73/v1.74
collapse evaluator already admits a three-step chain in which each inner
collapsed Call binds a fresh non-return f64 place consumed by the next admitted
Call. The new measured subject is `abs_then_neg_then_neg_f(x: f64) -> f64`
(body `if x.is_finite() { x.abs().neg().neg() } else { x }`, charon 0.1.281):
the inner `abs` Call binds a fresh non-return f64 local, the middle `Neg`
trait-method `neg` Call binds a second fresh non-return f64 local from it, and
the outer `neg` Call (return-place destination) consumes the second local, so
the return place is bound to the existing nested canonical expression node
`rexF64NegCall(rexF64NegCall(rexF64Abs(x)))` (wire tags `0x4C`, `0x4C`, `0x48`,
unchanged). Both INV-4 legs lower the nested tree to the same f64 expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through
`collapsedF64NegCallArm` and `collapsedF64AbsArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the result is the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, one hundred and twenty-six functions at that slice) adds the subject
`abs_then_neg_then_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == abs(neg(neg(x)))` (one hundred and
twenty-five specs at that slice), and the producer -> canonical nested
`rexF64NegCall(rexF64NegCall(rexF64Abs(x)))` -> wire `0x4C` / `0x4C` / `0x48` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
the honest postcondition is pinned by tests, with kernel refusal of `result ==
x`, `!is_finite(x) || result == neg(neg(x))`, `!is_finite(x) || result ==
neg(abs(x))`, the unguarded branch claim and the over-strong claim, and
acceptance of the equivalent guarded forms `!is_finite(x) || result == abs(x)`
and `!is_finite(x) || result == abs(neg(x))`. Honest limits: the chain shape is
admitted only where each inner collapsed Call binds a fresh non-return f64
place consumed by the next admitted Call, never arithmetic, rounding or a
non-f64 operand; the else branch returns the input token unchanged, so a
non-finite input passes through and the sidecar states the `!is_finite(x) ||
result == abs(neg(neg(x)))` obligation (the unguarded form is refused by the
real Lean kernel on a non-finite pass-through). The tests pinning this slice
live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.91 bounded loop admission, structural recursion admission, loop invariant proof, depth contract, and the fail-closed negative controls (issue #985, eighty-first capability slice).** The slice admits two measured control-flow shapes and proves their contracts by induction in the Lean 4 kernel. (1) Bounded loop: the producer (`src/verification/llbc_to_canonical.nim`, `evalCollapseLoopStmt` / `evalCollapseLoopAssign` / `collapseBranchExitKind` / `collectLoopAssignDests`) admits a measured `Loop` whose guard is a boolean `Switch` peel, whose loop-carried state are pre-loop locals re-assigned inside the loop (a parameter re-assignment fails closed), whose transition is a pure expression (the measured inner `Switch` merge lowers to `rexIte`), and whose suffix after the loop is the single `returnPlace = Copy v` plus `Return` (the `loopResultIdx` state variable). The shape lowers to canonical `rexLoop` (wire tag `0x60`, additive) and to the existing `irLoop` (`lkWhile`, `loopStep = nil`, `loopInvariants = @[]`, `loopVariant = nil`, `loopBody` = the per-variable transition `irLet` chain); the intermediate checked add/sub tuple (`AddChecked` / `SubChecked` + overflow `Assert` + `Field 0`) lowers to the additive `rboAdd` / `rboSub` forms (wire form codes `9` / `10`); the integer inequality `rboNe` inside the collapsed tree lowers to `not (l = r)` on both INV-4 legs. (2) Structural recursion: a self-recursive `Call` (`Fun` index == the function being collapsed) with one argument per parameter, of which EXACTLY ONE is `p - k` (a declared parameter decremented by a positive constant) and the rest are unchanged parameter copies, lowers to canonical `rexRecCall` (wire tag `0x61`, additive; `recArgExprs`, `recMeasureParam`); the measured `if n == 0 { base } else { ... rec(n - 1) ... }` body is one collapsed expression tree whose root is the base-branch `ite`/`binop` and whose recursive branch contains `rexRecCall`. Both INV-4 legs (`src/verification/rust_extraction_agreement.nim` `collapsedLoopArm` / `collapsedRecCallArm`, and `proofs/IR/RustReferenceExtractor.lean` `RExpr.loop_` / `RExpr.recCall_`, encodeIR opcodes `0x0A` / `0x0B`) agree byte-equal (`eaAgree`) on all five admitted fixture subjects. (3) Renderer (`src/verification/rust_obligation_render.nim`, `renderRustLoopOrRecursionLean`): the loop/recursion template family emits a `_go` helper `def <f>_go : (p : Int) -> ... -> Nat -> (state : Int) -> Int` with the base equation at `k = 0` and the step equation at `k + 1`, a wrapper `def <f> : ... -> Int := fun p ... => <f>_go p ... (<fuel>).toNat (<inits>)`, and `theorem <f>_post : forall p ..., (width preconditions) -> (post[result := <f> p ...])`, closed by `induction k` with the induction hypothesis `hgo : forall (k : Nat) (state : Int), ((k : Int) = <fuel>) /\ <invariant> -> post[result := <f>_go p ... k state]` (loops) or `((k : Int) = <measure parameter>) -> ...` (recursion). The ENGINE is the Lean 4 kernel induction on the structural fuel `k : Nat`; no SMT or CHC solver result is trusted, and the CHC query-form polarity plays no role. TERMINATION is justified by the sidecar `loop` contract `{"invariant": "<closed spec expr>", "fuel": "<closed spec expr>"}` in `axiom.specs.json` (`parseSidecarLoopContract` in `src/cli/rust_lane_cli.nim` builds `RustLoopContract(invariant, fuel)`; the fuel rank `k = fuel` strictly decreases under the guard and the base case `k = 0` closes only when the guard is false), and for recursion by the structural measure parameter (`(measure).toNat`). The spec grammar gains integer subtraction (`-` at the additive level, `specSub`), needed by the fixture specs. The skeleton allowlist grows to five entries (`rustBoundedTemplateFamilyHashes`). (4) EXACT REJECTION REASONS (all `rceUnsupportedGrammar`, fail-closed with the named reason): a `Loop` without a boolean guard `Switch` (unbounded loop) is rejected with `Loop without a boolean guard Switch (unbounded loop) outside the admitted bounded while shape`; a `Loop` that re-assigns a declaration parameter is rejected with `re-assignment of parameter '<x>' inside a Loop outside the admitted loop-carried local shape`; a self-call whose argument is not structurally decreasing is rejected with `self-recursive Call outside the closed structural-recursion shape (expected exactly one parameter decremented by a constant: \`p - k\`)`; a loop function rendered without the sidecar `loop` contract is refused with `loop function requires the sidecar loop contract (invariant and decreasing fuel ranking); the canonical carries the state transition only, never a termination claim (fail-closed)`; a malformed sidecar contract (missing or empty `invariant` / `fuel`, wrong sort, unknown identifier, or a `loop` contract on a function with no bounded loop) fails closed at decode; a bool-returning loop or recursion subject is refused with `bool-returning loop or recursion subject is outside the rendered induction family (integer results only - fail-closed)`; a nested loop or recursive call inside a branch is outside the rendered family. (5) MEASURED EVIDENCE: the committed fixture `tests/fixtures/rust/axiom_loop_probe/` (charon 0.1.281, eight functions) carries five admitted subjects `scan_byte` (loop, state `[i]`, invariant `0 <= i && i <= limit`, fuel `limit - i`), `count_zeros` (loop, state `[i, acc]`, conditional `rexIte` transition, disjunctive invariant, fuel `limit - i`), `remaining_depth` (the serde_json C2 recursion-limit shape `if n == 0 { 128 } else { let r = remaining_depth(n - 1); if r == 0 { 0 } else { r - 1 } }`), `count_down` (`result == n`), and `error_at_zero` (`if n == 0 { 1 } else { error_at_zero(n - 1) }`, `result == 1`), and three negative-control subjects `unbounded_loop`, `loop_forever`, `always_recurses`; the sidecar `tests/fixtures/rust/axiom_loop_probe/axiom.specs.json` declares the honest postconditions and the two loop contracts. `tests/unit/test_rust_loop_recursion.nim` pins the producer admission, the wire round-trip, `eaAgree` on all five, the rendered family membership, real Lean kernel acceptance of all five honest contracts, kernel refusal of a wrong loop postcondition (`result == 0`), a wrong fuel rank (`limit`), and a wrong recursion postcondition, and the three named negative-control rejections. (6) SERDE_JSON C2 CONCRETE TARGET: the C2 recursion-limit behaviour (`remaining_depth: u8` initialized to 128 at `src/de.rs:63` in `serde_json::de::Deserializer::new`, decremented by the `check_recursion!` macro at `src/de.rs:1375`, `Err(RecursionLimitExceeded)` at zero at `src/de.rs:1376-1378`, restored at `src/de.rs:1384`; call sites `src/de.rs:1434, 1445, ...`) is declared as a concrete target in `experiments/serde-json-c2-recursion-limit-2026-12-28/axiom.specs.json` with the C2 contract stated in prose (the closed spec grammar has no `Result` / variant / error-code sort, so the contract cannot be expressed as a closed-grammar predicate). The ADDRESSABLE concrete target is `serde_json::de::Deserializer::new` (the inherent `<impl>` method that initializes `remaining_depth = 128`; the scope lock `inputs/verification_scope.c2.lock` declares it with `vksRust = 1`). The trait-impl method `serde_json::de::Deserializer::deserialize_seq` (the `check_recursion!` site at `src/de.rs:1434`) is unaddressable by the lane's full-name rule: the recorded resolution refusal is `function 'serde_json::de::Deserializer::deserialize_seq' not found in fun_decls`, so it is kept only as a declaration-site mirror. The machine outcome of the declared target run is recorded verbatim in `experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/` (exit code 1, target status `unknown`, vault empty: no certificate; the fail-closed reason is `out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)`). The admitted closed-grammar mirror of the same shape is the fixture `remaining_depth` with the `<= 128` / error-at-zero contract. Honest limits: the loop/recursion admission is the two measured shapes only; the loop invariant and fuel are sidecar-declared (the canonical carries none); the renderer proves integer-valued bodies only; the serde_json C2 contract remains a concrete-target fail-closed outcome, not a product certificate.
**v1.94 C3 / C4 / C8 feature-pair comparison outcomes (issue #982).** No
producer, canonical, wire or Lean source change is needed for this slice: the
already landed feature dimension (declared `features` in the scope lock,
recorded as `claim.cargoFeatures` in the section 6c v3 identity, and the
marker-conditional `featureScopeContract: "cargofeatures-v1"` plus sorted
`cargoFeatures` in the v3 certificate identity) is exercised as three declared
feature-pair comparisons of serde_json v1.0.154, and both outcomes of each pair
are recorded mechanically in
`experiments/serde-json-feature-pair-2026-12-28/feature-pairs.json`. For each
pair the (report payload, sidecar) pair of each configuration is compared with
the single comparator `compareSkReports` (`axiom.skreport-comparison.v3`):
every comparison returns `not_equal` with the identity axis `not_equal` (the
`claim.cargoFeatures` bundle section differs and both re-measured anchor sets
match their declarations), the structure axis `not_equal` (the measured
`coverage.total` differs) and the reason axis `equal` (both `reason` texts
match). **C3** (`serde_json::number::Number::is_f64`, `default` vs
`arbitrary_precision`, witness `18446744073709551616`): default verifies
(exit 0, one certificate with `cargoFeatures: []` and
`featureScopeContract: "cargofeatures-v1"`, `identityBundleDigest`
`07249b88...`), `arbitrary_precision` stays `unknown` (exit 1, empty vault,
`identityBundleDigest` `4e412f06...`) with the signature-stage decode reason
naming the `Ref` rvalue refusal; the runtime witness is `is_f64 = true`
(default) and `false` (`arbitrary_precision`). **C4**
(`serde_json::de::Deserializer::f64_from_parts`, `default` vs
`float_roundtrip`, witness `51.248178375505404`): both configurations stay
`unknown` at the named lifetime parameter refusal (exit 1, empty vault;
`cargoFeatures` `[]` vs `["float_roundtrip"]`, digests `d13b2b94...` vs
`324375a0...`), and the runtime witness records input bits
`40499fc44f1b2f60`, default back bits `40499fc44f1b2f61`, `float_roundtrip`
back bits `40499fc44f1b2f60`. **C8**
(`serde_json::de::Deserializer::parse_any_number`, `default` vs
`arbitrary_precision`, witness `1e1000`): the pair is stated with the domain
of out-of-range JSON number literals and the monotone predicate `default
Err(NumberOutOfRange) implies arbitrary_precision Ok(Number) with as_f64() ==
None`; both configurations stay `unknown` at the named lifetime parameter
refusal (exit 1, empty vault; `cargoFeatures` `[]` vs
`["arbitrary_precision"]`, digests `09414f19...` vs `821b6c88...`), and the
runtime witness records `error` (default) and `ok_number_none`
(`arbitrary_precision`). The runtime witness harness
(`experiments/serde-json-feature-pair-2026-12-28/witness/run.sh`) reproduces
every line three times byte-identically, and the Cargo cfg readback record
(`runs/cargo-cfg-2026-12-28.json`) lists `default`, `std` for the default
invocation, plus `arbitrary_precision` or `float_roundtrip` for the other two.
Honest limits: these are feature-pair comparison outcome records, not product
certificates and not formal proofs of the C3 / C4 / C8 predicates; C4
floating-point round-trip semantics stay tracked by #984, the C8 predicate is
stated in prose because the closed spec grammar has no `Result` /
`ParserNumber` sort, and both C4 and C8 targets fail closed at the named
lifetime parameter in the deserializer impl block. The acceptance criterion of
issue #982 is met as written: C3, C4 and C8 are each stated and run as
feature-pair comparisons with both outcomes recorded, and a `verified` verdict
remains feature-scoped.

**v1.95 trait impl method admission, generic monomorphization, and interprocedural calls (issue #983, eighty-fifth capability slice).** The slice admits three related shapes and proves the call shape compositionally in the Lean 4 kernel. (1) TRAIT IMPL METHOD: the structured-name filter (`funDeclStructuredName` in `src/verification/llbc_to_canonical.nim`) and the extraction path (`decodeNamePath` / `decodeImplNamePathElement` / `traitImplNominalPaths`) share one admission for a monomorphic Self-only trait impl method (`{Impl: {Trait: i}}` at the penultimate name-path position; `trait_impls[i].def_id` pinned; non-negative; monomorphic impl-block generics; a Self-only trait reference; an Adt Self). The structured name is `<owner>::<trait>::<method>` (measured: `axiom_generic_probe::Dog::axiom_generic_probe::Marker::tag`); the canonical keeps the measured module and method names and exposes no `<impl>` alias for trait impls. (2) GENERIC MONOMORPHIZATION: the charon `--monomorphize` extraction (`charonCargoCommand` / `runPinnedCharonCargo` in `src/verification/charon_runner.nim`, opt-in through the run-level `rustMonomorphize` boolean scope-lock member validated by `validateRustScopeSection` in `src/core/trusted/axiom_pragmas_procs.nim`; absent = the default extraction byte-identical) turns a generic free function into an instantiated decl whose `item_meta.name` ends in an `Instantiated` element. `decodeInstantiatedNameElement` admits exactly one `Instantiated` element at the LAST position of an all-Ident free-function path with `kind == "Other"`, empty `params` arrays (`regions`/`types`/`const_generics`/`trait_clauses`), empty `skip_binder` `regions`/`const_generics`/`trait_refs`, and a non-empty `skip_binder.types` whose entries decode through the closed signature type decoder; the addressable structured name is `<module>::<fn>::<T1, T2>` spelled through `rustTypeSpelling` (measured: `axiom_generic_probe::id::<u8>`, with the canonical modulePath/funcName still `axiom_generic_probe`/`id` and an empty generics table). (3) INTERPROCEDURAL CALL: a straight-line `Call` whose `Regular` callee is a `Fun` index pointing at a FREEDOM-free free function (an all-Ident path, optionally with the trailing `Instantiated` element) whose own preamble is admissible (monomorphic or fully instantiated, closed signature types, safe Rust ABI), whose call generics are all empty, whose `safety` is `Inherit`, whose `on_unwind` is `UnwindResume`-only, and whose argument count and closed sorts match the callee parameters and whose destination sort matches the callee return sort, lowers to the additive canonical rvalue `rrvCall(callCallee, callArgs, callRetType)` (wire tag `0x53`, payload str callee + uint64 arity + operand* + type; additive on wire version 3, older readers fail closed with `rweUnsupportedKind`). A call to the function being collapsed stays with the collapsed structural-recursion path; every other callee shape returns the historical `statement kind 'Call' outside the closed v1 grammar (never silently dropped)` sentence. (4) INV-4 AND COMPOSITIONAL RENDERER: both legs lower `rrvCall` to the uninterpreted `irCall` (`rvalueExpr` in `src/verification/rust_extraction_agreement.nim`; `RRvalue.call` -> `IRExpr.call` in `proofs/IR/RustReferenceExtractor.lean`, whose `encodeIR .call` now admits a closed structured callee key with at most 8 arguments in addition to `heapLen`/`heapIsEmpty`), and `substVar`/`inlineLets` traverse `irCall` arguments. The renderer (`renderCompositionLean` in `src/verification/rust_obligation_render.nim`, reached through `renderRustObligationLean(..., callees = @[RustCalleeContract(canonical, post)])`) re-renders the callee's own straight-line omega contract as a `private theorem <folded callee>_post` and emits the wrapper `def <wrapper>` + `theorem <wrapper>_post` whose body is the callee application and whose proof ends `exact <folded callee>_post <args> <hyps>` - the sixth closed template skeleton (`def;fun;privThm;lemmaProp;intro;unfold;omega;def;fun;thm;prop;intro;unfold;exactPost`), with the callee's non-domain hypotheses (its overflow obligations) rewritten into the wrapper's parameter names and appended after the wrapper's value-domain hypotheses; `rustPropositionFromSource` returns the LAST theorem proposition. The lane (`prepareDeclaredRustCalleeContracts` in `src/cli/rust_lane_cli.nim`) resolves the callee contract from the same prepared document's declared `rust_targets` entry. (5) EXACT REJECTION REASONS: the default extraction keeps `generic parameter 'types' outside the closed v1 grammar (monomorphic only)` for a generic fn; `Instantiated` outside the slice is unaddressable (`instantiated-unaddressable` / `instantiated-malformed` in the coverage ledger) and extracts with `Instantiated element kind ... outside the closed v1 monomorphized grammar (Other only)` (or `is not the last element`, `with non-empty params '<k>'`, `Instantiated type argument: ...`); a Call with non-empty generics fails with `non-empty generic argument '<k>'`; a non-free callee (impl method, Builtin) or a callee whose preamble fails keeps the historical Call sentence; a sort mismatch fails with `argument sort does not match the callee parameter sort` / `destination sort does not match the callee return sort`; a wrapper rendered without a callee contract refuses with `wrapper calls '<k>' but 0 callee contract(s) were provided (exactly one certified callee contract is required - fail-closed)`; a callee contract naming the wrapper refuses with `callee contract names the wrapper itself`; an empty contract with `callee contract is empty (canonical/post missing - fail-closed)`; a callee parameter/return sort mismatch with `argument '<x>' sort does not match callee parameter '<p>'` / `callee return sort does not match the call result sort`; a nested wrapper callee with `callee '<f>' is itself a wrapper (nested compositional calls are outside the v1.95 slice)`; a wrapper-to-callee width-domain mismatch with `wrapper precondition <i> does not match the callee contract precondition`. (6) MEASURED EVIDENCE: the committed fixture `tests/fixtures/rust/axiom_generic_probe/` (charon 0.1.281, `Marker::tag`, `add_one`, `wrap_add_one`, `id<T>`, `use_id`; the default extraction `axiom_generic_probe.llbc` and the monomorphized extraction `axiom_generic_probe_mono.llbc`, where the unused trait method is dropped and `id::<u8>` is instantiated) with the sidecar `axiom.specs.json`; the Lean kernel accepts the trait `tag` contract (`result == 7`) and refuses `result == 8`, accepts the compositional `wrap_add_one` theorem over `add_one` and `use_id` over `id::<u8>`, and refuses a wrong wrapper contract (`result == x + 2`) and a wrong callee contract (`result == x + 2`). Negative controls fail closed at the named reasons above. Honest limits: the generic surface is the monomorphized free-function instantiation only (generic impl blocks, non-`Other` instantiation kinds, lifetime/const/trait generic arguments, and the polymorphic non-monomorphized rendering stay out of subset); the compositional template admits wrappers whose call arguments are their parameters in signature order with domains equal to the callee's parameter domains, one callee per wrapper, no nested compositional callee, and no heap symbols; the standalone def of a generic instantiation keeps the bare measured function name (`id`) so it renders into the family but a standalone kernel check of `def id` collides with Lean core `id` (the kernel-accepted carrier is the compositional wrapper `use_id`); the serde_json 4 monomorphic `Serialize` impl methods already exposed by the trait-impl admission remain the measured trait subjects, no new serde_json proof is claimed by this slice. The tests pinning this slice live in `tests/unit/test_rust_generics_calls.nim`.

**v1.92 the collapsed three-step chain of nested f64 `neg` / `abs` / `abs`
Calls (issue #984, eighty-third capability slice).** No producer, canonical,
wire or Lean source change is needed for this slice: the v1.72/v1.73/v1.74
collapse evaluator already admits a three-step chain in which each inner
collapsed Call binds a fresh non-return f64 place consumed by the next admitted
Call. The new measured subject is `neg_then_abs_then_abs_f(x: f64) -> f64`
(body `if x.is_finite() { x.neg().abs().abs() } else { x }`, charon 0.1.281):
the inner `Neg` trait-method `neg` Call binds a fresh non-return f64 local, the
middle `abs` Call binds a second fresh non-return f64 local from it, and the
outer `abs` Call (return-place destination) consumes the second local, so the
return place is bound to the existing nested canonical expression node
`rexF64Abs(rexF64Abs(rexF64NegCall(x)))` (wire tags `0x48`, `0x48`, `0x4C`,
unchanged). Both INV-4 legs lower the nested tree to the same f64 expression
(`exprToIr` in `src/verification/rust_extraction_agreement.nim` through
`collapsedF64AbsArm` and `collapsedF64NegCallArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the result is the v1.19
`rustF64AbsExpr` / `f64AbsExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr`
over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr`. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one
hundred and twenty-seven functions at that slice) adds the subject
`neg_then_abs_then_abs_f`;
the sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == abs(abs(neg(x)))` (one hundred
and twenty-six specs at that slice), and the producer -> canonical nested
`rexF64Abs(rexF64Abs(rexF64NegCall(x)))` -> wire `0x48` / `0x48` / `0x4C` ->
INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel acceptance of
the honest postcondition is pinned by tests, with kernel refusal of `result ==
x`, `!is_finite(x) || result == neg(abs(x))`, the unguarded branch claim and
the over-strong claim, and acceptance of the equivalent guarded forms
`!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
and `!is_finite(x) || result == abs(abs(x))`. Honest limits: the chain shape is
admitted only where each inner collapsed Call binds a fresh non-return f64
place consumed by the next admitted Call, never arithmetic, rounding or a
non-f64 operand; the else branch returns the input token unchanged, so a
non-finite input passes through and the sidecar states the `!is_finite(x) ||
result == abs(abs(neg(x)))` obligation (the unguarded form is refused by the
real Lean kernel on a non-finite pass-through). The tests pinning this slice
live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.93 the collapsed four-step chain of nested f64 `abs` / `neg` / `abs` /
`neg` Calls (issue #984, eighty-fourth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`abs_then_neg_then_abs_then_neg_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().neg().abs().neg() } else { x }`, charon 0.1.281): the inner `abs` Call
binds a fresh non-return f64 local, the second `neg` Call binds a second fresh
non-return f64 local from it, the third `abs` Call binds a third fresh
non-return f64 local, and the outer `neg` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64NegCall(rexF64Abs(rexF64NegCall(rexF64Abs(x))))`
(wire tags `0x4C`, `0x48`, `0x4C`, `0x48`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64NegCallArm`
and `collapsedF64AbsArm`, and `exprToIR` in `proofs/IR/RustReferenceExtractor.lean`):
the result is the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr` over the v1.19
`rustF64AbsExpr` / `f64AbsExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr`. Measured
evidence: the committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon
0.1.281, one hundred and twenty-eight functions at that slice) adds the subject
`abs_then_neg_then_abs_then_neg_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == neg(abs(neg(abs(x))))` (one hundred
and twenty-seven specs at that slice), and the producer -> canonical nested
`rexF64NegCall(rexF64Abs(rexF64NegCall(rexF64Abs(x))))` -> wire `0x4C` / `0x48`
/ `0x4C` / `0x48` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `!is_finite(x) || result == abs(x)`,
`!is_finite(x) || result == neg(x)`, `!is_finite(x) || result == abs(neg(x))`,
the unguarded branch claim and the over-strong claim, and acceptance of the
equivalent guarded form `!is_finite(x) || result == neg(abs(x))`. Honest
limits: the chain shape is admitted only where each inner collapsed Call binds
a fresh non-return f64 place consumed by the next admitted Call, never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states
the `!is_finite(x) || result == neg(abs(neg(abs(x))))` obligation (the unguarded
form is refused by the real Lean kernel on a non-finite pass-through). The
tests pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.94 the collapsed four-step chain of nested f64 `abs` / `neg` / `abs` /
`abs` Calls (issue #984, eighty-fifth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`abs_then_neg_then_abs_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().neg().abs().abs() } else { x }`, charon 0.1.281): the inner `abs` Call
binds a fresh non-return f64 local, the second `neg` Call binds a second fresh
non-return f64 local from it, the third `abs` Call binds a third fresh
non-return f64 local, and the outer `abs` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64Abs(rexF64Abs(rexF64NegCall(rexF64Abs(x))))`
(wire tags `0x48`, `0x48`, `0x4C`, `0x48`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`,
`collapsedF64NegCallArm` and `collapsedF64AbsArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the result is the v1.19
`rustF64AbsExpr` / `f64AbsExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr`
over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr` over the v1.19
`rustF64AbsExpr` / `f64AbsExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
twenty-nine functions at that slice) adds the subject
`abs_then_neg_then_abs_then_abs_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == abs(abs(neg(abs(x))))` (one
hundred and twenty-eight specs at that slice), and the producer -> canonical
nested
`rexF64Abs(rexF64Abs(rexF64NegCall(rexF64Abs(x))))` -> wire `0x48` / `0x48` /
`0x4C` / `0x48` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == neg(abs(x))`, the unguarded branch claim, the wrong
guard and the over-strong claim, and acceptance of the equivalent guarded forms
`!is_finite(x) || result == abs(x)` and `!is_finite(x) || result ==
abs(neg(abs(x)))`. Honest limits: the chain shape is admitted only where each
inner collapsed Call binds a fresh non-return f64 place consumed by the next
admitted Call, never arithmetic, rounding or a non-f64 operand; the else branch
returns the input token unchanged, so a non-finite input passes through and the
sidecar states the `!is_finite(x) || result == abs(abs(neg(abs(x))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.95 the collapsed four-step chain of nested f64 `neg` / `abs` / `abs` /
`abs` Calls (issue #984, eighty-sixth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`neg_then_abs_then_abs_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.neg().abs().abs().abs() } else { x }`, charon 0.1.281): the inner `neg` Call
binds a fresh non-return f64 local, the second `abs` Call binds a second fresh
non-return f64 local from it, the third `abs` Call binds a third fresh
non-return f64 local, and the outer `abs` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64Abs(rexF64Abs(rexF64Abs(rexF64NegCall(x))))`
(wire tags `0x48`, `0x48`, `0x48`, `0x4C`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`,
`collapsedF64AbsArm`, `collapsedF64AbsArm` and `collapsedF64NegCallArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the v1.19
`rustF64AbsExpr` / `f64AbsExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr`
over the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr`. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
thirty functions at that slice) adds the subject
`neg_then_abs_then_abs_then_abs_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == abs(abs(abs(neg(x))))` (one
hundred and twenty-nine specs at that slice), and the producer -> canonical
nested
`rexF64Abs(rexF64Abs(rexF64Abs(rexF64NegCall(x))))` -> wire `0x48` / `0x48` /
`0x48` / `0x4C` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == neg(abs(x))`, the unguarded branch claim, the wrong
guard and the over-strong claim, and acceptance of the equivalent guarded forms
`!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
and `!is_finite(x) || result == abs(abs(x))`. Honest limits: the chain shape is
admitted only where each inner collapsed Call binds a fresh non-return f64
place consumed by the next admitted Call, never arithmetic, rounding or a
non-f64 operand; the else branch returns the input token unchanged, so a
non-finite input passes through and the sidecar states the `!is_finite(x) ||
result == abs(abs(abs(neg(x))))` obligation (the unguarded form is refused by
the real Lean kernel on a non-finite pass-through). The tests pinning this
slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**v1.96 the collapsed four-step chain of nested f64 `abs` / `abs` / `abs` /
`neg` Calls (issue #984, eighty-seventh capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`abs_then_abs_then_abs_then_neg_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().abs().abs().neg() } else { x }`, charon 0.1.281): the inner `abs` Call
binds a fresh non-return f64 local, the second `abs` Call binds a second fresh
non-return f64 local from it, the third `abs` Call binds a third fresh
non-return f64 local, and the outer `neg` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64NegCall(rexF64Abs(rexF64Abs(rexF64Abs(x))))`
(wire tags `0x4C`, `0x48`, `0x48`, `0x48`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64NegCallArm`,
`collapsedF64AbsArm`, `collapsedF64AbsArm` and `collapsedF64AbsArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.19 `rustF64AbsExpr` /
`f64AbsExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.19
`rustF64AbsExpr` / `f64AbsExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
thirty-one functions at that slice) adds the subject
`abs_then_abs_then_abs_then_neg_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == neg(abs(abs(abs(x))))` (one
hundred and thirty specs at that slice), and the producer -> canonical
nested
`rexF64NegCall(rexF64Abs(rexF64Abs(rexF64Abs(x))))` -> wire `0x4C` / `0x48` /
`0x48` / `0x48` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `!is_finite(x) || result == abs(x)`,
`!is_finite(x) || result == neg(x)`, `!is_finite(x) || result ==
abs(abs(abs(x)))`, the unguarded branch claim, the wrong guard and the
over-strong claim, and acceptance of the equivalent guarded forms
`!is_finite(x) || result == neg(abs(x))` and `!is_finite(x) || result ==
neg(abs(abs(x)))`. Honest limits: the chain shape is admitted only where each
inner collapsed Call binds a fresh non-return f64 place consumed by the next
admitted Call, never arithmetic, rounding or a non-f64 operand; the else branch
returns the input token unchanged, so a non-finite input passes through and the
sidecar states the `!is_finite(x) || result == neg(abs(abs(abs(x))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.97 the collapsed four-step chain of nested f64 `neg` / `neg` / `abs` /
`abs` Calls (issue #984, eighty-eighth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`neg_then_neg_then_abs_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.neg().neg().abs().abs() } else { x }`, charon 0.1.281): the inner `neg` Call
binds a fresh non-return f64 local, the second `neg` Call binds a second fresh
non-return f64 local from it, the third `abs` Call binds a third fresh
non-return f64 local, and the outer `abs` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64Abs(rexF64Abs(rexF64NegCall(rexF64NegCall(x))))`
(wire tags `0x48`, `0x48`, `0x4C`, `0x4C`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`,
`collapsedF64AbsArm`, `collapsedF64NegCallArm` and `collapsedF64NegCallArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the v1.19
`rustF64AbsExpr` / `f64AbsExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr`
over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr` over the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr`. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
thirty-two functions at that slice) adds the subject
`neg_then_neg_then_abs_then_abs_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == abs(abs(neg(neg(x))))` (one
hundred and thirty-one specs at that slice), and the producer -> canonical
nested
`rexF64Abs(rexF64Abs(rexF64NegCall(rexF64NegCall(x))))` -> wire `0x48` / `0x48`
/ `0x4C` / `0x4C` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == neg(abs(x))`, `!is_finite(x) || result ==
neg(neg(x))`, the unguarded branch claim, the wrong guard and the over-strong
claim, and acceptance of the equivalent guarded forms `!is_finite(x) || result
== abs(x)`, `!is_finite(x) || result == abs(neg(x))` and `!is_finite(x) ||
result == abs(abs(x))`. Honest limits: the chain shape is admitted only where
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call, never arithmetic, rounding or a non-f64 operand; the else
branch returns the input token unchanged, so a non-finite input passes through
and the sidecar states the `!is_finite(x) || result == abs(abs(neg(neg(x))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.98 the collapsed four-step chain of nested f64 `neg` / `neg` / `neg` /
`abs` Calls (issue #984, eighty-ninth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`neg_then_neg_then_neg_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.neg().neg().neg().abs() } else { x }`, charon 0.1.281): the inner `neg` Call
binds a fresh non-return f64 local, the second `neg` Call binds a second fresh
non-return f64 local from it, the third `neg` Call binds a third fresh
non-return f64 local, and the outer `abs` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64Abs(rexF64NegCall(rexF64NegCall(rexF64NegCall(x))))`
(wire tags `0x48`, `0x4C`, `0x4C`, `0x4C`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`,
`collapsedF64NegCallArm`, `collapsedF64NegCallArm` and `collapsedF64NegCallArm`,
and `exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the
v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr` over
the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr`. Measured evidence: the
committed fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one
hundred and thirty-three functions at that slice) adds the subject
`neg_then_neg_then_neg_then_abs_f`; the sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == abs(neg(neg(neg(x))))` (one hundred
and thirty-two specs at that slice), and the producer -> canonical
nested
`rexF64Abs(rexF64NegCall(rexF64NegCall(rexF64NegCall(x))))` -> wire `0x48` /
`0x4C` / `0x4C` / `0x4C` -> INV-4 `eaAgree` -> closed-template renderer -> real
Lean kernel acceptance of the honest postcondition is pinned by tests, with
kernel refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == neg(abs(x))`, `!is_finite(x) || result ==
neg(neg(x))`, the unguarded branch claim, the wrong guard and the over-strong
claim, and acceptance of the equivalent guarded forms `!is_finite(x) || result
== abs(x)`, `!is_finite(x) || result == abs(neg(x))` and `!is_finite(x) ||
result == abs(abs(x))`. Honest limits: the chain shape is admitted only where
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call, never arithmetic, rounding or a non-f64 operand; the else
branch returns the input token unchanged, so a non-finite input passes through
and the sidecar states the `!is_finite(x) || result == abs(neg(neg(neg(x))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v1.99 the collapsed four-step chain of nested f64 `neg` / `abs` / `neg` /
`neg` Calls (issue #984, ninetieth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`neg_then_abs_then_neg_then_neg_f(x: f64) -> f64` (body `if x.is_finite() {
x.neg().abs().neg().neg() } else { x }`, charon 0.1.281): the inner `neg` Call
binds a fresh non-return f64 local, the `abs` Call binds a second fresh
non-return f64 local from it, the third `neg` Call binds a third fresh
non-return f64 local, and the outer `neg` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64NegCall(rexF64NegCall(rexF64Abs(rexF64NegCall(x))))`
(wire tags `0x4C`, `0x4C`, `0x48`, `0x4C`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64NegCallArm`,
`collapsedF64NegCallArm`, `collapsedF64AbsArm` and `collapsedF64NegCallArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
thirty-four functions at that slice) adds the subject
`neg_then_abs_then_neg_then_neg_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == neg(neg(abs(neg(x))))` (one
hundred and thirty-three specs at that slice), and the producer -> canonical
nested
`rexF64NegCall(rexF64NegCall(rexF64Abs(rexF64NegCall(x))))` -> wire `0x4C` /
`0x4C` / `0x48` / `0x4C` -> INV-4 `eaAgree` -> closed-template renderer -> real
Lean kernel acceptance of the honest postcondition is pinned by tests, with
kernel refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == neg(abs(x))`, `!is_finite(x) || result ==
neg(neg(x))`, the unguarded branch claim, the wrong guard and the over-strong
claim, and acceptance of the equivalent guarded forms `!is_finite(x) || result
== abs(x)`, `!is_finite(x) || result == abs(neg(x))` and `!is_finite(x) ||
result == abs(abs(x))`. Honest limits: the chain shape is admitted only where
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call, never arithmetic, rounding or a non-f64 operand; the else
branch returns the input token unchanged, so a non-finite input passes through
and the sidecar states the `!is_finite(x) || result == neg(neg(abs(neg(x))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v2.00 the collapsed four-step chain of nested f64 `abs` / `abs` / `neg` /
`abs` Calls (issue #984, ninety-first capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`abs_then_abs_then_neg_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().abs().neg().abs() } else { x }`, charon 0.1.281): the inner `abs` Call
binds a fresh non-return f64 local, the second `abs` Call binds a second fresh
non-return f64 local from it, the `neg` Call binds a third fresh non-return f64
local, and the outer `abs` Call (return-place destination) consumes the third
local, so the return place is bound to the existing nested canonical expression
node `rexF64Abs(rexF64NegCall(rexF64Abs(rexF64Abs(x))))`
(wire tags `0x48`, `0x4C`, `0x48`, `0x48`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`,
`collapsedF64NegCallArm`, `collapsedF64AbsArm` and `collapsedF64AbsArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the v1.19
`rustF64AbsExpr` / `f64AbsExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.19
`rustF64AbsExpr` / `f64AbsExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
thirty-five functions at that slice) adds the subject
`abs_then_abs_then_neg_then_abs_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == abs(neg(abs(abs(x))))` (one
hundred and thirty-four specs at that slice), and the producer -> canonical
nested
`rexF64Abs(rexF64NegCall(rexF64Abs(rexF64Abs(x))))` -> wire `0x48` / `0x4C` /
`0x48` / `0x48` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == neg(abs(x))`, `!is_finite(x) || result ==
neg(neg(x))`, the unguarded branch claim, the wrong guard and the over-strong
claim, and acceptance of the equivalent guarded forms `!is_finite(x) || result
== abs(x)`, `!is_finite(x) || result == abs(neg(x))` and `!is_finite(x) ||
result == abs(abs(x))`. Honest limits: the chain shape is admitted only where
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call, never arithmetic, rounding or a non-f64 operand; the else
branch returns the input token unchanged, so a non-finite input passes through
and the sidecar states the `!is_finite(x) || result == abs(neg(abs(abs(x))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v2.01 the collapsed four-step chain of nested f64 `abs` / `neg` / `neg` /
`abs` Calls (issue #984, ninety-second capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`abs_then_neg_then_neg_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().neg().neg().abs() } else { x }`, charon 0.1.281): the inner `abs` Call
binds a fresh non-return f64 local, the `neg` Call binds a second fresh
non-return f64 local from it, the second `neg` Call binds a third fresh
non-return f64 local, and the outer `abs` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64Abs(rexF64NegCall(rexF64NegCall(rexF64Abs(x))))`
(wire tags `0x48`, `0x4C`, `0x4C`, `0x48`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`,
`collapsedF64NegCallArm`, `collapsedF64NegCallArm` and `collapsedF64AbsArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the v1.19
`rustF64AbsExpr` / `f64AbsExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr` over the
v1.19 `rustF64AbsExpr` / `f64AbsExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
thirty-six functions at that slice) adds the subject
`abs_then_neg_then_neg_then_abs_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == abs(neg(neg(abs(x))))` (one
hundred and thirty-five specs at that slice), and the producer -> canonical
nested
`rexF64Abs(rexF64NegCall(rexF64NegCall(rexF64Abs(x))))` -> wire `0x48` / `0x4C` /
`0x4C` / `0x48` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == neg(abs(x))`, `!is_finite(x) || result ==
neg(neg(x))`, the unguarded branch claim, the wrong guard and the over-strong
claim, and acceptance of the equivalent guarded forms `!is_finite(x) || result
== abs(x)`, `!is_finite(x) || result == abs(neg(x))` and `!is_finite(x) ||
result == abs(abs(x))`. Honest limits: the chain shape is admitted only where
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call, never arithmetic, rounding or a non-f64 operand; the else
branch returns the input token unchanged, so a non-finite input passes through
and the sidecar states the `!is_finite(x) || result == abs(neg(neg(abs(x))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v2.02 the collapsed four-step chain of nested f64 `abs` / `abs` / `abs` /
`abs` Calls (issue #984, ninety-third capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`abs_then_abs_then_abs_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().abs().abs().abs() } else { x }`, charon 0.1.281): the inner `abs` Call
binds a fresh non-return f64 local, the second `abs` Call binds a second fresh
non-return f64 local from it, the third `abs` Call binds a third fresh
non-return f64 local, and the outer `abs` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64Abs(rexF64Abs(rexF64Abs(rexF64Abs(x))))`
(wire tags `0x48`, `0x48`, `0x48`, `0x48`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64AbsArm`,
`collapsedF64AbsArm`, `collapsedF64AbsArm` and `collapsedF64AbsArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is four v1.19
`rustF64AbsExpr` / `f64AbsExpr` layers. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
thirty-seven functions at that slice) adds the subject
`abs_then_abs_then_abs_then_abs_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == abs(abs(abs(abs(x))))` (one
hundred and thirty-six specs at that slice), and the producer -> canonical
nested
`rexF64Abs(rexF64Abs(rexF64Abs(rexF64Abs(x))))` -> wire `0x48` / `0x48` / `0x48`
/ `0x48` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel refusal
of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == neg(abs(x))`, `!is_finite(x) || result ==
neg(neg(x))`, the unguarded branch claim, the wrong guard and the over-strong
claim, and acceptance of the equivalent guarded forms `!is_finite(x) || result
== abs(x)`, `!is_finite(x) || result == abs(neg(x))` and `!is_finite(x) ||
result == abs(abs(x))`. Honest limits: the chain shape is admitted only where
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call, never arithmetic, rounding or a non-f64 operand; the else
branch returns the input token unchanged, so a non-finite input passes through
and the sidecar states the `!is_finite(x) || result == abs(abs(abs(abs(x))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v2.03 the collapsed four-step chain of nested f64 `abs` / `abs` / `neg` /
`neg` Calls (issue #984, ninety-fourth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`abs_then_abs_then_neg_then_neg_f(x: f64) -> f64` (body `if x.is_finite() {
x.abs().abs().neg().neg() } else { x }`, charon 0.1.281): the inner `abs` Call
binds a fresh non-return f64 local, the second `abs` Call binds a second fresh
non-return f64 local from it, the first `neg` Call binds a third fresh
non-return f64 local, and the outer `neg` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node `rexF64NegCall(rexF64NegCall(rexF64Abs(rexF64Abs(x))))`
(wire tags `0x4C`, `0x4C`, `0x48`, `0x48`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64NegCallArm`,
`collapsedF64NegCallArm`, `collapsedF64AbsArm` and `collapsedF64AbsArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.19
`rustF64AbsExpr` / `f64AbsExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
thirty-eight functions at that slice) adds the subject
`abs_then_abs_then_neg_then_neg_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == neg(neg(abs(abs(x))))` (one
hundred and thirty-seven specs at that slice), and the producer -> canonical
nested
`rexF64NegCall(rexF64NegCall(rexF64Abs(rexF64Abs(x))))` -> wire `0x4C` / `0x4C`
/ `0x48` / `0x48` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean
kernel acceptance of the honest postcondition is pinned by tests, with kernel
refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == neg(abs(x))`, `!is_finite(x) || result ==
neg(neg(x))`, the unguarded branch claim, the wrong guard and the over-strong
claim, and acceptance of the equivalent guarded forms `!is_finite(x) || result
== abs(x)`, `!is_finite(x) || result == abs(neg(x))` and `!is_finite(x) ||
result == abs(abs(x))`. Honest limits: the chain shape is admitted only where
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call, never arithmetic, rounding or a non-f64 operand; the else
branch returns the input token unchanged, so a non-finite input passes through
and the sidecar states the `!is_finite(x) || result == neg(neg(abs(abs(x))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v2.04 the collapsed four-step chain of nested f64 `neg` / `neg` / `abs` /
`neg` Calls (issue #984, ninety-fifth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`neg_then_neg_then_abs_then_neg_f(x: f64) -> f64` (body `if x.is_finite() {
x.neg().neg().abs().neg() } else { x }`, charon 0.1.281): the inner `neg` Call
binds a fresh non-return f64 local, the second `neg` Call binds a second fresh
non-return f64 local from it, the `abs` Call binds a third fresh non-return f64
local, and the outer `neg` Call (return-place destination) consumes the third
local, so the return place is bound to the existing nested canonical expression
node `rexF64NegCall(rexF64Abs(rexF64NegCall(rexF64NegCall(x))))`
(wire tags `0x4C`, `0x48`, `0x4C`, `0x4C`, unchanged). Both INV-4 legs lower the
nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64NegCallArm`,
`collapsedF64AbsArm`, `collapsedF64NegCallArm` and `collapsedF64NegCallArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.19 `rustF64AbsExpr` /
`f64AbsExpr` over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr` over the
v1.63 `rustF64NegCallExpr` / `f64NegCallExpr`. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
thirty-nine functions at that slice) adds the subject
`neg_then_neg_then_abs_then_neg_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == neg(abs(neg(neg(x))))` (one
hundred and thirty-eight specs at that slice), and the producer -> canonical
nested
`rexF64NegCall(rexF64Abs(rexF64NegCall(rexF64NegCall(x))))` -> wire `0x4C` /
`0x48` / `0x4C` / `0x4C` -> INV-4 `eaAgree` -> closed-template renderer -> real
Lean kernel acceptance of the honest postcondition is pinned by tests, with
kernel refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == neg(neg(x))`,
`!is_finite(x) || result == abs(abs(x))`, the unguarded branch claim, the wrong
guard and the over-strong claim, and acceptance of the equivalent guarded forms
`!is_finite(x) || result == neg(abs(x))` and `!is_finite(x) || result ==
neg(abs(neg(x)))`. Honest limits: the chain shape is admitted only where each
inner collapsed Call binds a fresh non-return f64 place consumed by the next
admitted Call, never arithmetic, rounding or a non-f64 operand; the else branch
returns the input token unchanged, so a non-finite input passes through and the
sidecar states the `!is_finite(x) || result == neg(abs(neg(neg(x))))` obligation
(the unguarded form is refused by the real Lean kernel on a non-finite
pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v2.05 the collapsed four-step chain of nested f64 `neg` / `neg` / `neg` /
`neg` Calls (issue #984, ninety-sixth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call. The new measured subject is
`neg_then_neg_then_neg_then_neg_f(x: f64) -> f64` (body `if x.is_finite() {
x.neg().neg().neg().neg() } else { x }`, charon 0.1.281): the inner `neg` Call
binds a fresh non-return f64 local, the second `neg` Call binds a second fresh
non-return f64 local from it, the third `neg` Call binds a third fresh
non-return f64 local, and the outer `neg` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node
`rexF64NegCall(rexF64NegCall(rexF64NegCall(rexF64NegCall(x))))` (wire tags
`0x4C`, `0x4C`, `0x4C`, `0x4C`, unchanged). Both INV-4 legs lower the nested tree
to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64NegCallArm`
four times, and `exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the
result is the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr` over the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr` over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr`.
Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and forty
functions at that slice) adds the subject `neg_then_neg_then_neg_then_neg_f`; the
sidecar
`tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the honest
postcondition `!is_finite(x) || result == neg(neg(neg(neg(x))))` (one hundred
and thirty-nine specs at that slice), and the producer -> canonical nested
`rexF64NegCall(rexF64NegCall(rexF64NegCall(rexF64NegCall(x))))` -> wire `0x4C` /
`0x4C` / `0x4C` / `0x4C` -> INV-4 `eaAgree` -> closed-template renderer -> real
Lean kernel acceptance of the honest postcondition is pinned by tests, with
kernel refusal of `result == x`, `!is_finite(x) || result == neg(x)`,
`!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`,
`!is_finite(x) || result == abs(abs(x))`, the unguarded branch claim, the wrong
guard and the over-strong claim, and acceptance of the equivalent guarded forms
`!is_finite(x) || result == neg(neg(x))` and `!is_finite(x) || result == x`.
Honest limits: the chain shape is admitted only where each inner collapsed Call
binds a fresh non-return f64 place consumed by the next admitted Call, never
arithmetic, rounding or a non-f64 operand; the else branch returns the input
token unchanged, so a non-finite input passes through and the sidecar states the
`!is_finite(x) || result == neg(neg(neg(neg(x))))` obligation (the unguarded
form is refused by the real Lean kernel on a non-finite pass-through). The
tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v2.06 the collapsed five-step chain of nested f64 `neg` / `abs` / `neg` /
`abs` / `neg` Calls (issue #984, ninety-seventh capability slice).** No
producer, canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call, and the existing nested expression grammar accepts the
alternating `neg` / `abs` argument types. The new measured subject is
`neg_then_abs_then_neg_then_abs_then_neg_f(x: f64) -> f64` (body `if
x.is_finite() { x.neg().abs().neg().abs().neg() } else { x }`, charon 0.1.281):
the inner `neg` Call binds a fresh non-return f64 local, the first `abs` Call
binds a second fresh non-return f64 local from it, the second `neg` Call binds
a third fresh non-return f64 local, the second `abs` Call binds a fourth fresh
non-return f64 local, and the outer `neg` Call (return-place destination)
consumes the fourth local, so the return place is bound to the existing nested
canonical expression node
`rexF64NegCall(rexF64Abs(rexF64NegCall(rexF64Abs(rexF64NegCall(x)))))` (wire
tags `0x4C`, `0x48`, `0x4C`, `0x48`, `0x4C`, unchanged). Both INV-4 legs lower
the nested tree to the same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64NegCallArm`,
`collapsedF64AbsArm`, `collapsedF64NegCallArm`, `collapsedF64AbsArm` and
`collapsedF64NegCallArm`, and `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`): the result is the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.19 `rustF64AbsExpr` /
`f64AbsExpr` over the v1.63 `rustF64NegCallExpr` / `f64NegCallExpr` over the
v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.63 `rustF64NegCallExpr` /
`f64NegCallExpr`. Measured evidence: the committed fixture
`tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
forty-one functions at that slice) adds the subject
`neg_then_abs_then_neg_then_abs_then_neg_f`;
the sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == neg(abs(neg(abs(neg(x)))))`
(one hundred and forty specs at that slice), and the producer -> canonical nested
`rexF64NegCall(rexF64Abs(rexF64NegCall(rexF64Abs(rexF64NegCall(x)))))` -> wire
`0x4C` / `0x48` / `0x4C` / `0x48` / `0x4C` -> INV-4 `eaAgree` -> closed-template
renderer -> real Lean kernel acceptance of the honest postcondition is pinned by
tests, with kernel refusal of `result == x`, `!is_finite(x) || result ==
neg(x)`, `!is_finite(x) || result == abs(x)`, `!is_finite(x) || result ==
abs(neg(x))`, `!is_finite(x) || result == neg(neg(x))`, `!is_finite(x) ||
result == abs(abs(x))`, the unguarded branch claim, the wrong guard and the
over-strong claim, and acceptance of the equivalent guarded forms
`!is_finite(x) || result == neg(abs(x))` and `!is_finite(x) || result ==
neg(abs(neg(x)))`. Honest limits: the chain shape is admitted only where each
inner collapsed Call binds a fresh non-return f64 place consumed by the next
admitted Call, never arithmetic, rounding or a non-f64 operand; the else branch
returns the input token unchanged, so a non-finite input passes through and the
sidecar states the `!is_finite(x) || result == neg(abs(neg(abs(neg(x)))))`
obligation (the unguarded form is refused by the real Lean kernel on a
non-finite pass-through). The tests pinning this slice live in the file
`tests/unit/test_rust_f64_is_finite.nim`.

**v2.07 the collapsed four-step chain of nested f64 `neg` / `abs` / `abs` /
`neg` Calls (issue #984, ninety-eighth capability slice).** No producer,
canonical, wire or Lean source change is needed for this slice: the
v1.72/v1.73/v1.74 collapse evaluator already admits a multi-step chain in which
each inner collapsed Call binds a fresh non-return f64 place consumed by the
next admitted Call, and the existing nested expression grammar accepts the
repeated `abs` on f64. The new measured subject is
`neg_then_abs_then_abs_then_neg_f(x: f64) -> f64` (body `if x.is_finite() {
x.neg().abs().abs().neg() } else { x }`, charon 0.1.281): the inner `neg` Call
binds a fresh non-return f64 local, the first `abs` Call binds a second fresh
non-return f64 local from it, the second `abs` Call binds a third fresh
non-return f64 local, and the outer `neg` Call (return-place destination)
consumes the third local, so the return place is bound to the existing nested
canonical expression node
`rexF64NegCall(rexF64Abs(rexF64Abs(rexF64NegCall(x))))` (wire tags `0x4C`,
`0x48`, `0x48`, `0x4C`, unchanged). Both INV-4 legs lower the nested tree to the
same f64 expression (`exprToIr` in
`src/verification/rust_extraction_agreement.nim` through `collapsedF64NegCallArm`,
`collapsedF64AbsArm`, `collapsedF64AbsArm` and `collapsedF64NegCallArm`, and
`exprToIR` in `proofs/IR/RustReferenceExtractor.lean`): the result is the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr` over the v1.19 `rustF64AbsExpr` /
`f64AbsExpr` over the v1.19 `rustF64AbsExpr` / `f64AbsExpr` over the v1.63
`rustF64NegCallExpr` / `f64NegCallExpr`. Measured evidence: the committed
fixture `tests/fixtures/rust/axiom_f64_probe/` (charon 0.1.281, one hundred and
forty-two functions) adds the subject `neg_then_abs_then_abs_then_neg_f`; the
sidecar `tests/fixtures/rust/axiom_f64_probe/axiom.specs.json` declares the
honest postcondition `!is_finite(x) || result == neg(abs(abs(neg(x))))` (one
hundred and forty-one specs), and the producer -> canonical nested
`rexF64NegCall(rexF64Abs(rexF64Abs(rexF64NegCall(x))))` -> wire `0x4C` / `0x48` /
`0x48` / `0x4C` -> INV-4 `eaAgree` -> closed-template renderer -> real Lean kernel
acceptance of the honest postcondition is pinned by tests, with kernel refusal
of `result == x`, `!is_finite(x) || result == neg(x)`, `!is_finite(x) || result
== abs(x)`, `!is_finite(x) || result == abs(neg(x))`, `!is_finite(x) || result
== neg(neg(x))`, `!is_finite(x) || result == abs(abs(x))`, the unguarded branch
claim, the wrong guard and the over-strong claim, and acceptance of the
equivalent guarded forms `!is_finite(x) || result == neg(abs(x))` and
`!is_finite(x) || result == neg(abs(neg(x)))`. Honest limits: the chain shape is
admitted only where each inner collapsed Call binds a fresh non-return f64
place consumed by the next admitted Call, never arithmetic, rounding or a
non-f64 operand; the else branch returns the input token unchanged, so a
non-finite input passes through and the sidecar states the `!is_finite(x) ||
result == neg(abs(abs(neg(x))))` obligation (the unguarded form is refused by
the real Lean kernel on a non-finite pass-through). The tests pinning this slice
live in the file `tests/unit/test_rust_f64_is_finite.nim`.

**Verification coverage P0-1 (v2.09, issue #984): deterministic generative
f64 coverage harness.** This slice adds NO capability and NO producer,
canonical, wire or Lean source change: it closes the coverage gap for the
already admitted collapsed-tree unary f64 intrinsic grammar with a GENERATED
suite instead of another hand-written chain fixture. This record carries the
ledger ordinal `v2.09` for continuity, but it is a VERIFICATION COVERAGE
record, not a capability slice: the capability version remains v2.07 (no
capability is added), and from this record onward capability slices and
verification coverage records are labeled distinctly in the ledger. The
grammar under test is the
collapsed finite-guarded unary f64 intrinsic tree `if is_finite(x) then E(x)
else x` where `E` is built from the two depth-unbounded unary intrinsics
`abs` (`rexF64Abs`, wire tag `0x48`) and the `Neg` trait-method `neg`
(`rexF64NegCall`, wire tag `0x4C`) for depth 1..3, and from `abs`, `neg`,
`next_up` (`rexF64NextUp`, tag `0x49`) and `next_down` (`rexF64NextDown`,
tag `0x4A`) for depth 1..2. The universe is generated deterministically from
the grammar and de-duplicated by spelling: 14 two-op expressions plus 14 new
four-op expressions = 28 expressions (depth 1: 4, depth 2: 16, depth 3: 8).
`tests/unit/test_rust_f64_is_finite.nim` suite P0-1 pins: (a) the universe is
deterministic and has the generated counts (no hand-enumerated list, no
randomness, no OS entropy); (b) every generated expression validates, round-
trips byte-stably on the wire, and its concrete IR evaluation agrees with an
INDEPENDENT bit-level oracle (sign-bit mask `abs`, sign-bit XOR `neg`,
unsigned bit-step `next_up`/`next_down` with the zero/NaN/infinity rules) on
88 tokens (24 boundary patterns plus 64 seeded 64-bit LCG patterns) -
2,464 expression-token pairs, 0 mismatches; (c) one seeded recursive mutation
per tree node over the four operators (180 mutants) always renders a distinct
obligation in the closed template family; (d) INV-4 `eaAgree` on five
representative generated expressions (`abs(x)`, `neg(x)`, `next_up(x)`,
`abs(neg(x))`, `neg(neg(neg(x)))`); (e) the real Lean kernel accepts the
honest guarded postcondition `!is_finite(x) || result == <E(x)>` for all 28
generated expressions; and (f) the real Lean kernel refuses the wrong
obligations (unconditional claims, wrong operator substitution, wrong guard,
over-strong conjunction). Honest limits: the semantic oracle is an
independent Nim bit-level model, not a Lean proof of the bit-level semantics;
the covered grammar is the unary collapsed intrinsic tree only (no binary
`max`/`min`/`copysign`/`clamp`, no arithmetic, no rounding, no runtime
`int -> f64` cast); the mutation check proves obligation distinctness, not
semantic mutation killing; the existing chain fixtures stay as measured
Charon subjects and are not removed by this slice. This slice directly
answers the architecture review of 2026-12-30: chain combinations are
coverage, not capability, and coverage is now generated, bounded and
deterministic.

**v2.10 serde_json Number f64 contract model (issue #984 AC2).** This slice
states and proves representative `serde_json::Number::from_f64` /
`Number::as_f64` f64 behavior as closed-grammar specs on three measured
fixture subjects (no producer, canonical, wire or Lean source change; all
three shapes were already admitted). `number_from_f64_is_some_f(x: f64) ->
bool { x.is_finite() }` models the `from_f64` acceptance guard (`Some` iff
finite; serde_json v1.0.154 `src/number.rs:183-200`), post
`result == is_finite(x)`; `number_as_f64_float_f(x: f64) -> f64 { x }`
models the `N::Float(n)` branch of `as_f64` (`src/number.rs:162-170`), post
`to_bits(result) == to_bits(x)` (bit-exact, so NaN payloads and signed zero
are preserved; the IEEE-equality form `result == x` is refused by the real
Lean kernel on NaN); and `number_from_f64_then_as_f64_f(x: f64) -> f64 { if
x.is_finite() { x } else { 0.0 } }` models the finite `from_f64` ->
`as_f64` round-trip (the non-finite `None` case is the explicit `0.0`
fallback), post `(is_finite(x) && to_bits(result) == to_bits(x)) ||
(!is_finite(x) && result == 0.0)`. The real Lean kernel accepts all three
honest posts and the positive invariant `is_finite(result)` on the
round-trip subject, and refuses the negative controls (`result ==
true`/`result == false`/`is_finite(x)` on the guard; `result == x`/
`is_finite(result)`/`is_nan(result)` on the bit-identity subject;
`to_bits(result) == to_bits(x)`/`result == x`/`result == 0.0` on the
round-trip subject). INV-4 `eaAgree` and byte-stable wire round-trips hold
on all three. Honest limits: the three subjects are f64-level models of the
serde_json branches, not the `Number` ADT bodies; the real
`serde_json::number::Number::from_f64` and `Number::as_f64` targets return
`Option<Number>` / `Option<f64>` and fail closed at the body (Option/variant
construction and payload projection are outside the closed v1 grammar),
recorded in `experiments/serde-json-number-f64-2026-12-30/ACCEPTANCE.md`
with the signature-stage spec-decode outcomes. Option payload
construction/projection and the integer `as_f64` branches (runtime
`u64 as f64` / `i64 as f64`, roundTiesToEven) remain follow-up work. Tests
in `tests/unit/test_rust_f64_is_finite.nim` suite v2.10.

**v2.11 serde_json acceptance matrix and feature-scoped certification (issue #980).**
This slice is an acceptance record over already-admitted grammar (no grammar,
canonical, wire, certificate or Lean source change; the v0.10.0 release bundle
carries the `irRecCall` walk fix in `validateExprTypes`, `containsU64Lit` and
`collectExprDomainConstraints` that unblocks the structural-recursion fixture
batch). `experiments/serde-json-acceptance-2026-12-30/harness.sh` reads the
declared target set from `matrix.json`, writes one `verification_scope.lock`
batch manifest per run, invokes `ax prove --project <subject>` once per run
(no `--target`) with a fresh state root and certificate vault, and records the
exit code, streams, trajectory, per-target status/reason, certificate files
and `coverage_report.json`. Measured with the official v0.10.0 release bundle
`ax` (binary sha256 `1a0871ca398262abe357dd9e82c7f6627577b8bf99787f60fdee82efd4823da9`; release manifest `binarySha256` match and
`--check-provenance` OK) on serde_json v1.0.154 (commit
`f51fa15a7015c7d02817a46d2db44c899a0016e8`, `Cargo.lock` sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`):
7 feature configurations x 11 targets plus 4 child-issue fixture sets
(f64_probe 6/6, heap_probe 12/12, loop_probe 5/5, generic_probe 3/3) = 11
runs, 103 target executions, 45 verified, 58 unknown, 0 failed, 0
error, 45 certificates. `is_escape`, `Number::is_f64` and `Number::is_u64` verify under
default, alloc, preserve_order, float_roundtrip, raw_value and unbounded_depth;
under arbitrary_precision only `is_escape` verifies and `Number::is_f64` /
`Number::is_u64` fail closed at the body (`Ref` rvalue; exact reasons in the
table below). Feature-scoped identity: every certificate binds `cargoFeatures`
and `featureScopeContract = cargofeatures-v1` (the same `irHash` certificate
file is re-signed per feature configuration). Admitted classes exercised by
the verified targets: bool-expression subset (`is_escape`), enum-tag read
(`Number::is_f64`, `Number::is_u64`), heap-handle `len`/`is_empty` contracts
(heap_probe 12/12), f64 token/predicates and the v2.10 `Number` contract
model (f64_probe 6/6), bounded loops and structural recursion (loop_probe
5/5, including `remaining_depth` as the closed-grammar mirror of C2),
monomorphic generic bodies and trait-impl method tags (generic_probe
3/3), and the batch manifest plus feature-scoped identity.
Declined classes with their exact machine reasons (the producer em dash
recorded as ASCII hyphen):

| Declined class | Measured target(s) | Machine reason (verbatim) |
|---|---|---|
| named lifetime parameter | `Deserializer::end` (C1), `Deserializer::new` (C2), `Deserializer::f64_from_parts` (C4), `Deserializer::parse_any_number` (C8) | `out-of-subset grammar (fail-closed): out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)` |
| `Aggregate` rvalue | `Number::from_f64` | `out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return adt core::option::Option<serde_json::number::Number>); spec 'post' decoded (sort bool, prop); body: out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): rvalue kind 'Aggregate' outside the boolean Switch collapse (Use/BinaryOp/Discriminant/UnaryOp)` |
| `Projection` place and spec grammar refusal | `Number::as_f64` | `out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return adt core::option::Option<f64>); spec 'post' NOT expressible in the closed grammar: spec 'post' references unknown identifier 'as_f64' (neither 'result' nor a declared subject parameter) - fail-closed; body: out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): place kind 'Projection' outside the closed v1 grammar (plain locals only outside the checked-add pattern)` |
| spec grammar refusal and `Ref` rvalue | `error::parse_line_col` (C7) | `out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return adt core::option::Option<(usize, usize)>); spec 'post' NOT expressible in the closed grammar: spec 'post' references unknown identifier 'parse_line_col' (neither 'result' nor a declared subject parameter) - fail-closed; body: out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): rvalue kind 'Ref' outside the boolean Switch collapse (Use/BinaryOp/Discriminant/UnaryOp)` |
| unaddressable trait-impl method | `Serializer::serialize_f64` (C5) | `producer: subject canonical producer failed: function 'serde_json::ser::Serializer::serialize_f64' not found in fun_decls` |
| feature-conditional body divergence (`arbitrary_precision`) | `Number::is_f64` under `arbitrary_precision` | `out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return bool); spec 'post' decoded (sort bool, prop); body: out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): rvalue kind 'Ref' outside the boolean Switch collapse (Use/BinaryOp/Discriminant/UnaryOp)` |
| feature-conditional body divergence (`arbitrary_precision`) | `Number::is_u64` under `arbitrary_precision` | `out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return bool); spec 'post' decoded (sort bool, prop); body: out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): Ref rvalue outside the closed v1.83 heap receiver shape (shared reborrow of one admitted heap handle only): receiver type tag '&serde_json::number::Number' is not an admitted heap handle shared reference` |
| memory/aliasing/content projections and iteration (Map order duality C6) | declared scope-out by the v1.83 heap-handle contract | no certificate; heap handles model `len`/`is_empty` only |
| f64 arithmetic, rounding and runtime integer-to-f64 casts | honest limits (v2.10, v1.8) | no new evidence; Option payload construction and projection remain outside the closed grammar |

C1-C8 dispositions with per-configuration status, machine outcome and evidence
paths are recorded in
`experiments/serde-json-acceptance-2026-12-30/c1_c8_dispositions.json` (C1,
C2, C4, C5, C6, C7 and C8 out-of-scope; C3 certified on the default side and
out-of-scope on the arbitrary_precision side); the acceptance record is
`experiments/serde-json-acceptance-2026-12-30/ACCEPTANCE.md`.

**v2.12 workspace-aware subject root (issue #1731).** This slice closes the
zero-footprint workspace gap recorded by #1292 without widening any body
grammar. `discoverRustWorkspace` walks from the subject root to the nearest
ancestor whose `Cargo.toml` declares a `[workspace]` table and runs
`cargo metadata --no-deps --format-version 1 --manifest-path <root>/Cargo.toml`
(the cargo authority on membership, member directories, package names and
target kinds); a subject with no workspace ancestor keeps the legacy
single-crate path with no cargo probe. `selectRustWorkspacePackage` is a pure
selection over the measured members: a member directory subject selects that
member; a workspace root subject maps each declared `rust_targets[].module`
to the member with the longest matching directory prefix, falling back to the
symbol crate prefix (package names fold `-` to `_`); a multi-package lock
fails closed unless one `--target` disambiguates the requested package; a
selected package without a library target fails closed. The lane then runs
the pinned extraction at the workspace root with `charon cargo --dest-file
<work> -- --target-dir <work> -p <package> --lib` (the package token is
validated by the closed cargo package-name grammar before the pin gate), and
every downstream subject binding uses the workspace root as the effective
subject root: LLBC local paths are workspace-relative (`rustls/src/...`), the
rustc dep-info paths are absolute under the workspace root and normalize to
the same relative form, `Cargo.lock` and `Cargo.toml` are the workspace files,
and the D1 source fingerprint covers the workspace `.rs` set. A
member-relative lock module (`src/conn/mod.rs`) resolves under the selected
member directory while a workspace-relative module (`rustls/src/conn/mod.rs`)
resolves under the workspace root; distinct files at the same relative path
across roots remain an ambiguous binding (fail-closed). `specRef` resolution
also checks `$AXIOM_STATE_DIR/data/<path>` and its bare sidecar name next to
the scope lock, so a clean external subject needs no added spec file. Measured
on the clean rustls checkout (`rustls/rustls@8f38b3d3af9c68af3edef58678f1d9086b597594`,
no subject edits): `ax prove --project /home/wintr/rustls-subject` logs
`workspace subject: root=/home/wintr/rustls-subject package=rustls member=rustls
extraction=-p rustls --lib`, extracts 6263 `fun_decls` (`named=2362
skipped=3901`), and resolves all 17 declared targets; the same run through the
member directory `/home/wintr/rustls-subject/rustls` selects the same package
and target. The unit tests cover the closed package token grammar, LLBC path
normalization, package selection (legacy, member, workspace root, crate-prefix
fallback, multi-package fail-closed, single-target disambiguation, no-lib
fail-closed), member/workspace module resolution and a live cargo-metadata
discovery on a temporary two-member workspace.

**v2.13 zero-parameter / const target rendering family (issue #1731).** The producer already admitted zero-parameter `const` subjects (`fun_decls` entries whose `Structured` body assigns a literal to the return place and returns; the rustls consts extract to a canonical with `params = []` and a single literal assignment), but the renderer refused every zero-parameter subject with `zero-parameter subjects are outside the rendered family v1`. This slice adds the closed zero-parameter template: `def <f> : Int :=` followed by the lowered body line (no `fun` binder exists for a zero-parameter function), a proposition with no `∀` parameter binder, and no `intro` line unless a zero-parameter precondition is present; `result` lowers to the bare def name (the existing `lowerPostconditionToLean` zero-parameter branch). `rustTemplateSkeleton` classifies the zero-parameter def header (a `def ... :=` header without `→`) and its single body line as the new `zeroBody` token, and the allowlist gains the four zero-parameter skeletons (`def;zeroBody;thm;prop;unfold;omega`, `def;zeroBody;thm;prop;omega`, `def;zeroBody;thm;prop;intro;unfold;omega`, `def;zeroBody;thm;prop;intro;omega`); a zero-parameter def with an unexpected extra line stays outside the family. `rustClaimForSignal` admits zero-parameter canonicals so the kernel-accepted claim is derived; a zero-parameter body that mentions the uninterpreted heap symbols is refused fail-closed. Measured on the clean rustls checkout with the real Lean kernel: `DER_SEQUENCE_TAG` (`result == 48`), `DER_BIT_STRING_TAG` (`result == 3`), `ALLOWED_CONSECUTIVE_EMPTY_FRAGMENTS_MAX` (`result == 32`) and `MAX_CONSECUTIVE_HANDSHAKE_MESSAGES` (`result == 32`) each render, pass `canonicalLeanKernelCheck` and issue a certificate; the negative control `DER_SEQUENCE_TAG` with `result == 0` renders the same template and is declined by the kernel (fail-closed, never a certificate). The unit suite in `tests/unit/test_rust_obligation_render.nim` covers the template shape, skeleton membership, proposition round-trip, bounded-claim co-binding, claim derivation and the kernel-guarded positive/negative control.

**v2.21 zero-parameter counterexample path (issue #1764).** A false postcondition on a zero-parameter subject reaches replay-confirmed `DISPROVED`/`failed` instead of `unknown`: `irToSmtScript` and the typed `obligation_smt_lowering` bind `result` to the bare zero-arity `define-fun` identifier (`<name>_impl`, never `(<name>_impl)`), `renderRustReplayHarness` renders a zero-parameter target as the bare path (`funcName`, never `funcName()` which fails `E0618` on a const), and the witness schema accepts a zero-parameter payload with no `input.*` lines only when `witness.call` is exactly `<target symbol>()` (parameterized calls keep the at-least-one-input requirement). The replayed observation confirms the negative certificate for `SIGN_MASK`/`MAX_SCALE`-shaped zero-parameter subjects while the kernel continues to refuse false specs on the proof leg.

**v2.14 named lifetime erasure (issue #1731).** The measured rustls `Reader<'a>` accessors (`rustls::msgs::codec::Reader::left`, `Reader::any_left`) carry a named lifetime parameter `'a`, a second anonymous region and a `regions_outlive` constraint on the function, and the self type is `&Reader<'a>` whose `Adt` generics carry a bound region argument. `requireMonomorphic` now admits `regions` entries with named lifetimes and `regions_outlive` constraints (both erased to the same opaque reference token as anonymous regions), and `adtTypeTag` erases closed lifetime-region shapes (`{"Var": {"Bound": [a, b]}}`, `{"Body": n}`, `"Erased"`, `"Static"`) from the structural tag. Nothing about lifetimes is proved or assumed: references remain opaque Int tokens with no dereference, borrow or aliasing semantics, so the erasure cannot introduce a new claim. Non-region generics (`types`, `const_generics`, `trait_clauses`, `types_outlive`, `trait_type_constraints`) and trait impl blocks with named lifetimes stay refused with their existing named reasons, and an unknown Adt region shape fails closed with `Adt type with non-empty 'regions' outside the closed signature type tag grammar`. Measured on the clean rustls checkout with the built `bin/ax`: `Reader::left` and `Reader::any_left` now pass the signature stage (`signature admitted (1 param[s], return u64)` / `return bool`) and fail closed at the next body reason (`Ref rvalue outside the closed v1.83 heap receiver shape (shared reborrow of one admitted heap handle only): base place 'Projection'`); `tests/unit/test_llbc_to_canonical.nim` covers the named-lifetime admission, the `regions_outlive` erasure, the non-region generic negative controls, the four erasable Adt region shapes and the unknown-region-shape refusal.

**v2.15 measured rustls 17-target census (issue #1731).** Reproducible harness on the clean checkout: generate a scope lock declaring the 17 targets (`13 accessors + 4 consts`) with their workspace-relative modules and per-target `specRef` postconditions, then run `AXIOM_ROOT=<axiom worktree> AXIOM_STATE_DIR=<state> AXIOM_PROVE_VAULT_DIR=<vault> bin/ax prove --project <rustls checkout>`; the lane selects `package=rustls member=rustls` through `-p rustls --lib` (v2.12) and writes per-target status/reason into `<state>/logs/ax_prove_trajectory.jsonl` (`skReport`) and `<state>/logs/ax_proof_state.json`. Measured result on the clean checkout: `coverage: total=6263 addressable=17 guardAttempted=0 verified=4 unknown=13 error=0`; `addressability: named=2362 skipped=3901 (no-name-path=325, non-ident-element=541, impl-not-penultimate=1562, impl-owner-unaddressable=1450, impl-owner-malformed=23)`. The four `const` targets are kernel-verified and issued (v2.13); `ALLOWED_CONSECUTIVE_EMPTY_FRAGMENTS_MAX` and `MAX_CONSECUTIVE_HANDSHAKE_MESSAGES` share one `irHash` because their canonical bodies are the same literal `32` (the vault projection file is keyed by `irHash`). The 13 accessors stay fail-closed with the exact machine reasons recorded in the v2.15 row: five body projection places, three shared-ref receiver content projections, one array field projection, two named-lifetime signatures that now pass the signature stage and stop at the shared-ref receiver body shape (v2.14), one unit-return / aggregate target, and one `Cast` in the boolean switch collapse. No `unknown` target is promoted to verified: every refusal is a named fail-closed reason and the negative control (`DER_SEQUENCE_TAG` with `result == 0`) is declined by the kernel with no certificate.

**v2.16 widening unsigned cast in the boolean Switch collapse (issue #1731).** The measured rustls `rustls::server::tls13::client_hello::max_early_data_size(configured: u32) -> usize` is `if configured != 0 { configured as usize } else { 16384 }`; the LLBC body is a boolean Switch on `configured != 0` whose then-block assigns the constant `16384` and whose fallthrough continuation assigns `UnaryOp Cast` (`{"Cast": {"Scalar": [{"Integer": {"Unsigned": "U32"}}, {"Integer": {"Unsigned": "Usize"}}]}}`) of the parameter. `collapseRvalueToExpr` now decodes that `Cast` shape: both scalar types must decode through the closed scalar set to unsigned integers (`u8`/`u32`/`u64`/`usize`), the destination width must be >= the source width, and the operand must be a typed `Copy`/`Move` place whose decoded type matches the cast source type; the cast expression is then erased to the operand expression. Because every unsigned width is represented as `Int` in the closed domain, widening is the identity on the value and no new canonical rvalue, IR node or Lean leg is introduced. Narrowing casts fail closed with `UnaryOp Cast <src> -> <dst> outside the boolean Switch collapse (widening unsigned integer casts only)`, signed/bool/float casts fail through the closed scalar set, and an operand type that does not match the cast source type fails closed with `operand type does not match the cast source type`. Measured on the clean rustls checkout with the built `bin/ax`: `max_early_data_size` renders the closed straight-line template `def max_early_data_size : Int → Int := fun configured => (if ¬ (configured = 0) then configured else 16384)`, the proposition `∀ (configured : Int), ((0 ≤ configured) ∧ (configured < 4294967296)) → (((max_early_data_size configured) = configured) ∨ ((max_early_data_size configured) = 16384))`, and is kernel-verified and issued (cert `6adb3de20c7ab33b1f80cf6d7e56cbb5dddd770c6f18bfc6004dcb3b431a86bb`); with that declared postcondition the clean 17-target census is `verified=5 unknown=12 error=0`. `tests/unit/test_llbc_to_canonical.nim` covers the widening identity, the narrowing refusal and the operand-type mismatch refusal; the remaining 12 accessors stay fail-closed with the v2.15 class reasons (projection places, shared-ref receiver content projections, the array field projection, the two named-lifetime signatures that now stop at the shared-ref receiver body shape, the unit-return / aggregate target).

**v2.17 scalar comparison BinaryOps in straight-line bodies (issue #1735).** The producer (`decodeBinaryOpAssign` in `src/verification/llbc_to_canonical.nim`) now admits the straight-line comparison forms `Eq`/`Ne`/`Lt`/`Le`/`Gt`/`Ge` on two same-sort/same-width closed unsigned integer operands (`u8`/`u32`/`u64`/`usize`) and `Eq`/`Ne` on two `bool` operands, with a bool-typed destination; `Ne` is recorded as `rboNe` and lowers to `irNot(boEq(l, r))`. The operand sort/width admission is shared by the producer and the extraction agreement (`comparisonSortAdmission` / `scalarComparisonSortError`), and the f64 IEEE-754 predicate path (v1.12/v1.17/v1.32) and opaque-handle same-sort `Eq` stay unchanged. Both INV-4 legs agree byte-equal: `rust_extraction_agreement.rvalueExpr` lowers same-sort integer ordering to `irBinOp(boLt/boLe/boGt/boGe, l, r)` and `Ne` to `irNot(boEq)`, and `proofs/IR/RustReferenceExtractor.lean` mirrors the same rules (`sameScalarRType` / `scalarIntCmp`, `binOpNum` appends `le=10, gt=11, ge=12`); `obligation_smt_lowering.smtTermFor` lowers `boLe`/`boGt` to `bvsle`/`bvsgt`. Bool ordering, mixed sorts, mixed widths and non-bool destinations fail closed with the named reason `scalar comparison form '<Form>' is not admitted: ...`; any non-comparison form keeps `BinaryOp form '<Form>' outside the closed v1 grammar (AddChecked and comparison forms Eq/Ne/Lt/Le/Gt/Ge only)`. Measured evidence: the synthetic `EqFixture` suite in `tests/unit/test_llbc_to_canonical.nim` covers u8/u32/u64/usize x six forms, bool Eq/Ne, and mixed-width/mixed-sort/non-bool-destination negative controls; `tests/unit/test_rust_f64_is_finite.nim` adds the scalar canonical/IR differential suite and real Lean kernel positive/negative checks for `<=`, `>`, `>=`, `!=` over u8/u32/u64/usize.
**v2.18 user/associated scalar const operands (issue #1736).** A `Copy` of a `Global` `NamedConst` in a body now resolves by its declared type: closed scalar integers (`u8`/`u32`/`u64`/`usize`) and `bool` resolve through the measured charon 0.1.281 `global_decls` shape to the typed literal operand (`ropConstant`) when the initializer function body is the closed shape (a `Const` literal, a const alias to another closed scalar const, or a lossless unsigned widening cast of a closed scalar const; alias chain depth is bounded at 8). Module const name paths (`[Ident..., Ident]`) and inherent-associated const paths (`[Ident..., Impl{Ty InherentImplBlock}, Ident]`) are admitted; `Static` globals, computed initializers (e.g. arithmetic), narrowing/signed casts, type mismatches and malformed paths fail closed with named reasons prefixed `integer/bool constant operand outside the closed scalar-const grammar: ...`. The existing f64 named-constant resolution (`core::f64::<impl f64>::<NAME>` / `core::f64::consts::<NAME>`) and its v1.24/v1.29 diagnostics are unchanged; an integer/bool const is no longer reported as an f64 constant. Measured evidence: the committed fixture `tests/fixtures/rust/axiom_const_probe/` (charon 0.1.281) covers module literal consts (u8/u32/u64/usize/bool), an inherent-associated const (`Self::MAX_SCALE`), a const alias and a widening cast chain, with negative controls for `static`, computed const, narrowing cast, type mismatch, malformed path and alias depth; `tests/unit/test_llbc_to_canonical.nim` pins the producer results and fail-closed reasons.
**v2.19 measured rust-decimal 20-target census (issue #1737).** Measurement harness on the clean upstream checkout: `git clone paupino/rust-decimal@e50f9eada3f43994a829b44b6ab81aa2db5c2f57` into a scratch tree (no edits; the upstream tree ignores `Cargo.lock` and ships no `axiom.specs.json`), a fresh `AXIOM_STATE_DIR` seeded with `data/verification_scope.lock` (20 `rust_targets` with `signatureHash`/`conditions`/`specRef`) and `data/axiom.specs.json` (20 sidecar posts), and `bin/ax prove --project <clean checkout> --fresh`. The scope lock's `rust_decimal::decimal::flags` entry carries the recomputed digest `a2d74aa0856fdae5c0fede5bff0e37c356657ae158cd432790f4898c715c9eea` of the free-function line `pub(crate) const fn flags(neg: bool, scale: u32) -> u32`; the older scratch lock bytes carried the `&self` method digest for the same symbol, which the v2.x structured resolver (issue #1733) now rejects as a mismatch (fail-closed) instead of binding the wrong declaration. The checkout was run without any subject edit; `git status --porcelain --ignored` after the run lists only the prepopulated ignored `!! Cargo.lock` (the local crates.io lock the earlier Action state placed, sha256 `1f4ac5a18439b382adc0f08065e73322867ed43cf2b523f75bf3d8a0faeed1c0`) and no tracked or untracked source change. Measured result: `coverage: total=1086 addressable=20 guardAttempted=0 verified=2 unknown=18 error=0`, `addressability: named=373 skipped=713 (no-name-path=338, non-ident-element=8, impl-not-penultimate=49, impl-owner-unaddressable=318)`, `done: verified=2/20 failed=0 unknown=18 error=0`, exit `1`, canonical state `runOutcome.verdict=INCONCLUSIVE`, `gateVerdict=FAIL` with no `failed` (disproved) row. The two verified targets are the zero-parameter consts `rust_decimal::constants::MAX_SCALE` (irHash/cert `ca6fedd20a9613c5345386559db4aabe7e25fef50263906069f8d80d550a61cd`) and `rust_decimal::constants::SIGN_MASK` (irHash/cert `9e29bc23381b31a755a29e07290983760e59d01fa3b0249fffb63825fd2df144`), both kernel-verified through the v2.13 const target family. Each of the 18 refused targets carries a named fail-closed reason (recorded in the v2.19 row) and no certificate. Relative to the official `v0.10.1` census the individual fixes moved the blockers without promoting any unproven target: `overflow_64` no longer stops at `BinaryOp form 'Ge' outside the closed v1 grammar (f64 ordering ...): operand type is not f64` — the v2.17 scalar `Ge` comparison is admitted and the body now stops at the computed `WILL_OVERFLOW_U64` const initializer (`integer/bool constant operand outside the closed scalar-const grammar: const initializer outside the closed grammar (literal, const alias, or widening integer cast only)`); `flags` no longer stops at `named f64 constant operand outside the closed v1.24 grammar` — the v2.18 scalar const operand resolution admits `SCALE_SHIFT`/`SIGN_SHIFT` and the body now stops at `Assert outside the checked-add pattern (the closed v1 grammar has no standalone assert)`; `shl1_internal` (`bits: &mut [u8]`) and `write_digit_pair` (`buffer: &mut [u8]`) no longer stop at `unresolved interned type id 90/35` — they carry the named `type shape 'Slice' outside the closed signature type tag grammar`. Remaining honest limits: no 128-bit or signed scalar sort, no `Call` statement, no standalone `Assert`, no `Projection` place, no `Array` return type, no `Ref` rvalue, no const generics, and `ops::wide` is `maths`-feature-gated so it is not extracted from the default build (a separate feature extraction, not a defect). The lock-less negative control (a fresh clone of the same tree, no `Cargo.lock`) is refused before extraction with exit `3` and `rust lane preflight (fail-closed): subject input contract: Cargo.lock absent — v1 requires a Cargo crate (fail-closed)`, and the subject tree stays untouched (`Cargo.lock` absent afterwards).

**v2.20 typed read-only field projection over a shared reference (issue #1731).** The slice replaces the former uninterpreted read-token sketch with a typed field identity derived from the LLBC type tables. The producer (`decodeFieldReadPlace` / `decodeFieldProjection` / `decodeFieldReceiver` / `decodeFieldOwnerStruct` in `src/verification/llbc_to_canonical.nim`) admits exactly the measured shape `Assign d <- Use(Copy Projection(Projection(Local self, Deref), Field [null, k]))`: the outer place is one `Field [null, k]` projection over `Projection(Local self, Deref)`; `self` must be a named local whose declared type resolves to `Ref Shared <Adt>`; the referent `Adt` must resolve through `type_decls` to a monomorphic named `Struct` with every field `is_positional: false`; the field index `k` must satisfy `0 <= k <= 63` and be within the struct field count; the field's LLBC `name` and declared type give the field identifier and the closed scalar result sort (`u8`/`u32`/`u64`/`bool`), and the place's own type annotation must equal that field type. The canonical rvalue is `rrvFieldRead(fieldReadOperand, fieldReadOwner, fieldReadName, fieldReadIndex, fieldReadRetType)` (`src/core/trusted/rust_canonical.nim`), additive on wire version 3 as tag `0x54` (payload operand + str owner + str field identifier + uint64 field index + type; `src/verification/rust_ast_wire.nim`). The domain SSOT owns the selector-key spelling `fieldSel|<owner>|<field>` (`rustFieldSelectorKey`) and the closed grammars `rustFieldSelectorOwnerSupported` (at least two `::`-separated ASCII identifier segments, length <= 256), `rustFieldSelectorFieldSupported` (ASCII identifier, length <= 64) and `rustFieldSelectorKeySupported`. Both INV-4 legs lower the read to the typed selector application `fieldSel|<owner>|<field>(receiver)` and check the receiver type tag against the declared owner path independently (`fieldReadRvalueArm` in `src/verification/rust_extraction_agreement.nim`; the `0x54` decoder and `.fieldRead` arm in `proofs/IR/RustReferenceExtractor.lean`), and the differential test proves `eaAgree` with byte-equal digests for the `u64` and `bool` field shapes. The closed spec grammar (`src/cli/rust_lane_cli.nim`) gains `field(<param-ident>, <field-ident>)`: the first argument must be a declared parameter whose sort is a shared reference `&Owner` (`&mut` and value parameters fail closed), the second a bare field identifier; the term lowers through `rustFieldSelectorKey` to the same IR call. A bool `result` compared with a field selector embeds the bool as its 0/1 value, exactly as the body derivation embeds bools. The renderer (`src/verification/rust_obligation_render.nim`) collects the distinct selector keys in first-occurrence order over the body then the spec and binds each as an independent `(fieldSel_<mangled owner>_<field> : Int -> Int)` parameter of the def and of the theorem; the binder name is derived from the typed identity (`fieldSel_rustls__msgs__deframer__Deframer_processed` for the measured rustls target) and only a mangling collision adds a `_<i>` suffix. `lowerIRExprToLean` / `lowerPostconditionToLean` in `src/verification/obligation/canonical_verification.nim` admit exactly the closed `fieldSel_<ident>` one-argument call shape; the compositional/loop/guard families refuse field-selector symbols. The four straight-line skeleton hashes, the template allowlist and the family count are unchanged. Measured on the clean `rustls/rustls@8f38b3d` checkout with the built `bin/ax prove --project <checkout> --target rustls::msgs::deframer::Deframer::processed`: the body canonicalizes to `rrvFieldRead(self, rustls::msgs::deframer::Deframer, processed, 3, usize)` (LLBC `type_decls[154]` field 3 `processed`), renders `def processed : (Int -> Int) -> Int -> Int := fun fieldSel_rustls__msgs__deframer__Deframer_processed self => (fieldSel_rustls__msgs__deframer__Deframer_processed self)` with the proposition `forall (fieldSel_rustls__msgs__deframer__Deframer_processed : Int -> Int) (self : Int), ((0 <= self) and (self <= u64-max)) -> ((processed fieldSel_rustls__msgs__deframer__Deframer_processed self) = (fieldSel_rustls__msgs__deframer__Deframer_processed self))`, passes `canonicalLeanKernelCheck` and issues the certificate `...3d702faf5` against the declared postcondition `result == field(self, processed)`; the negative control with the old constant postcondition `result == 0` renders the same template and is declined by the real Lean kernel (`omega could not prove the goal`, `unknown`, no certificate). Honest limits: the field read is an uninterpreted function of the receiver handle token in a record model - no address, aliasing, mutation, borrow or `UnsafeCell` semantics is modeled; the proof content is that the body reads the declared field identity of the declared owner type and that distinct fields are distinct functions; the slice admits single-step named struct fields only. Named fail-closed refusals: `&mut` receiver (`receiver type is a mutable reference &mut`), nested field chain / `Index` / other projection (`base projection ... (Deref only)`), variant downcast (`variant downcast Field`), field index over 63 (`over the closed cap 63`), generic owner (`generic Adt owner`), positional/tuple field (`positional or unnamed struct field`), enum owner (`plain structs only`), index outside the field count, result type mismatch, non-scalar field sort, field write (projection destination place), malformed selector keys and a receiver tag that is not `&<owner>`. Measured 17-target census on the clean checkout with the declared posts (`max_early_data_size`: `result == configured || result == 16384`; `Deframer::processed`: `result == field(self, processed)`; the other 15 targets keep their default posts): coverage `total=6263 addressable=17 guardAttempted=0 verified=6 unknown=11 error=0`, `done` per target with `failed=0` and `error=0` (the run is sequential per target over one fresh state directory because one single-invocation run over all 17 targets exceeded the shared 16GB VM and was OOM-killed; the per-target statuses and certificate paths are the same lane output). Verified (6): `rustls::x509::DER_SEQUENCE_TAG` (`...051956dee`), `rustls::x509::DER_BIT_STRING_TAG` (`...3b1fa7807`), `rustls::conn::receive::ALLOWED_CONSECUTIVE_EMPTY_FRAGMENTS_MAX` and `rustls::conn::receive::TrafficTemperCounters::MAX_CONSECUTIVE_HANDSHAKE_MESSAGES` (one shared canonical body, `...6f1929516`), `rustls::server::tls13::client_hello::max_early_data_size` (`...b431a86bb`), and `rustls::msgs::deframer::Deframer::processed` (`...3d702faf5`). Unknown (11): `DecryptionState::read_seq`, `DecryptionState::has_decrypted` and `IoState::peer_has_closed` now canonicalize to typed field reads (`fieldSel_rustls__conn__receive__DecryptionState_read_seq` / `_has_decrypted` / `fieldSel_rustls__conn__IoState_peer_has_closed`) and fail closed at the real Lean kernel because their default posts (`result == 0` / `result == false`) do not hold for an uninterpreted field selector (`spec declined by kernel; counterexample unconfirmed`, no certificate); `CommonState::is_handshaking`, `Deframer::is_active`, `RootCertStore::len`, `RootCertStore::is_empty`, `FragmentSpan::is_complete`, `Reader::left`, `Reader::any_left` and `TrafficTemperCounters::received_app_data` keep their v2.15 name-refused body shapes. The unit suites `tests/unit/test_llbc_to_canonical.nim` (canonical, wire round-trip, Nim-leg IR, spec term parse, negative-control matrix, INV-4 differential) and `tests/unit/test_rust_obligation_render.nim` (binder text, two independent field binders, skeleton membership, real Lean kernel positive and wrong-field / constant negatives) cover the slice.

**v2.21 Cargo metadata authority, lock consistency proof and zero-footprint subject guard (issue #1737).** The Rust lane now treats cargo as the sole authority on workspace membership, targets and lock consistency, and proves that the subject tree is untouched by the run. `discoverRustWorkspace` keeps the minimal `[workspace]` manifest locator pre-step and otherwise runs `cargo metadata --no-deps --format-version 1 --locked --offline --manifest-path <root>/Cargo.toml`: `--locked --offline` forbid lock writes and network access, `--no-deps` stays output-neutral (measured: cargo exits 0 with `"resolve": null` even for a lock-less, stale or corrupt lock and creates no Cargo.lock), and `parseRustCargoMetadataJson` takes the last JSON object line so warnings on the merged stream cannot be mistaken for the document. `validateRustCargoMetadata` is a pure fail-closed validator: it requires the `resolve` key to be present and JSON null, a non-empty `workspace_root` equal to the discovered root, a duplicate-free non-empty `workspace_members` array, a `workspace_default_members` array that is a duplicate-free subset of the members (decoded to member package names and recorded for diagnostics only; package selection stays driven by the declared `rust_targets`, so default-members can never widen acceptance), and `packages` whose entries are exactly the workspace members with unique package id, name and manifest_path, workspace-relative member directories, and valid target-kind arrays used for lib-target detection. Every deviation has a named reason and no partial membership is accepted; `workspace_root`, `manifest_path` and `target_directory` remain runtime-only coordinates and never enter an identity sidecar. Cargo.lock consistency is checked at preflight by `verifyRustCargoLockConsistent` through `cargo update --workspace --locked --offline --manifest-path <root>/Cargo.toml`: exit 0 means the lock matches the manifests; the measured lock-write refusal diagnostics fail closed with the named `Cargo.lock is stale or out of sync with Cargo.toml` reason; timeout/unspawnable cargo, a lock format newer than the cargo in use (`-Znext-lockfile-bump`), malformed Cargo.toml/Cargo.lock and an offline-unavailable registry cache each have their own named fail-closed reason. Lock and manifest sha256 are compared before and after the probe and any change (or created/removed file) fails closed as a zero-footprint violation. No hand-parsed Cargo.lock version/dependency grammar remains at the authority boundary; the raw Cargo.lock and Cargo.toml sha256 identity digests are unchanged. Cargo executable absence stays advisory as documented in the productization contract (the lane's own extraction gate yields unknown-only exit 1 and no certificate can be issued without cargo); when cargo is present, a stale lock is refused before extraction with INVALID_INPUT exit 3 and a named reason. The zero-footprint guard (`captureRustSubjectFootprint` / `rustFootprintDriftReason`) snapshots Cargo.lock presence plus content sha256, Cargo.toml content sha256 and the full subject tree status (git worktree: `git status --porcelain --untracked-files=all --ignored -- .` plus `git diff HEAD --no-color --no-renames --no-ext-diff -- .`; non-git root: deterministic walkDirRec content digest excluding top-level `.git`/`target`/`.axiom`) before preflight, after preflight, after extraction and after the sweep. Any drift fails closed with INVALID_INPUT exit 3 and the named `subject tree changed during verification (zero-footprint violation, fail-closed)` reason, no report is produced and zero new certificates remain: a pre-issuance guard refuses issuance after drift and a post-sweep drift rolls the vault back to its pre-sweep snapshot. Pre-existing tree noise sits on both sides of the relative comparison. Evidence: `tests/unit/test_rust_input_contract.nim` covers metadata JSON extraction, the pure validator positive and negative matrix (resolve missing/non-null, default-members missing/malformed/duplicate/non-subset, root mismatch, duplicate package id/name/manifest_path, package/member mismatch, target shape), command flag authority, the lock-probe classifier, footprint drift reason, live walk and git footprint drift, clean/stale/lock-less lock consistency and preflight with lock bytes unchanged, and live workspace discovery with default-members (including no Cargo.lock creation); `tests/gateway/rust_lane_cli_acceptance_test.nim` covers a clean locked subject reaching extraction, a stale-lock subject refused at exit 3 before any extraction side effect with unchanged lock bytes, a fake charon mutating Cargo.lock after preflight (exit 3 zero-footprint, no report, zero certificates) and a fake charon creating an untracked file (same refusal). Honest limits: an external dependency whose index/crate is absent from the local cargo cache fails offline with a named unverifiable refusal (never a silent pass); cargo >= 1.71 is required for `workspace_default_members`; a lock format newer than the cargo in use fails closed; with cargo absent from PATH the lock consistency probe is skipped per the advisory contract and `charon cargo --locked` owns the fail-closed exit 1 at extraction.
**v2.23 typed field-read correction (issue #1731).** The v2.20 canonical tuple `rrvFieldRead(fieldReadOperand, fieldReadOwner, fieldReadName, fieldReadIndex, fieldReadRetType)` stored only strings plus an index, so the typed identity was not carried as a structured LLBC-derived object and the spec grammar admitted any `field(param, field)` spelling without checking the body. The correction introduces `RustFieldReadIdentity` (`src/core/trusted/rust_canonical.nim`) with `ownerType` (rtyAdt), `receiverType` (shared rtyRef), `ownerAdtId` (LLBC `type_decls` index, bounded by `rustFieldSelectorMaxOwnerDeclId`, with the Q11 pin `def_id == index` re-checked by the producer), `fieldName`, `fieldPath` (single-step layout path, `rustFieldSelectorMaxFieldPathDepth = 1`, index 0..63) and `fieldType` (declared LLBC field sort decoded from `type_decls`). `validateRustCanonical` re-checks every identity component, the exact equality of `fieldReadRetType` with `fieldType`, and that the receiver operand names a declared parameter whose declared type is a shared reference with tag `receiverType.typeTag`. The producer (`decodeFieldReadPlace`/`decodeFieldReceiver`/`decodeFieldOwnerStruct` in `src/verification/llbc_to_canonical.nim`) derives the identity only from the LLBC `Adt` payload and `type_decls` entry (never from source text), and refuses owner tag mismatch, missing field type or result sort mismatch with named reasons. The wire encoding is additive: the new tag `0x55` (`rwFieldReadStructured` in `src/verification/rust_ast_wire.nim`, decoder arm in `proofs/IR/RustReferenceExtractor.lean`) carries operand + ownerType + receiverType + ownerAdtId + fieldName + pathLen + path steps + fieldType + retType; the legacy tag `0x54` stays a reserved constant but is neither emitted nor accepted. Both INV-4 legs (`fieldReadRvalueArm` in `src/verification/rust_extraction_agreement.nim` and the Lean `.fieldRead` arm) independently re-check the full structured identity and the receiver place tag, and the differential test proves `eaAgree` with byte-equal digests for the u64 and bool shapes. In the closed spec grammar (`src/cli/rust_lane_cli.nim`) `parseClosedSpecPost` takes an admitted-body-read list (`specAdmittedFieldReads`, default empty = fail-closed) and admits the dotted selectors `self.<field>` and `self.<a>.<b>` (at most two segments): the term lowers to the same `fieldSel|<owner>|<field>(receiver)` application with the matched declared field sort (`self.processed` is a u64 term for the measured target, a bool term for a bool field) only when it matches one admitted identity; no admitted identity, a wrong field name, a receiver environment tag mismatch, a `&mut` or value receiver, a non-parameter receiver, a two-segment nested path (closed grammar, rejected against the single-step body-read cap), an out-of-cap path or conflicting admitted identities fail at parse time with named reasons. The lane threads the admitted reads at every canonical-aware parse site (target post, loop contract, callee contract). Measured on the clean `rustls/rustls@8f38b3d` checkout with the rebuilt `bin/ax` (sha256 `42c50aee...`): `AXIOM_STATE_DIR=/tmp/i1731-v21c-state AXIOM_PROVE_VAULT_DIR=/tmp/i1731-v21c-vault bin/ax prove --project /home/wintr/rustls-subject --target rustls::msgs::deframer::Deframer::processed` with post `result == self.processed` is verified (`verified=1/1 failed=0 unknown=0 error=0`, exit 0) and writes a fresh certificate `/tmp/i1731-v21c-vault/<irHash ...d702faf5>.json` (sha256 `29364fa3...`), kernel-accepted proposition `for all (fieldSel_... : Int -> Int) (self : Int), ((0 <= self) and (self <= u64-max)) -> ((processed fieldSel_... self) = (fieldSel_... self))`; the subject checkout stays clean before and after (`git status --porcelain` empty). Negative controls on the same clean checkout: `result == self.head` and `result == self.read_seq` fail closed at spec decode with the named reason `spec post field selector self.<field> does not match any admitted body-read identity ...` (status `error`, exit 1, no certificate); `result == 0` renders the same template and is declined by the real Lean kernel (`omega could not prove the goal`, status `unknown`, exit 1, no certificate). Structural negatives pinned in the unit suites: `&mut` receiver, field write (projection destination), `Index` and other projections, nested field chain, variant downcast `Field [Some(v), k]`, enum/positional/generic owner, type mismatch, index over 63, depth two path, wrong owner tag, conflicting admitted identities. The kernel/INV-4 unit suites (`tests/unit/test_llbc_to_canonical.nim`, `tests/unit/test_rust_obligation_render.nim`) now fail loudly (`check lakePresent`, `check leanProjectBuilt`, `check leanExtractorBuilt`) instead of skipping when the Lean toolchain is missing, and pass with 129 and 25 OK assertions respectively under the pinned elan toolchain. Honest scope: as noted in the v2.20 row, the proof content is definitional for a pure getter in the record model - the extracted body is exactly the declared typed field selector of the declared owner/field identity, distinct fields are distinct uninterpreted functions, and the wrong-field and constant specs do not verify; it does not prove memory, aliasing, mutation, borrow or `UnsafeCell` semantics, and a tautological identity theorem must not be presented as a substantive computation proof.

**v2.24 fixed-array parameter type admission (issue #1784).** The slice admits the measured charon 0.1.281 `TyKind::Array(elem, len, sized)` payload at the signature gate as the new canonical kind `rtyArray` (`src/core/trusted/rust_canonical.nim`): a three-element LLBC payload `[elemTy, constLen, sizedTrait]` decodes when elemTy resolves through the type intern space to one closed scalar (`u8`/`u32`/`u64`/`bool`), constLen resolves through the constant_expr intern space (including inner `Constant` definitions collected from `layout`, never outer `size_expr` ids) to an integer literal of a closed unsigned type (`u32`/`u64`/`usize`) with an exact value in `1..rustArrayMaxLen` (1024), and sizedTrait is `null` or an exact two-key `{kind, trait_decl_ref}` trait ref resolving through the new traitRefs intern space to the builtin `Sized` trait (`BuiltinOrAuto` `builtin_data == "Sized"`). The `core::marker::Sized` and `core::marker::MetaSized` declaration paths and `item_meta.has_errors == false` are required. Binder regions and non-element generics must be empty, `generics.types` must contain exactly the validated element type, and the parent vtable must be null or the measured `{id, generics}` shape with the same element type. The structural identity is the typeTag spelling `[<elem>;<count>]`, owned by the domain SSOT (`rustArrayTypeTag`, `rustArrayTagParse`, `rustArrayTagSupported`, `rustArrayMaxLen` in `src/core/trusted/rust_canonical.nim`); the producer never re-spells the grammar. The wire is additive on wire version 3 as type kind code `5` (`rwcTypeArray` in `src/verification/rust_ast_wire.nim`): the standard width/signedness triple plus the str typeTag, byte-identical in shape to the rtyRef/rtyAdt kind payloads, and the Lean reference extractor reads it with its own independent grammar (`RType.arrayT` + `arrayTagSupported` in `proofs/IR/RustReferenceExtractor.lean`). An array-typed parameter is an OPAQUE width-64 token exactly like the rtyRef/rtyAdt/rtyFloat handle kinds: the straight-line renderer and both INV-4 legs give it the full width-64 range precondition `0 <= p <= 2^64-1` for signature-only canonicals. Loop/recursion and guard families refuse array parameters, and no array body use, equality, `ite`, or call is admitted. Honest limits: NO element semantics exist in this slice - no `Index` place projection, no array local or return type, no array aggregate, no dereference, no aliasing or mutation; arrays nested as `Ref` referents or ADT type arguments stay fail-closed in the type-tag grammar (`decodeTypeTagPayload` admits Scalar/Adt/Ref only), and every other element kind (f64, signed integers, ADT, Ref, nested Array), a non-integer or out-of-range length constant, a non-Sized trait bound and a malformed payload fail closed with named reasons including `array element type outside the closed v2.24 set` for decoded non-scalar elements, `array length ... outside the closed v2.24 cap 1..1024`, `builtin trait 'Copy' outside the closed v2.24 set (Sized only)`, and `array type payload ... (expected [elem, len, sized])`. Malformed intern ids and unresolved local declarations, including nested reference referents, are refused before admission. The closed body pre-pass rejects unknown statement-wrapper and PlaceMention payload keys; both main and parent TraitRef `kind` objects must have exactly one tag. In an array context, local declarations and typed `Local` place annotations are checked against the signature/return types; `StorageLive`/`StorageDead` direct indices on array locals are refused as well. Canonical validation also refuses array parameter operands, storage/destination uses, and loop state names that would shadow a parameter, return place, or earlier binding. The independent Lean wire reader rejects duplicate parameter names and a parameter/return-place name collision. Body element reads (the unrolled constant-index `bytes[k]` shape with its `BoundsCheck` assert) land in the element-reads slice of issue #1784. Tests: `tests/unit/test_llbc_to_canonical.nim` pins the `[u8; 16]` fixture with deduplicated layout `constant_expr` and two-key TraitRef definitions, the wire round-trip, the SSOT tag grammar matrix, malformed-tag and malformed-payload refusals, the INV-4 differential (`eaAgree`) on both legs, and negative controls for f64 element, length 0, length 1025, non-integer length, non-Sized trait, nested array element, array return, array body use, storage indices, non-parameter array locals, place type mismatches, malformed and negative ids, trait declaration identity/path/errors, parent trait kind and vtable shape, binder regions and element generics, unresolved locals, collapse sibling keys, loop shadowing and array operand use.

**Spec relational operators (issue #977).** The closed spec-post grammar now
also admits unary boolean negation `!`, equality complement `!=`, and the
integer ordering forms `<=`, `>=`, and `>`. `!` applies to a bool value or
proposition and lowers to `uoNot` (bool values are first promoted by the same
`e == 1` rule as `&&`/`||`); `!=` is the `irNot` of the admitted `==` on the
same sort-compatible pairs (int, bool, same-tag opaque handles, and the f64
bit-pattern token, whose equality is IEEE-754 since v1.12); `<=`, `>=`, and
`>` lower to `boLe`/`boGe`/`boGt` on two integer operands and to the IEEE-754
bit-pattern predicates on two f64 operands (v1.15 above). Ordering on bool or
opaque handles, non-bool `!`, mixed-sort equalities and comparisons, and
every construct outside this closed set continue to fail closed at spec
decode. This extends the restricted
relational postcondition vocabulary (e.g. `result >= a && result >= b` and
`!(result == x)`); it does not add cross-function calls or ADT payload
deconstruction. Synthetic tests in `tests/unit/test_llbc_to_canonical.nim`
pin each operator, its rejection controls, and Lean obligation rendering.

**Typed shared references (issue #977).** The v1.7 type algebra admitted `Ref
Mut T` as the opaque `rtyRef` handle `&mut <T>` while every `Ref Shared` was
erased to a plain u64 token; ADR-0078 section 2 named that asymmetry. The
producer (`decodeTypePayload` in `src/verification/llbc_to_canonical.nim`) now
decodes a `Ref` with `Shared` mutability as the typed opaque `rtyRef` handle
tagged `&<T>` when the LLBC referent is present, through the same domain SSOT
`rustRefTypeTag` and the same closed type-tag grammar as the mutable arm: the
referent must be a closed scalar, an ADT, or a nested reference; every other
referent shape (a type variable, a trait type, a raw pointer, a float width
other than F64, a malformed payload) fails closed with a named
`rceUnsupportedGrammar` reason. The anonymous null-referent shared `&self`
shape (the measured Stage 2B enum-tag declaration and the synthetic
`synth_enum_tag` fixture) keeps the legacy u64 token erasure byte-identical,
including its Stage 2B certificates and their `irHash`. Downstream of the type
algebra, the collapsed-tree equality rule (`combineBinaryOp` in
`src/verification/rust_extraction_agreement.nim`, mirrored by `exprToIR` in
`proofs/IR/RustReferenceExtractor.lean`) admits the typed handle (`rtyRef`
irVar) compared against a scalar integer discriminant literal (`rtyInt` irLit),
and two handles of the same kind and tag; every other non-scalar pairing fails
closed. The closed spec grammar (`specEquality` in
`src/cli/rust_lane_cli.nim`) admits the same handle-against-integer-literal
equality only (a literal, never an integer variable). `rust_canonical` keeps
the same `rtyRef` sort, wire kind code 2 and `&<T>` tag spelling (no new wire
tag or kind). Measured on serde_json v1.0.154: `serde_json::number::Number::is_f64`
and its `<impl>` alias now extract the `&serde_json::number::Number` handle,
both INV-4 legs agree byte-equal on the Stage 2B tag predicate (the `irHash`
is unchanged, `10de965fc10678a31e22b765dc27739f50f4b88acf7de649ae512ba531428039`),
the spec post `result == (self == 2)` parses and renders the closed-template
Lean obligation, and the real Lean kernel accepts it; `parse_line_col` still
fails closed at its body `Ref` rvalue (tracked by #983/#985/#986). Honest
limits: token-model claim only; a shared reference handle is the opaque
discriminant token, never an address, and no dereference, payload, aliasing,
mutation or borrow semantics are claimed. Tests in
`tests/unit/test_llbc_to_canonical.nim` pin the typed shared signature, wire
round-trip, spec literal equality and rejection controls, the structural
referent rejections, the legacy null-referent erasure, and the typed enum-tag
canonical through both INV-4 legs.

**v1.93 signature-stage declared-spec decode attempt (issue #977).** The earlier
`parse_line_col` outcome stopped at the body `Ref` rvalue before any spec decode could
run. The v1.93 slice adds one outcome-only record for a DECLARED target whose LLBC
signature preamble is admitted but whose body fails closed with
`rceUnsupportedGrammar`. `LlbcToCanonicalResult` carries the admitted signature
(`sigAdmitted`, `sigParams`, `sigRetType`, populated only after `decodeDeclPreamble`
succeeds and false for every identity, signature-shape, generics, body-form, locals or
signature-type refusal). In `processRustLaneCandidate` (`src/cli/rust_lane_cli.nim`),
when `outcomeOutOfScopeUnknown` holds for a declared target with `sigAdmitted`, the
lane loads the declared `specRef` sidecar entry, runs `signatureStageDecode`
(`parseClosedSpecPost` over the admitted parameter types and return type) and composes
the target reason with `signatureStageReason`: the signature summary, the exact decode
outcome (`decoded (sort bool, prop)` or the decoder's own refusal text) and the
unchanged body rejection. The target status stays `unknown`, the vault stays empty and
the exit code stays 1; no Lean obligation is rendered and no proof is claimed. A
signature-gate refusal keeps the historical reason unchanged. This is an outcome
record for a declared target only, never a general re-admission of body shapes.
Measured on serde_json
v1.0.154 (charon 0.1.281, `serde_json.llbc`): `serde_json::error::parse_line_col`
records `signature-stage spec-decode attempt: signature admitted (1 param[s], return
adt core::option::Option<(usize, usize)>); spec 'post' NOT expressible in the closed
grammar: spec 'post' references unknown identifier 'parse_line_col' (neither 'result'
nor a declared subject parameter) - fail-closed; body: out-of-scope subject grammar -
fail-closed UNKNOWN (not verified, not an internal error): rvalue kind 'Ref' outside
the boolean Switch collapse (Use/BinaryOp/Discriminant/UnaryOp)`. The experiment
record `experiments/serde-json-parse-line-col-2026-12-28/` (scope lock
`inputs/verification_scope.plc.lock` with the `signatureHash` binding
`48c4dc5b...`, `runs/parse_line_col/`, `ACCEPTANCE.md`) keeps the machine outcome
verbatim. Synthetic fixture `tests/fixtures/rust/synth_parse_line_col.synthetic.json`
pins the admitted signature, the body `Ref` refusal, the decoder refusal and
acceptance controls; tests in `tests/unit/test_llbc_to_canonical.nim` (suite `issue
#977 - signature-stage declared-spec decode attempt (v1.93)`). Honest limits: the
record is a spec-decode attempt only; it is not a verdict, not a proof, and not a C7
certificate. The closed spec grammar still cannot express the prose relational post
over `Option<(usize, usize)>` / `&mut String`; body admission (`Ref` rvalue, `Call`,
`Loop`, String operations) stays tracked by #983/#985/#986 and the C3/C7 relational
claims stay future work. The acceptance criterion of issue #977 is met as written:
a signature-admitted declared target now produces a spec-decode attempt instead of
the generic-region rejection.

**Width precondition — TWO conditions with DIFFERENT sources; do not conflate.**
Axiom IR has a single machine-integer representation, `irtBitVec64`
("Machine integer (64-bit, NOT mathematical Int)" — `src/core/trusted/axiom_ir_types.nim:17`).
Subjects of width 8/32 are lifted to BV64, and the subject-width domain is restored by
range preconditions — specs must be stated width-uniformly over the Int domain with those
preconditions, never as claims about 8/32-bit wraparound. The two conditions are:

1. **Type-derived range — `0 ≤ a,b < 256` (for `u8`; `u32`: `0 ≤ v ≤ 2^32−1`).**
   Origin: `aoTypeDerived` (`AssumptionOrigin`, `src/verification/obligation/obligation_types.nim`).
   This is derived MECHANICALLY from the SOURCE-LANGUAGE TYPE's value range. It is NOT
   re-derivable inside Axiom: `IRType` has no `u8` (only `irtBitVec64/Bool/List/String/Enum`
   — `src/core/trusted/axiom_ir.nim:713-752`), so the derivation source (the Rust type) must
   be RECORDED explicitly via the obligation's origin discriminator. The obligation identity
   includes it (`computeObligationId` payload — an assumption changing origin changes the
   obligation identity).
2. **Caller overflow obligation — `a + b < 256`.**
   Origin: `aoCallerObligation`. This is a SEPARATE precondition / caller duty that discharges
   the overflow condition of plain `+` (v1 admits `+` only where this obligation is
   discharged — §3; inputs outside it are out of subset). It is lowered through the existing
   overflow channel (`annotateOverflow` `src/core/trusted/ast_to_ir.nim:1488-1503` →
   `collectOverflowGoals` `src/core/trusted/private/ir_to_smt_chunk3.nim:213-216` → conjunct
   in the negated query), not through the type-range channel. Conflating it with (1) would
   launder a caller duty into a type fact: a type range says nothing about the SUM.

**Width-64 domain precondition — full range (v1.2, `work/u64-add-2026-11-02`).** The
renderer's width-64 type-derived precondition moves from LOWER-BOUND-ONLY (the v1.1
boundary admission, where `2^64−1` was unrepresentable in the int64 IR literal domain)
to the FULL range `0 ≤ x ≤ 2^64−1`. The renderer and its documented twin change
identically: `src/verification/rust_obligation_render.nim` and
`src/verification/rust_extraction_agreement.nim`. Certificates issued under the v1.1
boundary row remain valid AS ISSUED (issued under the then-current contract);
re-issuance renders the full-range theorem — the width-64 claim is the subject domain
itself, not a stronger quantification.

**Reporting a discharge gap (conditional guarantee).** The verdict space is closed
(`ProofTerminal` — `src/verification/obligation/obligation_types.nim`); no conditional verdict
value exists or is added. Where a proposition holds only under assumptions that were ASSUMED
rather than discharged, the outcome carries it as report metadata:
`ObligationOutcome.conditionalGuarantee` + `ObligationOutcome.undischargedAssumptions`
(set via `withConditionalGuarantee`). An undischarged `a + b < 256` therefore reports as
"NOT verified, conditional on [a + b < 256]" instead of an unlabeled failure — the
conditionality is visible without widening the verdict space.

**This is a SCOPE CHOICE, not an implementability claim.** `wrapping_add` is not declared
unimplementable: the `boRem(boAdd(a,b),256)` path is feasible today — `boAdd`
(`src/core/trusted/axiom_ir.nim:33`) and `boRem` (`:37`) are both certified forms
(`proofs/IR/Denotation.lean:127,:131`), so the u8 wraparound is expressible as a remainder by
256 over the range-restricted domain. The `boRemU` alternative
(`src/core/trusted/axiom_ir.nim:38`) needs renderer/Certified extension first — it has no
`Certified` variant (`proofs/IR/Denotation.lean:124-141`). v1 excludes wrapping arithmetic to
land a minimal coherent slice; inclusion is a follow-up extension, not an open impossibility.

### 1.5 Scope-out dispositions (reverse-linked capability gaps)

The Rust capability gaps filed as GitHub issues are **dispositions against this declared
scope**, not unexplained defects. Each row names the clause of this document that already
bounds the behaviour; closing the issue records that the limit is the DECLARED v1 scope, and
that widening it is a product-contract amendment (AGENTS.md §0.12), not an agent-owned bug
fix. The in-tree reference exists so a future auditor can trace the issue number back to the
scope SSOT (bidirectional link: issue → this section, and this section → the clause).

| Issue | Disposition | Bounding clause in this document |
|---|---|---|
| #224 | Rust trust-boundary rows (`rustc→LLBC`, `LLBC→shared canonical`, `dual IR derivation`) are `exists:false` — RECORDED, not trusted; a declared trust assumption, not a defect to assert away | §2 (status update: `AxiomTrustBoundary` rows at `src/core/trusted/trust_boundary.nim:73-90`, register flip is a human-approval axis) and §3 `semanticCaveats` |
| #226 | Declared v1 one-target addressing; multi-candidate execution is observed, but a run carries at most one §6c identity bundle. REOPENED as a contract-amendment work item by #981: the widening is declared in `docs/spec/productization_contract.md` §10.8 (batch = the declared `rust_targets` manifest; per-target identity, isolation, resume, aggregate report), with the implementing PR's acceptance obligations listed there | §10.8 (amendment) and §2 "Scope lock — `vks_rust`" (the manifest) |
| #228 | Declared-subset coverage of a real crate is intentionally narrow (1 of 2,134 decls for serde_json); the closed subset is the scope choice, not a coverage promise | §1 (`u8`/`u32`/`bool`/enum-tag, straight-line, measured `Switch` only) and §3 `semanticCaveats` |
| #492 | Inter-declaration propositions (a predicate relating two symbols' values) are unrepresentable in the closed spec grammar; the grammar is per-symbol by design | §1 v1 subset + §2 fail-closed codec boundary (one target ↔ one spec entry) |
| #494 | Under the default declaration (no `features`) non-default-feature symbols are absent from the pinned extraction set, so a `--target` for them reports `NotFound or Ambiguous`; the extraction feature set is a declared input, not a name typo (feature-bearing declarations are admitted by the §2 `features` extension; body grammar admission is separate) | §2 "Scope lock — `vks_rust`" (`features`, uniform set, `claim.cargoFeatures`) and §2 target addressing |

This table is the reverse link for those five GitHub issues; the decision to hold them as
v1 scope-out is recorded in `docs/adr/0051-rust-lane-scope-out-disposition.md`.

## 2. Declaration mechanism — three layers, mirroring the Nim case

1. **Fail-closed codec boundary.** Nim precedent: `src/verification/ast_wire.nim` serializes
   only the supported kinds (wire-kind table, `:18-58`) and returns `aweUnsupported`
   (`aweUnsupportedKind`, `:79-83`) for every other kind — including the lossy shapes the
   canonical extractor itself degrades (`:60-68`, `:379-380`) — so "an unsupported node aborts
   the differential" instead of being silently wired. The Rust path MUST carry the equivalent
   boundary: a codec that fails closed on every kind/operation outside §1, recording the
   offending kind, never guessing. **Implemented (feat/rust-subject-v1) — the declaration
   mechanism's implementation site is these four artifacts:**
   - `src/core/trusted/rust_canonical.nim` — the shared canonical (`RustCanonical`), a NEW
     artifact class (neither CanonNode nor LLBC): closed v1 grammar MEASURED on the real
     charon 0.1.281 probe (`axiom_rust_probe`: `add_u8`, `add_u8_mutant`, `is_zero`) —
     straight-line statements `StorageLive` / `StorageDead` / `Assign` / `Return` / `Panic`,
     rvalues `Use` / `BinaryOp` (top-level forms `AddChecked` and `Eq` ONLY — plain `+` is
     `AddChecked` in the measured lowering) / `Expr` (v1.4 — the collapsed bool-expression
     tree, whose nested forms are `Eq`/`Lt`/`And`/`Or`),
     operands `Copy` / `Move` / `Const` (the measured serializer
     spelling of the constant operand). The measured lowering of overflow-checked `+` also
     emits an `Assert` (overflow-flag check with `on_failure: Panic`): it is admitted ONLY as
     the middle step of the `AddChecked` collapse performed by the producer
     (`llbc_to_canonical.nim` — tuple assign → assert → Field-0 extraction becomes ONE
     `rrvAddChecked` statement plus the `failureMode` tool-layer fact), NEVER standalone.
     Every other node kind is REJECTED fail-closed — with the v1.4/v1.5 exceptions
     that `Switch` is collapsed for the measured bool-expression shapes (`is_zero`'s
     `a == 0 && b == 0` becomes `and(eq(a,0), eq(b,0))`; `is_escape`'s disjunction
     becomes `or(eq(ch,34), or(eq(ch,92), and(inc, lt(ch,32))))`) and for the
     measured enum-tag shapes (non-negative integer discriminants grouped per
     target; `is_f64`), while every other `Switch`/control-flow shape remains out
     of subset (§1 v1.4/v1.5 honest limits);
     measured rejections still include `SwitchInt`, `Call`, `Loop`; so are signed/wider integer types,
     generic/unsafe/variadic/non-Rust-ABI declarations and `has_errors` extractions.
     explicit `widthBits` + `signedness` on integer types (accepted set: int/8/unsigned,
     int/32/unsigned, bool/1/unsigned — nothing else validates); an explicit operation-form tag
     (`rrvAddChecked` vs `rrvBinaryOp`); a `failureMode` field that is a TOOL-LAYER observation
     (rustc/Charon, this build profile — ADR-0030 D2, `fsObserved` cap), NOT a program-meaning
     claim; module path + source identity + function/param identifiers and types.
     `validateRustCanonical` rejects every shape outside the closed set.
   - `src/verification/rust_ast_wire.nim` — the fail-closed wire codec (serializer AND
     deserializer, round-trip complete): unknown node tag / out-of-domain enum code →
     `rweUnsupportedKind`; type outside the closed set → `rweUnsupportedType`; bounds/count/
     trailing-byte violations → `rweMalformed` — rejected, never skipped.
   - `src/verification/rust_extraction_agreement.nim` — the INV-4 dual derivation over the
     shared canonical/wire (shared input allowed, per the Nim-path precedent): leg 1 =
     `rustCanonicalToIr` (Nim derivation of Axiom IR), leg 2 = the same wire decoded by
     `proofs/IR/RustReferenceExtractor.lean`. It REUSES the existing `ea*` verdict vocabulary
     (no new enum/gate/authority); `eaAgree` requires byte-equal serialized IR — anything
     else is fail-closed, no seal.
   - `proofs/IR/RustReferenceExtractor.lean` — the independent Lean reference extractor
     (hand-written from `IR/AxiomIRExpr.lean` with its OWN wire decoder and IR encoder,
     INV-4 independence header mirroring `proofs/IR/ReferenceExtractor.lean:5-26`; not a
     lean4lean-style derivation).
   `src/verification/llbc_to_canonical.nim` — the rustc→LLBC→canonical PRODUCER (IMPLEMENTED,
   feat/rust-subject-v1): parses the real charon 0.1.281 LLBC JSON (probe `axiom_rust_probe`),
   resolves document-order type/constant interning, collapses the measured checked-add lowering
   (tuple Assign → overflow Assert with on_failure Panic → Field-0 extraction) into ONE
   `rrvAddChecked` statement plus the `failureMode` tool-layer fact, and rejects everything
   outside the closed grammar with a naming reason (`rceUnsupportedGrammar` → `eaUnsupported`
   downstream / `rceMalformed` for structural violations) — nothing silently dropped
   (`llbcAllToCanonical` reports every declaration). Tests:
   `tests/unit/test_llbc_to_canonical.nim`.
   **Target addressing update (2026-11-02, `work/impl-identity-2026-11-02`) — the
   DEBT#510 closure.** The producer's target resolution is now
   structured-name-first: `llbcFunctionToCanonical` binds the decl whose
   STRUCTURED name (`llbcFunDeclNamePaths` — the enumeration SSOT consumed by
   the lane CLI) equals the requested name EXACTLY; a bare last-segment name
   selects a decl ONLY when exactly ONE fun_decl in the document carries it,
   and TWO OR MORE is an explicit `rceMalformed` Ambiguous rejection that
   names every candidate — the first document-order last-segment match is
   never taken silently (the lane's execution no longer re-derives a bare
   last segment either: the selected candidate's structured name flows
   verbatim into `rustSubjectOutcome` / `rustGuardObligationAttempt` /
   `rustSubjectIssuance`). Inherent-impl methods are ADDRESSABLE: the
   measured `Impl{Ty{kind:"InherentImplBlock", skip_binder:<type ref>}}` name
   path element resolves its owner through the dedicated `item_names` owner
   map (Q11 — the general intern table conflates trait-space and layout ids)
   into the owner's nominal Adt path, so the structured name is
   `<owner nominal path>::<method>` (measured:
   `axiom_impl_probe::m1::Dog::speak`, fixture
   `tests/fixtures/rust/axiom_impl_probe/`); the CANONICAL keeps the decl's
   measured module (`modulePath`) and method name — the owner is the match
   key's disambiguator, not a new canonical field. Honest limits, fail-closed:
   trait impl blocks (any non-`InherentImplBlock` kind), impl elements
   outside the measured penultimate position, and scalar/primitive owners
   (`core::num::<impl u8>::…` — no nominal path) are UNADDRESSABLE by
   structured name (enumeration skips them; no invented spelling). Body
   admission is separate: v1.5 retires the earlier anonymous-region rejection
   ONLY for the measured enum-tag shape (shared `&self` → `Deref`+`Field 0`+
   `Discriminant`/integer `Switch`, §1 v1.5), while non-tag `&self` bodies,
   `Adt`, and `Call` remain out-of-subset (`src/verification/
   llbc_to_canonical.nim` — `decodeTagPlace`/`decodeTypePayload`).
   **Issue #977 addressing update (2026-12-19): `<impl>` alias.** An
   inherent-impl method is also addressable by the documented `<impl>`
   alias `<module path>::<impl>::<method>` (measured:
   `serde_json::number::<impl>::is_f64`; fixture:
   `axiom_impl_probe::m1::<impl>::speak`). Resolution tries the
   owner-qualified structured name first, then the `<impl>` alias exactly,
   then the unique last segment; an alias shared by two owners in one module
   is an explicit Ambiguous rejection naming every owner-qualified candidate,
   never a first match. The alias is a lookup spelling only: the resolved
   candidate, lock key, and report name stay the owner-qualified structured
   name, and the canonical keeps its measured modulePath/method. Fixture
   tests: `tests/unit/test_llbc_to_canonical.nim` (impl-identity suite and
   `laneTargetCandidates` suite).
   **Issue #983 addressing update (2026-12-19): trait impl methods.** A trait
   impl method whose item_meta.name carries `{Impl: {Trait: i}}` at the
   penultimate position is ADDRESSABLE when the trait_impls[i] block is in the
   monomorphic Self-only nominal slice: trait_impls[i].def_id is pinned to i
   and is_negative is false; the impl-block generics are monomorphic
   (anonymous lifetime regions only, the same rule as requireMonomorphic);
   impl_trait.id indexes trait_decls (def_id pinned) whose item_meta.name is
   an Ident path; impl_trait.generics has exactly ONE type argument (Self)
   and empty regions/const_generics/trait_refs; and the Self type reference
   (Deduplicated id resolved through the item_names owner map first, then
   the translated type-intern fallback; or inline Value) resolves to an Adt
   nominal path through type_decls. This supersedes the earlier blanket
   "trait impl blocks are unaddressable" limit for that slice. The structured
   name is `<owner nominal path>::<trait nominal path>::<method>`
   (e.g. `synth::Dog::synth::Marker::tag`); the canonical keeps its measured
   modulePath/method, and trait impls expose NO `<impl>` alias (the alias
   stays inherent-only). Every other trait impl shape stays UNADDRESSABLE
   and fail-closed with a named reason: generic impl blocks, named lifetimes,
   negative impls, non-Ident nominal trait/owner paths, extra trait arguments
   or region/const/trait_ref arguments
   -> `impl-owner-unaddressable` in the coverage ledger; missing tables,
   out-of-range trait/impl ids, def_id pin violations, malformed Trait
   indices and unresolved Self ids -> `impl-owner-malformed`. Extraction
   re-validates the same slice, so the bare last-segment fallback still
   selects an unaddressable trait impl decl only to reject it with the named
   `rceUnsupportedGrammar`/`rceMalformed` reason (never bypassed); generic
   method parameters on an admitted trait impl fail at requireMonomorphic as
   before, and duplicate structured names are an explicit Ambiguous
   rejection. Synthetic trait-impl suite:
   `tests/unit/test_llbc_to_canonical.nim` (issue #983).
   **Issue #977 signature update (2026-12-19): opaque Ref/ADT handles.** The
   earlier "Adt and non-tag &self signatures remain out-of-subset" limitation
   is superseded at the SIGNATURE layer by v1.7: `&mut T` becomes `rtyRef`
   (`&mut <T>` tag) and an `Adt` type becomes `rtyAdt` (structural nominal
   tag), both opaque width-64 Int tokens with identity-only spec equality;
   `Usize` decodes as width-64 unsigned. The canonical type, wire kind codes
   2/3 (additive on wire version 3), Lean reference extractor, IR derivation,
   range preconditions, and closed-template renderer all carry the same tag
   and fail-closed rules. The tag BYTES and the tag grammar limits are owned
   by the domain SSOT (`src/core/trusted/rust_canonical.nim`:
   `rustNominalPath`, `rustNominalTypeTag`, `rustTupleTypeTag`,
   `rustRefTypeTag`, `rustTypeTagMaxLen`, `rustTypeTagMaxDepth`); the
   producer decides only which shapes are admissible and delegates the
   spelling, so no second grammar can drift from the canonical's. Body
   admission is unchanged: `parse_line_col` now
   fails at its body `Ref` rvalue (not at the signature), and `Call`/`Loop`/
   String bodies remain #983/#985/#986 work. Fixture tests:
   `tests/unit/test_llbc_to_canonical.nim` (issue #977 opaque suite).
   **Observability update (issue #219, `fix/219-rust-coverage-counters`)** — the
   limit above is COUNTABLE, never widened: the enumeration now exposes its own
   ledger (`llbcFunDeclCoverage` — the document's fun_decl count, the
   addressable subset, and the closed-label tally of the filters that skipped
   the rest), and the lane prints ONE `[AXIOM][rust-lane] addressability:
   named=<m> skipped=<n-m> (<filter>=<count>, …)` line on its EXISTING log
   channel (stderr, next to `coverage:`/`done:`) that names WHICH filter
   dropped each skipped declaration (`impl-owner-unaddressable`,
   `non-ident-element`, `impl-not-penultimate`, …). The line carries only what
   the run-coverage line cannot: `coverage: total=` already reports the
   MEASURED fun_decl count and `coverage: addressable=` the SELECTED candidate
   set, so the ledger re-prints neither — `named` is the enumeration's
   addressable decls and `named + skipped == coverage total` holds by
   construction. The numbers are log-only — no report field is added, the
   payload schema stays `axiom.report.v1`, and the `addressability:` axis label
   keeps them apart from the run-coverage keys. Pinned by
   `tests/unit/test_rust_lane_coverage_line.nim` (the printed line), the
   impl-identity suite of `tests/unit/test_llbc_to_canonical.nim` (the ledger)
   and the impl-probe scenario of
   `tests/gateway/rust_lane_cli_acceptance_test.nim`.
   **Status update (2026-10-14, `feat/rust-lane-live-cli`)** — the LIVE WIRING now exists:
   `ax prove --project <cargo-root>` branches to the Rust lane (`src/cli/rust_lane_cli.nim`),
   which runs the PINNED charon (`src/verification/charon_runner.nim` — identity gate
   `charon version` ↔ `PinnedCharonPinCommit`/`PinnedCharonVersion`, fail-closed `cr*`),
   re-extracts LLBC every run (the committed fixture LLBC is test-only input, never a CLI
   substitute), and drives `rustSubjectIssuance` unchanged; a live run has minted a real v3
   certificate for `add_u8` with the ExtractionJobRecord landed in the EvidenceCas ledger.
   The first in-repo fixture is committed (`tests/fixtures/rust/axiom_rust_probe/` — crate
   byte-identical to the measured probe, LLBC regenerated byte-identical 3×, regeneration
   command recorded in its README), and `vks_rust` declares 2 targets (below). The
   `AxiomTrustBoundary` rows (`src/core/trusted/trust_boundary.nim:80-91`) remain
   `exists: false` — the register flip is the §10.7 axis-3 human-approval step, NOT an
   automatic consequence of the live run.
2. **Scope lock — `vks_rust`.** The Nim kernel universe is machine-declared in
   `data/verification_scope.lock` (schema v3: `kernel_symbols` / `kernel_exempt_symbols` /
   `vksTotal`). The Rust counterpart `vks_rust` declares the Rust scope denominator under the
   same discipline; no Rust claim may cite a denominator that no lock declares. It is now
   DECLARED in the same lock, additively (schema stays v3 — consumers ignore unknown keys):
   `rust_targets` (array of objects, each with `commit` (40/64-char lowercase hex
   commit-or-tree), `module`, `symbol`, `signatureHash` (sha256 hex), `specRef` (non-empty),
   `conditions` (non-empty string array), and OPTIONAL `features` (string array; absence =
   `[]` = default cargo invocation)) and `vksRust` (integer). Enforcement
   (`src/core/trusted/axiom_pragmas_procs.nim` `validateRustScopeSection` /
   `buildRustScopeJson`; `src/cli/scope_cli.nim`):
   - every `rust_targets` entry must be present and well-formed; a missing `specRef`,
     malformed `commit`/`signatureHash`, or a duplicate `(module, symbol)` pair fails closed;
   - **`features` is the ONE declared extraction feature set (2026-12-04).** Rust extraction
     is one `charon cargo` invocation per crate, so the feature set is a run-level input, not
     a per-target claim. A token must be non-empty ASCII with first character
     `[A-Za-z0-9_]` and remaining characters `[A-Za-z0-9_.+/-]`; duplicate tokens fail
     closed. Every declared target in a lock MUST carry the same feature set (as a set;
     declaration order is not semantic) — a differing set fails closed because one extraction
     cannot honor two sets. The lock builder emits the set sorted (canonical) on every target
     when any declaration is present, and omits the key when none is declared (a default-only
     lock regenerates byte-identically). The lane passes the validated set once to
     `runPinnedCharonCargo` (`charon cargo ... -- --target-dir <dir> --features <csv>`) and
     records it as `claim.cargoFeatures` in the §6c v3 identity; an empty set means the
     default invocation with no `--features` flag. Cargo's feature-selection semantics are
     owned by Cargo, not re-implemented here
     ([Cargo features](https://doc.rust-lang.org/cargo/reference/features.html),
     [`cargo build` feature selection](https://doc.rust-lang.org/cargo/commands/cargo-build.html#feature-selection));
   - **Verdict scope — a `verified` verdict is feature-scoped, never feature-independent
      (issue #982).** A `verified` result applies to the extraction under the declared Cargo
      invocation. `claim.cargoFeatures` records the explicit feature tokens, not a list of all
      features Cargo activates after resolution. The same target with a different declaration
      has a different §6c identity (`not_equal`); this is not an equivalence claim between the
      two configurations. An absent or empty
     declared set means the crate's **default** feature set, not "no features": with no
     feature options Cargo activates `default` for every selected package, features are
     otherwise disabled unless `default` lists them, and under resolver 2 an explicit
     `--features` selection applies to the packages selected on the command line
     ([Cargo features](https://doc.rust-lang.org/stable/cargo/reference/features.html)). The
     difference is behavioral, not cosmetic: serde_json declares `default = ["std"]`, while
     `arbitrary_precision` stores `Number` as the exact JSON text (`String`),
     `float_roundtrip` makes `f64 -> JSON -> f64` input-identical, and `preserve_order` backs
     `Map` with insertion-ordered `IndexMap` instead of `BTreeMap`
     ([serde_json](https://github.com/serde-rs/json)). The C3 serde_json `is_f64` campaign is
     the recorded instance: the witness is `true` under `default` and `false` under
     `arbitrary_precision`, and the `arbitrary_precision` proof run is grammar-refused rather
     than silently reusing the default verdict
     (`experiments/serde-json-contradiction-2026-12/CLASSIFICATION.md`,
     `experiments/serde-json-contradiction-2026-12/runs/arbitrary-precision-2026-12-05.txt`).
     C4 (`float_roundtrip`) and C8 are now stated and run as feature-pair
     comparisons with both configuration outcomes recorded (v1.94 below;
     `experiments/serde-json-feature-pair-2026-12-28/feature-pairs.json`); the
     formal floating-point proof of C4 stays tracked by #984. No capability row
     is added and the v1.5 subset is unchanged.
   - **Separate output roots for different Cargo feature sets (#982).** Before extraction,
     the Rust lane checks both the Rust namespace under `AXIOM_STATE_DIR` and the selected
     certificate write vault. Each root is bound independently to the sorted feature tokens
     from the validated lock. Omitted features and `[]` are the same default invocation.
     A different set, an incomplete binding, or a nonempty root without a binding is invalid
     input (exit 3). No report, certificate or journal entry is issued for that refusal.
     Keep populated legacy roots for reading; use fresh state and vault paths to start a new
     run. Do not infer a feature set from an existing certificate or delete the binding.
     The binding protects local writes. Rust lane v3 certificates also carry the
     additive, marker-conditional identity extension
     `featureScopeContract: "cargofeatures-v1"` plus the sorted `cargoFeatures`
     JSON array; the extension participates in `identityDigest`, while legacy or
     non-Rust certificates without the marker keep their existing identity.
   - **Batch target manifest (amendment, 2026-12-13).** Without `--target`, the candidate set
     is exactly this `rust_targets` array in declaration order — the lock is the batch
     manifest, not an advisory list; no new flag and no separate manifest file are
     introduced. Per-target identity, isolation, resume, and the aggregate report are declared
     in `docs/spec/productization_contract.md` §10.8 (contract first; implementation
     obligations are listed there). The §6c v3 sidecar path stays the single-target path;
     batch per-target sidecars use the §10.8 isolation path.
   - **`signatureHash` is BOUND, not decorative (issue #223).** Shape validity alone admits
     ANY 64-char lowercase-hex string, so it certifies nothing. The digest is sha256 over
     the target's canonical declaration line (`rustSignatureDigest` /
     `canonicalRustSignatureLine` — `pub` included, the body-opening `{` and the newline
     removed, the convention of `tests/fixtures/rust/axiom_u64_probe/README.md`), and every
     reader RECOMPUTES it from the `module` + `symbol` the entry itself names
     (`verifyRustSignatureBinding`) and compares. Fail-closed classes are distinct and are
     never coerced into PASS: missing field, malformed field, unresolvable module, ambiguous
     module (two roots holding different bytes), absent signature line, digest mismatch. The
      rust lane (`src/cli/rust_lane_cli.nim` `loadScopeLock`) and `ax scope check`
      (`src/cli/scope_cli.nim`) refuse on any of them, and `ax scope lock` refuses to
      regenerate a lock over an unbound declaration — regeneration never launders an identity;
    - **Declaration kind is not `fn`-only (issue #1294).** The bound line may introduce
      `fn <name>(...)`, `const <NAME>: <TYPE> = <VALUE>;` or `static <NAME>: <TYPE> =
      <VALUE>;` — the lookup is declaration-kind agnostic (`findRustSignatureLine`) because
      the v1 subset already admits constant items through body admission. The canonical
      line is the whole declaration line with surrounding whitespace stripped (there is no
      `{` to drop on a const/static), so `signatureHash` binds the exact parameter list,
      type and initializer. The absent-line diagnostic names all three admitted kinds
      (`declares no 'fn|const|static <name>'`) instead of claiming a missing function, and
      it reports a declaration that exists but did not parse as a signature line;
   - **External-subject lock commit binding (execution-bound path).** On the explicit
     execution-bound external-subject path (`ax prove --project <checkout> --subject-binding
     execution-bound`, where the Action seeds the subject-owned lock at
     `$AXIOM_STATE_DIR/data/verification_scope.lock`), every `rust_targets[].commit` must
     name a commit that exists in the measured subject repository and is either the
     measured HEAD (`exact`) or an ancestor of it (`ancestor`) — the same relation
     discipline as the execution-bound propositions `claimRelation`. A committed lock
     cannot declare the commit that adds the lock itself (hash cycle: commit C1 carries the
     crate, its signatures and specs; commit C2 adds the lock declaring C1), so exact-only
     would refuse every committed lock. A 40-char commit is required (a 64-char
     commit-or-tree is refused); an unrelated or absent commit fails closed with
     `INVALID_INPUT` before any extraction side effect. The repo-fixture path (no
     `--subject-binding execution-bound`) keeps its historical fixture commits unchanged.
     `specRef` resolves against the subject root (`projectAbs`) when the subject owns the
     spec file (e.g. `axiom.specs.json`);
   - the DECLARED `vksRust` integer is cross-checked against the count derived from the
     entries themselves (two independently derived values — not a tautology); a mismatch
     fails closed (lock regeneration refused, consistency check FAIL);
   - `vks_rust` is NOT added to the Nim `vksTotal` (`docs/spec/verification_density.md:168-169`)
     — the two denominators stay separate, and the Nim `vksTotal == kernelTotal − exempt`
     invariant is untouched;
   - until Rust targets are declared the lock honestly carries `rust_targets: []`,
     `vksRust: 0` (an empty denominator machine-checks "no Rust claims").
   **Re-attestation (decided): ACCEPTED, no epoch field.** `computeScopeHash`
   (`src/cli/scope_cli.nim`) includes the lock bytes, so previously recorded scopeDigests
   break with this schema extension and every consumer re-attests via the normal
   `ax scope lock` → attestation flow. A separate epoch marker was rejected: the lock bytes
   are already the freshness channel inside `computeScopeHash`, and a second epoch field
   would duplicate that semantic state.
3. **Contract prose.** `docs/spec/productization_contract.md` §1 names "(ii) 선언된 Rust
   certified subset ([docs/spec/rust_certified_subset.md] 선언 범위 한정 — 전체 Rust 지원
   주장이 아니다)" (`:11`, `:15`) — the declared subset is contract surface; everything else
   is a non-claim. `docs/spec/provenance_contract_v3.md:36,:164` carries the matching
   certificate field (`subjectLanguage: "rust"`, schemaVersion bump required).

## 3. semanticCaveats

**Rust integer overflow behavior is NOT fixed by Rust semantics** (debug=panic, release=wrap
at implementation discretion — see The Rust Reference,
[Behavior not considered unsafe — Integer overflow](https://doc.rust-lang.org/reference/behavior-not-considered-unsafe.html):
debug-assertion builds must insert dynamic checks that panic on overflow; other builds "may
result in panics or silently wrapped values on overflow, at the implementation's discretion",
with wrapping builds following two's complement conventions). Which behavior a given binary
exhibits on an overflow is a build-profile choice, not a language constant.

**Consequence — inputs that overflow are OUTSIDE the v1 subset: their semantics are not
determined.** The v1 policy therefore admits plain `+` only under the discharged no-overflow
obligation (`docs/spec/semantic_profile_verified_semantics.md:54-56`): overflow reachability
is excluded in the verified domain, and neither checked-panic nor wrap is claimed beyond it.
This is the same coincidence-domain discipline already applied to Nim division/modulo
(`docs/spec/semantic_profile_verified_semantics.md:10-16`) — claim exactly the domain where
semantics are determined and verified; fail closed outside it.

**Observation, not semantics (§4 confirmed class).** The replay-confirmed guard-violation
observation class declared in §4 is a PROFILE-BOUND observation of the real subject under
the RECORDED overflow-checking profile: it records what that checked build did on that
input, not a determination of language semantics — which behavior an overflow produces
remains a build-profile choice (above). The out-of-subset status of overflow-reaching
inputs per this §3 is preserved unchanged; a confirmed observation never widens the
verified domain and never converts overflow inputs into determined semantics.

**Reference erasure is not pointer semantics (v1.5).** The enum-tag row erases
a shared `&self` to an opaque `u64` and reads only `Deref`+`Field 0`+
`Discriminant`; it does not model the reference address, pointee layout,
aliasing, mutation, or memory access. The `u64` tag is the enum discriminant,
not the pointer value. A certificate under this row is a claim about the
discriminant projection only; a body that uses the reference outside the tag
place fails closed rather than being interpreted as pointer arithmetic.

**Cargo workspace subjects (superseded by v2.12, issue #1731; hardened by v2.21, issue #1737).**
A clean cargo workspace checkout (root `Cargo.toml` with a `[workspace]` table and the only
workspace `Cargo.lock`) or one of its member directories is supported through the
`cargo metadata --no-deps --format-version 1 --locked --offline` driven root/package resolution
plus `-p <package> --lib` extraction (v2.12). The legacy single-crate path remains for
non-workspace subjects (no cargo metadata probe). Workspace-relative LLBC paths are normalized
against the effective workspace root, and the workspace `Cargo.lock`/`Cargo.toml` are the Cargo
identity (v2.12); v2.21 makes the metadata authority explicit and fail-closed (`resolve: null`,
`workspace_default_members` validation, named reasons, no physical paths in identity) and
verifies Cargo.lock consistency and zero-footprint subject stability around preflight, extraction
and the sweep. Older refusal diagnostics (issue #1292) still name the workspace cause when a
lock-less member directory or an unselected workspace root is encountered fail-closed; no
certificate is issued for an unsupported or stale subject shape.

## 4. Declaration-free guard-obligation attempts (non-certifying)

**Scope.** For symbols NOT declared in `rust_targets`,
the lane may attempt mechanically-derived guard obligations (per `AddChecked` node:
`lhs + rhs < 2^width` over the type-derived ranges — §1 condition (1)). This section declares
a REPORTING DISCIPLINE, not a claim: it is not a capability claim and does not assert Rust
support beyond the rows of §1 (mirroring the header's claim discipline).

**Status principle (binding): `verified` remains contractually bound to certificate
issuance.** The contract rows are untouched — `docs/spec/productization_contract.md:20` (§1
"Verification semantics": the `verified` family is produced only by the fixed rules) and R2
(`:48,:50` — a vacuous `verified` is FAIL). The lane emits `verified` only with `certPath` +
`irHash` (`src/cli/rust_lane_cli.nim:649-652`). A proven guard obligation for an UNDECLARED
symbol is therefore NEVER reported as `verified`: it reports status `unknown` with the
obligation-layer fact in the reason string — "guard obligation discharged (proved: …; kernel
receipt, sorry-free); non-claiming — no certificate (undeclared)". This is the same honesty
the Nim external-subject precedent already fixed (external runs report `verified=0/41` —
`experiments/act2-wp3-exact-external-proof-outcome/wp3b-result.md:127`, read as honest
non-verification, not ingress failure — `act2-wp3-exact-external-proof-outcome/wp3-result.md:114`)
and the closed-verdict-space
rule already fixed in §1's reporting paragraph above (`ProofTerminal` — no verdict value is
added). `failed` remains RESERVED for a DECLARED spec with a CONFIRMED in-domain
counterexample — the negative-control norm (`docs/spec/rust_negative_control_norm.md:4-6`;
three-way split `:66-76`; the counterexample must be profile-independent, `:50-52`). A
replay-confirmed derived-guard violation (table below) is an OBSERVATION of the real
subject under the recorded overflow-checking profile — non-claiming, certificate-free —
never a declared-spec failure: status stays `unknown` and only the reason becomes
evidence-precise.

**Admission policy (cross-reference).** The two replay-evidence grades behind the outcome
classes below — the replay-confirmed observation (G1: profile-scoped, status stays
`unknown`) and the DECLARED-lane confirmed counterexample (G2: `failed`, exit 1) — are
governed by the evidence-grade admission contract `docs/spec/replay_evidence_policy.md`
(three-question separation; the five G1 admission conditions incl. the attribution rule and
the marker-as-implementation-signal rule; the binding G2 wording — G2 admission does NOT
require the G1 profile-witness condition, and where a replayed observation is
profile-affected, its scope is the recorded execution environment; `pinnedChannel` stays
`""` — identities are measured and recorded, never required equal).

**Outcome classification (closed).**

| status + reason class | meaning |
|---|---|
| `unknown` — "guard obligation discharged (proved …)" | Lean kernel accepted the guard theorem, `scanSorryMarkers` clean (`src/verification/obligation/canonical_verification.nim:653`); no certificate, no claim |
| `unknown` — "goal declined; candidate counterexample … — confirmation unavailable (overflow-discretion class)" | kernel declined; Z3 (pinned 4.13.3, seed 0, rlimit) produced an in-type-range candidate model; confirmation (panic-observation semantics + extraction↔replay profile binding) LANDED 2026-10-19 — the confirmed row below applies when replay observes the overflow panic; otherwise this fallback stays live (§3: overflow inputs have implementation-discretion semantics) |
| `unknown` — "guard goal '…' VIOLATED — declined by kernel; counterexample confirmed by replay under the recorded overflow-checking profile (…; extraction witness AddChecked; overflow-class observation, out-of-subset per §3 — profile-bound, not language semantics); model script digest <hex>; not a declared-spec failure; no certificate" | kernel declined AND replay confirmation SUCCEEDED on the real subject: exact-input Z3 model → input literals → replay under the pinned overflow-checking profile → `rroPanicked` outcome AND the "attempt to add with overflow" marker in the panic evidence (profile, toolchain disclosure and fallback conditions below); status stays `unknown` — no certificate, no claim |
| `unknown` — "unproven" | kernel declined, Z3 unsat (goal true but unproven — no verified claim) |
| `unknown` — "no derivable guard obligation" | zero mechanical goals (e.g. no arithmetic) |
| `unknown` — "out-of-subset grammar" | unchanged fail-closed classification |
| `failed` (DECLARED lane only) — "counterexample CONFIRMED …" | Z3 model → rustc replay `rvDisagree` (`replayConfirmedRustDisproof` — `src/verification/rust_replay_adapter.nim:775`) |

**Replay profile & toolchain disclosure (confirmed class).** The replay profile is PINNED —
`-C overflow-checks=on -C debug-assertions=on` (`RustReplayProfileFlags` —
`src/verification/rust_replay_adapter.nim:226`): explicit flags remove the emergent default
chain (rustc book, codegen options: `overflow-checks` defaults to `debug-assertions`;
`debug-assertions` defaults to `opt-level == 0`). The extraction-side witness is the LLBC
`AddChecked` + `Assert{Overflow, Panic}` lowering: guard goals derive only from `AddChecked`
nodes, and a checks-off extraction lowers plain `Add` and is rejected out-of-grammar — a
confirmed observation is only ever about a checked build. Confirmation requires the full
chain — exact-input Z3 model → input literals → replay of the real subject → `rroPanicked`
outcome AND the overflow marker ("attempt to add with overflow") in the panic evidence; compile failures,
non-git subjects and non-panic outcomes fall back to the unconfirmed class above.
TOOLCHAIN DISCLOSURE: extraction runs under charon's pinned nightly (0.1.281 @
`7980165…`, driving nightly-2026-09-17 — `src/verification/extraction_provenance.nim:68-73`);
replay uses the MEASURED ambient rustc, whose fingerprint (version / binary hash / channel /
profile) is recorded on the replay record
(`src/verification/rust_replay_adapter.nim:634-640`). The confirmed scope is therefore the
PROFILE level; toolchain-identity EQUALITY is NOT claimed — the difference is recorded and
disclosed, never assumed away (quirks Q1/Q5 — `docs/spec/rust_toolchain_quirks.md:21,:218`).

**Determinism discipline.** Z3 model VALUES are never byte-asserted across runs (INV-10 —
Z3 determinism is an engineering pin (binary checksum · seed 0 · rlimit), not a guarantee;
`docs/spec/certification_continuity_contract.md:260`); the confirmed class extends the same
rule — model literals and panic text are LOG-ONLY (INV-10: models are uncontracted) and
never enter reason strings. Reason strings carry only the goal text, the profile flags, the
fixed phrase set, and the model SCRIPT digest; attempt identity is carried by the Z3 script
digest; cross-run comparisons use the §6 key-exclusion projection
(`docs/spec/productization_contract.md:199-221`): `timestamp`/`ts` excluded, `certPath`
compared as basename only, and reason strings compared by their classification prefix above
(the confirmed class included — classification prefix + script digest) — never byte-for-byte.

**SMT encoding note.** Guard goals run on the width-uniform IR: parameters are
`(_ BitVec 64)` (`irTypeToSmt` — `src/core/trusted/private/ir_to_smt_chunk2.nim:7-16`;
u8/u32 lifted per §1 — no 8/32-bit sort exists in `IRType`), so `bvadd` cannot wrap under
the range preconditions (u8: `a + b ≤ 509 ≪ 2^64`) and the goal expresses the mathematical
sum. Comparisons emit `bvslt` (the signed comparison policy —
`src/core/logic/smt_logic.nim:17-18`), which agrees with the unsigned reading under the
non-negative type-derived ranges.

**SMT encoding note — width-64 overflow obligations (v1.2, `work/u64-add-2026-11-02`).**
The signed policy above does NOT extend to width-64 overflow obligations (the discharged
no-overflow goal of the §1 plain `+` row, and any width-64 goal the same overflow channel
emits). At p ≥ 2^63 a signed reading falsifies the premises, so a signed encoding risks
VACUOUS emission — a §0.9 theater hazard; the goals therefore encode unsigned comparison
DIRECTLY (repo precedent for substituting unsigned comparison where the domain is
unsigned: the `bvsle`→`bvule` substitution in
`src/core/trusted/private/ir_loop_to_horn.nim:138-139`). A BV64-native comparison is
UNSOUND and is not a substitute: a wrapped `boAdd` cannot witness the mathematical
overflow (`boLe(boAdd(l,r),2^64−1)` passes on wrapped sums). The sound encoding is a
65-BIT ZERO-EXTEND of both operands followed by an unsigned `bvule` against
width-accurate constants — `2^64−1` = `(_ bv18446744073709551615 65)` and
`2^64` = `(_ bv18446744073709551616 65)` (the equivalent forms `lhs+rhs ≤ 2^64−1` and
`lhs+rhs < 2^64`). The constants MUST be decimal `bv` literals: SMT-LIB hex literal
width is 4× the hex-digit count, so NO hex notation exists for a 65-bit value (17 hex
digits = 68 bits = 2^65−1 — a sort mismatch). Implementation site:
`src/core/trusted/private/ir_to_smt_chunk3.nim` (width-64 branch of the
overflow-obligation encoding — lands in `work/u64-add-2026-11-02`).

**SMT encoding note — `boLtU` unsigned comparison operator (v1.3, `work/boltu-unsigned-ir-op-2026-11-02`).**
The unsigned comparison operator `boLtU` (enum appended after `boEq` — wire ordinal 16,
append-only) carries producer-resident unsigned semantics: it lowers `bvult` (SMT),
`BitVec.ult` (Lean BitVec renderer), and unsigned bit-pattern comparison (replay). Its
denotation is the Int mathematical order ON the u64 domain `[0, 2^64)` — on that domain the
Int order and the unsigned bit order coincide (the `proofs/IR/Denotation.lean` bridge
theorem). The domain premise is secured by the EXISTING type-derived machinery (§1
Condition 1, origin aoTypeDerived — `src/verification/rust_obligation_render.nim` attaches
`0 ≤ p ∧ p ≤ 18446744073709551615` to every width-64 parameter): a `boLtU` claim whose
operands do not carry the u64-domain range premises is OUT of the certified subset. Width
pinning: the pinned x86_64 target (SemanticProfileV1 `x86_64|64|64` — Nim `uint` is 64-bit
there); any other target requires a SemanticProfileV1 revision. Producers: `ast_to_ir`
emits `boLtU` for `<` only when BOTH operand types are determinately unsigned (uint-family
parameters by original source type, unsigned literals by AST node kind); mixed or
unresolvable operands keep `boLt` (status quo). The text IR parser recognizes `boLtU`. NOT
applied to: loop `idx < end`, `contract_synthesis` `idx < len(S)`, DSL `<` (Int-domain
mathematical order), the `containsU64Lit` width-64 overflow channel (unchanged, separate
contract), and mechanically derived range premises (those keep `boLt` — sound under their
own domain premises). Kernel-cleanliness (measured 2026-11-02, lean 4.33.0): `BitVec.ult`
in the raw-BitVec emission form closes under `bv_decide` with `#print axioms` =
`[propext]` ⊆ the INV-6 allowlist. Fallback guard: an Int-domain fallback for `BitVec.ult`
is permitted ONLY with a Lean-kernel-verified equivalence
`BitVec.ult(a,b) ↔ toInt_U(a) < toInt_U(b)`; without it the slice stays BLOCKED, never
silently switched.

**U2 (§0.12 checklist) judgment record.** ① Contract: no new public surface, metric,
artifact, or claim — status vocabulary, JSON schema, exit rule, and certificate gate are all
unchanged; the only delta is reason-string content and proof attempts for symbols already
listed in the report. ② Customer need: arbitrary-repo response parity. ③ Vertical slice:
end-to-end `ax prove --project` → honest verdicts. ④ Minimal scope: no grammar/cert/claim
change. ⑤ Acceptance: gateway tests + fresh-external-crate determinism run. Judgment: NOT a
`ContractRevision` — `verified` semantics are untouched, the exact hazard R2/R7 police
(`docs/spec/productization_contract.md:48-50`,`:109`). Escalation path: if the architect
classifies the failed-on-confirmed-counterexample projection as SEMANTIC (`CleanupSemantics`
— `docs/spec/change_governance_contract.md:32`, §3.1 `:43-51`), a
`config/decision_binding.waiver.toml` entry is required before landing.

## References

- `src/core/trusted/axiom_ir_types.nim:17` — `irtBitVec64` is the only machine-integer IR type
- `docs/spec/semantic_profile_verified_semantics.md:54-56` — overflow discharge invariant
- `docs/spec/semantic_profile_verified_semantics.md:10-16` — coincidence-domain precedent
- `proofs/IR/Denotation.lean:124-141` — `Certified` forms (no Result/Option, no wrapping
  variant)
- `src/core/trusted/axiom_ir.nim:33,:37,:38` — `boAdd` / `boRem` / `boRemU`
- `src/core/trusted/axiom_ir.nim:90` — `IRExpr.litVal: int64`, the signed literal domain
  `[−2^63, 2^63−1]`; the u64-domain literal representation `[2^63, 2^64−1]` (IR codec tag
  `0x0F` = `irLitU64`; `rust_ast_wire` version 1→2 domain code 0=signed, 1=unsigned) lands
  in `work/u64-add-2026-11-02` (§1)
- `src/core/trusted/private/ir_to_smt_chunk3.nim` — width-64 overflow-obligation encoding:
  65-bit zero-extend + unsigned `bvule` against width-accurate decimal `bv` constants (no
  line anchor — the width-64 branch lands in `work/u64-add-2026-11-02`; the existing
  `:213-216` `collectOverflowGoals` anchor above consumes the goal shape-invariantly) (§1, §4)
- `src/core/trusted/private/ir_loop_to_horn.nim:138-139` — `bvsle`→`bvule`
  unsigned-projection substitution precedent for the width-64 `bvule` encoding (§4)
- `src/verification/rust_obligation_render.nim` + `src/verification/rust_extraction_agreement.nim`
  — documented twin pair; the width-64 type-derived precondition moves lower-bound-only →
  full range `0 ≤ x ≤ 2^64−1`, both change identically (no line anchor — lands in
  `work/u64-add-2026-11-02`) (§1)
- `src/verification/llbc_to_canonical.nim` — the producer; its named width-64 wall rejection
  reason string is PRESERVED for regression tracking while the width-64 path no longer emits
  it (no line anchor — the path changes in `work/u64-add-2026-11-02`) (§1)
- `src/verification/ast_wire.nim:18-58,:60-68,:79-83,:379-380` — fail-closed codec precedent
- `data/verification_scope.lock` — Nim scope lock, schema v3 + additive `rust_targets` /
  `vksRust` (`vks_rust`) members
- `src/core/trusted/axiom_pragmas_procs.nim` — `validateRustScopeSection` / `buildRustScopeJson`
  (fail-closed Rust declaration validation + canonical emission)
- `src/cli/scope_cli.nim` — lock regeneration / consistency enforcement (`vks_rust` cross-check)
- `src/verification/obligation/obligation_types.nim` — `AssumptionOrigin`
  (`aoTypeDerived` / `aoCallerObligation` / `aoUserDeclared`), `computeObligationId`
  payload, `ObligationOutcome.conditionalGuarantee` / `undischargedAssumptions`
- `docs/spec/verification_density.md:17-19` — Rust enforcement pair named (codec boundary +
  `vks_rust`)
- `docs/spec/productization_contract.md:11,:15` — §1 declared-subset scope
- `docs/spec/provenance_contract_v3.md:36,:164` — `subjectLanguage: "rust"`
- `docs/adr/0030-rust-subject-semantic-authority.md` — authority (D1), fact status (D2),
  assurance ceiling (D3)
- The Rust Reference — "Behavior not considered unsafe — Integer overflow" (external
  normative citation for §3; with debug assertions enabled, implementations MUST insert
  dynamic checks that panic on overflow — the normative basis of the §4 confirmed-class
  replay profile)
- `docs/spec/rust_negative_control_norm.md:4-6,:50-52,:66-76` — negative-control norm:
  `failed` requires a CONFIRMED, profile-independent in-domain counterexample (§4)
- `docs/spec/certification_continuity_contract.md:260` — INV-10: Z3 determinism is an
  engineering pin (binary checksum · seed 0 · rlimit), not a guarantee (§4)
- `docs/spec/productization_contract.md:20,:48-:50,:109,:199-221,:245` — §1 Verification
  semantics / R2 / R7 / §6 canonical projection / §7 CLI contract — all unchanged by §4
- `src/core/trusted/private/ir_to_smt_chunk2.nim:7-16` — `irTypeToSmt` width-uniform
  `(_ BitVec 64)` lowering; no 8/32-bit sort (§4)
- `src/core/logic/smt_logic.nim:17-18` — signed comparison policy (`bvslt`) (§4)
- `src/verification/obligation/canonical_verification.nim:653` — `scanSorryMarkers`
  (sorry-free check behind the discharged classification) (§4)
- `src/verification/rust_replay_adapter.nim:775` — `replayConfirmedRustDisproof`
  (confirmed-counterexample projection, DECLARED lane only) (§4)
- `src/verification/rust_replay_adapter.nim:226-241` — `RustReplayProfileFlags`, the pinned
  replay profile (`-C overflow-checks=on -C debug-assertions=on`) + default-chain rationale;
  `:735` `runRustCounterexampleReplay`, `:140` `rroPanicked`, `:634-640` recorded rustc
  fingerprint (version / binary hash / channel / profile) — the replay entry points and
  recorded identity behind the confirmed class (§4)
- `src/verification/extraction_provenance.nim:68-73` — `PinnedCharonVersion` 0.1.281 /
  `PinnedCharonPinCommit` `7980165…` — the extraction-side toolchain identity disclosed by
  the confirmed class (§4)
- `docs/spec/rust_toolchain_quirks.md:21,:218` — Q1 (ambient toolchain identity is
  environment-dependent) / Q5 (pinned replay profile + `AddChecked` witness + recorded
  compiler-version difference) (§4)
- [The rustc book — Codegen options](https://doc.rust-lang.org/rustc/codegen-options/index.html)
  (`overflow-checks` / `debug-assertions` — the default chain the explicit replay flags
  remove) (§4)
- [RFC 560 — Integer overflow semantics](https://rust-lang.github.io/rfcs/0560-integer-overflow.html)
  (overflow is a program error, not UB; dynamic checks required when debug assertions are
  enabled — historical root of the §4 replay profile and the §3 discretion framing)
- `experiments/act2-wp3-exact-external-proof-outcome/wp3b-result.md:127` — Nim
  external-subject precedent: honest `verified=0/41` (§4 status principle)
- `docs/spec/change_governance_contract.md:32,:43-51` — `CleanupSemantics` axis (§4
  escalation path)
- `tests/fixtures/rust/axiom_loop_probe/` holds the measured charon 0.1.281 fixture for bounded loops and structural recursion (v1.91, issue #985) with five admitted subjects and three negative controls
- `experiments/serde-json-c2-recursion-limit-2026-12-28/` records the serde_json C2 recursion-limit concrete target declaration together with the machine outcome (v1.91, issue #985)
- `tests/fixtures/rust/axiom_generic_probe/` holds the measured charon 0.1.281 fixture for trait impl admission, generic monomorphization and interprocedural calls (v1.95, issue #983): the default extraction `axiom_generic_probe.llbc` and the monomorphized extraction `axiom_generic_probe_mono.llbc`
- `docs/spec/replay_evidence_policy.md` — G1/G2 replay-evidence admission contract
  (three-question separation; G1 conditions + attribution rule + marker-as-signal rule;
  G2 wording rule; `pinnedChannel` decision; INV-10 determinism-vs-validity separation;
  no-new-surface) (§4)

---

## Separate negative source-witness lane (ADR-0127, #1784)

The explicit `source-witness` lane in `docs/spec/source_witness_contract.md` is
not an addition to the certified subset above. It uses Kani only to generate a
candidate and independently replays the exact input with Cargo; it does not
admit new LLBC grammar, change `DECISION-0830`, require Aeneas, or produce a
positive Rust proof/certificate. Its only terminal outcomes are a bounded
replay-confirmed DISPROVED or INCONCLUSIVE/UNKNOWN. ADR-0030 U1–U4 remain open
as stated there; in particular this lane does not close the Rust TCB/readiness
rows or declare a rust-decimal `vks_rust` target.
