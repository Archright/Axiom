# ADR-0063: nimtry rule precision fixes and second debt-repayment batch (2026-12-20)

## Status

Accepted. This record documents the second nimtry debt-repayment batch after
ADR-0062 and PR #1399. The batch changes no numeric policy threshold, removes
no rule from the registry, and changes no closure membership. It corrects
provable false-positive conditions in source-text and SSOT scanners and repays
real safety, layering, ratio-ownership, and leaf-import debt in closure members.

## Basis and measurement

PR #1399 reduced the v3 active ledger from 665 to 634 anchored violations
(warning 513, error 121). The largest remaining groups were 167 `solid-ocp`,
163 `feature-cardinality`, 90 `soc-surface-area`, 79
`ssot-type-duplication`, 47 `safety-forbidden-patterns`, 28
`safety-language-ban`, 15 `solid-forbidden-calls`, 14 `dry-duplicates`, 14
`hygiene-when-isMainModule-in-test`, 11 `solid-srp`, 3
`soc-leaf-module-imports`, 2 `ssot-ratio-owner`, and 1 `soc-layer-imports`.
Inspection of the scanner implementations and the flagged source lines found
several families that were reporting non-violations rather than debt, plus
several real violations that could be repaired without changing policy
thresholds.

## Rule precision fixes

1. `src/gate/rule_patterns.nim` now exports `codeHasToken`, a pure line scanner
   that ignores occurrences inside double-quoted string literals and comments.
   `src/gate/nimtry/test_hygiene.nim` uses it so test titles and fixture strings
   mentioning the `when isMainModule` idiom are no longer reported as entry
   points, and it exempts the `tests/negative/` negative-fixture tree whose
   files intentionally contain violating constructs as scanner inputs.
   `src/gate/nimtry/safety_queries.nim` uses the same lexical filter for
   `checkMainModule` and also recognizes `src/bin/` as a binary entry-point
   boundary alongside `src/cli/`, `src/mcp/`, and `src/gate/runners/`.

2. `checkLanguageBan` in `src/gate/nimtry/safety_queries.nim` now exempts
   `tests/fixtures/` and the exact template path
   `src/generated/build_env.nim.default`. The fixtures are test data inputs
   (Rust/LLBC probes, expected-output logs, workflow-poison inputs), not
   implementation languages, and the `.default` file is the materialization
   template for `build_env.nim`.

3. `checkTryWithoutExcept` context tracking now reads the full declaration
   signature, including multi-line pragma blocks, and honors an explicit
   declaration-level `raises:` list as an override of an enclosing file-scope
   `{.push raises: [].}`. It also treats `template` and `macro` declarations as
   expansion bodies rather than no-raise function bodies. This removes the four
   phantom findings on explicitly raising procs and on `withSnapshot`.

4. `ssot-type-duplication` in `src/gate/nimtry/ssot_queries.nim` previously
   grouped every type by name alone, so unrelated local types such as `Token`,
   `Verdict`, `FilePath`, or `GateResult` were merged into a single false
   duplication group. `TypeDefFact` now carries a canonical structural `shape`
   computed with `canonicalizePNode` of the type definition AST in
   `nimtry_extract_part3_part1.nim`, excluding source positions and comments.
   The query groups by name and shape and reports only identical definitions.
   Measured on the tree this leaves 11 genuine same-shape duplications instead
   of 79 name-only collisions.

5. `checkForbiddenCallsWrapper` in
   `src/gate/nimtry/solid_queries_dip_ocp.nim` skips a call when the calling
   module itself defines a function with the called name, so internal overload
   delegation inside `src/verification/solver/z3_pool.nim` is no longer treated
   as a cross-boundary concrete dependency.

## Real debt repayments

