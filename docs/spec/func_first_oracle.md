# `func`-First Oracle - Compiler-Authority `func`-First Ratchet

> Status: active (2026-12-19) - Scope: `src` (full source tree; default declared root `src`) - Judge: `tools/ci/func_first_gate.nim` - Baseline: `data/func_first_baseline.json` (schema v3)
> Parent policy: `AGENTS.md` section 0.2 (Ideal/Elegant/Fundamental/Deterministic), section 0.6 (`func` default + `{.raises: [].}`, `proc` only at I/O boundaries)

## 1. Why this gate exists

AGENTS.md section 0.6 requires source code to default to `func` and use `proc` only at I/O boundaries. The legacy nimtry purity/effect queries used text heuristics and a reverse-BFS call graph; they ignored annotations and effects, produced overload/name-based false positives, and could be bypassed by a marker. The six legacy heuristic rules (`SAFETY-proc-purity`, `PURITY-new-code-must-be-func`, `EFFECT-pragma-consistency`, `EFFECT-transitive-io`, `EFFECT-enforce-proc-purity`, `EFFECT-triple-annotation`) are retired from nimtry gating; the frozen query modules stay in the trusted closure, while `nimtry_cli.nim` filters those six rules out of findings.

The Nim compiler analyzes routine bodies and infers `tfNoSideEffect` and the `raises` list, exposing them through `std/effecttraits.hasNoSideEffects(sym)` and `getRaisesList(sym)`. Therefore the **single authority for judgment must be the compiler itself**, and its scope is the entire declared source root set (default: `src`). The oracle runs as a B-owned isolated lane: the judge binary, selftest, and baseline come from the trusted base tree B, the candidate tree is archived read-only and run in a network-disabled container.

## 2. Trust Fact

> A body-bearing `proc` declaration that the compiler proves side-effect free (`hasNoSideEffects == true`) must be declared `func`.

Leaving it as `proc` means a later edit that introduces a side effect is not rejected at the declaration. Declaring it `func` makes that edit a compile error at the declaration site - Ideal, language-native (Elegant), and requiring no exception list (Fundamental).

`func` does not imply `raises: []` (side-effect tracking and exception tracking are orthogonal). The oracle therefore reads both effects and judges them with separate rules. `{.cast(noSideEffect).}` and `{.error.}` poison stubs alter compiler judgment, so they are classified separately as well.

## 3. Rules (the complete set - no others)

| ID | Name | Condition | Attribution |
|----|------|-----------|-------------|
| R1 | `pure_proc_must_be_func` | symbol kind `nskProc`, body present, `hasNoSideEffects == true`, no `cast(noSideEffect)` in the body | tree-relative defining file (`defFile`) + routine name |
| R2 | `oracle_unjudgeable` | module probe compile failure (exit != 0), or a non-poison candidate name the compiler cannot type-check (`when compiles(auditOne(name))` false) | failing module (`module`) or candidate declaring file + `symbol:<name>` |
| R3 | `missing_raises_contract` | body present, `hasNoSideEffects == true`, compiler-inferred `getRaisesList` is non-empty, no explicit `raises` pragma on the declaration | defining file + routine name |
| R4 | `no_side_effect_escape` | `{.cast(noSideEffect).}` site not structurally approved by `core_purity_gate.escapeHatchApproved` (immediately preceding `## [SEE:` line AND minimal enclosing `func {.noSideEffect.}`) | file + `cast(noSideEffect)` |

In addition, a **negative compilation contract** (not a violation; anchored separately): `proc`/`func` poison stubs carrying an `{.error.}` pragma express the contract "using this symbol must fail to compile". They are anchored in `negative_contracts`. If an anchored poison stub becomes compilable (weakened contract), or an unanchored new poison stub is observed, the gate reports `negative_contract_changed`. A compiler-refused candidate that is not confirmed as a poison stub remains R2 (`symbol:<name>`) debt.

Source text is used only for:
- candidate routine name enumeration (`extractRoutineNames`: line-leading `proc`/`func` + identifier/backtick operator; `func` rows are included because of R3)
- `include` edge enumeration (include closure computation)
- `{.error.}` poison stub detection (`extractErrorStubNames`) and R4 cast position scanning (`findUnapprovedCasts`, reusing `core_purity_gate` approval logic)

