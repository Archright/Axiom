# CI epoch record: G1 warm nimcache gate pool (2026-12-16)

Nature: AGENTS.md section 2.5 CI epoch record for one cache-composition change
inside the G1 isolation lane. The required context names, workflow paths,
producers, ruleset, `ciEpochId`, production execution pin, and trust-surface
manifest path list do not change. No trusted producer pin rotates: the two
touched files are trust-surface paths, so the merge-group comparison reports
`mismatch:<path>` only and the App auto-admits.

Work branch: `perf/g1-warm-nimcache-pool-2026-12-16`, based on `main` at
`05362c6e81d14ff7e7cd25b725afd0fccf6fccf9`.

## 1. FREEZE (step 1)

The freeze tag is `ci-frozen-2026-12-16-g1-warm-nimcache-pool-pre`, an annotated
tag. Its tag object is `1f32b0d7a58af33775edd68a8271fec2b60aa0ee` and its
peeled target is the branch base `05362c6e81d14ff7e7cd25b725afd0fccf6fccf9`.

The frozen input blobs at that commit:

| Path | Blob |
|---|---|
| `tools/local_purity_check.nim` | `a08944dd35994ba714f5f47d3186474430f2bbb9` |
| `.github/workflows/axiom-operational-slice.yml` | `75c1d548035fc9c7f55d645931945244df4204dd` |
| `config/policy/trust_surface_manifest.json` | `aa3a226ad1cf837f7b662896a7661c04aaf3fa40` |
| `config/policy/epoch_manifest.json` | `68606af5209e0f4e4932e3cda79601eab0bac77a` |

The rollback basis is the two blobs above; reverting them restores the exact
prior behaviour with no state to unwind, because the change adds no new writer
and no new authority.

## 2. Subject

`tools/local_purity_check.nim` persists a warm nimcache unit per content stamp
(`~/.cache/axiom/purity-nimcache/units/<stamp>`). It copied in and out only
`build/nimcache`. Two defects made a nominally warm run pay a cold price:

1. **The gate pool was never in the unit.** `bin/build_all_gates --release`
   compiles every gate runner into `build/nimcache_pool` (a separate root,
   `tools/process_pool.nim:71-77`, `tools/build_all_gates.nim:52`). The unit
   carried `nimcache/` and nothing else, so every run rebuilt all gates from
   source even on a stamp match.
2. **The pool was deleted before it could ever be copied out.** The worktree
   sync used `git clean -ffdx -e build/nimcache -e .axiom/cache -e proofs/.lake`.
   `build/nimcache_pool` was not in that exclusion list, so `git clean` removed
   it on every run. Measured directly in this workspace: with the three-entry
   list, `git clean -ffdxn` printed `Would remove build/nimcache_pool/`.

The pool is required, not optional: `src/cli/main.nim`'s import closure reaches
`src/verification/semantic_set_derivation.nim`, which imports
`src/gate/static_gate_scanner.nim`, whose `static` block `staticRead`s every
gate file named by `config/gates.manifest.toml` and calls `error()` when one is
missing (`src/gate/static_gate_scanner.nim:60,91-93`). A fresh worktree
therefore cannot compile the engine without the gate paths existing, and
`nimble build` produces them through that scanner path.

## 3. Change

Three edits in `tools/local_purity_check.nim`, one restore/save pair in the
workflow.

| Locus | Change |
|---|---|
| `WarmCacheVersion` | `warm-nimcache-v2` to `warm-nimcache-v3`. The version is a `slotStamp` input, so every v2 unit is cold by construction and can never be mistaken for a v3 unit. |
| worktree sync | exclusion list gains `build/nimcache_pool` |
| copy-in | restores `nimcache_pool/` when present; a unit without it is a cold pool, never a wrong result |
| copy-out | persists `nimcache_pool/` when the run produced one |
| `alreadyPublished` | now requires the pool when the run has one, so an earlier pool-less unit is not treated as complete |
| promote (`cRename`) failure | distinguishes a concurrent identical publish from an incomplete same-stamp unit and repairs the latter by replacing it, instead of discarding the pool just built |
| `active` symlink flip | runs on a fresh publish and on a repair, so a repaired unit is actually selected next run |

Workflow (`.github/workflows/axiom-operational-slice.yml`, producer job):

| Step | Authority |
|---|---|
| `Restore the G1 warm nimcache` | every run (reader) |
| `Save the G1 warm nimcache (main pushes only)` | `success() && github.event_name == 'push' && github.ref == 'refs/heads/main'` and no exact hit |

Write authority is main-push only because the Actions cache scopes an entry to
the ref that created it: a `pull_request` or `merge_group` entry is invisible to
every other ref and would accumulate one duplicate per landing. Saving on `main`
makes every PR and merge-group run a reader of one stable entry, which is the
direction `docs/spec/ci_admission_budget_contract.md` R4 permits (a PR may
restore the default-branch cache; evidence must never ride it).

