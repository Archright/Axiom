# `func`-First Oracle - Compiler-Authority `func`-First Ratchet

> Status: active (2026-12-19) - Scope: `src/core` - Judge: `tools/ci/func_first_gate.nim` - Baseline: `data/func_first_baseline.json`
> Parent policy: `AGENTS.md` section 0.2 (Ideal/Elegant/Fundamental/Deterministic), section 0.6 (`func` default + `{.raises: [].}`, `proc` only at I/O boundaries)

## 1. Why this gate exists

AGENTS.md section 0.6 requires core code to default to `func` and use `proc` only at I/O boundaries. Until now, `func`/`proc` judgment relied on two heuristics:

- text-based and reverse-BFS purity queries in `src/gate/nimtry/purity_queries.nim` (which fail open when they encounter `axiomIoBoundary` markers)
- bulk conversion via `tools/ci/auto_convert_proc_to_func.py` (whose historical record in `docs/spec/proc_to_func_completed.md` disagrees with measurement)

Both approximate Nim's effect system and can be bypassed by a single marker. The Nim compiler analyzes routine bodies and infers `tfNoSideEffect` and the `raises` list, exposing them through `std/effecttraits.hasNoSideEffects(sym)` and `getRaisesList(sym)`. Therefore the **single authority for judgment must be the compiler itself**.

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

1. **Module collection**: collect every `.nim` file under `<tree>/src/core` as a tree-relative path (forward slashes), sorted (filesystem iteration order never reaches output). Empty scan is indeterminate.
2. **Include graph**: parse top-level `include` statements (quoted form or comma list), resolving includer directory -> `src` -> `tools` -> root.
3. **Root selection**: fragments included by another module are excluded from standalone root probes. Their routines are audited inside the including module's probe and attributed to the fragment file via the compiler-reported definition site (`getImpl.lineInfoObj.filename`).
4. **Probe generation - every root, including zero-candidate roots**: emit one probe per root module. A root whose include closure has zero `proc`/`func` candidates still gets a probe that only `include`s it, checking module-level compile/import soundness (closes the zero-`proc` blind spot).
   - `import std/[macros, effecttraits, strutils]`
   - `macro auditOne(sym: typed)`: for each symbol (or symbol choice) emits one 9-field `AXIOM_FUNC_FIRST\t...` row with `getImpl`, `lineInfoObj`, body presence, `hasNoSideEffects(s)`, `getRaisesList(s)` (comma list), declaration `raises` pragma state (`none`/`empty`/`nonempty`), and whether the body contains `cast(noSideEffect)` (`nseCast`).
   - `macro auditSkip(name: untyped)`: emits `AXIOM_FUNC_FIRST_SKIP\t<name>` when `compiles(auditOne(name))` is false.
   - `include "<absolute target path>"` (relative path from probe directory).
   - For each candidate name: `when declared(\`name\`): when compiles(auditOne(\`name\`)): auditOne(\`name\`) else: auditSkip(\`name\`)`.
5. **Compiler probe execution**: `nim check` with fixed flags:
   `--hints:off --warnings:off --warningAsError:off --skipParentCfg --skipProjCfg --skipUserCfg --styleCheck:off --errorMax:20 --experimental:caseStmtMacros --maxLoopIterationsVM:100000000 --threads:on --mm:arc -d:ssl --path:<tree> --path:<tree>/src --path:<tree>/tools -d:AXIOM_ENFORCE_GATE_PRAGMAS=1 -d:axiomProjectPath=<tree> --import:core/lint/discard_result_linter --nimcache:<probeDir>` plus the toolchain root and pinned nimble package paths plus `--path:<target directory>`.
   In check mode the baseline is loaded before any candidate probe runs. Module sources are snapshotted before probing; R4 scans that snapshot and the tree digest plus baseline bytes are verified unchanged after probes (a change is INDETERMINATE).
   `--jobs` (default `min(8, CPU count)`) and `--timeout` (default 180000 ms) affect parallelism only; results are sorted independently of completion order.
