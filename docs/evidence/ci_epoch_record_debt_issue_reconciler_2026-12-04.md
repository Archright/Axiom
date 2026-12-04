# CI Epoch Record - debt-issue-reconciler P4 hardening: Freeze / Record / Rollback

> **Nature**: AGENTS.md section 2.5 (CI Epoch Cutover Protocol) FREEZE / RECORD /
> ROLLBACK record for the coherent-generation change that hardens the non-required
> `debt-issue-reconciler` job in the CONTROLLED `drift-signal` workflow. The
> required context set, workflow path, job id, rulesets, and merge authority do
> not change.
> **Date**: 2026-12-04.
> **Work branch**: `debt/p4-issue-registry-hardening` (clone-first, AGENTS.md
> section 2.7).
> **Decision binding**: AGENTS.md section 2.5, section 2.6;
> `docs/agents/debt_retirement_transition_plan.md` P4;
> `docs/spec/debt_issue_registry_contract.md` section 8.

---

## 1. FREEZE (AGENTS.md section 2.5 step 1)

| Item | Value |
|---|---|
| freeze tag | `ci-frozen-2026-12-04-debt-issue-reconciler` - pushed to origin |
| freeze tag object | `493567ef5bc4c27ff488b93eac47d61792dd8bc8` |
| freeze target / peeled commit | `9c55af06d4b3097878b06d4bd1c58923ff2d76ec` (P3 merge on `main`) |
| tag to commit match | `git rev-parse <tag>^{}` equals the freeze target |
| frozen workflow blob | `64062381e5e886dc693eb82691eccc91aeb38a26` - `.github/workflows/drift-signal.yml` |
| frozen reconciler blob | `6a38341e7976816ba4c409919659f114058c2cdf` - `tools/debt_issue_reconciler.nim` |
| frozen test blob | `a62885ac8a1455a3c1ac36ccc787e584478f7467` - `tests/unit/test_debt_issue_reconciler.nim` |
| rollback basis | restore the three blobs above |

The freeze target is the branch base. The landed change is a native MERGE whose
first parent is live `main` at merge time, so the pre-change blobs above are the
exact rollback basis. The scheduled and explicit-dispatch venues judge the
post-merge tree, not the pre-freeze blob.

## 2. RECORD (step 2)

### 2.1 Change summary

| Surface | Change |
|---|---|
| `.github/workflows/drift-signal.yml` | `debt-issue-reconciler` build uses `AXIOM_HERMETIC_BUILDING=1`; the issue snapshot adds `stateReason,labels,body`; an API/empty-snapshot failure is recorded as `UNOBSERVABLE` and does not produce a drift or success verdict |
| `tools/debt_issue_reconciler.nim` | issue model adds `stateReason`, `labels`, and `body`; pure issue-form classifiers add product-truth/severity/status/resolution/stateReason/theater/lifecycle buckets; `UNKNOWN` is a separate queue; `unclassified` is an explicit fail-closed lane |
| `tests/unit/test_debt_issue_reconciler.nim` | parser and classifier coverage for the new fields, UNKNOWN queue, state/resolution conflicts, noncanonical resolutions, theater ambiguity, and the unclassified lane |
| `docs/spec/debt_issue_registry_contract.md` | label names are documented as case-insensitive; the repository's lowercase spelling is not non-compliance |
| this record + P4 evidence | freeze/record/rollback and measured snapshots |

### 2.2 Authority invariant - what does not change

| Element | State |
|---|---|
| Workflow path / name / observer job id | `.github/workflows/drift-signal.yml` / `drift-signal` / `debt-issue-reconciler` (unchanged) |
| Required context set | unchanged - the observer is non-required and has no merge authority |
| Observer permissions | `contents: read`, `issues: read` (unchanged; no mutation path added) |
| Rulesets / merge queue / required checks | unchanged |
| `ciEpochId` / production pin | unchanged; this cutover adds no rotation |
| Network boundary | GitHub API read only; an API failure is `UNOBSERVABLE`, never success and never a merge failure |

The workflow remains CONTROLLED/`ci-infra` in
`config/repository_surface.json` (policyVersion 113); the path is not added to
the `trustSurface` set.

### 2.3 Baseline observation before the change

The pre-change P3 merge `9c55af06` is the baseline. The previous observer
fetched only `number,title,state`; it could not observe labels, body, or
`stateReason`. The new observer's local pre-backfill report is recorded in
`docs/evidence/debt_issue_reconciler_p4_2026-12-04.md`.

## 3. ROLLBACK (step 3)

Rollback restores exactly the three frozen blobs above and reverses the
workflow/reconciler/test change as one generation. No required check, ruleset,
or merge-authority change is involved. The previous `drift-signal` job remains
non-required throughout, so rollback needs no ruleset mutation and no
`ciEpochId` change.

## 4. Post-merge acceptance (recorded obligation)

- Explicitly dispatch `drift-signal` on the merged `main` and observe the
  `debt-issue-reconciler` report.
- Acceptance is `unclassifiedCount == 0`, `unknownCount == 235`, and
  `classifiedCount == 70` on the post-backfill snapshot. Classified residual
  drift may keep the job red; that red state is the observer's signal, not a
  merge failure.
- The API-failure path is verified by inspection of the workflow branch and by
  the `UNOBSERVABLE` summary contract; no fabricated API failure is introduced.