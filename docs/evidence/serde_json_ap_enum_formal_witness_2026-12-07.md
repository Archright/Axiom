# serde_json AP enum — formal-witness attempt (2026-12-07)

**Scope**: execute the preregistered formal-witness lane for
`SPEC-SERDE-AP-ENUM` at the exact witness `E::F(159.1f32)`: Kani/CBMC for the
deserialization half (B1), the pinned production replay for the serialization
half (B2), and a Miri cross-check. The lane terminal is **`INFEASIBLE`**:
CBMC exhausted the preregistered resource envelope at the first unwinding
bound. This is not a property verdict, not `INCONSISTENT`, and not
"no contradiction". No claim, state, report, or authority is changed; the
external replay claim remains the only evidence for `BUG_SUSPECTED`.

**Contract**: `docs/spec/formal_witness_lane_contract.md` (SHA-256
`52aba7072b9bddb24118be6bfcb3b1b3a867e4d3f8a814eb5738243e4a4e2f9c`).
**Branch**: `work/serde-ap-enum-formal-witness-2026-12-07`; branch base
`8b99a042`; PR base `db3c8847` (origin/main at PR creation).
**Runner**: `tools/verification/serde_ap_enum_formal_witness.sh` (SHA-256
`c1e3937a13afcbc14dfcd676c9ca8f8df797ca92bd49433c296eaeb744b65365`).

**Subject** (pinned, unchanged):

```text
commit f51fa15a7015c7d02817a46d2db44c899a0016e8
tree a428bd2128316e398abdf3eec298a208833adf3c
src/de.rs sha256 cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5
Cargo.lock sha256 192c7e551ae720b9aea72611d53f37006b0ff38bc54652dd9af13fc5b6cce5a7
pinned probe lock sha256 c4dc682cd3bdb3dd0112ab5e970cfb74a0c5ac22022b4e6465eef988bf2e74a4
```

Witness: `#[serde(untagged)] enum E { F(f32) }`, input `"159.1"`; features
`serde/derive` + `serde_json/arbitrary_precision`; no `float_roundtrip`.

## 1. Preregistration and terminal vocabulary

The contract fixes: B1 is the only formal obligation; B2 is execution
evidence; the unwinding ladder is `8, 16, 32, 64, 128, 256`; the timebox is 60
minutes per run; a non-unwinding failure is `INFEASIBLE`; no
`--no-unwinding-checks`, no stubs, no subject edits, and no post-hoc bound
additions. The contract's §4.6 classification uses the log **and** the JSON,
because Kani 0.68.0 has only `SUCCESSFUL`/`FAILED` terminal verdicts and
reports timeouts as `FAILED`.

`INFEASIBLE` means no verdict. It is never "no contradiction": the replay
claim at `6e99f6…` remains the evidence for `BUG_SUSPECTED`, and no formal
result is claimed.

## 2. Environment and tool identity

- Host: 31.4 GB physical memory; WSL2 was temporarily given 24 GB
  (`memory=24GB`, `swap=8GB`), 16 vCPU; the runner was launched with
  `ulimit -v 23000000` (23 GB virtual-memory cap). The temporary WSL setting
  is reverted after the evidence run.
- Kani `0.68.0` release bundle:
  `https://github.com/model-checking/kani/releases/download/kani-0.68.0/kani-0.68.0-x86_64-unknown-linux-gnu.tar.gz`
  (140,315,343 bytes; SHA-256
  `32e2b484d73ede0bbf64a2cf0879c4259422497d8aec4ee67d448de9ae7843d3`).
  `cargo install --locked kani-verifier --version 0.68.0` installed
  `cargo-kani` (SHA-256
  `7ee8c11ed96ed948be1683d5392d2d305afb26ae1c7159b2714a95a5636db1a9`);
  `cargo kani setup` selected rustc `nightly-2026-08-21` (1.100.0-nightly
  `8925ea358 2026-08-20`) and CBMC `6.11.0`.
- Bundled solver/tool hashes: `kani-compiler`
  `d627c15f3e46f2ffd95a08a2e16e0c1d7dbbe1cb7ee9c05d69a8bd14a4336b71`,
  `kani-driver`
  `a0f84272664e45a6b9f1ad7671c2e20aa4523676fb57f5310c18b0a359278a6d`,
  CBMC `6.11.0`
  `01ae2ae74a9dc5673631e42256f780393081650f4a22d6f4220566c0deb1643a`,
  Kissat `4.0.1`
  `53e430eed32027184b787e1450672e6ac40b3b806c13e1c3ea272232098fecab`.
- Miri `0.1.0 (923c95cdf5 2026-09-16)` on the pinned extraction toolchain
  `nightly-2026-09-17` (with `rust-src` and `miri` components).
