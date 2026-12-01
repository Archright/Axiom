# CI Epoch Record ??#362 English-only FROZEN-surface translation, EPOCH-3 (governance: config/policy + gate)

> **Binding**: AGENTS.md 짠2.5 (CI Epoch Cutover Protocol), stages 1???? (FREEZE / RECORD / TOMBSTONE), and 짠2.6 (Change Invariant Protocol). Verified semantics (required checks, scan sets, judgment logic, evidence schema) are unchanged; only human-readable prose/reason strings and one gate trigger refinement move. Trust anchors (productionExecutionPin, trustedAdmissionWorkflowSha) are **untouched**.
> **Author**: agent session, approved by human architect (per-batch pre-approval for #362; audited break-glass approved, "no bypass" = no gate-semantics bypass).
> **Date**: 2026-12-02 (KST).
> **Work branch**: `wip/362-epoch3-partial` (clone-first, AGENTS.md 짠2.7).
> **Decision binding**: AGENTS.md 짠2.5쨌짠2.6쨌짠0.12 쨌 issue #362 acceptance.
> **Scope of THIS epoch (EPOCH-3)**: `config/policy/*` policy prose + `src/gate/*` reason/comment prose + the `epoch_transaction_gate` G1 trigger refinement. The two `stepNamePattern` catalog lines coupled to engine step names (SL-0713/SL-22) and all `.github/**` translation are deferred to later epochs (see 짠5).

---

## 1. FREEZE (AGENTS.md 짠2.5 stage 1)

| Item | Value |
|---|---|
| Base (= `origin/main` tip at drafting) | **`57d67af545e8db5ecb2ce45ef29cf257148953b2`** |
| Rollback basis | revert this PR (`git revert <merge>`); all changes are prose/gate-trigger only ??no behavior rollback needed beyond the revert |
| `productionExecutionPin` (unchanged) | `42c6b752fc8ae674639d1a318ab6c02fde5285f0` (= blob of `.github/workflows/admission-check.yml` @main) |
| `trustedWriterWorkflow` (unchanged) | `.github/workflows/certificate-mint.yml` |

This epoch changes **no pinned engine blob** and **no trust anchor value**. It changes trust-surface files (`config/policy/merge_admission.json`) by prose only, so the merge-group blob comparison G vs B_mg detects the change ??the PR must use the **audited MUST-T2 break-glass lane** (same precedent as `epoch_record_pi_toolscope_2026-11-12.md` 짠2.2).

## 2. RECORD (stage 2)

### 2.1 Change summary (prose/reason only; structure & semantics unchanged)

| File | Created by | Change | Blob @HEAD |
|---|---|---|---|
| `config/policy/landing_required_gateway_tests.json` | `2c3f40d4` | `description` + 13 step `justification`s ??English. Ids, structure, `excluded` bits unchanged. | `9bed2c22d2a7d17adeb102c7926cefbfecb253e6` |
| `config/policy/observation_gates.json` | `2c3f40d4` | `description` ??English. | `a58604b216a7bebc5eb7f9300ebe740c79c83209` |
| `src/gate/forbidden_tokens.json` | `2c3f40d4` | token `reason` strings ??English. Token list unchanged (10 tokens). | `9b25fb870961457e9ec4eb5cef193c99c5c6378f` |
| `src/gate/runners/agent_preflight.nim` | `2c3f40d4` | comments + reason strings ??English. Logic unchanged. | `b3d5ffc8086644f2a66b7308b58a380c112192d9` |
| `config/policy/merge_admission.json` | `b03399b5` | two 34k-char Korean ledger fields (`description`, `reRegistrationNote`) relocated verbatim to `docs/history/merge_admission_ledger_ko.md`; in-file replaced with concise English + pointer. Machine fields (`requiredValidations`, `requiredCheckSources`, `trustSurface`, `certRequired`, `vaultCertRequired`) byte-unchanged. | `a9b6ffb7857cf21cc79628380aafbc7bf74c88a4` |
| `src/gate/slice_catalog.nim` | `0f56f4ce` | 38 of 40 Korean documentation lines (comments + `name`/`note`/`produces`/`inputProducers`/`evidence` prose) ??English, originals preserved in `docs/history/slice_catalog_notes_ko.md`. Executable fields (`id`, `implemented`, `engineFiles`, `verificationSteps.stepNamePattern`) unchanged in this epoch. | `b1e750f129ec776a19fb594d824e420d551ab75f` |
| `tools/ci/epoch_transaction_gate.nim` | `0f56f4ce` | **G1 trigger refinement** (see 짠3). Doc header + one trigger read. | `a5deed02362796db395822e32e5cfb9140b35f2d` |
| `docs/history/merge_admission_ledger_ko.md` | `b03399b5` | NEW ??verbatim Korean ledger (provenance). Out of acceptance scope. | `57639b90c969568c89adf9f2a7993f0c312924b4` |
| `docs/history/slice_catalog_notes_ko.md` | `0f56f4ce` | NEW ??verbatim Korean catalog notes (provenance). Out of acceptance scope. | `95ccd6ac59c8e7883cd497d1d28e7612ebb5a099` |

### 2.2 Trust binding ??untouched assertion

| Element | State |
|---|---|
| `productionExecutionPin` / `trustedAdmissionWorkflowSha` | **unchanged** (`42c6b752??); admission-check.yml not touched |
| pinned engine `.github/workflows/admission-check.yml` | **unchanged** |
| required checks (ruleset `27097366` 7 contexts, `27525972` 1) | **unchanged** |
| gate semantics (scan set, judgment logic, evidence schema) | **unchanged** except the G1 trigger refinement in 짠3, which is behavior-**preserving** for real promotions and only removes a false positive |
| `config/trusted_writer_set.json`, `config/policy/epoch_manifest.json`, `config/trusted_checker_closure.json` | **unchanged** |

## 3. G1 trigger refinement (the only logic change; correctness, not relaxation)

**Defect**: G1 fired on catalog **path** membership (`EpochSliceCatalogPath in changed`). A comment/name/note-only catalog edit therefore demanded a manifest `implementedSlices`/`notYetImplementedSlices` change (layer-1 G1 pairing), with no legitimate promotion to pair ??forcing either a fake promotion or an untranslatable file.

**Fix**: G1's "changed" test is now **semantic** ??it compares the base manifest's recorded slice state (`implementedSlices` ??`notYetImplementedSlices`) against the **compiled head catalog** (`SliceCatalog` `id`/`implemented`). Equal ??a documentation-only catalog edit is not an epoch-state change (no manifest pairing). Unequal ??a real promotion, and the atomic {catalog, manifest} pairing is still enforced (unchanged).

**Fail-closed**: an unreadable/unparsable base manifest or a missing epoch manifest classifies as changed (`true`) ??full G1 pairing applies. The introduction exemption (base has no epoch manifest) is preserved unchanged.

**Verification (local, deterministic)**:
- Positive (this branch, documentation-only catalog edit + prose): `check-epoch-transaction --diff 2d5d6e2a HEAD` ??`EXIT 0` ??"no epoch binding target changed".
- Negative (temporary flip of one slice `implemented: true?뭚alse`, no manifest edit): `EXIT 1` ??`EPOCH_TRANSACTION_INCOMPLETE` (manifest slice fields unchanged) + `catalog?봫anifest implemented mismatch` + `manifest?봢ngine firing mismatch`. Reset afterward.

## 4. Acceptance (per issue #362)

1. `rg -nP '[^\x00-\x7F\p{Latin}\p{Greek}\p{Common}\p{Inherited}]' config/policy src/gate` ??**empty** except the two intentionally-deferred `stepNamePattern` lines (see 짠5).
2. All required checks PASS (7/1 contexts unchanged).
3. Landed via merge, not bypass of gate semantics (audited MUST-T2 break-glass for the trust-surface blob change; admission-check still denies the surface automatically).
4. This epoch record present; trusted blob comparison limited to intended paths.
5. Epoch cutover protocol: FREEZE (above) / RECORD (this file) / TOMBSTONE (post-merge note).

## 5. Deferred (explicit, not silent)

- `src/gate/slice_catalog.nim` lines `164` (`(P7) D6 + FF-CAS 3遺꾧린 reconciliation`) and `352` (`(P3) Bin/ax 以鍮?) are `stepNamePattern` values matched by substring against `certificate-mint.yml` `- name:` lines. Translating them requires translating the owning engine workflow step names in the **same** epoch (G2b pin rotation). Deferred to the certificate-mint epoch.
- All `.github/**` translation: non-engine workflows need a trust-surface re-anchor; engine workflows (`certificate-mint.yml`, `runner-pool-acceptance.yml`, `admission-check.yml`, etc.) are pinned and require staged pin-rotation epochs per 짠2.5.

## 6. Status at drafting

DRAFT ??not yet landed. On merge: append the merge commit SHA and confirm the audit trail (break-glass invocation, ruleset post-check `bypass_actors: []`).

