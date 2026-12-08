# VS-IR-SCOPE-BEFORE-MEASURE — execution-scoped binding measurement (2026-12-08)

> Scope: equivalence and performance measurement of the change that split
> phase-10 IR binding measurement out of `selectProofCandidates`, so the
> selection boundary projects fetch order while parse-bound/completeness
> measurement runs only for the entries that will actually execute.
> Recorder is not approver: the author is an agent, the approver is the user
> (wintrover). This document records measurements and observations only; the
> verdict contract is owned by `docs/spec/productization_contract.md`.
> **These numbers were measured on a local 16 CPU host; they are not CI Merge
> Queue SLO measurements.**

## Section 0. Landing history

The source-only change rotated the trusted checker closure and landed through
the normal merge queue in PR #1118.

- The base commit for this measurement is `07afbaf9f81148239f1e471984e98480c65b22f1`.
- The feature commit is `0f6a48b7cfff43bcf843c9519bc756d1be19a959` with message `perf(ir): scope binding measurement to executed entries`.
- The gate-fix commit is `7cf41afc5628be6e4bc22598e064721ebe8c77e1` with message `fix(ir): keep architecture gate budgets within baseline`.
- The source pull request is #1118 at `https://github.com/Archright/Axiom/pull/1118`.
- The merge commit is `75dfff47fa8d1d8b9a0919cca2c888876db57bf3`, merged at `2026-12-08T11:57:48Z`.
- The merge path was the normal ALLGREEN merge queue, and the `admission-gate` merge group passed.

The A/B binaries below were built from base `07afbaf9` and feature head
`0f6a48b7`. The later gate-fix commit `7cf41afc` only compacts call sites,
removes comments, and unexports an unused function to restore architecture
budgets; it does not change the measured execution path. This evidence document
lands as the docs-only follow-up, outside the checker closure. The four
regression guards are restored in the tests-only follow-up after the
selected+EMPTY checker contract fix; they are not part of the docs-only change.

## Section 1. Baseline and environment

| Item | Measured value | Command |
|---|---|---|
| Host | 16 CPU / 15 GiB / Linux 6.6.87.2-microsoft-standard-WSL2 x86_64 | `nproc`, `free -g`, `uname -srm` |
| Nim | 2.2.10 | `nim --version` |
| Lean | 4.33.0 (from toolchain identity) | `executionIdentity.toolchainIdentity` |
| Z3 | 4.13.3 (from toolchain identity) | `executionIdentity.toolchainIdentity` |
| Build | release binaries in separate base/head worktrees | local `nim c -d:release` |
| Target | `normalizeMaxWorkers` | `AXIOM_CI=1 <bin> prove --target normalizeMaxWorkers` |
| State isolation | separate state/vault roots per binary | cold per-run roots |

Environment for every run:

```text
AXIOM_CI=1
AXIOM_LEAN_CMD=/home/wintr/.elan/bin/lean
AXIOM_LAKE_CMD=/home/wintr/.elan/bin/lake
AXIOM_IRCHECK_CMD=/home/wintr/Axiom-native/proofs/.lake/build/bin/ircheck
PATH=/home/wintr/.elan/bin:$PATH
```

## Section 2. Change inventory

| File | Change |
|---|---|
| `src/verification/batch_uap/ir_pipeline_runner.nim` | `selectProofCandidates` is now fetch/eligibility/order projection only. New `prepareIrEntryBindings` measures parse-bound and completeness components on the main thread for the handed entries; carried composite components are preserved. Unused `toProofCertificates` is no longer exported. |
| `src/cli/axiom_engine.nim` | Phase 10 scopes `irPool` to the required request keys, then prepares bindings for the scoped `irEntries`. |
| `src/verification/batch_uap/loop_driver.nim` | Fallback path prepares only `targetEntries` selected for execution, before `runIrPipelinesFor(targetEntries, ...)`. |
| `config/trusted_checker_closure.json` | Rotated for the three source files in the source PR; unchanged by this follow-up. |

