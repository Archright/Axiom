# ADR-0055: N+22 ancestry epoch -- Phase A break-glass epoch transaction and Phase B normal-queue caller-pin activation

## Status

**Accepted -- 2026-12-10.** This ADR records and authorizes one epoch transition and
its two-phase execution shape. It does not claim the transition has executed;
execution evidence is separate.

**Authority.** `wintrover`, the repository's sole Architect (`@Archright/architect`,
sole member), directed the N+22 Phase 0 authority record and the Phase A/B shape in
the 2026-12-10 operator session. No signature, second reviewer, or committee is
claimed. This status does not by itself authorize the Phase A merge: Phase A
requires a separate point-in-time per-PR approval recorded verbatim before the
command under MUST-T2a (`docs/agents/rules_workflow.md:129-130`). Phase B is a
normal merge-queue landing under ADR-0054's no-wait epoch and does not use
MUST-T2a.

**Relation to prior decisions.**

- ADR-0046 (`docs/adr/0046-next-admission-epoch-s1-ancestry.md`) selected option 1
  for the S1 ancestry contract and was accepted on 2026-11-23. It was
  **accepted-but-unexecuted**: its tracking table remains unexecuted, #333 remains
  closed and unmerged, and current main still carries the old ancestry path.
  ADR-0046 targeted N+11 -> N+12 from `5b14bbfc`; it is not an N+22 decision and
  does not authorize this transition.
- The N+21 ratification (`docs/evidence/710_n21_ratification_2026-12-08.md` §5)
  explicitly deferred N+22: "N+22 is not executed, authorized, or scheduled by this
  record." N+22 requires its own ADR and evidence. This is that ADR.
- ADR-0054 (`docs/adr/0054-no-wait-admission.md`) is the operative admission
  epoch: the App auto-admits only when every surface reason is `mismatch:` and no
  hard fail exists; `tws_*` reasons remain hard fails (§4).

## Context

Issue #1168 requires the S1 ancestry three-state contract (`RESOLVED` /
`UNRELATED` / `UNKNOWN`) with one deterministic consumer path, replacing the
current 8x64 deepening loop and its `CANDIDATE_MERGE_BASE_UNRESOLVED` state. The
current workflow still contains that loop on two consumer paths
(`.github/workflows/admission-check.yml:2537-2558`, `:3370-3391`).

Three facts make this a new epoch decision rather than a continuation of any
earlier one:

1. **The binding epoch is N+21, not N+12.** Current main is
   `1760add8e9a0a92c3b9bad0e4e3e662f2a78d974`, `ciEpochId` is `N+21`,
   `productionExecutionPin` and `trustedAdmissionWorkflowSha` are both
   `7844139201f847ba8e2a339adbb75024bfef7d63`, and the two Admission callers pin
   commit `19aaf84c066c199fa5c80578954296cafd3f57c5`
   (`.github/workflows/admission-gate-v2.yml:543`, `:781`, with
   `expectedSignerDigest` at `:608`).
2. **ADR-0046 was never executed.** It did not move any pin, did not land #333,
   and did not create a merge-group acceptance. Its decision and tracking table
   are historical inputs, not an executed epoch.
3. **PR #333 is reference only.** Its branch and App verdict belong to a different
   base (`1c935b3f`); rebasing or reusing it would carry a certified state that no
   longer exists. The payload must be re-derived at the current base.

The N+21 epoch is intact: the four state records (workflow blob, manifest pin,
writer-set pin, and main tree) agree. There is nothing to repair in N+21; the
decision is about the next generation.

## Query

Which epoch transition makes the S1 ancestry contract executable at current main,
and how can it land without pretending that a verifier change can be admitted by
the verifier it changes?

## Facts

