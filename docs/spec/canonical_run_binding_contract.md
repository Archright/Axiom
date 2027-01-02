# Canonical Run Binding Contract (`axiom.run-binding.v1`, contract-only)

> **Status**: Normative design contract (v1, 2027-01-03). Contract-only: no
> producer emits this record yet. Section 7 lists the measured gaps against
> main `64fb9305043f89a3ada32c216b493b20eec3c592`; implementing any of them
> requires a separate vertical slice with its own contract amendment.
>
> **Authority**: this contract extends existing structures. It adds no second
> verdict authority and no parallel semantic state. The Verdict Authority in
> `src/verification/obligation/verification_decision_authority.nim` remains the
> sole run-verdict writer, and `canonicalRunDigest` remains the accounting
> result digest.
>
> **Related**: `docs/spec/ci_result_contract.md` (`axiom.ci-result.v1`,
> `subjectBinding`, `canonicalRunDigest` scope), `docs/spec/execution_accounting_contract.md`
> (canonical accounting and the section 13 plan honesty note),
> `docs/spec/run_manifest_contract.md` (`axiom.run-manifest.v1`),
> `docs/spec/subject_binding_contract.md`, `docs/spec/evidence_axes_contract.md`.

## 1. Purpose and non-goals

The canonical run binding is one frozen, deterministic, digest-addressed record
that binds the full identity chain of a verification run so that a verdict can
be traced end to end:

submitted propositions and spec, then the adopted spec selection, then the
target and carrier set, then the prerequisite and replay intent, then the
extraction policy, then the proof and replay outputs, then the certificate
identity, then the verdict, then the CI result.

Non-goals:

- It is not a new verdict authority. Only the Verdict Authority may produce
  `runOutcome.verdict`, `runOutcome.basis` and `runOutcome.evidenceClass`.
- It is not a replacement for `canonicalRunDigest`. That digest remains the
  digest of the accounting result and excludes subject, proposals and identity
  by construction (the `state.canonicalRunDigest` row of
  `docs/spec/ci_result_contract.md` section 3.4;
  `canonicalSerialize`, `src/verification/accounting/run_accounting.nim` line
  1977).
- It is not a replacement for `subjectBinding`
  (`axiom.ci-subject-binding.v1`), which records the declared claim beside the
  measured subject identity only.
- It is not a replacement for `axiom.run-manifest.v1`
  (`docs/spec/run_manifest_contract.md`), which is a single-target release
  comparison join produced by `tools/ci/run_manifest.jq`.

## 2. Measured chain on main

This section records where each link of the chain lives today. Line numbers
refer to main `64fb9305043f89a3ada32c216b493b20eec3c592`.

### 2.1 Submission

- `ax prove --proposals <file>` and `ax prove --spec <path> --subject
  <owner/repo>@<commit>` are parsed by `src/cli/proposition_intake.nim`.
  `PropositionIntake` (line 174) carries the accepted document, the declared
  subject claim, the agent identity, the installed overlay paths, the overlay
  selections and the claim outputs.
- `proposalsMetaJson` (line 2762) builds the persisted `proposals` record
  (`axiom.proposals-meta.v1`): `documentSha256` (SHA-256 of the exact document
  bytes), `agent.{id,version}`, `declaredSubject.{repository,commit}`, `target`,
  `propositionCount`, `propositions[]` (`id`, `form`, `target`, `specId` or
  `logic`), `overlaySpecRelPaths`, `overlaySpecSelections[]`
  (`specRelPath`, `specId`, `specDigest`) and `specSelections[]` (`unitKey`,
  `submittedSpecId`, `submittedSpecDigest`, `adoptedSpecRef` with `specId`,
  `specRelPath`, `specDigest`).
- `renderPersist` writes that record at the state root as `proposals`
  (`src/cli/axiom_engine.nim` lines 935 to 938), and `buildCiResultDocument`
  copies it into the CI result as `proposals` and `subject.proposals`
  (`src/verification/report_engine.nim` line 478).

### 2.2 Adoption and selection

- `SelectedSpec` (`src/cli/proposition_intake.nim` line 143) binds
  `submittedSpecId` and `submittedSpecDigest` to `adoptedSpecId`,
  `adoptedSpecRelPath` and `adoptedSpecDigest`.
- `frozenSpecSelections` (line 3002) builds the record once, and prepare freezes
  it into `PreparedRun.specSelections` (`src/cli/axiom_engine.nim` line 4240)
  after dispatch authorization. `PreparedRun.adoptedSpecRefs` (line 4233)
  records the dispatch winner per unit.
- Display units carry `adoptedSpecRef` with `specId` and `specRelPath` only, not
  the digest (`src/cli/verdict_display.nim` line 573). The capsule export path
  re-reads the overlay bytes and re-checks the digest against
  `proposals.specSelections` (`src/cli/cert_cli.nim` lines 839 to 865); that
  check exists only on the export path.

### 2.3 Target, carrier and plan

- `PreparedRun` (`src/cli/axiom_engine.nim` line 4207) holds the frontier, the
  pre-eligibility frontier, the census, the subject registry, the registry
  payloads, `adoptedSpecRefs`, `specSelections`, the proposition intake, the
  declared required set, the excluded units, the work unit identities and the
  reuse context.
- `VerificationPlan` (`src/core/types/verification_plan.nim` line 27) carries
  `subjectDigest`, `semanticPolicyDigest`, `universeDigest`,
  `affectedUnitIds`, `requiredUnitIds`, `perUnitRequirement`, `planState` and
  `semanticModelVersion`; `computeVerificationPlan`
  (`src/verification/selection/verification_plan.nim` line 123) produces it.
- `ExecutionPlan` and `PlanIdentity`
  (`src/core/types/execution_plan.nim` lines 27 to 45) carry `mode`,
  `selectedUnitIds`, the six plan identity digests, `planDigest` and
  `requests`; `makeExecutionPlan`
  (`src/verification/selection/selection_digests.nim` line 127) produces it and
  `verifyPlanDigest` (line 191) re-checks it.
- The persisted pre-run skeleton carries only `diagnostics`,
  `verificationQueue`, `structuralBottlenecks`, `repairPriorityDependencies`,
  `eligibility`, `census`, `summary` and `declaredRequired`
  (`buildPreRunContext`, `src/cli/axiom_engine.nim` line 4193).
  `universeDigestRef` is written only into the trajectory log record
  (`src/cli/axiom_engine.nim` line 4416), not into the state document.

### 2.4 Subject

- `captureRunSubject` (`src/verification/accounting/execution_context.nim` line
  131) measures the checkout once at prove start and records
  `axiom.run-subject.v1` with `commit` and `tree`; a dirty tracked worktree is
  refused. `resolveRunSubject` (`src/cli/axiom_engine.nim` line 5406) turns a
  measurement failure into an unbound run instead of failing the run.
- `subjectBindingJson` (`src/cli/proposition_intake.nim` line 2735) builds
  `axiom.ci-subject-binding.v1` with `mode`, `enforcement`,
  `claimsBoundToMeasurement`, `claimRelation`, `declared.{repository,commit}`
  and `measured.{repository,commit,tree}`.
- Execution-bound runs re-check the measured run subject against the binding
  at the start of `runProofPipeline` (`src/cli/axiom_engine.nim` line 5415)
  and again at persist time (`resolveSubjectProvenanceNodes`, line 5189). The
  read path re-measures the current subject through `attachRunSubjectStatus`
  (`src/verification/report_engine.nim` line 105) and re-decides the outcome
  through `applyRestoredStateSubjectBinding`
  (`src/verification/obligation/verification_decision_authority.nim` line 609).

### 2.5 Prerequisite and replay intent

- The runtime preflight is computed during prepare only when an eligible carrier
  stamps `SubjectParseBoundComponents.replayHarnessTemplate`
  (`src/verification/obligation/canonical_verification.nim` line 1289; the scan
  and the call are at `src/cli/axiom_engine.nim` lines 5122 to 5145). It uses
  `buildPreflightDocumentForRun` (`src/cli/version_cli.nim` line 850) and
  `replayIntentLanes` (line 427), both driven by
  `config/runtime/axiom.runtime-contract.json`. A missing or wrong-version
  prerequisite fails closed as invalid input; the ready result is only logged.
- Replay observations survive as `findingEvidence[unit].counterExample` lines
  such as `replay.verdict=`, `replay.subjectGitRef=` and the replay toolchain
  lines (`src/verification/counterexample_replay.nim`).

### 2.6 Extraction policy

- `ExtractionJobRecord` (`axiom.extraction.job.v1`,
  `src/verification/extraction_provenance.nim` lines 75 and 91) records
  `charonPinCommit`, `charonVersion`, `rustcFingerprint`, `extractionContract`,
  `subjectGitRef`, `subjectTreeMerkle`, `moduleSha256` and `llbcDigest`.
  `validateExtractionJobRecord` (line 164) enforces the field shapes.
- The record is appended to the evidence CAS side-ref ledger
  (`appendExtractionJobRecord`, line 353) and re-fetched and re-verified at
  issuance (`fetchExtractionJobRecord` line 378, `verifyExtractionEnvironment`
  line 409; the call sites are `src/verification/rust_rust_pipeline.nim` lines
  1313 to 1322).
- The Rust lane folds `llbcDigest` and `rustToolchainIdentity` into
  `evidenceBundleDigest` (`src/verification/attestation_orchestrator.nim` line
  260; the call is `src/verification/rust_rust_pipeline.nim` line 1279) and then
  into the execution contract digest (line 1291), which reaches `kaaDigest`,
  `evidenceId` and the certificate `identityDigest`.
- `GraphInterpretationPolicy` and `interpretationPolicyDigest`
  (`src/core/types/graph_artifact.nim` lines 33 and 47) record the graph
  interpretation policy.

### 2.7 Outputs and certificate identity

- The certificate v3 body is written by `src/verification/cert_writer.nim`
  (lines 378 to 730). Its thirteen core identity fields are `schemaVersion`,
  `modulePath`, `functionName`, `sourceHash`, `irHash`, `leanProposition`,
  `solverStatus`, `status`, `winningStrategy`, `inputHash`,
  `solverInputDigest`, `solverResultDigest` and `evidenceId`
  (`src/verification/certificate_identity.nim` line 22 and line 265).
- Optional marker-gated extensions participate in the identity only when their
  marker is present: `completenessContract` = `strict-v1`, `reuseContract` =
  `workunit-v1`, `featureScopeContract` = `cargofeatures-v1`,
  `claimBindingContract` = `claim-v1` and `languageIdentityContract` =
  `lang-v1` (`compV3Identity`,
  `src/verification/certificate_identity.nim` line 265).
  `identityDigest` is `v3IdentityFromJson(certJson)` (`src/verification/cert_writer.nim`
  line 674; `src/verification/certificate_identity.nim` line 306).
- The vault key is `certificateVaultKeyForTarget(irHash, modulePath,
  functionName)`, that is SHA-256 over the concatenation of those three fields
  (`src/verification/certificate_identity.nim` line 358). The writer stamps
  `certificateVaultContract = certvault-v1` and `certificateVaultKey`
  (`src/verification/cert_writer.nim` lines 685 and 686), and the vault manifest
  rows carry `modulePath`, `functionName`, optional `carrierName`, `status`,
  `solverMethod`, `lastVerifiedAt`, `irHash` and `vaultKey`
  (`src/verification/vault_manifest.nim` lines 31 to 43 and 64 to 73).
- Claim outputs (`claim-output-v1`) carry `claimId`, `specDigest`,
  `specificationId`, `semanticProfileId`, `policyId`, `obligationId`,
  `evidenceId`, `dependencySnapshotId`, `subjectRepository`, `subjectCommit`,
  `adoptionProvenance` and a `claimCertificate` whose `identityDigest` is
  recomputed as SHA-256 over the spec id, semantic profile id and policy id
  (`src/core/trusted/claim_projection.nim` lines 264 to 323).
- `axiom.run-manifest.v1` (`docs/spec/run_manifest_contract.md` section 1;
  `tools/ci/run_manifest.jq`) joins one target node with `sourceTree`, `binary`,
  `policy`, `certificate`, `toolchain`, `verification` and `report` groups for
  the release end-to-end comparison.

### 2.8 Verdict and result

- `makeRunOutcomeVerdict`
  (`src/verification/obligation/verification_decision_authority.nim` line 351)
  is the single run-verdict constructor; `evaluateRestoredStateRunOutcome`
  (line 563) and `applyRestoredStateSubjectBinding` (line 609) re-decide a
  restored state on the read path.
