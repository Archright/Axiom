# CI Epoch Record - #362 `.github` batch 4a (2026-12-02)

- **Issue:** #362. Governance: Option A.
- **Branch:** `wip/362-gh-batch4a` (base `main` = `0cdad8332e469ca7da4d7773f8f7f86f985b7d6c`, merge of #656).
- **Change class:** prose/comment translation + Phase B execution-pin advance. No executable behavior change.

## Files

| File | Change |
|---|---|
| `.github/workflows/admission-gate-v2.yml` | 340 Hangul comment/echo lines translated; callee `uses:` advanced |

New `admission-gate-v2.yml` blob sha: `5cf002d56f356724ebcba77bc7e6cb0015a34a1b`.

## Phase B (execution-pin advance)

- `admission-gate-v2.yml:519` and `:746` now use `Archright/Axiom/.github/workflows/admission-check.yml@0cdad8332e469ca7da4d7773f8f7f86f985b7d6c`.
- `git rev-parse 0cdad833:.github/workflows/admission-check.yml` = `2d62b129a2c78e3b2f0c9cf7d0983ee77478c84c` = TWS `trustedAdmissionWorkflowSha` = manifest `productionExecutionPin`.
- Therefore the translated admission-check blob (`2d62b129`) is now the executed verifier; the previous `@7f3424c` blob (`433be3c3`) is retired from the live caller.

## Verification

- Acceptance regex on `admission-gate-v2.yml`: empty.
- PyYAML `safe_load`: OK.
- `tools/ci/validate_workflow_shell.sh`: PASS (291 blocks, 0 failures).
- Escaped-backtick and format-skeleton audits: no unsafe change.
- No catalog/manifest/pin-value change (only the callee `uses:` ref advanced); `check-epoch-transaction` is a no-op for this batch.
- `@7f3424c` no longer appears in any `uses:` line.

## Trust / landing

`admission-gate-v2.yml` is a trust-surface/App path, so the App `admission-check` is expected to FAIL on the pre-merge candidate. Landing requires audited break-glass; ruleset bypass is restored to `[]` immediately after.
