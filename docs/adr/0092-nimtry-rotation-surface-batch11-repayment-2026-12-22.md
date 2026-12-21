# ADR-0092: nimtry rotation surface batch11 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0091. The batch removes no rule from the
registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry. All edited source files are existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to the closure-member `soc-surface-area`
finding for `runRustLaneCli` that remained after ADR-0091. Because the
changed path is a closure member, the batch re-anchors the closure value
records in `config/trusted_checker_closure.json` (same member set, blob
values only).

## Measured population and changes

The batch starts from the ADR-0091 baseline of 68 anchors and 64 identities
(with 53 warnings and 15 errors) and reduces the baseline to 67 anchors and
63 identities (with 52 warnings and 15 errors). One identity is resolved
and no new or worsened finding is introduced:

1. `src/cli/rust_lane_cli.nim`: `runRustLaneCli` (605 effective SLOC) is
   decomposed into private helpers that retain the staged lane contract.
   `RustLaneRunState` and `RustLaneSweepConfig` carry the per-run report and
   sweep inputs that were previously captured by nested closures.
   `emitRustLaneExtractionFailure` and `emitRustLaneUnreadableLlbc` build
   the fail-closed unknown and error rows, `resolveRustLaneCandidates`
   preserves target resolution and refusal wording, `measureSingleRustLaneClaim`
   measures the single-target claim identity, `prepareRustLaneCandidateIdentity`
   and `logRustLaneProgress` handle per-candidate identity and progress,
   `handleUndeclaredRustCandidate`, `prepareDeclaredRustCandidate`,
   `tryReuseBatchRustCertificate`, `recordRustLaneIssuance`, and
   `processRustLaneCandidate` perform the sweep steps, `runRustLaneSweep`
   drives the candidate loop and manifest write, `finishRustLaneRun` writes
   the identity sidecar and trajectory report, and
   `applyRustLaneReportSummary` projects coverage and summary fields. Target
   order, refusal messages, log text, report JSON shape, sidecar bytes,
   certificate reuse decisions, and exit-code projection are unchanged.
2. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 68 to 67.

## Consequences

- One closure `soc-surface-area` finding is resolved without changing public
  signatures or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; the changed source path is an existing closure member.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers. Moved existing string literals
  retain their original punctuation; moved comments were kept ASCII English.
  Untracked build artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report
  was New 0, Worsened 0, Resolved 1, Improved 0, Stable 63; after the baseline
  update the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 63.
- `./bin/nimtry --update-baseline src/` reports 67 violations with 63
  identities, 15 errors, and 52 warnings.
- Probe compile covering `rust_lane_cli`: PASS.
- Tests PASS: `tests/gateway/rust_lane_cli_acceptance_test.nim`,
  `tests/unit/test_lane_module_resolution.nim`,
  `tests/unit/test_rust_lane_coverage_line.nim`, and
  `tests/unit/test_lane_dispatch_equipped.nim` with `AXIOM_ROOT` set to the
  worktree root. The charon-absent CLI scenario was also exercised manually
  against the rebuilt binary and produced the expected exit code, log lines,
  and trajectory report.
- `make nimtry-baseline-check`: OK (67 violations, 63 identities, version 3).
- `./bin/nimtry src/`: passed with 67 anchored violations, 63 identities,
  15 errors, and 52 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (561 violations, all at or
  below frozen baseline).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 250 files and
  645 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed; the
  type registry metadata was regenerated and then remained unchanged on the
  idempotent rerun).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 67 and the cap is 67).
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
