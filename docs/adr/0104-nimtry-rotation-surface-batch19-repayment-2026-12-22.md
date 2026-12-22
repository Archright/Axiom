# ADR-0104: nimtry rotation surface batch19 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment batch
after ADR-0099. The batch removes no rule from the registry, changes no numeric
policy threshold, adds no closure member, and does not change any policy-lock
entry. All edited source files are existing trusted-checker closure members, and
the closure membership set is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining nimtry
findings without weakening thresholds, rules, gates, or baselines. This batch
applies that approval to the closure-member `soc-surface-area` exported-function
finding for `src/core/interfaces/git_operations.nim` that remained after
ADR-0099. Because the changed paths are closure members, the batch re-anchors
the closure value records in `config/trusted_checker_closure.json` (the same
member set, with only the blob values updated).

## Measured population and changes

The batch starts from the batch18 baseline of 60 anchors and 56 identities
(with 45 warnings and 15 errors) and reduces the baseline to 59 anchors and 55
identities (with 44 warnings and 15 errors). One identity is resolved, and no
new or worsened finding is introduced:

1. The shared Git operation types and the canonical `findRealGit` implementation
   move from `src/core/interfaces/git_operations.nim` to the existing
   closure-member module `src/core/interfaces/git_ops_hub.nim`. The moved type
   set is `MergeStrategy`, `MergeResult`, `GitExitCode`, `GitError`,
   `GitOperations`, `LiveGitOps`, `DryRunGitOps`, and `MockGitOps`. The
   `findRealGit` body is unchanged and the hub no longer imports the facade, so
   the implementation modules can share the types without an import cycle.
   Moved comment text was normalized to ASCII English.
2. The `DryRunGitOps` implementation block (the `newDryRunGitOps` constructor
   and its ten operations) moves to the existing closure-member module
   `src/core/gate/git_snapshot.nim`. The `MockGitOps` implementation block (the
   `newMockGitOps` constructor and its ten operations) moves to the existing
   closure-member module `src/core/gate/git_index_mtime_cache.nim`. Function
   bodies, defaults, result values, and command arguments are unchanged.
3. `git_operations.nim` imports the three receiver modules and explicitly
   re-exports every moved symbol, and it keeps the `LiveGitOps` implementation,
   `runGit`, `runGitEx`, `gitError`, the `$` conversion, and the `GitExitCode`
   equality operator. Existing importers therefore observe the same public API.
   The facade now exports 16 functions (under the core layer ceiling of 20),
   `git_ops_hub.nim` exports 3 functions, `git_snapshot.nim` exports 16
   functions, and `git_index_mtime_cache.nim` exports 17 functions. The private
   helper functions `gitProcessCmd`, `okMerge`, and both `toGitError` overloads
   stay in the facade for the `LiveGitOps` implementation.
4. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 60 to 59.

## Consequences

- One closure `soc-surface-area` exported-function finding is resolved without
  changing any public symbol or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all changed source paths are existing closure members.
- The tracked generated projection
  `src/generated/type_registry_metadata.json` is regenerated for the moved
  declarations. No new prose comments are added, and untracked build artifacts
  are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report was
  New 0, Worsened 0, Resolved 1, Improved 0, Stable 55; after the baseline
  update the report is New 0, Worsened 0, Improved 0, Resolved 0, Stable 55.
- `./bin/nimtry src/` reports 59 violations with 55 identities, 15 errors, and
  44 warnings.
- Probe compile covering the `git_operations` re-exports, the `git_ops_hub`
  types, and the `DryRunGitOps` and `MockGitOps` operations: PASS.
- Tests PASS: `tests/unit/git_operations_test.nim`,
  `tests/unit/io_executor_test.nim`, `tests/cli/test_merge_cli.nim`, and
  `tests/gateway/gate_hook_feature_test.nim`.
- `make nimtry-baseline-check`: OK (59 violations, 55 identities, version 3).
- `./bin/quality_gate_runner --full-tree`: PASS (554 violations, all at or
  below the frozen baseline).
- `./bin/decision_binding_checker`: PASS (measured 252 files and 646 reasons,
  below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed, and the
  type registry metadata stayed unchanged on the idempotent rerun).
- `./bin/core_purity_gate --check`: PASS (no new core purity violations).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (active violations 59, cap 60).
- `make sloc-verify`: PASS (all SLOC verification checks passed).
- `make check-push-admissibility-integrity`: PASS (declared == executed: 9 = 9;
  universe membership OK).

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
