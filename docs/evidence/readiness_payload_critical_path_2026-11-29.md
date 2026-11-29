# readiness-payload critical path -- 274 s, decomposed (2026-11-29)

> **Created**: 2026-11-29
> **Scope**: one job in one batch. Decomposes the `readiness-payload` wall time into step
> execution and gap/overhead, attributes the cold-cache excess, and evaluates five candidate
> improvements. The rotation cost of the one recommended idea is packaged separately in
> [trust_surface_rotation_package_2026-11-29.md](trust_surface_rotation_package_2026-11-29.md).
> **Verdict**: the 274 s is not structural. ~117 s of it is one cold-cache event, and the
> remaining critical path is dominated by a 114 s supply-verification step that is 107 s of
> duplicate compilation.

## §1. Provenance

| Field | Value |
|---|---|
| batch (merge_group run) | `46235824207`, head `7090fc1f`, 06:58:02Z -> 07:07:30Z = 568 s |
| job | `readiness-payload`, id `141262585035`, 07:02:42Z -> 07:07:16Z = **274 s** |
| workflow | `.github/workflows/axiom-operational-slice.yml` |
| job definition | `:463`, `needs: [axiom-operational-slice]`, `if: ${{ !cancelled() }}`, `timeout-minutes: 60` |
| batch sibling jobs | `static-gates` `141261515820` (231 s), `axiom-operational-slice` `141261516098` (259 s), `readiness-verdict` `141263666244` (11 s) |

The batch, run and job ids are the provenance anchor. The job log is reachable at
`repos/Archright/Axiom/actions/jobs/141262585035/logs`; every timestamp below is read from
`.steps[]` of that job, not from prose.

## §2. Step table

`share` is of the 274 s job wall time. `gap before` is the interval between the previous step's
`completed_at` and this step's `started_at`.

| # | step name | started (UTC) | completed (UTC) | duration s | share of job % | gap before step s |
|---|---|---|---|---|---|---|
| 1 | Set up job | 07:02:43 | 07:02:44 | 1 | 0.4 | 1 |
| 2 | Run actions/checkout | 07:02:44 | 07:02:48 | 4 | 1.5 | 0 |
| 3 | Run ./.github/actions/setup-axiom-toolchain | 07:02:48 | 07:03:17 | 29 | 10.6 | 0 |
| 4 | Restore the operational-slice evidence artifacts (same run, needs-scoped) | 07:03:17 | 07:03:17 | 0 | 0.0 | 0 |
| 5 | Restore the R3 relocation evidence artifact (same run, needs-scoped) | 07:03:17 | 07:03:18 | 1 | 0.4 | 0 |
| 6 | Supply verification: bin/ax provenance + run-manifest binary binding | 07:03:18 | 07:05:12 | **114** | **41.6** | 0 |
| 7 | Identity chain: HEAD==GITHUB_SHA + verdict-input tree invariance | 07:05:12 | 07:05:13 | 1 | 0.4 | 0 |
| 8 | Collect R1-R8 evidence from the operational-slice artifacts | 07:05:13 | 07:05:36 | 23 | 8.4 | 0 |
| 9 | Run the readiness gate (verdict -> exit) | 07:05:36 | 07:06:16 | 40 | 14.6 | 0 |
| 10 | Readiness decision test suite (3^8 property + golden + verdict mapping + collector independence) | 07:06:16 | 07:07:13 | 57 | 20.8 | 0 |
| 11 | Step summary: the readiness decision record | 07:07:13 | 07:07:13 | 0 | 0.0 | 0 |
| 12 | Upload readiness-verdict evidence | 07:07:13 | 07:07:14 | 1 | 0.4 | 0 |
| 24 | Post Run actions/checkout | 07:07:14 | 07:07:15 | 1 | 0.4 | 0 |
| 25 | Complete job | 07:07:15 | 07:07:15 | 0 | 0.0 | 0 |

Within step 6, the cold-lane branch executes `make ci-compile -j4` once. The first post-compile
line is at 07:05:12.885 (`SUPPLY VERIFY: OK (cold lane)`), so the compile plus its trailing
`bin/ax --check-provenance` occupies the step's last ~113 s; the compile alone is **107 s**.

