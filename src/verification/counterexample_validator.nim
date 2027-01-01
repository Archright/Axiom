import core/trusted/layer_declaration
axiomLayer "infrastructure"
# axiomIoBoundary — P4 semantic witness validation performs real Z3 solver I/O
# via ObligationDischarger; §0.6 permits proc at the I/O boundary.
{.push raises: [].}

import std/[options, os, sequtils, strutils, tables]
import core/trusted/axiom_pragmas
import core/trusted/axiom_ir_types
import core/trusted/verification_model_types
import core/trusted/verification_result_types
import core/trusted/candidate_evidence
import core/types/solver_types
import core/types/obligation_evidence
import verification/obligation_discharger
import core/trusted/ir_to_smt
import verification/counterexample_replay
import verification/symbolic_test_synth
## Re-export the S4-S5 replay adapter: consumers of this module (notably
## ir_pipeline_runner) drive `replayConfirmedDisproof` after a P4 promotion
## without adding a direct dependency edge on the adapter module.
export counterexample_replay

type
  CounterexampleVerdict* = enum
    cvConfirmed
    cvSpurious
    cvUnresolved

  CounterexampleValidator* = object
    discharger*: ObligationDischarger

func newCounterexampleValidator*(z3Path: string = "z3"; timeoutMs: int = 5000): CounterexampleValidator {.axiomDecision(
  id = "DECISION-0310",
  reason = "Constructs CounterexampleValidator with a Z3-backed ObligationDischarger for semantic witness validation (P4)",
  adr = "docs/spec/cfg_contract_specification.md",
  introduced = "v32").} =
  CounterexampleValidator(discharger: newObligationDischarger(z3Path, timeoutMs))

func parseSolverStatus(s: string): SolverStatus {.raises: [].} =
  # case-converted: s
  result = if s == "sosUnsat": solverUnsat
  elif s == "sosSat": solverSat
  elif s == "sosUnknown": solverUnknown
  elif s == "sosTimeout": solverTimeout
  elif s == "sosResourceLimit": solverTimeout
  elif s == "sosProcessError": solverUnknown
  elif s == "sosParseError": solverUnknown
  else: solverUnknown

func smtDeclarationsForModel(model: VerificationModel): string {.raises: [].} =
  var lines: seq[string] = @[]
  let stateSorts = model.semantic.states.mapIt(irTypeToSmt(it.irType)).join(" ")
  lines.add("(declare-fun state (" & stateSorts & ") Bool)")
  for st in model.semantic.states:
    lines.add("(declare-const " & st.name & " " & irTypeToSmt(st.irType) & ")")
  lines.join("\n")

func isC20OneStateEntryBindingModel(model: VerificationModel): bool {.raises: [].} =
  ## C20 one-state contract-model discriminator (lowerPostconditionModel,
  ## ir_pipeline_runner): exactly ONE transition whose guard is nil and whose
  ## parallel update frames nothing — the identity entry→exit edge. Loop
  ## lowering NEVER creates a nil-guard transition (an unguarded loop edge
  ## would make the loop body unconditional), so this shape is exclusive to
  ## the one-state BMC contract model; `resultStateName == some("result")` is
  ## its result-binding marker. The discrimination is by MODEL SHAPE, never
  ## by expression type alone — that is what keeps the CHC condition reading
  ## and the C20 binding reading sound both ways.
  let sem = model.semantic
  if sem.transitions.len != 1:
    return false
  let t = sem.transitions[0]
  if t.guard != nil:
    return false
  if t.update.assignments.len != 0 or t.update.havocs.len != 0:
    return false
  sem.resultStateName.isSome and sem.resultStateName.get == "result"

