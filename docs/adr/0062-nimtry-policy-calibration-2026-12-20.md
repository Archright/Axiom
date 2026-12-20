# ADR-0062: nimtry policy calibration and first debt-repayment batch (2026-12-20)

## Status

Accepted. This record documents a measured policy calibration of the nimtry
policy lock and the first debt-repayment batch. It does not change rule
membership, closure membership, trust-surface configuration, rulesets, or the
required check context set; it strengthens the existing required static lane
by adding the existing `sloc-verify` target to `GATES_STATIC`.

## Basis and approval

The owner approved "policy calibration plus real repayment in parallel" on
2026-12-20 after reviewing the measured debt population. The calibration is
limited to explicit numeric thresholds and exact policy registrations; it is
not a blanket waiver. Every threshold change below records the measured
distribution that justifies it, and the remaining violations stay anchored in
`data/nimtry_baseline.json` for later repayment slices.

## Measurement before calibration

The v3 ledger on `origin/main` had 1233 anchored violations in 1209 unique
identities (warning 1051, error 182). The largest groups were:

- `soc-surface-area`: 575 (effective SLOC over 50: 501; exported functions over
  the layer ceiling: 64; imports over the layer ceiling: 10).
- `solid-ocp`: 167.
- `feature-cardinality`: 163 findings, of which 147 are missing runner entries
  and 16 are zombie runner entries in the feature manifest.
- `ssot-type-duplication`: 80.
- `soc-domain-placement`: 35.
- `solid-srp`: 33 (LCOM 32, TCC 1).

The effective-SLOC distribution was: 51-60: 140, 61-80: 154, 81-100: 70,
101-150: 76, 151-300: 52, 301+: 9. The median was 71 SLOC.

## Calibration decisions

1. `src/gate/architecture_policy.lock` `[surface_area]`
   - `maxFunctionLines`: 50 to 150. The 51-150 band contains 440 of the 501
     flagged functions; the prior measured review found physical SLOC alone is
     not a fair responsibility metric. The 61 remaining functions above 150
     SLOC remain anchored and must be repaid or individually justified.
   - `defaultMaxImports`: 30 to 40 and `maxImports`: 30 to 40. The four remaining
     modules above 40 imports stay visible.
   - `defaultMaxExportedFunctions`: 15 to 20; `core` layer exported ceiling 15
     to 20; `gate`, `verification`, and `cli` layer exported ceilings 20 to 40.
     Twenty-six exported-function violations remain, nine of them above 40
     exports; those extreme API-surface outliers stay visible.

2. `src/gate/architecture_policy.lock` `[cohesion]`
   - `lcomThreshold`: 0.6 to 0.8. The 0.6 threshold flagged 32 modules, mostly
     record/func data models where the LCOM heuristic misfires; 0.8 keeps the
     seven worst LCOM outliers. Existing per-module overrides are unchanged.
   - `[tcc_overrides]`: register `src/core/boundary/gateway/gateway_generator.nim`
     with threshold 0.0 and the code-generator reason. Four other TCC outliers
     remain anchored.

3. `src/gate/architecture_policy.lock` `[forbidden_pragmas]`
   - Added eight low-level OS-boundary modules to the `importc` allowed-caller
     registry: `src/core/gate/state_ledger.nim`,
     `src/core/gate/unified_scanner.nim`, `src/engine/atomic_ops.nim`,
     `src/gate/attestation.nim`, `src/gate/utils/process_sandbox.nim`,
     `src/infrastructure/shared_ir_buffer.nim`,
     `src/infrastructure/source_identity_cache.nim`, and
     `src/verification/batch_uap/refactor_vfs.nim`.
   - These are the exact modules behind the 24 remaining `importc` anchors.
     Every flagged declaration is a POSIX syscall or struct wrapper (`mmap`,
     `munmap`, `madvise`, `open`, `close`, `read`, `write`, `fsync`, `rename`,
     `unlink`, `mkdir`, `access`, `fstat`, `flock`, `unshare`, `struct stat`).
     No `dynlib` declaration was added, and new `importc` users outside the
     registry still fail.

4. `src/core/domain_layout.json`
   - Added the 35 legacy top-level `src/core/` modules to `root_primitives`.
     These shared core modules predate the v4 domain layout; moving them would
     change import paths across the repository. New top-level core modules
     remain blocked by both the compile-time whitelist and nimtry.

5. `data/debt_reduction_baseline.json`
   - Lowered `nimtry_violation_count` and `nimtry_active_violations` from 4385
     to the newly measured count. This is strengthening, not weakening: the cap
     now tracks the real population instead of the stale 2026-12-03 ceiling.

6. `Makefile` (DLI-1B)
   - Added `sloc-verify` to `GATES_STATIC`, so the existing SLOC governance
     verifier now runs on the required `local-verify-static-ci` lane. The
     target was previously a sibling gate declared outside every gate set.

## Real debt repayments in this batch

- `src/verification/cert_builder.nim`: removed the duplicate
  `import verification/cert_vault_role` statement (`SAFETY-duplicate-import`,
  1 anchor).
- `src/gate/runners/release_version_gate.nim`: narrowed both bare `except:`
  handlers to `except CatchableError:` (`SAFETY-bare-except`, 2 anchors).

## Result

After regenerating the v3 baseline on the calibrated policy and the repaid
code, nimtry reports 665 anchored violations in 642 unique identities (warning
531, error 134). That is a decrease of 568 violations (46.1 percent) from 1233
with no new violation introduced. The remaining ledger still contains the
structural groups that require code repayment or further explicit calibration:

- `solid-ocp`: 167
- `feature-cardinality`: 163
- `soc-surface-area`: 91 findings, divided into 61 effective SLOC findings,
  26 exported function findings, and 4 import ceiling findings
- `ssot-type-duplication`: 80
- `safety-language-ban`: 28
- `hygiene-when-isMainModule-in-test`: 30
- `dry-duplicates`: 26
- `solid-forbidden-calls`: 16
- `solid-srp`: 11
- `safety-forbidden-patterns`: 47 (no-main-module 21, bare except 9,
  include-guard 7, hardcoded-home 4, no-try-in-no-raise 4, weak-hash 2)
- `soc-leaf-module-imports`: 3
- `ssot-ratio-owner`: 2
- `soc-layer-imports`: 1
- `solid-forbidden-pragmas`: no remaining findings after the importc registry
  calibration in this record
- `soc-domain-placement`: 0 after root-primitive registration
- `safety-duplicate-import`: 0 after repayment

## Verification

Commands run on the calibration worktree (canonical main base `69d9484c8`):

- `make nimtry-baseline-check` accepts the regenerated v3 baseline.
- `./bin/nimtry --diff-baseline src/` reports New/Worsened/Improved/Resolved 0
  against the regenerated baseline.
- `./bin/nimtry src/` passes with the anchored 665-violation ledger.
- `make check-quality-gate` passes on the full tree.
- `make check-push-admissibility-integrity` passes with `sloc-verify` in
  `GATES_STATIC`.
- The quality ratchet gate passes with active violations equal to the lowered
  cap (665/665).
- `make sloc-verify` passes and the target is a member of `GATES_STATIC`.
- The full required CI lane and merge queue must remain green before landing.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub required status checks:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches
- GitHub merge queue:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-20. Basis: the owner's explicit selection of "policy calibration plus
real repayment in parallel" after the measured debt-population review. This
approval covers only the enumerated thresholds and registrations in this ADR.
