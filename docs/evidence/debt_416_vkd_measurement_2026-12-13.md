# DEBT#416 / issue #672 VKD measurement update (2026-12-13)

> **Type**: measurement evidence record. Scope: DEBT#416 / issue #672.
> This note records the current canonical measured values. It does not close
> #672 and does not move `data/baseline.json`.

## 1. Canonical measured values (main `e01408dc`)

| Source | Field | Value |
|---|---|---|
| `data/baseline.json` | `metrics.vkd` | `verified=1`, `total=18`, `ratio=0.05555555555555555` |
| `data/baseline.json` | `metrics.rawKernelCoverage` | `verified=1`, `total=30`, `ratio=0.03333333333333333` |
| `data/baseline.json` | `vkdFixed4` | `"0.0333"` |
| `data/verification_scope.lock` | scope | `kernel_total=30`, `vksTotal=18`, `kernel_exempt_symbols=12` |
| `config/readiness_policy.json` | `r7.vkdContract.vksSize` | `18` (`kernel 30 - exempt 12`) |

The canonical VKD measurement is one verified symbol out of eighteen, and the raw kernel coverage measurement is one verified symbol out of thirty.

## 2. Historical values (stale, preserved as history)

- `docs/evidence/declaration_sync_2026-11-20.md` recorded VKD `0/23` and raw
  kernel `0/40` with denominators `23/40/17`.
- The `18~25/40` range in the migrated DEBT#416 entry was a raw-kernel-coverage
  projection and was never observed.
- The 2026-12-12 comment on #672 corrected the denominator direction
  (`23 -> 18`, `40 -> 30`, `17 -> 12`); ADR-0058 states that historical
  `23/40/17` must not be arithmetic-rewritten.

## 3. Evidence trail

- #1214 (merged 2026-12-11) added tail-position value-form `ckIfStmt` wire
  support, resolving the DEBT#547 / #696 certified-subset wire blocker; #696 is
  closed COMPLETED.
- #1208 comment (2026-12-12) records `bin/ax prove --limit 1 --target
  'src/core/orchestrator/orchestrator_vault.nim::safeSpeedupRatioCore'` ->
  PASS, `verified=1/30`, with fresh runtime certificate
  `data/trusted/certificates/9c1416451ef73acc30e06acdec9e95da6509f1b66db98e79f827883014d5472e.json`
  (`certGreen`, `dual-verified`, `unsat`).
- #1208's remaining blocker is `ax cert reconcile` returning `AMBIGUOUS`
  (`variants: 2`), not the wire set.
- #697 (DEBT#548) remains open: cache-invalidation recovery. ADR-0058 is
  Accepted 2026-12-12 (scope-limited to PR-E1 `normalizeMaxWorkers`, with
  `proximityScore` `UNREACHABLE`, and a separate PR-E2 CI epoch cutover). The
  full-recovery measurement is superseded by #697.

## 4. Record status

`data/debt_registry.json` was retired by ADR-0052 (2026-12-03/04); GitHub Issues
is the debt-intent/lifecycle authority (`docs/spec/debt_issue_registry_contract.md`).
The measured update is recorded on issue #672; no JSON debt registry is
recreated, and no baseline, certificate, or VKD metric is hand-edited.
DEBT#416 remains open.
