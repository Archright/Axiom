# Issue #700 / DEBT#560 bypass window reconstruction (2026-12-04)

Status: evidence only. Issue #700 remains **OPEN**. Historical reconstruction is **partial**.
This document does not close DEBT#560 and does not modify the ruleset, workflows,
`data/debt_registry.json`, or issue state.

The tracking issue is #700 at
<https://github.com/Archright/Axiom/issues/700>.
The subject is repository ruleset `27097366` on `main`, a branch ruleset with
`enforcement: active`.
The scope is the five bypass windows that issue #700 lists as having no execution
record (`58053443/#128`, `58121984/#133`, `58200591/#130`, `58213324/#144`,
`58214455/#146`) plus window 5 (`58130640`, no merge).
The evidence base commit is `5051177e9014535f6e29a148d53e63796a21bc12`
(`origin/main`).
The capture time is `2026-12-04T12:55:55.436Z`
(`2026-12-04T21:55:55.436+09:00`); the GitHub response header at capture was
`Date: Fri, 04 Dec 2026 12:55:55 GMT`.
The authority is GitHub REST ruleset history and version details, pull request
and commit APIs, rule-suite API records, Actions `merge_group` workflow runs, and
the GitHub GraphQL pull-request timeline.
- Existing evidence was read but not altered:
  `docs/evidence/vs1_trust_rotation_audit_2026-11-18/README.md` (including section 10)
  and its `raw/` snapshots.

## 1. Why version details are required

The ruleset history list endpoint returns only `version_id`, `actor`, and
`updated_at` per row. It does not return `bypass_actors`, `current_user_can_bypass`,
or `rules`. The version detail endpoint returns the full `state` object:

- The ruleset history list endpoint is documented at
  <https://docs.github.com/en/rest/repos/rules#get-repository-ruleset-history>.
- The version detail endpoint is documented at
  <https://docs.github.com/en/rest/repos/rules#get-repository-ruleset-version>.

At capture the history list contained **287 versions**. The 12 versions needed for
this reconstruction are present in that list, and each was fetched individually.
The raw list and the raw version details are in `raw/`. The list snapshot itself
shows the omitted fields by their absence; the version snapshots contain the
authoritative `state`.

## 2. Reconstructed window envelope (five merged windows)

`open UTC` and `close UTC` are the version `updated_at` values converted to UTC.
KST is UTC+09:00. `dur s` is `close - open` in seconds.

The reconstructed envelope is:

```text
| # | PR | open ver | open UTC | open KST | close ver | close UTC | close KST | dur s | version actor |
|---:|---:|---:|---|---|---:|---|---|---:|---|
| 3 | #128 | 58053443 | 2026-11-16T19:06:36.394Z | 2026-11-17T04:06:36.394+09:00 | 58053484 | 2026-11-16T19:06:53.673Z | 2026-11-17T04:06:53.673+09:00 | 17.279 | User 53123826 |
| 4 | #133 | 58121984 | 2026-11-17T05:20:24.620Z | 2026-11-17T14:20:24.620+09:00 | 58121996 | 2026-11-17T05:20:29.142Z | 2026-11-17T14:20:29.142+09:00 | 4.522 | User 53123826 |
| 8 | #130 | 58200591 | 2026-11-17T15:14:49.963Z | 2026-11-18T00:14:49.963+09:00 | 58200678 | 2026-11-17T15:15:10.076Z | 2026-11-18T00:15:10.076+09:00 | 20.113 | User 53123826 |
| 9 | #144 | 58213324 | 2026-11-17T16:18:48.198Z | 2026-11-18T01:18:48.198+09:00 | 58213340 | 2026-11-17T16:18:54.266Z | 2026-11-18T01:18:54.266+09:00 | 6.068 | User 53123826 |
| 10 | #146 | 58214455 | 2026-11-17T16:24:27.816Z | 2026-11-18T01:24:27.816+09:00 | 58214470 | 2026-11-17T16:24:33.292Z | 2026-11-18T01:24:33.292+09:00 | 5.476 | User 53123826 |
```

