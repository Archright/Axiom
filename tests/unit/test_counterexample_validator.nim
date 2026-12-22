import std/[unittest, options, tables, strutils, os, osproc, tempfiles, sequtils]
import core/crypto/hash_kernel
import core/trusted/verification_model_types
import core/trusted/axiom_ir_helpers
import core/trusted/symbol_table_types
import core/trusted/verification_result_types
import core/trusted/candidate_evidence
import core/types/solver_types
import verification/counterexample_replay
import verification/counterexample_validator
import verification/solver_adapter
import verification/rust_replay_adapter
import verification/batch_uap/ir_pipeline_runner
import verification/batch_uap/stages
import core/contracts/universal_pipeline_contract
import core/pipeline_core_types
import core/types/hubs/sorter_node_id

let bv64 = irTypeBitVec64()

proc makeModel(): VerificationModel =
  var sem = VMSemantic()
  sem.initState("i", bv64, SymbolOrigin(kind: sokLoopIndex))
  sem.initExprs.add(irEq(irLit(0), irLit(0)))
  let iVar = irVar("i", bv64)
  var upd = ParallelUpdate()
  upd.addAssignment("i", irAdd(iVar, irLit(1)))
  sem.initTransition(NodeId(1), NodeId(2), irLt(iVar, irLit(10)), upd)
  sem.initObligation(irLe(iVar, irLit(11)), okImplicitSafety, SymbolOrigin(kind: sokImplicit))
  sem.logicalDomain = ldBitVec
  var st = SymbolTable()
  st.addSymbol("i", SymbolOrigin(kind: sokLoopIndex), bv64)
  VerificationModel(semantic: sem, metadata: VMMetadata(functionExit: NodeId(0), symbolMap: st, sourceLocation: ""))

suite "CounterexampleValidator — finalizeVerdict":
  test "cvConfirmed -> vsDisproved, model copied":
    let candidate = makeCandidateCounterexample("(model (define-fun i () Int 5))", smBMC, pkSpacer)
    let result = finalizeVerdict(candidate, cvConfirmed)
    check result.status == vsDisproved
    check result.model == "(model (define-fun i () Int 5))"
    check result.solverStatus == solverSat

  test "cvSpurious -> stays rkCandidateCounterexample, vsInconclusive":
    let candidate = makeCandidateCounterexample("(model (define-fun i () Int 5))", smBMC, pkSpacer)
    let result = finalizeVerdict(candidate, cvSpurious)
    check result.status == vsInconclusive
    check result.reason == rkCandidateCounterexample
    check result.model == "(model (define-fun i () Int 5))"
    # Solver SAT is candidate evidence, not a verdict: demotion must not
    # leave raw SAT for downstream terminals (F11).
    check result.solverStatus == solverUnknown

  test "cvUnresolved -> stays rkCandidateCounterexample, vsInconclusive":
    let candidate = makeCandidateCounterexample("(model (define-fun i () Int 5))", smBMC, pkSpacer)
    let result = finalizeVerdict(candidate, cvUnresolved)
    check result.status == vsInconclusive
    check result.reason == rkCandidateCounterexample
    check result.model == "(model (define-fun i () Int 5))"
    check result.solverStatus == solverUnknown

  test "verdict factories do not inherit enum-default solverSat":
    let inconclusive = makeInconclusive(rkCandidateCounterexample)
    check inconclusive.status == vsInconclusive
    check inconclusive.solverStatus == solverUnknown
    let timeout = makeTimeout()
    check timeout.solverStatus == solverUnknown

suite "CounterexampleValidator — validateCounterexample trivial post":
  test "trivially-true postcondition yields cvSpurious (no real counterexample)":
    var sem = VMSemantic()
    sem.initState("i", bv64, SymbolOrigin(kind: sokLoopIndex))
    sem.initExprs.add(irEq(irLit(0), irLit(0)))
    let iVar = irVar("i", bv64)
    var upd = ParallelUpdate()
    upd.addAssignment("i", irAdd(iVar, irLit(1)))
    sem.initTransition(NodeId(1), NodeId(2), irLt(iVar, irLit(10)), upd)
    sem.logicalDomain = ldBitVec
    var st = SymbolTable()
    st.addSymbol("i", SymbolOrigin(kind: sokLoopIndex), bv64)
    let model = VerificationModel(semantic: sem, metadata: VMMetadata(functionExit: NodeId(0), symbolMap: st, sourceLocation: ""))
    let ce = candidateEvidence(cesSolver, @[("state", "(>= i 0)")], provenance="solver:sosSat", fingerprint="", model="(model (define-fun i () (_ BitVec 64) #x0000000000000005))")
    let validator = newCounterexampleValidator(z3Path = "z3", timeoutMs = 5000)
    let verdict = validator.validateCounterexample(model, ce, "z3", 5000)
    check verdict == cvSpurious

  test "empty candidate evidence yields cvUnresolved":
    let model = makeModel()
    let ce = CandidateEvidence()
    let validator = newCounterexampleValidator(z3Path = "z3", timeoutMs = 5000)
    let verdict = validator.validateCounterexample(model, ce, "z3", 5000)
    check verdict == cvUnresolved

  test "I3: solver SAT + validation confirmed -> vsDisproved":
    let model = makeModel()
    let ce = candidateEvidence(cesSolver, @[("state", "(>= i 0)")], provenance="solver:sosSat", fingerprint="", model="(model (define-fun i () (_ BitVec 64) #x0000000000000005))")
    let validator = newCounterexampleValidator(z3Path = "z3", timeoutMs = 5000)
    let verdict = validator.validateCounterexample(model, ce, "z3", 5000)
    let candidateResult = makeCandidateCounterexample("(model (define-fun i () (_ BitVec 64) #x0000000000000005))", smBMC, pkSpacer)
    let finalResult = finalizeVerdict(candidateResult, verdict)
    if verdict == cvConfirmed:
      check finalResult.status == vsDisproved
      check finalResult.model == "(model (define-fun i () (_ BitVec 64) #x0000000000000005))"
    else:
      check finalResult.status == vsInconclusive
      check finalResult.reason == rkCandidateCounterexample