- Nine bare `except:` handlers were narrowed to typed handlers in
  `src/core/contracts/z3_extraction.nim` (4),
  `src/core/interfaces/git_ops_hub.nim` (1),
  `src/core/trusted/authoritative_hydration.nim` (3), and
  `src/verification/lean_lsp_protocol.nim` (1, narrowed to `Defect` after the
  preceding `CatchableError` arm; the local BareExcept warning suppression pair
  was removed).
- The pure `computeRelaxedThreshold` function moved from
  `src/cli/selection_state.nim` to `src/core/types/asi_types.nim` and is
  re-exported by `selection_state.nim`. `src/verification/batch_uap/loop_driver.nim`
  now imports the domain module instead of the presentation `cli/selection_state`,
  removing the single `soc-layer-imports` edge while preserving the public API.
- `src/cli/shared/baseline_snapshot_core.nim` now routes both VKD ratios through
  `initKernelRatio` and `defaultKernelRatio` from `core/types/vkd_types` instead
  of performing ad-hoc divisions, removing both `ssot-ratio-owner` findings.
- `src/core/types/verification_tier.nim` imports `core/trusted/axiom_pragmas`
  directly instead of the forwarding stub `core/axiom_pragmas`, satisfying the
  leaf-module import rule without changing behavior.

## Result

The regenerated v3 baseline contains 504 anchored violations in 494 unique
identities (warning 432, error 72), down from 634 after PR #1399 and 1233 at
the start of the repayment sequence. Measured family deltas against the PR
#1399 baseline are: `ssot-type-duplication` 79 to 11, `safety-language-ban`
28 to 0, `safety-forbidden-patterns` 47 to 31,
`hygiene-when-isMainModule-in-test` 14 to 1, `ssot-ratio-owner` 2 to 0,
`solid-forbidden-calls` 15 to 14, `soc-leaf-module-imports` 3 to 2, and
`soc-layer-imports` 1 to 0. The single remaining hygiene anchor is
`tests/unit/test_d2_persist.nim`, whose wrapper was left byte-identical because
`data/policy/go_critical_input_approvals.json` pins that test file as a
GO-critical input.

The remaining ledger is: `solid-ocp` 167, `feature-cardinality` 163,
`soc-surface-area` 90, `safety-forbidden-patterns` 31, `dry-duplicates` 14,
`solid-forbidden-calls` 14, `solid-srp` 11, `ssot-type-duplication` 11,
`soc-leaf-module-imports` 2, and `hygiene-when-isMainModule-in-test` 1. The
`data/debt_reduction_baseline.json` caps were lowered from 634 to 504.

No numeric threshold was changed by this record. Every source path changed
here is a member of `config/trusted_checker_closure.json`, so the closure
reanchor updates value hashes only and leaves membership and the path-set
digest unchanged.

## Verification

Commands run on the worktree rebased onto main at 5f2b74224 (the merge of PR
#1400, which includes PR #1399), using `bin/nimtry` built from the modified
closure sources:

- `AXIOM_ALLOW_TYPE_REGISTRY_WRITE=1 ./bin/hermetic_build` -> all hermetic pre-build checks passed; type registry metadata regenerated.
- `./bin/nimtry --update-baseline src/` -> baseline v3 updated: 504 violations (494 identities, warning 432, error 72).
- `./bin/nimtry src/` -> PASS - 504 violations (debt anchored) (identities: 494, errors: 72, warnings: 432).
- `./bin/nimtry --diff-baseline src/` -> New 0, Worsened 0, Improved 0, Resolved 0, Stable 494.
- `make nimtry-baseline-check` -> OK: 504 violations, 494 identities, version 3.
- `./bin/quality_ratchet_gate` -> nimtry Active Violations: 504 / Cap: 504, PASS.
- `make check-quality-gate` -> PASS, all at or below frozen baseline.
- `make sloc-verify` and `make check-push-admissibility-integrity` -> PASS.
- `./bin/reanchor_pin --ref <batch-commit>` dry-run -> OK no-drift.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub required status checks:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches
- GitHub merge queue:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue
