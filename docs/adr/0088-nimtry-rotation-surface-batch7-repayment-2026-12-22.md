# ADR-0088: nimtry rotation surface batch7 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0087 and PR #1444. The batch removes no rule
from the registry, changes no numeric policy threshold, adds no closure
member, and does not change any policy-lock entry. All edited source files
are existing trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to closure-member `soc-surface-area`
effective-SLOC findings that remained after PR #1444. Because the changed
paths are closure members, the batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0087 baseline of 88 anchors / 84 identities
(73 warnings, 15 errors) and reduces the baseline to 83 anchors / 79
identities (68 warnings, 15 errors). Five identities are resolved and one
existing identity is improved but remains anchored:

1. `src/verification/cert_export.nim`: `verifyBundle` delegates bundle
   reference checking to private pure `verifyBundleReferences`, scope checks
   to private pure `verifyBundleScope`, body loading to private
   `loadBundleBodies`, projection checks to private pure
   `verifyBundleProjections`, and observation checks to private pure
   `verifyBundleObservations`; pass order, codes, details, and public
   signatures are unchanged.
2. `src/gate/nimtry/nimtry_cli.nim`: `runNimtryInProcess` delegates argument
   parsing to private pure `parseNimtryArgs`, live-count sidecar writing to
   private `writeLiveCountSidecar`, and baseline diff/new/worse logging to
   private `logBaselineDiff`, `logNewIdentityFailure`, and
   `logWorseIdentityFailure`; CLI output, flags, and exit codes are unchanged.
3. `src/cli/merge_cli.nim`: `MergeAdmissible` delegates layer admissibility,
   candidate binding, and rotation qualification denials to private pure
   `layerAdmissibilityOutcome`, `candidateBindingOutcome`, and
   `rotationQualificationOutcome`; pass order, early returns, reason codes,
   and reason strings are unchanged.
4. `src/verification/proof_state_builder.nim`:
   `hydrateProofStateFromCertificateVault` hoists the private
   `isDeepVerified`, `calculateGradedScore`, and `isCertifiedExempt` helpers
   to module-private scope and delegates certificate classification and
   directory scanning to private `classifyVaultCertificate` and
   `scanCertificateVaultDir`; hydration entries, certificates, counts, graded
   score, and logging are unchanged.
5. `src/verification/accounting/run_accounting.nim`: `reduceRunAccounting`
   delegates unit-universe collection, row assembly, count accumulation,
   invariant anomaly checks, and sorted anomaly dedupe to private pure
   helpers; merge results, anomalies, derivations, and output fields are
   unchanged. Its finding is improved from 217 to 162 effective SLOC and
   remains anchored.
6. `src/cli/axiom_engine.nim`: `synthesizeNimSidecarCandidates` delegates
   value-parameter resolution and expression retyping to private pure
   `resolveSidecarValueParam` and `retypeSidecarVar`, and per-proposition
   carrier synthesis to private `synthesizeSidecarCarrier`; error strings,
   carrier contents, evidence writes, and census order are unchanged.
7. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 88 to 83.

## Consequences

- Five closure `soc-surface-area` findings are resolved without changing
  public signatures or behavior; one existing accounting finding is reduced
  but remains over the 150-SLOC threshold.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the new private helpers. Moved existing string literals
  retain their original punctuation; no new non-ASCII comments or prose are
  introduced. Untracked build artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before baseline update New 0 / Worsened
  0 / Resolved 5 / Improved 1 / Stable 78; after baseline update New 0 /
  Worsened 0 / Improved 0 / Resolved 0 / Stable 79.
- `./bin/nimtry --update-baseline src/` reports 83 violations (79 identities,
  15 errors, 68 warnings).
- Probe compile covering the changed modules: PASS.
- Tests PASS: `tests/cli/test_merge_cli.nim`,
  `tests/unit/test_cert_export.nim`,
  `tests/unit/certificate_vault_hydrator_test.nim`,
  `tests/unit/phase_x10_accounting_test.nim`, and
  `tests/gateway/nimtry_cli_feature_test.nim`. The pre-existing
  `tests/cli/test_merge_admission_candidate.nim` signature-drift compile
  failure and `tests/unit/test_sidecar_binding.nim` missing local `ircheck`
  reference-extractor failure reproduce on the unchanged n12 base.
- `./bin/quality_gate_runner --full-tree`: PASS (561 violations, all at or
  below frozen baseline).
- `make nimtry-baseline-check`: OK (83 violations, 79 identities, version 3).
- `./bin/nimtry src/`: PASS (83 violations, 79 identities, 15 errors,
  68 warnings).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 250 files and
  645 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed;
  type registry metadata unchanged/idempotent).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 83 and the cap is 83).
- `make sloc-verify`: PASS (all SLOC verification checks passed).
- `make check-push-admissibility-integrity`: PASS (the declared gate set equals
  the executed gate set at 9 of 9, and universe membership is OK).

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