6. **Classification**:
   - Probe success: `rowsToViolations` considers only rows whose defining file belongs to the probe's include closure and that have a body. `nseCast` rows are excluded from R1/R3 (escape hatches are never laundered into `func`). `nskProc && noSE` -> R1. `noSE && raises non-empty && raisesPragma == "none"` -> R3.
   - Probe failure: R2 (`module`).
   - Skipped candidate: `errorStubs` member -> `NegativeContract`; otherwise R2 (`symbol:<name>`).
   - Probe stdout validation: candidate compile-time code runs in the compiler process and may echo to stdout, so every oracle-prefixed line must name an expected candidate, carry a valid row shape, and never mark one candidate both judged and skipped. Any violation makes the run INDETERMINATE instead of trusting the output.
   - R4: `findUnapprovedCasts` scans every collected module source (count per-file unapproved `cast(noSideEffect)` sites).
7. **Baseline metadata**: before observation, compute `tree_digest` (SHA-256 over sorted scanned module paths + contents) and `source_head` (`git rev-parse HEAD` of the measured tree; empty for non-git trees).

## 5. Fingerprints and count ratchet

- Violation fingerprint = `sha256(ruleId :: normalized tree-relative file :: detailKey)`
  - R1/R3 `detailKey` = routine name; R2 module failure = `"module"`; R2 skip = `"symbol:<name>"`; R4 = `"cast(noSideEffect)"`
  - Line numbers, absolute paths, timestamps, and probe directories never enter identity -> code moves are not regressions, and identical tree/compiler yields identical fingerprints in any checkout.
- Poison stub fingerprint = `sha256("negative_compilation_contract::" & file & "::" & name)`. Domain-separated from violation fingerprints.
- Baseline: `data/func_first_baseline.json` (**version 2, rule_version 2**)
  - Metadata: `compiler_version`, `source_head`, `tree_digest`, `modules_scanned`, `roots_probed`, `fragments_included`, `total_violations`, `unique_fingerprints`, `by_rule`, `negative_contracts_total`
  - `fingerprints`: sorted `{fingerprint, count}` - observed count ratchet
  - `negative_contracts`: sorted `{fingerprint, count}` - **exact equality** contract (observed != anchored is a regression)
  - Canonical JSON (no timestamps). Identical inputs produce byte-identical output (verified by regenerating twice).
- `judge`: observed count > anchored count -> regression; unknown fingerprint -> regression; observed < anchored -> PASS (debt repayment is always allowed). A second copy of an anchored defect (same-name overload, second R4 cast in a file) is also a regression.
- `judgeNegativeContracts`: differing anchored/observed counts are regressions in both directions (weakened safety/security poison stub or unreviewed new stub).
- `loadAnchors` validates `version`/`rule_version`/`gate`/`scanned_root`/`compiler_version`, required metadata types, `total_violations`, `unique_fingerprints`, `by_rule` sum, and `negative_contracts_total` consistency. Any mismatch/missing field is indeterminate (exit 2).
- Compiler identity: if baseline `compiler_version` differs from the running compiler, verdict is indeterminate (exit 2); a different compiler cannot grade the tree with a different effect oracle.
- Baseline binding: check mode logs the current `tree_digest`/`source_head` against baseline values (`baseline: same|changed`, `baseline_head`). `changed` is normal for a code-changing PR; the ratchet uses counts. `--update-baseline` records provenance of the measured tree.

## 6. CLI contract

```
func_first_gate [--check | --update-baseline] [--tree <path>] [--baseline <path>]
                [--nim <exe>] [--jobs <n>] [--timeout <ms>] [--verbose]
```

| Option | Meaning |
|--------|---------|
| `--check` (default) | Judge the current tree by count ratchet against the baseline |
| `--update-baseline` | Re-anchor current observations into `--baseline` (default: cwd `data/func_first_baseline.json`) |
| `--tree <path>` | Tree to judge (default: cwd) |
| `--baseline <path>` | Baseline file path (default: cwd `data/func_first_baseline.json`; relative paths resolve from cwd) |
| `--nim <exe>` | Nim compiler to use (default: `AXIOM_NIM` env -> PATH `nim`). Symlink shims resolve to the real toolchain root |
| `--jobs <n>` | Concurrent probes (default `min(8, CPU count)`) |
| `--timeout <ms>` | Per-probe timeout |
| `--verbose` | Print full observed violation and negative-contract lists |

- exit 0: no regression
- exit 1: regression (new fingerprint, count increase, negative-contract mismatch)
- exit 2: indeterminate (missing tree, missing/empty `src/core`, missing/invalid/schema-mismatched baseline, compiler version mismatch, missing compiler, probe timeout, probe output integrity failure, tree or baseline changed during probes, bad arguments)

