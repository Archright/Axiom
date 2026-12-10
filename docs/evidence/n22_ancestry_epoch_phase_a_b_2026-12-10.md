# N+22 ancestry epoch -- Phase A/B plan and execution record (2026-12-10)

- **Status**: Phase 0 authority/plan evidence plus the post-landing execution
  record in §11. The plan sections were written before execution; §11 records the
  observed Phase A/B landings. This document itself changes no source, workflow,
  config, ruleset, gate, or epoch state.
- **Decision**: `docs/adr/0055-n22-ancestry-epoch.md` (N+22).
- **Issue**: #1168 -- S1 ancestry three-state contract and
  `CANDIDATE_MERGE_BASE_UNRESOLVED`.
- **Baseline**: `B0 = 1760add8e9a0a92c3b9bad0e4e3e662f2a78d974` (2026-12-10).
- **Recorder is not approver**: the recorder is an agent; the approval authority
  is the human Architect (`wintrover`). The Phase A merge requires its own
  point-in-time per-PR approval recorded before the command.

## §0. What this record does not claim

- The plan sections (§4-§5) were written before execution. §11 is the
  post-execution record and the only execution claim in this document.
- The plan did not assert App acceptance in advance. §11 records the observed
  Phase A refusal and Phase B acceptance, each bounded to its check run and
  commit.
- It does not reuse #333's App verdict, #1169's verdict, or any closed-PR state as
  acceptance evidence for N+22.
- The Phase A transaction included a temporary ruleset bypass window and a
  writer-set update; §11 records both and their restore state.
- It does not claim that `B0` remains main until Phase A starts. `B0` is a frozen
  observation anchor; Phase A re-derives at `B_new`.

## §1. B0 freeze and exact current facts

### 1.1 Frozen baseline

```text
git rev-parse origin/main
1760add8e9a0a92c3b9bad0e4e3e662f2a78d974

git merge-base --is-ancestor 1760add8e9a0a92c3b9bad0e4e3e662f2a78d974 origin/main
rc=0

git rev-parse origin/main:.github/workflows/admission-check.yml
7844139201f847ba8e2a339adbb75024bfef7d63
```

`B0` is the merge commit of PR #1169. It is the baseline for every value below.

### 1.2 N+21 four-way state

| Fact | Value | Source |
|---|---|---|
| Main commit | `1760add8e9a0a92c3b9bad0e4e3e662f2a78d974` | `git rev-parse origin/main` |
| `ciEpochId` | `N+21` | `config/policy/epoch_manifest.json:2` |
| `productionExecutionPin` | `7844139201f847ba8e2a339adbb75024bfef7d63` | `config/policy/epoch_manifest.json:30` |
| `trustedAdmissionWorkflowSha` | `7844139201f847ba8e2a339adbb75024bfef7d63` | `config/trusted_writer_set.json:41` |
| `blob(admission-check.yml)` at main | `7844139201f847ba8e2a339adbb75024bfef7d63` | `git rev-parse origin/main:.github/workflows/admission-check.yml` |
| Admission caller pins | `19aaf84c066c199fa5c80578954296cafd3f57c5` | `.github/workflows/admission-gate-v2.yml:543`, `:781` |
| `expectedSignerDigest` | `19aaf84c066c199fa5c80578954296cafd3f57c5` | `.github/workflows/admission-gate-v2.yml:608` |
| Blob inside the caller-pinned commit | `7844139201f847ba8e2a339adbb75024bfef7d63` | `git rev-parse 19aaf84c066c199fa5c80578954296cafd3f57c5:.github/workflows/admission-check.yml` |

The commit pin and the blob are different values by construction; the state is
coherent because the blob inside the pinned commit equals the manifest pin, the
writer-set pin, and the main-tree blob.

### 1.3 #1169 landing: normal queue, no break-glass

Measured from the GitHub API and the git object graph:

| Field | Value |
|---|---|
| PR | #1169, `fix(ci): activate N+21 admission-check caller pins` |
| Head | `054fc024ad9b0377fcf318f88babffa6c1d880c4` |
| Base | `13e85af92bafc384ee7e858558f3680ee83f611e` |
| Merged at | `2026-12-10T06:52:01Z` |
| Merge commit | `1760add8e9a0a92c3b9bad0e4e3e662f2a78d974` |
| Files | `.github/workflows/admission-gate-v2.yml` only |
| Diff shape | 3 additions, 3 deletions (two `uses:` pins + `expectedSignerDigest`) |
| Landing lane | Normal merge queue (merge-group run `48490148396`, event `merge_group`, conclusion `success`) |
| App result | Auto-admitted at both venues (payloads below) |

