## Regression for #1123: a canonical CHC/Spacer inductive loop success must be
## preserved end-to-end as SOFT TRUTH. It may never be dropped to
## orchestrationProofFailed (the pre-fix collapse), and it may never be
## overclaimed as orchestrationVerified, certGreen, or canonical VKD evidence.
##
## The fixture is a faithful IrPipelineResult for the canonical CHC branch
## (`provenance == vpInductiveLoop`, `isUnboundedProved`, real HORN script).
## stage2Budget -> stage3Proof is the production classification path under
## test; the certificate write then exercises the honest writer's tier mapping
## (Z3-only => certZ3Candidate, never promotion-eligible).

import std/[json, options, os, strutils, tables, unittest]
import cli/axiom_engine
import cli/wf_render
import cli/wf_runners
import core/contracts/universal_pipeline_contract
import core/function_verification_summary
import core/orchestrator/orchestrator_report_types
import core/orchestrator/orchestrator_request_types
import core/orchestrator/orchestrator_types
import core/utils/decision_algebra
import verification/accounting/run_accounting
import verification/obligation/verification_decision_authority
import core/proof/proof_budget
import core/sorter/sorter_core
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/axiom_pragmas
import core/trusted/trust_commit
import core/trusted/claim_authority
import core/trusted/assurance_profile
import core/trusted/evidence_capture
import core/trusted/evidence_calculus
import core/trusted/semantic_profile
import core/trusted/specification_artifact
import core/crypto/hash_kernel
import verification/obligation/lean_kernel_boundary
import verification/obligation/kernel_acceptance_authority
import verification/certificate_identity
import verification/certificate_verifier
import infrastructure/certificate_attestation
import core/trusted/verification_result_types
import core/types/certificate_types
import core/types/pipeline_core_types
import core/types/refactor_task_types
import core/types/results
import core/types/solver_types
import core/types/verification_tier
import verification/batch_uap/ir_pipeline_runner
import verification/vault_manifest
import verification/obligation/obligation_ir
import verification/batch_uap/loop_driver
import verification/batch_uap/stages
import verification/cert_promotion
import verification/cert_writer
import verification/counterexample_replay
import verification/batch_uap/loop_depth_scheduler
import verification/cross_validation
import verification/solver/fixedpoint_engine
import verification/solver_adapter
import verification/solver/proof_cache
import core/trusted/private/loop_transition_lowering
import core/trusted/private/ir_loop_to_horn

const
  testModule = "src/chc_candidate_fixture.nim"
  testFunc = "loopSum"
  testScript = """
(declare-rel state (Int))
(declare-rel error ())
(rule (state 0))
(rule (=> (and (state x) (< x 10)) (state (+ x 1))))
(rule (=> (and (state x) (not (>= x 0))) error))
(query error)
(check-sat)
"""

func chcProvedVerdict(): VerificationResult =
  result = makeProved(smCHC, pkSpacer, psUnbounded)
  result.solverStatus = solverUnsat

proc fixtureIrResult(): IrPipelineResult =
  IrPipelineResult(
    funcName: testFunc,
    modulePath: testModule,
    irDigest: "ir-digest-chc-fixture",
    smtScript: testScript,
    leanSource: "",
    crossValidation: CrossValidationResult(consistent: false),
    z3Sat: true,
    success: true,
    verification: chcProvedVerdict(),
    provenance: vpInductiveLoop,
    backend: vbCanonicalChc,
    actualBackend: vbCanonicalChc,
    fallbackOccurred: false,
    fallbackReason: "",
    requestedBackend: vbCanonicalChc,
    selectedBackend: vbCanonicalChc,
    complexity: 3.0,
    obligationVerdict: generatedObligationVerdict(1))

proc fixtureCached(): CachedPayload =
  let nodeIdStr = testModule & "::" & testFunc
  CachedPayload(
    nodeId: sorterNodeId(nodeIdStr),
    nodeIdStr: nodeIdStr,
    uapReq: UniversalPipelineRequest(
      language: "nim",
      modulePath: testModule,
      functionName: testFunc,
      sourceCode: "proc loopSum(): int = 0",
      isKernel: true),
    nodeTf: "fingerprint-chc-fixture",
    cacheHit: false,
    blocked: false,
    verified: false,
    summary: default(FunctionVerificationSummary),
    uapOutput: default(UniversalPipelineResult),
    sieveProbability: 0.0,
    nestingDepth: 0,
    refactorTrigger: RefactorTask(),
    hasRefactorTrigger: false,
    preSieveDecision: psndProceed)

proc runChcFixture(): ProvenOutput =
  let nodeIdStr = testModule & "::" & testFunc
  var irMap = initTable[string, IrPipelineResult]()
  irMap[testFunc] = fixtureIrResult()
  var budget = initProofBudget()
  let matchingReq = initOrchestrationProofRequest(
    sorterNodeId(nodeIdStr), "src", 100, 70)
  var budgeted = stage2Budget(fixtureCached(), budget, matchingReq, irMap)

  check budgeted.verified
  check budgeted.inductiveValid
  check budgeted.uapOutput.smtTrack.solverStatus == "unsat"
  check budgeted.uapOutput.smtTrack.verified
  check budgeted.uapOutput.translation.smt2 == testScript
  check not budgeted.uapOutput.leanTrack.verified
  check budgeted.uapOutput.provenLayer == plkL2Pdr

  result = stage3Proof(move(budgeted), getTempDir())

