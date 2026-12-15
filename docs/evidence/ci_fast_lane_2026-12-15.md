# CI fast-lane: readiness decision suite moved to a parallel sibling lane (2026-12-15)

**Scope**: this is an evidence record of one landed CI wall-clock change and its measured
effect. It adds no verdict, gate, check, required context, policy amendment, or trust-surface
entry. It does not claim a new SLO. Every number below is a direct read of GitHub Actions REST
job records, and the reconstruction command is given so a third party can reproduce it.

This change landed as pull request 1277 and touched exactly one workflow file, the operational
slice pipeline. No other file in the repository changed, so the record below concerns a single
job graph edit inside that pipeline and nothing else. The merge commit is recorded in the
reconstruction section at the end, together with the two run identifiers that the measurement
below reads, so a third party can locate every number in this record.

## 1. The change

Before the change the `readiness-payload` job ran the readiness decision test suite (five Nim
suites) inside its own span, after the producer job had finished. The `readiness-verdict` job
declared `needs: [readiness-payload, static-gates, kani-c3-refutation]` and asserted each of the
three by positive equality.

After the change:

- a new sibling job `readiness-tests` declares `needs: []` and `timeout-minutes: 20` and runs
  the same five suites (the S5 gate, the `ci-compile` supply block, the build of the readiness
  test prerequisites, and the five-suite run block);
- `readiness-payload` no longer runs the suite;
- `readiness-verdict` declares
  `needs: [readiness-payload, static-gates, kani-c3-refutation, readiness-tests]` and adds a
  fourth positive-equality assertion on `needs.readiness-tests.result`.

The new assertion is the load-bearing part. GitHub reports a skipped job as success, so a job
any condition can skip would void the contract. `readiness-verdict` is a required context, so
the sibling's result is asserted by positive equality (`result == 'success'`) in a `run:` step,
never filtered out of a denylist.

The change is an in-workflow atomic job split, the same approved shape as the 2026-11-28 split
(`5a7b94a73`): one workflow file, no evidence-doc or epoch-bump companion, no new authority.

## 2. Measured effect

Two `merge_group` batches and one `push` main run on the same workflow, read on 2026-12-15:

| venue | run id | head | wall | operational-slice chain |
|---|---|---|---|---|
| before (merge_group batch) | 49386513008 | `3f49b038` | 393 s | 390 s (210 -> 172 -> 4, plus gaps) |
| after (merge_group batch) | 49454739526 | `0c3f29c5` | 377 s | 299 s (195 -> 95 -> 5, plus gaps) |
| after (push main) | 49455660537 | `0c3f29c5` | - | 299 s (195 -> 95 -> 5, plus gaps) |

"wall" is the batch `T_admission` surrogate used here: the earliest job `created_at` of the batch
to the latest completion of a required context in that batch. It is a batch-level observation on
two sampled batches, not an SLO claim (metric contract §5.4 requires `n>=20` for a claim).

The `readiness-payload` span fell from 172 s to 95-107 s. The suite now finishes in parallel:
`readiness-tests` measured 143 s on the push run and 166 s on the merge_group run, both inside
the window the producer job already occupied (195-206 s), so the suite no longer sits on the
critical path.

**The pole moved, and it is content-dependent.** On the after batch, the last required context
to finish was `publication-integrity` at 377 s from batch start, not `axiom-operational-slice` at
329 s. On the before batch the pole was `axiom-operational-slice` at 393 s. The change therefore
did not move the polled context by its full 91 s chain saving; it removed the operational-slice
chain from the lead and left `publication-integrity` leading on that batch.

The third batch in this record (`769832f5c8`, the landing of the documentation follow-up) shows a
different pole on the same pipeline: `admission-gate` finished last at 551 s, while
`axiom-operational-slice` completed at 334 s and `publication-integrity` at 267 s. That batch
carried a `candidate-build-arm` job of 227 s followed by eight `gateway-shard` jobs of 81-138 s, a
path this change does not touch. The three samples together are a direct demonstration that the
pole owner varies per batch, so no single batch is evidence that any one workflow is *the*
bottleneck. The metric contract already forbids reading a pole from a sample smaller than n>=20
(§5.4); this record does not claim otherwise.

## 3. Slot budget (contract §5.5)

`docs/spec/ci_admission_budget_contract.md` §5.5 requires
`build concurrency x per-batch peak concurrency <= concurrent job slots`. Measured on the three
batches above:

| batch | peak simultaneous jobs | product (build concurrency 1) | slots (Free) |
|---|---|---|---|
| `3f49b038` (before) | 20 | 20 | 20 |
| `0c3f29c5` (after) | 20 | 20 | 20 |
| `769832f5c8` (doc follow-up) | 20 | 20 | 20 |

The peak was already at the ceiling before the change, so the sibling lane did not raise it; it
consumed the last spare slot. Queue wait was p50 2 s with a maximum of 16-19 s across the three
batches (`started_at - created_at` over every job that started), so the batch is at the budget
ceiling but not yet in the queueing regime. A further job that overlaps the peak would queue.
§5.5 is an admission condition on the slot budget, not a merge verdict.

## 4. Residual bottleneck candidates

`publication-integrity` led the `0c3f29c5` batch but not the other two. Its dominant sub-job is
the `license-scan-shards` matrix (five shards). On run 49454739610 the shard spans were 149 s,
195 s, 174 s, 310 s and 165 s, and the shard that finished last defined that workflow's span. The
variance is in an uncached hash-pinned `scancode` install plus the scan itself. Widening the shard
matrix raises the per-batch peak above the 20-slot budget (§3 above), so it is not admissible under
§5.5 as a raw concurrency increase; it needs a placement that does not overlap the peak (for
example a cached install layer). That is a separate, plan-gated change and this record makes no
claim that it is the only remaining lever.

## 5. Reconstruction

The job records are public. Read them with:

```text
gh api "repos/Archright/Axiom/actions/runs/<run-id>/jobs?per_page=100"
```

For each batch, take `created_at` and `completed_at` of every job in every `merge_group` run of
that head, compute `started_at - created_at` (queue wait) and `completed_at - started_at`
(duration), sweep a +1/-1 event list over `[started_at, completed_at]` to get peak concurrency,
and take `max(completed_at of required contexts) - min(created_at)` as the batch wall.
`publication-integrity` sub-job spans come from the same endpoint for the
`publication-integrity.yml` run of the batch. The batch heads are `3f49b038`, `0c3f29c5` and
`769832f5c8`.
