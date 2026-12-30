# Slice 8B-4 evidence: admission-check end-to-end root cause (merge_group)

Nature: diagnostic, measurement-only slice of the PR-to-main lead-time
program. No workflow, tool, policy, config, ruleset, required-context, App,
judge, evaluator, or verdict change is included. The trace uses the existing
read-only reporters `tools/ci/ci_acceptance_collect.nim`,
`tools/ci/ci_admission_observe.nim`, and
`tools/ci/ci_critical_path_profile.nim`, plus GET-only GitHub REST API
readback of workflow runs, check suites, check runs, and attempt-exact jobs.
The snapshot was generated on 2026-12-30; report timestamps are from
2026-12-29 and 2026-12-30 UTC.

## 1. Cohort, same-commit binding, authority, and commands

The primary cohort is the same natural `merge_group` cohort used by slice
8B-3: nine successful candidates from PRs 1703, 1705, 1704, 1706, 1707,
1708, 1709, 1710, and 1711, with boundary `064051b0` and the 8B-3 collector
window 20 rolling. A tenth natural `merge_group` sample, PR 1712 (G
`edb5d6d0`, admission-gate run `52679402380`, App check suite
`142468778847`, App check run `163029567752`), was observed after 8B-3
landed. PR 1712 is recorded separately in section 3 and is not pooled into
the n=9 statistics.

Every row is bound to one merge_group commit and one attempt-1 run. For all
ten rows, the App check suite `head_sha`, App check run `head_sha`, and
admission-gate workflow run `head_sha` equal the same G commit; the run
event is `merge_group`, `run_attempt` is 1, and the run conclusion is
success. Each App check run has app id 5795152 and is the only check run from
that app on G; its output summary contains the line `run=<run_id> attempt=1
conclusion=success` and `evaluated_commit=<G>`. Its `external_id` follows the
prior attribution format `v1|<repo_id>|<G>|<base>|<baseline>` and carries no
run id, so the run identity is cross-checked from the output summary and the
run API record. No push or workflow_dispatch sample is pooled into this
cohort.

Authority is unchanged from 8B-3. The live ruleset 27097366 requires six
contexts: `admission-check` from the Axiom Admission App (5795152), and
`bsec-integrity`, `generation-acceptance`, `publication-integrity`,
`readiness-verdict`, and `verify-trusted-writer-set` from GitHub Actions
(15368). The measurement tools and the API readback carry no verdict or
merge authority. The workflow's aggregate job also has the name
`admission-check` but is an Actions check run from app 15368; the required
context is the App 5795152 check run, and the two are kept distinct
throughout this trace.

The base reports were produced by the existing read-only tools. The three
binaries were built from the worktree with `nim c -d:release --hints:off
--warnings:off --path:src --nimcache:build/nimcache/<name>
-o:/tmp/8b3bin/<name> <tool>.nim` exactly as recorded in the 8B-3 evidence
document; the commands were:

```bash
/tmp/8b3bin/ci_acceptance_collect --repo Archright/Axiom \
  --boundary 064051b00772e6635cd10b9b5656ed0d5a4cb8b8 \
  --window 20 --mode rolling --out /tmp/8b3sub/collect
/tmp/8b3bin/ci_admission_observe --repo Archright/Axiom \
  --cohort-from /tmp/8b3sub/collect/ci_acceptance_report.json \
  --ruleset 27097366 --out /tmp/8b3sub/admission
/tmp/8b3bin/ci_critical_path_profile --repo Archright/Axiom \
  --venue merge_group --workflow .github/workflows/admission-gate-v2.yml \
  --run <comma-separated merge_group run ids> --out /tmp/8b3sub/profile_admission_gate
```

The end-to-end timestamps not carried by those reports were read with GET
calls only:

```bash
gh api repos/Archright/Axiom/actions/runs/<run_id>
gh api repos/Archright/Axiom/actions/runs/<run_id>/attempts/1/jobs?per_page=100 --paginate --slurp
gh api repos/Archright/Axiom/check-suites/<suite_id>
gh api repos/Archright/Axiom/check-runs/<check_run_id>
gh api repos/Archright/Axiom/commits/<G>/check-runs?per_page=100&filter=all --paginate --slurp
gh api repos/Archright/Axiom/issues/<pr_number>/timeline?per_page=100 --paginate --slurp
```

The exact App webhook delivery timestamp was probed on 2026-12-30 and is not
available: `gh api /app/hook/deliveries` returns HTTP 401 with `A JSON web
token could not be decoded` for this user token, and `gh api
repos/Archright/Axiom/hooks` returns an empty list, so there is no repository
webhook delivery log either.
The merge queue timeline `added_to_merge_queue` and `merged` instants were
re-fetched for all ten rows and match the observer's `queue_entry_at` and
`merged_at`, including `merged` `commit_id == G` (the merged commit is the
merge_group commit).

