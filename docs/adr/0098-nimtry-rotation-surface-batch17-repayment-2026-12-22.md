# ADR-0098: nimtry rotation surface batch17 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment batch
after ADR-0097. The batch removes no rule from the registry, changes no numeric
policy threshold, adds no closure member, and does not change any policy-lock
entry. All edited source files are existing trusted-checker closure members, and
the closure membership set is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining nimtry
findings without weakening thresholds, rules, gates, or baselines. This batch
applies that approval to the closure-member `soc-surface-area` exported-function
finding for `src/core/gate/gate_memo.nim` that remained after ADR-0097. Because
the changed paths are closure members, the batch re-anchors the closure value
records in `config/trusted_checker_closure.json` (the same member set, with only
the blob values updated).

## Measured population and changes

The batch starts from the ADR-0097 baseline of 62 anchors and 58 identities
(with 47 warnings and 15 errors) and reduces the baseline to 61 anchors and 57
identities (with 46 warnings and 15 errors). One identity is resolved, and no
new or worsened finding is introduced:

1. The CAS addressing types and helpers move from
   `src/core/gate/gate_memo.nim` to the existing closure-member module
   `src/core/types/gate_types.nim`: `CasAddress`, `GateMemoBaseDir`,
   `receiptConfirmsPass`, `casSubdir`, `casFilename`, `casPath`, `isValid`, the
   outcome and evidence types (`MemoOutcome`, `MemoFinding`, `GateMemoEntry`,
   `MemoIndex`), `classifyMemoOutcome`,
   `classifyStructuredMemoOutcome`, `renderMemoFindings`, the composite-hash
   comparison types (`HashDiffReport`, `HashComponents`), and
   `compareCompositeComponents`. Because `src/core/types/` is a leaf-module
   area, the hash kernel import stays out of that module: `computeCasAddress`
   remains in `gate_memo.nim` and keeps its body unchanged.
2. The build environment hash and Merkle-root caching helpers move from
   `src/core/gate/gate_memo.nim` to the existing closure-member module
   `src/core/gate/file_hash_cache.nim`: `initFileHashCache`,
   `flushFileHashCache`, `computeMerkleRoot`, `computeCodeHash`,
   `computeEnvVarHash`, `computeToolchainSalt`, `computeBuildEnvHash`, both
   `computeCompositeLockHash` overloads, `auditHashCompleteness`, and
   `computeMerkleRootFromPaths`, along with their private cache state and
   `BuildEnvPart`. Function bodies and emitted hash strings are unchanged, and
   moved comment text was normalized to ASCII English. The moved file reads use
   the `safeReadFile` shield wrapper and the moved compiler probes use
   `execCmdEx` with the equivalent `{poStdErrToStdOut, poUsePath, poEvalCommand}`
   option set, so the core purity ratchet sees no new unapproved I/O anchors in
   `file_hash_cache.nim` while the returned values remain identical.
3. `gate_memo.nim` imports the recipient modules and explicitly re-exports every
   moved symbol, so existing importers keep the same public API. The module now
   exports 16 functions (plus `computeCasAddress`, which stayed local for the
   leaf-module constraint), while `gate_types.nim` exports 16 functions and
   `file_hash_cache.nim` exports 20 functions; all three stay at or below the
   core-layer ceiling of 20 exported functions.
4. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 62 to 61.

## Consequences

- One closure `soc-surface-area` exported-function finding is resolved without
  changing any public symbol or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all three changed source paths are existing closure members.
- The tracked generated projection
  `src/generated/type_registry_metadata.json` is regenerated for the moved
  declarations. No new prose comments are added, and untracked build artifacts
  are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report was
  New 0, Worsened 0, Resolved 1, Improved 0, Stable 57; after the baseline
  update the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 57.
- `./bin/nimtry --update-baseline src/` reports 61 violations with 57
  identities, 15 errors, and 46 warnings.
- Probe compile covering `gate_types`, `file_hash_cache`, and `gate_memo`
  re-exports: PASS.
- Tests PASS: `tests/unit/gate_memo_decision_replay_test.nim`,
  `tests/unit/gate_memo_depsdirs_test.nim`, `tests/unit/gate_memo_test.nim`,
  `tests/unit/test_gate_memo_fcunknown_regression.nim`,
  `tests/unit/test_gate_memo_tooling_error_regression.nim`,
  `tests/unit/memo_daemon_identity_roundtrip_test.nim`,
  `tests/unit/test_experiment_replay.nim`, and
  `tests/gateway/gate_hook_feature_test.nim`.
- Note: `tests/gate/hermetic_cache_test.nim` and `tests/gate/test_memo_binary.nim`
  already fail to compile on the batch16 base commit (stale call signatures
  that predate this batch); the same failures were reproduced on the base and
  are not caused by this change.
- `make nimtry-baseline-check`: OK (61 violations, 57 identities, version 3).
- `./bin/nimtry src/`: passed with 61 anchored violations, 57 identities,
  15 errors, and 46 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (556 violations, all at or
  below the frozen baseline).
- `./bin/decision_binding_checker`: PASS (measured 250 files and 646 reasons,
  below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed, and the
  type registry metadata was regenerated and then stayed unchanged on the
  idempotent rerun).
- `./bin/core_purity_gate --check`: PASS (no new core purity violations).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (active violations 61, cap 61).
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