Measured 2026-12-10 at `B0 = origin/main` (the merge of PR #1169). Full commands
and observations are recorded in
`docs/evidence/n22_ancestry_epoch_phase_a_b_2026-12-10.md`.

### 2.1 Current four-way state (N+21)

The N+21 four-way state is measured directly at `origin/main`. The epoch id is
`N+21` (`config/policy/epoch_manifest.json:2`). The production execution pin is
`7844139201f847ba8e2a339adbb75024bfef7d63`
(`config/policy/epoch_manifest.json:30`). The trusted admission workflow SHA is
the same value (`config/trusted_writer_set.json:41`). The blob of
`admission-check.yml` at `origin/main` is also the same value; the command
`git rev-parse origin/main:.github/workflows/admission-check.yml` prints it. The
two Admission caller pins are `19aaf84c066c199fa5c80578954296cafd3f57c5`
(`.github/workflows/admission-gate-v2.yml:543` and `:781`), and the signer digest
is the same commit (`:608`).

The commit pin and the blob are different objects by construction:
`blob(19aaf84c:...admission-check.yml) = 784413920...`, while the `uses:` ref is
the commit `19aaf84c...`. A procedure that writes the blob into `uses:` is wrong,
and a procedure that compares the commit to the blob directly is wrong.

### 2.2 No pull-request venue can admit the epoch transaction

`config/policy/trust_surface_manifest.json:3` defines the execution surface that
the App checks by Git blob between a merge-group commit `G` and its base `B_mg`
(and, at the PR venue, over touched listed paths against the merge base). The
executed predicate is not "any listed-path change is refused": every listed path
except `config/trusted_writer_set.json` is a plain path whose difference yields
only `mismatch:<path>`, which ADR-0054 §4 auto-admits and which lands through the
normal merge queue. The writer-set path is closure-checked; its protected fields
(`tws_protected_field`, `tws_closure_*`), the four producer pins (`tws_pin_*`),
and the `verify-trusted-writer-set` identity (`tws_check_*`) are hard fails. The
earlier "any listed path requires break-glass and epoch rotation" purpose prose
was reconciled to this predicate under #1184.

Phase A necessarily moves three listed paths:
`.github/workflows/admission-check.yml` (`:9`),
`config/policy/epoch_manifest.json` (`:16`), and
`config/trusted_writer_set.json` (`:20`). Under ADR-0054 §4, mismatch-only reasons
auto-admit, but a `tws_*` reason is a hard fail. The measured #333 payload shows
the load-bearing hard-fail class for this transaction:

```text
trust_surface=FAIL -- venue=pull_request manifest_ref=1c935b3 touched=4 manifest_touched=3
reasons=mismatch:.github/workflows/admission-check.yml,
        mismatch:config/policy/epoch_manifest.json,
        tws_protected_field:trustedAdmissionWorkflowSha
```

The epoch transaction therefore **will** be rejected by the App at the PR venue.
That is the independence invariant working, not a defect to route around. The
exact refusal payload is recorded at execution; this ADR predicts only the reason
class, not a success.

### 2.3 #1169 is the normal-queue precedent for Phase B

PR #1169 (head `054fc024ad9b0377fcf318f88babffa6c1d880c4`) merged at
`2026-12-10T06:52:01Z` as `1760add8e9a0a92c3b9bad0e4e3e662f2a78d974` through the
normal merge queue, not the audited break-glass lane. The PR changed exactly one
file, `.github/workflows/admission-gate-v2.yml`, with 3 insertions and 3 deletions
(the two caller pins and `expectedSignerDigest`). The App auto-admitted it:

- PR venue: `trust_surface=PASS`, `manifest_touched=1`,
  `reasons=mismatch:.github/workflows/admission-gate-v2.yml`, `auto_admitted=true`.
- `merge_group` venue on `G=1760add8`: `auto_admitted=true`,
  `reasons=mismatch:.github/workflows/admission-gate-v2.yml`, `ledger=PASS`.

The PR body predicted break-glass and a ruleset snapshot/restore. That prediction
is **stale** and is not evidence of what happened; the landing was the normal
queue. #1169 is precedent only for the mismatch-only, normal-queue shape of a
caller-pin change. It is not a verdict for N+22 and must not be cited as one.

### 2.4 #333 is closed and its verdict is base-bound

#333 (head `e35af1fb6531a733b19c63ba9b14e286480e541e`) is closed unmerged. Its
payload was built on base `1c935b3f84a7c1f2be83f1091d1078be42865305`; its App
verdict certifies that base, not current main. The old repair commit
`4ba63b28` (the S1 Phase A content) is also outside main. Neither the branch nor
the verdict is reused: Phase A re-derives the contract at `B_new`, and the App
verdict at `e35af1fb` is void for this transition.

### 2.5 The #333 reference shape, for scope only

The reference payload touched four files: `.github/workflows/admission-check.yml`
(+207/-98 in the measured diff), `config/policy/epoch_manifest.json` (1 line),
`config/trusted_writer_set.json` (1 line), and
`tests/ci/test_sl02_consumer_binding.nim` (+261). That shape is an input to
planning, not a patch to apply. Phase A's concrete diff is whatever the
re-derivation at `B_new` produces.

## Decision

### 4.1 N+22 is the next admission epoch

The next epoch is **N+22**. It is a new epoch decision, not implied by N+21 and
not authorized by the N+21 ratification. It is produced by one coherent
transaction that moves all four state values together:

- `ciEpochId`: `N+21` -> `N+22`;
- `blob(.github/workflows/admission-check.yml)` at the epoch merge commit: the new
  re-derived blob;
- `productionExecutionPin`: that same new blob;
- `trustedAdmissionWorkflowSha`: that same new blob.

No other epoch state value is part of this transaction. A commit that moves three
of the four is the failure mode this shape exists to prevent.

### 4.2 Phase A -- epoch transaction, audited break-glass (`M_A`)

Phase A lands the re-derived S1 contract and the four-value epoch transaction in
one audited break-glass merge. It is mandatory, not conditional:

1. **Rederive at `B_new`.** Create a new branch from the then-current
   `origin/main` (`B_new`; `B0` must be an ancestor). Re-derive the ancestry
   contract and the regression coverage at `B_new`. Do not rebase #333, do not
   copy its diff, and do not reuse its verdict.
2. **Payload.** The re-derived S1 three-state contract in
   `.github/workflows/admission-check.yml`; the `ciEpochId`, `productionExecutionPin`,
   and `trustedAdmissionWorkflowSha` transaction; regression coverage for the
   three states. If the re-derived content requires a slice-catalog or gate
   change, stop and amend the decision first; this ADR does not authorize it.
3. **Expected App refusal.** The App will reject the PR-head transaction because
   the writer-set protected field `trustedAdmissionWorkflowSha` changes (hard-fail
   class `tws_protected_field` / `tws_*`), with mismatch reasons for the touched
   trust-surface paths. This is the expected, recorded outcome; it is not a pass.
4. **Lane.** The audited break-glass lane: drain the merge queue; snapshot both
   landing rulesets (`27097366`, `27525972`); add the temporary bypass actor to
   both; perform one native merge with an explicit head match; restore both
   rulesets immediately; read back `bypass_actors=[]` and `enforcement=active`.
5. **Approval.** Record the architect's point-in-time, per-PR MUST-T2a approval
   verbatim (approval text, date, PR, approved head) before the merge command.
   Blanket or standing approval is void. A retroactive approval cannot repair a
   missed pre-command record.
6. **No merge_group for Phase A.** A direct break-glass merge does not create a
   merge-group run. Phase A produces no App acceptance and makes no acceptance
   claim. The merge is a trust-state change, not acceptance evidence.

### 4.3 Phase B -- caller-pin activation, normal queue (`M_B`)

Phase B makes the new verifier the executed verifier:

1. **Payload.** Change only `.github/workflows/admission-gate-v2.yml`: the two
   `uses:` caller pins and `expectedSignerDigest` move from `19aaf84c...` to
   `M_A`. No other file changes.
2. **Lane.** Land through the normal merge queue. No break-glass, no `--admin`,
   no MUST-T2a manual merge. This is exactly the #1169 shape: the only changed
   trust-surface path is `admission-gate-v2.yml`, which produces a mismatch-only
   surface reason, not a hard fail.
3. **Acceptance.** The merge-group commit `G` is the first real N+22 acceptance.
   The queue builds `G` on `B_mg = M_A`; the caller pins in `G` execute the new
   verifier from `M_A`; the App compares `G` with `B_mg` and sees the epoch,
   writer-set, and admission-workflow blobs unchanged at `M_A`. The remaining
   mismatch is `mismatch:.github/workflows/admission-gate-v2.yml`, which ADR-0054
   auto-admits. The App check must still be `success`, and all required contexts
   must pass before the queue is allowed to land `M_B`.
4. **No fallback.** If the App hard-fails Phase B, or the queue does not land it,
   stop and diagnose. Do not use the break-glass lane for Phase B.

### 4.4 Symbols

| Symbol | Definition |
|---|---|
| **B0** | The frozen Phase-0 observation baseline: `1760add8e9a0a92c3b9bad0e4e3e662f2a78d974`. B0 is an anchor for the facts in this ADR; it is not a promise that Phase A starts there. |
| **B_new** | The then-current `origin/main` from which Phase A is re-derived at execution time. `B0` must be an ancestor of `B_new`; all pre-state values are read at `B_new`, never from this record or from #333. |
| **M_A** | The Phase A audited break-glass merge commit. Its tree carries the re-derived S1 contract and the N+22 epoch transaction. |
| **G** | The merge-group commit that GitHub's merge queue builds for the Phase B PR. `B_mg = G^1` (the queue's `base_sha`); when no other landing intervenes, `B_mg = M_A`. |
| **M_B** | The Phase B normal-queue merge commit. `M_B` is the first landing whose `merge_group` check is produced by the N+22 verifier and accepted by the App. |

