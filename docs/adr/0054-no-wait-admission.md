# ADR-0054: No-wait admission epoch — App-owned auto-admit with TWS producer pinning

## Status

**Accepted — 2026-12-09.** This ADR records and authorizes one transition. It
does not claim the transition has executed; execution evidence is separate.

**Authority.** `wintrover`, the repository's sole Architect, explicitly approved
this ADR and agent-performed App deployment in the 2026-12-09 operator session.
The `AGENTS.md` §0.3/§2.5 root wording is deferred to a separate human-root
change because `AGENTS.md` is FROZEN in the repository surface; this ADR and the
linked `docs/agents/` clarifications carry the epoch rule until that root edit
lands. No second reviewer, signature, or committee is claimed.

## Context

The legacy daily path required a per-PR Ed25519 approval comment for
trust-surface changes. The path is brittle and does not satisfy the operator's
requirement that ordinary repository, CI, gate, and config changes complete
without per-PR human intervention:

- The approval artifact is bound to a PR head. A force-push or queue rebuild
  invalidates it. PR #1131 was removed from the merge queue after a head change
  at 2026-12-09T05:07Z and landed by an explicit human break-glass merge at
  2026-12-09T05:22Z (`eab1dcbb5cb3d0e3f25e719d6c56ec25a0060031`), not by the
  no-wait path. PR #1131 is therefore **not** evidence for this ADR.
- The external App `axiom-admission-verifier` (App `5795152`) can already
  auto-admit a surface whose only reasons are `mismatch:` entries, but it still
  requests a signed approval comment and validates that artifact. The approval
  decision path is the bottleneck this epoch removes.
- The required `verify-trusted-writer-set` context is produced by
  `.github/workflows/trusted-writer-set.yml`. Its workflow, setup action, script,
  and gate are not among the App's 16 manifest paths. A PR that weakens the
  producer can therefore reach the required-check path without App rejection.
  This is a P0 trust-surface gap.
- The repository-side `trustSurface` list in `config/policy/merge_admission.json`
  (37 paths) and the local `TRUST_SURFACE_MODIFIED` manual lane are broader than
  the App's 16-path manifest. They are advisory/observation data, not the
  authoritative merge-admission verdict, and must not be presented as a second
  authority.
- GitHub is already the merge enforcement authority: ruleset `27097366`
  (`main`), required contexts, merge queue `MERGE/ALLGREEN` with max one entry,
  and `bypass_actors=[]`; ruleset `27525972` (`main-admission`) additionally
  requires `admission-check`. Repository settings use merge commits only and
  `delete_branch_on_merge=true`.

## Decision

### 1. One-time epoch cutover

The repository moves from the signed-approval daily epoch to the **no-wait
admission epoch** in one coherent transition. This is the only authorized
transition. It is not a license for in-place weakening of the authority surface.

### 2. Authority

For ordinary repository, CI, gate, and config changes:

1. GitHub ruleset and merge queue are the merge enforcement authority.
2. The App-owned `admission-check` is the admission predicate.
3. The App auto-admits only when every surface reason is `mismatch:` and no hard
   fail is present. The resulting check must still be `success` and all required
   contexts must pass before the queue can land the change.
4. The App verifies the `verify-trusted-writer-set` producer closure and
   check-run identity; the four pinned producer files are part of the admission
   surface.

### 3. Per-PR human approval removed from the daily path

A per-PR human signed approval comment is **not required** for ordinary
repository/CI/gate/config changes. Agents do not create approval comments and do
not wait for them. The approval comment validator is removed from the App
decision path in the same epoch.

The remaining human roots are:

- secrets, signing keys, and credential provisioning;
- GitHub organization/repository rulesets and their bypass actors;
- App deployment, App secrets, and App rollback;
- updating the four TWS producer pins, the producer closure path set, or this
  ADR's authority model;
- product-contract amendments.

These roots are not exemptions from verification; they are changes whose
authority is explicitly human.

### 4. Auto-admit predicate

