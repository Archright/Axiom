# PR-to-main lead-time: func-first proofs scope narrowing landing and observation (2026-12-25)

Date: 2026-12-25 (UTC). Repository: Archright/Axiom. All run ids, job ids, timestamps and durations below are read from the GitHub Actions runs, jobs, artifacts and logs of this repository, or from local WSL Nim 2.2.10 runs; none are estimated.

## 1. What landed

Pull request 1569 narrowed the func-first scoped-fallback classifier so a `proofs/` change no longer forces a full-tree oracle scan unless the changed file is an actual compile-time input of the `nim check` probes. It merged at 2026-12-24T21:39:10Z as merge commit `e7a2d89e4feb14943f15d90a1981934f039d912c` with PR head `9d47fec33`.

The change is in `tools/ci/func_first_gate.nim` (`scopedFallbackReason` and `computeAffectedScope`) and `tests/unit/func_first_gate_test.nim` only. Both are repository-surface PRODUCT paths and are not in `config/policy/trust_surface_manifest.json`, `config/policy/merge_admission.json` trustSurface, or `config/trusted_checker_closure.json` (the same shape as PR #1528). No workflow, action, policy, ruleset, or required-context changed.

The compile-time input audit of scanned `src` modules found only three compile-time readers of `proofs/` bytes: the two `staticRead` pins `proofs/proof_witness.json` and `proofs/lean-toolchain` in `src/core/proof/proof_witness_checker.nim`, and the `walkDir`/`readFile` Lean-source hash walk in the same module over `proofs/GateInvariants` and `proofs/GateInvariants.lean`. Those four path classes stay on the full-tree path. Every other `proofs/` file (the lake project, the IR extractors invoked via `lake env lean --run`, and the C shims) is consumed by the runtime Lean toolchain only and never feeds a `nim check` probe. A changed non-compile `proofs/` file follows the `docs/spec` rule: any scanned module whose code text names the changed file name (comments excluded) is added to the probed scope, and otherwise the affected scope is empty.

The judge is B-owned, so the PR #1569 oracle runs themselves executed the full-fallback path because `tools/ci/func_first_gate.nim` is in `ScopedFallbackExact`: PR venue run `51667118880` reported `scope_mode=full-fallback`, `fallback_reason=global-config-or-gate-change:tools/ci/func_first_gate.nim`, 1323 affected modules, PASS, and the job took 1021 s (the build-and-judge step 985 s); the merge_group run `51669793393` reported 759 s for the `func-first-oracle` job.

## 2. Before the change: proofs/ changes ran full-fallback

The Rust-lane pull requests that touch `proofs/IR/RustReferenceExtractor.lean` all ran the full-tree oracle fallback, measured from the check-run and job records:

- PR #1566 (head `5037ff43db`) `func-first-oracle` PR venue run `51645363702` took 1020 s and its merge_group runs took 1049 s (run `51648072940`) and 1010 s (run `51650801009`).
- PR #1562 (head `4a13a7d698`) took 585 s on the PR venue and 641 s (plus an earlier attempt of 1022 s) in merge_group.
- PR #1561 (head `88e14d206c`) took 595 s on the PR venue and 642 s (plus an earlier attempt of 1075 s) in merge_group.
- PR #1559 (head `8a01d11529`) took 572 s on the PR venue and 862 s (plus an earlier attempt of 991 s) in merge_group.

Local measurement on WSL (Nim 2.2.10, `--jobs 4` pinned to 4 CPUs, the same container cap as CI) with the patched release judge on the real PR #1566 archives (`d2f5de073` to `2769443a9`): `scope_mode=scoped`, 13 changed files, 37 affected modules, 37 base and candidate roots probed, PASS, wall 180.06 s. On the PR #1567 archives (`2769443a9` to `4d41d8e68`, docs/spec markdown): 13 affected modules, PASS, wall 84.59 s. The unit suite `tests/unit/func_first_gate_test.nim` passed 52 checks with 0 failures in 9.35 s.

## 3. After the change: observation on PR 1570

Pull request 1570 is a one-file documentation correction under `proofs/` (`proofs/Generated/README.md`, replacing the retired standalone bridge description with the live `defineIR` macro writer and the `lake_lib Generated` root facts). It is the post-merge observation PR for PR #1569. It merged at 2026-12-24T22:15:25Z as merge commit `487543b7bbfe0d834c1434e336261c4a479f742c`.

### PR venue (run `51674605939`, PR head `8bd40c38f`, PR head commit `124522935d`)

The `func-first-oracle` job (`159735003440`) ran from 22:01:02Z to 22:02:37Z (95 s), with the build-and-judge step taking 52 s. Its evidence artifact records `venue=pull_request`, `candidate_sha` prefix `124522935d`, `scope_mode=scoped`, `fallback_reason` empty, `changed_files` equal to `proofs/Generated/README.md`, and `affected_modules` equal to the five modules whose code text names `README.md` through the reverse import closure (`src/bin/ax.nim`, `src/cli/action_interpreter_cli.nim`, `src/cli/landing_cli.nim`, `src/cli/main.nim`, `src/cli/merge_cli.nim`), with verdict PASS.

### Merge group (run `51675791739`, merge commit `487543b7bb`)

The `func-first-oracle` job (`159738930664`) ran from 22:09:28Z to 22:11:26Z (118 s). Its evidence artifact records `venue=merge_group`, `scope_mode=scoped`, `fallback_reason` empty, the same single changed file, the same five affected modules, and verdict PASS.

The other merge-group job walls in run `51675791739` were 229 s for `axiom-operational-slice`, 318 s for `readiness-tests`, 186 s for `static-gates`, 218 s for `kani-c3-refutation`, 102 s for `readiness-payload`, and 3 s for `readiness-verdict`. The admission-gate run `51675792097` completed success at 22:14:51Z and the merge landed at 22:15:25Z, 6 minutes after the merge group was created at 22:09:25Z.

### Comparison

For the same `proofs/` change class, the full-fallback oracle on PR #1566 took 1020 s (PR venue) and 1010 to 1049 s (merge group), while the narrowed classifier on PR #1570 took 95 s (PR venue) and 118 s (merge group). The critical path of the PR #1570 merge group moved off the oracle: the oracle finished at 22:11:26Z and the join `readiness-verdict` completed at 22:15:07Z, driven by `readiness-tests` and `readiness-payload`. The same shift is expected on the Rust-lane PRs that touch `proofs/IR/RustReferenceExtractor.lean` together with `src/` modules: their probe scope becomes the changed modules and the reverse import closure (for the PR #1566 pair, 37 modules instead of 1323).

## 4. Refutation results that shaped this slice

The optimisation plan was checked against Context7 official documentation (Nim `static`/`compileTime`, GitHub Actions cache scope and `merge_group`), parallel read-only subagents, and local WSL experiments. The results that changed the plan:

- **The merge-group pole is the oracle, not the candidate build.** Across six merge-group workflows the last required context is `readiness-verdict`. On code PRs the `func-first-oracle` full-fallback dominates (582 to 751 s before PR #1566, 1010 to 1049 s on PR #1566), while `candidate-build-arm` takes 216 s inside admission-gate only. On documentation-only PRs `readiness-tests` (312 s) followed by `readiness-payload` (124 s) is the pole.
- **Gateway Make `-j4` parallelisation fails as proposed.** The current recipe runs its eight compiles serially inside one recipe, so `make gateway-binaries -j4` measured 50.97 s with no gain. Splitting it into eight targets under `-j4` hit shared `build/nimcache/release` contention and failed linking with `undefined reference` (exit 2). Per-target `--nimcache` separation changes the flags, and `ci/checker.mk` is a closure member and CONTROLLED path that would need an ADR amendment. Deferred.
- **The nimcache accelerator works but is not a safe first slice.** Restoring an 88 MB `ci-compile/ax` cache at the same absolute path reduced the `nim c` step from 116 s cold to 19 to 24 s warm (measured repeatedly, including after edits to `merge_cli.nim`, `axiom_engine.nim`, `decision_algebra.nim` and `build_env.nim`). However the project absolute path is embedded in every generated `.c` header so a cache restored at a different path recompiles everything; whether actions/cache preserves sub-second mtimes is unverified; the repository cache store is saturated at 107 entries and 10.78 GB against the 10 GiB cap, so adding 89 to 119 MB entries forces LRU eviction; and `ci-cache-publisher.yml` and `runner-pool-acceptance.yml` are trust-surface paths that require TWS pin rotation and Worker ceremony. Deferred to its own slice.
- **ROT_ALLOWLIST preflight does not apply at the PR venue.** The PR venue (`admission-gate-v2.yml` to `admission-check.yml`) runs only the static preflight comparison and never executes `ax merge --dry-run`; `--preflight` is not called by the workflow and requires three derived line files that the PR venue does not have. Changing `admission-check.yml` would rotate the trust-surface workflow, `trustedAdmissionWorkflowSha`, and the epoch pin together. Out of scope.
- **`nim check` probes have no reusable build cache.** A `nim check` run produces only `.sha1` dependency files in its `--nimcache`, no `.c` or `.o`; a warm cache measured 7.96 s versus 7.71 s cold. Full-src `--jobs 16` measured 349 s and 4 CPU `--jobs 4` measured 710 s.

## 5. Trust surface and residuals

No file under `.github/actions/setup-axiom-toolchain` changed, so no TWS producer pin rotation, Worker transition deploy, or cleanup was required; `ci-cache-publisher.yml` `TOOLCHAIN_PIN` was unchanged. Neither PR changed closure membership or a trust-surface path.

Residual items that remain open and are not claimed as done here: the nimcache accelerator slice with a verified mtime policy and a cache-store budget; the Make DAG parallelisation with per-target nimcache and its ADR amendment; `readiness-tests` splitting on documentation-only PRs; and the PR venue `proofs/` change class for `proofs/GateInvariants/**` and `proofs/lakefile.lean` / `proofs/lake-manifest.json` remains full-scope by design or by code-text seeding.