### 4.5 Authority, state, and failure semantics

- **Authority is layered.** The Architect owns the epoch decision, the ruleset
  bypass window, and the Phase A point-in-time approval. GitHub owns merge
  admission: ruleset `27097366` (`main`), ruleset `27525972` (`main-admission`),
  the required contexts, and the merge queue. The App owns the admission
  predicate. This ADR does not merge those layers.
- **State is four-way.** Declaring N+22 is not the same as executing it. At `M_A`
  the epoch state is declared and the workflow, manifest, and writer-set values
  are coherent, but the caller pins still execute the N+21 verifier. The epoch
  becomes the executed verifier at `M_B`. No claim of "N+22 is live" is made
  until the Phase B `merge_group` acceptance exists.
- **Failure is fail-closed.** A partial Phase A transaction must not land. A
  Phase A App refusal is expected and recorded, not reclassified. A Phase A
  break-glass failure restores the rulesets and stops. A Phase B hard fail or
  queue failure stops the transition; it is not repaired with break-glass. If
  main moves between `M_A` and `M_B`, the transaction is still coherent only while
  the three trust-surface blobs remain those of `M_A`; if a later landing changes
  them or starts N+23, stop and re-derive.

### 4.6 B0 freeze and anchor-based rederivation

B0 is frozen for measurement: `origin/main` at the start of Phase 0, with
`ciEpochId=N+21`, `productionExecutionPin=trustedAdmissionWorkflowSha=784413920...`,
and caller pins `19aaf84c...`. At Phase A start:

