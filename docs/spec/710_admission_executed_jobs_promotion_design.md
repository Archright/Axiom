# #710 / DEBT#576 — SL-09 Admission Executed-Jobs Promotion Design

> **Status**: DRAFT — implementation design and operator runbook. This document itself changes no code, gate, contract, workflow, ruleset, or trust surface.
> **Date**: 2026-12-06
> **Base**: `origin/main = 79303f0b69ddd877ae1c4381cdecd3bbed417bf8`; `ciEpochId = N+20` (`config/policy/epoch_manifest.json:2`).
> **Issue**: #710, tracked as `DEBT#576`
> **Relationship to #385**: independent vertical slice. #710 does not require #385 step 1 or step 4, and #385 does not require #710. The only coupling is a re-measurement guard: #710 must not change the three effective writer identities that #385 later declares.
> **Related SSOT**: [`docs/agents/ci_epoch_cutover.md`](../agents/ci_epoch_cutover.md), [`docs/spec/ci_optimization_tcb_judgments.md`](ci_optimization_tcb_judgments.md), [`docs/spec/ci_admission_budget_contract.md`](ci_admission_budget_contract.md), [`docs/adr/0025-gateway-landing-authority.md`](../adr/0025-gateway-landing-authority.md), `config/policy/epoch_manifest.json`, `src/gate/slice_catalog.nim`, `src/cli/merge_cli.nim`, `tools/ci/epoch_transaction_gate.nim`.

---

## 0. Human Operator Runbook (top)

This runbook is the **only** execution authority for the human-only steps below. The agent prepares the promotion PR, local evidence, and rollback commands; the human architect executes the audited break-glass window. Do not run a local merge, force-push, or non-GitHub landing path.

### 0.1 Preconditions — stop if any fails

- [ ] `P1` evidence is accepted: the SL-09-specific J1 parity rejudgment is PASS (not FAIL/undecidable), `DEBT#472` has been rechecked, and the promotion PR is not relying on a pre-existing GPA artifact. GPA is a PR/merge-group check, not a substitute for J1-J4.
- [ ] The promotion PR is based on current `origin/main`, and `git status --short` is clean.
- [ ] The merge queue is empty before any ruleset mutation.
- [ ] `config/policy/epoch_manifest.json` currently has `ciEpochId: "N+20"` and `SL-09` in `notYetImplementedSlices`.
- [ ] The App `5795152` trust-surface verifier accepts the exact paths changed by the atomic PR.
- [ ] The ruleset readback shows `27097366` active with seven required contexts (`verify-trusted-writer-set` promoted 2026-12-08; the earlier six followed the 2026-12-03 ADR-0052 `7 -> 6` cutover, and the historical seven with `debt-registry-gate` is a different set from the current seven) and `27525972` active with one required context, both with `bypass_actors: []`.

### 0.2 Snapshot the live rulesets before mutation

Run from WSL at a clean checkout of the repository:

```bash
gh api repos/Archright/Axiom/rulesets/27097366 > live-27097366.json
gh api repos/Archright/Axiom/rulesets/27525972 > live-27525972.json

jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | sort | join(",")' live-27097366.json
# Expected: admission-check,axiom-operational-slice,bsec-integrity,generation-acceptance,publication-integrity,readiness-verdict
jq -r '.bypass_actors | length' live-27097366.json
# Expected: 0
jq -r '.bypass_actors | length' live-27525972.json
# Expected: 0
```

Record the `updated_at` and version of both rulesets. The captured JSON is the rollback source; never reconstruct a ruleset from memory.

### 0.3 Open the audited bypass window

The bypass is temporary and must be closed immediately after the promotion merge. The approved actor and mode are the measured MUST-T2 lane.

```bash
jq '.bypass_actors = [{"actor_id":53123826,"actor_type":"User","bypass_mode":"always"}]' \
  live-27097366.json > bypass-27097366.json
jq '.bypass_actors = [{"actor_id":53123826,"actor_type":"User","bypass_mode":"always"}]' \
  live-27525972.json > bypass-27525972.json

gh api --method PUT repos/Archright/Axiom/rulesets/27097366 --input bypass-27097366.json
gh api --method PUT repos/Archright/Axiom/rulesets/27525972 --input bypass-27525972.json

gh api repos/Archright/Axiom/rulesets/27097366 --jq '.bypass_actors | length'
gh api repos/Archright/Axiom/rulesets/27525972 --jq '.bypass_actors | length'
# Expected: 1 and 1
```