func preconditionSmt(model: VerificationModel): string {.raises: [].} =
  ## Entry constraints of the model. `semantic.initExprs` carries TWO ROLES,
  ## discriminated by MODEL SHAPE (isC20OneStateEntryBindingModel), never by
  ## expression type alone:
  ##
  ## 1. CHC entry CONDITIONS — loop-lowered models (lowerLoopToTransition)
  ##    and hand-built CHC fixtures (`typ == nil` initExprs) read bool-typed
  ##    initExprs as bare conditions; the CHC encoders consume initExprs as
  ##    state-rule args. Non-C20 models keep that reading unchanged.
  ## 2. C20 one-state ENTRY BINDINGS — the straight-line BMC contract model
  ##    (lowerPostconditionModel) binds each parameter to itself and `result`
  ##    to the actual body (the computation already happened at entry), so a
  ##    typed bool initExpr there is the EQUALITY
  ##    `(= states[i].name expr)`, index-aligned — same shape as the
  ##    value-typed branch below. This is the pipeline's uniform value
  ##    reading: buildInitiations (verification_obligations.nim) renders ALL
  ##    initExprs as equalities; preconditionSmt's bare-bool branch was the
  ##    lone condition reading, and for a bool-returning function it forced
  ##    the body true — excluding every defect witness → UNSAT → cvSpurious
  ##    → no P4 promotion (DECISION-0311 validate / DECISION-0312 finalize).
  ##
  ## Value-typed initExprs are always the ENTRY BINDING of their
  ## index-aligned state var — asserted as an EQUALITY: asserting the bare
  ## term would feed a BitVec where a Bool is expected, z3 would reject the
  ## script with a type error, and every BMC SAT would fail closed as
  ## cvUnresolved (the P4 promotion would be unreachable). A value-typed or
  ## C20-bool initExpr with no index-aligned state var is unprojectable →
  ## "" fails the caller closed.
  let n = model.semantic.initExprs.len
  if n == 0:
    return "true"
  let c20EntryBindings = isC20OneStateEntryBindingModel(model)
  var parts: seq[string] = @[]
  for i, expr in model.semantic.initExprs:
    if expr == nil:
      continue
    if expr.typ != nil and expr.typ.kind != irtBool:
      if i >= model.semantic.states.len:
        return ""
      parts.add("(= " & model.semantic.states[i].name & " " & irExprToSmt(expr) & ")")
    elif c20EntryBindings and expr.typ != nil:
      # C20 one-state model: a typed bool initExpr is the ENTRY BINDING of
      # its index-aligned state var (`result` → the actual body), not a
      # condition. Well-sorted: smtDeclarationsForModel declares Bool states.
      if i >= model.semantic.states.len:
        return ""
      parts.add("(= " & model.semantic.states[i].name & " " & irExprToSmt(expr) & ")")
    else:
      parts.add(irExprToSmt(expr))
  if parts.len == 0:
    return "true"
  if parts.len == 1:
    parts[0]
  else:
    "(and " & parts.join(" ") & ")"

func negatedPostconditionSmt(model: VerificationModel): string {.raises: [].} =
  if model.semantic.property.isNone or model.semantic.property.get == nil:
    return "false"
  let prop = irExprToSmt(model.semantic.property.get)
  if prop == "true":
    "false"
  elif prop == "false":
    "true"
  else:
    "(not " & prop & ")"

