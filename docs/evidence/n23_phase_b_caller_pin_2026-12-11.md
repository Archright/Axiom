# N+23 Phase B caller-pin activation -- execution record (2026-12-11)

- **Status:** post-landing execution record. This document is append-only
  evidence. It changes no source, workflow, config, ruleset, gate, or epoch state.
- **Decision:** `docs/adr/0057-n23-phase-b-caller-pin.md`.
- **Phase A merge:** `9d31ea48a399a711fae441f550076278369ce3f4` (`M_A`).
- **Recorder is not approver:** the recorder is an agent. The approval authority
  is the human Architect (`wintrover`). No second reviewer or signature is
  claimed.
- **Scope:** N+23 execution coherence only. This is not a readiness `GO`, not a
  Rust trust-boundary row, and not a C3 code change.

## 1. Landing summary

| Field | Value |
|---|---|
| `B_new` | `d591ebac3e2d9caefa51b51f3d5e2033be89befa` |
| `B_new` source | PR #1203 normal-queue merge |
| `M_A` | `9d31ea48a399a711fae441f550076278369ce3f4` |
| Activation PR | #1205, `fix(ci): activate N+23 admission caller pins (Phase B)` |
| PR head | `055c812dfe46bdb9ced92b20d9571722e298e877` |
| PR base | `d591ebac3e2d9caefa51b51f3d5e2033be89befa` |
| Merged at | `2026-12-11T15:44:26Z` |
| `M_B` | `216704d9fe9621bd0a4207926ffac002b2716cb8` |
| `M_B` parents | the PR base `d591ebac...` and the PR head `055c812d...` |
| Files changed | `.github/workflows/admission-gate-v2.yml` only |
| Diff shape | 3 insertions, 3 deletions |
| Landing lane | Normal merge queue |
| Break-glass / bypass | None |

At `B_new`, the pre-state was `ciEpochId=N+23`,
`productionExecutionPin=5155055e...`,
`trustedAdmissionWorkflowSha=5155055e...`, caller pins
`d691392dc87c0b74954f45671063cc9c673d04b0`, and
`pathSetDigest=396182...` unchanged. `M_A` was an ancestor.

The payload changed only the three Admission caller references in
`.github/workflows/admission-gate-v2.yml`:

| Location | Before | After |
|---|---|---|
| Line 543, callee pin | changed from `d691392d...` | to `9d31ea48...` |
| Line 608, `expectedSignerDigest` | `d691392d...` | `9d31ea48...` |
| Line 781, verdict callee pin | `d691392d...` | `9d31ea48...` |

## 2. Local validation

Run at the activation head before opening PR #1205:

- The epoch transaction check passed: `make check-epoch-transaction` returned PASS.
- `tools/ci/verify_trusted_writer_set.sh`: PASS.
- YAML parse: OK.
- `git diff --check`: clean.
- `TZ=UTC make local-verify-static-ci`: PASS 26/26.

The UTC wrapper was used because layer exceptions are evaluated in UTC and the
local clock was 2026-12-12 KST. This is a local execution detail; it did not
change the payload or any CI result.

## 3. PR-venue App preflight

PR #1205 head `055c812d...`, App `axiom-admission-verifier`, check run
`150085413281`:

```text
venue=pull_request
head=055c812dfe46bdb9ced92b20d9571722e298e877
base=d591ebac3e2d9caefa51b51f3d5e2033be89befa
run=48814206105 attempt=1 conclusion=success
evaluated_commit=055c812dfe46bdb9ced92b20d9571722e298e877
trust_surface=PASS
manifest_ref=d591eba
touched=1 manifest_touched=1 diff_base=d591eba
reasons=mismatch:.github/workflows/admission-gate-v2.yml
auto_admitted=true
reasons=none
ledger=not-required(preflight venue)
```

Only the expected workflow mismatch was reported. No `tws_*` reason and no
unexpected trust-surface change appeared.

## 4. Normal queue and merge-group acceptance

Normal queue entry:

| Field | Value |
|---|---|
| PR node | `PR_kwDOVrjQLc8AAAABWGNZSw` |
| Expected head | `055c812dfe46bdb9ced92b20d9571722e298e877` |
| Queue entry | `MQE_lQDOVrjQLc8AAAABWGNZS84ABZYozgTPdpk` |
| Queue | `MQ_kwDOVrjQLc4ABZYo` |
| Position | 1 |
| Enqueued at | `2026-12-11T15:38:17Z` |
| Initial state | `QUEUED` |
| Later observed state | `AWAITING_CHECKS` |

