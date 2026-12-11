# ADR-0057: N+23 Phase B caller-pin activation

## Status

**Accepted — 2026-12-11.** This record decides the N+23 Phase B shape. It does
not claim that Phase B has executed; execution evidence is separate.

**Authority.** `wintrover`, the repository's sole Architect (`@Archright/architect`,
sole member), directed the N+23 Phase B work in the 2026-12-11 operator session.
The in-session instruction was: "Do as you recommend. I cannot verify well."
(English translation; the original instruction was in Korean.) The Architect
approved the recommended sequence: record this decision, land the plan as
documentation, wait for Sigstore recovery, then land the three-line caller-pin
activation through the normal merge queue. No second reviewer, signature, or
committee is claimed.

**Relation to prior decisions.**

- ADR-0055 is the N+22 ancestry epoch. Its non-goals explicitly exclude an N+23
  decision. It does not authorize this record.
- ADR-0056 authorizes the bounded Kani/CBMC C3 refutation backend, its CI lane,
  and the trusted-checker closure update. It does not name a Phase B caller-pin
  activation.
- PR #1191 landed the N+23 epoch state at merge commit
  `9d31ea48a399a711fae441f550076278369ce3f4`. That landing was the N+23 Phase A
  break-glass transaction. It made the four epoch state values coherent, but it
  did not make the N+23 verifier the executed verifier.

## Context

The N+23 state at `M_A = 9d31ea48a399a711fae441f550076278369ce3f4` is coherent:

- `ciEpochId = N+23`;
- `productionExecutionPin = 5155055e93c2571d361fa8a5c2b3130426bc0e11`;
- `trustedAdmissionWorkflowSha = 5155055e93c2571d361fa8a5c2b3130426bc0e11`;
- `blob(M_A:.github/workflows/admission-check.yml) = 5155055e93c2571d361fa8a5c2b3130426bc0e11`.

The two Admission caller pins and `expectedSignerDigest` still point at
`d691392dc87c0b74954f45671063cc9c673d04b0`, the N+22 Phase A merge commit. The
N+23 epoch is therefore declared but not executed.

The N+22 Phase B landing is the exact shape precedent. PR #1178 (head
`702b73e587ce3a97caa7c596944f788a211cc645`, merge
`1e18f0a8a44f3ba1a3c2847bdf5689e42bea6660`) changed only
`.github/workflows/admission-gate-v2.yml`: two `uses:` caller pins and
`expectedSignerDigest` moved from `19aaf84c...` to `d691392...`, three insertions
and three deletions. The App auto-admitted the change at both venues and the
normal queue landed it. That verdict belongs to N+22 and is not acceptance
evidence for N+23.

## Decision

N+23 Phase B is one normal-queue landing, `M_B`, with the following shape.

1. **Payload.** Change only `.github/workflows/admission-gate-v2.yml`. The two
   `uses:` caller pins and `expectedSignerDigest` move from `d691392...` to
   `M_A = 9d31ea48...`. The diff is exactly three insertions and three deletions.
   No epoch manifest, writer-set, admission workflow, closure, trust-surface
   path-set, required-check, action, or config change is part of Phase B.
2. **Lane.** Land through the normal merge queue. Phase B does not use the
   break-glass lane, `--admin`, a direct merge, a ruleset mutation, or a
   bypass actor. Phase B is not a MUST-T2a manual merge. An agent-executed
   enqueue still requires a point-in-time per-PR instruction from the operator.
3. **Acceptance.** The `merge_group` run on the queue-built commit `G` is the
   first N+23 acceptance. The App must auto-admit with only
   `mismatch:.github/workflows/admission-gate-v2.yml`, and the ledger must pass
   with one entry bound to `(B_mg, pr_head)`. All required contexts must succeed.
   The merge commit `M_B` must have two parents and the four-way state must
   remain coherent, with caller pins equal to `M_A`.
4. **Preconditions.** The four-way pre-state is re-read at the then-current
   `origin/main`, not copied from this record. `M_A` must be an ancestor. The
   Sigstore Rekor upload path must be healthy. If the App hard-fails, if the
   epoch or trust-surface blobs move, or if the queue fails for a reason other
   than a transient external outage, stop and re-derive. Do not use the
   break-glass lane as a fallback.

## Authority, state, and failure semantics

- **Authority is layered.** The Architect owns the N+23 Phase B decision and any
  per-PR execution instruction. GitHub owns merge admission through rulesets
  `27097366` (`main`) and `27525972` (`main-admission`), the required contexts,
  and the merge queue. The App owns the admission predicate. This ADR does not
  merge those layers.
- **State is two-stage.** N+23 is declared at `M_A` and executed at `M_B`. No
  claim that N+23 is live or accepted is made before the observed `G`/`M_B`
  evidence exists.
- **Failure is fail-closed.** A Phase B App hard fail stops the transition. A
  transient Sigstore or queue failure is recorded as external, not reclassified
  as an admission verdict. A retry uses the same head after recovery and does
  not change the payload.
- **Rollback.** A caller-pin-only rollback can use the normal queue because it
  has the same mismatch-only shape. If a fix needs the epoch values, the
  writer-set, or the admission workflow content, it is a new audited break-glass
  transaction, not a Phase B edit.

## Non-goals

This ADR does not authorize, and Phase B must not perform:

- any change to `config/policy/epoch_manifest.json`,
  `config/trusted_writer_set.json`, `.github/workflows/admission-check.yml`,
  `config/trusted_checker_closure.json`, or the trust-surface path set;
- any change to the required-check set, ruleset rules, `bypass_actors`, App
  deployment, or the four `TWS_PINS`;
- any change to `src/gate/**`, `AGENTS.md`, or the import-encapsulation gate;
- any readiness `GO`, `R1.json` promotion, Rust trust-boundary row, general Rust
  support, or C3 code change;
- an N+24 decision, an issue closure, or a product-contract amendment;
- a rebase or reuse of #1178, #1169, or any prior verdict as N+23 acceptance;
- a break-glass merge, `--admin`, direct merge, or ruleset bypass.

## Evidence

The pre-execution plan is
`docs/evidence/n23_phase_b_plan_2026-12-11.md`. The post-landing record is
append-only and must contain the PR number and head, the three-line diff, the App
PR-venue payload, the merge-group run and App payload, all required contexts,
`M_B`, the four-way state, and the main push CI result. A failed or refused step
is recorded as such; it is not rewritten into a success.

## References

- `docs/adr/0055-n22-ancestry-epoch.md` — N+22 Phase A/B shape; not an N+23
  authorization.
- `docs/adr/0056-kani-c3-refutation-backend.md` — bounded C3 decision.
- `docs/evidence/ruleset_bypass_breakglass_2026-12-11.md` — N+23 Phase A landing
  and App refusal.
- `docs/evidence/n22_ancestry_epoch_phase_a_b_2026-12-10.md` — Phase B shape
  precedent and acceptance checklist.
- GitHub Docs, "Events that trigger workflows — `merge_group`":
  <https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#merge_group>.
- GitHub Docs, "REST API endpoints for rules — Update a repository ruleset":
  <https://docs.github.com/en/rest/repos/rules#update-a-repository-ruleset>.
