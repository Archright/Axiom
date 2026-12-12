# N+24 Phase A plan and deadlock record (2026-12-13)

This record documents the admission merge-queue deadlock observed on
2026-12-13, the exhausted cache-recovery attempts, and the payload of the
N+24 Phase A epoch transaction (ADR-0059). It is the pre-merge record; the
post-merge observation (break-glass snapshot/restore, ledger row, read-back)
is appended by the landing session in the same evidence file or a Phase B
follow-up record.

## 1. Observed failure

Signature (identical across attempts):

```
src/core/utils/constants.nim(3, 17) Error: cannot open file: generated/build_env
[core-purity] FAIL - judge build from B failed (fail-closed)
```

Site: `.github/workflows/admission-gate-v2.yml` job `attest /
admission-independents` (callee `admission-check.yml@9d31ea48`), step
`[core-purity-judge]` running `make bin/core_purity_gate` on the executor
tree `B`.

Timeline (UTC):

- Four queue attempts of PR #1227 were rejected by this failure
  (2026-12-12 16:59, 17:20, 17:41, 18:19). The first observed failing
  merge_group run was `48999839417`.
- All 56 required checks on the PR head were green; `mergeState=CLEAN`; the
  rejection happens only in the queue's merge_group admission.

The deadlock applies to every PR whose base `B` is at or after `e01408dc`,
not only #1227.

## 2. Root cause chain

1. PR #1225 (`e01408dc`) moved the judge import graph onto
   `src/core/utils/constants.nim`, which imports `generated/build_env`
   (`constants.nim:3`).
2. `make bin/core_purity_gate` compiles with
   `--skipParentCfg --skipProjCfg` (`ci/checker.mk` `NIM_TOOL_FLAGS` which
   disables `config/vendors.nims`), so the cold bootstrap that writes
   `src/generated/build_env.nim` from the tracked `.default` does not run.
3. The B cache payload's save path list (9 paths: `build/nimcache`,
   `.axiom/cache`, `proofs/.lake`, `proofs/build`, and 5 binaries) is
   version-bound and cannot include the gitignored
   `src/generated/build_env.nim`.
4. Local reproduction:
   - at `a42754de` the judge import graph does not reach `constants.nim`;
     `make bin/core_purity_gate` succeeds in a fresh worktree without the
     file;
   - at `e01408dc` the same command fails with the signature above;
   - `nimble install -y` seeds `src/generated/build_env.nim` locally, but the
     CI `nimble install` step is skipped when the A cache verifies.

B-cache identity: `axiom-b-493c45a3...` (cache id `12019341460`), created
from the `e01408dc` base payload; the earlier passing merge_group run
(15:27) used `B = a42754de` (key `d41787a6`).

## 3. Cache-recovery attempts (exhausted)

A-cache key:
`axiom-a-Linux-8497f84b2b8334c4-f3590395c77ccf34-0dbefd1a395f71c70b4c4ac876c53a2e5663d968`
(cache ids `11914471002`, `11992569189`, `11914034880`, `11912938986`).

1. Delete B cache `12019341460`, re-enqueue: cold B build still fails (the
   nimcache probe early-exits without `build/nimcache`, and the
   `nimble install` step is skipped on a verified A hit).
2. Delete all A-cache entries, re-enqueue: a concurrent run re-saves the A
   cache before the queue run starts; the run still fails.
3. Timed enqueue/delete loops: same race, unwinnable; A cache restored each
   time.

Conclusion: recovery cannot be achieved by cache invalidation alone; the
executed B tree must self-provision the file. Architect decision 2026-12-13:
execute the F1 epoch transaction (ADR-0059) instead of further cache work.

## 4. Phase A payload

- `.github/workflows/admission-check.yml`: epoch N+24 comment block plus a
  seed step in `admission-independents` right after the B checkout. When the
  generated file is absent, the step copies it from the tracked default
  template; an existing file is never overwritten. It runs at the landing
  venue only, touches the B executor tree only, and never touches the
  data-only H tree.
- `config/policy/epoch_manifest.json`: `ciEpochId` `N+23` -> `N+24`,
  `productionExecutionPin` ->
  `78819a2278925be38ecbca1cd3717d6fe3ea1966`.
- `config/trusted_writer_set.json`: `trustedAdmissionWorkflowSha` ->
  `78819a2278925be38ecbca1cd3717d6fe3ea1966` (atomic with the blob).
- `docs/adr/0059-n24-judge-build-bootstrap.md`: the decision record.
- This file.

`pathSetDigest` is unchanged: `admission-check.yml` is not a member of
`config/trusted_checker_closure.json` and no closure path is added or
removed.

## 5. Landing procedure (MUST-T2 / MUST-T2a)

1. Record the architect's point-in-time per-PR approval (text, date, PR,
   approved head) before the merge command.
2. Drain the merge queue; snapshot rulesets `27097366` (main) and `27525972`
   (main-admission).
3. Add the temporary bypass actor to both rulesets (bypass_mode
   `pull_request`).
4. One native merge (`gh pr merge <N> --merge --match-head-commit <HEAD>`);
   `--auto` is forbidden.
5. Restore both rulesets byte-identically; read back `bypass_actors=[]` and
   `enforcement=active`.
6. Append the bypass row to
   `data/ci_optimization/rule_suite_bypass_ledger/ledger.jsonl` and the
   post-merge observation to this record.

Expected outcome before the merge command: the App hard-fails the PR-head
transaction (`tws_*`), which is recorded, not bypassed silently.

## 6. Phase B acceptance

Normal-queue PR changing only `.github/workflows/admission-gate-v2.yml`:
two `uses:` pins and `expectedSignerDigest` -> `M_A'`. The merge-group
commit `G` on `B_mg = M_A'` is the first N+24 acceptance; the App check must
be `success` and all required contexts must pass. No break-glass for Phase B.

## 7. Follow-ups

- After `M_B'`: re-enqueue PR #1227.
- Normal PR: seed `src/generated/build_env.nim` in the Makefile
  `bin/core_purity_gate` recipe so local pre-push snapshots share the same
  fallback.
- Record the A-cache/B-cache findings in the cache-invalidation recovery
  work (#697 / ADR-0058) as field evidence for the D-series decisions.
