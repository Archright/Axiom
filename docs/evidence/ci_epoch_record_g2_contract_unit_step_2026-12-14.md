# CI Epoch Record - G2 contract-unit CI step (2026-12-14)

> **Nature**: AGENTS.md section 2.5 CI Epoch Cutover record for a single
> workflow step replacement in `axiom-operational-slice.yml`. The required
> context names, workflow paths, producers, rulesets, `ciEpochId`, production
> execution pin, and trust-surface manifest do not change.
> **Date**: 2026-12-14.
> **Work branch**: `ci/g2-contract-unit` (clone-first, AGENTS.md section 2.7).
> **Worktree**: `/home/wintr/axiom-g2` (WSL-native; Linux Nim 2.2.10).
> **Decision binding**: AGENTS.md section 2.5, section 2.6;
> `docs/agents/ci_epoch_cutover.md`.

---

## 1. FREEZE (AGENTS.md section 2.5 step 1)

| Item | Value |
|---|---|
| freeze tag | `ci-frozen-2026-12-14-g2-contract-unit-pre` - pushed to origin |
| tag object | `24ec4200c44b623bd696cd25d4f73651d7695c8b` |
| peeled tag target = branch base | `3086c2ea260593a994c1bedb37de9fba20e16464` |
| remote readback | tag `24ec4200...`; peeled `3086c2ea...` (`git ls-remote`) |
| frozen `axiom-operational-slice.yml` blob | `eaa9751eaa29f65bfc2dc2c3547e2f8f8d91fbfe` |
| frozen `epoch_manifest.json` blob | `68606af5209e0f4e4932e3cda79601eab0bac77a` |
| frozen `trusted_writer_set.json` blob | `9ab25882cb41b1fc2e099a984de1b4bc23bba711` |
| frozen `merge_admission.json` blob | `b4183c06f6133e6dbc1433f2976fe4bed02cf003` |
| frozen `admission-check.yml` blob = production pin | `5bd930f0a36c460f4aea683142acc2e281089b88` |
| frozen `trust_surface_manifest.json` blob | `aa3a226ad1cf837f7b662896a7661c04aaf3fa40` |
| frozen `publication-integrity.yml` blob | `41b04888c53bc51f405c519eb0ff40dea9d04463` |
| frozen `generation-acceptance.yml` blob | `f407f7245ad4eb3cc95cf42a66473258c2aef2ca` |
| frozen `bsec-integrity.yml` blob | `0d9a598c54b413b83f99d156ac0e9698e571616e` |
| frozen `admission-gate-v2.yml` blob | `68d7b2ecf2ae31cf20d833ce4b9877321c2f6d66` |
| frozen `setup-axiom-toolchain/action.yml` blob | `49bd76e8ba620eaf825fb676b63acb0b01f393d1` |
| rollback basis | the frozen `axiom-operational-slice.yml` blob above; a rollback restores exactly this content |

The freeze target is the branch base because this change is a native MERGE whose
first parent is live `main` at merge time.

---

## 2. RECORD (step 2)

### 2.1 Change summary

| Surface | Change |
|---|---|
| `.github/workflows/axiom-operational-slice.yml` | step 13, the single-file make-probe step, is replaced by one step that runs the canonical G2 target `AXIOM_HERMETIC_BUILDING=1 make verify-contract-unit` |
| `docs/spec/verify_contract_coverage_matrix.md` | the G2 row and the CI entrypoint inventory now record CI execution in place of the local-only status |
| `docs/spec/productization_contract_freeze_v1.md` | SSOT anchor correction only: the CI wiring row no longer names the retired `ci.yml`; section 4 is unchanged |
| `Makefile` | the pre-2026-12-14 comment that claimed CI uses a single `run: make verify-contract` call is replaced by the measured wiring |
| `docs/evidence/ci_epoch_record_g2_contract_unit_step_2026-12-14.md` | this record |

PR head blob for the changed workflow: `58ef9abf1a7b1bfe21093ea3944e25a28f25d70e`.