- require `git merge-base --is-ancestor B0 B_new` to succeed;
- read `ciEpochId`, `productionExecutionPin`, `trustedAdmissionWorkflowSha`, and
  `blob(B_new:.github/workflows/admission-check.yml)` from `B_new`;
- proceed only if the pre-state is still N+21 / `784413920...`.

If the pre-state has moved, another epoch or trust-surface change landed; N+22
must be re-decided, not forced onto a stale anchor. The payload is re-derived
from `B_new`; it is never a rebase or a fast-forward of #333.

### 4.7 Rollback and restore ordering

1. **Restore before diagnosis.** In the Phase A break-glass window, restore both
   rulesets immediately after the merge call returns, whether it succeeded or
   failed. Verify `bypass_actors=[]` and `enforcement=active` before any
   post-merge check or rollback work. Never leave a bypass actor active while
   diagnosing.
2. **Phase A abort.** If the merge call fails, restore, stop, and record. A retry
   needs a new queue-empty check, a new pre-snapshot, and a new point-in-time
   approval; the previous window is closed.
3. **M_A rollback.** A rollback of the epoch transaction is itself a trust-surface
   change. First confirm the rulesets are restored, then revert the workflow
   content and the three epoch values together in a new audited break-glass merge
   with a new MUST-T2a approval. Do not reuse the Phase A approval or window.
4. **M_B rollback.** A Phase B rollback changes only the caller pins and can use
   the normal queue (the same mismatch-only shape). If the fix requires the epoch
   values or the workflow content, it is a new break-glass transaction, not a
   Phase B edit.

### 4.8 Evidence requirements

Phase 0 (this record) supplies the decision, the B0 facts, and the plan. Phase A
and Phase B each require append-only execution evidence:

- **Phase A:** PR number and head; MUST-T2a approval text/date recorded before the
  command; queue-empty proof; both ruleset pre-snapshots with normalized sha256;
  the merge command with `--match-head-commit`; the App refusal verbatim; merge
  commit `M_A`; immediate restore and readback; four-way state check at `M_A`;
  main push CI result. No merge_group claim.
