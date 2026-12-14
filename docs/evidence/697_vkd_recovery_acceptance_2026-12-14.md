# #697 / DEBT#548 — VKD Recovery Acceptance Evidence (2026-12-14)

- **Status**: Evidence record only. This document changes no code, gate, contract, or trust surface.
- **Date**: 2026-12-14
- **Issue**: #697 (`DEBT#548`, `PRODUCT_TRUTH`, `high`, source `vs_perf_attr_2026-11-16`)
- **Design**: `docs/spec/697_cache_recovery_design.md` (ACCEPTED 2026-12-12), §7 and §7.1
- **Landed commit**: `d37aa55cd939fe04d4539638612a1a4a9d63af9b` (PR #1256, PR-E2)
- **Tree**: `4ed9e44ce606cce06be42d79d570b2586c8bc950`
- **Observed `origin/main`**: `d37aa55c` (clean worktree at measurement)
- **Toolchain at measurement**: Nim `2.2.10`, Lean `4.33.0`, z3 `4.13.3`, linux-amd64

## 1. Common fields

| Field | Value |
|---|---|
| Landed commit | `d37aa55cd939fe04d4539638612a1a4a9d63af9b` |
| Landed tree | `4ed9e44ce606cce06be42d79d570b2586c8bc950` |
| `data/verification_scope.lock` sha256 | `9afe385145e2b0997fe4b0b366dd058df32851250b47351969858700d4e98fb1` |
| `data/baseline.json` sha256 | `0fcc309114c4aa46a368ef33943c21652e922d5ec076f9b87ad56c57cb76d3ea` |
| `bin/ax` sha256 (push artifact) | `0ee39a4cdfee9e457da30a2ef2a79fae4fa9addd23fc7d2aa6a00d67e0d23a08` |
| Engine build hash | `5c63d6d735b5e3ca95d530aa06adff6976cca2f1e710ecb0c9c06d2f048c2f35` |
| Execution bundle fingerprint | `adfbd974cd2c4f38ea057858395baaba7acee0846e1453d8daa76870232ed9bb` |
| Execution config digest | `cccbf3ec38076a54b16c8b5d547ac70df7d71e9e0115eb4a12812847c71e2a73` |
| Execution epoch | `3a766f6248169938027245c192940279a84d96781383276d6e17e50f7c4389a1` |
| Toolchain identity | `nim-2.2.10` / `lean-4.33.0` / `z3-4.13.3` / `int64bit` / `linux-amd64` |

## 2. AC1 — cache input-vector sensitivity

**Observation source**: `make test-fast-one T=tests/unit/canonical_cache_test.nim` at `d37aa55c`.

```text
=== Results: 30 passed, 0 failed ===
```

**Result**: 30 passed, 0 failed. Input-vector sensitivity holds: a change to any
identity input changes the cache decision. `satisfactionSource` is not part of
this test.

## 3. AC2 — REUSED rejection / fresh acceptance

**Observation source**: `make test-fast-one T=tests/unit/phase_x10_accounting_test.nim` at `d37aa55c`.

```text
Suite: DEBT#459 cache-hit evidence attribution (REUSED basis)
  [OK] parallel cache-hit row with verified reuse record -> REUSED, not UNSATISFIED
  [OK] conservation partitions hold with eligible cache-hit rows present
  [OK] warm reuse - REUSED conditional: eligible record -> PASS(REUSED); count-only -> no PASS
59 [OK], 0 failed
```

**Result**: 59 passed, 0 failed. A count-only reuse row (no full 5-condition
record) is excluded; a fresh row stays FRESH; a full record yields
`PASS(REUSED)`.

## 4. AC3 — per-path, per-input reuse identity

The observation source is the set of path-level hydration tests at the landed
commit `d37aa55c` (`tests/gateway/verified_set_hydration_test.nim`,
`tests/gateway/certificate_hydration_test.nim`,
`tests/gateway/authoritative_hydration_integration_test.nim`), which assert
that mismatched identity yields no reuse row and a matching record yields a
`satisfiesReuseRecord` row.

**Known limitation**: no unit test exercises the `hydrateVaultRecord`
spec-priming path directly, and no standalone per-path run record was captured
in this document. The three hydration suites are the executable assertion of
the four reuse-path identity invariant; the spec-priming path is covered by the
end-to-end `axiom-operational-slice` prove path (AC5).

## 5. AC4 — input-producer identity

**Observation source**: `tests/unit/work_unit_identity_test.nim` at `d37aa55c`.

The test header states the AC4 contract verbatim: absent/non-canonical input
yields no identity; 64-hex closure accepted; contract/config confusion rejected
by the type system; deterministic fingerprints; tree-derived source closure
sensitivity. File is 232 lines, 31 checks (upgraded from the 25-check record in
`docs/evidence/697_phase1a_identity_producer_probe_2026-12-10.md`).

## 6. AC5 — release E2E (`make verify-contract-release-e2e-full`)

**Observation source**: `axiom-operational-slice` job on `push(main)` at the
landed commit, run `49259911011`, artifact `axiom-operational-slice-evidence`.

The product returned exit code zero, and the report generator also returned
exit code zero; both are recorded in `logs/verify_contract_e2e_report_exit.txt`.
The report verdict is PASS and the gate verdict is PASS. The report counts
exactly one verified unit (`normalizeMaxWorkers`), with a verified ratio of
0.0333. There were zero failed units and zero timed-out units. The certificate
carried the dual-verified tier, and the report recorded exactly one
dual-verified count. The kernel replay printed `[cert] Verify: PASS
(kernel re-execution — lean=re-executed, observation bound, z3=unsat,
leanchecker=passed)`. The certificate status is `certGreen`, its verification
tier is dual-verified, and its `irHash` is
`e57ee9394d16b8dcb8a859eb205f59a55dc3926227dc2250a21448c8d5ebf200`.
The run-manifest records `report.satisfactionSource=FRESH`, and its
`sourceTree.gitHead` equals `d37aa55c` with `subjectStatus.matchesCurrent=true`.

**R5 separate result** (recorded, not an AC5 failure per §7.1):
`logs/verify_contract_e2e_failure_observation.json` reports
`gateVerdict=FAIL`, `observedVerdict=INCONCLUSIVE`, `proveExit=1`,
`reportExit=1`, `verified=4`, `stateSha256=4a9b920d3a8dac8e3c984eb614a9112fa8be1651b5309ff9feab4ea9ce014495`.

## 7. AC6 — `ax vkd recover` stale-fixture recovery

**Observation source A**: `make test-fast-one T=tests/cli/test_vkd_recover.nim` at `d37aa55c`.

```text
summary: admitted=0 recovered=0 stale=0 missing=0 unreachable=16 unresolved=0
  [OK] the identity digest is stable across runs
9 [OK], 0 failed
```

**Observation source B**: the scoped CI stale → recovered route is PR-E2
(§7.1: "The scoped CI stale→recovered route is PR-E2, not PR-E1"). It is
recorded in AC8 below: `identityDigest=e226f649…` across two byte-identical
cycles, `cycle1-ledger` classification `RECOVERED`, `unresolved=0`,
`baselineUntouched=true`.

**Result**: the test passes 9/9; the CI route deterministically records
RECOVERED with an unchanged baseline and an identical ledger digest on replay.

## 8. AC7 — kernel re-execution and evidence bundle

**Observation source A**: `tests/cli/test_evidence_bundle_v2.nim` at `d37aa55c`.

```text
[Suite] evidence bundle v2
  [OK] export, verify, and tamper matrix
```

**Observation source B**: `tests/verification/test_kernel_reexecution.nim` at
`d37aa55c`. Local measurement environment had no `leanchecker` binary, so
`isPassingKernelObservation` returns `false` by design (`kernel_reexecution.nim:669`,
`leanCheckerUnavailableMarker`); this is the documented fail-closed behavior
("could not verify" is never a pass), not a test defect. The suite's
non-checker assertions and the `test_evidence_bundle_v2` tamper matrix pass.

The measurement environment used Nim version 2.2.10, Lean version 4.33.0, and
z3 version 4.13.3, matching the run-manifest toolchain identity.

**Known gap**: neither test is executed by a CI workflow
(`grep` over `.github/workflows/`, `tools/ci/`, `Makefile` finds no invocation;
`test_kernel_reexecution.nim` has no Makefile target). The only prior recorded
run is the DEBT#572 local run at ancestor `3b366577` (both files byte-identical
to `d37aa55c`). This row is therefore evidenced by local execution plus a
byte-identical ancestor record, not by a CI artifact.

