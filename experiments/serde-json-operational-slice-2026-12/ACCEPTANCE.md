# ACCEPTANCE — serde_json operational slice (Stage 1)

- **Date**: 2026-12-04
- **Branch**: `feat/serde-json-operational-slice`
- **Base**: execution base `origin/main` = `358f8812d08692caf9927a56975735679bc14697`; rebased onto then-current `origin/main` after evidence generation. The rebase did not change the `src/` tree; `bin/ax --check-provenance` remained OK.
- **Status**: observation evidence only. No `src/` change, no product certificate claim, no merge.
- **Subject**: serde_json (Rust crate) v1.0.154 at `f51fa15a7015c7d02817a46d2db44c899a0016e8`.
- **Scope**: Stage 1 operational pipeline — positive `is_escape`, fail-closed `is_f64`, and target-addressability probes.

## 0. 7-field identity

- PROJECT_UNDER_TEST: serde_json (Rust crate) v1.0.154, default features; subject `/tmp/axiom-serde-json`
- REVISION: `f51fa15a7015c7d02817a46d2db44c899a0016e8`; tree `a428bd2128316e398abdf3eec298a208833adf3c`; subject manifest 95 files
- AXIOM_REVISION: branch base `358f8812d08692caf9927a56975735679bc14697` (origin/main)
- CONFIG: `AXIOM_STATE_DIR` / `AXIOM_PROVE_VAULT_DIR` per case; `CARGO_NET_OFFLINE=true`; `GITHUB_TOKEN` via `gh auth token`; local evidence ledger per state
- TOOLCHAIN_ID: Nim 2.2.10; Lean 4.33.0 (`d8b18978322de05a8f3dba51ef03cf5461676c17`); Z3 4.13.3; charon `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`; rustc measured `1.100.0-nightly (923c95cdf 2026-09-16)` in the lane identity
- SCOPE: positive `serde_json::read::is_escape`; fail-closed `serde_json::number::Number::is_f64`; addressability probes for `<impl>` and bare `is_f64`
- EXPERIMENT_ID: `serde-json-operational-slice-2026-12`

## 1. Preconditions

The Axiom binary was rebuilt from the branch base:

```text
make build
AXIOM_PROVENANCE: OK — embedded BuildSourceHash == live src tree (vs1-tree-hash/1:-6003781594417816026)
```

Lean oleans are a real preflight precondition for this lane. During setup, before `lake build`, the lane refused issuance with:

```text
[AXIOM][rust-lane] preflight: Lean oleans not built: missing /home/wintr/axiom-prb/proofs/.lake/build/lib/lean/IR/AxiomIRExpr.olean — run `lake build` in proofs/ before `ax prove`
```

Then `cd proofs && lake build` completed (21 jobs). The final judged runs below were executed after that build. The pre-build observation is a setup prerequisite, not a retained run artifact.

## 2. Command and environment

The complete case runner is [`run.sh`](run.sh). It performs four fresh-state runs and records stdout, stderr, exit code, target, subject-manifest summary (file count, pre/post hash, equality), scope-lock hash, trajectory, identity sidecar, and vault artifacts.

```bash
experiments/serde-json-operational-slice-2026-12/run.sh
```

Recorded environment (`runs/environment.json`):

```json
{
  "utc": "2026-12-04T11:38:28Z",
  "subject": "/tmp/axiom-serde-json",
  "subject_head": "f51fa15a7015c7d02817a46d2db44c899a0016e8",
  "subject_tree": "a428bd2128316e398abdf3eec298a208833adf3c",
  "module_read_sha256": "523eec008a92c1be499978ee96bce7a8dc7d6ddff9a63b5ed404c19d01fb953a",
  "module_number_sha256": "5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073",
  "cargo_manifest_sha256": "1c5c474736f7bd3064b6ea5aa3096da32149edf73a38831bb5f4ae65728016d5",
  "cargo_lock_sha256": "719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3",
  "axiom_provenance": "AXIOM_PROVENANCE: OK — embedded BuildSourceHash == live src tree (vs1-tree-hash/1:-6003781594417816026)",
  "nim": "Nim Compiler Version 2.2.10 [Linux: amd64]",
  "lean": "Lean (version 4.33.0, x86_64-unknown-linux-gnu, commit d8b18978322de05a8f3dba51ef03cf5461676c17, Release)",
  "z3": "Z3 version 4.13.3 - 64 bit",
  "charon": "0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)"
}
```

