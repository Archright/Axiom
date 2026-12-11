# Kani C3 local acceptance — 2026-12-11

Scope: `docs/spec/kani_c3_refutation_contract.md` (ADR-0056). This record is the
local WSL2 acceptance authority. CI/merge evidence is recorded separately; the
CI lane does not replace this authority.

## Subject and instrument

| Field | Value |
|---|---|
| Subject | crates.io `serde_json 1.0.154` |
| Lock checksum | `e7e9cc8b1b85264074fbcc02a88680c4096b1e47df8f739dceb03bf482f04bd6` |
| Claim overlay | `config/claims/serde_isf64_ap.json` |
| Harness | `harnesses::c3_documented_iff` |
| Features | `arbitrary_precision` |
| Kani bundle | `kani-0.68.0-x86_64-unknown-linux-gnu.tar.gz` |
| Bundle SHA-256 | `32e2b484d73ede0bbf64a2cf0879c4259422497d8aec4ee67d448de9ae7843d3` |
| Bundle driver SHA-256 | `a0f84272664e45a6b9f1ad7671c2e20aa4523676fb57f5310c18b0a359278a6d` |
| Bundle toolchain | `nightly-2026-08-21-x86_64-unknown-linux-gnu` |
| CBMC | `6.11.0 (cbmc-6.11.0)` |
| Instrument rustc | `rustc 1.100.0-nightly (8925ea358 2026-08-20)` |
| Solver | `cadical` |

## Commands

```bash
export PATH="$HOME/.cargo/bin:$PATH"
export AXIOM_STATE_DIR=/home/wintr/axiom-state-c3

bin/ax prove --backend kani \
  --project tests/fixtures/rust/kani/serde_json_c3 \
  --target harnesses::c3_documented_iff \
  --features arbitrary_precision

bin/ax report --json \
  --state-file /home/wintr/axiom-state-c3/logs/ax_proof_state.json

bin/ax prove --backend kani \
  --project tests/fixtures/rust/kani/serde_json_c3 \
  --target harnesses::c3_witness_2p64 \
  --features arbitrary_precision

bin/ax report --json \
  --state-file /home/wintr/axiom-state-c3/logs/kani-witness/ax_proof_state.json
```

## Observed results

- C3 `ax prove` exit `1`; `KANI_C3=FAIL`.
- Bundle SHA-256 verified before extraction/execution; `KANI_ZERO_FOOTPRINT=OK`.
- The executed command is the verified bundle's
  `<state>/kani-cache/extract/kani-0.68.0/bin/cargo-kani`, a link to the
  extracted `kani-driver`. The extraction also gets a `toolchain` link to the
  rustup sysroot named by `rust-toolchain-version`; the host `cargo-kani` proxy
  and `~/.kani` installation are not used.
- C3 `ax report --json` exit `1`; `runOutcome.verdict=FAIL`;
  `runOutcome.gateVerdict=FAIL`; `verificationComplete=false`;
  `runAccounting.anomalies=[]`; `requiredCount=1`; `unsatisfiedCount=1`;
  `attemptedCount=1`; `proofFailedCount=1`.
- The canonical state row retains the observed assertion
  (`function`, `status`, `description`, `category`, `location`) and
  `rawInstrumentEvidence` containing the raw JSON path/SHA-256, Kani log
  path/SHA-256, harness, and instrument identity.
- Persisted evidence:
  `/home/wintr/axiom-state-c3/logs/kani-c3/evidence.json`
  (`claimOverlayPath=config/claims/serde_isf64_ap.json`,
  `subject.checksum` pinned, `bundle.verified=true`,
  `bundle.driverSha256` recorded, `toolchain.version/path` recorded,
  `formalVerificationComplete=false`, `attributionCeiling=BUG_SUSPECTED`).
- C3 state SHA-256:
  `1f5d74a50931d7294d2b2b1623feee73f77bbd44c94ee3e28c38e4a3b3d64b7b`.
- C3 evidence SHA-256:
  `a5fc741d8305c4b9e349af94b32bda47203779dd22a0f47c94e773e0b8fd1b3f`.
- Raw Kani JSON:
  `/home/wintr/axiom-state-c3/logs/kani-c3/c3-schema.json`;
  SHA-256 `ba0b50bca0724da7d27521b960087e7332bb60d32ad3aeb2ca91281bfbeb4412`.
- Kani output log:
  `/home/wintr/axiom-state-c3/logs/kani-c3/kani-output.log`;
  SHA-256 `d0e8cba276b661f29676546a7962ee2e1024ffdacab66f408b314f312ed73e63`.
- Evidence gate:
  `bin/kani_c3_evidence_gate --repo-root . --state-root /home/wintr/axiom-state-c3 ...`
  reports `KANI_C3_EVIDENCE_GATE: PASS`, exit `0`.

## Negative controls

| Control | Observation |
|---|---|
| `harnesses::c3_witness_2p64` succeeds | `KANI_CONTROL=SUCCESS`; witness state `INCONCLUSIVE`, `gateVerdict=FAIL`, `verificationComplete=false`, `unsatisfiedCount=0`, `proofFailedCount=0`, `anomalies=[]`; witness report exit `1`; no `PASS`/certificate |
| Witness isolation | Witness state/evidence live under `logs/kani-witness/`; the C3 state and evidence SHA-256 values were unchanged before/after the witness run |
| `--features` missing or extra | exit `3`; exact `arbitrary_precision` required; no state |
| `--backend kani` without `--project` | exit `3`; no state |
| `--features` with default Charon backend | exit `3`; no state |
| Missing `AXIOM_STATE_DIR` with `--project` | exit `3`; no state written |
| Corrupted cached bundle | exit `2`, SHA-256 mismatch; no Kani execution; no state write |
| Raw evidence tamper / instrument mismatch | rejected by the `ax report` read path and by the evidence gate; no verdict accepted |

## Contract tests

`tests/unit/kani_lane_contract_test.nim` and
`tests/unit/kani_lane_runtime_test.nim` (both registered in
`TESTS_FAST_UNIT`) pass. They cover:

- exact C3 assertion/function/location/category → admitted `FAIL`;
- wrong function, target, Kani identity, category, or status → not admitted;
- schema/tool/target identity mismatches are classified as envelope errors
  (operational/invalid input, no canonical verdict); outcome mismatches remain
  `INCONCLUSIVE`;
- witness success → not admitted as C3 failure;
- canonical VDA mapping: `failed` → `FAIL`, `unknown` → `INCONCLUSIVE`;
- state row retains assertion metadata and raw instrument evidence;
- raw JSON/log SHA-256 re-verification and instrument identity re-check on the
  `ax report` read path;
- `serde_json` lock checksum pinning and overlay path evidence;
- feature pass-through/isolation, missing `AXIOM_STATE_DIR`, witness
  non-overwrite, and atomic state+evidence persistence.

Commands run:

```bash
AXIOM_ALLOW_TYPE_REGISTRY_WRITE=1 bin/hermetic_build
make test-fast-one T=tests/unit/kani_lane_contract_test.nim
make test-fast-one T=tests/unit/kani_lane_runtime_test.nim
make doc-path-validator
make check-docs-text
nim c -d:release -o:bin/ax src/cli/main.nim
```

All passed locally. Readiness promotion, host toolchain pinning, and the
external-replay claim terminal remain out of scope.