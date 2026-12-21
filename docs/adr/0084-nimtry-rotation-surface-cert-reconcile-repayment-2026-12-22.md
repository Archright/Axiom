# ADR-0084: nimtry closure surface cert-reconcile repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0083 and PR #1442. The batch removes no rule
from the registry, changes no numeric policy threshold, adds no closure
member, and does not change any policy-lock entry. All edits are in existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area`
effective-SLOC findings that remained after PR #1442. Because the changed
path is a closure member, the batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0083 baseline of 105 anchors / 101 identities
(90 warnings, 15 errors) and reduces the baseline to 103 anchors / 99
identities (88 warnings, 15 errors):

1. `src/verification/cert_reconcile.nim`: `projectReferenceCertificate`
   delegates NC1/NC2/NC3 candidate classification to private
   `classifyBoundJournalCandidates`. Candidate sorting stays in the caller;
   binding and closure failure precedence, journal reads, and fail-closed
   results are unchanged.
2. The same module hoists the private `JournalVkdCandidate` tuple alias to
   module scope and `computeJournalVkdAdmission` delegates per-symbol verdict
   resolution to private `resolveJournalVkdSymbolVerdict`. Scope filtering,
   strict-completeness measurement, quarantine checks, sorted symbol order,
   admission counting, and verdict ordering are unchanged.
3. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 105 to 103.

## Consequences

- Two closure `soc-surface-area` findings are resolved without changing public
  signatures or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; the changed source path is an existing closure member.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers. Untracked build artifacts are
  not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/` before baseline update reports
  New 0 / Worsened 0 / Resolved 2 / Stable 99.
- `./bin/nimtry --update-baseline src/` reports 103 violations (99 identities,
  15 errors, 88 warnings).
- Probe compile covering the changed module: PASS.
- Tests PASS: `tests/verification/test_promotion_evidence_refresh.nim`,
  `tests/cli/test_cert_cli.nim`, and
  `tests/unit/test_verifier_build_identity.nim`. The pre-existing
  `tests/unit/cert_reconcile_test.nim` operator-selected seal check and
  `tests/unit/test_journal_vkd_report.nim` strict-binding fixture checks
  reproduce on the unchanged n8 base in this local environment.
- `make nimtry-baseline-check`, `./bin/nimtry src/`,
  `./bin/nimtry --diff-baseline src/`, `./bin/quality_gate_runner --full-tree`
  (561 violations), `./bin/decision_binding_checker` (249 files / 643 reasons,
  baseline allows 252 / 673), `./bin/hermetic_build`, `make check-arch`,
  `make quality-ratchet` (103 / 103), `make sloc-verify`, and
  `make check-push-admissibility-integrity`: PASS.
- `src/generated/type_registry_metadata.json` includes the two new private
  helper entries; machine-generated negative-constraint strings retain the
  generator's existing em dash template.
- Added non-ASCII lines in source diff: 0.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
