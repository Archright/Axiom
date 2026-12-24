# CI epoch record: nim-scope deferred deps ordering and TWS producer pin rotation (2026-12-24)

Nature: per-rotation record for pull request 1542, following the rotation
procedure in `docs/agents/axiom_admission_verifier_ops.md` section 8. The
producer change makes `provision-scope: 'nim'` materialize the locked Nimble
closure (`nimble install -y --depsOnly`) before the nim verification stamp when
`skip-nimble-install` is `'true'`, and re-applies nim scope to
`candidate-build-arm` and `gateway-identity-gate`.

## 1. Approval and executor

The human root (Architect, `wintrover`) gave a per-rotation, point-in-time
approval in the working session on 2026-12-24 covering the TWS producer pin
rotation, the Worker transition deploy, the normal merge-queue landing, and the
post-merge cleanup deploy. The executor was a delegated opencode agent, not the
human root. No step in this record is human keystrokes. The decision authority
remains the human root under ADR-0054.

## 2. Subject and producer change

- PR 1542, branch `fix/ci-nim-scope-ordering`, base
  `2d431020aa9345e4338f18c7bfbab18cbab04c60` (freeze tag
  `ci-frozen-2026-12-24-nim-scope-deps-pre`).
- S `22ef4398b833e45862366ffa489d55b67e030ed6`: action body commit, parent
  action tree `65f22c10b294e65f9f797af373439205a30b12bc` (== base), candidate
  action blob `0a9c8cc934011fe4d990fe2f8ccc9f6d3508e642`.
- P `aae3ee2f9e55518e13a50f799e5f88c9c2b39355`: rotates `ci-cache-publisher`
  `TOOLCHAIN_PIN` plus both `setup-axiom-toolchain` `uses:` refs and the
  `admission-gate-v2` closure-deriver pin to S; rotates `gateway.uses`
  `runner-pool-acceptance.yml` pin `f0886ff26...` to S (callee blob
  `9c2a60cf646708a37289e5c4b110a2b50e8b048c`).
- `config/executor_authority.json`: E7 = `0a9c8cc9...` same-diff registration.
- App `TWS_PINS` action entry rotates `72523a3a4ae8b1ab6644c9927306fb98d86501af`
  -> `0a9c8cc934011fe4d990fe2f8ccc9f6d3508e642`. The other three producer pins
  are unchanged: trusted-writer-set workflow
  `5ae68ed8450cf4f3450fd237c626c3d15e161458`, script
  `6c9ce40f37e45306878234913c15fc24f4187e83`, gate
  `937ce1f4103322de7bb45d556bbdbbe081b295bf`.

## 3. Pre-rotation red (expected, not bypassed)

App check-run `159211250624` (App `5795152`) on head
`aae3ee2f9e55518e13a50f799e5f88c9c2b39355` completed `failure` at
2026-12-24T05:26:38Z for run `51516894342` attempt 1: `trust_surface=FAIL`,
`auto_admitted=false`, reasons
`tws_pin_mismatch:.github/actions/setup-axiom-toolchain/action.yml`,
`mismatch:.github/actions/setup-axiom-toolchain/action.yml`,
`mismatch:.github/workflows/admission-gate-v2.yml`,
`mismatch:.github/workflows/runner-pool-acceptance.yml`. The PR was not
approved, bypassed, or reclassified in that state.

## 4. Transition deploy

The executor updated the out-of-repo Worker source
(`~/.config/axiom-verifier-app/worker/index.js`) and
`test/run.mjs` on 2026-12-24T05:49:45Z:
`index.js` sha256 `f801db28afc88b87d2ebf134039016711bc3d6f1f39b2722bad391a07cc9ecd7`
-> `94408887d1bee7c2cbd8c564a73e874df5764f5b52d49f45c51da79ab9cc5da8`;
`test/run.mjs` sha256
`499b164e3a020880fe9a770baf2edf096f5ad20120c7758c68e0e2a39933f3ce`
-> `cc5df91b5e5c08034eb2c1d5da63397e48dd65faa00d0a4039f22c3477ecbf5f`.
`npm test` passed all checks before and after the edit.

The deploy used Wrangler 4.173.1 and produced version
`9e4880d7-f7c2-4d97-9cdc-5cbf2626aa69` (previous version
`64bed730-b780-429b-8334-3aac7c17edff`). Transition state in that version:

- `TWS_PINS` action entry = `0a9c8cc934011fe4d990fe2f8ccc9f6d3508e642`.
- `TWS_PREVIOUS_PINS` = the four pre-rotation pins (workflow `5ae68ed8...`,
  action `72523a3a...`, script `6c9ce40f...`, gate `937ce1f4...`); only the
  action entry differs from `TWS_PINS`.
- `TWS_TRANSITION_NOT_AFTER = 1798177785` (2026-12-25T05:49:45Z, 24 hours
  after the deploy, inside the 72-hour bound).
- `rev = 2026-12-24.1-nim-scope-deps-1542`.

`GET /health` returned `ok=true`, `app_id=5795152`, `mode=base-anchored`,
`rev=2026-12-24.1-nim-scope-deps-1542`.

## 5. Fresh-head re-evaluation

This docs-only commit adds no producer blob and touches no trust-surface path.
Per section 8.1 step 5 it is pushed to the same PR branch so a fresh
`pull_request` event evaluates the same candidate producer under the rotated
App generation. The expected App result is `auto_admitted=true` with only
`mismatch:` reasons (`tws_main_previous=1` while main still carries the old
action body).

## 6. Landing and window closure

To be recorded in the follow-up evidence update after the merge-group run and
the post-merge cleanup deploy (`TWS_PREVIOUS_PINS` back to empty,
`TWS_TRANSITION_NOT_AFTER = 0`, rev bump).