# ---------------------------------------------------------------------------
# C20 one-state bool entry bindings (P4 witness re-validation)
# ---------------------------------------------------------------------------

proc d2Gate(c: IRExpr): IRExpr =
  ## The code's actual single-line string gate {8, 16, 31, 127} (overlay
  ## canonicalSpecIR clause 8) — a bool predicate on the byte parameter.
  irOr(irEq(c, irLit(8)),
    irOr(irEq(c, irLit(16)),
      irOr(irEq(c, irLit(31)), irEq(c, irLit(127)))))

proc d2Forbid(c: IRExpr): IRExpr =
  ## The adopted forbid set: c <= 8 or (10 <= c and c <= 31) or c == 127.
  irOr(irLe(c, irLit(8)),
    irOr(irAnd(irLe(irLit(10), c), irLe(c, irLit(31))),
      irEq(c, irLit(127))))

suite "CounterexampleValidator — C20 one-state bool entry bindings":

  test "valid bool witness accepted: C20 bool initExprs are entry equalities (cvConfirmed -> vsDisproved)":
    ## The P4 bool-binding defect, regression-pinned end-to-end through the
    ## REAL constructor (lowerPostconditionModel, precedent:
    ## test_bug_verdict_projection.nim): the C20 one-state contract model
    ## binds `result` to the actual bool body. Under the pre-fix bare
    ## reading that binding was asserted as a CONDITION — forcing the gate
    ## true, excluding every defect witness (c=7), UNSAT → cvSpurious → no
    ## promotion. The model-discriminated equality reading admits the
    ## witness; finalizeVerdict promotes to vsDisproved with the model
    ## carried (DECISION-0311/0312 chain).
    let cVar = irVar("c", bv64)
    let body = d2Gate(cVar)
    # The adopted claim (β-spliced): result == forbid reads as
    # gate(c) == forbid(c) — the property has no free `result`.
    let claim = irEq(d2Gate(cVar), d2Forbid(cVar))
    var fd = IRFuncDef(
      name: "d2BoolWitnessCarrier",
      params: @[IRFuncParam(name: "c", ty: bv64)],
      retType: irTypeBool(),
      body: body)
    fd.postConditions = @[claim]
    let model = lowerPostconditionModel(fd, contractFromFuncDef(fd))
    check model.isSome
    # C20 shape pins: parameter + result states, identity transition, result marker.
    check model.get.semantic.states.len == 2
    check model.get.semantic.states[0].name == "c"
    check model.get.semantic.states[1].name == "result"
    check model.get.semantic.states[1].irType.kind == irtBool
    check model.get.semantic.transitions.len == 1
    check model.get.semantic.transitions[0].guard == nil
    check model.get.semantic.transitions[0].update.assignments.len == 0
    check model.get.semantic.transitions[0].update.havocs.len == 0
    check model.get.semantic.resultStateName == some("result")
    # The witness the BMC lane would have captured (c=7: gate=false,
    # forbid=true → the claim is refuted).
    let ce = candidateEvidence(cesSolver,
      @[("c", "#x0000000000000007")],
      provenance = "solver:sosSat", fingerprint = "",
      model = "(model (define-fun c () (_ BitVec 64) #x0000000000000007))")
    let validator = newCounterexampleValidator(z3Path = "z3", timeoutMs = 5000)
    let verdict = validator.validateCounterexample(model.get, ce, "z3", 5000)
    check verdict == cvConfirmed
    let final = finalizeVerdict(makeCandidateCounterexample(ce.model, smBMC, pkSpacer), verdict)
    check final.status == vsDisproved
    check final.model == ce.model

  test "a candidate model whose value satisfies the property is not confirmed (model-bound validation)":
    ## The C20 model binds c=8: gate(c) and forbid(c) are both true, so the
    ## claim holds. A solver answer for some other c must not confirm THIS
    ## candidate; the validation query asserts the parsed model binding.
    let cVar = irVar("c", bv64)
    let body = d2Gate(cVar)
    let claim = irEq(d2Gate(cVar), d2Forbid(cVar))
    var fd = IRFuncDef(
      name: "d2BoolWitnessModelBound",
      params: @[IRFuncParam(name: "c", ty: bv64)],
      retType: irTypeBool(),
      body: body)
    fd.postConditions = @[claim]
    let model = lowerPostconditionModel(fd, contractFromFuncDef(fd))
    check model.isSome
    let ce = candidateEvidence(cesSolver,
      @[("c", "#x0000000000000008")],
      provenance = "solver:sosSat", fingerprint = "",
      model = "(model (define-fun c () (_ BitVec 64) #x0000000000000008))")
    let validator = newCounterexampleValidator(z3Path = "z3", timeoutMs = 5000)
    let verdict = validator.validateCounterexample(model.get, ce, "z3", 5000)
    check verdict == cvSpurious

  test "CHC condition no-confusion: decisive false bool condition under a guarded transition stays a bare condition (cvSpurious)":
    ## A bool initExpr on a GUARDED model is a CHC entry CONDITION, not an
    ## entry binding: the decisive false condition makes the precondition
    ## unsatisfiable → cvSpurious. Under a type-only equality reading this
    ## script would be ill-sorted (`(= i <Bool>)` over a BitVec state) and
    ## fail closed as cvUnresolved — this test pins the model-discriminated
    ## bare reading for non-C20 models.
    var sem = VMSemantic()
    sem.initState("i", bv64, SymbolOrigin(kind: sokLoopIndex))
    sem.initExprs.add(irEq(irLit(0), irLit(1)))  # decisive false condition
    let iVar = irVar("i", bv64)
    var upd = ParallelUpdate()
    upd.addAssignment("i", irAdd(iVar, irLit(1)))
    sem.initTransition(NodeId(1), NodeId(2), irLt(iVar, irLit(10)), upd)
    sem.property = some(irLe(iVar, irLit(11)))  # non-trivial negated postcondition
    sem.logicalDomain = ldBitVec
    var st = SymbolTable()
    st.addSymbol("i", SymbolOrigin(kind: sokLoopIndex), bv64)
    let model = VerificationModel(semantic: sem, metadata: VMMetadata(functionExit: NodeId(0), symbolMap: st, sourceLocation: ""))
    let ce = candidateEvidence(cesSolver, @[("state", "(>= i 0)")], provenance="solver:sosSat", fingerprint="", model="(model (define-fun i () (_ BitVec 64) #x0000000000000005))")
    let validator = newCounterexampleValidator(z3Path = "z3", timeoutMs = 5000)
    let verdict = validator.validateCounterexample(model, ce, "z3", 5000)
    check verdict == cvSpurious