Purity and raises verdicts never use source text, comments, pragma markers, whitelists, or call graphs. R1/R3 evidence comes exclusively from compiler probe output.

## 4. Judgment pipeline

1. **Scope declaration**: the scanned roots are explicit. Default is `["src"]`; `--scan-root <path>` is repeatable and recorded in the baseline as `scanned_roots` (sorted, deduplicated, relative paths only, `..` and absolute paths rejected). Every declared root must exist; an empty root set or missing root is INDETERMINATE. The scope is not inferred from git diff and cannot silently shrink.
2. **Module collection**: collect every `.nim` file under every declared root as a tree-relative path (forward slashes), deduplicated and sorted (filesystem iteration order never reaches output). Empty scan is indeterminate.
3. **Include graph**: parse top-level `include` statements (quoted form or comma list), resolving includer directory -> `src` -> `tools` -> root.
4. **Root selection**: fragments included by another module are excluded from standalone root probes. Their routines are audited inside the including module's probe and attributed to the fragment file via the compiler-reported definition site (`getImpl.lineInfoObj.filename`).
5. **Probe generation - every root, including zero-candidate roots**: emit one probe per root module. A root whose include closure has zero `proc`/`func` candidates still gets a probe that only `include`s it, checking module-level compile/import soundness (closes the zero-`proc` blind spot).
   - `import std/[macros, effecttraits, strutils]`
   - `macro auditOne(sym: typed)`: for each symbol (or symbol choice) emits one 9-field `AXIOM_FUNC_FIRST\t...` row with `getImpl`, `lineInfoObj`, body presence, `hasNoSideEffects(s)`, `getRaisesList(s)` (comma list), declaration `raises` pragma state (`none`/`empty`/`nonempty`), and whether the body contains `cast(noSideEffect)` (`nseCast`).
   - `macro auditSkip(name: untyped)`: emits `AXIOM_FUNC_FIRST_SKIP\t<name>` when `compiles(auditOne(name))` is false.
   - `include "<absolute target path>"` (relative path from probe directory).
   - For each candidate name: `when declared(\`name\`): when compiles(auditOne(\`name\`)): auditOne(\`name\`) else: auditSkip(\`name\`)`.
6. **Compiler probe execution**: `nim check` with fixed flags:
   `--hints:off --warnings:off --warningAsError:off --skipParentCfg --skipProjCfg --skipUserCfg --styleCheck:off --errorMax:20 --experimental:caseStmtMacros --maxLoopIterationsVM:100000000 --threads:on --mm:arc -d:ssl --path:<tree> --path:<tree>/src --path:<tree>/tools -d:AXIOM_ENFORCE_GATE_PRAGMAS=1 -d:axiomProjectPath=<tree> --import:core/lint/discard_result_linter --nimcache:<probeDir>` plus the toolchain root and pinned nimble package paths plus `--path:<target directory>`.
   In check mode the baseline is loaded before any candidate probe runs. Module sources are snapshotted before probing; R4 scans that snapshot and the tree digest plus baseline bytes are verified unchanged after probes (a change is INDETERMINATE).
   `--jobs` (default `min(8, CPU count)`) and `--timeout` (default 180000 ms) affect parallelism only; results are sorted independently of completion order. A probe timeout names the offending module in the INDETERMINATE message.
7. **Classification**:
   - Probe success: `rowsToViolations` considers only rows whose defining file belongs to the probe's include closure and that have a body. `nseCast` rows are excluded from R1/R3 (escape hatches are never laundered into `func`). `nskProc && noSE` -> R1. `noSE && raises non-empty && raisesPragma == "none"` -> R3.
   - Probe failure: R2 (`module`).
   - Skipped candidate: `errorStubs` member -> `NegativeContract`; otherwise R2 (`symbol:<name>`).
   - Probe stdout validation: candidate compile-time code runs in the compiler process and may echo to stdout, so every oracle-prefixed line must name an expected candidate, carry a valid row shape, and never mark one candidate both judged and skipped. Any violation makes the run INDETERMINATE instead of trusting the output.
   - R4: `findUnapprovedCasts` scans every collected module source (count per-file unapproved `cast(noSideEffect)` sites).
