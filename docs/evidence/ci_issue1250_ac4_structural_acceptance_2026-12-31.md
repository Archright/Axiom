# Issue #1250 AC4 structural and observed-event acceptance (2026-12-31)

Nature: docs-only acceptance evidence plus an append-only ADR-0078 amendment.
No workflow, action, policy, config, closure, ruleset, required context, App,
judge, evaluator, or verdict change is included. Measurement is GET-only
GitHub REST API readback and git inspection of canonical main.

## 1. Decision and refutation outcome

- The owner `wintrover` (repository owner, organization admin, sole member of
  `@Archright/architect`) directed a review of whether #1250 acceptance
  criterion 4 still needs a 30-day post-cut window. The review attempted to
  refute that position with official GitHub documentation and repository
  evidence.
- The technical refutation did not hold. GitHub evaluates workflow triggers
  from the workflow file present at the event commit SHA or ref, and
  `merge_group` is a separate event from `pull_request` and `push`. A workflow
  without `on.merge_group` cannot be automatically triggered by merge queue
  candidates. Official GitHub documentation does not require a 30-day
  observation window after trigger removal; the only documented 30-day window
  found is the manual re-run eligibility period for an existing workflow run.
- A repository-governance refutation did survive: ADR-0078 (Accepted
  2026-12-21, commit `5c9f8c3519be30a457280b138d5ac938367776a`) section 5
  froze the #1250 certification scope, required linked evidence, and stated
  that #1250 may close only after the 30-day post-cut window ends at
  2027-01-14T03:02:29Z with a recorded post-cut measurement.
- The blocker was resolved by the owner decision recorded as ADR-0078
  Amendment A (`docs/adr/0078-verification-generalization-boundaries.md`),
  which supersedes only the #1250 sentence in section 5 and redefines AC4 as
  structural verification plus observed-event acceptance. The 30-day cost
  comparison is optional post-hoc reporting and does not block closure.
- Factual corrections recorded during the review: the post-cut merge_group
  workflow set is now 6 workflows (it was 7 until `observer-manifest-consistency`
  was retired on 2026-12-17), and the live ruleset required-context set is now
  6 contexts (it was 7 until the 2026-12-24 Phase F consolidation removed the
  duplicate `axiom-operational-slice` context). Neither change was caused by
  PR #1275 or #1250, and `probe-merge-queue` was never a required context.

## 2. Structural verification on canonical main

- PR #1275 (`94c8408395803560a56e7ff82ce2a9065e4bd597`, merged
  2026-12-15T03:02:29Z) changed one file with +11/-2: it removed
  `on.merge_group` with `types: [checks_requested]` from
  `.github/workflows/probe-merge-queue.yml`.
- The workflow file on canonical main has sha256
  `e824406bd5bb7c96070b3c8c9686d5d956787679775b95aeab39ad2a3ab10828`, equal
  to the file at the PR #1275 merge commit; the file has not changed since the
  cut.
- The `on:` block on canonical main retains only `pull_request` with
  `branches: [queue-probe]`, `push` with `branches: [queue-probe]`, and
  `workflow_dispatch` with the `landed_sha` input. It has no `merge_group`,
  `workflow_call`, `workflow_run`, or `schedule` trigger.
- `probe-judge` retains its guard `github.event_name != 'merge_group'`.
  `git grep` over `.github` finds `probe-merge-queue` only in its own file and
  in a comment in `bsec-integrity.yml`; no workflow calls it.
- The `queue-probe` branch returns 404 for both the branch endpoint and the
  git ref endpoint, so the retained `pull_request` and `push` filters cannot
  match a real branch.
- Official GitHub semantics confirm the structural guarantee: workflow
  triggers are evaluated from the workflow file at the event commit; a
  ruleset required workflow must also declare the supported event in `on`;
  `workflow_dispatch` requires a manual or API call; and merge queue temporary
  branches use the `gh-readonly-queue/{base_branch}` prefix, which does not
  match the `queue-probe` branch filter.

## 3. Observed-event fresh readback

- Readback time in UTC: `2026-12-30T15:31:30Z`. Cut time in UTC:
  `2026-12-15T03:02:29Z`.
- The run list was collected with 3-day date windows using the `created`
  filter to avoid the REST API 1,000-result cap on search parameters. The
  windows returned 289, 498, 762, 678, 468, and 72 runs; after run-ID dedupe
  the union is 2,767 `merge_group` runs created from
  `2026-12-15T03:02:32Z` through `2026-12-30T11:53:54Z`.
- All 2,767 runs are `merge_group` runs on `gh-readonly-queue/main/...`
  branches. They represent 456 distinct candidates and 456 distinct head SHAs.
- `probe-merge-queue` has 0 runs in the post-cut `merge_group` cohort and 0
  runs on any event after the cut. Because a run is composed of jobs and each
  job runs on a runner, zero runs means zero allocated jobs and zero
  runner-seconds for `probe-merge-queue`.
- Workflow sets per candidate: 31 candidates (2026-12-15T03:02:32Z through
  2026-12-17T03:35:39Z) ran 7 workflows including
  `observer-manifest-consistency`; 425 candidates (2026-12-17T04:07:41Z
  through 2026-12-30T11:53:54Z) ran 6 workflows without it. No candidate in
  either group ran `probe-merge-queue`.
- The 2026-12-16 interim snapshot covered 27 candidates and 189 runs in the
  interval `2026-12-15T03:02:29Z` through `2026-12-16T12:38:45Z`, with 0 probe
  runs. Those 27 candidates are a strict subset of the fresh 456 candidates;
  they are not added again.
