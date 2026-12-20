# nimtry Policy — Unified Tier 2d Architecture Gate

> **Status**: Active (architecture rules; purity heuristics legacy/frozen - see 2026-12-19 note)
> **Enforced by**: `src/gate/nimtry/nimtry_cli.nim` (standalone CLI)  
> **Baseline**: `src/gate/architecture_policy.lock` (whitelist) + `data/impure_procedures_whitelist_baseline.json` (monotonic count)  
> **AGENTS.md**: §0.6 (Static First Enforcement), §0.4 (Architecture Governance)

> **2026-12-19 - `func`-first purity authority**: The single authority for
> whether a `proc` must be `func` is now the compiler-authority oracle
> `tools/ci/func_first_gate.nim` (contract `docs/spec/func_first_oracle.md`,
> baseline `data/func_first_baseline.json`). nimtry's
> `safety-proc-purity` (reverse-BFS + I/O registry) and
> `purity-new-code-must-be-func` (source-text scan) purity heuristics are
> **legacy**, live in the FROZEN `src/gate/**` surface, and are pending
> retirement through a policy PR. nimtry currently still reports anchored
> debt (baseline): its gates pass via the baseline ratchet, **not** because
> violations are zero. Do not infer `func`/`proc` purity from nimtry's
> heuristic output; consult the compiler oracle instead (section 2.5, section 5).

---

## 1. Overview

nimtry is Axiom's unified architecture gate that validates code against project
policy at compile time and via AST analysis. It replaces the legacy
`architecture_gate` and integrates Nim compiler queries with project-specific
rules.

```
nimtry check [file1.nim file2.nim ...]   # Incremental (changed files only)
nimtry check                              # Full tree scan
nimtry --full-tree                        # Force full tree even with file args
```

**Exit codes**: 0 = PASS, 1 = FAIL (violations found), 2 = ERROR (internal)

---

## 2. Rule Categories

### 2.1 SOC Transitive (`soc-transitive`)
Detects layer import violations. Each module belongs to a layer (core, gate,
cli, infrastructure, etc.) and must only import from allowed layers.

### 2.2 SOLID LSP (`solid-lsp`)
Liskov Substitution Principle: detects override methods that narrow the
exception set or widen the parameter types beyond the base contract.

### 2.3 SOLID SRP (`solid-srp`)
Single Responsibility Principle: detects modules that mix concerns from
different domains (e.g., CLI parsing + business logic in the same file).

### 2.4 Architecture Rules
- **Layer import violations**: cross-layer imports not in the allowlist
- **SSOT type placement**: domain types must be in their canonical module
- **SOLID forbidden calls**: e.g., `execCmdEx` in core layer
- **SSOT forbidden assignments**: e.g., writing to a domain type's field outside its SSOT module
- **Surface area limits**: max exported symbols per module (default: 50)
- **DRY duplicate detection**: identical function bodies across modules

### 2.5 Proc Purity (`safety-proc-purity`)
Validates that `proc` declarations in core layer have I/O justification.
Procs without transitive I/O calls MUST be `func` per AGENTS.md §0.6.

> **Legacy / FROZEN (2026-12-19)**: `safety-proc-purity` (reverse-BFS over a
> call graph, seeded from `io_module_registry`) and `purity-new-code-must-be-func`
> (line-prefix text scan with whitelist/legacy carve-outs) are **legacy
> heuristics**, not the purity authority. They live under `src/gate/**`
> (FROZEN) and are pending retirement through a policy PR. The single
> authority for `func`-first purity is the compiler-authority oracle:
> `tools/ci/func_first_gate.nim` + `docs/spec/func_first_oracle.md` +
> `data/func_first_baseline.json` (`std/effecttraits.hasNoSideEffects` on
> compiler-typed symbols). nimtry still reports anchored debt and passes
> through the baseline ratchet (count never increases); PASS does **not**
> mean zero purity violations.

### 2.6 Feature Cardinality (`feature-cardinality`)
The feature universe scan applies an explicit `@executable` opt-in contract.
Only features tagged `@executable` (and not `@manual` or `@legacy`) require a
matching `_feature_test.nim` runner in `tests/gateway/` or
`tests/gateway_coverage/`. Untagged features are documentation specifications:
they may carry a runner, but a runner is not mandatory. `@manual` and `@legacy`
features remain exempt and must not carry a runner. Feature discovery walks
`tests/features/` recursively, including generated specifications under
`tests/features/generated/`, and matches runners by feature basename in
deterministic relative-path order. A runner is valid when a matching
non-exempt feature exists in the walk; otherwise it is reported as a zombie
runner.

---

## 3. Baseline Management

### 3.1 Monotonic Decrease Policy

Violation count MUST NEVER increase across commits. This is enforced by
`tools/ci/monotonic_whitelist_gate.py`.

| Metric | Location | Rule |
|--------|----------|------|
| Total violation baseline | nimtry output | Must decrease or stay same |
| Impure whitelist count | `data/impure_procedures_whitelist_baseline.json` | Must match lock file |
| Architecture policy lock | `src/gate/architecture_policy.lock` | SSOT for all rules + whitelist |

### 3.2 Whitelist Management

The `impure_procedures_whitelist` in `architecture_policy.lock` lists procs
that are inherently impure (I/O boundary) and cannot be converted to `func`.

```toml
[impure_procedures_whitelist]
whitelist = ["src/core/smt.nim:bar", ...]
```

**Adding entries**: Use `nimtry --update-lock` after verifying the proc is
genuinely impure (has transitive I/O calls that cannot be refactored away).

**Removing entries**: Only when the proc has been converted to `func` or deleted.

### 3.3 Baseline Update Workflow

