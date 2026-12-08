# CI Epoch Record — certificate-mint callee pin rotation (#1107 activation)

> **Binding**: AGENTS.md §2.5 (CI Epoch Cutover Protocol) and §2.6 (Change Invariant Protocol). This record activates an already-merged callee fix; it does not change epoch manifest values, the Trusted Writer Set, or the admission-check producer.
> **Author**: agent session, prepared for architect MUST-T2 authorization. The Agent does not mutate rulesets or execute the break-glass merge.
> **Date**: 2026-12-08 (UTC).
> **Work branch**: `fix/1107-cert-mint-pin-rotation-2026-12-08`, based on `origin/main` `94c87e699bfc83ddd4e31e3a41daa9d201abc001`.
> **Decision binding**: AGENTS.md §2.5·§2.6·§0.12; issue #1107; audited MUST-T2 trust-surface lane.

---

## 1. Defect: the pagination fix is merged but not executed

PR #1107 (`fix(ci): make ci-select-decision artifact lookup pagination-independent`) landed at merge commit `e736a55663289129a275af26ba743acda0a39960`. Its `.github/workflows/certificate-mint.yml` blob is `21ab9053b8c59fb0670cc6742097013c8e7f0e3d`.

The admission caller `.github/workflows/admission-gate-v2.yml` still pins the older callee commit:

```text
uses: Archright/Axiom/.github/workflows/certificate-mint.yml@a22b8e2881dc5c3fbd2d3fc277a1a403631ace2f
```

At the pinned commit `a22b8e2881dc5c3fbd2d3fc277a1a403631ace2f`, the certificate-mint artifact lookup is a single unpaginated GET; it has no `name=ci-select-decision` query and no bounded page loop. The pagination fix is therefore stranded on `main` and is not executed by the merge queue.

### Regression evidence (page-position dependence)

The GitHub artifacts endpoint is paginated (`per_page` max 100; default 30). Two merge-group observations with the same artifact count show the defect is nondeterministic:

| Run | Artifacts | `ci-select-decision` index (0-based) | Result |
|---|---:|---:|---|
| [47985910711](https://github.com/Archright/Axiom/actions/runs/47985910711) | 31 | **30** (page 2) | `mint-publish` failed: unpaginated lookup returned `count=0` |
| [47989792617](https://github.com/Archright/Axiom/actions/runs/47989792617) | 31 | **29** (page 1) | passed |

The failed run is the #1107 defect record. The fix in `21ab9053...` uses the documented exact `name` filter plus a bounded page loop:

```text
"https://api.github.com/repos/$GITHUB_REPOSITORY/actions/runs/$RUN_ID/artifacts?name=ci-select-decision&per_page=100&page=$page"
...
[ "$page" -le 20 ] || fail "... exceeded hard page cap (20) ..."
```

Reference: the GitHub REST API documentation for listing artifacts for a workflow run is available at <https://docs.github.com/en/rest/actions/artifacts#list-artifacts-for-a-workflow-run>.

## 2. Change: activate the fixed callee

| File | Change |
|---|---|
| `.github/workflows/admission-gate-v2.yml` | `mint-prepare` and `mint-publish` `uses:` pins: `a22b8e2881dc5c3fbd2d3fc277a1a403631ace2f` → `e736a55663289129a275af26ba743acda0a39960`; two “Current callee pin” comments updated to name the new pin and the #1107 activation. |
| `docs/evidence/ci_epoch_record_certificate_mint_pin_rotation_2026-12-08.md` | This record. |

Scope proof:

```text
git diff a22b8e2881dc5c3fbd2d3fc277a1a403631ace2f e736a55663289129a275af26ba743acda0a39960 \
  -- .github/workflows/certificate-mint.yml
=> 28 insertions, 7 deletions (the #1107 pagination change only)
```

`e736a556...:.github/workflows/certificate-mint.yml` blob = `21ab9053...` = current `main` blob.

## 3. Trust anchors untouched

| Element | Expected state |
|---|---|
| `config/policy/epoch_manifest.json` | `ciEpochId=N+21`, `productionExecutionPin=7844139201f847ba8e2a339adbb75024bfef7d63`, `mode=ci-migration` — **unchanged** |
| `config/trusted_writer_set.json` | `trustedAdmissionWorkflowSha=7844139201f847ba8e2a339adbb75024bfef7d63` — **unchanged** |
| `.github/workflows/admission-check.yml` blob | `7844139201f847ba8e2a339adbb75024bfef7d63` — **unchanged** |
| Live ruleset `27097366` | 7 required contexts, `bypass_actors=[]` — **unchanged by this PR** |
| `src/gate/slice_catalog.nim` | **unchanged** (the caller pin is not an `EngineMappingFiles` member) |
| `src/cli/merge_cli.nim` | **unchanged** (no required-check set change) |
| `config/policy/trust_surface_manifest.json` | **unchanged** (path list only) |

No epoch manifest field, TWS value, or admission-check blob is rotated. The epoch transaction gate is expected to take the “no epoch binding target changed” path because `admission-gate-v2.yml` is the caller, not one of `admission-check.yml` / `certificate-mint.yml` / `runner-pool-acceptance.yml`.

## 4. Preconditions already satisfied

- **#1108** (`policy(admission): align the expected set to the live 7th required context`) merged at `c86d299a6fac2247569f3b74f3156645bf6af52c`: `config/policy/merge_admission.json` is v1.28.0 with 7 expected contexts, matching live ruleset `27097366` (6 Action-produced contexts + `admission-check` from App `5795152`).
- **#1110** (`policy(surface): v118 re-freeze the purged dead-gate paths`) merged at `94c87e699bfc83ddd4e31e3a41daa9d201abc001`; this rotation is based on that commit.
- **#1109** (`fix(ci): assert exact fresh full-scope prove outcome at admission (#698)`) is open and does not touch `admission-gate-v2.yml` or this evidence file. It is out of scope.

## 5. Expected gate results

| Gate | Expectation |
|---|---|
| `make check-epoch-transaction` | PASS — no epoch binding target changed; static fallback still verifies `productionExecutionPin == TWS == admission-check.yml` blob at HEAD |
| `make local-verify-static-ci` | PASS — 24/24 declared gates; no gate parses callee pins or the new evidence file |
| `generation-acceptance` L2 | PASS — base policy v1.28.0 (7) == live ruleset (7); surface delta runs L2 |
| `generation-acceptance` L3 | PASS — epoch pin == TWS == admission-check blob == `7844139...` |
| `admission-check` | **FAIL by design** — `.github/workflows/admission-gate-v2.yml` is an App trust-surface manifest member; the merge-group G vs base B_mg blob equality denies the verifier. The audited MUST-T2 break-glass lane is the authority. |

## 6. Rollback basis

- **Primary**: revert the pin-rotation merge commit; both `uses:` pins return to `a22b8e2881dc5c3fbd2d3fc277a1a403631ace2f`. This restores the previous (pre-fix) callee behavior; the #1107 pagination fix remains merged but inactive again.
- **Ruleset**: no permanent ruleset mutation is part of this change. If the audited break-glass cycle is used, restore both ruleset snapshots (`27097366`, `27525972`) and read back `bypass_actors` length 0 before declaring the landing complete.
- **No schema/data rollback**: no epoch manifest, TWS, SliceCatalog, merge_cli, or required-check change is made. No artifact or ledger migration is involved.

## 7. Audit scope

Record at landing time:

1. PR number, final head SHA, base `main` SHA, and the exact two-line diff.
2. `generation-acceptance` green and the six non-admission required contexts green; `admission-check` red with the trust-surface reason.
3. Architect per-PR MUST-T2 approval (message + timestamp) recorded before the merge command; executor identity recorded honestly (agent under explicit per-PR delegation vs architect keystrokes).
4. Ruleset snapshots for `27097366` and `27525972` before the temporary bypass; the bypass actor/mode; the merge command; the restore command; and the post-restore readback (`bypass_actors=[]`, 7 contexts unchanged).
5. Post-merge `merge_group` run with ≥31 artifacts: `mint-publish / publish` success and the `ci-select-decision` artifact index. If index ≥30, the run directly exercises the pagination path.
6. Post-merge main pin readback = `e736a556...` for both wrappers; cert-mint blob at that commit = `21ab9053...`.

## 8. Landing status

**DRAFT / PRE-MERGE.** This record is committed with the rotation PR. No break-glass command has been executed by the agent. Landing requires the architect's specific, point-in-time MUST-T2 approval; the blanket authorization form is void under MUST-T2a. On landing, append the merge commit, break-glass audit references, and post-merge `merge_group` observation in the landing record or PR evidence.