# ADR-0060: Quality gate runner blocking path and full-tree ratchet

## Status

**Accepted -- 2026-12-19.** Issue #689 (`DEBT#483`, `source:theater_audit`,
`status:deferred`, non-product) records that `quality_gate_runner` was
declared as a gate but invoked by no blocking path. This ADR fixes that
decision: the quality gate is now a deterministic full-tree ratchet on the
required static gate lane.

## Context

`src/gate/runners/quality_gate_runner.nim` implements three source quality
rules over the Nim compiler AST: Static-First (per-file `func` share at least
80 percent), SOLID (exported function count for a layer), and SoC (forbidden
layer edges). Known violations are frozen in
`data/quality_gate_baseline.json`; a group fails only when its count exceeds
the baseline.

Before this decision the gate had no blocking path:

- `make check-quality-gate` scanned `git diff HEAD --name-only -- '*.nim'`,
  so a clean CI checkout produced an empty file list. The runner then took
  its no-input branch and logged `SKIP` with exit code 0. No required check
  invoked the target.
- `make audit` ran the runner with no arguments, which took the same SKIP
  branch and exited 0.
- The only manifest stage for the runner is `manual`; the manifest
  consistency Check 10 verifies that manual contract against the runner's
  own `when isMainModule` entry point.
- The frozen baseline carried 639 groups: three stale keys that no longer
  matched any violation and 636 live groups. Separately,
  `src/cli/kani_lane_cli.nim::Static-First` was above its zero baseline
  (68 percent `func` ratio), the sole full-tree failure. A partial `--files`
  scan with `--update-baseline` also rewrote only the scanned groups and
  would have destroyed the rest of the baseline, which is why the baseline
  had been left stale.

The 24 latent SoC violations referenced by the issue as DEBT#500 were
measured at zero in the current tree; the `architecture_policy` loads clean,
so no SoC exemption is introduced here.

## Decision

1. **Full-tree scan is the gate contract.** `make check-quality-gate`
   compiles the runner and invokes `bin/quality_gate_runner --full-tree`.
   The incremental `git diff HEAD` scan is removed so the gate cannot pass by
   having no changed files. The canonical baseline writer is
   `bin/quality_gate_runner --full-tree --update-baseline`; `--files` is
   never combined with baseline rewriting.
2. **Blocking lane membership.** `check-quality-gate` is a member of
   `GATES_STATIC`. The required `static-gates` job of
   `.github/workflows/axiom-operational-slice.yml` runs
   `make local-verify-static-ci`, which executes `GATES_FAST` union
   `GATES_STATIC`, so the gate is now on a required merge-admission path
   without adding a new required context or workflow.
3. **Audit wiring.** `make audit` depends on `check-quality-gate` instead of
   invoking the runner bare, so the local audit cannot silently skip the
   gate.
4. **Ratchet re-anchor.** `src/cli/kani_lane_cli.nim` is refactored so its
   pure helpers are `func` (Static-First satisfied; the duplicate text hash
   helper is inlined into its single I/O caller). The baseline is re-anchored
   with the canonical full-tree writer to 636 groups: the kani ratio
   violation and the three stale keys are gone, and no new group is added.
5. **Regression contract.** `tests/unit/test_theater_allowlist_structure.nim`
   pins the Makefile contract (GATES_STATIC membership, full-tree recipe,
   audit dependency) and checks that every baseline key still names an
   existing source file; it also corrects the stale allowlist entry count to
   the committed 138.

## Consequences

- The quality ratchet now fails merge admission when a source change pushes
  a Static-First or SOLID group above its frozen baseline.
- The gate is independent of git diff state and runs in about four seconds
  over `src/`, so it fits the static lane budget.
- `GATES_FAST` is unchanged, so the L1 developer lane cost is unchanged.
- Future baseline updates must run the canonical full-tree writer; partial
  scans can no longer rewrite the baseline.
- No frozen `src/gate/**` file changed; the fix is confined to the Makefile,
  one closure-member CLI file, the baseline data, and the allowlisted test.