## 2. End-to-end trace (primary n=9)

### 2.1 Stage 1: queue entry to merge_group artifacts

- Queue entry is the PR timeline `added_to_merge_queue` instant used by the
  observer. The App check suite `created_at` follows queue entry by p50 18 s
  (min 17, max 182). Eight of the nine rows are 17 to 18 s; PR 1704 is the
  182 s outlier and accounts for the whole tail. The 8B-3 observer's
  `T_queue`/`T_verify` boundary is the App check run `started_at`, which is
  0 to 1 s after the suite `created_at`; using suite `created_at` instead
  shifts those two phase values by 1 s on six of nine rows, with the medians
  unchanged (18 s and 324 s).
- The admission-gate workflow run `created_at` follows the App check suite
  `created_at` by 1 to 2 s (p50 2 s); `run_started_at` equals `created_at`
  for all ten rows. The merge_group target G is confirmed by the run
  `head_sha`, the `gh-readonly-queue/main/pr-<N>-<base>` branch shape, and
  the App check suite/check run `head_sha`.
- The exact merge_group webhook emission and delivery timestamp is not
  exposed by the available API surface. The App check suite `created_at` is
  the earliest GitHub-visible artifact associated with the App. The GitHub
  check-suite contract says suites are created automatically when a check run
  is created by default (unless automatic creation is disabled) and a suite
  is the collection of check runs from one App for one commit; `created_at`
  is therefore the GitHub-side suite record creation time, not an App receipt
  timestamp. It bounds the observable event-to-App interval to about 0 to 1 s
  after the event was materialized.

### 2.2 Stage 2: earliest App-visible action

- The App check run `started_at` follows the App check suite `created_at` by
  0 to 1 s in all ten rows. Relative to the admission-gate workflow run
  `created_at`, the App check run `started_at` is -1 to 0 s: the App's check
  run is already present when the Actions workflow run is created.
- GitHub's check-run contract states that updating a check run to
  `in_progress` implicitly sets `started_at` to the current time and that
  updating to `completed` sets `completed_at` (or the App supplies them as
  body parameters). The App check run `started_at` is therefore an
  app-supplied or implicitly set timestamp, not an independent GitHub receipt
  timestamp. The `started_at` of 0 to 1 s after `check_suite.created_at`
  bounds the visible App action, but App-internal work between receipt and
  publication is not observable.

### 2.3 Stage 3: anchor-resolve is skipped in merge_group

- In `.github/workflows/admission-gate-v2.yml`, the `anchor-resolve` job is
  guarded by `if: ${{ github.event_name == 'pull_request' }}`. In
  merge_group the job is skipped: all ten rows report status completed,
  conclusion `skipped`, and zero steps. Among the primary n=9 rows, its
  signed span is 0 s in three rows (PRs 1703, 1704, 1711) and -1 s or -6 s
  in the other six rows (the allowed skipped-record anomaly in the metric
  erratum); PR 1712 also reports -1 s.
- No `gh api` anchor lookup runs in merge_group. The `anchor-resolve`
  output is empty and the consumer expressions fall back to the event's
  base SHA as designed.
- The profiler edge `anchor-resolve -> admission-check` has wait p50 384 s
  (min 271, max 599) for n=9. That value is exactly the aggregate
  `admission-check` job `created_at` minus the skipped `anchor-resolve` job
  `completed_at` (588 s for PR 1703, 271 s for PR 1705, 599 s for PR 1704,
  and so on). It is the join edge from the earliest-completed predecessor to
  the gather job, not anchor-resolve work or wait.
- The spec note in `docs/spec/ci_critical_path_metric.md` section 2.5 states
  that an edge into a gather node carries the entire wait after whichever
  predecessor finished, so the longest path can collapse into a wait chain.
  All nine profiler attempts select the canonical path
  `anchor-resolve > admission-check`; the p50 saving cap of 3 s is the
  structural sensitivity of that selected wait-chain path to zeroing the
  aggregate node's weight with every edge observation held fixed, not a
  causal upper bound on the gate's real serial chain. The 2026-12-27 landing
  evidence `docs/evidence/ci_critical_path_profile_landing_2026-12-27.md`
  section 5 already explained that the critical path in admission-gate is
  the wait chain from `anchor-resolve` to `admission-check` because
  anchor-resolve finished early and the gather job starts after the last
  predecessor, and that the saving cap is a structural bound. Slice 5A
  recorded the same edge binding in 30 of 30 runs (wait p50 421 s) and slice
  7B in 44 of 44 runs (wait p50 422.5 s). This slice adds the end-to-end
  App/run/job trace and the per-run gating predecessor chain that the
  profiler's wait-chain path does not expose.