PR-venue App check-run on head `054fc024` (App `5795152`):

```text
venue=pull_request
head=054fc024ad9b0377fcf318f88babffa6c1d880c4
base=13e85af92bafc384ee7e858558f3680ee83f611e
evaluated_commit=054fc024ad9b0377fcf318f88babffa6c1d880c4
trust_surface=PASS -- venue=pull_request manifest_ref=13e85af touched=1
  manifest_touched=1 diff_base=19aaf84
  reasons=mismatch:.github/workflows/admission-gate-v2.yml
auto_admitted=true
reasons=none
ledger=not-required(preflight venue)
```

The App check-run at the merge-group venue, on the queue-built commit
`G = 1760add8e9a0a92c3b9bad0e4e3e662f2a78d974`, was:

```text
G=1760add8e9a0a92c3b9bad0e4e3e662f2a78d974
base=13e85af92bafc384ee7e858558f3680ee83f611e
pr_head=054fc024ad9b0377fcf318f88babffa6c1d880c4
run=48490148396 attempt=1 conclusion=success
evaluated_commit=1760add8e9a0a92c3b9bad0e4e3e662f2a78d974
auto_admitted=true
trust_surface=PASS -- venue=merge_group manifest_ref=13e85af touched=16
  reasons=mismatch:.github/workflows/admission-gate-v2.yml
ledger=PASS -- 1 entry bound to (base, pr_head)
reasons=none
```

This is the operative precedence for Phase B: a caller-pin-only change to
`admission-gate-v2.yml` is a mismatch-only surface change. Under ADR-0054 §4 the
App auto-admits it; no hard fail is present. It landed through the queue with all
required checks run at the `merge_group` venue.

### 1.4 The #1169 PR-body prediction is stale

The #1169 body says:

> "App `axiom-admission-verifier` is expected to reject this PR because
> `admission-gate-v2.yml` is a trust-surface path. Break-glass is required and was
> authorized by the architect; rulesets will be snapshotted and restored."

The landed record above contradicts the prediction: the App auto-admitted the PR
at the PR venue and at the merge-group venue, and the landing used the normal
queue. The prediction is recorded here as stale text, not as evidence. It must not
be copied into the N+22 plan; the N+22 plan distinguishes Phase A (App hard fail,
break-glass mandatory) from Phase B (mismatch-only, normal queue) using the actual
#1169 observation.

### 1.5 The defect is still live

The current workflow still contains the 8x64 deepening loop and
`CANDIDATE_MERGE_BASE_UNRESOLVED` on two consumer paths:

- `.github/workflows/admission-check.yml:2537-2558` (candidate-delta re-derivation)
- `.github/workflows/admission-check.yml:3370-3391` (judgment-path candidate identity)

The unresolved, unrelated, and fetch-failure states are not positively
distinguished. The S1 three-state contract (`RESOLVED` / `UNRELATED` / `UNKNOWN`)
has not landed on main.

## §2. Why N+22 is a new decision

### 2.1 N+21 explicitly deferred N+22

`docs/evidence/710_n21_ratification_2026-12-08.md` §5:

> "N+22 is not executed, authorized, or scheduled by this record. This
> ratification does not extend to N+22."

A future N+22 transition required "a separate, coherent generation transition
under the §2.5 invariant, with its own ADR and evidence." ADR-0055 is that ADR;
this document is that evidence plan.

### 2.2 ADR-0046 was accepted-but-unexecuted

ADR-0046 selected option 1 for the S1 ancestry contract on 2026-11-23, but its
status says it records the decision and "does not execute it." Its tracking table
has no executed rows. The current state confirms it:

- `ciEpochId` is N+21, not the N+12 target of ADR-0046.
- #333 is closed and unmerged; its head `e35af1fb` is not on main.
- The old S1 Phase A commit `4ba63b28` is not an ancestor of main.
- The current workflow still has the old ancestry loop.

ADR-0046 is an input and precedent for the rotation shape, not an authorization
for N+22 and not an executed epoch.

### 2.3 PR #333 is reference only

