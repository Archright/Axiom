# ADR-0082: nimtry closure surface long-function repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0080, PR #1435, and ADR-0081 (PR #1438). The
batch removes no rule from the registry, changes no numeric policy threshold,
adds no closure member, and does not change any policy-lock entry. All edits
are in existing trusted-checker closure members; closure membership is
unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area`
effective-SLOC findings that remained after PR #1435. Because the changed
paths are closure members, the batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch was measured on main at 68271ee73 (113 anchors / 109 identities,
98 warnings, 15 errors) and reduces the baseline to 110 anchors / 106
identities (95 warnings, 15 errors):

1. `src/verification/pipeline_core_types.nim`: `jsonFromUniversalPipelineResult`
   delegates repeated string-array serialization to the private
   `jsonStringArray` helper. JSON keys, ordering, and value types are unchanged.
2. `src/verification/cert_promotion.nim`: `reclassifyCertificates` delegates the
   manifest-entry upsert to the private `upsertReclassificationManifestEntry`
   helper. The TrustCommit journal write, rollback, logging, and result counters
   remain in the exported operation.
3. `src/core/symbol_graph/global_symbol_graph_builder_part2.nim`:
   `buildGlobalSymbolGraph` delegates reverse-index construction, sorting, and
   canonicalization to the private `finalizeGlobalSymbolGraph` helper. Cache
   loading and freeze-mode read-only behavior are unchanged.
4. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 113 to 110.

## Consequences

- The three long functions are split at their naturally cohesive boundaries
  without changing public signatures or exported surface area.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; the changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated with the three new private helper entries. Untracked build
  artifacts (`bin/`, `build/`, `src/generated/build_env.nim`, and
  `data/nimtry_live_count.json`) are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/` before baseline update reports
  New 0 / Worsened 0 / Resolved 3 / Stable 106.
- `./bin/nimtry --update-baseline src/` reports 110 violations (106 identities,
  15 errors, 95 warnings).
- Probe compile covering all changed modules: PASS; default-pipeline JSON probe:
  PASS.
- `tests/unit/universal_pipeline_test.nim`,
  `tests/unit/pipeline_trace_artifacts_test.nim`,
  `tests/unit/test_cert_promotion.nim`,
  `tests/verification/test_wave5a_promotion_commit.nim`,
  `tests/verification/test_promotion_evidence_refresh.nim`,
  `tests/unit/freeze_graph_cache_test.nim`,
  `tests/unit/global_symbol_graph_test.nim`, and
  `tests/unit/global_symbol_graph_builder_part2_test.nim`: PASS. The
  pre-existing `tests/unit/lean_lsp_test.nim` goals failure reproduces on the
  unchanged base.
- `make nimtry-baseline-check`, `./bin/nimtry src/`,
  `./bin/nimtry --diff-baseline src/`, `./bin/quality_gate_runner --full-tree`
  (562 violations), `./bin/decision_binding_checker` (249 files / 645 reasons,
  baseline allows 252 / 673), `./bin/hermetic_build`, `make check-arch`,
  `make quality-ratchet` (110 / 110), `make sloc-verify`, and
  `make check-push-admissibility-integrity`: PASS.
- `src/generated/type_registry_metadata.json` is regenerated with the three new
  private helper entries. Its machine-generated negative-constraint strings
  retain the generator's existing em dash template.
- Added non-ASCII prose lines in diff: 0.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- Nim `openArray`: https://nim-lang.org/docs/manual.html#types-open-arrays
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