- The profiler's node weights and edge waits are arithmetically correct for
  this cohort, and its selected canonical path is the wait chain above.
  However, its per-node `on_critical_path`, `total_float_seconds`, and edge
  `binding` labels do not identify the last-finishing need on several rows.
  For PR 1704 the real last need is `mint-publish` (completed 11:30:48Z,
  aggregate created 11:30:48Z, wait 0 s), yet the profiler marks
  `mint-publish` off the critical path with float 1 s and marks `verdict`
  binding. The cause is the declared YAML `needs` lists, which include
  transitive edges (for example `anchor-resolve -> verdict`, `anchor-resolve
  -> mint-publish`, `anchor-resolve -> admission-check`), combined with edge
  wait defined as target bucket `created_at` minus source bucket
  `completed_at`. A transitive edge therefore already contains intermediate
  node execution time, so several paths approach the full wall and the direct
  skipped-anchor edge gets almost the whole wall. The per-run gating chain in
  section 2.4 is derived from `admission-check`'s direct `needs` and the
  job timestamps, not from the profiler's binding labels.

### 2.4 Stage 4: prerequisite wait and the real gating chains

The aggregate `admission-check` job needs all seven other top-level jobs:
`anchor-resolve`, `closure-deriver`, `attest`, `mint-prepare`,
`mint-publish`, `verdict`, and `gateway`. Its `created_at` is 0 to 1 s
after the last-finishing needed job completes (join wait p50 0 s, range 0 to
1 s), and the aggregate job itself runs 2 to 5 s (p50 3 s). The join wait is
therefore not a hidden delay; the wait is the time until the last needed
branch finishes.

The last-finishing need splits the cohort into two real gating chains:

- Verdict chain, 5 of 9 rows (PRs 1703, 1705, 1708, 1709, 1711): the chain
  is `anchor-resolve > attest > mint-prepare > verdict > admission-check`.
  In these rows the node weights are attest p50 237 s (189 to 313),
  mint-prepare p50 22 s (19 to 26), verdict p50 40 s (24 to 242; PR 1703
  is the outlier), and aggregate admission-check p50 3 s (3 to 5).
  Attest is the dominant node in all five rows. Inside attest, the serial
  members are `attest / build-base-artifacts` (42 to 66 s, p50 49),
  `attest / go-critical-lane` (the slower of the two matrix legs, 100 to
  145 s, p50 114), and `attest / admission-check` (34 to 55 s, p50 41);
  `attest / admission-independents` (68 to 90 s, p50 82) runs in parallel.
- Mint-publish chain, 4 of 9 rows (PRs 1704, 1706, 1707, 1710): the chain
  is `anchor-resolve > closure-deriver > gateway > mint-publish >
  admission-check`. In these rows closure-deriver is 24 to 35 s (p50
  31.5), gateway is 331 to 458 s (p50 351.5), mint-publish is 20 to 39 s
  (p50 28.5), and aggregate admission-check is 2 to 5 s. Gateway is the
  dominant node in all four rows. Inside gateway, the main serial members
  are `gateway / select` (20 to 28 s), `gateway / ci-bootstrap` (42 to
  58 s), `gateway / candidate-build-arm` (198 to 213 s, p50 205.5),
  `gateway / gateway-shard` (the slowest shard, 70 to 177 s, p50 82.5),
  `gateway / gateway-identity-gate` (17 to 32 s), `gateway / proof-reconcile`
  (10 to 17 s), and `gateway / executed-jobs` (2 to 5 s).

In the verdict-chain rows the gateway branch finishes with slack; in the
mint-publish-chain rows the attest and verdict branches finish with slack.
The gate is therefore not one uniform bottleneck: it is either the attest
evidence chain or the ARM64 gateway chain depending on whether the candidate
selects gateway tests.

Job queue wait is also part of the observable chain. The jobs API provides
`created_at` and `started_at`, and the gate wall per spec starts at the
earliest `started_at` over all jobs, which in every row is the skipped
`anchor-resolve` job. Real first-job queue waits therefore sit inside the
gate wall, not in the 2 to 7 s pre-first-start lag. In PR 1703,
`attest / go-critical-lane` and `attest / admission-independents` were created
at 11:02:46Z and started at 11:04:47Z and 11:04:52Z (121 to 126 s queue
wait); `gateway / select` and `gateway / sl09-scope` were created at
11:02:42Z and started at 11:04:25Z and 11:04:30Z (103 to 108 s); and
`attest / build-base-artifacts` waited 12 s. The attest 313 s bucket weight
decomposes into about 50 s build-base-artifacts, 121 s queue wait, 105 s
go-critical-lane, 2 s queue, and 35 s attest/admission-check. In PR 1704,
closure-deriver waited 48 s, attest/build-base-artifacts 83 s,
gateway/select 21 s, and candidate-build-arm 6 s. Other rows had top queue
waits of 15 to 23 s, mostly on the first job, and the rest 8 s or less. The
API does not split a created-to-started gap into concurrency queue wait
versus runner assignment and provisioning (spec section 2.3 Q18), so this is
reported as observable job queue wait, not decomposed further. Node bucket
weights follow spec section 2.5 (max `completed_at` minus min `started_at`,
including skipped members); where skipped placeholder jobs exist, the
success-only job span can be 1 to 2 s smaller (for example PR 1703 verdict
job 240 s vs bucket 242 s; PR 1712 mint-prepare 19 s vs bucket 21 s and
verdict 51 s vs bucket 53 s). PR 1703 also has an off-chain gateway node of
376 s (candidate-build-arm 200 s) while its verdict branch wins the join by
29 s (verdict completed 11:11:32Z vs mint-publish 11:11:03Z).