The save uses `success()`, not `always()`: a timed-out run can be killed between
the engine copy and the pool copy, and only a fully passing run should publish.

## 4. Key identity

The cache key is the tool's own `SlotInputFiles` closure plus the toolchain
provisioning body:

```
g1-warm-nimcache-v3-<os>-<arch>-hashFiles(
  nimble.lock, config.nims, config/lint.nims, config/strict.nims, axiom.nimble,
  tools/hermetic_build.nim, src/gate/topology_spec.nim,
  config/gates.manifest.toml, src/generated/build_env.nim.default,
  tools/local_purity_check.nim, tools/invariant_mutation_harness.sh, Makefile,
  .github/actions/setup-axiom-toolchain/action.yml)
```

Twelve of the thirteen entries are byte-identical to `SlotInputFiles`
(`tools/local_purity_check.nim:109-115`), verified by set comparison. The
thirteenth, `setup-axiom-toolchain/action.yml`, is load-bearing: the slot stamp
binds the `nim --version` line observed at run time, but a cache key cannot
observe that. A same-key entry can never be re-saved ("cache entry already
exists"), so on a Nim upgrade the run would restore a unit its stamp rejects,
build cold, publish a new-stamp unit, and then skip the save -- permanently cold.
Hashing the action body, which carries the `nim-version` input default
(`action.yml:207-214`), rotates the key whenever toolchain identity changes.

## 5. Correctness argument

The cache is a compiler cache only; it carries no verdict.

- A unit is honoured only when its stored stamp equals the stamp this run
  re-derives from live file contents, the live `nim --version` line, and the
  cache version. Any drift means cold.
- The pool is a Nim `--nimcache` directory per module
  (`tools/process_pool.nim:184`). `build_all_gates` still invokes `nim c` for
  every gate; the cache only lets the compiler skip regenerating objects it can
  prove are unchanged.
- Measured in this workspace: with a restored nimcache, editing the source
  caused a recompile and the binary printed the new value (`2`), so a stale
  object cannot survive a source change.

## 6. Blast radius and non-goals

- Only the G1 actor's private worktree is affected. G2/G6G4/G7 compile in the
  main checkout under `build/nimcache-verify-contract/**`, unchanged.
- The `purity-check` slot directory itself is deliberately NOT cached: it is a
  registered git worktree whose `.git` pointer file is an absolute path into the
  runner's repository copy, so restoring it on another runner is a stale
  worktree, not a cache.
- No durability guarantee: a missing or evicted entry costs a cold build and
  nothing else (the O1 protocol's F4 non-goal).

## 7. Cache budget precondition

Measured before this change: `active_caches_size_in_bytes = 9621153394` of the
default 10 GB repository limit, 37 entries. Duplicate and dead entries were
reclaimed first (11 entries, 6.21 GB), taking the repository to 2.80 GB / 27
entries with 7.20 GB free, so this entry does not evict an A-layer toolchain
payload. The reintroduced duplicates were 3x and 4x copies of the same key under
different refs; the dead family was `axiom-a-Linux-<...>` (no `RUNNER_ARCH`
segment), which the current keygen can never request again -- verified from a
live restore log, where the requested key was
`axiom-a-Linux-X64-...` with `exact-hit=true` (`action.yml:342` fails closed on
an unknown or unset `RUNNER_ARCH`, so the arch-less form is unreachable).

## 8. What does not change

- Required contexts: the same seven.
- `config/policy/epoch_manifest.json`, `config/policy/merge_admission.json`,
  `config/trusted_writer_set.json`, `config/repository_surface.json`: untouched.
- TWS producer pins: untouched. `setup-axiom-toolchain/action.yml` is read by
  the cache key but not modified, so no rotation and no transition window.
- Verification semantics: every gate still executes; only redundant compilation
  inside the isolation worktree is skipped.

## 9. Scope boundary

Measured limits of this cut:

1. The G1 lane's per-lane duration was never measured. The Makefile fan-out
   reports `[PASS] g1` and `[PASS] g2g6g4` in the same second because the report
   loop runs after `wait` (`Makefile:1042-1056`), so per-lane timings do not
   exist in the logs. Any claim about G1's exact share of the 485 s fan-out is
   an estimate, not a measurement.
2. The observable upper bound of any G1 cut is the cohort wall minus the next
   pole. Measured merge-group cohorts: 894 s, 1002 s, 763 s for
   `axiom-operational-slice` versus 602 s, 352 s (and the third cohort's
   `admission-gate`) for the next-longest workflow. Below that floor this cut
   cannot move the wall; the pole moves to `admission-gate`.
3. Runners are ephemeral JIT, so `~/.cache` does not survive between jobs. The
   Actions cache is the only carrier, which is why the workflow wiring is part
   of this change rather than a local-only improvement.