suite "CHC inductive candidate preservation (#1123)":
  test "canonical CHC verdict is a soft-truth inductive proof":
    let ir = fixtureIrResult()
    check ir.success
    check ir.z3Sat
    check ir.provenance == vpInductiveLoop
    check isUnboundedProved(ir.verification)
    check ir.verification.solverMethod == smCHC
    check ir.verification.provenance == pkSpacer
    # The default SolverStatus enum value is solverSat; a CHC proof must carry
    # the actual solver verdict, not the enum default (that was the trap that
    # routed UNSAT CHC evidence into the SAT-counterexample terminal).
    check ir.verification.solverStatus == solverUnsat

  test "stage2 -> stage3 reports orchestrationInductiveValid, never Verified":
    let proven = runChcFixture()
    check proven.verified
    check proven.report.status == orchestrationInductiveValid
    check proven.report.status != orchestrationVerified
    check proven.certInput.status == orchestrationInductiveValid
    check not proven.certInput.kernelVerified
    check proven.certInput.solverStatus == "unsat"
    check proven.certInput.smtlib2 == testScript

  test "candidate certificate is certZ3Candidate, not promotion/VKD eligible":
    let proven = runChcFixture()
    let tmp = getTempDir() / ("axiom_chc_cert_" & $getCurrentProcessId())
    let stateDir = tmp / "state"
    if dirExists(tmp): removeDir(tmp)
    createDir(tmp)
    let prevState = getEnv("AXIOM_STATE_DIR", "")
    putEnv("AXIOM_STATE_DIR", stateDir)
    try:
      var logLines: seq[string] = @[]
      let ok = writeCertificateFromUapResult(
        tmp,
        proven.certInput.modulePath,
        proven.certInput.functionName,
        proven.certInput.sourceCode,
        proven.certInput.kernelVerified,
        proven.certInput.smtlib2,
        proven.certInput.solverStatus,
        logLines,
        proven.certInput.vacuityProven,
        irHash = proven.certInput.irHash,
        leanProposition = proven.certInput.leanProposition,
        obligationVerdict = proven.certInput.obligationVerdict,
        evidence = proven.certInput.evidence)
      check ok
      let certPath = tmp / (proven.certInput.irHash & ".json")
      check fileExists(certPath)
      let cert = parseJson(readFile(certPath))
      let certStatus = cert["status"].getStr()
      check certStatus == "certZ3Candidate"
      check cert["kernel"].getBool() == false
      check cert["solverStatus"].getStr() == "unsat"
      check cert["solverMeta"]["z3Executed"].getBool() == true
      check cert["solverMeta"]["leanCompilerVerified"].getBool() == false
      check cert["verificationTier"].getStr() == "z3-verified"
      check statusConsistentWithEvidence(cert)
      # Promotion admits only certGreen / certLeanVerified / certYellow.
      # Canonical VKD admission is certGreen-gated in the TrustCommit journal,
      # so a retained candidate can never enter VKD.
      check not isPromotionAllowedStatus(certStatus)
      check not isVerifiedCertificateStatus(certStatus)
      check certificateEvidenceFromJson(cert).z3Passed
      check not certificateEvidenceFromJson(cert).leanVerified
      check tierFromEvidence(certificateEvidenceFromJson(cert)) == vtZ3Only
      check tierToStatusString(tierFromEvidence(
        certificateEvidenceFromJson(cert))) == "certZ3Candidate"
      var reportIn = OrchestrationReport()
      reportIn.nodeReports = @[proven.report]
      var wave = jsonFromOrchestrationReport(reportIn)
      let unitId = testModule & "::" & testFunc
      let elig = %*{unitId: "elProofCandidate"}
      let acc = reduceRunAccounting(@[wave], elig)
      check acc.units.len == 1
      check acc.units[0].unitId == unitId
      check acc.units[0].verificationOutcome == voPending
      check acc.units[0].satisfactionSource == ssNone
      check acc.units[0].executionEvidence == eeAttempted
      check acc.satisfiedByFresh == 0
      check acc.pendingCount == 1
      check acc.freshExecutionCount == 1
      let decided = evaluateRunOutcome(acc,
        NoObligationProvenance(universeEnumerated: true, source: "test"), false)
      check decided.verdict == vrInconclusive
      check decided.basis == rbNone
      check gateVerdictProjection(decided) == gvFail
      check wave["nodeReports"][0]["status"].getStr() == "inductive_valid"
      # #985: soft truth is visible in its own bucket but NEVER in the
      # verified numerator of the report summary.
      check wave["summary"]["verified"].getInt() == 0
      check wave["summary"]["statusCounts"]["inductive_valid"].getInt() == 1
      wave["runOutcome"] = runOutcomeToJson(decided)
      check projectRunOutcome(wave) == OutcomeUnresolved
      check axProofShortcutExitCode(wave) == 1
    finally:
      if prevState.len > 0: putEnv("AXIOM_STATE_DIR", prevState)
      else: delEnv("AXIOM_STATE_DIR")
      try:
        removeDir(tmp)
      except OSError as e:
        stderr.writeLine("test temp cleanup skipped: " & e.msg)

proc realPipelineFixture(): ValidatedIrEntry =
  ## A real ``runIrPipeline`` subject: the for-loop has a resolvable bound, a
  ## postcondition, and a HORN query Spacer can discharge. This drives the
  ## actual ``ir_pipeline_runner`` CHC branch (not a synthetic stage2 input).
  let i = irVar("i", irTypeBitVec64())
  let loopExpr = irLoop(
    lkFor, @["i"], @[irLit(0)],
    irLt(i, irLit(10)),
    irAdd(i, irLit(1)),
    i, @[], nil)
  let fd = IRFuncDef(
    name: "loopSumReal",
    params: @[],
    retType: irTypeBitVec64(),
    body: loopExpr,
    isRecursive: false,
    preConditions: @[],
    postConditions: @[irGe(i, irLit(0))])
  ValidatedIrEntry(
    entry: RuntimeAxiomEntry(
      name: "loopSumReal",
      sourcePath: "tests/fixtures/loop_sum_real.nim",
      sourceContent: "proc loopSumReal(): int = 0",
      isKernel: true),
    funcDef: fd)