### 2.5 Stage 5 and 6: verdict job, App completion, and publication lag

- The gate's own `verdict / admission-check` job (the admission-check.yml
  stage=verdict callee) has spans 23 to 49 s in eight rows and 240 s in PR
  1703. The PR 1703 outlier decomposes into 172 s in the
  `[check] Checkout executor tree = B` step and 57 s in the
  `[check] Admission predicate evaluation` step; in the other eight rows
  the checkout step is 3 to 7 s and the predicate step is 13 to 21 s.
- The aggregate `admission-check` job from Actions (app 15368) is 2 to 5 s.
  The App-published required context is a separate check run from app
  5795152; its span is the full interval from App check run start to App
  check run completion.
- The App check run span is p50 395 s (284 to 611). It decomposes exactly
  into pre-first-job-start lag p50 2 s (2 to 7), gate workflow wall p50
  388 s (277 to 605), and post-last-job lag p50 5 s (3 to 5); the App span
  minus the gate wall is 5 to 12 s (p50 7).
- The App check run `completed_at` is 3 to 5 s after the admission-gate
  workflow run `updated_at` (p50 4 s) and 3 to 5 s after the last job
  `completed_at` (p50 5 s). The App check suite `updated_at` equals the App
  check run `completed_at` or is 1 s later. App-internal verdict processing
  is not observable; the visible publication tail is only those 3 to 5 s.

### 2.6 Stage 7: required contexts and merge

- The last-finishing required context is `admission-check` in 5 of 9 rows,
  `readiness-verdict` in 3 of 9, and `publication-integrity` in 1 of 9,
  matching the 8B-3 observer report.
- `T_publication` (the gap from the last general required context to the
  final required-context completion) is p50 22 s (0 to 151 s). It is 0 s in
  the four rows where a general context finishes after the App check run.
- `T_merge` (mergedAt minus the last required-context completion) is p50
  21 s (5 to 23 s). Total queue entry to merge is p50 435 s (343 to 857 s).
  GitHub's merge-queue documentation says the queue merges when the GitHub
  API receives successful CI responses; `completed_at` is a check-run
  timestamp supplied by the App or set implicitly on completion, so the
  5 to 23 s interval is a measured proxy for queue evaluation and merge, not
  a documented fixed latency. No fixed latency is documented.
- When admission-check is not the last finisher, the gate has slack: PR 1705
  App completed at 11:20:04Z and readiness-verdict at 11:20:26Z (22 s);
  PR 1704 App completed at 11:30:58Z and readiness-verdict at 11:31:41Z
  (43 s); PR 1708 App completed at 18:49:15Z and publication-integrity at
  18:49:16Z (1 s); PR 1711 App completed at 19:51:37Z and readiness-verdict
  at 19:52:31Z (54 s). In the five admission-check-last rows, three
  (1706, 1707, 1710) use the gateway/mint-publish chain and two (1703, 1709)
  use the attest/verdict chain.

## 3. Additional post-8B-3 natural sample: PR 1712

PR 1712 (G `edb5d6d0`, run `52679402380`, suite `142468778847`, App check
run `163029567752`) is a natural merge_group run, attempt 1, success, with
the same binding checks as the n=9 rows. Its trace is recorded separately
and is not pooled into the n=9 statistics:

- Queue entry at 04:29:59Z, App check suite created at 04:30:16Z (17 s),
  workflow run created/started at 04:30:17Z (1 s after suite), App check run
  started at 04:30:17Z (1 s after suite, 0 s vs run created).
- First job start at 04:30:19Z (2 s after App start), gate wall 303 s, last
  job completed at 04:35:22Z, workflow run updated at 04:35:23Z, App check
  run completed at 04:35:26Z (4 s after last job, 3 s after run updated).
- App check run span 309 s = 2 s pre-first-start + 303 s gate wall + 4 s
  post-last-job.
- Last need is verdict; join wait 1 s; anchor edge wait 300 s (the skipped
  anchor-resolve join edge). Chain `anchor-resolve > attest > mint-prepare >
  verdict > admission-check` with weights -1, 206, 21, 53, and 3 s.
