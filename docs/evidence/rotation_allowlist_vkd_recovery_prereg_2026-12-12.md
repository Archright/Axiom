# Rotation allowlist prereg — PR-E1 VKD recovery (A24)

Date: 2026-12-12
Authority: ADR-0025 Amendment A24
Workstream: #697 / DEBT#548 PR-E1
Status: PRE-REGISTERED

## Rotation subject

PR-E1 adds `ax vkd recover` to `src/cli/vkd_sync_cli.nim`. That file is a
trusted-closure member, so the candidate delta is classified `ROTATION` even
though the command is additive and reads the existing `verification_scope.lock`.
The recovery path classifies the in-scope symbols as ADMITTED, STALE, MISSING,
or UNREACHABLE, re-proves only reachable stale/missing targets through the real
engine, writes a deterministic ledger under `build/vkd_recovery/`, and leaves
`data/baseline.json` byte-identical unless `--update-baseline` is explicit.

## Rotation companions

The rotation subject and its generated projection are already admitted:

- `src/cli/vkd_sync_cli.nim` — closure member (subject)
- `src/generated/type_registry_metadata.json` — A6 generated registry projection
- `Makefile` — already registered test-unit companion
- `config/trusted_checker_closure.json` — rotation pin, re-anchored for the two changed closure members

The remaining A24 companions are enumerated, not globbed:

- `docs/spec/697_cache_recovery_design.md` — PR-E1 live-denominator note
  aligned to the ratified 1-reachable/17-unreachable scope
- `tests/cli/test_vkd_recover.nim` — recovery contract test, wired into
  `make test-unit`
- `docs/evidence/rotation_allowlist_vkd_recovery_prereg_2026-12-12.md` — this
  prereg record

No non-member production `src/` path is admitted.

## Verification obligations

1. `tests/cli/test_vkd_recover.nim` passes: barrier classification, missing
   reachable target, stale sourceHash, deterministic identity digest, invalid
   input, and the CI `--update-baseline` rejection.
2. `make build` succeeds after the generated type registry is re-emitted.
3. `bin/derive_checker_closure --ref HEAD` still lists the closure member.
4. `data/baseline.json` is unchanged by the recovery tests.
5. A clean-tree re-prove restores a stale `normalizeMaxWorkers` certificate;
   `proximityScore` remains UNREACHABLE/out of scope for PR-E1.