```
1. nimtry check                    # Verify current state
2. nimtry --update-lock            # Update architecture_policy.lock
3. Update baseline JSON            # Match new whitelist count
4. Commit both files atomically
```

### 3.4 Identity Ledger and Measurement Ledger (v3)

`data/nimtry_baseline.json` uses schema `nimtry.baseline.v3` and fingerprint
policy `nimtry-identity-v1`. The identity id hashes family, rule, canonical
file, and stable subject only. Measured values live in a separate measurement
record. New identities and worsened measurements fail closed, while improved
and resolved identities are reported. The complete contract, including zero
state, rename policy, and operator commands, is in
`docs/spec/nimtry_identity_ledger.md`. Legacy v2 baselines whose measurements
were embedded in fingerprint strings are rejected by both the loader and
`make nimtry-baseline-check`.

---

## 4. Agent Workflow

### 4.1 Pre-Commit Check

```bash
# Changed files only (incremental — fast)
nimtry check src/changed_file.nim

# Full tree (CI — slow but comprehensive)
nimtry check
```

### 4.2 Interpreting Results

```
[nimtry] PASS — 2 violations (errors: 0, warnings: 2, baseline: 1129 ↓1127 improving)
```

- **PASS**: No new errors (warnings allowed)
- **FAIL**: New errors introduced — MUST fix before commit
- **baseline: N ↓M**: Current count M, baseline N. ↓ means improving.

### 4.3 Adding New Impure Procs

When a genuinely impure proc is discovered:

1. Verify it has transitive I/O (read `docs/spec/nim_effect_system_quirks.md`)
2. Add to `impure_procedures_whitelist` in `architecture_policy.lock`
3. Run `nimtry check` to verify no new errors
4. Update `data/impure_procedures_whitelist_baseline.json` count
5. Commit with message: `fix(gate): whitelist <module>:<proc> — <reason>`

> **2026-12-19**: This section describes legacy nimtry bookkeeping only. Whether
> an unwhitelisted `proc` must be `func` is decided by the compiler-authority
> oracle (`docs/spec/func_first_oracle.md`), not by this whitelist or nimtry's
> heuristic purity queries.

### 4.4 Stale Binary Prevention

nimtry binary MUST be rebuilt after modifying:
- `src/gate/nimtry/` (any file)
- `src/gate/architecture_policy.lock` (rule changes)
- `src/gate/architecture_ast_facts.nim` (AST analysis)

```bash
# Delete stale binary + entry trap
rm -f src/gate/nimtry/nimtry_cli.nim src/gate/runners/nimtry
# Rebuild
nim c -o:src/gate/nimtry/nimtry_cli.nim src/gate/nimtry/nimtry_cli.nim
```

---

## 5. Known Limitations

### 5.1 `parseJson` False Positive
Nim stdlib's `parseJson` is classified as impure by the effect system despite
being logically pure. This is documented in `docs/spec/nim_effect_system_quirks.md`.
Procs calling `parseJson` MUST remain in the whitelist.

### 5.2 Transitive Purity Depth
nimtry checks transitive I/O to a default depth of 3 call levels. Deep call
chains (4+ levels) may produce false negatives. See
`docs/spec/nimtry_transitive_proc_purity.md` for the detection algorithm.

> **2026-12-19**: This depth-limited BFS heuristic is legacy and superseded by
> the compiler-authority oracle (`tools/ci/func_first_gate.nim`,
> `docs/spec/func_first_oracle.md`). The oracle does not approximate
> transitivity with a call-graph depth - it asks the Nim compiler's own effect
> inference (`hasNoSideEffects`). The heuristic remains frozen in
> `src/gate/**` pending retirement.

### 5.3 `wf_semantic.nim` Pragma Indentation
The `{.pop.}` pragma at line 608 of `src/cli/wf_semantic.nim` MUST be indented
2 spaces (not column 0). Column 0 causes a compilation error in downstream
binaries that import this module. This is a known Nim parser quirk.

### 5.4 Purity Authority (2026-12-19)

- **Single authority**: `tools/ci/func_first_gate.nim` (`hasNoSideEffects`
  oracle) + `docs/spec/func_first_oracle.md` + `data/func_first_baseline.json`.
- **nimtry purity queries** (`safety-proc-purity`,
  `purity-new-code-must-be-func`): legacy heuristics, FROZEN (`src/gate/**`),
  pending a policy PR retirement.
- **Baseline ratchet**: nimtry's PASS on purity is a baseline ratchet result
  (anchored debt does not increase), not evidence that violations are zero.
  Compiler-authority findings are tracked separately in
  `data/func_first_baseline.json` (R1 `pure_proc_must_be_func`, R2
  `oracle_unjudgeable`).
- **Nim rule of note** (official manual): an indirect call through a proc type
  is assumed to raise `system.Exception` unless the proc type declares an
  explicit `raises` list; the oracle probe compiles with that rule active.

---

## 6. Related Documents

| Document | Topic |
|----------|-------|
| `docs/spec/nim_effect_system_quirks.md` | stdlib side effect registry |
| `docs/spec/func_first_oracle.md` | `func`-first compiler-authority oracle (single purity authority) |
| `docs/spec/nimtry_identity_ledger.md` | Identity Ledger and Measurement Ledger protocol (v3 baseline) |
| `docs/spec/nimtry_transitive_proc_purity.md` | Transitive purity detection algorithm (legacy heuristic) |
| `docs/spec/nimtry_concurrency_rules_proposal.md` | Proposed concurrency rules |
| `docs/spec/proc_to_func_completed.md` | Migration completion status |
| `docs/spec/concurrency_policy.md` | Concurrency rules (AGENTS.md §0.6a) |
| `docs/agents/architecture.md` | Layer definitions and gate architecture |