The App may set `ok=true` and `auto_admitted=true` only when:

- at least one surface reason exists;
- every reason starts with `mismatch:`; and
- no hard-fail reason exists.

The App must set `approval_required=false` and must not call the signed-approval
validator. The following remain hard fails and can never auto-admit:
`base_missing`, `subject_missing`, `manifest_empty`, `manifest_invalid`,
`tree_truncated`, `tws_*`, `tws_closure_sha_not_bound`,
`touched_paths_incomplete`, and all execution/identity/error reasons.

A change confined to plain manifest paths — every listed path except
`config/trusted_writer_set.json` — produces only `mismatch:` surface reasons at
both venues and therefore auto-admits. The writer-set path is closure-checked;
its protected fields (`tws_protected_field`, `tws_closure_*`), the four producer
pins (`tws_pin_*`), and the `verify-trusted-writer-set` check-run identity
(`tws_check_*`) are hard fails.

### 5. TWS producer closure pins

The App pins these paths and byte-exact blob SHAs:

| Path | Blob SHA |
|---|---|
| `.github/workflows/trusted-writer-set.yml` | `e5099f829b6bff7a7a2c4b83aad5c4589c077c15` |
| `.github/actions/setup-axiom-toolchain/action.yml` | `4bcae077c41975cbc777045f76ffae271955c3f1` |
| `tools/ci/verify_trusted_writer_set.sh` | `dbe92fa27c9757ee4c83c915cae31717d046735e` |
| `tools/ci/trusted_writer_set_gate.nim` | `b1aafb50a3b9e02725cf61076938b26b6f673f67` |

The table above is the acceptance-time snapshot (2026-12-09), not the live App
pin table. The live authority is the deployed Worker's `TWS_PINS`. As of
2026-12-10 the App runs rev `2026-12-10.2-tws-rotate-49bd`; the setup-action pin
moved through `f927e6af39742ba64dbe1a1639c21b66683b3b22` and is now
`49bd76e8ba620eaf825fb676b63acb0b01f393d1` (merge of PR #1181 at
`524e2c60e924759c37d3f61fea57cce0d4c03da3`). The other three pins are unchanged.
The rotation and elan-installer procedures are in
`docs/agents/axiom_admission_verifier_ops.md` §8.