The four regression guards are restored in the tests-only follow-up after the
selected+EMPTY checker contract fix; they are not part of this docs-only change.

## Section 3. Performance

One warm-up pair was discarded. Ten interleaved base/head pairs were measured;
pair order alternated to reduce drift. All runs exited 0, reported `verified`,
and had `assuranceTier: dual-verified`.

| Measured pair number | Base binary wall time in milliseconds | Head binary wall time in milliseconds | Improvement in milliseconds |
|---:|---:|---:|---:|
| 1 | 2230 | 2105 | 125 |
| 2 | 2772 | 2164 | 608 |
| 3 | 2399 | 2307 | 92 |
| 4 | 2250 | 2061 | 189 |
| 5 | 2216 | 2071 | 145 |
| 6 | 2403 | 2261 | 142 |
| 7 | 2304 | 2074 | 230 |
| 8 | 2460 | 2176 | 284 |
| 9 | 2265 | 2316 | -51 |
| 10 | 2465 | 2327 | 138 |
| Warm-up pair excluded from every statistic below | 4531 | 4654 | -123 |

| Statistical summary | Base binary | Head binary | Paired difference |
|---|---:|---:|---:|
| Median wall time across the ten measured pairs | 2351.5 ms | 2170.0 ms | 143.5 ms (6.1%) |
| Mean wall time across the ten measured pairs | 2376.4 ms | 2186.2 ms | 190.2 ms (8.0%) |
| Standard deviation of the paired differences | not applicable | not applicable | 171.3 ms |
| 95 percent confidence interval for the mean difference | not applicable | not applicable | [+67.66 ms, +312.74 ms] |
| Number of improved pairs | not applicable | not applicable | 9/10 |

The pre-registered acceptance threshold is `max(5% × base mean, 40 ms)` =
`max(118.82 ms, 40 ms)` = **118.82 ms**. The observed mean paired improvement
of **190.2 ms** clears the threshold; the median improvement also clears it.

Raw timing input:

```text
/tmp/irscope-ab/ab-pairs/times.txt
```

## Section 4. Semantic equivalence

The base and head reports were compared on the canonical semantic surface,
excluding volatile timing and build/execution-identity fields. The verdict
surface was identical: `verified`, `dual-verified`, one planned/executed node,
`exit 0`, and the same status/tier counts. The following identities were
byte-identical:

| Surface | Value (both sides) |
|---|---|
| `claimId` | `ab32ee3e11a21699b67accc402c6e7b24cc99938865e8e14389d7fb02ab97fed` |
| `evidenceId` | `c615690c1ad7e46f04c438f280329564d5eefff65ec633e2702ddd2bba492867` |
| `obligationId` | `obl:d2c44f569ef61e349a915582c4237b1b747df4d30a4701712178655bdd5bc44e` |
| `specificationId` | `ab1dd60c59d1a5ab1b40f060afd3a0b3665c4c9866ebd881304f20e0b549388e` |
| `canonicalRunDigest` | `17c5ff0da53252e4bd768757e1206f185e93dd309eee922a68bddfc619a433a8` |
| `canonicalEvidence.propositionHash` | `63d5fe550fc82c4abd94afe7f777d43ef0ac1c29a0a1c60cd3bd3e3a4f2927cd` |
| `canonicalEvidence.leanSourceHash` | `807821c05ac243c5a9221a9d7b22ca301786828c44a0923a4cba2b0342c81a19` |
| `canonicalEvidence.kaaDigest` | `03c07b70e969b304eeeab6ace76f6afe77182651b326e5b12375d4954e7af9a6` |
| `canonicalEvidence.toolchainFingerprint` | `aed5704435e406c8e0f3f1edf8a54dc61f67601ae1bd23faa20c9ecde073dd12` |
| `canonicalEvidence.canonicalProposition` | `4:boGe(var(6:result,BV64),lit(1:1))` |

Exactly three canonical fields differed, all explained by the change:

