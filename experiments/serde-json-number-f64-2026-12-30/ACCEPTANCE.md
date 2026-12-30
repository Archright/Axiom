# ACCEPTANCE - serde_json Number::from_f64 / Number::as_f64 f64 contract outcome record (2026-12-30, issue #984 AC2 v2.10)

- **Status**: outcome record only for the real serde_json targets (no product certificate, no proof claim for the ADT bodies). The f64-level model lemmas are proved in `tests/unit/test_rust_f64_is_finite.nim` suite v2.10 on the measured fixture subjects.
- **Issue**: #984 acceptance criterion 2 (a representative `Number::as_f64`/`from_f64` behavior can be stated as a spec).
- **Subject**: serde_json v1.0.154 at commit `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree `a428bd2128316e398abdf3eec298a208833adf3c`, default features, `Cargo.lock` sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`.
- **Branch**: `feat/rust-f64-number-ac2` (base `origin/main` `8f49571b436d5b72a240309da4e711d3beeb947e`).
- **Toolchain**: Nim 2.2.10; Lean 4.33.0; Z3 4.13.3; charon `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`.
- **Binary**: `bin/ax` built from this branch with `make build` (`AXIOM_PROVENANCE: OK`, `vs1-tree-hash/1:5534041104487465562`).

## Declared targets

1. `serde_json::number::Number::from_f64` (`src/number.rs:183-200`, `pub fn from_f64(f: f64) -> Option<Number>`, signatureHash `b087390fe50278f473a5753924aaa4e6ff44a80d29f5af45ad3031126b2ebff9`), lock `inputs/verification_scope.from_f64.lock` (`vksRust = 1`), specRef `axiom.specs.json#serde_json::number::Number::from_f64` (post `is_finite(f)`: the closed grammar can state the f64 acceptance predicate of the guard).
2. `serde_json::number::Number::as_f64` (`src/number.rs:162-170`, `pub fn as_f64(&self) -> Option<f64>`, signatureHash `c62628333228ee98de7adae22ddbc225805e3bf52321ed64e5351e105324ffcc`), lock `inputs/verification_scope.as_f64.lock` (`vksRust = 1`), specRef `axiom.specs.json#serde_json::number::Number::as_f64` (prose formalization intent: the `Option<f64>` payload projection and runtime integer-to-f64 casts are outside the closed grammar).

## Machine outcome (verbatim)

Run command (per target, see `run.sh`):

```text
AXIOM_STATE_DIR=experiments/serde-json-number-f64-2026-12-30/state_<target> \
AXIOM_PROVE_VAULT_DIR=experiments/serde-json-number-f64-2026-12-30/vault_<target> \
AXIOM_CHARON_BIN=/home/wintr/.local/bin/charon CARGO_NET_OFFLINE=true \
  bin/ax prove --project /tmp/axiom-serde-json --target <symbol>
```

Recorded outputs in `runs/<target>/`: `exit_code.txt` (`1`), empty `stdout.txt`, `stderr.txt` (coverage and addressability lines), `ax_prove_trajectory.jsonl` (report entry), empty `vault_files.txt` (no certificate).

### from_f64

- target status: `unknown`
- reason (verbatim, the producer em dash recorded as ASCII hyphen): `out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return adt core::option::Option<serde_json::number::Number>); spec 'post' decoded (sort bool, prop); body: out-of-subset subject grammar - fail-closed UNKNOWN (not verified, not an internal error): rvalue kind 'Aggregate' outside the boolean Switch collapse (Use/BinaryOp/Discriminant/UnaryOp)`
- coverage: `total=2134 addressable=1 guardAttempted=0 verified=0 unknown=1 error=0`
- interpretation: the signature is admitted; the closed-grammar post `is_finite(f)` decodes to a bool proposition; the body fails closed at `Aggregate` (Option/struct/variant construction).

### as_f64

- target status: `unknown`
- reason (verbatim): `out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return adt core::option::Option<f64>); spec 'post' NOT expressible in the closed grammar: spec 'post' references unknown identifier 'as_f64' (neither 'result' nor a declared subject parameter) - fail-closed; body: out-of-subset subject grammar - fail-closed UNKNOWN (not verified, not an internal error): place kind 'Projection' outside the closed v1 grammar (plain locals only outside the checked-add pattern)`
- coverage: `total=2134 addressable=1 guardAttempted=0 verified=0 unknown=1 error=0`
- interpretation: the signature is admitted; the prose Option payload post is not expressible in the closed grammar; the body fails closed at the payload `Projection` place.

## Proven f64-level model lemmas (v2.10)

The measured fixture `tests/fixtures/rust/axiom_f64_probe/` adds three subjects (145 functions, 144 specs).

- `number_from_f64_is_some_f` models `Number::from_f64(f).is_some() == f.is_finite()`. Sidecar post: `result == is_finite(x)`. Real Lean kernel: accepted; `result == true`, `result == false` and `is_finite(x)` refused.
- `number_as_f64_float_f` models the `N::Float(n) => Some(n)` branch preserving the exact f64 bits. Sidecar post: `to_bits(result) == to_bits(x)`. Real Lean kernel: accepted; `result == x`, `is_finite(result)` and `is_nan(result)` refused.
- `number_from_f64_then_as_f64_f` models the finite `from_f64` then `as_f64` round-trip (non-finite `None` modeled as `0.0`). Sidecar post: `(is_finite(x) && to_bits(result) == to_bits(x)) || (!is_finite(x) && result == 0.0)`. Real Lean kernel: accepted; `to_bits(result) == to_bits(x)`, `result == x` and `result == 0.0` refused; invariant `is_finite(result)` accepted.

All three agree byte-for-byte on both INV-4 legs (`eaAgree`) and round-trip byte-stably on the wire.

## Honest limits

No certificate is issued for the real serde_json targets. `Option`/variant construction (`Aggregate`), payload projection (`Projection`), the integer `as_f64` branches (runtime `u64 as f64` / `i64 as f64`, roundTiesToEven) and `float_roundtrip` decimal parsing remain outside the closed subset. The narrow lemmas proved here are f64-level models of the two branches, matching the AC2 allowance for a narrow lemma.