A producer-pin rotation is not itself a break-glass event: before the redeploy
the producer PR hard-fails `tws_pin_mismatch:<path>`; after the redeploy the
same PR produces only `mismatch:<path>` and lands through the normal merge queue
(executed #1181). This is distinct from a change to the writer-set protected
fields, which stays a hard fail and uses the audited break-glass/epoch lane.

The App additionally verifies the `verify-trusted-writer-set` check-run identity:
check name, App/Actions identity (`15368`), workflow path, `head_sha`, event
(`pull_request` or `merge_group`), completion, success, and a resolvable run/job
identity. Missing or mismatched producer evidence is a hard fail, never an
approval request. Rotating a pin is a human-root operation; until the App is
redeployed with the new pin, the changed producer path fails closed.

### 6. Repository-side advisory lane

`config/policy/merge_admission.json` and `src/cli/merge_cli.nim` may continue to
report local trust-surface observations, but they are not merge-admission
authority in this epoch. The local `TRUST_SURFACE_MODIFIED` lane must not be
used to demand a per-PR approval, and it must not deny a GitHub landing that the
App and ruleset admit. The 37-path local list is retired from admission authority
and may be reduced to an observation record or removed in the epoch cleanup.

### 7. Test PRs and main-state evidence

A closed, unmerged test PR is **not** evidence of main state. Main state is
observed only from merged PR facts (`mergedAt`, merge commit), the current `main`
commit, and `main`/`merge_group` check runs. Test PRs must be closed and their
head branches deleted (`gh pr close --delete-branch`, with explicit branch
deletion and a 404 verification if needed). Merged PR branches are deleted by the
repository's `delete_branch_on_merge=true` setting.

### 8. Rollback

Rollback restores the previous App version
`31c1acaa-ae16-4ff6-85c0-93900b0307a6` (tag `tws-approval-2026-12-09`) and its
approval-required behavior. Rollback cannot undo merges already admitted. The
rollback event, version IDs, health revision, and affected landings must be
recorded in `docs/evidence/`.

## Consequences

- The normal path no longer depends on per-PR comment signatures, force-push
  stability, or a human queue watcher.
- The App becomes a larger trust surface: mismatch-only auto-admit is a deliberate
  widening accepted by the Architect. Hard fails and TWS producer pinning bound
  it.
- App or producer-check unavailability is fail-closed: the queue times out or the
  App check fails; it never silently admits.
- Any legitimate TWS producer change requires an App pin update and redeploy. This
  is intentionally a human root, and it is operationally visible.
- GitHub remains the enforcement authority; `--admin`, direct `main` mutation, and
  ruleset bypass are not part of this ADR.

## What this does NOT authorize

- No `--admin` merge, no direct push to `main`, no ruleset bypass actor, and no
  break-glass as a daily path.
- No removal of hard fails to make a PR pass.
- No secret discovery, export, or logging.
- No use of a closed test PR as main-state evidence.
- No claim that the epoch has executed before the App deployment, TWS producer
  validation, test-PR cleanup, and first `merge_group` auto-admit evidence exist.

## References

- `AGENTS.md` §0.3, §2.5 (root wording deferred; the linked documents carry the
  epoch rule); `docs/agents/constitution_details.md`;
  `docs/agents/ci_epoch_cutover.md`.
- `docs/agents/axiom_admission_verifier_ops.md`;
  `docs/spec/trust_surface_dual_authority_quirks.md`;
  `docs/spec/merge_admission_controller.md`.
- `docs/adr/0041-free-authority-migration.md`;
  `docs/adr/0046-next-admission-epoch-s1-ancestry.md`.
- Cloudflare: <https://developers.cloudflare.com/workers/wrangler/commands/general/#auth-token>,
  <https://developers.cloudflare.com/workers/wrangler/system-environment-variables/>.
- GitHub: <https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue>,
  <https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-the-automatic-deletion-of-branches>,
- GitHub CLI: [gh pr close manual](https://cli.github.com/manual/gh_pr_close).

## Amendment 1 (2026-12-11) — bounded TWS producer transition lane

**Status**: Appended; the body above is not rewritten. This amendment records a
decision; it does not claim execution. Execution evidence is separate.

**Scope**: Amends §2 (authority), §4 (auto-admit predicate), §5 (TWS producer
pins), and §8 (rollback). §1, §3, §6, and §7 are unchanged.

**Authority**: `wintrover`, the repository's sole Architect, approved this
amendment and the associated App deployment/rollback in the 2026-12-11 operator
session recorded on issue #1183. App deployment, App rollback, and TWS pin
updates remain human-root decisions under §3. Execution may be delegated to an
agent only under a recorded point-in-time approval; evidence must name both the
approval and the executor.

**Decision binding**: issue #1183 and the plan recorded there. This amendment is
the policy; the X0/X1/Y/N/E observations are execution evidence and belong in
`docs/evidence/`, not in this ADR body.

### A1.1 One authority

GitHub ruleset/required checks/merge queue remain the merge enforcement
authority. The App-owned `admission-check` remains the admission predicate. The
deployed Worker's `TWS_PINS` and `TWS_PREVIOUS_PINS` are the only TWS producer pin
authority. No repository file, PR, comment, workflow, or local cache is a TWS pin
authority.

### A1.2 Terms

| Term | Definition |
|---|---|
| `C` | The deployed Worker's current `TWS_PINS`: one explicit blob SHA per TWS producer path. |
| `P` | The deployed Worker's `TWS_PREVIOUS_PINS`: the immediately prior blob SHA per explicitly enumerated TWS producer path. It is a pin set, not a deployment generation. |
| `W` | A declared absolute UTC window `[open, notAfter]`, set at deployment. Maximum 72 hours. `P` is accepted for main/base state only inside `W`. `W` never auto-extends. |
| `B_pr` | The compare merge base used for the PR subject (`diffBase` in the App), not a live re-read of the PR base. |
| `B_mg` | The merge-group base `G^1`; the App must use this base, never the queue ref suffix. |

For paths not rotated, `P` may equal `C`; the set remains explicit and path
scoped. No wildcard, glob, or inferred pin is permitted. An empty `P` and
`notAfter = 0` means the lane is disabled and only `C` is accepted.

### A1.3 Predicate

For a PR subject or merge-group subject `G`:

1. If the subject producer blob equals `C`, accept.
2. If the subject producer blob equals `B_pr` (PR) or `B_mg` (`merge_group`), the
   producer is unchanged relative to that base; accept as `unchanged_base`.
3. Otherwise fail with `tws_pin_mismatch:<path>`.

A changed subject is accepted only when it equals `C`. `P` is never accepted for
a changed subject; a producer rollback therefore requires a new human-root App
pin rotation.

For main/base state:

1. If the main/base producer blob equals `C`, accept.
2. If it equals `P` and `now <= W.notAfter`, accept as `main_previous`.
3. Otherwise fail with `tws_main_pin_mismatch:<path>`.

Missing or truncated trees, unreadable base/main state, an unreadable TWS
check-run, an expired or undeclared window, or an unknown pin are hard fails.
The `tws_*` class can never auto-admit. `unchanged_base` and `main_previous` are
audit detail, not surface reasons; they must not be used to weaken §4.

The unchanged-base rule is relief for a stale PR head only. It does not admit a
changed producer into `main`; merge-group evaluation remains authoritative. A
PR-head pass that would change `main` to a non-current producer still fails at
`merge_group` with `tws_pin_mismatch`.

### A1.4 Venues, evidence, and cleanup

The predicate applies to both `pull_request` and `merge_group`. The existing
`verify-trusted-writer-set` check-run identity rules remain unchanged. The App
must not accept a duplicate or non-App `admission-check` run as its evidence.

A rotation must record: App id, current and previous version IDs, health `rev`,
`C`, `P`, `W`, source hash, PR/base/head SHAs, `G` and `G^1`, run id/attempt,
check-run id, conclusion, reasons, ledger, required contexts, merge commit, and
UTC timestamps. A closed unmerged test PR is not main-state evidence.

Cleanup after the rotation: set `P` empty and `notAfter = 0`, redeploy the App,
verify `/health`, and verify that the previous pin now fails closed. The cleanup
deployment is recorded separately. Closing the window early is permitted only
after the producer PR and stale PR have landed; it is not automatic.

### A1.5 Rollback

Rollback restores the pre-lane App version and its single-pin behavior; it cannot
undo merges already admitted. Rollback does not extend `W`. A retry requires a
new approval, a new pre-state readback, and a new window. The rollback event,
version IDs, health revision, affected landings, and timestamps must be recorded
in `docs/evidence/`.

### A1.6 Non-goals

This amendment does not modify A19, ADR-0025, `trustedCheckerTreeClosure`,
`RotationAllowlistExtra`, the repository-side `TRUST_SURFACE_MODIFIED` lane, the
trust-surface manifest, the TWS writer-set protected fields, or any ruleset. It
does not create a repository-side pin allowlist, a mutable pin store, a per-PR
approval lane, a bypass actor, or a second rotation authority. It does not
authorize `--admin`, direct `main` pushes, force-pushes, break-glass, secret
discovery, or any change to `AGENTS.md` or the import-encapsulation gate.

**Approval record**: Approver `wintrover` (owner, sole `@Archright/architect`),
2026-12-11, basis: the operator instruction on issue #1183 granting full
authority for the required App deployment/rollback and the bounded transition
lane. Executor will be named in the evidence; agent execution is not recorded as
human keystrokes.
