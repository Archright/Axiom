# ACCEPTANCE - serde_json C3 / C4 / C8 feature-pair comparison outcomes (2026-12-28, issue #982 v1.94)

- **Status**: outcome record only. No product certificate for C4 or C8, no proof of the C3 / C4 / C8 predicates beyond the recorded machine outcomes.
- **Issue**: #982 acceptance criterion 3 (C3, C4 and C8 can each be stated and run as feature-pair comparisons with both outcomes recorded).
- **Subject**: serde_json v1.0.154 at commit `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree `a428bd2128316e398abdf3eec298a208833adf3c`, `Cargo.lock` sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3` (unchanged before and after the runs).
- **Branch**: `feat/rust-982-feature-pair` (base `origin/main` `9a0289308099124a786cc1daf0ab514f9521e6df`).
- **Toolchain**: Nim 2.2.10; Lean 4.33.0; charon `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`; rustc nightly-2026-09-17.
- **Product change**: none (`src/` untouched). The feature dimension itself landed earlier: declared `features` in the scope lock (v3, 2026-12-04), the cross-feature output-root refusal (PR #1328) and the marker-conditional certificate feature declaration `featureScopeContract: "cargofeatures-v1"` plus sorted `cargoFeatures` (PR #1371). This slice adds the declared feature-pair statements, the per-configuration runs, the comparator records and the documentation.

## Machine-readable record

`experiments/serde-json-feature-pair-2026-12-28/feature-pairs.json` (`schemaVersion: axiom.feature-pair-comparison.v1`) is the single index: for each of C3, C4 and C8 it stores the target, the stated predicate and domain, the witness observations, the left and right lock paths and feature sets, both lane outcomes (status, exit code, reason, `identityBundleDigest`, `coverage.total`, `cargoFeatures`, `rustTargetsSha256`, subject and toolchain bindings) and the comparison record with its sha256.

## Feature-pair declarations

Each lock under `inputs/` is the Stage 2B lock with one declared target and `vksRust = 1`; the right-hand locks add the declared feature token in `rust_targets[0].features`.

- **C3**: target `serde_json::number::Number::is_f64` (`src/number.rs`, signatureHash `b37d4eac...`), post `result == (self == 2)` (Stage 2B tag predicate). Left `verification_scope.c3.default.lock` (default features), right `verification_scope.c3.arbitrary_precision.lock` (`["arbitrary_precision"]`).
- **C4**: target `serde_json::de::Deserializer::f64_from_parts` (`src/de.rs`, signatureHash `ede5b32c...`), prose post stating the round-trip pair over the cfg-split bodies at `src/de.rs:623-672` (default POW10 multiply/divide vs `float_roundtrip` lexical concise float). Left `verification_scope.c4.default.lock`, right `verification_scope.c4.float_roundtrip.lock` (`["float_roundtrip"]`). Formal floating-point semantics stay tracked by #984.
- **C8**: target `serde_json::de::Deserializer::parse_any_number` (`src/de.rs`, signatureHash `49f8be19...`), prose post stating the overflow feature-monotone pair over the cfg-split bodies at `src/de.rs:932-953`, domain out-of-range JSON number literals whose finite f64 conversion overflows (witness `1e1000`), predicate: default `Err(NumberOutOfRange)` implies `arbitrary_precision` `Ok(Number)` with `as_f64() == None`. Left `verification_scope.c8.default.lock`, right `verification_scope.c8.arbitrary_precision.lock` (`["arbitrary_precision"]`).

## Lane outcomes (verbatim)

Each run used a fresh state and vault root, the lock copied to `<state>/data/verification_scope.lock`, `CARGO_NET_OFFLINE=true`, pinned charon, and `ax prove --project /tmp/axiom-serde-json --target <symbol>`. Outputs are under `runs/<pair>/` (`exit_code.txt`, `stdout.txt`, `stderr.txt`, `ax_prove_trajectory.jsonl`, `payload.json`, `skreport-identity.json`; the default C3 certificate is `runs/c3.default/cert_is_f64.json`).

| Pair | Left | Right |
|---|---|---|
| C3 | status `verified`, exit 0, one certificate (`cargoFeatures: []`, `featureScopeContract: "cargofeatures-v1"`, irHash `10de965f...`), coverage total 2134, `identityBundleDigest` `07249b88...` | status `unknown`, exit 1, empty vault, coverage total 2301, `identityBundleDigest` `4e412f06...` |
| C4 | status `unknown`, exit 1, empty vault, coverage total 2134, `identityBundleDigest` `d13b2b94...` | status `unknown`, exit 1, empty vault, coverage total 2598, `identityBundleDigest` `324375a0...` |
| C8 | status `unknown`, exit 1, empty vault, coverage total 2134, `identityBundleDigest` `09414f19...` | status `unknown`, exit 1, empty vault, coverage total 2301, `identityBundleDigest` `821b6c88...` |

Reasons (verbatim, em dash recorded as the ASCII sequence in the JSON):

- C3 right: `out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return bool); spec 'post' decoded (sort bool, prop); body: out-of-scope subject grammar -- fail-closed UNKNOWN (not verified, not an internal error): rvalue kind 'Ref' outside the boolean Switch collapse (Use/BinaryOp/Discriminant/UnaryOp)`
- C4 left and right, C8 left and right: `out-of-subset grammar (fail-closed): out-of-scope subject grammar -- fail-closed UNKNOWN (not verified, not an internal error): named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)`

## Comparison records

`build/skreport_compare_tool` (the test driver over the single comparator `compareSkReports`, `src/core/utils/skreport_comparison.nim`, `axiom.skreport-comparison.v3`) was run on each pair with both subject and state roots so the anchors are re-measured. Records are `comparisons/compare_c3.json`, `compare_c4.json`, `compare_c8.json`; their sha256 values are stored in `feature-pairs.json`.

All three records agree: verdict `not_equal`; axes `identity: not_equal`, `structure: not_equal`, `reason: equal`; notes: left and right re-measurement all 4 anchors match the recorded declarations, `identity: bundle section 'claim' differs`, `structural: value differs at $.coverage.total`. The `claim.cargoFeatures` arrays are `[]` vs `["arbitrary_precision"]` (C3, C8) and `[]` vs `["float_roundtrip"]` (C4), so the same target under two feature sets produces two distinct identities and no silent overwrite.

## Runtime witness and Cargo cfg readback

- `witness/run.sh` (`witness/main.rs`, throwaway locked offline Cargo harness, three identical executions per feature set) produced `runs/witness-2026-12-28.json`:
  - C3 `is_f64` on `18446744073709551616`: `true` under default and `float_roundtrip`, `false` under `arbitrary_precision`.
  - C4 round-trip of `51.248178375505404`: input bits `40499fc44f1b2f60`; default and `arbitrary_precision` return `40499fc44f1b2f61`; `float_roundtrip` returns `40499fc44f1b2f60`.
  - C8 `1e1000`: `error` under default and `float_roundtrip`; `ok_number_none` under `arbitrary_precision`.
- `runs/cargo-cfg-2026-12-28.json` (`cargo rustc --lib --locked --offline [--features X] -- --print cfg`): default enables `default`, `std`; `arbitrary_precision` adds `arbitrary_precision`; `float_roundtrip` adds `float_roundtrip`. The declared `claim.cargoFeatures` records the explicit tokens, not the resolved feature set.

## Judgment

C3, C4 and C8 are each stated as a feature-pair comparison (target, feature pair, predicate, domain, witness) and each was run under both declared feature sets with both outcomes recorded, the comparator verdict recorded and the runtime witness reproduced. The C3 default side mints one feature-scoped certificate; the C3 `arbitrary_precision` side and both C4 and C8 sides fail closed and mint none. These are outcome records, not formal proofs: C4 round-trip semantics stay tracked by #984; the C8 predicate is stated in prose; the C4 and C8 targets fail closed at the named lifetime parameter in the deserializer impl block. The acceptance criterion of issue #982 is met as written.

Subject integrity: the subject `Cargo.lock` sha256 is unchanged before and after the runs (`719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`).
