# The merge-queue pole is content-dependent -- two batches, two change classes (2026-11-29)

> **Status**: measurement record. It measures which workflow was the last finisher of a
> merge-queue batch for two consecutive batches, one docs-only and one code, and the shape of
> the `axiom-operational-slice` critical path in the second. It supplies a case that
> `docs/spec/ci_admission_budget_contract.md` section 5.5 was missing. It changes no workflow,
> ruleset, gate, check, required context, closure, or baseline.
> **Created**: 2026-11-29
> **Relation to its sibling**: this file and `docs/evidence/ci_batch_concurrency_2026-11-29.md`
> are siblings, one topic each, and neither revises the other. That file owns the slot-budget
> arithmetic (`build concurrency x per-batch peak concurrency <= concurrent job slots`) and the
> 14-batch concurrency cohort that ends at `2026-11-29T05:43:00Z`, and its decomposition of one
> `admission-gate` chain stands. **This file** owns the two batches dispatched after that cohort,
> at `06:51:48Z` and `06:58:02Z`, and one question: does the same pipeline put a different
> workflow on the pole when the diff changes.
> **Source**: live GitHub Actions REST API, read-only. Commands in section 5.

## §0. What this measures, and why section 5.5 needed it

Section 5.5 states the rule correctly -- wall clock is a maximum over the critical path, never a
sum over verifiers -- and then decomposes one critical path, the six-stage serial chain inside
`admission-gate`. That decomposition is true of the batch it was taken from. It is not the shape
of the pipeline, because a `merge_group` trigger accepts only `branches` / `branches-ignore`
filters and never `paths`, so every candidate dispatches every workflow whatever the diff
carries, and which of those workflows finishes last is then decided by what the jobs found to
do. This record measures two consecutive batches, one docs-only and one code, and finds the pole
in a different workflow in each.

## §1. The two batches, side by side

Both batches ran the same eight `merge_group` workflows on the same merge queue at build
concurrency `1`, and they are consecutive: batch A's `admission-gate` last finisher is
`06:57:34Z` and batch B was dispatched `28` s later. All eight workflows concluded `success` in
both.

| | batch A | batch B |
|---|---|---|
| change class | docs only | code |
| PR | #568 | #569 |
| head sha, merge commit | `3ce5a79f` | `7090fc1f` |
| files changed | 2, both under `docs/` | 2, one line each |
| `merge_group` dispatch (UTC) | 06:51:48 | 06:58:02 |
| `admission-gate` run id | 46235386975 | 46235824385 |
| `admission-gate` wall (s) | 346 | 371 |
| `axiom-operational-slice` run id | 46235386860 | 46235824207 |
| `axiom-operational-slice` wall (s) | 331 | 568 |
| last finisher | `admission-gate` | `axiom-operational-slice` |
| pole (s) | 346 | 568 |
| pole margin over the other of the two (s) | 15 | 197 |
| merged (UTC) | 06:58:00 | 07:07:49 |
| dispatch to merged (s) | 372 | 587 |
| headroom under the 600 s ceiling of section 5.2 (s) | 228 | 13 |

The two poles differ by `568 - 346 = 222` s between consecutive batches of one pipeline, and the
workflow that ended last changed with them. In batch A the two workflows were `15` s apart, so
`admission-gate` poled by a margin narrow enough that the ordering is not robust there either;
in batch B the gap was `197` s.

## §2. The `axiom-operational-slice` path in batch B

Run `46235824207`. Four jobs, none skipped. Offsets are seconds from the `merge_group` dispatch
at `06:58:02Z`, which is the common origin for the walls of all eight workflows in the batch.

| job | start (UTC) | offset (s) | duration (s) | end (UTC) | binding path |
|---|---|---|---|---|---|
| `static-gates` | 06:58:05 | 3 | 231 | 07:01:56 | no |
| `axiom-operational-slice` | 06:58:21 | 19 | 259 | 07:02:40 | yes |
| `readiness-payload` | 07:02:42 | 280 | 274 | 07:07:16 | yes |
| `readiness-verdict` | 07:07:18 | 556 | 11 | 07:07:29 | yes |

