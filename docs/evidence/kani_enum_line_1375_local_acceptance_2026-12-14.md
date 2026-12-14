# Kani #1375 local acceptance — 2026-12-14

Scope: `docs/spec/kani_c3_refutation_contract.md` §13
(SPEC-SERDE-ENUM-LINE-1375). This record is the local WSL2 acceptance
authority for the second admitted Kani profile. The merge evidence is the
PR #1258 merge commit; it does not replace this authority.

## Subject and instrument

| Field | Value |
|---|---|
| Upstream issue | The reported defect is captured by the serde-rs/json issue number 1375 |
| Subject | crates.io `serde_json 1.0.154` |
| Lock checksum | `e7e9cc8b1b85264074fbcc02a88680c4096b1e47df8f739dceb03bf482f04bd6` |
| Pinned commit | `20572a6d066958542d79cdd6cf1a7cd9f0c8e1f8` (tag `v1.0.154`) |
| Subject blob | `src/de.rs` sha256 `cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5` |
| Claim overlay | `config/claims/serde_enum_line_1375.json` |
| Harness | `harnesses::issue_1375_enum_string_drops_position` |
| Control harness | `harnesses::control_enum_string_yields_zero_position` |
| Features | none (`--features` omitted) |
| Fixture project | `tests/fixtures/rust/kani/serde_json_1375` |
| Kani bundle | `kani-0.68.0-x86_64-unknown-linux-gnu.tar.gz` |
| Bundle SHA-256 | `32e2b484d73ede0bbf64a2cf0879c4259422497d8aec4ee67d448de9ae7843d3` |
| Bundle toolchain | `nightly-2026-08-21-x86_64-unknown-linux-gnu` |
| CBMC | `6.11.0 (cbmc-6.11.0)` |
| Instrument rustc | `rustc 1.100.0-nightly (8925ea358 2026-08-20)` |
| Solver | `cadical` |

## Proposition

`Error::line()` is documented as the one-based line at which the error was
detected, and characters in the first line of the input are line 1. For the
exact input `"Frog"` deserialized into a tuple-variant enum (`Animal { Dog,
Frog(String, Vec<isize>) }`), the enum branch rejects the unit variant with
`invalid type: unit variant, expected tuple variant`, classified `Data`, but
reports `(line, column) = (0, 0)`. Root cause: the `Some(b'"') =>
visitor.visit_enum(UnitVariantAccess::new(self))` branch at `src/de.rs:1897`
does not apply `fix_position`, unlike its sibling `deserialize_*` branches
(12 sites verified in the same file).

## Observation-equivalence caveat

The admitted harness calls `Deserializer::deserialize_enum` directly and
injects the exact final message through `de::Error::custom`. The `from_str`
entry point and the `invalid_type` builder funnel into the same
`Error::custom` → `make_error` → `parse_line_col` path (no `" at line "`
suffix on this branch → `(0, 0)`), so the Observable `Error` (message,
`Category`, line/column) is identical.

The full `from_str::<Animal>` path does not complete under Kani 0.68.0 within
the measured budget, recorded as `INFEASIBLE_WITHIN_600S` for this instrument,
subject, and budget. A 2026-12-15 variant matrix measured the cost driver: a
harness that calls only `Error::invalid_type(Unexpected::UnitVariant, _)` with
no parser does not complete in 300 s, a `format_args!` buffer scanned by
`rfind(" at line ")` does not complete in 240 s, while `Error::custom` with a
static string completes in about 15 s. So the cost is in the error-construction
path, not parsing and not float formatting; the earlier grisu
`format_shortest_opt` attribution is not supported. This is a tool-behaviour
caveat, documented in the overlay `semanticCaveats` and contract §13.3.

## Commands

```bash
export PATH=/opt/nim-2.2.10/bin:$HOME/.elan/bin:/usr/local/bin:$HOME/.cargo/bin:/usr/bin:/bin
export AXIOM_STATE_DIR=/home/wintr/axiom-state-1375

bin/ax prove --backend kani \
  --project tests/fixtures/rust/kani/serde_json_1375 \
  --target 'harnesses::issue_1375_enum_string_drops_position'

bin/ax report --json \
  --state-file /home/wintr/axiom-state-1375/logs/ax_proof_state.json

export AXIOM_STATE_DIR=/home/wintr/axiom-state-1375-control
bin/ax prove --backend kani \
  --project tests/fixtures/rust/kani/serde_json_1375 \
  --target 'harnesses::control_enum_string_yields_zero_position'

bin/kani_c3_evidence_gate --profile enum-line-1375 \
  --repo-root . --state-root /home/wintr/axiom-state-1375 \
  --state /home/wintr/axiom-state-1375/logs/ax_proof_state.json \
  --report /home/wintr/axiom-state-1375/logs/report.json \
  --evidence /home/wintr/axiom-state-1375/logs/kani-1375/evidence.json
```

