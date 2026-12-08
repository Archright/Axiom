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

**DRAFT / PRE-MERGE (historical; landing recorded in §9).** This record is committed with the rotation PR. No break-glass command has been executed by the agent. Landing requires the architect's specific, point-in-time MUST-T2 approval; the blanket authorization form is void under MUST-T2a. On landing, append the merge commit, break-glass audit references, and post-merge `merge_group` observation in the landing record or PR evidence.

## 9. Landing record (post-merge addendum)

**Status: LANDED on `main`; this section is the post-merge addendum to the pre-merge record above.** The pre-merge status in §8 is retained as historical record and is not retroactively rewritten. The authorization-evidence gap in §9.6 remains open and is not claimed as resolved.

### 9.1 Merge

| Field | Value |
|---|---|
| PR | [#1114](https://github.com/Archright/Axiom/pull/1114) |
| Final head | `866e7b36765243a309c7cc6205ee58bbd532ecd2` |
| Base before merge | `681a2e6c0321141e205d3e0a88fb0583ba897a0d` |
| Merge commit | `3a326422824b8dc1948a34533b19d11516ad1aa9` |
| Merged at | `2026-12-08T07:43:44Z` |
| Merged by | `wintrover` (User `53123826`) |
| Changed files | `.github/workflows/admission-gate-v2.yml` (`4` insertions, `4` deletions); this evidence record (`108` insertions) |

The two `uses:` lines at the merge commit both resolve to `certificate-mint.yml@e736a55663289129a275af26ba743acda0a39960` (prepare and publish). The callee blob at `e736a556...` is `21ab9053b8c59fb0670cc6742097013c8e7f0e3d`.

### 9.2 Pre-merge checks

- `generation-acceptance`, `bsec-integrity`, `axiom-operational-slice`, `publication-integrity`, `readiness-verdict`, and `verify-trusted-writer-set`: **SUCCESS**.
- App `admission-check` (`5795152`): **FAILURE — `Preflight verification rejected`**. This is the expected trust-surface denial described in §5; the native merge queue could not admit the change.
- The merge was therefore executed through the audited MUST-T2 lane in §9.3.

### 9.3 Audited break-glass

Artifact directory: `C:/Users/wintr/AppData/Local/Temp/opencode/axiom-artifacts/bg1114/`.

| Artifact | SHA256 |
|---|---|
| `snapshot_27097366_20261208T074335Z.json` | `1c1df3694476d8dfaff864c8f5ee8553019a69ad9839bc82d7b431c33bae4abe` |
| `snapshot_27525972_20261208T074335Z.json` | `f7ba7bd825a9d6510b93ab4ac5c57ca46272ec4b043a0cb23645ec1a543e1c45` |

Log `breakglass_20261208T074335Z.log` (verbatim except Windows path separators normalized to `/` for repository text):

```text
[07:43:36Z] PREFLIGHT pr=1114 head=866e7b36765243a309c7cc6205ee58bbd532ecd2
[07:43:36Z] PR state=OPEN head=866e7b36765243a309c7cc6205ee58bbd532ecd2
[07:43:37Z] QUEUE: {"data":{"repository":{"mergeQueue":{"entries":{"nodes":[]}}}}}
[07:43:37Z] SNAPSHOT rulesets 27097366 (main) and 27525972 (main-admission)
[07:43:38Z] SNAPSHOT 27097366 file=C:/Users/wintr/AppData/Local/Temp/opencode/axiom-artifacts/bg1114/snapshot_27097366_20261208T074335Z.json sha256=1c1df3694476d8dfaff864c8f5ee8553019a69ad9839bc82d7b431c33bae4abe bypass_count=0 can_bypass=never contexts=admission-check|5795152,axiom-operational-slice|15368,bsec-integrity|15368,generation-acceptance|15368,publication-integrity|15368,readiness-verdict|15368,verify-trusted-writer-set|15368
[07:43:38Z] SNAPSHOT 27525972 file=C:/Users/wintr/AppData/Local/Temp/opencode/axiom-artifacts/bg1114/snapshot_27525972_20261208T074335Z.json sha256=f7ba7bd825a9d6510b93ab4ac5c57ca46272ec4b043a0cb23645ec1a543e1c45 bypass_count=0 can_bypass=never
[07:43:38Z] OPEN WINDOW actor=User:53123826 bypass_mode=always on BOTH rulesets
[07:43:39Z] PUT-OPEN ruleset 27097366 rc=0
[07:43:39Z] OPEN-READBACK ruleset 27097366: bypass_count=1 actor={"actor_id":53123826,"actor_type":"User","bypass_mode":"always"} current_user_can_bypass=always
[07:43:40Z] PUT-OPEN ruleset 27525972 rc=0
[07:43:41Z] OPEN-READBACK ruleset 27525972: bypass_count=1 actor={"actor_id":53123826,"actor_type":"User","bypass_mode":"always"} current_user_can_bypass=always
[07:43:41Z] MERGE gh pr merge 1114 --merge --admin --match-head-commit 866e7b36765243a309c7cc6205ee58bbd532ecd2
[07:43:45Z] MERGE rc=0 output=
[07:43:45Z] RESTORE WINDOW (finally): restoring full snapshot bodies with explicit bypass_actors=[]
[07:43:45Z] PUT-RESTORE ruleset 27097366 rc=0
[07:43:46Z] RESTORE-READBACK ruleset 27097366: bypass_count=0 current_user_can_bypass=never required_status_checks_identical=True rules_identical=True conditions_identical=True
[07:43:47Z] PUT-RESTORE ruleset 27525972 rc=0
[07:43:47Z] RESTORE-READBACK ruleset 27525972: bypass_count=0 current_user_can_bypass=never required_status_checks_identical=True rules_identical=True conditions_identical=True
```

Post-landing live readback on `2026-12-08`: ruleset `27097366` is active with the same 7 contexts and `bypass_count=0`; ruleset `27525972` is active with `admission-check`@`5795152` and `bypass_count=0`. The temporary bypass window is closed.

### 9.4 Post-merge `merge_group` observation

The first merge-group run after landing was PR #1113 (a distinct change) at merge-group commit `6403be4f63d69e12ba52df05fa4168ddf317480d`, run [48016657280](https://github.com/Archright/Axiom/actions/runs/48016657280):

- `mint-publish / publish`: **SUCCESS**.
- `admission-check` (App `5795152`): **SUCCESS**.
- All 7 required contexts: **SUCCESS**.
- Artifacts: **31**; `ci-select-decision` index: **17** (0-based, page 1).
- The run was created `2026-12-08T08:07:41Z` and completed `2026-12-08T08:18:12Z`; the merge landed as `6403be4f...` at `08:18:34Z`.

Because the artifact index was 17, this observation did **not** directly exercise the page-2 path (index >= 30) that produced the original regression. The page-2 path remains structurally covered by the `21ab9053...` callee implementation and the earlier failing observation, but it was not reproduced post-merge. This is an evidence limitation, not a pass claim for that specific path.

### 9.5 Post-merge main state

- At landing, `main` advanced from `681a2e6c...` to `3a326422...`.
- The next normal merge (#1113) advanced `main` to `6403be4f63d69e12ba52df05fa4168ddf317480d`; the merge queue is empty.
- Main pin readback at `3a326422...` and current `main`: both wrapper `uses:` lines are `certificate-mint.yml@e736a556...`; the callee blob at `e736a556...` is `21ab9053...`.
- The first post-landing push checks on `main` (`6403be4f...`): `trusted-writer-set`, `fresh-prove-observation`, and `axiom-operational-slice` **SUCCESS**; no pending main check runs remain on this SHA.

### 9.6 Authorization record and open gap

- The break-glass log records the executor account (`wintrover`, User `53123826`), the temporary bypass actor/mode, the exact merge command, and the restore readback. It does **not** contain an architect MUST-T2 approval message or a timestamp preceding the merge.
- This evidence record did not contain that approval before the merge either. The architect's blanket authorization is void for MUST-T2 under §8/MUST-T2a.
- The architect subsequently instructed this correction during the session (message codepoints U+D5C8 U+AC00 U+D55C U+B2E4, transliterated "heo-ga-han-da", meaning "I permit"); that is a post-landing instruction and is **not** presented as a pre-merge MUST-T2 approval.
- **Open gap**: the point-in-time MUST-T2 approval that §7.3 requires is not recorded. This addendum records the operational facts and the gap honestly; it does not claim MUST-T2 conformity. Resolution requires an architect-attributed approval record or an explicit accepted deviation.

### 9.7 Accepted deviation (architect decision, 2026-12-08)

- **Status**: `ACCEPTED DEVIATION - NOT MUST-T2 CONFORMITY`.
- **Decision owner**: `wintrover` (User `53123826`), sole `@Archright/architect`.
- **Decision**: accept the #1114 pre-merge authorization-evidence gap as an explicit accepted deviation. This is not a retroactive MUST-T2 approval; it does not ratify the 2026-12-08 landing as MUST-T2-compliant; it does not authorize any future landing.
- **Decision basis**: in the 2026-12-08 session, the architect selected option A, "Accepted deviation", for the specific #1114 terminal-state question and confirmed that A is the cleanest path. This section records that decision; the agent did not infer it.
- **Landing facts**: PR #1114 head `866e7b36765243a309c7cc6205ee58bbd532ecd2`, merge commit `3a326422824b8dc1948a34533b19d11516ad1aa9`, base `681a2e6c0321141e205d3e0a88fb0583ba897a0d`; `gh pr view` reads `state=MERGED`, `mergedAt=2026-12-08T07:43:44Z`, `mergedBy=wintrover`; the audited break-glass log is `C:/Users/wintr/AppData/Local/Temp/opencode/axiom-artifacts/bg1114/breakglass_20261208T074335Z.log`; both rulesets were restored to `bypass_count=0`.
- **Scope**: this acceptance is limited to the #1114 authorization-evidence gap. It changes no ruleset, workflow, policy, certificate, VKS, or issue lifecycle state. The §9.6 gap is resolved only as an accepted deviation; it is not resolved as conformity.
- **Residual**: the underlying landing remains an audited break-glass landing with an unrecoverable pre-merge approval record. Future trust-surface landings still require their own specific point-in-time MUST-T2 approval; this record is not precedent or blanket delegation.

Verification commands:

```powershell
gh pr view 1114 --repo Archright/Axiom --json state,mergedAt,mergeCommit,mergedBy
# state=MERGED, mergedAt=2026-12-08T07:43:44Z, mergeCommit=3a326422..., mergedBy=wintrover

git show origin/main:docs/evidence/ci_epoch_record_certificate_mint_pin_rotation_2026-12-08.md
# this section is present; section 9.6 remains historical and unrewritten
```