proc validateCounterexample*(validator: CounterexampleValidator; model: VerificationModel;
                              candidate: CandidateEvidence; z3Path: string;
                              timeoutMs: int): CounterexampleVerdict {.axiomDecision(
  id = "DECISION-0311",
  reason = "P4 semantic witness validation: determines whether a SAT candidate counterexample genuinely violates the postcondition under the precondition, or is a spurious lowering/encoding artifact",
  adr = "docs/spec/cfg_contract_specification.md",
  introduced = "v32"), axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if candidate.isEmpty():
    return cvUnresolved
  if candidate.model.len == 0:
    return cvUnresolved
  if model.semantic.states.len == 0:
    return cvUnresolved
  let decls = smtDeclarationsForModel(model)
  let pre = preconditionSmt(model)
  if pre.len == 0:
    return cvUnresolved
  let negPost = negatedPostconditionSmt(model)
  # Bind the candidate model itself, not merely the existential pre and not-post:
  # a SAT answer for some unrelated state is not evidence for THIS witness.
  var modelConstraints: seq[string] = @[]
  for b in parseModelBindings(candidate.model):
    if b.name.len == 0 or "->" in b.sort:
      continue
    for st in model.semantic.states:
      if st.name == b.name:
        modelConstraints.add("(= " & b.name & " " & b.value & ")")
        break
  if modelConstraints.len == 0:
    return cvUnresolved
  var script = if decls.len > 0: decls & "\n" else: ""
  script.add("(assert " & pre & ")\n")
  script.add("(assert " & negPost & ")\n")
  for constraint in modelConstraints:
    script.add("(assert " & constraint & ")\n")
  script.add("(check-sat)\n")
  let outcome = validator.discharger.discharge(script)
  result = if outcome.passed:
    cvSpurious
  else:
    let status = parseSolverStatus(outcome.solverStatus)
    if status == solverSat:
      cvConfirmed
    elif status in {solverTimeout, solverUnknown}:
      cvUnresolved
    else:
      cvSpurious

func finalizeVerdict*(candidate: VerificationResult; verdict: CounterexampleVerdict): VerificationResult {.axiomDecision(
  id = "DECISION-0312",
  reason = "P4 finalization: maps CounterexampleVerdict to VerificationResult; cvConfirmed promotes to vsDisproved (I3 invariant: DISPROVED iff solver SAT and validation passed), cvSpurious/cvUnresolved preserves rkCandidateCounterexample",
  adr = "docs/spec/cfg_contract_specification.md",
  introduced = "v32").} =
  # case-converted: verdict
  if verdict == cvConfirmed:
    result = makeDisproved(smBMC, candidate.provenance, psBounded)
    result.model = candidate.model
    result.solverStatus = solverSat
  elif verdict in {cvSpurious, cvUnresolved}:
    result = candidate
    # Solver SAT is candidate input, not a verdict. Demotion withdraws the
    # SAT claim so downstream raw-SAT terminals cannot re-promote it.
    result.solverStatus = solverUnknown

# ---------------------------------------------------------------------------
# Source-grounded width-law replay (issue #1783)
# ---------------------------------------------------------------------------
# Runs the generated witness harness against the PINNED source module through
# the same source-grounded replay path used by confirmed counterexamples. The
# obligation/witness come from symbolic_test_synth.analyzeSourceWidthLaw (the
# actual source AST), never from a per-defect constructed model.

type
  GroundedWidthReplay* = object
    obligation*: WidthLawObligation
    record*: ReplayRecord
    report*: GroundedVerdictReport
    agreed*: bool
    diagnostics*: string

  GroundedSensitivityReport* = object
    ## Source-sensitivity evidence: the pinned source reproduces the witness
    ## (rvAgree), a fixed source makes the replay disagree (rvDisagree, no
    ## DISPROVED), and an optional mutated source still agrees (rvAgree).
    pinned*: GroundedWidthReplay
    fixed*: GroundedWidthReplay
    mutated*: GroundedWidthReplay
    sensitive*: bool
    detail*: string

proc runGroundedWidthLawReplay*(subjectRepoRoot, sourcePath: string;
    obligation: WidthLawObligation; grounding: SpecGrounding;
    depSearchPaths: seq[string] = @[]): GroundedWidthReplay {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect,
    TimeEffect].} =
  ## Replays the witness generated from the obligation against the pinned
  ## source. Verdict/evidence semantics stay model-level (proofValidity
  ## UNKNOWN) unless a Lean-kernel proof exists.
  result.obligation = obligation
  let modulePath = ceReplayModulePath(subjectRepoRoot, sourcePath)
  let moduleName = if modulePath.len > 0: splitFile(modulePath).name else: ""
  let harnessRes = renderGroundedReplayHarness(obligation, moduleName)
  if not harnessRes.ok:
    result.record.verdict = rvUnavailable
    result.diagnostics = harnessRes.err
    result.report = decideGroundedVerdict(grounding, false, false, gvUnknown)
    return
  let cfg = ReplayConfig(
    subjectRepoRoot: subjectRepoRoot,
    subjectModulePath: modulePath,
    funcName: obligation.subjectFunction,
    paramNames: @[],
    inputLiterals: @[],
    postconditions: @[groundedWidthPostcondition(obligation)],
    harnessSource: harnessRes.value,
    depSearchPaths: depSearchPaths)
  let replay = runCounterexampleReplay(cfg)
  result.record = replay
  result.agreed = replay.verdict == rvAgree
  let ran = replay.verdict in {rvAgree, rvDisagree}
  result.report = decideGroundedVerdict(grounding, ran, result.agreed,
    gvUnknown)
  if not result.agreed:
    result.diagnostics = replay.diagnostics

