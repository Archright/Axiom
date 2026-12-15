# CI fast lane 2: independent contract checks off the producer, pip fetch cache

Recorded on 2026-12-15 on the branch `ci/fast-lane-independent-tests-2026-12-15`,
which is based on `main` at `55a841ff68c8d0a23d53a41c6c6bbf35d5b0d1ff`.

## 1. What changed

Two independent changes, both placement/packaging only. Neither adds, removes,
or weakens a check, and neither touches a required context.

### 1.1 Four producer steps moved to the `readiness-tests` lane

`.github/workflows/axiom-operational-slice.yml` (trust-surface file, CONTROLLED
class). Four steps were removed from the producer job
`axiom-operational-slice` and re-added to the parallel sibling job
`readiness-tests` (`needs: []`, starts at t=0):

The four steps, what each one compiles, and the producer serial time each one
cost on run 49490294420:

- VS-0 admission aggregate fail-closed contract, which compiles the VS-0 test
  under the tests directory, cost 5 s.
- Observation-reuse contract (the L4 reader), which compiles the landing
  observe acceptance test, cost 3 s.
- Contract G2, which runs the ten unit tests behind the contract unit target,
  cost 33 s.
- VKD recovery unit leg, which compiles the VKD recover test, cost 31 s.

Together those four steps were 72 s of producer serial time.

Dependency verification (each one read, not assumed):

- None of the four reads a producer artifact. VS-0 reads only tracked workflow
  files; the L4 reader uses a stub `gh` and fixture artifacts in a temp dir; G2
  runs ten in-process unit tests; the VKD leg calls `cmdVkdRecover` in-process
  with `--max-targets 0` and seeds its own temp `AXIOM_STATE_DIR`.
- All four need `bin/ax` (the `tests/config.nims:8` compile guard, and VS-0/G2
  compile under `tests/`). `readiness-tests` already builds it through the same
  supply block the producer uses (S5 gate + `make ci-compile`), so no new
  prerequisite is introduced.
- VS-0 also needs `python3` + PyYAML, which the runner image provides; the step
  already asserted that with `python3 -c 'import yaml'`.
- The producer keeps every step that consumes the E2E run's output: the
  determinism ratchet, which reads the `.axiom/cache` directory and the proof
  state JSON under `logs/`; the fresh full-scope verdict, which reads the proof
  state JSON, the report JSON, and the failure observation JSON under the r5
  failure tree; the certificate alias; and PR-E2.

Enforcement is unchanged. `readiness-verdict` already asserted
`needs.readiness-tests.result == 'success'` by positive equality before this
change, so a failure in any of the four is still a red required check. The
required context set stays at seven.

### 1.2 pip download cache for the scancode shards

`.github/workflows/publication-integrity.yml`. `license-scan-shards` now
restores `~/.cache/pip` before the hash-pinned install and saves it after,
keyed on `hashFiles('tools/ci/requirements-scancode.txt')`.

The install still runs `--require-hashes`, `scancode --version` still runs, the
scan input is still `git ls-tree -r -l HEAD`, and the shard report is still
produced fresh. Only the network fetch is reused. A lock edit changes the key.

## 2. Measurement: the gain is bounded by the runner-up lane

18 distinct `merge_group` head SHAs were available in the workflow-runs API
window (2026-12-14T15:21Z .. 2026-12-15T07:41Z). For each batch the wall is the
latest `updated_at` minus the earliest `created_at` across all seven required
workflows' runs for that SHA.

