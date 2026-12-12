# ADR-0059: Purge the wall-clock performance gate

## Status

**Accepted — 2026-12-13.** Owner-ratified decision: remove the local
wall-clock performance gate and the `profileBlock` instrumentation entirely.
No replacement performance gate or external dashboard is introduced.

**Authority.** GitHub issue #350 (`debt`, `severity:high`) records the
authority-first analysis. The binding product constraints are
`docs/spec/productization_contract.md` R8, `docs/spec/ci_admission_budget_contract.md`
§5.3, and `docs/agents/core_rules.md` §13: hardware-dependent wall-clock is
not a PASS/FAIL/UNKNOWN authority for verification or merge admission.

## Context

`make test` invoked `perf-check`, which ran a single
`LeanKernelVerification` measurement (min-of-5), compared it to a 5%
regression ceiling, and then validated a budget. The gate was local-only:
`bin/axiom-gate commit` reached it through `make test`, but a raw
`git commit` bypassed it and no GitHub required check invoked it.

The gate was not a valid authority:

- Its baseline provenance commit was absent from the repository, so the
  comparison could not be reproduced from tracked state.
- The `Z3AstExtraction` budget entry had no producer.
- The 5% path compared different denominators depending on measurement mode.
- The measurement was environment-sensitive and could fail for reasons
  unrelated to the change under test.

The owner-authorized break-glass ledger already contains a docs-only perf
regression bypass, confirming that the gate could not carry its claimed
authority in practice.

## Decision

Purge the gate and its instrumentation:

1. Remove `src/engine/profiler.nim`, the perf provenance reader,
   `tools/perf_measure.nim`, `tools/perf_checker.nim`,
   `tools/ci/check_perf.nim`, `tools/ci/perf_analyzer.nim`, and the perf tests.
2. Remove the versioned baseline/budget and the gitignored `perf_latest`
   execution artifact, including its `.gitignore` entry.
3. Remove `perf-check`, `perf-baseline`, and `check-perf` from the Makefile;
   `make test` retains only `test_contract_pipeline`.
4. Remove `profileBlock` call sites from the Lean bridge and VC pipeline;
   no profiling side effects remain on the verification path.
5. Update active architecture/spec documentation and record this decision.
6. In a follow-up ROTATION PR, remove the dead `engine/profiler` layer
   allowlist entry and the stale `perf_latest` merge comment, then re-anchor
   the trusted checker closure. Strict zero-reference completeness is a
   ROTATION concern, not a normal-lane allowlist expansion.

Performance work remains allowed as an independent engineering activity, but
it must not become a merge or verification verdict. If a future performance
gate is proposed, it needs a new authority-first decision and cannot reuse
this local wall-clock mechanism by default.

## Consequences

- `make test` is deterministic and no longer depends on host timing.
- A raw `git commit` loses no authority that the gate actually held.
- The 2s budget and 5% ceiling no longer influence landing.
- Historical evidence and experiment records may still mention the removed
  tools; they are archival records, not live consumers.
- The ROTATION cleanup is intentionally separate so the normal-lane PR does
  not require a `RotationAllowlistExtra` expansion.
