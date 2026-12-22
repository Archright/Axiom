import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## Judgment CAS — content-addressed REUSE of the s1a golden judgment.
##
## RETIRED LANDING PATH (historical): the content-addressed REUSE below was
## the admission landing path; no live workflow exports/consults the ledger
## for landing now. The module is RETAINED for the M-tree identity and the
## validator/unit tests. Its live entry points are LOCAL wrappers only
## (localGitLedgerTransport — no remote/GitHub ledger runtime). The P7b/P7c
## mint references below are historical notes about the retired mint path.
##
## Terminal outcome: the computation of an identical verification is reused,
## the reuse itself is verifiable, and if anything differs by even a little,
## the original verification must run again.
##
## The s1a golden test (tests/unit/test_s1a_lean_golden.nim) is a genuine
## Lean-kernel judgment (17 kernel ACCEPTs through canonicalLeanKernelCheck +
## 14 canonical-chain probes). When its full execution closure is unchanged,
## a prior run's judgment is a durable FACT — the landing Evidence CAS pattern
## (verification/evidence_cas.nim) applied to the JUDGMENT surface:
##
##   EvidenceKey = H(JudgmentClosure) — the closure carries every input that
##   shapes the verdict and nothing run-scoped. The 9-component set is the
##   NORMATIVE contract (docs/spec/test_judgment_cas_contract.md §4); this
##   serialization keeps all nine, in fixed order:
##     ①+② test source + its transitive import closure as ONE member
##        (v5: derived from the TESTED TREE's git objects — the multi-hop,
##        AST-walked closure of verification/tested_tree_closure.nim; the
##        v4 member was a workdir-relative ONE-HOP measure whose
##        package-style imports never resolved)  ③ the three golden fixture
##        files (v5: the fixture blobs of the same tree)  ④ the measured
##        toolchain bundle (computeBundleDigest)  ⑤ the SEMANTIC SET digest —
##        S = TreeUniverse(R) − N over the tested tree R, derived by the
##        SINGLE derivation authority (verification/semantic_set_derivation.nim):
##        sha256 over the sorted `git ls-tree -r -z <R>` NUL-record stream of
##        the semantic members. The tree OID itself is the OUT-OF-KEY probe
##        anchor (b-probe-tree 4 propositions: caller-object-store
##        resolvable / key-non-participating / decision-file provenance
##        match / unverifiable → never REUSED → EXECUTED fallback)  ⑥ the
##        raw env snapshot the receipts digest (PATH, TMPDIR, AXIOM_LEAN_CMD,
##        AXIOM_IRCHECK_CMD, AXIOM_STATE_DIR, cwd)  ⑦ the build recipe (Makefile
##        · config.nims · tests/config.nims · config/effects.nims · nimble.lock)
##        ⑧ the compiler/semantic pins (NimVersion — the contract's standalone
##        member · SemanticProfileV1Hash · Z3 pin)  ⑨ the execution-config
##        digest (executionContractDigest over the canonical run contract).
##   Narrowing-only members BEYOND the nine (they can only turn a REUSED into
##   an EXECUTED, never the reverse): the four CompletenessEvidence keys
##   (re-derived from the SHARED golden fixture constructors —
##   verification/obligation/golden_fixture_ir.nim — never self-reported) and
##   VERIFICATION_SCHEMA_VERSION. No tree OID exists anywhere in the wire
##   (v1.0.4 p2 — the type is the contract): the verifier's execution identity
##   is bound by ④+⑧, its source/policy/spec inputs by ⑤ S, and the tested
##   tree's OID is the out-of-key probe anchor (§4.1). ciGeneration is a
##   member of NOTHING (§15.4).
##
##   Record = the EvidenceCasRecord envelope (evidence_ledger.nim) whose
##   payload is the canonical judgment projection: verdict field + the
##   minimal judgment evidence set — kernel ACCEPT facts ×17 (per-theorem
##   identities normalizeMaxWorkers_post / mulDivRoundtrip_post /
##   identityPostcondition / subPostcondition) + the 6-fold identity
##   (inputHash/irHash/obligationHash/leanSourceHash/kaaIdentity/
##   artifactIdentity) + the CLE identity members (cleKaaDigest/
##   cleCanonicalKaaJson/cleToolchainFingerprint) + the execution epoch.
##   The CLE's `evidenceId` is EXCLUDED: it is H(boundId|…) where the §2.1a
##   bound obligation identity transitively binds `subjectGitRef` — the
##   checkout's HEAD COMMIT hash — so two runs of the SAME closure (same
##   tested tree, different commit: branch head vs merge-queue merge commit)
##   derive different evidenceIds and hence different payload bytes for the
##   same key, tripping the ledger's same-key/different-payload guard
##   (evidence_ledger.appendEvidence, R2 mechanism defect). The contract
##   fixes the rule (test_judgment_cas_contract.md §4 v1.0.2 ③: run HEAD is
##   provenance, never identity); the payload now enforces it structurally —
##   every remaining member is a pure function of the closure, and the
##   validator rejects any field outside the canonical set so a run-scope
##   member can never re-enter the bytes. Provenance (observedAt, kernel
##   stdout, run ids) is EXCLUDED — a record is a fact, not a run.
##
##   Integrity chain (no signatures): payloadSha256 re-derived on EVERY read
##   + FF-only exactly-once ledger append (the mint publish job is the only
##   contents:write) + witness binding (the record's judgment projection must
##   byte-equal the witness's fresh projection — verdict field included).
##
##   REUSED basis (execution_accounting_contract §15.3 five-conditions shape):
##   closure re-derivation match (the key re-derived from the CURRENT
##   workspace equals the record key) + executionEpoch match (§15.3(e)) +
##   per-read re-hash (fetchEvidenceRecord) + witness binding pass. Anything
##   else — including a timeout FAIL — is never REUSED: the original s1a
##   execution runs. Records are only stored for ALL-ACCEPT runs.
##
## Fail-closed everywhere: a missing/unreadable/unverifiable input is an
## error, never an empty digest or a guessed reuse. Env unset/zero = the
## unarmed legacy state: no reads, no files, no log lines, byte-identical
## behavior.

import std/[algorithm, json, os, strutils]
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/deterministic_cas_key
import core/results
import core/trusted/semantic_profile
import verification/attestation_orchestrator
import verification/canonical_json
import verification/accounting/execution_context
import verification/evidence_cas
import verification/evidence_ledger
import verification/ledger_side_ref
import verification/obligation/golden_fixture_ir
import verification/obligation/identity
import verification/obligation/lean_kernel_boundary
import verification/semantic_set_derivation
import verification/tested_tree_closure
import verification/verification_subject
export semantic_set_derivation.JudgmentKeyScheme, semantic_set_derivation.JudgmentPayloadSchema, semantic_set_derivation.JudgmentVerdictAcceptAll
export semantic_set_derivation.JudgmentEnabledEnv, semantic_set_derivation.JudgmentRecordPathEnv, semantic_set_derivation.JudgmentDecisionPathEnv
export semantic_set_derivation.JudgmentTestedTreeOidEnv, semantic_set_derivation.JudgmentForceExecutionEnv, semantic_set_derivation.JudgmentMergeGroupEvent
export semantic_set_derivation.S1aTestSourcePath, semantic_set_derivation.GoldenFixturePaths, semantic_set_derivation.JudgmentRecipePaths
export semantic_set_derivation.CanonicalKernelAcceptCount, semantic_set_derivation.CanonicalProbeCount, semantic_set_derivation.CanonicalTheoremIdentities
export semantic_set_derivation.CanonicalAcceptsByTheorem, semantic_set_derivation.ProofIntegrityTestSourcePath, semantic_set_derivation.D2GoldenTestSourcePath
export semantic_set_derivation.D2PersistTestSourcePath, semantic_set_derivation.ProofIntegrityFixturePaths, semantic_set_derivation.D2GoldenFixturePaths
export semantic_set_derivation.D2PersistFixturePaths, semantic_set_derivation.ProofIntegrityPayloadSchema, semantic_set_derivation.D2GoldenPayloadSchema
export semantic_set_derivation.D2PersistPayloadSchema, semantic_set_derivation.JudgmentVerdictPredicatePassAll, semantic_set_derivation.JudgmentVerdictPersistLoopVerified
export semantic_set_derivation.ProofIntegrityCheckpointCount, semantic_set_derivation.D2GoldenKernelRunCount, semantic_set_derivation.D2PersistKernelRunCount
export semantic_set_derivation.D2GoldenTheoremIdentity, semantic_set_derivation.CanonicalProofIntegrityCheckpoints, semantic_set_derivation.CanonicalProofIntegrityVerdicts
export semantic_set_derivation.CanonicalD2PersistLoopCheckpoints, semantic_set_derivation.JudgmentSubject, semantic_set_derivation.subjectName
export semantic_set_derivation.parseJudgmentSubject, semantic_set_derivation.allJudgmentSubjects, semantic_set_derivation.allJudgmentSubjectsJson
export semantic_set_derivation.subjectTestSourcePath, semantic_set_derivation.subjectPayloadSchema, semantic_set_derivation.subjectDecisionPathEnv
export semantic_set_derivation.subjectRecordPathEnv, semantic_set_derivation.subjectEvidencePathEnv, semantic_set_derivation.JudgmentClosure
export semantic_set_derivation.JudgmentClosureComponentNames, semantic_set_derivation.JudgmentClosureDiagnostics, semantic_set_derivation.JudgmentClosureComponent
export semantic_set_derivation.closureWire, semantic_set_derivation.deriveJudgmentKey, semantic_set_derivation.validateJudgmentClosure
export semantic_set_derivation.envSnapshotParts, semantic_set_derivation.envSnapshotDigest, semantic_set_derivation.JudgmentAcceptFacts
export semantic_set_derivation.aggregateAcceptFacts, semantic_set_derivation.JudgmentFoldIdentity, semantic_set_derivation.JudgmentCleIdentity
export semantic_set_derivation.JudgmentMeasuredEvidence, semantic_set_derivation.judgmentEvidenceWire, semantic_set_derivation.validateS1aJudgmentPayloadNode
export semantic_set_derivation.validateProofIntegrityPayloadNode, semantic_set_derivation.validateD2GoldenPayloadNode, semantic_set_derivation.validateD2PersistPayloadNode
export semantic_set_derivation.validateJudgmentPayloadNode
export execution_context.collectChainedDigest, execution_context.judgmentRecordingPathsExist, execution_context.subjectFixturePaths
export execution_context.deriveSubjectTreeClosure, execution_context.collectTestSourceClosure, execution_context.collectGoldenFixturesDigest
export execution_context.subjectCompletenessKeys, execution_context.subjectSourceClosure, execution_context.subjectFixturesDigest
export execution_context.collectRecipeDigest, execution_context.compilerPinsDigest, execution_context.collectToolchainBundleDigest
export execution_context.judgmentWitnessPaths, execution_context.JudgmentClosureBundle, execution_context.collectJudgmentClosureBundle
export execution_context.collectJudgmentClosure, execution_context.collectJudgmentClosureFor