# ---------------------------------------------------------------------------
# Error-bearing solver streams must never mint SAT (DECISION-0824/0825/0826)
#
# calcDynamicTimeoutCore incident: Z3 answers a refused command with
# `(error …)` on STDOUT and still answers the following `(check-sat)` with a
# real verdict line, exiting non-zero. Measured on the pinned Z3 4.13.3
# (~/.local/bin/z3), the transcript below is the verbatim stdout of
#   (declare-fun calcDynamicTimeoutCore () (_ BitVec 32))
#   (assert (= calcDynamicTimeoutCore elapsedTicks))
#   (check-sat)
# run as `z3 -smt2 <file>` from /tmp: exit code 1, stderr empty. The
# pre-fix classifier skipped the `(error …)` line and minted `sosSat` from
# the trailing bare token — an internal tool failure recorded as a proof
# obligation answer.
#
# The fakes below are deterministic sh scripts emitting those measured
# transcripts, so these assertions do not depend on a solver being present.
# ---------------------------------------------------------------------------

proc writeFakeZ3(name: string; body: string): string =
  let path = getTempDir() / ("axiom_fake_z3_" & $getCurrentProcessId() & "_" & name & ".sh")
  writeFile(path, "#!/bin/sh\n" & body)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec})
  path

let incidentStreamZ3 = writeFakeZ3("errthensat",
  "cat > /dev/null\n" &
  "printf '(error \"line 3 column 34: unknown constant elapsedTicks\")\\nsat\\n'\n" &
  "exit 1\n")
let cleanSatZ3 = writeFakeZ3("cleansat",
  "input=\"$(cat)\"\n" &
  "printf 'sat\\n'\n" &
  "if printf '%s' \"$input\" | grep -q '(get-model)'; then\n" &
  "  printf '(\\n  (define-fun x () (_ BitVec 8)\\n    #xfa)\\n)\\n'\n" &
  "fi\n" &
  "exit 0\n")
let cleanUnsatZ3 = writeFakeZ3("cleanunsat",
  "input=\"$(cat)\"\n" &
  "if printf '%s' \"$input\" | grep -q '(get-model)'; then\n" &
  "  printf 'unsat\\n(error \"line 6 column 10: model is not available\")\\n'\n" &
  "  exit 1\n" &
  "fi\n" &
  "printf 'unsat\\n'\n" &
  "exit 0\n")
let unsupportedZ3 = writeFakeZ3("unsupported",
  "cat > /dev/null\n" &
  "printf 'unsupported\\n'\n" &
  "exit 0\n")
let verdictThenErrorZ3 = writeFakeZ3("verdictthenerror",
  "cat > /dev/null\n" &
  "printf 'sat\\n(error \"line 5 column 18: Invalid function declaration: unknown sort '\\''NopeSort'\\''\")\\n'\n" &
  "exit 1\n")

