## IR Pipeline Runner — Orchestrates the 4-stage IR verification pipeline.
##
## Stage 1: Deserialize IR (axiom_ir.deserializeIRFuncDef)
## Stage 2: Generate SMT-LIB2 (ir_to_smt.irToSmtScript)
## Stage 3: Generate Lean 4 (ir_to_lean.irToLeanModule)
## Stage 4: Cross-validate + Z3 check-sat
##
## This module is called from loop_driver.nim when --legacy-uap is NOT set.
##
## W4 Optimizations:
##   W4-A: Cross-validation builds CrossValidationResult inline from
##         already-computed smtScript/leanSource instead of regenerating them.
##   W4-B: ValidatedIrEntry caches IRFuncDef deserialization (one-time cost)
##         to avoid double deserialization across selection + pipeline.
##   W4-C: Provenance set to vpZ3Bmc when Z3 returns unsat (property holds).
##   W4-D: Pipeline stays sequential — Z3 check-sat bottleneck already
##         parallelized via z3_pool subprocess isolation. IR generation
##         is pure CPU-bound on small inputs where spawn overhead dominates.
##         malebolgia spawn blocked by Nim 2.2 isolation check on seq/ref fields.

import core/trusted/layer_declaration
axiomLayer "infrastructure"
import core/[axiom_pragmas, lean_lsp_types, trusted/axiom_ir, trusted/symbol_table_types, trusted/specification_artifact, trusted/evidence_calculus, trusted/claim_authority, trusted/assurance_profile, trusted/semantic_profile, trusted/binding_inventory, trusted/ir_to_smt, trusted/semantic_fact_types, trusted/private/chc_build_result, trusted/private/chc_types, trusted/private/loop_transition_lowering, trusted/private/obligation_smt_lowering, proof/proof_budget, logic/smt_logic, trusted/ir_to_lean, trusted/contract_synthesis, orchestrator/orchestrator_request_types, sorter/sorter_core_index_base, results, deterministic_cas_key, utils/repo_root, crypto/hash_kernel, parsers/safe_parsers, trusted/candidate_evidence, trusted/verification_model_types, trusted/solver_invocation]
import verification/[obligation/canonical_obligation_generator, obligation/obligation_ir, obligation/obligation_types, obligation/canonical_verification, obligation/kernel_acceptance_authority, cross_validation, solver/provers, ax_classify, admissibility, obligation/candidate_eligibility, solver_adapter]
import infrastructure/[logging_facade, external_ir_materializer, evidence_artifact_io]
import core/trusted/private/ir_loop_to_horn
import core/trusted/evidence_capture
import core/trusted/ir_inline_pass
import core/trusted/backend_capability
import core/telemetry/complexity
import verification/evidence_validator
import verification/obligation/semantic_environment
import verification/obligation/canonical_outcome
import verification/obligation/verification_result_interpreter
import verification/ax_tautology
import verification/ax_implication
import verification/counterexample_validator
import core/trusted/verification_result_types as vrt except SolverStatus
import core/types/solver_types as coreSolverTypes
import std/[strutils, json, tables, sets, math, options, algorithm, sequtils, os]
import sieve/trivial_lean_router
import engine/proof_certificate  ## AGENT-C: ProofCertificate ADT

type
  ## Backend that actually executed, per C13.
  VerificationBackend* = enum
    vbCanonicalChc  ## VerificationModel-derived canonical CHC pipeline
    vbLegacy        ## Pre-VerificationModel CHC encoding (buildChcTransitionSystem)

  ## Backend policy — controls whether canonical CHC failure may fall back
  ## to the legacy encoder. bpRequire (default) is fail-closed: canonical
  ## failure/decline → Inconclusive/NotEncodable, no silent legacy.
  ## bpAllowFallback permits the legacy encoder only after explicit opt-in.
  BackendPolicy* = enum
    bpRequire       ## Fail-closed: no implicit legacy fallback (default)
    bpAllowFallback ## Permit legacy encoder after canonical failure

  VerificationProvenance* = enum
    vpNone                ## 미검증
    vpZ3Bmc               ## Z3 BMC (check-sat unsat)
    vpTypeLevelEncoding   ## Lean 커널 type-level encoding (trivial_lean_router)
    vpDual                ## Z3 + Lean 모두 통과
    vpBmcSkipped          ## BMC skipped — float/string types not representable in QF_BV
    vpInductiveLoop       ## Spacer/CHC inductive invariant — loop verified via CHC

  ## Obligation generation verdict — attached to every IrPipelineResult so
  ## downstream stages (loop_driver stage2Budget) can distinguish obligation
  ## absence reasons without re-running the generator.
  ## DEBT#422: Legacy skipReason 'no_obligation' / 'bmc_skipped' mapping inconsistency between ir_pipeline_runner and loop_driver.
  ObligationVerdictInfo* = object
    kind*: ObligationGenerationResultKind  ## ogrGenerated / ogrNoApplicableObligation / ogrUnsupported / ogrIllFormed
    reason*: string  ## human-readable reason for non-generated variants
    obligationCount*: int  ## number of obligations generated; preserved (never zeroed)
                           ## on post-generation early-return paths (DEBT#423: TheaterGuard
                           ## must not bypass the obligation-attempted count).

  ## DEBT#423: the obligation-attempted count is fixed at generation and stamped
  ## by the single public pipeline exit; early-return paths cannot bypass it.
  IrPipelineResult* = object
    funcName*: string
    proofSourceSha256*: string
    carrierName*: Option[string] = none(string)
      ## Claim/carrier identity (`funcDef.name`) when it differs from the
      ## wave-facing `funcName` (`entry.name`): wave-faced synthesized
      ## carriers attribute results to the examined symbol while the claim
      ## identity stays the carrier name. none = the entry rides one identity.
    modulePath*: string  ## Repo-relative module path (from ve.entry.sourcePath)
    irDigest*: string
    smtScript*: string
    leanSource*: string
    crossValidation*: CrossValidationResult
    z3Sat*: bool
    success*: bool
    skipped*: bool
    verification*: vrt.VerificationResult  ## Unified verification result
    provenance*: VerificationProvenance  ## Backward-compat provenance (legacy)
    ## C13 Backend Activation / Provenance: which semantic pipeline actually
    ## ran, and whether an implicit fallback was forced (must be observable).
    backend*: VerificationBackend
    actualBackend*: VerificationBackend
    fallbackOccurred*: bool
    fallbackReason*: string
    requestedBackend*: VerificationBackend
    selectedBackend*: VerificationBackend
    complexity*: float  ## Cyclomatic complexity for VKD metric
    verifiedClaim*: Option[VerifiedClaim]  ## Phase-4a: Evidence->Claim (deriveClaim), projection-only downstream
    obligationVerdict*: ObligationVerdictInfo  ## P3: obligation generation result
    ## S2: canonical evidence — populated only when the canonical Lean
    ## verification path produced a genuine KAA.  None on all other paths.
    evidence*: Option[CanonicalLeanEvidence] = none(CanonicalLeanEvidence)
    obligationExecution*: ObligationExecutionRecord
    ## S4-S5 PROPOSITION_DISPROVED payload — populated ONLY when the P4 promotion
    ## (cvConfirmed) survived replay agreement: exact input bindings, the
    ## violated property, and the replay record folds. Empty on every other
    ## path; projected into ProofCertificate.counterExample (slot pre-exists).
    counterExample*: seq[string] = @[]
    controlCarrier*: bool = false
      ## Differential CONTROL carrier marker (crControl).
      ## Set on the result stamped from an entry carrying
      ## `ValidatedIrEntry.carrierRole == crControl`: the control is a
      ## solver-level injection guard (adopted_model_observation_contract §2.6
      ## criterion 6, §4 row 3), never a claim obligation. The observation is
      ## recorded as differential evidence by the engine; it never enters the
      ## claim/conjunction evidence path.

  ## W4-B: Cached deserialization — avoids double deserializeIRFuncDef.
  ## Value type (not ref) for safe move semantics across call boundaries.
  ValidatedIrEntry* = object
    entry*: RuntimeAxiomEntry    ## Original registry entry
    funcDef*: IRFuncDef          ## Cached deserialization (one-time cost at selection)
    parseBound*: SubjectParseBoundComponents = SubjectParseBoundComponents()
      ## §2.1a parse-bound components (pnodeV2 + extraction agreement), measured
      ## on the MAIN thread at the selection boundary and threaded into the
      ## gcsafe IR-worker chain as this value — the worker chain never parses
      ## subject source (see SubjectParseBoundComponents). All-empty = unmeasured
      ## → the canonical binding fails closed.
    sourceBindingInventory*: Option[BindingInventory] = none(BindingInventory)
      ## Phase 1A: the independently observed source-side binding inventory of
      ## this entry's funcDef definition, measured on the MAIN thread at the
      ## selection boundary (same trusted observer the external materializer
      ## uses) and threaded into the gcsafe worker chain as a value. none =
      ## unmeasured → `measuredKernelCompletenessEvidence` fails
      ## `bindingUniverseComplete` closed.
    completenessCapture*: CompletenessCaptureIdentity = CompletenessCaptureIdentity()
      ## Phase 1A: the measured strict-binding identity inputs at capture time
      ## (canonical sourceIdentity composite + module sha256), measured on the
      ## MAIN thread with the subject root the pipeline threads to the reader.
      ## Empty sourceIdentity = unmeasurable → the strict dual-write is
      ## refused and only the legacy artifact is written.
    observedCompleteness*: Option[CompletenessEvidence] = none(CompletenessEvidence)
      ## Current-generation completeness measured on the main thread from the
      ## same captured source observation as `sourceBindingInventory`.
    carrierRole*: CarrierRole = crClaim
      ## Differential role carried from the census record that produced this
      ## entry (`crControl` = observational injection guard, never a claim).

  SelectionReport* = object
    ## Integrity report for topology-to-registry mapping.
    selected*: seq[ValidatedIrEntry]  ## Successfully mapped entries (topology order preserved)
    skippedNodes*: seq[string]         ## Topology nodes with no @axiom IR registry entry
    skippedCount*: int                 ## len(skippedNodes) — for quick anomaly detection

# DEBT#423 / ADR-0014 §4: obligation verdict constructors for every pipeline
# exit that happens AFTER obligations were generated. The generated count
# must be preserved on early-return paths — the TheaterGuard must not
# short-circuit obligation counting.

func generatedObligationVerdict*(count: int): ObligationVerdictInfo {.raises: [].} =
  ## Verdict for post-generation exits (CHC loops, BMC-skip, tautology, admission,
  ## legacy encoder, type-level fast-path): kind stays ogrGenerated and the count
  ## is preserved instead of defaulting to 0.
  ObligationVerdictInfo(kind: ogrGenerated, reason: "", obligationCount: count)

func theaterDetectedVerdict*(count: int): ObligationVerdictInfo {.raises: [].} =
  ## TheaterGuard verdict (ADR-0014 §4): a theater-classified target is recorded
  ## with the distinguishable reason "theater_detected" AND the generated
  ## obligation count is preserved (the guard fails closed, it does not bypass
  ## obligation accounting).
  ObligationVerdictInfo(kind: ogrIllFormed, reason: "theater_detected", obligationCount: count)

func selectBackend*(policy: BackendPolicy; canonicalSucceeded: bool): tuple[
  backend: VerificationBackend,
  fallbackOccurred: bool,
  fallbackReason: string
] {.raises: [].} =
  ## Pure backend-selection decision. Given the policy and whether the
  ## canonical CHC path succeeded, returns which backend was selected,
  ## whether a fallback occurred, and a human-readable reason.
  ## bpRequire (default) never silently routes to legacy — canonical
  ## failure stays on vbCanonicalChc with fallbackOccurred=false.
  if canonicalSucceeded:
    (vbCanonicalChc, false, "")
  elif policy == bpAllowFallback:
    (vbLegacy, true, "Canonical CHC did not prove loop; legacy encoder activated under bpAllowFallback")
  else:
    (vbCanonicalChc, false, "")

func admissionDecision*(obligation: VerificationModel; policy: BackendPolicy): tuple[
  permitted: bool, backend: VerificationBackend, reason: string
] {.axiomDecision(
  id = "DECISION-0619",
  reason = "Admission gate: permits backend selection only when the obligation is encodable for a runnable backend; bkChc is the sole executable backend, bkBmc is capability-registered but has no executor",
  adr = "docs/spec/verification_result_types.md",
  introduced = "v37").} =
  if canEncode(obligation, bkChc) and isRunnable(bkChc):
    (true, vbCanonicalChc, "primary CHC encodable and runnable")
  elif policy == bpAllowFallback and canEncode(obligation, bkChc):
    (true, vbLegacy, "legacy CHC transition-system encoder under bpAllowFallback")
  else:
    (false, vbCanonicalChc, "not-admitted: bkChc only executable backend; obligation not encodable or not-runnable")

func classifyZ3Output*(raw: string; elapsedMs: int; timeoutMs: int): solver_adapter.SolverStatus {.raises: [].} =
  ## Decisions come only through the trusted discriminator (DECISION-0824/0825):
  ## `solverResponse(raw)` holds only when the stream carries no `(error ...)`
  ## response and its first exact verdict token is sat/unsat/unknown. The
  ## persistent pool exposes no per-query exit code, so the stdout predicate is
  ## the whole gate here (see solver_invocation.nim, `solverResponse` stream-only
  ## overload). An error-bearing stream that also prints a bare verdict lands
  ## on `sosUnknown`, never on `sosSat`/`sosUnsat`. Clean streams are
  ## byte-identical.
  case solverResponse(raw)
  of srUnsat: return sosUnsat
  of srSat: return sosSat
  of srUnknown: return sosUnknown
  of srNoDecision: discard
  for line in raw.splitLines():
    let trimmed = line.strip()
    if trimmed.len == 0 or trimmed.startsWith("("):
      continue
    let lower = trimmed.toLowerAscii()
    if lower.contains("timeout"):
      return sosTimeout
    if lower.contains("resource"):
      return sosResourceLimit
  result = sosUnknown
  if elapsedMs >= timeoutMs:
    result = sosTimeout

