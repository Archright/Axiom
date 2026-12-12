# N+24 admission caller-pin activation (2026-12-12)

- **Status:** pending landing record. This document accompanies the caller-pin rotation.
- **Context:** #1235 landed the core-purity `build_env` seed and rotated the admission blob pin to `5bd930f0a36c460f4aea683142acc2e281089b88` at merge commit `3c3093d87d59aa8d59302ac0f9621c913b6f5a89`. The merge-group caller still pinned `admission-check.yml@9d31ea48`, so L1 merge-group run `49014258785` executed the old workflow and failed on `generated/build_env`.
- **Change:** rotate both `admission-check` caller pins and `expectedSignerDigest` in `.github/workflows/admission-gate-v2.yml` to `3c3093d87d59aa8d59302ac0f9621c913b6f5a89`. `certificate-mint.yml@304f67fe` is unchanged. TWS/`productionExecutionPin` stay `5bd930f0`; no epoch manifest pin change.
- **Precedent:** caller-pin-only activation, same shape as #1205 (normal queue, no trust-surface refusal).

## Verification

- `make check-epoch-transaction`: pending on the PR head.
- `tools/ci/verify_trusted_writer_set.sh`: pending on the PR head.
- YAML parse and `git diff --check`: pending on the PR head.
- Merge-group core-purity execution: pending the PR's merge-group run.

## Trust / landing

Only `.github/workflows/admission-gate-v2.yml` changes in the trusted caller graph; no TWS or epoch pin rotation. Merge authority remains GitHub.
