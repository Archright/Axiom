# ADR-0089: nimtry rotation surface batch8 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0088 and PR #1446. The batch removes no rule
from the registry, changes no numeric policy threshold, adds no closure
member, and does not change any policy-lock entry. All edited source files
are existing trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area`
effective-SLOC findings that remained after ADR-0088. Because the changed
paths are closure members, the batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0088 baseline of 83 anchors and 79 identities
(with 68 warnings and 15 errors) and reduces the baseline to 78 anchors and
74 identities (with 63 warnings and 15 errors). Five identities are resolved
and no new or worsened finding is introduced:

1. `src/verification/batch_uap/loop_driver.nim`: `stage2Budget` delegates the
   IR pipeline short-circuit terminal branches to two private helpers,
   `stage2IrBaseTerminal` and `stage2IrDisproofTerminal`. The original branch
   order is preserved by calling the base terminal helper first and the
   disproof terminal helper second. Payload fields, obligation verdicts,
   skip reasons, evidence, counterexamples, and summary construction are
   unchanged.
2. `src/verification/ledger_side_ref.nim`: `localGitLedgerTransport`
   delegates bare-repository preparation, fetch, post, patch, and tip
   operations to module-private helpers `localGitEnsureRepo`,
   `localGitLedgerFetch`, `localGitLedgerPost`, `localGitLedgerPatch`, and
   `localGitLedgerTip`. The helpers return small status tuples instead of
   adding new Result-returning functions; the existing transport closures
   remain thin adapters with their original Result signatures. URL dispatch,
   tree index handling, CAS updates, refusal messages, and temp-file cleanup
   are unchanged.
3. `src/verification/rust_rust_pipeline.nim`: `rustSubjectIssuance`
   delegates extraction provenance binding to private
   `bindRustSubjectProvenance` and kernel counterexample confirmation to
   private `confirmRustKernelCounterexample`. Stage names, failure reasons,
   fail-closed branches, issuer ordering, evidence digests, certificate
   claims, and returned issuance fields are unchanged; each recorded
   `blockSite` remains a non-empty file-and-line location.
4. `src/verification/solver/z3_pool.nim`: `z3ExecPersistent` delegates
   teardown telemetry to private `z3FinalizeTelemetry`, the large-payload
   file fallback to private `z3LargePayloadFallback`, and the persistent
   read and retry exchange to private `runZ3PersistentExchange`. The
   exchange helper receives the caller's `z3Result` variable so the deferred
   telemetry observes the same status and payload as before. Worker leases,
   readiness restarts, deterministic envelopes, sentinel handling, clean
   context resets, deadlines, retry budgets, and error strings are unchanged;
   the gate-release block uses an explicit exception release and re-raise
   with the same release-always semantics.
5. `src/core/trusted/ast_to_ir.nim`: `convertBodyFrom` delegates range-loop
   conversion, collection-loop desugaring, and while-loop conversion to pure
   helpers `convertRangeForStmt`, `convertCollectionForStmt`, and
   `convertWhileStmt`. The generated IR expressions, let-binding wrappers,
   early-return chain, loss marks, and statement ordering are unchanged.
6. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 83 to 78.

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
  New 0, Worsened 0, Resolved 5, Improved 0, Stable 74; after baseline update
  the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 74.
- `./bin/nimtry --update-baseline src/` reports 78 violations with 74
  identities, 15 errors, and 63 warnings.
- Probe compile covering the five changed modules: PASS.
- Tests PASS: `tests/verification/test_local_git_ledger_transport.nim`,
  `tests/unit/test_chc_pipeline_preservation.nim`,
  `tests/unit/ast_to_ir_test.nim`, and
  `tests/unit/z3_budget_clamp_test.nim`. The pre-existing environment
  failures of `tests/gateway/rust_subject_provenance_issuance_test.nim`
  reproduce identically on the batch7 base.
- `make nimtry-baseline-check`: OK (78 violations, 74 identities, version 3).
- `./bin/nimtry src/`: PASS (78 violations, 74 identities, 15 errors,
  63 warnings).
- `./bin/quality_gate_runner --full-tree`: PASS (562 violations, all at or
  below frozen baseline).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 249 files and
  643 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed;
  type registry metadata unchanged and idempotent).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 78 and the cap is 78).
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
