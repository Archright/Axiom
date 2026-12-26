# CI epoch record: pinned Nim release archive and TWS producer pin rotation (2026-12-26)

Nature: per-rotation record for pull request 1594, following the rotation
procedure in `docs/agents/axiom_admission_verifier_ops.md` section 8. The
producer change replaces the `nim-lang.org` choosenim bootstrap inside the
setup action with the pinned official release archive, because `nim-lang.org`
has been unreachable from the runners (HTTP 000) since 2026-12-25 10:10Z.

## 1. Approval and executor

The human root (Architect, `wintrover`) gave a per-rotation point-in-time
approval in the working session on 2026-12-25/26 covering the CI hotfix,
the TWS producer pin rotation, the Worker transition deploy, the normal
merge-queue landing, and the post-merge cleanup deploy. The executor was a
delegated opencode agent, not the human root. No step in this record is
human keystrokes. The decision authority remains the human root under
ADR-0054.

## 2. Subject and producer change

- Predecessor: PR 1592 (merged 2026-12-25T16:14:32Z, merge commit
  `01337b984ea4218b0a4e8d2350740f7e7d700ab7`) replaced the select job
  choosenim bootstrap in `runner-pool-acceptance.yml` with the pinned
  release archive and rotated the gateway callee pin. That hotfix did not
  touch the setup action (TWS producer pin).
- Residual failure: the merge group for PR 1588 (`bc94ffe1d`) failed at
  `gateway / gateway-shard (3)` (ARM64 runner, `provision_scope: full`, no
  A-layer exact hit): the `Install Nim` step fell back to
  `https://nim-lang.org/download/nim-2.2.10-linux_arm64.tar.xz` and curl
  exited 22.
- S `a890c15dc00af65d5241d12b5e55206acdbe429e`: action body commit; parent
  action tree `6a8c1797ae210c20b29143294cb3313f6d3f251d` is unchanged from
  the base tree; candidate action blob
  `0f57475ef86423c7ff77c157556ce0def5804a39`.
- P `c7e434c091d4de6fbb6dceb5c777c5098648a016`: rotates the
  `ci-cache-publisher` `TOOLCHAIN_PIN` and both `setup-axiom-toolchain`
  `uses:` refs, and the `admission-gate-v2` closure-deriver pin, to S.
- `config/executor_authority.json`: E8 = `0f57475e...` same-diff
  registration. App `TWS_PINS` action entry rotates
  `0a9c8cc934011fe4d990fe2f8ccc9f6d3508e642` ->
  `0f57475ef86423c7ff77c157556ce0def5804a39`. The other three producer pins
  are unchanged: trusted-writer-set workflow
  `5ae68ed8450cf4f3450fd237c626c3d15e161458`, script
  `6c9ce40f37e45306878234913c15fc24f4187e83`, gate
  `937ce1f4103322de7bb45d556bbdbbe081b295bf`.

### Archive pins (exact official 2.2.10 binary)

- Release tag: `nim-lang/nightlies`
  `2026-04-24-version-2-2-bfeb3146d1638b39f69007a4ae5a23e23ae4e5ef`.
- x64: `nim-2.2.10-linux_x64.tar.xz`, sha256
  `0a3a38752e97e9d44aa479b3a7b37336dfe0176daf22ee5b5218ad0991ecd211`
  (`bin/nim` sha256 `d9550056...36cf`, equal to the repo
  `data/toolchain_lock.json` pin).
- arm64: `nim-2.2.10-linux_arm64.tar.xz`, sha256
  `cd86a6e2bcbf029c4870aa51df5c0169345dbf9959889112fd15d403c13ae33a`
  (equal to the previous action arm64 pin).
- The `latest-version-2-2` alias (2.2.16) is not used. The archive
  unpacks into the same `~/.choosenim/toolchains/nim-2.2.10` layout
  (`compiler/ast.nim` included) and the step creates the `~/.nimble/bin`
  `nim` and `nimble` shims the choosenim bootstrap used to provide.

## 3. Transition deploy

The executor backed up the Worker source and test
(`backups/index.js.before-pinned-nim-release-rotation-2026-12-26`,
`backups/run.mjs.before-pinned-nim-release-rotation-2026-12-26`), updated
`TWS_PINS` action entry, `TWS_PREVIOUS_PINS` (the four pre-rotation pins),
`TWS_TRANSITION_NOT_AFTER` (deploy + 24 hours) and the `rev` string, and
ran `node test/run.mjs` (all tests passed). Deploy used Wrangler on
2026-12-25T17:36Z and produced version
`c37bfcb8-3618-41ab-ad1f-a200841f67c2` (previous version
`f15011f9-50ca-4bac-a1d0-69e09f68a8a5`, rev
`2026-12-24.2-nim-scope-deps-1542-cleanup`).

`GET /health` returned `ok=true`, `app_id=5795152`, `mode=base-anchored`,
and `rev=2026-12-26.1-pinned-nim-release-rotation`.

## 4. Landing and window closure

PR 1594 landed through the native merge queue at 2026-12-25T18:15:37Z as the
merge commit `cd46ae1edaa5ac926a83cc03e1dd3320bab5f516` with parents
`881fa25f3cb8ebe2cdc1bf950dbf03cbe71b4945` and the pull request head
`651e4e621b7085f845f9effa49d898f739ed0ddf`. The pull request checks showed
32 pass and 0 fail with 18 skipping. The merge group on the queue commit ran
all six required workflows to success: admission-gate 51826358211, axiom-operational-slice
51826357858, bsec-integrity 51826357923, generation-acceptance 51826357839,
publication-integrity 51826357848, trusted-writer-set 51826357918.

The App check on the PR head was a PASS with automatic admission enabled: the
trust surface was PASS, auto admission was true, the previous main pin was
still accepted (tws_main_previous=1), the only reported reasons were the two
mismatch paths (action.yml and admission-gate-v2.yml), and after auto
admission the reason list was none. No manual approval, bypass, or
break-glass was used.

Post-merge main push runs on cd46ae1ed were axiom-operational-slice 51827699870,
trusted-writer-set 51827699892, and fresh-prove-observation 51827699630, all
success. The L4 landing observation for cd46ae1e reported artifact 17865685084,
verdict PASS, tier dual-verified, binary sha
244e6a4e48aafb22a1bfe912dc3f12c22502530c23d936700466f28db1728964, and
engineBuild 4e858f4ab0e3eacd6d641b2ead5cb0c89f9c9748185a368bc358d08b5027232f.
The verdict was OBSERVED_SUCCESS.

Window closure: the executor deployed cleanup version
e37e8149-7c34-4e0e-b7f8-4df9cc53cfd5 with TWS_PREVIOUS_PINS reset to an empty
map, TWS_TRANSITION_NOT_AFTER set back to zero, and the rev string
2026-12-26.2-pinned-nim-release-rotation-cleanup. The health endpoint returned
ok=true, app_id 5795152, mode base-anchored, and that new rev. The single-pin
state is restored: TWS_PINS holds the E8 action blob
0f57475ef86423c7ff77c157556ce0def5804a39 and the three unchanged producer
pins.
