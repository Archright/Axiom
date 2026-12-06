# CI Epoch Record - make-probe contract step (2026-12-07)

> **Nature**: AGENTS.md section 2.5 CI Epoch Cutover record for a single
> workflow step addition (`axiom-operational-slice.yml`). The required context
> names, workflow paths, producers, rulesets, `ciEpochId`, production execution
> pin, and trust-surface manifest do not change.
> **Date**: 2026-12-07.
> **Work branch**: `ci/make-probe-contract-step` (clone-first, AGENTS.md section 2.7).
> **Worktree**: `/home/wintr/axiom-bypass-ledger` (WSL-native; Linux Nim 2.2.10).
> **Decision binding**: AGENTS.md section 2.5, section 2.6;
> `docs/agents/ci_epoch_cutover.md`.

---

## 1. FREEZE (AGENTS.md section 2.5 step 1)

| Item | Value |
|---|---|
| freeze tag | `ci-frozen-2026-12-07-make-probe-contract-step` - pushed to origin |
| tag object | `05f64b22486d3863294d7427d7695032ebb76476` |
| peeled tag target | `80421aed15c7666246689441b1683f118a9a7b37` |
| freeze target commit = branch base | `80421aed15c7666246689441b1683f118a9a7b37` |
| remote readback | tag `05f64b22...`; peeled `80421aed...` (`git ls-remote`) |
| frozen `axiom-operational-slice.yml` blob | `6cdc7b19e565fc8973e1a925d967992fcc99230c` |
| frozen `epoch_manifest.json` blob | `c5fe977f9d2353d341a66c7234d115f279d02596` |
| frozen `trusted_writer_set.json` blob | `3fbfde3862a5a76ccb00d1d786bf75bbd9703d58` |
| frozen `merge_admission.json` blob | `c4c647b74577d10f8491994e7b032b5781574f6f` |
| frozen `admission-check.yml` blob = production pin | `81829f829af9ebc09b2d8396a93946f5850a26ef` |
| frozen `trust_surface_manifest.json` blob | `4701f157e83e5a69435c97bb9b11130b34bc1335` |
| frozen `publication-integrity.yml` blob | `41b04888c53bc51f405c519eb0ff40dea9d04463` |
| frozen `generation-acceptance.yml` blob | `f407f7245ad4eb3cc95cf42a66473258c2aef2ca` |
| frozen `bsec-integrity.yml` blob | `0d9a598c54b413b83f99d156ac0e9698e571616e` |
| rollback basis | the frozen `axiom-operational-slice.yml` blob above; a rollback restores exactly this content |

The freeze target is the branch base because this change is a native MERGE whose
first parent is live `main` at merge time.

### 1A. RE-FREEZE AMENDMENT - base advanced to `98716510` (2026-12-07)

