# Warm ci-compile nimcache landing and observation (2026-12-25)

Nature: landing record and first observation for pull request 1581. It adds a
default-branch GitHub Actions compiler cache for the x64 `ci-compile` Nim
nimcache to `axiom-operational-slice.yml` and seeds it from `main` pushes only.

All run ids, job ids, step timestamps, durations and cache store numbers below
are read from the GitHub Actions runs, jobs, logs and caches API of this
repository, or from local WSL Nim 2.2.10 measurements; none are estimated.

## 1. What landed

Pull request 1581 merged at 2026-12-25T04:51:06Z as merge commit
`ac24799cbaf96b27c1293664d51355d20a9d48d2`. Its change commit is
`c57a52140568d172c7b32e3d14cc3c34742561fd` and it edits one file,
`.github/workflows/axiom-operational-slice.yml` (107 insertions, 6 deletions).

The change adds a compiler cache around `make ci-compile -j4` in the four x64
jobs that compile the release verifier:

- `producer` (`axiom-operational-slice`), `static-gates`, `readiness-tests`
  and `kani-c3-refutation` each restore the cache before the
  `Build the release verifier (ci-compile authority)` step;
- the cache key is the toolchain A-key from `setup-axiom-toolchain`
  (`steps.setup-tc.outputs.a-key`), prefixed `axiom-ci-nimcache-v1-`, and the
  restore is exact-key only with no `restore-keys` (J3 judgement 3.5);
- after a restore hit, a one-line step touches every restored `.o` file so the
  reuse decision does not depend on whether the cache transport preserved
  sub-second mtimes;
- only the `producer` job saves, and only on `push` to `refs/heads/main`, after
  `make ci-compile` succeeds, and never on an exact hit;
- the S5 cold-branch purge keeps `build/nimcache/ci-compile` and removes only
  its siblings, because the cache is a pure compiler cache (J3 acceleration,
  never evidence, never a verdict input);
- the `kani-c3-refutation` toolchain step gained `id: setup-tc` so the key
  expression resolves; that job has no S5 gate step and therefore always runs
  `make ci-compile`.

No action body, policy, closure membership or required context changed.
`axiom-operational-slice.yml` is a plain trust-surface manifest path, so
`admission-check` auto-admitted on a `mismatch:` reason only (ADR-0054 section
4). The merge-group `admission-check` run `51725266200` completed success and
the PR landed through the native merge queue.

## 2. Local measurement before landing

The change was measured on WSL Nim 2.2.10 with `AXIOM_HERMETIC_BUILDING=1`
and `make ci-compile -j4`, in a git-initialized tree at a fixed absolute path
so the path-bound generated C headers matched:

- A cache restored at a different absolute path recompiled 864 of 864 objects
  and saved nothing (130 s), which is why the runner's fixed checkout path
  matters.
- At the same absolute path, a cold run took 124 to 133 s, a candidate tree
  with a Rust-lane delta took 125 to 146 s cold, and a warm run took 33 to 42 s
  with 9 to 25 of 864 objects recompiled.
- Noise control: a rebuild with only the cache archive restored recompiled 17
  to 25 objects; touching restored `.o` files reduced that to 9 to 13.
- Correctness: a semantic edit in `src/cli/main.nim` (a marker string in the
  `--version` output) reached `bin/ax --version` after a warm build, and
  `bin/ax --check-provenance` reported `AXIOM_PROVENANCE: OK` (embedded
  BuildSourceHash equals the live source tree).
- Fail-closed: overwriting an arbitrary cached `.o` with garbage made
  `make ci-compile` fail at link with exit code 2; the stale object was not
  silently accepted.

The mechanism is Nim's own incremental rule: `shouldRecompile`
(`compiler/cgen.nim`) regenerates each module's `.c` and byte-compares it with
the existing file; only when the bytes are equal does the `.o` mtime decide.
`extccomp.addExternalFileToCompile` additionally checks a `.sha1` footprint of
the C file bytes, platform, compiler version and compile command.

## 3. Observation after landing

### 3.1 Pull request venue before the seed (run 51723703274)

On PR 1581 itself the cache did not exist yet, so all four jobs logged
`Cache not found for input keys` (a cold miss, identical to the old behavior).
Because the change is workflow-only, the candidate tree's compile-input
closure matched the seeded B-layer entry, so the S5 gate was eligible in the
three jobs that have it and their build steps took 6 to 7 s without
recompiling. `kani-c3-refutation` has no S5 gate and paid a cold compile of
119 s. No job saved on this venue.

### 3.2 Seed on the main push (run 51727395485, ac24799cb)

The `producer` job restored with a miss at 04:51:47Z, built in 7 s (S5 B-layer
reuse), and saved at 04:51:55Z to 04:51:56Z: `Cache saved with key:
axiom-ci-nimcache-v1-...71fe67`. The caches API shows one entry, 16,268,968
bytes compressed, created 04:51:56Z, ref `refs/heads/main`.

The same run's `readiness-tests` job started later and restored the entry at
04:52:04Z (`Cache restored from key: ...71fe67`), eight seconds after the
save finished, and its build step took 7 s. The `static-gates` and
`kani-c3-refutation` restores in the same run had already executed at 04:51:51Z
and 04:51:52Z, before the save completed, so they missed and ran their cold
paths (6 s via S5 reuse and 103 s compile respectively).

