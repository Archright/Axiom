# CI Epoch Record - publication-integrity PR-venue text-gate parity: Freeze / Record / Rollback

> **Nature**: AGENTS.md section 2.5 (CI Epoch Cutover Protocol) FREEZE / RECORD /
> ROLLBACK record for the coherent-generation cutover that adds `nlid` and
> `script-scan` to the `publication-integrity` PR preflight venue. The required
> context name, workflow path, aggregator job id, required-check set, and
> `ciEpochId` do not change.
> **Date**: 2026-12-04.
> **Work branch**: `ci/pr-venue-text-parity` (clone-first - AGENTS.md section 2.7).
> **Decision binding**: AGENTS.md section 2.5, section 2.6; ADR-0043 amendment;
> ADR-0044 amendment; `docs/spec/publication_integrity_gate.md` v1.8.

---

## 1. FREEZE (AGENTS.md section 2.5 step 1)

| Item | Value |
|---|---|
| freeze tag | `ci-frozen-2026-12-04-pr-venue-text-parity` - pushed to origin. Remote readback: tag object `3a4639f8936abd4bb904fa858ff495d793830bc9`, peeled to `e269e443a246f883d28d76823484a2d1b5521e28` |
| freeze target commit = branch base | `e269e443a246f883d28d76823484a2d1b5521e28` |
| tag to commit match | `git rev-parse <tag>^{}` equals the freeze target (measured) |
| frozen workflow blob | `3303295fb54f09c590c5bdd0db7bf60565c78e05` - `.github/workflows/publication-integrity.yml` |
| frozen aggregator blob | `ffe655fa0b5522647368b552aaefb06099d2a534` - `tools/ci/publication_report.nim` |
| frozen test blob | `0c0fca7f9b85acc8e2ec8ebbf59c0c06ca799258` - `tests/ci/test_publication_gate_tools.nim` |
| rollback basis | the three blobs above - a rollback restores exactly these contents |

The freeze target is the branch base because the change is a native MERGE whose
first parent is the live main at merge time. The post-merge `schedule` and
`workflow_dispatch` venues diff `HEAD~1`, so the post-merge run judges this
generation's own change set.

## 2. RECORD (step 2)

### 2.1 Change summary

| Surface | Change |
|---|---|
| `.github/workflows/publication-integrity.yml` | `nlid` and `script-scan` jobs run at both the preflight and landing venues; per-venue base is the PR base on `pull_request`, the merge-queue base on `merge_group`, and `HEAD~1` on `schedule`/`workflow_dispatch` |
| `tools/ci/publication_report.nim` | `PreflightDimensions` is `{secret-scan, nlid, script-scan}`; the `--require-nlid` seam is passed on every venue; report semantics unchanged |
| `tests/ci/test_publication_gate_tools.nim` | preflight test now requires the three dimensions, checks that a non-required dimension cannot contribute credit, and adds preflight commit-binding cases |
| `docs/spec/publication_integrity_gate.md` | v1.8: preflight set, section 2.3 amendment, section 3.6/3.7 venue text, per-venue base |
| `docs/adr/0043-publication-venue-split.md` | amendment: re-open condition met (measured two text failures), new preflight set, no ruleset/required-check/epoch change |
| `docs/adr/0044-unicode-script-allowlist-admission.md` | amendment: `script-scan` runs at preflight; landing remains canonical |
| `docs/spec/359_nlid_gate_design.md` | preflight-parity note and a stale-count calibration note |
| `docs/spec/publication_script_scan_quirks.md`, `docs/spec/github_secret_scan_history_quirks.md` | preflight parity; remaining landing-only dimensions stated accurately |

### 2.2 Authority invariant - what does not change

| Element | State |
|---|---|
| Required context | `publication-integrity` (name invariant) |
| Workflow path / aggregator job id | `.github/workflows/publication-integrity.yml` / `publication-integrity` (invariant) |
| Producer | GitHub Actions app `15368` (the context was already Actions-owned) |
| Required context count | 6 - no context added or removed (ADR-0052 cut 7 to 6 on 2026-12-03) |
| Required context set | admission-check, bsec-integrity, generation-acceptance, axiom-operational-slice, publication-integrity, readiness-verdict |
| Merge queue configuration | unchanged |
| Preflight dimension set | changes from `{secret-scan}` to `{secret-scan, nlid, script-scan}` |
| Landing dimension set | unchanged - all seven dimensions, canonical verdict |
| `ciEpochId` / production pin | unchanged - `N+13`; no rotation introduced by this cutover |
| Trust surface manifest | unchanged - 16 paths |

### 2.3 Ruleset pre-change readback (both admission rulesets, 2026-12-04)

Ruleset `27097366` (`main`):

| Field | Pre-change value |
|---|---|
| required contexts (6) | admission-check, bsec-integrity, generation-acceptance, axiom-operational-slice, publication-integrity, readiness-verdict |
| rules | deletion, non_fast_forward, pull_request, required_status_checks, merge_queue |
| allowed merge methods | merge only |
| `bypass_actors` | one User actor `53123826`, bypass mode `pull_request` |
| merge queue | `MERGE` / `ALLGREEN` |
| `max_entries_to_build` | 1 |
| `max_entries_to_merge` | 1 |
| `check_response_timeout_minutes` | 120 |

Ruleset `27525972` (`main-admission`):

| Field | Pre-change value |
|---|---|
| required context count | one: admission-check is the only required context |
| `bypass_actors` | one User actor `53123826` with bypass mode `pull_request` |

Both rulesets already give the operator a bypass for pull requests, and that
bypass is the old MUST-T2 lane. The agent uses it only after a human writes
the delegation comment on the pull request. The ruleset files are not changed
for this merge, and no one else gets a new bypass. This keeps the merge
honest and easy to check later.

### 2.4 Baseline observation before the change

Open PR `#993` (2026-12-03 run `47133389233`) and open PR `#994` (2026-12-03
run `47132733101`) both show the pre-change venue split in their check rollups:
`nlid` and `script-scan` are SKIPPED and the `publication-integrity`
aggregator is SUCCESS. This is the pre-change baseline; completed checks are
not re-evaluated. The new preflight applies to those PRs only on their next
push that includes the new main (the PR workflow file comes from the PR merge
ref).

## 3. ROLLBACK (step 3)

The rollback is a revert of the gate merge commit through the same audited
MUST-T2 lane:

1. A per-PR human delegation comment is recorded before any privileged command
   runs (MUST-T2a). A blanket or standing delegation is void.
2. Create a `fix/revert-pr-venue-text-parity-2026-12-04` branch from live main
   and revert the gate merge commit with `git revert -m 1 <merge>`.
3. Land the revert through the same break-glass lane as the original gate PR
   (the workflow blob differs from the frozen blob, so the external admission
   App denies the PR). No `ciEpochId`, production pin, or trusted-checker-set
   rotation is required for this path.
4. Export the revert commit as a patch and keep the freeze tag as the rollback
   basis. No pre-authorized script performs the break-glass.

## 4. Post-merge obligations (recorded, not yet observed)

- Record the measured impact on open PR `#993` and `#994` after the new gate
  is on main.
- Acceptance PR with a non-ASCII added prose line: the required preflight
  check must FAIL and the PR must produce zero `merge_group` runs.
- Acceptance fix: exactly one `merge_group` batch PASS, native merge, and a
  successful post-merge run on main.
- Record `publication-integrity` duration, queue wait, and peak concurrent
  runner occupancy for the acceptance runs.