The serial chain is `axiom-operational-slice 259 s -> readiness-payload 274 s ->
readiness-verdict 11 s`. That the chain is serial, and that `static-gates` is not on it, is a
property of the workflow's `needs` edges and not an inference from the timings:
`readiness-payload` declares `needs: [axiom-operational-slice]`, `readiness-verdict` declares
`needs: [readiness-payload, static-gates]`, and both `axiom-operational-slice` and
`static-gates` are root jobs with no `needs`. `static-gates` rejoins the graph only at the
verdict.

## §3. Slack arithmetic

The serial chain sums to `259 + 274 + 11 = 544` s. The scheduling gaps are `19` s from dispatch
to the first `axiom-operational-slice` job start, `2` s from that job's end to
`readiness-payload`, `2` s from `readiness-payload` to `readiness-verdict`, and `1` s from the
last job's end to the run's finalization, totaling `24` s. `544 + 24 = 568` s is the wall.

The slack is the distance between the parallel branch's end and the point at which it is needed.
`static-gates` ends at offset `234` s and `readiness-verdict` starts at offset `556` s, so that
branch carried `556 - 234 = 322` s of slack: it could have run `231 + 322 = 553` s before it
lengthened the batch. A verification added to `static-gates` therefore costs `0` s of wall until
that slack is consumed, while a verification added to the `274` s `readiness-payload` costs its
full duration. On this batch the `admission-gate` six-stage chain was not the binding path at
all.

## §4. Contrast: `admission-gate` in the same batch

Run `46235824385` finished at `07:04:13Z`, `197` s before `axiom-operational-slice` finished at
`07:07:30Z`. Its longest jobs were `gateway / ci-bootstrap` at `163` s (`06:59:53` to
`07:02:36`), `attest / go-critical-lane (1)` at `124` s (`06:59:09` to `07:01:13`), and
`mint-publish / publish` at `49` s (`07:03:06` to `07:03:55`). The `admission-gate` workflow
executed `26` jobs with `11` skipped in both batches, so its job count did not change between
the two classes while the pole moved by `222` s.

## §5. Reproduction

```
gh api "repos/Archright/Axiom/actions/runs?event=merge_group&per_page=60"
gh api "repos/Archright/Axiom/actions/runs/46235824207/jobs?per_page=100"
gh api repos/Archright/Axiom/pulls/568/files
gh api repos/Archright/Axiom/pulls/569/files
```

Filter the first result by `head_sha` to recover the eight workflows of one batch; all eight
share one dispatch second. A batch wall is the `updated_at` of its last-finishing workflow minus
that dispatch time. `merged` times are the PR `merged_at`.

## §6. Not claimed

**`587` s is one batch of one change class, not a distribution.** It is a single sample of a
single PR, and no p50, p95, or trend is claimed from it. It must not be pooled with the
14-batch cohort in `docs/evidence/ci_batch_concurrency_2026-11-29.md`: that cohort's duration is
`admission-gate`'s last finisher, which equals the batch wall only when `admission-gate` poles,
so the two numbers are the same quantity only for batches of that shape.

**The `346` to `568` delta is an association between two single batches, not an estimate of a
content-class effect.** The two batches differ in more than docs versus code: batch B changed
`config/trusted_checker_closure.json` as well as one line of `src/cli/action_plan_cli.nim`, so
its content is not a single source line, and change class is confounded with which files each
diff names. Runner VM variance is not separated either: the repository has measured a `1.4-1.5x`
spread on identical work, which is the same order as the `1.64x` between these two batches.

**Not claimed: that `axiom-operational-slice` is always the pole on code changes.** Two samples
cannot establish an always. The supported claim is the weaker one: `admission-gate` is not
always the pole, and on this code batch it was not.

**Not claimed: any slot or concurrency conclusion.** This record does not re-measure peak
concurrency or job-seconds, and it does not revise the `1 x 19 <= 20` product in the sibling
file.