# ADR-0085: nimtry rotation surface batch4 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0084 and PR #1442. The batch removes no rule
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

The batch starts from the ADR-0084 baseline of 103 anchors / 99 identities
(88 warnings, 15 errors) and reduces the baseline to 98 anchors / 94
identities (83 warnings, 15 errors):

1. `src/verification/proof_state_builder.nim`: hoists the nested pure procs
   `statusToProofState`, `statusToCertStatus`, and `hydrateCertificateClaim`
   from `hydrateProofStateFromTrustCommitJournal` to module-private scope.
   The journal walk, entry construction, certificate fields, and return shape
   are unchanged.
2. `src/cli/precompile_gates.nim`: `main` delegates the closure-manifest
   generation block to private `ensureClosureManifests`; the early exit for
   an empty target list becomes a helper return, and failure exit codes,
   logging, and command construction are unchanged.
3. `src/core/trusted/private/ir_to_smt_chunk2.nim`: `irExprToSmt` delegates
   the `irCall` branch to private pure `irCallToSmt`; all call-name cases,
   sort-aware branches, and emitted SMT strings are unchanged.
4. `src/cli/axiom_engine.nim`: hoists the nested pure `findRemTerm` walk from
   `synthesizeBase32RemRangeCandidate` to module-private `findRemModTerm`
   with explicit `param` and `divisor` parameters; traversal order and match
   condition are unchanged.
5. `src/verification/cert_promotion.nim`: hoists the promotion deep-verify
   callback to private `promotionDeepVerifyCallback` and extracts the
   verifier-set aggregation into private `promotionAggregateEligibility`;
   verifier lists, aggregate call, and rejection message are unchanged.
6. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 103 to 98.

## Consequences

- Five closure `soc-surface-area` findings are resolved without changing public
  signatures or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers and renamed callback entry.
  The generator's existing em dash template in negative-constraint strings is
  retained; untracked build artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/` before baseline update reports
  New 0 / Worsened 0 / Resolved 5 / Stable 94.
- `./bin/nimtry --update-baseline src/` reports 98 violations (94 identities,
  15 errors, 83 warnings).
- Probe compile covering the five changed modules: PASS.
- Tests PASS: `tests/verification/test_proof_state_projection.nim`,
  `tests/gateway/precompile_gates_feature_test.nim`,
  `tests/trusted/test_ir_to_smt.nim`, `tests/cli/test_axiom_engine.nim`,
  `tests/unit/test_cert_promotion.nim`,
  `tests/gateway/certificate_hydration_test.nim`, and
  `tests/unit/promotion_semantics_test.nim`. The pre-existing
  `tests/unit/test_base32_rem_binding.nim` domain-load failure reproduces on
  the unchanged n8 base in this local environment.
- `make nimtry-baseline-check`, `./bin/nimtry src/`,
  `./bin/nimtry --diff-baseline src/`, `./bin/quality_gate_runner --full-tree`
  (561 violations), `./bin/decision_binding_checker` (249 files / 643 reasons,
  baseline allows 252 / 673), `./bin/hermetic_build`, `make check-arch`,
  `make quality-ratchet` (98 / 98), `make sloc-verify`, and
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