suite "solver_adapter.solve — error-bearing stream gate (DECISION-0824/0825/0826)":

  test "error-then-sat stream classifies UNKNOWN, never SAT":
    let outcome = newSolverAdapter(z3Path = incidentStreamZ3, timeoutMs = 5000).solve(
      "(check-sat)")
    check outcome.status == sosUnknown
    check outcome.status != sosSat
    check outcome.modelBindings.len == 0

  test "clean sat stream classifies SAT with the model carried (regression)":
    let outcome = newSolverAdapter(z3Path = cleanSatZ3, timeoutMs = 5000).solve(
      "(check-sat)")
    check outcome.status == sosSat
    check outcome.modelBindings.len > 0

  test "clean unsat decision stream classifies UNSAT without an optional model query":
    let outcome = newSolverAdapter(z3Path = cleanUnsatZ3, timeoutMs = 5000).solve(
      "(check-sat)")
    check outcome.status == sosUnsat
    check outcome.modelBindings.len == 0
    check not outcome.diagnostics.contains("(error")

  test "an UNSAT decision followed by an optional model error in one invocation is not a decision":
    let outcome = newSolverAdapter(z3Path = cleanUnsatZ3, timeoutMs = 5000).solve(
      "(check-sat)\n(get-model)")
    check outcome.status == sosUnknown
    check outcome.status != sosUnsat
    check outcome.status != sosSat

  test "a clean SAT decision with optional model capture still carries the binding":
    let outcome = newSolverAdapter(z3Path = cleanSatZ3, timeoutMs = 5000).solve(
      "(check-sat)")
    check outcome.status == sosSat
    check outcome.modelBindings.len == 1
    check outcome.modelBindings[0].name == "x"

  test "a SAT decision whose optional model capture fails keeps SAT without a binding":
    let standaloneSatZ3 = writeFakeZ3("standalonesat",
      "input=\"$(cat)\"\n" &
      "if printf '%s' \"$input\" | grep -q '(get-model)'; then\n" &
      "  printf '(error \"model capture failed\")\\n'\n" &
      "  exit 1\n" &
      "fi\n" &
      "printf 'sat\\n'\n" &
      "exit 0\n")
    let outcome = newSolverAdapter(z3Path = standaloneSatZ3, timeoutMs = 5000).solve(
      "(check-sat)")
    check outcome.status == sosSat
    check outcome.modelBindings.len == 0

  test "unsupported-token stream classifies UNKNOWN":
    let outcome = newSolverAdapter(z3Path = unsupportedZ3, timeoutMs = 5000).solve(
      "(check-sat)")
    check outcome.status == sosUnknown
    check outcome.status != sosSat

  test "verdict-then-error with a non-zero exit classifies UNKNOWN (DECISION-0826)":
    let outcome = newSolverAdapter(z3Path = verdictThenErrorZ3, timeoutMs = 5000).solve(
      "(check-sat)")
    check outcome.status == sosUnknown

suite "P4 cvConfirmed eligibility — error-bearing model script":

  test "error-then-sat discharge is never cvConfirmed-eligible":
    ## The exact P4 promotion chain: validateCounterexample discharges its
    ## witness script through solver_adapter.solve. Under the pre-fix
    ## classifier the fake's `(error …)` + `sat` stream was `sosSat` →
    ## parseSolverStatus → solverSat → cvConfirmed → vsDisproved: a false
    ## disproof minted from a tool failure. The gate maps the same stream to
    ## sosUnknown → solverUnknown → cvUnresolved (DECISION-0311 case arm),
    ## and toCandidateEvidence yields the empty C20 candidate that
    ## validateCounterexample fails closed on first.
    let model = makeModel()
    let ce = candidateEvidence(cesSolver, @[("state", "(>= i 0)")],
      provenance = "solver:sosSat", fingerprint = "",
      model = "(model (define-fun i () (_ BitVec 64) #x0000000000000005))")
    check not ce.isEmpty() and ce.model.len > 0  # the discharger IS reached
    let validator = newCounterexampleValidator(z3Path = incidentStreamZ3, timeoutMs = 5000)
    let verdict = validator.validateCounterexample(model, ce, incidentStreamZ3, 5000)
    check verdict == cvUnresolved
    # Evidence-level eligibility: the same outcome through the S4 capture
    # boundary carries no model and no invariants — the empty candidate that
    # can never promote.
    let outcome = newSolverAdapter(z3Path = incidentStreamZ3, timeoutMs = 5000).solve(
      "(check-sat)")
    check outcome.status == sosUnknown
    check toCandidateEvidence(outcome).isEmpty()

suite "replay record identity folds":

  test "Nim payload binds command, output and environment digests plus explicit status":
    let record = ReplayRecord(
      verdict: rvAgree,
      exitCode: 0,
      observedOutput: "AXIOM_REPLAY_BEGIN\n1\nAXIOM_REPLAY_END",
      replayCommand: "nim c -r harness.nim",
      nimVersion: "2.2.10",
      nimHash: "nim-hash",
      stdlibHash: "stdlib-hash",
      hostPlatform: "linux-x86_64",
      stubStatus: "none",
      assumptionStatus: "none")
    let payload = replayRecordPayload(record)
    let commandDigest = sha256Hex(record.replayCommand)
    check payload.contains("replay.commandDigest=" & commandDigest)
    check payload.contains("replay.outputDigest=" & sha256Hex(record.observedOutput))
    check payload.contains("replay.envDigest=" & sha256Hex(join([
      "nimVersion", record.nimVersion,
      "nimHash", record.nimHash,
      "stdlibHash", record.stdlibHash,
      "hostPlatform", record.hostPlatform,
      "commandDigest", commandDigest
    ], "\n")))
    check payload.contains("replay.stubStatus=none")
    check payload.contains("replay.assumptionStatus=none")

    var changed = record
    changed.observedOutput.add("\n0")
    let changedPayload = replayRecordPayload(changed)
    check not changedPayload.contains(
      "replay.outputDigest=" & sha256Hex(record.observedOutput))
    check changedPayload.contains("replay.envDigest=" & sha256Hex(join([
      "nimVersion", record.nimVersion,
      "nimHash", record.nimHash,
      "stdlibHash", record.stdlibHash,
      "hostPlatform", record.hostPlatform,
      "commandDigest", commandDigest
    ], "\n")))

    var unset = record
    unset.stubStatus = ""
    unset.assumptionStatus = ""
    let unsetPayload = replayRecordPayload(unset)
    check unsetPayload.contains("replay.stubStatus=unspecified")
    check unsetPayload.contains("replay.assumptionStatus=unspecified")

  test "Rust payload binds command, output and environment digests plus explicit status":
    let record = RustReplayRecord(
      verdict: rvAgree,
      outcome: rroAgree,
      exitCode: 0,
      observedOutput: "AXIOM_REPLAY_BEGIN\n1\nAXIOM_REPLAY_END",
      compileCommand: "rustc --edition 2021 harness.rs",
      compileProfile: "-C overflow-checks=on",
      rustVersion: "rustc 1.0.0",
      rustcHash: "rustc-hash",
      componentsHash: "components-hash",
      rustChannel: "nightly",
      rustProfile: "minimal",
      rustComponents: @["rustc", "cargo"],
      declaredPin: "nightly-pin",
      hostPlatform: "linux-x86_64",
      stubStatus: "none",
      assumptionStatus: "none")
    let payload = rustReplayRecordPayload(record)
    let commandDigest = sha256Hex(record.compileCommand)
    check payload.contains("replay.commandDigest=" & commandDigest)
    check payload.contains("replay.outputDigest=" & sha256Hex(record.observedOutput))
    check payload.contains("replay.envDigest=" & sha256Hex(join([
      "rustVersion", record.rustVersion,
      "rustcHash", record.rustcHash,
      "componentsHash", record.componentsHash,
      "rustChannel", record.rustChannel,
      "rustProfile", record.rustProfile,
      "rustComponents", record.rustComponents.join(","),
      "rustDeclaredPin", record.declaredPin,
      "compileProfile", record.compileProfile,
      "hostPlatform", record.hostPlatform,
      "commandDigest", commandDigest
    ], "\n")))
    check payload.contains("replay.stubStatus=none")
    check payload.contains("replay.assumptionStatus=none")