PR #333 (head `e35af1fb6531a733b19c63ba9b14e286480e541e`) was built on
`1c935b3f84a7c1f2be83f1091d1078be42865305`. Its App verdict certifies that base;
it is void for `B_new`. The payload is not rebased, fast-forwarded, or copied.
Its file shape is used only to size the re-derivation:

| File | Reference shape |
|---|---|
| `.github/workflows/admission-check.yml` | +207/-98 in the measured #333 diff |
| `config/policy/epoch_manifest.json` | 1 line |
| `config/trusted_writer_set.json` | 1 line |
| `tests/ci/test_sl02_consumer_binding.nim` | +261 |

## §3. Symbols

| Symbol | Definition |
|---|---|
| **B0** | Frozen Phase-0 baseline: `1760add8e9a0a92c3b9bad0e4e3e662f2a78d974`. Observation anchor only. |
| **B_new** | The then-current `origin/main` from which Phase A is re-derived. `B0` must be an ancestor. All Phase A pre-state values are read at `B_new`; this record is not a substitute. |
| **M_A** | The Phase A audited break-glass merge commit. It carries the re-derived S1 contract and the N+22 four-value epoch transaction. |
| **G** | The merge-group commit the queue builds for the Phase B PR. `B_mg = G^1` (queue `base_sha`); with no intervening landing, `B_mg = M_A`. |
| **B_mg** | The merge-group base (`G^1` / `merge_group.base_sha`). The App's trust-surface comparison reads this base, never `G`. |
| **M_B** | The Phase B normal-queue merge commit. It is the first landing whose merge-group check is produced by the N+22 verifier and accepted by the App. |

## §4. Phase A plan (`M_A`)

### 4.1 Preconditions and rederivation

1. Freeze `B0` as recorded in §1. Confirm `git merge-base --is-ancestor B0 B_new`.
2. Read the pre-state at `B_new`: `ciEpochId`, `productionExecutionPin`,
   `trustedAdmissionWorkflowSha`, and `blob(B_new:admission-check.yml)`.
   Proceed only if the pre-state is still N+21 / `784413920...` / caller pins
   `19aaf84c...`. If not, another epoch or trust-surface change landed; stop and
   re-decide.
3. Create a new branch from `B_new`. Re-derive the S1 ancestry three-state contract
   and its regression coverage at `B_new`. Do not rebase #333, do not reuse its
   diff or verdict.

### 4.2 Payload

- `.github/workflows/admission-check.yml`: the re-derived S1 contract
  (`RESOLVED` / `UNRELATED` / `UNKNOWN`), one deterministic consumer path, no
  8x64 deepening. The reference used `4ba63b28`; that commit is not applied.
- `config/policy/epoch_manifest.json`: `ciEpochId` `N+21` -> `N+22`;
  `productionExecutionPin` = the new `blob(admission-check.yml)`.
- `config/trusted_writer_set.json`: `trustedAdmissionWorkflowSha` = the same new
  blob. `pathSetDigest` and the closure path set are unchanged.
- Regression coverage for the three states. The concrete test file is whatever
  the re-derivation selects; the #333 reference used
  `tests/ci/test_sl02_consumer_binding.nim`.

Stop if the re-derived content would need a slice-catalog change, a gate change,
or a path-set change. ADR-0055 does not authorize any of those changes.

### 4.3 Expected App refusal

Phase A will be rejected by the App at the PR venue. The epoch transaction changes
the writer-set protected field `trustedAdmissionWorkflowSha`, which is a `tws_*`
hard fail under ADR-0054 §4, plus mismatch reasons for the touched trust-surface
paths. The measured #333 payload is the reference reason class:

```text
trust_surface=FAIL -- venue=pull_request manifest_ref=1c935b3 touched=4 manifest_touched=3
reasons=mismatch:.github/workflows/admission-check.yml,
        mismatch:config/policy/epoch_manifest.json,
        tws_protected_field:trustedAdmissionWorkflowSha
```

The exact payload at the N+22 head is recorded at execution. It is not
reclassified as success, and it is not called a false positive.

### 4.4 Break-glass lane and MUST-T2a approval

The lane is the documented audited break-glass lane:

1. **Approval before the command.** Record the Architect's point-in-time per-PR
   approval verbatim: approval text, date, PR number, and approved head SHA. The
   record must exist before the merge command. Blanket/standing approval is void;
   a retroactive record cannot repair a missed pre-command condition
   (`docs/agents/rules_workflow.md:129-130`; `docs/evidence/710_n21_ratification_2026-12-08.md`
   §3).