- License posture: Kani is Apache-2.0 OR MIT; CBMC is BSD-4-Clause. The tools
  were executed locally from `/tmp/kani_home`, outside the repository; no
  binaries, caches, or license bundles were vendored or redistributed. The
  BSD-4 advertising clause is therefore not triggered. All runs used
  `CARGO_NET_OFFLINE=true`; the subject was never written.

## 3. Procedure

```sh
# one-time acquisition, outside the repository
cargo install --locked kani-verifier --version 0.68.0 --root /tmp/kani_install
export PATH=/tmp/kani_install/bin:$PATH
export KANI_HOME=/tmp/kani_home
cargo kani setup   # installs the pinned rustc and the bundle

# evidence run
ulimit -v 23000000
bash tools/verification/serde_ap_enum_formal_witness.sh \
  --subject /tmp/serde_determinism_audit/subject \
  --work /tmp/serde_ap_enum_formal_witness \
  --kani-home /tmp/kani_home \
  --kani-install-bin /tmp/kani_install/bin
```

The runner first reproduces B2 with
`bin/serde_ap_enum_replay_claim`, then runs Miri twice with separate target
directories (`MIRIFLAGS=-Zmiri-deterministic-floats`), then builds the
separate Kani package and runs the preregistered ladder.

The first runner execution completed B2, both Miri runs, and the bound-8 Kani
run. Its final assembly then stopped on `RUN_B_JSON: unbound variable`
because no confirmed bound existed. The bound-8 classification and raw
artifacts had already been written. The committed runner initializes
`RUN_B_JSON` and records `class` and `checks` separately; the result JSON in
Appendix A was assembled from the same raw artifacts by an assertion-checked
assembler (it checks the B2 claim fields, the byte-identical Miri stdout, the
probe/harness digests, and the artifact hashes). No measurement or raw
artifact was modified.

## 4. Observations

### 4.1 B2 — production replay observation

- Claim SHA-256
  `6e99f69f3d6072517b9020b2cb0b08af4b8bb528be0b3161b6d45eea7ad20f7f`
  (the same canonical claim as the accepted replay slice).
- `claim.outcome=clDisproved`, `solverEvidence=false`, `replayability=true`.
- `serialized_json=159.1`, `untagged_roundtrip=false`,
  `tagged_roundtrip=false`, `direct_f32_roundtrip=true`.
- The subject was clean before and after the producer run; the probe source
  SHA-256 is
  `9f84e0e707b42f1bc44e7466b07c4f9a23cbdcd2f8685b0f421a8e5facf3a6ef`.

B2 is execution evidence, not a proof. It supplies the serialization half
that the contract's hybrid B1 cannot cover (the `zmij` path is not
Kani-modellable; see §4.3).

### 4.2 Miri — deterministic cross-check

Two cold runs (separate `CARGO_TARGET_DIR`) exited 0 and produced
byte-identical stdout (SHA-256
`58f7bb6e7d1020c66fd5b1ce5985e5eb775801abf7565d32630eb0ca93fecc95`;
stderr SHA-256
`98ddd07b3cf0029e123d9d21f5d29ff294210a6afc283fa0604ae442068c4c81`):

```text
AXIOM_PROBE_BEGIN
direct_f32.roundtrip=true
untagged.json=159.1
untagged.roundtrip=false
untagged.error=data did not match any variant of untagged enum E
tagged.json={"type":"Float","data":159.1}
tagged.roundtrip=false
tagged.error=invalid type: map, expected f32
AXIOM_PROBE_END
```

Miri checks UB-freedom and execution behavior for this path only; it is not a
functional-correctness proof. The serialization path may use the `cfg(miri)`
branch in `zmij`, so Miri does not replace the B2 production observation.

### 4.3 B1 — Kani at preregistered bound 8 (INFEASIBLE)

Harness SHA-256
`910fa4c57fa14964e21b1ecd164c059dd0d7b2046de840bda977fc01a3c84844`;
package `serde-ap-enum-probe`, `src/lib.rs` with one `#[kani::proof]` calling
`serde_json::from_str::<E>("159.1")` and asserting `is_err()`; the pinned
probe lock and the exact subject path; no stubs, no source edits, no
`kani::any()`.

Command (inside the ladder):

```sh
cargo kani --manifest-path "$KANI_PKG/Cargo.toml" \
  --harness ap_enum_deserialization_fails --exact \
  --default-unwind 8 -Z unstable-options \
  --export-json ladder_8.json --harness-timeout 60m
```

Observation:

- Duration 1,674,211 ms (27.9 min); CBMC RSS reached ~22.7 GB against the
  23 GB virtual-memory cap.
- Kani log ends with `Out of memory`, `CBMC failed with status 6`,
  `VERIFICATION:- FAILED`.