All five opens have a non-empty `bypass_actors` list. All five closes have
`bypass_actors: []`. The history list contains no version whose timestamp falls
strictly between a window's open and close; the close version is the immediate next
state transition for that ruleset.

### 2.1 Bypass actor and ruleset state delta

Each window's open state was compared with its close state. Only the two bypass
fields changed. `state hash` is the SHA-256 of the canonical state with
`bypass_actors` and `current_user_can_bypass` removed; the same hash before and
after proves that `enforcement`, `conditions`, `rules`, required status checks, and
the merge-queue parameters did not change inside the window.

The reconstructed state delta is:

```text
| # | bypass before | bypass after | current_user_can_bypass | other state changes | state hash excluding bypass |
|---:|---|---|---|---|---|
| 3 | OrganizationAdmin (actor_id null) / pull_request | [] | pull_requests_only -> never | [] | 7f513c084b2d20f6c473711691824c9ecaf11921cf81e91e043d793cb009d8a2 (same) |
| 4 | OrganizationAdmin (actor_id null) / always | [] | always -> never | [] | 7f513c084b2d20f6c473711691824c9ecaf11921cf81e91e043d793cb009d8a2 (same) |
| 8 | OrganizationAdmin (actor_id null) / pull_request | [] | pull_requests_only -> never | [] | 580c4d14dc19d775957f45c55210b43d95f56979071348a570af30ab91956612 (same) |
| 9 | User 53123826 / always | [] | always -> never | [] | 580c4d14dc19d775957f45c55210b43d95f56979071348a570af30ab91956612 (same) |
| 10 | User 53123826 / always | [] | always -> never | [] | 580c4d14dc19d775957f45c55210b43d95f56979071348a570af30ab91956612 (same) |
```

The per-window hash differs between windows 3 and 4 (`7f513c...`) and windows
5, 8, 9, 10 (`580c4d...`). This is not an in-window change: the `admission-check`
required check has `integration_id: 15368` in windows 3 and 4, and
`integration_id: 5795152` in windows 8, 9, and 10. The switch happened between
window 4's close (`2026-11-17T05:20:29Z`) and window 5's open
(`2026-11-17T07:08:54Z`), outside the five merged windows. It is recorded here
so the hash difference is not misread as a bypass-state change.

The version actor is the user who changed the ruleset (`User 53123826`). The
bypass actor field is separate: `OrganizationAdmin` has `actor_id: null` because
GitHub ignores the id for that actor type and includes all organization admins;
`User 53123826` is the personal user actor. The public ruleset docs define these
fields at <https://docs.github.com/en/rest/repos/rules#get-a-repository-ruleset>.

## 3. Merge, merge venue, and queue evidence

For each merged window, the pull request API reports `merged: true`,
`merged_at`, and `merge_commit_sha`. The merge commit has exactly two parents;
the second parent equals the pull request head SHA in every row. The commit API
shows the commit is on `main`.

The reconstructed merge records are:

```text
| # | PR | merged UTC | merged KST | merge commit | parent 1 | parent 2 | merged_by | MQ runs | queue events | rule suite | suite pushed_at | merge_queue eval |
|---:|---:|---|---|---|---|---|---|---:|---|---:|---|---|
| 3 | #128 | 2026-11-16T19:06:44Z | 2026-11-17T04:06:44.000+09:00 | e88962e3994db2eeb200723fe3ec8e219c0f16e0 | aba60b3f60dd9d0866b100a117ed095907595f8a | d3a82f7cec0418f8795751b05ea969d84d86b316 | wintrover | 0 | 0 added / 0 removed | 5156387259 | 2026-11-17T04:06:44+09:00 | fail: Changes must be made through the merge queue |
| 4 | #133 | 2026-11-17T05:20:26Z | 2026-11-17T14:20:26.000+09:00 | e07a648e3b0262115be9921d44d4f38814487251 | e88962e3994db2eeb200723fe3ec8e219c0f16e0 | f207581235519dce6816cc2dc0e79afd458c456e | wintrover | 0 | 0 added / 0 removed | 5167615025 | 2026-11-17T14:20:26+09:00 | fail: Changes must be made through the merge queue |
| 8 | #130 | 2026-11-17T15:15:00Z | 2026-11-18T00:15:00.000+09:00 | b075690044d8396678a187aebace6c0ed001a745 | 188dd7118bd1778b468c6a1559deb6907b072e21 | b00edae8e37313486a6b2a8e147485efac63f21b | wintrover | 0 | 0 added / 0 removed | 5179464368 | 2026-11-18T00:14:59+09:00 | fail: Changes must be made through the merge queue |
| 9 | #144 | 2026-11-17T16:18:51Z | 2026-11-18T01:18:51.000+09:00 | 9b3d87c3a3252286eb15be985c7df6131bd1f1c6 | 85a1ac56f304c0d0e3adf11d273a6efc62e87901 | d3b13a79594698a2fde517bdd86b6d04e6d458fa | wintrover | 0 | 0 added / 0 removed | 5181054915 | 2026-11-18T01:18:51+09:00 | fail: Changes must be made through the merge queue |
| 10 | #146 | 2026-11-17T16:24:31Z | 2026-11-18T01:24:31.000+09:00 | ed014de81e5494f4203a736eeaf8d7394036c8b4 | 9b3d87c3a3252286eb15be985c7df6131bd1f1c6 | a5443496af0d9cfcea9dfd836945a0d2f3bcb63a | wintrover | 0 | 0 added / 0 removed | 5181198456 | 2026-11-18T01:24:30+09:00 | fail: Changes must be made through the merge queue |
```

The following observations support the reconstruction:

1. `commits?sha=main&since=<open>&until=<close>` returned exactly one commit for
   each merged window: the merge commit in the table. No other commit landed on
   `main` inside any of the five windows.
2. `merge_group` workflow runs whose head branch matched the pull request's
   queue branch (`gh-readonly-queue/main/pr-<N>-<base>`) were **0** for every
   window. The query covered all retained `merge_group` runs created from
   `2026-11-16T00:00:00Z` to `2026-11-19T00:00:00Z` (596 runs, all-time count
   2500 at capture); the sample runs in `raw/merge_group_runs_probe_*.json`
   show that branch shape for actual queue activity. No run was created inside
   any of the five windows.