func extractCertificate(raw: string): string {.raises: [].} =
  var depth = 0
  var statusEnd = -1
  var exprStart = -1
  var i = 0
  while i < raw.len:
    let c = raw[i]
    if c == '(':
      if depth == 0:
        if exprStart < 0:
          exprStart = i
      inc depth
    elif c == ')':
      if depth > 0:
        dec depth
        if depth == 0 and exprStart >= 0:
          if statusEnd >= 0:
            let expr = raw[exprStart .. i]
            # `(error ...)` — Z3's reply to `(get-model)` after `unsat` — is
            # never an inductive-property certificate (S4 capture keeps the
            # UNSAT path byte-identical).
            if not expr.startsWith("(error"):
              return expr
          exprStart = -1
    elif depth == 0:
      if statusEnd < 0 and (c == 'u' or c == 's'):
        var j = i
        while j < raw.len and raw[j] notin {' ', '\n', '\r', '\t'}:
          inc j
        let tok = raw[i ..< j]
        if tok.toLowerAscii() in ["unsat", "sat"]:
          statusEnd = j
          exprStart = -1
    inc i
  ""

proc runZ3DecisionScript(smtScript: string; phase: SmtPhase;
    canonicalEnvelopeDigest: var string; transportPayloadDigest: var string;
    captureSatModel: bool): SolverOutcome {.gcsafe, raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if smtScript.len == 0:
    return SolverOutcome(status: sosUnknown)
  # `(query ...)` scripts are CHC queries. Ask the solver to print the
  # inductive-invariant certificate so the CHC branch can independently check
  # it (#985). Without the option the stream carries no invariant to validate,
  # and a raw `unsat` must never be promoted to a proof on its own.
  var queryScript = smtScript
  if queryScript.contains("(query ") and
     not queryScript.contains(":fp.print_certificate"):
    queryScript = "(set-option :fp.print_certificate true)\n" & queryScript
  try:
    let budget = getBudgetFor(phase)
    let res = z3ExecViaPool(queryScript, timeoutMs = budget.timeoutMs,
      canonicalEnvelopeDigest = canonicalEnvelopeDigest, transportPayloadDigest = transportPayloadDigest)
    if res.isOk:
      let output = res.get()
      let status = classifyZ3Output(output, 0, budget.timeoutMs)
      result.status = status
      if status == sosUnsat:
        let cert = extractCertificate(output)
        if cert.len > 0:
          result.certificate.predicateInvariants[canonicalStateRelationKey] = cert
      var evidenceOutput = output
      if status == sosSat and captureSatModel and not queryScript.contains("(get-model)"):
        var modelCanonicalDigest, modelTransportDigest: string
        let modelRes = z3ExecViaPool(queryScript & '\n' & "(get-model)",
          timeoutMs = budget.timeoutMs,
          canonicalEnvelopeDigest = modelCanonicalDigest,
          transportPayloadDigest = modelTransportDigest)
        if modelRes.isOk and
            classifyZ3Output(modelRes.get(), 0, budget.timeoutMs) == sosSat:
          evidenceOutput = modelRes.get()
        else:
          evidenceOutput = ""
      if status == sosSat:
        result.modelBindings = parseSatModelBindings(evidenceOutput)
      result.certificate.solverMetadata = evidenceOutput
      result.diagnostics = if evidenceOutput.len > 0: evidenceOutput else: output
    else:
      result.status = sosProcessError
      result.diagnostics = res.error()
  except CatchableError:
    result.status = sosProcessError

proc runZ3CheckViaIR*(funcDef: IRFuncDef, phase: SmtPhase = spBmc;
    canonicalEnvelopeDigest: var string; transportPayloadDigest: var string): SolverOutcome {.gcsafe, raises: []} =
  runZ3DecisionScript(irToSmtScript(funcDef), phase, canonicalEnvelopeDigest,
    transportPayloadDigest, false)

proc runZ3CheckViaIR*(smtScript: string, phase: SmtPhase = spBmc;
    canonicalEnvelopeDigest: var string; transportPayloadDigest: var string;
    captureSatModel: bool = false): SolverOutcome {.gcsafe, raises: []} =
  runZ3DecisionScript(smtScript, phase, canonicalEnvelopeDigest,
    transportPayloadDigest, captureSatModel)

proc evidenceVerdict*(model: VerificationModel; ce: CandidateEvidence; z3Path: string; timeoutMs: int): VerificationResult {.raises: [].} =
  let validator = newEvidenceValidator(z3Path, timeoutMs)
  let validated = validator.validate(model, ce)
  let overall = validated.overall
  # P4 I3 binding: a SAT counterexample is only a DISPROVED verdict once the
  # candidate witness is semantically re-validated against the model. A raw
  # candidate without an explicit solver model (or without a model string) is
  # left as rkCandidateCounterexample (Inconclusive) — never promoted without
  # a genuine witness. This is the anti-theater admission for DISPROVED.
  if overall.status == vsInconclusive and overall.reason == rkCandidateCounterexample and ce.model.len > 0:
    let cx = newCounterexampleValidator(z3Path, timeoutMs)
    let cv = validateCounterexample(cx, model, ce, z3Path, timeoutMs)
    var promoted = finalizeVerdict(overall, cv)
    # S4: exact solver model carriage — the promoted disproof must carry the
    # raw solver output (incl. the `(get-model)` reply) so the downstream
    # replay adapter can recover the concrete assignment. Metadata only.
    promoted.model = ce.model
    return promoted
  overall

proc chcCertificateVerdict(loopModel: VerificationModel; outcome: SolverOutcome;
    z3Path: string; timeoutMs: int): VerificationResult {.raises: [].} =
  ## CHC `unsat` is solver-safe only (#985). It becomes an obligation-level
  ## proof ONLY when the solver printed a state-relation certificate that the
  ## narrow certificate parser understands AND the three plain-SMT obligations
  ## (initiation, consecution, safety) are independently discharged over the
  ## lowered model by EvidenceValidator.
  ##
  ## An absent or rejected certificate fails closed to Inconclusive: a raw CHC
  ## `unsat` is never a proof by itself. The resulting verdict stays soft
  ## truth (`smCHC`/`pkSpacer`/`psUnbounded`), so it can never reach kernel
  ## acceptance, certGreen, or the canonical VKD numerator.
  let stateNames = loopModel.semantic.states.mapIt(it.name)
  let cert = parseChcCertificate(outcome.certificate.solverMetadata, stateNames)
  if cert.kind != cckInvariant:
    return makeInconclusive(rkEvidenceRejected)
  var ce = CandidateEvidence(source: cesSolver)
  ce.invariants[canonicalStateRelationKey] = cert.invariant
  evidenceVerdict(loopModel, ce, z3Path, timeoutMs)

proc chcUnfaithfulSkip(entry: RuntimeAxiomEntry; funcDef: IRFuncDef;
    fnComplexity: float; generatedCount: int): IrPipelineResult {.raises: [].} =
  ## #985 admission gate: `lowerLoopToTransition` projects ONLY
  ## `loopVars[0] := loopStep` and never reads `loopBody`. A `while` loop
  ## (`loopStep == nil`, so every transition is a frame no-op) or a counted
  ## loop with a body-assigned accumulator would make the three proof
  ## obligations validate a transition system the program does not have.
  ## Skip honestly (non-failure): no solver verdict is promoted.
  logInfo("ir_pipeline_runner",
    "[loop-chc-vm] " & entry.name &
    " - CHC/Spacer skip: loop shape not faithfully lowerable (lkFor + single loop var required)")
  IrPipelineResult(
    funcName: entry.name,
    modulePath: entry.sourcePath,
    irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
    verification: vrt.makeNotEncodable(),
    provenance: vpBmcSkipped,
    success: true,
    skipped: true,
    crossValidation: CrossValidationResult(consistent: false),
    complexity: fnComplexity,
    backend: vbCanonicalChc,
    actualBackend: vbCanonicalChc,
    fallbackOccurred: false,
    fallbackReason: "",
    requestedBackend: vbCanonicalChc,
    selectedBackend: vbCanonicalChc,
    obligationVerdict: generatedObligationVerdict(generatedCount))

func classifySmtLogic*(f: IRFuncDef): SmtLogic {.axiomDecision(
     id = "DECISION-0020",
     reason = "Select SMT logic (QF_BV/QF_AUFBV) based on function's IR type profile — no side effects, pure type-level dispatch",
     adr = "docs/spec/ir_pipeline_integration.md",
     introduced = "v32"), raises: [].} =
  if hasListType(f.retType):
    return slQfAufbv
  for p in f.params:
    if hasListType(p.ty):
      return slQfAufbv
  if bodyContainsListType(f.body):
    return slQfAufbv
  slQfBv

func findLoopExpr(e: IRExpr): IRExpr {.raises: [].} =
  ## Return the first irLoop node in the expression tree, or nil.
  if e == nil: return nil
  if e.kind == irLoop: return e
  case e.kind
  of irLet:
    let v = findLoopExpr(e.letVal)
    if v != nil: return v
    return findLoopExpr(e.letBody)
  of irIf:
    let c = findLoopExpr(e.ifCond)
    if c != nil: return c
    let t = findLoopExpr(e.ifThen)
    if t != nil: return t
    return findLoopExpr(e.ifElse)
  of irBinOp:
    let l = findLoopExpr(e.binLhs)
    if l != nil: return l
    return findLoopExpr(e.binRhs)
  of irUnaryOp:
    return findLoopExpr(e.unaryArg)
  of irCall:
    for a in e.callArgs:
      let r = findLoopExpr(a)
      if r != nil: return r
  of irRecCall:
    for a in e.recArgs:
      let r = findLoopExpr(a)
      if r != nil: return r
  of irCase:
    let s = findLoopExpr(e.caseScrutinee)
    if s != nil: return s
    for b in e.caseBranches:
      let r = findLoopExpr(b.body)
      if r != nil: return r
    return findLoopExpr(e.caseDefault)
  of irCast:
    return findLoopExpr(e.castExpr)
  of irLit, irFloatLit, irVar, irStringLit, irLoop:
    return nil

func contractFromFuncDef*(funcDef: IRFuncDef): ContractInfo {.raises: [].} =
  ## Pipeline-boundary extraction of the funcDef's semantic contract into the
  ## CHC layer's shallow ContractInfo. The CHC layer (ir_loop_to_horn) must NOT
  ## import IRFuncDef — this func is the decoupling seam.
  ContractInfo(
    preConditions: funcDef.preConditions,
    postConditions: funcDef.postConditions
  )

func lowerPostconditionModel*(funcDef: IRFuncDef; contract: ContractInfo): Option[VerificationModel] {.raises: [].} =
  ## C20 — the BMC route's VerificationModel for NON-loop postconditions.
  ## `lowerLoopToTransition` (loop_transition_lowering) is the loop precedent;
  ## this is its straight-line counterpart: one-state model whose entry binds
  ## every parameter to itself and `result` to the actual IR body, an identity
  ## transition (frame condition), and the contract's postconditions as the
  ## exit property. The discharge (evidenceVerdict → EvidenceValidator) then
  ## decides the verdict from the solver's raw output — Z3 UNSAT alone can
  ## never produce Proved (the evidence gate requires non-empty candidate
  ## evidence plus all three obligation families), and Z3 cannot mint a KAA,
  ## so the VDA's verified-verdict authority stays out of reach by
  ## construction (verification_decision_authority.nim:105-107).
  ##
  ## none = not modelable here (loop present — the CHC lane owns loops, or no
  ## postcondition property) → the caller keeps the fail-closed verdict.
  if funcDef.body == nil or findLoopExpr(funcDef.body) != nil:
    return none(VerificationModel)
  var property: IRExpr = nil
  for post in contract.postConditions:
    if post != nil:
      if property == nil:
        property = post
      else:
        property = IRExpr(kind: irBinOp, binOp: boAnd, binLhs: property,
                          binRhs: post, typ: irTypeBool())
  if property == nil:
    return none(VerificationModel)
  var sem = VMSemantic()
  for p in funcDef.params:
    let origin = if funcDef.symbolTable.hasSymbol(p.name):
      funcDef.symbolTable.getSymbol(p.name).origin
    else:
      SymbolOrigin(kind: sokImplicit)
    sem.initState(p.name, p.ty, origin)
    sem.initExprs.add(IRExpr(kind: irVar, varName: p.name, varType: p.ty, typ: p.ty))
  # The result state var IS the computed return value: its entry expression is
  # the actual body, so the discharge reasons about the real computation.
  let resultOrigin = if funcDef.symbolTable.hasSymbol("result"):
    funcDef.symbolTable.getSymbol("result").origin
  else:
    SymbolOrigin(kind: sokImplicit)
  sem.initState("result", funcDef.retType, resultOrigin)
  sem.initExprs.add(funcDef.body)
  # Identity entry→exit edge: every state var frames (C5.1 golden semantics),
  # the computation already happened in the init.
  sem.initTransition(NodeId(1), NodeId(2), nil, ParallelUpdate())
  sem.logicalDomain = ldBitVec
  sem.resultStateName = some("result")
  sem.property = some(property)
  some(VerificationModel(
    semantic: sem,
    metadata: VMMetadata(
      functionExit: NodeId(0),
      symbolMap: funcDef.symbolTable,
      sourceLocation: "",
      resultStateName: sem.resultStateName
    )
  ))

func derivePipelineClaim(funcDef: IRFuncDef; solverStatus: coreSolverTypes.SolverStatus): VerifiedClaim {.raises: [].} =
  ## Phase-4a: Evidence->Claim (first production deriveClaim caller).
  ## proofSignal is derived from the solver status; the claim is derived from the
  ## captured evidence. Downstream (writer) is projection-only — it never re-derives.
  let bundle = captureEvidence(funcDef, soCanonicalDerived, "v1")
  let signal = case solverStatus
    of coreSolverTypes.solverUnsat: psUnsat
    of coreSolverTypes.solverSat: psCounterexample
    else: psUnknown
  var ctx = ClaimContext(
    subjectId: funcDef.name, sourceIdentity: "",
    specification: bundle.specificationArtifact,
    semanticProfileId: SemanticProfileV1Hash,
    obligationGenerated: funcDef.postConditions.len > 0,
    supported: true,
    dependenciesSatisfied: true,
    proofSignal: signal,
    evidenceBundle: bundle,
    policyId: "apV1"
  )
  deriveClaim(ctx, apV1)

func deriveKernelClaim(funcDef: IRFuncDef): VerifiedClaim {.raises: [].} =
  ## Evidence->Claim for a genuine Lean kernel acceptance. The proof signal is
  ## psKernelAccepted (assurance.kernelChecking=true), NEVER psUnsat: no SMT
  ## solver produced this acceptance, and projecting it as solver evidence would
  ## overstate the assurance axes. The claim is re-derived through the single
  ## authority (deriveClaim); downstream is projection-only.
  let bundle = captureEvidence(funcDef, soCanonicalDerived, "v1")
  let ctx = ClaimContext(
    subjectId: funcDef.name, sourceIdentity: "",
    specification: bundle.specificationArtifact,
    semanticProfileId: SemanticProfileV1Hash,
    obligationGenerated: funcDef.postConditions.len > 0,
    supported: true,
    dependenciesSatisfied: true,
    proofSignal: psKernelAccepted,
    evidenceBundle: bundle,
    policyId: "apV1"
  )
  deriveClaim(ctx, apV1)

func identityFields(examined, carrier: string): string {.raises: [].} =
  ## One log identity per entry: the wave-facing examined symbol AND the
  ## claim/carrier identity together, so no reader must know the rename rule
  ## to correlate [classify]/[ir-cas] with the census. An empty carrier falls
  ## back to the examined name (the entry rides one identity).
  let c = if carrier.len > 0: carrier else: examined
  "examined=" & examined & " carrier=" & c

func captureMatchesEntry(ve: ValidatedIrEntry): bool {.raises: [].}

func resolvedCompletenessEvidence(ve: ValidatedIrEntry;
    funcDef: IRFuncDef): CompletenessEvidence {.raises: [].}

type
  PipelineStop = object
    stopped: bool
    result: IrPipelineResult

  IrPipelineLoweringState = object
    smtScript: string
    obligationExec: ObligationExecutionRecord
    goldenOblId: string
    goldenOblDerivationRule: string
    goldenOblLowered: bool

func wrapStop(res: IrPipelineResult): PipelineStop {.raises: [].} =
  PipelineStop(stopped: true, result: res)

func obligationPrecheckOutcome(entry: RuntimeAxiomEntry; funcDef: IRFuncDef;
    fnComplexity: float; ogr: ObligationGenerationResult): PipelineStop {.raises: [].} =
  case ogr.kind
  of ogrNoApplicableObligation:
    # Proven absence of obligations - distinct from "not encodable".
    # Reuse vsNoObligation (existing enum) with a new reason string
    # so downstream telemetry can distinguish "no obligation exists"
    # from "obligation exists but backend cannot encode it".
    return wrapStop(IrPipelineResult(
      funcName: entry.name, modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      verification: vrt.deriveVerdict(vsNoObligation, rkNoObligation, tkCompleted, smNone, pkNone, psUnbounded),
      provenance: vpNone,
      success: true, skipped: true,
      crossValidation: CrossValidationResult(consistent: false),
      complexity: fnComplexity,
      backend: vbCanonicalChc, actualBackend: vbCanonicalChc,
      fallbackOccurred: false, fallbackReason: "",
      requestedBackend: vbCanonicalChc, selectedBackend: vbCanonicalChc,
      obligationVerdict: ObligationVerdictInfo(
        kind: ogrNoApplicableObligation,
        reason: "semanticNoApplicable",
        obligationCount: 0)))
  of ogrUnsupported:
    return wrapStop(IrPipelineResult(
      funcName: entry.name, modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      verification: vrt.makeInconclusive(rkObligationUnsupported),
      provenance: vpNone,
      success: false, skipped: false,
      crossValidation: CrossValidationResult(consistent: false),
      complexity: fnComplexity,
      backend: vbCanonicalChc, actualBackend: vbCanonicalChc,
      fallbackOccurred: false, fallbackReason: "",
      requestedBackend: vbCanonicalChc, selectedBackend: vbCanonicalChc,
      obligationVerdict: ObligationVerdictInfo(
        kind: ogrUnsupported,
        reason: $ogr.unsupportedReason,
        obligationCount: 0)))
  of ogrIllFormed:
    return wrapStop(IrPipelineResult(
      funcName: entry.name, modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      verification: vrt.makeInconclusive(rkObligationIllFormed),
      provenance: vpNone,
      success: false, skipped: false,
      crossValidation: CrossValidationResult(consistent: false),
      complexity: fnComplexity,
      backend: vbCanonicalChc, actualBackend: vbCanonicalChc,
      fallbackOccurred: false, fallbackReason: "",
      requestedBackend: vbCanonicalChc, selectedBackend: vbCanonicalChc,
      obligationVerdict: ObligationVerdictInfo(
        kind: ogrIllFormed,
        reason: $ogr.illFormedReason,
        obligationCount: 0)))
  of ogrGenerated:
    PipelineStop(stopped: false)

proc runCanonicalGeneratedPath(ve: ValidatedIrEntry; funcDef: IRFuncDef;
    ogr: ObligationGenerationResult; fnComplexity: float;
    generatedCount: int; subjectRepoRoot: string): PipelineStop
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let entry = ve.entry
  let canonicalResult = executeCanonicalVerification(
    funcDef, entry.sourcePath, entry.name, entry.sourceContent,
    subjectRepoRoot = subjectRepoRoot,
    # sec. 2.1a completeness anchor: the materializer saves the CompletenessEvidence
    # artifact against the PRE-synthesis funcDef (ve.funcDef - value-copied, the
    # synthesizeContracts mutation at :439 touches only `funcDef`), while the
    # canonical path sees the post-synthesis one. Same deterministic two-anchor
    # evidence search the runner performs at :982-997 - never AST re-interpretation.
    preSynthesisIrDigest = computeDeterministicCasKey(serializeIRFuncDef(ve.funcDef)),
    parseBound = ve.parseBound
  )
  if canonicalResult.success:
    # Genuine Lean kernel acceptance. Dual evidence is claimed ONLY when
    # the Z3 leg actually ran in THIS execution on the SAME proposition
    # the Lean theorem states: `okContractPost`. `obligations[0]` is the
    # division-safety guard (kind ordinal order), so lowering it here
    # would bind the certificate to a different proposition - theater,
    # not dual verification. An absent/refused/non-unsat Z3 leg leaves
    # the honest Lean-only result untouched (fail-closed).
    var dualSmtScript = ""
    var dualZ3Sat = false
    var dualDetail = "no okContractPost obligation"
    if ogr.kind == ogrGenerated:
      let dualSmtLogic = classifySmtLogic(funcDef)
      let completeness = resolvedCompletenessEvidence(ve, funcDef)
      if not completeness.translationLossFree or
          not completeness.bindingUniverseComplete:
        dualDetail = "completeness evidence not measured for this subject"
      else:
        # DEBT#585: the dual SMT leg proves the SAME recorded obligation as
        # the Lean theorem - its assumptions asserted, its conclusion
        # negated - not a conjunction of unrelated postconditions. The
        # classic SMT emitter is run over a single-obligation view of the
        # funcDef so the query bytes and the selected proposition agree.
        # `includeOverflowDefines=false` is deliberate: the Lean theorem is
        # over Int and states no BV no-overflow goal. Conjoining one would
        # make the Z3 query a strictly stronger proposition than the KAA
        # proved (measured: the i+1 goal is SAT at i=2^63-1), so dual
        # evidence would be claimed for a proposition Lean never accepted.
        let selectionRes = selectRecordedObligation(funcDef, ogr.obligations.value)
        if selectionRes.isErr:
          dualDetail = "no single recorded obligation: " & selectionRes.error
        else:
          var dualFuncDef = funcDef
          dualFuncDef.postConditions = @[selectionRes.get().obligation.proposition]
          dualFuncDef.leanPostConditions = @[]
          let dualScript = irToSmtScript(dualFuncDef,
            includeOverflowDefines = false, logic = dualSmtLogic)
          if dualScript.len == 0:
            dualDetail = "classic SMT emitter refused the contract"
          else:
            var ceDigest, tpDigest: string
            let outcome = runZ3CheckViaIR(dualScript,
              phase = spBmc, canonicalEnvelopeDigest = ceDigest,
              transportPayloadDigest = tpDigest)
            if outcome.status == sosUnsat:
              dualSmtScript = dualScript
              dualZ3Sat = true
              dualDetail = "z3 unsat"
            else:
              dualDetail = "z3 " & $outcome.status
    if not dualZ3Sat:
      logWarn("ir_pipeline_runner", "[dual-declined] " & entry.name &
        " \u{2014} " & dualDetail & " (Lean KAA remains lean-only)")
    return wrapStop(IrPipelineResult(
      funcName: entry.name,
      modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      smtScript: dualSmtScript,
      leanSource: canonicalResult.leanSourceHash,
      crossValidation: CrossValidationResult(consistent: false),
      z3Sat: dualZ3Sat,
      verification: vrt.deriveVerdict(vsProved, rkNone, tkCompleted,
        (if dualZ3Sat: smBMC else: smNone),
        (if dualZ3Sat: pkDual else: pkLean), psBounded),
      provenance: (if dualZ3Sat: vpDual else: vpTypeLevelEncoding),
      success: true,
      skipped: false,
      complexity: fnComplexity,
      backend: vbCanonicalChc,
      actualBackend: vbCanonicalChc,
      fallbackOccurred: false,
      fallbackReason: "",
      requestedBackend: vbCanonicalChc,
      selectedBackend: vbCanonicalChc,
      obligationVerdict: ObligationVerdictInfo(
        kind: ogrGenerated,
        reason: "canonicalVerified",
        obligationCount: generatedCount),
      verifiedClaim: some(deriveKernelClaim(funcDef)),
      evidence: canonicalResult.canonicalEvidence))
  # sec. 0.9 (no silent discard): the canonical path DECLINED for this funcDef.
  # The declined result carries the exact refusal point (sealError - the
  # sec. 2.1a binding component that was unmeasurable - or the kernel-check
  # outcome). Dropping it here would leave the failure cause unattributable
  # while the pipeline silently falls through to BMC, so the decline and its
  # reason are surfaced before the fall-through (DEBT#465 attribution
  # addendum: the canonical-I6 pre-kernel decline was previously discarded
  # with no kernel-check dump or log record).
  var decline = "[canonical-declined] " & entry.name & " \u{2014} evidence=" &
    canonicalResult.evidence
  if canonicalResult.sealError.len > 0:
    decline.add(" sealError=" & canonicalResult.sealError)
  logWarn("ir_pipeline_runner", decline)
  PipelineStop(stopped: false)

proc maybeBmcSkip(ve: ValidatedIrEntry; funcDef: IRFuncDef;
    fnComplexity: float; generatedCount: int): PipelineStop
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let entry = ve.entry
  if ve.entry.bmcSkippable:
    logInfo("ir_pipeline_runner",
      "[runIrPipeline] BMC skip: " & entry.name &
      " \u{2014} retType=" & $funcDef.retType.kind &
      " (float/string not representable in QF_BV)")
    return wrapStop(IrPipelineResult(
      funcName: entry.name,
      modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      verification: vrt.makeInconclusive(vrt.rkNoProperty),
      provenance: vpBmcSkipped,
      success: true,
      skipped: true,
      crossValidation: CrossValidationResult(consistent: false),
      complexity: fnComplexity,
      backend: vbCanonicalChc,
      actualBackend: vbCanonicalChc,
      fallbackOccurred: false,
      fallbackReason: "",
      requestedBackend: vbCanonicalChc,
      selectedBackend: vbCanonicalChc,
      obligationVerdict: generatedObligationVerdict(generatedCount)))
  PipelineStop(stopped: false)

proc runCanonicalChcDeclined(entry: RuntimeAxiomEntry; funcDef: IRFuncDef;
    fnComplexity: float; generatedCount: int; policy: BackendPolicy;
    contract: ContractInfo; loopExpr: IRExpr; chcBuild: ChcBuildResult): PipelineStop
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  # Canonical CHC declined (not encodable/unsupported).
  logInfo("ir_pipeline_runner",
    "[loop-chc-vm] " & entry.name & " \u{2014} canonical CHC declined: " & chcBuildMessage(chcBuild))
  if policy == bpRequire:
    # Fail-closed: no implicit legacy fallback.
    logInfo("ir_pipeline_runner",
      "[loop-chc-vm] " & entry.name & " \u{2014} bpRequire: canonical CHC declined; refusing silent legacy fallback")
    let (selBackend, fbOccurred, fbReason) = selectBackend(policy, false)
    # Distinguish a genuinely vacuous function (nothing to prove -
    # cnaNoObligations) from one that HAS an obligation but the canonical
    # CHC encoder could not encode/discharge it. Both short-circuit under
    # bpRequire, but they carry different semantics (sec. 0.9 Anti-Theater:
    # "no obligations" must never be conflated with "cannot prove").
    let reason = if chcBuild.kind == cbNotApplicable and
                    chcBuild.notApplicableReason == cnaNoObligations:
      makeNoObligation()
    else:
      makeNotEncodable()
    return wrapStop(IrPipelineResult(
      funcName: entry.name,
      modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      verification: reason,
      provenance: vpBmcSkipped,
      success: true,
      skipped: true,
      crossValidation: CrossValidationResult(consistent: false),
      backend: vbCanonicalChc,
      actualBackend: vbCanonicalChc,
      fallbackOccurred: fbOccurred,
      fallbackReason: fbReason,
      requestedBackend: vbCanonicalChc,
      selectedBackend: selBackend,
      complexity: fnComplexity,
      obligationVerdict: generatedObligationVerdict(generatedCount)
     ))
  # bpAllowFallback: fall through to legacy encoder.
  # Admission gate: only route to legacy if the obligation is
  # admitted for a runnable backend (bkChc is the sole executable
  # backend; bkBmc has no executor wired - routing to it would
  # be theater per sec. 0.9).
  let loopModel2 = lowerLoopToTransition(loopExpr, funcDef.symbolTable, contract)
  let admission2 = if loopModel2.isSome:
    admissionDecision(loopModel2.get, policy)
  else:
    (false, vbCanonicalChc, "not-admitted: cannot lower loop to transition model")
  if not admission2.permitted:
    logInfo("ir_pipeline_runner",
      "[loop-chc-vm] " & entry.name & " \u{2014} admission declined: " & admission2.reason)
    return wrapStop(IrPipelineResult(
      funcName: entry.name,
      modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      verification: makeInconclusive(rkEvidenceRejected),
      provenance: vpNone,
      success: false,
      crossValidation: CrossValidationResult(consistent: false),
      backend: vbCanonicalChc,
      actualBackend: vbCanonicalChc,
      fallbackOccurred: false,
      fallbackReason: "",
      requestedBackend: vbCanonicalChc,
      selectedBackend: vbCanonicalChc,
      complexity: fnComplexity,
      obligationVerdict: generatedObligationVerdict(generatedCount)))
  logInfo("ir_pipeline_runner",
    "[loop-chc-vm] " & entry.name & " \u{2014} bpAllowFallback: routing to legacy CHC encoder")
proc runCanonicalChcVerification(entry: RuntimeAxiomEntry; funcDef: IRFuncDef;
    fnComplexity: float; generatedCount: int; policy: BackendPolicy;
    contract: ContractInfo; loopExpr: IRExpr; chcScript: string): PipelineStop
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var chcCanonicalDigest, chcTransportDigest: string
  let chcOutcome = runZ3CheckViaIR(chcScript, phase = spBmc,
    canonicalEnvelopeDigest = chcCanonicalDigest, transportPayloadDigest = chcTransportDigest)
  let chcCe = toCandidateEvidence(chcOutcome)
  let loopModel = lowerLoopToTransition(loopExpr, funcDef.symbolTable, contract)
  let chcResult =
    if loopModel.isNone:
      makeInconclusive(rkEvidenceRejected)
    elif chcOutcome.status == sosUnsat:
      # CHC `unsat` is solver-safe, not an independent proof (#985).
      chcCertificateVerdict(loopModel.get, chcOutcome, "z3",
        getBudgetFor(spBmc).timeoutMs)
    else:
      evidenceVerdict(loopModel.get, chcCe, "z3", getBudgetFor(spBmc).timeoutMs)
  if vrt.isUnboundedProved(chcResult):
    logInfo("ir_pipeline_runner",
      "[loop-chc-vm] " & entry.name & " \u{2014} inductive loop verified via CHC/Spacer (VerificationModel route), backend=" & $vbCanonicalChc)
    let (selBackend, fbOccurred, fbReason) = selectBackend(policy, true)
    var r = IrPipelineResult(
      funcName: entry.name,
      modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      smtScript: chcScript,
      leanSource: "",
      crossValidation: CrossValidationResult(consistent: false),
      z3Sat: true,
      verification: chcResult,
      provenance: vpInductiveLoop,
      success: true,
      requestedBackend: vbCanonicalChc,
      selectedBackend: selBackend,
      actualBackend: selBackend,
      fallbackOccurred: fbOccurred,
      fallbackReason: fbReason,
      complexity: fnComplexity,
      obligationVerdict: generatedObligationVerdict(generatedCount)
    )
    r.backend = vbCanonicalChc
    return wrapStop(r)
proc runCanonicalLoopAttempt(entry: RuntimeAxiomEntry; funcDef: IRFuncDef;
    fnComplexity: float; generatedCount: int; policy: BackendPolicy;
    contract: ContractInfo; loopExpr: IRExpr): PipelineStop
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let chcBuild = buildChcFromLoop(loopExpr, funcDef.symbolTable, contract)
  if chcBuild.kind == cbSuccess:
    let chcScript = chcBuild.program
    let chcStop = runCanonicalChcVerification(entry, funcDef, fnComplexity,
      generatedCount, policy, contract, loopExpr, chcScript)
    if chcStop.stopped:
      return chcStop
    # Canonical CHC did not prove the loop.
    logInfo("ir_pipeline_runner",
      "[loop-chc-vm] " & entry.name & " \u{2014} CHC/Spacer via VerificationModel did not prove loop (backend=" & $vbCanonicalChc & ")")
    let loopModel = lowerLoopToTransition(loopExpr, funcDef.symbolTable, contract)
    if policy == bpRequire:
      # Fail-closed: no implicit legacy fallback.
      logInfo("ir_pipeline_runner",
        "[loop-chc-vm] " & entry.name & " \u{2014} bpRequire: canonical CHC did not prove loop; refusing silent legacy fallback")
      let (selBackend, fbOccurred, fbReason) = selectBackend(policy, false)
      return wrapStop(IrPipelineResult(
        funcName: entry.name,
        modulePath: entry.sourcePath,
        irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
        verification: makeInconclusive(rkEvidenceRejected),
        provenance: vpNone,
        success: false,
        crossValidation: CrossValidationResult(consistent: false),
        backend: vbCanonicalChc,
        actualBackend: vbCanonicalChc,
        fallbackOccurred: fbOccurred,
        fallbackReason: fbReason,
        requestedBackend: vbCanonicalChc,
        selectedBackend: selBackend,
        complexity: fnComplexity,
        obligationVerdict: generatedObligationVerdict(generatedCount)
      ))
    # bpAllowFallback: fall through to legacy encoder.
    # Admission gate: only route to legacy if the obligation is
    # admitted for a runnable backend (bkChc is the sole executable
    # backend; bkBmc has no executor wired - routing to it would
    # be theater per sec. 0.9).
    let admission = admissionDecision(loopModel.get, policy)
    if not admission.permitted:
      logInfo("ir_pipeline_runner",
        "[loop-chc-vm] " & entry.name & " \u{2014} admission declined: " & admission.reason)
      return wrapStop(IrPipelineResult(
        funcName: entry.name,
        modulePath: entry.sourcePath,
        irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
        verification: makeInconclusive(rkEvidenceRejected),
        provenance: vpNone,
        success: false,
        crossValidation: CrossValidationResult(consistent: false),
        backend: vbCanonicalChc,
        actualBackend: vbCanonicalChc,
        fallbackOccurred: false,
        fallbackReason: "",
        requestedBackend: vbCanonicalChc,
        selectedBackend: vbCanonicalChc,
        complexity: fnComplexity,
        obligationVerdict: generatedObligationVerdict(generatedCount)))
    logInfo("ir_pipeline_runner",
      "[loop-chc-vm] " & entry.name & " \u{2014} bpAllowFallback: routing to legacy CHC encoder")
  else:
    return runCanonicalChcDeclined(entry, funcDef, fnComplexity, generatedCount, policy, contract, loopExpr, chcBuild)
  PipelineStop(stopped: false)

proc runLegacyLoopEncoder(entry: RuntimeAxiomEntry; funcDef: IRFuncDef;
    fnComplexity: float; generatedCount: int; policy: BackendPolicy;
    contract: ContractInfo; loopExpr: IRExpr): PipelineStop
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  # === Legacy encoder path (only reached under bpAllowFallback) ===
  let model = buildChcTransitionSystem(loopExpr, funcDef.symbolTable, useIntSort = true)
  case model.kind
  of cmBuilt:
    let property = buildChcProperty(funcDef, loopExpr, model, funcDef.symbolTable)
    case property.kind
    of cpBuilt:
      var lines: seq[string] = @[]
      lines.add(model.prelude)
      if property.postDeclarations.len > 0:
        lines.add(property.postDeclarations)
      lines.add(model.stateRel)
      lines.add("(declare-rel error ())")
      lines.add(model.initRule)
      lines.add(model.transRule)
      lines.add(property.propertyRule)
      lines.add(property.queryCmd)
      lines.add("(check-sat)")
      let fullScript = lines.join("\n")
      var chcCanonicalDigest, chcTransportDigest: string
      let chcOutcome = runZ3CheckViaIR(fullScript, phase = spBmc,
        canonicalEnvelopeDigest = chcCanonicalDigest, transportPayloadDigest = chcTransportDigest)
      let chcCe = toCandidateEvidence(chcOutcome)
      let legacyModel = lowerLoopToTransition(loopExpr, funcDef.symbolTable, contract)
      let chcResult =
        if legacyModel.isNone:
          makeInconclusive(rkEvidenceRejected)
        elif chcOutcome.status == sosUnsat:
          # Same rule as the canonical branch (#985).
          chcCertificateVerdict(legacyModel.get, chcOutcome, "z3",
            getBudgetFor(spBmc).timeoutMs)
        else:
          evidenceVerdict(legacyModel.get, chcCe, "z3", getBudgetFor(spBmc).timeoutMs)
      if vrt.isUnboundedProved(chcResult):
        logInfo("ir_pipeline_runner",
          "[loop-chc] " & entry.name & " \u{2014} inductive loop verified via CHC/Spacer (legacy backend)")
        let (selBackend, fbOccurred, fbReason) = selectBackend(policy, false)
        var r = IrPipelineResult(
          funcName: entry.name,
          modulePath: entry.sourcePath,
          irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
          smtScript: fullScript,
          leanSource: "",
          crossValidation: CrossValidationResult(consistent: false),
          z3Sat: true,
          verification: chcResult,
          provenance: vpInductiveLoop,
          success: true,
          requestedBackend: vbCanonicalChc,
          selectedBackend: selBackend,
          actualBackend: selBackend,
          fallbackOccurred: fbOccurred,
          fallbackReason: fbReason,
          complexity: fnComplexity,
          obligationVerdict: generatedObligationVerdict(generatedCount)
        )
        r.backend = vbLegacy
        return wrapStop(r)
      logInfo("ir_pipeline_runner",
        "[loop-chc] " & entry.name & " \u{2014} CHC/Spacer did not prove loop (or counterexample)")
    of cpNoProperty:
      logInfo("ir_pipeline_runner",
        "[loop-chc] " & entry.name & " \u{2014} no postcondition \u{2014} CHC property not built")
      let (selBackend, fbOccurred, fbReason) = selectBackend(policy, false)
      return wrapStop(IrPipelineResult(
        funcName: entry.name,
        modulePath: entry.sourcePath,
        irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
        verification: makeNoProperty(),
        provenance: vpNone,
        success: true,
        skipped: true,
        crossValidation: CrossValidationResult(consistent: false),
        backend: vbLegacy,
        actualBackend: vbLegacy,
        fallbackOccurred: fbOccurred,
        fallbackReason: fbReason,
        requestedBackend: vbCanonicalChc,
        selectedBackend: selBackend,
        complexity: fnComplexity,
        obligationVerdict: generatedObligationVerdict(generatedCount)
      ))
  of cmNotEncodable:
    logInfo("ir_pipeline_runner",
      "[loop-chc] " & entry.name & " \u{2014} loop not CHC-encodable (" & model.notEncodableReason & ")")
  PipelineStop(stopped: false)

proc runTautologyAndImplicationChecks(entry: RuntimeAxiomEntry;
    funcDef: IRFuncDef; fnComplexity: float; generatedCount: int): PipelineStop
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if funcDef.preConditions.len > 0:
    let tautResult = checkInvariantVacuity(funcDef.preConditions)
    if tautResult == tcTautology:
      logWarn("ir_pipeline_runner", "[tautology] " & entry.name & ": invariant is tautological \u{2014} REJECT")
      return wrapStop(IrPipelineResult(
        funcName: entry.name,
        modulePath: entry.sourcePath,
        irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
        verification: vrt.makeInconclusive(vrt.rkNoProperty),
        provenance: vpBmcSkipped,
        success: false,
        crossValidation: CrossValidationResult(consistent: false),  # no cross-validation ran
        complexity: fnComplexity,
        backend: vbCanonicalChc,
        actualBackend: vbCanonicalChc,
        fallbackOccurred: false,
        fallbackReason: "",
        requestedBackend: vbCanonicalChc,
        selectedBackend: vbCanonicalChc,
        obligationVerdict: generatedObligationVerdict(generatedCount)))

  # -- T5: Implication Check -----------------------------------------------------
  if funcDef.preConditions.len > 0 and funcDef.postConditions.len > 0:
    let implResult = checkAllImplications(funcDef.preConditions, funcDef.postConditions)
    if implResult == irNotImplied:
      logWarn("ir_pipeline_runner", "[implication] " & entry.name & ": invariant does not imply postcondition")
  PipelineStop(stopped: false)

proc runTypeLevelFastPath(entry: RuntimeAxiomEntry; funcDef: IRFuncDef;
    fnComplexity: float; generatedCount: int; lspClient: LeanLspClient): PipelineStop
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if lspClient != nil:
    {.push warning[BareExcept]: off.}
    try:
      let routerVerdict = routeToTypeLevel(funcDef, lspClient)
      if routerVerdict.compiled:
        logInfo("ir_pipeline_runner",
          "[type-level] " & entry.name & " \u{2014} type-level encoding compiled; awaiting VerificationModel for evidence validation")
        return wrapStop(IrPipelineResult(
          funcName: entry.name,
          modulePath: entry.sourcePath,
          irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
          leanSource: routerVerdict.leanSource,
          crossValidation: CrossValidationResult(consistent: false),  # no SMT\u{2192}structural cross-validation
          z3Sat: false,
          verification: makeInconclusive(rkEvidenceRejected),
          provenance: vpTypeLevelEncoding,
          success: true,
          complexity: fnComplexity,
          backend: vbCanonicalChc,
          actualBackend: vbCanonicalChc,
          fallbackOccurred: false,
          fallbackReason: "",
          requestedBackend: vbCanonicalChc,
          selectedBackend: vbCanonicalChc,
          obligationVerdict: generatedObligationVerdict(generatedCount)))
    except CatchableError as e:
      logWarn("ir_pipeline_runner",
        "LSP route failed (" & e.msg & ") \u{2014} falling back to standard pipeline")
    {.pop.}
  else:
    if classifyTypeLevel(funcDef):
      logInfo("ir_pipeline_runner",
        "type-level candidate '" & entry.name & "' but no LSP \u{2014} routed to standard SMT pipeline")
    # Fall through to Stage 2-4 (standard SMT+Lean+Z3 pipeline)
  PipelineStop(stopped: false)

func prepareSmtScript(ve: ValidatedIrEntry; funcDef: IRFuncDef;
    ogr: ObligationGenerationResult): IrPipelineLoweringState {.raises: [].} =
  let smtLogic = classifySmtLogic(funcDef)
  # W4 overflow semantics are governed by the Semantic Profile (V1), not a hardcoded bool:
  # same build -> same IR -> same SMT output across every path (pipeline, cross-validation, tests).
  # The V1 VERIFIED profile (spOverflowObligationDischarged) and the nominal bounded
  # profile (spOverflowBounded) both emit the no-overflow goal defines: the 2026-10-07
  # declaration weakening (DEBT#494) is a declaration move only - SMT emission is
  # byte-identical to the pre-weakening pipeline.
  let includeOverflowDefines = GlobalSemanticProfileV1.overflowMode in
    {spOverflowBounded, spOverflowObligationDischarged}
  var smtScript = irToSmtScript(funcDef, includeOverflowDefines = includeOverflowDefines, logic = smtLogic)
  # -- P3 Typed Obligation Lowering (primary path for ogrGenerated) --
  # When obligations were generated with typed propositions,
  # lower the first obligation's proposition through the typed
  # ProofIR -> SMT path. This produces a semantically grounded
  # SMT script from the obligation's typed IRExpr, rather than
  # relying solely on the classic adapter's string-based output.
  # The classic adapter output is kept as the fallback so that
  # the TheaterGuard below correctly fires when typed lowering
  # is unsupported (empty result -> fail-closed).
  # -- P3 Obligation Execution Ledger (v10) ------------------
  # Capture all generated obligation ids and classify them:
  # exactly ONE golden obligation (the one actually lowered/executed)
  # goes into plans; all other generated ids are recorded as dropped
  # with reason osrDroppedOutsideScope.
  var obligationExec: ObligationExecutionRecord
  var goldenOblId: string
  var goldenOblDerivationRule: string
  var goldenOblLowered: bool
  if ogr.kind == ogrGenerated:
    obligationExec.generatedObligationIds = ogr.obligations.value.mapIt(it.id)
    var firstObl = ogr.obligations.value[0]
    # -- S6: synthesized-claim golden-obligation selection -------------------
    # For a synthesized claim carrier (the overlay beta-composite AND the
    # single-origin carrier - base32 rem / base36 buffer pattern) the
    # contract-post obligation IS the claim (the relational roundtrip or
    # buffer-binding theorem); the div guards are literal tautologies
    # (`179 != 0` / `277 != 0`) whose SMT check can never observe a mutation
    # of the sizing bodies. When the kernel lane could not seal (a
    # kernel-REJECTED subject - the PROPOSITION_DISPROVED direction), the BMC lane must
    # check the CLAIM, so the golden obligation is the okContractPost entry
    # and the overlay domain preconditions are asserted as semantic facts
    # (in-domain counterexamples only - an out-of-domain SAT model would be
    # a wrap artifact, not a bug). Kernel-sealed carriers return upstream
    # before this lane, so the selection change is observable only for
    # kernel-rejected synthesized claims. Single-symbol entries keep the
    # existing selection (zero-diff).
    var domainFacts: seq[SemanticFact] = @[]
    if ve.parseBound.synthesizedComposite:
      for obl in ogr.obligations.value:
        if obl.kind == okContractPost and obl.proposition != nil:
          firstObl = obl
          break
      for pre in funcDef.preConditions:
        if pre == nil:
          continue
        domainFacts.add(SemanticFact(
          id: "s6-composite-domain:" & sha256Hex(serializeIRExpr(pre)),
          proposition: pre,
          provenance: FactProvenance(
            origin: foCompileTimeBinding,
            occurrenceRef: "composite-domain-precondition",
            sourceRef: "")))
    if firstObl.proposition != nil:
      let completeness = resolvedCompletenessEvidence(ve, funcDef)
      var E_all = deriveSemanticFactsFromIR(funcDef)
      if not captureMatchesEntry(ve):
        E_all.boundaryRecords.add(BoundaryRecord(
          symbol: funcDef.name, reason: "capture-generation-mismatch"))
      if ve.sourceBindingInventory.isSome:
        let inv = ve.sourceBindingInventory.get
        for w in inv.instantiationWitnesses:
          if w.calleeSymbol != funcDef.name:
            continue
          let witnessFacts = deriveInstantiationFacts(w, funcDef,
            ve.sourceBindingInventory)
          if witnessFacts.len == 0:
            E_all.boundaryRecords.add(BoundaryRecord(
              symbol: w.calleeSymbol, reason: "instantiation-fact-unobserved"))
          else:
            for f in witnessFacts:
              E_all.facts.add(f)
      else:
        E_all.boundaryRecords.add(BoundaryRecord(
          symbol: funcDef.name, reason: "source-inventory-unmeasured"))
      let E_safe = filterResolvableFacts(completeness, funcDef,
        firstObl.proposition, E_all, ve.sourceBindingInventory)
      let loweringCtx = SmtLoweringContext(
        # `SmtLoweringContext.logic` is caller authority and is decided HERE.
        # `set-logic` states what the whole script is, and the pipeline is what
        # composes the script; `classifySmtLogic` reads the function's own type
        # profile, which never sees the uninterpreted symbol a binding's right-
        # hand side introduces. `selectLoweringLogic` widens only when the
        # obligation needs something the declared logic cannot carry, and the
        # lowerer still refuses such a script if a caller gets this wrong.
        logic: selectLoweringLogic(smtLogic, firstObl.proposition),
        rlimit: z3DeterministicBudget,
        obligationKind: $firstObl.kind,
        # S6: for the beta-composite the domain preconditions ride as asserted
        # facts - the counterexample must be in-domain (an out-of-domain SAT
        # model would be a bv-wrap artifact, not a bug).
        semanticFacts: E_safe.facts & domainFacts,
        # The bindings that define the proposition's free variables live here,
        # not in the proposition; the lowerer decides which of them become
        # nested SMT `let`s from their `lossFree` flag and the proposition.
        sourceBindings: funcDef.recordedBindings,
        # DEBT#465 body-binding restoration: the subject funcDef rides along so
        # the proposition's `result` binds to the actual body via the typed
        # define-fun impl form (classic emitter precedent) instead of an
        # unconstrained 0-ary constant. A body outside the typed slice makes
        # the lowering refuse (fail-closed) and the classic script below stays.
        funcDef: some(funcDef))
      let lowered = lowerObligationToSmt(firstObl.proposition, loweringCtx)
      if not lowered.empty:
        smtScript = lowered.smtScript
        goldenOblId = firstObl.id
        goldenOblDerivationRule = firstObl.derivationRule
        goldenOblLowered = true
  IrPipelineLoweringState(
    smtScript: smtScript,
    obligationExec: obligationExec,
    goldenOblId: goldenOblId,
    goldenOblDerivationRule: goldenOblDerivationRule,
    goldenOblLowered: goldenOblLowered)

proc checkEmptySmtGuards(entry: RuntimeAxiomEntry; funcDef: IRFuncDef;
    fnComplexity: float; generatedCount: int;
    ogr: ObligationGenerationResult; smtScript: string): PipelineStop
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if smtScript.len == 0 and ogr.kind == ogrGenerated:
    logWarn("ir_pipeline_runner",
      "[TheaterGuard] " & entry.name &
      " \u{2014} obligation generated but adapter produced empty SMT script")
    return wrapStop(IrPipelineResult(
      funcName: entry.name,
      modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      verification: vrt.makeInconclusive(rkObligationIllFormed),
      provenance: vpNone,
      success: false, skipped: false,
      crossValidation: CrossValidationResult(consistent: false),
      z3Sat: false,
      complexity: fnComplexity,
      backend: vbCanonicalChc,
      actualBackend: vbCanonicalChc,
      fallbackOccurred: false,
      fallbackReason: "",
      requestedBackend: vbCanonicalChc,
      selectedBackend: vbCanonicalChc,
      obligationVerdict: theaterDetectedVerdict(generatedCount)))
  if smtScript.len == 0:
    # Vacuous proof - no postconditions to check.
    # NOTE (DEBT#423): statically unreachable today - the case dispatch above
    # returns for every non-generated ogr.kind, so this branch can only be
    # entered with ogr.kind == ogrGenerated, which the TheaterGuard just
    # returned for. Kept as defense-in-depth; its pre-generation (0) verdict
    # is retained deliberately.
    return wrapStop(IrPipelineResult(
      funcName: entry.name,
      modulePath: entry.sourcePath,
      irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
      verification: makeNoProperty(),
      provenance: vpBmcSkipped,
      success: true,
      skipped: true,
      crossValidation: CrossValidationResult(consistent: false),
      z3Sat: false,
      complexity: fnComplexity,
      backend: vbCanonicalChc,
      actualBackend: vbCanonicalChc,
      fallbackOccurred: false,
      fallbackReason: "",
      requestedBackend: vbCanonicalChc,
      selectedBackend: vbCanonicalChc,
      obligationVerdict: ObligationVerdictInfo(
        kind: ogrNoApplicableObligation,
        reason: "noPostconditions",
        obligationCount: 0)))
  PipelineStop(stopped: false)

proc runBmcAndAssemble(entry: RuntimeAxiomEntry; funcDef: IRFuncDef;
    fnComplexity: float; generatedCount: int; contract: ContractInfo;
    smtScript: string; lowering: IrPipelineLoweringState): IrPipelineResult
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var obligationExec = lowering.obligationExec
  let leanSource = irToLeanModule(funcDef)
  let structurallyConsistent = checkStructuralConsistency(funcDef, smtScript, leanSource)
  let cv = CrossValidationResult(
    consistent: structurallyConsistent,
    z3Result: smtScript,
    leanResult: leanSource,
    irDigest: computeDeterministicCasKey(computeIrDigest(funcDef))
  )
  var bmcCanonicalDigest, bmcTransportDigest: string
  let bmcOutcome = runZ3CheckViaIR(smtScript, phase = spBmc, captureSatModel = true,
    canonicalEnvelopeDigest = bmcCanonicalDigest, transportPayloadDigest = bmcTransportDigest)
  # C20: the BMC route now discharges through a VerificationModel. The raw
  # solver outcome becomes neutral CandidateEvidence (toCandidateEvidence)
  # and the existing evidenceVerdict (EvidenceValidator over the non-loop
  # model) produces the verdict - raw solver unsat must NOT set Proved by
  # itself: the gate requires non-empty candidate evidence plus all three
  # obligation families, and Z3 cannot mint a KAA, so the single verified-
  # verdict authority (VDA) stays unreachable from solver output by
  # construction (verification_decision_authority.nim:105-107). A loop body
  # is not modelable here -> none -> honest fail-closed (unchanged path).
  # WP4-j.3: provenance normalization below records the REAL solver
  # invocation regardless of the verdict label.
  # NOTE: solver_adapter.SolverStatus -> core/types SolverStatus conversion.
  let bmcModel = lowerPostconditionModel(funcDef, contract)
  let bmcCe = toCandidateEvidence(bmcOutcome)
  var bmcResult = if bmcModel.isSome:
    if bmcOutcome.status == sosSat and bmcCe.model.len > 0:
      # BMC SAT on a loop-less contract model: the family validator has no
      # initiation/consecution/safety families to discharge over a one-state
      # contract model (its honest answer there is rkNotEncodable), so the
      # designed authority for a concrete SAT model is the P4 witness
      # admission - re-validate pre and notpost under the exact solver model and
      # promote to vsDisproved ONLY on cvConfirmed (I3 binding). Every other
      # outcome keeps the candidate inconclusive (fail-closed).
      let cx = newCounterexampleValidator("z3", getBudgetFor(spBmc).timeoutMs)
      let cv = validateCounterexample(cx, bmcModel.get, bmcCe, "z3",
        getBudgetFor(spBmc).timeoutMs)
      finalizeVerdict(makeCandidateCounterexample(bmcCe.model, smBMC, pkZ3Bmc), cv)
    else:
      evidenceVerdict(bmcModel.get, bmcCe, "z3", getBudgetFor(spBmc).timeoutMs)
  else:
    makeInconclusive(rkEvidenceRejected)
  # psBounded discipline: this is the BMC backend - any proved verdict it
  # issues is bounded by construction. The shared validator labels unbounded
  # (Spacer scope); the BMC route must never forward that label.
  if bmcResult.isUnboundedProved:
    bmcResult.proofScope = psBounded
  bmcResult.solverMethod = case bmcOutcome.status
    of sosSat:    smBMC
    of sosUnsat:  smBMC
    else:         smNone
  bmcResult.provenance = if bmcOutcome.status == sosUnsat: pkZ3Bmc else: pkNone
  bmcResult.solverStatus = case bmcOutcome.status
    of sosSat:    coreSolverTypes.solverSat
    of sosUnsat:  coreSolverTypes.solverUnsat
    else:         coreSolverTypes.solverUnknown

  # -- P3 Ledger Population --------------------------
  # Populate the obligation execution ledger with the golden
  # obligation's attempt record and terminal outcome.
  if lowering.goldenOblLowered:
    let semOutcome = interpretQueryResult(bmcOutcome.status)
    let attempt = AttemptRecord(
      attemptNumber: 1,
      solverInvocationId: "z3:" & $z3DeterministicBudget & ":" & bmcCanonicalDigest,
      solverInputDigest: sha256Hex(smtScript),
      canonicalEnvelopeDigest: bmcCanonicalDigest,
      transportPayloadDigest: bmcTransportDigest,
      rawSolverStatus: $bmcOutcome.status,
      semanticAttemptOutcome: semOutcome,
      derivationProvenance: "generated:" & funcDef.name & ":" & lowering.goldenOblDerivationRule)
    var plan = PlanExecutionRecord(
      planRevision: 1,
      obligationId: lowering.goldenOblId,
      attempts: @[attempt])
    obligationExec.plans = @[plan]
    obligationExec.terminalOutcome = some(semOutcome)
    # All other generated ids are dropped outside scope.
    for oid in obligationExec.generatedObligationIds:
      if oid != lowering.goldenOblId:
        obligationExec.droppedObligations.add(DroppedObligationRecord(
          obligationId: oid,
          dropReason: $osrDroppedOutsideScope,
          planRevision: 1))
  else:
    # No obligation was executed (lowering empty or no proposition).
    obligationExec.terminalOutcome = some(smOutcomeFailedClosed)
    for oid in obligationExec.generatedObligationIds:
      obligationExec.droppedObligations.add(DroppedObligationRecord(
        obligationId: oid,
        dropReason: $osrDroppedNoPlan,
        planRevision: 1))

  # W4-C: Set provenance to pkZ3Bmc when Z3 confirms property holds (unsat).
  let coreSolverStatus = case bmcOutcome.status
    of sosSat:    coreSolverTypes.solverSat
    of sosUnsat:  coreSolverTypes.solverUnsat
    else:         coreSolverTypes.solverUnknown
  let pipelineClaim = derivePipelineClaim(funcDef, coreSolverStatus)
  IrPipelineResult(
    funcName: entry.name,
    modulePath: entry.sourcePath,
    irDigest: cv.irDigest,
    smtScript: smtScript,
    leanSource: leanSource,
    crossValidation: cv,
    z3Sat: bmcOutcome.status == sosUnsat,
    verification: bmcResult,
    provenance: if bmcOutcome.status == sosUnsat: vpZ3Bmc else: vpNone,
    success: cv.consistent and bmcOutcome.status == sosUnsat,
    complexity: fnComplexity,
    verifiedClaim: some(pipelineClaim),
    backend: vbCanonicalChc,
    actualBackend: vbCanonicalChc,
    fallbackOccurred: false,
    fallbackReason: "",
    requestedBackend: vbCanonicalChc,
    selectedBackend: vbCanonicalChc,
    obligationVerdict: ObligationVerdictInfo(
      kind: ogrGenerated,
      reason: "",
      obligationCount: generatedCount),
    obligationExecution: obligationExec
  )

proc runIrPipelineCore(ve: ValidatedIrEntry,
                       lspClient: LeanLspClient,
                       policy: BackendPolicy,
                       subjectRepoRoot: string,
                       generatedCount: var int): IrPipelineResult {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Run the full IR pipeline for a single validated entry.
  ## W4-B: Uses cached funcDef from ValidatedIrEntry (no re-deserialization).
  ## Returns success=false if any stage fails (sentinel: funcDef.name.len == 0).
  ## AGENT-L: Defense-in-depth Defect isolation wall at pipeline boundary.
  ## DEBT#423: `generatedCount` is the obligation-attempted count, fixed once at
  ## generation. The public `runIrPipeline` wrapper stamps it on the returned
  ## verdict, so no early return in this proc can bypass the accounting.
  let entry = ve.entry
  var funcDef = ve.funcDef
  try:
    if funcDef.name.len == 0:
      return IrPipelineResult(
        funcName: entry.name, modulePath: entry.sourcePath,
        success: false, verification: vrt.makeInconclusive(vrt.rkNoProperty),
        provenance: vpNone, complexity: 0.0,
        backend: vbCanonicalChc, actualBackend: vbCanonicalChc,
        fallbackOccurred: false, fallbackReason: "",
        requestedBackend: vbCanonicalChc, selectedBackend: vbCanonicalChc)
    let fnComplexity = computeCyclomaticComplexity(funcDef)
    synthesizeContracts(funcDef)
    let scopePolicy = defaultScopePolicy()
    let ogr = generateCanonicalObligations(funcDef, scopePolicy)
    generatedCount =
      if ogr.kind == ogrGenerated: len(ogr.obligations.value) else: 0
    let precheck = obligationPrecheckOutcome(entry, funcDef, fnComplexity, ogr)
    if precheck.stopped:
      return precheck.result
    let canonicalStop = runCanonicalGeneratedPath(ve, funcDef, ogr, fnComplexity,
      generatedCount, subjectRepoRoot)
    if canonicalStop.stopped:
      return canonicalStop.result
    discard captureEvidence(funcDef, soCanonicalDerived, "v1")
    let contract = contractFromFuncDef(funcDef)
    let bmcSkip = maybeBmcSkip(ve, funcDef, fnComplexity, generatedCount)
    if bmcSkip.stopped:
      return bmcSkip.result
    let tierInfo = classifyFunction(funcDef)
    logInfo("ir_pipeline_runner", "[classify] " & identityFields(entry.name, funcDef.name) & " \u{2192} " & $tierInfo.tier & " (" & tierInfo.reason & ")")
    if tierInfo.tier == vtStructural and bodyHasLoop(funcDef.body):
      let loopExpr = findLoopExpr(funcDef.body)
      if loopExpr != nil:
        if not loopTransitionFaithful(loopExpr):
          return chcUnfaithfulSkip(entry, funcDef, fnComplexity, generatedCount)
        let loopStop = runCanonicalLoopAttempt(entry, funcDef, fnComplexity,
          generatedCount, policy, contract, loopExpr)
        if loopStop.stopped:
          return loopStop.result
        let legacyStop = runLegacyLoopEncoder(entry, funcDef, fnComplexity,
          generatedCount, policy, contract, loopExpr)
        if legacyStop.stopped:
          return legacyStop.result
      else:
        logInfo("ir_pipeline_runner",
          "[loop-chc] " & entry.name & " \u{2014} no loop expression found")
      if tierInfo.loopBound.isSome:
        logInfo("ir_pipeline_runner",
          "[loop-chc] " & entry.name & " \u{2014} CHC failed, falling back to BMC (bound=" & $tierInfo.loopBound.get & ")")
      else:
        logInfo("ir_pipeline_runner",
          "[loop-bmc] " & entry.name & " \u{2014} loop bound unresolved \u{2014} honest skip (\u{00A7}loop_bmc_soundness)")
        return IrPipelineResult(
          funcName: entry.name,
          modulePath: entry.sourcePath,
          irDigest: computeDeterministicCasKey(computeIrDigest(funcDef)),
          verification: makeNotEncodable(),
          provenance: vpBmcSkipped,
          success: true,
          skipped: true,
          crossValidation: CrossValidationResult(consistent: false),
          complexity: fnComplexity,
          backend: vbCanonicalChc,
          actualBackend: vbCanonicalChc,
          fallbackOccurred: false,
          fallbackReason: "",
          requestedBackend: vbCanonicalChc,
          selectedBackend: vbCanonicalChc,
          obligationVerdict: generatedObligationVerdict(generatedCount)
        )
    let tautStop = runTautologyAndImplicationChecks(entry, funcDef, fnComplexity, generatedCount)
    if tautStop.stopped:
      return tautStop.result
    let typeLevelStop = runTypeLevelFastPath(entry, funcDef, fnComplexity, generatedCount, lspClient)
    if typeLevelStop.stopped:
      return typeLevelStop.result
    let lowering = prepareSmtScript(ve, funcDef, ogr)
    let guardStop = checkEmptySmtGuards(entry, funcDef, fnComplexity, generatedCount, ogr, lowering.smtScript)
    if guardStop.stopped:
      return guardStop.result
    return runBmcAndAssemble(entry, funcDef, fnComplexity, generatedCount, contract,
      lowering.smtScript, lowering)
  except Defect:
    # Defense-in-depth: catch Defects that bypass {.raises: []}.
    # IndexDefect, NilAccessDefect, etc. can escape noRaise procs.
    IrPipelineResult(
      funcName: entry.name,
      success: false,
      verification: vrt.makeInconclusive(vrt.rkBackendError, vrt.tkFailed),
      provenance: vpNone,
      complexity: 0.0,
      backend: vbCanonicalChc,
      actualBackend: vbCanonicalChc,
      fallbackOccurred: false,
      fallbackReason: "",
      requestedBackend: vbCanonicalChc,
      selectedBackend: vbCanonicalChc,
      obligationVerdict: ObligationVerdictInfo(
        kind: ogrIllFormed,
        reason: "backendDefect",
        obligationCount: generatedCount)
    )
  except CatchableError:
    # Should not happen with {.raises: []} but defense-in-depth.
    IrPipelineResult(
      funcName: entry.name,
      success: false,
      verification: vrt.makeInconclusive(vrt.rkBackendError),
      provenance: vpNone,
      complexity: 0.0,
      backend: vbCanonicalChc,
      actualBackend: vbCanonicalChc,
      fallbackOccurred: false,
      fallbackReason: "",
      requestedBackend: vbCanonicalChc,
      selectedBackend: vbCanonicalChc,
      obligationVerdict: ObligationVerdictInfo(
        kind: ogrIllFormed,
        reason: "backendError",
        obligationCount: generatedCount)
    )
func carrierBindingFor(ve: ValidatedIrEntry): Option[string] {.raises: [], axiomDecision.} =
  ## The explicit carrier-to-examined-symbol binding of a validated entry.
  ## The claim identity is `funcDef.name`; the wave-facing identity is
  ## `entry.name`. `some(carrier)` ONLY when they differ (a wave-faced
  ## synthesized carrier); a normal entry or the differential's own-name
  ## control rides one identity → none. Never fabricates a carrier from an
  ## empty funcDef (sentinel deserialization failure).
  if ve.funcDef.name.len == 0 or ve.funcDef.name == ve.entry.name:
    return none(string)
  some(ve.funcDef.name)

proc runIrPipeline*(ve: ValidatedIrEntry,
                     lspClient: LeanLspClient = nil,
                     policy: BackendPolicy = bpRequire,
                     subjectRepoRoot: string = ""): IrPipelineResult {.raises: [].} =
  ## DEBT#423: the single public pipeline exit. The core fixes the
  ## obligation-attempted count at the generation boundary; this wrapper
  ## stamps it on WHATEVER the core returns, so no early-return path inside
  ## the core (canonical success, TheaterGuard, guards, CHC lanes, ...) can
  ## bypass the obligation accounting. Pre-generation exits observe the
  ## wrapper's initial 0, which is the correct count because generation
  ## produced nothing.
  var generatedCount = 0
  result = runIrPipelineCore(ve, lspClient, policy, subjectRepoRoot,
                             generatedCount)
  result.obligationVerdict.obligationCount = generatedCount
  result.carrierName = carrierBindingFor(ve)
  result.controlCarrier = ve.carrierRole == crControl
  if result.verifiedClaim.isSome and ve.entry.sourceContent.len > 0:
    result.proofSourceSha256 = sha256Hex(ve.entry.sourceContent)

# ---------------------------------------------------------------------------
# CAS memoization cache — 동일 IRFuncDef = 동일 출력 (멱등성)
# ---------------------------------------------------------------------------
# AGENT-T: irMemoCache moved from {.global.} to per-worker field in
# ParallelIrContext (axiom_engine.nim) to eliminate cross-thread sharing.
# Each thread now receives its own Table via `memoCache: var` parameter.

proc measuredKernelCompletenessEvidence*(eaAgreed: bool; funcDef: IRFuncDef;
    sourceInventory: Option[BindingInventory]): CompletenessEvidence {.raises: [].} =
  ## Phase 1A — the REAL source↔IR binding-inventory correspondence
  ## measurement behind `ensureKernelCompleteness`, exported so the negative
  ## controls exercise the exact producer logic. The IR side is
  ## `irBindingNames(funcDef)` (lets + params + loop vars); the source side is
  ## the independently observed `sourceInventory` (binding_inventory lock-21
  ## observer). Correspondence reuses `correspondenceHolds` — the SAME
  ## bidirectional multiset comparison the external materializer applies; the
  ## number equality alone is never treated as correspondence. The five
  ## fields:
  ##   translationLossFree     — the measured extraction agreement (unchanged;
  ##                             EA byte-equality IS a measurement)
  ##   bindingUniverseComplete — true ONLY when the EA agreed AND the source
  ##                             and IR binding multisets correspond AND no
  ##                             opaque construct boundary was observed
  ##   opaqueExpansionStatus   — from the measured inventory; "none" only
  ##                             when the observation saw none
  ##   sourceBindingCount      — non-opaque witness count from the inventory
  ##   irBindingCount          — the IR side's own binding count
  ## Unmeasurable inventory (none) → `bindingUniverseComplete=false` and an
  ## honest "source-inventory-unmeasured" status — fail-closed, never a
  ## fabricated complete/universe record.
  let irNames = irBindingNames(funcDef)
  if sourceInventory.isNone:
    return CompletenessEvidence(
      translationLossFree: eaAgreed,
      bindingUniverseComplete: false,
      opaqueExpansionStatus: "source-inventory-unmeasured",
      sourceBindingCount: 0,
      irBindingCount: irNames.len)
  let inv = sourceInventory.get
  let correspondence = correspondenceHolds(irNames, inv)
  let hasOpaque = inv.opaqueBoundaries.len > 0
  CompletenessEvidence(
    translationLossFree: eaAgreed,
    bindingUniverseComplete: eaAgreed and correspondence and not hasOpaque,
    opaqueExpansionStatus: (if hasOpaque: "opaque-boundary-present" else: "none"),
    sourceBindingCount: inv.witnesses.filterIt(not it.opaque).len,
    irBindingCount: irNames.len)

func captureMatchesEntry(ve: ValidatedIrEntry): bool {.raises: [].} =
  ve.completenessCapture.moduleSha256.len == 0 or
    ve.entry.sourceContent.len == 0 or
    sha256Hex(ve.entry.sourceContent) == ve.completenessCapture.moduleSha256

func resolvedCompletenessEvidence(ve: ValidatedIrEntry;
    funcDef: IRFuncDef): CompletenessEvidence {.raises: [].} =
  if not captureMatchesEntry(ve):
    return CompletenessEvidence(
      translationLossFree: false,
      bindingUniverseComplete: false,
      opaqueExpansionStatus: "capture-generation-mismatch",
      sourceBindingCount: 0,
      irBindingCount: irBindingNames(funcDef).len)
  if ve.observedCompleteness.isSome:
    return ve.observedCompleteness.get
  if ve.entry.isKernel:
    return measuredKernelCompletenessEvidence(ve.parseBound.eaAgreed,
      funcDef, ve.sourceBindingInventory)
  if ve.parseBound.synthesizedComposite or
      ve.parseBound.claimCarrierSingleOrigin or
      ve.parseBound.constructedModel:
    return CompletenessEvidence(
      translationLossFree: funcDef.translationLossFree,
      bindingUniverseComplete: funcDef.bindingUniverseComplete,
      opaqueExpansionStatus: "none",
      sourceBindingCount: funcDef.params.len,
      irBindingCount: irBindingNames(funcDef).len)
  measuredKernelCompletenessEvidence(funcDef.translationLossFree,
    funcDef, ve.sourceBindingInventory)

proc ensureKernelCompleteness(ve: ValidatedIrEntry) {.raises: [].} =
  ## Materialize the measured CompletenessEvidence for a kernel-registry entry
  ## at the canonical pre-synthesis anchor, and (Phase 1A) dual-write the
  ## authenticated strict CompletenessBinding sibling at the same anchor.
  ## The five fields are the REAL source↔IR binding-inventory correspondence
  ## measurement (`measuredKernelCompletenessEvidence` — source identifiers
  ## observed independently of the translator, missing/extra/mismatch compared
  ## as bidirectional multisets); an entry with no measured EA agreement, or
  ## whose source inventory is unmeasurable, lands fail-closed — no complete
  ## universe is ever fabricated. The strict sibling is written only when its
  ## capture identity (canonical sourceIdentity composite + module sha) was
  ## measurable at the selection boundary; an unmeasurable capture keeps the
  ## legacy-only generation, which the strict-first reader accepts only while
  ## AXIOM_EVIDENCE_STRICT is unset.
  if not ve.entry.isKernel:
    return
  let key = computeDeterministicCasKey(serializeIRFuncDef(ve.funcDef))
  let captureOk = captureMatchesEntry(ve)
  let evidence =
    if captureOk and ve.observedCompleteness.isSome:
      ve.observedCompleteness.get
    else:
      measuredKernelCompletenessEvidence(
        ve.parseBound.eaAgreed and captureOk, ve.funcDef,
        ve.sourceBindingInventory)
  saveEvidenceArtifact(key, evidence)
  let capture = if captureOk: ve.completenessCapture
                else: CompletenessCaptureIdentity()
  discard saveCompletenessEvidenceDual(key, ve.funcDef, capture, evidence)
  logInfo("ir_pipeline_runner", "[completeness] materialized measured binding for " &
    ve.entry.name & " key=" & key &
    " correspondence=" & $evidence.bindingUniverseComplete &
    " opaque=" & evidence.opaqueExpansionStatus)

proc persistCapsuleReplayMaterial(unitKey: string; firstPayload: seq[string];
                            subjectRepoRoot, sourcePath: string;
                            record: ReplayRecord) {.gcsafe, raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Persist the replay material for the separate `ax cert capsule-export`
  ## follow-up command (ADR-0125, D1/D4). The sidecar stays under the state
  ## root: it is never a verdict input, never enters the report schema, and
  ## never changes the prove exit/runOutcome. `capsule-export` re-runs the
  ## recorded harness once for the second fresh witness and packages the
  ## capsule-relative harness source, command template and dependency pins.
  var envState = ""
  try: envState = getEnv("AXIOM_STATE_DIR", "").strip()
  except CatchableError: envState = ""
  var cwdNow = "."
  try: cwdNow = getCurrentDir()
  except CatchableError: cwdNow = "."
  let base = if envState.len > 0: envState else: cwdNow / ".axiom"
  let dir = base / "capsule-replay"
  let key = sha256Hex(unitKey)
  try:
    createDir(dir)
    let doc = %*{
      "schemaVersion": "axiom.capsule-replay-material.v1",
      "unitKey": unitKey,
      "subjectRepoRoot": subjectRepoRoot,
      "sourcePath": sourcePath,
      "payload": firstPayload,
      "harnessSource": record.harnessSource,
      "commandTemplate": record.commandTemplate,
      "replayCommand": record.replayCommand,
      "depSearchPaths": record.depSearchPaths,
      "nimVersion": record.nimVersion,
      "nimHash": record.nimHash,
      "stdlibHash": record.stdlibHash,
      "hostPlatform": record.hostPlatform,
      "subjectGitRef": record.subjectGitRef,
      "exitCode": record.exitCode
    }
    writeFile(dir / (key & ".json"), $doc)
  except CatchableError:
    # Best effort: the capsule export fails closed when the sidecar is absent;
    # the prove result and exit are never affected.
    discard

proc runIrPipelineWithCas*(ve: ValidatedIrEntry,
                             lspClient: LeanLspClient = nil,
                             memoCache: var Table[string, IrPipelineResult],
                             policy: BackendPolicy = bpRequire,
                             subjectRepoRoot: string = ""): IrPipelineResult {.gcsafe, raises: [].} =
  ## CAS 캐시 — 동일 IRFuncDef에 대해 이전 실행 결과를 재사용 (프로세스 수명 내).
  ## serializeIRFuncDef 기반 deterministic key로 멱등성 보장.
  let astHash = serializeIRFuncDef(ve.funcDef)
  let cacheKey = computeDeterministicCasKey(astHash)

  if memoCache.hasKey(cacheKey):
    logInfo("ir_pipeline_runner", "[ir-cas] HIT " & identityFields(ve.entry.name, ve.funcDef.name) & " key=" & cacheKey)
    try:
      return memoCache[cacheKey]
    except KeyError:
      discard

  ensureKernelCompleteness(ve)
  result = runIrPipeline(ve, lspClient, policy, subjectRepoRoot)
  # ── S4-S5: PROPOSITION_DISPROVED payload — replay Execution Adapter (observer-only) ──
  # Fires ONLY on a P4-promoted disproof (cvConfirmed → vsDisproved) with a
  # concrete solver model, and only for the BMC lane: the inductive CHC
  # lanes return early with provenance vpInductiveLoop and their models are
  # transition witnesses, not exact entry inputs (loop replay is out of
  # scope). The adapter (authority 0) replays the model's exact input
  # against the real subject module under the GateEnvLock-fingerprinted
  # toolchain. Agreement completes the PROPOSITION_DISPROVED payload (glossary §2.2);
  # ANY disagreement/unavailability demotes fail-closed to the candidate
  # (cvUnresolved semantics) — the promotion authority itself is unchanged.
  if result.verification.status == vsDisproved and
     result.provenance != vpInductiveLoop and
     result.verification.model.len > 0:
    let replay = replayConfirmedDisproof(subjectRepoRoot, ve.entry.sourcePath,
                                         ve.funcDef, result.verification.model,
                                         ve.parseBound)
    if replay.agreed:
      result.counterExample = replay.payload
      persistCapsuleReplayMaterial(ve.entry.sourcePath & "::" & ve.entry.name,
        replay.payload, subjectRepoRoot, ve.entry.sourcePath, replay.record)
      logInfo("ir_pipeline_runner", "[ce-replay] " & ve.funcDef.name &
        " — replay agreed; PROPOSITION_DISPROVED payload assembled (" &
        $replay.payload.len & " records)")
    else:
      let carriedModel = result.verification.model
      result.verification = makeInconclusive(rkCandidateCounterexample)
      result.verification.solverMethod = smBMC
      # Solver SAT alone is never a verdict (F11): replay rejected the
      # candidate, so the raw SAT must not survive as a deterministic
      # counterexample for downstream terminals. The carried model is
      # diagnostic evidence only.
      result.verification.solverStatus = coreSolverTypes.solverUnknown
      result.verification.model = carriedModel
      result.verification.evidence = "replay:" & replay.diagnostics
      logInfo("ir_pipeline_runner", "[ce-replay] " & ve.funcDef.name &
        " — replay " & replay.diagnostics & "; fail-closed cvUnresolved")
  memoCache[cacheKey] = result
  logInfo("ir_pipeline_runner", "[ir-cas] MISS " & identityFields(ve.entry.name, ve.funcDef.name) & " key=" & cacheKey)

proc extractBareFuncName*(nodeId: SorterNodeId): string =
  ## Extract bare function name from qualified SorterNodeId.
  ## Topology format: "modulePath::funcName" → "funcName"
  ## If no "::" separator found, returns the raw string as-is.
  let raw = sorterNodeIdString(nodeId)
  let sepIdx = raw.find("::")
  if sepIdx >= 0:
    result = raw[sepIdx + 2 .. ^1]
  else:
    result = raw

proc selectEntriesFor*(requests: seq[OrchestrationProofRequest]): SelectionReport =
  ## Map topology-ranked requests to their corresponding registry entries.
  ## Uses O(1) Table lookup (registryLookup from axiom_pragmas).
  ## Preserves strict topological ordering (requests 순방향 순회 → result.add).
  ## Structural Anomaly: topology node에 @axiom IR이 없으면 skippedNodes에 기록.
  result = SelectionReport(selected: @[], skippedNodes: @[], skippedCount: 0)
  for req in requests:
    let bareName = extractBareFuncName(req.nodeId)
    # Try exact match, then with/without * suffix
    if registryLookup.hasKey(bareName):
      let entry = registryLookup[bareName]
      let funcDef = deserializeIRFuncDef(entry.irSerialized)
      result.selected.add(ValidatedIrEntry(entry: entry, funcDef: funcDef))
    elif registryLookup.hasKey(bareName & "*"):
      let entry = registryLookup[bareName & "*"]
      let funcDef = deserializeIRFuncDef(entry.irSerialized)
      result.selected.add(ValidatedIrEntry(entry: entry, funcDef: funcDef))
    elif bareName.len > 1 and bareName[^1] == '*' and registryLookup.hasKey(bareName[0..^2]):
      let entry = registryLookup[bareName[0..^2]]
      let funcDef = deserializeIRFuncDef(entry.irSerialized)
      result.selected.add(ValidatedIrEntry(entry: entry, funcDef: funcDef))
    else:
      result.skippedNodes.add(sorterNodeIdString(req.nodeId))
  result.skippedCount = result.skippedNodes.len
  if result.skippedCount > 0:
    logInfo("ir_pipeline_runner", "[selectEntriesFor] Structural Anomaly: " &
      $result.skippedCount & " topology node(s) have no @axiom IR registry entry: " &
      result.skippedNodes.join(", "))

proc selectRegistryEntries*(limit: int; verifiedFuncs: HashSet[string] = initHashSet[string]();
                            kernelOnly: bool = false;
                            verifiableOnly: bool = false;
                            pureOnly: bool = false): seq[ValidatedIrEntry] {.raises: [].} =
  ## W4-B: Select the first `limit` entries with valid IR, returning
  ## ValidatedIrEntry with cached deserialization. The funcDef is computed
  ## once here and reused by runIrPipeline — eliminating double deserialization.
  ## Skips entries with sentinel IR (deserialize to empty funcDef.name).
  ## Skips entries whose funcDef.name is already in verifiedFuncs.
  ## When kernelOnly=true, only entries marked as kernel are selected.
  ## When verifiableOnly=true, BMC-skippable entries are excluded.
  ## When pureOnly=true, only Pure-effect entries are selected (mirrors the
  ## kernel-scope filter in collectKernelSymbols — effectKind == Pure).
  ## Sorts by (sourcePath, funcDef.name) lexicographically for deterministic
  ## canonical selection order regardless of registry insertion order or cache state.
  var candidates = newSeq[ValidatedIrEntry]()
  for entry in runtimeAxiomRegistry:
    if entry.irSerialized.len > 0 and (not kernelOnly or entry.isKernel) and
       (not verifiableOnly or not entry.bmcSkippable) and
       (not pureOnly or entry.effectKind == Pure):
      let funcDef = deserializeIRFuncDef(entry.irSerialized)
      if funcDef.name.len > 0 and funcDef.name notin verifiedFuncs:
        candidates.add(ValidatedIrEntry(entry: entry, funcDef: funcDef))
  candidates = candidates.sortedByIt((it.entry.sourcePath, it.funcDef.name))
  if candidates.len > limit:
    candidates.setLen(limit)
  result = candidates

func computeVkdRequiredLimit*(cliLimit: int; kernelTotal: int; targetVkd: string): int {.axiomDecision(id = "DECISION-0011",
                    reason = "Monotonic VKD target ratchet; kernelTotal floor guarantees full kernel scope feeds the VKD numerator",
                    adr = "docs/adr/0011-vkd-target-ratchet.md",
                    introduced = "v31"), raises: [].} =
  ## Internal *selection feed* budget for the VKD target — NOT the user's
  ## proof-attempt budget. P4 contract:
  ##   * The caller's CLI `--limit N` is the user-facing proof-attempt cap.
  ##   * This proc computes how many registry entries must be **fetched upstream**
  ##     so that kernel-scope symbols interleaved in registry order are not
  ##     truncated before selection (`kernelTotal` floor). 
  ##   * It may therefore EXCEED `cliLimit` — it is a *fetch* widening, not an
  ##     execution budget. The actual admissible proof-attempt budget that enters
  ##     the executor is bounded separately (frontier + admissibility filter).
  ## Fail-closed: if targetVkd is empty/unparseable/non-positive, fall back to
  ## the kernelTotal floor (no silent under-fetch below full kernel scope).
  if targetVkd.len == 0:
    return max(cliLimit, kernelTotal)
  let parsedVkd = safeParseFloat(targetVkd)
  if parsedVkd.isErr:
    return max(cliLimit, kernelTotal)
  let target = parsedVkd.get
  if target <= 0.0:
    return max(cliLimit, kernelTotal)
  let needed = max(int(ceil(kernelTotal.float * target)) + 1, kernelTotal)
  result = max(cliLimit, needed)

proc selectProofCandidates*(limit: int; kernelTotal: int; targetVkd: string; verifiedFuncs: HashSet[string] = initHashSet[string](); externalCandidates: seq[ExternalIrEntry] = @[]; subjectRepoRoot: string = ""): seq[ValidatedIrEntry] {.raises: [],
     axiomDecision(id = "DECISION-0012",
                   reason = "verifiableOnly+pureOnly selection so every emitted cert targets the kernel scope (verification_scope.lock SSOT) and counts toward the VKD numerator",
                   adr = "docs/adr/0011-vkd-target-ratchet.md",
                   introduced = "v31").} =
  ## IR-pipeline candidate selector with domain-safe defaults. Hardcodes
  ## `verifiableOnly=true` (BMC-skippable string/float entries excluded) and
  ## `pureOnly=true` (effectKind == Pure), so selection mirrors the kernel-scope
  ## filter in collectKernelSymbols exactly — every generated cert targets a
  ## symbol in the kernel scope (verification_scope.lock SSOT) and therefore counts toward the VKD
  ## numerator (countKernelVerified) by construction. Raises the limit to meet
  ## the target VKD ratchet. Already-certified kernels (ProofVault `verifiedFuncs`)
  ## are excluded so the IR pipeline does not re-process them (0ms cache skip).
  ## External candidates (synthesized from subject source) are processed through
  ## the same eligibility gate as registry entries and merged before sorting.
  ## Safe by construction for every caller.
  ##
  ## `subjectRepoRoot` (Phase 1A) is retained for caller API compatibility.
  ## Execution-scoped binding measurement happens in `prepareIrEntryBindings`
  ## after the caller applies its required-key slice; this selector stays a
  ## pure fetch/eligibility/order projection.
  let required = computeVkdRequiredLimit(limit, kernelTotal, targetVkd)
  let raw = selectRegistryEntries(required, verifiedFuncs, verifiableOnly=true, pureOnly=true)
  let extMode = externalSubjectMode

  func isCandidateEligible(ve: ValidatedIrEntry): bool =
    let admission = assessAdmissibility(ve.entry, ve.funcDef)
    if admission.decision == INELIGIBLE: return false
    let eligibility = classifyCandidateEligibility(ve.entry, ve.funcDef)
    if eligibility != elProofCandidate: return false
    ve.entry.isKernelScopeMember or (extMode and ve.entry.origin == soExternalSubject)

  for ve in raw:
    if isCandidateEligible(ve):
      result.add(ve)

  # Process external candidates through the same eligibility gate.
  for ext in externalCandidates:
    var ve = ValidatedIrEntry(entry: ext.entry, funcDef: ext.funcDef,
                              parseBound: ext.parseBound)
    # Differential role: a control carrier (the observational injection guard)
    # rides its own carrier name and is stamped `crControl` from its census
    # record; every other candidate is the claim carrier. A control is
    # selected by the same gate and its result is accounted as the control
    # observation (never as a claim obligation).
    if ext.carrierRole == "crControl":
      ve.carrierRole = crControl
    if isCandidateEligible(ve):
      result.add(ve)

  result = result.sortedByIt((it.entry.sourcePath, it.funcDef.name))

  # §2.1a parse-bound and Phase 1A completeness measurement are NOT selection
  # concerns. Callers that execute a bounded slice measure only the entries
  # they will hand to the worker via `prepareIrEntryBindings` (main thread,
  # before spawn). Keeping this selector pure prevents fetch-widened but
  # out-of-scope entries from paying measurement cost.

proc prepareIrEntryBindings*(entries: var seq[ValidatedIrEntry];
    subjectRepoRoot: string = "") {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Main-thread binding measurement for the entries that will actually
  ## execute. The Nim parser and extraction differential hold process globals
  ## and are NOT gcsafe, so this proc must run before the IR worker thread is
  ## spawned; the values then travel into the gcsafe worker chain.
  ##
  ## Entries that already CARRY components (a synthesized composite's two-leg
  ## measurement from its synthesis site) are never re-measured per name — a
  ## composite name does not exist in the subject source, so that measurement
  ## could only clobber honest legs with a failure.
  for i in 0 ..< entries.len:
    if not parseBoundCarried(entries[i].parseBound):
      if entries[i].entry.sourceContent.len == 0:
        # RuntimeAxiomEntry.sourceContent contract ("not carried" — consumers
        # fall back to path-relative resolution): registry entries carry no
        # in-band bytes, so the §2.1a parse-bound measurement resolves the
        # subject bytes from the entry's repo-relative sourcePath here (MAIN
        # thread) and carries them on the entry — the worker-chain binding
        # site (buildSubjectBinding) then seals over the SAME bytes the
        # components were measured from. resolveSubjectRepoRoot documents
        # exactly this: internal subjects' module bytes are read from the
        # subject repo, contentCarried stays false for them.
        let subjectPath =
          if isAbsolute(entries[i].entry.sourcePath): entries[i].entry.sourcePath
          else: findRepoRoot() / entries[i].entry.sourcePath
        let subjectBytes =
          try: readFile(subjectPath)
          except CatchableError: ""
        if subjectBytes.len > 0:
          entries[i].entry.sourceContent = subjectBytes
      entries[i].parseBound = measureParseBoundComponents(
        entries[i].entry.sourceContent, entries[i].funcDef.name)
  # Phase 1A kernel completeness capture boundary (MAIN thread): the source
  # binding inventory (parseStringAST is NOT gcsafe) and the strict-binding
  # capture identity are measured here — where the subject bytes are already
  # resolved and the pipeline's subject root is threaded — and travel into
  # the gcsafe worker chain as ValidatedIrEntry values.
  for i in 0 ..< entries.len:
    let syntheticCarrier = entries[i].parseBound.synthesizedComposite or
      entries[i].parseBound.claimCarrierSingleOrigin or
      entries[i].parseBound.constructedModel
    if not syntheticCarrier and entries[i].entry.sourceContent.len > 0 and
        entries[i].funcDef.name.len > 0:
      entries[i].sourceBindingInventory = measureSourceBindingInventory(
        entries[i].entry.sourceContent, entries[i].funcDef.name,
        entries[i].entry.sourcePath)
    if entries[i].entry.isKernel:
      # Kernel entries are repo-resolved subjects: their bytes were read from
      # the subject repo (not carried in-band), so an unthreaded root may fall
      # back to the CWD git root — the SAME resolution the strict-first reader
      # applies. contentCarried=true here would make every caller that does not
      # thread a root (loop_driver) silently unmeasurable.
      entries[i].completenessCapture = measureCompletenessSourceCapture(
        subjectRepoRoot, entries[i].entry.sourcePath,
        entries[i].entry.sourceContent, contentCarried = false)
      entries[i].observedCompleteness = some(measuredKernelCompletenessEvidence(
        entries[i].parseBound.eaAgreed, entries[i].funcDef,
        entries[i].sourceBindingInventory))
    elif not syntheticCarrier and entries[i].entry.sourceContent.len > 0:
      entries[i].completenessCapture = measureCompletenessSourceCapture(
        subjectRepoRoot, entries[i].entry.sourcePath,
        entries[i].entry.sourceContent,
        contentCarried = entries[i].entry.origin == soExternalSubject)
      entries[i].observedCompleteness = some(measuredKernelCompletenessEvidence(
        entries[i].funcDef.translationLossFree, entries[i].funcDef,
        entries[i].sourceBindingInventory))

proc runAllIrPipelines*(lspClient: LeanLspClient = nil,
                            policy: BackendPolicy = bpRequire): seq[IrPipelineResult] {.raises: [].} =
  ## Convenience: iterate the entire runtimeAxiomRegistry through the IR pipeline.
  ## Respects per-entry CAS caching via a local memoCache (process-lifetime).
  var memoCache: Table[string, IrPipelineResult]
  result = @[]
  for entry in runtimeAxiomRegistry:
    if entry.irSerialized.len > 0:
      let funcDef = deserializeIRFuncDef(entry.irSerialized)
      if funcDef.name.len > 0:
        let ve = ValidatedIrEntry(entry: entry, funcDef: funcDef)
        result.add(runIrPipelineWithCas(ve, lspClient, memoCache, policy))

proc runIrPipelinesFor*(entries: seq[ValidatedIrEntry],
                         memoCache: var Table[string, IrPipelineResult],
                         lspClient: LeanLspClient = nil,
                         policy: BackendPolicy = bpRequire,
                         subjectRepoRoot: string = ""): seq[IrPipelineResult] {.gcsafe, raises: [].} =
  ## Execute IR pipeline for the given bounded collection.
  ## W4-B: Accepts ValidatedIrEntry — cached funcDef avoids re-deserialization.
  ## AGENT-T: memoCache is per-worker — eliminates cross-thread global state.
  ## W4-D: Stays sequential — Z3 bottleneck is parallelized in z3_pool.nim
  ## (subprocess isolation). IR generation is pure CPU on small inputs where
  ## thread spawn overhead (malebolgia) exceeds computation time. Additionally,
  ## Nim 2.2.10 isolation check rejects seq/ref fields on spawn boundaries.
  ## No internal limit or counter — iterates exactly entries.len times.
  ## IR Inline Pass: Before SMT encoding, inline small non-recursive functions
  ## to eliminate uninterpreted function overhead in Z3 BMC.
  var allFuncDefs: seq[IRFuncDef]
  for ve in entries:
    allFuncDefs.add(ve.funcDef)

  result = @[]
  for ve in entries:
    # Apply IR inline pass — inlineSmallFunctions returns a new IRExpr (pure),
    # so the original funcDef in `entries` is not mutated.
    var inlinedEntry = ve
    inlinedEntry.funcDef.body = inlineSmallFunctions(ve.funcDef.body, allFuncDefs)
    result.add(runIrPipelineWithCas(inlinedEntry, lspClient, memoCache, policy, subjectRepoRoot))

# ---------------------------------------------------------------------------
# AGENT-C: ProofCertificate conversion — IrPipelineResult → ProofCertificate
# ---------------------------------------------------------------------------

func resultMethodToSolverMethod(m: vrt.SolverMethod): proof_certificate.SolverMethod =
  case m
  of vrt.smCHC:    proof_certificate.smSpacer
  of vrt.smBMC:   proof_certificate.smCLI
  of vrt.smTypeLevel: proof_certificate.smTypeLevel
  of vrt.smNone:  proof_certificate.smNone

## S4-S5: ProofCertificate projection carries the PROPOSITION_DISPROVED payload in the
## pre-existing counterExample slot — non-empty ONLY when the replay adapter
## agreed on the promoted disproof (runIrPipelineWithCas post-processing);
## the whole payload is covered by the cert JSON signature.
func toProofCertificate*(r: IrPipelineResult): ProofCertificate =
  var status: ProofStatus
  var sm: proof_certificate.SolverMethod
  var prov: string

  ## P5: obligationVerdict takes priority over legacy verification.status
  ## because it carries the finer-grained semantic classification from the
  ## obligation generator.  Check these first so they are never shadowed
  ## by the coarser vsNoObligation / vsInconclusive paths.
  if r.obligationVerdict.kind == ogrNoApplicableObligation:
    ## P5: NoApplicable — obligation generator proved no obligation applies.
    ## Cert classification: 증명된 분류 (proven classification).
    ## Exit code 0 (R5 regression guard: same as psNoObligation).
    status = psNoObligation
    sm = resultMethodToSolverMethod(r.verification.solverMethod)
    prov = "solverMethod=" & $r.verification.solverMethod & ",provenance=" & $r.verification.provenance & ",ObliSemanticNoApplicable"
  elif r.obligationVerdict.kind in {ogrUnsupported, ogrIllFormed}:
    ## P5: Unsupported / IllFormed — obligation generator could not produce
    ## a verifiable obligation.  Distinguished from psSkip by the
    ## "not_verifiable:<reason>" provenance prefix and by the
    ## solverMeta.notVerifiable field in the certificate JSON.
    ## Exit code 0 (R5 regression guard: same as psSkip).
    status = psSkip
    sm = resultMethodToSolverMethod(r.verification.solverMethod)
    let reasonStr = case r.obligationVerdict.kind
      of ogrUnsupported: "unsupported"
      of ogrIllFormed: "illFormed"
      else: "unknown"
    prov = "not_verifiable:" & reasonStr & ",solverMethod=" & $r.verification.solverMethod & ",provenance=" & $r.verification.provenance
  elif r.verification.status == vsNoObligation:
    status = psNoObligation
    sm = resultMethodToSolverMethod(r.verification.solverMethod)
    prov = "solverMethod=" & $r.verification.solverMethod & ",provenance=" & $r.verification.provenance & ",no-obligation"
  elif r.verification.status in {vsInconclusive} and r.verification.reason in {rkNoProperty, rkNotEncodable}:
    status = psSkip
    sm = resultMethodToSolverMethod(r.verification.solverMethod)
    prov = "solverMethod=" & $r.verification.solverMethod & ",provenance=" & $r.verification.provenance
  elif r.success:
    status = psPass
    sm = resultMethodToSolverMethod(r.verification.solverMethod)
    prov = "solverMethod=" & $r.verification.solverMethod & ",provenance=" & $r.verification.provenance
  elif r.funcName.len == 0 or (r.irDigest.len == 0 and r.smtScript.len == 0):
    status = psError
    sm = proof_certificate.smNone
    prov = "solverMethod=" & $r.verification.solverMethod & ",provenance=" & $r.verification.provenance
  else:
    status = psFail
    sm = resultMethodToSolverMethod(r.verification.solverMethod)
    prov = "solverMethod=" & $r.verification.solverMethod & ",provenance=" & $r.verification.provenance

  let cert = ProofCertificate(
    functionName: r.funcName,
    sourceFile: r.modulePath,
    status: status,
    solverMethod: sm,
    metrics: SolverMetrics(),
    smtScript: r.smtScript,
    leanSource: r.leanSource,
    irHash: r.irDigest,
    provenance: prov,
    counterExample: r.counterExample,
    error: if not r.success and status == psError: "IR pipeline failure" else: "",
    crossValidated: r.crossValidation.consistent,
    obligationVerdict: r.obligationVerdict.kind
  )
  if not verifyOutcomeContract(cert):
    var demoted = cert
    demoted.status = psError
    demoted.error = "fail-closed: contract violation status=" & $cert.status &
                     " verdict=" & $cert.obligationVerdict
    return demoted
  cert

func toProofCertificates(results: seq[IrPipelineResult]): seq[ProofCertificate] =
  result = newSeq[ProofCertificate](results.len)
  for i, r in results:
    result[i] = toProofCertificate(r)

func toCertificateBatch*(results: seq[IrPipelineResult]): CertificateBatch =
  result.certificates = toProofCertificates(results)
  for cert in result.certificates:
    case cert.status
    of psPass:
      inc result.passCount
    of psNoObligation:
      inc result.skipCount
    of psFail, psVacuousCounter:
      inc result.failCount
    of psTimeout:
      inc result.timeoutCount
    of psSkip:
      inc result.skipCount
    of psError:
      inc result.errorCount
    of psVacuousTrivial:
      inc result.skipCount