| when (UTC) | head | wall | `axiom-operational-slice` | `admission-gate` | -72 s projection | gain |
|---|---|---|---|---|---|---|
| 12-14 15:21 | `c07e1025e3` | 410 | 395 | 410 | 410 | 0 |
| 12-14 15:28 | `50f903fbe4` | 365 | 365 | 339 | 339 | 26 |
| 12-14 17:22 | `10542fb53a` | 612 | 351 | 612 | 612 | 0 |
| 12-14 17:33 | `de8bcf50e4` | 402 | 402 | 335 | 335 | 67 |
| 12-14 17:40 | `702075d0c8` | 389 | 389 | 338 | 338 | 51 |
| 12-14 18:05 | `61c5587377` | 681 | 387 | 681 | 681 | 0 |
| 12-14 18:17 | `1ea694da4d` | 413 | 413 | 332 | 341 | 72 |
| 12-14 19:19 | `580191e3e0` | 414 | 414 | 365 | 365 | 49 |
| 12-14 19:28 | `58a2546506` | 434 | 434 | 312 | 362 | 72 |
| 12-14 20:05 | `7a48fc350c` | 391 | 391 | 317 | 319 | 72 |
| 12-14 20:34 | `3f49b03849` | 393 | 393 | 288 | 321 | 72 |
| 12-15 02:54 | `94c8408395` | 431 | 431 | 348 | 359 | 72 |
| 12-15 03:02 | `54191c3b51` | 390 | 390 | 328 | 328 | 62 |
| 12-15 03:24 | `0c3f29c57c` | 377 | 329 | 311 | 377 | 0 |
| 12-15 05:36 | `769832f5c8` | 552 | 335 | 552 | 552 | 0 |
| 12-15 05:56 | `f0c264acd5` | 335 | 335 | 314 | 314 | 21 |
| 12-15 07:16 | `60d0f3ecab` | 552 | 330 | 552 | 552 | 0 |
| 12-15 07:41 | `55a841ff68` | 324 | 324 | 320 | 320 | 4 |

- wall p50: **406 s** -> projected **350 s**
- median gain: **38 s** (not 72 s)
- gain is 0 in **5 of 18** batches, where `admission-gate` alone ran 552-681 s

The projection applies -72 s to the slice workflow only and then re-takes the
max over all workflows. It is a floor on the effect, not a prediction of the
next batch: it assumes the moved steps cost the same on the lane (they should,
the work is identical) and that no other workflow's timing moves.

**What this does not claim.** Per §5.4 of
`docs/spec/ci_admission_budget_contract.md`, an n=18 table cannot support a
fixed-bottleneck claim, and no absolute-number comparison is admissible. The
honest reading is: the slice chain was the pole in 13 of 18 batches, this
change shortens it, and `admission-gate` (floor ~311-320 s, tail 552-681 s) is
the next binding candidate. Any further slice-chain shortening alone will
return zero in a growing share of batches.

## 3. Local verification

- `bash -n` over every `run:` block of both edited workflows: **60 blocks, 0
  failures** (the `check-workflow-shell-syntax` gate's invariant).
- YAML parse with duplicate-key rejection (the VS-0 loader semantics): both
  files parse; `readiness-tests` has 11 steps and no `needs:`; the producer no
  longer carries any of the four step names; `readiness-verdict.needs` is
  unchanged at four.
- script-scan over added diff lines: the only non-ASCII characters added are
  U+2014 and U+00A7, both Unicode Script=Common, which
  `compliance/policy/script-scan-policy.yml` allows.
- nlid: no document prose was added that is in scope for a language verdict
  beyond the errata recorded here and in the two spec files; the repository's
  franc guard is `minimumLength 40` on normalized prose lines.

Not reproducible locally: the full workflow (Nim 2.2.8 here vs the pinned
2.2.10, no Lean/z3, ELF-only repo binaries). CI is the authority; this record
is updated from the first landed batch after merge.

## 4. Follow-up

1. Re-measure the wall and the pole owner on the batch that lands this change,
   and again at n>=20 before any claim about the effect.
2. `admission-gate` is the next binding candidate. Its six-stage chain is
   recorded in §5.5 of the budget contract; nothing in this change touches it.
3. The `readiness-tests` lane is now the longest parallel lane (~233 s
   projected). If it ever becomes the last finisher, split it into two lanes
   rather than adding work to it — the lane header records this.