### 0.4 Merge the prepared promotion PR

```bash
gh pr merge <PROMOTION_PR_NUMBER> --merge --admin --match-head-commit <HEAD_SHA>
```

Do not use `git merge`, `git push` to `main`, or a local checkout of `main`. GitHub's native merge commit is the landing authority.

### 0.5 Restore both rulesets immediately

```bash
gh api --method PUT repos/Archright/Axiom/rulesets/27097366 --input live-27097366.json
gh api --method PUT repos/Archright/Axiom/rulesets/27525972 --input live-27525972.json

gh api repos/Archright/Axiom/rulesets/27097366 > live-27097366-after.json
gh api repos/Archright/Axiom/rulesets/27525972 > live-27525972-after.json
jq -r '.bypass_actors | length' live-27097366-after.json
# Expected: 0
jq -r '.bypass_actors | length' live-27525972-after.json
# Expected: 0
```

Confirm the restored contexts, enforcement, conditions, and merge-queue parameters are semantically identical to the snapshots. A failed restore is a stop condition; report it immediately.

### 0.6 Post-promotion verification

- [ ] A post-merge `merge_group` run (not a `main`/`push` run — `admission-gate-v2.yml` triggers only on `pull_request` and `merge_group`, `:133-137`) reports `admission-check` success.
- [ ] The gateway lanes actually execute with `scope_sl09=true`; the run is not a silent all-skipped green.
- [ ] `release-ship` `assert-l2-scope` passes against the **new** post-promotion expected string.
- [ ] Open a real **docs/evidence-path-only dry-run PR** (every changed path under `docs/evidence/`; any extension, not `docs/evidence/*.md`) and verify `admission-check` succeeds with `skipped(not_selected)` on the gateway lanes that the selector did not choose **after Commit 1 of the #710 A+B PR lands**.
- [ ] Run a landing (`mode=none` or `mode=selected` with no W8) and verify `certificate-mint` `[B2] (c)` accepts only the exact skip set; `DEBT#472` recheck is recorded.
- [ ] Re-anchor the issue `#710` content hash and attach the merge commit, runs, and dry-run PR as completion evidence.
- [ ] Do not add the `verify-trusted-writer-set` required context here. That is the shared final ruleset step in the #385 runbook.

### 0.7 Rollback

- **Before merge:** restore both rulesets from the snapshots and close the bypass. The promotion PR remains open.
- **After merge, before B2/contract stability is observed:** do not open a second degradation rotation. Keep #710 open, attach the failing run, and prepare a forward fix. A second rotation requires explicit architect authority.
- **Ruleset PUT failure:** stop. Restore from `live-before` snapshots; do not continue the merge.

---

## 1. Ultimate Purpose

Make the required `admission-check` context truthful after SL-09 is promoted: a skipped gateway lane must be distinguishable from a verified lane, and the caller must either accept a selector-authored skip token or fail closed. The promotion must not turn docs-only and partial-scope PRs into false reds, and must not turn a skipped lane into a silent green.

## 2. Terminal Outcome

After this slice:

1. `config/policy/epoch_manifest.json` is at `ciEpochId: "N+21"`, `SL-09` is in `implementedSlices`, and is absent from `notYetImplementedSlices`.
2. `src/gate/slice_catalog.nim` has `SL-09.implemented: true`; the catalog/manifest pair is atomic.
3. The gateway callee publishes an explicit `skipped(not_selected)` token for a lane that the selector did not choose, and never publishes a bare `skipped` for an SL-09 lane when `scope_sl09=true`.
4. `admission-gate-v2.yml` accepts the selector-authored token only under `scope_sl09=true`, rejects bare SL-09 lane skips, and retains the pre-promotion `skipped(sl09_not_promoted)` contract under `scope_sl09=false`.
5. `release-ship.yml` has a dual contract: the old string under `SCOPE_SL09=false`, the new string under `SCOPE_SL09=true`.
6. After Commit 1 of the #710 A+B PR lands, `certificate-mint.yml` `[B2] (c)` verifies the **skip-set identity** (names and count) against the selector decision, not merely the existence of a reason token; `DEBT#472` is rechecked.
7. A docs/evidence-path-only PR (every changed path under `docs/evidence/`, any extension) runs the promoted admission path successfully with `skipped(not_selected)`.
8. The full anonymous `executed_jobs` string is available for audit, and a skipped lane is never collapsed into success.

