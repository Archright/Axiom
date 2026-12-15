# G1 warm nimcache: merge-queue venue measurement (2026-12-16)

Nature: the measurement that the landing record
(`g1_warm_nimcache_pool_landing_2026-12-16.md`) could not make. That document
observed the cache only on `main` pushes, because the save is main-push-only by
design, and stated plainly that the merge-queue venue had not been measured.
This document closes that gap with one directly comparable pair.

Base commit: `4a5f133b2`.

## 1. Why this pair is comparable

Both runs are `axiom-operational-slice` producer jobs on ephemeral runners, at
the merge-queue venue, on the same workflow definition, with the same required
contexts. The only difference is whether the G1 warm nimcache entry existed yet.

| Run | When | Cache | Basis |
|---|---|---|---|
| `49619548627` | before #1297 landed | cold | no `g1-warm-nimcache` entry existed |
| `49637096551` | after #1297 and #1299 landed | **warm** | `Cache restored from key: g1-warm-nimcache-v3-...` |

## 2. Measured

| Interval | Cold | Warm | Delta |
|---|---|---|---|
| fan-out start to `[PASS] g1` | 426 s | **264 s** | **-162 s** (-38%) |
| whole producer job | 597 s | **441 s** | **-156 s** (-26%) |

Both intervals are read from the job log with timestamps, not estimated. The
fan-out interval starts at the `--- parallel fan-out: g2g6g4 g1 ---` line and
ends at `[PASS] g1`; the job interval is the job's own start and completion.

## 3. Interpretation, with the limits kept visible

This is the number that matters for the objective: the merge queue is the venue
whose wall clock governs landing, and it moved by 156 s of job time with one
warm cache entry.

Limits that must travel with the number:

1. **n=1 per side.** The cold side has a sibling at the same venue measuring
   426 s for the fan-out; the warm side currently has one run. Two warm `main`
   push runs measured 241 s and 201 s for the same fan-out interval, so 264 s at
   the merge-queue venue is consistent with, not better than, the main-push
   evidence. Treat 264 s as one draw from a distribution whose main-push centre
   is nearer 200-240 s.
2. **The interval is the two-member fan-out, not Gate 1 alone.**
   `Makefile:1042-1056` emits `[PASS] <lane>` after `wait`, so the interval is
   bounded below by the slower of `g2g6g4` and `g1`. The other member is
   untouched by this change, which is what licenses attributing the difference
   to Gate 1, but it does not make the interval a Gate 1-only measurement.
3. **Runner variance is real and large.** Cold measurements at this venue were
   426 s (merge queue) and 304 s / 313 s (pull request / main push). The warm
   measurements were 264 s (merge queue), 241 s, and 201 s (main push). The
   gap between the best cold and the worst warm is small relative to the gap
   between worst cold and best warm, but a single pair cannot rule out a lucky
   draw. The direction is consistent across three warm runs at two venues.

## 4. What this changes about the remaining work

The merge-queue producer is now 441 s, and the next-longest merge-group
workflow measured in the pre-landing cohorts was `admission-gate` at roughly
600 s, with a low observation of 352 s. That means the producer is no longer
obviously the pole, and the arithmetic of where the wall sits has shifted. The
honest consequences:

1. Any further Gate 1 work has to be justified against a 264 s fan-out whose
   other member is unmeasured, not against the 485 s figure that motivated this
   cut. Per-lane instrumentation inside the fan-out is now the first thing any
   further Gate 1 attempt needs, because without it a smaller Gate 1 cannot be
   distinguished from a slower `g2g6g4`.
2. The next actionable pole is `admission-gate`, and moving it needs the
   trusted-writer-set rotation ceremony. That is a different class of change:
   it rotates a producer pin and therefore opens a transition window, rather
   than only reusing compiled objects inside an existing lane.
3. Nothing here licenses skipping the `success()` guard on the save step or
   widening the save condition beyond main pushes. The one-entry invariant
   (exactly one `g1-warm-nimcache` entry, 25.4 MB, `refs/heads/main`) is what
   keeps this cut from consuming the cache budget that the A-layer toolchain
   restore depends on.

## 5. Reproducibility note

The nlid dimension initially failed pull request 1299 by classifying one table
row as Portuguese at confidence 1.0. The cause and the fix are recorded in that
pull request; the short form is that a block of added markdown lines
`| admission-check | pass (mismatch-only auto-admit) |` was misdetected, and
rewording the row to `pass, auto-admitted on mismatch reasons only` moved the
block to `eng`. A local port of `buildNlidBlocks` and `classifyNlid` reproduced
the gate's own counters exactly (`nonEnglish=1` before, `nonEnglish=0` and
`unknown=5` after), which is why the fix was made with confidence rather than by
guessing at wording.