- Kani JSON: `error_details[0].exit_status=exit_code_6`,
  `failed_properties_type=Other`, `verification_results.results[0].checks=[]`;
  `property_details` is "Could not extract property details due to
  verification failure"; CBMC stats are null.
- Log SHA-256
  `0186af36d4d6696167333751fa5a564490533258b230a90a94af7bc0bdeba69a`;
  JSON SHA-256
  `044db25be50973d392a1ef590596eacb7e1b7c5b77bb3fb2d7850a55e53e66d7`.
- The log shows the serde `Content` drop-glue recursion at iterations 8/9,
  but the run does **not** report the asserted property and does not produce
  a clean unwinding-assertion verdict. The final failure is CBMC resource
  exhaustion. Classification: `INFEASIBLE` (solver/resource), not
  `UNWINDING`, `INCONSISTENT`, or `FORMAL_REFUTED`.

Per contract §4.6 the ladder stops at the first non-unwinding failure, so
bounds 16–256 were not attempted in the preregistered run. A supplementary
exploratory check at bound 16 under a 12 GB cap also ended with
`Out of memory` / `CBMC failed with status 6`; it is not part of the terminal
classification and is not evidence of a property.

## 5. Terminal and mapping

- Terminal: **`INFEASIBLE`**; mapping: **`no-verdict`**;
  `formalVerificationComplete=false`.
- Not `INCONSISTENT`: B1 produced no property result and does not contradict
  B2.
- Not "no contradiction": `INFEASIBLE` is a no-verdict outcome. The replay
  claim remains the only evidence for `BUG_SUSPECTED`. `BUG_FOUND` remains
  unreachable: E1 is absent and the requirement record is
  `recordedDisclaiming`.
- No `ax prove` run, state field, report field, exit code, certificate, or
  gate is changed by this slice. Phase F (operational-state integration) is
  **not authorized**: `runOutcome.verificationComplete` is the raw
  completeness projection over units; a refuted proposition would be an
  unsatisfied unit, so it must not be flipped to `true`. Phase F still
  requires a product-contract amendment and a formal result to integrate.

## 6. Residual and follow-up

- Resource ceiling: bound 8 already consumes ~22.7 GB; the next preregistered
  bound is larger. The full public `from_str` path includes the untagged
  `Content` drop glue, and this host/timebox cannot complete the proof. A
  future attempt must be a **new preregistered experiment** on a
  larger-memory host and/or with a leaner faithful harness; it must not use
  `--no-unwinding-checks`, stubs, subject edits, or a lowered `--object-bits`
  for speed, and it must not treat `INFEASIBLE` as a negative result.
- Other formal tools (Haybale, Gillian-Rust, Aeneas, …) require a separate
  admission record; the Aeneas census already records unimplemented signature
  translation for this parse path. No tool was admitted outside its contract.
- The replay lane remains the only evidence for this target; the formal lane
  is closed at Phase E with `INFEASIBLE`.

## 7. Artifacts and hashes

| Artifact | SHA-256 / reference |
|---|---|
| Contract | `52aba7072b9bddb24118be6bfcb3b1b3a867e4d3f8a814eb5738243e4a4e2f9c` |
| Runner | `c1e3937a13afcbc14dfcd676c9ca8f8df797ca92bd49433c296eaeb744b65365` |
| Result JSON | `c5f360f41d5067d0521041f9b24aa0880614e7c23292eef7c1216909673d670f` |
| Kani release tarball | `32e2b484d73ede0bbf64a2cf0879c4259422497d8aec4ee67d448de9ae7843d3` |
| Subject commit/tree/module/lock | see the header |
| Probe source | `9f84e0e707b42f1bc44e7466b07c4f9a23cbdcd2f8685b0f421a8e5facf3a6ef` |
| Kani harness | `910fa4c57fa14964e21b1ecd164c059dd0d7b2046de840bda977fc01a3c84844` |
| B2 claim | `6e99f69f3d6072517b9020b2cb0b08af4b8bb528be0b3161b6d45eea7ad20f7f` |
| Kani bound-8 log | `0186af36d4d6696167333751fa5a564490533258b230a90a94af7bc0bdeba69a` |
| Kani bound-8 JSON | `044db25be50973d392a1ef590596eacb7e1b7c5b77bb3fb2d7850a55e53e66d7` |
| Miri stdout (both runs) | `58f7bb6e7d1020c66fd5b1ce5985e5eb775801abf7565d32630eb0ca93fecc95` |
| Miri stderr (run A) | `98ddd07b3cf0029e123d9d21f5d29ff294210a6afc283fa0604ae442068c4c81` |
| Prior accepted replay evidence | `docs/evidence/serde_json_ap_enum_canonical_prove_2026-12-06.md` |

