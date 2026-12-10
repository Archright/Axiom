# No-wait admission epoch — execution evidence (2026-12-09)

> **Type**: execution evidence. This file records observed facts; it does not
> redefine the admission contract.
> **Authority**: GitHub ruleset `27097366` (`main`), required contexts, and the
> `MERGE/ALLGREEN` merge queue remain the merge authority. The App
> `axiom-admission-verifier` (App `5795152`) is the admission predicate. This
> evidence does not claim authority over either.
> **Contract**: ADR-0054 (`docs/adr/0054-no-wait-admission.md`).
> **App health at record time**: `rev=2026-12-09.3-auto-admit`, `mode=base-anchored`,
> `app_id=5795152` (`https://axiom-admission-verifier.wintrover.workers.dev/health`).

## 1. Terminal observation

| Fact | Observation |
|---|---|
| First mismatch-only `merge_group` auto-admit | PR `#1154` |
| PR head | `b94ff220da275b73b639c209517c135e1a363b88` |
| PR base | `112dd1083fa6e767355ee1aad9953cef78926808` |
| Merge commit / main at record time | `faa7e17d598d541db1d7b35b94c17df0c65391b3` |
| Merged at | `2026-12-09T09:32:01Z` |
| PR comments / reviews | `[]` / `[]` (no approval artifact) |
| App preflight check | id `148172288082`, `success`, `2026-12-09T09:09:45Z` |
| App `merge_group` check | id `148183712071`, `success`, `2026-12-09T09:31:39Z` |
| `merge_group` workflow run | `48269592775`, `admission-gate`, `success` |

The App's own check-run summaries on this landing:

```text
venue=pull_request
head=b94ff220da275b73b639c209517c135e1a363b88
base=112dd1083fa6e767355ee1aad9953cef78926808
evaluated_commit=b94ff220da275b73b639c209517c135e1a363b88
trust_surface=PASS
reasons=mismatch:config/policy/merge_admission.json
auto_admitted=true
reasons=none
ledger=not-required(preflight venue)
```

```text
venue=merge_group
G=faa7e17d598d541db1d7b35b94c17df0c65391b3
base=112dd1083fa6e767355ee1aad9953cef78926808
pr_head=b94ff220da275b73b639c209517c135e1a363b88
ledger_baseline=50e8fe2655531178499e4ad03c931dbdb29d633a
run=48269592775 attempt=1 conclusion=success
evaluated_commit=faa7e17d598d541db1d7b35b94c17df0c65391b3
auto_admitted=true
trust_surface=PASS
reasons=mismatch:config/policy/merge_admission.json
ledger=PASS (1 entry bound to (base, pr_head))
reasons=none
```

The merge commit is a normal GitHub queue merge:

```text
faa7e17d598d541db1d7b35b94c17df0c65391b3
parents: 112dd1083fa6e767355ee1aad9953cef78926808,
         b94ff220da275b73b639c209517c135e1a363b88
message: Merge pull request #1154 from Archright/chore/no-wait-policy-advisory-2026-12-09
```

## 2. Deployment and producer validation

| Stage | Observation |
|---|---|
| Stage 2 App deploy | version `8c81f0bb-9729-4529-a27f-0551b6e56080`, health rev `2026-12-09.2-tws-pinned` |
| TWS producer validation | PR `#1147`, head `bf65bb360ab7064f2a0f84eecb6742287662f92c`, App `admission-check` success, `verify-trusted-writer-set` success, `repository-surface` success; PR closed, not merged |
| Stage 3 App deploy | version `0bbc2323-3cde-4306-8308-6e0c45f0bcc2`, health rev `2026-12-09.3-auto-admit` |
| Disposable preflight probe | PR `#1149`, head `156aab5a605d76679218a64d80bb65ef4b89fb3a`, App `admission-check` success with `auto_admitted=true` and `reasons=mismatch:config/policy/merge_admission.json`; PR closed, not merged |

TWS producer pins verified by the App (ADR-0054 §5). The table below is the
2026-12-09 record-time snapshot, preserved as historical; the current pins and
the rotation procedure are in the §7 addendum.

| Path | Blob SHA |
|---|---|
| `.github/workflows/trusted-writer-set.yml` | `e5099f829b6bff7a7a2c4b83aad5c4589c077c15` |
| `.github/actions/setup-axiom-toolchain/action.yml` | `4bcae077c41975cbc777045f76ffae271955c3f1` |
| `tools/ci/verify_trusted_writer_set.sh` | `dbe92fa27c9757ee4c83c915cae31717d046735e` |
| `tools/ci/trusted_writer_set_gate.nim` | `b1aafb50a3b9e02725cf61076938b26b6f673f67` |