- Attest members: build-base-artifacts 45 s, go-critical-lane max 111 s,
  admission-independents 83 s, attest/admission-check 45 s. Verdict job
  51 s (checkout 5 s, predicate 17 s).
- Last finisher is admission-check; last general required context completed
  at 04:35:17Z; T_publication 9 s; T_merge 14 s; queue-to-merge 341 s.

## 4. Per-candidate trace bullets (n=9 primary)

- PR 1703 (G `69df46a1`, run `52506485229`, suite `141988488050`, App check
  run `162441244599`): queue 11:00:46Z to suite 11:01:42Z (56 s), run
  created 11:01:43Z, App check started 11:01:42Z, first job 11:01:44Z,
  gate wall 593 s, App check completed 11:11:42Z (5 s after last job, 4 s
  after run updated), App span 600 s. Last need verdict, join wait 0 s,
  anchor edge wait 588 s, chain anchor-resolve > attest > mint-prepare >
  verdict > admission-check with weights 0/313/20/242/3 s. Last finisher
  admission-check, T_publication 151 s, T_merge 23 s, queue-to-merge 679 s.
- PR 1705 (G `279752d3`, run `52508768103`, suite `141994693812`, App check
  run `162448865982`): queue 11:15:02Z to suite 11:15:20Z (18 s), run
  created 11:15:21Z, App check started 11:15:20Z, first job 11:15:23Z,
  gate wall 277 s, App check completed 11:20:04Z (4 s after last job, 4 s
  after run updated), App span 284 s. Last need verdict, join wait 1 s,
  anchor edge wait 271 s, chain anchor-resolve > attest > mint-prepare >
  verdict > admission-check with weights -1/189/22/37/5 s. Last finisher
  readiness-verdict, T_publication 0 s, T_merge 19 s, queue-to-merge 343 s.
- PR 1704 (G `0b97ee63`, run `52509659370`, suite `141997131805`, App check
  run `162451915586`): queue 11:17:45Z to suite 11:20:47Z (182 s), run
  created 11:20:48Z, App check started 11:20:47Z, first job 11:20:49Z,
  gate wall 605 s, App check completed 11:30:58Z (4 s after last job, 3 s
  after run updated), App span 611 s. Last need mint-publish, join wait
  0 s, anchor edge wait 599 s, chain anchor-resolve > closure-deriver >
  gateway > mint-publish > admission-check with weights 0/34/458/39/4 s.
  Last finisher readiness-verdict, T_publication 0 s, T_merge 21 s,
  queue-to-merge 857 s.
- PR 1706 (G `8253e570`, run `52519040374`, suite `142023153217`, App check
  run `162483485036`): queue 12:18:38Z to suite 12:18:55Z (17 s), run
  created 12:18:57Z, App check started 12:18:56Z, first job 12:18:58Z,
  gate wall 388 s, App check completed 12:25:31Z (5 s after last job, 4 s
  after run updated), App span 395 s. Last need mint-publish, join wait
  0 s, anchor edge wait 384 s, chain anchor-resolve > closure-deriver >
  gateway > mint-publish > admission-check with weights -1/29/331/20/3 s.
  Last finisher admission-check, T_publication 101 s, T_merge 22 s,
  queue-to-merge 435 s.
- PR 1707 (G `2e174c73`, run `52531323191`, suite `142057609504`, App check
  run `162525225252`): queue 13:31:11Z to suite 13:31:28Z (17 s), run
  created 13:31:29Z, App check started 13:31:29Z, first job 13:31:31Z,
  gate wall 441 s, App check completed 13:38:57Z (5 s after last job, 4 s
  after run updated), App span 448 s. Last need mint-publish, join wait
  0 s, anchor edge wait 435 s, chain anchor-resolve > closure-deriver >
  gateway > mint-publish > admission-check with weights -1/35/345/35/5 s.
  Last finisher admission-check, T_publication 149 s, T_merge 20 s,
  queue-to-merge 486 s.
- PR 1708 (G `710601ed`, run `52588704605`, suite `142219434857`, App check
  run `162724232434`): queue 18:43:34Z to suite 18:43:51Z (17 s), run
  created 18:43:53Z, App check started 18:43:52Z, first job 18:43:54Z,
  gate wall 318 s, App check completed 18:49:15Z (3 s after last job, 3 s
  after run updated), App span 323 s. Last need verdict, join wait 1 s,
  anchor edge wait 315 s, chain anchor-resolve > attest > mint-prepare >
  verdict > admission-check with weights -1/237/19/40/3 s. Last finisher
  publication-integrity, T_publication 0 s, T_merge 15 s, queue-to-merge
  357 s.