suite "negative certificate payload propagation":

  test "buildFinalNodeReport carries counterExample into FinalReportCertInput":
    let req = UniversalPipelineRequest(
      modulePath: "src/mod.nim", functionName: "f", sourceCode: "func f(x:int):int = x")
    let payload = @["input.x=3", "replay.verdict=rvAgree"]
    let result = buildFinalNodeReport(
      SorterNodeId("node"), req, default(UniversalPipelineResult),
      counterExample = payload)
    check result.certInput.counterExample == payload


proc validWitnessPayload(): seq[string] =
    let moduleSha = sha256Hex("subject-module")
    let inputsSha = sha256Hex("subject-inputs")
    let footSha = sha256Hex("repo-footprint")
    let commandDigest = sha256Hex("nim c -r harness.nim")
    let outputDigest = sha256Hex("AXIOM_REPLAY_BEGIN\n4\nAXIOM_REPLAY_END")
    let envDigest = sha256Hex(join([
      "nimVersion", "2.2.10",
      "nimHash", "nim-hash",
      "stdlibHash", "stdlib-hash",
      "hostPlatform", "linux-x86_64",
      "commandDigest", commandDigest
    ], "\n"))
    witnessEnvelopePayload(WitnessAdapterNim, "acme/subject", "src/subject_mod.nim",
      "f", @["x"], @["3"], "none") &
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
        "replay.subjectInputsPre=" & inputsSha,
        "replay.subjectInputsPost=" & inputsSha,
        "replay.repoFootprintPre=" & footSha,
        "replay.repoFootprintPost=" & footSha,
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

suite "Proposition-disproved witness schema":
  test "valid Nim witness payload passes the strict schema validator":
    let payload = validWitnessPayload()
    check propositionDisprovedPayloadProblem(payload) == ""
    check payload.contains("witness.schema=" & PropositionDisprovedSchema)
    check payload.contains("witness.adapter=" & WitnessAdapterNim)
    check payload.contains("witness.target=src/subject_mod.nim::f")
    check payload.contains("witness.call=f(x=3)")
    check payload.contains("witness.fixture=none")

  test "missing or malformed schema key is rejected":
    let valid = validWitnessPayload()
    let legacy = valid.filterIt(not it.startsWith("witness.schema="))
    check propositionDisprovedPayloadProblem(legacy).len > 0
    var wrongSchema = valid
    wrongSchema[0] = "witness.schema=axiom.proposition-disproved.v0"
    check propositionDisprovedPayloadProblem(wrongSchema).len > 0
    var badCall = valid
    for i, line in badCall:
      if line.startsWith("witness.call="):
        badCall[i] = "witness.call=f("
    check propositionDisprovedPayloadProblem(badCall).len > 0
    check propositionDisprovedPayloadProblem(valid.filterIt(not it.startsWith("input."))).len > 0

  test "tampered replay binding or environment digest is rejected":
    let valid = validWitnessPayload()
    var tamperedEnv = valid
    for i, line in tamperedEnv:
      if line.startsWith("replay.nimVersion="):
        tamperedEnv[i] = "replay.nimVersion=9.9.9"
    check propositionDisprovedPayloadProblem(tamperedEnv).contains("envDigest")
    var tamperedVerdict = valid
    for i, line in tamperedVerdict:
      if line.startsWith("replay.verdict="):
        tamperedVerdict[i] = "replay.verdict=rvDisagree"
    check propositionDisprovedPayloadProblem(tamperedVerdict).len > 0
    var drifted = valid
    for i, line in drifted:
      if line.startsWith("replay.moduleSha256AfterRun="):
        drifted[i] = "replay.moduleSha256AfterRun=" & repeat('c', 64)
    check propositionDisprovedPayloadProblem(drifted).len > 0

  test "Rust record payload carries compileProfile and validates via the shared schema":
    let record = RustReplayRecord(
      verdict: rvAgree,
      outcome: rroAgree,
      exitCode: 0,
      observedOutput: "AXIOM_REPLAY_BEGIN\n1\nAXIOM_REPLAY_END",
      compileCommand: "rustc --edition 2021 harness.rs",
      compileProfile: "-C overflow-checks=on",
      rustVersion: "rustc 1.0.0",
      rustcHash: "rustc-hash",
      componentsHash: "components-hash",
      rustChannel: "nightly",
      rustProfile: "minimal",
      rustComponents: @["rustc", "cargo"],
      declaredPin: "nightly-pin",
      hostPlatform: "linux-x86_64",
      subjectGitRef: repeat('a', 40),
      subjectTreeMerkle: repeat('b', 40),
      moduleSha256: sha256Hex("module"),
      moduleSha256AfterRun: sha256Hex("module"),
      worktreeStable: true,
      subjectInputsPre: sha256Hex("inputs"),
      subjectInputsPost: sha256Hex("inputs"),
      repoFootprintPre: sha256Hex("footprint"),
      repoFootprintPost: sha256Hex("footprint"),
      stubStatus: "none",
      assumptionStatus: "none")
    let replayLines = rustReplayRecordPayload(record)
    check replayLines.contains("replay.compileProfile=-C overflow-checks=on")
    let payload = witnessEnvelopePayload(WitnessAdapterRust, "acme/subject",
      "src/subject.rs", "add_u8", @["a"], @["true"], "none") &
      inputLiteralsPayload(@["a"], @["1"]) &
      @["propertyViolated=(<= result 7)"] & replayLines
    check propositionDisprovedPayloadProblem(payload) == ""
    var tampered = payload
    for i, line in tampered:
      if line.startsWith("replay.compileProfile="):
        tampered[i] = "replay.compileProfile=-C overflow-checks=off"
    check propositionDisprovedPayloadProblem(tampered).contains("envDigest")


