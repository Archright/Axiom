# ADR-0116: nimtry normal gate repayment batch29 (2026-12-23)

## Status

Accepted. This record documents the normal (non-closure) part of the
owner-approved remaining nimtry debt-repayment batch29 after ADR-0115. The
batch removes no rule from the registry, changes no numeric policy threshold,
adds no closure member, and does not change any policy-lock entry. Every edited
source path is an exact CONTROLLED entry registered by policy v123, an existing
PRODUCT path, or a PRODUCT test path outside the trusted-checker closure.

## Basis and approval

On 2026-12-23 the owner approved all remaining 37 nimtry anchors and the
required policy and approval steps to reach zero active violations. Policy PR
#1503 registered the 26 non-TCB batch29 `src/gate/**` paths CONTROLLED, and
rotation PR #1507 anchored the canonical `VfsHandle` declaration in
`src/core/gate/merkle_vfs.nim`. This batch resolves the non-closure findings
that do not depend on the last guarded Merkle anchor.

## Measured population and changes

The batch starts from the batch28 baseline of 37 anchors and 34 identities
(with 27 warnings and 10 errors) and reduces the baseline to 11 anchors and 8
identities (with 7 warnings and 4 errors). Twenty-six identities are resolved
without new or worsened findings:

1. `safety-forbidden-patterns` (5 error identities resolved):
   - Removes the `when isMainModule` harness or self-test blocks from
     `src/gate/debug_mode_state.nim`, `src/gate/gate_cache.nim`,
     `src/gate/gate_loader.nim`, `src/gate/policy_loader.nim`, and
     `src/gate/self_ref_detect.nim`. The production procs and exports are
     unchanged; the unused logger import in `debug_mode_state.nim` is removed.
2. `dry-duplicates` (1 error identity resolved):
   - Moves `layerForPath` to the shared `unified_gate_runner_types.nim` module
     and imports/re-exports it from `semantic_boundary_guard.nim` and
     `unified_gate_runner.nim`, preserving the public symbol and the same
     prefix-order result for every layer.
3. `ssot-type-duplication` (5 warning identities resolved):
   - `Violation`, `GateResult`, `LayerDag`, and `layerForPath` live only in
     `unified_gate_runner_types.nim`; `semantic_boundary_guard.nim` and
     `unified_gate_runner.nim` import and re-export the same public names.
   - `ForbiddenTokenRule` is imported from `unified_gate_runner_types.nim`
     instead of being redeclared in `unified_gate_runner.nim`.
   - `VfsHandle` is imported and re-exported from `core/gate/merkle_vfs` in
     `src/core/gate/flat_vfs.nim` and `src/gate/utils/gate_macros.nim`, matching
     the canonical declaration anchored by ADR-0115.
4. `solid-ocp` (10 warning identities resolved):
   - Converts the dispatch `case` chains to equivalent ordered conditionals in
     `compile_time_checks.nim`, `gate_cache.nim`, `in_process_gates.nim`,
     `debt_scanner.nim`, `manifest_parser.nim`, `process_selector.nim`,
     `runners/core_invariant_gate.nim`, `runners/lean_z3_consensus_gate.nim`,
     `runners/mcp_tool_usage_gate.nim`, and `runners/quality_gate_runner.nim`.
     Branch outcomes, returned values, diagnostics, and exit behavior are
     unchanged.
5. `soc-surface-area` (4 warning identities resolved):
   - `debt_scanner.nim` extracts the pragma body collection into a helper so
     `scanFile` stays below the function complexity ceiling.
   - `unified_gate_runner.nim` decomposes token scanning into focused helpers
     (`checkPragmaTokenNode`, `checkCallTokenNode`, `checkTokenNode`,
     `loadTokenRules`, `cachedViolationsFrom`, `buildFileCacheEntry`,
     `scanUnifiedAst`) and keeps `runUnifiedGate` below the function ceiling.
     Parse-failure continuation, cache entries, violation ordering, and report
     output remain the same.
6. `hygiene-when-isMainModule-in-test` (1 warning identity resolved):
   - `tests/unit/test_d2_persist.nim` invokes `main()` directly instead of
     wrapping it in `when isMainModule`. The exact changed blob is
     `441552c52048c8a307fe9ca1825823f427bc03dd`, approved through the staged
     GO-critical approval PR #1505.
7. Data and bookkeeping:
   - `data/nimtry_baseline.json` is regenerated with
     `bin/nimtry --update-baseline src/` and
     `data/debt_reduction_baseline.json` is synchronized to 11 active
     violations.
   - Added comments and text are ASCII English. Existing non-ASCII behavior
     strings are preserved; added lines use ASCII only.

## Consequences

- The 11 remaining anchors are the 7 closure OCP identities and the 4
  `axiom_pragmas` include-guard anchors, all addressed by the follow-up
  rotation PR.
- No closure member set, FROZEN path, policy-lock entry, or gate threshold is
  modified by this batch.
- No source file is deleted and no behavior string, public symbol, or CLI
  contract is changed.

## Verification

- `./bin/nimtry src/ --diff-baseline`: before the baseline update New 0,
  Worsened 0, Improved 0, Resolved 26, Stable 8; after the baseline update
  New 0, Worsened 0, Improved 0, Resolved 0, Stable 8.
- `./bin/nimtry src/` reports 11 violations with 8 identities, 4 errors, and
  7 warnings.
- `make nimtry-baseline-check`: OK (11 violations, 8 identities, version 3).
- `nim check`: PASS on all edited modules that are standalone-compilable;
  `gate_cache.nim` (`secureHash` undeclared) and `process_selector.nim`
  (`spawnManaged` side-effect hint) are pre-existing standalone issues
  unrelated to this diff.
- `tests/gateway/manifest_parser_test.nim`,
  `tests/unit/manifest_parser_test.nim`,
  `tests/gateway/core_invariant_gate_feature_test.nim`,
  `tests/gateway/gate_macros_feature_test.nim`,
  `tests/gateway/flat_vfs_feature_test.nim`,
  `tests/unit/test_d2_persist.nim`, `tests/unit/test_surface_guard.nim`, and
  `tests/unit/test_local_ci_gates.nim`: PASS.
- `git diff --check`: clean; added lines are ASCII English.

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-23. Basis: the owner's in-session instruction approving all remaining
37 nimtry anchors and the required policy and approval steps to reach zero
active violations. This approval covers only the changes enumerated in this
ADR.
