# CI Epoch Record - B-built core purity build_env seed (2026-12-12)

- **Context:** merge-group admission for L1 PR #1234 failed in `attest / admission-independents` before judging the candidate tree: `src/core/utils/constants.nim(3, 17) Error: cannot open file: generated/build_env`. The judge is intentionally built from B, and its Makefile target uses `--skipParentCfg --skipProjCfg`, so `config/vendors.nims` cannot seed the gitignored generated file on a fresh base checkout.
- **Branch:** `ci/core-purity-build-env-seed` (base `main` = `e01408dcd915dffdf6a4da9f1fcc34f3f2d6163b`).
- **Change class:** admission bootstrap repair. No gate predicate, threshold, scope, or authority change; no source or certificate change.

## Files

| File | Change |
|---|---|
| `.github/workflows/admission-check.yml` | before `make bin/core_purity_gate`, seed `src/generated/build_env.nim` from the tracked `.default` only when absent; fail closed if the default is absent. |
| `config/trusted_writer_set.json` | `trustedAdmissionWorkflowSha`: `5155055e93c2571d361fa8a5c2b3130426bc0e11` -> `5bd930f0a36c460f4aea683142acc2e281089b88`. |
| `config/policy/epoch_manifest.json` | `ciEpochId`: `N+23` -> `N+24`; `productionExecutionPin`: same new blob. |
| `docs/evidence/ci_epoch_record_build_env_seed_2026-12-12.md` | this record. |

New `admission-check.yml` blob sha: `5bd930f0a36c460f4aea683142acc2e281089b88`.

The seed is compile-only support for the B-side source scanner. The judge executes `core_purity_gate`, not `bin/ax`; it does not consume the build identity embedded in `build_env.nim`. The candidate tree remains data-only and is never executed by this step.

## Verification

- Reproduced the failure on a fresh `e01408dc` worktree: `make bin/core_purity_gate` fails with `cannot open file: generated/build_env`.
- Seeded `.default` and reran `make bin/core_purity_gate`: PASS.
- Pending on the PR: YAML parse, `verify_trusted_writer_set.sh`, and the merge-group admission lanes.

## Trust / landing

`.github/workflows/admission-check.yml`, `config/trusted_writer_set.json`, and `config/policy/epoch_manifest.json` are trust-surface members. This record does not claim a completed landing; any trust-surface landing must follow the documented audited break-glass lane and restore the queue/ruleset state afterwards. Merge authority remains GitHub.