## §3. Gap and overhead decomposition

Sum of the fourteen step durations is **272 s**. The job is 274 s. The difference is **2 s of job
guard**: 1 s between job start (07:02:42) and step 1 (07:02:43), and 1 s between step 25
completion (07:07:15) and job completion (07:07:16). Every interior gap is **0 s**; the steps run
back to back with no scheduler stall between them.

Two consequences matter for anyone reading the table as an opportunity list:

1. **There is no hidden runner-provisioning wait inside this timeline.** A runner that took 30 s
   to come up would show as a step-1 duration or as a gap; neither exists here. Artifact download
   (step 4), cache restore (inside step 3 and step 6) and artifact upload (step 12) are all
   *included inside* the steps that perform them, not outside. The sum of steps is therefore an
   honest accounting of where the 274 s went, and no separate "overhead" line can be harvested.
2. **Per-target `make ci-compile` timing is unrecoverable.** The recipe runs with `--hints:off` and
   emits no per-target timings; the log has *no lines at all* between 07:03:27.5 and 07:05:12.9.
   Only the 106.9 s aggregate is known. A reader who sums step durations and sees "114 s of supply
   verification" would otherwise over-attribute the benefit of removing it: the correct unit is
   the whole 107 s compile, not any per-binary share of it.

## §4. Warm baseline

Six `readiness-payload` jobs on the **same cache key** as the cold batch, later the same day:

| batch run | job | duration s |
|---|---|---|
| `46238243416` | `141269570858` | 146 |
| `46239353318` | `141272914449` | 154 |
| `46238714954` | `141270876591` | 157 |
| `46239167725` | `141272356897` | 157 |
| `46236569583` | `141264316344` | 159 |
| `46239816654` | `141274336265` | 160 |

Mean **155.5 s**. Cold 274 s minus warm 155.5 s = **+118.5 s**.

An earlier observation in this session sampled five batches at 140 / 144 / 160 / 171 / 172 s
(mean 157.4 s, giving +116.6 s). Those individual values did not reproduce from the API today, so
the table above uses the run-id-cited set. The two samples agree within 2 s on the excess, which
is the quantity the rest of this document uses.

**The entire excess is cache-miss, not extra work.** Every warm job and the cold job run the same
step list against the same tree; the cold job pays for a compile the warm jobs skip.

## §5. Cold-cache root cause

| item | value |
|---|---|
| key the cold job requested | `axiom-b-0238ec90cefd65157dea251feecfc19aad54f942-55f01930115648395d799f5b4349eee4e29e677840d4d75e1b697e28abd3ada2` |
| log line | `Cache not found for input keys` (verbatim prefix; the value is the requested key in the row above) |
| key the warm jobs hit | `axiom-b-c95e7d51a3da1edb4443ba9f902bed2bdf02e7b2-55f01930115648395d799f5b4349eee4e29e677840d4d75e1b697e28abd3ada2` |

Only the **40-hex identity segment** differs (`0238ec90...` vs `c95e7d51...`). The 64-hex suffix
that carries `recipe_hash` and the A-fingerprint is **byte-identical** across the cold job and
every warm job. The cold event is therefore attributable to `b_identity` moving: not toolchain
drift, not a recipe edit.

`b_identity` is the sorted digest of a `src-universe` hash over `src/**` (excluding
`src/generated/*`) plus 17 fixed files
(`.github/actions/setup-axiom-toolchain/action.yml:334-363`); `.github` is excluded. PR #569 (merge
commit `7090fc1f`, the batch head) changed `src/cli/action_plan_cli.nim` and
`config/trusted_checker_closure.json`. The first is inside the `src-universe` digest; the second is
not one of the 17 fixed files. The identity moved because of the `src/` file - **PR #569 changed
the Nim compile closure, which moves `b-identity`.**

