# E: bounded TWS transition lane acceptance evidence (issue #1183)

Status: final acceptance evidence. This is the docs-only E PR. Its merge SHA is recorded in issue #1183 after the merge and is intentionally not self-referenced here.

## Authority and scope

- Issue: <https://github.com/Archright/Axiom/issues/1183>
- Approval: issue comment `7611690517` (human architect, 2026-12-11).
- Policy: `docs/adr/0054-no-wait-admission.md` Amendment 1.
- Procedure: `docs/agents/axiom_admission_verifier_ops.md` §8.1–8.3.
- Scope: `X0` policy, `X1` producer, `Y` stale-base observation, `N` unapproved negative control, production App cleanup, and this final evidence record.
- No `--admin`, force-push, ruleset bypass, or merge-queue bypass was used. X0/X1/Y were admitted through the normal merge queue.

## Transition semantics

- Current producer set: `C=TWS_PINS`.
- Previous producer set: `P=TWS_PREVIOUS_PINS`.
- Window: `W=[open,notAfter]`, at most 72 hours; the initial lane window was 24 hours.
- A producer subject may be `C`, or may be unchanged from `diffBase` (stale-base relief).
- A changed producer subject may only become `C`; it may not become `P`.
- Main/base may be `C`, or may be `P` only while `W` is active.
- PR rejection codes are `tws_pin_mismatch` and `tws_main_pin_mismatch`.
- Transition detail is audit-only; it does not grant admission.
- Cleanup removes `P` and disables `W`; the unchanged-base relief remains intentionally in place.

## Lane deployment

- App lane version: `8f1bccf1-7ad9-4d1c-8f51-b0789ef637f0`.
- App lane rev: `2026-12-11.2-tws-transition-1183`.
- App lane source SHA-256: `5ebb64943d55861c15122473cb2c9a878c3ce5c2c37a96ccfe213d0537e14923`.
- App tests: 44 PASS, including six transition cases.
- Window: open `2026-12-11T06:31:56Z`; notAfter `2026-12-12T06:31:56Z`; epoch `1797057116`.
- Lane current pins `C`: workflow `cf66728cf4d9d7f48069695921b58f52d4eeb2db`; action `49bd76e8ba620eaf825fb676b63acb0b01f393d1`; script `7ec8e9daf5eeb2f645cc0ce8c4493b8a7f9ddd48`; gate `937ce1f4103322de7bb45d556bbdbbe081b295bf`.
- Lane previous pins `P`: workflow `cf66728cf4d9d7f48069695921b58f52d4eeb2db`; action `49bd76e8ba620eaf825fb676b63acb0b01f393d1`; script `7ec8e9daf5eeb2f645cc0ce8c4493b8a7f9ddd48`; gate `b1aafb50a3b9e02725cf61076938b26b6f673f67`.

## X0: policy admission

- PR: <https://github.com/Archright/Axiom/pull/1192>
- Base: `320d6f62df6416d24578acee4438505ba224375f`
- Head: `25d443b885318d6b49a25fbf6313c6e8f9f8ee21`
- Merge G: `993a3372bfc0213ef9d8e7be30d02592fc2c6e82`
- Merged at: `2026-12-11T06:24:44Z`
- The first publication/nlid attempt classified the bare CLI URL as `spa`; the line was changed to `- GitHub CLI: [gh pr close manual](https://cli.github.com/manual/gh_pr_close).` and the fresh head passed publication-integrity.
- Merge-group `admission-check`: id `149786360492`, success, run `48726863810`; `manifest_ref=320d6f6`, `touched=16`, `reasons=none`; ledger PASS; `auto_admitted=false`.

## X1: producer rotation through the lane

