# Lean verification authority: removal of the proof-hash skip (2026-12-25)

Date: 2026-12-25 (UTC). Repository: Archright/Axiom. Base: main at
`7024fa80c0ba17fd1e5fa4e1c8d8abec5ff5d2c7` (PR #1563 merged).

## 1. Change

`src/verification/lean_build_sandbox.nim verifyWithSandbox()` no longer
consults `.axiom/cache/lean_verify_hash.txt`. It always creates a fresh
sandbox copy of `proofs/`, runs `lake build`, and destroys the sandbox. The
partial hash helpers (`computeProofsHash`, `loadProofsHashCache`,
`saveProofsHashCache`) and the `ProofsHashCachePath` constant are deleted;
the generated type registry `src/generated/type_registry_metadata.json` was
regenerated with `AXIOM_ALLOW_TYPE_REGISTRY_WRITE=1 bin/hermetic_build`
(three entries removed).

The audit conclusion recorded in
`docs/evidence/per_shard_toolchain_scope_2026-12-24.md` section 4 stands:
the hash walked `proofs` only two levels deep, hashed only `*.lean`, and had
no toolchain or external-package binding, so a hash match could not stand in
for Lean verification. Restoring the full Lake build as the authority is the
remediation chosen in this follow-up.

## 2. Non-full lane check

Before removal, the lanes that call `ax prove` were enumerated:

- Full-scope lanes that run the real `ax prove` against `proofs/`:
  `axiom-operational-slice` (default full scope; determinism ratchet,
  `verify-contract` / G7 lane, `vkd recover` cycles),
  `release-ship` `launch-evidence` (full scope; `evidence-reproduction`),
  `fresh-prove-observation` (full scope), and gateway shard 3 (policy
  `toolchainScope: full`, LG-012 `productization_start_vertical_slice`).
- `kani-c3-refutation` uses `--project` / `--backend kani` and
  `byo-agent.yml` `prove` uses `--project`; both are external-subject mode,
  where `resolveLeanVerifyJson()` returns nil before Lean verification, so
  they never depended on the hash skip.
- `release-ship` `assemble-bundle` (nim scope) only runs `bin/ax --version`
  through `bundle_tool`; it does not invoke `ax prove`.
- The seven nim-scope gateway shards do not include LG-012 and do not run
  `ax prove`.

No non-full lane relied on the hash-skip path.

## 3. Tests

- New `tests/ci/test_lean_verify_no_hash_skip.nim` (registered in Makefile
  `test-unit`): asserts that the module source and the type registry carry no
  removed hash-cache symbols, and that with a pre-seeded
  `.axiom/cache/lean_verify_hash.txt` and a fake `lake` on `PATH`,
  `verifyWithSandbox()` actually invokes the fake `lake` and returns its
  output (no skip message).
- `tests/verification/test_lean_sandbox.nim` had five calls to
  `createSandbox()` without the required `uuid` argument (pre-existing
  compile break); switched to `createSandboxWithUuid()`. The suite now passes
  (16 checks, including the two real-Lean end-to-end cases).
- `tests/cli/test_lean_verify.nim` passes (no hash dependency).
- `tests/unit/test_type_registry_drift.nim` passes against the regenerated
  registry.
- `tests/gateway/deterministic_parallel_proof_test.nim` compiles.
- Local fresh `lake build` on a copy of `proofs/` without `.lake` measured
  14.2 s real (21 jobs, exit 0) on the 16-vCPU workstation. The required
  `axiom-operational-slice` job of run `51614317426` on main
  (`7024fa80c`) took 3 m 53 s against its 20-minute timeout and the
  `gateway / gateway-shard (3)` job of run `51606641366` took 64 s against
  its 25-minute timeout; both job timeouts leave room for the added fresh
  builds.

## 4. Trust surface and closure

No `.github/workflows/**`, `config/policy/**`, or
`.github/actions/**` file changed; the TWS producer pins and the
`ci-cache-publisher.yml` `TOOLCHAIN_PIN` are unchanged, and no Worker
transition deploy or cleanup was required. `tools/hermetic_build.nim` is a
closure member but was not edited. The checker closure change is a
value-only reanchor of `src/verification/lean_build_sandbox.nim` (the path
set is unchanged); `bin/reanchor_pin --ref HEAD` and
`bin/epoch_transaction_gate --diff` were run against the branch head.

## 5. Rotation allowlist registration (ADR-0025 Amendment A40)

The first merge_queue attempt (`admission-gate` run `51625980589`, candidate
`dd070b0e7ab5b1ace9d9ee681500a7726c72ce41`) was rejected with
`ROT_ALLOWLIST`: editing the trusted-closure member
`src/verification/lean_build_sandbox.nim` classifies the delta as ROTATION,
and of the eight changed paths four were outside the allowlist —
`docs/evidence/lean_verify_hash_skip_removal_2026-12-25.md`,
`docs/evidence/s2_protocol.md`, `tests/ci/test_lean_verify_no_hash_skip.nim`,
and `tests/verification/test_lean_sandbox.nim` (`oldAnchorOk` and
`newAnchorOk` were both true).

Following the A33-A39 precedent, ADR-0025 Amendment A40 registers exactly
those four paths in `RotationAllowlistExtra` (`src/cli/merge_cli.nim`), with
an A40 suite in `tests/cli/test_merge_cli.nim` (the measured delta qualifies
for ROTATION; same-directory, exact-prefix, and sibling neighbors still deny
`ROT_ALLOWLIST`; the registration is inert on NORMAL; a stale head pin still
denies `ROT_NEW_PIN` before trust-surface routing). The local evaluation of
that suite passed 294 checks with 0 failures.

Because `src/cli/merge_cli.nim` is itself a trust-surface path for merge
admission, the amended delta now reaches the `TRUST_SURFACE_MODIFIED`
manual-merge route (the same route PR #1560 took for its closure-registration
delta) rather than `ROT_ALLOWLIST`. Membership is unchanged (878 members);
the closure document was reanchored for the `src/cli/merge_cli.nim` blob.
`bin/reanchor_pin --ref HEAD` reported `OK no-drift`,
`bin/epoch_transaction_gate --diff origin/main HEAD` returned exit 0 with the
value-only reanchor note, and `bin/surface_guard` on base policy v124
reported PASS with 0 violations for the 11 changed paths.
