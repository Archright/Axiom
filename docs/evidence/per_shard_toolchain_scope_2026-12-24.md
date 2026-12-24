# Per-shard toolchain scope landing and merge-group observation (2026-12-24)

Date: 2026-12-24 (UTC). Repository: Archright/Axiom. All run ids, job ids,
timestamps and durations below are read from the GitHub Actions runs and job
logs of this repository, not estimated.

## 1. Change landed

Pull request 1560 landed the per-test to per-shard Toolchain Scope change.
Policy amendment v124 landed first in pull request 1558 at merge commit
`de712a11d`, registering `config/policy/landing_required_gateway_tests.json`
as a CONTROLLED path. Pull request 1560 merged at 2026-12-24T14:36:24Z as
merge commit `8783b69ff7ef133072b2f864d48379fc0a1b76b9`.

The landing policy now carries `toolchainScope` on each of its thirteen
tests, with `revision: 3`. Only LG-012
(`tests/gateway/productization_start_vertical_slice_feature_test.nim`, which
runs `bin/ax prove`) is `full`; the other twelve tests are `nim`. The shard
requirement is `Scope(shard) = max_{t in Tests(shard)} Requirement(t)` with
`nim < full`, over the sorted `testPath` list partitioned by the existing
`NR % 8 == SHARD_INDEX` rule. The derived map is shard 3 = full and shards
0, 1, 2, 4, 5, 6, 7 = nim.

The commit chain inside the merge is `f8d68e3cf` (callee workflow, policy,
selector, checker recipe and tests; setup action pin `22ef4398b...` remains
valid because the action tree is unchanged), `5f2e357ea` (value-only checker
closure reanchor for `ci/checker.mk` and
`tools/ci/impact_closure_selector.nim`), and `7f6514f7f` (rotation of the
`gateway.uses` pin in `.github/workflows/admission-gate-v2.yml` to
`f8d68e3cff274f685c7e4586893cad479336ec0c`).

The new fail-closed subcommand
`bin/impact_closure_selector --shard-scope-audit <policy.json> <workflow.yml> 8`
runs inside `make test-gateway-shard-audit` on every shard. It validates every
test entry, derives the per-shard maximum, and requires the workflow matrix
`provision_scope` to equal the derived scope for every shard. The
`gateway-shard` matrix keeps `shard: [0, 1, 2, 3, 4, 5, 6, 7]` and adds
`include` entries carrying `shard` and `provision_scope`; this shape preserves
the job display name `gateway / gateway-shard (N)` (verified by a scratch
matrix probe where an include-only two-key matrix renamed jobs to `(0, nim)`).
The `Project deps` step in `gateway-shard` is gated on
`matrix.provision_scope == 'full'`, and the duplicate `Project deps` steps in
`candidate-build-arm` and `gateway-identity-gate` were removed because the
nim-scope action materializes the locked Nimble closure itself.

## 2. Cold merge group (run 51604157468)

The merge group run of pull request 1560 had id `51604157468`, created at
2026-12-24T14:24:44Z and completed success at 14:33:17Z, on merge commit
`8783b69ff7ef133072b2f864d48379fc0a1b76b9`. Its admission-gate conclusion was
success and every gateway job succeeded.

Job names were `gateway / gateway-shard (0)` through `(7)`, proving the
display-name contract held. Shards 0, 1, 2, 4, 5, 6 and 7 logged
`provision-scope: nim` and `AXIOM_CACHE_A_RESTORE: exact-hit=true` for the
arm64 nim A-layer key, followed by `AXIOM_CACHE_A_VERIFY: OK` and
`AXIOM_CACHE_A_PROBE: OK`. None of those seven jobs ran a `Project deps`
step and all of them passed their gateway tests (1 or 2 tests each). Shard 3
logged `provision-scope: full`, a cold A-layer restore, native installs
(Nim 1.2 s, Lean 11.7 s, Z3 1.3 s, jq 0.2 s), the gated `Project deps (full
scope only)` step (`deps installed (warm-equivalent)`), and passed its two
gateway tests. `candidate-build-arm` and `gateway-identity-gate` both ran
with `provision-scope: nim`, exact-hit true, and no `Project deps` step.

Each shard job log contained the `[shard-scope-audit]` lines: shard 3
reported `required=full workflow=full`, the other shards reported
`required=nim workflow=nim`, and the summary line reported 13 tests over 8
shards. The identity gate logged
`[identity-gate] expected=ALL entries=13 unique=13 duplicates=0 policy_total=13`
and the policy gate logged `[policy-gate] junit_files=8 executed(run)=13 failed=0`,
so the 13-test JUnit and evidence contract was preserved.

