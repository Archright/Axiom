# CI Epoch Record — #362 `.github` batch 3a(1) (2026-12-02)

- **Issue:** #362. Governance: **Option B** — `data/debt_registry.json` stays immutable (§0.5c); translate all non-pinned lines; amend #362 scope to exclude the 2 whole-file-pinned files and close with a documented residual.
- **Branch:** `wip/362-gh-batch3a` (base `main` = `da835f54eb23cef6da10553c70cd0fe80428491b`, merge of #651).
- **Change class:** prose/comment/echo translation only; no behavior change.

## Files

| File | Hangul lines translated |
|---|---|
| `.github/workflows/admission-ssot-drift.yml` | 113 |
| `.github/workflows/drift-signal.yml` | 113 |
| `.github/workflows/probe-merge-queue.yml` | 87 |
| **Total** | **313 lines** |

## Verification

- `rg -nP '[^\x00-\x7F\p{Latin}\p{Greek}\p{Common}\p{Inherited}]'` on the three files → **empty**.
- PyYAML `safe_load` on all three → OK; `tools/ci/validate_workflow_shell.sh` → `PASS run blocks=291 failures=0`.
- No epoch binding target changed (no catalog/manifest/engine/pin edit); `check-epoch-transaction` is a no-op for this batch.

## Trust / landing

All three are FROZEN but **not** trust-surface → `admission-check` should pass; `repository_surface` (advisory) FAIL expected.
