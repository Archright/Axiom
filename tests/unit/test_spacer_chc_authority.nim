import std/unittest
import core/contracts/universal_pipeline_contract
import core/orchestrator/orchestrator_report_types
import core/sorter/sorter_core
import core/types/pipeline_core_types
import verification/batch_uap/stages
import verification/spacer_integration_gate

## Spacer/CHC is Z3-only candidate evidence. It must never be projected as a
## Lean kernel acceptance, a hard VERIFIED result, or VKD=1.0000.

suite "Spacer/CHC authority":
  test "empty and error solver output is rejected":
    check not isLinearArithmetic("")
    check not isLinearArithmetic(" \n\t ")
    check not isValidSpacerInvariant("")
    check not isValidSpacerInvariant(" \n\t ")
    check not isValidSpacerInvariant("(error \"model is not available\")")

  test "Spacer candidate cannot claim Lean or VKD":
    let candidate = IntegrationResult(
      success: true,
      strategy: "spacer_bypass",
      invariantSource: "(>= x 0)",
      leanHint: "have hint : x ≥ 0 := by omega",
      solverTimeMs: 1,
      status: "inductive_valid"
    )
    let output = toUniversalPipelineResult(candidate, "mod.nim::fn")
    check output.leanTrack.verified == false
    check output.smtTrack.verified == false
    check output.vkdFixed4.len == 0
    check output.verificationVerdict == "INDUCTIVE_VALID"
    check output.smtTrack.solverStatus == "sat"

  test "CHC candidate is preserved as soft truth, not discarded or promoted":
    let candidate = IntegrationResult(
      success: true,
      strategy: "spacer_bypass",
      invariantSource: "(>= x 0)",
      leanHint: "have hint : x ≥ 0 := by omega",
      solverTimeMs: 1,
      status: "inductive_valid"
    )
    let output = toUniversalPipelineResult(candidate, "mod.nim::fn")
    let req = UniversalPipelineRequest(
      modulePath: "mod.nim",
      functionName: "fn",
      sourceCode: "func fn(x: int): int = x"
    )
    let final = buildFinalNodeReport(sorterNodeId("mod.nim::fn"), req, output)
    check final.status == orchestrationInductiveValid
    check final.report.status == orchestrationInductiveValid
    check final.report.assuranceTier == "z3-verified"
    check final.certInput.status == orchestrationInductiveValid
    check final.certInput.kernelVerified == false
    check final.certInput.solverStatus == "sat"