# ADR-0108: nimtry rotation surface batch22 repayment (2026-12-23)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment batch
after ADR-0106. The batch removes no rule from the registry, changes no numeric
policy threshold, adds no closure member, and does not change any policy-lock
entry. The only edited source file is an existing trusted-checker closure member,
and the closure membership set is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining nimtry
findings without weakening thresholds, rules, gates, or baselines. This batch
applies that approval to the two closure-member `soc-surface-area` findings for
`src/verification/batch_uap/loop_driver.nim` that remained after ADR-0106. Because
the changed path is a closure member, the batch re-anchors the closure value
record in `config/trusted_checker_closure.json` (the same member set, with only
the blob value updated).

## Measured population and changes

The batch starts from the batch21 baseline of 56 anchors and 52 identities
(with 41 warnings and 15 errors) and reduces the baseline to 54 anchors and 50
identities (with 39 warnings and 15 errors). Two identities are resolved, and no
new or worsened finding is introduced:

1. The separate import lines in `src/verification/batch_uap/loop_driver.nim` are
   consolidated into bracket imports and standalone imports with the same module
   set. The nimtry import fact count for the module drops from 60 to 17, below
   the gate layer ceiling of 40. The quality gate resolves every module in the
   bracket and standalone imports to the same layer edge as before. The six
   local modules that anchor the batch-uap dependency subtree and the two
   stages/types modules stay as standalone imports so the closure deriver
   follows them without relying on bracket-import parsing.
2. The 662 effective-SLOC `runBatchUapOrchestration` body is split into private
   phase helpers in the same module: `populateIrPipeline`,
   `initBatchRunState`, `primeAndPlan`, `runSequentialStage1`,
   `persistProvenCertificate`, `runSequentialProofStages`,
   `runParallelDepthPhase`, and `runDepthLoop`. The body statements, log
   messages, counters, budget and circuit-breaker state, certificate persistence
   and canonical promotion classification, PBT adapter hook, and return paths
   are preserved. The exported surface is unchanged at 8 functions, and the
   largest function in the module is now 134 effective SLOC, below the 150
   limit.
3. `SequencedStage1Result` carries the stage-1 payload as a reference field and
   an explicit presence flag, avoiding an uninitialized optional payload while
   keeping the same control flow and terminal branches.
4. Moved comment text is ASCII English. Existing non-ASCII string literals use
   Nim unicode escape syntax with the same runtime bytes, so the added source
   lines are pure ASCII.
5. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 56 to 54.

## Consequences

- Two closure `soc-surface-area` findings are resolved without changing any
  public symbol or behavior.
- No closure member set, FROZEN path, policy-lock entry, or gate threshold is
  modified; the only changed source path is an existing closure member.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private declarations. Untracked build artifacts are
  not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report was
  New 0, Worsened 0, Resolved 2, Improved 0, Stable 50; after the baseline
  update the report is New 0, Worsened 0, Improved 0, Resolved 0, Stable 50.
- `./bin/nimtry src/` reports 54 violations with 50 identities, 15 errors, and
  39 warnings.
- `nim check` on `src/verification/batch_uap/loop_driver.nim`: PASS with only
  the pre-existing unused `lean_lsp_compiler` import warning.
- `make nimtry-baseline-check`: OK (54 violations, 50 identities, version 3).
- `./bin/quality_gate_runner --full-tree`: PASS (552 violations, all at or
  below the frozen baseline).
- `./bin/decision_binding_checker`: PASS (measured output remains below the
  permitted limit).
- `./bin/func_first_gate --check`: PASS.
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed).
- `./bin/core_purity_gate --check`: PASS (no new core purity violations).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (active violations 54, cap 54).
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
