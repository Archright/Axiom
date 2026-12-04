# Trust-surface break-glass landing record - PR #1020 (2026-12-04)

## Scope

PR #1020 (`workstream/evidence-cas-local-only-purge-v2`) retires the GitHub
evidence-cas runtime for the N+18 epoch and localizes the evidence/judgment
ledger paths. The PR touched App trust-surface paths, so the App
`admission-check` context intentionally rejected the PR-head venue. The landing
therefore used the audited MUST-T2a break-glass lane.

## Approval

| Field | Value |
|---|---|
| Operator | `wintrover` (sole `@Archright/architect` member) |
| Approval | affirmative point-in-time approval in the operator session |
| Approval record | https://github.com/Archright/Axiom/pull/1020#issuecomment-7407236760 |
| Recorded before merge | yes, `2026-12-04T09:22:38Z` |
| Executor | agent under explicit per-PR delegation from `wintrover` |

The approval named PR #1020 and head
`19a2dbdf3713c54eb0060cb7afa04433010b3bc1`. Conditions (2)-(4) of MUST-T2a were
unchanged.

## Landing

| Field | Value |
|---|---|
| Base main commit before landing | `9c55af06d4b3097878b06d4bd1c58923ff2d76ec` |
| PR head | `19a2dbdf3713c54eb0060cb7afa04433010b3bc1` |
| Merge commit | `22ef4da08f04f94696f7c10f5b294f35142c7107` |
| Merged at | `2026-12-04T09:23:18Z` |
| Merge lane | `gh pr merge 1020 --merge --admin --match-head-commit 19a2dbdf...` after temporary ruleset bypass |

The merge queue was empty before the ruleset mutation. A later PR #1022 queued
and drained before the evidence-cas ref deletion; the queue was empty again
before that deletion.

## Ruleset window

Both landing rulesets were snapshotted before mutation and restored immediately
after the merge.

| Ruleset | Pre-change snapshot sha256 | Bypass-set version | Restore version | Final bypass |
|---|---|---|---|---|
| `27097366` (`main`) | `5aeaa7284d6e78dd24495c708230cd4144416b079350431c3652aac339b562d3` | `2026-12-04T18:22:55.088+09:00` | `2026-12-04T18:23:27.129+09:00` | `[]` |
| `27525972` (`main-admission`) | `ea2153a4883ea9e2d80a8f7cad0930bef50de834ec11b2125b2f46b70f874ad7` | `2026-12-04T18:22:56.180+09:00` | `2026-12-04T18:23:28.155+09:00` | `[]` |

Temporary bypass: `{actor_id:53123826, actor_type:"User", bypass_mode:"always"}`
on both rulesets. Final readback: both rulesets `enforcement=active` and
`bypass_actors=[]`; normalized `name`, `target`, `enforcement`, `conditions`,
`rules`, and `bypass_actors` match the pre-change snapshots.

The evidence-cas ref deletion used ruleset `27466866` (`ledger-no-destroy`).
Its pre-change snapshot sha256 was
`4b3ab7e51919f7bb9148d3611d8316abaf12846da3d29f36808fd4d47f1d7bd3`.
Only the `refs/heads/axiom/evidence-cas` target was removed from
`conditions.ref_name.include`, leaving certificates and attestations; the ref
was deleted; the original conditions were then restored and the normalized
ruleset matched the pre-change snapshot.

## Post-merge observation

Checks on merge commit `22ef4da08f04f94696f7c10f5b294f35142c7107`:

- The `static-gates` check succeeded.
- The `readiness-verdict` check succeeded.
- The `axiom-operational-slice` check succeeded.
- The `fresh-prove-observation` check succeeded.
- The `trusted-writer-set` check succeeded.
- The `Analyze (actions)` check succeeded.

## Remote ref deletion

The remote `refs/heads/axiom/evidence-cas` was deleted after the merge queue
drained. Observed tip before deletion:
`c054d9ceb808d56c66479e4db0a1aaff5704981b`. The ref is absent on readback.
Physical object purge is UNKNOWN and is not claimed.

## Residuals

- The agent credential still has ruleset `PUT` capability; #360 remains the
  human credential-scoping action. This record does not claim otherwise.
- The landing and deletion records are docs-only follow-ups; they do not change
  the landed trust surface.