The step runs the already-committed G2 target. `CONTRACT_UNIT_TESTS` holds ten
members; the target runs each member with `nim c -r` and exits non-zero on the
first failure, so the step is fail-closed under the job's `set -euo pipefail`.
`test_make_probe_integration.nim` is one of those ten members, so the removed
single-file step is fully subsumed and no test runs twice.

Tombstone: the prior step name (`Contract G2 - make-probe tri-state adapter`) no
longer exists in the workflow. It is not a required context, and its only other
reference is the historical 2026-12-07 epoch record.

### 2.2 Authority invariant - what does not change

| Element | State |
|---|---|
| Required context count | 7 - no context added or removed |
| Job id / check-run name | `axiom-operational-slice` - unchanged (no job-level `name:`) |
| Job timeout | 20 minutes - unchanged |
| Job DAG edges | unchanged |
| Triggers | unchanged (`pull_request` + `merge_group` + `push` main + `workflow_dispatch`) |
| Workflow path / producer | unchanged |
| `ciEpochId` / production pin | `N+24` / `5bd930f0a36c460f4aea683142acc2e281089b88` - unchanged |
| Trust-surface manifest | unchanged (the path was already listed; contents are what change) |
| Rulesets / App | not modified by this change |

### 2.3 Trust-surface lane

`.github/workflows/axiom-operational-slice.yml` is a frozen path in
`config/policy/trust_surface_manifest.json`, so the independent App
`admission-check` compares the subject blob against the base. Under ADR-0054 the
App auto-admits a surface whose only reasons are mismatch entries; a change
confined to plain manifest paths produces only that reason class. This record
does not claim an App verdict that was not measured; the verdict is read from the
check run at the PR venue.

### 2.4 Scope boundary - what this record does not claim

This change wires G2, the contract-preservation unit bucket, into the existing
required job. It does not by itself restore the frozen preservation contract.
Section 4 of `docs/spec/productization_contract_freeze_v1.md` states that
`make verify-contract` is wired into CI as a single invocation; no tracked
workflow invokes that wrapper, and this change does not create one. That sentence
stays unfulfilled and is tracked under issue #1252. The declared result name for
this change is limited to G2 CI enforcement.

---

## 3. LOCAL / TARGETED VERIFICATION (steps 6-7)

| Check | Observation |
|---|---|
| YAML well-formed + step placement | parsed with PyYAML; job timeout `20`; step count `18`; the G2 step is index `13` |
| Target prerequisites | `verify-contract-unit` has no Makefile prerequisites, so the step does not rebuild `bin/ax` or touch the B-cache paths |
| Clean-tree contract | the ten members write only to `build/nimcache-verify-contract` and to gitignored `tests/` binaries; `git status --porcelain --untracked-files=all` is empty after the run |
| Cold local run | `AXIOM_HERMETIC_BUILDING=1 make verify-contract-unit` completed in 56.57 s on a cold nimcache with all ten suites passing |
| Static guard | `tests/config.nims` requires `bin/ax`; the job builds the release verifier at step 5, before the G2 step |
| Docs preflight | `tools/ci/docs_text_preflight.py --base origin/main` reports no error |

`tests/config.nims` is the reason the target needs an existing `bin/ax`: it
aborts when the binary is missing. In the job, the release verifier build is
step 5 and the G2 step is step 13, so the guard is satisfied by construction.

---

## 4. PRODUCTION ACCEPTANCE (step 9)

Acceptance is evaluated at landing, not by this PR's own run. The required
observations are:

| Item | Expected |
|---|---|
| Landing | native MERGE, `parent1` = live `main` at merge time, `parent2` = final PR head |
| Required contexts | all 7 success at the PR venue and at `merge_group` |
| G2 step | present in the `merge_group` run and in the post-merge `main` push run, and green in both |
| Job wall time | strictly below the 20-minute bound; the pre-change runs measured 4.9 to 7.4 minutes |
| Negative control | a candidate with an injected failing G2 member fails the required `axiom-operational-slice` context, so the merge queue refuses it |

The per-venue contract is the same ten-member test set executed independently at
the PR venue, the merge-group venue, and the post-merge main push. A failure at
the main push is a post-hoc regression observation; it does not revert the merge.
