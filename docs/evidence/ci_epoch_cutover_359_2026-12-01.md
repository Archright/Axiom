# CI Epoch Cutover record - issue #359 publication-integrity extension (2026-12-01)

Status: retrospective record (see "Disclosures"). Scope: the `publication-integrity`
CI changes for issue #359 (tree mode, NLID dimension, escape/entity decoding).

## 1. Freeze

- Frozen epoch reference: git tag `ci-epoch-pre-359-2026-12-01` at commit
  `eb1830f81c4a9f2cfa167751ce974ac99c605ed0` (first-parent commit before PR #630).
- The tag is the immutable rollback reference for this epoch and is never moved.

## 2. Changes in this epoch (attributed)

| file | landing commit | change |
|---|---|---|
| `.github/workflows/publication-integrity.yml` | `b64c0532` (PR #630) | NLID sub-job; merge_group/schedule/workflow_dispatch venues |
| `compliance/policy/script-scan-policy.yml` | `b64c0532` (#630), `0c8cc839` (#641), `d0fa24e2` (#646) | NLID block; tree modes and Migration/Strict; decode enabled |
| `.github/workflows/tests-ci-unit-diagnostic.yml` | `d0fa24e2` (#646) | additive, non-blocking decode unit-test step |

Excluded as unrelated to this cutover: `c6667906` (`axiom-operational-slice.yml`,
readiness-payload perf) and `604b5bd6` (`config/trusted_checker_closure.json`,
#362 value re-anchor).

## 3. Tombstone

None. The change is additive: no CI capability, required check, or authority is
removed. The diagnostic step is non-blocking and is not a required check.

## 4. Atomic binding

- `config/trusted_writer_set.json`, `config/policy/merge_admission.json`,
  `config/policy/epoch_manifest.json`, `config/policy/trust_surface_manifest.json`:
  unchanged across the epoch (empty diff `eb1830f8..2d5d6e2a`).
- Required check identity and ruleset contexts unchanged: `admission-check`,
  `bsec-integrity`, `debt-registry-gate`, `generation-acceptance`,
  `axiom-operational-slice`, `publication-integrity`, `readiness-verdict` (7).
- The `config/trusted_checker_closure.json` value re-anchor (#362, `604b5bd6`)
  keeps the `pathSetDigest` in `trusted_writer_set.json` unchanged (ADR-0042 split
  layout): a value re-anchor inside the anchored set, not a trust-surface path-set
  change.

## 5. Verification and production acceptance

- Activation PR #646: all required checks PASS, including `admission-check`; merged
  through the normal merge queue (merge commit `2d5d6e2a`), with no ruleset bypass.
- Clean canary: merge_group `publication-integrity` run `46679300767` (head
  `2d5d6e2a`) succeeded with seven required dimensions and decode enabled.
- Negative acceptance (PR #647, closed unmerged): merge_group run `46682889100`
  FAILED. `script-scan` FAIL for raw Hangul and for escape-decoded Hangul with
  `postDecode=true`; `nlid` FAIL for French prose with `detected=fra`; aggregate FAIL
  with `requiredDimensions` equal to the seven contexts above.
- Ruleset `27097366`: `enforcement=active`, 7 required contexts, `bypass_actors` empty,
  `merge_queue` active (observed 2026-12-01 after the merge).

## 6. Rollback

Revert the activation commit(s) or reset to the freeze tag. The policy flip is a
single-value revert (`decode.enabled`); the workflow changes are additive.

## 7. Disclosures

- This record is retrospective. The Stage B workflow/policy change (PR #630 /
  `f96430bc`) had landed without a CI Epoch Cutover record before this record was
  written; that was a known gap. The architect authorized the #359 work in-session
  with full authority (exact wording is in the session transcript). This record
  closes the documentation gap; it does not claim the cutover preceded the change.
- Freeze and record are satisfied by the tag and this document. The change was already
  canonical when recorded, so no separate new-generation construction was required.
  Production acceptance is the evidence in section 5.
