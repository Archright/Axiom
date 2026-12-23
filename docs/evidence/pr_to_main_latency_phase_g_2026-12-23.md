# PR to main latency: Phase G measurement log

Date: 2026-12-23 (UTC). Repository: Archright/Axiom. All numbers are taken from
GitHub Actions run/job logs (REST API), not estimates.

## Landed changes covered by this record

| PR | Change | Merge commit |
|----|--------|--------------|
| #1509 / #1511 | scoped B/G func-first judge (judgment core + bracket imports) | (earlier) |
| #1513 | judge hardening + release build of `bin/func_first_gate` | 96e3f3561 |
| #1514 | B-owned oracle switched to scoped B/G paired judgment with claimed-list validation | 7b0da9494 |
| #1516 | `verify-contract` G2/G6G4 parallel lanes + G1 slot build skipped when `bin/ax` provenance passes | 7427f5a1d |

## 1. Scoped func-first oracle (post-#1514)

### Docs-only PR (scoped, zero affected modules) - PR #1517

- push 18:00:32Z -> workflow run created 18:00:37Z -> `func-first-oracle` job started
  18:02:03Z (GitHub-hosted runner queue wait 85s) -> job completed 18:03:33Z.
- job wall: **1m30s** (was 17m07s for the same job on the pre-scoped oracle in #1513).
- evidence: `scope_mode=scoped`, `scope_verdict=PASS`, `changed_files=[docs/evidence/...]`,
  `affected_modules=0`, `fallback_reason=""`.
- log: `[func_first] Scope mode: scoped`, `Affected modules: 0`.

### Negative control (pure proc added to a src module) - draft PR #1518 (closed)

- change: `proc axiomScopedNegativeControlPure*(): int = 41` appended to
  `src/core/global_symbol_graph_types.nim`.
- evidence: `scope_mode=scoped`, `scope_verdict=FAIL`, `oracle_exit_code=1`,
  changed files 1, affected modules 20 (reverse import closure), base violations in
  scope 43 -> candidate 44, `[func_first] FAIL: 1 func-first regression(s) in scoped judgment`.
- job wall: 3m06s (includes scoped closure probe of 20 modules).

### Global-file fallback (full-fallback) - PR #1514 / #1516

- PR #1514 touches `.github/workflows/axiom-operational-slice.yml`:
  `scope_mode=full-fallback`, `fallback_reason=global-config-or-gate-change:.github/workflows/axiom-operational-slice.yml`,
  `affected_modules=1322` (full tree), verdict PASS, job wall 10m21s.
- PR #1516 touches `Makefile` and `tools/local_purity_check.nim`:
  `scope_mode=full-fallback`, `fallback_reason=global-config-or-gate-change:Makefile`,
  `affected_modules=1322`, verdict PASS; PR-event job 12m38s, merge-group job 17m25s
  (runner load dependent). This is the expected fail-closed path for global compile inputs.

## 2. verify-contract lanes (#1516)

The baseline measurement is merge-queue run 51376701059 at 16:17 UTC on 2026-12-23.
In that run the `verify-contract` step took 294 seconds in total: about 10 seconds
for the shared artifact prebuild, the maximum of the two fan-out lanes (g2g6g4 at
181 seconds and g1 at 216 seconds), and about 61 seconds for G7. The G1 lane itself
was the `nimble build` at 141.7 seconds plus the mutation harness execution at
58.8 seconds.

After the change landed in #1516 the measured lane wall times were:

```
run                            verify-contract   g2    g6g4   g1
PR #1516 (51401081982)        186s              105s  108s   101s
MG #1516 (51404159821)        172s              -     -      -
```

- G1 log: `[PHASE] nimble build (skipped: prebuilt AXIOM_AX_BIN) +0.0s`, then the
  mutation harness oracle compiles (8 compiles, ~75s total) - the ~140s in-slot
  `nimble build` is gone when `bin/ax --check-provenance` passes.
- G2 and G6/G4 now run as parallel lanes; g2g6g4 serial pair 181s -> max(105s, 108s).

## 3. End-to-end PR -> merge observations

### PR #1516 (Makefile change => full-fallback oracle path)

- push 18:00:07Z -> PR green 18:14:03Z (**13m56s**; critical path = func-first-oracle
  full-fallback 12m38s; all other PR checks green by 18:10:48Z).
- queued 18:14:46Z -> merge_group jobs started 18:14:56Z (10s).
- merge_group required checks: axiom-operational-slice 407s (includes cold 138s
  `make ci-compile -j4` because the Makefile recipe hash rotates the B-layer key),
  readiness-payload 114s, readiness-verdict 5s; admission-gate-v2 run 51404160898
  finished admission-check at 18:24:11Z (9m15s from MG start; critical chain:
  candidate-build-arm 290s [compile 242s], gateway-shards max 79s,
  gateway-identity-gate/proof-reconcile 42s, executed-jobs 3s, mint-publish 34s,
  admission-check 4s).
- merge_group completed 18:32:31Z and PR merged 18:32:56Z. MG wall **18m00s**,
  dominated by the full-fallback func-first oracle (17m25s); without it the MG wall
  would have been ~10m (admission-gate 9m15s / AOS chain 8m47s).

### PR #1517 (docs-only, scoped)

- PR green at 18:10:48Z = **10m16s** after push (pre-#1516: AOS verify-contract 285s,
  readiness-payload 126s, plus 2m of GitHub-hosted runner queue wait).
- With #1516's 186s verify-contract this path is expected to drop by ~100s.

## 4. Remaining gaps to the 10-minute end-to-end target

- merge_group critical path is admission-gate-v2 (candidate-build-arm 242s compile)
  and, on source changes, cold `make ci-compile -j4` (~113-142s) when the B-layer
  key rotates with the source/recipe closure.
- full-fallback func-first oracle (Makefile/workflow/global-input PRs) takes
  10-17 minutes in release mode; scoped path is 1.5-3 minutes.
- readiness-payload (114-126s) is serial after axiom-operational-slice; its
  `provision-scope` cannot drop `~/.elan` because the readiness E2E runs `ax prove`
  (Lean kernel).
- required context set still contains both `axiom-operational-slice` and the
  `readiness-verdict` join that already asserts it (Phase F consolidation pending).