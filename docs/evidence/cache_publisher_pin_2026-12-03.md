# Cache publisher toolchain pin — 2026-12-03

## Change

PR #976 (merge `100d7a26`) aligned `ci-cache-publisher` with the consumer's local
`setup-axiom-toolchain` action body.

- Publisher pins: `d6cf8a6123fea5459a0f52fe699730213b24c2f8` → `842ebd6311d28ba9a15d29d46a9d668c27577596`
- `action.yml` body at the new pin: `3a2779717a92446b66728f2269e9fa75ab8e17069090b6429f7ffd06626f4ceb`
- `action.yml` body at the old pin: `bef6a8e0c6ec6c5bf1ecee29f3fa0a2ab7912c7f57630772d8c780bb0f29d6f6`
- Job-level `TOOLCHAIN_PIN` + static all-pins guard + `verify`/`verify-base` action-body guard.
- No trust-surface file changed.

## Pre-fix observation

Merge-group run `47048938185` (PR #976):

- consumer requested key:
  `axiom-b-2aa522dd6469ce9f1ac699b63eb82b103a0224ba-0d6eb05705a881593cf1b699b6456122df627a9ae375223abdd2fd83d8124399`
- `AXIOM_CACHE_B_RESTORE: exact-hit=` (empty)
- `MINT_PUB_AX: B-layer supply unusable (exact-hit='', bin/ax present=no)` → cold `ci-compile-ax`
- P3 cold build window: 06:25:05Z → 06:26:33Z (~88s)
- `mint-publish / publish` job: 3m18s

This run started before the fix reached the default branch, so the publisher
workflow still used the old pin. It is the pre-fix control, not the post-fix
acceptance observation.

## Local verification of #976

- `make check-workflow-shell-syntax` → PASS (292 run blocks, 0 failures)
- `make build` → PASS
- `make check-determinism` → PASS
- `make test-fast-one T=tests/ci/test_s5_build_skip.nim` → PASS

## Post-fix acceptance

The first post-fix merge-group is expected to cold-build once because the
new-key B cache has not been seeded yet. Acceptance is:

1. first post-fix group: publisher saves under the consumer-requested key;
2. second group within 60 minutes: `AXIOM_CACHE_B_RESTORE: exact-hit=true`,
   `MINT_PUB_AX: cache-exact-hit(provenance-verified)`, and no cold
   `ci-compile-ax` in `mint-publish`.

If no second group occurs within 60 minutes, persistence is `UNKNOWN`.