2. **Drain and snapshot.** Confirm the merge queue is empty
   (`mergeQueue.entries.totalCount == 0`) and no other PR is armed. Snapshot both
   rulesets (`27097366` `main`, `27525972` `main-admission`) with normalized
   sha256 before any mutation. The order is drain -> pre-snapshot -> change ->
   snapshot/readback -> resume (`docs/spec/merge_authority_integrity.md` §5).
3. **Temporary bypass.** Add the bypass actor to both rulesets simultaneously.
4. **One merge.** Perform one native merge through the REST API with an explicit
   head-commit match. No `--auto` arming.
5. **Restore immediately.** Restore both rulesets immediately after the merge call
   returns, then read back `bypass_actors=[]` and `enforcement=active` and compare
   the normalized configuration to the pre-snapshot.
6. **Honest executor record.** If the command is executed by an agent under
   delegation, record it as "agent under explicit per-PR delegation from
   `wintrover`"; do not record it as human keystrokes.

### 4.5 Post-merge checks at `M_A`

- `git rev-parse M_A:.github/workflows/admission-check.yml` equals
  `productionExecutionPin@M_A` equals `trustedAdmissionWorkflowSha@M_A`.
- `ciEpochId@M_A` is N+22.
- Main push CI is green on the canonical checks.
- The ruleset readback is restored.
- The App refusal is preserved verbatim.

### 4.6 No Phase A merge_group

A direct break-glass merge does not create a `merge_group` run. Phase A produces
no merge-group App verdict and no acceptance claim. The N+22 epoch is declared at
`M_A`, but the executed verifier is still the N+21 pin until Phase B.

## §5. Phase B plan (`M_B`)

### 5.1 Payload

Change only `.github/workflows/admission-gate-v2.yml`:

- `uses: .../admission-check.yml@19aaf84c...` -> `...@M_A` (attest and verdict);
- `expectedSignerDigest: "19aaf84c..."` -> `"M_A"`.

No epoch manifest, writer-set, workflow-content, action, or config change.

### 5.2 Normal queue and expected App result

Phase B is the #1169 shape at the N+22 values. The PR head changes only
`admission-gate-v2.yml`, a trust-surface path, producing a mismatch-only surface
reason. Under ADR-0054 §4 the App auto-admits mismatch-only changes, while the
required checks still must pass before the queue is allowed to land the PR.

Expected App result (to be observed, not assumed):

```text
trust_surface=PASS -- venue=merge_group manifest_ref=<B_mg> touched=16
  reasons=mismatch:.github/workflows/admission-gate-v2.yml
auto_admitted=true
ledger=PASS -- 1 entry bound to (base, pr_head)
```

If the App returns a hard fail (for example, a `tws_*` reason or an unexpected
mismatch), stop. Do not use break-glass.

### 5.3 Merge-group acceptance and post-merge checks

- The queue builds `G` on `B_mg = M_A` (or a later main that still contains the
  M_A epoch blobs).
- The two caller pins in `G` execute the N+22 verifier from `M_A`.
- The merge-group run's `admission-check` is `success`, all required contexts are
  `success`, and the App check is `success` with `auto_admitted=true`.
- `M_B` is the merge commit. Post-merge:
  `blob(main:admission-check.yml)` == `productionExecutionPin` ==
  `trustedAdmissionWorkflowSha`; caller pins == `M_A`.
- This is the first real N+22 acceptance. Before it exists, N+22 is declared but
  not accepted.

## §6. Authority chain

| Fact / act | Authority | Record |
|---|---|---|
| N+22 epoch decision and Phase A/B shape | Human Architect (`wintrover`) | `docs/adr/0055-n22-ancestry-epoch.md` |
| Phase A merge authorization | Architect point-in-time per-PR MUST-T2a approval, recorded before the command | landing evidence + PR comment |
| Ruleset bypass window | Architect; snapshot/restore discipline | break-glass landing record |
| Merge admission | GitHub ruleset / required checks / merge queue | GitHub platform records |
| Admission predicate | App `axiom-admission-verifier` (5795152) | App check-run |
| Phase B landing | Normal merge queue (no human merge command, no MUST-T2a) | merge-group run + App check-run |
| N+22 acceptance | The Phase B merge-group run on `G` | check-run + merge `M_B` |