8. **Declaration coverage**: every enumerated candidate declaration is accounted for in `declaration_coverage`:
   - `enumerated`: sum of candidate names across root include closures
   - `judged`: distinct candidates with at least one compiler oracle row
   - `poison_contracts`: candidates skipped because they are `{.error.}` stubs
   - `unjudged`: candidates in failed root probes, non-poison skipped candidates, and enumerated candidates absent from both rows and skip rows (for example declarations in inactive `when` branches)
   - `coverage_permille`: `judged * 1000 / enumerated` (1000 when `enumerated == 0`)
   Unjudged declarations are debt: `judgeCoverage` rejects an observed increase over the anchored `unjudged` count, even when an already-anchored failed module keeps the same R2 module fingerprint.
9. **Baseline metadata**: before observation, compute `tree_digest` (SHA-256 over sorted scanned module paths + contents), `source_head` (`git rev-parse HEAD` of the measured tree; empty for non-git trees), `scanned_roots`, and `declaration_coverage`.

## 5. Fingerprints and count ratchet

- Violation fingerprint = `sha256(ruleId :: normalized tree-relative file :: detailKey)`
  - R1/R3 `detailKey` = routine name; R2 module failure = `"module"`; R2 skip = `"symbol:<name>"`; R4 = `"cast(noSideEffect)"`
  - Line numbers, absolute paths, timestamps, and probe directories never enter identity -> code moves are not regressions, and identical tree/compiler yields identical fingerprints in any checkout.
- Poison stub fingerprint = `sha256("negative_compilation_contract::" & file & "::" & name)`. Domain-separated from violation fingerprints.
- The tracked baseline file is `data/func_first_baseline.json`, and it records schema version 3 together with rule version 2 for this compiler oracle.
  - The metadata record carries `compiler_version`, `source_head`, `tree_digest`, `scanned_roots`, `declaration_coverage`, `modules_scanned`, `roots_probed`, `fragments_included`, `total_violations`, `unique_fingerprints`, `by_rule`, and `negative_contracts_total`.
  - `fingerprints`: sorted `{fingerprint, count}` - observed count ratchet
  - `negative_contracts`: sorted `{fingerprint, count}` - **exact equality** contract (observed != anchored is a regression)
  - Canonical JSON (no timestamps). Identical inputs produce byte-identical output (verified by regenerating twice).
- `judge`: observed count > anchored count -> regression; unknown fingerprint -> regression; observed < anchored -> PASS (debt repayment is always allowed). A second copy of an anchored defect (same-name overload, second R4 cast in a file) is also a regression.
- `judgeCoverage`: observed `unjudged` > anchored `unjudged` -> regression.
- `judgeNegativeContracts`: differing anchored/observed counts are regressions in both directions (weakened safety/security poison stub or unreviewed new stub).
- `loadAnchors` validates `version`/`rule_version`/`gate`/`scanned_roots`/`declaration_coverage`/`compiler_version`, required metadata types, `total_violations`, `unique_fingerprints`, `by_rule` sum, and `negative_contracts_total` consistency. Any mismatch/missing field is indeterminate (exit 2). A baseline whose `scanned_roots` differ from the active scope is rejected.
- Compiler identity: if baseline `compiler_version` differs from the running compiler, verdict is indeterminate (exit 2); a different compiler cannot grade the tree with a different effect oracle.
- Baseline binding: check mode logs the current `tree_digest`/`source_head` against baseline values (`baseline: same|changed`, `baseline_head`). `changed` is normal for a code-changing PR; the ratchet uses counts. `--update-baseline` records provenance of the measured tree.
- **R2 update guard**: `--update-baseline` refuses to auto-anchor new or increased `oracle_unjudgeable` findings unless the fingerprint was already anchored at the same or higher count or appears in `data/func_first_unjudgeable_allowlist.json` (`schema: axiom.func-first-unjudgeable-allowlist.v1`; every entry carries `fingerprint`, `file`, `detail_key`, and non-empty `reason`; the fingerprint is recomputed from the identity fields and duplicates are rejected). Unapproved R2 findings abort the update with exit 2 and the offending identities are printed.

