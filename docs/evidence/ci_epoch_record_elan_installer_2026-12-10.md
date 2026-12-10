# CI Epoch Record - elan v4.5.0 installer asset pin (2026-12-10)

- **Status**: DRAFT / PRE-MERGE. Prepared for the architect's audited
  break-glass authorization. The agent has not mutated rulesets, bypassed
  admission, or executed a break-glass merge.
- **Binding**: AGENTS.md §2.5 (CI Epoch Cutover) and §2.6 (Change Invariant);
  `docs/agents/ci_epoch_cutover.md` freeze -> record -> tombstone -> new epoch
  -> atomic binding update -> local/targeted verification -> short validation
  -> canonical cutover -> production acceptance -> rollback.
- **Work branch**: `ci/elan-installer-v450`, based on `origin/main`
  `466d48d2ae1ac1c85409f76acc7b7fd4c3303b09`.
- **Freeze tag**: `ci-epoch-pre-elan-installer-2026-12-10` ->
  `466d48d2ae1ac1c85409f76acc7b7fd4c3303b09` (annotated tag object
  `efad24cfd9faa7232b91c92466ee761f21fc4e7c`). Local only at record time;
  pushed with this branch.
- **Action commit**: `13a732b7a84cb5cb8ddc51110660e43d0fc94fdd`
  (`fix(ci): pin elan installer to versioned release assets`).
- **Caller-pin commit**: the commit carrying this record; pins reference the
  action commit above.

## 1. Defect: the pinned shim did not pin the installer

`.github/actions/setup-axiom-toolchain/action.yml` pinned the public
`elan-init.sh` bootstrap by SHA256. That file is a shell shim: it resolves
`ELAN_UPDATE_ROOT="https://github.com/leanprover/elan/releases"` and downloads
`releases/latest/download/elan-*.tar.gz`. Pinning the shim therefore left the
actual installer binary as a moving `latest` target.

Measured on 2026-12-10:

| Fact | Value |
|---|---|
| Old shim commit / SHA256 | `55dc2814` / `a620ff1641616222c8d37c54845492004bb84d6877cdbc944dd65c1aa685bf53` |
| New shim commit / SHA256 | `a39a93da45933cf1244b1cda1a300b5804366a15` / `4e745b036b1b79a11c88efd607032cf10bf81ed51eada7a8428078975cb26727` |
| Old CI result | fail-closed on the shim SHA mismatch |
| Old shim transitive target | `releases/latest/download/elan-*` (unpinned) |

Updating only the shim hash would restore a green run while leaving the
installer binary unpinned. The direct release asset is the control.

## 2. Change: direct versioned assets + atomic caller pins

| File | Change |
|---|---|
| `.github/actions/setup-axiom-toolchain/action.yml` | Replace the shim fetch with `case "$(uname -m)"`: `aarch64` -> `elan-aarch64-unknown-linux-gnu.tar.gz`, `x86_64` -> `elan-x86_64-unknown-linux-gnu.tar.gz`; download from `releases/download/v${ELAN_VERSION}/${ELAN_ASSET}`; verify the per-arch SHA256; extract to `$RUNNER_TEMP/elan-installer`; execute the verified `elan-init` with `--default-toolchain leanprover/lean4:v4.33.0`; remove installer bytes. Unsupported architectures fail closed. |
| `tests/ci/test_elan_installer_pin.nim` | Pure static contract: version, both arch asset names and SHA256 values, versioned URL, SHA verification before extraction, pinned toolchain, and absence of the shim/latest URLs in executable lines. |
| `.github/workflows/tests-ci-unit-diagnostic.yml` | Non-blocking pull_request diagnostic step runs the new contract test. |
| `docs/spec/lean_toolchain_binding_quirks.md` | Documents the moving bootstrap quirk and the measured direct-asset resolution. |
| `.github/workflows/admission-gate-v2.yml` | Toolchain `uses:` pin `70eb6f01...` -> `13a732b7...`; pin commentary updated. |
| `.github/workflows/ci-cache-publisher.yml` | `TOOLCHAIN_PIN` and all three `uses:` pins `70eb6f01...` -> `13a732b7...`. |
| `docs/evidence/ci_epoch_record_elan_installer_2026-12-10.md` | This record. |

Verified asset identity:

| Runner | Asset | SHA256 |
|---|---|---|
| x86_64 | `elan-x86_64-unknown-linux-gnu.tar.gz` | `797beeb1244d07a6887942f85b32b5c03339c5a69adbb24ffa6ca747eb6bd5e4` |
| aarch64 | `elan-aarch64-unknown-linux-gnu.tar.gz` | `bcbd317af7c5b6a14c55cbaa601045f4bd2513ec36ae38cc0764bd894e270695` |

Measured: the x64 archive's installer installed Lean 4.33.0 in an isolated
`HOME`; the arm64 archive contains a valid aarch64 static ELF. The `v4.5.0`
GitHub release reports `immutable: false`, so the SHA256 values - not tag
immutability - are the fail-closed control.

The action body changes `script_hash` (`sha256(action.yml + nimble.lock)`);
every A-layer and B-layer cache key rotates exactly once. This is the expected
one-shot cold boundary, not a retrieval failure.

## 3. Trust anchors and unchanged authority

| Element | State |
|---|---|
| `config/policy/epoch_manifest.json` | `ciEpochId=N+22`, `productionExecutionPin=a85001b90d2310dcc4e6b9ea1a04514bad4619d9`, `mode=ci-migration` - unchanged |
| `config/trusted_writer_set.json` | `trustedAdmissionWorkflowSha=a85001b90d2310dcc4e6b9ea1a04514bad4619d9` - unchanged |
| `.github/workflows/admission-check.yml` blob | `a85001b90d2310dcc4e6b9ea1a04514bad4619d9` - unchanged |
| `config/policy/trust_surface_manifest.json` | path list only - unchanged |
| `config/executor_authority.json` | unchanged; #1165 changed the same action path without a set refresh, and the base action blob `f927e6af39742ba64dbe1a1639c21b66683b3b22` is not a current set member. The mint-domain set is not the CI epoch binding target; the run must still be checked for `EXECUTOR_MISMATCH`. |
| `src/gate/slice_catalog.nim`, `src/cli/merge_cli.nim` | unchanged; no slice, required-check, or caller-DAG change |
| Live ruleset | expected unchanged: 7 required contexts, `bypass_actors=[]` |
| `Makefile` | unchanged |

No epoch manifest field, TrustedWriterSet value, admission-check blob, or
required-check set is rotated. The explicit epoch rotation for this cutover is
the freeze tag plus this record; the action pin is not
`productionExecutionPin`.

`.github/actions/setup-axiom-toolchain/action.yml` and
`.github/workflows/admission-gate-v2.yml` are trust-surface paths. A PR that
changes them is expected to be denied by the independent App verifier's
byte-equality judgment at the merge-group venue. The audited MUST-T2
break-glass lane is the landing authority.

## 4. Verification performed

- Direct x64 archive downloaded, SHA256 checked, extracted, and executed in an
  isolated `HOME`; Lean 4.33.0 installed and `lake` probe passed.
- Direct arm64 archive downloaded, SHA256 checked; archive contains an aarch64
  static ELF.
- `nim c -r tests/ci/test_elan_installer_pin.nim`: 5/5 PASS.
- PyYAML `safe_load`: PASS for `action.yml`,
  `tests-ci-unit-diagnostic.yml`, `admission-gate-v2.yml`, and
  `ci-cache-publisher.yml`.
- `bash -n` on the extracted elan install step: PASS.
- `tools/ci/validate_workflow_shell.sh`: PASS, 285 run blocks, 0 failures,
  0 lane-guard violations, 0 required-context violations.
- `bin/build_all_gates --release`: 81/81 built.
- Pre-commit: `nim_check_gate` PASS; `anti_theater_gate` PASS;
  `layer_enforcement_gate` PASS; `stale_cert_gate` PASS; publication
  provenance PASS.
- `make check-repository-surface`: PASS, policy v118, changeCount 4
  (3 modify + 1 add), no violations.
- `make check-epoch-transaction`: PASS in `--diff 466d48d2 HEAD` mode (no
  epoch binding target changed; catalog / manifest / engine / pin aligned).
- `git diff --check`: PASS.

Short validation was performed on PR #1182 after the branch and freeze tag
were pushed. Observed:

| Check | Result |
|---|---|
| `tests-ci-unit-diagnostic` run `48574798808` / job `149252297453` | PASS; `test_elan_installer_pin` 5/5, including the moving-URL absence assertions |
| x64 `axiom-operational-slice` run `48574798690` / job `149252297089` | PASS; `elan-x86_64-unknown-linux-gnu.tar.gz: OK`; `info: default toolchain set to 'leanprover/lean4:v4.33.0'` |
| aarch64 `gateway / candidate-build-arm` run `48574799034` / job `149253442969` on `ubuntu-24.04-arm` | PASS; `elan-aarch64-unknown-linux-gnu.tar.gz: OK`; `info: default toolchain set to 'leanprover/lean4:v4.33.0'`; candidate build OK |
| `static-gates`, `bsec-integrity`, `publication-integrity`, `repository-surface`, `generation-acceptance`, `readiness-*` | PASS |
| `gateway / gateway-shard (0..7)`, `gateway / ci-bootstrap`, `gateway / gateway-identity-gate`, `gateway / proof-reconcile` | PASS |
| `attest / admission-check`, `verdict / admission-check`, `mint-prepare / prepare`, `mint-publish / publish` | PASS |

No `sha256 mismatch`, `unsupported runner architecture`, or `releases/latest`
fetch appeared in the action logs. `admission-check` still has a separate
pending App check-run at record time; it is not claimed as green here.

## 5. Short validation and production acceptance

The short-validation requirements described below were satisfied on PR #1182
during the recorded GitHub Actions runs:

1. `tests-ci-unit-diagnostic` runs `test_elan_installer_pin` and reports PASS.
2. At least one x64 runner and one aarch64 runner execute the updated action,
   install Lean 4.33.0, and pass the `check_lake_probe` guard. The arm64
   observation is required because the direct-asset branch is
   architecture-dependent.
3. No `sha256 mismatch`, `unsupported runner architecture`, or
   `releases/latest` fetch appears in the action logs.
4. `admission-gate-v2` and `ci-cache-publisher` YAML parse and the workflow
   shell gate stays green.

Production acceptance after landing:

1. The action pin readback on `main` is
   `13a732b7a84cb5cb8ddc51110660e43d0fc94fdd` in both caller workflows.
2. The freeze tag and branch are on GitHub; the tag peels to
   `466d48d2ae1ac1c85409f76acc7b7fd4c3303b09`.
3. A merge-group run on the landing commit exercises the new action and does
   not observe `EXECUTOR_MISMATCH`.
4. `#1180` is rebased onto the post-cutover `main` and its gateway/admission
   checks are rerun; this cutover does not itself advance PR-A.
5. If the audited break-glass cycle is used, both ruleset snapshots are
   restored and `bypass_actors` reads back length 0 before landing is declared
   complete.

## 6. Rollback

- **Primary**: revert the caller-pin commit and the action commit; both
  workflows return to `70eb6f01...` and the action to the old shim-pin body.
  The old body remains reachable in Git history.
- **Freeze reference**: `ci-epoch-pre-elan-installer-2026-12-10` is the
  immutable pre-cutover baseline.
- **No data/authority rollback**: no epoch manifest, TWS, admission-check,
  ruleset, SliceCatalog, or merge_cli change is made. Reverting the action
  restores the previous cache-key domain; the one-shot cold cache is not
  repaired retroactively.
- **Break-glass**: if used, restore both ruleset snapshots and verify
  `bypass_actors=[]`; the agent does not execute this step.

## 7. Audit scope to record at landing

1. PR number, final head SHA, base `main` SHA, action commit SHA, and the exact
   pin diff.
2. Short-validation run IDs and the x64/arm64 action observations.
3. App `admission-check` verdict or denial reason and the architect's
   point-in-time MUST-T2 approval (message + timestamp) before any break-glass
   command.
4. Ruleset snapshots and bypass actor/mode, the merge command, the restore
   command, and the post-restore readback.
5. Post-merge pin readback on `main` and the `#1180` rebase/rerun evidence.

## 8. Landing status

**DRAFT / PRE-MERGE.** No break-glass command has been executed by the agent.
The action commit and this record are on `ci/elan-installer-v450`; the branch
and freeze tag are pushed, and PR #1182 is open as a draft. All workflow checks
observed above are green; the independent App `admission-check` check-run was
still pending at record time. Landing requires the architect's specific,
point-in-time MUST-T2 authorization. On landing, append the merge commit,
break-glass audit references, and post-merge observation.