MUST-T2a conditions that bind Phase A (`docs/agents/rules_workflow.md:129-130`):
per-PR and point-in-time; operator session; manual one-shot merge lane; honest
executor record. The 2026-12-04 amendment waives the PR-naming form but not the
point-in-time specificity or the pre-command record. Phase B is not a MUST-T2a
lane: it is the normal queue path.

## §7. Failure semantics and rollback/restore ordering

- **Phase A partial state:** fail closed. Do not land a commit that moves only
  some of the four values.
- **Phase A App refusal:** expected; record verbatim; do not reclassify.
- **Phase A merge failure:** restore both rulesets immediately, verify
  `bypass_actors=[]` and `enforcement=active`, and stop. A retry requires a new
  queue-empty check, a new pre-snapshot, and a new point-in-time approval.
- **M_A rollback:** first verify the rulesets are restored. Then revert the
  workflow content and the three epoch values together in a new audited
  break-glass merge with a new MUST-T2a approval. Do not reuse the Phase A
  approval or bypass window.
- **Phase B hard fail / queue failure:** stop; diagnose; no break-glass fallback.
- **M_B rollback:** a caller-pin-only revert can use the normal queue. If the fix
  needs the workflow content or epoch values, it is a new break-glass transaction.
- **Main moves between M_A and M_B:** the transition remains coherent only while
  the three trust-surface blobs remain those of M_A. If a later landing changes
  them or starts N+23, stop and re-decide.

## §8. Evidence checklist

All items below are satisfied by §11; the checkboxes are retrospective.

Phase A:

- [x] `B_new` recorded; `B0` ancestor check passes; pre-state is N+21 / `784413920...`.
- [x] MUST-T2a approval text/date/PR/head recorded before the merge command.
- [x] Queue-empty proof and both ruleset pre-snapshots (normalized sha256).
- [x] App refusal verbatim.
- [x] Merge command with explicit head match; merge commit `M_A`.
- [x] Immediate restore and readback (`bypass_actors=[]`, `enforcement=active`,
      normalized config identical).
- [x] The four-way state check at `M_A` passed, and the push CI on the `main`
      branch also passed.
- [x] No merge-group claim.

Phase B:

- [x] PR head and three-line diff to `M_A` recorded.
- [x] App PR-venue result recorded.
- [x] Merge-group run id for `G`; App check-run summary (`auto_admitted`, reasons,
      ledger).
- [x] All required contexts `success`.
- [x] Merge commit `M_B`; four-way state check at `M_B`.
- [x] First-acceptance statement, bounded to the observed `G`/`M_B`.

## §9. Non-goals

- No App/Worker `TWS_PINS` change (the four pinned producer files).
- No trust-surface path-set change (`config/policy/trust_surface_manifest.json`
  paths, currently 16 at `:7-:22`) and no `pathSetDigest` change.
- No gate, gate-runner, `src/gate/**`, or `AGENTS.md` change.
- No required-check set, ruleset rule, or persistent `bypass_actors` change.
- No App deployment, rollback, or schema change.
- No rebase/reuse of #333; no reuse of #333's or #1169's verdict as N+22
  acceptance.
- No claim that no ruleset/TWS rotation is needed.
- No N+23 decision, issue closure, or product-contract amendment.

## §10. External references

- GitHub Docs, "Events that trigger workflows -- `merge_group`":
  <https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#merge_group>.
  The merge queue adds the PR to a merge group and triggers `merge_group`
  (`checks_requested`). Required checks must be produced for the merge group;
  the queue runs required checks against `merge_group`, not the PR head.
  Retrieved via Context7 library `/websites/github_en_actions` (2026-12-10).
- GitHub Docs, "REST API endpoints for rules -- Update a repository ruleset":
  <https://docs.github.com/en/rest/repos/rules#update-a-repository-ruleset>.
  `PUT /repos/{owner}/{repo}/rulesets/{ruleset_id}` updates `bypass_actors`; this
  is the mutation used by the audited break-glass lane. Retrieved via Context7
  library `/websites/github_en_rest` (2026-12-10).
- `docs/adr/0055-n22-ancestry-epoch.md`; `docs/adr/0046-next-admission-epoch-s1-ancestry.md`;
  `docs/adr/0054-no-wait-admission.md`.
- `docs/evidence/710_n21_ratification_2026-12-08.md`;
  `docs/evidence/ancestry_rotation_gate_2026-11-22.md`;
  `docs/evidence/breakglass_trust_surface_landing_2026-11-19.md`,
  `..._2026-11-20.md`, `..._2026-12-08_1132.md`.
