# CI Epoch Record - fix: closure-watcher heredoc apostrophe (2026-12-02)

- **Follow-up to:** #362 batch 3b (#654, merge `4e32f877`).
- **Branch:** `fix/362-heredoc-apostrophe` (base `main` = `726dfd793b02dd4cd2ee7f386dea6e60a7fbb430`).
- **Defect:** the batch 3b translation wrote `admission-ssot-drift's cron` inside a **single-quoted Python string** in the `drift-freshness` heredoc (`closure-watcher.yml:639`). In Python that apostrophe terminates the literal, so the whole heredoc raised `SyntaxError: unterminated string literal`, the `python3` producer exited 1, `/tmp/drift_freshness.env` was never written, and the job failed.

## Evidence of the regression

- `closure-watcher` run `46793492820` (schedule, head `726dfd793b`) — `detect` success, `drift-freshness` **failure**:
  `SyntaxError: unterminated string literal (detected at line 29)` at the `reason = '...'` line.
- Structurally invisible to the previous gates: `validate_workflow_shell.sh` runs `bash -n` (heredoc bodies are opaque), PyYAML only parses the YAML structure, and the translation audits checked backtick/brace balance — none of them parse the embedded Python.

## Fix

- One character-class change: `admission-ssot-drift's cron` -> `the admission-ssot-drift cron` (apostrophe removed; meaning unchanged).
- File blob sha: `9de8c5f3...` -> `59fd5f4fa322faac46a6ad68679dfe2715a19280`.

## Verification

- New gate harness `check_heredoc2.js`: extracts every `<<DELIM` heredoc in every `.github/workflows/*.yml`, and for `python*` producers runs `ast.parse` on the body. All workflows: **19 heredocs, 0 python syntax errors** (previously 1).
- PyYAML `safe_load`: OK.
- Acceptance regex on `closure-watcher.yml`: empty.
- Production smoke (observed, not predicted): `workflow_dispatch` run `46817431236` at head `89523b2bd5e5b251bfbb230c57acfb6b61e84bab` — `detect` success, **`drift-freshness` success**, `sweep-test-issues` success. The `SyntaxError` is gone.

## Landing evidence (observed)

- PR #661 MERGED via the **merge queue** (not bypass): merge commit `89523b2bd5e5b251bfbb230c57acfb6b61e84bab`, `mergeQueueEntry` went `QUEUED` -> `AWAITING_CHECKS` -> merged.
- Required contexts at the merge commit: **7/7** satisfied (check-runs: `admission-check`, `publication-integrity`, `readiness-verdict`; merge_group runs at the merge sha: `bsec-integrity`, `debt-registry-gate`, `generation-acceptance`, `axiom-operational-slice`; `publication-integrity` in both).
- Both rulesets `bypass_actors` length: **0** before and after (no break-glass used).

## Distinction from #660

This record's `drift-freshness` bug is **not** the cause of #660. #660 tracks `admission-ssot-drift` run #29 (`46765453846`, head `726dfd79`, schedule) being RED — that is the real SSOT drift signal (bypass landings produce 2/7 required contexts), unaffected by this heredoc fix.

## Trust / landing

`closure-watcher.yml` is **not** in the 17-path App-17 trust surface (`config/policy/trust_surface_manifest.json` has no `closure-watcher` entry), so normal **merge-queue** landing is expected — no break-glass.

## Prevention (follow-up, not this PR)

The root cause is that the translation harness had no gate for embedded interpreter syntax. Candidate follow-up: extend `tools/ci/validate_workflow_shell.sh` (or a sibling checker) to `ast.parse` python heredocs, so this class cannot land again. Registered here; not implemented in this fix.