suite "real ir_pipeline_runner CHC branch (#1123, #985)":
  test "Spacer UNSAT with an independently validated certificate stays soft truth":
    let r = runIrPipeline(realPipelineFixture(), lspClient = nil)
    # The CHC query requests `:fp.print_certificate`. A `true` certificate is
    # checked by the three plain-SMT obligations rather than assumed: for this
    # counted for-loop the exit guard concretely implies the postcondition, so
    # the validator discharges it and the result stays SOFT TRUTH (never
    # verified/VKD).
    if isUnboundedProved(r.verification):
      check r.provenance == vpInductiveLoop
      check r.success
      check r.verification.solverStatus == solverUnsat
      check r.verification.solverMethod == smCHC
      check r.verification.provenance == pkSpacer
    else:
      # Fail-closed path: the raw CHC unsat alone is never a proof.
      check r.verification.status == vsInconclusive
    check r.obligationVerdict.kind == ogrGenerated

  test "unfaithful lowered model (while loop / accumulator) is not validated (#985)":
    # A `while` loop: loopStep is nil and loopBody is dropped by the lowering.
    let x = irVar("x", irTypeBitVec64())
    let whileLoop = irLoop(lkWhile, @["x"], @[irLit(0)], irVar("true", irTypeBool()),
      nil, x, @[], nil)
    check not loopTransitionFaithful(whileLoop)
    # A for-loop with a body-assigned accumulator: loopVars carries both the
    # index and the accumulator, but the lowering only updates loopVars[0].
    let accLoop = irLoop(lkFor, @["i", "x"], @[irLit(0), irLit(0)],
      irLt(irVar("i", irTypeBitVec64()), irLit(10)),
      irAdd(irVar("i", irTypeBitVec64()), irLit(1)),
      x, @[], nil)
    check not loopTransitionFaithful(accLoop)
    # The single-index counted for-loop is the one admitted shape.
    let counted = irLoop(lkFor, @["i"], @[irLit(0)],
      irLt(irVar("i", irTypeBitVec64()), irLit(10)),
      irAdd(irVar("i", irTypeBitVec64()), irLit(1)),
      irVar("i", irTypeBitVec64()), @[], nil)
    check loopTransitionFaithful(counted)

  test "while-true CHC unsat is not promoted to Proved (#985)":
    # Non-terminating loop: the CHC error rule antecedent contains (not true)
    # -> vacuous unsat with a bare `true` certificate. It must never be Proved.
    let x = irVar("x", irTypeBitVec64())
    let whileLoop = irLoop(lkWhile, @["x"], @[irLit(0)], irVar("true", irTypeBool()),
      nil, x, @[], nil)
    let fd = IRFuncDef(name: "whileTrue",
      params: @[],
      retType: irTypeBitVec64(),
      body: whileLoop,
      isRecursive: false,
      preConditions: @[],
      postConditions: @[irLt(x, irLit(500))])
    let r = runIrPipeline(ValidatedIrEntry(
      entry: RuntimeAxiomEntry(name: "whileTrue",
        sourcePath: "tests/fixtures/while_true_985.nim",
        sourceContent: "proc whileTrue(): int = 0", isKernel: true),
      funcDef: fd), lspClient = nil)
    check not isUnboundedProved(r.verification)
    # The unfaithful lowering is skipped as non-failure, never promoted.
    check r.skipped
    check r.provenance == vpBmcSkipped
    check r.verification.status == vsInconclusive

suite "CHC certificate normalization (#985)":
  test "absent certificate is distinguished from a trivial true":
    let absent = parseChcCertificate("unsat\n", @["i"])
    check absent.kind == cckAbsent
    let triv = parseChcCertificate("unsat\ntrue\nsat\n", @["i"])
    check triv.kind == cckInvariant
    check triv.invariant == "true"

  test "single-relation forall is alpha-normalized onto the model state names":
    let raw = "unsat\n(forall ((A Int)) (! (= (state A) (not (<= A (- 1)))) :weight 0))\nsat\n"
    let cert = parseChcCertificate(raw, @["x"])
    check cert.kind == cckInvariant
    check cert.invariant == "(not (<= x (- 1)))"
    check "A" notin cert.invariant

  test "multiline BV forall normalizes positionally":
    let raw = "unsat\n(forall ((A (_ BitVec 64)))\n" &
      "  (! (= (state A) (and (bvule ((_ extract 3 0) A) #xa) " &
      "(= ((_ extract 63 4) A) #x000000000000000))) :weight 0))\nsat"
    let cert = parseChcCertificate(raw, @["idx"])
    check cert.kind == cckInvariant
    check "idx" in cert.invariant
    check "(state " notin cert.invariant

  test "let-bearing body, multi-relation and proof terms are rejected":
    let withLet = "unsat\n(forall ((A Int)) (! (let ((a!1 (>= A 0))) " &
      "(= (state A) a!1)) :weight 0))\nsat"
    check parseChcCertificate(withLet, @["x"]).kind == cckRejected
    let andCert = "unsat\n(and (forall ((A Int)) (! (= (state A) true) :weight 0)) " &
      "(forall ((B Int)) (! (= (other B) true) :weight 0)))\nsat"
    check parseChcCertificate(andCert, @["x"]).kind == cckRejected
    let proofTerm = "unsat\n(let ((a!1 (mp ...))) a!1)\n"
    check parseChcCertificate(proofTerm, @["x"]).kind == cckRejected
    # A `sat` stream (unsafe query) never carries a state invariant: no unsat
    # verdict means the certificate is absent and the caller fails closed.
    check parseChcCertificate("sat\n(let ((a!1 (mp ...))) a!1)\n", @["x"]).kind == cckAbsent

  test "arity mismatch and error streams fail closed":
    let raw = "unsat\n(forall ((A Int) (B Int)) (! (= (state A B) true) :weight 0))\nsat"
    check parseChcCertificate(raw, @["x"]).kind == cckRejected
    let errStream = "(error \"line 1: bad\")\nunsat\ntrue\n"
    check parseChcCertificate(errStream, @["x"]).kind == cckRejected

proc freshCarrierIdentityDir(name: string): string =
  let dir = getTempDir() / name
  if dirExists(dir):
    removeDir(dir)
  createDir(dir)
  writeFile(dir / ".axiom_root", "repo\n")
  dir