- `docs/agents/rules_workflow.md:129-130`; `docs/agents/ci_epoch_cutover.md`;
  `docs/spec/merge_authority_integrity.md` §5.
- `config/policy/trust_surface_manifest.json:3-5`, `:7-:22`;
  `config/policy/epoch_manifest.json:2`, `:30`;
  `config/trusted_writer_set.json:41`, `:59`;
  `.github/workflows/admission-gate-v2.yml:543`, `:608`, `:781`.

## Appendix A. Proposed correction for issue #1168 (draft, not applied)

> This appendix is a draft for the issue author. It is **not** applied to GitHub
> by this record. The current issue body says "If the App rejects" and "No
> ruleset, pin, or production claim is made by this issue"; both statements are
> wrong for the N+22 Phase A/B plan.

### Proposed body

```markdown
## Current state

- ADR-0055 records the N+22 ancestry epoch decision and the Phase A/B execution
  shape. ADR-0046 remains accepted-but-unexecuted; it does not authorize N+22.
- The epoch target is N+22, the next epoch after the current binding N+21.
  ADR-0046's N+11 -> N+12 target and execution table are historical; they do not
  authorize this work.
- B0 = 1760add8e9a0a92c3b9bad0e4e3e662f2a78d974 (current main at Phase 0).
  Current state is N+21: ciEpochId=N+21,
  productionExecutionPin=trustedAdmissionWorkflowSha=7844139201f847ba8e2a339adbb75024bfef7d63,
  caller pins=19aaf84c066c199fa5c80578954296cafd3f57c5.
- PR #333 (the S1 ancestry three-state repair) is closed unmerged and is
  reference only. Do not rebase, reuse, or cite its App verdict. Its payload must
  be re-derived at B_new, the then-current main.
- PR #1169 (merged 2026-12-10T06:52:01Z via the normal merge queue, not
  break-glass) proves a caller-pin-only change to admission-gate-v2.yml is
  mismatch-only and auto-admitted by the App. Its PR-body break-glass prediction
  is stale and is not evidence.
- The current admission verifier still has the 8x64 deepen +
  CANDIDATE_MERGE_BASE_UNRESOLVED defect; the unresolved, unrelated, and
  fetch-failure states are not positively distinguished.

Symbols: B0 is the frozen Phase-0 baseline; B_new is the Phase A rederivation
base; M_A is the Phase A break-glass merge commit; G is the Phase B merge-group
commit; M_B is the Phase B normal-queue merge commit.

## Required work

### Phase A -- N+22 epoch transaction (mandatory audited break-glass, M_A)

- Re-derive the S1 ancestry three-state contract (RESOLVED / UNRELATED / UNKNOWN)
  at B_new (the then-current main; B0 must be an ancestor). Do not copy or rebase
  #333.
- Change .github/workflows/admission-check.yml,
  config/policy/epoch_manifest.json (ciEpochId N+21 -> N+22;
  productionExecutionPin = the new admission-check.yml blob), and
  config/trusted_writer_set.json (trustedAdmissionWorkflowSha = the same blob).
  Add regression coverage for the three states.
- Phase A WILL be rejected by the App: the writer-set protected field
  trustedAdmissionWorkflowSha changes, which is a tws_* hard fail, with mismatch
  reasons for the touched trust-surface paths. This is not conditional; the
  audited break-glass lane is mandatory.
- Phase A produces NO merge_group run and NO App acceptance. It is one direct
  break-glass merge with a point-in-time per-PR MUST-T2a approval recorded
  verbatim before the command. Both rulesets 27097366 / 27525972 are
  snapshotted, bypassed for the single merge, restored immediately, and read back
  with bypass_actors=[].
- Phase A requires a ruleset bypass window and a TWS rotation. Do not claim that
  no ruleset or TWS change is needed.

### Phase B -- caller-pin activation (normal merge queue, M_B)

- Change only .github/workflows/admission-gate-v2.yml: the two
  admission-check.yml `uses:` caller pins and expectedSignerDigest move from
  19aaf84c... to M_A.
- Land through the normal merge queue. No break-glass, no MUST-T2a manual merge.
- The merge_group run on G is the first real N+22 acceptance: the new verifier
  executes from M_A; the App compares G vs B_mg=M_A, sees only
  mismatch:.github/workflows/admission-gate-v2.yml (mismatch-only,
  auto-admitted), and the queue lands M_B.
- If the App hard-fails Phase B, stop. Do not fall back to break-glass.

## Authority and references

- Authority record: docs/adr/0055-n22-ancestry-epoch.md
- Plan/evidence: docs/evidence/n22_ancestry_epoch_phase_a_b_2026-12-10.md
- MUST-T2a: docs/agents/rules_workflow.md (point-in-time per-PR approval;
  blanket/standing approval void; approval recorded before the command)
- App authority / no-wait predicate: docs/adr/0054-no-wait-admission.md
- #333 refusal and the current defect:
  docs/evidence/ancestry_rotation_gate_2026-11-22.md
- GitHub merge_group:
  https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#merge_group
- GitHub ruleset update:
  https://docs.github.com/en/rest/repos/rules#update-a-repository-ruleset
```

