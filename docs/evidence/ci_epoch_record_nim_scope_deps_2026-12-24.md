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

The transition deploy does not create a `pull_request` event by itself. Per
section 8.1 step 5, the executor pushed docs-only commits to the same PR branch
(no producer blob and no trust-surface path). The first docs-only head
`9432c960484f658a00d522bf03c6ed5be0757ff9` triggered run `51521246188`: its App
trust-surface judgment was already `PASS` with `auto_admitted=true`,
`tws_main_previous=1`, and only the three `mismatch:` reasons, but the
underlying Actions workflow failed at `gateway/ci-bootstrap`'s
synthetic-merge-parent check because `main` had advanced (#1540, #1541) while
the PR base was stale; the App therefore recorded `conclusion=failure` and did
not admit that run. The executor merged `origin/main`
(`fcdb115bf25cffb2f1136ba6ad79c0cac76105bb`) into the PR branch. The resulting
head `3c9b20bc954ddb29fd3f2c39bd02b6839bd5ec94` produced run `51526407974` and
App check-run `159242099967` completed `success` at 2026-12-24T06:30:00Z:
`trust_surface=PASS`, `auto_admitted=true`, `tws_main_previous=1`, reasons = the
three `mismatch:` paths only (`mismatch:.github/actions/setup-axiom-toolchain/action.yml`,
`mismatch:.github/workflows/admission-gate-v2.yml`,
`mismatch:.github/workflows/runner-pool-acceptance.yml`), `reasons=none` after
auto-admission. All six required contexts were green and the PR became clean.

## 6. Landing and window closure

PR 1542 entered the merge queue at 2026-12-24T06:40:46Z (position 2 behind PR
1543). After PR 1543 landed, the queue built merge group G
`ecb61c39ea58ddcd6e76579cc2e59e608568c140` (base
`288d213b9964560e838d4abcc2f3e3be7c105394`, PR head
`3c9b20bc954ddb29fd3f2c39bd02b6839bd5ec94`) at 06:44:08Z; queue wait to MG
created 202s.

- `admission-gate` run `51529250102` completed success (updated 06:49:52Z);
  App merge-group check-run `159251361164` completed success at 06:49:57Z with
  `trust_surface=PASS`, `auto_admitted=true`, `tws_main_previous=1`, reasons =
  the three `mismatch:` paths only, `ledger=PASS` (one entry bound to
  `(base, pr_head)`), `reasons=none`. All six required contexts on G were
  success. `closure-deriver` (32s) and `gateway-identity-gate` (20s) both
  restored an exact-hit on x64 key
  `axiom-a-nim-Linux-X64-nim2.2.10-8497f84b2b8334c4-f3590395c77ccf34-82f073afd6b7ce3c9f1afd7f005b7eb98971fe67`
  under the new action body; `Nim-scope verification stamp`, `a-complete`, and
  `A-layer save authority` semantics were observed (the save step was skipped
  because the restore was an exact hit). `candidate-build-arm`,
  `gateway-shard`, and `ci-bootstrap` were skipped for this
  workflow/config/tests/docs-only delta, so the arm64 cold-save observation is
  deferred to the next source-changing merge group (recorded as a follow-up
  observation, not claimed here).
- `axiom-operational-slice` run `51529249792` completed success:
  `func-first-oracle` 636s `scope_mode=full-fallback` with
  `fallback_reason=global-config-or-gate-change:.github/actions/setup-axiom-toolchain/action.yml`
  (`claimed changed files: 8`, tree digest
  `bd387f46360ae4429eecde9cd06f96222d842c86381dbec2b39771ccfa70294c`,
  `selftest_rc=0 oracle_rc=0`), `readiness-verdict` success at 06:55:18Z.
  Other MG runs success: `bsec-integrity` `51529249790`, `generation-acceptance`
  `51529249725`, `publication-integrity` `51529249684`, `trusted-writer-set`
  `51529249738`.
- Merged at 2026-12-24T06:55:45Z with merge commit
  `ecb61c39ea58ddcd6e76579cc2e59e608568c140`; MG wall to merge 697s. No
  break-glass, no `--admin`, and no manual merge were used.

Window closure: at 2026-12-24T06:56:19Z (version created 06:56:18.657Z) the
executor deployed cleanup version
`a6b6a696-40f0-4448-981e-288cd916b697` (previous transition version
`9e4880d7-f7c2-4d97-9cdc-5cbf2626aa69`), setting `TWS_PREVIOUS_PINS` back to an
empty map, `TWS_TRANSITION_NOT_AFTER = 0`, and `rev =
2026-12-24.2-nim-scope-deps-1542-cleanup`, with `index.js` sha256
`e3051e5466ebc5cb4a8736ad7e0622e008e6174650fec00f291888ae18b770d2`. The Worker
`npm test` suite passed. `GET /health` returned `ok=true`, `app_id=5795152`,
`mode=base-anchored`, `rev=2026-12-24.2-nim-scope-deps-1542-cleanup`.

## 7. What does not change

A readback of the repository ruleset 27097366 confirmed that enforcement is
active and the list of bypass actors is empty. The same ruleset requires six
contexts: `admission-check`, `bsec-integrity`, `generation-acceptance`,
`publication-integrity`, `readiness-verdict`, and
`verify-trusted-writer-set`. The merge queue uses native merge commits with the
all-green grouping strategy, builds one entry at a time, and merges one entry
at a time. The following trust records are unchanged:
`config/trusted_writer_set.json`, the trust-surface manifest, the other three
TWS producer pins, and the `ciEpochId`. Main now carries the new action blob
`0a9c8cc934011fe4d990fe2f8ccc9f6d3508e642`, the rotated cache-publisher and
admission-gate pins that name S `22ef4398b...`, and the E7 executor entry.
