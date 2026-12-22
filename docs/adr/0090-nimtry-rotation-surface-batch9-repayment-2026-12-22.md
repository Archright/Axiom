# ADR-0090: nimtry rotation surface batch9 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0089. The batch removes no rule from the
registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry. All edited source files are existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area`
effective-SLOC findings that remained after ADR-0089. Because the changed
paths are closure members, the batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0089 baseline of 78 anchors and 74 identities
(with 63 warnings and 15 errors) and reduces the baseline to 73 anchors and
69 identities (with 58 warnings and 15 errors). Five identities are resolved
and no new or worsened finding is introduced:

1. `src/verification/accounting/run_accounting.nim`: `reduceRunAccounting`
   delegates the complete derivations text construction to pure helper
   `runAccountingDerivations`. The returned derivation strings, their order,
   and their punctuation are unchanged.
2. `src/verification/batch_uap/loop_depth_scheduler.nim`:
   `processOneNodeParallelBody` delegates the pre-sieve decision branch, the
   Spacer CHC bypass projection, and the UAP outcome projection to private
   pure helpers `applyParallelPreSieveStage`, `applyParallelSpacerBypass`,
   and `applyParallelUapOutcome`. Stage ordering, wall-clock solver timing,
   breaker weights, node reports, summaries, and certificate inputs are
   unchanged.
3. `src/verification/batch_uap/loop_depth_scheduler.nim`:
   `runParallelDepthBatchUap` delegates pending-item filtering, shared
   context construction, worker and sequential execution, and deterministic
   result merging to private helpers `filterParallelDepthPendingItems`,
   `buildParallelNodeContext`, `executeParallelDepthNodes`, and
   `mergeParallelDepthResults`. Request limits, cache-hit counts, worker
   reorder buffering, main-thread certificate writes, summary cache updates,
   refactor triggers, circuit breaker behavior, and the continue flag are
   unchanged.
4. `src/verification/lean_lsp_proof_search.nim`: `runDynamicProofSearch`
   delegates snapshot and reset processing, attempt diagnostics logging,
   successful artifact persistence, next-tactic selection, and I/O failure
   handling to private helpers `recordDynamicSearchAttempt`,
   `logDynamicSearchAttempt`, `completeDynamicSearchAttempt`,
   `selectNextDynamicTactic`, and `handleDynamicSearchIoError`. Search order,
   goal deltas, reset triggers, result fields, diagnostics, stage logs, and
   timeout process cleanup are unchanged.
5. `src/verification/cert_writer.nim`: `writeCertificateFromUapResult`
   delegates evidence validation, base certificate payload construction,
   canonical evidence attachment, certificate v3 finalization, and journal,
   attestation, and file persistence to private helpers
   `prepareUapCertificateWrite`, `buildUapCertificateBase`,
   `attachUapCanonicalEvidence`, `finalizeUapCertificateV3`, and
   `persistUapCertificate`. The canonical-directory write refusal remains
   outside the local exception handler and still propagates to the caller.
   Status demotion, evidence bindings, claim fields, digests, trust commit
   ordering, signing failures, observer callbacks, and warning messages are
   unchanged.
6. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 78 to 73.

## Consequences

- Five closure `soc-surface-area` findings are resolved without changing
  public signatures or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers. Moved existing string literals
  retain their original punctuation; moved comments were kept ASCII English.
  Untracked build artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before baseline update the report was
  New 0, Worsened 0, Resolved 5, Improved 0, Stable 69; after baseline update
  the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 69.
- `./bin/nimtry --update-baseline src/` reports 73 violations with 69
  identities, 15 errors, and 58 warnings.
- Probe compile covering the four changed modules: PASS.
- Tests PASS: `tests/verification/test_cert_writer_general_path.nim`,
  `tests/verification/test_cert_writer_claim_branch.nim`,
  `tests/verification/test_wave5_cert_writer_commit.nim`,
  `tests/unit/test_cert_writer_v3.nim`,
  `tests/unit/test_chc_pipeline_preservation.nim`,
  `tests/verification/test_wave4_writer_commit.nim`,
  `tests/verification/test_wave2_loop_cutover.nim`,
  `tests/unit/phase_x10_accounting_test.nim`, and
  `tests/unit/batch_uap_orchestrator_test.nim`.
  `tests/verification/test_lean_provenance_consistency.nim` and
  `tests/unit/test_certificate_lifecycle_v3_test.nim` stop before certificate
  writing because `canonicalLeanKernelCheck` cannot resolve a Lean executable
  in this local environment.
- `make nimtry-baseline-check`: OK (73 violations, 69 identities, version 3).
- `./bin/nimtry src/`: passed with 73 anchored violations, 69 identities,
  15 errors, and 58 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (561 violations, all at or
  below frozen baseline).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 250 files and
  645 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed; the
  type registry metadata was regenerated and then remained unchanged on the
  idempotent rerun).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 73 and the cap is 73).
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
