# serde_json operational slice — Stage 1 observation (2026-12-04)

> **Status**: execution evidence record. Observation only; no `src/` change, no product claim, no merge.
> **Branch**: `feat/serde-json-operational-slice` (execution base `origin/main` `358f8812d08692caf9927a56975735679bc14697`; rebased onto then-current `origin/main` after evidence generation — `src/` tree unchanged, provenance OK)
> **Experiment**: [`experiments/serde-json-operational-slice-2026-12/`](../../experiments/serde-json-operational-slice-2026-12/ACCEPTANCE.md)

7-field identity (values measured in the experiment):

- PROJECT_UNDER_TEST: serde_json v1.0.154, default features (`/tmp/axiom-serde-json`)
- REVISION: `f51fa15a7015c7d02817a46d2db44c899a0016e8`; tree `a428bd2128316e398abdf3eec298a208833adf3c`
- AXIOM_REVISION: `358f8812d08692caf9927a56975735679bc14697`
- CONFIG: fresh per-case state/vault; `CARGO_NET_OFFLINE=true`; token via `gh auth token`; local evidence ledger
- TOOLCHAIN_ID: Nim 2.2.10; Lean 4.33.0; Z3 4.13.3; charon `0.1.281`; lane rustc `1.100.0-nightly`
- SCOPE: `serde_json::read::is_escape` positive; `serde_json::number::Number::is_f64` fail-closed; target-addressability probes
- EXPERIMENT_ID: `serde-json-operational-slice-2026-12`

## Observed verdicts

| case | exit | result |
|---|---:|---|
| `escape` | 0 | `serde_json::read::is_escape` → `certLeanVerified`, `trusted=true`, `kernel=true` |
| `escape_cold` | 0 | same semantic certificate fields as `escape` |
| `is_f64` | 1 | `unknown`: `generic parameter 'regions' outside the closed v1 grammar (monomorphic only)`; no certificate |
| `<impl>` target | 3 | no extraction target (NotFound/Ambiguous) |
| bare `is_f64` | 3 | ambiguous between `serde_json::value::Value::is_f64` and `serde_json::number::Number::is_f64` |

Subject pre/post manifests are identical in all cases (95 files, sha256 `e159118571ca3e4791c08461eb9632f82806dcb986b2f394825fdb1cc9a441d2`). The subject `Cargo.lock` is restored and has sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`.

The positive certificate carries `irHash` `39dacdaedb5f19cd96fdcd989256bb00878bf6f5ba3eb25d5e78f136ebdb0f7c`, `propositionHash` `b782686f5e472094358f8871338b08a258efa36df316ebe80267cb32c2bf251f`, `leanSourceHash` `a02f54f9198f8cb6fa0a5622ffc60f407913f0e43b1b34a6061baa747352416b`, and `solverResultDigest` `sha256:857da2b8a52a961db5c7b5dbea70194371218efc4c5048e3fbd483d794cd7095`. Certificate bytes are not reproducible across runs (execution/journal identity differs); the semantic fields are identical.

## Scope boundary

This record does not adjudicate C3, does not verify `is_f64`, and does not create a product certificate. It establishes only the Stage 1 pipeline observations. Stage 2A/2B remain the next workstream.