Raw logs, the Kani JSON, the Miri stdout/stderr, and the tool identity JSON
remain in `/tmp/serde_ap_enum_formal_witness` (outside the repository) and are
not committed.

## Appendix A. Result JSON

```json
{
  "b1": {
    "confirmedBound": null,
    "ladder": [
      {
        "bound": 8,
        "checks": [],
        "class": {
          "checks": [],
          "classification": "INFEASIBLE",
          "exit_code": 1,
          "reason": "solver/encoding failure",
          "verdict": "FAILED"
        },
        "classification": "INFEASIBLE",
        "exit_code": 1,
        "json_sha256": "044db25be50973d392a1ef590596eacb7e1b7c5b77bb3fb2d7850a55e53e66d7",
        "log": "/tmp/serde_ap_enum_formal_witness/kani/ladder_8.log",
        "log_sha256": "0186af36d4d6696167333751fa5a564490533258b230a90a94af7bc0bdeba69a",
        "reason": "solver/encoding failure"
      }
    ],
    "runA": {"jsonSha256": "", "logSha256": ""},
    "runB": {"jsonSha256": "", "logSha256": ""},
    "semanticIdentical": false
  },
  "b2": {
    "claimSha256": "6e99f69f3d6072517b9020b2cb0b08af4b8bb528be0b3161b6d45eea7ad20f7f",
    "directF32Roundtrip": true,
    "observed": true,
    "serializedJson": "159.1",
    "taggedRoundtrip": false,
    "untaggedRoundtrip": false
  },
  "contract": "docs/spec/formal_witness_lane_contract.md",
  "formalVerificationComplete": false,
  "harness": {
    "assertion": "back.is_err()",
    "input": "159.1",
    "name": "ap_enum_deserialization_fails",
    "package": "serde-ap-enum-probe",
    "probeSourceSha256": "9f84e0e707b42f1bc44e7466b07c4f9a23cbdcd2f8685b0f421a8e5facf3a6ef",
    "sourceSha256": "910fa4c57fa14964e21b1ecd164c059dd0d7b2046de840bda977fc01a3c84844"
  },
  "lane": "serde_ap_enum",
  "mapping": "no-verdict",
  "miri": {
    "flags": "-Zmiri-deterministic-floats",
    "role": "UB/execution cross-check only; not a proof",
    "status": "STABLE",
    "stderrSha256": "98ddd07b3cf0029e123d9d21f5d29ff294210a6afc283fa0604ae442068c4c81",
    "stdoutSha256": "58f7bb6e7d1020c66fd5b1ce5985e5eb775801abf7565d32630eb0ca93fecc95"
  },
  "phase": "E",
  "phaseF": "not-authorized; requires product-contract amendment",
  "reason": "Out of memory / CBMC failed with status 6 at preregistered bound 8 under the 23 GB virtual-memory cap (27.9 min). Kani JSON: error_details.exit_status=exit_code_6, failed_properties_type=Other, checks empty. No property verdict; the ladder stops per contract §4.6.",
  "schema": "axiom.formal-witness-result.v1",
  "subject": {
    "commit": "f51fa15a7015c7d02817a46d2db44c899a0016e8",
    "lockSha256": "192c7e551ae720b9aea72611d53f37006b0ff38bc54652dd9af13fc5b6cce5a7",
    "moduleSha256": "cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5",
    "pinnedProbeLockSha256": "c4dc682cd3bdb3dd0112ab5e970cfb74a0c5ac22022b4e6465eef988bf2e74a4",
    "tree": "a428bd2128316e398abdf3eec298a208833adf3c"
  },
  "terminal": "INFEASIBLE",
  "tools": {
    "cbmc": "6.11.0 (cbmc-6.11.0)",
    "kani": "Kani Rust Verifier 0.68.0 (cargo plugin)",
    "kani_home": "/tmp/kani_home",
    "kani_rustc": "nightly-2026-08-21",
    "kissat": "4.0.1",
    "miri": "miri 0.1.0 (923c95cdf5 2026-09-16)",
    "miri_toolchain": "nightly-2026-09-17",
    "sha256": {
      "cargo_kani": "7ee8c11ed96ed948be1683d5392d2d305afb26ae1c7159b2714a95a5636db1a9",
      "cbmc": "01ae2ae74a9dc5673631e42256f780393081650f4a22d6f4220566c0deb1643a",
      "kani_compiler": "d627c15f3e46f2ffd95a08a2e16e0c1d7dbbe1cb7ee9c05d69a8bd14a4336b71",
      "kani_driver": "a0f84272664e45a6b9f1ad7671c2e20aa4523676fb57f5310c18b0a359278a6d",
      "kissat": "53e430eed32027184b787e1450672e6ac40b3b806c13e1c3ea272232098fecab"
    }
  }
}
```