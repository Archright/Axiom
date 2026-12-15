# TWS bounded rotation landing record (2026-12-15)

Nature: per-rotation production acceptance record for pull request 1288, the
bounded same-PR toolchain pin rotation. This record follows step 5 of the
rotation procedure in `docs/agents/axiom_admission_verifier_ops.md` section 8
and the transition lane in section 8.1. It names the approval, the executor,
both App check-run summaries, the merge-group run, and the merge commit.

## 1. Approval and executor

The human root authorized the Worker `TWS_PINS` rotation and the deploy on
2026-12-15 in the working session, with the recorded answer: "I authorize it;
execute as delegated executor". The approval is point-in-time and covers this
rotation only.

The executor was a delegated agent executor (opencode), not the human root.
No step in this record is human keystrokes. The decision authority remains the
human root under ADR-0054.

## 2. Subject

Pull request 1288, branch `ci/tws-bounded-rotation-2026-12-15`, head
`6300296b06d3de6b3726ee0a6101d6541a5342c2`, base
`42bcb0fb10d728f96382659733dc8a33b0261dd7`. The change and its freeze record
are in `ci_epoch_record_tws_bounded_rotation_2026-12-15.md`.

The two rotated App pins are the workflow blob
`5ae68ed8450cf4f3450fd237c626c3d15e161458` and the script blob
`6c9ce40f37e45306878234913c15fc24f4187e83`. The action body
`49bd76e8ba620eaf825fb676b63acb0b01f393d1` and the Nim gate
`937ce1f4103322de7bb45d556bbdbbe081b295bf` are unchanged.

## 3. Pre-rotation red (expected, not bypassed)

App check-run `152578864230` on the PR head completed `failure` at
2026-12-15T13:52:05Z for run `49554939368` attempt 1, with
`trust_surface=FAIL` and exactly two reasons:
`tws_pin_mismatch:.github/workflows/trusted-writer-set.yml` and
`tws_pin_mismatch:tools/ci/verify_trusted_writer_set.sh`. The PR was not
approved, bypassed, or reclassified in that state.

## 4. Rotation deploy

The executor updated `TWS_PINS` in the out-of-repo Worker source to the two new
blobs and bumped `rev` to `2026-12-15.1-tws-bounded-rotation-1288`. The Worker
test suite passed before and after the edit. The first deploy produced version
`2c749949-f83a-4df3-9f4a-691e1a18de94`; `GET /health` returned `ok=true`, the
new `rev`, `app_id=5795152`, and `mode=base-anchored`.

Re-evaluation of the PR head (run attempt 2, completed 2026-12-15T14:16:56Z)
then failed with `tws_main_pin_mismatch` on both paths, because the App is
base-anchored and `main` still carried the old blobs. This is the documented
transition condition, not a new defect.

## 5. Transition lane

Under the same approval the executor armed the bounded transition lane:
`TWS_PREVIOUS_PINS` was set to the four pre-rotation pins and
`TWS_TRANSITION_NOT_AFTER` to `1797603523`, which is 2026-12-18T14:18:43Z, a
72-hour window. The second deploy produced version
`c9c8666b-c590-4c55-b574-cdaa51da50c8`; `GET /health` returned `ok=true` with
the same `rev`, `app_id=5795152`, and `mode=base-anchored`.

Re-evaluation (run attempt 3) completed `success` at
2026-12-15T14:24:10Z with `trust_surface=PASS`, `tws_main_previous=2`, and
`reasons=none`. `auto_admitted=false` is correct here: the PR touches no
trust-surface manifest path, so the mismatch-only auto-admission branch does
not apply and the pass is the ordinary no-reason pass.

## 6. Landing

The PR entered the merge queue at 2026-12-15T14:26:13Z. The queue built merge
group commit `e45fa4f385a57efd799a6d52b5155f43602384e9`, whose `admission-gate`
merge-group run `49562858674` completed `success`, together with the other six
required contexts. The PR merged at 2026-12-15T14:36:32Z with that merge commit.
No break-glass, no `--admin`, and no manual merge were used.

## 7. Window closure

After the merge, `origin/main` carried the new workflow and script blobs, and
the unchanged action and gate blobs. The executor closed the window: set
`TWS_PREVIOUS_PINS` to an empty map, `TWS_TRANSITION_NOT_AFTER` to zero, and
bumped `rev` to `2026-12-15.2-tws-bounded-rotation-cleanup-1288`. The Worker
test suite passed. The deploy produced version
`8bb88635-c9b3-4c3f-bb86-14b7286dbd1d`; `GET /health` returned `ok=true`, the
cleanup `rev`, `app_id=5795152`, and `mode=base-anchored`.

The rollback basis remains the frozen script and workflow blobs named in the
freeze record. A rollback restores exactly those bytes and the pre-rotation
pin set.

## 8. What does not change

The required context count stays at seven. The ruleset, the required context
names, the workflow paths, the `ciEpochId` `N+24`, and the production execution
pin `5bd930f0a36c460f4aea683142acc2e281089b88` are unchanged. The trust-surface
manifest and `config/trusted_writer_set.json` are unchanged.

## 9. Scope boundary

This record claims only that the guard fix landed through the normal merge
queue and that the two-member App pin rotation was executed, observed, and
closed. It does not claim the architecture-scoped cache key change. The gate's
bounded rotation branch, which bounds an action-body delta to one commit, is
still unexercised in production and will be exercised by that follow-up.
