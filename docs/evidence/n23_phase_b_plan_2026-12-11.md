# N+23 Phase B caller-pin activation — plan (2026-12-11)

- **Status:** plan only. This document changes no source, workflow, config,
  ruleset, gate, or epoch state. Execution evidence is separate and append-only.
- **Decision:** `docs/adr/0057-n23-phase-b-caller-pin.md`.
- **Phase A landing:** PR #1191, merge
  `9d31ea48a399a711fae441f550076278369ce3f4`.
- **Plan-time main:** `d88844034f17a2d4ec61b514df1ef7e45d1c55a7`.
- **Recorder is not approver:** the recorder is an agent. The approval authority
  is the human Architect (`wintrover`).

## 1. Goal

Make the N+23 verifier the executed verifier by moving the three Admission
caller references in `.github/workflows/admission-gate-v2.yml` from the N+22
Phase A merge commit to the N+23 Phase A merge commit. No other state changes.

This is a coherence completion, not a readiness promotion. It does not claim a
readiness `GO`, a Rust trust-boundary row, or a C3 code change.

## 2. Current state

| Field | Value |
|---|---|
| N+23 Phase A merge `M_A` | `9d31ea48a399a711fae441f550076278369ce3f4` |
| `ciEpochId` at `M_A` | `N+23` |
| `productionExecutionPin` at `M_A` | `5155055e93c2571d361fa8a5c2b3130426bc0e11` |
| `trustedAdmissionWorkflowSha` at `M_A` | `5155055e93c2571d361fa8a5c2b3130426bc0e11` |
| `blob(M_A:admission-check.yml)` | `5155055e93c2571d361fa8a5c2b3130426bc0e11` |
| Current caller pins | `d691392dc87c0b74954f45671063cc9c673d04b0` |
| Current `expectedSignerDigest` | `d691392dc87c0b74954f45671063cc9c673d04b0` |
| `pathSetDigest` | `396182421007f430246f485fc081bdc7c39c4e0f21dc046919d1a07a96d27dc7` |

The caller pins are the N+22 Phase A value. N+23 is declared at `M_A` but not
executed until Phase B.

The N+22 Phase B landing is the shape precedent. PR #1178 (head
`702b73e587ce3a97caa7c596944f788a211cc645`, merge
`1e18f0a8a44f3ba1a3c2847bdf5689e42bea6660`) changed only
`.github/workflows/admission-gate-v2.yml`, with three insertions and three
deletions, and landed through the normal queue. Its verdict is not reused.

## 3. Preconditions

### 3.1 Decision and authority

The N+23 Phase B decision must be recorded before the activation PR is opened.
Phase B is a normal-queue landing. It is not a break-glass or MUST-T2a manual
merge. An agent-executed enqueue still needs a point-in-time per-PR instruction
from the operator.

### 3.2 Sigstore gate

The Sigstore Rekor upload path must be healthy before enqueue. A Rekor HTTP 500
in `attest / build-base-artifacts` is an external trust-log outage, not an App
admission verdict. If it occurs, stop the queue and retry the same head after
recovery. Do not skip attestation, weaken trust, or use break-glass.

### 3.3 Four-way preflight

Read the state at the then-current `origin/main` (`B_new`). `M_A` must be an
ancestor. All of the following must hold:

- `blob(B_new:.github/workflows/admission-check.yml) = 5155055e...`;
- `ciEpochId = N+23`;
- `productionExecutionPin = 5155055e...`;
- `trustedAdmissionWorkflowSha = 5155055e...`;
- caller pins at `B_new` are still `d691392...`;
- `pathSetDigest` is unchanged;
- no N+24 or other trust-surface/epoch change has landed.

If a value differs, stop and re-derive. Do not force the plan onto a stale
anchor.

## 4. Payload

Change only `.github/workflows/admission-gate-v2.yml`:

```diff
- uses: Archright/Axiom/.github/workflows/admission-check.yml@d691392dc87c0b74954f45671063cc9c673d04b0
+ uses: Archright/Axiom/.github/workflows/admission-check.yml@9d31ea48a399a711fae441f550076278369ce3f4
```

```diff
- expectedSignerDigest: "d691392dc87c0b74954f45671063cc9c673d04b0"
+ expectedSignerDigest: "9d31ea48a399a711fae441f550076278369ce3f4"
```

```diff
- uses: Archright/Axiom/.github/workflows/admission-check.yml@d691392dc87c0b74954f45671063cc9c673d04b0
+ uses: Archright/Axiom/.github/workflows/admission-check.yml@9d31ea48a399a711fae441f550076278369ce3f4
```

The three locations are `:543` (attest), `:608` (`expectedSignerDigest`), and
`:781` (verdict). Do not change the certificate-mint pins, the runner-pool pin,
the epoch manifest, the writer set, the admission workflow, the closure, the
trust-surface path set, or the required-check set.

Create a new branch from `B_new` and a new commit. Do not rebase or reuse the
#1178 commit.

## 5. Local validation

The activation branch must satisfy all of the following before PR creation:

