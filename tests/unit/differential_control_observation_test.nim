## Differential control carrier observation (#1760) — unit guards.
##
## Root cause chain measured on main before the fix: the differential CONTROL
## carrier was synthesized but never dispatched (NOT_REQUIRED/PENDING/
## NOT_ATTEMPTED/PRE_SIEVED), and an explicitly targeted control ended
## PENDING/INCONCLUSIVE. This suite pins the generalized rules:
##   1. VDA: a control SAT fails the run closed with basis SPEC_INJECTION
##      (adopted_model_observation_contract §2.6 criterion 6, §4 row 3).
##   2. runOutcome serialization: the differential observation is present only
##      when a differential lane ran, and SPEC_INJECTION is a FAIL-only basis.
##   3. loop_driver: the claim-scoped IR result map is examined-keyed and a
##      differential CONTROL result is never stored in it (the control rides
##      its own observation channel), and the control observation terminal is a
##      distinct pre-sieve admission decision.

import std/[json, options, os, strutils, tables, unittest]

import ../../src/core/axiom_pragmas
import ../../src/core/trusted/axiom_ir
import ../../src/core/trusted/verification_result_types as vrt
import ../../src/verification/accounting/run_accounting
import ../../src/verification/obligation/verification_decision_authority
import ../../src/verification/batch_uap/ir_pipeline_runner
import ../../src/verification/batch_uap/loop_driver
import ../../src/verification/batch_uap/stages
import ../../src/sieve/sieve_types

proc emptyAccounting(): RunAccounting =
  RunAccounting(runOutcome: RunOutcome(planComplete: true,
    executionComplete: true, verificationComplete: false))

suite "differential control — VDA spec-injection indictment":
  test "control-sat fails the run closed with basis SPEC_INJECTION":
    let decided = evaluateRunOutcome(emptyAccounting(),
      NoObligationProvenance(), factGateActive = false, subjectBound = true,
      evidenceEstablished = true, differential = doControlSat)
    check decided.verdict == vrFail
    check decided.basis == rbSpecInjection
    check $gateVerdictProjection(decided) == "FAIL"
    check decided.differential == doControlSat

  test "control-sat ranks ahead of a replay-confirmed disproof":
    var accounting = emptyAccounting()
    accounting.proofFailedCount = 1
    let decided = evaluateRunOutcome(accounting, NoObligationProvenance(),
      factGateActive = false, subjectBound = true, evidenceEstablished = true,
      differential = doControlSat)
    check decided.verdict == vrFail
    check decided.basis == rbSpecInjection

  test "no differential keeps the pre-existing FAIL/DISPROVED decision":
    var accounting = emptyAccounting()
    accounting.proofFailedCount = 1
    let decided = evaluateRunOutcome(accounting, NoObligationProvenance(),
      factGateActive = false, subjectBound = true, evidenceEstablished = true)
    check decided.verdict == vrFail
    check decided.basis == rbDisproved
    check decided.differential == doNone

suite "differential control — runOutcome serialization":
  test "differential key is absent when no differential lane ran":
    let decided = evaluateRunOutcome(emptyAccounting(), NoObligationProvenance(),
      factGateActive = false, subjectBound = true, evidenceEstablished = false)
    check not runOutcomeToJson(decided).hasKey("differential")

  test "differential spelling round-trips through the vocabulary":
    check parseDifferential("control-unsat") == doControlUnsat
    check parseDifferential("control-sat") == doControlSat
    check parseDifferential("defect-sat/control-unsat") == doDefectSatControlUnsat
    check parseDifferential("defect-sat/control-unobserved") == doDefectSatControlUnobserved
    # fail-closed: an unknown spelling is never a verdict input
    check parseDifferential("control-whatever") == doNone
    check parseDifferential("") == doNone

  test "differential is emitted beside the verdict, never as a verdict":
    var accounting = emptyAccounting()
    accounting.proofFailedCount = 1
    let decided = evaluateRunOutcome(accounting, NoObligationProvenance(),
      factGateActive = false, subjectBound = true, evidenceEstablished = true,
      differential = doDefectSatControlUnsat)
    let j = runOutcomeToJson(decided)
    check j{"differential"}.getStr() == "defect-sat/control-unsat"
    check j{"verdict"}.getStr() == "FAIL"
    check j{"basis"}.getStr() == "DISPROVED"

