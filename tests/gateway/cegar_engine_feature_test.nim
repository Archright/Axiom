## CEGAR Engine Feature Test.
## Verifies the CEGAR refinement loop and PDR integration.
##
## Tests:
##   - CegarResult type structure
##   - DefaultZ3TimeoutMs constant
##   - PDR engine integration (non-converged fallback)

import std/strutils
import std/unittest
import verification/cegar_engine
import verification/cegar_adapter
import core/boundary/verification_interface
import core/orchestrator/cfg_builder
import core/orchestrator/orchestrator_topology_worker
import core/orchestrator/orchestrator_types
import core/orchestrator/protocols
import core/results
import core/sorter/sorter_core
import core/symbolic_types_expr
import core/crypto/hash_kernel

suite "CEGAR Engine — Core Interface":

  test "DefaultZ3TimeoutMs is 5000ms":
    ## Given the DefaultZ3TimeoutMs constant
    ## When checked
    ## Then it is 5000ms (5 second Z3 timeout)
    check DefaultZ3TimeoutMs == 5000

  test "DeterministicThreshold is 3":
    ## Given the DeterministicThreshold constant
    ## When checked
    ## Then CEGAR runs at least 3 iterations before LLM refinement
    check DeterministicThreshold == 3

  test "pdrEngineEnabled is true by default":
    ## Given the pdrEngineEnabled flag
    ## When checked
    ## Then PDR/IC3 is enabled before CEGAR iterations
    check pdrEngineEnabled == true

const benignLoopSource = """
proc countUp(n: int): int =
  var i = 0
  while i < n:
    i = i + 1
  result = i
"""

proc benignLoopCfg(): ControlFlowGraph =
  let cfgRes = buildControlFlowGraph(benignLoopSource)
  doAssert cfgRes.isOk
  cfgRes.get

proc constantZ3Check(value: bool): CegarZ3CheckFn {.raises: [].} =
  result = proc(query: string): bool {.closure, gcsafe, raises: [CatchableError].} =
    value

