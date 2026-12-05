# CI Epoch Record - merge-queue checkout and job timeout bounds (2026-12-05)

> **Nature**: AGENTS.md section 2.5 (CI Epoch Cutover Protocol) FREEZE / RECORD /
> ROLLBACK record for a workflow-only `ciGeneration` cutover that bounds checkout
> and job hangs in the five App-17 required workflows. The required context names,
> workflow paths, producers, rulesets, `ciEpochId`, production execution pin, and
> trust-surface manifest do not change.
> **Date**: 2026-12-05.
> **Work branch**: `workstream/ci-merge-queue-timeout-bound` (clone-first,
> AGENTS.md section 2.7).
> **Worktree**: `/home/wintr/axiom-timeout-bound` (WSL-native worktree; Linux
> Nim 2.2.10 is the pinned toolchain).
> **Decision binding**: AGENTS.md section 2.5, section 2.6;
> `docs/agents/ci_epoch_cutover.md`; `docs/spec/ci_critical_path_metric.md`;
> `docs/evidence/merge_wall_budget_2026-11-27.md`.

---

## 1. FREEZE (AGENTS.md section 2.5 step 1)

| Item | Value |
|---|---|
| freeze tag | `ci-frozen-2026-12-05-merge-queue-timeout-bound` - pushed to origin |
| tag object | `2414bb29539e645cd830fcd9054da183bdc12ebe` |
| peeled tag target | `ec48c642687f71533220007bcd07ea974cb7ee19` |
| freeze target commit = branch base | `ec48c642687f71533220007bcd07ea974cb7ee19` |
| remote readback | tag `2414bb29...`; peeled `ec48c642...` (`git ls-remote`) |
| frozen `axiom-operational-slice.yml` blob | `03f3782d959af0b1fab72a49b90db2f934ff2ab8` |
| frozen `publication-integrity.yml` blob | `9ab658c692b0addfc657699c18bf459f8c66d99f` |
| frozen `admission-gate-v2.yml` blob | `200756a424cc693a2a4f19a9b328130beeaad7ef` |
| frozen `generation-acceptance.yml` blob | `6c6ee064ebd5d7f3250a77f8a2494ce549d2a06c` |
| frozen `bsec-integrity.yml` blob | `b079841e45598fd03094b121b02bbd315b7274a9` |
| frozen `admission-check.yml` blob = production pin | `29a99e9aa8017e43485082ed5e85384906c1ac58` |
| frozen `epoch_manifest.json` blob | `23bd9b94bb94be9f2a0cc8037c6e89c62c08b067` |
| frozen `trusted_writer_set.json` blob | `9ed596f9abb68e42688e345ea681c6fb95206304` |
| frozen `merge_admission.json` blob | `c4c647b74577d10f8491994e7b032b5781574f6f` |
| rollback basis | the frozen workflow blobs above; a rollback restores exactly these contents |

The freeze target is the branch base because this change is a native MERGE whose
first parent is live `main` at merge time. The five changed workflows are on the
App-17 trust surface (`config/policy/trust_surface_manifest.json`), so the
normal external admission check compares blobs and denies the PR; landing uses
the audited break-glass lane with a per-PR human approval (MUST-T2a).

## 1A. RE-FREEZE AMENDMENT - base advanced to N+20 (2026-12-05)

Section 1 is the original N+19 freeze and stays unchanged as the historical
record. While PR #1037 was open, live `main` advanced twice:

- Live `main` first advanced to `d91779d81de3a8269a449c7fb28459cb4c7a3825`, which is the merge commit of PR #1038 and carries epoch `N+20`.
- Live `main` then advanced to `02738b632139e5aa61392d70b6caf1a3fe58f639`, which is the merge commit of PR #1039, a documentation-only change.

The PR branch was brought up to date with the GitHub-native server-side merge
(`gh pr update-branch 1037`): merge commit
`cac886811cb1b2b46b68186ef449c0c4535c0ab5`, parents
`68883efcabe12fbfb9b58612602660cb64a8d103` (PR head) and
`02738b632139e5aa61392d70b6caf1a3fe58f639` (live `main`). No local `git merge`
or rebase was run. The freeze is therefore repeated at the new base (section 2.5
step 1), and this section supersedes only the statements it names.

