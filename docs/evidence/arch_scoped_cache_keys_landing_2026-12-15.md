# Arch-scoped cache keys landing record (2026-12-15)

Nature: per-rotation production acceptance record for pull request 1291, which
binds the runner architecture into every A-layer cache key scope. This record
follows step 5 of the rotation procedure in
`docs/agents/axiom_admission_verifier_ops.md` section 8 and the transition lane
in section 8.1. It names the approval, the executor, both App check-runs, the
merge-group run, and the merge commit.

## 1. Approval and executor

The human root authorized this step of the merge-to-main plan on 2026-12-15 in
the working session, including the Worker rotation and deploy. The approval is
point-in-time and covers this rotation only.

The executor was a delegated agent executor (opencode), not the human root. No
step in this record is human keystrokes. The decision authority remains the
human root under ADR-0054.

## 2. Subject

Pull request 1291, branch `ci/arch-scoped-cache-keys-2026-12-15`, head
`eb88b9e147f9f40c0a5b3c5e73e43ea357aac2eb`, base
`ec3ffeb736f4aa613066caed0df8141d27f3e491`. The defect, the narrowed rule, the
freeze, and the local verification are in
`ci_epoch_record_arch_scoped_cache_keys_2026-12-15.md`.

The action body commit is `c73be35b01041528e0e0882a4bc4b89377466472` and its
action blob is `72523a3a4ae8b1ab6644c9927306fb98d86501af`. The four pins rotate
to that commit: `ci-cache-publisher` `TOOLCHAIN_PIN` plus both `uses:` refs, and
the `admission-gate-v2` closure-deriver pin.

This is the bounded same-PR rotation that the gate gained in pull request 1288
and that had not been exercised in production until now. The gate accepted it in
`verify-trusted-writer-set` on the first push, which is the first production
observation of the bounded rotation branch.

## 3. Pre-rotation red (expected, not bypassed)

App check-run `152694621098` on head `1127aaa4` completed `failure` at
2026-12-15T16:22:54Z for run `49587276207` attempt 1, with
`trust_surface=FAIL`, `auto_admitted=false`, and exactly three reasons:
`tws_pin_mismatch:.github/actions/setup-axiom-toolchain/action.yml`,
`mismatch:.github/actions/setup-axiom-toolchain/action.yml`, and
`mismatch:.github/workflows/admission-gate-v2.yml`. The first is the hard TWS
pin fail; the other two are trust-surface manifest mismatches for the two
changed manifest paths. The PR was not approved, bypassed, or reclassified in
that state.

## 4. Rotation deploy

The executor updated the action-body entry of `TWS_PINS` in the out-of-repo
Worker source to `72523a3a4ae8b1ab6644c9927306fb98d86501af` and bumped `rev` to
`2026-12-15.3-arch-scoped-cache-keys-1291`. The Worker test suite passed with 45
checks before and after the edit. The deploy produced version
`69c1c685-91dd-4a93-9f0b-139728c7a9df`; `GET /health` returned `ok=true`, the
new `rev`, `app_id=5795152`, and `mode=base-anchored`.

## 5. Transition lane

Under the same approval the executor armed the bounded transition lane in the
same deploy: `TWS_PREVIOUS_PINS` was set to the four pre-rotation pins (workflow
`5ae68ed8`, action `49bd76e8`, script `6c9ce40f`, gate `937ce1f4`) and
`TWS_TRANSITION_NOT_AFTER` to `1797611418`, which is 2026-12-18T16:30:18Z,
exactly 72 hours after the deploy. Only the action entry differs between the two
pin maps, so the window can excuse the old action body on `main` and nothing
else.

The App deployment does not create a new pull-request event. Per section 8.1
step 5, the executor pushed a docs-only commit `eb88b9e14` to the same branch --
no producer blob and no trust-surface path -- so a fresh `pull_request` run
evaluated the same action body.

Re-evaluation completed `success` in check-run `152706068244` at
2026-12-15T16:36:35Z with `trust_surface=PASS`, `tws_main_previous=1`, and
`auto_admitted=true`. This is the first production exercise of the
mismatch-only auto-admission branch: the reasons are exactly two
`mismatch:` codes with no `tws_` hard fail, the PR head carries the new action
body, and `main` still carries the old one inside the window. All seven required
contexts were green on that head.

## 6. Landing

The PR entered the merge queue at 2026-12-15T16:43Z. Pull request 1289 was ahead
in the queue and landed first as `e9a47d0bd1c3f3ebef1c998af6709ae650711855`, so
the queue rebuilt a fresh merge group on the newer main. The group commit
`2bea33ddbfcb6025fea3d3066afe4ad7066ad151` has parents `e9a47d0b` and
`eb88b9e14`. Its `admission-gate` merge-group run `49592300754` completed
`success` (check-run `152712720622`, `auto_admitted=true`, `ledger=PASS` with one
entry bound to the base and the PR head), together with the other six required
contexts. The PR merged at 2026-12-15T16:57:39Z with that merge commit. No
break-glass, no `--admin`, and no manual merge were used.

## 7. Window closure

After the merge, `origin/main` carries the new action blob
`72523a3a4ae8b1ab6644c9927306fb98d86501af` and the revised publisher
(`cceff535`) and admission-gate (`d0bf012a`) workflows. The unchanged workflow
`5ae68ed8`, script `6c9ce40f`, and gate `937ce1f4` blobs are identical to their
pins.

The executor closed the window: `TWS_PREVIOUS_PINS` back to an empty map,
`TWS_TRANSITION_NOT_AFTER` to zero, `rev` to
`2026-12-15.4-arch-scoped-cache-keys-1291-cleanup`. The Worker test suite passed.
The deploy produced version `64bed730-b780-429b-8334-3aac7c17edff`; `GET
/health` returned `ok=true`, the cleanup `rev`, `app_id=5795152`, and
`mode=base-anchored`.

Main and the pin set are now in single-pin steady state, so the unchanged-base
rule alone applies and the previous main pin is no longer accepted.

## 8. What does not change

The required context count stays at seven. The ruleset, the required context
names, the workflow paths, the `ciEpochId` `N+24`, and the production execution
pin `5bd930f0a36c460f4aea683142acc2e281089b88` are unchanged. The trust-surface
manifest and `config/trusted_writer_set.json` are unchanged. The other three
App pins (workflow, script, gate) are unchanged.

## 9. Scope boundary

This record claims only that the A-layer key binds the runner architecture in
every scope, that the B generation follows the A generation, that an unknown
arch fails closed, and that the change landed through the normal merge queue
with the pin rotation executed, observed, and closed.

It does not claim a measured wall-clock or cache-hit improvement. The arm path
no longer restores an x64 payload and no longer pays for a discarded restore,
which is a removal of work, but the size of that removal on the critical path is
a separate measurement with its own evidence. It also does not claim the
remaining steps of the merge-to-main latency plan.