suite "bytesview carrier identity (#693)":
  test "runIrPipeline stamps the carrier identity beside the examined name":
    let fd = IRFuncDef(name: "carrierX",
      params: @[IRFuncParam(name: "x", ty: IRType(kind: irtBitVec64))],
      retType: IRType(kind: irtBitVec64),
      body: IRExpr(kind: irVar, varName: "x",
                   varType: IRType(kind: irtBitVec64)))
    let ve = ValidatedIrEntry(entry: RuntimeAxiomEntry(name: "examinedX"),
                              funcDef: fd)
    let result = runIrPipeline(ve, lspClient = nil)
    check result.funcName == "examinedX"
    check result.carrierName == some("carrierX")
    let plain = ValidatedIrEntry(
      entry: RuntimeAxiomEntry(name: "plainFn"),
      funcDef: IRFuncDef(name: "plainFn",
        params: @[IRFuncParam(name: "x", ty: IRType(kind: irtBitVec64))],
        retType: IRType(kind: irtBitVec64),
        body: IRExpr(kind: irVar, varName: "x",
                     varType: IRType(kind: irtBitVec64))))
    check runIrPipeline(plain, lspClient = nil).carrierName.isNone

  test "mergeResult persists carrierName in the manifest and the TrustCommit claim":
    let savedAxiomRoot = getEnv("AXIOM_ROOT")
    putEnv("AXIOM_ROOT", "")
    defer: putEnv("AXIOM_ROOT", savedAxiomRoot)
    let base = freshCarrierIdentityDir("ax_bv_manifest_identity")
    let manifestPath = base / "manifest.json"
    var m = loadManifest(manifestPath)
    m.mergeResult("toOpenArray", "libp2p/utils/bytesview.nim", "ir-carrier",
      "certZ3Candidate", "smCLI", some(BvSliceLenDefectCarrierName))
    m.mergeResult("plainFn", "src/plain.nim", "ir-plain", "certGreen", "smFFI")
    m.atomicWriteManifest(manifestPath)
    let j = parseFile(manifestPath)
    check j["entries"][0]["functionName"].getStr == "toOpenArray"
    check j["entries"][0]["carrierName"].getStr == BvSliceLenDefectCarrierName
    check j["entries"][1].hasKey("carrierName") == false
    var reloaded = loadManifest(manifestPath)
    check reloaded.entries[0].carrierName ==
      some(BvSliceLenDefectCarrierName)
    check reloaded.entries[1].carrierName.isNone
    reloaded.mergeResult("toOpenArray", "libp2p/utils/bytesview.nim",
      "ir-carrier", "certZ3Candidate", "smCLI")
    check reloaded.entries[0].carrierName ==
      some(BvSliceLenDefectCarrierName)
    let resolvedRoot = repoRootForPath(manifestPath)
    let journalBase =
      if resolvedRoot.len > 0: resolvedRoot else: manifestPath.parentDir()
    let ids = listCommitIds(journalBase)
    check ids.isOk
    var claimFound = false
    var claimCarrier = ""
    for id in ids.get:
      let rc = readCommit(journalBase, id)
      check rc.isOk
      if rc.get.solverInvocation == "vault-manifest":
        let claim = parseJson(rc.get.claim)
        for e in claim["entries"]:
          if e["functionName"].getStr == "toOpenArray" and
              e.hasKey("carrierName"):
            claimFound = true
            claimCarrier = e["carrierName"].getStr
    check claimFound
    check claimCarrier == BvSliceLenDefectCarrierName

  test "a pre-existing carrier-less manifest loads as none (backward compatible)":
    let base = freshCarrierIdentityDir("ax_bv_manifest_legacy")
    let manifestPath = base / "manifest.json"
    writeFile(manifestPath,
      "{\"version\":2,\"entries\":[{\"modulePath\":\"m.nim\"," &
      "\"functionName\":\"fn\",\"status\":\"certGreen\"," &
      "\"solverMethod\":\"smFFI\",\"lastVerifiedAt\":\"x\"," &
      "\"irHash\":\"h\"}]}\n")
    let m = loadManifest(manifestPath)
    check m.entries.len == 1
    check m.entries[0].functionName == "fn"
    check m.entries[0].carrierName.isNone

suite "CHC outcome semantics (query-error convention)":
  test "emitHornClauses writes the bare nullary error relation":
    let chc = emitHornClauses(
      variables = @["x"],
      initBody = "(= x 0)",
      transBody = "(= x! (+ x 1))",
      propBody = "(< x 0)"
    )
    check "(rule (! (=> (and (state x) (< x 0)) error) :named prop_rule))" in chc
    check ") error)" in chc
    check "(rule (! (=> (and (state x) (< x 0)) (error))" notin chc

  test "parseFixedpointOutput keeps the four outcomes distinct":
    let safe = parseFixedpointOutput("unsat")
    check safe.outcome == coSafe
    check safe.sat == false
    let unsafe = parseFixedpointOutput("sat")
    check unsafe.outcome == coUnsafe
    check unsafe.sat == true
    let unknown = parseFixedpointOutput("unknown")
    check unknown.outcome == coUnknown
    check unknown.sat == false
    let rejected = parseFixedpointOutput(
      "(error \"line 7 column 63: invalid function application\")\nunsat")
    check rejected.outcome == coInvalid
    check rejected.sat == false
    let timedOut = parseFixedpointOutput(
      "(error \"query failed: canceled\")\nunknown")
    check timedOut.outcome == coUnknown
    check timedOut.sat == false

  test "proof cache keeps unknown and safe distinct and fails closed on legacy":
    let dir = getTempDir() / "ax_proof_cache_outcome_" & $getCurrentProcessId()
    createDir(dir)
    try:
      var cache = initProofCache(dir)
      cache.store("fp", "h", "", FixedpointResult(outcome: coUnknown, sat: false))
      let hit = cache.lookup("fp", "h", "")
      check hit.isSome
      check hit.get.result.outcome == coUnknown
      check hit.get.result.sat == false
      let legacy = dir / computeCacheKey("fp2", "h2", "") & ".json"
      writeFile(legacy, "{\"sat\":false,\"invariant\":\"\",\"counterexample\":\"\"}")
      let legacyHit = cache.lookup("fp2", "h2", "")
      check legacyHit.isSome
      check legacyHit.get.result.outcome == coUnknown
      check legacyHit.get.result.sat == false
    finally:
      removeDir(dir)