- `git diff --name-only B_new..HEAD` names only
  `.github/workflows/admission-gate-v2.yml`;
- `git diff --numstat B_new..HEAD` is exactly `3  3`;
- `git diff --check` passes;
- `git rev-parse 9d31ea48:.github/workflows/admission-check.yml` is
  `5155055e...`;
- the #1178 local gate set passes: `check-epoch-transaction`,
  `verify_trusted_writer_set`, YAML parse, and `local-verify-static-ci`;
- no new required check is added.

## 6. PR and PR-venue observation

The PR title is `fix(ci): activate N+23 admission caller pins (Phase B)`.

The PR body records the `M_A` value, the three-line diff, the expected
mismatch-only surface result, the normal-queue lane, and the absence of
break-glass, bypass, and readiness claims. It does not include the evidence
document.

The App PR-venue observation must be `auto_admitted=true` with only
`mismatch:.github/workflows/admission-gate-v2.yml`. If a `tws_*` reason or an
unexpected mismatch appears, stop. Do not use break-glass.

## 7. Normal queue and merge-group acceptance

Use the normal merge queue only. Do not use `--admin`, a direct merge, or a
ruleset bypass. Record the queue entry and its expected head.

The merge-group commit `G` is built on `B_mg = G^1` / `merge_group.base_sha`.
The plan does not assume `B_mg = M_A`; the actual value is recorded. The App
merge-group observation must be:

```text
auto_admitted=true
trust_surface=PASS
manifest_ref=<B_mg>
reasons=mismatch:.github/workflows/admission-gate-v2.yml
ledger=PASS -- 1 entry bound to (B_mg, pr_head)
```

All required contexts must succeed. The set is `admission-check`,
`axiom-operational-slice`, `bsec-integrity`, `generation-acceptance`,
`publication-integrity`, `readiness-verdict`, and
`verify-trusted-writer-set`.

The merge commit `M_B` must have two parents. The post-state must satisfy:

- The value of `blob(admission-check.yml)` equals the
  `productionExecutionPin` and the `trustedAdmissionWorkflowSha`; both are
  `5155055e...`;
- `ciEpochId = N+23`;
- caller pins equal `M_A`;
- `pathSetDigest` is unchanged;
- `M_A` is an ancestor;
- the main push CI is green.

`M_B` is the first N+23 acceptance. Before that observation, N+23 is declared
but not accepted.

## 8. Evidence record

After `M_B`, add an append-only record under `docs/evidence/`. The proposed name
is `n23_phase_b_caller_pin_2026-12-11.md`; the actual date is the landing date.
The record contains the PR and head, the three-line diff, the App PR payload,
the queue entry, `G`, `B_mg`, the App merge-group payload, all required
contexts, `M_B`, the four-way state, and the main push CI result. It also
records any Sigstore or queue anomaly and states that no break-glass or bypass
was used.

The evidence PR is docs-only and lands through the normal queue. It is separate
from the activation PR.

## 9. Failure and rollback

- **App hard fail:** stop. Record the refusal verbatim. Do not use break-glass.
- **Sigstore 500 / external queue failure:** stop. Record it as external. Retry
  the same head after recovery. Do not change the payload.
- **Queue removal for another reason:** diagnose. If an in-scope pin fix is
  enough, update the head and re-run the preflight and local gates. If more than
  the caller pins must change, stop and re-plan.
- **`M_B` rollback:** a caller-pin-only revert may use the normal queue. A fix
  that needs the epoch values, the writer set, or the admission workflow is a
  new audited break-glass transaction, not a Phase B edit.
- **Main moves:** re-read the four-way state. If the epoch and trust-surface
  blobs are unchanged, update the branch and re-run the gates. If they changed,
  stop and re-derive.

## 10. Non-goals

Phase B does not change the epoch manifest, the writer set, the admission
workflow, the trusted-checker closure, the trust-surface path set, the required
checks, the ruleset, the App, the four `TWS_PINS`, `src/gate/**`, `AGENTS.md`,
the import-encapsulation gate, readiness state, Rust trust boundaries, or C3
code. It does not decide N+24, close an issue, amend a product contract, or
reuse a prior verdict.

## 11. Execution order

1. Record and land the N+23 Phase B decision and this plan.
2. Confirm that the Sigstore Rekor upload path is healthy.
3. Run the four-way preflight at `B_new`.
4. Create the branch, make the three-line edit, and run the local gates.
5. Open the activation PR and observe the PR-venue App result.
6. Enqueue through the normal queue and observe `G`, the App merge-group
   payload, and the required contexts.
7. Observe `M_B`, the four-way state, and the main push CI.
8. Land the append-only evidence record.

## 12. Definition of done

- the decision record is landed;
- the Sigstore gate is green;
- the preflight passes;
- the activation diff is one file with three insertions and three deletions;
- the PR-venue App auto-admits with the expected mismatch only;
- the merge-group App auto-admits with ledger pass;
- all required contexts succeed;
- `M_B` has the coherent four-way state and a green main push CI;
- the evidence record is landed;
- no break-glass or bypass was used.