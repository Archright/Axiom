import std/[unittest, options, tables, strutils, os, osproc, tempfiles, sequtils, algorithm, json]
import std/posix
import core/crypto/hash_kernel
import core/trusted/verification_model_types
import core/trusted/axiom_ir_helpers
import core/trusted/symbol_table_types
import core/trusted/verification_result_types
import core/trusted/candidate_evidence
import core/types/solver_types
import verification/obligation/candidate_eligibility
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

  test "zero-parameter witness: call exactly target() with no input lines passes; mismatched call fails":
    let record = RustReplayRecord(
      verdict: rvAgree,
      outcome: rroAgree,
      exitCode: 0,
      observedOutput: "AXIOM_REPLAY_BEGIN\n2147483648\nAXIOM_REPLAY_END",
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
    let zeroPayload = witnessEnvelopePayload(WitnessAdapterRust, "acme/subject",
      "src/lib.rs", "SIGN_MASK", @[], @[], "none") &
      @["propertyViolated=(= result 1)"] & replayLines
    check propositionDisprovedPayloadProblem(zeroPayload) == ""
    var mismatched = zeroPayload
    for i, line in mismatched:
      if line.startsWith("witness.call="):
        mismatched[i] = "witness.call=OTHER()"
    check propositionDisprovedPayloadProblem(mismatched).len > 0
    var withInput = zeroPayload & @["input.x=1"]
    check propositionDisprovedPayloadProblem(withInput) == ""
    # parameterized call shape still requires input valuation
    let paramPayload = witnessEnvelopePayload(WitnessAdapterRust, "acme/subject",
      "src/lib.rs", "add_u8", @["a"], @["1"], "none") &
      @["propertyViolated=(= result 1)"] & replayLines
    check propositionDisprovedPayloadProblem(
      paramPayload.filterIt(not it.startsWith("input."))).len > 0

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

# ---------------------------------------------------------------------------
# General multi-module relational replay (#1783)
# ---------------------------------------------------------------------------

proc validRelationalCallSequenceWitnessPayload(): seq[string] =
  result = validCallSequenceWitnessPayload()
  for i, line in result:
    if line.startsWith("witness.target="):
      result[i] = "witness.target=b/accept_mod.nim::ticketAccept"
    elif line.startsWith("witness.targets="):
      result[i] = "witness.targets=a/sign_mod.nim::ticketSign,b/accept_mod.nim::ticketAccept"
  result.add("witness.callSequenceTarget.0=a/sign_mod.nim::ticketSign")
  result.add("witness.callSequenceTarget.1=a/sign_mod.nim::ticketSign")
  result.add("witness.callSequenceTarget.2=b/accept_mod.nim::ticketAccept")

proc relationalUnitSteps(): seq[CallSequenceStep] =
  @[
    CallSequenceStep(resultVar: "r0", symbol: "ticketSign",
      paramNames: @["serviceId", "waitFor"], argValues: @["7", "1"],
      modulePath: "a/sign_mod.nim"),
    CallSequenceStep(resultVar: "r1", symbol: "ticketAccept",
      paramNames: @["sigA", "sigB"], argValues: @["r0", "1"],
      modulePath: "b/accept_mod.nim")
  ]

proc gitFixture(root, args: string) =
  let (output, code) = execCmdEx("git -C \"" & root & "\" " & args,
    options = {poStdErrToStdOut, poUsePath})
  doAssert code == 0, output

proc writeRelationalUnitSubject(dirName, acceptSource: string): string =
  let root = getTempDir() / dirName
  removeDir(root)
  createDir(root / "a")
  createDir(root / "b")
  writeFile(root / "a" / "sign_mod.nim",
    "func ticketSign*(serviceId: int64; waitFor: int64): int64 =\n" &
    "  waitFor\n")
  writeFile(root / "b" / "accept_mod.nim", acceptSource)
  discard execCmdEx("git -C \"" & root & "\" init -q",
    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" add -A",
    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root &
    "\" -c user.name=ax -c user.email=ax@test commit -q -m init",
    options = {poStdErrToStdOut, poUsePath})
  root

suite "General relational replay and witness validation":
  test "relational payload binds every module target and rejects tampering":
    let payload = validRelationalCallSequenceWitnessPayload()
    check propositionDisprovedPayloadProblem(payload) == ""
    let missingTarget = payload.filterIt(
      not it.startsWith("witness.callSequenceTarget.2="))
    check propositionDisprovedPayloadProblem(missingTarget).contains(
      "one target per step")
    var wrongTarget = payload
    for i, line in wrongTarget:
      if line == "witness.callSequenceTarget.2=b/accept_mod.nim::ticketAccept":
        wrongTarget[i] = "witness.callSequenceTarget.2=c/accept_mod.nim::ticketAccept"
    check propositionDisprovedPayloadProblem(wrongTarget).contains("first-use")
    var forwardRef = payload
    for i, line in forwardRef:
      if line.startsWith("witness.callSequence.0="):
        forwardRef[i] = "witness.callSequence.0=r0 = ticketSign(serviceId=r2, waitFor=1)"
    check propositionDisprovedPayloadProblem(forwardRef).contains(
      "forward variable")
    var duplicateIndex = payload
    for i, line in duplicateIndex:
      if line.startsWith("witness.callSequenceTarget.1="):
        duplicateIndex[i] = "witness.callSequenceTarget.0=a/sign_mod.nim::ticketSign"
    check propositionDisprovedPayloadProblem(duplicateIndex).contains(
      "contiguous")

  test "relational harness is deterministic and rejects invalid dataflow":
    var steps = relationalUnitSteps()
    steps[0].argValues[0] = "-1"
    let harness = relationalCallSequenceHarnessSource(steps)
    check harness.len > 0
    check harness == relationalCallSequenceHarnessSource(steps)
    check harness.contains("include sign_mod\ninclude accept_mod\n")
    check harness.contains("ticketSign(serviceId=(-1), waitFor=1)")
    check harness.contains("echo $axReplayStep0\n")
    check harness.contains("echo $axReplayStep1\n")
    var forward = steps
    forward[0].argValues[0] = "r1"
    check relationalCallSequenceHarnessSource(forward) == ""
    var duplicate = steps
    duplicate[1].resultVar = "r0"
    check relationalCallSequenceHarnessSource(duplicate) == ""
    var collision = steps
    collision[0].modulePath = "a/shared.nim"
    collision[1].modulePath = "b/shared.nim"
    check relationalCallSequenceHarnessSource(collision) == ""
    check relationalCallSequenceHarnessSource(steps[0 .. 0]) == ""

  test "multi-module replay agrees on the violation and fails on the fixed control":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_ce_relational_state")
    let violatedSource =
      "func ticketAccept*(sigA: int64; sigB: int64): int64 =\n" &
      "  if sigA == sigB: 1 else: 0\n"
    let fixedSource =
      "func ticketAccept*(sigA: int64; sigB: int64): int64 =\n" &
      "  if sigA == sigB: 0 else: 1\n"
    let root = writeRelationalUnitSubject("ax_ce_relational_violated",
      violatedSource)
    let post = irEq(irVar("result", bv64), irLit(0))
    let replay = replayConfirmedRelationalCallSequence(root,
      relationalUnitSteps(), @[post])
    check replay.agreed
    check replay.diagnostics.len == 0
    check replay.payload.anyIt(it ==
      "witness.callSequenceTarget.0=a/sign_mod.nim::ticketSign")
    check replay.payload.anyIt(it ==
      "witness.callSequenceTarget.1=b/accept_mod.nim::ticketAccept")
    let witnessProblem = propositionDisprovedPayloadProblem(replay.payload)
    check witnessProblem == "" or witnessProblem == "replay.stdlibHash is empty"
    let fixedRoot = writeRelationalUnitSubject("ax_ce_relational_fixed",
      fixedSource)
    let control = replayConfirmedRelationalCallSequence(fixedRoot,
      relationalUnitSteps(), @[post])
    check not control.agreed
    check control.payload.len == 0
    check control.diagnostics.startsWith("rvDisagree")
    var forward = relationalUnitSteps()
    forward[0].argValues[0] = "r1"
    let malformed = replayConfirmedRelationalCallSequence(root, forward, @[post])
    check not malformed.agreed
    check malformed.payload.len == 0
    check malformed.diagnostics ==
      "rvUnavailable:relational call sequence is not replayable"

  test "HEAD binding rejects every unbound relational module":
    let violatedSource =
      "func ticketAccept*(sigA: int64; sigB: int64): int64 =\n" &
      "  if sigA == sigB: 1 else: 0\n"
    let fixedSource =
      "func ticketAccept*(sigA: int64; sigB: int64): int64 =\n" &
      "  if sigA == sigB: 0 else: 1\n"
    let post = irEq(irVar("result", bv64), irLit(0))
    proc rejected(root, expected: string) =
      let replay = replayConfirmedRelationalCallSequence(root,
        relationalUnitSteps(), @[post])
      check not replay.agreed
      check replay.payload.len == 0
      check replay.diagnostics.contains(expected)

    let modified = writeRelationalUnitSubject(
      "ax_ce_relational_modified_head", violatedSource)
    writeFile(modified / "b" / "accept_mod.nim", fixedSource)
    rejected(modified, "bytes differ")

    let untracked = writeRelationalUnitSubject(
      "ax_ce_relational_untracked_head", violatedSource)
    gitFixture(untracked, "rm -q --cached b/accept_mod.nim")
    gitFixture(untracked, "commit -q -m remove-accept")
    rejected(untracked, "not tracked")

    let ignored = writeRelationalUnitSubject(
      "ax_ce_relational_ignored_head", violatedSource)
    gitFixture(ignored, "rm -q --cached b/accept_mod.nim")
    writeFile(ignored / ".gitignore", "b/accept_mod.nim\n")
    gitFixture(ignored, "add .gitignore")
    gitFixture(ignored, "commit -q -m ignore-accept")
    rejected(ignored, "not tracked")

    let linked = writeRelationalUnitSubject(
      "ax_ce_relational_symlink_head", violatedSource)
    let target = linked / "b" / "target.nim"
    writeFile(target, violatedSource)
    removeFile(linked / "b" / "accept_mod.nim")
    createSymlink(target, linked / "b" / "accept_mod.nim")
    gitFixture(linked, "add -A")
    gitFixture(linked, "-c user.name=ax -c user.email=ax@test commit -q -m symlink")
    rejected(linked, "regular non-symlink")

# ---------------------------------------------------------------------------
# nim-libp2p Kademlia ticket-wait signing-input truncation lane
# (config/spec/nim_libp2p_ticket_wait_truncation.json,
#  docs/spec/nim_libp2p_ticket_wait_truncation_contract.md)
# ---------------------------------------------------------------------------

import cli/axiom_engine
import cli/external_subject_registry
import core/sorter/sorter_core
import core/topology/topology_engine
import core/results as axResults
import core/utils/repo_root
import core/trusted/specification_artifact
import core/trusted/claim_authority
import core/trusted/ir_to_smt
import verification/obligation/canonical_verification
import infrastructure/external_ir_materializer
import verification/symbolic_test_synth
import core/trusted/axiom_pragmas

const TicketWaitSubjectBytes* =
  "import results, chronos\n" &
  "\n" &
  "type Ticket* = object\n" &
  "  advertisement*: Opt[seq[byte]]\n" &
  "  tInit*: Opt[int64]\n" &
  "  tMod*: Opt[int64]\n" &
  "  tWaitFor*: Opt[Duration]\n" &
  "\n" &
  "proc toBytes*(ticket: Ticket): seq[byte] =\n" &
  "  let ad = ticket.advertisement.get(@[])\n" &
  "  var buf: seq[byte]\n" &
  "  for ch in \"logos-service-discovery-ticket-v1\":\n" &
  "    buf.add(byte(ch))\n" &
  "  for sh in [56, 48, 40, 32, 24, 16, 8, 0]:\n" &
  "    buf.add(byte((ticket.tInit.get(0).uint64 shr sh) and 0xff))\n" &
  "  for sh in [56, 48, 40, 32, 24, 16, 8, 0]:\n" &
  "    buf.add(byte((ticket.tMod.get(0).uint64 shr sh) and 0xff))\n" &
  "  let wSecs = ticket.tWaitFor.get(ZeroDuration).seconds\n" &
  "  let wait32 = uint32(wSecs and 0xffffffff'i64)\n" &
  "  for sh in [24, 16, 8, 0]:\n" &
  "    buf.add(byte((wait32 shr sh) and 0xff))\n" &
  "  buf\n"

# A tiny self-contained dependency shell for the synthetic replay fixture: the
# stamped harness template imports `chronos, results` (what the real
# protobuf.nim's public surface needs to build a Ticket value).
const TicketWaitSyntheticResults* =
  "type Opt*[T] = object\n" &
  "  has: bool\n" &
  "  val: T\n" &
  "\n" &
  "proc some*[T](O: type Opt, v: T): Opt[T] =\n" &
  "  Opt[T](has: true, val: v)\n" &
  "\n" &
  "proc get*[T](o: Opt[T], default: T): T =\n" &
  "  if o.has: o.val else: default\n"

const TicketWaitSyntheticChronos* =
  "type Duration* = object\n" &
  "  ns: int64\n" &
  "\n" &
  "const ZeroDuration* = Duration(ns: 0)\n" &
  "proc seconds*(v: int64): Duration =\n" &
  "  Duration(ns: v * 1_000_000_000'i64)\n" &
  "proc seconds*(d: Duration): int64 =\n" &
  "  d.ns div 1_000_000_000'i64\n"

proc committedTicketWaitOverlayNode(): JsonNode =
  parseJson(readFile(repoRootConst() / "config" / "spec" /
                     "nim_libp2p_ticket_wait_truncation.json"))

proc ticketWaitFixtureResolver(root: string): ModuleContentResolver =
  result = proc(modulePath: string): Option[string] {.raises: [].} =
    try:
      some(readFile(root / modulePath))
    except CatchableError:
      none(string)

proc writeTicketWaitSubject(dirName: string; withResultsShell: bool): string =
  ## A git-backed synthetic subject carrying the same module path as the
  ## overlay pin; the module's toBytes applies the 32-bit truncation.
  let root = getTempDir() / dirName
  removeDir(root)
  createDir(root / "libp2p" / "protocols" / "kademlia")
  writeFile(root / "libp2p" / "protocols" / "kademlia" / "protobuf.nim",
    TicketWaitSubjectBytes)
  if withResultsShell:
    writeFile(root / "results.nim", TicketWaitSyntheticResults)
    writeFile(root / "chronos.nim", TicketWaitSyntheticChronos)
  discard execCmdEx("git -C \"" & root & "\" init -q",
                    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" add -A",
                    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root &
    "\" -c user.name=ax -c user.email=ax@test commit -q -m init",
    options = {poStdErrToStdOut, poUsePath})
  root

let ticketWaitCensus: Option[ExternalCandidateCensus] = block:
  let root = getTempDir() / "ax_ticket_wait_synth_root"
  removeDir(root)
  createDir(root / "libp2p" / "protocols" / "kademlia")
  writeFile(root / "libp2p" / "protocols" / "kademlia" / "protobuf.nim",
    TicketWaitSubjectBytes)
  var census = ExternalCandidateCensus()
  let domainRes = loadNimLibp2pTicketWaitOverlayDomain()
  if axResults.isErr(domainRes):
    none(ExternalCandidateCensus)
  else:
    let synth = synthesizeNimLibp2pTicketWaitCandidate(
      "toBytes", domainRes.get().modulePath,
      ticketWaitFixtureResolver(root), domainRes.get(), census)
    if axResults.isErr(synth): none(ExternalCandidateCensus)
    else: some(census)

proc ticketWaitCarrier(census: ExternalCandidateCensus; name: string): ExternalIrEntry =
  for e in census.eligible:
    if e.funcDef.name == name:
      return e
  ExternalIrEntry(funcDef: IRFuncDef(name: "<missing>"))

proc ticketWaitModelRaw(w: int64): string =
  "sat\n(define-fun w () (_ BitVec 64) #x" & toHex(w, 16) & ")\n"

suite "ticket-wait lane -- overlay validation (soExplicit, fail-closed)":

  test "the committed overlay loads and pins the adopted domain, models, and laws":
    let loaded = loadNimLibp2pTicketWaitOverlayDomain()
    check axResults.isOk(loaded)
    let domain = loaded.get()
    check domain.modulePath == "libp2p/protocols/kademlia/protobuf.nim"
    check domain.symbols == @["toBytes"]
    check domain.importModule == "libp2p/protocols/kademlia/protobuf"
    check domain.subjectBlobSha256 ==
      "7c1b88438bc7d1dd7fa6eedff3957961f4c61e45c57fb0d4770f0ced33b7e9b6"
    check domain.domainVar == "w"
    check domain.domainLower == 4294967296'i64
    check domain.domainBound == 4294967297'i64
    check domain.ruleId == "external:libp2p/kademlia/ticket-wait-signing-law"
    # defect model: the truncation restricted to the wrap window (w - 2^32)
    check domain.defectModel.kind == irBinOp
    check domain.defectModel.binOp == boSub
    check domain.defectModel.binLhs.kind == irVar
    check domain.defectModel.binLhs.varName == "w"
    check domain.defectModel.binRhs.litVal == 4294967296'i64
    check domain.defectLaw.kind == irVar and domain.defectLaw.varName == "w"
    # control model and law are the adopted law (w == w)
    check domain.controlModel.kind == irVar and domain.controlModel.varName == "w"
    check domain.controlLaw.kind == irVar and domain.controlLaw.varName == "w"
    check domain.defectGroundingSymbol == "toBytes"
    check domain.controlGroundingSymbol == "toBytes"
    check domain.defectGroundingLines == "177-187"
    check domain.controlGroundingLines == "177-187"

  test "the committed overlay is an authorized soExplicit spec with the law as data":
    let specRes = explicitSpecFromOverlay(committedTicketWaitOverlayNode())
    check axResults.isOk(specRes)
    let spec = specRes.get()
    check spec.origin == soExplicit
    check isAuthorizedForVerification(spec.origin)
    check spec.canonicalSpecIR.len == 6
    check spec.canonicalSpecIR.contains("ticketWaitLaw(w) == w")
    check spec.canonicalSpecIR.contains(
      "ticketWaitSigningTruncated(w) == (w - 4294967296)")
    check spec.canonicalSpecIR.contains("ticketWaitLawControl(w) == w")
    check spec.canonicalSpecIR.contains("ticketWaitSigningControl(w) == w")

  test "fail-closed: wrong clause count is rejected":
    var node = committedTicketWaitOverlayNode()
    node["canonicalSpecIR"].elems.delete(3)
    check axResults.isErr(validateNimLibp2pTicketWaitOverlayNode(node))
    node = committedTicketWaitOverlayNode()
    node["canonicalSpecIR"].elems.add(%"ticketWaitExtra(w) == w")
    check axResults.isErr(validateNimLibp2pTicketWaitOverlayNode(node))

  test "fail-closed: a body outside the closed grammar is rejected":
    var node = committedTicketWaitOverlayNode()
    node["canonicalSpecIR"].elems[3] =
      %"ticketWaitSigningTruncated(w) == (w * 2)"
    let res = validateNimLibp2pTicketWaitOverlayNode(node)
    check axResults.isErr(res)
    check res.error.contains("closed grammar")

  test "fail-closed: wrong carrier names are rejected":
    var node = committedTicketWaitOverlayNode()
    node["carriers"][0]["name"] = %"svSliceLenActual"
    let res = validateNimLibp2pTicketWaitOverlayNode(node)
    check axResults.isErr(res)
    check res.error.contains("must be named")

  test "fail-closed: a wrong domain variable or reversed domain is rejected":
    var node = committedTicketWaitOverlayNode()
    node["canonicalSpecIR"].elems[0] = %"4294967296 <= x"
    check axResults.isErr(validateNimLibp2pTicketWaitOverlayNode(node))
    node = committedTicketWaitOverlayNode()
    node["canonicalSpecIR"].elems[0] = %"5 <= w"
    node["canonicalSpecIR"].elems[1] = %"w <= 1"
    check axResults.isErr(validateNimLibp2pTicketWaitOverlayNode(node))

  test "fail-closed: non-explicit origin, missing fields and bad pins are rejected":
    var node = committedTicketWaitOverlayNode()
    node["specOrigin"] = %"soMined"
    check axResults.isErr(validateNimLibp2pTicketWaitOverlayNode(node))
    node = committedTicketWaitOverlayNode()
    delete(node["claimOwnership"], "provenance")
    check axResults.isErr(validateNimLibp2pTicketWaitOverlayNode(node))
    node = committedTicketWaitOverlayNode()
    node["subject"]["blobSha256"] = %"7c1b8843"
    check axResults.isErr(validateNimLibp2pTicketWaitOverlayNode(node))
    check axResults.isErr(validateNimLibp2pTicketWaitOverlayNode(nil))

  test "overlayDeclares and routing govern only the pinned module and carriers":
    let domain = loadNimLibp2pTicketWaitOverlayDomain().get()
    let modPath = "libp2p/protocols/kademlia/protobuf.nim"
    check overlayDeclaresLibp2pTicketWaitSubject(domain, "toBytes", modPath)
    check overlayDeclaresLibp2pTicketWaitSubject(domain,
      TicketWaitDefectCarrierName, modPath)
    check overlayDeclaresLibp2pTicketWaitSubject(domain,
      TicketWaitControlCarrierName, modPath)
    check not overlayDeclaresLibp2pTicketWaitSubject(domain, "sign", modPath)
    check not overlayDeclaresLibp2pTicketWaitSubject(domain, "toBytes",
      "libp2p/utils/bytesview.nim")
    block:
      let (routed, fn, module) = libp2pTicketWaitCarrierTargetRouting(
        modPath & "::" & TicketWaitDefectCarrierName, domain)
      check routed
      check fn == TicketWaitDefectCarrierName
      check module == modPath
    block:
      let (routed, fn, module) = libp2pTicketWaitCarrierTargetRouting(
        TicketWaitControlCarrierName, domain)
      check routed
      check fn == TicketWaitControlCarrierName
      check module == modPath
    check libp2pTicketWaitCarrierTargetRouting(
      "libp2p/utils/bytesview.nim::toOpenArray", domain).routed == false
    check libp2pTicketWaitCarrierTargetRouting("ticketWaitUnknown",
      domain).routed == false

  test "the subject pin verifies bytes and fails closed on mismatch / is inert when absent":
    let domain = loadNimLibp2pTicketWaitOverlayDomain().get()
    let root = getTempDir() / "ax_ticket_wait_pin_root"
    removeDir(root)
    createDir(root / "libp2p" / "protocols" / "kademlia")
    writeFile(root / "libp2p" / "protocols" / "kademlia" / "protobuf.nim",
      TicketWaitSubjectBytes)
    let mismatch = verifyLibp2pTicketWaitSubjectPin(domain, root)
    check axResults.isErr(mismatch)
    check mismatch.error.contains("blob mismatch")
    let absent = verifyLibp2pTicketWaitSubjectPin(domain,
      getTempDir() / "ax_ticket_wait_pin_absent_root")
    check axResults.isOk(absent)
    check absent.get == false

  test "the registry entry loads with the ticket-wait envelope and an adapter":
    let regRes = loadExternalSubjectRegistry(
      specDir = repoRootConst() / "config" / "spec")
    check axResults.isOk(regRes)
    var entry: Option[RegistryEntry] = none(RegistryEntry)
    for e in regRes.get().entries:
      if e.specRelPath == ticketWaitRegistryEntryRelPath:
        entry = some(e)
    check entry.isSome
    let e = entry.get()
    check e.specId == "SPEC-LIBP2P-TICKET-WAIT"
    check e.capability == capTicketWait
    check e.presence == ppOptional
    check e.precedence == 80
    check e.governedModule == "libp2p/protocols/kademlia/protobuf.nim"
    check e.governedSymbols == @["toBytes"]
    check e.replay.isSome
    check e.replay.get().templateId == "ticket-wait-v1"
    check e.replay.get().importModule == "libp2p/protocols/kademlia/protobuf"
    check e.replay.get().observation == obsSingleCallInt
    check e.replay.get().slots == @["<module>", "<lit>"]
    let adapter = capabilityAdapterFor(e)
    check adapter.isSome
    check adapter.get().capability == capTicketWait
    let tplRes = replayTemplate("ticket-wait-v1")
    check axResults.isOk(tplRes)
    let tpl = tplRes.get
    check tpl.startsWith("import " & ReplayModulePlaceholder & "\n")
    check tpl.count(ReplayModulePlaceholder) == 1
    check tpl.count(ReplayValuePlaceholder) == 1
    check tpl.contains("toBytes(axTicketWait) == toBytes(axTicketResidue)")
    check tpl.contains(ReplayBeginMarker)
    check tpl.contains(ReplayEndMarker)

suite "ticket-wait lane -- constructed carriers, differential, replay":

  let census = ticketWaitCensus

  test "both carriers are recorded, and the eligible pair rides the census":
    check census.isSome
    let c = census.get
    check c.records.len == 2
    let names = c.records.mapIt(it.functionName).sorted
    check names == @[TicketWaitControlCarrierName, TicketWaitDefectCarrierName]
    let defectRec = c.records.filterIt(it.functionName == TicketWaitDefectCarrierName)
    let controlRec = c.records.filterIt(it.functionName == TicketWaitControlCarrierName)
    check defectRec.len == 1 and controlRec.len == 1
    check defectRec[0].carrierRole == crClaim
    check controlRec[0].carrierRole == crControl
    check c.eligible.len == 2

  test "the defect carrier is wave-faced under the examined symbol":
    let defect = census.get.eligible.filterIt(it.entry.name == "toBytes")
    check defect.len == 1
    check defect[0].funcDef.name == TicketWaitDefectCarrierName

  test "defect body is w - 4294967296, control body is w, preconditions bind the domain":
    let defectFd = census.get.ticketWaitCarrier(TicketWaitDefectCarrierName).funcDef
    check defectFd.name == TicketWaitDefectCarrierName
    check defectFd.params.len == 1
    check defectFd.params[0].name == "w"
    check defectFd.body.kind == irBinOp
    check defectFd.body.binOp == boSub
    check defectFd.body.binLhs.kind == irVar and defectFd.body.binLhs.varName == "w"
    check defectFd.body.binRhs.kind == irLit
    check defectFd.body.binRhs.litVal == 4294967296'i64
    check defectFd.preConditions.len == 2
    check defectFd.preConditions[0].binOp == boGe
    check defectFd.preConditions[0].binRhs.litVal == 4294967296'i64
    check defectFd.preConditions[1].binOp == boLe
    check defectFd.preConditions[1].binRhs.litVal == 4294967297'i64
    let controlFd = census.get.ticketWaitCarrier(TicketWaitControlCarrierName).funcDef
    check controlFd.body.kind == irVar and controlFd.body.varName == "w"
    # claim: model == law, beta-spliced with exactly one result occurrence
    check defectFd.postConditions.len == 1
    let post = defectFd.postConditions[0]
    check post.kind == irBinOp and post.binOp == boEq
    check "result:" notin $post
    check post.binRhs.kind == irVar and post.binRhs.varName == "w"
    check post.binLhs.kind == irBinOp and post.binLhs.binOp == boSub
    let controlPost = controlFd.postConditions[0]
    check controlPost.binLhs.kind == irVar and controlPost.binLhs.varName == "w"
    check controlPost.binRhs.kind == irVar and controlPost.binRhs.varName == "w"

  test "the stamped harness names the subject module and the model slot":
    let defect = census.get.ticketWaitCarrier(TicketWaitDefectCarrierName)
    let tpl = defect.parseBound.replayHarnessTemplate
    check tpl.len > 0
    check tpl.contains("import libp2p/protocols/kademlia/protobuf")
    check tpl.contains("AXIOM_REPLAY_BEGIN")
    check tpl.contains("AXIOM_REPLAY_END")
    check tpl.contains("<module>") == false
    check tpl.count("<lit>") == 1

  test "solver: the defect obligation is SAT in-domain, control is UNSAT":
    let defectFd = census.get.ticketWaitCarrier(TicketWaitDefectCarrierName).funcDef
    let controlFd = census.get.ticketWaitCarrier(TicketWaitControlCarrierName).funcDef
    let adapter = newSolverAdapter(z3Path = "z3", timeoutMs = 5000)
    let defectScript = irToSmtScript(defectFd)
    check defectScript.len > 0
    check defectScript.contains("(bvsub w #x0000000100000000)")
    let defectOutcome = adapter.solve(defectScript)
    check defectOutcome.status == sosSat
    var boundW = false
    for b in defectOutcome.modelBindings:
      if b.name == "w":
        boundW = true
        let val = parseConcreteLiteral(bindingToNimLiteral(b, bv64))
        check val.isSome
        let isInDomain = val.get.i == 4294967296'i64 or val.get.i == 4294967297'i64
        check isInDomain
    check boundW
    let controlScript = irToSmtScript(controlFd)
    check controlScript.len > 0
    let controlOutcome = adapter.solve(controlScript)
    check controlOutcome.status == sosUnsat

  test "replay on a synthetic truncating subject: defect reproduced (rvAgree)":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_ticket_wait_state")
    let root = writeTicketWaitSubject("ax_ticket_wait_replay_trunc", true)
    let defect = census.get.ticketWaitCarrier(TicketWaitDefectCarrierName)
    # The synthetic tree names `results` (one of the subject dep packages), so
    # the replay's dep resolution takes the explicit override: the synthetic
    # root itself supplies the minimal `results` / `chronos` shells the
    # stamped harness imports (the real nim-libp2p dependency stack is not
    # needed for this fixture).
    putEnv(ReplayDepPathsEnvVar, root)
    let replay = replayConfirmedDisproof(root,
      "libp2p/protocols/kademlia/protobuf.nim", defect.funcDef,
      ticketWaitModelRaw(4294967296'i64), defect.parseBound)
    delEnv(ReplayDepPathsEnvVar)
    check replay.agreed
    check replay.diagnostics.len == 0
    check replay.payload.anyIt(it == "input.w=4294967296")
    check replay.payload.anyIt(it == "replay.verdict=rvAgree")

suite "ticket-wait lane -- routed carrier target projection (#1491)":

  test "projectRoutedCarrierIntoSelection projects the wave-facing carrier key once":
    let loaded = loadNimLibp2pTicketWaitOverlayDomain()
    check axResults.isOk(loaded)
    let domain = loaded.get
    let target = domain.modulePath & "::" & TicketWaitDefectCarrierName
    let routing = libp2pTicketWaitCarrierTargetRouting(target, domain)
    check routing.routed
    check routing.fnName == TicketWaitDefectCarrierName
    check routing.modulePath == domain.modulePath
    let root = getTempDir() / "ax_ticket_wait_projection_root"
    removeDir(root)
    createDir(root / "libp2p" / "protocols" / "kademlia")
    writeFile(root / "libp2p" / "protocols" / "kademlia" / "protobuf.nim",
      TicketWaitSubjectBytes)
    var census = ExternalCandidateCensus()
    let synth = synthesizeNimLibp2pTicketWaitCandidate(
      routing.fnName, routing.modulePath, ticketWaitFixtureResolver(root),
      domain, census)
    check axResults.isOk(synth)
    check synth.get()
    check census.eligible.len == 2
    var prepared: PreparedRun
    prepared.analysis = TopologyAnalysis()
    prepared.frontier = @[]
    let unitKey = routing.modulePath & "::" & routing.fnName
    projectRoutedCarrierIntoSelection(prepared, routing.modulePath, routing.fnName)
    projectRoutedCarrierIntoSelection(prepared, routing.modulePath, routing.fnName)
    check prepared.frontier.len == 1
    check sorterNodeIdString(prepared.frontier[0]) == unitKey
    check prepared.analysis.state.nodes.len == 1
    let node = prepared.analysis.state.nodes[0]
    check sorterNodeIdString(node.id) == unitKey
    check node.modulePath == routing.modulePath
    check node.functionName == routing.fnName
    check node.dependencyIds.len == 0
    check census.eligible.anyIt(it.entry.sourcePath & "::" & it.entry.name == unitKey)
    let plan = buildSorterPlan(prepared.analysis.state)
    check plan.workItems.anyIt(sorterNodeIdString(it.nodeId) == unitKey)

proc ticketWaitSelectionPrepared(withGovernedNode: bool): PreparedRun =
  ## Prepared run seeded with the committed registry + ticket-wait payload,
  ## mirroring the prepare-phase state before frontier selection.
  var prepared: PreparedRun
  prepared.analysis = TopologyAnalysis()
  let modPath = "libp2p/protocols/kademlia/protobuf.nim"
  if withGovernedNode:
    let governedId = modPath & "::toBytes"
    prepared.analysis.state.nodes.add(
      makeSorterNode(modPath, "toBytes", sorterNodeId(governedId), @[]))
    prepared.frontier.add(sorterNodeId(governedId))
  let regRes = loadExternalSubjectRegistry(
    specDir = repoRootConst() / "config" / "spec")
  doAssert axResults.isOk(regRes)
  prepared.subjectRegistry = regRes.get()
  for entry in prepared.subjectRegistry.entries:
    if entry.specRelPath == ticketWaitRegistryEntryRelPath:
      let adapterOpt = capabilityAdapterFor(entry)
      doAssert adapterOpt.isSome
      let payload = adapterOpt.get().validate(entry.raw)
      doAssert payload.isOk()
      prepared.registryPayloads.add((entry.specRelPath, payload.get()))
  prepared

type SelectionCapture = object
  selected: seq[string]
  log: string

proc runCapturedSelection(prepared: var PreparedRun; target, root, label: string):
    SelectionCapture =
  ## Run the production selection phase + summary log with stderr captured.
  let logPath = getTempDir() / ("ax_ticket_wait_selection_" & label & ".log")
  discard tryRemoveFile(logPath)
  let fd = posix.open(cstring(logPath), posix.O_CREAT or posix.O_WRONLY or
    posix.O_TRUNC, 0o644)
  doAssert fd >= 0
  let saved = posix.dup(2.cint)
  doAssert saved >= 0
  doAssert posix.dup2(fd, 2.cint) >= 0
  let resolver = ticketWaitFixtureResolver(root)
  let selection = selectPreparedFrontier(prepared, target, resolver, root, 0)
  logSelectionSummary(target, prepared.preEligibilityFrontier,
    selection.preSelectLen, selection.postSelectLen)
  flushFile(stderr)
  doAssert posix.dup2(saved, 2.cint) >= 0
  discard posix.close(fd)
  discard posix.close(saved)
  result.selected = prepared.frontier.mapIt(sorterNodeIdString(it))
  result.log = readFile(logPath)

suite "ticket-wait lane -- carrier target selection parity (#1744)":

  test "carrier-name and governed-symbol targets yield the same selection verdict without NotFound":
    let root = getTempDir() / "ax_ticket_wait_selection_root"
    removeDir(root)
    createDir(root / "libp2p" / "protocols" / "kademlia")
    writeFile(root / "libp2p" / "protocols" / "kademlia" / "protobuf.nim",
      TicketWaitSubjectBytes)
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_ticket_wait_selection_state")
    let modPath = "libp2p/protocols/kademlia/protobuf.nim"
    let governedTarget = modPath & "::toBytes"
    let carrierTarget = modPath & "::" & TicketWaitDefectCarrierName
    var governedPrepared = ticketWaitSelectionPrepared(true)
    let governed = runCapturedSelection(governedPrepared, governedTarget, root,
      "governed")
    var carrierPrepared = ticketWaitSelectionPrepared(true)
    let carrier = runCapturedSelection(carrierPrepared, carrierTarget, root,
      "carrier")
    # Same selection verdict: exactly the named target key, one match.
    check governed.selected == @[governedTarget]
    check carrier.selected == @[carrierTarget]
    check governed.log.contains("--target filter: 1 node(s) match '" &
      governedTarget & "'")
    check carrier.log.contains("--target filter: 1 node(s) match '" &
      carrierTarget & "'")
    check "not found in frontier" notin governed.log
    check "not found in frontier" notin carrier.log
    check "NotFound" notin governed.log
    check "NotFound" notin carrier.log
    check "frontier_selection" notin carrier.log
    # Routed carrier accepted: projected once into frontier/state, adopted
    # overlay recorded, and selection admits it from the accepted synthesis.
    check carrierPrepared.frontier.len == 1
    check carrierPrepared.preEligibilityFrontier.len == 2
    check carrierPrepared.analysis.state.nodes.len == 2
    check carrierPrepared.adoptedSpecRefs.len == 1
    check carrierPrepared.adoptedSpecRefs[0].unitKey == carrierTarget
    check carrierPrepared.adoptedSpecRefs[0].specId == "SPEC-LIBP2P-TICKET-WAIT"
    check carrierPrepared.census.eligible.anyIt(
      it.funcDef.name == TicketWaitDefectCarrierName)
    check governedPrepared.adoptedSpecRefs.anyIt(
      it.unitKey == governedTarget and
      it.specId == "SPEC-LIBP2P-TICKET-WAIT")

  test "bare carrier-name target routes to the same single-node selection verdict":
    let root = getTempDir() / "ax_ticket_wait_selection_bare_root"
    removeDir(root)
    createDir(root / "libp2p" / "protocols" / "kademlia")
    writeFile(root / "libp2p" / "protocols" / "kademlia" / "protobuf.nim",
      TicketWaitSubjectBytes)
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_ticket_wait_selection_bare_state")
    let unitKey = "libp2p/protocols/kademlia/protobuf.nim::" &
      TicketWaitDefectCarrierName
    var prepared = ticketWaitSelectionPrepared(true)
    let captured = runCapturedSelection(prepared, TicketWaitDefectCarrierName,
      root, "bare")
    check captured.selected == @[unitKey]
    check captured.log.contains("--target filter: 1 node(s) match '" &
      TicketWaitDefectCarrierName & "'")
    check "not found in frontier" notin captured.log
    check "NotFound" notin captured.log
    check prepared.frontier.len == 1
    check prepared.adoptedSpecRefs.len == 1
    check prepared.adoptedSpecRefs[0].unitKey == unitKey

suite "solver_adapter — zero-parameter false postcondition (issue #1764)":

  test "zero-parameter false postcondition solves SAT without a Z3 parse error":
    let adapter = newSolverAdapter(z3Path = "z3", timeoutMs = 10000,
                                   printCertificate = true)
    var f = irFuncDef("SIGN_MASK", @[], bv64, irLit(2147483648'i64))
    f.postConditions = @[irEq(irVar("result", bv64), irLit(1))]
    let script = irToSmtScript(f)
    let outcome = adapter.solve(script)
    check outcome.status == sosSat
    check not outcome.diagnostics.contains("(error")
    check not outcome.diagnostics.contains("arguments missing")

import verification/certificate_verifier
import verification/extraction_agreement

# ---------------------------------------------------------------------------
# Source-grounded width-law obligation/witness/replay/grounding slice (#1783)
# ---------------------------------------------------------------------------

##


const
  # The real toBytes shape from iftech/nim-libp2p@583f2c2e
  # libp2p/protocols/kademlia/protobuf.nim:177-187 (parse-only benchmark).
  RealTicketSource =
    "const ticketDomain = \"logos-service-discovery-ticket-v1\"\n" &
    "\n" &
    "type Ticket* {.proto2.} = object\n" &
    "  advertisement* {.fieldNumber: 1.}: Opt[seq[byte]]\n" &
    "  tInit* {.fieldNumber: 2, pint.}: Opt[UnixTimestamp]\n" &
    "  tMod* {.fieldNumber: 3, pint.}: Opt[UnixTimestamp]\n" &
    "  tWaitFor* {.fieldNumber: 4, ext.}: Opt[Duration]\n" &
    "  signature* {.fieldNumber: 5.}: Opt[seq[byte]]\n" &
    "\n" &
    "proc toBytes*(ticket: Ticket): seq[byte] {.raises: [], gcsafe.} =\n" &
    "  let ad = ticket.advertisement.get(@[])\n" &
    "  var buf = newSeqOfCap[byte](ticketDomain.len + 32 + 20)\n" &
    "  buf.add(ticketDomain.toBytes())\n" &
    "  buf.add(sha256.digest(ad).data)\n" &
    "  buf.add(@(toBytesBE(ticket.tInit.get(0).uint64)))\n" &
    "  buf.add(@(toBytesBE(ticket.tMod.get(0).uint64)))\n" &
    "  buf.add(@(toBytesBE(ticket.tWaitFor.get(ZeroDuration).seconds.uint32)))\n" &
    "  buf\n"

  # Replayable synthetic module carrying the same value-flow shape.
  TicketTruncatingSource =
    "import results, chronos\n" &
    "\n" &
    "type Ticket* = object\n" &
    "  advertisement*: Opt[seq[byte]]\n" &
    "  tInit*: Opt[int64]\n" &
    "  tMod*: Opt[int64]\n" &
    "  tWaitFor*: Opt[Duration]\n" &
    "\n" &
    "proc toBytes*(ticket: Ticket): seq[byte] =\n" &
    "  let w32 = ticket.tWaitFor.get(ZeroDuration).seconds.uint32\n" &
    "  result = @[]\n" &
    "  result.add(byte(w32 and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 8) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 16) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 24) and 0xff'u32))\n"

  # Width-preserving fixed form modeled on upstream 4d13678f3: the semantic
  # seconds value is widened to uint64 first, the low word is serialised, and
  # the upper word is appended only when nonzero. The field value no longer
  # flows directly into a narrowing conversion.
  TicketFixedSource =
    "import results, chronos\n" &
    "\n" &
    "type Ticket* = object\n" &
    "  advertisement*: Opt[seq[byte]]\n" &
    "  tInit*: Opt[int64]\n" &
    "  tMod*: Opt[int64]\n" &
    "  tWaitFor*: Opt[Duration]\n" &
    "\n" &
    "proc toBytes*(ticket: Ticket): seq[byte] =\n" &
    "  let waitSeconds = ticket.tWaitFor.get(ZeroDuration).seconds.uint64\n" &
    "  let waitHigh = waitSeconds shr 32\n" &
    "  let w32 = waitSeconds.uint32\n" &
    "  result = @[]\n" &
    "  result.add(byte(w32 and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 8) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 16) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 24) and 0xff'u32))\n" &
    "  if waitHigh != 0:\n" &
    "    result.add(byte(waitHigh and 0xff))\n"

  # Semantically irrelevant mutation of the truncating source: still collides.
  TicketMutatedSource =
    "import results, chronos\n" &
    "\n" &
    "type Ticket* = object\n" &
    "  advertisement*: Opt[seq[byte]]\n" &
    "  tInit*: Opt[int64]\n" &
    "  tMod*: Opt[int64]\n" &
    "  tWaitFor*: Opt[Duration]\n" &
    "\n" &
    "proc toBytes*(ticket: Ticket): seq[byte] =\n" &
    "  let w32 = ticket.tWaitFor.get(ZeroDuration).seconds.uint32\n" &
    "  result = @[byte(0)]\n" &
    "  result.add(byte(w32 and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 8) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 16) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 24) and 0xff'u32))\n"

  # Second independent subject/property (no Ticket, no uint32, no wait).
  PortTruncatingSource =
    "type Peer* = object\n" &
    "  id*: int64\n" &
    "  port*: int64\n" &
    "\n" &
    "proc encodePort*(peer: Peer): seq[byte] =\n" &
    "  let p16 = peer.port.uint16\n" &
    "  result = @[]\n" &
    "  result.add(byte(p16 and 0xff'u16))\n" &
    "  result.add(byte((p16 shr 8) and 0xff'u16))\n"

  PortFixedSource =
    "type Peer* = object\n" &
    "  id*: int64\n" &
    "  port*: int64\n" &
    "\n" &
    "proc encodePort*(peer: Peer): seq[byte] =\n" &
    "  let p16 = peer.port.uint16\n" &
    "  let hi = (peer.port shr 16) and 0xff'i64\n" &
    "  result = @[]\n" &
    "  result.add(byte(p16 and 0xff'u16))\n" &
    "  result.add(byte((p16 shr 8) and 0xff'u16))\n" &
    "  if hi != 0:\n" &
    "    result.add(byte(hi))\n"

  GroundedResultsShell =
    "type Opt*[T] = object\n" &
    "  has: bool\n" &
    "  val: T\n" &
    "\n" &
    "proc some*[T](O: type Opt, v: T): Opt[T] =\n" &
    "  Opt[T](has: true, val: v)\n" &
    "\n" &
    "proc get*[T](o: Opt[T], default: T): T =\n" &
    "  if o.has: o.val else: default\n"

  GroundedChronosShell =
    "type Duration* = object\n" &
    "  ns: int64\n" &
    "\n" &
    "const ZeroDuration* = Duration(ns: 0)\n" &
    "proc seconds*(v: int64): Duration =\n" &
    "  Duration(ns: v * 1_000_000_000'i64)\n" &
    "proc seconds*(d: Duration): int64 =\n" &
    "  d.ns div 1_000_000_000'i64\n"

proc writeSubject(dirName, moduleRelPath, source: string;
                  withShells: bool): string =
  let root = getTempDir() / dirName
  if dirExists(root): removeDir(root)
  let modulePath = root / moduleRelPath
  createDir(modulePath.parentDir())
  writeFile(modulePath, source)
  if withShells:
    writeFile(root / "results.nim", GroundedResultsShell)
    writeFile(root / "chronos.nim", GroundedChronosShell)
  discard execCmdEx("git -C \"" & root & "\" init -q",
                    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" add -A",
                    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" -c user.name=ax " &
    "-c user.email=ax@test commit -q -m init",
    options = {poStdErrToStdOut, poUsePath})
  root

proc adoptedOverlayGrounding(): SpecGrounding =
  classifySpecGrounding(SpecGroundingInput(
    normativeClause: true,
    normativeRequiresPreservation: false,
    normativeWireWidthBits: 32,
    normativeProvenance: "Logos Service Discovery spec: t_wait_for is uint32",
    adoptedOverlayPresent: true,
    adoptedOverlayProvenance:
      "Axiom overlay SPEC-LIBP2P-TICKET-WAIT injectivity law")).value

suite "source-grounded width-law synthesis":
  test "ticket benchmark: obligation and witness derive from real source AST":
    let res = analyzeSourceWidthLaw(RealTicketSource, "toBytes", "tWaitFor")
    check res.ok
    let ob = res.value
    check ob.subjectFunction == "toBytes"
    check ob.paramName == "ticket"
    check ob.paramType == "Ticket"
    check ob.fieldName == "tWaitFor"
    check ob.fieldType == "Opt[Duration]"
    check ob.accessorChain == @["get", "seconds"]
    check ob.narrowingWidthBits == 32
    check ob.witnessHigh == 4294967296'i64
    check ob.witnessZero == 0'i64

  test "second independent subject: uint16 narrowing derives its own witness":
    let res = analyzeSourceWidthLaw(PortTruncatingSource, "encodePort", "port")
    check res.ok
    let ob = res.value
    check ob.paramType == "Peer"
    check ob.fieldType == "int64"
    check ob.accessorChain.len == 0
    check ob.narrowingWidthBits == 16
    check ob.witnessHigh == 65536'i64
    check ob.witnessZero == 0'i64

  test "fail-closed reasons are named; no constructed model is substituted":
    let missing = analyzeSourceWidthLaw(RealTicketSource, "noSuchFn", "tWaitFor")
    check not missing.ok
    check missing.err.startsWith("UNSUPPORTED_SUBJECT:function not found")
    let noField = analyzeSourceWidthLaw(RealTicketSource, "toBytes", "noField")
    check not noField.ok
    check noField.err.startsWith("UNSUPPORTED_SUBJECT:field declaration not found")
    let parseBad = analyzeSourceWidthLaw("", "toBytes", "x")
    check not parseBad.ok
    check parseBad.err.startsWith("UNSUPPORTED_AST:")
    let broken = analyzeSourceWidthLaw("type T = object\n  x: int\n", "toBytes", "x")
    check not broken.ok
    check broken.err.startsWith("UNSUPPORTED_SUBJECT:function not found")
    check unsupportedAstReason("ckBracket") ==
      "UNSUPPORTED_AST:ckBracket outside the certified-subset wire set (fail-closed)"

  test "fixed source with no field-rooted narrowing is NO_OBLIGATION, not a hit":
    let fixed = analyzeSourceWidthLaw(TicketFixedSource, "toBytes", "tWaitFor")
    check not fixed.ok
    check fixed.err.startsWith("NO_OBLIGATION:no narrowing conversion")
    let fixedPort = analyzeSourceWidthLaw(PortFixedSource, "encodePort", "port")
    check fixedPort.ok
    check fixedPort.value.narrowingWidthBits == 16
    let noFieldUse = analyzeSourceWidthLaw(
      "type T* = object\n  x*: int\n\nproc f*(t: T): int =\n  t.x + 1\n",
      "f", "x")
    check not noFieldUse.ok
    check noFieldUse.err.startsWith("NO_OBLIGATION:no narrowing conversion")

  test "harness is rendered from signature/type declaration, not a template id":
    let ob = analyzeSourceWidthLaw(RealTicketSource, "toBytes", "tWaitFor").value
    let h = renderGroundedReplayHarness(ob, "protobuf")
    check h.ok
    check h.value.contains("include protobuf\n")
    check h.value.contains("default(Ticket)")
    check h.value.contains("axInputHigh.tWaitFor = Opt.some(axWitnessHigh.seconds)")
    check h.value.contains("let axWitnessHigh = 4294967296'i64")
    check h.value.contains("axOutHigh == axOutZero")
    let ob2 = analyzeSourceWidthLaw(PortTruncatingSource, "encodePort", "port").value
    let h2 = renderGroundedReplayHarness(ob2, "port_mod")
    check h2.ok
    check h2.value.contains("include port_mod\n")
    check h2.value.contains("default(Peer)")
    check h2.value.contains("axInputHigh.port = axWitnessHigh")
    check h2.value.contains("let axWitnessHigh = 65536'i64")
    check not h2.value.contains("Ticket")
    var bad = ob
    bad.fieldName = "not an identifier"
    let hb = renderGroundedReplayHarness(bad, "protobuf")
    check not hb.ok

  test "sensitivity controls derive from the narrowing token position":
    let ob = analyzeSourceWidthLaw(RealTicketSource, "toBytes", "tWaitFor").value
    let controls = deriveWidthLawControlSources(RealTicketSource, ob)
    check controls.ok
    check controls.value.fixed.contains(".uint64")
    check not controls.value.fixed.contains(".uint32")
    check controls.value.mutated.endsWith(
      "# axiom-width-law-sensitivity-mutation\n")
    var bad = ob
    bad.narrowingCol += 1
    let badControls = deriveWidthLawControlSources(RealTicketSource, bad)
    check not badControls.ok
    check badControls.err.startsWith("CONTROL_UNSUPPORTED:")

  test "spec grounding: adopted overlay mismatch vs normative contradiction":
    let ticket = adoptedOverlayGrounding()
    check ticket.classification == sgcAdoptedOverlayMismatch
    check ticket.adoptedLawMismatch
    check not ticket.normativeContradiction
    check ticket.normativeConformant
    let normative = classifySpecGrounding(SpecGroundingInput(
      normativeClause: true, normativeRequiresPreservation: true,
      normativeProvenance: "spec clause requires injective signing input")).value
    check normative.classification == sgcNormativeSpecContradiction
    check normative.normativeContradiction
    let silent = classifySpecGrounding(SpecGroundingInput()).value
    check silent.classification == sgcSpecSilent
    let noProv = classifySpecGrounding(SpecGroundingInput(
      adoptedOverlayPresent: true, adoptedOverlayProvenance: "  "))
    check not noProv.ok
    let noProvNorm = classifySpecGrounding(SpecGroundingInput(
      normativeClause: true, normativeRequiresPreservation: true))
    check not noProvNorm.ok

  test "honest verdicts: model-level replay stays UNKNOWN, never green PROVED":
    let ticket = adoptedOverlayGrounding()
    let model = decideGroundedVerdict(ticket, true, true, gvUnknown)
    check model.verdict == gvDisproved
    check model.tier == gctModelLevelReplay
    check model.proofValidity == "UNKNOWN [not-lean-kernel]"
    let rendered = renderGroundedVerdict(model)
    check rendered.startsWith("DISPROVED (model-level replay; proofValidity=UNKNOWN")
    check not rendered.startsWith("PROVED")
    let unknown = decideGroundedVerdict(ticket, false, false, gvUnknown)
    check unknown.verdict == gvUnknown
    check not renderGroundedVerdict(unknown).startsWith("PROVED")
    let conformant = classifySpecGrounding(SpecGroundingInput(
      normativeClause: true, normativeRequiresPreservation: false,
      normativeWireWidthBits: 32,
      normativeProvenance: "normative wire is uint32")).value
    let conformantVerdict = decideGroundedVerdict(conformant, true, true, gvUnknown)
    check conformantVerdict.verdict == gvUnknown
    let kernel = decideGroundedVerdict(ticket, false, false, gvProved)
    check kernel.tier == gctLeanKernel
    check renderGroundedVerdict(kernel) == "PROVED"

suite "source-grounded width-law replay sensitivity":
  test "ticket case: pinned agrees, fixed disagrees (no DISPROVED), mutated agrees":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_grounded_ticket_state")
    let rel = "libp2p/protocols/kademlia/protobuf.nim"
    let pinnedRoot = writeSubject("ax_grounded_ticket_pinned", rel,
      TicketTruncatingSource, true)
    let fixedRoot = writeSubject("ax_grounded_ticket_fixed", rel,
      TicketFixedSource, true)
    let mutatedRoot = writeSubject("ax_grounded_ticket_mutated", rel,
      TicketMutatedSource, true)
    let grounding = adoptedOverlayGrounding()
    let rep = runGroundedWidthLawSensitivity(
      pinnedRoot, rel, fixedRoot, rel, "toBytes", "tWaitFor",
      grounding, grounding, mutatedRoot = mutatedRoot, mutatedSourcePath = rel)
    check rep.sensitive
    check rep.pinned.record.verdict == rvAgree
    check rep.pinned.report.verdict == gvDisproved
    check rep.pinned.report.tier == gctModelLevelReplay
    check rep.pinned.report.proofValidity == "UNKNOWN [not-lean-kernel]"
    check rep.fixed.record.verdict == rvDisagree
    check rep.fixed.report.verdict == gvUnknown
    check rep.mutated.record.verdict == rvAgree

  test "second independent subject: uint16 port encoding replays and is sensitive":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_grounded_port_state")
    let rel = "port_mod.nim"
    let pinnedRoot = writeSubject("ax_grounded_port_pinned", rel,
      PortTruncatingSource, false)
    let fixedRoot = writeSubject("ax_grounded_port_fixed", rel,
      PortFixedSource, false)
    let grounding = adoptedOverlayGrounding()
    let rep = runGroundedWidthLawSensitivity(
      pinnedRoot, rel, fixedRoot, rel, "encodePort", "port",
      grounding, grounding)
    check rep.sensitive
    check rep.pinned.record.verdict == rvAgree
    check rep.pinned.report.verdict == gvDisproved
    check rep.fixed.record.verdict == rvDisagree
    check rep.fixed.report.verdict == gvUnknown

  test "negative control: identical fixed source is not sensitive":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_grounded_neg_state")
    let rel = "port_mod_neg.nim"
    let pinnedRoot = writeSubject("ax_grounded_port_neg", rel,
      PortTruncatingSource, false)
    let grounding = adoptedOverlayGrounding()
    let rep = runGroundedWidthLawSensitivity(
      pinnedRoot, rel, pinnedRoot, rel, "encodePort", "port",
      grounding, grounding)
    check not rep.sensitive
    check rep.pinned.record.verdict == rvAgree
    check rep.fixed.record.verdict == rvAgree
    check rep.fixed.report.verdict == gvDisproved

suite "nimble dependency resolution for source-grounded replay (#1783)":
  test "multi-line requires parse quoted segments and normalize URL forms":
    let nimbleText =
      "mode = ScriptMode.Verbose\n" &
      "requires \"nim >= 2.2.6\",\n" &
      "  \"nimcrypto >= 0.6.0\", \"bearssl >= 0.2.7\",\n" &
      "  \"https://github.com/vacp2p/nim-boringssl >= 0.0.17\", \"chronicles >= 0.12.3\",\n" &
      "  \"chronos >= 4.2.2\", \"metrics >= 0.2.2\", \"secp256k1\", \"stew >= 0.4.2\", \"results\",\n" &
      "  \"serialization >= 0.5.0\", \"json_serialization >= 0.4.4\", \"lsquic >= 0.11.3\",\n" &
      "  \"protobuf_serialization >= 0.6.2\",\n" &
      "  \"https://github.com/status-im/nim-websock >= 0.4.1\",\n" &
      "  \"https://github.com/logos-storage/nim-libplum >= 0.6.2\"\n" &
      "\n" &
      "import os\n"
    check nimbleRequiresNames(nimbleText) == @[
      "nimcrypto", "bearssl", "boringssl", "chronicles", "chronos",
      "metrics", "secp256k1", "stew", "results", "serialization",
      "json_serialization", "lsquic", "protobuf_serialization", "websock",
      "libplum"]
    check nimbleRequiresNames("requires \"malebolgia >= 1.3.0\"\n") ==
      @["malebolgia"]

  test "installed store wins over the download cache; full version dirName ranks":
    let root = getTempDir() / "ax_ce_store_priority"
    removeDir(root)
    let installed = root / "pkgs2"
    let cache = root / "pkgcache"
    createDir(installed / "foo-0.1.0-aaaa" / "foo")
    createDir(cache / "githubcom_vendornimfoo_090" / "foo")
    createDir(installed / "stew-0.12.9-aaaa" / "stew")
    createDir(installed / "stew-0.12.10-bbbb" / "stew")
    let preferred = resolveNimblePackageRootsFrom(@["foo"],
      @[installed, cache])
    check preferred.missing.len == 0
    check preferred.paths == @[installed / "foo-0.1.0-aaaa"]
    let reversed = resolveNimblePackageRootsFrom(@["foo"], @[cache, installed])
    check reversed.paths == @[cache / "githubcom_vendornimfoo_090"]
    let ranked = resolveNimblePackageRootsFrom(@["stew"], @[installed])
    check ranked.paths == @[installed / "stew-0.12.10-bbbb"]

  test "subject dependency roots close transitively over package nimble files":
    let fakeHome = getTempDir() / "ax_ce_transitive_home"
    let repo = getTempDir() / "ax_ce_transitive_repo"
    removeDir(fakeHome)
    removeDir(repo)
    createDir(fakeHome / ".nimble" / "pkgs2" / "dep_a-1.0.0-aaaa")
    createDir(fakeHome / ".nimble" / "pkgs2" / "dep_b-1.0.0-bbbb")
    writeFile(fakeHome / ".nimble" / "pkgs2" / "dep_a-1.0.0-aaaa" / "dep_a.nim",
      "proc depA*(): int = 1\n")
    writeFile(fakeHome / ".nimble" / "pkgs2" / "dep_a-1.0.0-aaaa" / "dep_a.nimble",
      "requires \"nim >= 2.0.0\"\nrequires \"dep_b >= 1.0.0\"\n")
    writeFile(fakeHome / ".nimble" / "pkgs2" / "dep_b-1.0.0-bbbb" / "dep_b.nim",
      "proc depB*(): int = 2\n")
    writeFile(fakeHome / ".nimble" / "pkgs2" / "dep_b-1.0.0-bbbb" / "dep_b.nimble",
      "requires \"nim >= 2.0.0\"\n")
    createDir(repo)
    writeFile(repo / "subject.nimble", "requires \"dep_a >= 1.0.0\"\n")
    let savedHome = getEnv("HOME", "")
    putEnv("HOME", fakeHome)
    try:
      let roots = subjectRepoDepSearchPaths(repo, "")
      check roots == @[
        fakeHome / ".nimble" / "pkgs2" / "dep_a-1.0.0-aaaa",
        fakeHome / ".nimble" / "pkgs2" / "dep_b-1.0.0-bbbb"]
    finally:
      if savedHome.len > 0: putEnv("HOME", savedHome)
      else: delEnv("HOME")