- PR 1709 (G `6dd8e9f0`, run `52592727243`, suite `142230768714`, App check
  run `162738103123`): queue 19:06:12Z to suite 19:06:29Z (17 s), run
  created 19:06:31Z, App check started 19:06:30Z, first job 19:06:32Z,
  gate wall 333 s, App check completed 19:12:10Z (5 s after last job, 5 s
  after run updated), App span 340 s. Last need verdict, join wait 0 s,
  anchor edge wait 329 s, chain anchor-resolve > attest > mint-prepare >
  verdict > admission-check with weights -1/250/26/34/3 s. Last finisher
  admission-check, T_publication 22 s, T_merge 5 s, queue-to-merge 363 s.
- PR 1710 (G `7dbd8d00`, run `52595343574`, suite `142238137987`, App check
  run `162747107520`): queue 19:20:50Z to suite 19:21:08Z (18 s), run
  created 19:21:10Z, App check started 19:21:09Z, first job 19:21:16Z,
  gate wall 424 s, App check completed 19:28:25Z (5 s after last job, 4 s
  after run updated), App span 436 s. Last need mint-publish, join wait
  0 s, anchor edge wait 426 s, chain anchor-resolve > closure-deriver >
  gateway > mint-publish > admission-check with weights -6/24/358/22/2 s.
  Last finisher admission-check, T_publication 109 s, T_merge 23 s,
  queue-to-merge 478 s.
- PR 1711 (G `8f49571b`, run `52599856985`, suite `142251203980`, App check
  run `162762625409`): queue 19:46:26Z to suite 19:46:44Z (18 s), run
  created 19:46:46Z, App check started 19:46:45Z, first job 19:46:47Z,
  gate wall 286 s, App check completed 19:51:37Z (4 s after last job, 4 s
  after run updated), App span 292 s. Last need verdict, join wait 0 s,
  anchor edge wait 281 s, chain anchor-resolve > attest > mint-prepare >
  verdict > admission-check with weights 0/213/26/24/3 s. Last finisher
  readiness-verdict, T_publication 0 s, T_merge 21 s, queue-to-merge 386 s.

## 5. Observable versus unobservable boundary

Observable with the existing tools and GET-only API readback: PR timeline
`added_to_merge_queue` and `merged` instants; App check suite `created_at`
and `updated_at`; App check run `started_at`, `completed_at`,
`output.summary`, and `external_id`; admission-gate workflow run
`created_at`, `run_started_at`, and `updated_at`; attempt-1 job
`created_at`, `started_at`, `completed_at`, conclusion, and steps; all
check runs on G with their app ids and suite ids; and the six required
contexts' completion times.

Not observable with the available API surface: the exact merge_group
webhook emission and delivery timestamp (the App deliveries endpoint
`GET /app/hook/deliveries` requires a GitHub App JWT and returns HTTP 401
with `A JSON web token could not be decoded` for this user token; repository
webhook deliveries require repository admin and cover only repository
webhooks, and this repository has no hooks); the App's internal receipt,
verification, polling, and publication steps; and the internal split of a
job's created-to-started gap into runner assignment versus concurrency wait.
These segments are reported as unobservable and are not estimated. The App
check run `started_at` is an app-supplied or implicitly set timestamp and is
treated as the earliest visible App action, not as the webhook receipt
instant. The check suite `created_at` is a GitHub-side suite record
creation time, not proof of App receipt. The check-run API exposes no
`created_at` field (null) and no state-transition history; each G has exactly
one App 5795152 check suite and one App 5795152 check run, so whether that
single check run was updated in place from `in_progress` to `completed`
cannot be determined beyond its `started_at`/`completed_at` and the suite
`created_at`/`updated_at`. The workflow YAML blob at G is identical for all
ten rows (`06ae394b`), matching the profiler's `workflow_yaml_blob_sha` for
the n=9 rows.

## 6. External documentation verification

Context7 `/github/docs` (REST schemas `fpt-2026-03-10` `checks.json`,
`actions.json`, `repos.json`, `branches.json`, GraphQL schema),
`/websites/github_en_rest`, `/websites/github_en_actions`, and official
GitHub documentation support the method with these corrections and caveats:

- Check-runs API: `GET /repos/{owner}/{repo}/commits/{ref}/check-runs`
  supports `filter=latest|all` (default `latest`, filtering by
  `completed_at`), `per_page` max 100, and an `app_id` filter. If more than
  1,000 check suites exist on a git reference, the endpoint limits results to
  the 1,000 most recent suites; this is an endpoint truncation, not a
  pagination cap, and suite traversal is the documented alternative. Only
  GitHub Apps can create or update check runs; OAuth apps and user tokens can
  only read them. `started_at` and `completed_at` are nullable ISO-8601
  fields; the App tutorial says updating to `in_progress` implicitly sets
  `started_at` to current time, and setting `status: completed` requires a
  conclusion and sets `completed_at` (the REST reference accepts it as a body
  parameter). These are not independent GitHub receipt timestamps.