- **Phase B:** PR number and head; the three-line pin diff to `M_A`; App PR-venue
  result; the `merge_group` run id for `G`; the App check-run summary
  (`auto_admitted`, mismatch-only reasons, ledger result); all required contexts;
  merge commit `M_B`; four-way state check at `M_B`; the first-acceptance
  statement.
- **Both:** UTC timestamps, raw API/check-run payloads where available, and a
  clear separation between predicted and observed. A failed or refused step is
  recorded as such; it is never rewritten into a success.

## Consequences

- The N+22 epoch is a two-commit transition by design: `M_A` makes the state
  coherent; `M_B` makes the new verifier the executed one. Neither alone is
  acceptance.
- Phase A consumes one audited break-glass window and one point-in-time approval.
  Phase B consumes only the normal queue, matching the #1169 precedent.
- The #333 payload is not reused. The regression risk of re-deriving is accepted
  and bounded by the re-derived test coverage at `B_new`.
- The App's refusal of Phase A remains on the record. The App's acceptance of
  Phase B is bounded by the evidence actually observed at `G`.
- Issue #1168 remains open until Phase B acceptance evidence exists.

## Non-goals

This ADR does not authorize, and Phase A/B must not perform:

- any change to the App's or Worker's `TWS_PINS` (the four pinned producer files:
  `trusted-writer-set.yml`, `setup-axiom-toolchain/action.yml`,
  `verify_trusted_writer_set.sh`, `trusted_writer_set_gate.nim`);
- any change to the trust-surface path set (`config/policy/trust_surface_manifest.json`
  paths, currently 16 paths at `:7-:22`) or to `pathSetDigest`;
- any change to gate runners, gate manifests, `src/gate/**`, or `AGENTS.md`;
- any change to the required-check set, ruleset rules, or `bypass_actors` beyond
  the temporary Phase A window;
- App deployment, App rollback, or App schema changes;
- a rebase, reuse, or verdict reuse of #333;
- a claim that no ruleset rotation or TWS rotation is needed (Phase A requires
  both);
- a claim that Phase A or Phase B has passed before the recorded observation;
- an N+23 decision, an issue closure, or a product-contract amendment.

## References

- Issue #1168 -- S1 ancestry three-state contract and `CANDIDATE_MERGE_BASE_UNRESOLVED`.
- ADR-0046 -- accepted-but-unexecuted option 1; the reference tracking table.
- ADR-0054 -- no-wait admission epoch; mismatch-only auto-admit; `tws_*` hard fails.
- `docs/evidence/710_n21_ratification_2026-12-08.md` §5 -- N+22 is deferred.
- `docs/evidence/n22_ancestry_epoch_phase_a_b_2026-12-10.md` -- B0 facts, #1169
  observations, symbols, and the Phase A/B evidence plan.
- `docs/evidence/ancestry_rotation_gate_2026-11-22.md` -- #333 refusal, measurement,
  and the documented break-glass shape.
- `docs/evidence/breakglass_trust_surface_landing_2026-11-19.md`,
  `..._2026-11-20.md`, `..._2026-12-08_1132.md` -- break-glass precedents.
- `docs/agents/rules_workflow.md:129-130` -- MUST-T2a and the 2026-12-04 amendment.
- `docs/agents/ci_epoch_cutover.md` -- freeze / record / atomic binding / acceptance /
  rollback protocol.
- `docs/spec/merge_authority_integrity.md` §5 -- drain -> pre-snapshot -> change ->
  snapshot -> resume; M2 and M7.
- GitHub Docs, "Events that trigger workflows -- `merge_group`":
  <https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#merge_group>
  (via Context7 `/websites/github_en_actions`). The merge queue triggers
  `merge_group`; required checks must be produced for the merge group, so the
  queue runs required checks against `merge_group`.
- GitHub Docs, "REST API endpoints for rules -- Update a repository ruleset":
  <https://docs.github.com/en/rest/repos/rules#update-a-repository-ruleset>
  (via Context7 `/websites/github_en_rest`). `PUT
  /repos/{owner}/{repo}/rulesets/{ruleset_id}` is the ruleset mutation used by the
  audited break-glass lane.