- `canonicalRunDigest` (`src/verification/accounting/run_accounting.nim` line
  2003) hashes `canonicalSerialize` (line 1977), which covers `runAccounting`,
  `executionEvidence` (`dispatchedPerWave` and `attemptedUnits`) and
  `runOutcome` only.
- `buildCiResultDocument` (`src/verification/report_engine.nim` line 478)
  projects `schemaVersion`, `producer`, `state`, `subject`, `runOutcome`,
  `executionIdentity`, `subjectStatus`, `exit` and the optional `display`,
  `claimOutputs`, `proposals` and `diagnostics` into `axiom.ci-result.v1`.
- The `evidenceAxes` projection
  (`src/verification/accounting/run_accounting.nim` line 1551) is written into
  the persisted state only; see `docs/spec/evidence_axes_contract.md`.

## 3. Normative binding record (target shape)

A future producer emits one JSON object per run with `schemaVersion` equal to
`axiom.run-binding.v1` and the following members. The shape is normative for
that future producer; nothing emits it today.

- `bindingDigest`: SHA-256 over the canonical serialization of the record
  (sorted keys, compact form, no trailing newline).
- `subject`: `repository`, `commit`, `tree`, `gitObjectFormat` (`sha1` or
  `sha256`), `mode`, `claimRelation`, `declared.{repository,commit}` and
  `measured.{repository,commit,tree}`.
- `submission`: `documentSha256`, `agent.{id,version}`, `target`,
  `propositionCount` and `propositions[]`, or null when the run consumed no
  propositions document.
- `specSelections[]`: `unitKey`, `submittedSpecId`, `submittedSpecDigest` and
  `adoptedSpecRef.{specId,specRelPath,specDigest}`.
- `plan`: `universeDigest`, `policyDigest`, `selectionDigest`,
  `changeSetDigest`, `graphDigest`, `planDigest`, `mode` and
  `requiredUnitIds`, or null with a recorded reason when no plan exists.
- `carriers[]`: `unitKey`, `modulePath`, `functionName`, `carrierRole` and the
  adopted spec reference of the carrier.
- `prerequisites`: `runtimeContractDigest`, `intentLanes[]` and
  `components[]` with `id`, `version` and `status`, or null with a recorded
  reason when no replay intent applies.
- `extraction[]`: `extractionJobKey`, `schemaVersion`, `llbcDigest`,
  `rustToolchainIdentity`, `charonPinCommit`, `charonVersion`,
  `subjectGitRef`, `subjectTreeMerkle`, `moduleSha256`, `cargoFeatures` and
  `languageIdentity`.
- `outputs[]`: `unitKey`, `certificateVaultKey`, `identityDigest`,
  `propositionHash`, `obligationId`, `kaaDigest`, `evidenceId`, `claimId` and
  `claimCertificateIdentityDigest`.
- `verdict`: `verdict`, `basis`, `evidenceClass`, `gateVerdict`,
  `planComplete`, `executionComplete` and `verificationComplete`, copied from
  the Verdict Authority outcome.
- `accountingDigest`: the `canonicalRunDigest` of the same run, kept as a
  separate field and never relabelled as the binding digest.
- `result`: `ciResultSchemaVersion` and `stateSchemaVersion` of the documents
  that consume this binding.

Excluded classes are the same classes excluded by
`docs/spec/run_manifest_contract.md` section 3: timestamps, run and process
ids, absolute and temporary paths, cache state, wall-clock telemetry, solver
internals and timeout bookkeeping. None of them may enter the record or the
digest.

## 4. Normative invariants

- R1, frozen before execution. The subject, submission, spec selection, plan,
  carrier, prerequisite and extraction links are captured at prepare, after
  intake and adoption and before the first wave. Later waves may append
  outputs and the verdict; they may never rewrite an earlier link.
- R2, single producer. Exactly one module computes `bindingDigest`. Consumers
  verify the record and its links; they never recompute the digest from mutable
  inputs.
- R3, complete chain. Every link is present or explicitly null with a recorded
  reason. A missing required link fails closed and can never yield a PASS
  outcome.
- R4, separation of digests. `bindingDigest` and `canonicalRunDigest` are
  different digests over different inputs. Neither may be substituted for the
  other, and `subjectBinding` remains the declared-versus-measured record.
- R5, determinism. The same inputs produce a byte-identical record. No
  timestamp, absolute path, run id or cache state may enter it.
