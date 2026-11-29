# Dev loop baseline — 2026-11-29

> **Purpose**: Pin the measured cost of the local edit → verify loop on `origin/main`
> (`63e19a33`), then show which harness-imposed costs were removed and prove the
> removal is real on the same host. Every number here was executed on this host;
> nothing is carried over from an older benchmark document.
> **Scope**: local only. No CI workflow, required context, gate, verdict, closure
> authority, or `AGENTS.md` was changed. Machine record:
> `data/benchmarks/dev_loop_2026-11-29.json`.
> **Host**: Ubuntu-24.04 (WSL2), 16 cores, Nim 2.2.10, GNU Make 4.3, Lean 4.33.0,
> Z3 4.13.3, Rust installed. Worktree `/home/wintr/wt-accel`, branch
> `workstream/dev-speed-accel`.

---

## 1. Result

| Scenario | Before | After | Delta |
|---|---|---|---|
| `make build` cold → warm | 162.5 s → 24.2 s | (unchanged) | already correct — see §3 |
| `make test-fast` unit loop (80 units) | **283.6 s** (wipe every run) | **100.3 s** (cache retained) | **−180 s / −63.6 %** |
| `make test-gateway-fast` single test, warm | 31.9 s | **0.47 s** | **−31.4 s / −98.5 %** |
| landing lane (13 gateway tests), warm | n/a (recompiled lane products every call) | **21.2 s**, cache 13/13 | warm floor is test execution, not compilation |

The single most important structural fact: **the compiler's own incremental
reuse already works.** What made the loop slow was three places where the
harness threw that reuse away.

## 2. What was actually wrong

Not "Nim recompiles everything", and not "the hermetic block wipes nimcache".

| # | Harness defect | Location (before) | Effect |
|---|---|---|---|
| 1 | Unit cache directory deleted before every run | `Makefile:1522` `rm -rf /tmp/opencode/ax-unittest-cache` | 80 units recompiled from zero each invocation: 283.6 s instead of 100.3 s |
| 2 | Gateway nimcache keyed on wall-clock time | `all_gateway_runner.nim:170` `runId = $int(epochTime())` | every run started from an empty per-job nimcache, so the compiler re-emitted and recompiled even when the binary cache already reported `compile queue=0 cached=N` |
| 3 | Gateway fast lane recompiled 3 products inline | `ci/checker.mk:601` three unconditional `nim c` lines | ~31 s of redundant compile on every warm invocation |
| 4 | Unit test binaries written outside the repo | `Makefile` `-o:/tmp/opencode/ax-ut<N>` | `resolveRepoRoot` derives its expectation from `currentSourcePath()`; a binary under `/tmp` resolves differently, so `test_nimtry_repo_root` failed for placement reasons, not code reasons |

