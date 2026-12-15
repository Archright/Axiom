# G1 warm nimcache gate pool: landing record (2026-12-16)

Nature: landing record for pull request 1297. The CI epoch record
(`ci_epoch_record_g1_warm_nimcache_pool_2026-12-16.md`) preceded the merge; this
document records what actually happened on landing and the first measured warm
runs.

Merge commit: `b156c011a4deca399ceeca791b6aed2f20aa86bb`.
Change commit: `0cfe5bf29cec5d94f634b3b83d90234e25fa1504`.

## 1. Merge path

The pull request passed all seven required contexts at head
`0cfe5bf29cec5d94f634b3b83d90234e25fa1504` and entered the merge queue at
position 1. The merge-group run (`49619548627` and its siblings) passed every
required context, including `admission-check`, which auto-admitted on
mismatch-only reasons as designed: both touched paths are trust-surface entries
and no producer pin rotated.

| Context | Result |
|---|---|
| `admission-check` | pass, auto-admitted on mismatch reasons only |
| `axiom-operational-slice` | pass |
| `bsec-integrity` | pass |
| `generation-acceptance` | pass |
| `publication-integrity` | pass |
| `readiness-verdict` | pass |
| `verify-trusted-writer-set` | pass |

## 2. Cache seeding

The design is save-on-main-push-only, so the merge-group run was cold by
construction and the main push immediately after the merge seeded the entry.

| Run | Event | Restore | Save |
|---|---|---|---|
| `49617123209` | pull_request | `Cache not found` | skipped (not a push) |
| `49619548627` | merge_group | `Cache not found` | skipped (not a push) |
| `49622179497` | push `main` | `Cache not found` | **`Cache saved with key`** |
| `49625859551` | push `main` (dispatch) | **`Cache restored from key`** | skipped (exact hit) |
| `49627958130` | push `main` (dispatch) | **`Cache restored from key`** | skipped (exact hit) |

Entry after seeding: `g1-warm-nimcache-v3-Linux-X64-698a0495...`, ref
`refs/heads/main`, 25.4 MB. Repository cache after landing: 29 entries, 2.87 GB
of the 10 GB limit, and exactly one entry whose key starts with
`g1-warm-nimcache` -- no duplicate accumulation per landing, which is what the
main-push-only write restriction was for.

## 3. Measured effect

The Gate 1 actor's own quiet interval, measured from `--- parallel fan-out:
g2g6g4 g1 ---` to `[PASS] g1` in the same job log. All five runs are
`axiom-operational-slice` producer jobs on ephemeral runners.

| Run | Event | Cache | Fan-out to `[PASS] g1` |
|---|---|---|---|
| `49617123209` | pull_request | cold | 304 s |
| `49619548627` | merge_group | cold | 426 s |
| `49622179497` | push `main` | cold (seeds) | 313 s |
| `49625859551` | push `main` | **warm** | **241 s** |
| `49627958130` | push `main` | **warm** | **201 s** |

Cold range on the same job and venue: 304 s and 313 s. Warm: 241 s and 201 s.
Delta: **-63 s and -112 s, or -21% and -36%**. The warm value is reproducible
(n=2) and both warm runs restored the same entry.

Two honest limits on this number:

1. `[PASS] g1` is emitted by the Makefile's report loop after `wait`
   (`Makefile:1042-1056`), so it is the fan-out's completion time, not Gate 1's
   own exit. The fan-out has two members (`g2g6g4 g1`), so this interval is
   bounded below by the slower of the two. The 241 s and 201 s figures are the
   fan-out, and the saving is attributable to the cut only because the other
   member is unchanged by this pull request.
2. One warm run at 201 s is faster than the other at 241 s, a 40 s spread that
   is runner variance, not a cache difference. The cold pair likewise straddle
   304 s and 313 s.

## 4. Whole-workflow effect, stated carefully

The `verify-contract` step times were 359 s (pull request, cold), 371 s (main
push, cold), and 300 s (main push, warm). These include the whole fan-out plus
the sequential buckets, so they move less proportionally than the Gate 1
interval and are reported only to show direction.

This cut cannot move the merge-queue wall by more than the pole allows. Measured
merge-group cohorts put `axiom-operational-slice` at 894 s, 1002 s, and 763 s
against next-pole views of 602 s and 352 s, so the achievable room before the
pole moves to `admission-gate` is about 290 s. The roughly 60-110 s observed here
sits inside that room, which means it is wall-clock visible, not a rounding
error.

## 5. What did not change

- Verification semantics: every gate still executed in all five runs, and all
  five runs passed. The cache only lets the Nim compiler reuse objects whose
  inputs are unchanged, inside the tool's own content-addressed worktree.
- No producer pin, required context, workflow path, ruleset, `ciEpochId`, or
  trust-surface manifest entry changed.
- No new writer: the save step is `actions/cache/save`, which the existing
  publisher workflow already demonstrated needs only `contents: read` and
  `actions: read`.

## 6. Residual observations carried forward

1. Gate 1's internal timings remain unmeasured. `make verify-contract` redirects
   each fan-out lane to `.verify-contract-logs/<lane>.log` and removes the
   directory afterwards, so `slot:`, `warm nimcache`, and `nimble build` lines
   from the tool never reach the run log. Instrumenting per-lane timing is now
   the prerequisite for any further Gate 1 work, and it is also the prerequisite
   for deciding between the remaining candidates.
2. The next pole is `admission-gate` at roughly 600 s. Moving it requires the
   trusted-writer-set rotation ceremony, which is a much larger change than this
   one and should be judged on its own evidence.
3. The `build/nimcache_pool` root was preserved from `git clean` by adding it to
   the exclusion list in the tool. Any future change that moves or renames that
   root must update the exclusion list, the copy-in path, the copy-out path, and
   the cache key closure together.
