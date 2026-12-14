# Rotation allowlist prereg — Kani enum-line #1375 profile (A26)

This preregistration record is dated 2026-12-14. Its authority is ADR-0025
Amendment A26. It covers the Kani enum-line profile workstream for pull request
1258, and its status is pre-registered.

## Rotation subject

PR #1258 admits a second Kani refutation profile (`enum-line-1375`) into the
existing Kani lane. The lane entry point `src/cli/kani_lane_cli.nim` is a
trusted-checker-closure member, so the candidate delta is classified `ROTATION`
even though the change is additive: the new profile is selected by
`--profile enum-line-1375`, the default `c3` profile is byte-for-byte
unchanged, and the existing C3 verdict surface is untouched.

The profile refutation subject is serde-rs/json issue 1375: on the
`deserialize_enum` string path, `src/de.rs:1897` calls
`visitor.visit_enum(UnitVariantAccess::new(self))` without `fix_position`,
while the twelve sibling `deserialize_*` branches apply it. An invalid unit
variant therefore surfaces as `Error::line() == 0` instead of line 1. The
profile is an admitted `BUG_SUSPECTED` refutation with the attribution ceiling
and the observation-equivalence caveat recorded in
`docs/spec/kani_c3_refutation_contract.md` §13.

## Rotation companions

The rotation subject and its generated projections are already admitted:

- `src/cli/kani_lane_cli.nim` — closure member (subject)
- `src/generated/type_registry_metadata.json` — A6 generated registry projection
- `Makefile` — already registered test-unit companion
- `data/nimtry_baseline.json` — already registered debt baseline
- `config/trusted_checker_closure.json` — rotation pin, re-anchored for the changed closure member

The remaining A26 companions are enumerated, not globbed:

- `config/claims/serde_enum_line_1375.json` — the claim overlay that binds the
  profile to the pinned subject (`serde_json` 1.0.154), the measured blob
  digest, and the observation-equivalence semantic caveat
- `docs/spec/kani_c3_refutation_contract.md` — §13 amendment recording the
  second profile, its proposition, the §13.3 caveat, admissibility, gate, and
  acceptance
- `tests/fixtures/rust/kani/serde_json_1375/Cargo.toml` — the pinned subject
  crate manifest (`serde_json = "=1.0.154"`)
- `tests/fixtures/rust/kani/serde_json_1375/Cargo.lock` — the pinned lock
  (SHA-256 `e7e9cc8b…f04bd6`)
- `tests/fixtures/rust/kani/serde_json_1375/src/lib.rs` — the Kani harness
  pair (refutation at `src/lib.rs:85`, negative control)
- `tests/unit/kani_enum_line_1375_runtime_test.nim` — the profile runtime
  contract (lane paths, failure validation, exact-assertion metadata, canonical
  state, evidence JSON)
- `tests/unit/kani_lane_contract_test.nim` — the generalised lane contract
  test, updated for the profile parameter
- `tools/ci/kani_c3_evidence_gate.nim` — the evidence gate's `--profile`
  selector (`c3` default, `enum-line-1375` new)
- `docs/evidence/kani_enum_line_1375_local_acceptance_2026-12-14.md` — this
  rotation's local acceptance evidence (measured exit codes, digests, and the
  unchanged-C3 control)
- `docs/evidence/rotation_allowlist_kani_1375_prereg_2026-12-14.md` — this
  prereg record

No non-member production `src/` path is admitted, and neither the C3 state
layout nor the C3 gate default changes.

## Verification obligations

1. `tests/unit/kani_enum_line_1375_runtime_test.nim` passes, as do
   `tests/unit/kani_lane_contract_test.nim` and
   `tests/unit/kani_lane_runtime_test.nim`.
2. `make build` succeeds and the embedded `BuildSourceHash` matches the tree.
3. `bin/derive_checker_closure --ref HEAD` still lists the closure member, and
   `bin/reanchor_pin --ref HEAD` reports no drift after the re-anchor.
4. The refutation run exits non-zero (`PROVE_EXIT=1`) with `KANI_C3=FAIL` and
   `verdict=FAIL`, `verificationComplete=false`, `proofFailedCount=1`.
5. The negative control run exits zero with `KANI_CONTROL=SUCCESS`, and both
   the C3 state and the C3 evidence are byte-unchanged after the control.
6. The evidence gate passes with `profile=enum-line-1375`, and the C3
   regression profile still passes with `profile=c3`.
