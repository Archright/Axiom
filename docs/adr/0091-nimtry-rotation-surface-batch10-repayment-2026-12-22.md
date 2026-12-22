# ADR-0091: nimtry rotation surface batch10 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0090. The batch removes no rule from the
registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry. All edited source files are existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area` and
`ssot-type-duplication` findings that remained after ADR-0090. Because the
changed paths are closure members, the batch re-anchors the closure value
records in `config/trusted_checker_closure.json` (same member set, blob
values only).

## Measured population and changes

The batch starts from the ADR-0090 baseline of 73 anchors and 69 identities
(with 58 warnings and 15 errors) and reduces the baseline to 68 anchors and
64 identities (with 53 warnings and 15 errors). Five identities are resolved
and no new or worsened finding is introduced:

1. `src/cli/axiom_engine.nim`: `prepareProofRun` delegates flipped-lane
   registry preparation, canonical target routing and refusal handling,
   frontier eligibility dispatch, and pre-hydrated row attachment to private
   helpers `prepRegistryFlippedLanes`, `resolvePreparedTarget`,
   `checkFrontierEligibility`, and `attachPreHydratedEligibility`. Target
   selection order, registry refusal wording, hydrated eligibility results,
   and the prepared run fields are unchanged.
2. `src/cli/axiom_engine.nim`: `runBatchVerification` delegates IR worker
   setup and JRPC claim promotion, IR batch diagnostics and vault manifest
   synchronization, the S9 refactoring reverification loop, and the final
   gate assessment and report projection to private helpers
   `prepareBatchIrExecution`, `logAndSyncIrBatchVault`,
   `runBatchRefactorLoop`, and `buildBatchVerificationReport`. IR results,
   persistent failure lists, refactor task ordering, evidence accumulation,
   gate events, and report JSON fields are unchanged.
3. `src/cli/axiom_engine.nim`: `runAxiomEngineCli` delegates proposition
   intake validation and logging, explicit project root resolution with
   Cargo Rust and Kani lane dispatch, and vault and Leanstral configuration
   loading to private helpers `ingestCliPropositions`,
   `setupAxiomEngineProjectContext`, and `loadAxiomEngineVaultConfig`.
   CLI outcome classes, refusal messages, lane outputs, and environment
   seeding order are unchanged.
4. `src/core/trusted/axiom_pragmas_types.nim`: the duplicate `PropertyKind`
   enum definition is removed; the include fragment consumes the existing
   definition from `src/core/trusted/axiom_pragmas_lite.nim`. Enum members
   and ordinals are unchanged.
5. `src/core/trusted/verification_model_types.nim`: the duplicate `NodeId`
   type and its borrowed equality and string operators are removed; the
   module imports and re-exports `NodeId`, `==`, `hash`, and `$` from
   `src/core/topology/symbol_interning.nim`. Type identity and operator
   behavior are unchanged.
6. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 73 to 68.

## Consequences

- Three closure `soc-surface-area` findings and two closure
  `ssot-type-duplication` findings are resolved without changing public
  signatures or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers. Moved existing string literals
  retain their original punctuation; moved comments were kept ASCII English.
  Untracked build artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report
  was New 0, Worsened 0, Resolved 5, Improved 0, Stable 69; after the baseline
  update the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 64.
- `./bin/nimtry --update-baseline src/` reports 68 violations with 64
  identities, 15 errors, and 53 warnings.
- Probe compile covering `axiom_engine`, `axiom_pragmas`,
  `axiom_pragmas_lite`, `verification_model_types`, and `symbol_interning`:
  PASS.
- Tests PASS: `tests/cli/test_axiom_engine.nim`,
  `tests/unit/test_lane_dispatch_equipped.nim` with `AXIOM_ROOT` set to the
  worktree root, `tests/unit/axiom_pragmas_test.nim`, and
  `tests/verification/test_trust_commit.nim`.
  `tests/trusted/test_ir_registry.nim` fails to compile with an undeclared
  `irTypeBitVec64` identifier on the unchanged batch9 base as well, so the
  failure is not introduced by this batch.
- `make nimtry-baseline-check`: OK (68 violations, 64 identities, version 3).
- `./bin/nimtry src/`: passed with 68 anchored violations, 64 identities,
  15 errors, and 53 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (561 violations, all at or
  below frozen baseline).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 250 files and
  645 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed; the
  type registry metadata was regenerated and then remained unchanged on the
  idempotent rerun).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 68 and the cap is 68).
- `make sloc-verify`: PASS (all SLOC verification checks passed).
- `make check-push-admissibility-integrity`: PASS (the declared gate set equals
  the executed gate set at 9 of 9, and universe membership is OK).

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