- Check suites: by default GitHub creates a check suite automatically when a
  check run is created; a check suite is a collection of check runs created
  by a single GitHub App for a specific commit, and an App cannot choose a
  suite when creating a check run. `check_suite.created_at` is the suite
  record creation time (GitHub-side), not app receipt or webhook delivery;
  an App check suite created 1 to 2 s before an Actions workflow run is valid
  because separate integrations get separate suites. Exact webhook delivery
  requires `GET /app/hook/deliveries` with an App JWT (`delivered_at`), or
  App-side logs for actual receipt; neither is available to this token. The
  `merge_group.checks_requested` webhook payload carries no event dispatch
  timestamp.
- Actions runs and jobs: workflow run `created_at`, `run_started_at`, and
  `updated_at` are ISO-8601 date-times; `updated_at` has no documented
  "completion time" semantics. The attempt jobs endpoint returns
  attempt-exact jobs with `created_at` ("The time that the job created"),
  `started_at`, `completed_at`, conclusion enum, and step arrays. Job
  `run_attempt` is the job's attempt; the parent run `run_attempt` is the
  current attempt counter. `jobs.<job_id>.needs` is documented to wait for
  prerequisite jobs to complete; if a needed job is skipped, dependents are
  skipped unless a conditional expression such as `always()` or
  `!cancelled()` lets them continue. The exact statement that a dependent
  job object's `created_at` equals join release is not in the docs; live
  public-API checks (for example microsoft/vscode run `52674379770`) show a
  gather job `created_at` equal to the last needed job's `completed_at`, and
  our ten Axiom rows show the aggregate admission-check job created 0 to 1 s
  after the last need completes. This is an observed inference from the
  documented dependency semantics, not a documented API guarantee.
- Skipped jobs: the Jobs API reports `conclusion: skipped` (all ten Axiom
  anchor-resolve rows), while official docs say a skipped job displays as
  "Success" in the UI and does not block merging even if required. Skipped
  job `completed_at` can precede `created_at`/`started_at` (live public
  examples show -1 s; Axiom shows 0 to -6 s), consistent with the metric
  erratum. A downstream job with `needs` on a skipped job runs when its
  condition is `always()`/`!cancelled()`; the aggregate admission-check uses
  `if: always()` and explicitly rejects skipped results for every needed job
  except `anchor-resolve` off-PR.
- merge_group and timeline: `merge_group` triggers when a PR is added to the
  merge queue (`checks_requested`); `GITHUB_SHA` is the merge group SHA and
  `GITHUB_REF` is the merge group ref; it is separate from `pull_request` and
  `push`, and workflows must include it for required checks to be reported.
  Live REST issue timeline responses expose `added_to_merge_queue` and
  `merged` events with `created_at` (and `commit_id` on merged); GraphQL
  defines `AddedToMergeQueueEvent`, `RemovedFromMergeQueueEvent`, and
  `MergedEvent`. The raw REST issue-event-type page does not list the merge
  queue events, so the observer's live REST timeline readback is the
  authority used here; it binds the queue cycle to `merged` `commit_id == G`.
  No normal-token API exposes the exact merge_group webhook emission or
  delivery time; `added_to_merge_queue` is queue entry, not dispatch time.