const
  claimBindModule = "src/claim_bind_fixture.nim"
  claimBindFunc = "claimBindFn"
  claimBindSource = "func claimBindFn(x: int): int = x"

proc claimBindFuncDef(): IRFuncDef =
  let x = irVar("x", irTypeBitVec64())
  IRFuncDef(
    name: claimBindFunc,
    params: @[IRFuncParam(name: "x", ty: irTypeBitVec64())],
    retType: irTypeBitVec64(),
    body: x,
    isRecursive: false,
    preConditions: @[],
    postConditions: @[irGe(x, irLit(0))])

proc claimBindEvidence(leanSource: string): CanonicalLeanEvidence =
  let receiptRes = canonicalLeanKernelCheck(leanSource)
  check receiptRes.isOk()
  let receipt = receiptRes.get()
  let kaaRes = bindReceipt(receipt)
  check kaaRes.isOk()
  let cleRes = newCanonicalLeanEvidence(
    obligationId = "obl:claim-bind-probe",
    proposition = "True",
    leanSource = leanSource,
    kaa = kaaRes.get(),
    toolchainFingerprint = receipt.receiptToolchainFingerprint,
    executionContractDigest = sha256Hex("claim-bind-probe-exec"))
  check cleRes.isOk()
  cleRes.get()

proc claimBindProvedClaim(fd: IRFuncDef): VerifiedClaim =
  let bundle = captureEvidence(fd, soCanonicalDerived, "v1")
  let ctx = ClaimContext(
    subjectId: fd.name,
    sourceIdentity: "",
    specification: bundle.specificationArtifact,
    semanticProfileId: SemanticProfileV1Hash,
    obligationGenerated: fd.postConditions.len > 0,
    supported: true,
    dependenciesSatisfied: true,
    proofSignal: psKernelAccepted,
    evidenceBundle: bundle,
    policyId: "apV1")
  deriveClaim(ctx, apV1)

proc claimBindCached(): CachedPayload =
  let nodeIdStr = claimBindModule & "::" & claimBindFunc
  CachedPayload(
    nodeId: sorterNodeId(nodeIdStr), nodeIdStr: nodeIdStr,
    uapReq: UniversalPipelineRequest(
      language: "nim", modulePath: claimBindModule,
      functionName: claimBindFunc, sourceCode: claimBindSource,
      isKernel: true),
    nodeTf: "fingerprint-claim-bind", cacheHit: false, blocked: false,
    verified: false, summary: default(FunctionVerificationSummary),
    uapOutput: default(UniversalPipelineResult),
    sieveProbability: 0.0, nestingDepth: 0,
    refactorTrigger: RefactorTask(), hasRefactorTrigger: false,
    preSieveDecision: psndProceed)