## Observed results

- Refutation `ax prove` exit `1`; `KANI_C3=FAIL`;
  `KANI_ZERO_FOOTPRINT=OK`; bundle SHA-256 verified before execution.
- `ax report --json` exit `1`; `runOutcome.verdict=FAIL`;
  `runOutcome.gateVerdict=FAIL`; `verificationComplete=false`;
  `requiredCount=1`; `proofFailedCount=1`.
- Raw Kani JSON
  `/home/wintr/axiom-state-1375/logs/kani-1375/c3-schema.json`;
  SHA-256 `63563605cf07a557f8c6afd8578346738aa462abca1795b12c038dc2bcf43d31`.
- Kani output log
  `/home/wintr/axiom-state-1375/logs/kani-1375/kani-output.log`;
  SHA-256 `637c44f0cb279f16c1f80da67f04a8bf7044c66f258a781670caeaa4e18fc59d`.
- Persisted evidence
  `/home/wintr/axiom-state-1375/logs/kani-1375/evidence.json`;
  SHA-256 `d6cc802d52340731d266c3492ffc1f6d37a4f3772f2c478a3bcea7dd36474ff6`;
  `schemaVersion=axiom.kani-enum-line-1375-evidence.v1`;
  `claimOverlayPath=config/claims/serde_enum_line_1375.json`;
  `formalVerificationComplete=false`; `attributionCeiling=BUG_SUSPECTED`.
- Canonical state `/home/wintr/axiom-state-1375/logs/ax_proof_state.json`;
  SHA-256 `f01025f6afd98ffa788ead3b6c422b730148970d296623809cec30f0a1e9608b`.
- Evidence gate: `KANI_C3_EVIDENCE_GATE: PASS profile=enum-line-1375`, exit `0`.

## Negative controls

| Control | Observation |
|---|---|
| `control_enum_string_yields_zero_position` succeeds | `KANI_CONTROL=SUCCESS`; control state `INCONCLUSIVE`; control report exit `1`; no `PASS`/certificate |
| Control isolation | Control state/evidence live under `logs/kani-1375-control/`; the refutation state and evidence SHA-256 were unchanged (`C3_STATE_UNCHANGED=OK`, `C3_EVIDENCE_UNCHANGED=OK`) |
| Raw JSON tamper | Evidence gate exits `1` with a SHA-256 mismatch |
| `--profile c3` against #1375 evidence | Evidence gate fails on `schemaVersion` (exit `1`) |
| `--features` on the featureless profile | exit `3`; no state written |

Cross-profile separation is also enforced in the read path: a #1375 raw
instrument evidence row is rejected when validated under the C3 profile
(`validateKaniStateRawEvidence`), and vice versa.

## Regression (C3 unchanged)

`#1374` C3 profile re-run after the refactor: `ax prove` exit `1`,
`KANI_C3=FAIL`, `ax report` `verdict=FAIL proofFailedCount=1`; witness control
`KANI_CONTROL=SUCCESS`; evidence gate `PASS profile=c3`. C3 state SHA-256
`5b98dc8708b439c0f6ced53b55b39af542c535b0522fcfbadd2274941ba25530`, raw
`b14061f34670a0d2b046d34bdcf94177a6442ee6cd05bea65355e3b4b866a354`.

## Contract tests

`tests/unit/kani_lane_contract_test.nim`,
`tests/unit/kani_lane_runtime_test.nim`, and the new
`tests/unit/kani_enum_line_1375_runtime_test.nim` (all registered in
`TESTS_FAST_UNIT`) all succeed on this tree, and the #1375 suite covers:

- profile resolution by harness name; featureless profile rejects `--features`;
- exact assertion/function/location/category admitted; wrong line, wrong
  assertion, cross-profile assertion, `Undetermined` check, `unwind`-category
  failure, double failure, and control-as-refutation all rejected;
- lane path/layout isolation (`logs/kani-1375`, `logs/kani-1375-control`);
- raw evidence SHA-256 binding, tamper rejection, persist/load round-trip,
  cross-profile state rejection.

## Notes

Attribution ceiling stays `BUG_SUSPECTED` with
`requirementSourceStatus = recordedDisclaiming`: the docs wording does not
explicitly bind the enum unit-variant rejection path. `BUG_FOUND` is not
reachable from this profile. This is a bounded model-checking refutation of a
unit harness, not a whole-module or solver proof of the implementation body.