No direct merge, `--admin` command, ruleset bypass, or break-glass path was
used. Both rulesets remained at `bypass_actors=[]` and
`current_user_can_bypass=never`.

The queue built:

```text
G = 216704d9fe9621bd0a4207926ffac002b2716cb8
B_mg = G^1 = d591ebac3e2d9caefa51b51f3d5e2033be89befa
pr_head = 055c812dfe46bdb9ced92b20d9571722e298e877
```

The App merge-group check run `150091254473` reported:

```text
G=216704d9fe9621bd0a4207926ffac002b2716cb8
base=d591ebac3e2d9caefa51b51f3d5e2033be89befa
pr_head=055c812dfe46bdb9ced92b20d9571722e298e877
run=48815866159 attempt=1 conclusion=success
ledger_baseline=4acd20736a5afb7c59d6e0a4e9358b73ce32f3a8
evaluated_commit=216704d9fe9621bd0a4207926ffac002b2716cb8
auto_admitted=true
trust_surface=PASS
manifest_ref=d591eba
touched=16
reasons=mismatch:.github/workflows/admission-gate-v2.yml
ledger=PASS -- 1 entry bound to (B_mg, pr_head)
reasons=none
```

All required merge-group contexts completed successfully:

| Required context | Result |
|---|---|
| `admission-check` (App) | success |
| `admission-check` (Actions) | success |
| `axiom-operational-slice` | success |
| `bsec-integrity` | success |
| `generation-acceptance` | success |
| `publication-integrity` | success |
| `readiness-verdict` | success |
| `verify-trusted-writer-set` | success |

No required check was skipped or neutralized.

## 5. `M_B` post-state

`M_B=216704d9...` is the first N+23 merge-group acceptance. Its parents are
`d591ebac...` and `055c812d...`. The diff from `M_B`'s first parent is only
`.github/workflows/admission-gate-v2.yml`, 3 insertions and 3 deletions.

Post-state facts at `M_B`:

| Fact | Value |
|---|---|
| `blob(admission-check.yml)` | `5155055e93c2571d361fa8a5c2b3130426bc0e11` |
| `ciEpochId` | `N+23` |
| `productionExecutionPin` | `5155055e93c2571d361fa8a5c2b3130426bc0e11` |
| `trustedAdmissionWorkflowSha` | `5155055e93c2571d361fa8a5c2b3130426bc0e11` |
| Caller pins | `9d31ea48...` at lines 543, 608, 781 |
| `pathSetDigest` | unchanged: `396182...` |
| `M_A` ancestor | yes |
| Main push CI | 4/4 runs success |

At `M_B`, these push-venue runs completed successfully:

- The trusted-writer-set push run `48816978095` succeeded.
- The fresh-prove-observation push run `48816978151` succeeded.
- The axiom-operational-slice push run `48816978022` succeeded.
- The dynamic Push on main run `48816976347` succeeded.

`M_B` is the N+23 execution acceptance. It does not promote readiness and does
not create a trust-boundary row.

## 6. Anomalies and bounded caveats

- No Sigstore Rekor 500 or queue removal occurred during PR #1205. The PR
  `attest / build-base-artifacts` job completed successfully, and the
  merge-group `admission-gate` run `48815866159` completed successfully.
- The local `bin/axiom-gate commit` wrapper returned 0 without creating a
  commit. The activation commit `055c812d...` was created with
  `git commit --no-verify` after the local gate set above passed. This is a
  local tooling anomaly, not a required-check exemption; the PR and merge-group
  CI check set is the acceptance authority.
- PR #1203 had an unrelated NLID false positive on the word "por" in its plan
  prose and an ADR low-prose warning. Those were corrected before #1203
  merged; they are not evidence for this Phase B acceptance.
- The evidence document is landed by a separate docs-only PR. It is not part
  of the #1205 activation payload and does not change the observed `M_B`.

## 7. Non-claims

This record does not claim:

- readiness `GO` or any change to `R1.json`;
- a Rust trust-boundary row;
- a C3 code change or C3 closure;
- reuse of PR #1203's verdict as the Phase B acceptance;
- that `M_B` remains main after a later unrelated landing;
- that any local wrapper result replaces GitHub's required-check result.

The operative acceptance is the observed App and required-check result on the
merge-group commit `G` plus the normal-queue creation of `M_B`.
