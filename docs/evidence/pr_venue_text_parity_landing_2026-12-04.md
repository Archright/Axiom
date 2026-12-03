# PR-venue text-gate parity landing evidence (2026-12-04)

This document records the end-to-end landing of the `publication-integrity`
PR-venue text-gate parity change (PR #995), the repair of the concurrent
N+14 landing defects (PR #1000), and the acceptance proof (PR #997). It is a
point-in-time record. GitHub timestamps are UTC. The local observation date
is 2026-12-04.

## 1. Result

- PR #995 added `nlid` and `script-scan` to the PR preflight dimensions while
  leaving the landing venue canonical. It landed as merge commit
  `57c0d8e21115b5b352df9fa7ee3c3ea27e2a9685`.
- PR #1000 repaired the stale N+14 rotation pins and the core-purity baseline.
  It landed as merge commit
  `339c5f45bf43f89cdd34cf351ba6457a147b890c`.
- PR #997 proved the acceptance behavior on a repaired main. The deliberate
  non-ASCII revision failed the required `publication-integrity` preflight and
  produced zero `merge_group` entries. The ASCII fix passed the PR preflight,
  produced exactly one `merge_group` entry with seven green workflows, merged
  through the normal queue as
  `40bc86b932a85c6e8495c1beeace239402d8a046`, and its post-merge main run
  passed.
- Main advanced after #997 through the unrelated PR #1001
  (`80bb11023d1484959fb3050bfe94b9304eb462fb`). #997 is an ancestor of that
  commit.

## 2. Authority and delegation

### 2.1 #995

The architect delegation is GitHub comment id `7385033221` by `wintrover`,
created `2026-12-03T16:33:10Z`, on PR #995. The verbatim text was copied to
the pre-command local record
`C:/Users/wintr/AppData/Local/Temp/opencode/pr995_premerge_evidence.md`
before the privileged command ran.
The first attempt, `gh pr merge 995 --admin --merge`, failed with the
merge-queue message quoted in section 4. The audited temporary-bypass lane
described in section 5.1 then merged head
`8184000b3caab0c4ed5edee611b9f5137d809548` as a native MERGE.

### 2.2 #1000

The architect approved PR #1000 in the 2026-12-04 session. The repository text
gate rejects literal non-ASCII prose, so this ASCII-only record gives the
English translation below. The verbatim Korean messages are preserved in the
pre-command local record
`C:/Users/wintr/AppData/Local/Temp/opencode/pr1000_premerge_evidence.md` and
in the session transcript.

English translation: "I am the architect. I approve." and "Make option 2 a
general policy." The approval was given in response to the request that named
PR #1000 and head `c8814f5d5f18bebd917d54a0ac0839807336e4b8`, and it was
recorded before the merge command. The PR-naming form of MUST-T2a condition
(1) was waived for this landing. Section 9 records the general amendment that
makes this waiver a standing policy for point-in-time approvals.

### 2.3 Executor record

The merge commands were executed by the agent under the explicit per-PR
delegation and approval from `wintrover`. The `gh auth` session was
`wintrover` (admin). Actor attribution remains `wintrover`; this record does
not claim that the human typed the command.

## 3. #994 supersession and the repair trigger

PR #994 merged at `2026-12-03T16:28:01Z` as
`89d6777bb4630997f4c3bf8c141824a6b978e244` with parents
`e269e443a246f883d28d76823484a2d1b5521e28` and
`622108af2b6c99c2f0062370bee0806b987e4c81`. It rotated the epoch to N+14,
production execution pin
`de92f61c6f3a7d76d1b715ab81cb3821ba301c8f`, and retired the registry
toolchain.

#994 left two landing defects:

1. Stale rotation pins in `src/gate/topology_spec.nim` (pinned
   `1c27b9a69614697326beb52888ff4c4cd8ffd083`, actual
   `9377544cfdde239313b534e279be0513ed024fc1`) and
   `src/generated/gate_registry.nim` (pinned
   `cc19b768259a984b4bb589744583bce68f6c55f5`, actual
   `6ab80b27f820505b135d6adb5e1b7f6697e331ac`).
2. Unapproved `cast(noSideEffect)` at `src/core/trusted/env_types.nim:157`,
   `:163`, and `:170`, with `data/core_purity_baseline.json` not updated.
   PR #998's merge-group run `47156940601`, job `144435521111`, failed with
   `observed 3, anchored 0`.

Because #994 was not part of this workstream, #995's epoch record had been
written against the pre-#994 base `e269e443a` and N+13. The actual #995 base
was the live main at merge time, `89d6777b` (#994). The post-landing amendment
to `docs/evidence/ci_epoch_record_pr_venue_text_parity_2026-12-04.md`
corrects the record.

## 4. #995 landing

- Head: `8184000b3caab0c4ed5edee611b9f5137d809548`.
- Merge commit: `57c0d8e21115b5b352df9fa7ee3c3ea27e2a9685`.
- Merged at: `2026-12-03T16:35:22Z`.
- Parents: `89d6777bb4630997f4c3bf8c141824a6b978e244` and
  `8184000b3caab0c4ed5edee611b9f5137d809548`.
- PR checks before merge: `publication-integrity` green with `nlid`,
  `script-scan`, and `secret-scan`; `static-gates` green.

`gh pr merge 995 --admin --merge` failed with:

```text
2 of 6 required status checks are failing. Changes must be made through the merge queue
```

The audited temporary-bypass procedure was then used. Section 5.1 records it.

Post-merge main runs for `57c0d8e2` all succeeded:

- Run `47152381978` was the Push on main workflow on the dynamic event, and it
  succeeded.
- Run `47152385589` was the trusted-writer-set workflow on the push event, and
  it succeeded.
- Run `47152385449` was the fresh-prove-observation workflow on the push
  event, and it succeeded.
- Run `47152385526` was the axiom-operational-slice workflow on the push
  event, and it succeeded with static-gates, readiness-payload, and
  readiness-verdict.

## 5. Ruleset bypass records

### 5.1 #995

At the 16:37 snapshot, ruleset `27097366` (`main`) had no bypass actors
(`current_user_can_bypass: never`), because #994's runbook Phase 4 removed
the standing bypass. Ruleset `27525972` (`main-admission`) had one User actor
`53123826` with mode `pull_request`.

Snapshot hashes:

| Ruleset | Original body SHA256 | Temporary body SHA256 |
|---|---|---|
| `27097366` | `AABF9FCBEB05865B254B04295522D675F29EE778AC24F5F9431D4EED8EBE8779` | `7E2F95DE644A4ECAFFC2F78EFAEDB48BDDFD914EDB6DD9818B72FC1E5ED17490` |
| `27525972` | `4FF8910256408D239C2444EAB6F238EE532FBD52FA3088AF1D909B6806FD3C4E` | `8DFD9C190F0F61C1815B2CB1E19B959871BA4DBB4F3AD0AB4E8B6EC05941F305` |

The temporary body added the User actor with `bypass_mode: always` to both
rulesets. After the merge, the original bodies were PUT back. The readback
was `27097366` no bypass and `27525972` `pull_request`. The snapshot bodies
are in the local directory `%TEMP%/rs995`.

### 5.2 #1000

The same procedure was repeated. The original and temporary body hashes were
identical to the #995 table. The temporary bypass was applied to both
rulesets, `gh pr merge 1000 --merge --admin --match-head-commit c8814f5d5...`
succeeded, and both rulesets were restored. The post-restore readback was
again `27097366` no bypass and `27525972` `pull_request`. The snapshot bodies
are in the local directory `%TEMP%/rs1000`.

No standing bypass was created or left behind.

## 6. #1000 repair

- Head: `c8814f5d5f18bebd917d54a0ac0839807336e4b8`.
- Commits: `33656ed8f` (pin re-anchor) and `c8814f5d5` (core-purity baseline).
- Local checks: `core_purity_gate --check` PASS;
  `rotation_pin_anchor_check` H2 PASS (`code=OK`).
- Baseline diff at the #1000 head: `9` insertions, `21` deletions;
  `total_violations` 254 to 248, `unique_fingerprints` 133 to 130,
  `io_primitive` 202 to 193, `escape_hatch` 11 to 14.
- Landing constraint: the core-purity gate reads the baseline from the base
  B. A merge-group run cannot pass while B still has the old baseline, so the
  audited break-glass lane was required.
- Merge commit: `339c5f45bf43f89cdd34cf351ba6457a147b890c`.
- Merged at: `2026-12-03T17:31:54Z`.
- Parents: `57c0d8e21115b5b352df9fa7ee3c3ea27e2a9685` and
  `c8814f5d5f18bebd917d54a0ac0839807336e4b8`.

Post-merge main runs for `339c5f45` all succeeded:

- Run `47163458067` was the Push on main workflow on the dynamic event, and it
  succeeded.
- Run `47163458708` was the trusted-writer-set workflow on the push event, and
  it succeeded.
- Run `47163458589` was the fresh-prove-observation workflow on the push
  event, and it succeeded.
- Run `47163458863` was the axiom-operational-slice workflow on the push
  event, and it succeeded.

PR #999 was an earlier pin-only repair. It was closed as superseded by #1000
and removed from the queue.

## 7. Concurrent #998 repair

PR #998 (another workstream) repaired the same pin and added the structural
approval for the env accessor escapes (`5c48cbbbb`) and a re-anchor
(`8413a20ea`). It merged at `2026-12-03T17:50:39Z` as
`22c752bbc082cfa5e068e9dae981d543b4ffa0a1` with head
`8413a20eaa6254ae77f0930636e408a83f2f280f`. Its merge-group failure was the
evidence that exposed the #994 core-purity defect. #998 is the base for #997;
#1000 and #998 both landed, and this record does not claim that #1000 was the
only repair.

## 8. #997 acceptance

### 8.1 Deliberate failure

- Head: `d19b29220fce21c2d72e6961263d4d600303823c`.
- The revision added one non-ASCII (Hangul) prose line.
- `publication-integrity` run `47153366345` failed.
  - `script-scan` job `144420618892`: FAIL.
  - `nlid` job `144420619163`: PASS.
  - Aggregator job `144421189018`: FAIL.
- Zero `merge_group` entries were created for the pull request.

### 8.2 Fix and repaired base

- The first fix head `d53741b71a9cc9d83c9d3812db305a0e25595dfc` was ASCII-only.
  `publication-integrity` run `47154063221` passed, but `admission-check`
  failed with `ROT_NEW_PIN` because the head tree predated #1000 and still
  carried the stale pin.
- The acceptance branch was synchronized with live main by a native merge
  (no rebase). The merge commit was
  `230dbe6ce79c4a0f743d106c49a51d0bf3f19bb6`; it brought the repaired pin and
  baseline into the head tree.
- Final head: `230dbe6ce79c4a0f743d106c49a51d0bf3f19bb6`.

Final PR checks all passed:

- The publication-integrity check passed under run `47165436141`, with nlid job
  `144464109194`, script-scan job `144464109581`, secret-scan job
  `144464109798`, and aggregator job `144464617776`.
- The static-gates check passed under run `47165436407`.
- The readiness-payload check passed under run `47165436407` and job
  `144465478319`.
- The readiness-verdict check passed under run `47165436407` and job
  `144467489230`.
- The admission-check passed under run `47165436397`, with attest job
  `144465260847`, verdict job `144466327999`, and final job `144467077319`.

### 8.3 Merge queue

- One, and only one, queue entry was created:
  `gh-readonly-queue/main/pr-997-22c752bbc082cfa5e068e9dae981d543b4ffa0a1`.
  The suffix `22c752b...` is the base merge commit (#998), not a second queue
  attempt.
- Queue entry creation time: `2026-12-03T17:50:42Z`.
- Seven merge-group workflows ran at merge commit `40bc86b9`; all succeeded:

| Workflow | Run |
|---|---|
| `generation-acceptance` | `47167022572` |
| `probe-merge-queue` | `47167022538` |
| `publication-integrity` | `47167022696` |
| `bsec-integrity` | `47167022476` |
| `observer-manifest-consistency` | `47167022474` |
| `axiom-operational-slice` | `47167022324` |
| `admission-gate` | `47167022665` |

The `publication-integrity` merge-group jobs all passed: `nlid`,
`script-scan`, `secret-scan`, `license-scan-shards (0..4)`,
`license-scan`, `provenance`, `dependency-scan`, `sbom`, and the
`publication-integrity` aggregator.

- Merge commit: `40bc86b932a85c6e8495c1beeace239402d8a046`.
- Merged at: `2026-12-03T17:56:51Z`.
- Parents: `22c752bbc082cfa5e068e9dae981d543b4ffa0a1` and
  `230dbe6ce79c4a0f743d106c49a51d0bf3f19bb6`.
- Queue latency from entry creation to merge: 6 minutes 9 seconds.
- Post-merge main runs for `40bc86b9` all succeeded:

- Run `47168183730` was the Push on main workflow on the dynamic event, and it
  succeeded.
- Run `47168184560` was the trusted-writer-set workflow on the push event, and
  it succeeded.
- Run `47168184943` was the fresh-prove-observation workflow on the push
  event, and it succeeded.
- Run `47168185165` was the axiom-operational-slice workflow on the push
  event, and it succeeded with static-gates, axiom-operational-slice,
  readiness-payload, and readiness-verdict.

## 9. Policy amendment

`docs/agents/rules_workflow.md` now contains the MUST-T2a amendment dated
2026-12-04. The PR-naming form of condition (1) is waived as a general
policy. A point-in-time approval in the session is sufficient; the landing
evidence records the approved PR and head before the command runs. The
approval must still be given for the specific landing at hand; blanket or
standing approval remains void. Conditions (2) through (4) are unchanged.

This amendment is the general-policy form of the architect's option-2
instruction. It does not authorize an auto-merge, does not change the manual
lane, and does not remove the executor record.

## 10. Rollback

A rollback branch was prepared before #995:

- Branch: `fix/revert-pr-venue-text-parity-2026-12-04`.
- Commit: `089dc82ac`.
- The rollback patch is stored at the local path
  `C:/Users/wintr/AppData/Local/Temp/opencode/revert995/0001-Revert-Merge-pull-request-995-from-Archright-workstr.patch`.
- SHA256: `31D50A70DC9BA221510193D28D14CA42D11946853D82EDA8583FD0C7E0F91CB6`.
- Size: 48224 bytes.

The rollback was not executed. The patch targets the #995 merge commit; after
#1000, #998, #997, and #1001, it must be revalidated and synchronized through
the approved `ax git sync` path if it is ever used.

## 11. Open PR impact and follow-ups

- PR #993 is OPEN at head `24d7aa130c927576fbbac45f7ebb514691e46873` and is
  BLOCKED. Its checks were created before this landing:
  `nlid` and `script-scan` are SKIPPED, `publication-integrity` is SUCCESS,
  and `admission-check` is FAILURE. Completed checks are not re-evaluated;
  the new preflight applies on its next push that includes the new main.
- PR #994 is merged. Its defects are repaired by #1000 and #998.
- PR #998 is merged. PR #999 is closed. PR #1001 is merged and is outside this
  workstream.
- The old #994-era claim that both admission rulesets carried a
  `pull_request` bypass is stale. The landing-time state was `27097366` with
  no bypass and `27525972` with `pull_request`; the temporary `always` bypass
  was applied and restored for #995 and #1000 only.

## 12. Measurements

- PR preflight: `publication-integrity` 23 seconds total; `nlid` 22 seconds,
  `script-scan` 42 seconds, `secret-scan` 30 seconds; `static-gates` 1 minute
  46 seconds; `admission-check` 4 minutes 26 seconds; `readiness-payload`
  2 minutes 47 seconds; `readiness-verdict` 13 seconds.
- Merge group: `publication-integrity` 4 minutes 54 seconds;
  `axiom-operational-slice` 5 minutes 19 seconds; `admission-gate` 5 minutes
  45 seconds.
- Queue latency: 6 minutes 9 seconds from entry creation to merge.
- Queue entries: one. Merge-group retries: zero. All seven merge-group
  workflows green.
- The seven #997 merge-group workflows ran 48 jobs. The measured peak for
  this queue entry was 14 concurrent jobs at `2026-12-03T17:51:15Z`. The
  organization cap is 20. This is a measurement of the #997 entry only, not a
  whole-organization census; no capacity failure was observed.
- Post-merge runs for #995, #1000, and #997 are recorded above. The #997
  post-merge run completed before the unrelated #1001 merge advanced main to
  `80bb1102`.