1. `summary.symbolCount` 17006 to 17007 — one additional symbol for the new
   `prepareIrEntryBindings` procedure.
2. `executionStats.depthStats[0].activeNodeCount` 10765 to 10766 — the same
   additional symbol in execution accounting.
3. `unitEvidenceRefs[...].canonicalEvidence.obligationId`
   `7d57ca81099577ddb966256cceb0ef45c464d43ced5fc85f317279ec697005b9` to
   `26aba02b47c05d666ca202035845dca93d12bb4dc55e4dabe5c48107b9d161d3` —
   `computeBoundObligationId` binds the subject `gitRef`, so a different checkout
   intentionally produces a different canonical evidence obligation id. The
   stable `obligationId` itself is unchanged.

The raw reports also carry volatile timing and `executionIdentity` fields, which
are outside this canonical equivalence claim.

Cross-root binary swap was attempted and is not usable for full canonical replay:
the swapped binary reports `phase-10 ... executed=0` and `NO_OBLIGATION`
because absolute worktree paths participate in the execution root/subject
identity. The comparison above is therefore normalized for worktree-root keys;
the canonical proposition, Lean source, KAA digest, toolchain, and verdict
surface remain identical.

## Section 5. Verification evidence

| Verification check | Result |
|---|---|
| Focused regression target, local draft verification (`make test-fast-one T=tests/unit/ir_precompute_scope_test.nim`) | 11/11 checks (7 existing plus 4 restored guards) were observed locally with exit code zero; the 4 guards land in this tests-only follow-up |
| Architecture violation scan (`bin/nimtry --full-tree`) | Passed with 4133 debt-anchored findings and 1 resolved finding |
| Gate build and execute (`bin/build_all_gates --release`) | Passed all 81 gates |
| Checker pin drift check (`bin/reanchor_pin --ref HEAD`) | Reported no drift |
| Whitespace check (`git diff --check`) | Clean |
| Type registry after the unexport | `src/generated/type_registry_metadata.json` stayed unchanged and the hermetic build was idempotent |
| Required checks on PR #1118 | All passed, including `static-gates`, all 8 gateway shards, `gateway / proof-reconcile`, `readiness-verdict`, `admission-check`, and `verify-trusted-writer-set` |
| Merge queue result | The `admission-gate` merge group passed and the merge commit is `75dfff47` |

The earlier `gateway-shard (5)` failure was downstream of three `nimtry`
architecture violations (effective SLOC/export count), not a gateway-specific
defect; the gate-fix commit restored budgets and the shard passed.

## Section 6. Limitations

- One local host, one workload target; the VKD numerator and denominator are
  unchanged. These results are not a claim of improvement for all workloads.
- The A/B feature binary predates the gate-fix commit; the fix only changes
  comments, call-site compaction, and an unused export, so the measured path is
  unchanged.
- The root-bound residual in this measurement is the absolute `unitEvidenceRefs`
  map key.
- `executionStats` is only partially projected; `activeNodeCount` and
  `eligibleTargets` are volatile and stripped from the canonical projection.
- The `canonicalEvidence.obligationId` difference is commit-bound
  (`subjectGitRef`), not physical-root-bound.
- Cross-root same-binary replay requires a canonical
  module-identity/root-resolution contract; this is an observation-surface
  limitation, not a verdict change.
- This measurement establishes same-root verdict and `canonicalRunDigest`
  equivalence only; it does not establish R3 `pathIndependentProjectionEqual` or
  bundle export from internal-kernel state. Those require separate
  contracts/tests.
- Performance is not a verdict input (R8); the deterministic verdict surface is
  the equivalence evidence above.

## Section 7. Conclusion

Within the measured scope, scope-before-measure preserves the verdict and
canonical proposition while reducing mean wall time by 190.2 ms (8.0%, 9/10
pairs improved), clearing the 118.82 ms acceptance threshold. PR #1118 landed
the source change; this evidence document is the docs-only follow-up; the four
regression guards are restored in this tests-only follow-up after the
selected+EMPTY checker contract was fixed.