## 6. CLI contract

```
func_first_gate [--check | --update-baseline] [--tree <path>]
                [--scan-root <path>]... [--baseline <path>]
                [--unjudgeable-allowlist <path>]
                [--nim <exe>] [--jobs <n>] [--timeout <ms>] [--verbose]
```

| Option | Meaning |
|--------|---------|
| `--check` (default) | Judge the current tree by count/coverage ratchet against the baseline |
| `--update-baseline` | Re-anchor current observations into `--baseline` (default: cwd `data/func_first_baseline.json`); refuses unapproved R2 |
| `--tree <path>` | Tree to judge (default: cwd) |
| `--scan-root <path>` | Declared source root to scan; repeatable. Default `src`. Canonical relative paths only |
| `--baseline <path>` | Baseline file path (default: cwd `data/func_first_baseline.json`; relative paths resolve from cwd) |
| `--unjudgeable-allowlist <path>` | R2 allowlist for updates (default: sibling of baseline, `data/func_first_unjudgeable_allowlist.json`) |
| `--nim <exe>` | Nim compiler to use (default: `AXIOM_NIM` env -> PATH `nim`). Symlink shims resolve to the real toolchain root |
| `--jobs <n>` | Concurrent probes (default `min(8, CPU count)`) |
| `--timeout <ms>` | Per-probe timeout (default 180000) |
| `--verbose` | Print full observed violation and negative-contract lists |

- exit 0: no regression
- exit 1: regression (new fingerprint, count increase, coverage regression, negative-contract mismatch)
- exit 2: indeterminate (missing tree, missing declared root, empty scan universe, missing/invalid/schema-mismatched baseline, compiler version mismatch, missing compiler, probe timeout, probe output integrity failure, tree or baseline changed during probes, R2 update refusal, bad arguments)

- Non-authoritative timing observation (opt-in): when the environment variable `AXIOM_FUNC_FIRST_TIMING=1` is set, the judge prints one extra stdout line `AXIOM_FUNC_FIRST_TIMING\t{json}` (schema `axiom.func-first-timing.v1`) after the verdict lines of the run. It carries the observed phase durations in `phases_ms` (`compiler_version`, `collect_modules`, `load_baseline`, `diff_and_claim`, `scope_decision`, `read_sources_and_digest`, `plan_probes`, `run_probes`, `total_before_emit`; scoped path: `scoped_collect_and_read`, `scoped_plan_base`, `scoped_plan_cand`, `scoped_post_probe_verify`), the mode/fallback reason and module counts, and per-probe `samples` (module, start offset, duration, exit code), launch count, peak concurrency and worker-busy milliseconds for each `runProbesDetailed` call. The default (unset or any value other than `1`) emits nothing. The line never feeds the verdict, exit code, scope decision, baseline or evidence schema; an emission failure is swallowed, and recording adds only read-only timestamp reads around the existing code paths. The oracle workflow sets the variable for the judge container so the line lands in `func-first-oracle.log`.

- Opt-in batched probe executor (feasibility, default off): when the environment variable `AXIOM_FUNC_FIRST_BATCH_COUNT=<n>` is set to an integer `n >= 2`, the judge runs the standalone probe modules through `n` batch `nim check` processes (wrapper modules that `import` the unchanged probe module, never `include` it) so shared dependencies compile once per batch; any other value or unset keeps the unchanged standalone path, which remains the default and authoritative executor. A batch is accepted only when the process exits zero, every expected probe emitted exactly one ordered `AXIOM_FUNC_FIRST_BATCH_BEGIN` / `AXIOM_FUNC_FIRST_BATCH_END` boundary pair, and each probe segment passes the same output validation as a standalone probe. Otherwise the whole batch (all its partial rows) is discarded and recovered by deterministic recursive bisection: a failed batch with more than one job is split into two contiguous halves that are retried as independent sub-batches under the same acceptance predicate and timeout, and only a failing singleton job falls through to the unchanged standalone executor with the same timeout (recovery failure is indeterminate). Bisection is deterministic, so the accepted rows and per-module outcomes never depend on process completion order, and sub-batches use unique scratch directories and timing sample indices. Jobs whose include closure imports a bare module resolvable only beside that module stay standalone so `--path` resolution never changes. Batch and fallback calls are recorded only as non-authoritative timing `probe_calls` entries (`*_batch`, `*_fallback`). The verdict, exit code, coverage, negative contracts and evidence schema are identical to the standalone path.