suite "VS-1.3 claim-bound certificate binding":
  test "canonical kernel evidence attaches the clProved claim to the certificate":
    let leanSource = "theorem claimBindProbeKernel : True := trivial\n"
    let evidence = claimBindEvidence(leanSource)
    let fd = claimBindFuncDef()
    let claim = claimBindProvedClaim(fd)
    check claim.outcome == clProved
    check claim.assurance.kernelChecking
    let nodeIdStr = claimBindModule & "::" & claimBindFunc
    var irMap = initTable[string, IrPipelineResult]()
    irMap[claimBindFunc] = IrPipelineResult(
      funcName: claimBindFunc,
      modulePath: claimBindModule,
      irDigest: "ir-digest-claim-bind",
      smtScript: "(set-logic QF_BV)\n(check-sat)\n",
      leanSource: evidence.cleLeanSource,
      crossValidation: CrossValidationResult(consistent: false),
      z3Sat: true,
      success: true,
      verification: deriveVerdict(vsProved, rkNone, tkCompleted, smBMC, pkDual, psBounded),
      provenance: vpDual,
      backend: vbCanonicalChc,
      actualBackend: vbCanonicalChc,
      fallbackOccurred: false,
      fallbackReason: "",
      requestedBackend: vbCanonicalChc,
      selectedBackend: vbCanonicalChc,
      complexity: 2.0,
      obligationVerdict: generatedObligationVerdict(1),
      verifiedClaim: some(claim),
      evidence: some(evidence))
    var budget = initProofBudget()
    let matchingReq = initOrchestrationProofRequest(
      sorterNodeId(nodeIdStr), "src", 100, 70)
    var budgeted = stage2Budget(claimBindCached(), budget, matchingReq, irMap)
    check budgeted.verified
    check budgeted.evidence.isSome
    check budgeted.verifiedClaim.isSome
    check budgeted.verifiedClaim.get().claimId == claim.claimId
    let proven = stage3Proof(move(budgeted), getTempDir())
    check proven.verified
    check proven.report.status == orchestrationVerified
    check proven.certInput.verifiedClaim.isSome
    check proven.certInput.verifiedClaim.get().claimId == claim.claimId
    let tmp = getTempDir() / ("axiom_claim_bind_" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    let stateDir = tmp / "state"
    let prevState = getEnv("AXIOM_STATE_DIR", "")
    putEnv("AXIOM_STATE_DIR", stateDir)
    try:
      var logLines: seq[string] = @[]
      let ci = proven.certInput
      let ok = writeCertificateFromUapResult(
        tmp, ci.modulePath, ci.functionName, ci.sourceCode,
        ci.kernelVerified, ci.smtlib2, ci.solverStatus, logLines,
        ci.vacuityProven, irHash = ci.irHash,
        leanProposition = ci.leanProposition,
        verifiedClaim = ci.verifiedClaim,
        semanticProfileId = ci.verifiedClaim.get().semanticProfileId,
        obligationVerdict = ci.obligationVerdict,
        evidence = ci.evidence)
      check ok
      let certPath = tmp / (ci.irHash & ".json")
      check fileExists(certPath)
      let cert = parseJson(readFile(certPath))
      check cert["status"].getStr == "certGreen"
      check cert["reason"].getStr == "claim-derived-evidence-corrected"
      check cert["claimBindingContract"].getStr == "claim-v1"
      check cert["claimId"].getStr == claim.claimId
      check cert["specificationId"].getStr == claim.specificationId
      check cert["policyId"].getStr == claim.policyId
      check cert["subjectCommit"].getStr == ""
      check cert["kernel"].getBool == true
      check cert["verificationTier"].getStr == "dual-verified"
      check cert["schemaVersion"].getStr == "axiom.certificate.v3"
      check v3IdentityFromJson(cert) == cert["identityDigest"].getStr
      check verifyCertificateAttestation(cert).ok
      check statusConsistentWithEvidence(cert)
      check isPromotionAllowedStatus(cert["status"].getStr)
      createDir(tmp / "src")
      writeFile(tmp / claimBindModule, claimBindSource)
      let closure = verifyCertificateClosure(
        certPath, tmp, requireJournal = false)
      check closure.status == ccsPass
    finally:
      if prevState.len > 0: putEnv("AXIOM_STATE_DIR", prevState)
      else: delEnv("AXIOM_STATE_DIR")
      try:
        removeDir(tmp)
      except OSError as e:
        stderr.writeLine("claim bind temp cleanup skipped: " & e.msg)

  test "a solver-style clProved claim without canonical evidence is not attached":
    let claim = claimBindProvedClaim(claimBindFuncDef())
    var ir = fixtureIrResult()
    ir.verifiedClaim = some(claim)
    var irMap = initTable[string, IrPipelineResult]()
    irMap[testFunc] = ir
    var budget = initProofBudget()
    let matchingReq = initOrchestrationProofRequest(
      sorterNodeId(testModule & "::" & testFunc), "src", 100, 70)
    var budgeted = stage2Budget(fixtureCached(), budget, matchingReq, irMap)
    check budgeted.verified
    check budgeted.evidence.isNone
    check budgeted.verifiedClaim.isNone
    let proven = stage3Proof(move(budgeted), getTempDir())
    check proven.certInput.verifiedClaim.isNone


const
  negCertModule = "src/neg_cert_fixture.nim"
  negCertFunc = "negCertFn"
  negCertSource = "func negCertFn(x: int): int = x"
  negCertModuleB = "src/neg_cert_fixture_b.nim"
  negCertExaminedB = "negCertExaminedB"
  negCertCarrierB = "negCertCarrierB"
  negCertSourceB = "func negCertExaminedB(x: int): int = x"

proc negCertWitnessFor(modulePath, fnName, tag: string): seq[string] =
  let moduleSha = sha256Hex("neg-module-" & tag)
  let inputSha = sha256Hex("neg-inputs-pre-" & tag)
  let footprintSha = sha256Hex("neg-footprint-pre-" & tag)
  let commandDigest = sha256Hex("nim c -r neg_harness_" & tag & ".nim")
  let outputDigest = sha256Hex("AXIOM_REPLAY_BEGIN\n" & tag & "\nAXIOM_REPLAY_END")
  let envDigest = sha256Hex(join([
    "nimVersion", "2.2.10",
    "nimHash", "nim-hash",
    "stdlibHash", "stdlib-hash",
    "hostPlatform", "linux-x86_64",
    "commandDigest", commandDigest
  ], "\n"))
  witnessEnvelopePayload(WitnessAdapterNim, "acme/subject", modulePath,
    fnName, @["x"], @["3"], "none") &
    inputLiteralsPayload(@["x"], @["3"]) &
    @[
      "propertyViolated=(>= result 4)",
      "replay.verdict=rvAgree",
      "replay.exitCode=0",
      "replay.subjectGitRef=" & repeat('a', 40),
      "replay.treeMerkle=" & repeat('b', 40),
      "replay.moduleSha256=" & moduleSha,
      "replay.moduleSha256AfterRun=" & moduleSha,
      "replay.worktreeStable=true",
      "replay.subjectInputsPre=" & inputSha,
      "replay.subjectInputsPost=" & inputSha,
      "replay.repoFootprintPre=" & footprintSha,
      "replay.repoFootprintPost=" & footprintSha,
      "replay.nimVersion=2.2.10",
      "replay.nimHash=nim-hash",
      "replay.stdlibHash=stdlib-hash",
      "replay.hostPlatform=linux-x86_64",
      "replay.commandDigest=" & commandDigest,
      "replay.outputDigest=" & outputDigest,
      "replay.envDigest=" & envDigest,
      "replay.stubStatus=none",
      "replay.assumptionStatus=none"
    ]

proc negCertFuncDef(fnName: string): IRFuncDef =
  let x = irVar("x", irTypeBitVec64())
  IRFuncDef(
    name: fnName,
    params: @[IRFuncParam(name: "x", ty: irTypeBitVec64())],
    retType: irTypeBitVec64(),
    body: x,
    isRecursive: false,
    preConditions: @[],
    postConditions: @[irGe(x, irLit(0))])

proc negCertDisprovedClaimFor(fnName: string): VerifiedClaim =
  let fd = negCertFuncDef(fnName)
  let bundle = captureEvidence(fd, soCanonicalDerived, "v1")
  let ctx = ClaimContext(
    subjectId: fd.name,
    sourceIdentity: "",
    specification: bundle.specificationArtifact,
    semanticProfileId: SemanticProfileV1Hash,
    obligationGenerated: true,
    supported: true,
    dependenciesSatisfied: true,
    proofSignal: psCounterexample,
    evidenceBundle: bundle,
    policyId: "apV1")
  deriveClaim(ctx, apV1)

proc negCertDisproofIr(examinedFn, modulePath, carrierFn, tag: string): IrPipelineResult =
  let identityFn = if carrierFn.len > 0: carrierFn else: examinedFn
  let carrierOpt = if carrierFn.len > 0: some(carrierFn) else: none(string)
  var verdict = deriveVerdict(vsDisproved, rkNone, tkCompleted, smBMC, pkZ3Bmc, psBounded)
  verdict.solverStatus = solverSat
  IrPipelineResult(
    funcName: examinedFn,
    carrierName: carrierOpt,
    modulePath: modulePath,
    irDigest: "ir-digest-neg-cert-" & tag,
    smtScript: "(set-logic QF_BV)\n(check-sat)\n",
    leanSource: "",
    crossValidation: CrossValidationResult(consistent: false),
    z3Sat: false,
    success: true,
    verification: verdict,
    provenance: vpZ3Bmc,
    backend: vbCanonicalChc,
    actualBackend: vbCanonicalChc,
    fallbackOccurred: false,
    fallbackReason: "",
    requestedBackend: vbCanonicalChc,
    selectedBackend: vbCanonicalChc,
    complexity: 1.0,
    obligationVerdict: generatedObligationVerdict(1),
    verifiedClaim: some(negCertDisprovedClaimFor(identityFn)),
    counterExample: negCertWitnessFor(modulePath, identityFn, tag))

proc negCertCachedFor(modulePath, fnName, source: string): CachedPayload =
  let nodeIdStr = modulePath & "::" & fnName
  CachedPayload(
    nodeId: sorterNodeId(nodeIdStr),
    nodeIdStr: nodeIdStr,
    uapReq: UniversalPipelineRequest(
      language: "nim",
      modulePath: modulePath,
      functionName: fnName,
      sourceCode: source,
      isKernel: true),
    nodeTf: "fingerprint-neg-cert",
    cacheHit: false,
    blocked: false,
    verified: false,
    summary: default(FunctionVerificationSummary),
    uapOutput: default(UniversalPipelineResult),
    sieveProbability: 0.0,
    nestingDepth: 0,
    refactorTrigger: RefactorTask(),
    hasRefactorTrigger: false,
    preSieveDecision: psndProceed)

proc negCertCleanup(dir: string) =
  try:
    removeDir(dir)
  except CatchableError:
    # axiom:best-effort(test temp directory cleanup; outcome already asserted)
    discard

suite "VS-1.4 negative claim-bound certificate emission":
  test "a replay-agreed disproof binds a certRed claim-v1 certificate through both lanes":
    let claimA = negCertDisprovedClaimFor(negCertFunc)
    let claimB = negCertDisprovedClaimFor(negCertCarrierB)
    check claimA.outcome == clDisproved
    check claimB.outcome == clDisproved
    let idA = negCertModule & "::" & negCertFunc
    let idB = negCertModuleB & "::" & negCertExaminedB
    let irA = negCertDisproofIr(negCertFunc, negCertModule, "", "a")
    let irB = negCertDisproofIr(negCertExaminedB, negCertModuleB, negCertCarrierB, "b")
    let witnessA = negCertWitnessFor(negCertModule, negCertFunc, "a")
    check propositionDisprovedPayloadProblem(witnessA) == ""
    check propositionDisprovedPayloadProblem(irB.counterExample) == ""

    # Sequential terminal on the stage-2/stage-3 path: refuted, not verified,
    # with the replay witness + clDisproved claim attached.
    var irMap = initTable[string, IrPipelineResult]()
    irMap[negCertFunc] = irA
    var budget = initProofBudget()
    let matchingReq = initOrchestrationProofRequest(
      sorterNodeId(idA), negCertSource, 100, 70)
    var budgeted = stage2Budget(
      negCertCachedFor(negCertModule, negCertFunc, negCertSource),
      budget, matchingReq, irMap)
    check not budgeted.verified
    check budgeted.counterExample.len == witnessA.len
    check budgeted.verifiedClaim.isSome
    check budgeted.verifiedClaim.get().claimId == claimA.claimId
    check budgeted.uapOutput.smtTrack.solverStatus == "sat"
    check budgeted.uapOutput.translation.smt2.len > 0
    let proven = stage3Proof(move(budgeted), getTempDir())
    check not proven.verified

    # Full batch runs on both lanes. Node A is the plain case; node B is
    # wave-faced (examined name != carrier name) so its certificate identity
    # and witness target must follow the carrier name.
    let seqVault = getTempDir() / ("axiom_negcert_seq_" & $getCurrentProcessId())
    let parVault = getTempDir() / ("axiom_negcert_par_" & $getCurrentProcessId())
    let prevSkip = getEnv("AXIOM_SKIP_SOLVER_CHECK")
    let prevWorkers = getEnv("AXIOM_PROVE_WORKERS")
    for v in [seqVault, parVault]:
      negCertCleanup(v)
      createDir(v)
      createDir(v / "src")
      writeFile(v / negCertModule, negCertSource)
      writeFile(v / negCertModuleB, negCertSourceB)
    try:
      putEnv("AXIOM_SKIP_SOLVER_CHECK", "1")
      let state = initSorterState(@[
        makeSorterNode(negCertModule, negCertFunc, sorterNodeId(idA), @[]),
        makeSorterNode(negCertModuleB, negCertExaminedB, sorterNodeId(idB), @[])])
      let reqs = @[
        initOrchestrationProofRequest(
          nodeId = sorterNodeId(idA), sourceCode = negCertSource,
          stateValue = 100, inputDelta = 70),
        initOrchestrationProofRequest(
          nodeId = sorterNodeId(idB), sourceCode = negCertSourceB,
          stateValue = 100, inputDelta = 70)]
      putEnv("AXIOM_PROVE_WORKERS", "1")
      parallelDepthBatchRuns = 0
      let seqRep = runBatchUapOrchestration(state, reqs, seqVault,
        preComputedIrResults = @[irA, irB])
      check parallelDepthBatchRuns == 0
      putEnv("AXIOM_PROVE_WORKERS", "2")
      parallelDepthBatchRuns = 0
      let parRep = runBatchUapOrchestration(state, reqs, parVault,
        preComputedIrResults = @[irA, irB])
      check parallelDepthBatchRuns == 1

      var identities: array[2, seq[string]]
      let expected = [
        (idA, negCertModule, negCertFunc, negCertSource, claimA),
        (idB, negCertModuleB, negCertCarrierB, negCertSourceB, claimB)]
      for laneIdx, (rep, vault) in [(seqRep, seqVault), (parRep, parVault)]:
        check rep.persistFailures.len == 0
        check rep.uapResults.len == 0
        check rep.orchestrationReport.nodeReports.len == 2
        var seen = 0
        for (nodeIdStr, modulePath, expectedFn, source, claim) in expected:
          var nr: OrchestrationNodeReport
          var found = false
          for cand in rep.orchestrationReport.nodeReports:
            if sorterNodeIdString(cand.nodeId) == nodeIdStr:
              nr = cand
              found = true
              break
          check found
          check nr.status == orchestrationProofFailed
          check nr.evidenceLogJson == "UAP failed"
          check nr.vaultPath.len > 0
          let expectedPath = vault / (sha256Hex(modulePath & expectedFn & source) & ".json")
          check nr.vaultPath == expectedPath
          check fileExists(expectedPath)
          let cert = parseJson(readFile(expectedPath))
          check cert["functionName"].getStr == expectedFn
          check cert["modulePath"].getStr == modulePath
          check cert["status"].getStr == "certRed"
          check cert["reason"].getStr == "claim-derived"
          check cert["claimBindingContract"].getStr == "claim-v1"
          check cert["claimId"].getStr == claim.claimId
          check cert["specificationId"].getStr == claim.specificationId
          check cert["policyId"].getStr == claim.policyId
          check cert["solverStatus"].getStr == "sat"
          check cert["subjectCommit"].getStr == repeat('a', 40)
          check cert["solverMeta"]["z3Executed"].getBool == true
          check v3IdentityFromJson(cert) == cert["identityDigest"].getStr
          check verifyCertificateAttestation(cert).ok
          check not isPromotionAllowedStatus(cert["status"].getStr)
          let closure = verifyCertificateClosure(expectedPath, vault, requireJournal = false)
          check closure.status == ccsPass
          identities[laneIdx].add(cert["identityDigest"].getStr)
          seen += 1
        check seen == 2
      check identities[0] == identities[1]
    finally:
      if prevSkip.len == 0: delEnv("AXIOM_SKIP_SOLVER_CHECK")
      else: putEnv("AXIOM_SKIP_SOLVER_CHECK", prevSkip)
      if prevWorkers.len == 0: delEnv("AXIOM_PROVE_WORKERS")
      else: putEnv("AXIOM_PROVE_WORKERS", prevWorkers)
      negCertCleanup(seqVault)
      negCertCleanup(parVault)

  test "a disproof without an attachable witness stays unbound (no certificate, no persist failure)":
    # A solver-derived clDisproved claim is present but no replay witness was
    # agreed: the terminal still reports failed, yet no negative certificate
    # may be minted and the persist failure list stays clean.
    var noWitness = negCertDisproofIr(negCertFunc, negCertModule, "", "nw")
    noWitness.counterExample = @[]
    var irMap = initTable[string, IrPipelineResult]()
    irMap[negCertFunc] = noWitness
    var budget = initProofBudget()
    let matchingReq = initOrchestrationProofRequest(
      sorterNodeId(negCertModule & "::" & negCertFunc), negCertSource, 100, 70)
    var budgeted = stage2Budget(
      negCertCachedFor(negCertModule, negCertFunc, negCertSource),
      budget, matchingReq, irMap)
    check not budgeted.verified
    check budgeted.verifiedClaim.isNone
    check budgeted.counterExample.len == 0

    # A schema-valid witness for a different target also fails the attach guard.
    var wrongTarget = negCertDisproofIr(negCertFunc, negCertModule, "", "wt")
    wrongTarget.counterExample = @[]
    for line in negCertWitnessFor(negCertModule, negCertFunc, "wt"):
      if line.startsWith("witness.target="):
        wrongTarget.counterExample.add("witness.target=src/other.nim::other")
      else:
        wrongTarget.counterExample.add(line)
    var irMap2 = initTable[string, IrPipelineResult]()
    irMap2[negCertFunc] = wrongTarget
    var budget2 = initProofBudget()
    var budgeted2 = stage2Budget(
      negCertCachedFor(negCertModule, negCertFunc, negCertSource),
      budget2, matchingReq, irMap2)
    check not budgeted2.verified
    check budgeted2.verifiedClaim.isNone

    let vault = getTempDir() / ("axiom_negcert_none_" & $getCurrentProcessId())
    negCertCleanup(vault)
    createDir(vault)
    let prevSkip = getEnv("AXIOM_SKIP_SOLVER_CHECK")
    let prevWorkers = getEnv("AXIOM_PROVE_WORKERS")
    try:
      putEnv("AXIOM_SKIP_SOLVER_CHECK", "1")
      putEnv("AXIOM_PROVE_WORKERS", "1")
      let state = initSorterState(@[
        makeSorterNode(negCertModule, negCertFunc,
          sorterNodeId(negCertModule & "::" & negCertFunc), @[])])
      let reqs = @[initOrchestrationProofRequest(
        nodeId = sorterNodeId(negCertModule & "::" & negCertFunc),
        sourceCode = negCertSource, stateValue = 100, inputDelta = 70)]
      let rep = runBatchUapOrchestration(state, reqs, vault,
        preComputedIrResults = @[noWitness])
      check rep.persistFailures.len == 0
      check rep.orchestrationReport.nodeReports.len == 1
      let nr = rep.orchestrationReport.nodeReports[0]
      check nr.status == orchestrationProofFailed
      check nr.vaultPath.len == 0
      let certPath = vault / (sha256Hex(negCertModule & negCertFunc & negCertSource) & ".json")
      check not fileExists(certPath)
    finally:
      if prevSkip.len == 0: delEnv("AXIOM_SKIP_SOLVER_CHECK")
      else: putEnv("AXIOM_SKIP_SOLVER_CHECK", prevSkip)
      if prevWorkers.len == 0: delEnv("AXIOM_PROVE_WORKERS")
      else: putEnv("AXIOM_PROVE_WORKERS", prevWorkers)
      negCertCleanup(vault)