- R6, read-path verification. A consumer that reads the run re-verifies the
  binding digest and every link against the persisted state and the
  certificates. A mismatch demotes a recorded PASS to INCONCLUSIVE and never
  upgrades a non-PASS outcome into a verified or passing claim.
- R7, certificate binding. The certificate identity carries the binding digest
  through a marker-gated extension, so a certificate alone proves which run
  binding produced it. Legacy certificates without the marker keep their
  existing identity.
- R8, object format. Subject ids carry `gitObjectFormat` and accept both
  40-hex SHA-1 and 64-hex SHA-256 ids. A record that mixes formats for the same
  subject is rejected fail-closed.

## 5. Extension points (extend, do not replace)

- `PreparedRun` gains a frozen binding snapshot (plan identity, carrier and
  spec selection digests, prerequisite record digest) that `renderPersist`
  writes as a state root `runBinding` member.
- `VerificationPlan` and `ExecutionPlan` are wired into prepare for ordinary
  runs, and the plan identity is persisted. Today `computeVerificationPlan`
  has no production caller and an `ExecutionPlan` is consumed only through the
  explicit `--plan <path>` option (`wavePayload`, `src/cli/axiom_engine.nim`
  lines 3784 to 3803).
- `SelectedSpec` and the `proposals` record already carry the
  submitted-to-adopted digest chain; that chain is copied into the binding
  record and into the certificate identity extension.
- The certificate v3 identity gains an optional marker-gated extension (for
  example `runBindingContract = runbinding-v1`) carrying the binding digest,
  the adopted spec digest, the extraction job key and the measured subject
  commit and tree. `compV3Identity` and the certificate verifier re-check it,
  and legacy certificates keep their identity because the extension is
  marker-gated like `strict-v1`, `workunit-v1` and `claim-v1`.
- `runSubject` and `subjectBinding` gain `gitObjectFormat`, and the capture,
  read-path, claim-binding and extraction checks accept 64-hex ids
  (section 7, G1).
- `axiom.run-manifest.v1` is extended only through
  `docs/spec/run_manifest_contract.md` and its producer
  `tools/ci/run_manifest.jq`, or a new `axiom.run-manifest.v2` schema id is
  defined. The CI result gains at most an optional additive binding summary
  under `docs/spec/ci_result_contract.md` section 3.6 rule 2, and it never
  becomes a verdict input.

## 6. Non-conflation with canonicalRunDigest and subjectBinding

`canonicalRunDigest` answers the question "did the accounting result change".
It covers `runAccounting`, `executionEvidence` (`dispatchedPerWave` and
`attemptedUnits`) and `runOutcome` (`canonicalSerialize`,
`src/verification/accounting/run_accounting.nim` line 1977), and the
`state.canonicalRunDigest` row of `docs/spec/ci_result_contract.md` section 3.4
states that it excludes subject, proposals and identity by construction. It
therefore cannot answer
"which subject, which submitted spec, which adopted overlay, which extraction
policy and which certificate produced this verdict".

`subjectBinding` answers the narrower question "which declared claim was
measured against which checkout". It carries `mode`, `enforcement`,
`claimsBoundToMeasurement`, `claimRelation`, `declared` and `measured`
(`src/cli/proposition_intake.nim` line 2735) and says nothing about specs,
plans, extraction or certificates.

The canonical run binding answers the full chain question. It references both
of the records above as links, and it adds the links they do not carry. A
consumer must never treat a matching `canonicalRunDigest` or a matching
`subjectBinding` as proof of a matching run binding.

## 7. Concrete gaps against the code (contract-only)

Each gap below was measured on main `64fb9305043f89a3ada32c216b493b20eec3c592`.
None of them is implemented by this contract document.

