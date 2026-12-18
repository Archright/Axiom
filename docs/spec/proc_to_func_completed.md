# proc→func Migration Status

> **2026-12-19 정정**: 이 문서의 "COMPLETE" 상태는 실측과 불일치한다. 현재
> `src/core`에서 컴파일러 효과 시스템이 부수 효과 없음을 증명한 `proc`이
> 176건(59개 파일) 남아 있으며, 판정·집행은 컴파일러 권위 오라클
> `tools/ci/func_first_gate.nim`(`docs/spec/func_first_oracle.md`,
> 기준선 `data/func_first_baseline.json`)이 단일 권위다. 아래 자동 변환
> 파이프라인 설명은 과거 기록으로만 유지한다.

## Overview

AGENTS.md §0.6 mandates that all core engine logic MUST default to `func`. The
`proc→func` migration converts pure procedures (no transitive I/O calls) from
`proc` to `func` to leverage Nim's compile-time effect system.

## Migration Status (historical pipeline record — superseded)

As of 2026-06-15, the automated migration pipeline reported:

| Metric | Value |
|--------|-------|
| Files scanned | 327 |
| Procs converted to func | 0 (remaining convertible procs) |
| Whitelist entries (impure) | 0 (newly discovered) |
| Status | **Historical claim — contradicted by compiler-oracle measurement (176 pure procs remain in `src/core`)** |

## Enforcement Layers

### 1. Compile-time Regression Guard

`src/core/trusted/architecture_invariants.nim` contains a static block that
counts `proc` declarations in `src/core/*.nim` at compile time via `gorge()`.
If the count exceeds 40 (38 known I/O boundary procs + 2 margin), compilation
fails with an error referencing AGENTS.md §0.6.

```nim
static:
  let procCount = gorge("grep -c '^proc ' src/core/*.nim 2>/dev/null || echo 0")
  let count = parseInt(procCount.strip)
  if count > 40:
    {.error: "proc→func regression: too many proc declarations in src/core/. Use func. See AGENTS.md §0.6".}
```

### 2. Nimtry Gate (CI)

`src/gate/nimtry/purity_queries.nim` enforces the proc→func policy via two
queries:

- **`safety-proc-purity`**: Reverse BFS from I/O modules identifies procs with
  no transitive I/O calls. These should be `func`.
- **`purity-new-code-must-be-func`**: Any `proc` declaration in a non-I/O
  module (`src/` excluding `src/cli/`, `src/mcp/`, `src/gate/runners/`) triggers
  an error. Legacy files and procs in the `impure_procedures_whitelist` are
  downgraded to warnings.

### 3. Auto-Conversion Pipeline

`tools/ci/auto_convert_proc_to_func.py` performs automated bulk conversion with
iterative convergence. It:
1. Analyzes call graphs to determine which procs have transitive I/O.
2. Converts safe procs to `func`.
3. Builds a whitelist of impure procs that cannot be converted.
4. Reports non-side-effect errors for manual review.

## Whitelist Maintenance

The `impure_procedures_whitelist` in `src/gate/architecture_policy.lock`
enumerates procs that are genuinely impure (transitive I/O) and cannot be
converted to `func`. This list must be updated whenever:
- New impure procs are added to non-I/O modules.
- Existing procs are refactored to remove I/O calls (remove from whitelist).

## Key Files

| File | Role |
|------|------|
| `tools/ci/func_first_gate.nim` | **현재 판정 권위** — 컴파일러 효과 시스템 기반 `func`-first 래칫 |
| `data/func_first_baseline.json` | 컴파일러 오라클 기준선 |
| `docs/spec/func_first_oracle.md` | 오라클 계약·한계·기준선 절차 |
| `src/core/trusted/architecture_invariants.nim` | Compile-time regression guard |
| `src/gate/nimtry/purity_queries.nim` | (FROZEN) 과거 Nimtry 휴리스틱 쿼리 — 오라클로 퇴출 예정 |
| `tools/ci/auto_convert_proc_to_func.py` | (역사적) Automated conversion pipeline |
| `src/gate/architecture_policy.lock` | Whitelist SSOT |
| `AGENTS.md §0.6` | Policy SSOT |

## References

- AGENTS.md §0.6 — Static First Enforcement
- `docs/spec/nim_effect_system_quirks.md` — Nim side-effect quirks registry
- GUARDIAN §17 — Constructor pattern for `noSideEffect` false positives
