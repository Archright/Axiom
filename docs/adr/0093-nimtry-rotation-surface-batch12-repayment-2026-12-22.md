# ADR-0093: nimtry rotation surface batch12 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0092. The batch removes no rule from the
registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry. All edited source files are existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to the closure-member `soc-surface-area`
finding for `runUpstreamReport` that remained after ADR-0092. Because the
changed path is a closure member, the batch re-anchors the closure value
records in `config/trusted_checker_closure.json` (same member set, blob
values only).

## Measured population and changes

The batch starts from the ADR-0092 baseline of 67 anchors and 63 identities
(with 52 warnings and 15 errors) and reduces the baseline to 66 anchors and
62 identities (with 51 warnings and 15 errors). One identity is resolved
and no new or worsened finding is introduced:

1. `src/cli/upstream_report_cli.nim`: `runUpstreamReport` (604 effective
   SLOC) is decomposed into private helpers and two private templates while
   keeping the staged pipeline contract. `UpstreamRunContext`,
   `UpstreamRunState`, and `UpstreamUnitFrame` carry the run configuration,
   accumulated outcomes, preflight state, per-unit attempts, overlay facts,
   identity, ledger state, and anchors. `upstreamAdmitUnit` performs the
   evidence gate, the once-only gh preflight, the spec overlay load, and
   repository resolution. `upstreamLoadPrior` reads the ledger receipt,
   performs the legacy v1 lookup and migration, and derives anchors and
   prior-status flags. `upstreamHandlePriorState` handles issues-disabled
   units, direct verification of a recorded issue, and recovery of an
   ambiguous prior candidate. `upstreamDuplicateGate` performs the remote
   duplicate search and verification. `upstreamPrepareIssueBodyAndReady`
   fetches the issue template, composes and writes the body file, and
   persists the READY intent. `upstreamCreateAndClassify` performs the
   external create, submission verification, and receipt classification.
   The `upstreamRecordAttempt` and `upstreamPersistAndRecord` templates
   preserve the original attempt capture and receipt persistence order.
   Hard errors abort through the private `UpstreamAbort` exception type and
   are converted to the same `err(...)` result at the orchestrator
   boundary. The pure parsing helpers `parseIssueView`,
   `parseIssueRefList`, and `decodeGhContentsJson` are declared `func` using
   the existing `core/pure/json_parse` wrapper, and `ledgerReceiptPath` is
   declared `func`; their parsing, error text, and result values are
   unchanged. Target order, gh command order, attempt text, receipt fields,
   refusal strings, dry-run behavior, and persistence decisions are
   unchanged.
2. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 67 to 66.

## Consequences

- One closure `soc-surface-area` finding is resolved without changing public
  behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; the changed source path is an existing closure member.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers. Moved existing string literals
  retain their original punctuation; moved comments were kept ASCII English.
  Untracked build artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report
  was New 0, Worsened 0, Resolved 1, Improved 0, Stable 62; after the baseline
  update the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 62.
- `./bin/nimtry --update-baseline src/` reports 66 violations with 62
  identities, 15 errors, and 51 warnings.
- Probe compile covering `upstream_report_cli`: PASS.
- Tests PASS: `tests/unit/test_upstream_report_cli.nim`.
- `make nimtry-baseline-check`: OK (66 violations, 62 identities, version 3).
- `./bin/nimtry src/`: passed with 66 anchored violations, 62 identities,
  15 errors, and 51 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (561 violations, all at or
  below frozen baseline).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 250 files and
  645 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed; the
  type registry metadata was regenerated and then remained unchanged on the
  idempotent rerun).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 66 and the cap is 66).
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
