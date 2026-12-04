# Issue #700 / DEBT#560 accepted-gap record for ruleset bypass windows (2026-12-04)

Status: evidence only. This record documents an accepted residual. It does not by
itself reopen, relabel, or close issue #700, and it changes no ruleset, workflow,
policy, or issue state.

- Issue: #700, also tracked as DEBT#560, at https://github.com/Archright/Axiom/issues/700
- Subject: repository ruleset `27097366` on `main`
- Record base commit: `f2d71e22fd28284bcbccce19881766789f5b0870`
- Reconstruction evidence base: `5051177e9014535f6e29a148d53e63796a21bc12`
- Reconstruction capture time: `2026-12-04T12:55:55.436Z`
- Decision owner: the human architect, in the 2026-12-04 session that selected the
  accepted-gap path. The decision is recorded on issue #700. The issue remains the
  lifecycle authority; this file is the evidence journal copy.

## 1. What an accepted gap means here

The debt issue contract makes GitHub Issues the authority for debt intent. The
label `status:accepted` means that the lifecycle is accepted and known not fixed.
The contract treats that label as an open issue with a lifecycle label. A body
resolution of `UNRESOLVED` must stay open, and a closed issue whose body says
`UNRESOLVED` is a reconciler drift finding. The relevant contract lines are
`docs/spec/debt_issue_registry_contract.md:78`, `:94`, `:124`, `:135`, and `:137`.

An accepted gap therefore records that specific evidence is absent and is not
expected to be recovered. It does not assert that the underlying events were
authorized, and it does not assert that they were not authorized.

## 2. Observed lifecycle state before the transition

At observation time `2026-12-04T15:40:30Z`, issue #700 was closed with
`state_reason` `completed` while its body `resolution` was `UNRESOLVED`. Under the
contract that state is a drift finding, not an accepted state.

The contract-conforming target state for this accepted residual is open with the
`status:accepted` label, with the body resolution left as `UNRESOLVED`. The issue
must not carry both `status:deferred` and `status:accepted`. Closing the issue again
without changing the body would recreate the drift. The transition is an operator
action and must be read back from GitHub before it is cited as fact. This record
does not perform the transition.

## 3. What is established

Historical reconstruction succeeded for the five windows that had no repository
side execution record. Platform authority now covers each window envelope, bypass
state, merge commit, derived merge venue, and rule-suite evaluation.

- Window 3 was opened for pull request #128. The open version is `58053443`, and the close version is `58053484`.
- Window 4 was opened for pull request #133. The open version is `58121984`, and the close version is `58121996`.
- Window 8 was opened for pull request #130. The open version is `58200591`, and the close version is `58200678`.
- Window 9 was opened for pull request #144. The open version is `58213324`, and the close version is `58213340`.
- Window 10 was opened for pull request #146. The open version is `58214455`, and the close version is `58214470`.

For all five rows, the close version has an empty `bypass_actors` list, and no
ruleset version lies strictly between the open and close versions. Only the bypass
fields changed inside each window. Enforcement, conditions, rules, required checks,
and merge-queue parameters are identical before and after.

The merge venue is classified as native by derivation. Each merged window has zero
`merge_group` workflow runs, zero queue timeline events, and a rule-suite evaluation
in which the merge-queue rule failed and the overall result was bypass. This is a
reconstruction from three independent surfaces, not a direct venue attestation.

The reconstruction evidence is
`docs/evidence/ruleset_27097366_bypass_window_reconstruction_2026-12-04/README.md`
and its raw snapshots. The raw directory contains 41 files totaling 190041 bytes,
and the capture manifest lists the other 40. The earlier audit is
`docs/evidence/vs1_trust_rotation_audit_2026-11-18/README.md`.

## 4. Accepted residual

The following items are unknown. No API surface observed in the reconstruction
recovers them, and they are accepted as permanently unrecoverable for these
windows. They are not inferred from repository memory.

- R1: the activation `PUT /rulesets/{id}` request body, response, and readback.
- R2: the restore request and a separate post-restore readback.
- R3: the authorization decision or human intent for each of the five windows.
- R4: the expected merge SHA recorded before activation.
- R5: the pre-merge queue-occupancy check.
- R6: historical merge-queue occupancy at the moment of each merge.
- R7: the individual organization administrator behind an `OrganizationAdmin`
  bypass entry whose actor id is null by design.
- R8: the intent or aborted action behind window 5, version `58130640`, which had
  no merge, no pull request, and no rule-suite record.
- R9: the live production T2 probe for queue-venue bypass semantics was not run.

Rule-suite records are platform push-evaluation records. They prove that a push to
`refs/heads/main` was evaluated as a bypass. They are not the rotation execution
records described by R1 through R5.

R9 is different from R1 through R8. It is not a lost historical record. It is a
measurement that has not been performed, so queue-venue bypass semantics remain
unknown. Acceptance of R9 records that this issue will not produce that
measurement. It is not evidence that queue-venue bypass is harmless.

## 5. What this record does not accept

- Acceptance item 1, the future per-window record protocol, is not satisfied at
  this record base. No procedure or enforcement change exists in this tree.
- This record is not a finding that any bypass was unauthorized. The platform push
  actor and version actor are `53123826` in all five records. The per-window
  authorization is unknown under R3.
- This record waives nothing. The break-glass lane and its readback requirements
  are unchanged.
- The rule-suite surface is a live time window. Its snapshot is authoritative only
  for its capture time.

## 6. Acceptance mapping at this record base

- Item 2, reconstruction of the five historical windows, is satisfied by platform
  authority.
- Item 4, reconstruction of pull request #130 and version `58200591`, is satisfied
  by rule suite `5179464368`.
- Item 5, refresh of the raw digest, is satisfied in the evidence-file scope by the
  capture manifest.
- Item 1, the future per-window protocol, is not satisfied.
- Item 3, the queue-venue T2 probe, is not satisfied and is accepted as residual R9.

## 7. Scope integrity

- No ruleset, workflow, test, or policy file was changed by this record.
- Issue #700 was not modified by this file. The lifecycle transition is recorded in
  the issue comment and read back separately.
- No existing raw snapshot was altered.
- No merge was performed by this record.
- No historical execution record was created, inferred, or backfilled.