- **G1, the git object format is hardcoded to 40-hex SHA-1.** `captureRunSubject`
  and `captureHeadTreeOid` reject any id that is not 40 hex characters
  (`src/verification/accounting/execution_context.nim` lines 124, 152 and 154),
  and the execution-bound claim comparison requires 40-hex ids as well (line
  265). The read path requires a 40-hex commit and tree (`parseRunSubjectFields`,
  `src/verification/report_engine.nim` line 83). `claimBindingProblem` requires
  a 40-hex witness `replay.subjectGitRef`
  (`src/verification/certificate_identity.nim` line 176), and
  `validateExtractionJobRecord` requires 40-hex `charonPinCommit`,
  `subjectGitRef` and `subjectTreeMerkle`
  (`src/verification/extraction_provenance.nim` line 164). The CI result schema
  patterns for `subject.commit`, `subject.tree`, the measured binding ids and
  `runSubject` are all `^[0-9a-f]{40}$`, while
  `docs/spec/subject_binding_contract.md` line 96 already declares 40-hex SHA-1
  or 64-hex SHA-256 for the declared commit. No record carries a
  `gitObjectFormat` field. Needed: add `gitObjectFormat` to `runSubject`,
  `subjectBinding` and the binding record, accept 64-hex ids in the capture,
  read-path and certificate checks, widen the schema patterns additively, and
  treat this as the Action A#20 Core follow-up.
- **G2, no single frozen run-binding record exists.** The identity facts are
  spread across the state root members `proposals`, `subjectBinding`,
  `runSubject`, `findingEvidence`, `unitEvidenceRefs`, `runAccounting`,
  `runOutcome`, `display` and `evidenceAxes` (`renderPersist`,
  `src/cli/axiom_engine.nim` lines 889 to 942), across certificate bodies in the
  vault (`src/verification/cert_writer.nim`), across the extraction ledger
  side-ref (`appendExtractionJobRecord`,
  `src/verification/extraction_provenance.nim` line 353) and across the CI-only
  run manifest join (`tools/ci/run_manifest.jq`). No producer emits an
  `axiom.run-binding.v1` document and no consumer verifies the chain end to end.
  Needed: one producer that freezes the record at prepare and one read-path
  verifier (invariants R1, R2 and R6).
- **G3, `canonicalRunDigest` cannot serve as the run binding digest.**
  `canonicalSerialize` (`src/verification/accounting/run_accounting.nim` line
  1977) serializes only `runAccounting`, `executionEvidence` (`dispatchedPerWave`
  and `attemptedUnits`) and `runOutcome`, and `canonicalRunDigest` (line 2003)
  hashes that serialization. The execution identity is deliberately excluded,
  and `proposals`, `specSelections`, `runSubject`, `subjectBinding`, `display`,
  `findingEvidence`, `unitEvidenceRefs`, `claimOutputs`, `evidenceAxes`,
  certificate identity and extraction records are all outside the digest.
  Needed: keep `canonicalRunDigest` as the accounting result digest and define a
  separate `bindingDigest` (section 3); never relabel one as the other.
- **G4, `VerificationPlan` is not wired into the prove path.** `VerificationPlan`
  is defined in `src/core/types/verification_plan.nim` line 27 and computed by
  `computeVerificationPlan` in
  `src/verification/selection/verification_plan.nim` line 123, but no production
  caller exists outside that module; the only callers are
  `tests/unit/requirement_decision_test.nim`. `PreparedRun` carries no plan
  field and the persisted state carries no plan digest. Needed: wire plan
  computation into prepare and persist the plan identity in the binding record.
- **G5, `ExecutionPlan` exists only for explicit `--plan` runs.** `ExecutionPlan`
  and `PlanIdentity` are defined in `src/core/types/execution_plan.nim` lines 27
  to 45 and produced by `makeExecutionPlan`
  (`src/verification/selection/selection_digests.nim` line 127), which
  `computeSelection` (`src/verification/selection/selection_engine.nim` line
  203) calls at line 267, but `computeSelection` has no production caller. The
  prove path consumes an `ExecutionPlan` only when `--plan <path>` is supplied
  (`wavePayload`, `src/cli/axiom_engine.nim` lines 3784 to 3803, which verifies
  the plan digest),
  and `docs/spec/execution_accounting_contract.md` section 13 records that the
  normal `ax prove` path has no `ExecutionPlan`. `universeDigestRef` is only a
  trajectory log field (`src/cli/axiom_engine.nim` line 4416), not a state field.
  Needed: either produce and persist an `ExecutionPlan` for ordinary runs or
  record an explicit null plan link with its reason in the binding record.