### 1A.1 Re-freeze table

| Item | Value |
|---|---|
| freeze tag | `ci-frozen-2026-12-05-merge-queue-timeout-bound-n20` - pushed to origin |
| tag object | `3174a20db664e03afca4519d5a4fc65b0eaba56b` |
| peeled tag target | `02738b632139e5aa61392d70b6caf1a3fe58f639` |
| freeze target commit = branch base | `02738b632139e5aa61392d70b6caf1a3fe58f639` |
| remote readback | tag `3174a20d...`; peeled `02738b63...` (`git ls-remote`) |
| historical N+19 tag | `ci-frozen-2026-12-05-merge-queue-timeout-bound`, object `2414bb29539e645cd830fcd9054da183bdc12ebe`, peeled `ec48c642...` - retained, not moved |
| frozen `axiom-operational-slice.yml` blob | `03f3782d959af0b1fab72a49b90db2f934ff2ab8` (same as section 1) |
| frozen `publication-integrity.yml` blob | `9ab658c692b0addfc657699c18bf459f8c66d99f` (same as section 1) |
| frozen `admission-gate-v2.yml` blob | `0ab0ab4be849c9d0b02ea62439656babd7cd82b3` (changed by PR #1038) |
| frozen `generation-acceptance.yml` blob | `6c6ee064ebd5d7f3250a77f8a2494ce549d2a06c` (same as section 1) |
| frozen `bsec-integrity.yml` blob | `b079841e45598fd03094b121b02bbd315b7274a9` (same as section 1) |
| frozen `admission-check.yml` blob = production pin | `81829f829af9ebc09b2d8396a93946f5850a26ef` |
| frozen `epoch_manifest.json` blob | `c5fe977f9d2353d341a66c7234d115f279d02596` |
| frozen `trusted_writer_set.json` blob | `e718ebe3113a805fb13f0a2c7bc39f02bd7ed4f1` |
| frozen `merge_admission.json` blob | `c4c647b74577d10f8491994e7b032b5781574f6f` (same as section 1) |
| rollback basis | the frozen workflow blobs in this table; a rollback restores exactly these contents from the landing parent |

### 1A.2 PR head blobs after the update

| Workflow | Live `main` blob | PR head blob |
|---|---|---|
| `axiom-operational-slice.yml` | `03f3782d959af0b1fab72a49b90db2f934ff2ab8` | `6cdc7b19e565fc8973e1a925d967992fcc99230c` |
| `publication-integrity.yml` | `9ab658c692b0addfc657699c18bf459f8c66d99f` | `41b04888c53bc51f405c519eb0ff40dea9d04463` |
| `admission-gate-v2.yml` | `0ab0ab4be849c9d0b02ea62439656babd7cd82b3` | `3dde2fc3a6a6e88c074c753fb9a5fd0e84cd72ec` |
| `generation-acceptance.yml` | `6c6ee064ebd5d7f3250a77f8a2494ce549d2a06c` | `f407f7245ad4eb3cc95cf42a66473258c2aef2ca` |
| `bsec-integrity.yml` | `b079841e45598fd03094b121b02bbd315b7274a9` | `0d9a598c54b413b83f99d156ac0e9698e571616e` |

The change set against live `main` is still exactly the five workflows (18
checkout bounds, 8 job timeout values) plus this record. `admission-check.yml`,
`certificate-mint.yml`, `release-ship.yml`, the epoch manifest, the trusted
writer set, and the trust-surface manifest are byte-identical to live `main`.

### 1A.3 Statements superseded by this amendment

| Original statement | Superseded by |
|---|---|
| 2.2: `ciEpochId` / production pin `N+19` / `29a99e9aa8017e43485082ed5e85384906c1ac58` | The live base is `N+20` / `81829f829af9ebc09b2d8396a93946f5850a26ef`. This PR still does not change them. |
| 2.3: live `main` = `ec48c642...` | Live base at re-freeze = `02738b632139e5aa61392d70b6caf1a3fe58f639` (`N+20`). |
| 2.3: temporary `pull_request` bypass | The validated break-glass mode for this repository is `bypass_mode: "always"` on actor `53123826` (`User`), applied to both rulesets `27097366` and `27525972`, as in the PR #1038 landing. |
| 2.5: `observation.yml` / `probe-merge-queue.yml` bounds are a separate normal PR | A read-only audit found both workflows already carry a 10-minute job bound and are neither required nor App-17. A 6-minute step bound would change behavior only in the 6-10 minute window, so no separate PR is planned. |
| 2.6: n=1-2 smoke = all six required contexts green | Not reachable on the break-glass lane: the App `admission-check` denies any candidate whose five workflow blobs differ from the base. See 1A.4. The six-green smoke is deferred to the next ordinary landing. |
| 2.7 step 4: rollback basis = the section 1 frozen blobs | The rollback basis is the 1A.1 table at `02738b63`. Restoring the section 1 blobs would also revert PR #1038. |
| 3: pull request number pending | PR #1037. |
| 3: merge-group run identifiers pending | None will exist: a direct break-glass merge does not enter the merge queue. |

### 1A.4 Landing acceptance for the break-glass lane

- Final PR head: `bsec-integrity`, `generation-acceptance`,
  `axiom-operational-slice`, `publication-integrity`, and `readiness-verdict`
  are success. The App `admission-check` context (App `5795152`) reports refusal
  by design for this PR and is satisfied only through the audited break-glass
  lane.
- Landing commit: native MERGE with exactly two parents (`parent1` = live base
  `02738b63`, `parent2` = final PR head).
- Required observation for this slice: the post-merge `main` push run of
  `axiom-operational-slice` (n=1), the only one of the five workflows that
  triggers on `push` to `main`. No in-scope checkout above 360s and no in-scope
  job above its new bound.
- Deferred: the six-green n=1-2 smoke (next ordinary landing), the n>=5
  decision sample, the n>=20 SLO sample, and the bypass ledger entry. Section 3
  tracks them.

### 1A.5 Live pre-change readback at re-freeze (2026-12-05)

| Item | Value |
|---|---|
| ruleset `27097366` (`main`) | active; `bypass_actors: []`; `current_user_can_bypass: never`; the 6 contexts; `MERGE` / `ALLGREEN` / `max_entries_to_build: 1` / `max_entries_to_merge: 1` / `check_response_timeout_minutes: 120` |
| ruleset `27525972` (`main-admission`) | active; `bypass_actors: []`; `current_user_can_bypass: never`; one required context `admission-check` |
| merge queue entries | 0 (GraphQL `mergeQueue{entries}`) |
| stale queue refs | `gh-readonly-queue/main/pr-120-*` and `pr-122-*` exist for PRs #120 and #122, both merged 2026-11-18; they are not queue entries |
| PR #1037 | open, not draft, `autoMergeRequest: null`, mergeable |

### 1A.6 Base drift before landing (2026-12-05)

While the final head was being verified, live `main` advanced a third time.
PR #1040 entered the merge queue at 09:03:32Z and merged at 09:09:45Z through
the ordinary queue path: neither ruleset was modified for it (both still read
`updated_at` 06:01Z and `bypass_actors: []`). The merge commit of PR #1040 is
`9979381f7973657ceb345b53964b4cf6017c7528`. Its 16 changed files (the Makefile,
the trusted checker closure, one ADR, two spec or evidence documents, merge CLI
and trusted-core sources, a generated registry, three tests, and three
verification tools) do not include any path of the 1A.1 table.

A mechanical readback compared all twelve frozen-surface paths between the
re-freeze commit and the new head of `main`: the five workflows,
`admission-check.yml`, `certificate-mint.yml`, `release-ship.yml`, the epoch
manifest, the trusted writer set, the merge admission policy, and the
trust-surface manifest are all byte-identical. The epoch is still `N+20` and
the production pin is still `81829f829af9ebc09b2d8396a93946f5850a26ef`. The 1A.1
freeze therefore still pins the exact active CI contents; only the commit
pointer of live `main` moved.

The test-merge commit that CI evaluated for head `663ba582` has the new head of
`main` as its first parent and that head as its second parent, so the required
workflows were exercised on the real landing configuration.

This subsection supersedes one statement of 1A.4: the landing `parent1` is no
longer required to be `02738b63`. The branch base stays `02738b63` (no further
`update-branch`), and the landing merge takes `parent1` from live `main`. Let
`L` be the head of live `main` at merge time. The landing is admissible only
when every condition below holds. Each one is checked mechanically immediately
before the first ruleset mutation and recorded in section 3.

1. Every path of the 1A.1 table is byte-identical between `02738b63` and `L`.
   If any path differs, stop: freeze, record, and final head are repeated at
   the new base.
2. When `L` is not `02738b63`, an additional annotated freeze tag
   `ci-frozen-2026-12-05-merge-queue-timeout-bound-n20-<short L>` is created at
   `L` and pushed before the mutation. Freeze tags are never moved or deleted.
3. The six paths this PR changes (five workflows plus this record) have the
   same blob in the predicted landing tree `merge(L, final head)` as in the
   final head itself, so the checks that ran on the head validate exactly what
   lands.
4. The merge queue has zero entries.

## 2. RECORD (step 2)

### 2.1 Change summary

| Surface | Change |
|---|---|
| `.github/workflows/axiom-operational-slice.yml` | jobs 60 -> 20 min at the producer, `static-gates`, and `readiness-payload`; `readiness-verdict` 60 -> 10 min; 3 checkout steps bounded at 6 min |
| `.github/workflows/publication-integrity.yml` | `license-scan-shards` and `license-scan` 45 -> 30 min; 9 checkout steps bounded at 6 min |
| `.github/workflows/admission-gate-v2.yml` | `closure-deriver` 30 -> 20 min; its direct checkout bounded at 6 min |
| `.github/workflows/generation-acceptance.yml` | job 30 -> 15 min; 2 checkout steps bounded at 6 min |
| `.github/workflows/bsec-integrity.yml` | job stays 10 min; 3 checkout steps bounded at 6 min |

Total: 8 job timeout reductions and 18 checkout step bounds. The change does not
touch concurrency keys, `cancel-in-progress`, job DAG edges, required-check
names, the admission App, artifacts, caches, or the merge-queue configuration.

### 2.2 Authority invariant - what does not change

| Element | State |
|---|---|
| Required context count | 6 - no context added or removed |
| Required context set | `admission-check`, `bsec-integrity`, `generation-acceptance`, `axiom-operational-slice`, `publication-integrity`, `readiness-verdict` |
| Producers | `admission-check` = App `5795152`; the other five = GitHub Actions `15368` |
| Workflow paths / job IDs | unchanged (the five files above) |
| Ruleset `27097366` (`main`) | active; `MERGE` / `ALLGREEN`; `max_entries_to_build: 1`; `max_entries_to_merge: 1`; `check_response_timeout_minutes: 120`; `bypass_actors: []` |
| Ruleset `27525972` (`main-admission`) | active; one required context `admission-check`; `bypass_actors: []` |
| `ciEpochId` / production pin | unchanged - `N+19` / `29a99e9aa8017e43485082ed5e85384906c1ac58` |
| Trust-surface manifest | unchanged - 16 paths |

The timeout values are execution-adapter bounds, not a trust-fact change. The
external App still reads the base blobs and still denies a merge-group candidate
whose required workflow blob differs from the base.

### 2.3 Live pre-change readback (2026-12-05)

| Item | Value |
|---|---|
| live `main` | `ec48c642687f71533220007bcd07ea974cb7ee19` |
| open PRs | none at the time of readback |
| ruleset `27097366` contexts | the 6 contexts above with integration IDs `5795152` and `15368` |
| ruleset `27097366` bypass | `[]` |
| ruleset `27525972` bypass | `[]` |
| freeze tag remote readback | tag `2414bb29539e645cd830fcd9054da183bdc12ebe`; peeled `ec48c642687f71533220007bcd07ea974cb7ee19` |

Both rulesets had no standing bypass at the snapshot. The audited break-glass
lane will add a temporary `pull_request` bypass only after a human writes the
per-PR MUST-T2a approval naming the exact PR and head, and will restore the
pre-change body in a `finally` path.

### 2.4 Baseline observation

- The target failure is a direct checkout hang in a required workflow:
  PR #1030 run `47341373939`, `static-gates` checkout `in_progress` from
  13:11:48 to 14:10:48 UTC = **59m01s**. The job has a 60-minute bound, so the
  checkout consumed the entire job and held the queue slot. The replacement
  generation succeeded in 13:31:30-13:36:53 and merged at 13:39:21.
- Live sample of 241 checkout steps on `merge_group` runs: average 2.43s,
  maximum 10s, none at or above 60s. A 6-minute step bound is therefore far
  above the normal distribution while still bounding the 59-minute tail.
- A separate 307s (5m07s) checkout stall was observed in run `45863436934`,
  `admission-gate / attest / build-base-artifacts`, step `[build] Checkout B
  only`. That checkout belongs to a `uses:` callee, not to one of the five
  edited workflow files. It is evidence of the platform checkout tail and is a
  separate follow-up; the 6-minute edits do not claim to bound callee steps.
- Queue-slot symptoms: PR #1029 required a manual rearm at **15m46s**; PR #1032
  waited **354s** in queue. The merge-wall measurement records p50 walls of
  351s (`admission-gate`), 307s (`axiom-operational-slice`), and 268s
  (`publication-integrity`).

### 2.5 Scope boundary

- In scope: the five App-17 required workflows above.
- Out of scope: `observation.yml` and `probe-merge-queue.yml` (not on App-17);
  their 6-minute checkout bounds are a separate normal PR.
- Out of scope: callee checkout steps in `admission-check.yml` and
  `certificate-mint.yml`; their job/step timeouts remain unchanged.
- Out of scope: concurrency keys, cancellation semantics, queue parallelism,
  plan capacity, ADR-0032, and any trust-surface or pin rotation.

### 2.6 Acceptance metric (defined here, not yet measured)

- `checkoutSeconds` = checkout step `completed_at - started_at` from the GitHub
  jobs/steps API.
- `jobSpanSeconds` = job `completed_at - started_at` from the GitHub jobs API.
- `wallSeconds` keeps the canonical definition in
  `docs/spec/ci_critical_path_metric.md` section 2.1; this record does not
  redefine it.
- n=1-2 smoke: all six required contexts green, native MERGE, two parents
  (`parent1` = live base, `parent2` = PR head), and the post-merge `main` run
  green. No in-scope checkout above 360s; no in-scope job above its new bound.
- n>=5 decision: report max and median `checkoutSeconds`, `jobSpanSeconds`,
  `wallSeconds`, and queue wait for the new generation. p95 is `INCOMPLETE`
  below n=20.
- n>=20 SLO: report p95 `checkoutSeconds`, `jobSpanSeconds`, and `wallSeconds`.
  No SLO claim is made at n>=5.
- A run is a failure of the bound if any in-scope job's `jobSpanSeconds` exceeds
  its new timeout or any in-scope `checkoutSeconds` exceeds 360s.

### 2.7 Rollback (step 3)

1. A per-PR human delegation comment is recorded before any privileged command
   runs (MUST-T2a). A blanket or standing delegation is void.
2. Create a revert branch from live `main` and revert the gate merge commit with
   `git revert -m 1 <merge>`.
3. Land the revert through the same audited break-glass lane as the original
   PR (the workflow blobs differ from the frozen blobs, so the external App
   denies the normal queue path). No `ciEpochId`, production pin, or
   trust-surface rotation is required.
4. The freeze tag and the five frozen workflow blobs above are the rollback
   basis. No pre-authorized script performs the break-glass.

## 3. LANDING RECORD (append-only; to be completed after merge)

The following fields are intentionally pending at freeze time and will be
appended after the audited merge and the observation windows.

- The pull request number is pending.
- The pull request head commit is pending.
- The native merge commit is pending.
- The merge-group run identifiers are pending.
- The post-merge main run is pending.
- The one-to-two-run smoke observations are pending.
- The five-run decision sample is pending.
- The twenty-run SLO sample is pending.
- The bypass ledger entry is pending.

The pending checklist above was reserved at freeze time and is superseded by
the completed record below, appended after the merge.

### 3.1 Completed landing fields

| Field | Value |
|---|---|
| Pull request | #1037 (`https://github.com/Archright/Axiom/pull/1037`) |
| Final head | `abb0cea52910c6b5c9ad70f85b6fcb405d962d19` (H4, the 1A.6 amendment commit) |
| Merge base at landing | `9979381f7973657ceb345b53964b4cf6017c7528` (live `main`, the first parent) |
| Native merge commit | `d98f653b0ac8693174f1f817c7bf0de66a5dc5d1`, parents `9979381f` and `abb0cea5` |
| Merged at | 2026-12-05T10:31:16Z |
| Platform actor | `wintrover`; the executor acted under the per-PR delegation recorded in PR comment `7436481787` at 10:29:09Z, before the merge command. The approval is point-in-time and binds the final head. |

The approval comment quotes the operator's verbatim approval and names this
pull request and head. It is the authoritative copy of that instruction; it is
not reproduced here because repository files are English-only.

### 3.2 Merge-time conditions (1A.6)

- Frozen-surface equality: the twelve paths of the 1A.1 table were `SAME`
  between `02738b63` and the live parent at 10:29:36Z and again at 10:30:46Z.
  The epoch at the landing parent is `N+20` with production pin
  `81829f829af9ebc09b2d8396a93946f5850a26ef`.
- Freeze tag at the live parent:
  `ci-frozen-2026-12-05-merge-queue-timeout-bound-n20-9979381f`, annotated
  object `e99993e42934da4c6ddc45f4e7f27a3a1c16acfd`, peeled to `9979381f`. It
  was pushed and verified by 10:30:46Z, before the first ruleset mutation at
  10:31:09Z. The N+19 tag (`2414bb29`) and the first N+20 tag (`3174a20d`)
  are unchanged.
- Predicted landing tree: `git merge-tree --write-tree 9979381f abb0cea5`
  returned `ef642f8d19f68984075edcf4a23486481748bf87`, changing exactly the
  five frozen workflows and this record relative to the landing parent, with
  every blob equal to the head's blob.
- Merge queue: GraphQL `mergeQueue{entries}` totalCount was 0 at 10:29:32Z,
  10:31:08Z, and 10:31:11Z.

### 3.3 Break-glass cycle

- The five changed workflows are trust-surface paths, so the App
  `admission-check` refused the normal path by design: on the final head, 48
  check runs completed with the five Actions contexts success and only the App
  check failure.
- Backups were the raw GET bodies, UTF-8 without BOM: ruleset `27097366`
  sha256 `4ddf84d21ce99b42a0d6e7b9639247da9115f4a474ff3a8c99946dc1ffef54da`,
  ruleset `27525972` sha256
  `c1f61ec4e77cb825601b5ec068562887bcea5210dc99fd6adf29f4a042a1e168`.
- Bypass was set to one actor (`53123826`, type User, mode `always`) on both
  rulesets at 10:31:09Z and 10:31:10Z; readback confirmed one actor, mode
  `always`, and unchanged required contexts (6 and 1).
- `gh pr merge 1037 --merge --admin --match-head-commit abb0cea5` exited 0 at
  10:31:17Z.
- The `finally` path restored both rulesets from the on-disk backup bytes.
  Readback at 10:31:18Z and 10:31:20Z: bypass 0, `current_user_can_bypass` was
  `never`, contexts 6 and 1, and the projection over
  `{name,target,enforcement,conditions,rules,bypass_actors}` equal to the
  pre-change projection. No restore incident.
- Independent platform readback: ruleset `27097366` bypass 0, `updated_at`
  2026-12-05T19:31:17.948+09:00; ruleset `27525972` bypass 0, `updated_at`
  2026-12-05T19:31:19.285+09:00.

### 3.4 Acceptance observation (n=1)

- `main` equals `d98f653b` (ref readback after the landing).
- The post-merge `main` push runs on this commit: `axiom-operational-slice`
  run `47509794659` success (completed 10:36:12Z), `fresh-prove-observation`
  run `47509794680` success, `trusted-writer-set` run `47509794703` success.
- Job durations in the slice run: `axiom-operational-slice` 107s,
  `static-gates` 116s, `readiness-payload` 156s, `readiness-verdict` 3s.
- In-scope checkout steps: maximum 7s (`static-gates`; the same step held for
  59m01s in the motivating run `47341373939`), 4s in `readiness-payload`, 3s
  in `axiom-operational-slice`. Maximum step duration overall in the run:
  57s.
- Acceptance holds for n=1: no in-scope checkout above 360s and no in-scope
  job above its new bound.

### 3.5 Bypass ledger capture

- The platform exposes bypass landings only through a rolling 30-day feed. The
  feed response captured for this change holds 74 rows and includes this
  landing: id `5592037995`, `before_sha` `9979381f` (the first parent),
  `after_sha` `d98f653b` (the merge commit), `pushed_at`
  2026-12-05T19:31:15+09:00, `result` bypass. It is the platform-side witness
  of the delegated merge.
- This change also replaces `raw/bypass_refs_heads_main.json` with that
  unmodified response and merges it into `ledger.jsonl` with
  `tools/ci/rule_suite_bypass_ledger.nim merge`: existing rows 49, incoming
  rows 74, written rows 74. Twenty-five rows are appended and no existing row
  changes. The merge also captures PR #1038 (id `5589065242`) and the other
  bypass landings that entered the window after the ledger's previous newest
  row.

### 3.6 Remaining deferred items

- The six-green smoke is this record's own landing: a docs and data change on
  the normal merge-queue path, where all six required contexts must be green.
- The five-run decision sample and the twenty-run SLO sample still need more
  post-merge observations; they remain deferred.
- Out of scope (audited, not part of this change): step bounds for
  `observation.yml` and `probe-merge-queue.yml`.

## 4. OPERATIONAL CLOSURE (2026-12-05, append-only)

This section is appended after the landing record. It records the closure
decisions and the observed state at closure; it does not rewrite sections 1-3.

### 4.1 Slice decisions

- Operational closure approved with no new code, scheduler, credential, second
  writer, or CI generation change.
- Ledger capture is event-bound: the collect + merge + assert procedure runs
  immediately after every break-glass landing, before the landing is considered
  complete. The durable procedure is the ledger README, "When to collect
  (event-bound; no scheduler)".
- `observation.yml` and `probe-merge-queue.yml` are out of this epoch's scope.
  Decision (Q3-a): the existing 10-minute job bound is accepted as sufficient
  for these non-required workflows; no 6-minute step bound, no separate PR, and
  no tracking item are planned in this epoch. This supersedes section 2.5's
  "separate normal PR" note; section 1A.3's no-PR note is consistent.
  `observation.yml` is FROZEN by the `.github/**` glob (modification = FAIL) and
  `probe-merge-queue.yml` is CONTROLLED with a frozen exception; any future
  change would require the corresponding repository-surface policy or waiver
  path, not a normal PR.

### 4.2 Population clarification (one line for section 2.6)

Section 2.6's samples use the cohort already defined by
`docs/spec/ci_critical_path_metric.md` section 1.2: terminal-attempt
`merge_group` runs only. The post-merge `main` `push` run is a smoke-only
observation (section 2.6 and 1A.4), never part of that cohort. "Post-merge
observations" in section 3.6 is temporal (observations after the landing), not
the `push` event. The metric formulas and the per-workflow unit are unchanged;
this record does not create a second population definition.

### 4.3 Observed state at closure

- The merge_group sample is 3 queue cycles (PRs #1042, #1043, #1044). The
  canonical unit in `docs/spec/ci_critical_path_metric.md` is per workflow, and
  `wallSeconds` is never max-folded across workflows. Each in-scope workflow
  therefore has n=3, and queue wait has n=3. n>=5 is not met, so the n>=5
  decision is not made; p95 is INCOMPLETE at n<20; no SLO claim is made.
- Descriptive only at n=3 (not a decision or SLO): per-workflow wall
  max/median (s): slice 310/301, publication 289/278, admission 347/327,
  generation 22/11, bsec 82/73. Per-workflow maximum in-scope checkout (s):
  8/8/4/7/7. Per-workflow maximum in-scope job span (s): 168/249/22/22/82.
  Queue wait: 387/360/369 s (max 387, median 369).
- Bound check (per run, not a statistical decision): 19/19 runs pass; maximum
  in-scope checkout 9 s; maximum in-scope job span 249 s against its 1800 s
  bound.
- Ledger: 74 rows; the live feed and the ledger are byte-identical (SHA-256
  `6685919590651b2bc59b6405536cef351adb9ee41400dd05d3d61e708d0857b3`);
  direct-push check PERFORMED with no finding under the supplied 495-commit
  first-parent set; freshness FRESH (0 d / 30 d); elevation-window check UNKNOWN
  (no `--windows` document was supplied, so it is not a clean result). Command:
  `./bin/rule_suite_bypass_ledger assert --ledger ledger.jsonl --first-parent
  <first-parent.txt> --max-age-days 30 --now <UTC ISO 8601>`.
- Platform contract: GitHub documents `jobs.<job_id>.steps[*].timeout-minutes`
  as "The maximum number of minutes to run the step before killing the process"
  (maximum 360;
  https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax).
  The key is step-scoped (a sibling of `run` and `uses`); ADR-0549 shows it on a
  `uses:` step, and the runner evaluates it for action steps
  (`src/Runner.Worker/ActionRunner.cs`). When the timer fires, the runner marks
  the step failed and cancels its token; the job normally fails.
  `jobs.<job_id>.timeout-minutes` independently cancels the job. A readback at
  `21191eeb` counted 36 timeout keys: 18 job-level values (including the eight
  reduced in this change) and 18 step-level checkout bounds. An invalid step
  key is a hard workflow error, so the green workflow parses also prove the key
  is accepted.
- The 18 checkout bounds are enforced at the step level; the job bounds
  (10-20 min) remain the backstop. The claim is the narrow one: a normal
  59-minute checkout cannot complete inside a 10-20 minute job. The bound is not
  a guarantee that every descendant process or container is reaped: Linux
  descendant/container termination is not guaranteed, cancellation can take up
  to five minutes, and `always()`/post steps can still run after cancellation.
  No claim narrowing is required for the job-completion cap.
- Fallback, not a current finding: if a future platform change is shown not to
  terminate the step process inside a `uses:` action, the claim narrows to the
  job-level bound (10-20 min) and no new epoch or break-glass is opened; the
  step bounds remain defense-in-depth only. Descendant/container reaping is an
  accepted residual risk, not a verified property.

### 4.4 Residual items

- The n>=20 SLO sample remains deferred until the per-workflow merge_group
  sample reaches 20 observations; p95 stays INCOMPLETE until then.
- No scheduled collector exists. The event-bound procedure runs at each
  break-glass landing; the owner-only audit-log UI (180-day retention) is a
  manual fallback for a landing that may have been missed outside that lane.
- The elevation-window check is not an allowlist: a match inside a supplied
  window is a finding, while the tool header says an expected bypass is not a
  defect. That documentation/semantic mismatch is recorded as a follow-up
  candidate and is not patched here. An empty `{"windows":[]}` is a performed
  zero-match check, not authorization coverage, and a direct-push row with a
  missing or non-string `after_sha` is skipped; both are documented limitations,
  not clean results. Direct-push detection is likewise a proxy, not proof.
