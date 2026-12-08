# Trust-surface break-glass landing record - PR #1132 (2026-12-08)

## Scope

PR #1132 makes every run-scoped mint artifact lookup pagination-independent.
It touches `.github/workflows/certificate-mint.yml`, an App trust-surface
manifest member, so the independent `admission-check` intentionally rejected
the PR-head venue. The landing used the audited MUST-T2 break-glass lane.

## Approval

| Field | Value |
|---|---|
| Operator | `wintrover` (sole `@Archright/architect` member) |
| Approval | affirmative point-in-time approval in the operator session |
| Approval text | "Break-glass #1132 + epoch" |
| Approval record | https://github.com/Archright/Axiom/pull/1132#issuecomment-7525612132 |
| Recorded before merge | yes, `2026-12-08T17:41:05Z` |
| Executor | agent under explicit per-PR delegation from `wintrover` |

## Landing

| Field | Value |
|---|---|
| Base main commit before landing | `f51a009ded76666a9cb44a6832d3281aa77b9f95` |
| PR head | `367b82ee0531fe2f9b927d57f84eb67a7d6e972c` |
| Merge commit | `304f67fe6ae5c8f963bdac836100af9d11c2ad82` |
| Merged at | `2026-12-08T17:43:20Z` |
| Merge lane | `gh pr merge 1132 --merge --admin --match-head-commit 367b82ee...` after temporary ruleset bypass |

The merge queue was empty before the ruleset mutation. PR #1122 had drained
after its merge-group run `48118952085` failed at `mint-prepare / prepare` on
the same pagination defect.

## Pre-merge observation

On PR head `367b82ee...`, all six non-admission required contexts were green:

- `bsec-integrity`
- `generation-acceptance`
- `axiom-operational-slice`
- `publication-integrity`
- `readiness-verdict`
- `verify-trusted-writer-set`

The App `admission-check` was red by design (`trust_surface=FAIL`,
`approval=approval_missing`). The in-workflow aggregate `admission-check` and
`verdict / admission-check` passed. `mint-prepare / prepare` and
`mint-publish / publish` passed on the selected PR run.

A second full merge-group observation confirmed the defect class:

| Run | Head | Failure |
|---|---|---|
| [48106960152](https://github.com/Archright/Axiom/actions/runs/48106960152) | `6a5bcfa4` | `mint-publish / publish`: `admission-check-6a5bcfa4...-1` found 0 (artifact #31) |
| [48118952085](https://github.com/Archright/Axiom/actions/runs/48118952085) | `732cda7a` | `mint-prepare / prepare`: `admission-check-732cda7a...-1` found 0 |

## Ruleset window

Both landing rulesets were snapshotted before mutation and restored
immediately after the merge.

| Ruleset | Pre-change normalized sha256 | Restore `updated_at` | Final bypass |
|---|---|---|---|
| `27097366` (`main`) | `3da3167c95c7974d5a42b18ea91d993a9e52d4a899e32009b37ebc77f7419cb2` | `2026-12-09T02:43:44.490+09:00` | `[]` |
| `27525972` (`main-admission`) | `f44b04b5115dd778a8e7791d2ac2ee6626c05f33c9121c3527f366d55606bb1c` | `2026-12-09T02:43:45.360+09:00` | `[]` |

Temporary bypass:
`{actor_id: 53123826, actor_type: "User", bypass_mode: "always"}` on both
rulesets. Final readback: both rulesets `enforcement=active` and
`bypass_actors=[]`; normalized `name`, `target`, `enforcement`, `conditions`,
`rules`, and `bypass_actors` match the pre-change snapshots exactly.

## Post-merge / activation

The fix is merged as `304f67fe...`, but it is not executed by the merge queue
until the certificate-mint callee pins in `.github/workflows/admission-gate-v2.yml`
rotate from `e736a556...` to `304f67fe...`. That rotation is the follow-up
epoch record in this PR. No post-merge merge-group run is claimed for this
direct admin merge.

## Trust anchors

No `config/policy/epoch_manifest.json` value, `config/trusted_writer_set.json`
value, `.github/workflows/admission-check.yml` blob, `src/gate/slice_catalog.nim`
entry, or required-check set changed. `certificate-mint.yml` is not the S0-c
pin target (`7844139201f847ba8e2a339adbb75024bfef7d63`).

## Residuals

- The agent credential still has ruleset `PUT` capability; credential scoping
  remains a human action and is not claimed here.
- This record is a docs-only follow-up in the rotation PR; it does not change
  the landed trust surface.