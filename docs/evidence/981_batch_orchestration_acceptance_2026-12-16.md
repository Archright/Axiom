# #981 batch orchestration acceptance evidence (2026-12-16)

Scope: the landed Rust batch-orchestration contract (`docs/spec/productization_contract.md` §10.8) and its implementation. Contract PR #1239 merged as `afedf41b67e142945cb1f73b9243d390e3a86100` on 2026-12-12T21:18:43Z. Implementation PR #1243 merged as `ae08ea5a880e243e409da6740816f91572cd9ebf` on 2026-12-13T03:05:42Z. Both are ancestors of the evidence base `main` `7011c298d0da3bb1d0b4abecfb1f3f6ea42c250f`.

This is a read-only acceptance observation on an isolated WSL Ubuntu-24.04 host. It does not modify source, scope locks, specifications, workflow files, or GitHub state other than the issue close. It is not a #980 epic close, not a readiness GO, and not a whole-crate proof.

## 1. Supply and method

- Binary: CI artifact `16968482717` from successful main push run `49732417057` on `7011c298`. Artifact archive SHA-256 `f1af873dec11effe9f1acdc6411c7988e3e07c4db12795c0235c1fff0ca87eba`; run-manifest SHA-256 `93ea63be3b72dac42884136094a1988714cff0783fa4f65d84f8af750ae2d19e`; `bin/ax` SHA-256 `5c11c2021d932d864f883bcd85c6877b8d482ee48cc39ee3fdb0e85c355ac075`.
- Provenance: embedded `BuildSourceHash` equals the live source tree (`vs1-tree-hash/1:7114286401345987662`). The generated `build_env.nim` was absent, so that identity axis was skipped. No signed attestation was verified, and this is not a signed release bundle.
- Toolchain: Lean 4.33.0 (`d8b18978322de05a8f3dba51ef03cf5461676c17`), Z3 4.13.3, Charon 0.1.281 (`7980165091...`), Rust/Cargo `1.100.0-nightly (923c95cdf 2026-09-16)`, Nim 2.2.10. Lean proof objects were built offline from the same `proofs/` sources.
- Subject: serde_json v1.0.154 at `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree `a428bd2128316e398abdf3eec298a208833adf3c`, default Cargo features. Subject `Cargo.lock` SHA-256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`.
- Declared manifest: a temporary per-run scope lock selecting exactly three already-adopted bindings from the committed experiments: `serde_json::read::is_escape`, `serde_json::number::Number::is_f64`, and `serde_json::number::Number::is_u64`. No new specification, claim, or requirement was authored. This manifest was never committed.

## 2. Positive baseline, resume, and clean rerun

The command was `bin/ax prove --project <subject>` with no `--target` and a fresh state/vault/local-git ledger. Baseline and clean runs were cold; the resume run reused the baseline state.

| Measurement | Expected | Observed |
|---|---|---|
| Baseline exit | 0 | 0 |
| Baseline coverage | 3 addressable, 3 verified | total 2134, addressable 3, verified 3, failed 0, unknown 0, error 0 |
| Baseline certificates and sidecars | 3 each | 3 Lean certificates, 3 separate per-target identity sidecars |
| Resume | exit 0, all 3 reused | exit 0, all 3 `reused: true`, nothing else in the report changed |
| Resume identities and locks | unchanged | claim identities, sidecar identity, scope lock, Cargo lock and local ledger head unchanged |
| Clean rerun | 3 verified without reuse | exit 0, 3 verified, no `reused` flags |
| Clean report | byte-identical after contract volatile stripping | identical, projection SHA-256 `786afb27098ec91d344d5799c76b89325f78aa4ec56171c197164cae1b0aea30`; raw report file bytes also equal |
| Clean per-target identity | equal | all three `(module, symbol, sourceHash, irHash)` tuples and sidecar bytes equal |
| Clean locks and subject | unchanged | scope lock `10e24c2f...` and Cargo lock `719920f5...` unchanged before and after each of the four runs; subject snapshot equal |

Claim identities fixed by the runs:

- `serde_json::read::is_escape`: `src/read.rs`, `sourceHash` `3b46b36d3a8cebc2055f5934e89adb28b37ff45fb3dc635af35f73210f2f38d5`, `irHash` `39dacdaedb5f19cd96fdcd989256bb00878bf6f5ba3eb25d5e78f136ebdb0f7c`.
- `serde_json::number::Number::is_f64`: `src/number.rs`, `sourceHash` `55eaece78dc9fdaeebf729867adb905e2661d648b9477b4ff0c7a5ef238148d6`, `irHash` `10de965fc10678a31e22b765dc27739f50f4b88acf7de649ae512ba531428039`.
- `serde_json::number::Number::is_u64`: `src/number.rs`, `sourceHash` `55eaece78dc9fdaeebf729867adb905e2661d648b9477b4ff0c7a5ef238148d6`, `irHash` `a00f077bedac3a4f936b2826dd2e2b44cd280d01e735f4053172cc561037ac49`.

