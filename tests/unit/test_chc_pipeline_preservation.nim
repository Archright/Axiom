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

import std/[json, os, strutils, tables, unittest]
import core/contracts/universal_pipeline_contract
import core/function_verification_summary
import core/orchestrator/orchestrator_request_types
import core/orchestrator/orchestrator_types
import core/proof/proof_budget
import core/sorter/sorter_core
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/axiom_pragmas
import core/trusted/verification_result_types
import core/types/certificate_types
import core/types/pipeline_core_types
import core/types/refactor_task_types
import core/types/solver_types
import core/types/verification_tier
import verification/batch_uap/ir_pipeline_runner
import verification/obligation/obligation_ir
import verification/batch_uap/loop_driver
import verification/batch_uap/stages
import verification/cert_promotion
import verification/cert_writer
import verification/cross_validation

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