# --- Call-sequence witness extension and ticket-shaped adapter ---

proc csSha(ch: char): string = repeat(ch, 64)

proc ticketSignSteps(): seq[CallSequenceStep] =
  @[
    CallSequenceStep(resultVar: "r0", symbol: "ticketSign",
      paramNames: @["serviceId", "waitFor"], argValues: @["7", "1"]),
    CallSequenceStep(resultVar: "r1", symbol: "ticketSign",
      paramNames: @["serviceId", "waitFor"],
      argValues: @["7", "4294967297"]),
    CallSequenceStep(resultVar: "r2", symbol: "ticketAccept",
      paramNames: @["sigA", "sigB"], argValues: @["r0", "r1"])
  ]

proc validCallSequenceWitnessPayload(): seq[string] =
  let moduleSha = sha256Hex("module")
  let inputsSha = sha256Hex("subject-inputs")
  let footSha = sha256Hex("repo-footprint")
  let commandDigest = sha256Hex("nim c -r harness.nim")
  let outputDigest = sha256Hex("AXIOM_REPLAY_BEGIN\n1\nAXIOM_REPLAY_END")
  let envDigest = sha256Hex(join([
    "nimVersion", "2.2.10",
    "nimHash", "nim-hash",
    "stdlibHash", "stdlib-hash",
    "hostPlatform", "linux-x86_64",
    "commandDigest", commandDigest
  ], "\n"))
  @[
    "witness.schema=axiom.proposition-disproved.v1",
    "witness.adapter=nim-replay-v1",
    "witness.target=src/ticket_mod.nim::ticketAccept",
    "witness.call=ticketAccept(sigA=r0, sigB=r1)",
    "witness.fixture=none",
    "witness.targets=src/ticket_mod.nim::ticketSign,src/ticket_mod.nim::ticketAccept",
    "witness.callSequence.0=r0 = ticketSign(serviceId=7, waitFor=1)",
    "witness.callSequence.1=r1 = ticketSign(serviceId=7, waitFor=4294967297)",
    "witness.callSequence.2=r2 = ticketAccept(sigA=r0, sigB=r1)",
    "witness.observedVar=r2",
    "input.r0.serviceId=7",
    "input.r0.waitFor=1",
    "input.r1.serviceId=7",
    "input.r1.waitFor=4294967297",
    "propertyViolated=(= result 0)",
    "replay.verdict=rvAgree",
    "replay.exitCode=0",
    "replay.subjectGitRef=" & repeat('a', 40),
    "replay.treeMerkle=" & repeat('b', 40),
    "replay.moduleSha256=" & moduleSha,
    "replay.moduleSha256AfterRun=" & moduleSha,
    "replay.worktreeStable=true",
    "replay.subjectInputsPre=" & inputsSha,
    "replay.subjectInputsPost=" & inputsSha,
    "replay.repoFootprintPre=" & footSha,
    "replay.repoFootprintPost=" & footSha,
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

proc writeTicketSubject(dirName: string): string =
  let root = getTempDir() / dirName
  removeDir(root)
  createDir(root)
  writeFile(root / "ticket_mod.nim",
    "func ticketSign*(serviceId: int64; waitFor: int64): int64 =\n" &
    "  (serviceId shl 32) or (waitFor and 0xffffffff'i64)\n\n" &
    "func ticketAccept*(sigA: int64; sigB: int64): int =\n" &
    "  if sigA == sigB: 1 else: 0\n")
  discard execCmdEx("git -C \"" & root & "\" init -q",
                    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" add -A",
                    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root &
    "\" -c user.name=ax -c user.email=ax@test commit -q -m init",
    options = {poStdErrToStdOut, poUsePath})
  root

suite "Call-sequence witness extension and ticket-shaped adapter":
  test "valid call-sequence witness validates; partial or tampered extensions fail closed":
    let payload = validCallSequenceWitnessPayload()
    check propositionDisprovedPayloadProblem(payload) == ""
    check propositionDisprovedPayloadProblem(
      payload.filterIt(not it.startsWith("witness.targets="))).contains("targets")
    var swapped = payload
    for i, line in swapped:
      if line.startsWith("witness.targets="):
        swapped[i] = "witness.targets=src/ticket_mod.nim::ticketAccept,src/ticket_mod.nim::ticketSign"
    check propositionDisprovedPayloadProblem(swapped).contains("first-use")
    var wrongCall = payload
    for i, line in wrongCall:
      if line.startsWith("witness.call="):
        wrongCall[i] = "witness.call=ticketAccept(sigA=r1, sigB=r0)"
    check propositionDisprovedPayloadProblem(wrongCall).contains("final step call")
    var wrongObserved = payload
    for i, line in wrongObserved:
      if line.startsWith("witness.observedVar="):
        wrongObserved[i] = "witness.observedVar=r1"
    check propositionDisprovedPayloadProblem(wrongObserved).contains("observedVar")
    var forwardRef = payload
    for i, line in forwardRef:
      if line.startsWith("witness.callSequence.0="):
        forwardRef[i] = "witness.callSequence.0=r0 = ticketSign(serviceId=r1, waitFor=1)"
    check propositionDisprovedPayloadProblem(forwardRef).contains("forward variable")
    var dupVar = payload
    for i, line in dupVar:
      if line.startsWith("witness.callSequence.1="):
        dupVar[i] = "witness.callSequence.1=r0 = ticketSign(serviceId=7, waitFor=2)"
    check propositionDisprovedPayloadProblem(dupVar).contains("duplicated")
    var missingInput = payload
    missingInput = missingInput.filterIt(not it.startsWith("input.r1.waitFor="))
    check propositionDisprovedPayloadProblem(missingInput).contains("input lines")
    var extraInput = payload
    extraInput.add("input.r2.sigA=1")
    check propositionDisprovedPayloadProblem(extraInput).contains("input line")
    var oneTarget = payload
    for i, line in oneTarget:
      if line.startsWith("witness.targets="):
        oneTarget[i] = "witness.targets=src/ticket_mod.nim::ticketAccept"
    check propositionDisprovedPayloadProblem(oneTarget).contains("distinct step targets")
    var targetsOnly = payload.filterIt(not it.startsWith("witness.callSequence."))
    check propositionDisprovedPayloadProblem(targetsOnly).contains("at least two steps")
    var badIndex = payload
    for i, line in badIndex:
      if line.startsWith("witness.callSequence.2="):
        badIndex[i] = "witness.callSequence.4=" & line["witness.callSequence.2=".len .. ^1]
    check propositionDisprovedPayloadProblem(badIndex).contains("contiguous")

  test "call sequence harness source renders a deterministic include/let/echo harness":
    let steps = ticketSignSteps()
    let harness = callSequenceHarnessSource("ticket_mod", steps)
    check harness.len > 0
    check harness == callSequenceHarnessSource("ticket_mod", steps)
    check harness.contains("include ticket_mod\n")
    check harness.contains("echo \"AXIOM_REPLAY_BEGIN\"\n")
    check harness.contains("let axReplayStep0 = ticketSign(serviceId=7, waitFor=1)\n")
    check harness.contains("let axReplayStep1 = ticketSign(serviceId=7, waitFor=4294967297)\n")
    check harness.contains("let axReplayStep2 = ticketAccept(sigA=axReplayStep0, sigB=axReplayStep1)\n")
    check harness.contains("echo $axReplayStep2\n")
    check harness.contains("echo \"AXIOM_REPLAY_END\"\n")
    check callSequenceHarnessSource("bad-name", steps) == ""
    check callSequenceHarnessSource("ticket_mod", steps[0 .. 0]) == ""
    let sameSymbol = @[
      CallSequenceStep(resultVar: "r0", symbol: "ticketSign",
        paramNames: @["serviceId", "waitFor"], argValues: @["7", "1"]),
      CallSequenceStep(resultVar: "r1", symbol: "ticketSign",
        paramNames: @["serviceId", "waitFor"], argValues: @["7", "2"])]
    check callSequenceHarnessSource("ticket_mod", sameSymbol) == ""
    var forward = steps
    forward[0] = CallSequenceStep(resultVar: "r0", symbol: "ticketSign",
      paramNames: @["serviceId", "waitFor"], argValues: @["r1", "1"])
    check callSequenceHarnessSource("ticket_mod", forward) == ""
    var badParam = steps
    badParam[0] = CallSequenceStep(resultVar: "r0", symbol: "ticketSign",
      paramNames: @["serviceId", "serviceId"], argValues: @["7", "1"])
    check callSequenceHarnessSource("ticket_mod", badParam) == ""

  test "ticket-shaped cross-function sequence replays on the pinned Nim toolchain":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_ce_ticket_state")
    let root = writeTicketSubject("ax_ce_ticket_violated")
    let post = irEq(irVar("result", bv64), irLit(0))
    let replay = replayConfirmedCallSequence(root, "ticket_mod.nim",
      ticketSignSteps(), @[post])
    check replay.agreed
    check replay.diagnostics.len == 0
    check replay.payload.anyIt(it ==
      "witness.schema=axiom.proposition-disproved.v1")
    check replay.payload.anyIt(it ==
      "witness.target=src/ticket_mod.nim::ticketAccept" or
      it == "witness.target=ticket_mod.nim::ticketAccept")
    check replay.payload.anyIt(it.startsWith("witness.targets="))
    check replay.payload.anyIt(it ==
      "witness.callSequence.0=r0 = ticketSign(serviceId=7, waitFor=1)")
    check replay.payload.anyIt(it ==
      "witness.callSequence.2=r2 = ticketAccept(sigA=r0, sigB=r1)")
    check replay.payload.anyIt(it == "witness.observedVar=r2")
    check replay.payload.anyIt(it == "input.r1.waitFor=4294967297")
    check replay.payload.anyIt(it.startsWith("propertyViolated="))
    check replay.payload.anyIt(it == "replay.verdict=rvAgree")
    # The measured Nim toolchain triple feeds replay.envDigest; a symlinked
    # nim shim cannot resolve <nim>/lib/system.nim and leaves stdlibHash empty,
    # which is the only admissible environment-specific validator diagnostic.
    let witnessProblem = propositionDisprovedPayloadProblem(replay.payload)
    check witnessProblem == "" or witnessProblem == "replay.stdlibHash is empty"

  test "known-good control and non-replayable sequences fail closed":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_ce_ticket_state")
    let root = writeTicketSubject("ax_ce_ticket_control")
    let post = irEq(irVar("result", bv64), irLit(0))
    let controlSteps = @[
      CallSequenceStep(resultVar: "r0", symbol: "ticketSign",
        paramNames: @["serviceId", "waitFor"], argValues: @["1", "1"]),
      CallSequenceStep(resultVar: "r1", symbol: "ticketSign",
        paramNames: @["serviceId", "waitFor"], argValues: @["2", "1"]),
      CallSequenceStep(resultVar: "r2", symbol: "ticketAccept",
        paramNames: @["sigA", "sigB"], argValues: @["r0", "r1"])
    ]
    let control = replayConfirmedCallSequence(root, "ticket_mod.nim",
      controlSteps, @[post])
    check not control.agreed
    check control.payload.len == 0
    check control.diagnostics.startsWith("rvDisagree")
    let malformed = replayConfirmedCallSequence(root, "ticket_mod.nim",
      ticketSignSteps()[0 .. 0], @[post])
    check not malformed.agreed
    check malformed.payload.len == 0
    check malformed.diagnostics ==
      "rvUnavailable:call sequence witness is not replayable"

  test "Rust call-sequence witness validates via the shared schema and rejects tampering":
    let replayLines = rustReplayRecordPayload(RustReplayRecord(
      verdict: rvAgree,
      outcome: rroAgree,
      exitCode: 0,
      observedOutput: "AXIOM_REPLAY_BEGIN\n0\nAXIOM_REPLAY_END",
      compileCommand: "rustc --edition 2021 harness.rs",
      compileProfile: "-C overflow-checks=on",
      rustVersion: "rustc 1.0.0",
      rustcHash: "rustc-hash",
      componentsHash: "components-hash",
      rustChannel: "nightly",
      rustProfile: "minimal",
      rustComponents: @["rustc", "cargo"],
      declaredPin: "nightly-pin",
      hostPlatform: "linux-x86_64",
      subjectGitRef: repeat('a', 40),
      subjectTreeMerkle: repeat('b', 40),
      moduleSha256: sha256Hex("module"),
      moduleSha256AfterRun: sha256Hex("module"),
      worktreeStable: true,
      subjectInputsPre: sha256Hex("inputs"),
      subjectInputsPost: sha256Hex("inputs"),
      repoFootprintPre: sha256Hex("footprint"),
      repoFootprintPost: sha256Hex("footprint"),
      stubStatus: "none",
      assumptionStatus: "none"))
    let payload = witnessEnvelopePayload(WitnessAdapterRust, "acme/subject",
      "src/ticket.rs", "ticket_accept", @[], @[], "none",
      callOverride = "ticket_accept(sigA=r0, sigB=r1)") &
      @[
        "witness.targets=src/ticket.rs::ticket_sign,src/ticket.rs::ticket_accept",
        "witness.callSequence.0=r0 = ticket_sign(serviceId=7, waitFor=1)",
        "witness.callSequence.1=r1 = ticket_sign(serviceId=7, waitFor=4294967297)",
        "witness.callSequence.2=r2 = ticket_accept(sigA=r0, sigB=r1)",
        "witness.observedVar=r2",
        "input.r0.serviceId=7",
        "input.r0.waitFor=1",
        "input.r1.serviceId=7",
        "input.r1.waitFor=4294967297",
        "propertyViolated=(= result 0)"
      ] & replayLines
    check propositionDisprovedPayloadProblem(payload) == ""
    var missingTargets = payload.filterIt(not it.startsWith("witness.targets="))
    check propositionDisprovedPayloadProblem(missingTargets).contains("targets")
    var forwardRef = payload
    for i, line in forwardRef:
      if line.startsWith("witness.callSequence.0="):
        forwardRef[i] = "witness.callSequence.0=r0 = ticket_sign(serviceId=r1, waitFor=1)"
    check propositionDisprovedPayloadProblem(forwardRef).contains("forward variable")
    var rustCall = payload
    for i, line in rustCall:
      if line.startsWith("witness.call="):
        rustCall[i] = "witness.call=ticket_accept(sigA=r1, sigB=r0)"
    check propositionDisprovedPayloadProblem(rustCall).contains("final step call")