Counter-example, load-bearing: **PR #566 changed only `Makefile`** (merge commit `b476d783`,
2026-11-29T06:51:46Z) and the following `readiness-payload` job (`141260626069`) recorded
`B_RESTORE: exact-hit=true` on the unchanged identity `c95e7d51...`. `Makefile` is not in the
`b_identity` closure list; it participates in `recipe_hash` (`action.yml:371`). The two axes move
independently, and that is visible across days: the `recipe_hash` segment was `6555a5d8...` on
2026-11-28 (run `46157799584`) and `55f01930...` on 2026-11-29, while the A-fingerprint stayed
`4e29e677...` and `b_identity` stayed `c95e7d51...` across the `Makefile` change.

**Conclusion**: edits confined to `.github/workflows/**` do not cold this cache. The composite
action file itself is a key input through `script_hash = sha256(action.yml + nimble.lock)`
(`action.yml:253`), and that hash reaches the B key through the embedded `a_fp`. Only a change to
`src/**`, to one of the 17 fixed identity files, to that action file, or to one of the four recipe
files can move the key.

## §6. Duplicate compilation inside one batch

The same `make ci-compile -j4` ran three times in batch `46235824207`, all three against the same
missing key:

| job | step | duration s |
|---|---|---|
| `141261516098` `axiom-operational-slice` (producer) | Build the release verifier (ci-compile authority), 06:58:54 -> 07:01:04 | 130 |
| `141261515820` `static-gates` | Build the release verifier (ci-compile authority), 06:58:56 -> 07:00:30 | 94 |
| `141262585035` `readiness-payload` | inside supply verification, 07:03:18 -> 07:05:12 | 107 |
| | **total identical work in one batch** | **331** |

This is the real "CI accumulates" mechanism, and it is not "more checks". It is duplicated work
multiplied by cold events. On a warm batch the producer and `static-gates` still both compile, but
`readiness-payload` restores instead; one cold event converts partially overlapped work into a
third copy that lands directly on the batch's critical path.

## §7. Candidate ideas

### Idea 1 - RECOMMENDED, NOT LANDED: the producer uploads `bin/ax`; the payload downloads it

What: the `axiom-operational-slice` job already builds `bin/ax` through the release compile
authority and already uploads artifacts (`:284`, `:303`). Add `bin/ax` to that upload; replace the
cold-compile branch in `readiness-payload`'s supply verification with a download plus the same
provenance assertion.

Delta: 274 s -> ~167 s (274 - 107), i.e. **-92 to -102 s** net after 5-15 s of producer upload.

Verdict: recommended. Why it is safe:

- This is **not a trust relaxation**. The run manifest already binds the binary: `:189` computes
  `EXPECTED_BIN_SHA="$(sha256sum bin/ax ...)"` and `:211` asserts
  `manifest.binary.sha256 == EXPECTED_BIN_SHA` through the same `fail()` path. A downloaded binary
  that does not match fails closed exactly where a self-compiled one would.
- The required check set does not change. `readiness-verdict` is a **job id** with no `name:`
  override (`:715`), so the reported context is the id, and the ruleset's seven contexts stay
  seven.

The rotation cost of landing it is packaged in
[trust_surface_rotation_package_2026-11-29.md](trust_surface_rotation_package_2026-11-29.md),
together with the break-even threshold that decides whether to land it at all.

### Idea 2 - UNVERIFIED: seed the B cache before dispatch

What: have the publisher seed the batch's exact key ahead of the merge queue.

Counter-evidence: publisher run `46235800774` ran and succeeded, and the payload still missed. The
mechanical reason is stronger than any ordering argument: that publisher computed its key over head
`b476d783`, while the batch ran `7090fc1f`, and the two differ in `src/cli/action_plan_cli.nim` -
exactly a `b_identity` input. A publisher keyed off a different tree cannot warm this key,
regardless of when it finishes.

Verdict: unverified. Feasibility is unproven; the only available evidence counter-indicates it. Do
not claim it would work.

### Idea 3 - REJECTED: move the test suite into `static-gates`

What: relocate the 57 s readiness test suite into the already-parallel `static-gates` job.

Delta: measured saving **6 s**, and the number flips depending on the anchor - state both:

