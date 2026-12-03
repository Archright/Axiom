# Debt Issue Migration Runbook ??2026-12-03

- **Status**: **Executed 2026-12-03** on `Archright/Axiom`. 305/305 entries are
  represented by issues: 302 numeric `DEBT#` (261 closed + 41 open) plus 3 legacy
  `DEBT-CI#` (closed). Zero missing ids, zero duplicate anchors, zero verification
  failures. The procedure below remains the reproducible record.
- **Binding decision**: `docs/adr/0052-github-issues-debt-authority.md`
- **Normative contract**: `docs/spec/debt_issue_registry_contract.md`
- **State file**: `docs/evidence/debt_issue_migration_state.json`
- **Manifest file**: `docs/evidence/debt_issue_migration_manifest_2026-12-03.json`

The migration must be **resumable and idempotent**. The identity key is the
`DEBT#<int>` title anchor, never the GitHub issue number.

---

## 1. Preconditions

1. Authenticated GitHub CLI with repository scope:
   ```powershell
   gh auth status
   gh repo view Archright/Axiom --json nameWithOwner,id
   ```
   Native authentication only (`AGENTS.md` §2.4); do not scan for tokens.
2. Work on the dedicated workstream branch, not `main` (`AGENTS.md` §2.1).
3. The debt Issue Form exists in `.github/ISSUE_TEMPLATE/` and the contract labels are
   bootstrapped (§3).
4. The frozen source snapshot is `data/debt_registry.json` at the migration base commit.
   Record the base commit in the manifest:
   ```powershell
   git rev-parse HEAD
   ```

## 2. Source measurements (input to the plan)

From the frozen snapshot (`data/debt_registry.json`, `version: 3`):