- **G6, the adopted spec digest is not bound into certificate identity.**
  `SelectedSpec` (`src/cli/proposition_intake.nim` line 143) and
  `proposalsMetaJson` (line 2762) persist `submittedSpecId`,
  `submittedSpecDigest` and `adoptedSpecRef.{specId,specRelPath,specDigest}`
  under `proposals.specSelections`, while display units carry only
  `adoptedSpecRef.{specId,specRelPath}` without the digest
  (`src/cli/verdict_display.nim` line 573). The certificate v3 identity
  (`V3IdentityState`, `src/verification/certificate_identity.nim` line 22;
  `compV3Identity` line 265) has no adopted overlay digest field, and
  `specificationId` participates only under `claimBindingContract = claim-v1`
  from the verified claim, not from the lane `SelectedSpec`. The overlay digest
  is re-checked only in the capsule export path against
  `proposals.specSelections` (`src/cli/cert_cli.nim` lines 839 to 865). Needed:
  carry the adopted spec digest into the binding record and into a marker-gated
  certificate identity extension that the certificate verifier re-checks.
- **G7, the extraction policy is not verifiable from the certificate alone.**
  `ExtractionJobRecord` (`axiom.extraction.job.v1`,
  `src/verification/extraction_provenance.nim` lines 75 and 91) records the
  Charon pin, the measured Rust toolchain fingerprint, the extraction contract,
  the subject git ref and tree, the module digest and the LLBC digest. It is
  appended to the evidence CAS side-ref ledger (line 353) and re-fetched and
  re-verified at issuance (`src/verification/rust_rust_pipeline.nim` lines 1313
  to 1322). The Rust lane folds `llbcDigest` and `rustToolchainIdentity` into
  `evidenceBundleDigest` (`src/verification/attestation_orchestrator.nim` line
  260; call at `src/verification/rust_rust_pipeline.nim` line 1279) and then
  into the execution contract digest (line 1291), which reaches `kaaDigest`,
  `evidenceId` and the certificate `identityDigest`. The certificate body and
  `v3IdentityFromJson` (`src/verification/certificate_identity.nim` line 306)
  carry no `extractionJobKey`, `llbcDigest`, Charon pin or subject tree field,
  and neither the persisted state nor the run manifest carries the extraction
  record. Needed: bind the extraction job key and policy digests into the
  binding record and into a marker-gated certificate extension so a verifier can
  re-check the extraction link without reading the ledger.
- **G8, runtime prerequisite and replay intent are not persisted.** The runtime
  preflight runs during prepare only when an eligible carrier stamps
  `SubjectParseBoundComponents.replayHarnessTemplate`
  (`src/verification/obligation/canonical_verification.nim` line 1289; the scan
  and call are `src/cli/axiom_engine.nim` lines 5122 to 5145) through
  `buildPreflightDocumentForRun` (`src/cli/version_cli.nim` line 850) and
  `replayIntentLanes` (line 427), driven by
  `config/runtime/axiom.runtime-contract.json`. The ready result is only logged
  and is written neither to the state nor to the proposals metadata nor to any
  certificate. Replay observations survive only as `findingEvidence`
  `counterExample` lines (`src/verification/counterexample_replay.nim`). Needed:
  persist the preflight document digest, the intent lanes and the component
  versions in the binding record and bind them to the replay evidence.
- **G9, the `PreparedRun` snapshot is not persisted as a frozen document.**
  `PreparedRun` (`src/cli/axiom_engine.nim` line 4207) holds the frontier, the
  pre-eligibility frontier, the census, the subject registry, the registry
  payloads, `adoptedSpecRefs` (line 4233), `specSelections` (line 4240), the
  proposition intake, the declared required set, the excluded units, the work
  unit identities and the reuse context. `buildPreRunContext` (line 4193)
  persists only `diagnostics`, `verificationQueue`, `structuralBottlenecks`,
  `repairPriorityDependencies`, `eligibility`, `census`, `summary` and
  `declaredRequired`, and `renderPersist` attaches only `display`,
  `findingEvidence`, `freshness`, `unitEvidenceRefs`, `runSubject`,
  `claimOutputs`, `subjectBinding`, `proposals` and `evidenceAxes` on top of the
  canonical report projection. The full carrier and registry pin set is
  therefore not reproducible from the state alone. Needed: freeze the
  carrier and pin snapshot, or its digest, into the binding record at prepare.
