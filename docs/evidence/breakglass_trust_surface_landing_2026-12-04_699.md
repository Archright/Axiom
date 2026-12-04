# Trust-surface break-glass landing record - PR #1011 (2026-12-04)

## Scope

PR #1011 (`fix/699-artifact-provenance`) bound the certificate-mint BASEART consumer to the
producer-observed artifact identity and exact manifest set (issue #699 / DEBT#556). The PR
touched App trust-surface paths, so the App `admission-check` context intentionally rejected
the PR-head venue. The landing therefore used the audited MUST-T2 break-glass lane.

## Approval

| Field | Value |
|---|---|
| Operator | `wintrover` (sole `@Archright/architect` member) |
| Approval | affirmative one-word reply in the operator session, recorded verbatim in the linked comment |
| Approval record | https://github.com/Archright/Axiom/pull/1011#issuecomment-7401510506 |
| Recorded before merge | yes, `2026-12-04T04:40:28Z` |
| Executor | agent under explicit per-PR delegation from `wintrover` |

The approval named PR #1011 and head `2ee3da7e158f8e01236fca62105413d020d70d7b`; the record
was written to the PR before the merge command. Conditions (2)-(4) of MUST-T2a were unchanged.

## Landing

| Field | Value |
|---|---|
| Base main commit before landing | `b57d164df09832eb9a838e7510b7bd5c3ddf53e8` |
| PR head | `2ee3da7e158f8e01236fca62105413d020d70d7b` |
| Merge commit | `a058d617e111c7df7c4f97e4704cb29ea9fd0364` |
| Merged at | `2026-12-04T04:41:19Z` |
| Merge lane | native merge via `gh pr merge 1011 --merge --admin --match-head-commit ...` after temporary ruleset bypass |

The merge queue was empty before the ruleset mutation. The PR-head App failure was recorded
before landing and was not reclassified as a product failure:

```text
Preflight verification rejected
venue=pull_request
head=2ee3da7e158f8e01236fca62105413d020d70d7b
trust_surface=FAIL
reasons=mismatch:.github/workflows/admission-gate-v2.yml,
mismatch:.github/workflows/admission-check.yml,
mismatch:.github/workflows/certificate-mint.yml,
mismatch:config/policy/epoch_manifest.json,
tws_protected_field:trustedAdmissionWorkflowSha
```

## Ruleset window

Both rulesets were snapshotted before mutation and restored immediately after the merge.

| Ruleset | Pre-change snapshot sha256 | Bypass-set version | Restore version | Final bypass |
|---|---|---|---|---|
| `27097366` (`main`) | `adeb5206709fda41adb50770f35d7788ce28f388352a94c7efbe4084b28c6c7b` | `61019297` at `2026-12-04T13:41:12.479+09:00` | `61019315` at `2026-12-04T13:41:25.605+09:00` | `[]` |
| `27525972` (`main-admission`) | `87321818b8317dd5f8cee6ac10789be8fa4b5955c8c9f53fbc2975164d0f27f8` | `61019302` at `2026-12-04T13:41:14.054+09:00` | `61019318` at `2026-12-04T13:41:27.031+09:00` | `[]` |

Temporary bypass: `{actor_id:53123826, actor_type:"User", bypass_mode:"always"}` on both
rulesets. Final readback: both rulesets `enforcement=active`, `bypass_actors=[]`; `27097366`
has the same six required contexts (`admission-check`, `bsec-integrity`,
`generation-acceptance`, `axiom-operational-slice`, `publication-integrity`,
`readiness-verdict`) and the same merge-queue parameters as the pre-change snapshot;
`27525972` has `admission-check` unchanged. Normalized `name`, `target`, `enforcement`,
`conditions`, `rules`, and `bypass_actors` match the pre-change snapshots exactly.

## Post-merge observation

Runs on merge commit `a058d617e111c7df7c4f97e4704cb29ea9fd0364`:

| Workflow | Run | Result |
|---|---|---|
| `trusted-writer-set` | `47268402926` | success |
| `fresh-prove-observation` | `47268402935` | success |
| `CodeQL` | `47268402559` | success |
| `axiom-operational-slice` | `47268402954` | success; readiness emitted `CONDITIONAL GO: conditions: R7=FAIL` |

The new BASEART consumer is landing-only. The PR-head run exercised the preflight venue and
the post-merge push runs above exercised their normal lanes; the next ordinary `merge_group`
landing is the live end-to-end exercise of the producer-output to consumer-binding path.

## Residuals

- The agent credential still has ruleset `PUT` capability; #360 remains the human
  credential-scoping action. This record does not claim otherwise.
- No accepted-gap decision is made for DEBT#560 (#700) by this record.