### 3.3 Merge group before any later push (run 51727397472, 08ad50113b)

The first merge-group run that restored after the seed was PR 1582's queue
entry. Its `producer` job restored at 04:52:11Z (hit) and built in 9 s; its
`readiness-tests` job restored at 04:52:18Z (hit) and built in 9 s. The
`static-gates` restore at 04:51:43Z and the `kani-c3-refutation` restore at
04:51:48Z ran before the save finished at 04:51:56Z and missed; the kani job
compiled for 131 s. This is a same-minute race between the seed push and the
queue entry, not a miss on a warm store; the next push below resolves it.

### 3.4 Next main push (run 51728408199, 08ad50113b)

On the push for merge commit 08ad50113b all four jobs restored the entry
(restore steps 05:00:27Z to 05:00:45Z, hit in every job) and the save step was
skipped because the key already existed:

The restore step took 2 seconds and the build step took 6 seconds in the
producer job, whose job wall was 234 seconds. The readiness-tests job restored
in 2 seconds, built in 7 seconds and ran 261 seconds overall. The static-gates
job restored in 3 seconds, built in 6 seconds and ran 143 seconds. The
kani-c3-refutation job restored instantly, built in 40 seconds and ran 120
seconds.

The kani build step fell from 103 s on the seed push and 131 s on merge group
1582 to 40 s on this warm push, and its job wall fell from 186 s and 222 s to
120 s. This is the first direct cold-to-warm pair for a job that cannot skip
the compile: the same code path, the same tree change class, one cache hit.

### 3.5 Cold build step times before the change

For the same four jobs on code pull requests before the cache existed, run
51697783720 (PR 1575) paid 139 s in the producer, 111 s in static-gates, 143 s
in readiness-tests and 133 s in kani. Run 51703424548 (PR 1576) paid 103 s,
102 s, 131 s and 113 s in the same four jobs respectively.

On the merge-group venue, run 51704445628 (PR 1576) paid 6 s, 6 s and 7 s in
the three S5 reuse jobs and 141 s in kani. Run 51725265859 (PR 1581) paid 6 s,
7 s and 10 s in those jobs and 100 s in kani.

The producer, static-gates and readiness-tests cold numbers above are the B
layer misses those jobs paid before the change (each S5 gate logged
`S5 COLD BUILD - verified supply absent`), and the kani numbers are its
compile because it never had the S5 skip.

## 4. What moved and what did not

- **Kani lane.** The only job that compiles unconditionally now lands at
  about 40 s warm versus 100 to 141 s cold for the same change class,
  measured on the 08ad50113b push.
- **Merge-group admission-gate wall.** It was 415 s and 452 s before this
  change (runs `51698975522` and `51704446036`) and measured 333 s and 485 s
  on runs `51725266200` and `51727397691` after it. The spread comes from the
  arm64 `candidate-build-arm` leg (158 to 217 s) and the x64 shard tail, both
  untouched by this key, so no admission-gate improvement is claimed here.
- **PR venue wall.** PR 1581 itself is not comparable because a workflow edit
  puts `func-first-oracle` on the full-fallback path (1003 s merge group);
  the producer to readiness-payload chain on code PRs still has to be
  re-measured on the next code PR that runs after the seed.
- **Extra download on reuse.** The restore step runs on every job so an exact
  hit is observed and the save stays single-flight; on an S5 reuse job that
  costs 0 to 3 s for a 16 MB entry.

## 5. Cache store budget

The store held 106 entries totaling 9.97 GiB before the seed against the
10 GiB default repository limit. The new entry is 16.27 MB compressed (the
uncompressed `build/nimcache/ci-compile` tree in the ci-bootstrap artifact is
about 102 MB). It is keyed by the toolchain A-key, which changes only when
`action.yml`, `nimble.lock`, OS/arch or the compiler fingerprint changes, so
one entry serves every tree in a toolchain generation and is never re-saved
on a hit. The next toolchain rotation adds one more entry and leaves old ones
to normal LRU eviction.

## 6. Trust surface and residuals

No file under `.github/actions/setup-axiom-toolchain` changed, so no TWS
producer pin rotation or Worker deployment was needed;
`ci-cache-publisher.yml` `TOOLCHAIN_PIN` was unchanged. The only touched path
is a plain trust-surface manifest path with `mismatch:`-only reporting.

Residual items that remain open and are not claimed as done here:

1. The arm64 `candidate-build-arm` leg still misses the B layer on merge-group
   candidates (217 s on run 51727397691, 158 to 215 s across recent runs). It
   is the admission-gate pole and lives in the pinned
   `runner-pool-acceptance.yml` callee; a pin rotation is its own slice.
2. The G1 `local_purity_check.nim` warm cache regression from commit 9d5382e51
   remains: the restore key `g1-warm-nimcache-v3-Linux-X64-...` is a miss and
   the save reports `Path Validation Error` because copy-out is skipped when
   the prebuilt verifier is used. It costs the G1 lane about 100 s of cold
   oracle compiles per producer run (exec step 112 s on run 51727395485).
3. The x64 producer to readiness-payload chain and the readiness decision
   suite (141 to 206 s) were not shortened by this slice; they are the next
   PR-venue pole.
4. The gateway binaries are still compiled serially; splitting the recipe
   under `-j4` hits shared nimcache contention and needs per-target caches
   plus a closure/ADR amendment.