**Trust boundary**: `func-first-oracle` (`.github/workflows/axiom-operational-slice.yml`) is the B-owned gate lane. It resolves trusted base B and candidate G from the event payload, archives both committed trees, checks out B before executing the local toolchain action, builds `tools/ci/func_first_gate.nim` and runs its selftest from B, verifies B tree/baseline/judge digests, and runs the judge in a fresh non-root `ubuntu:24.04` container with `--network none`, read-only rootfs, read-only B/candidate/toolchain mounts, dropped capabilities, `no-new-privileges`, and only tmpfs `/tmp` writable. The candidate archive is a read-only git archive (with the tracked `build_env.nim.default` materialized) and its tree digest is verified unchanged before/after. `readiness-verdict` joins this job by positive equality; the `static-gates` job excludes `check-func-first` and `check-func-first-selftest` via `LOCAL_VERIFY_STATIC_CI_EXCLUDED`. A separate judge binary note: compiling candidate sources with the compiler runs candidate compile-time code, so the container isolation and timeouts are part of the trust boundary.

## 7. Outputs and cost

- Scope: default root `src` (full source tree). On the measured tree the scan covers ~1323 modules across all `src` subdirectories (including `src/core`, `src/cli`, `src/verification`, `src/gate`, `src/infrastructure`, `src/personas`, `src/sieve`, `src/ui`, `src/mcp`, `src/frontend`, `src/engine`, `src/policy`, `src/shared_types`, `src/api`, `src/bin`, `src/generated`).
- Full-`src` baseline v3: **814 violations / 794 fingerprints**, **17 negative contracts** (tree digest `0e3f8895c09df8ce7a4d489929897f3030a400216c018751e552f45a63d1c2b0`, source head `unknown`).
  - R1 `pure_proc_must_be_func` 767
  - R2 `oracle_unjudgeable` 19 (full-src standalone probe failures, explicitly anchored via the R2 allowlist; `src/core/parsers/cst_*` are retired separately)
  - R3 `missing_raises_contract` 8
  - R4 `no_side_effect_escape` 20 (debt repayment by the R4 rotation/normal PRs; oracle anchors decrease only)
  - Negative compilation contracts 17 (exact equality)
  - Declaration coverage: `judged 9581/9878 (969 permille), poison contracts 17, unjudged 280`
- The nimtry baseline is re-anchored separately to the non-retired rules: **1235** findings (no retired purity/effect rule remains).
- Cost: measured on WSL (Ubuntu 24.04, Nim 2.2.10, 16 vCPU) at `--jobs 8`, full-`src` baseline update ~893 s (14m52s); CI container is capped at 4 CPUs and 6 GB with `--network none`; `func-first-oracle` has a 29-minute step budget, a 35-minute job budget, a 1700-second container timeout, and a 180-second per-probe timeout. The scope expansion made the full-tree scan materially larger than the old `src/core` scan; the timeout budget was raised and the timeout diagnostic names the offending module.
- Baseline update example:
  `bin/func_first_gate --update-baseline --nim /opt/nim-2.2.10/bin/nim --jobs 8 --timeout 180000`
  `bin/func_first_gate --check --nim /opt/nim-2.2.10/bin/nim --jobs 8 --timeout 180000`

## 8. Tests (`tests/unit/func_first_gate_test.nim`, fixtures in `tests/fixtures/func_first/`)