Job wall times in this cold run were 226 s for `candidate-build-arm`, 168 s
for `ci-bootstrap`, 72 s for shard 3, and between 29 s and 53 s for the other
seven shards. The cost of the cold full-scope install on shard 3 was about
15 s of native installation (about 20 s in the warm run), which put shard 3
in the middle of the shard range rather than at its head.

## 3. Warm merge group (run 51606641366)

The next merge group was for pull request 1561 on head
`fdc8d7bf9422fcb90ae11badf37530ff275c422e` (which includes the merged 1560
change). Its admission-gate run `51606641366` was created at
2026-12-24T14:39:38Z and completed success at 14:45:38Z. All gateway jobs
succeeded again, with the same eight job names.

Shards 0, 1, 2, 4, 5, 6 and 7 again logged `provision-scope: nim`, exact-hit
true, verify OK and probe OK, with no `Project deps` step. `candidate-build-arm`
(arm64) and `gateway-identity-gate` (x64) both restored the nim A-layer with
exact-hit true and ran no `Project deps`. Shard 3 ran `provision-scope: full`
with a cold full A-layer restore (there is still no default-branch producer
for the arm64 full key), installed the toolchain natively, ran the gated
`Project deps` step, and passed. The identity gate and the policy gate again
reported 13 of 13 tests executed with zero failures.

Job wall times in the warm run were 147 s for `candidate-build-arm`, 156 s
for `ci-bootstrap`, 64 s for shard 3, and 26 s to 69 s for the other seven
shards (shard 1 took 69 s and shard 5 took 55 s). Shard 3 with its full-scope
cold provisioning and the gated dependency step finished in 64 s, below the
slowest nim-scope shard in the same run. On this measurement, shard 3
provisioning is not the merge-group bottleneck, so the ARM64 full-scope cache
seed was deliberately not added in this change; the timing will be
re-measured before any such seed is considered.

## 4. Lean hash-cache audit

The audit item for this work asked whether
`src/verification/lean_build_sandbox.nim computeProofsHash()` is a sufficient
identity for skipping Lean verification. The finding is that it is not
sufficient. The function walks `proofs` only two directory levels deep and
hashes only files whose name ends with `.lean`. In the current tree it hashes
21 files and excludes the following inputs: `proofs/lake-manifest.json`,
`proofs/lean-toolchain`, `proofs/proof_witness.json`, the C shims
`proofs/IR/shm_shim.c` and `proofs/IR/fork_shim.c`, and any `.lean` file
nested three or more levels below `proofs`. It also has no binding to the
Lean toolchain identity or to external package identities. `lakefile.lean` is
hashed only because it currently sits in the top directory, not by design.
When `.axiom/cache/lean_verify_hash.txt` equals that hash,
`verifyWithSandbox()` returns `success: true` with the message `Lean verify
skipped` and never runs `lake build`.

Because the hash is incomplete, the audit conclusion is that full Lake
verification must be restored as the authority for Lean verification, or the
hash must be replaced by a complete input identity, in a separate follow-up
pull request that carries its own closure reanchor and tests. In this
per-shard scope change the hash cache was not used as a basis for skipping
Lean verification or for lowering any shard requirement: shard 3 remains
`full` precisely because LG-012 runs `bin/ax prove` and Lean. The remediation
is tracked as remaining work and is not claimed as done here. One caution for
that follow-up is that several non-full lanes invoke `ax prove` on runners
without a Lean toolchain and currently rely on the skip path; each such lane
must be checked before the skip is removed outright.

## 5. Trust surface and pins

No file under `.github/actions/setup-axiom-toolchain` changed in this work,
so the TWS producer pins (`trusted-writer-set.yml`, `action.yml`,
`verify_trusted_writer_set.sh`, `trusted_writer_set_gate.nim`) and the
`ci-cache-publisher.yml` `TOOLCHAIN_PIN` were unchanged and no Worker
transition deploy or cleanup was needed. The checker closure change was a
value-only reanchor with the 878-member path set unchanged.
`bin/reanchor_pin --ref HEAD --repo .` reported `OK no-drift` and
`bin/epoch_transaction_gate --diff` returned exit 0 with the diff-mode note
for the derived closure reanchor.

Local checks before merge included the shard scope audit positive and
negative test suites, the nimble closure and scope-wiring suite, the policy
and verification regressions, workflow YAML parsing, the workflow shell
validator (309 run blocks, 0 failures), the git access scan, and the surface
guard on the nine changed paths with policy version 124.
