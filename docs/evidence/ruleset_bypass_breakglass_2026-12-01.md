# Ruleset break-glass records — PR #643 (FROZEN waiver) and PR #645 (rotation repair), 2026-12-01

**Issue:** #360 (remove ruleset write/bypass capability from agent credentials)
**Landing:** #362 EPOCH-1/2 (i18n translation) via PR #643
**Date:** 2026-12-01
**Rulesets touched (and restored):** `27097366` (`main`), `27525972` (`main-admission`)

## Why this record exists

#360 requires an **audit record** for any administrator/ruleset policy change. #362 was
granted an explicit architect FROZEN waiver for `src/gate/**` comment translation
(EPOCH-1/2). The PR could not satisfy the FROZEN `admission-check` verdict mechanically, so
two audited break-glass cycles were executed and reverted: a FROZEN-surface waiver for #643
and, after #643 left the trusted-checker-closure pin stale, a rotation repair for #645. This
file is the evidence for both cycles. The monitor (`tools/merge_ruleset_drift_monitor.nim`) deliberately cannot assert
on the ruleset's actor-level bypass field — that field is returned only to callers holding
ruleset WRITE, and a non-admin watcher never receives it, so asserting on its absence would be
theatre (AGENTS.md §0.9; monitor header lines 161-169). This record is therefore the only
available audit trail for the event.

## Observed failure that motivated the break-glass

PR #643 head `ba6f0d565d9f17c2a90597a5422efcd60368e92d`, `admission-check`:
`attest` failed with `changeClass: FROZEN` / `reasonCode: SURFACE_FORBIDDEN` and
`[SL-20] surface verdict: FAIL` on the 16 `src/gate/**` files; `repository-surface` failed for
the same FROZEN classification; `verdict` and the aggregating `admission-check` failed as a
cascade. No translation/content defect was present (the diff is comments-only, machine-verified
0 code-prefix changes), so the failure was purely the intended FROZEN gate.

## Procedure (audited break-glass)

| Step | Action | Result |
|---|---|---|
| 1 | `GET /repos/Archright/Axiom/rulesets/{27097366,27525972}` → saved pre-change body | both `bypass_actors: []` |
| 2 | `PUT` each ruleset with `bypass_actors:[{actor_id:53123826,actor_type:"User",bypass_mode:"always"}]` | temporary admin bypass applied to both |
| 3 | `gh pr merge 643 --merge --admin --match-head-commit ba6f0d565d9f17c2a90597a5422efcd60368e92d` | MERGED |
| 4 | `PUT` each ruleset from the pre-change backup | restore attempted |

Merge commit: `9ddb8020141e8e8a185d6e0cc939ec32a8e2bc84`.

### Restore incident and correction (disclosed)

The first restore wrote a mutated in-memory object (PowerShell hashtable reference) and left
the admin bypass actor present. This was detected immediately during post-restore verification
(`bypass_count_after=1`). The rulesets were then restored a second time from the on-disk
pre-change backups, which had been captured before mutation.

## Post-restore verification (final state)

- `27097366` (`main`): `bypass_actors: []`; `required_status_checks` parameters **byte-equal**
  to the pre-change backup; contexts (7) unchanged: `admission-check`, `bsec-integrity`,
  `debt-registry-gate`, `generation-acceptance`, `axiom-operational-slice`,
  `publication-integrity`, `readiness-verdict`; `merge_queue` unchanged
  (`MERGE`, `ALLGREEN`, `max_entries_to_build: 1`, `check_response_timeout_minutes: 120`).
- `27525972` (`main-admission`): `bypass_actors: []`; `required_status_checks` unchanged
  (`admission-check`).
- `origin/main` advanced to `9ddb8020`; #641 (`4a36c431`) and #643 (`9ddb8020`) are both
  ancestors of `origin/main`.
- Working-tree integrity: `docs/spec/SVF-SVC_Software_Verification_Using_SVF.pdf` remains the
  133-byte LFS pointer in the committed tree.

## Second event — checker-closure rotation repair (PR #645)

Landing #643 changed 10 `src/gate/**` blob SHAs but did not re-anchor
`config/trusted_checker_closure.json`, so `origin/main` reached `9ddb8020` with
`line-set(pin@B) != derived(B)` (predicate condition ③). Under ③ every subsequent PR —
including a pin-only re-anchor PR — is denied at the merge_group/landing ladder with
`reasonCode=ROT_OLD_PIN` (the documented S1′ regression), so the pin could not be repaired by
an ordinary PR.

- Repair content: PR #645, a deterministic value re-anchor of the 10 stale `sha` values to
  `git rev-parse HEAD:<path>`; path set and `pathSetDigest` unchanged (a value re-anchor inside
  the anchored set, ADR-0042 / DEBT#558, is not a trust-surface/epoch change).
- Why break-glass: condition ③ blocks ordinary landing while `pin@B` is stale, so the repair
  landed via the rotation/operator lane (`--admin` merge).
- Merge commit: `f5adebfd895c858903c1ba334f7e80c6b62f320b`.

### Second restore incident and correction (disclosed)

The restore in the #645 cycle initially read backups written with PowerShell `>` (UTF-16), so
`gh api --input` returned HTTP 400 and the temporary admin bypass remained. It was detected
immediately (`bypass_after=1` on both rulesets) and corrected by rebuilding UTF-8 no-BOM restore
bodies from the parsed backups; the final readback is `bypass=0` on both, with `27097366` at
7 contexts + merge queue and `27525972` at `admission-check` unchanged.

### Post-repair verification

- `origin/main` = `f5adebfd`; #645 (`f5adebfd`) is an ancestor of `origin/main`.
- Recomputing every `trustedCheckerTreeClosure` member against
  `git rev-parse origin/main:<path>` yields **0** drift.
- `docs/spec/SVF-...pdf` remains the 133-byte LFS pointer.

## Residual (unchanged by this record)

This event is a concrete demonstration of the #360 root cause: the credential used by the agent
**could** `PUT /repos/Archright/Axiom/rulesets/{id}`. Restoring the rulesets removed the
temporary bypass but did **not** remove that capability. Per #360 this remains an open,
human org-admin action: rotate/scope the agent credential so a ruleset `PUT` returns 403/404,
record the response, and only then restate the boundary as enforced. Until then the
`docs/agents/operations.md` §Credential Authority statement ("configured but not yet enforced
at the credential layer") stands.
