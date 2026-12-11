# Rotation-Allowlist Preregistration — PR-C / C1a subject binding (Amendment A21)

**Date**: 2026-12-11
**Branch**: `workstream/697-c1-subject-binding`
**Base**: `d88844034f17a2d4ec61b514df1ef7e45d1c55a7` (`origin/main`, PR #1202)
**Authority**: ADR-0025 Amendment A21
**Issue**: #697 / DEBT#548 (C1a observation-only subject binding)

## 1. What this rotation is

C1a records the Git subject measured at prove start and exposes a read-path
subject status. It does not change the exit contract, reuse admission, VKD
claims, or the C2 full-scope fresh-exit contract.

The state-document root carries:

```json
{"schemaVersion":"axiom.run-subject.v1","commit":"<40-hex>","tree":"<40-hex>"}
```

The report path attaches:

```json
{"matchesCurrent":true,"reasons":[],"current":{"schemaVersion":"axiom.run-subject.v1","commit":"<40-hex>","tree":"<40-hex>"}}
```

A missing, malformed, dirty-worktree, or unmeasurable subject is UNBOUND
(`matchesCurrent=false`) with explicit reasons. It never fabricates a match.

## 2. Changed trusted-closure members (value rotation)

- `src/cli/axiom_engine.nim` — persist the measured envelope at prove start.
- `src/cli/report_cli.nim` — attach `subjectStatus` to `ax report`.
- `src/verification/accounting/execution_context.nim` — `captureRunSubject`.
- `src/verification/report_engine.nim` — pure comparison + IO attachment.
- `src/cli/merge_cli.nim` — this amendment's `RotationAllowlistExtra` entries.

Their closure values change; membership does not. The closure pin is re-anchored
as a value update (`config/trusted_checker_closure.json`).

## 3. Already-allowed paths in the candidate delta

- `config/trusted_checker_closure.json` (rotation pin)
- `src/generated/type_registry_metadata.json` (A6)
- `tests/unit/report_engine_test.nim` (A7)
- `tests/unit/work_unit_identity_test.nim` (A19)
- `tests/cli/test_merge_cli.nim` (A2 companion; amended here)
- `docs/adr/**` (`RotationAdrGlob`)

## 4. Amendment A21 registration (four paths)

- `tests/unit/test_bug_attribution_display.nim` — state-root persistence test.
- `docs/spec/697_cache_recovery_design.md` — live-denominator correction
  (18, not the historical 23; 2 reachable + 16 unreachable).
- `docs/evidence/rotation_allowlist_c1_prereg_2026-12-11.md` — this prereg.

Enumeration only; no globs (A4 rule). No production `src/` path is added.

## 5. Expected candidate delta (15 paths)

```text
config/trusted_checker_closure.json
docs/adr/0025-gateway-landing-authority.md
docs/evidence/rotation_allowlist_c1_prereg_2026-12-11.md
docs/spec/697_cache_recovery_design.md
src/cli/axiom_engine.nim
src/cli/merge_cli.nim
src/cli/report_cli.nim
src/generated/type_registry_metadata.json
src/verification/accounting/execution_context.nim
src/verification/report_engine.nim
tests/cli/test_merge_cli.nim
tests/unit/report_engine_test.nim
tests/unit/test_bug_attribution_display.nim
tests/unit/test_certificate_lifecycle_v3_test.nim
tests/unit/work_unit_identity_test.nim
```

`config/trusted_checker_closure.json` and `src/generated/type_registry_metadata.json`
are allowed but generated/value-updated. No `src/generated/build_metadata.json`
change is planned in this candidate.

## 6. Predicted admission

The candidate is a ROTATION because five existing closure members change value.
With A21 and the re-anchored pin, the expected merge-group verdict is
`ROT_ALLOWLIST` for exactly the 14 paths above. An unregistered outside path is a
new measurement, not an implicit approval, and requires an A21 correction.

## 7. Bounds and residuals

- No C1b fail-closed admission.
- No PR-D/PR-E rework; PR-D remains satisfied by #698/#1109.
- No C2 full-scope `--fresh` exit-0 claim; #696/DEBT#547 remains pinned.
- No VKD numerator movement or cache-hit claim.
- C1a acceptance is target-only (`--target normalizeMaxWorkers`) and the
  observation is `subjectStatus.matchesCurrent` plus persisted `runSubject`.

## 8. Local verification plan

1. Targeted unit tests: `report_engine_test`, `work_unit_identity_test`,
   `test_bug_attribution_display`, `test_merge_cli`.
2. Build `bin/ax` and run target-only prove/report on a clean worktree; confirm
   the root envelope and a matching `subjectStatus`.
3. Re-anchor the closure pin and verify `bin/reanchor_pin --ref HEAD` is
   `OK no-drift`.
4. Run merge-group `ROT_ALLOWLIST` and confirm the admitted path set equals
   the 15-path delta above.