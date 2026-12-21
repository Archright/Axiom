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
import verification/cross_validation
import verification/solver/fixedpoint_engine
import verification/solver/proof_cache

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
      check wave["summary"]["verified"].getInt() == 1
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

suite "real ir_pipeline_runner CHC branch (#1123)":
  test "Spacer UNSAT with empty candidate is preserved via the real pipeline":
    let r = runIrPipeline(realPipelineFixture(), lspClient = nil)
    check r.provenance == vpInductiveLoop
    check r.success
    check r.verification.solverStatus == solverUnsat
    check r.verification.solverMethod == smCHC
    check r.verification.provenance == pkSpacer
    check isUnboundedProved(r.verification)
    check r.obligationVerdict.kind == ogrGenerated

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