proc readGroundedSource(root, sourcePath: string): string {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect,
    TimeEffect].} =
  let modulePath = ceReplayModulePath(root, sourcePath)
  if modulePath.len == 0: return ""
  try:
    readFile(modulePath)
  except CatchableError:
    ""

proc runGroundedWidthLawSensitivity*(pinnedRoot, pinnedSourcePath: string;
    fixedRoot, fixedSourcePath: string; funcName, fieldName: string;
    pinnedGrounding, fixedGrounding: SpecGrounding;
    depSearchPaths: seq[string] = @[]; mutatedRoot = "";
    mutatedSourcePath = ""): GroundedSensitivityReport {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect,
    TimeEffect].} =
  ## Source-grounded sensitivity check as part of the run: the pinned source
  ## must reproduce the witness, the fixed source must make replay disagree
  ## (no DISPROVED), and a mutated source (when supplied) must still agree.
  result.detail = "ok"
  let pinnedSrc = readGroundedSource(pinnedRoot, pinnedSourcePath)
  let pinnedOb = analyzeSourceWidthLaw(pinnedSrc, funcName, fieldName)
  if not pinnedOb.ok:
    result.detail = "pinned analysis failed: " & pinnedOb.err
    return
  # Nim resolves the LAST matching --path root, so each replay carries its own
  # subject root last (the caller's depSearchPaths never carry sibling roots).
  result.pinned = runGroundedWidthLawReplay(pinnedRoot, pinnedSourcePath,
    pinnedOb.value, pinnedGrounding, depSearchPaths & @[pinnedRoot])
  # Replay the pinned witness against the fixed source even when the fixed
  # source no longer narrows (NO_OBLIGATION): the observation itself decides.
  let fixedSrc = readGroundedSource(fixedRoot, fixedSourcePath)
  let fixedOb = analyzeSourceWidthLaw(fixedSrc, funcName, fieldName)
  result.fixed = runGroundedWidthLawReplay(fixedRoot, fixedSourcePath,
    pinnedOb.value, fixedGrounding, depSearchPaths & @[fixedRoot])
  var fixedNoDisproof = result.fixed.record.verdict == rvDisagree and
    result.fixed.report.verdict != gvDisproved
  if not fixedOb.ok and not fixedOb.err.startsWith("NO_OBLIGATION:"):
    # Fail-closed: a fixed source outside the recognised surface is not
    # admissible as fix-sensitivity evidence.
    fixedNoDisproof = false
    result.fixed.diagnostics = fixedOb.err
    result.detail = "fixed analysis failed: " & fixedOb.err
  elif not fixedOb.ok:
    result.fixed.diagnostics = fixedOb.err
  var mutatedOk = true
  if mutatedSourcePath.len > 0:
    # The mutated source must reproduce the SAME pinned witness.
    result.mutated = runGroundedWidthLawReplay(mutatedRoot,
      mutatedSourcePath, pinnedOb.value, pinnedGrounding,
      depSearchPaths & @[mutatedRoot])
    mutatedOk = result.mutated.record.verdict == rvAgree
    if not mutatedOk:
      result.detail = "mutated source did not reproduce the witness"
  result.sensitive = result.pinned.record.verdict == rvAgree and
    fixedNoDisproof and mutatedOk
  if not result.sensitive and result.detail == "ok":
    result.detail = "pinned=" & $result.pinned.record.verdict &
      " fixed=" & $result.fixed.record.verdict

{.pop.}