when fileExists("src/generated/build_env.nim"):
  import generated/build_env
else:
  const BuildEnvZ3Version = ""

axiomIoBoundary()

# ---------------------------------------------------------------------------
# Test-boundary emission — the flush the s1a golden test performs
# ---------------------------------------------------------------------------

proc writeJudgmentEvidenceFile*(e: JudgmentMeasuredEvidence): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Flush the measured judgment evidence to the env-armed path (the s1a
  ## golden test calls this once, after its suites). Fail-closed: unarmed →
  ## err (the caller skips), non-canonical counts → err (the golden contract
  ## canary), unwritable path → err. The file bytes are the canonical
  ## projection wire (schema + verdict + minimal set + execution epoch), so
  ## record build re-uses them verbatim.
  let path = getEnv("AXIOM_JUDGMENT_CAS_EVIDENCE_PATH", "")
  if path.len == 0:
    return err("judgment_cas: evidence path not armed (caller must check judgmentRecordingArmed())")
  if e.kernelAcceptCount != CanonicalKernelAcceptCount or e.probeCount != CanonicalProbeCount:
    return err("judgment_cas: measured counts (" & $e.kernelAcceptCount & "/" & $e.probeCount &
      ") are not the canonical judgment set (" & $CanonicalKernelAcceptCount & "/" &
      $CanonicalProbeCount & ") — the golden judgment contract requires revision in the same change (fail-closed)")
  if e.facts.unknownTheorems.len > 0:
    return err("judgment_cas: observed kernel ACCEPTs outside the canonical theorem set (fail-closed)")
  let epoch = captureReuseVerificationContext().currentEpoch
  let wire = judgmentEvidenceWire(e, goldenCompletenessKeys(), epoch)
  try:
    writeFile(path, wire)
  except CatchableError as exc:
    return err("judgment_cas: evidence write failed (fail-closed): " & path & ": " & exc.msg)
  ok(wire)

proc parseJudgmentEvidenceFile*(path: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Read + validate the test's evidence file, returning the canonical
  ## payload bytes. Absent/unparsable/contract-violating → err (fail-closed:
  ## an EXECUTED basis without a measurable judgment never produces a
  ## record).
  if not fileExists(path):
    return err("judgment_cas: judgment evidence file not found (fail-closed): " & path)
  let text =
    try: readFile(path)
    except CatchableError as exc:
      return err("judgment_cas: judgment evidence file unreadable (fail-closed): " & exc.msg)
  if text.len == 0:
    return err("judgment_cas: judgment evidence file is empty (fail-closed)")
  var node: JsonNode
  try:
    node = parseJson(text)
  except CatchableError as exc:
    return err("judgment_cas: judgment evidence file is not valid JSON: " & exc.msg)
  let measured = validateJudgmentPayloadNode(node)
  if measured.isErr:
    return err(measured.error)
  ok(canonicalJsonString(node))

# ---------------------------------------------------------------------------
# Extension subjects — the per-test judgment evidence (flush + wire)
# ---------------------------------------------------------------------------

type
  ProofIntegrityJudgmentEvidence* = object
    ## The observed predicate verdicts, aligned with
    ## CanonicalProofIntegrityCheckpoints (the flush validates the set).
    checkpointVerdicts*: array[ProofIntegrityCheckpointCount, string]

  D2GoldenJudgmentEvidence* = object
    ## The judged canonical execution's receipt identity 4 + 5-fold C1 chain
    ## (all run-invariant; receiptObservedAt provenance is excluded).
    receiptExecutableDigest*: string
    receiptInputIdentity*: string
    receiptArtifactIdentity*: string
    receiptToolchainFingerprint*: string
    chainArtifact*: string
    chainExecution*: string
    chainKaa*: string
    chainDecision*: string
    chainResult*: string

  D2PersistJudgmentEvidence* = object
    ## The persistence-loop judgment: the persisted cert's irHash + the
    ## writer→reader checkpoint results, aligned with
    ## CanonicalD2PersistLoopCheckpoints.
    irHash*: string
    loopCheckpoints*: array[CanonicalD2PersistLoopCheckpoints.len, bool]

func proofIntegrityEvidenceWire*(e: ProofIntegrityJudgmentEvidence;
    executionEpoch: string): string {.raises: [].} =
  ## The canonical proof-integrity projection (schema + verdict + the
  ## canonical checkpoint verdict set + execution epoch). Provenance excluded.
  var checkpointNode = newJObject()
  for i, name in CanonicalProofIntegrityCheckpoints:
    checkpointNode[name] = %e.checkpointVerdicts[i]
  canonicalJsonString(%*{
    "schemaVersion": ProofIntegrityPayloadSchema,
    "verdict": JudgmentVerdictPredicatePassAll,
    "kernelRunCount": 0,
    "checkpointCount": ProofIntegrityCheckpointCount,
    "checkpointVerdicts": checkpointNode,
    "executionEpoch": executionEpoch})

func d2GoldenEvidenceWire*(e: D2GoldenJudgmentEvidence;
    kernelRunCount: int; executionEpoch: string): string {.raises: [].} =
  ## The canonical d2_golden projection.
  canonicalJsonString(%*{
    "schemaVersion": D2GoldenPayloadSchema,
    "verdict": JudgmentVerdictAcceptAll,
    "kernelRunCount": kernelRunCount,
    "theoremIdentity": D2GoldenTheoremIdentity,
    "receipt": {
      "executableDigest": e.receiptExecutableDigest,
      "inputIdentity": e.receiptInputIdentity,
      "artifactIdentity": e.receiptArtifactIdentity,
      "toolchainFingerprint": e.receiptToolchainFingerprint},
    "identityChain": {
      "artifact": e.chainArtifact,
      "execution": e.chainExecution,
      "kaa": e.chainKaa,
      "decision": e.chainDecision,
      "result": e.chainResult},
    "executionEpoch": executionEpoch})

func d2PersistEvidenceWire*(e: D2PersistJudgmentEvidence;
    kernelRunCount: int; executionEpoch: string): string {.raises: [].} =
  ## The canonical d2_persist projection.
  var loopNode = newJObject()
  for i, name in CanonicalD2PersistLoopCheckpoints:
    loopNode[name] = %e.loopCheckpoints[i]
  canonicalJsonString(%*{
    "schemaVersion": D2PersistPayloadSchema,
    "verdict": JudgmentVerdictPersistLoopVerified,
    "kernelRunCount": kernelRunCount,
    "theoremIdentity": D2GoldenTheoremIdentity,
    "irHash": e.irHash,
    "loopCheckpoints": loopNode,
    "executionEpoch": executionEpoch})

proc writeSubjectEvidenceFile*(schemaVersion: string; wire: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Shared flush I/O: resolve the subject's armed evidence path, write the
  ## canonical wire. Fail-closed: unarmed → err (the caller skips), unwritable
  ## → err. The attest stage re-parses these bytes verbatim into the record.
  var path = ""
  for s in allJudgmentSubjects():
    if subjectPayloadSchema(s) == schemaVersion:
      path = getEnv(subjectEvidencePathEnv(s), "")
      break
  if path.len == 0:
    return err("judgment_cas: evidence path not armed for schema '" & schemaVersion &
      "' (caller must check the subject's armed state)")
  try:
    writeFile(path, wire)
  except CatchableError as exc:
    return err("judgment_cas: evidence write failed (fail-closed): " & path & ": " & exc.msg)
  ok(wire)

proc writeProofIntegrityJudgmentEvidenceFile*(e: ProofIntegrityJudgmentEvidence): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Flush the measured proof-integrity judgment evidence. Fail-closed: a
  ## checkpoint observation deviating from the canonical predicate verdict is
  ## a FAILED test — the golden-contract canary refuses to stage it.
  for i, name in CanonicalProofIntegrityCheckpoints:
    if e.checkpointVerdicts[i] != CanonicalProofIntegrityVerdicts[i]:
      return err("judgment_cas: measured checkpoint '" & name & "'='" &
        e.checkpointVerdicts[i] & "' deviates from the canonical predicate verdict '" &
        CanonicalProofIntegrityVerdicts[i] & "' — a deviating predicate observation is " &
        "never a reusable judgment (fail-closed)")
  let epoch = captureReuseVerificationContext().currentEpoch
  let wire = proofIntegrityEvidenceWire(e, epoch)
  writeSubjectEvidenceFile(ProofIntegrityPayloadSchema, wire)

proc writeD2GoldenJudgmentEvidenceFile*(e: D2GoldenJudgmentEvidence;
    observedKernelRunCount: int): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Flush the measured d2_golden judgment evidence. Fail-closed canary: a
  ## run whose kernel-execution count is not the canonical 14 produces no
  ## record (the golden judgment contract requires revision in the same change).
  if observedKernelRunCount != D2GoldenKernelRunCount:
    return err("judgment_cas: measured kernelRunCount (" & $observedKernelRunCount &
      ") is not the canonical d2_golden set (" & $D2GoldenKernelRunCount & ") — the golden " &
      "judgment contract requires revision in the same change (fail-closed)")
  for f in [e.receiptExecutableDigest, e.receiptInputIdentity,
            e.receiptArtifactIdentity, e.receiptToolchainFingerprint,
            e.chainArtifact, e.chainExecution, e.chainKaa,
            e.chainDecision, e.chainResult]:
    if not isHexOfLen(f, 64):
      return err("judgment_cas: measured d2_golden identity field is not 64 hex (fail-closed)")
  let epoch = captureReuseVerificationContext().currentEpoch
  let wire = d2GoldenEvidenceWire(e, observedKernelRunCount, epoch)
  writeSubjectEvidenceFile(D2GoldenPayloadSchema, wire)

proc writeD2PersistJudgmentEvidenceFile*(e: D2PersistJudgmentEvidence;
    observedKernelRunCount: int): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Flush the measured d2_persist judgment evidence. Fail-closed canary: a
  ## loop checkpoint that did not pass (or a non-canonical kernel count)
  ## stages no record.
  if observedKernelRunCount != D2PersistKernelRunCount:
    return err("judgment_cas: measured kernelRunCount (" & $observedKernelRunCount &
      ") is not the canonical d2_persist set (" & $D2PersistKernelRunCount & ") — the loop " &
      "judgment contract requires revision in the same change (fail-closed)")
  if not isHexOfLen(e.irHash, 64):
    return err("judgment_cas: measured d2_persist irHash is not 64 hex (fail-closed)")
  for i, name in CanonicalD2PersistLoopCheckpoints:
    if not e.loopCheckpoints[i]:
      return err("judgment_cas: measured loop checkpoint '" & name &
        "' did not pass — an unverified loop checkpoint is never a reusable judgment (fail-closed)")
  let epoch = captureReuseVerificationContext().currentEpoch
  let wire = d2PersistEvidenceWire(e, observedKernelRunCount, epoch)
  writeSubjectEvidenceFile(D2PersistPayloadSchema, wire)

# ---------------------------------------------------------------------------
# Plan — the reuse decision (read-only ledger consult)
# ---------------------------------------------------------------------------

type
  JudgmentPlanMode* = enum
    jOff       ## env unset/"0" — unarmed legacy state, zero behavior change
    jReused    ## ledger record fully re-verified — the sanctioned skip
    jExecuted  ## no verifiable record — the original s1a execution must run

  JudgmentPlan* = object
    mode*: JudgmentPlanMode
    reason*: string            ## the honest why (populated on every mode)
    evidenceKey*: string       ## 64-hex key (empty on jOff)
    recordPath*: string        ## where the attest stage emits the record file
    repo*: string              ## ledger repo (resolved)
    refName*: string           ## ledger side ref
    subject*: string = ""      ## the plan's subject name ("" = the s1a legacy wire)
    probeTreeOid*: string = "" ## the b-probe-tree anchor this plan derived from
                               ## (out-of-key; decision-file provenance — p3.
                               ## Empty on jOff and on pre-validation fallbacks)
    landingVenue*: string = "" ## JudgmentMergeGroupEvent when this run IS the
                               ## landing venue (marker only — never a consult
                               ## block; decision-file provenance, out-of-key.
                               ## Empty on every non-landing venue)
    rootEvidenceKey*: string = ""    ## jReused: the root ledger record's key
                                     ## (provenance marker — the root is always
                                     ## a same-generation pipeline-minted
                                     ## EXECUTED run; redecision §1.3)
    rootPayloadSha256*: string = ""  ## jReused: the root record envelope's
                                     ## payloadSha256
    rootExecutionEpoch*: string = "" ## jReused: the root EXECUTED run's
                                     ## executionEpoch (== this run's epoch —
                                     ## §5-b is verified before jReused)
    closureNotes*: seq[string] = @[] ## the closure's dependency audit trail —
                                     ## every (b)/(c)/(d) import hit (pinned
                                     ## external / build-generated /
                                     ## unresolved), recorded in the decision
                                     ## file. Never silently skipped.
    closureComponents*: seq[JudgmentClosureComponent] = @[]
                                     ## the collected closure's per-component
                                     ## digests (the SAME values the key binds)
                                     ## — decision-file provenance only, never
                                     ## a key input. Absent on plans that never
                                     ## collected a closure (jOff, pre-validation
                                     ## fallbacks).

func judgmentDisabled*(value: string): bool {.raises: [].} =
  ## The env-off contract: unset ("") or explicit "0" — anything else must be
  ## exactly "1" (an unexpected value fails closed later, never silently
  ## disables the reuse gate).
  value.len == 0 or value == "0"

func judgmentLandingVenueMarker*(forceEnvValue, githubEventName: string): bool {.
    raises: [].} =
  ## The landing-venue marker (redecision 2026-10-18 —
  ## docs/evidence/mg_reuse_policy_redecision_2026-10-18.md): the two triggers
  ## of the old force-execution block now only MARK this run as the merge_group
  ## landing venue — the plan consults the ledger on EVERY venue and the venue
  ## distinction travels on the decision file (`landingVenue`) for the
  ## armed-attest/yml consumers. "1" on JudgmentForceExecutionEnv (the
  ## workflow's explicit landing trigger, semantics = venue marker) OR
  ## GITHUB_EVENT_NAME equal to the merge_group landing venue (live in the
  ## admission callee, inert where the variable is unset). Both unset → not a
  ## landing venue: the PR preflight keeps the reuse pose exactly as before.
  forceEnvValue == "1" or githubEventName == JudgmentMergeGroupEvent

func planLogLine*(plan: JudgmentPlan): string {.raises: [].} =
  ## The greppable decision line (the single wire-text source; the CLI echoes
  ## it verbatim and the workflow consumes it). Extension plans name their
  ## subject so the per-test skip decision stays greppable per subject.
  let subjectTag =
    if plan.subject.len == 0 or plan.subject == "s1a": ""
    else: "[" & plan.subject & "] "
  # case-converted: plan.mode
  result = if plan.mode == jOff: "AXIOM_JUDGMENT_CAS: OFF \u{2014} unarmed (legacy execution path)"
  elif plan.mode == jReused: "AXIOM_JUDGMENT_CAS" & (if subjectTag.len > 0: " " & subjectTag else: "") &
      ": REUSED \u{2014}record " &
      plan.evidenceKey[0 ..< min(plan.evidenceKey.len, 12)] & " re-verified (" & plan.reason & ")"
  else: "AXIOM_JUDGMENT_CAS" & (if subjectTag.len > 0: " " & subjectTag else: "") &
      ": EXECUTED \u{2014}" & plan.reason

proc planJudgmentCasForSubjectWithTransport*(s: JudgmentSubject;
    transport: LedgerTransport): JudgmentPlan {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Resolve the judgment plan for ONE subject: env contract → fail-closed
  ## closure collection (the subject's own closure roots) → key derivation →
  ## read-only ledger consult → reuse re-verification. The transport is
  ## injectable (tests). Failure directions are asymmetric ON PURPOSE:
  ##   * workspace/env/identity collection failure → jExecuted with the
  ##     anomaly reason — the test re-runs (a cost, never a correctness loss).
  ##     A reuse claim is never made from an unmeasurable workspace.
  ##   * ledger membership read failure or a record that fails ANY reuse
  ##     condition (payload validation, completeness cross-check, epoch
  ##     match) → jExecuted — the stored fact is not provably this
  ##     computation's fact, so the original verification runs.
  let subjectTag = subjectName(s)
  let enabled = getEnv(JudgmentEnabledEnv, "")
  if judgmentDisabled(enabled):
    return JudgmentPlan(mode: jOff, reason: JudgmentEnabledEnv & " unset/0 (unarmed)",
      subject: subjectTag)
  if enabled != "1":
    return JudgmentPlan(mode: jExecuted,
      reason: JudgmentEnabledEnv & "='" & enabled & "' is not '1' (fail-closed)",
      subject: subjectTag)
  let testedTreeOid = getEnv(JudgmentTestedTreeOidEnv, "")
  if not isHexOfLen(testedTreeOid, 40):
    return JudgmentPlan(mode: jExecuted,
      reason: JudgmentTestedTreeOidEnv & " must be a 40-hex git tree OID (fail-closed)",
      subject: subjectTag)
  let recordPath = getEnv(subjectRecordPathEnv(s), "")
  if recordPath.len == 0:
    return JudgmentPlan(mode: jExecuted,
      reason: subjectRecordPathEnv(s) & " is not set — the record has no store path (fail-closed)",
      subject: subjectTag)
  var closure: JudgmentClosure
  var closureNotes: seq[string] = @[]
  var closureComponents: seq[JudgmentClosureComponent] = @[]
  try:
    let collected = collectJudgmentClosureBundle(s, testedTreeOid)
    if collected.isErr:
      return JudgmentPlan(mode: jExecuted, reason: "closure collection: " & collected.error,
        subject: subjectTag)
    closure = collected.get.closure
    closureNotes = collected.get.notes
    # The collected diagnostics travel to the decision file OUT-OF-KEY: the
    # attest can later name the component that diverged without changing any
    # key input or verdict.
    closureComponents = closureComponentsOf(collected.get.diagnostics)
  except CatchableError as exc:
    return JudgmentPlan(mode: jExecuted, reason: "closure collection raised: " & exc.msg,
      subject: subjectTag)
  let key = deriveJudgmentKey(closure)
  var plan = JudgmentPlan(
    mode: jExecuted,
    reason: "no verifiable record",
    evidenceKey: key,
    recordPath: recordPath,
    repo: resolveEvidenceCasRepo(),
    refName: EvidenceCasRefName,
    subject: subjectTag,
    probeTreeOid: testedTreeOid,
    closureNotes: closureNotes,
    closureComponents: closureComponents)
  # Landing-venue marker (redecision 2026-10-18): merge_group is RECORDED on
  # the plan — a venue marker for the decision file, never a consult block.
  # The read-only ledger consult below runs on EVERY venue: an eligible REUSED
  # is now admissible on the landing venue, and every jReused plan carries the
  # root-EXECUTED provenance marker (rootRecord) binding the re-fetched
  # record. All mismatches/UNKNOWN still fail closed to jExecuted — the
  # consult chain below is the only path to jReused.
  if judgmentLandingVenueMarker(getEnv(JudgmentForceExecutionEnv, ""),
      getEnv("GITHUB_EVENT_NAME", "")):
    plan.landingVenue = JudgmentMergeGroupEvent
  # s1a on the LANDING venue is NO LONGER special-cased (v5, the 2026-10-18
  # redecision became the contract): the s1a judgment takes the SAME
  # 5-condition reuse path as every other subject — the plan-time ledger
  # consult, the attest-side re-verification and the rootRecord provenance
  # marker. The GO lane's s1a REUSED rejection and the attest's s1a
  # EXECUTED+PASS requirement were removed in the same generation
  # (.github/workflows/admission-check.yml), so a REUSED s1a decision is
  # admissible on the landing venue under exactly the conditions §5 states.
  # Read-only ledger consult. Membership anomalies → jExecuted (the test
  # re-runs); a present record must pass EVERY reuse condition.
  let has = hasEvidence(transport, plan.repo, key, plan.refName)
  if has.isErr:
    plan.reason = "ledger membership read failed: " & has.error & " — the original " &
      subjectTag & " execution runs"
    return plan
  if not has.get:
    plan.reason = "no record for the current closure (fresh judgment)"
    return plan
  let record = fetchEvidenceRecord(transport, plan.repo, key, plan.refName)
  if record.isErr:
    plan.reason = "record fetch/verify failed: " & record.error & " — the original " &
      subjectTag & " execution runs"
    return plan
  var node: JsonNode
  try:
    node = parseJson(record.get.payload)
  except CatchableError as exc:
    plan.reason = "stored payload unparsable: " & exc.msg & " — the original " &
      subjectTag & " execution runs"
    return plan
  let measured = validateJudgmentPayloadNode(node)
  if measured.isErr:
    plan.reason = "stored payload failed the judgment contract: " & measured.error
    return plan
  let epoch = captureReuseVerificationContext().currentEpoch
  let storedEpoch = node{"executionEpoch"}
  if storedEpoch.isNil or storedEpoch.kind != JString or storedEpoch.getStr() != epoch:
    plan.reason = "executionEpoch mismatch (§15.3(e) staleness) — the original " &
      subjectTag & " execution runs"
    return plan
  plan.mode = jReused
  plan.reason = "closure re-derivation + executionEpoch + per-read re-hash all passed"
  # The root-EXECUTED provenance marker: the re-fetched record IS the root —
  # the ledger's exactly-once append guarantees every record's root is the
  # pipeline-minted EXECUTED run (redecision §1.3), and the checks above
  # verified §5 (a)(b)(c) against THESE bytes. Sealed onto the decision file
  # by writeJudgmentDecisionFile and re-verified field-by-field at the
  # armed attest (the REUSED leg) before any skip certifies.
  plan.rootEvidenceKey = record.get.evidenceKey
  plan.rootPayloadSha256 = record.get.payloadSha256
  plan.rootExecutionEpoch = storedEpoch.getStr()
  plan

proc planJudgmentCasWithTransport*(transport: LedgerTransport): JudgmentPlan {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The s1a plan (the landed subject) — the same machine, s1a's closure.
  planJudgmentCasForSubjectWithTransport(jsS1aGolden, transport)

proc planJudgmentCasForSubject*(s: JudgmentSubject): JudgmentPlan {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Live plan for one subject — local-ledger fail-closed (no local root =
  ## no ledger read = no reuse claim), transport = localGitLedgerTransport.
  let enabled = getEnv(JudgmentEnabledEnv, "")
  if judgmentDisabled(enabled):
    return JudgmentPlan(mode: jOff, reason: JudgmentEnabledEnv & " unset/0 (unarmed)",
      subject: subjectName(s))
  let localDir = resolveEvidenceCasLocalDir()
  if localDir.len == 0:
    return JudgmentPlan(mode: jExecuted,
      reason: "local evidence ledger root not configured — ledger read refused, the original " &
        subjectName(s) & " execution runs (fail-closed)",
      subject: subjectName(s))
  planJudgmentCasForSubjectWithTransport(s,
    localGitLedgerTransport(localDir, EvidenceCasRefName))

proc planJudgmentCas*(): JudgmentPlan {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Live plan — local-ledger fail-closed (no local root = no ledger read =
  ## no reuse claim), transport = localGitLedgerTransport against EvidenceCasRefName.
  planJudgmentCasForSubject(jsS1aGolden)

# ---------------------------------------------------------------------------
# Record build + reuse verification (the attest stage's judgment branch)
# ---------------------------------------------------------------------------

func judgmentProjectionDigest*(payload: string): string {.raises: [].} =
  ## sha256 over the projection bytes — the witness binding digest (the mint
  ## compares this against the witness's recorded projectionSha256).
  sha256Hex(payload)

proc buildJudgmentRecord*(key: string; payload: string): Result[EvidenceCasRecord, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The judgment record for the emitted projection: the SAME EvidenceCasRecord
  ## envelope the landing CAS uses (payloadSha256 derived, artifact digests
  ## informational). The evidenceDigest is the judgment module's OWN single
  ## definition — judgmentProjectionDigest over the exact projection bytes
  ## (a self-contained payload: the projection is its own evidence object,
  ## ADR-0034) — computed in-process, never caller-injected. The trusted mint
  ## appends it idempotently — a REUSED rebound record (same key + same
  ## payload bytes) lands as a no-op.
  let digests = collectArtifactDigests(".")
  if digests.isErr:
    return err("judgment_cas: record artifact digests: " & digests.error)
  var digestsNode = newJObject()
  for a in digests.get:
    digestsNode[a.name] = %a.digest
  makeEvidenceRecord(key, payload, digestsNode, currentUtcTimestamp(),
    judgmentProjectionDigest(payload))

# ---------------------------------------------------------------------------
# Witness judgment binding — the .semantic.judgment node contract (SSOT)
# ---------------------------------------------------------------------------

const
  JudgmentWitnessBasisExecuted* = "EXECUTED"
    ## The basis label of a certificate whose projection came from a
    ## freshly-executed s1a judgment (the evidence file was required).
  JudgmentWitnessBasisReused* = "REUSED"
    ## The basis label of a certificate whose projection came from a stored,
    ## fully re-verified ledger record (no kernel ran in this run).

func judgmentWitnessNode*(basis, evidenceKey, projection: string): JsonNode {.
    raises: [].} =
  ## The `.semantic.judgment` witness node: which basis produced the
  ## projection, the evidence key it belongs to, and the sha256 over the
  ## EXACT projection bytes — the retired mint's P7c (historical) bound this
  ## digest to the ledger payload before appending. Absent entirely on the
  ## unarmed path (the witness bytes stay byte-identical to the
  ## pre-judgment-CAS format).
  %*{
    "basis": basis,
    "evidenceKey": evidenceKey,
    "projection": projection,
    "projectionSha256": judgmentProjectionDigest(projection)}

func judgmentWitnessNodeFor*(s: JudgmentSubject; basis, evidenceKey,
    projection: string): JsonNode {.raises: [].} =
  ## The subject-tagged witness node — the extension subjects carry their
  ## subject name (the mint pairs `.semantic.judgments[]` elements to their
  ## per-subject record files by it). The s1a node keeps its landed shape
  ## (no subject field — the s1a mint block is untouched).
  var node = judgmentWitnessNode(basis, evidenceKey, projection)
  if s != jsS1aGolden:
    node["subject"] = %subjectName(s)
  node

func validateJudgmentWitnessNode*(node: JsonNode): string {.raises: [].} =
  ## "" = a well-formed judgment witness binding; otherwise the rejection
  ## reason (fail-closed). Wire-shape validation only — the byte-level
  ## projection↔ledger-record binding was the retired mint's P7c step
  ## (historical), not this validator's.
  if node.isNil or node.kind != JObject:
    return "witness: judgment binding must be a JSON object (fail-closed)"
  let basis = node{"basis"}
  if basis.isNil or basis.kind != JString or
      (basis.getStr() != JudgmentWitnessBasisExecuted and
       basis.getStr() != JudgmentWitnessBasisReused):
    return "witness: judgment basis must be '" & JudgmentWitnessBasisExecuted & "' or '" &
      JudgmentWitnessBasisReused & "' (fail-closed)"
  let key = node{"evidenceKey"}
  if key.isNil or key.kind != JString or not isHexOfLen(key.getStr(), 64):
    return "witness: judgment evidenceKey must be 64 lowercase hex (fail-closed)"
  let projection = node{"projection"}
  if projection.isNil or projection.kind != JString or projection.getStr().len == 0:
    return "witness: judgment projection must be non-empty (fail-closed)"
  let digest = node{"projectionSha256"}
  if digest.isNil or digest.kind != JString or not isHexOfLen(digest.getStr(), 64):
    return "witness: judgment projectionSha256 must be 64 lowercase hex (fail-closed)"
  if digest.getStr() != judgmentProjectionDigest(projection.getStr()):
    return "witness: judgment projectionSha256 does not bind the projection bytes (fail-closed)"
  ""

func judgmentDecisionBasis*(mode: JudgmentPlanMode): string {.raises: [].} =
  ## The decision-file basis label of a plan mode — "OFF" is honest: an
  ## unarmed plan writes its decision too (the armed attest will reject any
  ## basis that is not EXECUTED/REUSED, fail-closed).
  # case-converted: mode
  result = if mode == jOff: "OFF"
  elif mode == jReused: JudgmentWitnessBasisReused
  else: JudgmentWitnessBasisExecuted

func judgmentRootRecordMarkerShape*(marker: JsonNode): string {.raises: [].} =
  ## The rootRecord provenance marker's wire shape — "" = well-formed
  ## (3 non-empty string fields; the two identity fields are 64 lowercase
  ## hex); otherwise the rejection reason (fail-closed). Pure — the attest
  ## consumes it BEFORE any ledger IO, so an unattributable REUSED decision
  ## fails without a transport.
  if marker.isNil or marker.kind != JObject:
    return "rootRecord provenance marker must be a JSON object (fail-closed)"
  for field in ["evidenceKey", "payloadSha256", "executionEpoch"]:
    let f = marker{field}
    if f.isNil or f.kind != JString or f.getStr().len == 0:
      return "rootRecord marker field '" & field &
        "' must be a non-empty string (fail-closed)"
  if not isHexOfLen(marker{"evidenceKey"}.getStr(), 64):
    return "rootRecord marker evidenceKey must be 64 lowercase hex (fail-closed)"
  if not isHexOfLen(marker{"payloadSha256"}.getStr(), 64):
    return "rootRecord marker payloadSha256 must be 64 lowercase hex (fail-closed)"
  ""

func judgmentRootRecordMarkerMismatch*(marker: JsonNode; record: EvidenceCasRecord;
    payloadNode: JsonNode): string {.raises: [].} =
  ## The binding check: "" = the decision's marker names EXACTLY the
  ## re-fetched record (its key, its envelope payloadSha256, and the payload's
  ## executionEpoch — the root EXECUTED run this skip re-adopts); otherwise
  ## the mismatch reason (fail-closed — a marker naming a different root is
  ## not this record's provenance, and a reuse of a reuse has no root to
  ## name: the ledger's exactly-once append makes such an entry
  ## unrepresentable, redecision §1.3).
  let shape = judgmentRootRecordMarkerShape(marker)
  if shape.len > 0:
    return shape
  if marker{"evidenceKey"}.getStr() != record.evidenceKey:
    return "rootRecord marker evidenceKey " &
      marker{"evidenceKey"}.getStr()[0 ..< min(marker{"evidenceKey"}.getStr().len, 12)] &
      " != re-fetched record key " & record.evidenceKey[0 ..< 12] &
      " (provenance mismatch, fail-closed)"
  if marker{"payloadSha256"}.getStr() != record.payloadSha256:
    return "rootRecord marker payloadSha256 != re-fetched record payloadSha256 " &
      "(provenance mismatch, fail-closed)"
  let storedEpoch = payloadNode{"executionEpoch"}
  if storedEpoch.isNil or storedEpoch.kind != JString or
      marker{"executionEpoch"}.getStr() != storedEpoch.getStr():
    return "rootRecord marker executionEpoch != re-fetched record executionEpoch " &
      "(provenance mismatch, fail-closed)"
  ""

proc writeJudgmentDecisionFile*(plan: JudgmentPlan; path: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Write the plan stage's decision file ({basis, evidenceKey, reason}) —
  ## the attest stage's sole judgment input. Canonical JSON bytes. Extension
  ## subjects add their subject name (the s1a decision keeps its landed
  ## byte shape — absence means s1a). A landing-venue plan records
  ## `landingVenue` (marker — redecision 2026-10-18); a REUSED plan seals the
  ## `rootRecord` provenance marker {evidenceKey, payloadSha256,
  ## executionEpoch} naming the root ledger record it re-adopts — the armed
  ## attest re-verifies all three fields against the re-fetched record
  ## before the skip certifies.
  var wireNode = %*{
    "basis": judgmentDecisionBasis(plan.mode),
    "evidenceKey": plan.evidenceKey,
    "reason": plan.reason}
  if plan.subject.len > 0 and plan.subject != "s1a":
    wireNode["subject"] = %plan.subject
  if plan.probeTreeOid.len > 0:
    wireNode["probeTreeOid"] = %plan.probeTreeOid
  if plan.landingVenue.len > 0:
    wireNode["landingVenue"] = %plan.landingVenue
  if plan.mode == jReused:
    wireNode["rootRecord"] = %*{
      "evidenceKey": plan.rootEvidenceKey,
      "payloadSha256": plan.rootPayloadSha256,
      "executionEpoch": plan.rootExecutionEpoch}
  # The closure's dependency audit trail (v5) — every (b)/(c)/(d) import hit
  # is recorded: a pinned external dependency, a build-generated module and
  # an unresolved/unpinned import. A "skipped unpinned dependency" is never
  # silent — and a (d) hit never reaches this file: it makes the closure
  # non-reusable, so the plan is EXECUTED (the reason names the hit).
  if plan.closureNotes.len > 0:
    var notesNode = newJArray()
    for n in plan.closureNotes:
      notesNode.add(%n)
    wireNode["closureNotes"] = notesNode
  # Per-component diagnostics (out-of-key) — {name, digest} only. Deliberately
  # NOT closureWire members and deliberately free of any basis/verdict token:
  # the workflow's raw grep spoof guards must never see a second "basis" key.
  if plan.closureComponents.len > 0:
    var componentsNode = newJArray()
    for component in plan.closureComponents:
      componentsNode.add(%*{"name": component.name, "digest": component.digest})
    wireNode["closureComponents"] = componentsNode
  let wire = canonicalJsonString(wireNode)
  try:
    writeFile(path, wire)
  except CatchableError as exc:
    return err("judgment_cas: decision file write failed: " & path & ": " & exc.msg)
  ok(wire)

type
  JudgmentReuseCheck* = object
    ok*: bool
    reason*: string
    payload*: string   ## the re-verified projection bytes (witness projection source)

proc verifyJudgmentReuse*(record: EvidenceCasRecord; requestedKey: string): JudgmentReuseCheck {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The full reuse re-verification at the attest stage (independent of the
  ## plan's read — per-read re-hash already happened in fetchEvidenceRecord):
  ##   1. the record's key binds the requested (freshly derived) key,
  ##   2. the payload passes the full judgment contract,
  ##   3. the completeness keys equal the CURRENTLY re-derived ones,
  ##   4. the execution epoch equals the CURRENT one (§15.3(e)).
  ## Any failure → not reusable (the caller executes the original s1a or
  ## fails closed — never a guessed reuse).
  if record.evidenceKey != requestedKey:
    return JudgmentReuseCheck(ok: false,
      reason: "ledger record key " & record.evidenceKey[0 ..< 12] & " != requested " &
        requestedKey[0 ..< 12] & " (closure re-derivation mismatch, fail-closed)")
  var node: JsonNode
  try:
    node = parseJson(record.payload)
  except CatchableError as exc:
    return JudgmentReuseCheck(ok: false, reason: "stored payload unparsable: " & exc.msg)
  let measured = validateJudgmentPayloadNode(node)
  if measured.isErr:
    return JudgmentReuseCheck(ok: false, reason: measured.error)
  let epoch = captureReuseVerificationContext().currentEpoch
  let storedEpoch = node{"executionEpoch"}
  if storedEpoch.isNil or storedEpoch.kind != JString or storedEpoch.getStr() != epoch:
    return JudgmentReuseCheck(ok: false,
      reason: "executionEpoch mismatch (§15.3(e) staleness) — the original s1a execution runs")
  JudgmentReuseCheck(ok: true, reason: "reuse re-verified", payload: record.payload)

func judgmentClosureComponentMismatch(components: JsonNode;
    fresh: JudgmentClosureDiagnostics): string {.raises: [].} =
  ## Explain a key mismatch by NAME: "" = the decision carries no (or no
  ## well-formed, complete) closureComponents field — the caller keeps its
  ## existing message verbatim; otherwise the first diverging component in
  ## closureWire order as
  ## `PLAN_COMPONENT_MISMATCH: <name> — plan=<12hex> attest=<12hex>`.
  ## EXPLANATION ONLY: every branch here runs after the full key comparison
  ## already failed, and none of them changes the fail-closed verdict.
  if components.isNil or components.kind != JArray:
    return ""
  var planDigests: array[9, string]
  var seen: array[9, bool]
  for i in 0 ..< components.len:
    let item = components[i]
    if item.isNil or item.kind != JObject or item.len != 2:
      return ""
    let nameNode = item{"name"}
    let digestNode = item{"digest"}
    if nameNode.isNil or nameNode.kind != JString or
        digestNode.isNil or digestNode.kind != JString or
        not isHexOfLen(digestNode.getStr(), 64):
      return ""
    var matched = -1
    for j, known in JudgmentClosureComponentNames:
      if nameNode.getStr() == known:
        matched = j
        break
    if matched < 0 or seen[matched]:
      return ""
    seen[matched] = true
    planDigests[matched] = digestNode.getStr()
  for i, name in JudgmentClosureComponentNames:
    if not seen[i]:
      return ""
    if planDigests[i] != fresh.componentDigests[i]:
      return "PLAN_COMPONENT_MISMATCH: " & name & " — plan=" &
        planDigests[i][0 ..< 12] & " attest=" & fresh.componentDigests[i][0 ..< 12]
  ""

func judgmentDecisionKeyError(decision: JsonNode; freshKey: string;
    fresh: JudgmentClosureDiagnostics): string {.raises: [].} =
  ## "" = the decision's evidenceKey equals the freshly derived key. Otherwise
  ## the landed fail-closed message, plus (when the field is present and
  ## well-formed) the first diverging component by name. The key comparison
  ## itself is unchanged — this helper only renders its failure.
  let decisionKey = decision{"evidenceKey"}
  if not decisionKey.isNil and decisionKey.kind == JString and
      decisionKey.getStr() == freshKey:
    return ""
  let shownKey =
    if decisionKey.isNil or decisionKey.kind != JString: "<missing>"
    else: decisionKey.getStr()[0 ..< 12]
  let componentMismatch =
    judgmentClosureComponentMismatch(decision{"closureComponents"}, fresh)
  "judgment_cas: decision file key " & shownKey &
    " != freshly re-derived " & freshKey[0 ..< 12] &
    " — the plan and the attest saw different closures (fail-closed)" &
    (if componentMismatch.len > 0: "; " & componentMismatch else: "")

# ---------------------------------------------------------------------------
# Attest-stage judgment branch (ax cert attest --witness-only)
# ---------------------------------------------------------------------------

type JudgmentAttestOutcome* = object
  armed*: bool            ## false = the judgment CAS is OFF (legacy witness bytes)
  basis*: string          ## EXECUTED | REUSED (armed runs)
  evidenceKey*: string    ## the freshly re-derived key the record binds
  reason*: string         ## the honest why (from the plan's decision file)
  node*: JsonNode         ## the witness judgment binding (armed runs)
  recordPath*: string     ## where the record file was (re)published
  subject*: string = ""   ## the branch's subject name ("" = s1a legacy)
  rootEvidenceKey*: string = "" ## REUSED: the decision's rootRecord key (the
                                ## root EXECUTED run this skip re-adopts)

proc runJudgmentAttestBranchForSubject*(s: JudgmentSubject): Result[JudgmentAttestOutcome, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The attest stage's judgment branch for ONE subject (runWitnessOnlyCli).
  ## Consumes the subject's plan-stage decision file and produces the
  ## witness's judgment binding + the record file the trusted mint appends:
  ##
  ##   * unarmed (env unset/0) → armed=false, ZERO extra behavior (legacy wire).
  ##   * EXECUTED → the test's evidence file is REQUIRED (absent/unparsable =
  ##     fail-closed — an execution without its measured judgment never
  ##     certifies), a fresh local record is built from its bytes.
  ##   * REUSED → the ledger record is re-fetched and FULLY re-verified
  ##     (verifyJudgmentReuse); any failure fails the run — the test step was
  ##     skipped, so an unverifiable reuse can never certify (fail-closed).
  ##
  ## The evidence key is re-derived HERE from the current workspace closure —
  ## the decision file's key is cross-checked, never trusted. The decision
  ## file's optional subject field (absent = s1a) must name THIS subject.
  let subjectTag = subjectName(s)
  let enabled = getEnv(JudgmentEnabledEnv, "")
  if judgmentDisabled(enabled):
    return ok(JudgmentAttestOutcome(armed: false))
  if enabled != "1":
    return err("judgment_cas: " & JudgmentEnabledEnv & "='" & enabled &
      "' is not '1' — an armed attest requires exactly 1 (fail-closed)")
  let decisionPathEnv = subjectDecisionPathEnv(s)
  let decisionPath = getEnv(decisionPathEnv, "")
  if decisionPath.len == 0:
    return err("judgment_cas: " & decisionPathEnv &
      " not set — an armed attest requires the plan stage's decision file (fail-closed)")
  if not fileExists(decisionPath):
    return err("judgment_cas: decision file not found (fail-closed): " & decisionPath)
  var decision: JsonNode
  try:
    decision = parseJson(readFile(decisionPath))
  except CatchableError as exc:
    return err("judgment_cas: decision file unparsable (fail-closed): " & exc.msg)
  if decision.isNil or decision.kind != JObject:
    return err("judgment_cas: decision file must be a JSON object (fail-closed)")
  let decisionSubjectNode = decision{"subject"}
  let decisionSubject =
    if decisionSubjectNode.isNil or decisionSubjectNode.kind != JString or
        decisionSubjectNode.getStr().len == 0: "s1a" else: decisionSubjectNode.getStr()
  if decisionSubject != subjectTag:
    return err("judgment_cas: decision file subject '" & decisionSubject &
      "' != branch subject '" & subjectTag & "' (fail-closed)")
  let basisNode = decision{"basis"}
  if basisNode.isNil or basisNode.kind != JString:
    return err("judgment_cas: decision basis missing (fail-closed)")
  let basis = basisNode.getStr()
  let reasonNode = decision{"reason"}
  let reason = if reasonNode.isNil or reasonNode.kind != JString: "" else: reasonNode.getStr()
  if basis != JudgmentWitnessBasisExecuted and basis != JudgmentWitnessBasisReused:
    return err("judgment_cas: decision basis '" & basis & "' is not '" &
      JudgmentWitnessBasisExecuted & "'/'" & JudgmentWitnessBasisReused & "' (fail-closed)")
  let testedTreeOid = getEnv(JudgmentTestedTreeOidEnv, "")
  if not isHexOfLen(testedTreeOid, 40):
    return err("judgment_cas: armed attest requires " & JudgmentTestedTreeOidEnv &
      " as a git tree OID (fail-closed)")
  let recordPathEnv = subjectRecordPathEnv(s)
  let recordPath = getEnv(recordPathEnv, "")
  if recordPath.len == 0:
    return err("judgment_cas: " & recordPathEnv &
      " not set — the record has no store path (fail-closed)")
  # Probe provenance (b-probe-tree p3): a decision that names its probe tree
  # must name THIS run's probe tree — plan and attest derived from the same
  # tested tree within one admission run. Absent (legacy wire) = no claim.
  let decisionProbeNode = decision{"probeTreeOid"}
  if not decisionProbeNode.isNil and decisionProbeNode.kind == JString and
      decisionProbeNode.getStr().len > 0:
    if decisionProbeNode.getStr() != testedTreeOid:
      return err("judgment_cas: decision probeTreeOid " &
        decisionProbeNode.getStr()[0 ..< 12] & " != current probe " &
        testedTreeOid[0 ..< 12] &
        " — the plan and the attest saw different trees (fail-closed)")
  var closure: JudgmentClosure
  var diagnostics: JudgmentClosureDiagnostics
  try:
    # The SAME single collection path the plan uses — the bundle's closure
    # drives the key, its diagnostics are the by-product that can name a
    # diverging component if the key check below fails.
    let collected = collectJudgmentClosureBundle(s, testedTreeOid)
    if collected.isErr:
      return err("judgment_cas: closure re-derivation failed (fail-closed): " & collected.error)
    closure = collected.get.closure
    diagnostics = collected.get.diagnostics
  except CatchableError as exc:
    return err("judgment_cas: closure re-derivation raised (fail-closed): " & exc.msg)
  let freshKey = deriveJudgmentKey(closure)
  # The full key comparison is UNCHANGED; a mismatch is refused here exactly
  # as before. The components only explain WHICH input diverged.
  let keyError = judgmentDecisionKeyError(decision, freshKey, diagnostics)
  if keyError.len > 0:
    return err(keyError)
  var payload = ""
  if basis == JudgmentWitnessBasisExecuted:
    let evidencePathEnv = subjectEvidencePathEnv(s)
    let evidencePath = getEnv(evidencePathEnv, "")
    if evidencePath.len == 0:
      return err("judgment_cas: EXECUTED basis requires " &
        evidencePathEnv & " — the run claims a fresh judgment it cannot show (fail-closed)")
    let parsed = parseJudgmentEvidenceFile(evidencePath)
    if parsed.isErr:
      return err("judgment_cas: " & parsed.error)
    payload = parsed.get
    var record: EvidenceCasRecord
    try:
      let built = buildJudgmentRecord(freshKey, payload)
      if built.isErr:
        return err(built.error)
      record = built.get
      writeFile(recordPath, evidenceRecordToCanonicalJson(record))
    except CatchableError as exc:
      return err("judgment_cas: judgment record publish failed (fail-closed): " & exc.msg)
  else:
    # The rootRecord provenance marker is REQUIRED on every REUSED decision
    # (redecision 2026-10-18): shape first — BEFORE any ledger IO, so an
    # unattributable skip fails without a transport; binding after the
    # re-fetch — the marker must name EXACTLY the re-fetched record.
    let marker = decision{"rootRecord"}
    let shape = judgmentRootRecordMarkerShape(marker)
    if shape.len > 0:
      return err("judgment_cas: REUSED decision carries no valid rootRecord " &
        "provenance marker — the skip's root EXECUTED record is unattributable " &
        "(fail-closed): " & shape)
    let localDir = resolveEvidenceCasLocalDir()
    if localDir.len == 0:
      return err("judgment_cas: REUSED basis requires a local evidence ledger " &
        "root (set AXIOM_STATE_DIR or AXIOM_LEDGER_LOCAL_GIT_DIR) — a skipped " &
        subjectTag & " whose record cannot be re-verified fails the run (fail-closed)")
    var record: EvidenceCasRecord
    try:
      let fetched = fetchEvidenceRecord(
        localGitLedgerTransport(localDir, EvidenceCasRefName),
        resolveEvidenceCasRepo(), freshKey, EvidenceCasRefName)
      if fetched.isErr:
        return err("judgment_cas: REUSED record fetch failed — the skipped " &
          subjectTag & " cannot be re-verified, the run fails (fail-closed): " & fetched.error)
      record = fetched.get
    except CatchableError as exc:
      return err("judgment_cas: REUSED ledger transport raised — the run fails (fail-closed): " & exc.msg)
    let reuse = verifyJudgmentReuse(record, freshKey)
    if not reuse.ok:
      return err("judgment_cas: REUSED re-verification failed — the run fails (fail-closed): " & reuse.reason)
    payload = reuse.payload
    var boundPayload: JsonNode
    try:
      boundPayload = parseJson(record.payload)
    except CatchableError as exc:
      return err("judgment_cas: REUSED record payload unparsable — the run fails " &
        "(fail-closed): " & exc.msg)
    let markerBind = judgmentRootRecordMarkerMismatch(marker, record, boundPayload)
    if markerBind.len > 0:
      return err("judgment_cas: REUSED rootRecord marker does not bind the " &
        "re-fetched record — the run fails (fail-closed): " & markerBind)
    try:
      # Rebind: publish the stored record verbatim — the mint's append of an
      # identical (key, payload) is an exactly-once no-op.
      writeFile(recordPath, evidenceRecordToCanonicalJson(record))
    except CatchableError as exc:
      return err("judgment_cas: judgment record rebind failed (fail-closed): " & exc.msg)
    let rootKey = marker{"evidenceKey"}.getStr()
    return ok(JudgmentAttestOutcome(armed: true, basis: basis, evidenceKey: freshKey,
      reason: reason, node: judgmentWitnessNodeFor(s, basis, freshKey, payload),
      recordPath: recordPath, subject: subjectTag, rootEvidenceKey: rootKey))
  ok(JudgmentAttestOutcome(armed: true, basis: basis, evidenceKey: freshKey,
    reason: reason, node: judgmentWitnessNodeFor(s, basis, freshKey, payload),
    recordPath: recordPath, subject: subjectTag))

proc runJudgmentAttestBranch*(): Result[JudgmentAttestOutcome, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The s1a attest branch (the landed subject).
  runJudgmentAttestBranchForSubject(jsS1aGolden)

# ---------------------------------------------------------------------------
# Execution records — append-only PASS/FAIL/UNKNOWN accounting, separated
# from reusable-PASS eligibility (B/M/CAS execution–reuse separation)
# ---------------------------------------------------------------------------
## The landing-record surface above answers "is the stored judgment fact
## re-verifiable?"; THIS surface answers "what did THIS run actually
## execute?" — the two are deliberately different records:
##
##   * Execution records are append-only and record EVERY lane execution
##     outcome — PASS, FAIL, and UNKNOWN (a run whose outcome could not be
##     measured). A failed run leaves a FAIL record: the failure is visible
##     history, never a reuse authorization.
##   * Reusable-PASS eligibility is a SEPARATE predicate over the record:
##     the record must carry the current execution-record schemaVersion, the
##     verdict must be PASS, the basis must be EXECUTED (a reuse adoption is
##     not an execution), the measured evidence must be bound (evidenceSha256),
##     and the B/M/executor identities must match the CURRENT run exactly —
##     executor tree (B^{tree}), candidate tree (M^{tree}), overlay manifest
##     digest, toolchain bundle, contract version. Any absent/stale/mismatched
##     member fails the predicate: failed, UNKNOWN, old-generation, and
##     incomplete records are NEVER reusable.
##
## The GO-critical lane emits these records per subject (the workflow is the
## producer — the record shape is THIS module's contract); the s1a subject
## and the evidenceId contract check are additionally never REUSED at all
## (the lane's skip rule), so their records are always EXECUTED outcomes.

const
  JudgmentExecutionRecordSchema* = "axiom.judgment.cas.execution.v2"
    ## The execution-record wire schema. A record under any other version is
    ## an old-generation record: kept (append-only history), never reusable.
  JudgmentExecutionVerdictPass* = "PASS"
  JudgmentExecutionVerdictFail* = "FAIL"
  JudgmentExecutionVerdictUnknown* = "UNKNOWN"
  JudgmentExecutionRecordsDir* = "data/judgment-executions"
    ## The append-only execution-record store (content-addressed per record;
    ## lane artifacts carry the same bytes off-runner).
  CandidateTreeOidEnv* = "AXIOM_JUDGMENT_CANDIDATE_TREE_OID"
    ## M^{tree} — the TESTED candidate tree OID. The lane sets this to the
    ## candidate head's tree (NOT B's) and the attest re-derives the same
    ## value; a record minted under a different candidate tree can never
    ## match this identity.
  CandidateHeadShaEnv* = "AXIOM_JUDGMENT_CANDIDATE_HEAD_SHA"
    ## M commit sha — provenance (the tree OID is the identity member).
  OverlayManifestDigestEnv* = "AXIOM_JUDGMENT_OVERLAY_MANIFEST_DIGEST"
    ## H(sorted path+blob list) of the candidate→workspace overlay (src/ +
    ## the explicit test files). Exact-match identity: an overlay change is
    ## a different executed computation.

type
  JudgmentExecutionVerdict* = enum
    jevPass
    jevFail
    jevUnknown

func executionVerdictName*(v: JudgmentExecutionVerdict): string {.raises: [].} =
  # case-converted: v
  result = if v == jevPass: JudgmentExecutionVerdictPass
  elif v == jevFail: JudgmentExecutionVerdictFail
  else: JudgmentExecutionVerdictUnknown

func parseExecutionVerdict*(name: string): Result[JudgmentExecutionVerdict, string] {.
    raises: [].} =
  # case-converted: name
  result = if name == JudgmentExecutionVerdictPass: ok(jevPass)
  elif name == JudgmentExecutionVerdictFail: ok(jevFail)
  elif name == JudgmentExecutionVerdictUnknown: ok(jevUnknown)
  else: err("judgment_cas: unknown execution verdict '" & name & "'")

type
  JudgmentReuseIdentity* = object
    ## The exact-match identity set of a reusable PASS record — the B/M/
    ## executor/overlay/toolchain/contract separation. A record missing any
    ## member, or carrying values that differ from the current run's, is
    ## never reusable (the predicate fails closed per member).
    schemaVersion*: string        ## execution-record schema the record was written under
    executorTreeOid*: string      ## B^{tree} — the executor workspace tree
    candidateTreeOid*: string     ## M^{tree} — the tested candidate tree
    candidateHeadSha*: string     ## M commit (provenance alongside the tree identity)
    overlayManifestDigest*: string## H(path+blob list) of the applied overlay
    toolchainBundle*: string      ## closure ④ — the measured toolchain bundle digest
    contractVersion*: string      ## the evidenceId contract version in force

  JudgmentExecutionRecord* = object
    ## One append-only record of ONE lane execution outcome.
    schemaVersion*: string
    subject*: string
    verdict*: JudgmentExecutionVerdict
    basis*: string                ## EXECUTED | REUSED | OFF (the plan's decision basis)
    evidenceKey*: string          ## 64-hex judgment key ("" when unarmed)
    evidenceSha256*: string       ## sha256 of the measured evidence bytes ("" when none)
    identities*: JudgmentReuseIdentity
    observedAtUtc*: string

func currentExecutionSchemaVersion*(): string {.raises: [].} =
  JudgmentExecutionRecordSchema

func executionRecordWire*(r: JudgmentExecutionRecord): string {.raises: [].} =
  ## Canonical JSON serialization (canonicalJsonString — RFC 8785 bytes).
  canonicalJsonString(%*{
    "schemaVersion": r.schemaVersion,
    "subject": r.subject,
    "verdict": executionVerdictName(r.verdict),
    "basis": r.basis,
    "evidenceKey": r.evidenceKey,
    "evidenceSha256": r.evidenceSha256,
    "identities": {
      "schemaVersion": r.identities.schemaVersion,
      "executorTreeOid": r.identities.executorTreeOid,
      "candidateTreeOid": r.identities.candidateTreeOid,
      "candidateHeadSha": r.identities.candidateHeadSha,
      "overlayManifestDigest": r.identities.overlayManifestDigest,
      "toolchainBundle": r.identities.toolchainBundle,
      "contractVersion": r.identities.contractVersion
    },
    "observedAtUtc": r.observedAtUtc})

func executionRecordId*(r: JudgmentExecutionRecord): string {.raises: [].} =
  ## Content address of the record — the append-only store keys by it.
  sha256Hex(executionRecordWire(r))

func validateJudgmentExecutionRecord*(r: JudgmentExecutionRecord): string {.
    raises: [].} =
  ## "" = well-formed; otherwise the rejection reason (fail-closed).
  if r.schemaVersion != JudgmentExecutionRecordSchema:
    return "judgment_cas: execution record schemaVersion must be " &
      JudgmentExecutionRecordSchema & " (fail-closed)"
  if r.subject.len == 0:
    return "judgment_cas: execution record subject must be non-empty (fail-closed)"
  if parseJudgmentSubject(r.subject).isErr:
    return "judgment_cas: execution record subject '" & r.subject &
      "' is not a judgment subject (fail-closed)"
  if r.basis != JudgmentWitnessBasisExecuted and r.basis != JudgmentWitnessBasisReused and
      r.basis != "OFF":
    return "judgment_cas: execution record basis must be EXECUTED/REUSED/OFF (fail-closed)"
  if r.evidenceKey.len > 0 and not isHexOfLen(r.evidenceKey, 64):
    return "judgment_cas: execution record evidenceKey must be 64 lowercase hex (fail-closed)"
  if r.evidenceSha256.len > 0 and not isHexOfLen(r.evidenceSha256, 64):
    return "judgment_cas: execution record evidenceSha256 must be 64 lowercase hex (fail-closed)"
  if r.observedAtUtc.len == 0:
    return "judgment_cas: execution record observedAtUtc must be non-empty (fail-closed)"
  # Identity members: the tree OIDs and digests must be well-formed WHEN
  # present; the REUSE predicate (below), not the shape validator, demands
  # exact presence — a partial record is shaped history, never reusable.
  for (label, value, hexLen) in [
      ("identities.executorTreeOid", r.identities.executorTreeOid, 40),
      ("identities.candidateTreeOid", r.identities.candidateTreeOid, 40),
      ("identities.candidateHeadSha", r.identities.candidateHeadSha, 40),
      ("identities.overlayManifestDigest", r.identities.overlayManifestDigest, 64),
      ("identities.toolchainBundle", r.identities.toolchainBundle, 64)]:
    if value.len > 0 and not isHexOfLen(value, hexLen):
      return "judgment_cas: execution record " & label & " must be " & $hexLen &
        " lowercase hex when present (fail-closed)"
  ""

func reusablePassRejection*(r: JudgmentExecutionRecord;
    current: JudgmentReuseIdentity): string {.raises: [].} =
  ## "" = the record IS a reusable PASS under the current identity set;
  ## otherwise the rejection reason. The eligibility contract, per member:
  ##   schemaVersion (current) · verdict=PASS · basis=EXECUTED · executed
  ##   evidence bound (evidenceKey + evidenceSha256 present) · exact
  ##   B/M/executor/overlay/toolchain/contract identity match.
  ## Failed/UNKNOWN/old/incomplete records are never reusable — every
  ## mismatch returns a reason, never a silent pass.
  if r.schemaVersion != current.schemaVersion:
    return "schemaVersion '" & r.schemaVersion & "' != current '" &
      current.schemaVersion & "' (old-generation record, never reusable)"
  if r.verdict != jevPass:
    return "verdict is " & executionVerdictName(r.verdict) &
      " — only PASS is reusable (fail-closed)"
  if r.basis != JudgmentWitnessBasisExecuted:
    return "basis is '" & r.basis & "' — only an EXECUTED (not adopted/reused) " &
      "record carries reusable execution evidence (fail-closed)"
  if not isHexOfLen(r.evidenceKey, 64):
    return "evidenceKey absent/malformed — no executed evidence key (fail-closed)"
  if not isHexOfLen(r.evidenceSha256, 64):
    return "evidenceSha256 absent/malformed — the measured evidence is unbound (fail-closed)"
  if r.identities != current:
    for member in ["schemaVersion", "executorTreeOid", "candidateTreeOid",
                   "candidateHeadSha", "overlayManifestDigest",
                   "toolchainBundle", "contractVersion"]:
      let got =
        if member == "schemaVersion": r.identities.schemaVersion
        elif member == "executorTreeOid": r.identities.executorTreeOid
        elif member == "candidateTreeOid": r.identities.candidateTreeOid
        elif member == "candidateHeadSha": r.identities.candidateHeadSha
        elif member == "overlayManifestDigest": r.identities.overlayManifestDigest
        elif member == "toolchainBundle": r.identities.toolchainBundle
        else: r.identities.contractVersion
      let want =
        if member == "schemaVersion": current.schemaVersion
        elif member == "executorTreeOid": current.executorTreeOid
        elif member == "candidateTreeOid": current.candidateTreeOid
        elif member == "candidateHeadSha": current.candidateHeadSha
        elif member == "overlayManifestDigest": current.overlayManifestDigest
        elif member == "toolchainBundle": current.toolchainBundle
        else: current.contractVersion
      if got != want:
        return "identity member '" & member & "' mismatch — record carries '" &
          (if got.len > 16: got[0 ..< 16] & "…" else: got) & "', current is '" &
          (if want.len > 16: want[0 ..< 16] & "…" else: want) &
          "' (exact-match identity required, fail-closed)"
  ""

proc appendExecutionRecord*(baseDir: string; r: JudgmentExecutionRecord): Result[string, string] {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Append ONE execution record to the append-only store: content-addressed
  ## `<baseDir>/<JudgmentExecutionRecordsDir>/<subject>/<id>.json`. Never
  ## overwrites: an existing file must byte-equal the canonical wire (the
  ## same execution re-observed) or the append fails closed — mutation of
  ## recorded history is unrepresentable.
  let shape = validateJudgmentExecutionRecord(r)
  if shape.len > 0:
    return err(shape)
  let wire = executionRecordWire(r)
  let id = executionRecordId(r)
  let dir = baseDir / JudgmentExecutionRecordsDir / r.subject
  let path = dir / (id & ".json")
  if not dirExists(dir):
    try:
      createDir(dir)
    except CatchableError as e:
      return err("judgment_cas: execution record dir create failed: " & dir & ": " & e.msg)
  if fileExists(path):
    var existing = ""
    try:
      existing = readFile(path)
    except CatchableError as e:
      return err("judgment_cas: execution record read failed: " & path & ": " & e.msg)
    if existing != wire:
      return err("judgment_cas: execution record id collision with different bytes " &
        "(recorded history mutation refused, fail-closed): " & path)
    return ok(path)
  try:
    writeFile(path, wire)
  except CatchableError as e:
    return err("judgment_cas: execution record append failed: " & path & ": " & e.msg)
  ok(path)

proc collectReuseIdentity*(executorTreeOid, candidateTreeOid, candidateHeadSha,
    overlayManifestDigest: string): Result[JudgmentReuseIdentity, string] {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Assemble the CURRENT run's reuse identity — fail-closed on any
  ## unmeasurable member (an identity can never rest on a guessed value).
  ## The toolchain bundle is the closure-④ measurement; the contract version
  ## is the core SSOT constant shared with the contract checker.
  if not isHexOfLen(executorTreeOid, 40):
    return err("judgment_cas: executor tree OID must be 40-hex (fail-closed)")
  if not isHexOfLen(candidateTreeOid, 40):
    return err("judgment_cas: candidate tree OID must be 40-hex (fail-closed): set " &
      CandidateTreeOidEnv)
  if not isHexOfLen(candidateHeadSha, 40):
    return err("judgment_cas: candidate head sha must be 40-hex (fail-closed): set " &
      CandidateHeadShaEnv)
  if not isHexOfLen(overlayManifestDigest, 64):
    return err("judgment_cas: overlay manifest digest must be 64-hex (fail-closed): set " &
      OverlayManifestDigestEnv)
  let bundle = collectToolchainBundleDigest()
  if bundle.isErr:
    return err("judgment_cas: toolchain bundle unmeasurable (fail-closed): " & bundle.error)
  ok(JudgmentReuseIdentity(
    schemaVersion: currentExecutionSchemaVersion(),
    executorTreeOid: executorTreeOid,
    candidateTreeOid: candidateTreeOid,
    candidateHeadSha: candidateHeadSha,
    overlayManifestDigest: overlayManifestDigest,
    toolchainBundle: bundle.get,
    contractVersion: EvidenceIdContractVersion))

{.pop.}