- **G10, passing certificates do not bind the measured subject commit.**
  `src/verification/cert_writer.nim` sets `claimId`, `specificationId`,
  `policyId`, `claimBindingContract` and `subjectCommit` only inside the
  verified-claim branch (lines 436 to 442), and `subjectCommit` is taken from
  `claimWitnessSubjectCommit(counterExample)`, which reads the
  `replay.subjectGitRef` line of a counterexample witness
  (`src/verification/certificate_identity.nim` line 109). A passing run has no
  counterexample, so `subjectCommit` is empty; `claimBindingProblem` accepts an
  empty `subjectCommit` when no `counterExample` is present
  (`src/verification/certificate_identity.nim` lines 163 to 168) and requires a
  40-hex match only when a witness exists (line 176). The measured subject commit
  therefore lives only in `runSubject`, `subjectBinding` and execution logs, not
  in the certificate identity. Needed: bind the measured `runSubject` commit and
  tree into the certificate identity through a marker-gated extension and record
  the same pair in the binding record.
- **G11, claim outputs accept subject commits without an object-format check.**
  The claim common validation requires only a non-empty `subjectRepository` and
  `subjectCommit` (`src/core/trusted/claim_projection.nim` line 383) and builds
  `claimCertificate.subjectId` from `repository@commit#id` (line 275), while the
  certificate claim-binding check requires a 40-hex witness commit
  (`src/verification/certificate_identity.nim` line 176) and the extraction
  record requires 40-hex subject ids
  (`src/verification/extraction_provenance.nim` line 164). The same logical
  subject can therefore be spelled with different lengths in different records.
  Needed: validate subject commits against the recorded `gitObjectFormat`
  everywhere and reject mismatches fail-closed.
- **G12, the CI result and the run manifest do not expose the binding chain.**
  `buildCiResultDocument` (`src/verification/report_engine.nim` line 478)
  projects `schemaVersion`, `producer`, `state`, `subject`, `runOutcome`,
  `executionIdentity`, `subjectStatus`, `exit` and the optional `display`,
  `claimOutputs`, `proposals` and `diagnostics`; it never copies `runAccounting`,
  `evidenceAxes`, certificate identity, plan identity or extraction records, and
  `docs/spec/ci_result_contract.md` section 3.4 lists no binding digest.
  `axiom.run-manifest.v1` (`docs/spec/run_manifest_contract.md` section 1;
  `tools/ci/run_manifest.jq`) joins one target node with `sourceTree`, `binary`,
  `policy`, `certificate`, `toolchain`, `verification` and `report` groups, but
  it has no proposals document digest, no `specSelections`, no plan digest, no
  extraction job key and no `gitObjectFormat`, and it is produced only by the
  release end-to-end target for a single node. Needed: add an optional additive
  binding summary to the CI result under
  `docs/spec/ci_result_contract.md` section 3.6 rule 2, and extend the run
  manifest through its own contract or a new schema id.

## 8. Follow-up slices

Each slice below is a separate pull request with its own contract amendment and
its own verification evidence. None of them is part of this document landing.

- S1, object format: add `gitObjectFormat` and 64-hex SHA-256 subject support
  across `runSubject`, `subjectBinding`, the capture and read-path checks, the
  claim-binding check, the extraction record and the CI result schema (G1, G11).
- S2, frozen binding record: emit `axiom.run-binding.v1` at prepare, persist it
  as a state root member and verify it on the read path (G2, G9; invariants R1,
  R2, R5 and R6).
- S3, plan wiring: compute and persist the `VerificationPlan` and
  `ExecutionPlan` identity for ordinary runs, or record an explicit null plan
  link with its reason (G4, G5).
- S4, certificate binding: add the marker-gated run binding extension to the
  certificate v3 identity, carrying the binding digest, the adopted spec digest,
  the extraction job key and the measured subject commit and tree, and re-check
  it in the certificate verifier (G6, G7, G10; invariant R7).
- S5, consumer surfaces: extend `axiom.run-manifest.v1` through its own contract
  or define `axiom.run-manifest.v2`, and add an optional additive binding
  summary to `axiom.ci-result.v1` under
  `docs/spec/ci_result_contract.md` section 3.6 rule 2 (G12).
- S6, projection parity: decide whether the pre-run skeleton persist and the
  Kani lane persist should also carry `evidenceAxes`, and record the decision in
  `docs/spec/evidence_axes_contract.md` section 1.
