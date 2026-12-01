# CI Epoch Record ??#362 English-only, `.github` batch 1 (10 small non-pinned workflows)

> **Binding**: AGENTS.md 짠2.5 (CI Epoch Cutover) / 짠2.6. Prose/comment translation only; no execution semantics, required-check context, permission, trigger, or pin changes.
> **Base**: `7c4cead901b67ea88f915f82bf885691eae0f5a2` (main after EPOCH-3, PR #649).
> **Date**: 2026-12-02 (KST). **Branch**: `wip/362-gh-batch1`.

## 1. FREEZE
- `productionExecutionPin` / `trustedAdmissionWorkflowSha` unchanged (`42c6b752??); `admission-check.yml` untouched.
- `config/trusted_writer_set.json` / `epoch_manifest.json` / `trusted_checker_closure.json` unchanged.
- Required contexts 7/1 unchanged.

## 2. RECORD ??changed files (comments + summary `echo` text only)
| File | Hangul lines |
|---|---|
| `.github/workflows/byo-agent.yml` | 4 |
| `.github/workflows/tests-ci-unit-diagnostic.yml` | 3 |
| `.github/workflows/dependabot-auto-merge.yml` | 3 |
| `.github/workflows/byo-agent-selftest.yml` | 1 |
| `.github/workflows/bsec-integrity.yml` | 1 |
| `.github/workflows/repository_surface.yml` | 21 |
| `.github/actions/setup-axiom-toolchain/action.yml` | 23 |
| `.github/workflows/trusted-writer-set.yml` | 25 |
| `.github/workflows/observation.yml` | 41 |
| `.github/workflows/diagnostic-authority.yml` | 46 |
| **Total** | **168** |

- Acceptance: `rg -nP '[^\x00-\x7F\p{Latin}\p{Greek}\p{Common}\p{Inherited}]'` over the 11 paths ??empty.
- No `if:` / `needs:` / `permissions:` / `on:` / `uses:` / step-id / context-name / job-id change. No `[slice-engine]` step or `scope_` gate change.
- NOTE (deferred): .github/workflows/axiom-operational-slice.yml is whole-file contentHash-pinned by DEBT#575 in the immutable data/debt_registry.json (§0.5c), so its 7 Hangul lines remain; re-anchoring requires an explicit architect decision. unner-pool-acceptance.yml (DEBT#576) is likewise whole-file-pinned.
- setup-axiom-toolchain/action.yml is a trust-surface path ??merge-group blob comparison denies admission-check; audited MUST-T2 break-glass is used (architect pre-approved for #362). `repository_surface` (FROZEN, advisory) FAIL is the expected transition cost.

## 3. TOMBSTONE
Append merge commit SHA after landing.
