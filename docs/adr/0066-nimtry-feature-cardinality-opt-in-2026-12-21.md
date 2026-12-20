# ADR-0066: nimtry feature-cardinality opt-in policy (2026-12-21)

## Status

Accepted. This record documents a measured precision correction for the
`feature-cardinality` query in `src/gate/nimtry/feature_universe.nim` and the
corresponding feature and runner metadata cleanup. It does not change any
numeric threshold, rule registry entry, closure membership, trust-surface
configuration, or ruleset. The scanner module remains a trusted-checker
closure member and is gated by the rotation and reanchor workflow.

## Basis and approval

On 2026-12-21 the owner reviewed the measured feature-cardinality population
of 163 anchored findings (147 missing-runner warnings and 16 zombie-runner
errors) and explicitly approved the option "explicit @executable opt-in +
precision + zombie cleanup" for this batch. The policy change is limited to
the semantics of the executable opt-in tag and deterministic recursive feature
discovery; it is not a blanket waiver, and no test runner is deleted.

## Measured population

- The repository contains 764 `.feature` files under `tests/features/`: 343
  top-level features and 421 generated features under
  `tests/features/generated/`.
- Top-level tag distribution: 213 untagged, 120 `@legacy`, 8 `@manual`, and 2
  explicitly `@executable` (one with a runner, one without).
- The previous policy treated every untagged feature as executable. That
  produced 146 missing-runner warnings for documentation specifications that
  never had runners.
- The scanner used a non-recursive `walkDir` over `tests/features/`, so
  generated features were invisible and three runners matching generated
  features were reported as zombies.
- The remaining zombie findings were 7 legacy features with active runners,
  1 runner and feature name mismatch (`anti_theater_gate_feature_test.nim`
  versus `anti_theater.feature`), and 5 runners without a feature file.

## Decision

1. Explicit `@executable` opt-in. Only features tagged `@executable` (and not
   `@manual` or `@legacy`) require a matching `_feature_test.nim` runner.
   Untagged features are documentation specifications: they may carry a
   runner, but a runner is not mandatory. `@manual` and `@legacy` features
   remain exempt and must not carry a runner.
2. Deterministic recursive discovery. The scanner walks `tests/features/`
   recursively, including `tests/features/generated/`, sorts relative paths,
   and matches runners to feature basenames. A runner is valid when a matching
   non-exempt feature exists in the walk.
3. Non-destructive metadata cleanup that preserves test coverage:
   - seven legacy features whose runners still provide active regression
     coverage (`ast_signature`, `ast_to_ir`, `axiom_ir_helpers`,
     `cegar_engine`, `cst_adapter`, `ir_to_lean`, `ir_to_smt`) are retagged
     `@executable`;
   - `proof_universe_checkpoint.feature` is retagged `@legacy` because the v2
     proof-universe lock gate is read-only and has no checkpoint runner;
   - `anti_theater.feature` is renamed `anti_theater_gate.feature` to match
     its existing runner, and the runner header reference is updated;
   - five missing feature specifications are added for existing runners
     (`hermetic_policy`, `productization_start_vertical_slice`, `run_gate`,
     `skreport_comparison`, `sync_metadata`).
4. The generated feature manifest is regenerated after the metadata changes.
5. Unit coverage adds `tests/unit/test_feature_universe.nim` and registers it
   in the fast unit list.

## Result

`feature-cardinality` drops from 163 anchored findings to 0. The anchored
nimtry ledger drops from 504 to 341 anchors (494 to 331 identities; warnings
432 to 269 and errors unchanged at 72). The debt reduction cap is lowered from
504 to 341. The remaining ledger consists of the structural groups that still
require explicit approval or real code repayment.

## Verification

Validation commands and results are recorded in the pull request body and
must use the actual local and CI outputs for the merged tree:

- `make nimtry-baseline-check` accepts the regenerated baseline.
- `./bin/nimtry src/` passes with the anchored 341-anchor ledger.
- `./bin/nimtry --diff-baseline src/` reports New, Worsened, Improved, and
  Resolved as zero and Stable at 331 identities.
- `make check-quality-gate`, `make quality-ratchet`, `make sloc-verify`, and
  `make check-push-admissibility-integrity` pass.
- `make check-nim-theater` passes.
- The full required CI lane and merge queue must remain green before landing.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub required status checks:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches
- GitHub merge queue:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's explicit selection of "explicit @executable
opt-in + precision + zombie cleanup" after the measured feature-cardinality
review. This approval covers only the semantics and metadata changes
enumerated in this ADR.