## Appendix B. Reproduction commands

```bash
git rev-parse origin/main
git rev-parse origin/main:.github/workflows/admission-check.yml
git rev-parse 19aaf84c066c199fa5c80578954296cafd3f57c5:.github/workflows/admission-check.yml
grep -n 'ciEpochId\|productionExecutionPin' config/policy/epoch_manifest.json
grep -n 'trustedAdmissionWorkflowSha\|pathSetDigest' config/trusted_writer_set.json
grep -n 'uses: Archright/Axiom/.github/workflows/admission-check.yml@\|expectedSignerDigest' \
  .github/workflows/admission-gate-v2.yml

gh pr view 1169 --repo Archright/Axiom \
  --json headRefOid,mergedAt,mergeCommit,files
gh api 'repos/Archright/Axiom/commits/054fc024ad9b0377fcf318f88babffa6c1d880c4/check-runs?per_page=100' \
  --jq '.check_runs[] | select(.app.id==5795152) | {conclusion,summary:.output.summary}'
gh api 'repos/Archright/Axiom/commits/1760add8e9a0a92c3b9bad0e4e3e662f2a78d974/check-runs?per_page=100' \
  --jq '.check_runs[] | select(.app.id==5795152) | {conclusion,summary:.output.summary}'
gh api repos/Archright/Axiom/actions/runs/48490148396
```

## §11. Execution record (post-landing, 2026-12-10)

**Recorded:** 2026-12-10 after `M_B` landed. Values below are observed from
git and GitHub, not predictions.

### 11.1 Phase A (`M_A`)

- `B_new = a85001b90d2310dcc4e6b9ea1a04514bad4619d9`.
- PR #1177 head `e98cabc2f359fc9535621982d1f43ddb87f400fc`.
- App preflight refusal: check run `149063361011`
  (`axiom-admission-verifier`) reported `trust_surface=FAIL`, `touched=4`,
  `manifest_touched=3`,
  `reasons=mismatch:.github/workflows/admission-check.yml,mismatch:config/policy/epoch_manifest.json,tws_protected_field:trustedAdmissionWorkflowSha`,
  and `auto_admitted=false`. The same summary carried `conclusion=failure` from
  unrelated gateway jobs (see 11.3).
- MUST-T2a verbatim approval was recorded before the merge at
  `2026-12-10T20:42:34+09:00` in
  `C:/Users/wintr/AppData/Local/Temp/opencode/must_t2a_phase_a_1177.txt`.
- The queue was empty: GraphQL `mergeQueue(branch: main)` returned no entries,
  and no in-progress `merge_group` run existed.
- Rulesets: `27097366` pre-version `61895025`, temporary bypass version
  `62043834`, restore version `62044046`; `27525972` pre-version `61895027`,
  temporary bypass version `62043862`, restore version `62044063`. The temporary
  actor was `User 53123826` with `always`. Post-restore readback for both:
  `bypass_actors=[]`, `current_user_can_bypass=never`. Normalized SHA-256
  (excluding `version_id`/`updated_at`) was equal before and after:
  `27097366 = cda8d9617b471b9c0db7a5041fbd56e7a1e548bfc6b292122a3838c21ab08698`;
  `27525972 = 7845642f281b57b5adeb37508aca71dfaaca12ce828cefe92ed3c41287ace2bd`.
