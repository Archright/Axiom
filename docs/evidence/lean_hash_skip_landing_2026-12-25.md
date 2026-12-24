# Lean proof-hash skip removal landing and merge-group observation (2026-12-25)

Date: 2026-12-25 (UTC). Repository: Archright/Axiom. All run ids, job ids,
timestamps and durations below are read from the GitHub Actions runs and job
logs of this repository, not estimated.

## 1. Change landed

Pull request 1564 removed the partial proof-hash skip from Lean verification
and restored the full sandboxed `lake build` as the authority. It merged at
2026-12-24T17:32:35Z as merge commit
`c010588db7f212b44ab964a4f87969c684ad14aa`.

The commit chain inside the merge is `4e9825c75` (remove `computeProofsHash`,
`loadProofsHashCache`, `saveProofsHashCache` and `ProofsHashCachePath` so
`verifyWithSandbox()` always runs create-sandbox, `lake build`, destroy;
regenerate the type registry), `2b0549c88` (value-only closure reanchor for
`src/verification/lean_build_sandbox.nim`), `447408236` (evidence record and
superseded erratum), `059d0faf7` (ADR-0025 Amendment A40 registration of the
four rotation companions in `RotationAllowlistExtra`), `a0b3e2299`
(value-only closure reanchor for `src/cli/merge_cli.nim`) and `4229e00a3`
(evidence record of the A40 registration).

## 2. First merge-queue attempt (run 51625980589)

The first merge-queue attempt on candidate `dd070b0e7ab5b1ace9d9ee681500a7726c72ce41`
had admission-gate run `51625980589`, created at 2026-12-24T16:35:02Z and
completed failure at 16:42:11Z. Every gateway job and
`axiom-operational-slice` succeeded. The verdict stage rejected the candidate
with reason code `ROT_ALLOWLIST`: `closureChange` was true because the
trusted-closure member `src/verification/lean_build_sandbox.nim` changed, and
four of the eight changed paths were outside the rotation allowlist:
`docs/evidence/lean_verify_hash_skip_removal_2026-12-25.md`,
`docs/evidence/s2_protocol.md`, `tests/ci/test_lean_verify_no_hash_skip.nim`
and `tests/verification/test_lean_sandbox.nim` (`oldAnchorOk` and
`newAnchorOk` were both true, `allowlistOk` was false). The pull request left
the queue without merging.

Following the A33-A39 precedent, amendment A40 registered exactly those four
paths in `RotationAllowlistExtra` and added the A40 suite in
`tests/cli/test_merge_cli.nim` (the measured delta qualifies for ROTATION;
same-directory, exact-prefix and sibling neighbors still deny
`ROT_ALLOWLIST`; the registration is inert on NORMAL; a stale head pin still
denies `ROT_NEW_PIN` before trust-surface routing). The local run of that
suite passed 294 checks with 0 failures, `bin/reanchor_pin --ref HEAD`
reported `OK no-drift`, `bin/epoch_transaction_gate --diff origin/main HEAD`
returned exit 0 with the value-only reanchor note, and `bin/surface_guard` on
base policy v124 reported PASS with 0 violations for the 11 changed paths.

## 3. Second merge-queue attempt (run 51633130423)

The amended head `4229e00a3ea3249bc5ed99f97d3d2e894c6647a8` entered the queue
at 2026-12-24T17:19:11Z. Its admission-gate run `51633130423` was created at
17:19:29Z and completed success at 17:26:44Z on merge commit `c010588db`.
The verdict stage reported `TRUST_SURFACE_MODIFIED` for
`src/cli/merge_cli.nim`, which is the success-exit manual-merge route (the
same route pull request 1560 took for its closure-registration delta); the
admission-check job succeeded and the queue proceeded to merge.

Job wall times in admission-gate run `51633130423` were 216 s for
`candidate-build-arm`, 89 s for `gateway / gateway-shard (3)`, and 29 s to
52 s for the other seven nim-scope shards. In the `axiom-operational-slice`
merge-group run `51633130117` (17:19:29Z to 17:32:15Z) the job wall times
were 228 s for `axiom-operational-slice`, 260 s for `readiness-tests`, 162 s
for `static-gates` and 751 s for `func-first-oracle`. The
`axiom-operational-slice` job (`159597140000`) ran from 17:19:32Z to
17:23:20Z and succeeded. Its log contains two
`lean-verify: running sandbox verification of proofs/...` lines, each followed
by `[lean-verify] PASS`, in the two cycles of the PR-E2 `vkd recover`
assertion; there is no `Lean verify skipped` message anywhere in the log.
The kernel re-execution line reports `lean=re-executed`.

The `gateway / gateway-shard (3)` job (`159599675729`) ran with
`provision-scope: full` from 17:24:17Z to 17:25:46Z. Its
`[shard-scope-audit]` line reported `shard=3 required=full workflow=full
tests=2 OK`, and its JUnit artifact recorded
`productization_start_vertical_slice_feature_test` (LG-012, which runs
`bin/ax prove` against the restored Lean toolchain) passing with a 5.96 s
compile and 32.08 s run, and `command_policy_gate_feature_test` passing with
a 4.41 s compile and 0.02 s run.

## 4. Timing comparison

The `axiom-operational-slice` merge-group job took 314 s in the first
attempt's run `51625979692` (16:35:04Z to 16:40:18Z, success) and 228 s in
the second attempt's run `51633130117` (17:19:32Z to 17:23:20Z, success).
Both logs record `lean-verify: running sandbox verification of proofs/...`
followed by `[lean-verify] PASS`, with no `Lean verify skipped` message, so
the verification path was executed in both attempts. `gateway / gateway-shard (3)` (`provision-scope: full`) took 82 s in the
first attempt's run `51625980589` (16:39:50Z to 16:41:12Z) and 89 s in the
second; the first attempt's job log and the second attempt's JUnit artifact
both record two passing gateway tests for the shard.

## 5. Notes

The hash-cache audit that motivated the change is recorded in
`docs/evidence/per_shard_toolchain_scope_2026-12-24.md` section 4. The
non-full lane check and local timings are in
`docs/evidence/lean_verify_hash_skip_removal_2026-12-25.md`. No workflow,
policy or setup action file changed in this landing, so the trusted-writer
pins and the `ci-cache-publisher.yml` `TOOLCHAIN_PIN` are unchanged and no
Worker transition deploy or cleanup was needed. Closure membership is
unchanged at 878 members.