| Measure | Value |
|---|---:|
| Entries | 305 |
| Numeric `DEBT#` / legacy `DEBT-CI#` | 302 / 3 (the 3 are closed and marker-free) |
| Closed | 264 |
| Non-closed (open/deferred/accepted) | 41 (29 open + 11 deferred + 1 accepted) |
| `contentHash` present | 170 |
| `lineRange` present | 168 |
| Pre-existing anchors | 3 (#384/`DEBT#554`, #385/`DEBT#557`, #347/`DEBT#564`) |

## 3. Label bootstrap (closed vocabulary)

Create exactly the contract labels. `--force` is idempotent.

```powershell
gh label create debt --color 0E8A16 --description "Debt intent/lifecycle (GitHub Issues SSOT)" --force

gh label create "severity:critical" --color B60205 --description "Severity: critical" --force
gh label create "severity:high"     --color D93F0B --description "Severity: high" --force
gh label create "severity:medium"   --color FBCA04 --description "Severity: medium" --force
gh label create "severity:low"      --color 0E8A16 --description "Severity: low" --force

gh label create "source:theater_audit" --color 5319E7 --description "Source: theater audit" --force
gh label create "kind:theater"         --color 5319E7 --description "Kind: theater finding" --force

gh label create "status:deferred" --color C2E0C6 --description "Lifecycle: deferred" --force
gh label create "status:accepted" --color C2E0C6 --description "Lifecycle: accepted" --force

gh label create "product-truth:PRODUCT_TRUTH"   --color 0052CC --description "Product truth: falsifies a verdict/claim" --force
gh label create "product-truth:PRODUCT_SUPPORT" --color 1D76DB --description "Product truth: degrades support/diagnostics" --force
gh label create "product-truth:NON_PRODUCT"     --color BFBFBF --description "Product truth: non-product bookkeeping" --force
gh label create "product-truth:STALE"           --color FEF2C0 --description "Product truth: already fixed/no longer exists" --force
gh label create "product-truth:UNKNOWN"         --color D4C5F9 --description "Product truth: not yet classified" --force
```

Do **not** create `category:*` labels (93 categories) or `source:*` labels other than
`source:theater_audit`.

## 4. Rate-limit math (why the migration is paced)

Operation budget: **557 content operations** (create/update/comment/reopen/close, plus
label edits). The binding limits for an authenticated user are:

| Limit | Value | Consequence for 557 ops |
|---|---|---|
| Secondary "content-generating" requests | **500/hour** | 557 > 500 ??at least **2 hourly windows** |
| Secondary "content-generating" requests | **80/minute** | 557 / 80 ??**7 minutes** of burst; the hourly cap dominates |
| Search API | **30/minute** | 305 lookups ????**11 minutes**; avoid search where possible |
| Primary REST | **5,000/hour** | not binding for 557 writes |

Minimum wall-clock under both secondary limits:
`60 min + ceil((557 - 500)/80) min = 60 + 8 = ~68 min`; with a 20% safety margin plan
**??2 hours** and split closed issues into **batches of ??100 per hour**.

Avoid the Search API for verification: use `gh issue list` pagination (1 page = 100
issues) to build the anchor index. Reserve search for the collision check, where it is
used sparingly.

## 5. Dry-run

Build the plan and the manifest without mutating anything.

```powershell
# 1) Freeze the source snapshot and base commit.
$base = git rev-parse HEAD
Copy-Item data/debt_registry.json docs/evidence/debt_registry_snapshot_2026-12-03.json

# 2) Build the anchor index from existing issues (REST, no search).
gh issue list --state all --limit 1000 `
  --json number,title,state,stateReason,labels,url `
  | Out-File -Encoding utf8 docs/evidence/debt_issue_migration_manifest_2026-12-03.json

# 3) Generate the plan (create/update/reopen + title + labels + body path).
#    The planner writes docs/evidence/debt_issue_migration_state.json with
#    schemaVersion, baseCommit, cursor=0, map={}, failures=[] and a plan digest.
python tools/debt_issue_migration/plan.py `
  --source docs/evidence/debt_registry_snapshot_2026-12-03.json `
  --issues docs/evidence/debt_issue_migration_manifest_2026-12-03.json `
  --state docs/evidence/debt_issue_migration_state.json `
  --dry-run

# 4) Record acceptance inputs.
Get-FileHash docs/evidence/debt_issue_migration_manifest_2026-12-03.json -Algorithm SHA256
```

The dry-run MUST report:

- 305 entries: 302 numeric `DEBT#` + 3 legacy `DEBT-CI#` (264 closed + 41 non-closed);
- 3 reuse/reopen entries (#384, #385, #347) and 0 duplicates;
- titles ??256 characters after the anchor is appended;
- `contentHash`/`lineRange` copy counts of 170/168 and absence counts of 135/137.

### 5.1 Title construction and truncation

The anchor MUST be at the end of the title. Build the title algorithmically:

```
suffix = " [DEBT#<n>]"
if len(summary) + len(suffix) > 256:
    summary = summary[: 256 - len(suffix) - 1].rstrip() + "??
title = summary + suffix
assert len(title) <= 256
assert title.endswith("DEBT#<n>]")
```

Planning measured **276/305** titles at truncation risk under an earlier
title-construction scheme. A re-measurement on this tree with a `DEBT#NNN ??` prefix
finds **14/305** over 256 characters (all at `DEBT#501` and later). Because the figure
is construction-dependent, the **authoritative** count is the dry-run plan digest; the
planner MUST print the exact count and the affected debt ids before any write.

## 6. Open-first, then closed in batches

### 6.1 Open-first (41 non-closed)

Create/reconcile the 41 non-closed entries first so live intent exists before history is
imported.

```powershell
# For each planned non-closed entry (cursor over open/deferred/accepted):
gh issue create `
  --title "<summary> [DEBT#<n>]" `
  --body-file "docs/evidence/migration-bodies/DEBT-<n>.md" `
  --label debt `
  --label "severity:<level>" `
  --label "product-truth:<class>"
```

Add `--label status:deferred` or `--label status:accepted` when applicable, and
`--label source:theater_audit --label kind:theater` for theater entries.

After each successful create, update the state file atomically (temp file + move):

```json
{
  "schemaVersion": 1,
  "baseCommit": "<sha>",
  "cursor": 41,
  "map": {
    "DEBT#554": { "issue": 384, "url": "...", "action": "reuse", "state": "open", "verifiedAt": "..." }
  },
  "failures": []
}
```

### 6.2 Closed in batches

Process the 264 closed entries in batches of ??100 per hour (??80/minute). Create each
issue, then close it with the reason derived from `resolution`:

```powershell
gh issue create --title "<summary> [DEBT#<n>]" --body-file "<body>" --label debt --label "severity:<level>" --label "product-truth:<class>"
gh issue close <issue> --reason completed       # resolution FIXED
gh issue close <issue> --reason not_planned     # FALSE_POSITIVE / WONT_FIX / ORPHANED
```

After each batch, checkpoint the state file. Do not exceed 500 content operations in
any rolling hour.

## 7. Checkpoint and resume

The state file is the resume source of truth:
`docs/evidence/debt_issue_migration_state.json`.

Resume algorithm:

1. Reload the state file; if absent, start from the dry-run plan.
2. Rebuild the anchor index with `gh issue list --state all --limit 1000` (do not trust a
   stale cache for uniqueness).
3. For each pending entry, look up its `DEBT#<int>` anchor:
   - anchor exists and matches the plan ??mark `reuse`, skip creation;
   - anchor exists but state/labels differ ??`update`/`reopen`;
   - no anchor ??`create`.
4. Write the state file atomically after every mutation batch.
5. Never delete or rewrite the manifest; append verification results.

Idempotency check: re-running the planner against a completed migration MUST produce
zero creates and zero duplicate anchors.

## 8. Per-entry verification

```powershell
gh issue view <issue> `
  --json number,title,state,stateReason,labels,body,url
```

Assert for every entry:

1. `title` matches `^.*\s[\[(]DEBT#<n>[\])]$` and ends with the anchor.
2. Exactly one `DEBT#<int>` anchor in the title.
3. `state` matches the source (`closed` for the 264; `open` for the 41).
4. `stateReason` is `completed`/`not_planned` for closed entries; empty for open.
5. Labels match §4 (exactly one `severity:*` and one `product-truth:*`; theater has
   `source:theater_audit` + `kind:theater`).
6. Body has the required fields and, where present in the source, `contentHash` and
   `lineRange` match byte-for-byte.

For batch verification, compare `gh issue list --state all --limit 1000 --json ...`
against the manifest; do **not** use search for verification, because the search index
lags issue creation.

## 9. Collision reconciliation (exact)

| Issue | Debt id | Source state | Required action |
|---|---|---|---|
| #384 | `DEBT#554` | open | Reuse. Update title/labels/body to the contract. Do not create. |
| #385 | `DEBT#557` | open in registry, closed as issue | `gh issue reopen 385`, then update title/labels/body. Do not create. |
| #347 | `DEBT#564` | open in registry, closed as issue | `gh issue reopen 347`, then update title/labels/body. Do not create. |

```powershell
gh issue view 384 --json number,title,state,stateReason,labels,url
gh issue view 385 --json number,title,state,stateReason,labels,url
gh issue view 347 --json number,title,state,stateReason,labels,url

gh issue reopen 385
gh issue reopen 347

gh issue edit 384 --title "<summary> [DEBT#554]" --body-file "docs/evidence/migration-bodies/DEBT-554.md" --add-label debt
gh issue edit 385 --title "<summary> [DEBT#557]" --body-file "docs/evidence/migration-bodies/DEBT-557.md" --add-label debt
gh issue edit 347 --title "<summary> [DEBT#564]" --body-file "docs/evidence/migration-bodies/DEBT-564.md" --add-label debt
```

Uniqueness check (search is acceptable here; 1 query per id):

```powershell
gh issue list --state all --search 'DEBT#554 in:title' --json number,title,state
gh issue list --state all --search 'DEBT#557 in:title' --json number,title,state
gh issue list --state all --search 'DEBT#564 in:title' --json number,title,state
```

Each MUST return exactly one issue. Two results ??STOP and adjudicate manually.

## 10. Parity acceptance criteria

The migration is accepted only when all of the following hold:

1. 305 entries represented exactly once: 302 numeric `DEBT#` + 3 legacy `DEBT-CI#`;
   264 closed + 41 open.
2. Exactly one `DEBT#<int>` title anchor per non-legacy issue; no duplicate anchors.
   The 3 legacy `DEBT-CI#` titles retain their historical namespace.
3. #384/`DEBT#554`, #385/`DEBT#557`, #347/`DEBT#564` are reused and in the correct
   state; #385 and #347 are open.
4. `contentHash` copied for 170 entries; `lineRange` for 168; absence recorded for 135
   and 137, with zero fabricated values.
5. Severity label present for all 305; legacy `low-medium` (1 entry) normalized to
   `medium` with the original preserved in the body.
6. All 41 non-closed entries carry the correct lifecycle label
   (`status:deferred`/`status:accepted`) where applicable and remain open.
7. Closed issues have `state_reason` `completed` or `not_planned` consistent with the
   body `resolution`; no closed issue carries `UNRESOLVED`.
8. Issue-side parity: 0 marker-without-issue and 0 duplicate-anchor drift. Alias drift
   (legacy `DEBT#` markers) is expected and non-blocking until the marker rewrite; the
   offline gate accepts the legacy form during migration.
9. The manifest/state files are committed as evidence and match the recorded SHA-256.

## 10.1 Post-execution results (2026-12-03)

- Created: 302
- Reconciled/updated: 3 (`#384`/`DEBT#554`, `#385`/`DEBT#557`, `#347`/`DEBT#564`; all
  reopened to match the registry's `open` status)
- Closed: 264 (261 numeric + 3 legacy CI)
- Open: 41
- Verification failures: 0
- Duplicate anchors: 0
- Rate-limit pauses: 6 (rolling-hour cap; total wait ~33 min)
- Independent re-audit: `docs/evidence/debt_issue_migration_verification_2026-12-03.json`

## 10.2 Post-execution follow-up (2026-12-04)

- The scheduled observer is live as the `debt-issue-reconciler` job in
  `.github/workflows/drift-signal.yml` (CONTROLLED surface). Cadence is inherited
  from the daily `admission-ssot-drift` workflow_run plus `workflow_dispatch`; the
  job is non-required, `contents: read` + `issues: read`, and never mutates issues.
  A dedicated new workflow file is FROZEN ADD=FAIL in `config/repository_surface.json`.
- Before scheduling, three tool defects were fixed and pinned by tests: JSON array
  loaders aborted on `pairs()`; canonical `#<n>` markers were matched against debt
  anchors instead of issue numbers; a bare `#<n>` in a title ("landed in PR #366")
  was treated as a debt anchor (3 false duplicate anchors).
- `tests/unit/test_debt_issue_reconciler.nim` was unregistered (never ran); it is
  now in `TESTS_FAST_UNIT`.
- Live snapshot baseline (2026-12-04): 24 markers, 302 debt issues; 0
  marker-without-issue, 0 duplicate-anchor, 0 malformed. Remaining drift signal:
  30 open issues without a code marker, 17 markers referencing closed issues, and
  24 legacy `DEBT#<n>` markers (alias drift; contract §6 keeps legacy valid — the
  optional rewrite remains deferred).
- Still open after this change: budget/ledger retirement (needs an epoch N+15
  break-glass) and the optional legacy-marker rewrite.

## 11. Abort conditions

Stop immediately and report if:

- a duplicate `DEBT#<int>` anchor is found;
- `gh auth status` fails (do not attempt credential discovery);
- the rate-limit budget would be exceeded (pause and resume after the window);
- a create returns an issue whose title anchor does not match the planned debt id;
- the source snapshot hash does not match the frozen manifest.

## 12. Evidence artifacts

| Artifact | Path |
|---|---|
| Frozen source snapshot | `docs/evidence/debt_registry_snapshot_2026-12-03.json` |
| Plan / source-to-issue mapping | `docs/evidence/debt_issue_migration_manifest_2026-12-03.json` |
| Checkpoint / resume state | `docs/evidence/debt_issue_migration_state.json` |
| Per-entry bodies | GitHub issue bodies (the state file records the issue number and verified state) |
| Verification log | `docs/evidence/debt_issue_migration_verification_2026-12-03.json` |
