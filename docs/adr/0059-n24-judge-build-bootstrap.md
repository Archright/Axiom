# ADR-0059: N+24 admission epoch - judge-build cold bootstrap

## Status

**Accepted - 2026-12-13.** Ratified by the architect (sole `@Archright/architect`)
as the F1 recovery decision for the admission merge-queue deadlock observed on
2026-12-13. This record authorizes exactly one epoch transaction
(`N+23` -> `N+24`) in the ADR-0055 / ADR-0057 shape; it authorizes no other gate
change, no slice change, and no baseline movement.

## Authority

- The deadlock evidence in
  `docs/evidence/n24_phase_a_plan_2026-12-13.md` (CI run signatures, cache
  payload analysis, local reproduction at `a42754de` vs `e01408dc`).
- The epoch-transaction shape of ADR-0055 §4.1-4.3 (N+22) and ADR-0057
  (N+23 Phase B caller pin).
- `docs/agents/rules_workflow.md:122-129` MUST-T2 / MUST-T2a (audited
  break-glass lane plus point-in-time per-PR approval recorded before the
  merge command).
- Architect instruction of 2026-12-13: execute the epoch/break-glass
  transaction (F1) rather than a one-off local workaround.

This record is the next free ADR number after 0058 (cache invalidation
recovery, #697); it does not amend ADR-0058.

## Context

1. PR #1225 (`e01408dc`) moved the judge import graph onto
   `src/core/utils/constants.nim`, which imports `generated/build_env`
   (`src/core/utils/constants.nim:3`). `generated/build_env.nim` is a
   gitignored, bootstrap-generated file whose tracked template is
   `src/generated/build_env.nim.default`.
2. The attest judge build runs `make bin/core_purity_gate`, whose recipe
   compiles with `--skipParentCfg --skipProjCfg` (`ci/checker.mk`
   `NIM_TOOL_FLAGS`). That flag pair disables `config/vendors.nims`, so the
   cold bootstrap that materializes `generated/build_env.nim` never runs in
   the judge build.
3. The B cache payload's save path list is version-bound and cannot carry
   `src/generated/build_env.nim`; a cache hit therefore provides no copy, and
   a cold B build does not seed it (the nimcache probe early-exits, and the
   `nimble install` step is skipped on a verified A hit).
4. Empirical recovery by cache invalidation (delete B cache
   `12019341460`, then all A-cache entries, then timed enqueue/delete loops)
   did not restore a passing admission: cold runs still fail, and concurrent
   runs re-save the A cache before the timed delete can take effect.
5. Effect: every merge-group admission whose `B >= e01408dc` fails in
   `attest / admission-independents` before mint, with
   `Error: cannot open file: generated/build_env` at
   `constants.nim(3, 17)` and the fail-closed line
   `[core-purity] FAIL - judge build from B failed`. PR #1227's four queue
   attempts were rejected by this failure. The deadlock is repo-wide, not
   PR-specific.

## Decision

### 4.1 N+24 is the next admission epoch

The next epoch is **N+24**. One coherent transaction moves all four state
values together:

- `ciEpochId`: `N+23` -> `N+24`;
- `blob(.github/workflows/admission-check.yml)` at the epoch merge commit:
  the new re-derived blob `78819a2278925be38ecbca1cd3717d6fe3ea1966`;
- `productionExecutionPin`: that same new blob;
- `trustedAdmissionWorkflowSha`: that same new blob.

No other epoch state value is part of this transaction. The derived closure
path set is unchanged (`admission-check.yml` is not a closure member), so
`pathSetDigest` keeps its current value.

### 4.2 Phase A - epoch transaction, audited break-glass (`M_A'`)

1. **Payload.** In `admission-independents` (the attest judge site), a
   seed step after the B checkout: if `src/generated/build_env.nim` is
   absent, copy it from the tracked `src/generated/build_env.nim.default`.
   An existing file is never overwritten. The step runs only at the landing
   venue (the venue of the judge build it protects); the data-only H tree is
   untouched (never seeded, never executed). The step depends on B only
   (`actions/checkout` of `B`), so no H input reaches it.
2. **Transaction.** The `ciEpochId`, `productionExecutionPin`, and
   `trustedAdmissionWorkflowSha` transaction in the same commit, plus this
   ADR and the evidence record. The caller pins in
   `.github/workflows/admission-gate-v2.yml` remain at
   `9d31ea48a399a711fae441f550076278369ce3f4` until Phase B.
3. **Expected App refusal.** The App will reject the PR-head transaction
   because the writer-set protected field `trustedAdmissionWorkflowSha`
   changes (hard-fail class `tws_*`), with mismatch reasons for the touched
   trust-surface paths. This is the expected, recorded outcome; it is not a
   pass.
4. **Lane.** The audited break-glass lane: drain the merge queue; snapshot
   both landing rulesets (`27097366` main, `27525972` main-admission); add
   the temporary bypass actor to both; perform one native merge with an
   explicit head match; restore both rulesets immediately; read back
   `bypass_actors=[]` and `enforcement=active`.
5. **Approval.** The architect's point-in-time, per-PR MUST-T2a approval is
   recorded verbatim (approval text, date, PR, approved head) before the
   merge command. Blanket or standing approval is void.
6. **No merge_group for Phase A.** A direct break-glass merge produces no
   merge-group run and makes no acceptance claim. Phase A is a trust-state
   change, not acceptance evidence.

### 4.3 Phase B - caller-pin activation, normal queue (`M_B'`)

1. **Payload.** Change only `.github/workflows/admission-gate-v2.yml`: the
   two `uses:` caller pins (`attest`, `verdict`) and `expectedSignerDigest`
   move from `9d31ea48a399a711fae441f550076278369ce3f4` to `M_A'`. No other
   file changes.
2. **Lane.** Land through the normal merge queue. No break-glass, no
   `--admin`, no MUST-T2a manual merge. The only changed trust-surface path
   is `admission-gate-v2.yml`, which produces a mismatch-only surface reason
   (ADR-0054 auto-admit), not a hard fail.
3. **Acceptance.** The merge-group commit `G` is the first N+24 acceptance.
   The queue builds `G` on `B_mg = M_A'`; the caller pins in `G` execute the
   new verifier from `M_A'`; the judge build in `admission-independents`
   seeds `generated/build_env.nim` from the tracked template and succeeds.
   The App check must still be `success`, and all required contexts must pass
   before the queue lands `M_B'`.
4. **No fallback.** If the App hard-fails Phase B, or the queue does not land
   it, stop and diagnose. The break-glass lane is prohibited for Phase B.

### 4.4 Symbols

| Symbol | Definition |
|---|---|
| **B_new** | The then-current `origin/main` from which Phase A is re-derived at execution time; at the time of this record `e01408dc`. |
| **M_A'** | The Phase A audited break-glass merge commit carrying the N+24 transaction and the seed step. |
| **G** | The merge-group commit built for the Phase B PR; `B_mg = G^1`. |
| **M_B'** | The Phase B normal-queue merge commit; the first landing whose merge_group admission runs the N+24 verifier. |

### 4.5 Properties and limits

- The seed materializes the same content the documented bootstrap fallback
  (`config/vendors.nims`) would produce; it cannot mask an unrelated judge
  failure because the judge is still built from B and still compiled with
  the same hermetic recipe.
- The epoch triple is atomic: a commit that moves three of the four values is
  the failure mode this shape prevents.
- `admission-check.yml` is not a member of `config/trusted_checker_closure.json`,
  so the closure record and `pathSetDigest` do not change.

## Consequences

- PR #1227 is re-enqueued after `M_B'` and lands through the normal queue.
- Follow-up (normal PR, not part of this transaction): seed
  `src/generated/build_env.nim` from the tracked `.default` in the Makefile
  judge recipe so local pre-push snapshots and any local judge build share
  the same fallback. Until then, local pre-push of this branch requires the
  documented manual snapshot seed.
- No closure path-set change, no slice change, no baseline movement.

## References

- `docs/evidence/n24_phase_a_plan_2026-12-13.md`
- `docs/agents/rules_workflow.md:122-129`
- ADR-0055 §4.1-4.3 (N+22 epoch transaction shape)
- ADR-0057 (N+23 Phase B caller pin)
- `config/vendors.nims` (canonical cold bootstrap for `generated/build_env.nim`)
- `ci/checker.mk` (`NIM_TOOL_FLAGS`), `src/core/utils/constants.nim:3`
- Tracking: PR #1227, PR #1225.