Section 1 is the original freeze and stays unchanged as the historical record.
While PR #1072 was open, live `main` advanced from `80421aed` to
`98716510de7e79cb38f8064d65dbf0135f60da93` (the merge commit of PR #1071).

A mechanical readback compared all fifteen frozen-surface paths between
`80421aed` and `98716510`: the five App-17 workflows, `admission-check.yml`,
`admission-gate-v2.yml`, `certificate-mint.yml`, `setup-axiom-toolchain/action.yml`,
`epoch_manifest.json`, `trusted_writer_set.json`, `merge_admission.json`,
`trust_surface_manifest.json`, `repository_surface.json`,
`tests/ci/test_vs0_admission_aggregate_fail_closed.nim`, and
`tools/surface_guard.nim` are all byte-identical (`DIFF_COUNT=0`). The epoch is
still `N+20` and the production pin is still
`81829f829af9ebc09b2d8396a93946f5850a26ef`. The freeze therefore still pins the
exact active CI contents; only the commit pointer of live `main` moved.

Per the PR #1037 precedent (section 1A.6 rule 2), an additional annotated freeze
tag is created at the new base and pushed before the landing:

| Item | Value |
|---|---|
| re-freeze tag | `ci-frozen-2026-12-07-make-probe-contract-step-n20-9871651` - pushed to origin |
| tag object | `b708d77c5c86c271bed76232b1638efd64eb7e73` |
| peeled tag target = live `main` | `98716510de7e79cb38f8064d65dbf0135f60da93` |
| remote readback | tag `b708d77c...` (`git ls-remote`) |
| drift verdict | 0 of 15 frozen-surface blobs differ; `ciEpochId` `N+20`; pin `81829f82` unchanged |

The landing merge takes `parent1` from live `main` at merge time. The landing is
admissible only when every frozen-surface path is still byte-identical between
`80421aed` and `L`, `L` is a descendant of `98716510`, the six paths this PR
changes (the workflow and this record) have the same blob in the predicted
landing tree as in the final head, and the merge queue is empty.

## 2. RECORD (step 2)

### 2.1 Change summary

| Surface | Change |
|---|---|
| `.github/workflows/axiom-operational-slice.yml` | one step added to the existing `axiom-operational-slice` job (after the L4 observation-reuse contract step): `Contract G2 — make-probe tri-state adapter` |

PR head blob for the changed workflow: `b022e98b47456f902e3a38128787a514176fbf6d`.

The step runs the already-committed G2 member
`tests/unit/test_make_probe_integration.nim`:

```text
AXIOM_HERMETIC_BUILDING=1 nim c -r --hints:off \
  --nimcache:build/nimcache/make_probe_contract \
  -o:build/make_probe_contract/test_make_probe_integration \
  tests/unit/test_make_probe_integration.nim
```

### 2.2 Authority invariant - what does not change

| Element | State |
|---|---|
| Required context count | 6 - no context added or removed |
| Job id / check-run name | `axiom-operational-slice` - unchanged (no job-level `name:`) |
| Job timeout | 20 minutes - unchanged |
| Job DAG edges | unchanged (`readiness-payload` `needs` unchanged) |
| Triggers | unchanged (`pull_request` + `merge_group` + `push` main + `workflow_dispatch`) |
| Workflow path / producer | unchanged |
| `ciEpochId` / production pin | `N+20` / `81829f829af9ebc09b2d8396a93946f5850a26ef` - unchanged |
| Trust-surface manifest | unchanged (the path was already listed; contents are what change) |
| Rulesets | not modified |

### 2.3 Why the trust-surface lane

`.github/workflows/axiom-operational-slice.yml` is a FROZEN path in
`config/policy/trust_surface_manifest.json`, so the independent App
`admission-check` denies this candidate by blob inequality against
`B_mg` and reports `TRUST_SURFACE_MODIFIED` (`dryRunExit` 0). The landing is the
audited break-glass lane with a per-PR human decision (MUST-T2 / MUST-T2a).

## 3. LOCAL / TARGETED VERIFICATION (steps 6-7)

| Check | Command | Result |
|---|---|---|
| YAML well-formed + step placement | `python3` `yaml.safe_load`; job timeout, step count, inserted index | `yaml OK`; timeout `20`; inserted index `12` |
| Step command executes on the real machine | the exact `run:` body above | `[OK]` 4/4 probe cases |
| Contract G2 on the branch tree | `make verify-contract-unit` | PASSED (10/10 suites incl. probe) |
| Pre-commit / pre-push gates | git hooks | PASS |

## 4. PRODUCTION ACCEPTANCE (step 9)

Acceptance is evaluated at landing, not by this PR's own run (a PR touching the
frozen workflow cannot receive the App admission-check). The required
observation is the post-merge `main` push run of `axiom-operational-slice`:

| Item | Expected |
|---|---|
| Landing | native MERGE, `parent1` = live `main` at merge time, `parent2` = final PR head |
| New step | present in the post-merge run and green |
| Job wall time | strictly below the 20-minute bound (pre-change measured 128 s) |
| Required contexts | all 6 success |

Findings are appended in section 5 after the landing.