- PR: <https://github.com/Archright/Axiom/pull/1193>
- Base: `993a3372bfc0213ef9d8e7be30d02592fc2c6e82`
- Final head: `01a77473d092417eef641088097edcbe2ecdd28e`
- Merge G: `8a1b4112255506cf03909d6d3bc12c6f30ac03ae`
- Merged at: `2026-12-11T06:48:05Z`
- Producer path: `tools/ci/trusted_writer_set_gate.nim`
- New blob: `937ce1f4103322de7bb45d556bbdbbe081b295bf`
- Pre-lane App `admission-check` failure: id `149791374889`, run `48728365431`, reason `tws_pin_mismatch:tools/ci/trusted_writer_set_gate.nim`.
- Pre-lane TWS: id `149791368532`, success, run `48728365150`.
- Intermediate evidence: `docs/evidence/1183_x1_transition_prelane.md`.
- Post-lane PR-head App success: id `149794608608`, run `48729353640`; `tws_main_previous=1`, `reasons=none`.
- Merge-group App success: id `149797911066`, run `48730362848`; `manifest_ref=993a337`, `tws_main_previous=1`, `reasons=none`; ledger PASS; `auto_admitted=false`.
- G parents verified: `993a3372bfc0213ef9d8e7be30d02592fc2c6e82` and `01a77473d092417eef641088097edcbe2ecdd28e`.
- Issue record: comment `7612415378`.

## Y: stale-base observation

- PR: <https://github.com/Archright/Axiom/pull/1194>
- Branch base: `04096492fa3a5db17706657dcf4ad71cf80949b8` (pre-lane main)
- Final head: `ddbbf99e7063b345bcee4242baa5798ca3c6b010`
- PR base reported by GitHub: `993a3372bfc0213ef9d8e7be30d02592fc2c6e82`
- Merge G: `9dddba1525217da2fb33a1ef05b369f2927640c4`
- Merged at: `2026-12-11T07:00:29Z`
- Subject TWS pins: workflow `e5099f829b6bff7a7a2c4b83aad5c4589c077c15`; action `49bd76e8ba620eaf825fb676b63acb0b01f393d1`; script `dbe92fa27c9757ee4c83c915cae31717d046735e`; gate `b1aafb50a3b9e02725cf61076938b26b6f673f67`.
- Post-lane PR-head App success: id `149796840483`, run `48730028579`; `tws_unchanged_base=3`, `manifest_ref=8a1b411`, `reasons=none`.
- Merge-group App success: id `149803295889`, run `48731993988`; `manifest_ref=8a1b411`, `touched=16`, `reasons=none`; ledger PASS; `auto_admitted=false`.
- G parents verified: `8a1b4112255506cf03909d6d3bc12c6f30ac03ae` and `ddbbf99e7063b345bcee4242baa5798ca3c6b010`.
- The PR's reported `merge_commit_sha` `152f59881dd8badc579b1a0f764a8587922e5c5c` was a stale PR test-merge commit with parent `993a3372...`; it is not the queue G and is not acceptance evidence.
- Intermediate evidence: `docs/evidence/1183_y_stale_base.md`.
- Issue record: comment `7612665010`.

## N: unapproved negative control

- PR: <https://github.com/Archright/Axiom/pull/1195>
- Base: `9dddba1525217da2fb33a1ef05b369f2927640c4`
- Head: `5ae0ddd9aaaedc2181921fa38dadc9493d070476`
- Gate blob: `36acd076518f937f98658010fdafea5aa98f59a1`, neither current nor previous.
- `verify-trusted-writer-set`: id `149807759920`, success.
- App `admission-check`: id `149807767518`, failure, run `48733362708`; `trust_surface=FAIL`, reason `tws_pin_mismatch:tools/ci/trusted_writer_set_gate.nim`; `auto_admitted=false`.
- The PR was never queued or merged. Closed unmerged at `2026-12-11T07:10:48Z`; remote branch deleted.

## C: post-cleanup previous-pin rejection probe