- against the producer job, `static-gates` has only **44 s** of slack (ends 07:01:56 vs the
  producer's 07:02:40), so a 57 s addition overruns that slack by 13 s and makes `static-gates`
  the new upstream bottleneck;
- against the end of the `readiness-verdict` chain there is ~320 s of slack (07:07:16 vs
  07:01:56), which is why the move is not catastrophic - merely almost worthless.

Verdict: rejected. A 57 s cost moved behind a 44 s slack buys 6 s of batch wall time and makes the
critical path depend on a job that is currently off it.

### Idea 4 - REJECTED, UNSAFE: parallelise the readiness test suite

What: shard the 57 s suite across workers.

Why it is unsafe, not merely slow: `tests/ci/test_readiness_verdict_mapping.nim` is stateful
against the checkout. It deletes a memo file and a log directory (`:90-92`), installs fixtures by
rewriting the **committed** `data/readiness/evidence` directory and restores it byte-exact after
every case (`:207-230`), then asserts a global "exactly one recorded gate invocation compiled the
E2E" count over `Work / "gate_logs"` (`:637-650`). Two shards would delete each other's memo and
read each other's log directory. Parallelising it is a data race, not a speedup.

Verdict: rejected. Any parallel form requires restructuring the fixtures into per-worker roots
first, a larger change than the 57 s it would buy.

### Idea 5 - REJECTED, BUDGET: split the job into a matrix

What: shard `readiness-payload` into parallel matrix legs.

Why: peak batch concurrency is already **19 of 20** slots. Any new job or leg adds concurrent
demand to a system with exactly one spare slot and triggers queue starvation (see §8).

Verdict: rejected on budget, not on merit.

## §8. Slot-budget invariant

```
build concurrency x peak jobs per batch <= concurrent job slots
1                 x 19                     <= 20        (one slot spare)
```

This is the invariant recorded in
[ci_batch_concurrency_2026-11-29.md](ci_batch_concurrency_2026-11-29.md) (`:17-18`). There is
**exactly one** free slot, and it is not available for a new job: it is the margin that absorbs
scheduler jitter and the queue's own rearm and probe runs, not headroom.

Warning: raising build concurrency to 2, or adding any 20th job to a batch, moves the system into
an overlapping regime immediately - `2 x 19` needs 38 slots. Once jobs overlap, the wall-clock
arithmetic in this document stops describing the system at all.

## §9. Why this matters for the 10-minute question

Warm batches land in the 5-6 minute range: today's warm `axiom-operational-slice` runs measured
274, 289, 291, 297, 303 and 331 s, with the `readiness-payload` job at 146-160 s. The 10-minute
budget is therefore **met in steady state**, with roughly 4-5 minutes of margin.

The 568 s observation was a **cold-cache outlier**, and it sits only 32 s inside the ceiling. So
the budget question is not "is the critical path too long" but two risks:

1. **Cold events.** One `src/**` change converts a 155 s job into a 274 s job and adds ~118 s to
   the batch. A cold event that coincides with an already-slow batch removes the entire margin.
2. **Batch overlap.** With 19 of 20 slots in use, an additional concurrent job does not make the
   batch slower - it makes the queue stop, and queue wait is not bounded by anything measured
   here.

## Not claimed

- **(a)** This is **one batch and one change class**. `46235824207` is a single `merge_group` run
  on a single head; the 331 s duplication and the +118.5 s cold excess are measured there and are
  not established as a rate.
- **(b)** **Per-target compile time is unrecoverable.** The recipe runs with `--hints:off` and
  emits no per-target timings; the log contains no lines across the 105 s compile window. Only the
  107 s aggregate is known, so no per-binary attribution is made.
- **(c)** **The cold path was not re-run** to confirm the -92..-102 s estimate. That estimate is
  arithmetic on the 107 s compile plus a 5-15 s upload, not a measurement of the modified
  workflow.
- **(d)** **Idea 2 was not tested**, only counter-indicated. No seeding experiment was run.
- **(e)** **No claim is made about `bsec-integrity`** or any other job. This document measures
  `readiness-payload` only.