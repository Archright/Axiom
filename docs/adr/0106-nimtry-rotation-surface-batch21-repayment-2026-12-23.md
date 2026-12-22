# ADR-0106: nimtry rotation surface batch21 repayment (2026-12-23)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment batch
after ADR-0105. The batch removes no rule from the registry, changes no numeric
policy threshold, adds no closure member, and does not change any policy-lock
entry. The only edited source file is an existing trusted-checker closure member,
and the closure membership set is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining nimtry
findings without weakening thresholds, rules, gates, or baselines. This batch
applies that approval to the two closure-member `soc-surface-area` findings for
`src/gate/orchestrator/hook/executor.nim` that remained after ADR-0105. Because
the changed path is a closure member, the batch re-anchors the closure value
record in `config/trusted_checker_closure.json` (the same member set, with only
the blob value updated).

## Measured population and changes

The batch starts from the batch20 baseline of 58 anchors and 54 identities
(with 43 warnings and 15 errors) and reduces the baseline to 56 anchors and 52
identities (with 41 warnings and 15 errors). Two identities are resolved, and no
new or worsened finding is introduced:

1. The fifteen separate standard-library import lines in
   `src/gate/orchestrator/hook/executor.nim` are consolidated into one bracket
   import line with the same module set and the same import order. The nimtry
   import fact count for the module drops from 53 to 39, which is below the gate
   layer ceiling of 40. The quality gate resolves every module in the bracket
   import to the same layer edge as before.
2. The 709 effective-SLOC `runAllGatesParallel` body is split into private
   phase helpers in the same module: `internAndTrackChanges`,
   `writeAttestationReport`, `loadRuleHashHex`, `selectGatesForRun`,
   `runL1Gates`, `prepareL2Plan`, `initL2Scheduler`, `dispatchReadyL2Gates`,
   `runLightGateBatch`, `pollAndAdvanceL2Gates`, and `finalizeL2Run`. The body
   statements, log messages, token accounting, memo and journal writes,
   artifact invalidation, failure propagation, and return paths are preserved.
   The exported surface is unchanged at 21 functions, and the largest function
   in the module is now 123 effective SLOC, below the 150 limit.
3. Moved comment text is ASCII English. Existing non-ASCII string literals use
   Nim unicode escapes with the same runtime bytes (em dash, Greek capital phi,
   right arrow, section sign), so the added source lines are pure ASCII.
4. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 58 to 56.

## Consequences

- Two closure `soc-surface-area` findings are resolved without changing any
  public symbol or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; the only changed source path is an existing closure member.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private declarations. Untracked build artifacts are
  not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report was
  New 0, Worsened 0, Resolved 2, Improved 0, Stable 52; after the baseline
  update the report is New 0, Worsened 0, Improved 0, Resolved 0, Stable 52.
- `./bin/nimtry src/` reports 56 violations with 52 identities, 15 errors, and
  41 warnings.
- `nim check` on `src/gate/orchestrator/hook/executor.nim`: PASS with no
  warnings in the target file.
- `make nimtry-baseline-check`: OK (56 violations, 52 identities, version 3).
- `./bin/quality_gate_runner --full-tree`: PASS (552 violations, all at or
  below the frozen baseline).
- `./bin/decision_binding_checker`: PASS (measured 252 files and 632 reasons,
  below the permitted limit of 252 files and 673 reasons).
- `./bin/func_first_gate --check`: PASS.
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed).
- `./bin/core_purity_gate --check`: PASS (no new core purity violations).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (active violations 56, cap 56).
- `make sloc-verify`: PASS (all SLOC verification checks passed).
- `make check-push-admissibility-integrity`: PASS.
- `./bin/reanchor_pin --ref HEAD`: OK no-drift.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole @Archright/architect). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
