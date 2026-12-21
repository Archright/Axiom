# ADR-0086: nimtry rotation surface batch5 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0085 and PR #1442. The batch removes no rule
from the registry, changes no numeric policy threshold, adds no closure
member, and does not change any policy-lock entry. All edited source files
are existing trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area`
effective-SLOC findings that remained after PR #1442. Because the changed
paths are closure members, the batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0085 baseline of 98 anchors / 94 identities
(83 warnings, 15 errors) and reduces the baseline to 93 anchors / 89
identities (78 warnings, 15 errors):

1. `src/gate/orchestrator/hook/executor.nim`: `pollL2GatesWithTimeout`
   delegates exited-process finalization to private `finalizeExitedL2Gate`;
   timeout, signal, and still-running branches, memo and journal writes, and
   telemetry calls keep their original behavior.
2. `src/core/judge/smart_search.nim`: `generateSemanticHintWithStrategy`
   delegates the hint-comment branch to private `hintCommentSearch` and the
   interval-abstraction branch to private `intervalAbstractionSearch`;
   source/doc search order, confidence values, and log messages are unchanged.
3. `src/cli/wf_render.nim`: `jsonFromOrchestrationReport` delegates per-node,
   execution-stat, depth-stat, and runtime-meta JSON projection to five
   private helpers; every field name, value expression, and ordering is
   unchanged.
4. `src/core/diagnostics/refactoring_engine.nim`:
   `applyRefactoringTemplate` delegates the per-pattern line transformation
   block to private pure `applyPatternTransform`; patterns, idempotency
   guards, and inserted text are unchanged.
5. `src/cli/cert_cli.nim`: `reconcileCerts` delegates the per-projection
   apply transaction to private `applyProjectionToVault`; refusal messages,
   exit codes, atomic replace behavior, and stale-name removal are unchanged.
6. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 98 to 93.

## Consequences

- Five closure `soc-surface-area` findings are resolved without changing public
  signatures or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers. The generator's existing em dash
  template in negative-constraint strings is retained; untracked build
  artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/` before baseline update reports
  New 0 / Worsened 0 / Resolved 5 / Stable 89.
- `./bin/nimtry --update-baseline src/` reports 93 violations (89 identities,
  15 errors, 78 warnings).
- Probe compile covering the five changed modules: PASS.
- Tests PASS: `tests/gateway/orchestrator_hook_feature_test.nim`,
  `tests/unit/orchestrator_timeout_overflow_test.nim`,
  `tests/unit/orchestrator_hook_entry_test.nim`,
  `tests/unit/smart_search_test.nim`,
  `tests/unit/refactoring_engine_test.nim`,
  `tests/unit/test_deterministic_report.nim`,
  `tests/unit/test_assurance_tier_node_report.nim`, and
  `tests/cli/test_cert_cli.nim`.
- `./bin/quality_gate_runner --full-tree`: PASS (560 violations, all at or
  below frozen baseline).
- `make nimtry-baseline-check`, `./bin/nimtry src/`,
  `./bin/nimtry --diff-baseline src/`, `./bin/decision_binding_checker`
  (the ratchet measured 249 files and 643 reasons, which is below the permitted limit of 252 files and 673 reasons),
  `./bin/hermetic_build`, `make check-arch`, `make quality-ratchet`
  (93 / 93), `make sloc-verify`, and
  `make check-push-admissibility-integrity`: PASS.
- Added non-ASCII lines in source diff: 0. Generated metadata retains the
  generator's existing em dash template.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