- Required-check matching: ruleset `required_status_checks` entries carry a
  required `context` and optional `integration_id` ("The optional integration
  ID that this status check must originate from"). If the ruleset pins
  `admission-check` to App 5795152, an Actions job check run named
  `admission-check` from app 15368 does not satisfy it; the two are distinct
  check runs with distinct ids and suites. Docs explicitly say a check and a
  commit status with the same name must both pass; they do not generalize
  that rule to two check runs from different apps, so this document does not
  generalize it either. The live ruleset/policy readback in 8B-3 confirms the
  six contexts and source app ids for Axiom.
- Merge queue evaluation: docs say the merge queue waits for required checks
  and merges when the GitHub API receives successful CI responses; no fixed
  latency is documented between check completion and merge, and the merge
  queue evaluates the latest check suite/commit. The measured 5 to 23 s
  interval is therefore a proxy, not a documented SLA.
- Repository-specific thresholds: the n>=5 decision floor, n>=20 SLO floor,
  natural merge_group cohort rule, and last-finisher target selector come
  from Axiom's `docs/spec/ci_critical_path_metric.md`, not from GitHub
  platform documentation.

## 7. Refutation corrections and authority notes

- The 8B-3 statement that the profiler critical path is
  `anchor-resolve > admission-check` with a 384 s wait and a 3 s saving cap
  is a metric wait-chain artifact, not evidence that anchor-resolve waited
  384 s or that only 3 s of admission time can be saved. Anchor-resolve is
  PR-only and skipped in every merge_group run in this cohort; the join
  wait belongs to the gate's real serial chain, and the saving cap is a
  structural sensitivity with all edge observations held fixed. The
  2026-12-27 landing evidence already stated the wait-chain reading; 8B-3
  recorded the edge values and negative skipped-record anomaly without
  connecting them to the App/run/job timeline, and this slice supplies that
  connection and the per-run last-finishing-need chain.
- The claim that App receipt or App-internal processing could account for
  the 384 s is not supported by the observable records: the App check suite
  is created 1 to 2 s before the Actions workflow run, the App check run is
  started 0 to 1 s later (already present when the workflow run is created),
  and the App check run completes 3 to 5 s after the workflow run is
  updated. The App-internal segment remains unobservable, but no visible
  App-side wait explains the 384 s.
- The 384 s is not idle time either: it is the elapsed time of the gate's
  real job chains (attest chain or gateway chain) until the aggregate
  admission-check join. The real work nodes carry substantial durations
  (attest 189 to 313 s, gateway 331 to 458 s, verdict 23 to 242 s).
- The publication-integrity bottleneck claim remains refuted by 8B-3 and is
  not revisited here. The five Batch 16 push/workflow_dispatch runs remain
  outside this natural merge_group cohort.
- The App check run output summary confirms the App's independent
  verification fields (`trust_surface=PASS`, `ledger=PASS`, `reasons=none`
  or mismatch-only auto-admit for PRs 1705 and 1708, `auto_admitted=true`
  for those two, with the literal `reasons=mismatch:` text naming the
  workflow path in the trust-surface line) and the run-identity line; this is
  read-only evidence and does not replace the App's verdict authority.
- Job queue wait (`created_at` to `started_at`) is observable and is part of
  the gate wall because the wall starts at the earliest job `started_at`
  (the skipped anchor-resolve job): for example PR 1703 has 121 to 126 s of
  queue wait inside attest and 103 to 108 s inside gateway, and PR 1704 has
  48 s in closure-deriver and 83 s in attest/build-base-artifacts. The
  created-to-started gap is not decomposable into concurrency queue wait
  versus runner assignment from the API (spec section 2.3 Q18), so it is
  reported as queue wait only. The PR 1703 verdict outlier (240 s job; 172 s
  B checkout, 57 s predicate evaluation) and the PR 1704 gateway chain
  (458 s, with a 177 s slowest gateway-shard) are the two longest single-run
  tails in this cohort.

## 8. Next-step decision

This slice does not implement an optimization. The diagnosis rules out
anchor-resolve (skipped in merge_group), event/App receipt (visible within
0 to 1 s), and App publication tail (3 to 5 s) as the source of the 384 s.
The next optimization target is the gate's real serial chain, and the choice
depends on the chain family:

- For the 4 of 9 rows where the mint-publish chain gates (PRs 1704, 1706,
  1707, 1710), the dominant node is gateway (331 to 458 s), with
  `gateway / candidate-build-arm` at 198 to 213 s and the slowest
  `gateway / gateway-shard` at 70 to 177 s. Prior evidence records that the
  ARM64 lane has no B-layer seed and ADR-0025 Amendment B forbids the x64
  publisher from seeding it, so any change to that lane requires an ADR or
  policy decision and a separate Authority Preflight; it is not a silent
  workflow tweak.
- For the 5 of 9 rows where the verdict chain gates (PRs 1703, 1705, 1708,
  1709, 1711), the dominant node is attest (189 to 313 s), with
  `go-critical-lane` at 100 to 145 s, `build-base-artifacts` at 42 to 66 s,
  and `attest / admission-check` at 34 to 55 s, followed by mint-prepare
  (19 to 26 s) and verdict (23 to 49 s typical; PR 1703 is a 240 s outlier
  with a 172 s B checkout and a 57 s predicate). These are B-owned judge
  inputs and callee stages, so any change needs authority review and must
  preserve the B-owned verdict and trust surface.

The gate's serial chain contains both job execution and job queue wait. The
next diagnostic step should separate those components inside the gating chain
(using job `created_at` to `started_at` and the step arrays) before choosing
an optimization: PR 1703 spends 121 to 126 s in queue wait inside attest and
103 to 108 s inside gateway, and PR 1704 spends 48 s in closure-deriver and
83 s in attest/build-base-artifacts queue wait. Runner assignment and
concurrency scheduling are GitHub Actions platform functions; the response
must use the platform's runner labels/capacity and DAG features rather than
reimplementing a scheduler. The profiler's binding and on-critical-path
labels are not causal attribution for this workflow because of the transitive
`needs` edges; future target selection should use the per-run last-finishing
need chain and step/queue decomposition shown here.

When admission-check is not the last finisher (4 of 9 rows), the gate has 1
to 54 s of slack and the admission wall is set by readiness-verdict or
publication-integrity; gate-only work cannot move those samples. The cohort
should be expanded toward n>=20 before any p95, dominance, or SLO claim.
Slice 8D, slice 8E, the Next-lever B/C/D items, PI-1 license-scan partition
work, and readiness E2E memo/cache work remain not started.
