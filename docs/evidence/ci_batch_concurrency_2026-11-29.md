# Merge-queue batch concurrency at build concurrency 1 -- measurement record (2026-11-29)

> **Status**: measurement record. It records what the merge queue did over 14 consecutive
> batches, inventories one batch job by job, and decomposes its critical path. It supplies the
> arithmetic behind `docs/spec/ci_admission_budget_contract.md` section 5.5. It changes no
> workflow, ruleset, gate, check, required context, closure, or baseline.
> **Created**: 2026-11-29
> **Cohort**: `event=merge_group`, workflow `admission-gate`, 14 consecutive dispatches from
> `2026-11-28T11:13:00Z` to `2026-11-29T05:43:00Z`, merge-queue build concurrency `1`.
> **Source**: live GitHub Actions REST API, read-only. Commands in section 4.

## §0. What this measures, and what it is for

Build concurrency is `1`, so the merge queue dispatches one `merge_group` batch at a time.
This record measures what one batch costs and what its shape would do to the wall clock if that
number rose, or if a new verification widened the batch. The contract clause it supports is
arithmetic: `build concurrency x per-batch peak concurrency <= concurrent job slots`, which at
`1 x 19` against `20` Free-plan slots leaves exactly one slot spare.

## §1. The 14 consecutive batches

Dispatch is the `admission-gate` run's `created_at`. Last finisher is the same run's
`updated_at`, the moment the run is finalized after its final job completes; in 10 of the 14
rows the last job's `completed_at` is 1 s earlier. Duration is the difference between them.
`merged` is `yes` when the batch head sha is a first-parent merge commit on `main`.

| # | dispatch (UTC) | admission-gate last finisher (UTC) | duration (s) | merged | merge_group run id |
|---|---|---|---|---|---|
| 1 | 2026-11-28T11:13:00Z | 2026-11-28 11:18:38 | 338 | yes | 46138826146 |
| 2 | 2026-11-28T11:28:15Z | 2026-11-28 11:34:28 | 373 | no | 46140026962 |
| 3 | 2026-11-28T11:51:57Z | 2026-11-28 11:57:35 | 338 | yes | 46141873194 |
| 4 | 2026-11-28T11:57:52Z | 2026-11-28 12:03:47 | 355 | no | 46142320021 |
| 5 | 2026-11-28T12:11:49Z | 2026-11-28 12:16:26 | 277 | yes | 46143448720 |
| 6 | 2026-11-28T12:18:21Z | 2026-11-28 12:25:01 | 400 | yes | 46143986936 |
| 7 | 2026-11-28T13:14:33Z | 2026-11-28 13:21:08 | 395 | yes | 46148628360 |
| 8 | 2026-11-28T13:23:33Z | 2026-11-28 13:29:33 | 360 | yes | 46149388391 |
| 9 | 2026-11-28T13:39:20Z | 2026-11-28 13:45:24 | 364 | yes | 46150684894 |
| 10 | 2026-11-28T13:45:54Z | 2026-11-28 13:52:11 | 377 | yes | 46151232063 |
| 11 | 2026-11-28T14:36:59Z | 2026-11-28 14:42:37 | 338 | yes | 46155580190 |
| 12 | 2026-11-28T14:57:22Z | 2026-11-28 15:02:44 | 322 | yes | 46157294748 |
| 13 | 2026-11-29T05:20:54Z | 2026-11-29 05:26:28 | 334 | yes | 46228757802 |
| 14 | 2026-11-29T05:43:00Z | 2026-11-29 05:48:23 | 323 | yes | 46230335761 |

Duration ranged `277` to `400` s, median `346.5` s over `n=14`. The gap between one batch's last
finisher and the next batch's dispatch is positive in all 13 intervals, minimum `17` s (batch 3
to batch 4), so no two batches overlapped. The two `no` rows are not missing data: batch 2 ran
PR #552 and its `admission-gate` concluded `failure`; batch 4 ran PR #554 and its
`publication-integrity` concluded `failure` while `admission-gate` succeeded, so one of the
seven required contexts still failed. PR #552 landed in batch 3 and PR #554 in batch 5, both by
re-dispatch.