- candidate extraction (`proc`/`func`, backtick operators, multi-line/operator `{.error.}` stubs)
- oracle row 9-field decoding and malformed-input rejection
- R1/R3/R4 classification, `nseCast` row exclusion from R1/R3, stdlib/imported definition non-leakage, include-fragment attribution
- R4 approved/unapproved casts (`core_purity_gate.escapeHatchApproved` reuse path)
- probe source generation (empty candidate list still includes the module)
- fingerprint normalization and negative-fingerprint domain separation
- count ratchet (new fingerprint, second same-name copy, repayment allowed)
- negative contract exact equality (decrease and increase both regressions)
- canonical baseline byte-identity, provenance recording, schema/total tamper rejection
- schema v3 declared roots canonicalization, missing/mismatched `scanned_roots` rejection, inconsistent `declaration_coverage` rejection
- coverage ratchet: equal/better unjudged counts pass, unjudged increase fails
- R2 update guard: anchored and allowlisted fingerprints accepted, unapproved new/increased R2 refused
- unjudgeable allowlist schema, fingerprint identity recomputation, non-empty reason and duplicate rejection
- end-to-end compiler probe tree (positive/raises/poison/zero-routine/broken zero-`proc`/cast fixtures) running `planProbes` -> `runProbes`: poison stubs are negative contracts and not R2 debt, a driver that actually calls a poison stub fails compilation with the intended diagnostic, and `declaration_coverage` accounts for every enumerated candidate.

## 9. Known limits and follow-ups

- **Candidate enumeration is line-based**: `proc`/`func` keyword must be line-leading and the name on the same line. Declarations preceded by other syntax on the same line, names split across lines, and template/macro-generated routines are not candidates. Inactive `when` branches are skipped via `when declared`; enumerated names absent from both rows and skips are surfaced as unjudged coverage debt rather than silently ignored. Generic inference is delegated to the compiler before instantiation (can be conservative). `include` parsing is also line-based and treats includes in inactive branches as edges.
- R3 flags only the "inferred raises non-empty without explicit `raises` pragma" case. It does not force every pure routine to spell `{.raises: [].}` explicitly (compiler-proven empty inferred raises is accepted). Enforcing explicit contracts would need a separate baseline/policy decision.
- R4 reuses `core_purity_gate`'s structural approval rule; the remaining unapproved sites are anchored debt that only decreases. `core_purity_gate` itself is separately enforced by the B-built judge path in admission-check.
- The full-`src` R2 debt is explicit in both `data/func_first_baseline.json` and `data/func_first_unjudgeable_allowlist.json`; future R2 increases are refused by `--update-baseline` unless separately approved with a verified fingerprint and reason.
- Compiler probing compiles candidate sources, so the oracle lane is isolated (B-owned binary/selftest/baseline, read-only candidate archive, network-disabled non-root container, hard timeouts). It is not a data-only attest-stage judge.
- Unit/compiler-probe/negative-contract tests run in `TESTS_FAST_UNIT` (local `make test-fast`) and in `check-func-first-selftest`; in CI the B-owned lane runs B's selftest before judging the candidate archive.
- The compile-time procCount ratchet (<= 952) in `src/core/trusted/architecture_invariants.nim` can only decrease with `func` conversions. That file is a closure member and must be re-anchored in a separate rotation PR.
- `src/core/trusted/effect_types.nim` is covered by the `config/integrity.nims` Merkle guard; after its `func` conversion `data/expected_merkle_root.txt` was re-anchored with `bin/merkle_hash`.
- Legacy heuristic query modules (`purity_queries.nim`, `effect_queries.nim`) and `nimtry_query.nim` remain frozen closure members; nimtry CLI filtering retires their findings without modifying those frozen files.

## 10. Related documents

- `docs/spec/proc_to_func_completed.md` - historical bulk conversion pipeline record (current measured state is section 7 above)
- `docs/spec/nim_effect_system_quirks.md` - Nim effect system quirks
- `docs/spec/nimtry_policy.md`, `docs/spec/nimtry_transitive_proc_purity.md` - legacy heuristic policies (retired from gating; retained as historical contracts)
- `tests/unit/func_first_gate_test.nim`, `tests/fixtures/func_first/` - judgment core and probe integration tests