Each fix delegates to a mechanism that already exists and is already trusted:
Nim's unchanged-module detection (§2 #1, #2), GNU make's timestamp graph (§2 #3,
the same idiom DEBT#457 used for `bin/ax`), and keeping generated outputs inside
`build/` (gitignored) so tree placement can never change a verdict (#4).

### 2.1 The make rules must not under-approximate their dependencies

Replacing three inline `nim c` calls with file targets only helps if make knows
when a rebuild is required. Declaring a single source file would make the
opposite error: `run_gate` imports `src/gate/lib`, `src/infrastructure` and
`src/core`, and `bin/nimtry` imports `src/core/*`, so a `src/` module change that
those imports pick up would leave the binary stale and let a *wrong verdict* be
produced from an unchanged-looking tree. A stale binary that skips work is a
correctness defect, not a speed win.

Both rules therefore depend on the whole `src` tree (`$(shell find src -name
'*.nim')`), an over-approximation: statting ~1.3k files costs microseconds, and
recompiling needlessly is merely slow. Verified by touching an unrelated module
(`src/core/results.nim`) and observing `make -n` re-arm the `run_gate` rule.

Both rules live in `ci/checker.mk`, not the root `Makefile`: that file is the
documented standalone form (`make -f ci/checker.mk <target>`) and the checker
closure resolves these products from it, so the rule must be reachable there. A
single definition also avoids a duplicate-recipe error.

## 3. Claims that were tested and refuted

These were live hypotheses in the acceleration plan. The measurements retire
them, and retiring them is why the slice is cheap: none of them required a
toolchain bump, a compiler flag, or a rotation.

1. **"Every build is forced cold because the hermetic block deletes
   `build/nimcache`."** False on the current tree. `config.nims:461` documents
   that the block never clears `build/nimcache`, and measured cold 162.5 s vs
   warm 24.2 s shows reuse happening. `docs/spec/local_dev_benchmark_2026_08_13.md`
   (2026-08-13) is stale on this point; the stale claim is registered as debt
   rather than silently corrected (see §6).
2. **"The next lever is `--incremental:on` or `--ic:on`."** Neither exists on
   the pinned toolchain: `nim 2.2.10 --fullhelp` exposes no `--incremental` and
   no `--ic`. The official incremental-compilation page (`doc/ic.md`) is Nim
   2.4-era, and `doc/advopt.txt` still labels `--incremental` "experimental".
   Removing the harness wipes recovered **more** than these flags promise, with
   none of the DEBT#457-class risk.
3. **"The `rm -rf` is needed for determinism."** It is not: recompilation is
   keyed on the parsed AST plus the generated `.nim.c` (which embeds the full C
   command line), so a source or flag change forces exactly the affected
   recompiles. `make clean-test-cache` remains available when a genuinely cold
   run is wanted.

## 4. Verification that the change is sound

- The warm landing-lane run reports `compile queue=0 cached=13` and the warm
  gateway-fast run reports `compile queue=0 cached=1`: the up-to-date path is
  taken, not merely faster.
- `test_nimtry_repo_root` flips from FAILED (binary under `/tmp`) to PASS
  (binary under `build/test-fast-out`) with no source change, confirming cause #4.
- All three touched paths were re-run after changes with `nim check` clean.

## 5. Pre-existing failures, proven not to be caused by this slice

Method: `git stash` all changes, re-run on the identical `origin/main` tree,
then `git stash pop`. All three reproduce without my changes:

| Test | Pre-existing cause |
|---|---|
| `tests/gateway/run_gate_feature_test.nim` | `bin/run_gate`'s nimtry step reports one new `SAFETY-proc-purity` violation at `src/cli/main.nim:53` that is not in the baseline |
| `tests/unit/test_rust_replay_adapter.nim` | Rust channel/replay probe expectations unmet on this host |
| `tests/unit/test_bug_verdict_projection.nim` | Lean parse-bound leg (`eaAgreed`) not satisfied on this host |

These are recorded, not fixed: scope is closed (§2.2), and fixing them would be
a separate workstream.

## 6. Authority accounting

| Path | Class | Change |
|---|---|---|
| `.githooks/**` | FROZEN | untouched |
| `Makefile`, `ci/checker.mk` | CONTROLLED | edited (cache-retention + make prerequisites) |
| `tests/gateway/all_gateway_runner.nim` | PRODUCT (+ checker-closure member at `config/trusted_checker_closure.json:4419`) | edited (stable nimcache, single tree-hash) |
| `config.nims`, `AGENTS.md`, `.github/workflows/**` | R / ABSOLUTE | untouched |

- **DEBT#457** is not violated: no `--usenimcache` reintroduction and no
  content-hash output suffix; the new make rules use stable `--out` names.
- `config/trusted_checker_closure.json` lists `all_gateway_runner.nim`, so the
  landing procedure must re-anchor the pin (`bin/reanchor_pin --write`). That is
  a value re-anchor under the existing rotation lane, not a new authority.

## 7. Not claimed

- No CI admission (`T_admission`) improvement is claimed. This slice never
  touches a required workflow or the merge queue.
- The warm floors reported here are single-host numbers; they are not a licence
  to compare against CI wall-clock quantities (different objects, different
  cohorts).
- No new gate, check, required context, metric, or public surface was added.