proc constantCegarResult(verdict: CegarEngineVerdict; invariants: seq[SymSExpr]; iterations: int): CegarCallback {.raises: [].} =
  result = proc(cfg: ControlFlowGraph; headerId: int; z3Check: proc(query: string): bool {.closure, gcsafe, raises: [CatchableError].}; budgetMs: int64): CegarEngineResult {.closure, gcsafe, raises: [CatchableError].} =
    CegarEngineResult(verdict: verdict, provedInvariants: invariants, iterations: iterations, elapsedMs: 1'i64)

const GoalQuery = "(assert (and (>= i 0) (<= i 1000000))) (check-sat)"

type GoalCheckState = ref object
  sawGoal*: bool
  acceptGoal*: bool

proc goalAwareCheck(state: GoalCheckState): CegarZ3CheckFn {.raises: [].} =
  ## Accepts every synthesis query (so a candidate invariant is found and the
  ## candidate set converges) but only accepts the explicit goal query when
  ## acceptGoal is true. This isolates actual goal discharge from convergence.
  result = proc(query: string): bool {.closure, gcsafe, raises: [CatchableError].} =
    if query == GoalQuery:
      state.sawGoal = true
      return state.acceptGoal
    true

suite "CEGAR Discharge Projection":

  test "fixed-point convergence without goal discharge is unresolved and keeps candidate hints":
    let cfg = benignLoopCfg()
    let headerId = findPrimaryLoopHeader(cfg)
    check headerId >= 0
    let result = runCegarLoop(cfg, headerId, constantZ3Check(true), maxIterations = 5, budgetMs = 5000'i64)
    check result.verdict == cegarUnresolved
    check result.verdict != cegarProven
    check result.provedInvariants.len > 0

  test "candidate set with no accepted invariant is unresolved and not proven":
    let cfg = benignLoopCfg()
    let headerId = findPrimaryLoopHeader(cfg)
    check headerId >= 0
    let result = runCegarLoop(cfg, headerId, constantZ3Check(false), maxIterations = 5, budgetMs = 5000'i64)
    check result.verdict == cegarUnresolved
    check result.verdict != cegarProven
    check result.provedInvariants.len == 0

  test "budget exhaustion stays a distinct timeout verdict":
    let cfg = benignLoopCfg()
    let headerId = findPrimaryLoopHeader(cfg)
    check headerId >= 0
    let result = runCegarLoop(cfg, headerId, constantZ3Check(true), maxIterations = 5, budgetMs = 0'i64)
    check result.verdict == cegarBudgetExceeded
    check result.verdict != cegarUnresolved
    check result.verdict != cegarProven

  test "canonical adapter maps unresolved to non-proof error":
    check toCanonical(cegarUnresolved) == cvError
    check toCanonical(cegarProven) == cvProved

  test "alternate fallback does not project unresolved convergence as verified":
    let nodeId = sorterNodeId("mod.nim::countUp")
    let candidates = @[sGe(sVar("i"), sConst(0))]
    let cegarRun = constantCegarResult(cegarUnresolved, candidates, 2)
    let z3Check = constantZ3Check(false)
    let (status, smtlib2, evidence, isAbstracted) = applyCegarAbstraction(
      nodeId, default(ControlFlowGraph), 0, z3Check, 0'i64, 1000,
      cegarRun = cegarRun, encodeSmtlib2 = encodeProvedInvariantsSmtlib2)
    check status == orchestrationNotVerifiable
    check status != orchestrationVerified
    check status != orchestrationTimedOut
    check "(declare-const i Int)" in smtlib2
    check "candidateCount\":1" in evidence
    check not isAbstracted

  test "alternate fallback does not project the legacy proven verdict as verified":
    let nodeId = sorterNodeId("mod.nim::countUp")
    let candidates = @[sGe(sVar("i"), sConst(0))]
    let cegarRun = constantCegarResult(cegarProven, candidates, 2)
    let z3Check = constantZ3Check(false)
    let (status, smtlib2, evidence, _) = applyCegarAbstraction(
      nodeId, default(ControlFlowGraph), 0, z3Check, 0'i64, 1000,
      cegarRun = cegarRun, encodeSmtlib2 = encodeProvedInvariantsSmtlib2)
    check status == orchestrationNotVerifiable
    check status != orchestrationVerified
    check "(declare-const i Int)" in smtlib2
    check "CegarUnresolved" in evidence

  test "alternate fallback keeps budget exhaustion distinct as timeout":
    let nodeId = sorterNodeId("mod.nim::countUp")
    let cegarRun = constantCegarResult(cegarBudgetExceeded, @[], 0)
    let z3Check = constantZ3Check(false)
    let (status, _, evidence, _) = applyCegarAbstraction(
      nodeId, default(ControlFlowGraph), 0, z3Check, 0'i64, 1000,
      cegarRun = cegarRun, encodeSmtlib2 = encodeProvedInvariantsSmtlib2)
    check status == orchestrationTimedOut
    check status != orchestrationNotVerifiable
    check "CegarBudgetExceeded" in evidence

  test "fixed-point convergence with an accepted goal query discharges the goal":
    let cfg = benignLoopCfg()
    let headerId = findPrimaryLoopHeader(cfg)
    check headerId >= 0
    let state = GoalCheckState(acceptGoal: true)
    let result = runCegarLoop(cfg, headerId, goalAwareCheck(state),
      maxIterations = 5, budgetMs = 5000'i64, goalQuery = GoalQuery)
    check state.sawGoal
    check result.verdict == cegarProven
    check result.goalDischarged
    check result.goalEvidenceDigest == "sha256:" & sha256Hex(GoalQuery)

  test "fixed-point convergence with a rejected goal query stays unresolved":
    let cfg = benignLoopCfg()
    let headerId = findPrimaryLoopHeader(cfg)
    check headerId >= 0
    let state = GoalCheckState(acceptGoal: false)
    let result = runCegarLoop(cfg, headerId, goalAwareCheck(state),
      maxIterations = 5, budgetMs = 5000'i64, goalQuery = GoalQuery)
    check state.sawGoal
    check result.verdict == cegarUnresolved
    check not result.goalDischarged
    check result.goalEvidenceDigest.len == 0
    check result.provedInvariants.len > 0

  test "canonical adapter requires goal discharge evidence for cvProved":
    let legacy = CegarEngineResult(verdict: cegarProven, iterations: 2, elapsedMs: 1'i64)
    check toCanonical(legacy).verdict == cvError
    let discharged = CegarEngineResult(verdict: cegarProven, iterations: 2,
      elapsedMs: 1'i64, goalDischarged: true,
      goalEvidenceDigest: "sha256:" & sha256Hex(GoalQuery))
    check toCanonical(discharged).verdict == cvProved

  test "alternate fallback positive control: actual goal discharge yields verified":
    let nodeId = sorterNodeId("mod.nim::countUp")
    let cfg = benignLoopCfg()
    let headerId = findPrimaryLoopHeader(cfg)
    check headerId >= 0
    let cegarRun: CegarCallback = proc(cfg: ControlFlowGraph; headerId: int;
        z3Check: proc(query: string): bool {.closure, gcsafe, raises: [CatchableError].};
        budgetMs: int64): CegarEngineResult {.closure, gcsafe, raises: [CatchableError].} =
      runCegarLoop(cfg, headerId, z3Check, maxIterations = 5,
        budgetMs = budgetMs, goalQuery = GoalQuery)
    let state = GoalCheckState(acceptGoal: true)
    let (status, smtlib2, evidence, isAbstracted) = applyCegarAbstraction(
      nodeId, cfg, headerId, goalAwareCheck(state), 0'i64, 5000,
      cegarRun = cegarRun, encodeSmtlib2 = encodeProvedInvariantsSmtlib2)
    check state.sawGoal
    check status == orchestrationVerified
    check "CegarProven" in evidence
    check "goalEvidence" in evidence
    check "(check-sat)" in smtlib2
    check isAbstracted

  test "alternate fallback negative control: rejected goal stays not verifiable":
    let nodeId = sorterNodeId("mod.nim::countUp")
    let cfg = benignLoopCfg()
    let headerId = findPrimaryLoopHeader(cfg)
    check headerId >= 0
    let cegarRun: CegarCallback = proc(cfg: ControlFlowGraph; headerId: int;
        z3Check: proc(query: string): bool {.closure, gcsafe, raises: [CatchableError].};
        budgetMs: int64): CegarEngineResult {.closure, gcsafe, raises: [CatchableError].} =
      runCegarLoop(cfg, headerId, z3Check, maxIterations = 5,
        budgetMs = budgetMs, goalQuery = GoalQuery)
    let state = GoalCheckState(acceptGoal: false)
    let (status, smtlib2, evidence, isAbstracted) = applyCegarAbstraction(
      nodeId, cfg, headerId, goalAwareCheck(state), 0'i64, 5000,
      cegarRun = cegarRun, encodeSmtlib2 = encodeProvedInvariantsSmtlib2)
    check state.sawGoal
    check status == orchestrationNotVerifiable
    check status != orchestrationVerified
    check "CegarUnresolved" in evidence
    check "(check-sat)" in smtlib2
    check not isAbstracted