suite "differential control — claim map ownership":
  test "a claim result attaches by its module and examined name":
    var irResultMap = initTable[string, IrPipelineResult]()
    irResultMap["m.nim::toBytes"] = IrPipelineResult(
      funcName: "toBytes", modulePath: "m.nim", carrierName: some("defectCarrier"),
      success: false, verification: vrt.makeInconclusive(vrt.rkNone))
    let got = scopedIrResultForNode(irResultMap, "m.nim::toBytes")
    check got.funcName == "toBytes"
    check got.carrierName.isSome
    check got.carrierName.get == "defectCarrier"

  test "a foreign module's result never attaches to the node":
    var irResultMap = initTable[string, IrPipelineResult]()
    irResultMap["other.nim::toBytes"] = IrPipelineResult(
      funcName: "toBytes", modulePath: "other.nim", carrierName: some("defectCarrier"),
      success: false, verification: vrt.makeInconclusive(vrt.rkNone))
    check scopedIrResultForNode(irResultMap, "m.nim::toBytes").funcName.len == 0

  test "control observation is distinct from the claim/disproof decisions":
    let controlIr = IrPipelineResult(
      funcName: "ticketWaitSigningControl", modulePath: "m.nim",
      controlCarrier: true, z3Sat: true, success: true,
      verification: vrt.makeInconclusive(vrt.rkEvidenceRejected))
    check isControlCarrierResult(controlIr)
    check not (controlIr.verification.status == vsDisproved)
    let fatalSieve = SieveVerdict(blocked: true, probabilityScore: 0.5,
      appliedRules: @[RuleResult(verdict: "blocked_non_routine")])
    let decision = decidePreSieveNode(fatalSieve,
      0.5, hasScopedIrResult = true, irDisproved = false,
      irControlUnsat = true)
    check decision == psndControlTerminal
    check preSieveAttemptsObligations(decision)
    # without the control observation the same node stays PRE-SIEVED
    let plain = decidePreSieveNode(fatalSieve,
      0.5, hasScopedIrResult = true, irDisproved = false)
    check plain == psndPreSieved

  test "a plain claim result is not a control carrier":
    let claimIr = IrPipelineResult(
      funcName: "toBytes", modulePath: "m.nim", success: false,
      verification: vrt.makeInconclusive(vrt.rkNone))
    check not isControlCarrierResult(claimIr)

  test "scoped-IR requirement: control-UNSAT carves out only with a scoped IR result":
    let fatalSieve = SieveVerdict(blocked: true, probabilityScore: 0.5,
      appliedRules: @[RuleResult(verdict: "blocked_non_routine")])
    # An unscoped control-UNSAT observation cannot carve out the fatal block.
    let unscoped = decidePreSieveNode(fatalSieve, 0.5,
      hasScopedIrResult = false, irDisproved = false, irControlUnsat = true)
    check unscoped == psndPreSieved
    check not preSieveAttemptsObligations(unscoped)
    # A scoped control-UNSAT observation is terminal and proceeds to attempt.
    let scoped = decidePreSieveNode(fatalSieve, 0.5,
      hasScopedIrResult = true, irDisproved = false, irControlUnsat = true)
    check scoped == psndControlTerminal
    check preSieveAttemptsObligations(scoped)

suite "differential control — negative guards (#1754)":
  proc satisfiedAccounting(): RunAccounting =
    var acc = emptyAccounting()
    acc.requiredCount = 1
    acc.satisfiedCount = 1
    acc.satisfiedByFresh = 1
    acc.attemptedCount = 1
    acc.runOutcome.verificationComplete = true
    acc

  test "control-SAT ranks ahead of a satisfied PASS candidate":
    let decided = evaluateRunOutcome(satisfiedAccounting(),
      NoObligationProvenance(universeEnumerated: true, source: "test"),
      factGateActive = false, subjectBound = true, evidenceEstablished = false,
      differential = doControlSat)
    check decided.verdict == vrFail
    check decided.basis == rbSpecInjection
    check decided.verdict != vrPass
    check gateVerdictProjection(decided) == gvFail
    let j = runOutcomeToJson(decided)
    check j{"verdict"}.getStr() == "FAIL"
    check j{"basis"}.getStr() == "SPEC_INJECTION"

  test "control-SAT ranks ahead of PASSED_UNSEALED INCONCLUSIVE":
    var acc = emptyAccounting()
    acc.requiredCount = 1
    acc.passedUnsealedCount = 1
    acc.attemptedCount = 1
    let decided = evaluateRunOutcome(acc, NoObligationProvenance(
      universeEnumerated: true, source: "test"), factGateActive = false,
      subjectBound = true, differential = doControlSat)
    check decided.verdict == vrFail
    check decided.basis == rbSpecInjection

  test "PASSED_UNSEALED never PASS even with a satisfied sibling unit":
    var acc = satisfiedAccounting()
    acc.requiredCount = 2
    acc.passedUnsealedCount = 1
    acc.runOutcome.verificationComplete = false
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"),
      factGateActive = false, subjectBound = true)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    check decided.verdict != vrPass

  test "control-UNSAT observation alone never indicts (no FAIL, no DISPROVED)":
    let decided = evaluateRunOutcome(emptyAccounting(),
      NoObligationProvenance(universeEnumerated: true, source: "test"),
      factGateActive = false, subjectBound = true, evidenceEstablished = false,
      differential = doControlUnsat)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    check decided.basis != rbSpecInjection
    check decided.basis != rbDisproved
    check decided.verdict != vrFail

  test "control-UNSAT beside a satisfied run does not mask PASS":
    let decided = evaluateRunOutcome(satisfiedAccounting(),
      NoObligationProvenance(universeEnumerated: true, source: "test"),
      factGateActive = false, subjectBound = true, evidenceEstablished = false,
      differential = doControlUnsat)
    check decided.verdict == vrPass
    check decided.basis == rbProven

  test "control-UNSAT beside a replay-confirmed disproof keeps FAIL/DISPROVED":
    var acc = emptyAccounting()
    acc.proofFailedCount = 1
    let decided = evaluateRunOutcome(acc, NoObligationProvenance(),
      factGateActive = false, subjectBound = true, evidenceEstablished = true,
      differential = doDefectSatControlUnsat)
    check decided.verdict == vrFail
    check decided.basis == rbDisproved
    check decided.basis != rbSpecInjection
    check decided.differential == doDefectSatControlUnsat

  test "an unestablished disproof beside control-UNSAT stays FAIL/NONE":
    var acc = emptyAccounting()
    acc.proofFailedCount = 1
    let decided = evaluateRunOutcome(acc, NoObligationProvenance(),
      factGateActive = false, subjectBound = true, evidenceEstablished = false,
      differential = doDefectSatControlUnsat)
    check decided.verdict == vrFail
    check decided.basis == rbNone

  test "differential is never inferred from proof failure alone":
    var acc = emptyAccounting()
    acc.proofFailedCount = 1
    let decided = evaluateRunOutcome(acc, NoObligationProvenance(),
      factGateActive = false, subjectBound = true, evidenceEstablished = true)
    check decided.differential == doNone
    check decided.basis == rbDisproved