## 3. Authority and scope

### 3.1 Authority

- The human architect is the sole authority for the audited break-glass window, ruleset mutation, App-surface acceptance, and final merge.
- The agent may prepare the PR, local tests, evidence, and runbook commands. The agent must not execute the ruleset PUTs or the admin merge.
- GitHub is the merge-admission authority. A local gate PASS is not a substitute for required checks or merge-queue admission.

### 3.2 In scope

- `runner-pool-acceptance.yml` executed-jobs token contract and selector facts.
- `admission-gate-v2.yml` aggregate skip-token acceptance.
- `release-ship.yml` L2 assertion dual contract.
- `certificate-mint.yml` `[B2] (c)` skip-set identity and post-promotion selected-empty admission.
- `src/gate/slice_catalog.nim` SL-09 promotion state.
- `config/policy/epoch_manifest.json` N+21 promotion state.
- `src/cli/merge_cli.nim` rotation allowlist extension for this atomic rotation.
- `tests/ci/test_vs0_admission_aggregate_fail_closed.nim` behavioral mutation coverage.
- `docs/evidence/` promotion record and dry-run evidence.

### 3.3 Out of scope

- #385 `trustedWriterJobs` step 1/step 4 (separate slice).
- Adding `verify-trusted-writer-set` to ruleset `27097366` (shared final step with #385).
- A new selector algorithm, a new verification slice, or a new agenda.
- Weakening J1-J4, GPA, required checks, or the merge queue.
- A second degradation rotation.

## 4. Measured facts and corrections

### 4.1 The original issue diagnosis is partly stale

The issue described the failure as “the gateway job declares no outputs mapping, so `executed_jobs` never reaches the aggregate.” That is not the current defect. GitHub exposes a reusable workflow's outputs through `needs.gateway.outputs.*` without a caller `jobs.<id>.outputs` mapping; the official reusable-workflow contract supports this. The caller does not need to redeclare the callee's outputs.

The actual historical seam was that the aggregate did not **consume** the published `executed_jobs` value. Commit `17cc1f07` (2026-12-03) added consumption and the current aggregate at `admission-gate-v2.yml:788-869` checks the published set, `scope_sl09`, and the reason token. The remaining defect is narrower and more important:

- The current aggregate accepts a bare `skipped` only for `ci-bootstrap`.
- It accepts `skipped(sl09_not_promoted)` only when `scope_sl09=false`.
- After promotion, `scope_sl09=true`; a selector that chooses no W8 produces bare `skipped` for `candidate-build-arm` and `gateway-shard`, which the aggregate rejects. A docs-only or partial-scope PR therefore becomes falsely red.
- The callee on live main has no `not_selected` token: it emits only `skipped(sl09_not_promoted)` (`runner-pool-acceptance.yml:199,1370`), and the aggregate accepts bare `skipped` only for `ci-bootstrap` and `skipped(sl09_not_promoted)` only under `scope_sl09=false` (`admission-gate-v2.yml:837,854`). `skipped(not_selected)` is introduced only by Commit 1 of the #710 A+B PR (`runner-pool-acceptance.yml:1398-1401`, `admission-gate-v2.yml:859-901`). Treat every `not_selected` statement in this document as post-A/post-promotion, not current.

### 4.2 The promotion tree is the execution tree

`sl09-scope` reads `config/policy/epoch_manifest.json` from the checked-out execution tree (`ref: inputs.target_sha || github.sha`), not from the PR base. On the promotion PR itself, the execution tree already has `scope_sl09=true`, so the gateway lanes fire. The base-tree lag applies to `select`/`scope_sl10`, not to the job-level SL-09 gate. The promotion PR must therefore include the complete new contract, not a post-merge follow-up.

### 4.3 `proof-reconcile` is not “always skipped by design”

`proof-reconcile` is skipped on the L2 `force_full` path because `select` is skipped. On the admission path, when `select` succeeds and `scope_sl09=true`, it runs and compares the executed set to the decision. The design must preserve both facts:

- L2 post-promotion: `proof-reconcile=skipped`, `select=skipped`, `candidate-build-arm=success`, `gateway-shard=success`, `gateway-identity-gate=success`, `ci-bootstrap=success`.
- Admission post-promotion: `proof-reconcile` can be `success`; it is not a free skip.

### 4.4 The certificate-mint B2 gate is a separate, real blocker

`certificate-mint.yml` `[B2] (c)` currently allows a skipped gateway-lane job only if:

1. the B-tree manifest still lists SL-09 in `notYetImplementedSlices`, or
2. the `ci-select-decision` envelope has `mode == "none"`.

After promotion, a `mode=selected` candidate with `gatewayTestScope=EMPTY` (W2 selected, no W8) is neither. The gateway lanes legitimately skip as `not_selected`, but B2 fails. B2 must learn the selector-authored empty-gateway-scope case. It must also verify the **exact skipped set**, because `DEBT#472` records that the current check only verifies the existence of a reason, not which jobs were skipped or whether `n_skip` matches.

### 4.5 Trust-surface and epoch consequences

The changed files include App-protected trust-surface members (`runner-pool-acceptance.yml`, `admission-gate-v2.yml`, `certificate-mint.yml`, `config/policy/epoch_manifest.json`, and `tests/ci/test_vs0_admission_aggregate_fail_closed.nim`) and CI files outside the App manifest (`release-ship.yml`). The change therefore requires one audited break-glass/epoch rotation, not a normal PR.

The epoch transaction gate has two closure groups:

- **G1**: `SliceCatalog` + manifest slice fields must move together. The promotion adds `SL-09` to `implementedSlices`, removes it from `notYetImplementedSlices`, and sets the catalog `implemented: true`.
- **G2b**: a non-pinned engine change must be claimed by a slice promotion in the same PR. `runner-pool-acceptance.yml` is claimed by SL-09. `certificate-mint.yml` is not an SL-09 engine by the current catalog. Because the B2 repair changes `certificate-mint.yml` in the same atomic PR, the design must make that change claimable. The chosen minimal correction is to register the `[B2] (c)` gateway-lane step as an SL-09 consumption point and include `certificate-mint.yml` in SL-09's `engineFiles`; this is a mapping correction, not a new slice. The alternative is an explicit architect G2b waiver, which is not the default.

`productionExecutionPin` and `trustedAdmissionWorkflowSha` do not change: `admission-check.yml` is untouched, and the pin remains `81829f829af9ebc09b2d8396a93946f5850a26ef`. The rotation is a trust-surface/epoch rotation for the changed engine and contract files, not a pin-value change.

### 4.6 Content-hash drift

The issue records content hash `56371379...`; the observed head `393419e3` had file sha `d0a6acea...`; the current `runner-pool-acceptance.yml` is `29cb69ff...`. The issue hash is stale. Re-anchor it at closure with the merge commit and the post-promotion run.

## 5. Contract matrix

The canonical `executed_jobs` string is six lane names, sorted, comma-joined: `candidate-build-arm`, `ci-bootstrap`, `gateway-identity-gate`, `gateway-shard`, `proof-reconcile`, `select`.

| Context | Required string |
|---|---|
| Pre-promotion, `scope_sl09=false` (current contract) | `candidate-build-arm=skipped(sl09_not_promoted),ci-bootstrap=success,gateway-identity-gate=skipped(sl09_not_promoted),gateway-shard=skipped(sl09_not_promoted),proof-reconcile=skipped(sl09_not_promoted),select=success` |
| Post-promotion, admission, selector `mode=none` | `candidate-build-arm=skipped(not_selected),ci-bootstrap=skipped,gateway-identity-gate=success,gateway-shard=skipped(not_selected),proof-reconcile=success,select=success` |
| Post-promotion, admission, `mode=selected` with no W8 | `candidate-build-arm=skipped(not_selected),ci-bootstrap=success,gateway-identity-gate=success,gateway-shard=skipped(not_selected),proof-reconcile=success,select=success` |
| Post-promotion, admission, `mode=full` or selected W8 | all six `success` |
| Post-promotion, L2 `force_full` | `candidate-build-arm=success,ci-bootstrap=success,gateway-identity-gate=success,gateway-shard=success,proof-reconcile=skipped,select=skipped` |

On live main `79303f0b`, `release-ship.yml:421` still carries a single `EXPECTED` string; the dual branch is in Commit 1 of the #710 A+B PR (`release-ship.yml:432-445`). The L2 post-promotion string is selected only when `SCOPE_SL09=true`.

## 6. Implementation design

### 6.1 Callee token semantics (`runner-pool-acceptance.yml`)

In the `executed-jobs` job (`:1328-1385`):

- Keep the six lane names and the `needs.<job>.result` source.
- If `SCOPE_SL09=false`, keep the existing `skipped(sl09_not_promoted)` token for the four SL-09-attributed lanes.
- If `SCOPE_SL09=true` and `select` succeeded and `mode != "full"` and `gatewayTestScope != "ALL"`, emit `skipped(not_selected)` for `candidate-build-arm` and `gateway-shard` when their result is `skipped`.
- Publish the selector justification as reusable-workflow outputs: `select_mode` and `gateway_test_scope`. They are empty when `select` did not run; the aggregate rejects a `not_selected` token without a non-empty justification.
- Do not emit `skipped(not_selected)` for `gateway-identity-gate` or `proof-reconcile`: on the promoted admission path they run. If either is bare-skipped, the aggregate must fail.
- A bare `skipped` remains allowed only for `ci-bootstrap`.

`skipped(not_selected)` is not a generic skip reason. It is a selector-authored fact: the lane was not selected by the decision envelope. The callee must not mint it from a failure, cancellation, or a bare job result.

### 6.2 Aggregate acceptance (`admission-gate-v2.yml`)

At `:788-869`:

- Require `EXECUTED_JOBS`, `SCOPE_SL09`, `SELECT_MODE`, and `GATEWAY_TEST_SCOPE`.
- Validate `SCOPE_SL09` is `true|false` and `SCOPE_SL09_REASON` is the matching token.
- Require the six names exactly once.
- Allow bare `skipped` only for `ci-bootstrap`.
- Under `scope_sl09=false`, retain the existing requirement that all four SL-09 lanes are `skipped(sl09_not_promoted)`, and require `select=success`.
- Under `scope_sl09=true`:
  - accept `success`;
  - accept `skipped(not_selected)` only for `candidate-build-arm` and `gateway-shard`;
  - accept that token only when `SELECT_MODE=none`, or when `SELECT_MODE=selected` and `GATEWAY_TEST_SCOPE != ALL`; any other combination is fail-closed;
  - reject `skipped(sl09_not_promoted)`;
  - reject bare `skipped` for the SL-09 lanes;
  - require `select=success` and `proof-reconcile=success` (a skipped reconcile is the L2 force_full contract, not an admission state);
  - if the selector proves no gateway tests were selected, require both `candidate-build-arm` and `gateway-shard` to carry `skipped(not_selected)`; if either lane executed, that is a contradiction.
- A `skipped(not_selected)` for a lane that should have run in full mode is not accepted: the callee emits the token only under the selector condition, and the aggregate independently checks the published `SELECT_MODE`/`GATEWAY_TEST_SCOPE` facts. The token is never accepted on a `success` lane.

### 6.3 L2 dual contract (`release-ship.yml`)

At `:416-455`:

- Read `SCOPE_SL09`.
- If `SCOPE_SL09=false`, keep the exact existing pre-promotion string and the existing assertion.
- If `SCOPE_SL09=true`, assert the new L2 string:
  `candidate-build-arm=success,ci-bootstrap=success,gateway-identity-gate=success,gateway-shard=success,proof-reconcile=skipped,select=skipped`.
- Assert `SCOPE_SL09` is exactly `true|false`; an empty or other value is fail-closed.
- The new string is the promotion PR's own contract. The old string is not deleted; it is the pre-promotion branch.

### 6.4 Certificate-mint B2 skip-set identity (`certificate-mint.yml`)

At the `[B2] (c)` block (`certificate-mint.yml:2295-2331` on live main), the current check only requires a reason (`n_skip`/`skip_ok`). Commit 1 of the #710 A+B PR replaces it with the exact job/skip-set diff; `tests/ci/test_l2_b2_scope_contracts.nim` is added only there. Replace “a reason exists” with “the gateway lane job set, including its skipped set, is exactly the set derived from the decision envelope”:

- On the promoted path, load the `ci-select-decision` artifact even when no gateway job was skipped; the full lane identity is checked, not only the skip list.
- Read `mode`, `ciBootstrap`, and `gatewayTestScope`; validate them against the closed vocabularies and reject inconsistent envelopes (for example `mode=none` with a non-empty scope). Read `ciBootstrap` with explicit `true`/`false` branches: jq's `// empty` treats `false` as empty and would fail the valid `mode=none`/no-bootstrap paths (`docs/spec/jq_alternative_false_quirk.md`).
- `ci-bootstrap` runs iff `mode=full`, or `mode=selected` and `ciBootstrap=true`; it is the only lane allowed to be skipped without the `not_selected` relation.
- `candidate-build-arm` and `gateway-shard` run iff `mode=full`, or `mode=selected` and `gatewayTestScope=ALL`. When they skip, the jobs API represents the skipped matrix as one `gateway / gateway-shard` entry; when they run, it represents eight `gateway / gateway-shard (0..7)` entries.
- `select`, `sl09-scope`, `gateway-identity-gate`, `proof-reconcile`, and `executed-jobs` must always be present and successful.
- If `SL-09` is still notYet in the B-tree (pre-promotion), retain the existing SL-09 notYet branch. The decision-derived exact set applies on the promoted path.
- Any extra job, missing job, extra skipped job, missing skipped job, or mismatched `n_skip` fails closed. This closes `DEBT#472` rather than re-recording it.
- The skip-set check must not accept `skipped(not_selected)` as a free pass: the token is evidence of selection, not a replacement for the set identity.

### 6.5 Catalog and epoch transaction

In the same atomic PR:

- `src/gate/slice_catalog.nim`: set `SL-09.implemented: true`; add `certificate-mint.yml` to `SL-09.engineFiles`; add the `(P6) [B2] (c) gateway lane conclusion` step as the SL-09 consumption point. The existing SL-09 `runner-pool-acceptance.yml` steps remain.
- `config/policy/epoch_manifest.json`: `ciEpochId: "N+21"`, add `SL-09` to `implementedSlices`, remove it from `notYetImplementedSlices`, leave `productionExecutionPin` unchanged.
- Do **not** add `RotationAllowlistExtra` entries for this PR. Measured classification is **NORMAL**: none of the changed paths is a trusted-checker-closure member (`bin/reanchor_pin --ref HEAD` reports `OK no-drift`). The reason the break-glass lane is required is the **App trust-surface manifest**. It currently has **16 paths** (`config/policy/trust_surface_manifest.json:6-22`; erratum `docs/agents/axiom_admission_verifier_ops.md:5`: actions 1, workflows 8, config 5, tests 1, tools 1). The 18-path and 17-path counts are historical (#502 cut 18->17; #992 cut 17->16). Among the 16, this PR changes `admission-gate-v2.yml`, `certificate-mint.yml`, `runner-pool-acceptance.yml`, `test_vs0_admission_aggregate_fail_closed.nim`, and `epoch_manifest.json`. `release-ship.yml` and `src/gate/slice_catalog.nim` are not in the 16-path list.
- Do not change `config/trusted_writer_set.json`. The pin record and `productionExecutionPin` remain the existing values.
- Do not change `config/policy/trust_surface_manifest.json` unless the path set actually changes; a path-set change would be a separate trust-surface decision.

The PR must pass `tools/ci/epoch_transaction_gate.nim` at G1 and G2b, and `bin/reanchor_pin --ref HEAD` must report no drift.

### 6.6 Tests

Extend `tests/ci/test_vs0_admission_aggregate_fail_closed.nim` with behavioral cases:

- `scope_sl09=false`, existing valid string: PASS.
- `scope_sl09=false`, any bare SL-09 skip: DENY.
- `scope_sl09=true`, all success: PASS.
- `scope_sl09=true`, mode=none string: PASS.
- `scope_sl09=true`, selected-empty string: PASS.
- `scope_sl09=true`, `candidate-build-arm=skipped` bare: DENY.
- `scope_sl09=true`, `gateway-shard=skipped` bare: DENY.
- `scope_sl09=true`, `skipped(sl09_not_promoted)`: DENY.
- `scope_sl09=true`, `not_selected` token on a success lane: DENY.
- `scope_sl09=true`, missing `proof-reconcile` or `gateway-identity-gate`: DENY.
- `scope_sl09=true`, `select=failure`: DENY.

Add a minimal contract test for the L2 dual string and a test for the B2 skip-set derivation. Do not duplicate the full YAML parser; reuse the existing restricted parser helper and the production run-body extraction.

## 7. Completion Evidence

The completion evidence must be recorded at a path under the `docs/evidence/` directory (any extension; use `.json` for machine-readable records, not a `*.md` suffix), and that record must include all of the following items:

- The issue number, base, promotion PR, merge commit, and epoch ids before/after.
- The two ruleset snapshot hashes and the restore readback (`bypass_actors=[]`, contexts unchanged).
- The post-promotion `merge_group` run IDs (no `push` admission run exists) and the observed `admission-check` conclusion.
- The docs/evidence-path-only dry-run PR number, run ID, and the exact `executed_jobs` string containing `skipped(not_selected)`.
- The certificate-mint B2 run and the exact skipped set for a `mode=none` or selected-empty landing.
- The `DEBT#472` recheck disposition.
- The re-anchored `#710` content hash.

## 8. Stop-gates

Stop promotion if any of the following is true:

- SL-09-specific J1 evidence is FAIL or undecidable.
- `DEBT#472` is unresolved without a recheck disposition.
- GPA is REJECTED on the promotion PR.
- The promotion PR itself is red, or `sl09-scope` does not return `true` on its execution tree.
- The certificate-mint B2 change cannot be claimed under G2b without an explicit architect waiver.
- The required paths are outside the approved rotation allowlist and the allowlist cannot be extended atomically.
- The ruleset restore or post-merge verification fails.

A wall-clock timeout is not a valid reason to widen scope, lower a gate, or start a second rotation. The fallback is: keep #710 open, attach the failing evidence, and prepare a normal forward fix.

## 9. References

- The [`docs/agents/ci_epoch_cutover.md`](../agents/ci_epoch_cutover.md) document defines the rules for a coherent generation transition and for the break-glass lane.
- [`docs/spec/ci_optimization_tcb_judgments.md`](ci_optimization_tcb_judgments.md) — J1-J4, §1.4 resolution, J1 exception termination.
- [`docs/spec/ci_admission_budget_contract.md`](ci_admission_budget_contract.md) — required-check and skip semantics.
- `docs/evidence/ci_epoch_record_merge_queue_timeout_bound_2026-12-05.md` — measured ruleset snapshot/restore and merge lane.
- `docs/evidence/breakglass_trust_surface_landing_2026-12-04_1020.md` — audited bypass actor and native merge pattern.
- `config/policy/epoch_manifest.json` — current `N+20` and `notYetImplementedSlices`.
- `src/gate/slice_catalog.nim:207-224` — SL-09 definition; `:382-390` — engine mapping files.
- `tools/ci/epoch_transaction_gate.nim:658-710` — G2b promotion claim; `:794-935` — G1/G2b composition.
- `.github/workflows/runner-pool-acceptance.yml:1328-1385` — executed-jobs producer.
- `.github/workflows/admission-gate-v2.yml:788-869` — aggregate consumer.
- `.github/workflows/release-ship.yml:416-455` — L2 assertion.
- `.github/workflows/certificate-mint.yml:2286-2331` — B2 (c).
- `tests/ci/test_vs0_admission_aggregate_fail_closed.nim:811-836` — current behavioral matrix.