- Merge: `PUT /repos/Archright/Axiom/pulls/1177/merge` with explicit head
  `e98cabc2...`; `M_A = d691392dc87c0b74954f45671063cc9c673d04b0`, parents
  `caf128e302547db5692ee209a2b0caeb9d666649` + `e98cabc2...`, merged at
  `2026-12-10T11:45:14Z`.
- `M_A` four-way state: `blob(admission-check.yml)=a85001b9...`;
  `ciEpochId=N+22`; `productionExecutionPin=a85001b9...`;
  `trustedAdmissionWorkflowSha=a85001b9...`. `B0` is an ancestor.
- `M_A` diff vs `caf128e3...` was exactly these four files:
  `.github/workflows/admission-check.yml`,
  `config/policy/epoch_manifest.json`, `config/trusted_writer_set.json`, and
  `tests/ci/test_sl02_consumer_binding.nim`. Main push CI at `M_A`: 3/3
  workflow runs `success`.
- Phase A produced no `merge_group` run and is not an N+22 merge-group
  acceptance.

### 11.2 Phase B (`M_B`)

- PR #1178 head `702b73e587ce3a97caa7c596944f788a211cc645`; diff vs `M_A` was
  only `.github/workflows/admission-gate-v2.yml`, 3 insertions / 3 deletions.
- Caller pins at the PR head and at `M_B` are `M_A` (`d691392d...`) at lines
  `543`, `608`, and `781`.
- Local gates: `check-epoch-transaction` PASS; TWS verify PASS; YAML parse OK;
  `git diff --check` clean; `local-verify-static-ci` PASS 26/26.
- App PR-venue preflight: check run `149134310828`,
  `run=48541430532 attempt=1 conclusion=success`, `trust_surface=PASS`,
  `touched=1`, `manifest_touched=1`,
  `reasons=mismatch:.github/workflows/admission-gate-v2.yml`,
  `auto_admitted=true`, `reasons=none`, `ledger=not-required(preflight venue)`.
- Normal queue: PR node `PR_kwDOVrjQLc8AAAABVvVrsA` was enqueued with
  `expectedHeadOid=702b73e5...`; queue entry
  `MQE_lQDOVrjQLc8AAAABVvVrsM4ABZYozgTELXk` entered `QUEUED`.
- First N+22 merge-group acceptance: `G = M_B =
  1e18f0a8a44f3ba1a3c2847bdf5689e42bea6660`; `base=d691392d...`;
  `pr_head=702b73e5...`; workflow run `48542496979` succeeded. App merge-group
  check run `149137935988` reported `auto_admitted=true`,
  `trust_surface=PASS`, `manifest_ref=d691392d`, `touched=16`,
  `reasons=mismatch:.github/workflows/admission-gate-v2.yml`, `ledger=PASS`
  (1 entry bound to base/pr_head), and `reasons=none`.
- Required contexts on `G`: `admission-check` (App and Actions),
  `axiom-operational-slice`, `bsec-integrity`, `generation-acceptance`,
  `publication-integrity`, `readiness-verdict`, and
  `verify-trusted-writer-set` were all `completed/success`.
- `M_B` parents `d691392d...` + `702b73e5...`, merged
  `2026-12-10T12:14:49Z`; `origin/main = M_B`. Diff vs `M_A`: only the
  caller-pin workflow file.
- `M_B` four-way state: `blob(admission-check.yml)=a85001b9...`;
  `ciEpochId=N+22`; `productionExecutionPin=a85001b9...`;
  `trustedAdmissionWorkflowSha=a85001b9...`; caller pins = `M_A`; `B0` and
  `M_A` are ancestors. Main push CI at `M_B`: 3/3 workflow runs `success`.
- Post-Phase-B rulesets remained `bypass_actors=[]` and
  `current_user_can_bypass=never`; Phase B did not mutate rulesets.

### 11.3 External non-blocking observation

`.github/actions/setup-axiom-toolchain/action.yml:1309` pins
`elan_init_sha256=a620ff1641616222c8d37c54845492004bb84d6877cdbc944dd65c1aa685bf53`;
upstream currently serves
`4e745b036b1b79a11c88efd607032cf10bf81ed51eada7a8428078975cb26727`. This
failed the Phase A PR's `gateway / candidate-build-arm` job (run
`48520983653`, job `149064024217`) and is unrelated to #1168. Phase B's
gateway skipped `candidate-build-arm`, so Phase B did not depend on that pin.
The external hash mismatch remains a follow-up outside this issue; no Phase B
break-glass was used.