## §2. One batch in full: job inventory

Batch 11, `admission-gate` run `46155580190`, head `d7266deeac88`, dispatched
`2026-11-28T14:36:59Z`.

| workflow | jobs | skipped |
|---|---|---|
| `admission-gate` | 26 | 11 |
| `publication-integrity` | 12 | 0 |
| `axiom-operational-slice` | 4 | 0 |
| `probe-merge-queue` | 2 | 1 |
| `bsec-integrity` | 1 | 0 |
| `debt-registry-gate` | 1 | 0 |
| `generation-acceptance` | 1 | 0 |
| `observer-manifest-consistency` | 1 | 0 |
| total | 48 | 12 |

This batch dispatched `8` workflows and `48` jobs, of which `12` are skipped, leaving `36`
executed. Job-seconds are `2465`: `runnerSeconds` uses the canonical clamp
(`sum(max(0, completed_at - started_at))`, a skipped job contributing `0`,
`docs/spec/ci_critical_path_metric.md` section 2.2), summed here over the batch's eight
workflows. Peak concurrency is `19` simultaneously running jobs. Per-workflow wall
(`max(completed_at) - min(started_at)`) is `336` s, so mean concurrency was
`2465 / 336 = 7.3`.

The workflow set is not diff-dependent in size: a `merge_group` trigger accepts only `branches` /
`branches-ignore` filters, never `paths`
(https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows),
so every candidate dispatches all eight workflows whatever the diff carries. The earlier batches
in section 1 dispatched `47` jobs rather than `48`, so the job count is per-batch data, not a
constant.

## §3. Critical-path decomposition

Offsets are seconds from the first job start of the same batch. The chain is serial: each stage
starts after the previous one finishes.

| stage | start (s) | duration (s) |
|---|---|---|
| `attest / build-base-artifacts` | 1 | 49 |
| `attest / go-critical-lane (1)` | 52 | 121 |
| `attest / admission-check` | 176 | 76 |
| `mint-prepare / prepare` | 254 | 15 |
| `mint-publish / publish` | 271 | 57 |
| `admission-check` | 332 | 4 |

The six stages sum to `322` s. The inter-stage gaps are `2 + 3 + 2 + 2 + 4 = 13` s, plus `1` s
from dispatch to the first job start, giving the `336` s wall. Every one of the gaps is
scheduling, not work: it is the delay a job waits between being released by its dependency and
being assigned a runner.

## §4. Reproduction

```
gh api "repos/Archright/Axiom/actions/runs?event=merge_group&per_page=100"
gh api repos/Archright/Axiom/actions/runs/<id>/jobs?per_page=100
```

Filter the first result by `name == "admission-gate"` for the batch rows, and group all runs by
`head_sha` to recover the eight workflows of one batch. `merged` was checked with
`git merge-base --is-ancestor <head_sha> origin/main` against `origin/main` at `8930e6ee`. The
job-seconds and peak figures in section 2 were computed from the single `jobs` response of run
`46155580190`'s batch.

## §5. Not claimed

The 14 samples were enqueued serially by a single operator, so they do not measure throughput:
there was never more than one candidate competing for the queue. Hosted-runner variance is not
separated from the effect, and the repository has already measured a `1.4-1.5x` spread between
runner VMs on identical work, which is the same order as several of the differences above. The
overlap comparison is a cross-cohort comparison, not a controlled A/B: the overlapping regime
was sampled on 2026-11-21 at build concurrency `100` and the serial regime on 2026-11-28 and
2026-11-29 at build concurrency `1`, with different PR content, a different ruleset state, and a
different required-check set, so the difference between the two cohorts is an association
between regimes and not an estimate of the causal effect of the concurrency parameter alone.