- PR: <https://github.com/Archright/Axiom/pull/1196>
- Base: `9dddba1525217da2fb33a1ef05b369f2927640c4`
- Head: `6ebf37d29c7618611b620b7ffdc6fdbd4a86bd32`
- Gate blob: `b1aafb50a3b9e02725cf61076938b26b6f673f67`, the former previous pin.
- `verify-trusted-writer-set`: id `149811924152`, success.
- App `admission-check`: id `149811930663`, failure, run `48734626038`; `trust_surface=FAIL`, reason `tws_pin_mismatch:tools/ci/trusted_writer_set_gate.nim`; `auto_admitted=false`.
- The PR was never queued or merged. Closed unmerged at `2026-12-11T07:18:15Z`; remote branch deleted.
- This proves previous-pin admission no longer grants access after cleanup. It is not a stale-base PR, so the unchanged-base relief is not involved.

## Production cleanup

- Cleanup App version: `a4b339b3-a3ad-48b0-969a-b12658a972da`.
- Cleanup rev: `2026-12-11.3-tws-transition-cleanup-1183`.
- Cleanup source SHA-256: `d524f245bcd659cde7dd61f8d34d230ca9323b7157a6c01182aff61b8a969f81`.
- Cleanup changed `TWS_PREVIOUS_PINS` to an empty map and `TWS_TRANSITION_NOT_AFTER` to `0`.
- Tests after cleanup: 44 PASS.
- Health observed after deploy: `{"ok":true,"check":"admission-check","workflow":".github/workflows/admission-gate-v2.yml","mode":"base-anchored","rev":"2026-12-11.3-tws-transition-cleanup-1183","app_id":"5795152"}`.
- Current pins remain the lane current set `C`; only the previous set and window are disabled.
- Rollback target for cleanup is the lane version `8f1bccf1-7ad9-4d1c-8f51-b0789ef637f0`.

## Canonical main, queue, and ruleset observations

- Canonical main after X0/X1/Y: `9dddba1525217da2fb33a1ef05b369f2927640c4`.
- X0 G parents: base `320d6f62df6416d24578acee4438505ba224375f` + head `25d443b885318d6b49a25fbf6313c6e8f9f8ee21`.
- X1 G parents: `993a3372bfc0213ef9d8e7be30d02592fc2c6e82` + `01a77473d092417eef641088097edcbe2ecdd28e`.
- Y G parents: `8a1b4112255506cf03909d6d3bc12c6f30ac03ae` + `ddbbf99e7063b345bcee4242baa5798ca3c6b010`.
- Ruleset `27097366`: active on the default branch; deletion and non-fast-forward blocked; pull-request rule enabled; required contexts are `admission-check` (App `5795152`), `bsec-integrity`, `generation-acceptance`, `axiom-operational-slice`, `publication-integrity`, `readiness-verdict`, and `verify-trusted-writer-set` (App `15368`); merge queue is `ALLGREEN`, `max_entries_to_build=1`, `max_entries_to_merge=1`, merge method `MERGE`; `bypass_actors=[]`.
- `admission-check` App id is `5795152`; TWS and the other required contexts use App `15368`.

## Acceptance checklist

- X0 policy merged through the queue: PASS.
- X1 changed producer (`C`) admitted through the lane as merge-group G: PASS.
- X1 stale main (`P`) observed while the window was active: PASS (`tws_main_previous=1`).
- Y stale-base subject accepted as `unchanged_base`: PASS (`tws_unchanged_base=3`).
- N unknown producer rejected at PR preflight: PASS.
- Cleanup deployed with `P` empty and window disabled: PASS.
- C former-previous producer rejected after cleanup: PASS.
- Tests after cleanup: PASS (44/44).
- Canonical main and queue/ruleset state observed: PASS.
- No `X/Y/N/C` PR remains open after this evidence PR is merged; N and C were closed unmerged, and X0/X1/Y were merged.
- Final E PR is docs-only; its merge SHA is recorded in issue #1183 after merge.
- This evidence does not claim coverage for the separate A19 residual or the follow-up trust/admission clusters.