## 3. Normal queue landing that is not auto-admit evidence

PR `#1144` (`docs(admission): record no-wait epoch ADR`) landed normally through
the queue:

| Fact | Observation |
|---|---|
| Head | `a2568cdfa41c84b47809a654e2347b5be83bfa82` |
| Base | `aaeb77172364b8e34e83fd59dd8de33bbd1571bb` |
| Merge commit | `a190acd306b68ab5c8028f956259b588799b689d` |
| Merged at | `2026-12-09T08:09:53Z` |
| Auto-admit | not claimed: the PR touched no App-manifest path and produced no `mismatch:` reason |

PR `#1131` is **not** evidence for this epoch. It was removed from the queue
after a head change and landed by human break-glass merge at
`2026-12-09T05:22Z` (`eab1dcbb5cb3d0e3f25e719d6c56ec25a0060031`).

## 4. Human-root boundary observed

The proposed local code cleanup in PR `#1153`
(head `a48b9de70bc01c1b81410c95d7c5d6401e58b959`) was closed unmerged. Changing
`src/cli/merge_cli.nim` is a TWS-pinned change: `verdict / admission-check`
failed H2 with:

```text
H2 FAIL code=ROT_NEW_PIN
missing-from-pin=src/cli/merge_cli.nim
pin-only=src/cli/merge_cli.nim
```

This is the intended human-root TWS rotation-pin ceremony (ADR-0054 §3/§5), not
a no-wait-eligible change. The local `TRUST_SURFACE_MODIFIED` marker remains an
exit-0 advisory observation; its stale "manual merge" wording cleanup is deferred
until the pin ceremony.

## 5. Reproduction commands

```bash
gh api repos/Archright/Axiom/pulls/1154 \
  --jq '{state,mergedAt,mergeCommit:.merge_commit.headRefOid}'
gh api repos/Archright/Axiom/commits/b94ff220da275b73b639c209517c135e1a363b88/check-runs \
  --jq '.check_runs[] | select(.name=="admission-check" and .app.id==5795152) | {id,conclusion,output:.output.summary}'
gh api repos/Archright/Axiom/commits/faa7e17d598d541db1d7b35b94c17df0c65391b3/check-runs \
  --jq '.check_runs[] | select(.name=="admission-check" and .app.id==5795152) | {id,conclusion,output:.output.summary}'
gh api repos/Archright/Axiom/actions/runs/48269592775 \
  --jq '{id,name,event,head_sha,status,conclusion}'
```

## 6. Residuals

- App rollback remains available at version `31c1acaa-ae16-4ff6-85c0-93900b0307a6`
  (tag `tws-approval-2026-12-09`) per ADR-0054 §8.
- The App's approval helper functions/tests remain defined but are unused in the
  decision path; removing them is deferred cleanup.
- The local `TRUST_SURFACE_MODIFIED` reason string still says "manual merge
  required" until a human-root TWS pin ceremony admits the wording-only edit.
- This evidence file and the linked docs are themselves not merge authority;
  they record the landing above.

## 7. Addendum (2026-12-10) — TWS pin rotation and elan installer

The §2 pin table is historical. The App has since rotated the setup-action
producer pin twice: the §2 snapshot `4bcae077c41975cbc777045f76ffae271955c3f1`
was superseded by `f927e6af39742ba64dbe1a1639c21b66683b3b22`, which was in turn
superseded by the current `49bd76e8ba620eaf825fb676b63acb0b01f393d1`, deployed
as App rev `2026-12-10.2-tws-rotate-49bd` (App `5795152`). The other three TWS
pins are unchanged.

The rotation was exercised by PR #1181 (head
`f8a0e0614d94de60c9de98a2bf9ccc08aa19a398`, merged at
`524e2c60e924759c37d3f61fea57cce0d4c03da3`). Before the App redeploy the PR
hard-failed `tws_pin_mismatch:.github/actions/setup-axiom-toolchain/action.yml`;
after the redeploy the App auto-admitted it and the PR landed through the normal
merge queue with no break-glass:

- PR venue: check-run `149254419736`, `success`, `auto_admitted=true`,
  `reasons=mismatch:.github/actions/setup-axiom-toolchain/action.yml`.
- `merge_group` venue on `G=524e2c60`: check-run `149268038781`, `success`,
  `auto_admitted=true`, `reasons=mismatch:.github/actions/setup-axiom-toolchain/action.yml`.

The production setup action now installs Lean via the immutable
`leanprover/elan` v4.5.0 release tarball with the official per-arch SHA-256
digests, not `elan-init.sh`; the pin values and update procedure are in
`docs/agents/axiom_admission_verifier_ops.md` §8. This addendum adds current
state only; it does not rewrite the 2026-12-09 observations above.