- All-time probe history: 1,019 runs from `2026-11-12T16:19:19Z` through
  `2026-12-14T20:34:59Z`, all `merge_group`, all `run_attempt` 1, with 0
  `updated_at` changes after the cut. The exact pre-cut 30-day window
  (`2026-11-15T03:02:29Z` through `2026-12-15T03:02:28Z`) contains 927 runs.

## 4. Pre-cut baseline and metric correction

- The issue body baseline of 942 runs and 31,785 runner-seconds over 30 days
  is workflow elapsed time (`updated_at - run_started_at`), not job runner
  time.
- The exact pre-cut 30-day window has 927 runs and 926 runner-allocated
  `probe-capture` jobs. Their job-level runner time is 10,949 seconds (median
  12 seconds, p90 16 seconds). One cancelled capture job had `runner_id: 0`
  and is excluded; all `probe-judge` jobs were skipped or cancelled without a
  runner.
- The post-cut probe runner time is 0 seconds. A 30-day post-cut cost report
  remains optional post-hoc reporting; it is not a closure prerequisite and
  makes no SLO claim.

## 5. Authority preservation

- Live ruleset `27097366` (`main`) is active with `bypass_actors: []` and
  `current_user_can_bypass: never`. Its required status check contexts are:
  `admission-check` (integration 5795152), `bsec-integrity` (15368),
  `generation-acceptance` (15368), `publication-integrity` (15368),
  `readiness-verdict` (15368), and `verify-trusted-writer-set` (15368).
- `config/policy/merge_admission.json` version 1.29.0 declares the same six
  contexts: five workflow jobs plus the `admission-check` verdict job. The
  live ruleset and policy match.
- `probe-merge-queue` is not a required context in the live ruleset or in
  policy, and PR #1275 changed no required check, ruleset, merge method, or
  merge authority.
- Separate post-cut changes recorded for accuracy: `observer-manifest-consistency`
  was retired from automatic runs on 2026-12-17, reducing the merge_group
  workflow set from 7 to 6; and the 2026-12-24 Phase F consolidation updated
  ruleset `27097366` and policy from 7 to 6 required contexts by removing the
  duplicate `axiom-operational-slice` context while keeping
  `verify-trusted-writer-set`. Both are outside #1250 scope and neither
  concerns `probe-merge-queue`.

## 6. Acceptance criteria status

- AC1 is met: the consumer audit comments on #1250 enumerate each candidate
  consumer, and a current code-glob search finds `merge-group-payload` only
  inside `probe-merge-queue.yml` plus historical docs/data references.
- AC2 is met: the native-evidence procedure document landed via PR #1265
  (merge `de8bcf50e4471600ab2b7f2b68e644aaa1a620de`) answers the four queries
  from git objects on main and Actions run identity, with the documented
  `parent2(L) == H` correction.
- AC3 is met: PR #1275 is one independently reversible file change (+11/-2)
  that removes only the merge_group trigger.
- AC4 is met under ADR-0078 Amendment A: structural trigger verification on
  canonical main, observed zero probe runs and zero probe runner allocation
  over 456 post-cut merge_group candidates, no post-cut re-runs of pre-cut
  probe runs, and authority preservation recorded above.
- AC5 is met per ADR-0027 Amendment H.2: the alpha question was closed from
  native evidence and the native-evidence procedure answers the remaining
  queries, so no open Phase 0 question depends on the removed capture. The
  ADR-0027 status line remains PROPOSED; H.4 records that a future beta need
  for event-moment payload would require restoring the trigger and
  superseding the amendment.

## 7. Caveats and residual monitoring

- Pre-cut probe runs remain manually re-runnable for up to 30 days after
  their initial run. The last pre-cut probe run was created at
  `2026-12-14T20:34:59Z`, so that eligibility ends at `2027-01-13T20:34:59Z`.
  The fresh readback confirms all 1,019 pre-cut runs remain at `run_attempt` 1
  with no `updated_at` change after the cut.
- No single observation window prevents future drift such as re-adding
  `on.merge_group`, creating the `queue-probe` branch, adding a
  `workflow_dispatch` caller, or changing ruleset workflows. That drift is a
  continuous monitoring concern, not a reason to wait 30 days.
- The zero runner-allocation claim is scoped to `probe-merge-queue` only; the
  other merge_group workflows still allocate runners on the same candidates.
- No SLO claim is made. The 30-day post-cut cost comparison may be recorded
  later as optional reporting.

## 8. Reproduction commands

- Fresh readback (GET-only): paginate
  `repos/Archright/Axiom/actions/runs?event=merge_group&created=<start>..<end>&per_page=100`
  in 3-day windows from `2026-12-15T03:02:29Z` to the readback time, dedupe by
  run id, and count workflow names and `(head_branch, head_sha)` candidates.
  Query `repos/Archright/Axiom/actions/workflows/probe-merge-queue.yml/runs`
  with `created=>=2026-12-15T03:02:29Z` for any-event post-cut runs and without
  a `created` filter for all-time run_attempt and updated_at checks.
- Structural checks: `git show origin/main:.github/workflows/probe-merge-queue.yml`,
  `git grep -n -I probe-merge-queue origin/main -- .github`, and
  `gh api repos/Archright/Axiom/branches/queue-probe` (expected 404).
- Authority check: `gh api repos/Archright/Axiom/rulesets/27097366` and compare
  required status check contexts with
  `git show origin/main:config/policy/merge_admission.json`.