**Stage-model caveat**: this gate compiles candidate tree sources with the Nim compiler, executing candidate compile-time code. It must not be placed in the admission-check attest stage where a B-built judge judges the candidate as DATA ONLY. In CI it runs in the dedicated `func-first-oracle` lane inside a pinned, network-none, read-only, non-root container; locally it runs inside the candidate checkout for development feedback. `--tree`/`--baseline` separation exists for local/development use and explicit separate baseline checkouts; it is not an attestation stamp.

## 7. Outputs and cost

- Target: 667 modules under `src/core` (as of 2026-12-19). All 660 roots are probed; 7 include fragments are audited in their includer probe; 144 roots with zero candidate routines are still compile-probed.
- Baseline v2: **13 violations / 7 fingerprints**, **17 negative contracts** (tree digest `0b2d15effabf6fb708dbe27341feb94f6ac6ca88b131016feb821b36c84ca911`)
  - R1 `pure_proc_must_be_func` 1: `src/core/gateway/gateway_types.nim` `requireLen` (closure member; identical-signature duplicate of the `func requireLen` above it; its generated `src/generated/type_registry_metadata.json` companion is inside `RotationAllowlistExtra`, so removal is an independent ROTATION PR).
  - R2 `oracle_unjudgeable` 2 (both module probe failures): `src/core/parsers/cst_offset_extractor.nim` and `src/core/parsers/cst_surgical_editor.nim`, which import external `tree_sitter` modules that are not vendored; resolution depends on the CST/tree-sitter product and license decision.
  - R3 `missing_raises_contract` 0 (currently no `src/core` routine with noSE + non-empty inferred raises + no explicit `raises` pragma; rule and tests exist).
  - R4 `no_side_effect_escape` 10: remaining unapproved `cast(noSideEffect)` sites, all in closure members (`bmc_generic.nim` 3, `topology/lock.nim` 2, `core_pure_utils.nim` 4, `boundary_phases.nim` 1). `core_purity_gate` also remains enforced as a B-built judge in admission-check.
  - Negative compilation contracts 17: `layer_guard.nim` poison `proc`/`func` 12, `static_project_matrix.nim` `=copy`/`=sink` 2, `io_token.nim` `=copy` 1, `state_ledger_types.nim` `=sink` 1 (multi-line `{.error.}`), `json/std_redirect.nim` `parseJson` 1.
- Closure rotation PRs converted 105 compiler-proven pure routines to `func` in 34 closure files and fixed the `symbolic_types_exec` export. The non-closure cleanup fixed effect boundaries in scheduler, unified_scanner, axiom_protocol, axiom_task, axiom_runner, script_wrapper, pbt_engine, step_registry, compile_time_manifest, and sync_process_runner, and split cst_schema into cohesive modules; `policy_schema_enums.nim` split, duplicate `$` removal, `io_token.nim` callback raises contract, and `gate_memo_build_env.nim` raises alignment are recorded in `docs/spec/nim_effect_system_quirks.md` and `proc_to_func_completed.md`.
- Cost: WSL (Ubuntu 24.04, Nim 2.2.10, 16 vCPU) at `--jobs 8`: baseline update ~140-145 s, check ~148 s. Two repeated executions produced byte-identical baseline files and check output.
- Baseline update example:
  `bin/func_first_gate --update-baseline --nim /opt/nim-2.2.10/bin/nim --jobs 8`
  `bin/func_first_gate --check --nim /opt/nim-2.2.10/bin/nim --jobs 8`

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
- end-to-end compiler probe tree (positive/raises/poison/zero-routine/broken zero-`proc`/cast fixtures) running `planProbes` -> `runProbes`: poison stubs are negative contracts and not R2 debt, and a driver that actually calls a poison stub fails compilation with the intended diagnostic (negative compilation contract).

## 9. Known limits and follow-ups