3. The full GraphQL pull-request timeline enumerated 15, 7, 14, 21, and 7 nodes
   for #128, #133, #130, #144, and #146 respectively (`hasNextPage: false` in
   every response), and **0** `AddedToMergeQueueEvent` and **0**
   `RemovedFromMergeQueueEvent` nodes in every list. The timeline `totalCount`
   field is not used as the queue-event count because it does not match the
   returned node count in every response (for example #130: `totalCount` 15,
   nodes 14; #144: `totalCount` 17, nodes 21; `hasNextPage: false` in both);
   the enumerated nodes are the authority. `isInMergeQueue` was `false` and
   `mergeQueueEntry` was `null` at capture; those two fields are current-state
   only, not historical proof.
4. Every matching rule-suite record has `after_sha` equal to the window's merge
   commit and `pushed_at` inside the window. The record's `rule_evaluations`
   contains `merge_queue: fail` with `details: "Changes must be made through
   the merge queue"` and `required_status_checks: fail` with
   `details: "Required status check \"admission-check\" is expected."`; the
   other three rules pass and overall `result: bypass`. The push actor is
   `53123826` (`wintrover`) in all five records.
5. Therefore the merge venue is classified as **native (derived)**: no
   merge-group execution, no queue timeline events, and a platform rule
   evaluation that failed the merge-queue rule and was allowed by bypass.
   GitHub does not expose a first-class "merge venue" REST field, so this is a
   reconstruction from those three independent surfaces, not a direct venue
   attestation.
6. For #130, the merge commit's committer timestamp is
   `2026-11-17T15:14:59Z`, one second before the pull request's `merged_at`
   (`2026-11-17T15:15:00Z`). The merge commit was created by the merge
   operation before the pull request was marked merged; the raw commit and PR
   records preserve both timestamps.

The rule-suite records are platform push-evaluation records, not the missing
rotation execution records. They prove that a push to `refs/heads/main` was
evaluated as a bypass; they do not contain the activation PUT, readback, restore
request, authorization, or queue-occupancy check that issue #700 requires.

## 4. Window 5 (`58130640`, no merge)

The window 5 record is:

```text
| field | value |
|---|---|
| open version | 58130640 |
| open UTC / KST | 2026-11-17T07:08:54.615Z / 2026-11-17T16:08:54.615+09:00 |
| close version | 58130653 |
| close UTC / KST | 2026-11-17T07:09:05.219Z / 2026-11-17T16:09:05.219+09:00 |
| duration | 10.604 s |
| version actor | User 53123826 |
| bypass before | User 53123826 / always |
| bypass after | [] |
| current_user_can_bypass | always -> never |
| other state changes | [] |
| state hash excluding bypass | 580c4d14dc19d775957f45c55210b43d95f56979071348a570af30ab91956612 (same) |
| pull request | none |
| merge commit | none |
| rule-suite record | none |
| commits on `main` inside interval | 0 |
| `merge_group` runs created inside interval | 0 |
| queue timeline events | none (no pull request) |
```

Window 5 opened and closed without a merge. The reason for the activation, the
intended pull request, and whether any operation was attempted are **UNKNOWN**.
This document does not assign window 5 to the next window or to any pull request.

## 5. What ruleset history reconstructs, and what it does not

Reconstructible from ruleset history and version details:

- Open and close version IDs.
- UTC and KST version timestamps and window duration.
- The version actor (`id` and `type`) for each state transition.
- The bypass actor fields (`actor_id`, `actor_type`, `bypass_mode`) at open.
- The restored bypass state at close (`[]`, `current_user_can_bypass: never`).
- The full ruleset state at open and close, including enforcement, conditions,
  rules, required checks, and merge-queue parameters.
- The absence or presence of intermediate ruleset versions inside a window.

Not reconstructible from ruleset history:

- The activation `PUT /rulesets/{id}` request body, response, and readback.
- The restore request and a separate post-restore readback attestation.
- The authorization decision or the human intent behind each window.
- The expected merge SHA recorded before activation.
- The queue-occupancy check performed before the merge.
- Historical merge-queue occupancy at the moment of the merge.
- The individual organization admin behind an `OrganizationAdmin` bypass entry.
- The intent or aborted action behind window 5.

These gaps are **UNKNOWN**, not inferred from repository memory. Additional API
surfaces narrow some of them but do not restore an execution record:

- Pull request API: merge PR, merged_at, merge commit, head/base, merged_by.
- Commit API: merge commit parents and committer time.
- Rule-suite API: platform push evaluation, including the failed merge-queue rule
  and the bypass result.
- Actions API: retained `merge_group` workflow runs (execution evidence).
- GraphQL pull-request timeline: added-to/removed-from merge-queue events.
- Current ruleset API: present-state `bypass_actors` (not historical).

## 6. Authoritative gaps

1. **Execution records for the five windows are absent.** There is no committed
   record of the activation call, readback, restore call, authorization, expected
   merge SHA, or queue occupancy check. Ruleset history proves state transitions
   only. UNKNOWN.
2. **Historical queue occupancy is not exposed by GitHub.** `isInMergeQueue` and
   `mergeQueueEntry` are current-state fields; timeline events and `merge_group`
   runs are execution evidence for a specific pull request, not proof that the
   repository queue was empty or occupied by another pull request at that second.
   UNKNOWN.
3. **Merge venue is not a first-class REST field.** The five merges are classified
   as native by derivation (zero queue runs, zero queue events, failed merge-queue
   rule evaluation with bypass result). This is strong but not a direct venue
   attestation.
4. **`OrganizationAdmin` does not identify an individual.** The bypass field has
   `actor_id: null` by design and covers all organization admins. The platform
   push actor is `53123826`, but the bypass entry itself cannot distinguish which
   admin acted.
5. **Window 5 has no merge, no PR, no rule-suite record, and no main commit inside
   its interval.** Its purpose and any attempted operation are UNKNOWN.
6. **The rule-suites surface is a live time window.** The snapshot is
   point-in-time and can expire. The 2026-11-18 audit observed HTTP 404 on the
   rule-suites endpoint; on 2026-12-04 the endpoint returned HTTP 200. The new
   raw snapshot is authoritative only for its capture time.
7. **Queue-venue bypass semantics remain UNKNOWN.** The issue requires the T2
   probe matrix (User/53123826, `pull_request` and `always`, with a failing or
   unreported check, merged through `merge_queue`) and an architect decision on
   the result.
8. **Issue #700 remains open.** Historical reconstruction is partial. It does not
   satisfy the future per-window record protocol and cannot close the queue-venue
   acceptance item.

## 7. Issue #700 status and why full closure still needs planning

Issue #700 remains **OPEN**. This evidence supports the historical part only:

- The five previously unrecorded windows now have platform authority for their
  envelope, bypass state, merge, merge commit, venue derivation, and rule-suite
  evaluation. This is not an execution record.
- Window 5 is accounted for separately as a no-merge window with an UNKNOWN
  purpose.
- The raw snapshots in this directory have byte sizes and SHA-256 values in
  `raw/capture_manifest.json`. The existing evidence directory and its raw
  snapshots were not modified.

The following reasons explain why full closure still needs planning:

1. Acceptance item (1), the future per-window record protocol, needs a schema, a
   canonical authority and storage location, and pre-activation/post-restore
   enforcement. Choosing those is an architect decision and would touch a trust
   surface; this task is prohibited from changing rulesets or workflows.
2. Acceptance item (3), queue-venue bypass semantics, needs the T2 probe matrix.
   That probe mutates a live ruleset and deliberately fails a required check, so
   it requires explicit human authorization, a rollback plan, and an architect
   decision on the measured result. A docs-only historical reconstruction cannot
   perform or authorize it.
3. Acceptance item (2) is only partially satisfiable. Platform records reconstruct
   the five windows, but the missing execution records, historical queue
   occupancy, and the window 5 intent cannot be recovered from any API surface
   observed here.
4. Items (4) and (5) are addressed for these snapshots: #130 `58200591` is
   reconstructed, and this directory has a fresh manifest. The existing evidence
   README digest is unchanged because its raw snapshots are unchanged.

## 8. Reproduction

Prerequisites: an authenticated `gh` CLI with repository read access and Python 3.
Run from the repository root:

```bash
python3 docs/evidence/ruleset_27097366_bypass_window_reconstruction_2026-12-04/collect.py
```

The script validates the version IDs, the open/close bypass states, the absence of
intermediate versions, the PR merge time inside the window, the two-parent merge
commit and its second parent, the rule-suite mapping, and the window commit count.
It writes the raw snapshots and `raw/derived_windows.json`, then prints the window
summary.

The equivalent command list is:

```bash
gh api 'repos/Archright/Axiom/rulesets/27097366/history?per_page=100' --paginate
gh api repos/Archright/Axiom/rulesets/27097366/history/<version_id>
gh api repos/Archright/Axiom/pulls/<pull_number>
gh api repos/Archright/Axiom/commits/<merge_commit_sha>
gh api repos/Archright/Axiom/rulesets/rule-suites/<rule_suite_id>
gh api 'repos/Archright/Axiom/rulesets/rule-suites?time_period=month&rule_suite_result=bypass&per_page=100' --paginate
gh api 'repos/Archright/Axiom/actions/runs?event=merge_group&created=2026-11-16T00:00:00Z..2026-11-19T00:00:00Z&per_page=100' --paginate
gh api 'repos/Archright/Axiom/commits?sha=main&since=<open_utc>&until=<close_utc>&per_page=100'
gh api graphql -F query=@docs/evidence/ruleset_27097366_bypass_window_reconstruction_2026-12-04/timeline.graphql -F n=<pull_number>
```

The history list, rule-suites list, and Actions retention are live surfaces.
Re-running the script produces a new capture with a new timestamp; the derived
table is stable only while the underlying platform records are unchanged.

## 9. Raw snapshots

The complete per-file manifest (byte sizes and SHA-256) is
`raw/capture_manifest.json` (SHA-256
`89cc873b6ce740823afbc07a87338e24c9fefde6784076652f18b859d65936f8`).
There are 41 raw files, 190041 bytes total; the manifest covers the other 40.

The raw snapshot groups are:

```text
| group | files | purpose |
|---|---|---|
| ruleset history | `raw/ruleset_history_list.json` | 287 list rows at capture; demonstrates the omitted fields |
| version details | `raw/version_<id>.json` (12 files) | open/close state for the five windows and window 5 |
| current ruleset | `raw/ruleset_27097366_current.json` | present-state readback |
| pull requests | `raw/pr_<n>.json` (5 files) | selected fields; merge state, merged_at, merge commit, head/base, actor; title/body omitted |
| merge commits | `raw/merge_commit_<sha>.json` (5 files) | selected fields; parents, committer time, message SHA-256 |
| queue timeline | `raw/timeline_pr_<n>.json` (5 files) | full GraphQL pull-request timeline; zero added/removed merge-queue nodes |
| rule suites | `raw/rule_suite_<id>.json` (5 files) | rule evaluations and bypass details |
| rule-suite list | `raw/rule_suites_bypass_snapshot.json` | live bypass snapshot at capture (73 records); may expire |
| merge-group runs | `raw/merge_group_runs_probe_2026-11-16_2026-11-19.json`, `raw/merge_group_runs_summary.json` | retained run query, per-PR counts, runs inside windows |
| window commits | `raw/commits_in_windows.json` | main commits inside each open/close interval |
| derived table | `raw/derived_windows.json` | canonical reconstructed rows and gaps |
| platform time | `raw/platform_capture_headers.txt` | response Date header used for the capture timestamp |
```

## 10. Documentation citations

The ruleset history endpoint is documented at
<https://docs.github.com/en/rest/repos/rules#get-repository-ruleset-history>.
The version detail endpoint, which returns the `state` field, is documented at
<https://docs.github.com/en/rest/repos/rules#get-repository-ruleset-version>.
The repository ruleset endpoint, which documents bypass actor fields and current
state, is documented at
<https://docs.github.com/en/rest/repos/rules#get-a-repository-ruleset>.
Bypass actor semantics, including that `OrganizationAdmin` ignores `actor_id`,
are documented at
<https://docs.github.com/en/rest/repos/rules#create-a-repository-ruleset>.
The rule suites list endpoint is documented at
<https://docs.github.com/en/rest/repos/rule-suites#list-repository-rule-suites>.
The rule suite detail endpoint, which returns `rule_evaluations`, is documented at
<https://docs.github.com/en/rest/repos/rule-suites#get-a-repository-rule-suite>.
The pull request endpoint is documented at
<https://docs.github.com/en/rest/pulls/pulls#get-a-pull-request>.
The commit endpoint is documented at
<https://docs.github.com/en/rest/commits/commits#get-a-commit>.
Workflow runs for `merge_group` events are documented at
<https://docs.github.com/en/rest/actions/workflow-runs#list-workflow-runs-for-a-repository>.
The GraphQL added-to-merge-queue event is documented at
<https://docs.github.com/en/graphql/reference/objects#addedtomergequeueevent>.
The GraphQL removed-from-merge-queue event is documented at
<https://docs.github.com/en/graphql/reference/objects#removedfrommergequeueevent>.
Merge queue behavior is documented at
<https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue>.
The `merge_group` workflow event is documented at
<https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#merge_group>.

## 11. Scope integrity

- No ruleset or workflow was changed.
- `data/debt_registry.json` was not changed.
- Issue #700 was not modified, closed, or resolved.
- No existing raw snapshot was altered. This directory is new.
- No merge was performed by this task.