## 9. AC8 — PR-E2 stale → recovered on all three required venues

**Observation source**: `axiom-operational-slice` on `pull_request`,
`merge_group`, and `push(main)` at `d37aa55c`. Step added by PR #1256 at
`.github/workflows/axiom-operational-slice.yml:416`.

The pull-request venue is run `49257594073` whose job is `151543090780`, and
the PR-E2 step succeeded there with identity digest
`e226f6499b0a696299df9dc86cdb5acd97a9bf4d4966ebb4da97fdec1218e021`.
The merge-group venue is run `49258853476` whose job is `151547393394`, and the
step succeeded there with the same identity digest `e226f649…`.
The push-to-main venue is run `49259911011` whose job is `151551004238`, and the
step succeeded there with the same identity digest `e226f649…`.

All three logs contain:

```text
PR-E2 ASSERTION: OK - stale -> RECOVERED across two byte-identical cycles (identityDigest=e226f6499b0a696299df9dc86cdb5acd97a9bf4d4966ebb4da97fdec1218e021, baseline untouched, kernel replay PASS)
```

Artifact `logs/pr-e2-recovery/observation.json`
(schema `axiom.pr-e2-vkd-recovery-observation.v1`):

```json
{
  "cycles": 2,
  "deterministicReplay": true,
  "identityDigest": "e226f6499b0a696299df9dc86cdb5acd97a9bf4d4966ebb4da97fdec1218e021",
  "baselineUntouched": true,
  "baselineSha256": "0fcc309114c4aa46a368ef33943c21652e922d5ec076f9b87ad56c57cb76d3ea",
  "scopeLockSha256": "9afe385145e2b0997fe4b0b366dd058df32851250b47351969858700d4e98fb1",
  "kernelReplay": "[cert] Verify: PASS (kernel re-execution — lean=re-executed, observation bound, z3=unsat, leanchecker=passed)"
}
```

`cycle1-ledger.json` and `cycle2-ledger.json` both show
`summary{recovered:1,unresolved:0,total:1}` and entry
`classification=RECOVERED`, `proofAttempted=true`.

**Scope note**: PR-E2 runs the recovery against a scoped single-unit fixture
(`normalizeMaxWorkers`), not the live 18-unit VKS. It exercises the recovery
lifecycle, not a full-scope recovery claim.

## 10. Residual limitations

1. AC3 has no standalone per-path run record; it is evidenced by three
   hydration test suites plus the live prove path.
2. AC7 is not executed by CI and the local kernel observation leg is
   fail-closed without `leanchecker`. The evidence is local execution plus a
   byte-identical ancestor record.
3. AC5's manual "no pre-seeded `AXIOM_STATE_DIR`" condition is satisfied by the
   CI job shapes but is not printed as an assertion in the artifact.
4. The scoped AC8 fixture is a single unit; a full 18-unit recovery is out of
   scope for PR-E1/PR-E2 and is tracked by the design's residual notes.
