# ADR-0099: nimtry rotation surface batch18 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment batch
after ADR-0098. The batch removes no rule from the registry, changes no numeric
policy threshold, adds no closure member, and does not change any policy-lock
entry. All edited source files are existing trusted-checker closure members, and
the closure membership set is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining nimtry
findings without weakening thresholds, rules, gates, or baselines. This batch
applies that approval to the closure-member `soc-surface-area` exported-function
finding for `src/cli/upstream_report_cli.nim` that remained after ADR-0098.
Because the changed paths are closure members, the batch re-anchors the closure
value records in `config/trusted_checker_closure.json` (the same member set,
with only the blob values updated).

## Measured population and changes

The batch starts from the batch17 baseline of 61 anchors and 57 identities
(with 46 warnings and 15 errors) and reduces the baseline to 60 anchors and 56
identities (with 45 warnings and 15 errors). One identity is resolved, and no
new or worsened finding is introduced:

1. The upstream-reporting constants, types, and 30 exported functions move from
   `src/cli/upstream_report_cli.nim` to the existing closure-member module
   `src/verification/report_engine.nim`: the two non-ASCII detail constants stay
   in the CLI module, while the remaining contract constants and every type move
   (including `UpstreamReportStatus`, `GhOutcomeKind`, `GhResult`, `GhAdapter`,
   `Clock`, `UpstreamAttempt`, `UpstreamReceipt`, `FindingEvidence`,
   `FindingIdentity`, `ReportableUnit`, `OverlayFacts`, `UpstreamRunConfig`,
   `UpstreamUnitOutcome`, and `UpstreamCliFlags`).
2. The moved functions are the pure upstream helpers and the receipt/overlay IO
   helpers: `shellQuote`, `excerptOf`, `allIn`, `jsonSeqOfStrings`,
   `extractOwnerRepo`, `safeSpecRelPath`, `extractInputBindings`,
   `normalizeEvidenceCounterexample`, `bindingKey`, `bindingValue`,
   `isReportableUnit`, `parseFindingEvidence`, `parseReportableUnit`,
   `selectDisplayBlock`, `selectReportableUnits`, `clauseCallName`,
   `clauseVarName`, `evalLinearRhs`, `evalClauseValue`, `pinnedByte`,
   `defectLawClause`, `canonicalSpecIrDigest`, `receiptToJson`, `receiptFromJson`,
   `liveGhAdapter`, `systemClock`, `loadSpecOverlay`, `loadReceipt`,
   `saveReceiptAtomic`, and `loadLegacyReceipts`. Function bodies, result strings,
   and flags are unchanged, and moved comment text was normalized to ASCII
   English.
3. `upstream_report_cli.nim` imports `report_engine` and explicitly re-exports
   every moved symbol, so existing importers keep the same public API. The CLI
   module now exports 37 functions (under the CLI layer ceiling of 40) and
   `report_engine.nim` exports 34 functions (under the verification layer
   ceiling of 40).
4. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 61 to 60.

## Consequences

- One closure `soc-surface-area` exported-function finding is resolved without
  changing any public symbol or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; both changed source paths are existing closure members.
- The tracked generated projection
  `src/generated/type_registry_metadata.json` is regenerated for the moved
  declarations. No new prose comments are added, and untracked build artifacts
  are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report was
  New 0, Worsened 0, Resolved 1, Improved 0, Stable 56; after the baseline
  update the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 56.
- `./bin/nimtry --update-baseline src/` reports 60 violations with 56
  identities, 15 errors, and 45 warnings.
- Probe compile covering the `upstream_report_cli` re-exports and the
  `report_engine` types and functions: PASS.
- Tests PASS: `tests/unit/test_upstream_report_cli.nim`,
  `tests/unit/report_engine_test.nim`, `tests/cli/test_merge_cli.nim`,
  `tests/unit/kani_enum_line_1375_runtime_test.nim`,
  `tests/unit/kani_lane_runtime_test.nim`, and
  `tests/gateway/gate_hook_feature_test.nim`.
- `make nimtry-baseline-check`: OK (60 violations, 56 identities, version 3).
- `./bin/nimtry src/`: passed with 60 anchored violations, 56 identities,
  15 errors, and 45 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (555 violations, all at or
  below the frozen baseline).
- `./bin/decision_binding_checker`: PASS (measured 250 files and 646 reasons,
  below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed, and the
  type registry metadata stayed unchanged on the idempotent rerun).
- `./bin/core_purity_gate --check`: PASS (no new core purity violations).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (active violations 60, cap 60).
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