- **Candidate enumeration is line-based**: `proc`/`func` keyword must be line-leading and the name on the same line. Declarations preceded by other syntax on the same line, names split across lines, and template/macro-generated routines are not candidates. Inactive `when` branches are skipped via `when declared`. Generic inference is delegated to the compiler before instantiation (can be conservative). `include` parsing is also line-based and treats includes in inactive branches as edges.
- R3 flags only the "inferred raises non-empty without explicit `raises` pragma" case. It does not force every pure routine to spell `{.raises: [].}` explicitly (compiler-proven empty inferred raises is accepted). Enforcing explicit contracts would need a separate baseline/policy decision.
- R4 reuses `core_purity_gate`'s structural approval rule; the 10 remaining unapproved sites in closure members are anchored debt. `core_purity_gate` itself is separately enforced by the B-built judge path in admission-check.
- **Trust boundary (B-owned isolated oracle lane, 2026-12-19)**: `.github/workflows/axiom-operational-slice.yml` defines the parallel `func-first-oracle` lane. It resolves B/G from the event payload (`merge_group` requires `G^1 == base_sha`, `G == merge_group.head_sha == GITHUB_SHA`, and records the PR head as `G^2`; `pull_request` uses event `base.sha`/`head.sha`; push/dispatch use B=G), archives both committed trees from git objects, checks out B before running the workspace-local toolchain action, builds `bin/func_first_gate` and runs `check-func-first-selftest` from B, and runs the B-built judge against the archived candidate tree inside a pinned `ubuntu:24.04` digest container with `--network none`, read-only rootfs, non-root user, `--cap-drop ALL`, `no-new-privileges`, read-only B/candidate/judge/toolchain/package mounts, and only a tmpfs `/tmp`. The judge loads the B baseline before probes, snapshots sources, verifies tree/baseline bytes after probes, skips user config, and validates probe output rows. The lane publishes `func-first-oracle-evidence` with B/G identity hashes, judge source blob and binary SHA-256, baseline blob and SHA-256, Nim version/binary SHA-256/toolchain root, nimble lock blob/SHA-256 and package digest, runner image identity, selftest/oracle exit codes, tree digest, and verdict. `readiness-verdict` asserts the lane result by positive equality; the required context set is unchanged. `LOCAL_VERIFY_STATIC_CI_EXCLUDED` removes the candidate-built `check-func-first` and `check-func-first-selftest` from the `static-gates` CI wrapper so candidate Makefile/test bytes cannot judge themselves there; local `make local-verify-static` still runs both targets. Residual limits: the workflow file itself executes from the candidate merge ref (trust-surface and epoch governance, not an in-repo boundary), the container image is a digest-pinned Docker Hub pull, the host runner still has network and sudo for the trusted steps, and the container has no `git` so `source_head` is `unknown` while candidate SHA is bound in evidence.
- `tools/ci/func_first_gate.nim`, `data/func_first_baseline.json`, tests, and docs remain unregistered PRODUCT in `config/repository_surface.json`; the B-owned lane prevents candidate copies from judging CI, while policy registration protecting future main changes remains a separate surface-policy change. `check-func-first-selftest` still runs in local `TESTS_FAST_UNIT` and `local-verify-static`; in CI the B-owned selftest replaces the candidate-built copy.
- Expanding beyond `src/core` (`src/cli`, `src/verification`, etc.) requires extending `ScannedRoot` policy and baseline together.
- Legacy heuristic queries (`src/gate/nimtry/purity_queries.nim`, `effect_queries.nim`) are FROZEN. Retire only the exact paths that the oracle proves inferior, via a policy PR after evidence.
- The compile-time procCount ratchet (<= 952) in `src/core/trusted/architecture_invariants.nim` can only decrease with `func` conversions. That file is a closure member and must be re-anchored in a separate rotation PR.
- The single remaining R1 item lives in closure member `src/core/gateway/gateway_types.nim` (`requireLen`). Changing closure members is only allowed through the ROTATION PR path, which cannot carry new tests/docs; `reanchor_pin` only updates values and refuses membership changes (exit 3).
- `src/core/trusted/effect_types.nim` is covered by the `config/integrity.nims` Merkle guard; after its `func` conversion `data/expected_merkle_root.txt` was re-anchored with `bin/merkle_hash`.

## 10. Related documents

- `docs/spec/proc_to_func_completed.md` - historical bulk conversion pipeline record (current measured state is section 7 above)
- `docs/spec/nim_effect_system_quirks.md` - Nim effect system quirks
- `docs/spec/nimtry_policy.md`, `docs/spec/nimtry_transitive_proc_purity.md` - legacy heuristic policies
- `tests/unit/func_first_gate_test.nim`, `tests/fixtures/func_first/` - judgment core and probe integration tests
