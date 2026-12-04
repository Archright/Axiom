# Debt Issue Reconciler P4 - Backfill and Hardening Evidence

- **Purpose**: measured P4 evidence for `docs/agents/debt_retirement_transition_plan.md`
  (issue backfill and reconciler hardening). This is an execution record, not a
  new authority for debt state.
- **Repository**: `Archright/Axiom`
- **Base main**: `9c55af06d4b3097878b06d4bd1c58923ff2d76ec` (P3 merge)
- **Work branch**: `debt/p4-issue-registry-hardening`
- **Snapshot query**: `gh issue list --repo Archright/Axiom --state all --limit 5000
  --json number,title,state,stateReason,labels,body,createdAt,updatedAt,url`
- **Pre-backfill snapshot**: `/tmp/debt_pre_backfill.json`
- **Post-backfill snapshot**: `/tmp/debt_post_backfill.json`

## 1. Snapshots and counts

| Measure | Pre-backfill | Post-backfill |
|---|---:|---:|
| Raw JSON SHA-256 | `18f64f1d333581e17dfb9411ab82b980633173ba34f35fbb0e5d4caa6639da0c` | `31976c9b417523e25315b31b5235ed60c22c3b0cde33cf50d0c4cfa14ffaa1fa` |
| Canonical debt-only SHA-256 | `1c0d9d3ff3d3b95d9934843b0cfb6896d15c85ff8a934a28020555de6dd5b83d` | `08a90169b48b4cf682943f7c65f4ddce819888673ab89ac82ae76b5f7bc155c6` |
| Total issues in snapshot | 408 | 408 |
| `debt`-labeled issues | 305 | 305 |
| Open / closed debt issues | 36 / 269 | 40 / 265 |
| Missing `product-truth:*` | 233 | 0 |
| `product-truth:unknown` | 2 | 235 |
| `severity:low-medium` | 1 (`#828`) | 0 |
| Closed with body `status = open` | 4 (`#683`, `#704`, `#709`, `#710`) | 0 |
| Closed with body `UNRESOLVED` | 1 (`#709`) | 0 |
| Open with terminal resolution | 1 (`#707`, WONT_FIX) | 1 (`#707`, WONT_FIX) |

`stateReason` after backfill: 247 `COMPLETED`, 18 `NOT_PLANNED`, 33 empty
(all open), 7 `REOPENED`.

The canonical debt-only projection sorts by issue number and normalizes labels
to lowercase; it keeps only the fields the reconciler consumes (`number`,
`title`, `state`, `stateReason`, sorted label names, `body`).

## 2. Backfill operations

Operation order was label-first, body-second, state/stateReason last.

| Operation | Count |
|---|---:|
| Add `product-truth:unknown` label to the 233 closed legacy issues | 233 |
| Replace the body `productTruthImpact` table row with `UNKNOWN` and append a provenance note | 233 |
| `#828` `severity:medium` added, `severity:low-medium` removed, body severity table row normalized to `medium` | 1 |
| Reopen `#683`, `#704`, `#709`, `#710` (state/body contradictions) | 4 |

The original `severity:low-medium` value remains in the embedded verbatim JSON
in `#828`. The 233 materializations preserve the fact that the source value was
absent; no substantive product-truth class was inferred. The resumable state
file is `/tmp/debt_p4_backfill_state.json` (labels 233, bodies 233, reopens 4,
errors 0 after the stale first-attempt path error was cleared).

No other issue metadata was mutated. The reconciler itself remains read-only
and never calls `gh`.

## 3. Reconciler report on the post-backfill snapshot

Inputs: `/tmp/markers.json` from `debt_marker_gate --json` at the base tree and
`/tmp/debt_post_backfill.json`. Command:

```text
debt_issue_reconciler --markers:/tmp/markers.json \
  --issues:/tmp/debt_post_backfill.json --json
```

| Field | Value |
|---|---:|
| `markerCount` | 24 |
| `debtIssueCount` (numeric `DEBT#` anchors) | 302 |
| `debtLabeledCount` | 305 |
| `classifiedCount` | 70 |
| `unknownCount` (separate UNKNOWN queue) | 235 |
| `unclassifiedCount` | 0 |
| `issueWithoutMarker` | 33 |
| `stateMismatch` | 17 |
| `aliasMismatch` | 24 |
| `missingProductTruth` | 0 |
| `invalidSeverity` | 0 |
| `stateBodyMismatch` | 0 |
| `missingResolution` | 5 (`#702`, `#704`, `#705`, `#706`, `#708`) |
| `stateResolutionConflict` | 1 (`#707`, open WONT_FIX) |
| `stateReasonMismatch` | 6 |
| `noncanonicalResolution` | 36 |
| `theaterLabelAmbiguous` | 6 |
| `unclassified` | 0 |

`classifiedCount` counts issues whose product truth is a substantive class
other than UNKNOWN, while `unknownCount` counts the separate UNKNOWN queue.

The report is intentionally not "in sync": classified residual marker and
form drift remains visible as the observer's red signal. The P4 exit criterion
is the zero `unclassified` lane and the backfill counts above, not zero
classified drift. The job stays non-required and has no merge authority.

## 4. Determinism and API failure

- The local report is a pure function of the pinned marker JSON and the pinned
  issue snapshot. Re-running it on the same inputs produces the same buckets.
- The workflow fetches `stateReason,labels,body` and treats a failed or empty
  `gh issue list` result as `UNOBSERVABLE` (explicit summary, non-zero observer
  step), never as success and never as a merge failure.
- The post-merge explicit dispatch is the acceptance observation; its run id,
  conclusion, and report are recorded in the landing handoff.