The script writes the subject `Cargo.lock` from `inputs/Cargo.lock` (sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`) before each case and restores the original file after the case. The subject pre-manifest equals the post-manifest for every case.

## 3. Results

### 3.1 `escape` — positive control

```text
EXIT=0
[AXIOM][rust-lane] verified: serde_json::read::is_escape → /home/wintr/axiom-prb/experiments/serde-json-operational-slice-2026-12/vault_escape/39dacdaedb5f19cd96fdcd989256bb00878bf6f5ba3eb25d5e78f136ebdb0f7c.json
[AXIOM][rust-lane] coverage: total=2134 addressable=1 guardAttempted=0 verified=1 unknown=0 error=0
[AXIOM][rust-lane] addressability: named=394 skipped=1740 (no-name-path=296, non-ident-element=4, impl-not-penultimate=102, impl-owner-unaddressable=21, impl-owner-malformed=1317)
[AXIOM][rust-lane] done: verified=1/1 failed=0 unknown=0 error=0
```

Certificate semantic fields (`runs/escape/cert_semantic.json`):

```json
{
  "functionName": "serde_json::read::is_escape",
  "irHash": "39dacdaedb5f19cd96fdcd989256bb00878bf6f5ba3eb25d5e78f136ebdb0f7c",
  "kernel": true,
  "leanSourceHash": "a02f54f9198f8cb6fa0a5622ffc60f407913f0e43b1b34a6061baa747352416b",
  "propositionHash": "b782686f5e472094358f8871338b08a258efa36df316ebe80267cb32c2bf251f",
  "reason": "uap-lean-verified",
  "solverResultDigest": "sha256:857da2b8a52a961db5c7b5dbea70194371218efc4c5048e3fbd483d794cd7095",
  "status": "certLeanVerified",
  "toolchainFingerprint": "f251e5c70ef4e82a3fdc8bec8107ce6f852bb821a067e26a2b9081de8491c4c2",
  "trusted": true,
  "verificationTier": "lean-verified"
}
```

The certificate also records `sourceHash` `3b46b36d3a8cebc2055f5934e89adb28b37ff45fb3dc635af35f73210f2f38d5`, `fingerprint` `553c7280ca66dfe2d5ca96f858342b12ddf9b5f7d8a42127da1ff40449f012e3`, and `inputHash` `sha256:ee9b434eafb13e58d2560cb78b324134657cb140e094fab95f4fcb8a74fab76d`.

**Certificate scope — Lean model verified; Rust-to-model translation assumed; VKD not claimed.** `certLeanVerified` here is a Lean-only model proof: the checked proposition is a theorem about the rendered canonical model. No Z3, CHC, CEGAR, or k-induction ran (`solverInvocation.engine=lean`, `solverMeta.z3Executed=false`, no top-level `smtlib2`); the Rust → LLBC → canonical translation is recorded at the declared trust boundary and assumed, not proven; and Lean-only evidence is not VKD-admissible — VKD requires both `solverProved` and `translationProved` (`docs/spec/evidence_calculus.md` I3). This certificate is therefore neither dual assurance nor a whole-function Rust correctness claim; it is the Stage 1 operational evidence recorded in this document.

Certificate file sha256 is recorded below: `c18bf7cd467bccc108cadb8a78647a1cde3c7affc6e1c26c6b5fe902d19245f0`.

Identity sidecar sha256 is recorded below: `af2b783f11518ce0d7cc728170f6c0efaed5abe00f91690cebc6b67936266f8a`.

Trajectory sha256 is recorded below: `dadc6a09afd6ebfa5b766c9b04a5a959dc076e2a12aeb4e1abf1e41c6d524b76`.

### 3.2 `escape_cold` — cold repeat

```text
EXIT=0
[AXIOM][rust-lane] verified: serde_json::read::is_escape → /home/wintr/axiom-prb/experiments/serde-json-operational-slice-2026-12/vault_escape_cold/39dacdaedb5f19cd96fdcd989256bb00878bf6f5ba3eb25d5e78f136ebdb0f7c.json
[AXIOM][rust-lane] done: verified=1/1 failed=0 unknown=0 error=0
```

Certificate semantic fields are byte-identical to `escape` (`runs/escape_cold/cert_semantic.json`, sha256 `9927688be91f99c10bdf3fa03d058e568bcf82150848b8d6626fcef228800131`). The certificate file itself is not byte-identical: sha256 `be8f1da3ea077f5daae788ee1190717f446e89712b0dced955b2b4986c4e1223` versus `c18bf7cd…`. The differing fields are execution/journal identity (`attestation.journalRef`, `attestation.signature`, `evidenceId`, `executionContractDigest`, `identityDigest`, `provenance`, `trustCommitId`, `canonicalKaa.executionIdentity`); `irHash`, `propositionHash`, `leanSourceHash`, `solverResultDigest`, `toolchainFingerprint`, `fingerprint`, and `inputHash` are identical. This is the same artifact-identity boundary recorded by the earlier escape slice; byte identity of the certificate is not claimed.

The auxiliary proof artifact `049b9c0c…json` is byte-identical across both runs (sha256 `0ce296ac3dd0a71e48548a0f421d5542180296a99b5acef339d93dd7c009525e`). The `manifest.json` and `skreport-identity.json` differ because they carry run-local execution identity.

### 3.3 `is_f64` — fail-closed

```text
EXIT=1
[AXIOM][rust-lane] coverage: total=2134 addressable=1 guardAttempted=0 verified=0 unknown=1 error=0
[AXIOM][rust-lane] addressability: named=394 skipped=1740 (no-name-path=296, non-ident-element=4, impl-not-penultimate=102, impl-owner-unaddressable=21, impl-owner-malformed=1317)
[AXIOM][rust-lane] done: verified=0/1 failed=0 unknown=1 error=0
```

The `skReport` target entry is preserved verbatim in `runs/isf64/ax_prove_trajectory.jsonl`:

```json
{
  "name": "serde_json::number::Number::is_f64",
  "status": "unknown",
  "reason": "out-of-subset grammar (fail-closed): out-of-scope subject grammar — fail-closed UNKNOWN (not verified, not an internal error): generic parameter 'regions' outside the closed v1 grammar (monomorphic only)"
}
```

No certificate was issued. The identity sidecar was measured (sha256 `63042e825a1ddec54efab2d18cfab1c3d669c49ea61d0fc7702b2a42666b7cea`), but its target status is `unknown`.

The `is_f64` spec entry in `axiom.specs.json` is an intentional Stage 1 probe (`post: "result == false"`), not a proposition about `is_f64` and not a certificate input. It is chosen so any unexpected reach yields a non-verified outcome; Stage 2B replaces it with the real variant-semantics proof.

### 3.4 Addressability probes

`serde_json::number::<impl>::is_f64`:

```text
EXIT=3
[ERROR] action_interpreter_cli: [ERROR] [AXIOM] --target serde_json::number::<impl>::is_f64 resolved to no extraction targets (NotFound or Ambiguous). The rust lane requires exactly one match; 0 matches = NotFound, >1 = Ambiguous. Refusing an implicit verification run on an unresolved target.
```

`is_f64` (bare):

```text
EXIT=3
[ERROR] action_interpreter_cli: [ERROR] [AXIOM] --target is_f64 resolved to more than one extraction target (Ambiguous): serde_json::value::Value::is_f64, serde_json::number::Number::is_f64. The rust lane requires exactly one match; 0 matches = NotFound, >1 = Ambiguous. Refusing an implicit verification run on an unresolved target.
```

Both addressability cases had `pre==post` subject manifests and no certificate. They are addressing observations, not verification results.

## 4. Subject integrity

- The subject pre/post manifest is identical for all four cases: sha256 `e159118571ca3e4791c08461eb9632f82806dcb986b2f394825fdb1cc9a441d2` (95 files).
- The subject `Cargo.lock` sha256 is `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`; the file is restored after each case.
- The scope lock copied into each state is byte-identical to its input:
  - `escape` / `escape_cold`: `5bfd7c50a373e1bf21c927c37c350ee5e1a2d69fb5209d6a49f353f5fccea7cf`
  - `is_f64`: `12cadc1f612f2fad36a51cebc804e03f7eb0eb170a14e8fab26915a0f465d3c2`

## 5. Stage 1 judgment

Observed, not inferred:

| criterion | observation |
|---|---|
| positive verification | `is_escape` → `certLeanVerified`, `trusted=true`, `kernel=true` |
| cold semantic reproduction | `escape` and `escape_cold` verification fields identical |
| fail-closed out-of-subset target | `is_f64` → `unknown`, reason verbatim above; no certificate |
| target addressing | exact structured name resolves; `<impl>` and bare name are refused with exit 3 |
| subject integrity | pre==post manifests; Cargo.lock in==out |

Stage 1 therefore passes the observed operational criteria. It does **not** establish a Stage 2 semantic claim, a product certificate for `is_f64`, or a C3 contradiction; the `is_escape` certificate remains Lean-only, with the Rust-to-model translation assumed and VKD not claimed (§3.1).

## 6. Follow-up

Stage 2A (contract amendment + `cargoFeatures` identity + C3 pre-registration) and Stage 2B (2B-0 extraction gate → 2B-1 `Dog::speak` → 2B-2 tag/switch/meta → 2B-3 variant proof + C3 adjudication) are not started by this record.