Observed limits: raw certificate bytes and issuance `identityDigest` changed between the baseline and the clean rerun. The raw LLBC digest recorded by extraction also changed while the extracted source and claim tuples stayed equal; each certificate's `evidenceId` followed that digest. The report projection, claim identities, sidecar bytes, propositions, and model/toolchain evidence were equal. The full Cargo metadata check could not run offline because dev-only dependency `cc v1.11.3` was not cached; the frozen default build and all proof invocations succeeded without changing inputs.

## 3. Failure isolation control

The existing benign synthetic fixture `tests/fixtures/rust/axiom_rust_probe` was run twice in fresh isolated state with the same binary and toolchain. The positive-only manifest selected the already-adopted `axiom_rust_probe::add_u8` binding. The mixed manifest was the existing committed `data/verification_scope.lock`: one passing target, the replay-confirmed failing `axiom_rust_probe::add_u8_mutant`, and four cross-crate declared symbols absent from extraction.

The positive-only run returned exit 0 with one verified target and no failed, unknown, or error rows. The mixed run returned exit 1 with one verified, one confirmed failed, and four unknown rows. In both runs the single passing claim tuple was `tests/fixtures/rust/axiom_rust_probe/src/lib.rs`, `add_u8`, `sourceHash` `5079b1be...`, `irHash` `8fd2dae5...`; the two tuples were byte-for-byte identical.

The failing target's replay agreed at inputs 127 and 127: mutant result 255 against expected 254. The four `unknown` rows were missing-symbol (`not found in fun_decls`) cases, not grammar refusals. Both scope locks, `Cargo.lock`, and subject bytes were unchanged. The passing target's claim tuple did not change when the failing and unknown rows were present. Raw certificates and issuance `identityDigest` differed between separate issuances; the stable §10.8 claim identity was equal.

## 4. Real out-of-subset grammar control

One additional no-`--target` run used the committed AP manifest `experiments/serde-json-contradiction-2026-12/locks/verification_scope.ap_enum.arbitrary_precision.lock` and its sidecar `ap_enum.specs.json`. It selected the existing `serde_json::de::ParserNumber::visit` binding under `arbitrary_precision` on the same pinned subject.

Observed: exit 1; one row; `unknown` 1; verified 0; failed 0; error 0; issued certificates 0; report `axiom.report.v1` SHA-256 `15e5e4de1b6f10a8b227cc6dce15ac626df5179ad5983bbc95c19d98fa899a2e`. The exact reason is `out-of-subset grammar (fail-closed): out-of-scope subject grammar — fail-closed UNKNOWN (not verified, not an internal error): named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)`. Scope lock SHA-256 `bc8cf4eb...`, spec SHA-256 `fb77a444...`, `Cargo.lock` `192c7e55...`, and all 93 tracked subject files were byte-identical before and after. This shows the `unknown` (out-of-subset) versus `failed` distinction on a real serde_json declared-manifest row, with zero certificates.

## 5. What this establishes and does not establish

For #981, it establishes: one no-`--target` invocation over a multi-target declared manifest emits one report, one certificate and one separate identity sidecar per successful target; deterministic rerun and resume work; a failing target does not alter passing claim identities; and `unknown` is distinguishable from `failed` per row. The implementation and contract were already merged.

It does not establish: whole-crate serde_json verification; Rust-to-model translation proof; VKD; readiness GO; release-bundle acceptance; `#980` child semantics; or the `#980` feature-matrix/C1-C8 acceptance. Those remain in #980 and its children. The `unknown` rows in the mixed fixture were missing-symbol cases; the separate AP grammar control covers the real grammar-refusal case.

Local evidence roots (not repository artifacts): `C:\Users\wintr\AppData\Local\Temp\opencode\axiom-981-7011c298.aNeqG0d8` (baseline/resume/clean and `comparison.json`), `C:\Users\wintr\AppData\Local\Temp\opencode\axiom-981-proof-acceptance-7011c298.C605XCiD.json` (synthetic isolation), and `C:\Users\wintr\AppData\Local\Temp\opencode\axiom-981-ap-grammar-7011c298.uRFNo20j\summary.json` (grammar control).
